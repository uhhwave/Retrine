#import "SGUpdaterArchive.h"
#import "SGUpdaterKit.h"
#import "Core/SGFileHash.h"
#import "Core/SGLocalize.h"
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>
#import <zlib.h>

// ZIP32 only. Leave room for headers and signing additions when exporting stored entries.
static const uint64_t maxIPABytes = 2ULL << 30;
NSString *const SGUpdaterSharedPath = @"Frameworks/SpotifyShared.framework/SpotifyShared";
enum { maxEntries = 50000, maxDirectoryBytes = 32 << 20, chunkBytes = 64 << 10,
       maxTarBytes = 512 << 20, maxManifestBytes = 8 << 20 };

static BOOL validPath(NSString *path) {
    if (!path.length || [path lengthOfBytesUsingEncoding:NSUTF8StringEncoding] >= PATH_MAX ||
        [path containsString:@"\\"] || [path containsString:@":"] ||
        [path rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return NO;
    for (NSString *part in [path componentsSeparatedByString:@"/"]) {
        if (!part.length || [part isEqual:@"."] || [part isEqual:@".."]) return NO;
    }
    return YES;
}

static BOOL uniquePath(NSString *path, NSMutableSet *seen) {
    if (!validPath(path)) return NO;
    NSString *key = [path.precomposedStringWithCanonicalMapping stringByFoldingWithOptions:NSCaseInsensitiveSearch locale:nil];
    if ([seen containsObject:key]) return NO;
    [seen addObject:key];
    return YES;
}

static FILE *createFile(NSURL *url) {
    if (![NSFileManager.defaultManager createDirectoryAtURL:url.URLByDeletingLastPathComponent
                               withIntermediateDirectories:YES attributes:nil error:NULL]) return NULL;
    return fopen(url.fileSystemRepresentation, "wbx");
}

static BOOL copyBytes(FILE *src, FILE *dst, uint64_t length, NSProgress *progress, uint32_t *crc) {
    uint8_t buffer[chunkBytes];
    while (length && !progress.cancelled) {
        size_t n = MIN(length, sizeof buffer);
        if (fread(buffer, 1, n, src) != n || (dst && fwrite(buffer, 1, n, dst) != n)) return NO;
        if (crc) *crc = (uint32_t)crc32(*crc, buffer, (uInt)n);
        length -= n;
    }
    return !length;
}

static BOOL expand(FILE *src, FILE *dst, uint64_t length, uint64_t limit, NSProgress *progress, uint32_t *crc) {
    uint8_t in[chunkBytes], out[chunkBytes];
    z_stream stream = {0};
    BOOL gzip = !crc;
    if (inflateInit2(&stream, gzip ? MAX_WBITS + 16 : -MAX_WBITS) != Z_OK) return NO;
    int status = Z_OK;
    while (status == Z_OK && !progress.cancelled) {
        if (!stream.avail_in && length) {
            stream.avail_in = (uInt)MIN(length, sizeof in);
            if (fread(in, 1, stream.avail_in, src) != stream.avail_in) break;
            length -= stream.avail_in;
            stream.next_in = in;
        }
        stream.next_out = out;
        stream.avail_out = sizeof out;
        status = inflate(&stream, Z_NO_FLUSH);
        uInt n = sizeof out - stream.avail_out;
        if (stream.total_out > limit || (dst && fwrite(out, 1, n, dst) != n)) {
            status = Z_ERRNO;
            break;
        }
        if (crc) *crc = (uint32_t)crc32(*crc, out, n);
    }
    BOOL ok = status == Z_STREAM_END && !length && !stream.avail_in && (gzip || stream.total_out == limit);
    inflateEnd(&stream);
    return ok;
}

static NSString *text(const void *bytes, NSUInteger n) {
    return [[NSString alloc] initWithBytes:bytes length:n encoding:NSUTF8StringEncoding];
}

static BOOL digest(id hash) {
    return [hash isKindOfClass:NSString.class] && [hash length] == 64 &&
        [hash rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location == NSNotFound;
}

static BOOL integer(id x) {
    return [x isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)x) == CFNumberGetTypeID() &&
        !CFNumberIsFloatType((__bridge CFNumberRef)x);
}

static NSUInteger keyCount(id object) {
    NSUInteger keys = 0;
    if ([object isKindOfClass:NSDictionary.class]) {
        keys = [object count];
        for (id key in object) keys += keyCount(object[key]);
    } else if ([object isKindOfClass:NSArray.class]) {
        for (id child in object) keys += keyCount(child);
    }
    return keys;
}

static NSDictionary *readManifest(NSData *data, NSString *version) {
    // NSJSONSerialization coalesces repeated keys. Count the original object separators too.
    const uint8_t *bytes = data.bytes;
    BOOL string = NO;
    NSUInteger keys = 0;
    for (NSUInteger i = 0; i < data.length; ++i) {
        if (string && bytes[i] == '\\') ++i;
        else if (bytes[i] == '"') string = !string;
        else if (!string && bytes[i] == ':') ++keys;
    }
    NSDictionary *manifest = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![manifest isKindOfClass:NSDictionary.class] || keyCount(manifest) != keys ||
        !integer(manifest[@"format_version"]) || ![manifest[@"format_version"] isEqual:@1] ||
        ![version isEqual:manifest[@"retrine_version"]] || !digest(manifest[@"compiled_inputs_sha256"]) ||
        !digest(manifest[@"clover_shaders_sha256"])) return nil;
    NSDictionary *files = manifest[@"files"];
    if (![files isKindOfClass:NSDictionary.class] || !files.count || files.count > maxEntries) return nil;
    for (NSString *name in files) {
        NSDictionary *record = files[name];
        if (![record isKindOfClass:NSDictionary.class] || !digest(record[@"sha256"]) ||
            !integer(record[@"size"]) || !integer(record[@"mode"])) return nil;
    }
    return manifest;
}

static NSInteger octal(uint8_t *s, size_t n) {
    NSInteger x = 0;
    if (!n || (*s < '0' || *s > '7')) return -1;
    while (n && *s >= '0' && *s <= '7') { x = 8 * x + *s++ - '0'; --n; }
    while (n--) { if (*s && *s != ' ') return -1; ++s; }
    return x;
}

// The kit writer emits a single PAX path for long or non-ASCII filenames.
static NSString *paxPath(NSData *data) {
    NSString *prefix = [NSString stringWithFormat:@"%lu path=", (unsigned long)data.length];
    NSString *record = text(data.bytes, data.length);
    if (![record hasPrefix:prefix] || ![record hasSuffix:@"\n"]) return nil;
    return [record substringWithRange:NSMakeRange(prefix.length, record.length - prefix.length - 1)];
}

static NSDictionary *readTar(FILE *tar, NSURL *kit, NSString *version, NSProgress *progress) {
    NSMutableSet *seen = [NSMutableSet set];
    NSDictionary *manifest = nil;
    NSString *extended = nil;
    uint8_t header[512], zero[512] = {0};
    while (!progress.cancelled && fread(header, 1, sizeof header, tar) == sizeof header) {
        @autoreleasepool {
            if (!memcmp(header, zero, sizeof header)) {
                if (extended || seen.count != [manifest[@"files"] count] + 1) return nil;
                NSUInteger blocks = 0;
                size_t n;
                while ((n = fread(header, 1, sizeof header, tar))) {
                    if (n != sizeof header || memcmp(header, zero, n)) return nil;
                    ++blocks;
                }
                return blocks && feof(tar) ? manifest : nil;
            }
            NSInteger sum = octal(header + 148, 8);
            memset(header + 148, ' ', 8);
            for (size_t i = 0; i < sizeof header; ++i) sum -= header[i];
            NSInteger size = octal(header + 124, 12), mode = octal(header + 100, 8);
            if (sum || size < 0 || size > maxTarBytes || (mode != 0644 && mode != 0755 && header[156] != 'x') ||
                memcmp(header + 257, "ustar", 6) || header[345] || header[157]) return nil;
            BOOL pax = header[156] == 'x';
            if (!pax && header[156] != '0') return nil;
            NSString *name = extended ?: text(header, strnlen((char *)header, 100));
            if (!pax && !uniquePath(name, seen)) return nil;
            if (pax || !manifest) {
                if (pax ? (!manifest || extended || size > PATH_MAX + 32) :
                          (![name isEqual:@"manifest.json"] || size > maxManifestBytes)) return nil;
                NSMutableData *data = [NSMutableData dataWithLength:size];
                if (fread(data.mutableBytes, 1, size, tar) != (size_t)size) return nil;
                if (pax) {
                    extended = paxPath(data);
                    if (!extended) return nil;
                } else {
                    manifest = readManifest(data, version);
                    if (!manifest) return nil;
                }
            } else {
                extended = nil;
                NSDictionary *record = manifest[@"files"][name];
                if (![record[@"size"] isEqual:@(size)] || ![record[@"mode"] isEqual:@(mode)]) return nil;
                NSURL *url = [kit URLByAppendingPathComponent:name];
                FILE *file = createFile(url);
                if (!file) return nil;
                BOOL ok = copyBytes(tar, file, size, progress, NULL);
                if (fclose(file) || !ok || chmod(url.fileSystemRepresentation, (mode_t)mode) ||
                    ![SGFileSHA256(url) isEqual:record[@"sha256"]]) return nil;
            }
            if (fseeko(tar, (-size) & 511, SEEK_CUR)) return nil;
        }
    }
    return nil;
}

NSDictionary *SGUpdaterExtractKit(NSURL *compressed, NSString *version, NSURL *kit, NSProgress *progress) {
    FILE *source = fopen(compressed.fileSystemRepresentation, "rb");
    if (!source) return nil;
    struct stat st;
    NSURL *expanded = [compressed.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"kit.tar"];
    FILE *tar = fopen(expanded.fileSystemRepresentation, "w+bx");
    NSDictionary *result = nil;
    if (tar && !fstat(fileno(source), &st) && st.st_size <= SGUpdaterKitBytes &&
        expand(source, tar, st.st_size, maxTarBytes, progress, NULL) && !fseeko(tar, 0, SEEK_SET)) {
        result = readTar(tar, kit, version, progress);
    }
    if (tar && (fclose(tar) || unlink(expanded.fileSystemRepresentation))) result = nil;
    fclose(source);
    return result;
}

static uint16_t u16(const uint8_t *p) { return p[0] | (p[1] << 8); }
static uint32_t u32(const uint8_t *p) { return u16(p) | ((uint32_t)u16(p + 2) << 16); }
static void put16(uint8_t *p, uint16_t x) { p[0] = x; p[1] = x >> 8; }
static void put32(uint8_t *p, uint32_t x) { put16(p, x); put16(p + 2, x >> 16); }

static BOOL readAt(FILE *f, uint64_t at, void *p, size_t n) {
    return !fseeko(f, at, SEEK_SET) && fread(p, 1, n, f) == n;
}

static BOOL omit(NSString *path) {
    NSArray *parts = path.lowercaseString.pathComponents;
    if ([parts.firstObject isEqual:@"watch"]) return YES;
    for (NSString *part in parts) {
        if ([part isEqual:@"plugins"] || [part hasSuffix:@".appex"] ||
            [part isEqual:@"_codesignature"] || [part isEqual:@"embedded.mobileprovision"]) return YES;
    }
    return NO;
}

static BOOL readZIP(FILE *zip, uint64_t length, NSURL *app, BOOL inspecting, NSProgress *progress) {
    uint8_t tail[UINT16_MAX + 22];
    size_t bytes = MIN(length, sizeof tail);
    if (!readAt(zip, length - bytes, tail, bytes)) return NO;
    NSInteger at = (NSInteger)bytes - 22;
    while (at >= 0 && u32(tail + at) != 0x06054b50) --at;
    if (at < 0) return NO;
    const uint8_t *end = tail + at;
    uint64_t start = u32(end + 16), cursor = start, limit = length - bytes + at, expanded = 0;
    uint16_t count = u16(end + 10);
    if (u32(end + 4) || count != u16(end + 8) || count > maxEntries || at + 22 + u16(end + 20) != bytes ||
        start + u32(end + 12) != limit || u32(end + 12) > maxDirectoryBytes) return NO;
    NSMutableSet *seen = [NSMutableSet set];
    NSString *root = nil;
    NSMutableArray<NSValue *> *ranges = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; ++i) @autoreleasepool {
        uint8_t c[46], h[30], name[PATH_MAX], localName[PATH_MAX];
        if (progress.cancelled || !readAt(zip, cursor, c, sizeof c) || u32(c) != 0x02014b50) return NO;
        uint16_t flags = u16(c + 8), method = u16(c + 10), size = u16(c + 28);
        uint32_t stored = u32(c + 20), plain = u32(c + 24), mode = u16(c + 40);
        uint64_t local = u32(c + 42);
        cursor += sizeof c + size + u16(c + 30) + u16(c + 32);
        expanded += plain;
        if (!size || size >= PATH_MAX || cursor > limit || (flags & ~0x80e) || u16(c + 34) ||
            (method != 0 && method != 8) || (!method && stored != plain) || expanded > maxIPABytes ||
            fread(name, 1, size, zip) != size || !readAt(zip, local, h, sizeof h) ||
            u32(h) != 0x04034b50 || u16(h + 6) != flags || u16(h + 8) != method || u16(h + 26) != size ||
            (!(flags & 8) && memcmp(h + 14, c + 16, 12)) || fread(localName, 1, size, zip) != size ||
            memcmp(localName, name, size)) return NO;
        uint64_t body = local + sizeof h + size + u16(h + 28);
        if (body + stored > start || fseeko(zip, body, SEEK_SET)) return NO;
        [ranges addObject:[NSValue valueWithRange:NSMakeRange(local, body + stored - local)]];
        BOOL dir = name[size - 1] == '/';
        NSString *path = text(name, size - dir);
        if (!uniquePath(path, seen) || (dir && plain) || ((mode & S_IFMT) && (mode & S_IFMT) != (dir ? S_IFDIR : S_IFREG))) return NO;
        NSArray *parts = [path componentsSeparatedByString:@"/"];
        NSURL *dest = nil;
        if ([parts.firstObject isEqual:@"Payload"] && parts.count >= 2) {
            NSString *folder = parts[1];
            if (![folder hasSuffix:@".app"] || (root && ![root isEqual:folder])) return NO;
            root = folder;
            if (parts.count > 2) {
                NSString *relative = [path substringFromIndex:@"Payload/".length + root.length + 1];
                if ([relative isEqual:@"Info.plist"] && plain > SGUpdaterPlistBytes) return NO;
                if (!omit(relative) && (!inspecting || [relative isEqual:@"Info.plist"] || [relative isEqual:@"Spotify"] ||
                    [relative isEqual:SGUpdaterSharedPath])) {
                    dest = [app URLByAppendingPathComponent:relative];
                }
            } else if (!dir) return NO;
        }
        if (dest && dir && ![NSFileManager.defaultManager createDirectoryAtURL:dest withIntermediateDirectories:YES attributes:nil error:NULL]) return NO;
        FILE *file = dest && !dir ? createFile(dest) : NULL;
        if (dest && !dir && !file) return NO;
        uint32_t crc = 0;
        BOOL ok = method ? expand(zip, file, stored, plain, progress, &crc) : copyBytes(zip, file, stored, progress, &crc);
        if (file && (fclose(file) || chmod(dest.fileSystemRepresentation, (mode & 0111) ? 0755 : 0644))) return NO;
        if (!ok || progress.cancelled || crc != u32(c + 16)) return NO;
    }
    [ranges sortUsingComparator:^NSComparisonResult(NSValue *a, NSValue *b) {
        return [@(a.rangeValue.location) compare:@(b.rangeValue.location)];
    }];
    NSUInteger offset = 0;
    for (NSValue *range in ranges) {
        if (range.rangeValue.location < offset) return NO;
        offset = NSMaxRange(range.rangeValue);
    }
    return root && cursor == limit && !progress.cancelled;
}

BOOL SGUpdaterExtractIPA(NSURL *ipa, NSURL *app, BOOL inspecting, NSProgress *progress) {
    if (!ipa.isFileURL || progress.cancelled) return NO;
    int fd = open(ipa.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return NO;
    FILE *zip = fdopen(fd, "rb");
    if (!zip) { close(fd); return NO; }
    struct stat st;
    BOOL ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_size > 0 && (uint64_t)st.st_size <= maxIPABytes &&
        readZIP(zip, st.st_size, app, inspecting, progress);
    fclose(zip);
    return ok;
}

static BOOL walk(NSURL *root, NSProgress *progress, BOOL cloning,
                 BOOL (^visit)(NSString *, NSURL *, struct stat)) {
    struct stat st;
    if (lstat(root.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode)) return NO;
    __block BOOL failed = NO;
    NSDirectoryEnumerator *items = [NSFileManager.defaultManager enumeratorAtURL:root includingPropertiesForKeys:@[]
        options:0 errorHandler:^BOOL(NSURL *url, NSError *error) { failed = YES; return NO; }];
    NSUInteger count = 0;
    uint64_t total = 0;
    for (NSURL *url in items) @autoreleasepool {
        NSString *path = [url.path substringFromIndex:root.path.length + 1];
        if (progress.cancelled || ++count > maxEntries || !validPath(path) || lstat(url.fileSystemRepresentation, &st) ||
            (!S_ISDIR(st.st_mode) && !S_ISREG(st.st_mode))) return NO;
        if (cloning && omit(path)) {
            if (S_ISDIR(st.st_mode)) [items skipDescendants];
            continue;
        }
        if (S_ISREG(st.st_mode)) total += st.st_size;
        if (total > maxIPABytes || !visit(path, url, st)) return NO;
    }
    return count && !failed && !progress.cancelled;
}

BOOL SGUpdaterClone(NSURL *source, NSURL *app, NSProgress *progress) {
    return walk(source, progress, YES, ^BOOL(NSString *path, NSURL *url, struct stat st) {
        NSURL *target = [app URLByAppendingPathComponent:path];
        if (S_ISDIR(st.st_mode)) return !mkdir(target.fileSystemRepresentation, 0755);
        return [NSFileManager.defaultManager copyItemAtURL:url toURL:target error:NULL] &&
            !chmod(target.fileSystemRepresentation, st.st_mode & 0111 ? 0755 : 0644);
    });
}

static BOOL writeEntry(FILE *zip, NSMutableData *directory, NSString *path, NSURL *url, struct stat st,
                       NSProgress *progress) {
    BOOL dir = S_ISDIR(st.st_mode);
    NSData *name = [(dir ? [path stringByAppendingString:@"/"] : path) dataUsingEncoding:NSUTF8StringEncoding];
    off_t offset = ftello(zip);
    uint8_t h[30] = {0}, c[46] = {0};
    if (offset < 0 || name.length > UINT16_MAX || directory.length + sizeof c + name.length > maxDirectoryBytes) return NO;
    put32(h, 0x04034b50);
    put16(h + 4, 20);
    put16(h + 6, 0x800);
    put16(h + 12, 0x21);
    put32(h + 18, dir ? 0 : (uint32_t)st.st_size);
    put32(h + 22, u32(h + 18));
    put16(h + 26, (uint16_t)name.length);
    if (fwrite(h, 1, sizeof h, zip) != sizeof h || fwrite(name.bytes, 1, name.length, zip) != name.length) return NO;
    if (!dir) {
        FILE *src = fopen(url.fileSystemRepresentation, "rb");
        if (!src) return NO;
        uint32_t crc = 0;
        BOOL ok = copyBytes(src, zip, st.st_size, progress, &crc);
        fclose(src);
        put32(h + 14, crc);
        if (!ok || fseeko(zip, offset + 14, SEEK_SET) || fwrite(h + 14, 1, 4, zip) != 4 || fseeko(zip, 0, SEEK_END)) return NO;
    }
    put32(c, 0x02014b50);
    put16(c + 4, 0x314);
    memcpy(c + 6, h + 4, 26);
    put32(c + 38, ((uint32_t)st.st_mode << 16) | (dir ? 16 : 0));
    put32(c + 42, (uint32_t)offset);
    [directory appendBytes:c length:sizeof c];
    [directory appendData:name];
    return YES;
}

NSURL *SGUpdaterPackage(NSURL *app, NSURL *work, NSProgress *progress) {
    progress.localizedAdditionalDescription = SGL(@"updater.stage.package", @"Could not package the signed Payload.");
    if (progress.cancelled || !work.isFileURL || !app.isFileURL ||
        ![app.path isEqual:[work URLByAppendingPathComponent:@"Payload/Spotify.app"].path]) return nil;
    NSURL *ipa = [work URLByAppendingPathComponent:@"Retrine.ipa"];
    FILE *zip = createFile(ipa);
    if (!zip) return nil;
    NSMutableData *directory = [NSMutableData data];
    __block uint16_t count = 0;
    BOOL ok = walk(app, progress, NO, ^BOOL(NSString *path, NSURL *url, struct stat st) {
        ++count;
        return writeEntry(zip, directory, [@"Payload/Spotify.app/" stringByAppendingString:path], url, st, progress);
    });
    off_t offset = ftello(zip);
    uint8_t end[22] = {0};
    put32(end, 0x06054b50);
    put16(end + 8, count);
    put16(end + 10, count);
    put32(end + 12, (uint32_t)directory.length);
    put32(end + 16, (uint32_t)offset);
    ok = ok && offset >= 0 && fwrite(directory.bytes, 1, directory.length, zip) == directory.length &&
        fwrite(end, 1, sizeof end, zip) == sizeof end;
    if (fclose(zip) || !ok || progress.cancelled) return nil;
    progress.localizedAdditionalDescription = nil;
    return ipa;
}
