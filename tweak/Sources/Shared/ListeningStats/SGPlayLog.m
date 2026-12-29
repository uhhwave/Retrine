// SGPlayLog.h says what the log holds and why it is a text file.
#include <stdio.h>
#include <time.h>
#include <errno.h>
#include <compression.h>
#include <dlfcn.h>
#include <copyfile.h>
#include <sys/clonefile.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <stdatomic.h>
#include <TargetConditionals.h>
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#endif
#import "Core/SGLocalize.h"
#import "SGPlayLog.h"

NSNotificationName const SGPlayLogDidChangeNotification = @"SGPlayLogDidChange";
NSNotificationName const SGPlayLogDidEraseNotification = @"SGPlayLogDidErase";

@implementation SGPlay
@end

@implementation SGStatEntry
@end

@implementation SGStats
@end
@implementation SGListeningStreaks
@end
@implementation SGStatBucket
@end
@implementation SGHistoryImport
@end

static const NSUInteger SGHistoryFileLimit = 64 * 1024 * 1024;
static const NSUInteger SGHistoryTotalLimit = 256 * 1024 * 1024;
static const NSUInteger SGHistoryPlayLimit = 1000000;
// Per play, not per account. Even a multi-day listening session fits a signed 32-bit millisecond field.
static const int64_t SGHistoryMaxMs = INT32_MAX;
static const NSUInteger SGHistoryFieldLimit = 4096;

static BOOL historyInteger(id value, int64_t *out) {
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    const char *text = [value stringValue].UTF8String;
    char *tail;
    errno = 0;
    long long number = strtoll(text, &tail, 10);
    if (errno || tail == text || *tail) return NO;
    *out = number;
    return YES;
}

static NSString *lineOf(SGPlay *play, BOOL persistSource);

static void markOccurrence(SGPlay *play, NSCountedSet *rows, NSString *identity) {
    play.occurrence = [rows countForObject:identity];
    [rows addObject:identity];
}

static NSArray<SGPlay *> *localHistory(NSDictionary *root) {
    int64_t version;
    // Backups already exported under the old name keep exact-row import semantics.
    if ((![root[@"format"] isEqual:@"retrine.listening-history"] && ![root[@"format"] isEqual:@"vitrine.listening-history"]) ||
        !historyInteger(root[@"version"], &version) || version != 1 ||
        ![root[@"plays"] isKindOfClass:NSArray.class] || [root[@"plays"] count] > SGHistoryPlayLimit) return nil;
    NSMutableArray *plays = [NSMutableArray array];
    NSCountedSet *rows = [NSCountedSet new];
    for (id row in root[@"plays"]) @autoreleasepool {
        int64_t end, ms;
        if (![row isKindOfClass:NSDictionary.class] || !historyInteger(row[@"end"], &end) ||
            !historyInteger(row[@"ms"], &ms) || ms < 0 || ms > SGHistoryMaxMs ||
            end < -62135596800LL || end > 253402300799LL) return nil;
        for (NSString *key in @[@"uri", @"title", @"artist", @"album"])
            if (![row[key] isKindOfClass:NSString.class] || [row[key] length] > SGHistoryFieldLimit) return nil;
        SGPlay *p = [SGPlay new];
        p.end = end; p.ms = ms; p.uri = row[@"uri"]; p.title = row[@"title"];
        p.artist = row[@"artist"]; p.album = row[@"album"]; p.exactImport = YES;
        markOccurrence(p, rows, lineOf(p, NO));
        [plays addObject:p];
    }
    return plays;
}

static BOOL exportHistoryJSON(NSArray<SGPlay *> *plays, NSMutableData *buffer, NSFileHandle *file, NSError **error) {
    if (plays.count > SGHistoryPlayLimit) {
        if (error) *error = [NSError errorWithDomain:@"RetrineHistory" code:1 userInfo:@{NSLocalizedDescriptionKey:
            SGL(@"settings.stats.error.export_play_limit", @"History exceeds the one-million-play export limit. Your history on this phone is unchanged.")}];
        return NO;
    }
    __block NSUInteger remaining = SGHistoryFileLimit;
    __block NSError *failure;
    BOOL (^emit)(const void *, NSUInteger) = ^BOOL(const void *bytes, NSUInteger length) {
        if (length > remaining) {
            failure = [NSError errorWithDomain:@"RetrineHistory" code:2 userInfo:@{NSLocalizedDescriptionKey:
                SGL(@"settings.stats.error.export_size_limit", @"History exceeds the 64 MiB JSON export limit. Your history on this phone is unchanged.")}];
            return NO;
        }
        remaining -= length;
        [buffer appendBytes:bytes length:length];
        if (file && buffer.length >= 65536) {
            if (![file writeData:buffer error:&failure]) return NO;
            buffer.length = 0;
        }
        return YES;
    };
    const char prefix[] = "{\"format\":\"retrine.listening-history\",\"version\":1,\"plays\":[";
    emit(prefix, sizeof(prefix) - 1);
    NSArray *keys = @[@",\"uri\":\"", @",\"title\":\"", @",\"artist\":\"", @",\"album\":\""];
    for (NSUInteger i = 0; i < plays.count && !failure; i++) @autoreleasepool {
        SGPlay *p = plays[i];
        NSString *numbers = [NSString stringWithFormat:@"%s{\"end\":%lld,\"ms\":%lld", i ? "," : "", p.end, p.ms];
        if (!emit(numbers.UTF8String, numbers.length)) break;
        NSArray *fields = @[p.uri ?: @"", p.title ?: @"", p.artist ?: @"", p.album ?: @""];
        for (NSUInteger j = 0; j < fields.count; j++) {
            NSString *key = keys[j], *text = fields[j];
            if (!emit(key.UTF8String, key.length)) break;
            // Bound even a single oversized legacy TSV field without splitting a surrogate pair.
            for (NSUInteger start = 0; start < text.length;) @autoreleasepool {
                NSUInteger end = MIN(start + SGHistoryFieldLimit, text.length);
                if (end < text.length && CFStringIsSurrogateHighCharacter([text characterAtIndex:end - 1])) end--;
                NSString *part = [text substringWithRange:NSMakeRange(start, end - start)];
                NSData *json = [NSJSONSerialization dataWithJSONObject:part options:NSJSONWritingFragmentsAllowed error:&failure];
                if (!json || !emit((const char *)json.bytes + 1, json.length - 2)) break;
                start = end;
            }
            if (failure || !emit("\"", 1)) break;
        }
        if (!failure) emit("}", 1);
    }
    if (!failure && emit("]}", 2) && file && buffer.length) [file writeData:buffer error:&failure];
    if (failure && error) *error = failure;
    return !failure;
}

NSData *SGHistoryJSON(NSArray<SGPlay *> *plays, NSError **error) {
    NSMutableData *data = [NSMutableData data];
    return exportHistoryJSON(plays, data, nil, error) ? data : nil;
}

BOOL SGWriteHistoryJSON(NSArray<SGPlay *> *plays, NSURL *url, NSError **error) {
    int fd = open(url.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (fd < 0) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
        return NO;
    }
    NSFileHandle *file = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    BOOL saved = exportHistoryJSON(plays, [NSMutableData data], file, error);
    if (![file closeAndReturnError:saved ? error : nil]) saved = NO;
    if (!saved) unlink(url.fileSystemRepresentation);
    return saved;
}

BOOL SGPlayCounts(double listened, double duration) {
    return listened * 1000 >= SGPlayMinimumMs || (duration > 0 && listened >= duration / 2);
}

@implementation SGPlayClock {
    BOOL _playing;
    NSTimeInterval _since;
}
- (void)setPlaying:(BOOL)playing elapsed:(NSTimeInterval)elapsedSeconds at:(NSTimeInterval)unixSeconds {
    if (_playing) {
        NSTimeInterval elapsed = elapsedSeconds - _since;
        // A suspended player can go hours without another report.
        NSTimeInterval heard = _secondsPerPlay > 0 ? MIN(elapsed, _secondsPerPlay) : elapsed;
        _listenedSeconds += heard;
        _endedAt = unixSeconds - (elapsed - heard);
    }
    _playing = playing;
    _since = elapsedSeconds;
}
@end

static NSString *stringIn(id value) {
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

// Days from 1970 to the first of the month, `month` from 0 and past 11 for a later year.
static int64_t daysTo(int64_t year, int64_t month) {
    year += month / 12;
    month %= 12;
    // Counted in years that begin in March, so that a leap day is a year's last.
    int64_t from = month < 2 ? year - 1 : year, era = (from >= 0 ? from : from - 399) / 400, of = from - era * 400;
    return era * 146097 + of * 365 + of / 4 - of / 100 + (153 * ((month + 10) % 12) + 2) / 5 - 719468;
}

// Both shapes are UTC. Arithmetic rather than NSDateFormatter or timegm: an extended export runs to 100k
// rows and more. The formatter costs microseconds a row, and timegm was half of reading a file.
static int64_t timeIn(NSString *text, BOOL seconds) {
    const char *shape = seconds ? "dddd-dd-ddTdd:dd:ddZ" : "dddd-dd-dd dd:dd";
    if (text.length != strlen(shape)) return 0;
    const char *c = text.UTF8String;
    for (NSUInteger i = 0; shape[i]; i++)
        if (shape[i] == 'd' ? (c[i] < '0' || c[i] > '9') : c[i] != shape[i]) return 0;
    int64_t year = (c[0] - '0') * 1000 + (c[1] - '0') * 100 + (c[2] - '0') * 10 + (c[3] - '0');
    int64_t mon = (c[5] - '0') * 10 + (c[6] - '0');
    int64_t mday = (c[8] - '0') * 10 + (c[9] - '0');
    int64_t hour = (c[11] - '0') * 10 + (c[12] - '0');
    int64_t min = (c[14] - '0') * 10 + (c[15] - '0');
    int64_t sec = seconds ? (c[17] - '0') * 10 + (c[18] - '0') : 0;
    if (mon < 1 || mon > 12 || mday < 1 || mday > 31 || hour > 23 || min > 59 || sec > 59) return 0;
    int64_t monthStart = daysTo(year, mon - 1);
    if (mday > daysTo(year, mon) - monthStart) return 0;
    return ((monthStart + mday - 1) * 24 + hour) * 3600 + min * 60 + sec;
}

// ponytail: the export has no track lengths, so an imported play counts from 30 s only; a full play of
// a track under 30 s is left out. The extended rows' reason_end could tell a finished track apart.
static SGPlay *playFrom(NSDictionary *row) {
    NSString *title, *artist, *album = @"", *uri = @"";
    int64_t end, ms;
    if (row[@"ts"]) {
        title = stringIn(row[@"master_metadata_track_name"]);
        artist = stringIn(row[@"master_metadata_album_artist_name"]);
        album = stringIn(row[@"master_metadata_album_album_name"]) ?: @"";
        uri = stringIn(row[@"spotify_track_uri"]) ?: @"";
        end = stringIn(row[@"ts"]) ? timeIn(row[@"ts"], YES) : 0;
        if (!historyInteger(row[@"ms_played"], &ms)) return nil;
    } else {
        title = stringIn(row[@"trackName"]);
        artist = stringIn(row[@"artistName"]);
        end = stringIn(row[@"endTime"]) ? timeIn(row[@"endTime"], NO) : 0;
        if (!historyInteger(row[@"msPlayed"], &ms)) return nil;
    }
    if (!title || !artist || end <= 0 || ms < SGPlayMinimumMs || ms > SGHistoryMaxMs ||
        title.length > SGHistoryFieldLimit || artist.length > SGHistoryFieldLimit ||
        album.length > SGHistoryFieldLimit || uri.length > SGHistoryFieldLimit) return nil;
    SGPlay *play = [SGPlay new];
    play.extendedImport = row[@"ts"] != nil;
    play.fromSpotify = YES;
    play.end = end;
    play.ms = ms;
    play.uri = uri;
    play.title = title;
    play.artist = artist;
    play.album = album;
    return play;
}

NSArray<SGPlay *> *SGPlaysFromExport(NSData *json) {
    if (json.length > SGHistoryFileLimit) return nil;
    id rows = json ? [NSJSONSerialization JSONObjectWithData:json options:0 error:nil] : nil;
    if ([rows isKindOfClass:NSDictionary.class]) return localHistory(rows);
    if (![rows isKindOfClass:NSArray.class]) return nil;
    if ([rows count] > SGHistoryPlayLimit) return nil;
    NSMutableArray<SGPlay *> *plays = [NSMutableArray array];
    BOOL known = NO;
    NSCountedSet *minutes = [NSCountedSet new];
    for (NSDictionary *row in rows) {
        if (![row isKindOfClass:NSDictionary.class]) continue;
        // Podcast files of either shape have their own keys, and the extended one's music rows have
        // ts and ms_played, so the keys say what a file is whatever it was renamed to.
        if (!(row[@"ts"] && row[@"ms_played"]) && !(row[@"endTime"] && row[@"msPlayed"])) continue;
        known = YES;
        SGPlay *play = playFrom(row);
        if (play && !play.extendedImport) {
            NSString *stamp = [NSString stringWithFormat:@"%lld\t%lld\t%@", play.end, play.ms, SGTrackKey(play)];
            markOccurrence(play, minutes, stamp);
        }
        if (play) [plays addObject:play];
    }
    return known || [rows count] == 0 ? plays : nil;
}

#pragma mark - zip

static uint32_t le(const uint8_t *p, int bytes) {
    uint32_t v = 0;
    for (int i = bytes - 1; i >= 0; i--) v = v << 8 | p[i];
    return v;
}

// A declared ZIP size is not trustworthy. Give the system decoder a fixed output buffer, with one
// extra byte to detect an understated size; NSData's unbounded decompressor can allocate far more.
// Resolve from the system library so Foundation-only harnesses need no extra linker flags.
static NSData *inflateHistory(const uint8_t *bytes, size_t packed, size_t length) {
    static size_t (*decode)(uint8_t *, size_t, const uint8_t *, size_t, void *, compression_algorithm);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *library = dlopen("/usr/lib/libcompression.dylib", RTLD_LOCAL | RTLD_LAZY);
        if (library) decode = dlsym(library, "compression_decode_buffer");
    });
    if (!decode) return nil;
    void *out = malloc(length + 1);
    if (!out) return nil;
    size_t written = decode(out, length + 1, bytes, packed, NULL, COMPRESSION_ZLIB);
    if (written != length) { free(out); return nil; }
    return [NSData dataWithBytesNoCopy:out length:length freeWhenDone:YES];
}

// The central directory names each entry and where it starts; stored and raw DEFLATE entries are read.
// ponytail: no ZIP64, so a zip over 4 GB or 65535 entries reads as empty; an export is far smaller.
static void visitHistoryJSON(NSData *zip, NSUInteger *skipped, NSUInteger expandedLimit,
                             NSUInteger *expandedConsumed, void (^visit)(NSData *)) {
    const uint8_t *b = zip.bytes;
    size_t size = zip.length;
    expandedLimit = MIN(expandedLimit, SGHistoryTotalLimit);
    if (size < 22 || size > SGHistoryTotalLimit || !expandedLimit) return;
    NSUInteger expanded = 0, jsonCount = 0;
    size_t eocd = SIZE_MAX;
    size_t floor = size > 22 + 0xFFFF ? size - 22 - 0xFFFF : 0;
    for (size_t i = size - 22; ; i--) {
        if (le(b + i, 4) == 0x06054b50) { eocd = i; break; }
        if (i == floor) break;
    }
    if (eocd == SIZE_MAX) return;
    uint32_t count = le(b + eocd + 10, 2);
    size_t at = le(b + eocd + 16, 4);
    for (uint32_t n = 0; n < count; n++) @autoreleasepool {
        if (n >= 10000) { if (skipped) (*skipped)++; break; }
        if (at + 46 > size || le(b + at, 4) != 0x02014b50) break;
        uint32_t method = le(b + at + 10, 2), packed = le(b + at + 20, 4), length = le(b + at + 24, 4);
        uint32_t nameLength = le(b + at + 28, 2), extra = le(b + at + 30, 2), comment = le(b + at + 32, 2);
        size_t local = le(b + at + 42, 4);
        if (at + 46 + nameLength > size) break;
        NSString *name = [[NSString alloc] initWithBytes:b + at + 46 length:nameLength encoding:NSUTF8StringEncoding];
        at += 46 + nameLength + extra + comment;

        BOOL json = [name.lowercaseString hasSuffix:@".json"];
        for (NSString *component in name.pathComponents)
            if ([component hasPrefix:@"."] || [component isEqualToString:@"__MACOSX"]) json = NO;
        if (!json) continue;
        if (++jsonCount > 1000) { if (skipped) (*skipped)++; continue; }
        if (local + 30 > size || le(b + local, 4) != 0x04034b50) { if (skipped) (*skipped)++; continue; }
        size_t data = local + 30 + le(b + local + 26, 2) + le(b + local + 28, 2);
        if (data + packed > size || length > SGHistoryFileLimit || length > expandedLimit - expanded) {
            if (skipped) (*skipped)++;
            continue;
        }
        expanded += length; // Failed decoding consumes the budget too.
        if (method == 0 && packed == length) {
            visit([zip subdataWithRange:NSMakeRange(data, packed)]);
        } else if (method == 8 && length) {
            NSData *out = inflateHistory(b + data, packed, length);
            if (out.length == length) visit(out);
            else if (skipped) (*skipped)++;
        } else if (skipped) (*skipped)++;
    }
    if (expandedConsumed) *expandedConsumed = expanded;
}

NSArray<NSData *> *SGJSONFilesInZip(NSData *zip) {
    NSMutableArray *files = [NSMutableArray array];
    visitHistoryJSON(zip, NULL, SGHistoryTotalLimit, NULL, ^(NSData *json) { [files addObject:json]; });
    return files;
}

#pragma mark - selected files and folders

SGHistoryImport *SGReadHistoryURLs(NSArray<NSURL *> *urls) {
    SGHistoryImport *result = [SGHistoryImport new];
    NSMutableArray *plays = [NSMutableArray array];
    __block NSUInteger visited = 0, files = 0, inputBytes = 0, jsonBytes = 0;
    NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey, NSURLIsHiddenKey,
                      NSURLIsPackageKey, NSURLFileSizeKey];
    void (^readFile)(NSURL *) = ^(NSURL *url) { @autoreleasepool {
        NSString *ext = url.pathExtension.lowercaseString;
        if (![@[@"json", @"zip"] containsObject:ext]) return;
        if (++files > 1000) { result.skipped++; return; }
        NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
        NSError *error;
        [coordinator coordinateReadingItemAtURL:url options:NSFileCoordinatorReadingWithoutChanges error:&error byAccessor:^(NSURL *reading) {
            NSUInteger limit = [ext isEqualToString:@"zip"] ? SGHistoryTotalLimit : SGHistoryFileLimit;
            int fd = open(reading.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
            if (fd < 0) { result.skipped++; return; }
            struct stat st;
            if (fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_size <= 0 ||
                (uint64_t)st.st_size > MIN(limit, SGHistoryTotalLimit - inputBytes)) {
                close(fd); result.skipped++; return;
            }
            NSUInteger size = (NSUInteger)st.st_size;
            inputBytes += size;
            // Read at most the budget even if a provider changes the file after the size check.
            NSFileHandle *handle = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
            NSData *data = [handle readDataUpToLength:size + 1 error:nil];
            [handle closeAndReturnError:nil];
            if (!data || data.length > size) { result.skipped++; return; }
            NSUInteger zipSkipped = 0, zipExpanded = 0;
            NSUInteger remaining = SGHistoryTotalLimit - jsonBytes;
            __block BOOL sawJSON = NO;
            void (^consume)(NSData *) = ^(NSData *json) {
                sawJSON = YES;
                if (result.files >= 1000) { result.skipped++; return; }
                NSArray *found = SGPlaysFromExport(json);
                if (!found || found.count > SGHistoryPlayLimit - plays.count) { result.skipped++; return; }
                result.files++;
                [plays addObjectsFromArray:found];
            };
            if ([ext isEqualToString:@"zip"]) {
                visitHistoryJSON(data, &zipSkipped, remaining, &zipExpanded, consume);
                jsonBytes += zipExpanded; // Failed entries consume the shared decode budget too.
                result.skipped += zipSkipped + !sawJSON;
            } else if (data.length <= remaining) {
                jsonBytes += data.length;
                consume(data);
            } else result.skipped++;
        }];
        if (error) result.skipped++;
    }};
    for (NSURL *url in urls) {
        if (++visited > 10000) { result.skipped++; break; }
        if (!url.isFileURL) { result.skipped++; continue; }
        BOOL scoped = [url startAccessingSecurityScopedResource];
        @try {
            NSDictionary *values = [url resourceValuesForKeys:keys error:nil];
            if (!values || [values[NSURLIsSymbolicLinkKey] boolValue] || [values[NSURLIsHiddenKey] boolValue] ||
                [values[NSURLIsPackageKey] boolValue]) { result.skipped++; continue; }
            if (![values[NSURLIsDirectoryKey] boolValue]) { readFile(url); continue; }
            NSString *root = [url.URLByResolvingSymlinksInPath.path stringByAppendingString:@"/"];
            NSDirectoryEnumerator *enumerator = [NSFileManager.defaultManager enumeratorAtURL:url includingPropertiesForKeys:keys
                options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsPackageDescendants
                errorHandler:^BOOL(NSURL *failed, NSError *error) { result.skipped++; return YES; }];
            for (NSURL *child in enumerator) {
                if (++visited > 10000) { result.skipped++; break; }
                NSDictionary *v = [child resourceValuesForKeys:keys error:nil];
                if (!v || [v[NSURLIsSymbolicLinkKey] boolValue] || [v[NSURLIsPackageKey] boolValue] ||
                    [child.lastPathComponent isEqualToString:@"__MACOSX"] ||
                    ![child.URLByResolvingSymlinksInPath.path hasPrefix:root] || enumerator.level > 8) {
                    [enumerator skipDescendants]; result.skipped++; continue;
                }
                if (![v[NSURLIsDirectoryKey] boolValue] && [child.pathExtension.lowercaseString isEqualToString:@"json"]) readFile(child);
            }
        } @finally {
            if (scoped) [url stopAccessingSecurityScopedResource];
        }
    }
    result.plays = plays;
    return result;
}

#pragma mark - the log

static NSString *field(NSString *text) {
    if (!text) return @"";
    static NSCharacterSet *tabsAndLines;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ tabsAndLines = [NSCharacterSet characterSetWithCharactersInString:@"\t\r\n"]; });
    if ([text rangeOfCharacterFromSet:tabsAndLines].location == NSNotFound) return text;
    NSArray *parts = [text componentsSeparatedByCharactersInSet:tabsAndLines];
    return [parts componentsJoinedByString:@" "];
}

static void appendLine(NSMutableString *lines, SGPlay *play, BOOL persistSource) {
    char numbers[48];
    snprintf(numbers, sizeof numbers, "%lld\t%lld", play.end, play.ms);
    [lines appendString:@(numbers)];
    NSString *fields[4] = {play.uri ?: @"", play.title ?: @"", play.artist ?: @"", play.album ?: @""};
    for (int i = 0; i < 4; i++) {
        [lines appendString:@"\t"];
        [lines appendString:field(fields[i])];
    }
    [lines appendString:persistSource && play.fromSpotify ? @"\tspotify\n" : @"\n"];
}

static NSString *lineOf(SGPlay *play, BOOL persistSource) {
    NSMutableString *line = [NSMutableString stringWithCapacity:96];
    appendLine(line, play, persistSource);
    return line;
}

NSString *SGTrackKey(SGPlay *play) {
    return [NSString stringWithFormat:@"%@\x1f%@", play.title.lowercaseString, play.artist.lowercaseString];
}


#import "SGMappedHistory.inc"

NSArray<SGPlay *> *SGStatsSnapshot(NSArray<SGPlay *> *local, NSArray<SGPlay *> *other) {
    return other.count ? [[SGJournalSnapshot alloc] initWithBase:local tail:other] : local;
}

// The canonical, stage and segment names belong to the writer. Never map any of
// their inodes: rename is harmless, but ftruncate on an open inode is not.
static NSData *privateHistoryData(NSString *path, NSError **error) {
    NSString *private = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    int source = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    int failure = source < 0 ? errno : 0;
    struct stat st;
    if (!failure && fstat(source, &st)) failure = errno;
    if (!failure && !S_ISREG(st.st_mode)) failure = EINVAL;
    if (!failure && fclonefileat(source, AT_FDCWD, private.fileSystemRepresentation, 0)) {
        // Cross-volume or unsupported filesystem: copy the opened file, never reopen its name.
        int destination = open(private.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
        if (destination < 0) failure = errno;
        else {
            if (fcopyfile(source, destination, NULL, COPYFILE_DATA)) failure = errno;
            if (close(destination) && !failure) failure = errno;
            if (failure) unlink(private.fileSystemRepresentation);
        }
    }
    if (source >= 0) close(source);
    if (failure) {
        *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:failure userInfo:@{NSFilePathErrorKey:path}];
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfFile:private options:NSDataReadingMappedAlways error:error];
    unlink(private.fileSystemRepresentation);
    return data;
}

@implementation SGPlayLog {
    NSString *_path;
    dispatch_queue_t _io, _writer;
    Class _journalLock; // only journal append/rotation, erase, and the atomic commit; never bulk work
    BOOL _journalPrepared;
    _Atomic(NSUInteger) _generation;
    NSUInteger _workerGeneration;
    NSUInteger _appliedGeneration; // recorder queue: advances only after erase has run
    NSError *_eraseError; // paired with _appliedGeneration until the next erase
    NSError *_writerError; // recorder queue only
    // IO queue only.
    SGMappedHistory *_plays;
    struct stat _canonical;
    NSMutableSet<NSString *> *_folded; // just the journal IDs since last publication
    BOOL _ready;
    NSError *_loadError;
    // Main only. Records not yet included in an IO snapshot are overlaid when it is published.
    SGMappedHistory *_visible;
    NSMutableArray<SGPlay *> *_tail;
    NSMutableArray<NSDictionary *> *_pending;
    BOOL _foldQueued;
    NSError *_publishedError;
    NSUInteger _playsGeneration;
}

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) {
        _path = [path copy];
        // A restore is a merge, not a separate file installer. Serialize bulk
        // work even across independently opened logs: recovery must not clean
        // another import's stage while its writer is preparing the commit.
        static dispatch_queue_t canonicalIO;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ canonicalIO = dispatch_queue_create("spotifyglass.history.io", DISPATCH_QUEUE_SERIAL); });
        _io = canonicalIO;
        _writer = dispatch_queue_create("spotifyglass.history.recorder", DISPATCH_QUEUE_SERIAL);
        _journalLock = SGPlayLog.class; // shared by every canonical commit and erase
        _workerGeneration = NSUIntegerMax;
        _tail = [NSMutableArray array];
        _pending = [NSMutableArray array];
#if TARGET_OS_IOS
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(dropDecodedPages:)
            name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
#endif
        dispatch_async(_io, ^{
            [self load];
            [self publishWithCompletion:nil announce:NO];
        });
    }
    return self;
}

static NSError *historyPOSIXError(int code, NSString *path) {
    return [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:@{NSFilePathErrorKey: path}];
}

// Acquired on main before enqueueing, released on main after acknowledgement or expiration.
// UIKit gives in-flight journal writes time to finish when Spotify enters the background.
static dispatch_block_t beginHistoryWriteTask(void) {
#if TARGET_OS_IOS
    UIApplication *app = UIApplication.sharedApplication;
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    dispatch_block_t finish = ^{
        if (task != UIBackgroundTaskInvalid) {
            [app endBackgroundTask:task];
            task = UIBackgroundTaskInvalid;
        }
    };
    task = [app beginBackgroundTaskWithExpirationHandler:finish];
    return finish;
#else
    return ^{};
#endif
}

// Restrict cleanup to this writer's exact names, including its former bare-UUID staging names.
// Segment ordinals preserve record order across repeated interruptions, independent of wall-clock changes.
typedef NS_ENUM(NSUInteger, SGHistoryFileKind) { SGHistoryOther, SGHistoryStage, SGHistorySegment, SGHistoryActive };
static SGHistoryFileKind historyFileKind(NSString *suffix) {
    if ([suffix isEqual:@"journal"]) return SGHistoryActive;
    NSString *uuid = [suffix hasPrefix:@"stage."] ? [suffix substringFromIndex:6] : suffix;
    if ([[NSUUID alloc] initWithUUIDString:uuid]) return SGHistoryStage;
    if (![suffix hasPrefix:@"journal."]) return SGHistoryOther;
    NSString *ordinal = [suffix substringFromIndex:8];
    if (ordinal.length != 20) return SGHistoryOther;
    for (NSUInteger i = 0; i < ordinal.length; i++) {
        unichar c = [ordinal characterAtIndex:i];
        if (c < '0' || c > '9') return SGHistoryOther;
    }
    return SGHistorySegment;
}

- (NSArray<NSString *> *)ownedFilesOfKind:(SGHistoryFileKind)kind error:(NSError **)error {
    NSString *parent = _path.stringByDeletingLastPathComponent;
    NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:parent error:error];
    if (!names) {
        struct stat directory;
        if (lstat(parent.fileSystemRepresentation, &directory) && errno == ENOENT) {
            *error = nil;
            return @[];
        }
        return nil;
    }
    NSString *prefix = [_path.lastPathComponent stringByAppendingString:@"."];
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *name in names) {
        if (![name hasPrefix:prefix]) continue;
        SGHistoryFileKind actual = historyFileKind([name substringFromIndex:prefix.length]);
        if (actual != SGHistoryOther && (!kind || kind == actual))
            [found addObject:[parent stringByAppendingPathComponent:name]];
    }
    return [found sortedArrayUsingSelector:@selector(compare:)];
}

- (void)dropDecodedPages:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{ [self->_visible dropPages]; });
}

- (NSArray<SGPlay *> *)plays {
    if (_tail.count) return [[SGJournalSnapshot alloc] initWithBase:_visible tail:_tail];
    if (_visible) return _visible;
    return @[];
}
- (NSError *)loadError { return _publishedError; }
- (NSUInteger)playsGeneration { return _playsGeneration; }
- (NSArray<SGPlay *> *)playsFromIndex:(NSUInteger)index {
    if (index >= _visible.count)
        return [_tail subarrayWithRange:NSMakeRange(index - _visible.count, _visible.count + _tail.count - index)];
    if (!index) return self.plays;
    return [[SGHistorySuffix alloc] initWithSnapshot:self.plays start:index];
}

- (BOOL)drainForTermination {
    dispatch_semaphore_t drained = dispatch_semaphore_create(0);
    __block BOOL saved = NO;
    dispatch_async(_writer, ^{
        saved = self->_writerError == nil;
        dispatch_semaphore_signal(drained);
    });
    // Termination cannot wait for main-queue acknowledgements or a bulk import.
    const int64_t terminationBudgetNanoseconds = NSEC_PER_SEC;
    return dispatch_semaphore_wait(drained, dispatch_time(DISPATCH_TIME_NOW, terminationBudgetNanoseconds)) == 0 && saved;
}

- (void)finishPendingWritesWithCompletion:(void (^)(NSError *))completion {
    dispatch_async(_writer, ^{
        NSError *error = self->_writerError;
        dispatch_async(dispatch_get_main_queue(), ^{ completion(error); });
    });
}

- (void)publishWithCompletion:(dispatch_block_t)completion announce:(BOOL)announce {
    SGMappedHistory *snapshot = _plays;
    NSSet *included = _folded;
    _folded = [NSMutableSet set];
    NSError *error = _loadError;
    NSUInteger generation = _workerGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (generation == self->_generation) {
            self->_publishedError = error;
            self->_visible = snapshot;
            [self->_tail removeAllObjects];
            self->_playsGeneration++;
            NSMutableArray *pending = [NSMutableArray array];
            for (NSDictionary *row in self->_pending) {
                if ([included containsObject:row[@"id"]]) continue;
                [pending addObject:row];
                [self->_tail addObject:row[@"play"]];
            }
            self->_pending = pending;
            if (announce) [self changed];
        }
        if (completion) completion();
    });
}

- (void)loadWithCompletion:(void (^)(void))completion {
    dispatch_async(_io, ^{
        BOOL ready = self->_ready;
        NSUInteger generation = self->_workerGeneration;
        [self load];
        if (!ready || generation != self->_workerGeneration) {
            [self publishWithCompletion:completion announce:NO];
        } else if (completion) {
            // load's writer barrier orders completed record acknowledgements before this callback.
            // An already-loaded history has no replacement to publish or copy.
            dispatch_async(dispatch_get_main_queue(), completion);
        }
    });
}

// Bulk imports and startup journal folding only. A per-play record never clones the history.
static int historyStamp(NSString *path, struct stat *stamp) {
    if (!lstat(path.fileSystemRepresentation, stamp)) return 0;
    if (errno != ENOENT) return errno;
    memset(stamp, 0, sizeof(*stamp));
    return 0;
}

static BOOL sameHistory(struct stat a, struct stat b) {
    return a.st_dev == b.st_dev && a.st_ino == b.st_ino && a.st_size == b.st_size &&
        a.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec && a.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec &&
        a.st_ctimespec.tv_sec == b.st_ctimespec.tv_sec && a.st_ctimespec.tv_nsec == b.st_ctimespec.tv_nsec;
}

- (BOOL)refreshCanonical:(NSError **)error {
    struct stat before, after;
    int failure = historyStamp(_path, &before);
    if (failure) { *error = historyPOSIXError(failure, _path); return NO; }
    if (_plays && sameHistory(before, _canonical)) return YES;
    NSData *data = before.st_mode ? privateHistoryData(_path, error) : [NSData data];
    if (!data) return NO;
    failure = historyStamp(_path, &after);
    if (failure || !sameHistory(before, after)) { *error = historyPOSIXError(failure ?: EAGAIN, _path); return NO; }
    SGMappedHistory *snapshot = [[SGMappedHistory alloc] initWithData:data];
    if (!snapshot) { *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil]; return NO; }
    _plays = snapshot;
    _canonical = after;
    return YES;
}

- (BOOL)canonicalUnchanged:(NSError **)error {
    struct stat now;
    int failure = historyStamp(_path, &now);
    if (!failure && sameHistory(now, _canonical)) return YES;
    *error = historyPOSIXError(failure ?: EAGAIN, _path);
    return NO;
}

- (BOOL)append:(NSArray<SGPlay *> *)plays journalRows:(NSString *)rows error:(NSError **)error {
    if (![self canonicalUnchanged:error]) return NO;
    if (!plays.count && !rows.length) return YES;
    NSFileManager *files = NSFileManager.defaultManager;
    if (![files createDirectoryAtPath:_path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    NSString *temporary = [_path stringByAppendingFormat:@".stage.%@", NSUUID.UUID.UUIDString];
    int failure = 0, source = -1, destination = -1;
    @synchronized (_journalLock) {
        if (_generation != _workerGeneration) failure = ECANCELED;
        else {
            source = open(_path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
            if (source < 0 && errno != ENOENT) failure = errno;
            struct stat opened = {0};
            if (!failure && source >= 0 && fstat(source, &opened)) failure = errno;
            if (!failure && !sameHistory(opened, _canonical)) failure = EAGAIN;
            if (!failure) {
                destination = open(temporary.fileSystemRepresentation, O_CREAT | O_EXCL | O_RDWR, 0600);
                if (destination < 0) failure = errno;
            }
        }
    }
    // Use open descriptors so erase can unlink a writer's stage even while it is copying.
    // The writer cannot recreate the old pathname after that privacy boundary.
    if (!failure && source >= 0 && fcopyfile(source, destination, NULL, COPYFILE_ALL) != 0) failure = errno;
    if (!failure && source >= 0) {
        struct stat copied;
        if (fstat(source, &copied)) failure = errno;
        else if (!sameHistory(copied, _canonical)) failure = EAGAIN;
    }
    if (source >= 0 && close(source) != 0 && !failure) failure = errno;
    NSError *writeError;
    NSFileHandle *handle = destination < 0 ? nil : [[NSFileHandle alloc] initWithFileDescriptor:destination closeOnDealloc:YES];
    unsigned long long end = 0;
    BOOL written = !failure && handle && [handle seekToEndReturningOffset:&end error:&writeError];
    // Old versions appended directly and could leave an unterminated canonical row. Preserve
    // the old loader's interpretation of that row, but never join the first new row to it.
    if (written && end) {
        uint8_t last;
        ssize_t read = pread(destination, &last, 1, (off_t)end - 1);
        if (read != 1) { written = NO; writeError = historyPOSIXError(read < 0 ? errno : EIO, temporary); }
        else if (last != '\n') written = [handle writeData:[NSData dataWithBytes:"\n" length:1] error:&writeError];
    }
    if (written && rows.length) written = [handle writeData:[rows dataUsingEncoding:NSUTF8StringEncoding] error:&writeError];
    if (written && plays.count) {
        NSMutableString *batch = [NSMutableString stringWithCapacity:65536];
        for (SGPlay *play in plays) {
            appendLine(batch, play, YES);
            if (batch.length >= 65536) {
                @autoreleasepool {
                    written = [handle writeData:[batch dataUsingEncoding:NSUTF8StringEncoding] error:&writeError];
                }
                [batch setString:@""];
                if (!written) break;
            }
        }
        if (written && batch.length) {
            @autoreleasepool {
                written = [handle writeData:[batch dataUsingEncoding:NSUTF8StringEncoding] error:&writeError];
            }
        }
    }
    if (written) written = [handle synchronizeAndReturnError:&writeError];
    NSError *closeError;
    if (handle && ![handle closeAndReturnError:&closeError]) { written = NO; writeError = writeError ?: closeError; }
    SGMappedHistory *snapshot;
    if (written) {
        NSData *data = privateHistoryData(temporary, &writeError);
        snapshot = data ? [[SGMappedHistory alloc] initWithData:data] : nil;
        written = snapshot != nil;
        if (!written && !writeError) writeError = historyPOSIXError(EILSEQ, temporary);
    }
    if (written) {
        @synchronized (_journalLock) {
            struct stat staged;
            if (_generation != _workerGeneration) failure = ECANCELED;
            else if (![self canonicalUnchanged:&writeError]) failure = EAGAIN;
            else if (stat(temporary.fileSystemRepresentation, &staged)) failure = errno;
            else if (rename(temporary.fileSystemRepresentation, _path.fileSystemRepresentation) == 0) {
                _canonical = staged;
                _plays = snapshot;
                return YES;
            }
            else failure = errno;
        }
    }
    [files removeItemAtPath:temporary error:nil];
    if (error) *error = writeError ?: historyPOSIXError(failure, _path);
    return NO;
}

// Caller holds the journal lock. Before the first append, isolate any interrupted final row
// from the previous process so it cannot absorb a newly completed play.
- (NSArray<NSString *> *)rotateJournal:(NSError **)error {
    _journalPrepared = NO;
    NSArray *segments = [self ownedFilesOfKind:SGHistorySegment error:error];
    if (!segments) return nil;
    NSString *active = [_path stringByAppendingString:@".journal"];
    struct stat journal;
    if (lstat(active.fileSystemRepresentation, &journal)) {
        if (errno != ENOENT) { *error = historyPOSIXError(errno, active); return nil; }
    } else {
        unsigned long long last = segments.count ? strtoull([segments.lastObject pathExtension].UTF8String, NULL, 10) : 0;
        if (last == ULLONG_MAX) { *error = historyPOSIXError(EOVERFLOW, active); return nil; }
        NSString *rotated = [_path stringByAppendingFormat:@".journal.%020llu", last + 1];
        if (renamex_np(active.fileSystemRepresentation, rotated.fileSystemRepresentation, RENAME_EXCL)) {
            *error = historyPOSIXError(errno, active);
            return nil;
        }
        segments = [segments arrayByAddingObject:rotated];
    }
    _journalPrepared = YES;
    return segments;
}

// A complete journal row carries a recovery identity in column seven. The six-column legacy
// TSV still parses unchanged. Identity, not title/time matching, makes folding exactly-once
// even if a process dies after the canonical rename but before deleting the consumed segment.
- (BOOL)foldJournal:(NSError **)error {
    __block NSArray *segments;
    __block NSError *rotationError;
    // Only the bulk worker waits. Rotation is ordered after all previously enqueued appends
    // and their fsyncs; the recorder never waits for a bulk import.
    dispatch_sync(_writer, ^{
        @synchronized (self->_journalLock) {
            if (self->_generation != self->_workerGeneration) rotationError = historyPOSIXError(ECANCELED, self->_path);
            else segments = [self rotateJournal:&rotationError];
        }
    });
    if (rotationError) *error = rotationError;
    if (!segments) return NO;
    if (![self refreshCanonical:error]) return NO;
    NSMutableString *rows = [NSMutableString string];
    NSMutableSet *wanted = [NSMutableSet set];
    NSMutableArray<NSData *> *journals = [NSMutableArray array];
    for (NSString *segment in segments) {
        NSData *data = privateHistoryData(segment, error);
        if (!data) return NO;
        [journals addObject:data];
        NSUInteger cursor = 0;
        BOOL corrupt = NO;
        while (cursor < data.length) @autoreleasepool {
            NSRange range = nextRow(data, &cursor);
            if (NSMaxRange(range) == data.length) break; // interrupted final write
            if (!range.length) continue;
            NSArray *fields = rowFields(data, range);
            if (fields.count != 7 || ![[NSUUID alloc] initWithUUIDString:fields[6]]) {
                corrupt = YES; break;
            }
            [wanted addObject:fields[6]];
        }
        if (corrupt) { *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil]; return NO; }
    }
    NSMutableSet *ids = [NSMutableSet set];
    [_plays findRecordIDs:wanted into:ids];
    for (NSData *data in journals) {
        NSUInteger cursor = 0;
        while (cursor < data.length) @autoreleasepool {
            NSRange range = nextRow(data, &cursor);
            if (NSMaxRange(range) == data.length) break;
            if (!range.length) continue;
            NSString *line = rowText(data, range);
            NSString *key = rowFields(data, range).lastObject;
            if ([ids containsObject:key]) continue;
            [ids addObject:key];
            [rows appendFormat:@"%@\n", line];
        }
    }
    if (![self append:@[] journalRows:rows error:error]) return NO;
    [_folded unionSet:ids];
    for (NSString *segment in segments) {
        if (![NSFileManager.defaultManager removeItemAtPath:segment error:error]) return NO;
    }
    return YES;
}

// IO queue only. Initial recovery consumes journals once; ordinary snapshot requests do not
// fold on every song. Later imports fold records completed before their journal rotation.
- (BOOL)load {
    __block NSUInteger generation;
    // Readers include completed recorder writes and cannot race an earlier queued erase.
    __block NSError *eraseError;
    dispatch_sync(_writer, ^{
        generation = self->_appliedGeneration;
        eraseError = self->_eraseError;
    });
    if (generation != _workerGeneration) {
        _workerGeneration = generation;
        _ready = NO;
        _plays = nil;
        _folded = [NSMutableSet set];
        _loadError = eraseError;
    }
    if (eraseError) return NO;
    if (_ready) return YES;
    NSError *error;
    NSArray *stages = [self ownedFilesOfKind:SGHistoryStage error:&error];
    if (!stages) { _loadError = error; return NO; }
    for (NSString *stage in stages) {
        if (![NSFileManager.defaultManager removeItemAtPath:stage error:&error] && error.code != NSFileNoSuchFileError) {
            _loadError = error; return NO;
        }
    }
    if (![self refreshCanonical:&error]) { _loadError = error; return NO; }
    _loadError = nil;
    if (![self foldJournal:&error]) { _loadError = error; return NO; }
    _ready = YES;
    return YES;
}

- (void)changed {
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayLogDidChangeNotification object:self];
}

// Recorder queue only. Neither the caller nor the UI waits for a write or fsync.
- (BOOL)writeRecordRow:(NSData *)row generation:(NSUInteger)generation error:(NSError **)error {
    NSString *journal = [_path stringByAppendingString:@".journal"];
    @synchronized (_journalLock) {
        if (generation != _generation) { *error = historyPOSIXError(ECANCELED, journal); return NO; }
        if (!_journalPrepared && ![self rotateJournal:error]) return NO;
        if (![NSFileManager.defaultManager createDirectoryAtPath:_path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:error]) return NO;
        int fd = open(journal.fileSystemRepresentation, O_CREAT | O_RDWR | O_APPEND, 0600);
        int failure = fd < 0 ? errno : 0;
        off_t start = fd < 0 ? -1 : lseek(fd, 0, SEEK_END);
        if (fd >= 0 && start < 0) failure = errno;
        NSUInteger written = 0;
        while (!failure && written < row.length) {
            ssize_t n = write(fd, (const uint8_t *)row.bytes + written, row.length - written);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) failure = n < 0 ? errno : EIO;
            else written += (NSUInteger)n;
        }
        if (!failure && fsync(fd) != 0) failure = errno;
        if (failure && start >= 0) {
            if (ftruncate(fd, start) != 0 || fsync(fd) != 0)
                NSLog(@"[spotifyglass] history: journal rollback failed: %s", strerror(errno));
        }
        if (fd >= 0 && close(fd) != 0 && !failure) failure = errno;
        if (failure) { *error = historyPOSIXError(failure, journal); return NO; }
    }
    return YES;
}

- (void)scheduleJournalFold {
    if (_foldQueued || _pending.count < SGHistoryPageRows) return;
    _foldQueued = YES;
    NSUInteger generation = _generation;
    dispatch_async(_io, ^{
        NSError *error;
        BOOL loaded = [self load];
        BOOL current = generation == self->_workerGeneration && generation == self->_generation;
        BOOL folded = current && loaded && [self foldJournal:&error] && self->_folded.count != 0;
        if (error) NSLog(@"[spotifyglass] history: journal fold failed: %@", error);
        [self publishWithCompletion:^{
            self->_foldQueued = NO;
            if (folded || generation != self->_generation) [self scheduleJournalFold];
        } announce:current];
    });
}

- (void)record:(SGPlay *)play {
    NSString *identifier = NSUUID.UUID.UUIDString;
    NSString *line = lineOf(play, NO);
    NSData *row = [[[line substringToIndex:line.length - 1] stringByAppendingFormat:@"\t%@\n", identifier] dataUsingEncoding:NSUTF8StringEncoding];
    NSUInteger generation = _generation;
    dispatch_block_t finishTask = beginHistoryWriteTask();
    dispatch_async(_writer, ^{
        NSError *error;
        if (self->_eraseError) error = self->_eraseError;
        else [self writeRecordRow:row generation:generation error:&error];
        if (generation == self->_generation) self->_writerError = error;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation == self->_generation) {
                if (error) {
                    NSLog(@"[spotifyglass] history: record not saved: %@", error);
                } else {
                    [self->_pending addObject:@{@"id":identifier, @"play":play}];
                    [self->_tail addObject:play];
                    [self scheduleJournalFold];
                }
                [self changed];
            }
            finishTask();
        });
    });
}

enum { SGHistoryMatchSeconds = 90, SGHistoryListenSlackMs = 10000 };

static NSString *importTrackKey(SGPlay *play, NSDictionary *aliases) {
    NSString *title = field(play.title).lowercaseString;
    NSString *artist = field(play.artist).lowercaseString;
    NSString *key = [NSString stringWithFormat:@"%@\x1f%@", title, artist];
    if (play.uri.length && aliases[play.uri]) return aliases[play.uri];
    NSRange guest = [artist rangeOfString:@", " options:NSBackwardsSearch];
    while (guest.location != NSNotFound) {
        artist = [artist substringToIndex:guest.location];
        NSString *primary = [NSString stringWithFormat:@"%@\x1f%@", title, artist];
        if (aliases[primary]) return primary;
        guest = [artist rangeOfString:@", " options:NSBackwardsSearch];
    }
    return key;
}

static void remember(NSMutableDictionary *groups, SGPlay *play, NSDictionary *aliases) {
    NSString *key = importTrackKey(play, aliases);
    if (!groups[key]) groups[key] = [NSMutableArray array];
    [groups[key] addObject:play];
}

static NSComparisonResult (^const byEnd)(SGPlay *, SGPlay *) = ^NSComparisonResult(SGPlay *a, SGPlay *b) {
    if (a.end != b.end) return a.end < b.end ? NSOrderedAscending : NSOrderedDescending;
    return NSOrderedSame;
};

// Match equal rows before spending a recorder timestamp on a neighbouring play.
// On each pass the earliest remaining end is the one with the earliest deadline.
static void pairImports(NSArray<SGPlay *> *existing, NSArray<SGPlay *> *incoming, BOOL extended, NSMutableSet *matched, NSMutableSet *used) {
    if (!existing.count) return;
    NSCountedSet *stamps = [NSCountedSet new];
    NSMutableArray<SGPlay *> *candidates = [NSMutableArray array];
    for (SGPlay *play in existing) {
        BOOL precise = play.uri.length || play.end % 60 != 0;
        if (play.fromSpotify && precise == extended) {
            NSString *stamp = [NSString stringWithFormat:@"%lld:%lld", play.end, play.ms];
            [stamps addObject:stamp];
        } else [candidates addObject:play];
    }
    [candidates sortUsingComparator:byEnd];
    NSUInteger next = 0;
    for (SGPlay *play in incoming) {
        NSString *stamp = [NSString stringWithFormat:@"%lld:%lld", play.end, play.ms];
        if ([stamps countForObject:stamp]) {
            [stamps removeObject:stamp];
            [matched addObject:play];
            continue;
        }
        while (next < candidates.count && candidates[next].end < play.end - SGHistoryMatchSeconds) next++;
        if (next < candidates.count && candidates[next].end <= play.end + SGHistoryMatchSeconds) {
            [matched addObject:play];
            [used addObject:candidates[next]];
            if (play.fromSpotify) next++;
        }
    }
}

// A basic export can credit the compilation rather than the performer. Only use rows not already paired
// by artist, and require the listening times to agree as well as the title and end time.
static void pairCompilationRows(NSArray<SGPlay *> *incoming, NSDictionary *byTitle, NSMutableSet *matched, NSMutableSet *used) {
    for (NSMutableArray *rows in byTitle.allValues) [rows sortUsingComparator:byEnd];
    for (SGPlay *play in incoming.reverseObjectEnumerator) {
        if (!play.fromSpotify || [matched containsObject:play]) continue;
        NSMutableArray<SGPlay *> *rows = byTitle[field(play.title).lowercaseString];
        while (rows.count && rows.lastObject.end > play.end + SGHistoryMatchSeconds) [rows removeLastObject];
        for (NSUInteger i = rows.count; i > 0; i--) {
            SGPlay *other = rows[i - 1];
            if (other.end < play.end - SGHistoryMatchSeconds) break;
            if ([used containsObject:other] || llabs(other.ms - play.ms) > SGHistoryListenSlackMs) continue;
            [rows removeObjectAtIndex:i - 1];
            [matched addObject:play];
            break;
        }
    }
}

- (NSUInteger)mergeOnQueue:(NSArray<SGPlay *> *)incoming error:(NSError **)error {
    if (![self load]) { *error = _loadError; return 0; }
    if (![self foldJournal:error]) return 0;
    // Folding can rename a stage over the canonical. Some filesystems advance
    // its change time on rename; dedup this import against the installed version.
    if (![self refreshCanonical:error]) return 0;
    BOOL needsExact = [incoming indexOfObjectPassingTest:^BOOL(SGPlay *play, NSUInteger index, BOOL *stop) {
        return play.exactImport;
    }] != NSNotFound;
    NSMutableDictionary *aliases = [NSMutableDictionary dictionary];
    for (SGPlay *play in incoming) if (play.fromSpotify) @autoreleasepool {
        NSString *key = importTrackKey(play, nil);
        aliases[key] = key;
        if (play.uri.length) aliases[play.uri] = key;
    }
    NSMutableDictionary *groups = [NSMutableDictionary dictionary];
    NSMutableDictionary *byTitle = [NSMutableDictionary dictionary];
    for (SGPlay *play in incoming) if (!play.exactImport) @autoreleasepool {
        NSString *key = importTrackKey(play, aliases);
        if (!groups[key]) groups[key] = [NSMutableArray array];
        if (play.fromSpotify && !play.extendedImport) {
            NSString *title = field(play.title).lowercaseString;
            if (!byTitle[title]) byTitle[title] = [NSMutableArray array];
        }
    }
    NSCountedSet *exact = needsExact ? [NSCountedSet new] : nil;
    // An exact import matches on the six original fields, normalization included; NSString's
    // content hash keeps million-row imports linear instead of making equal-length tuple arrays collide.
    for (SGPlay *play in _plays) @autoreleasepool {
        [groups[importTrackKey(play, aliases)] addObject:play];
        if (byTitle.count && (!play.fromSpotify || play.uri.length || play.end % 60))
            [byTitle[field(play.title).lowercaseString] addObject:play];
        if (needsExact) [exact addObject:lineOf(play, NO)];
    }
    NSMutableArray<SGPlay *> *added = [NSMutableArray array];
    NSMutableArray<SGPlay *> *spotify = [NSMutableArray array];
    for (SGPlay *play in incoming) {
        if (!play.exactImport) { [spotify addObject:play]; continue; }
        NSString *line = lineOf(play, NO);
        // Use the largest multiplicity in any one backup, not the sum across selected files.
        if ([exact countForObject:line] > play.occurrence) continue;
        [exact addObject:line];
        [groups[importTrackKey(play, aliases)] addObject:play];
        if (byTitle.count) [byTitle[field(play.title).lowercaseString] addObject:play];
        [added addObject:play];
    }
    [spotify sortUsingComparator:^NSComparisonResult(SGPlay *a, SGPlay *b) {
        if (a.end != b.end) return a.end < b.end ? NSOrderedAscending : NSOrderedDescending;
        @autoreleasepool { return [lineOf(a, NO) compare:lineOf(b, NO) options:NSLiteralSearch]; }
    }];
    for (NSNumber *shape in @[@YES, @NO]) {
        NSMutableDictionary *batch = [NSMutableDictionary dictionary];
        NSMutableSet *seen = [NSMutableSet set], *matched = [NSMutableSet set];
        NSMutableArray *unique = [NSMutableArray array];
        for (SGPlay *play in spotify) @autoreleasepool {
            if (play.extendedImport != shape.boolValue) continue;
            NSString *key = importTrackKey(play, aliases);
            NSString *stamp = [NSString stringWithFormat:@"%lld:%lld:%lu:%@", play.end, play.ms, (unsigned long)play.occurrence, key];
            if ([seen containsObject:stamp]) continue;
            [seen addObject:stamp];
            [unique addObject:play];
            remember(batch, play, aliases);
        }
        NSMutableSet *used = !shape.boolValue && byTitle.count ? [NSMutableSet set] : nil;
        for (NSString *key in batch) @autoreleasepool {
            pairImports(groups[key], batch[key], shape.boolValue, matched, used);
        }
        if (used) pairCompilationRows(unique, byTitle, matched, used);
        for (SGPlay *play in unique) {
            if ([matched containsObject:play]) continue;
            [added addObject:play];
            if (shape.boolValue) {
                remember(groups, play, aliases);
                if (byTitle.count) [byTitle[field(play.title).lowercaseString] addObject:play];
            }
        }
    }
    if (![self append:added journalRows:nil error:error]) return 0;
    return added.count;
}

- (void)merge:(NSArray<SGPlay *> *)incoming completion:(void (^)(NSUInteger, NSError *))completion {
    NSArray *snapshot = [incoming copy];
    dispatch_async(_io, ^{
        NSError *error;
        NSUInteger added = [self mergeOnQueue:snapshot error:&error];
        [self publishWithCompletion:^{ completion(added, error); } announce:added > 0];
    });
}

- (void)erase {
    NSUInteger generation = ++_generation;
    _playsGeneration++;
    _publishedError = nil;
    _visible = nil;
    [_tail removeAllObjects];
    [_pending removeAllObjects];
    dispatch_block_t finishTask = beginHistoryWriteTask();
    dispatch_async(_writer, ^{
        NSError *failure;
        @synchronized (self->_journalLock) {
            NSArray *owned = [self ownedFilesOfKind:SGHistoryOther error:&failure];
            for (NSString *file in [owned arrayByAddingObject:self->_path]) {
                NSError *error;
                if (![NSFileManager.defaultManager removeItemAtPath:file error:&error] && error.code != NSFileNoSuchFileError)
                    failure = failure ?: error;
            }
            self->_journalPrepared = NO;
        }
        self->_writerError = failure;
        self->_eraseError = failure;
        self->_appliedGeneration = generation;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation == self->_generation) {
                self->_publishedError = failure;
                if (failure) NSLog(@"[spotifyglass] history: erase failed: %@", failure);
                [self changed];
            }
            finishTask();
        });
    });
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayLogDidEraseNotification object:self];
    [self changed];
}

@end

#pragma mark - stats

NSComparisonResult SGTopOrder(SGStatEntry *a, SGStatEntry *b) {
    if (a.plays != b.plays) return a.plays > b.plays ? NSOrderedAscending : NSOrderedDescending;
    if (a.ms != b.ms) return a.ms > b.ms ? NSOrderedAscending : NSOrderedDescending;
    return [a.name localizedCaseInsensitiveCompare:b.name];
}

static NSComparisonResult rankedOrder(SGStatEntry *a, SGStatEntry *b, BOOL byTime) {
    if (byTime && a.ms != b.ms) return a.ms > b.ms ? NSOrderedAscending : NSOrderedDescending;
    NSComparisonResult order = SGTopOrder(a, b);
    return order != NSOrderedSame ? order : [a.detail ?: @"" localizedCaseInsensitiveCompare:b.detail ?: @""];
}

static NSArray<SGStatEntry *> *topOf(NSDictionary<NSString *, SGStatEntry *> *entries, NSUInteger top, BOOL byTime) {
    NSArray<SGStatEntry *> *sorted = [entries.allValues sortedArrayUsingComparator:^NSComparisonResult(SGStatEntry *a, SGStatEntry *b) {
        return rankedOrder(a, b, byTime);
    }];
    return [sorted subarrayWithRange:NSMakeRange(0, MIN(top, sorted.count))];
}

static SGStatEntry *count(NSMutableDictionary<NSString *, SGStatEntry *> *entries, NSString *key, NSString *name, NSString *detail, SGPlay *play) {
    SGStatEntry *entry = entries[key];
    if (!entry) {
        entry = [SGStatEntry new];
        entry.name = name;
        entry.detail = detail;
        entries[key] = entry;
    }
    entry.plays++;
    entry.ms += play.ms;
    return entry;
}

// Tracks go by title and artist rather than URI: the basic export has no URIs, and a track's URI can
// differ between its single and its album.
SGStats *SGStatsSince(NSArray<SGPlay *> *plays, int64_t since, NSUInteger top) {
    return SGStatsBetween(plays, since, INT64_MAX, top);
}

SGStats *SGStatsBetween(NSArray<SGPlay *> *plays, int64_t start, int64_t end, NSUInteger top) {
    return SGStatsOver(plays, -1, (SGSpan){start, end}, end, top, NO);
}

static const int64_t kRankDay = 86400;

static NSArray<NSNumber *> *rankDates(NSInteger length, int64_t now, int64_t first, int64_t reached, SGStats *stats) {
    if (first == INT64_MAX || reached == INT64_MAX || first > now) return nil;
    int steps = length == 7 ? 7 : length == 30 ? 6 : 12;
    int64_t warm = (length == 365 ? 30 : length ? 7 : 14) * kRankDay;
    int64_t start = MAX(first + warm, reached);
    if (!length && now < start + warm) {
        stats.daysFrom = start + warm;
        return nil;
    }
    int64_t step = length ? length * kRankDay / steps : (now - start) / steps;
    stats.daysFrom = start + 2 * step;
    NSMutableArray *days = [NSMutableArray array];
    for (int i = steps; i >= 0; i--) if (now - i * step >= start) [days addObject:@(now - i * step)];
    return days.count >= 3 ? days : nil;
}

typedef struct {
    int64_t end, ms;
    __unsafe_unretained SGStatEntry *entries[3];
} SGMovement;

static void updateRanks(SGMovement *row, int sign) {
    for (int i = 0; i < 3; i++) {
        SGStatEntry *entry = row->entries[i];
        entry.plays += sign;
        entry.ms += sign * row->ms;
    }
}

SGStats *SGStatsOver(NSArray<SGPlay *> *plays, NSInteger days, SGSpan span, int64_t now, NSUInteger top, BOOL byTime) {
    NSMutableDictionary<NSString *, SGStatEntry *> *tracks = [NSMutableDictionary dictionary], *artists = [NSMutableDictionary dictionary],
                                                   *albums = [NSMutableDictionary dictionary];
    SGStats *stats = [SGStats new];
    BOOL movement = days == 0 || days == 7 || days == 30 || days == 365;
    __attribute__((objc_precise_lifetime)) NSMutableData *storage = movement ? [NSMutableData dataWithLength:plays.count * sizeof(SGMovement)] : nil;
    SGMovement *rows = storage.mutableBytes;
    int64_t first = INT64_MAX, reached = INT64_MAX, reach = days > 0 && movement ? span.from - days * kRankDay : span.from;
    NSUInteger n = 0;
    for (SGPlay *play in plays) @autoreleasepool {
        if (span.to != INT64_MAX && play.end >= span.to) continue;
        first = MIN(first, play.end);
        if (play.end < reach) continue;
        reached = MIN(reached, play.end);
        NSString *artist = play.artist.lowercaseString;
        SGMovement row = {play.end, play.ms, {
            count(tracks, SGTrackKey(play), play.title, play.artist, play),
            count(artists, artist, play.artist, nil, play),
            play.album.length ? count(albums, [NSString stringWithFormat:@"%@\x1f%@", play.album.lowercaseString, artist], play.album, play.artist, play) : nil
        }};
        if (movement) rows[n++] = row;
        if (play.end < span.from) { updateRanks(&row, -1); continue; }
        stats.plays++;
        stats.ms += play.ms;
    }
    NSArray *lists = @[tracks, artists, albums];
    if (movement) stats.days = rankDates(days, now, first, reached, stats);
    NSMutableArray *tops = [NSMutableArray array];
    for (NSDictionary *list in lists) {
        NSArray *best = topOf(list, top, byTime);
        NSMutableArray *current = [NSMutableArray array];
        for (SGStatEntry *entry in best) if (entry.plays) [current addObject:entry];
        [tops addObject:current];
    }
    stats.tracks = tops[0];
    stats.artists = tops[1];
    stats.albums = tops[2];
    if (!stats.days.count) return stats;
    qsort_b(rows, n, sizeof(*rows), ^int(const void *a, const void *b) {
        int64_t x = ((const SGMovement *)a)->end, y = ((const SGMovement *)b)->end;
        return x < y ? -1 : x > y;
    });
    for (NSDictionary *list in lists) for (SGStatEntry *entry in list.objectEnumerator) {
        entry.plays = entry.ms = 0;
    }
    NSUInteger in = 0, out = 0;
    for (NSNumber *day in stats.days) {
        int64_t end = day == stats.days.lastObject ? INT64_MAX : day.longLongValue;
        while (in < n && rows[in].end <= end) updateRanks(&rows[in++], 1);
        while (days && out < in && rows[out].end < day.longLongValue - (now - span.from)) updateRanks(&rows[out++], -1);
        for (NSUInteger i = 0; i < lists.count; i++) {
            for (SGStatEntry *entry in tops[i]) {
                NSUInteger place = entry.plays ? 1 : 0;
                if (place) for (SGStatEntry *other in [lists[i] objectEnumerator]) {
                    if (other != entry && rankedOrder(other, entry, byTime) == NSOrderedAscending) place++;
                }
                entry.places = [(entry.places ?: @[]) arrayByAddingObject:@(place)];
                entry.valuesThen = [(entry.valuesThen ?: @[]) arrayByAddingObject:byTime ? @(entry.ms) : @(entry.plays)];
            }
        }
    }
    return stats;
}

SGListeningStreaks *SGStreaks(NSArray<SGPlay *> *plays, NSDate *now, NSCalendar *calendar) {
    NSCalendar *cal = [calendar copy];
    NSDate *today = [cal startOfDayForDate:now];
    NSMutableSet<NSDate *> *days = [NSMutableSet set];
    for (SGPlay *play in plays) {
        // NSDate/Calendar cannot represent arbitrary int64 timestamps from a damaged legacy log.
        if (play.end < -62135596800LL || play.end > 253402300799LL) continue;
        NSDate *day = [cal startOfDayForDate:[NSDate dateWithTimeIntervalSince1970:play.end]];
        if (day && [day compare:today] != NSOrderedDescending) [days addObject:day];
    }
    SGListeningStreaks *result = [SGListeningStreaks new];
    NSUInteger run = 0;
    NSDate *previous, *runStart;
    for (NSDate *day in [days.allObjects sortedArrayUsingSelector:@selector(compare:)]) {
        NSDate *next = previous ? [cal dateByAddingUnit:NSCalendarUnitDay value:1 toDate:previous options:0] : nil;
        if (next) next = [cal startOfDayForDate:next]; // Some zones skip midnight at DST start.
        run = [next isEqualToDate:day] ? run + 1 : 1;
        if (run == 1) runStart = day;
        if (run >= result.best) {
            result.best = run;
            result.bestStart = runStart;
            result.bestEnd = day;
        }
        previous = day;
    }
    NSDate *last = [days containsObject:today] ? today : [cal dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:today options:0];
    if (last) last = [cal startOfDayForDate:last];
    while (last && [days containsObject:last]) {
        if (!result.current) result.currentEnd = last;
        result.currentStart = last;
        result.current++;
        last = [cal dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:last options:0];
        if (last) last = [cal startOfDayForDate:last];
    }
    return result;
}

NSArray<SGStatEntry *> *SGHourlyStats(NSArray<SGPlay *> *plays, int64_t since, NSCalendar *calendar) {
    return SGHourlyStatsBetween(plays, since, INT64_MAX, calendar);
}

NSArray<SGStatEntry *> *SGHourlyStatsBetween(NSArray<SGPlay *> *plays, int64_t start, int64_t end, NSCalendar *calendar) {
    NSCalendar *cal = [calendar copy];
    NSMutableArray<SGStatEntry *> *hours = [NSMutableArray arrayWithCapacity:24];
    for (NSUInteger i = 0; i < 24; i++) [hours addObject:[SGStatEntry new]];
    for (SGPlay *play in plays) {
        if (play.end < start || play.end >= end || play.end < -62135596800LL || play.end > 253402300799LL) continue;
        NSInteger hour = [cal component:NSCalendarUnitHour fromDate:[NSDate dateWithTimeIntervalSince1970:play.end]];
        if (hour < 0 || hour > 23) continue;
        hours[hour].plays++;
        hours[hour].ms += play.ms;
    }
    return hours;
}

#pragma mark - calendar periods

static NSCalendarUnit periodUnit(SGStatsPeriod period) {
    return period == SGStatsPeriodYear ? NSCalendarUnitYear : period == SGStatsPeriodMonth ? NSCalendarUnitMonth : NSCalendarUnitWeekOfYear;
}

static int64_t unixSeconds(NSDate *date) {
    return (int64_t)floor(date.timeIntervalSince1970);
}

// The unit holding `date`, as [its start, the next one's start). The next start is looked up from a date one
// unit past the middle of this one, so neither a DST hour, a skipped midnight nor a short month can land
// it in the wrong unit, and the unit's length is the calendar's rather than a fixed count of seconds.
static NSDateInterval *unitInterval(NSCalendar *cal, NSCalendarUnit unit, NSDate *date) {
    NSDate *start, *next;
    NSTimeInterval length = 0, nextLength = 0;
    if (!date || ![cal rangeOfUnit:unit startDate:&start interval:&length forDate:date]) return nil;
    NSDate *ahead = [cal dateByAddingUnit:unit value:1 toDate:[start dateByAddingTimeInterval:length / 2] options:0];
    if (!ahead || ![cal rangeOfUnit:unit startDate:&next interval:&nextLength forDate:ahead] ||
        [next compare:start] != NSOrderedDescending) return nil;
    return [[NSDateInterval alloc] initWithStartDate:start endDate:next];
}

NSDateInterval *SGPeriodInterval(SGStatsPeriod period, NSDate *date, NSCalendar *calendar) {
    return unitInterval([calendar copy], periodUnit(period), date);
}

NSDateInterval *SGPeriodStep(SGStatsPeriod period, NSDate *date, NSInteger steps, NSCalendar *calendar) {
    NSCalendar *cal = [calendar copy];
    NSCalendarUnit unit = periodUnit(period);
    NSDateInterval *shown = unitInterval(cal, unit, date);
    if (!shown) return nil;
    // From the middle, so stepping a month never clamps (the 31st) and a week never meets a skipped midnight.
    NSDate *middle = [shown.startDate dateByAddingTimeInterval:shown.duration / 2];
    return unitInterval(cal, unit, [cal dateByAddingUnit:unit value:steps toDate:middle options:0]);
}

NSArray<SGStatBucket *> *SGPeriodBuckets(NSArray<SGPlay *> *plays, SGStatsPeriod period, NSDate *date, NSCalendar *calendar) {
    enum { most = 64 };   // 31 days, or 13 months in a Hebrew leap year
    NSCalendar *cal = [calendar copy];
    NSDateInterval *whole = unitInterval(cal, periodUnit(period), date);
    NSMutableArray<SGStatBucket *> *buckets = [NSMutableArray array];
    if (!whole) return buckets;
    NSCalendarUnit part = period == SGStatsPeriodYear ? NSCalendarUnitMonth : NSCalendarUnitDay;
    int64_t starts[most], end = unixSeconds(whole.endDate);
    NSDate *at = whole.startDate;
    while (buckets.count < most && [at compare:whole.endDate] == NSOrderedAscending) {
        NSDateInterval *piece = unitInterval(cal, part, at);
        if (!piece) break;
        SGStatBucket *bucket = [SGStatBucket new];
        bucket.start = unixSeconds(at);
        bucket.end = MIN(unixSeconds(piece.endDate), end);
        starts[buckets.count] = bucket.start;
        [buckets addObject:bucket];
        at = piece.endDate;
    }
    NSUInteger n = buckets.count;
    if (!n) return buckets;
    int64_t first = starts[0], last = buckets[n - 1].end;
    for (SGPlay *play in plays) {
        if (play.end < first || play.end >= last) continue;
        NSUInteger lo = 0, hi = n;   // the last bucket starting at or before the play's end
        while (hi - lo > 1) {
            NSUInteger mid = (lo + hi) / 2;
            if (starts[mid] <= play.end) lo = mid; else hi = mid;
        }
        buckets[lo].plays++;
        buckets[lo].ms += play.ms;
    }
    return buckets;
}
