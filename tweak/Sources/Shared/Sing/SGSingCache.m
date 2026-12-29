#import <CommonCrypto/CommonDigest.h>
#import <fcntl.h>
#import <os/lock.h>
#import <stdatomic.h>
#import <sys/stat.h>
#import <unistd.h>
#import <zlib.h>
#import "Core/SGDataRoot.h"
#import "SGSingCache.h"
#import "SGSingSeparator.h"

static long long sg_limit = 500LL * 1000 * 1000;
static NSURL *sg_folder;
enum {
    kVersion = 1,
    kMostSegments = 64,
    kMostFrames = 2 * 3600 * (long long)kSGSingRate / kSGSingMaskHop,
    kDecoded = 4,
    kWriteRecords = 24,
    kMostFileBytes = 64 * 1024 * 1024,
    kPacking = 4,                        // zlib's level: 6 took four times as long for 2 to 6% less
};
static const double kFramesPerSecond = (double)kSGSingRate / kSGSingMaskHop;
static const double kSlack = 0.7;

typedef struct __attribute__((packed)) {
    char magic[4];
    uint16_t version, stems, bands, hop;
    uint8_t key[CC_SHA256_DIGEST_LENGTH];
} FileHeader;

typedef struct __attribute__((packed)) {
    uint32_t magic;
    uint16_t segment, count;
    int32_t first;
    float start;
    uint32_t length, crc;
} RecordHeader;
static const uint32_t kRecordMagic = 0x31524753;

typedef struct {
    double start;
    int frames;
    int32_t *record;
    uint8_t *prints;
} Segment;

static uint32_t checksum(RecordHeader header, const uint8_t *body, size_t length) {
    header.crc = 0;
    uLong crc = crc32(0, (const Bytef *)&header, sizeof header);
    return (uint32_t)crc32(crc, body, (uInt)length);
}

static NSURL *folder(void) {
    return sg_folder ?: [SGDataRoot(NSCachesDirectory) URLByAppendingPathComponent:@"Sing" isDirectory:YES];
}

static dispatch_queue_t queue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("retrine.sing.cache", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); });
    return q;
}

static NSString *sg_summary;
static atomic_uint sg_deletes;
static os_unfair_lock sg_openLock = OS_UNFAIR_LOCK_INIT;
static NSMapTable<NSString *, SGSingSong *> *sg_open;
static NSMutableDictionary<NSString *, NSMutableDictionary *> *sg_manifest;
static NSMutableDictionary<NSString *, NSNumber *> *sg_entryGen;

@interface SGSingMaskManifestEntry ()
@property (nonatomic, copy, readwrite) NSString *filename;
@property (nonatomic, copy, readwrite) NSString *track;
@property (nonatomic, copy, readwrite) NSString *title;
@property (nonatomic, copy, readwrite) NSString *artist;
@property (nonatomic, copy, readwrite) NSString *model;
@property (nonatomic, readwrite) int stems;
@property (nonatomic, readwrite) double savedSeconds;
@property (nonatomic, readwrite) long long bytes;
@property (nonatomic, readwrite) NSTimeInterval lastAccessed;
@end

@implementation SGSingMaskManifestEntry
@end

static NSURL *manifestURL(void) {
    return [folder() URLByAppendingPathComponent:@"manifest.json"];
}

static NSArray<NSURL *> *files(void) {
    NSURL *dir = folder();
    if (!dir) return @[];
    NSArray *all = [NSFileManager.defaultManager contentsOfDirectoryAtURL:dir includingPropertiesForKeys:@[NSURLContentAccessDateKey, NSURLFileSizeKey]
                                                                options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    return [all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSURL *file, NSDictionary *bindings) {
        return [file.pathExtension isEqualToString:@"sing"];
    }]];
}

static long long sizeOf(NSURL *file) {
    NSNumber *size;
    [file getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    return size.longLongValue;
}

static NSTimeInterval accessTimeOf(NSURL *file) {
    NSDate *date;
    [file getResourceValue:&date forKey:NSURLContentAccessDateKey error:nil];
    return date ? date.timeIntervalSince1970 : 0;
}

static int readHeaderStems(NSURL *file) {
    int fd = open(file.fileSystemRepresentation, O_RDONLY);
    if (fd < 0) return 1;
    FileHeader header;
    ssize_t got = read(fd, &header, sizeof header);
    close(fd);
    if (got == (ssize_t)sizeof header && memcmp(header.magic, "SGSC", 4) == 0 && header.stems >= 1) return header.stems;
    return 1;
}

static void saveManifest(void) {
    NSURL *url = manifestURL();
    if (!url) return;
    if (!sg_manifest.count) {
        [NSFileManager.defaultManager removeItemAtURL:url error:nil];
        return;
    }
    [NSFileManager.defaultManager createDirectoryAtURL:url.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    NSDictionary *payload = @{@"version": @1, @"entries": sg_manifest};
    NSData *json = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    if (json) [json writeToURL:url atomically:YES];
}

static void reconcileManifest(void) {
    if (!sg_manifest) {
        sg_manifest = [NSMutableDictionary dictionary];
        NSURL *url = manifestURL();
        NSData *data = url ? [NSData dataWithContentsOfURL:url] : nil;
        NSDictionary *parsed = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSDictionary *entries = [parsed isKindOfClass:NSDictionary.class] ? parsed[@"entries"] : nil;
        if ([entries isKindOfClass:NSDictionary.class]) {
            for (NSString *key in entries) {
                id value = entries[key];
                if ([key isKindOfClass:NSString.class] && [value isKindOfClass:NSDictionary.class]) {
                    sg_manifest[key] = [value mutableCopy];
                }
            }
        }
    }
    NSArray<NSURL *> *onDisk = files();
    NSMutableSet<NSString *> *diskNames = [NSMutableSet setWithCapacity:onDisk.count];
    BOOL dirty = NO;
    for (NSURL *file in onDisk) {
        NSString *name = file.lastPathComponent;
        if (!name.length) continue;
        [diskNames addObject:name];
        long long bytes = sizeOf(file);
        NSTimeInterval accessed = accessTimeOf(file);
        NSMutableDictionary *entry = sg_manifest[name];
        if (!entry) {
            entry = [NSMutableDictionary dictionaryWithDictionary:@{
                @"filename": name,
                @"stems": @(readHeaderStems(file)),
                @"savedSeconds": @0,
                @"bytes": @(bytes),
                @"lastAccessed": @(accessed),
            }];
            sg_manifest[name] = entry;
            dirty = YES;
        } else {
            if (![entry[@"filename"] isKindOfClass:NSString.class] || ![entry[@"filename"] isEqualToString:name]) {
                entry[@"filename"] = name;
                dirty = YES;
            }
            if (![entry[@"bytes"] isKindOfClass:NSNumber.class] || [entry[@"bytes"] longLongValue] != bytes) {
                entry[@"bytes"] = @(bytes);
                dirty = YES;
            }
            if (![entry[@"stems"] isKindOfClass:NSNumber.class] || [entry[@"stems"] intValue] < 1) {
                entry[@"stems"] = @(readHeaderStems(file));
                dirty = YES;
            }
            if (![entry[@"savedSeconds"] isKindOfClass:NSNumber.class] || !isfinite([entry[@"savedSeconds"] doubleValue]) || [entry[@"savedSeconds"] doubleValue] < 0) {
                entry[@"savedSeconds"] = @0;
                dirty = YES;
            }
            if (![entry[@"lastAccessed"] isKindOfClass:NSNumber.class] || !isfinite([entry[@"lastAccessed"] doubleValue])) {
                entry[@"lastAccessed"] = @(accessed);
                dirty = YES;
            }
            for (NSString *field in @[@"track", @"title", @"artist", @"model"]) {
                id value = entry[field];
                if (value && ![value isKindOfClass:NSString.class]) {
                    [entry removeObjectForKey:field];
                    dirty = YES;
                }
            }
        }
    }
    NSMutableArray<NSString *> *orphans = [NSMutableArray array];
    for (NSString *key in sg_manifest) {
        if (![diskNames containsObject:key]) [orphans addObject:key];
    }
    if (orphans.count) {
        [sg_manifest removeObjectsForKeys:orphans];
        dirty = YES;
    }
    if (dirty) saveManifest();
}

static void updateManifestEntry(NSString *name, NSString *track, NSString *title, NSString *artist, NSString *model,
                                int stems, double savedSeconds, long long bytes) {
    if (!name.length) return;
    reconcileManifest();
    NSMutableDictionary *entry = sg_manifest[name] ?: [NSMutableDictionary dictionary];
    entry[@"filename"] = name;
    if (track.length) entry[@"track"] = track;
    if (title.length) entry[@"title"] = title;
    if (artist.length) entry[@"artist"] = artist;
    if (model.length) entry[@"model"] = model;
    entry[@"stems"] = @(MAX(1, stems));
    if (savedSeconds > 0 || !entry[@"savedSeconds"]) entry[@"savedSeconds"] = @(savedSeconds);
    entry[@"bytes"] = @(bytes);
    entry[@"lastAccessed"] = @(NSDate.date.timeIntervalSince1970);
    sg_manifest[name] = entry;
    saveManifest();
}

static void makeRoom(void) {
    NSArray<NSURL *> *all = files();
    long long bytes = 0;
    for (NSURL *file in all) bytes += sizeOf(file);
    if (bytes <= sg_limit) return;
    reconcileManifest();
    NSMutableDictionary<NSURL *, NSDate *> *played = [NSMutableDictionary dictionary];
    for (NSURL *file in all) {
        NSDate *date;
        [file getResourceValue:&date forKey:NSURLContentAccessDateKey error:nil];
        played[file] = date ?: NSDate.distantPast;
    }
    BOOL evicted = NO;
    for (NSURL *file in [all sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) { return [played[a] compare:played[b]]; }]) {
        if (bytes <= sg_limit) break;
        os_unfair_lock_lock(&sg_openLock);
        BOOL openNow = [sg_open objectForKey:file.lastPathComponent] != nil;
        os_unfair_lock_unlock(&sg_openLock);
        if (openNow) continue;
        long long size = sizeOf(file);
        if ([NSFileManager.defaultManager removeItemAtURL:file error:nil]) {
            bytes -= size;
            [sg_manifest removeObjectForKey:file.lastPathComponent];
            evicted = YES;
        }
    }
    if (evicted) saveManifest();
}

static BOOL append(NSURL *file, FileHeader header, NSData *records, BOOL truncateFirst,
                   NSString *track, NSString *title, NSString *artist, NSString *modelName, double savedSeconds) {
    NSURL *dir = file.URLByDeletingLastPathComponent;
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    long long finalBytes = 0;
    if (truncateFirst) {
        if (sizeof header + records.length > kMostFileBytes) return NO;
        NSMutableData *data = [NSMutableData dataWithCapacity:sizeof header + records.length];
        [data appendBytes:&header length:sizeof header];
        [data appendData:records];
        NSString *tmpName = [NSString stringWithFormat:@".%@.tmp.%u", file.lastPathComponent, arc4random()];
        NSURL *tmpURL = [dir URLByAppendingPathComponent:tmpName];
        int handle = open(tmpURL.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL, 0600);
        if (handle < 0) return NO;
        ssize_t written = write(handle, data.bytes, data.length);
        int closed = close(handle);
        if (written != (ssize_t)data.length || closed != 0 || rename(tmpURL.fileSystemRepresentation, file.fileSystemRepresentation) != 0) {
            unlink(tmpURL.fileSystemRepresentation);
            return NO;
        }
        finalBytes = (long long)data.length;
    } else {
        int handle = open(file.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0600);
        if (handle < 0) return NO;
        struct stat info;
        BOOL wroteOk = NO;
        if (!fstat(handle, &info) && info.st_size + (off_t)records.length <= kMostFileBytes) {
            NSMutableData *data = [NSMutableData data];
            if (!info.st_size) [data appendBytes:&header length:sizeof header];
            [data appendData:records];
            if (write(handle, data.bytes, data.length) != (ssize_t)data.length) {
                ftruncate(handle, info.st_size);
                finalBytes = info.st_size;
            } else {
                finalBytes = info.st_size + (off_t)data.length;
                wroteOk = YES;
            }
        }
        close(handle);
        if (!wroteOk) return NO;
    }
    [[NSURL fileURLWithPath:file.path] setResourceValue:NSDate.date forKey:NSURLContentAccessDateKey error:nil];
    if (finalBytes > 0) {
        updateManifestEntry(file.lastPathComponent, track, title, artist, modelName, header.stems, savedSeconds, finalBytes);
    }
    makeRoom();
    dispatch_async(dispatch_get_main_queue(), ^{ sg_summary = nil; });
    return YES;
}

@interface SGSingOverwriteFlag : NSObject {
@public
    BOOL pending;
}
@end
@implementation SGSingOverwriteFlag
@end

@interface SGSingSong ()
@property (nonatomic, readonly) unsigned deletes;
@property (nonatomic, readonly) uint64_t entryGen;
@property (nonatomic, readonly) BOOL writable;
@property (nonatomic, readonly) BOOL readable;
@property (nonatomic, copy) NSString *fullerName;
- (void)invalidate;
- (BOOL)isInvalidated;
@property (nonatomic, readonly) NSURL *file;
@property (nonatomic, readonly) BOOL full;          // in as many pieces as it may be
@end

@implementation SGSingSong {
    FileHeader _header;
    os_unfair_lock _lock;
    Segment _segments[2 * kMostSegments];    // the file's own, then from kMostSegments on those of the fuller model's
    int _own, _fuller;                       // how many of each
    NSData *_data, *_fullerData;             // the files as they were opened, mapped
    NSMutableArray<NSData *> *_packed;
    NSMutableArray<NSNumber *> *_places;     // each record's first frame, whether it is the fuller model's, and count: first << 9 | fuller << 8 | count - 1
    NSMutableData *_waiting;
    int _waitingRecords, _framesKept[2];     // the file's own, and the fuller model's
    uint8_t *_decoded[kDecoded];
    int _decodedRecord[kDecoded], _nextDecoded;
    atomic_bool _invalidated;
    BOOL _writable;
    SGSingOverwriteFlag *_overwriteFlag;
    NSString *_metaTrack, *_metaTitle, *_metaArtist, *_metaModelName;
}

- (instancetype)initWithFile:(NSURL *)file header:(FileHeader)header model:(NSString *)model deletes:(unsigned)deletes
                    entryGen:(uint64_t)entryGen writable:(BOOL)writable overwrite:(BOOL)overwrite
                       track:(NSString *)track title:(NSString *)title artist:(NSString *)artist modelName:(NSString *)modelName {
    if (!(self = [super init])) return nil;
    _file = file;
    _header = header;
    _deletes = deletes;
    _entryGen = entryGen;
    _model = [model copy];
    _stems = header.stems;
    _writable = writable;
    _readable = !overwrite;
    _overwriteFlag = [SGSingOverwriteFlag new];
    _overwriteFlag->pending = overwrite;
    _metaTrack = [track copy];
    _metaTitle = [title copy];
    _metaArtist = [artist copy];
    _metaModelName = [modelName ?: model copy];
    _lock = OS_UNFAIR_LOCK_INIT;
    _packed = [NSMutableArray array];
    _places = [NSMutableArray array];
    _waiting = [NSMutableData data];
    for (int i = 0; i < kDecoded; i++) _decodedRecord[i] = -1;
    return self;
}

- (void)invalidate {
    atomic_store(&_invalidated, true);
}

- (BOOL)isInvalidated {
    return atomic_load(&_invalidated);
}

- (void)dealloc {
    [self flush];
    for (int s = 0; s < self.segmentCount; s++) {
        free(_segments[s].record);
        free(_segments[s].prints);
    }
    for (int i = 0; i < kDecoded; i++) free(_decoded[i]);
}

- (size_t)frameBytes { return (size_t)_stems * kSGSingMaskBands * 2; }
- (int)segmentCount { return _fuller ? kMostSegments + _fuller : _own; }
- (BOOL)takes:(int)segment { return segment < kMostSegments; }
- (BOOL)full { return _own == kMostSegments; }
static BOOL grow(Segment *segment, int frames) {
    if (frames <= segment->frames) return YES;
    int32_t *record = realloc(segment->record, frames * sizeof(int32_t));
    if (record) segment->record = record;
    uint8_t *prints = realloc(segment->prints, (size_t)frames * kSGSingPrintBytes);
    if (prints) segment->prints = prints;
    if (!record || !prints) return NO;
    memset(record + segment->frames, 0xff, (frames - segment->frames) * sizeof(int32_t));
    memset(prints + (size_t)segment->frames * kSGSingPrintBytes, kSGSingNoPrint, (size_t)(frames - segment->frames) * kSGSingPrintBytes);
    segment->frames = frames;
    return YES;
}

- (void)take:(RecordHeader)header fuller:(BOOL)fuller prints:(const uint8_t *)prints packed:(NSData *)packed {
    Segment *segment = &_segments[header.segment + (fuller ? kMostSegments : 0)];
    if (!grow(segment, header.first + header.count)) return;
    int32_t record = (int32_t)_packed.count;
    [_packed addObject:packed];
    [_places addObject:@((int64_t)header.first << 9 | (int64_t)fuller << 8 | (header.count - 1))];
    for (int i = 0; i < header.count; i++) {
        int frame = header.first + i;
        if (segment->record[frame] >= 0) continue;
        segment->record[frame] = record;
        memcpy(segment->prints + (size_t)frame * kSGSingPrintBytes, prints + (size_t)i * kSGSingPrintBytes, kSGSingPrintBytes);
        _framesKept[fuller]++;
    }
}

- (void)read:(NSURL *)file header:(FileHeader)expected fuller:(BOOL)fuller {
    if (!file) return;
    NSData *data = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nil];
    if (!data) return;
    if (data.length < sizeof expected || data.length > kMostFileBytes || memcmp(data.bytes, &expected, sizeof expected)) {
        if (fuller) return;
        [NSFileManager.defaultManager removeItemAtURL:file error:nil];
        return;
    }
    if (fuller) _fullerData = data;
    else _data = data;
    int *segments = fuller ? &_fuller : &_own;
    const uint8_t *bytes = data.bytes;
    size_t at = sizeof expected;
    while (data.length - at >= sizeof(RecordHeader)) {
        RecordHeader header;
        memcpy(&header, bytes + at, sizeof header);
        size_t left = data.length - at - sizeof header, prints = (size_t)header.count * kSGSingPrintBytes;
        if (header.magic != kRecordMagic || !header.count || header.count > kSGSingMostRecordFrames || header.segment >= kMostSegments
            || header.first < 0 || header.first > kMostFrames - header.count || !isfinite(header.start) || fabsf(header.start) > 1e5f
            || prints > left || header.length > left - prints) break;
        const uint8_t *body = bytes + at + sizeof header;
        if (checksum(header, body, prints + header.length) != header.crc) break;
        if (header.segment >= *segments) *segments = header.segment + 1;
        Segment *segment = &_segments[header.segment + (fuller ? kMostSegments : 0)];
        if (!segment->frames) segment->start = header.start;
        [self take:header fuller:fuller prints:body packed:[NSData dataWithBytesNoCopy:(void *)(body + prints) length:header.length freeWhenDone:NO]];
        at += sizeof header + prints + header.length;
    }
    if (at < data.length && !fuller) truncate(file.fileSystemRepresentation, (off_t)at);
    [file setResourceValue:NSDate.date forKey:NSURLContentAccessDateKey error:nil];
}

- (double)ownSavedSeconds {
    os_unfair_lock_lock(&_lock);
    double seconds = _framesKept[0] / kFramesPerSecond;
    os_unfair_lock_unlock(&_lock);
    return seconds;
}

- (double)savedSeconds {
    os_unfair_lock_lock(&_lock);
    double seconds = MAX(_framesKept[0], _framesKept[1]) / kFramesPerSecond;
    os_unfair_lock_unlock(&_lock);
    return seconds;
}

- (double)gapAfter:(double)seconds {
    os_unfair_lock_lock(&_lock);
    int slack = (int)(kSlack * kFramesPerSecond);
    for (BOOL moved = YES; moved;) {
        moved = NO;
        for (int s = 0; s < self.segmentCount; s++) {
            Segment *segment = &_segments[s];
            double place = (seconds - segment->start) * kFramesPerSecond;
            if (place < -slack || place >= segment->frames) continue;
            int from = (int)place, frame = MAX(0, from - slack);
            while (frame < segment->frames) {
                while (frame < segment->frames && segment->record[frame] < 0) frame++;
                if (frame >= segment->frames || frame > from + slack) break;
                while (frame < segment->frames && segment->record[frame] >= 0) frame++;
                double end = segment->start + frame / kFramesPerSecond;
                if (end > seconds + 0.05) seconds = end, from = frame, moved = YES;
            }
        }
    }
    os_unfair_lock_unlock(&_lock);
    return seconds;
}

- (double)startOf:(int)segment { return _segments[segment].start; }
- (int)framesOf:(int)segment { return _segments[segment].frames; }
- (const uint8_t *)printsOf:(int)segment { return _segments[segment].prints; }
- (BOOL)has:(int)frame of:(int)segment {
    return frame >= 0 && frame < _segments[segment].frames && _segments[segment].record[frame] >= 0;
}

- (const uint8_t *)masksOf:(int)segment frame:(int)frame {
    if (![self has:frame of:segment]) return NULL;
    int record = _segments[segment].record[frame];
    int64_t place = _places[record].longLongValue;
    int first = (int)(place >> 9), count = (int)(place & 0xff) + 1;
    // The vocals are the first of a frame's parts, so a fuller frame's bytes begin with them.
    size_t frameBytes = place & 0x100 ? (size_t)kSGSingMostStems * kSGSingMaskBands * 2 : self.frameBytes;
    int slot = 0;
    while (slot < kDecoded && _decodedRecord[slot] != record) slot++;
    if (slot == kDecoded) {
        slot = _nextDecoded++ % kDecoded;
        _decodedRecord[slot] = -1;
        if (!_decoded[slot] && !(_decoded[slot] = malloc(kSGSingMostRecordFrames * (_fuller ? (size_t)kSGSingMostStems * kSGSingMaskBands * 2 : self.frameBytes)))) return NULL;
        uLongf length = count * frameBytes;
        NSData *packed = _packed[record];
        if (uncompress(_decoded[slot], &length, packed.bytes, packed.length) != Z_OK || length != count * frameBytes) return NULL;
        _decodedRecord[slot] = record;
    }
    return _decoded[slot] + (frame - first) * frameBytes;
}

- (int)addSegmentAt:(double)seconds {
    if (_own == kMostSegments) return -1;
    os_unfair_lock_lock(&_lock);
    _segments[_own].start = seconds;
    int segment = _own++;
    os_unfair_lock_unlock(&_lock);
    return segment;
}

- (void)addFrames:(int)count from:(int)first to:(int)segment prints:(const uint8_t *)prints masks:(const uint8_t *)masks {
    if (count <= 0 || count > kSGSingMostRecordFrames || first < 0 || first > kMostFrames - count) return;
    uLong plain = count * self.frameBytes;
    uLongf length = compressBound(plain);
    NSMutableData *packed = [NSMutableData dataWithLength:length];
    if (compress2(packed.mutableBytes, &length, masks, plain, kPacking) != Z_OK) return;
    packed.length = length;
    RecordHeader header = {kRecordMagic, (uint16_t)segment, (uint16_t)count, first, (float)_segments[segment].start, (uint32_t)length, 0};
    NSMutableData *body = [NSMutableData dataWithBytes:prints length:(size_t)count * kSGSingPrintBytes];
    [body appendData:packed];
    header.crc = checksum(header, body.bytes, body.length);
    os_unfair_lock_lock(&_lock);
    [self take:header fuller:NO prints:prints packed:packed];
    if (_file && _writable && !atomic_load(&_invalidated) && _deletes == atomic_load(&sg_deletes)) {
        [_waiting appendBytes:&header length:sizeof header];
        [_waiting appendData:body];
        _waitingRecords++;
    }
    BOOL full = _waitingRecords >= kWriteRecords;
    os_unfair_lock_unlock(&_lock);
    if (full) [self flush];
}

- (void)flush {
    os_unfair_lock_lock(&_lock);
    if (_waitingRecords && _writable && !atomic_load(&_invalidated)) {
        NSData *records = _waiting;
        _waiting = [NSMutableData data];
        _waitingRecords = 0;
        NSURL *file = _file;
        FileHeader header = _header;
        unsigned deletes = _deletes;
        uint64_t entryGen = _entryGen;
        SGSingOverwriteFlag *overwriteFlag = _overwriteFlag;
        double savedSeconds = _framesKept[0] / kFramesPerSecond;
        NSString *track = _metaTrack, *title = _metaTitle, *artist = _metaArtist, *modelName = _metaModelName;
        dispatch_async(queue(), ^{
            if (atomic_load(&sg_deletes) == deletes && [sg_entryGen[file.lastPathComponent] unsignedLongLongValue] == entryGen) {
                BOOL truncateFirst = overwriteFlag->pending;
                if (append(file, header, records, truncateFirst, track, title, artist, modelName, savedSeconds) && truncateFirst) {
                    overwriteFlag->pending = NO;
                }
            }
        });
    } else if (_waitingRecords) {
        _waiting = [NSMutableData data];
        _waitingRecords = 0;
    }
    os_unfair_lock_unlock(&_lock);
}
@end

static FileHeader headerOf(NSString *track, NSString *model, int stems) {
    FileHeader header = {{'S', 'G', 'S', 'C'}, kVersion, (uint16_t)stems, kSGSingMaskBands, kSGSingMaskHop, {0}};
    NSData *text = [[NSString stringWithFormat:@"%@|%@", model, track] dataUsingEncoding:NSUTF8StringEncoding];
    CC_SHA256(text.bytes, (CC_LONG)text.length, header.key);
    return header;
}

static NSString *nameOf(FileHeader header) {
    NSMutableString *name = [NSMutableString string];
    for (int i = 0; i < 16; i++) [name appendFormat:@"%02x", header.key[i]];
    return [name stringByAppendingString:@".sing"];
}

void SGSingCacheOpen(NSString *track, NSString *model, int stems, NSString *fuller, void (^done)(SGSingSong *)) {
    SGSingCacheOpenWithMetadata(track, nil, nil, model, nil, stems, fuller, YES, YES, done);
}

void SGSingCacheOpenWithMetadata(NSString *track, NSString *title, NSString *artist, NSString *model, NSString *modelName,
                                 int stems, NSString *fuller, BOOL allowRead, BOOL allowWrite, void (^done)(SGSingSong *)) {
    FileHeader header = headerOf(track, model, stems);
    unsigned deletes = atomic_load(&sg_deletes);
    if (!allowRead && !allowWrite) {
        SGSingSong *ephemeral = [[SGSingSong alloc] initWithFile:nil header:header model:model deletes:deletes
                                                        entryGen:0 writable:NO overwrite:NO track:track title:title artist:artist modelName:modelName];
        dispatch_async(dispatch_get_main_queue(), ^{ done(ephemeral); });
        return;
    }
    FileHeader fullerHeader = allowRead && fuller ? headerOf(track, fuller, kSGSingMostStems) : (FileHeader){0};
    NSString *name = nameOf(header), *fullerName = allowRead && fuller ? nameOf(fullerHeader) : nil;
    dispatch_async(queue(), dispatch_block_create_with_qos_class(DISPATCH_BLOCK_ENFORCE_QOS_CLASS, QOS_CLASS_USER_INITIATED, 0, ^{
        uint64_t entryGen = [sg_entryGen[name] unsignedLongLongValue];
        os_unfair_lock_lock(&sg_openLock);
        SGSingSong *song = [sg_open objectForKey:name];
        os_unfair_lock_unlock(&sg_openLock);
        BOOL reusable = song && !song.isInvalidated && song.stems == stems && song.deletes == deletes &&
                        song.entryGen == entryGen && song.writable == allowWrite && song.readable == allowRead &&
                        (song.fullerName == fullerName || [song.fullerName isEqualToString:fullerName]) &&
                        (allowRead || song.savedSeconds == 0);
        if (!reusable) {
            NSURL *file = [folder() URLByAppendingPathComponent:name];
            song = [[SGSingSong alloc] initWithFile:file header:header model:model deletes:deletes
                                           entryGen:entryGen writable:allowWrite overwrite:!allowRead
                                              track:track title:title artist:artist modelName:modelName];
            if (allowRead) {
                [song read:file header:header fuller:NO];
                if (song.full) {
                    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
                    song = [[SGSingSong alloc] initWithFile:file header:header model:model deletes:deletes
                                                   entryGen:entryGen writable:allowWrite overwrite:NO
                                                      track:track title:title artist:artist modelName:modelName];
                }
            }
            song.fullerName = fullerName;
            if (fullerName) [song read:[folder() URLByAppendingPathComponent:fullerName] header:fullerHeader fuller:YES];
            os_unfair_lock_lock(&sg_openLock);
            if (!sg_open) sg_open = [NSMapTable strongToWeakObjectsMapTable];
            [sg_open setObject:song forKey:name];
            os_unfair_lock_unlock(&sg_openLock);
        }
        double ownSeconds = song.ownSavedSeconds;
        if (allowRead && ownSeconds > 0) {
            long long bytes = sizeOf(song.file);
            if (bytes > 0) updateManifestEntry(name, track, title, artist, modelName ?: model, stems, ownSeconds, bytes);
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(song); });
    }));
}

void SGSingCacheReopen(SGSingSong *song) {
    NSString *name = song.file.lastPathComponent;
    [song flush];
    os_unfair_lock_lock(&sg_openLock);
    if (song && name && [sg_open objectForKey:name] == song) [sg_open removeObjectForKey:name];
    os_unfair_lock_unlock(&sg_openLock);
}

void SGSingCacheDelete(void) {
    NSURL *url = folder();
    atomic_fetch_add(&sg_deletes, 1);
    dispatch_async(queue(), ^{
        os_unfair_lock_lock(&sg_openLock);
        for (NSString *key in [sg_open.keyEnumerator allObjects]) [[sg_open objectForKey:key] invalidate];
        [sg_open removeAllObjects];
        os_unfair_lock_unlock(&sg_openLock);
        [sg_manifest removeAllObjects];
        [sg_entryGen removeAllObjects];
        if (url) [NSFileManager.defaultManager removeItemAtURL:url error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{ sg_summary = nil; });
    });
}

void SGSingCacheDeleteEntry(NSString *filename, dispatch_block_t done) {
    if (!filename.length) {
        if (done) dispatch_async(dispatch_get_main_queue(), done);
        return;
    }
    NSString *name = [filename.lastPathComponent copy];
    dispatch_async(queue(), ^{
        if (!sg_entryGen) sg_entryGen = [NSMutableDictionary dictionary];
        sg_entryGen[name] = @([sg_entryGen[name] unsignedLongLongValue] + 1);
        os_unfair_lock_lock(&sg_openLock);
        SGSingSong *open = [sg_open objectForKey:name];
        if (open) {
            [open invalidate];
            [sg_open removeObjectForKey:name];
        }
        for (NSString *key in sg_open.keyEnumerator.allObjects) {
            if ([[sg_open objectForKey:key].fullerName isEqualToString:name]) [sg_open removeObjectForKey:key];
        }
        os_unfair_lock_unlock(&sg_openLock);
        NSURL *file = [folder() URLByAppendingPathComponent:name];
        if (file) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
        reconcileManifest();
        [sg_manifest removeObjectForKey:name];
        saveManifest();
        dispatch_async(dispatch_get_main_queue(), ^{
            sg_summary = nil;
            if (done) done();
        });
    });
}

NSArray<SGSingMaskManifestEntry *> *SGSingCacheEntries(void) {
    __block NSMutableArray<SGSingMaskManifestEntry *> *result = [NSMutableArray array];
    dispatch_sync(queue(), ^{
        reconcileManifest();
        for (NSString *key in sg_manifest) {
            NSDictionary *raw = sg_manifest[key];
            SGSingMaskManifestEntry *entry = [SGSingMaskManifestEntry new];
            entry.filename = key;
            entry.track = [raw[@"track"] isKindOfClass:NSString.class] ? raw[@"track"] : nil;
            entry.title = [raw[@"title"] isKindOfClass:NSString.class] ? raw[@"title"] : nil;
            entry.artist = [raw[@"artist"] isKindOfClass:NSString.class] ? raw[@"artist"] : nil;
            entry.model = [raw[@"model"] isKindOfClass:NSString.class] ? raw[@"model"] : nil;
            entry.stems = [raw[@"stems"] isKindOfClass:NSNumber.class] ? [raw[@"stems"] intValue] : 1;
            entry.savedSeconds = [raw[@"savedSeconds"] isKindOfClass:NSNumber.class] ? [raw[@"savedSeconds"] doubleValue] : 0;
            entry.bytes = [raw[@"bytes"] isKindOfClass:NSNumber.class] ? [raw[@"bytes"] longLongValue] : 0;
            entry.lastAccessed = [raw[@"lastAccessed"] isKindOfClass:NSNumber.class] ? [raw[@"lastAccessed"] doubleValue] : 0;
            [result addObject:entry];
        }
        [result sortUsingComparator:^NSComparisonResult(SGSingMaskManifestEntry *a, SGSingMaskManifestEntry *b) {
            if (a.lastAccessed != b.lastAccessed) return a.lastAccessed > b.lastAccessed ? NSOrderedAscending : NSOrderedDescending;
            return [a.filename compare:b.filename];
        }];
    });
    return result;
}

void SGSingCacheSetLimitMB(NSInteger limitMB) {
    long long bytes = (long long)MAX(50, limitMB) * 1000LL * 1000LL;
    dispatch_async(queue(), ^{
        sg_limit = bytes;
        makeRoom();
        dispatch_async(dispatch_get_main_queue(), ^{ sg_summary = nil; });
    });
}

NSString *SGSingCacheSummary(void) {
    if (sg_summary) return sg_summary;
    NSArray<NSURL *> *all = files();
    if (!all.count) return nil;
    long long bytes = 0;
    for (NSURL *file in all) bytes += sizeOf(file);
    return sg_summary = [NSString stringWithFormat:@"%lu · %@", (unsigned long)all.count,
            [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile]];
}

void SGSingCacheUse(NSURL *url, long long limit) {
    dispatch_sync(queue(), ^{
        sg_folder = url;
        sg_limit = limit;
        os_unfair_lock_lock(&sg_openLock);
        [sg_open removeAllObjects];
        os_unfair_lock_unlock(&sg_openLock);
        sg_manifest = nil;
    });
    sg_summary = nil;
}

void SGSingCacheWait(void) {
    dispatch_sync(queue(), ^{});
}
