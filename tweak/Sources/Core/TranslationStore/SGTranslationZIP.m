#import "SGTranslationZIP.h"
#import "SGTranslationFiles.h"
#import <zlib.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>

static BOOL bad(NSError **error) {
    if (error) *error = SGTranslationStorageError(@"Invalid or unsupported translation archive.");
    return NO;
}
// The ZIP field codec derives from ciowfreshh SGTranslationArchive (d829851).
static void u16(NSMutableData *d, uint16_t n) { uint8_t b[] = {(uint8_t)n, (uint8_t)(n >> 8)}; [d appendBytes:b length:2]; }
static void u32(NSMutableData *d, uint32_t n) { u16(d, (uint16_t)n); u16(d, (uint16_t)(n >> 16)); }
static uint16_t r16(const uint8_t *b) { return b[0] | ((uint16_t)b[1] << 8); }
static uint32_t r32(const uint8_t *b) { return r16(b) | ((uint32_t)r16(b + 2) << 16); }
static BOOL fits(NSUInteger offset, NSUInteger length, NSUInteger total) { return offset <= total && length <= total - offset; }
static BOOL output(NSOutputStream *stream, NSData *data, NSError **error) {
    NSUInteger written = 0;
    while (written < data.length) {
        NSInteger n = [stream write:(const uint8_t *)data.bytes + written maxLength:data.length - written];
        if (n <= 0) { if (error) *error = stream.streamError ?: SGTranslationStorageError(@"Could not write export."); return NO; }
        written += (NSUInteger)n;
    }
    return YES;
}
// Keep the v1 manifest discriminator: archives travel between old and new installs.
BOOL SGTranslationWriteZIP(NSArray *records, NSURL *url, NSError **error) {
    if (!records.count || records.count >= SGTranslationTransferEntries) return bad(error);
    NSMutableArray *manifest = [NSMutableArray array];
    for (NSDictionary *record in records) [manifest addObject:@{@"name":record[@"name"], @"sha256":record[@"sha256"]}];
    NSDictionary *index = @{@"type":@"vitrine.saved-archive", @"version":@1, @"records":manifest};
    NSOutputStream *stream = [NSOutputStream outputStreamWithURL:url append:NO];
    [stream open];
    NSMutableData *central = [NSMutableData data];
    uint32_t offset = 0;
    BOOL ok = YES;
    NSError *entryFailure = nil;
    for (NSUInteger i = 0; i <= records.count; i++) { @autoreleasepool {
        NSData *data = i == records.count ? [NSJSONSerialization dataWithJSONObject:index options:NSJSONWritingSortedKeys error:&entryFailure] :
            [NSData dataWithContentsOfURL:records[i][@"url"] options:0 error:&entryFailure];
        NSData *name = [(i == records.count ? @"manifest.json" : manifest[i][@"name"]) dataUsingEncoding:NSUTF8StringEncoding];
        if (!data) { ok = NO; break; }
        if (data.length > SGTranslationRecordBytes || name.length > 255 ||
            offset + 30 + name.length + data.length + central.length + 46 + name.length + 22 > SGTranslationTransferBytes) {
            ok = bad(&entryFailure); break;
        }
        uint32_t crc = (uint32_t)crc32(0, data.bytes, (uInt)data.length), size = (uint32_t)data.length;
        NSMutableData *header = [NSMutableData data];
        u32(header, 0x04034b50); u16(header, 20); u16(header, 0); u16(header, 0); u16(header, 0); u16(header, 0);
        u32(header, crc); u32(header, size); u32(header, size); u16(header, (uint16_t)name.length); u16(header, 0); [header appendData:name];
        if (!output(stream, header, &entryFailure) || !output(stream, data, &entryFailure)) { ok = NO; break; }
        u32(central, 0x02014b50); u16(central, 20); u16(central, 20); u16(central, 0); u16(central, 0); u16(central, 0); u16(central, 0);
        u32(central, crc); u32(central, size); u32(central, size); u16(central, (uint16_t)name.length); u16(central, 0); u16(central, 0);
        u16(central, 0); u16(central, 0); u32(central, 0); u32(central, offset); [central appendData:name];
        offset += (uint32_t)(header.length + data.length);
    }}
    if (entryFailure && error) *error = entryFailure;
    NSMutableData *end = [NSMutableData data];
    u32(end, 0x06054b50); u16(end, 0); u16(end, 0); u16(end, (uint16_t)(records.count + 1)); u16(end, (uint16_t)(records.count + 1));
    u32(end, (uint32_t)central.length); u32(end, offset); u16(end, 0);
    if (ok) ok = output(stream, central, error) && output(stream, end, error);
    [stream close];
    if (ok) {
        ok = [NSFileManager.defaultManager setAttributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication} ofItemAtPath:url.path error:error];
        if (ok) ok = [url setResourceValue:@NO forKey:NSURLIsExcludedFromBackupKey error:error];
    }
    if (ok) {
        int fd = open(url.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW);
        ok = fd >= 0;
        if (fd >= 0) { ok = fsync(fd) == 0; if (close(fd) != 0) ok = NO; }
        if (!ok && error) *error = SGTranslationStorageError(@"Could not flush export.");
    }
    return ok;
}

static BOOL readAt(int fd, NSUInteger offset, void *bytes, NSUInteger length) {
    for (NSUInteger at = 0; at < length;) {
        ssize_t count = pread(fd, (uint8_t *)bytes + at, length - at, (off_t)(offset + at));
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return NO;
        at += count;
    }
    return YES;
}

static BOOL readArchive(int fd, NSUInteger n, BOOL (^consume)(NSString *, NSData *), NSError **error) {
    // Our portable subset has no archive comments, extra fields, descriptors or prepended data.
    uint8_t footer[22];
    if (n < sizeof(footer) || !readAt(fd, n - sizeof(footer), footer, sizeof(footer)) || r32(footer) != 0x06054b50) return bad(error);
    NSUInteger end = n - sizeof(footer), start = r32(footer + 16), cursor = start;
    NSUInteger count = r16(footer + 10);
    if (!count || count > SGTranslationTransferEntries || r16(footer + 4) || r16(footer + 6) ||
        r16(footer + 8) != count || r16(footer + 20) || !fits(start, r32(footer + 12), end) || start + r32(footer + 12) != end) return bad(error);
    NSMutableArray *entries = [NSMutableArray array];
    NSMutableSet *names = [NSMutableSet set];
    NSUInteger expanded = 0;
    for (NSUInteger i = 0; i < count; i++) {
        uint8_t central[46], header[30], filename[255], localName[sizeof(filename)];
        if (!fits(cursor, sizeof(central), end) || !readAt(fd, cursor, central, sizeof(central)) || r32(central) != 0x02014b50) return bad(error);
        uint16_t flags = r16(central + 8), method = r16(central + 10), nameLength = r16(central + 28);
        uint32_t compressed = r32(central + 20), plain = r32(central + 24), local = r32(central + 42), crc = r32(central + 16);
        uint32_t mode = (r32(central + 38) >> 16) & 0170000;
        if (r16(central + 6) > 20 || (flags & ~0x800) || (method != 0 && method != 8) ||
            r16(central + 30) || r16(central + 32) || r16(central + 34) ||
            (mode && mode != 0100000) || (r32(central + 38) & 0x10) ||
            plain > SGTranslationRecordBytes || compressed > SGTranslationRecordBytes || nameLength > sizeof(filename) ||
            !fits(cursor, sizeof(central) + nameLength, end) || !readAt(fd, cursor + sizeof(central), filename, nameLength)) return bad(error);
        NSString *name = [[NSString alloc] initWithBytes:filename length:nameLength encoding:NSUTF8StringEncoding];
        if (!SGTranslationRecordKeyValid(name) || [name containsString:@":"] || [names containsObject:name]) return bad(error);
        [names addObject:name];
        if (plain > SGTranslationTransferBytes - expanded) {
            if (error) *error = SGTranslationStorageError(@"Expanded translation archive exceeds 256 MiB.");
            return NO;
        }
        expanded += plain;
        if (!fits(local, sizeof(header) + nameLength, start) || !readAt(fd, local, header, sizeof(header)) ||
            r32(header) != 0x04034b50 || r16(header + 4) != r16(central + 6) || r16(header + 6) != flags ||
            r16(header + 8) != method || r32(header + 14) != crc || r32(header + 18) != compressed ||
            r32(header + 22) != plain || r16(header + 26) != nameLength || r16(header + 28) ||
            !readAt(fd, local + sizeof(header), localName, nameLength) || memcmp(localName, filename, nameLength)) return bad(error);
        NSUInteger body = local + sizeof(header) + nameLength;
        if (!fits(body, compressed, start)) return bad(error);
        [entries addObject:@{@"name":name, @"local":@(local), @"offset":@(body), @"compressed":@(compressed), @"plain":@(plain), @"method":@(method), @"crc":@(crc)}];
        cursor += sizeof(central) + nameLength;
    }
    if (cursor != end) return bad(error);
    NSArray *ordered = [entries sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *c) { return [a[@"local"] compare:c[@"local"]]; }];
    NSUInteger next = 0;
    for (NSDictionary *entry in ordered) {
        if ([entry[@"local"] unsignedIntegerValue] != next) return bad(error);
        next = [entry[@"offset"] unsignedIntegerValue] + [entry[@"compressed"] unsignedIntegerValue];
    }
    if (next != start) return bad(error);
    NSError *entryError = nil;
    for (NSDictionary *entry in entries) {
      BOOL accepted = NO;
      @autoreleasepool {
        NSUInteger plain = [entry[@"plain"] unsignedIntegerValue], compressed = [entry[@"compressed"] unsignedIntegerValue], offset = [entry[@"offset"] unsignedIntegerValue];
        NSMutableData *outputData = [NSMutableData dataWithLength:plain];
        BOOL ok = YES;
        if (![entry[@"method"] unsignedIntegerValue]) {
            ok = compressed == plain && readAt(fd, offset, outputData.mutableBytes, plain);
        } else {
            NSMutableData *input = [NSMutableData dataWithLength:compressed];
            z_stream stream = {0};
            stream.next_in = input.mutableBytes; stream.avail_in = (uInt)compressed;
            stream.next_out = outputData.mutableBytes; stream.avail_out = (uInt)plain;
            if (!readAt(fd, offset, stream.next_in, compressed) || inflateInit2(&stream, -MAX_WBITS) != Z_OK) ok = NO;
            else {
                int result = inflate(&stream, Z_FINISH);
                ok = result == Z_STREAM_END && stream.total_in == compressed && stream.total_out == plain;
                inflateEnd(&stream);
            }
        }
        if (!ok || (uint32_t)crc32(0, outputData.bytes, (uInt)plain) != [entry[@"crc"] unsignedIntValue]) bad(&entryError);
        else accepted = consume(entry[@"name"], outputData);
      }
      // Retain the failure across the per-entry pool before writing to the caller's
      // autoreleasing out parameter. Otherwise a corrupt later entry can dangle it.
      if (!accepted) { if (entryError && error) *error = entryError; return NO; }
    }
    return YES;
}
BOOL SGTranslationReadTransfer(NSURL *url, BOOL (^consume)(NSString *, NSData *), NSError **error) {
    BOOL record = [url.pathExtension.lowercaseString isEqual:@"json"];
    NSUInteger limit = record ? SGTranslationRecordBytes : SGTranslationTransferBytes;
    if (!url.isFileURL) return bad(error);
    int fd = open(url.fileSystemRepresentation, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return bad(error);
    struct stat st;
    BOOL ok;
    if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0 || (uint64_t)st.st_size > limit) {
        ok = bad(error);
    } else {
        NSUInteger size = (NSUInteger)st.st_size;
        if (record) {
            NSMutableData *data = [NSMutableData dataWithLength:size];
            ok = readAt(fd, 0, data.mutableBytes, size) ? consume(@"record.json", data) : bad(error);
        } else ok = readArchive(fd, size, consume, error);
        if (ok && (fstat(fd, &st) != 0 || st.st_size != (off_t)size)) ok = bad(error);
    }
    close(fd);
    return ok;
}
