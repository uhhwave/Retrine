#import "SGSpotifyCounts.h"
#import "SGSpotifyTrack.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Core/SGDataRoot.h"
#import "Core/SGLog.h"

static const NSUInteger kMaxCacheBytes = 2 * 1024 * 1024, kCachedAlbums = 64, kCachedTracks = 2048;
static const NSTimeInterval kCountLifetimeSeconds = 24 * 60 * 60, kUnavailableLifetimeSeconds = 5 * 60;
static const uint64_t kPlayCountExtension = 185;

NSString *SGSpotifyTrackFromMenu(NSString *identifier) {
    if (![identifier hasPrefix:SGAlbumQueueButtonPrefix]) return nil;
    NSString *uri = [@"spotify:track:" stringByAppendingString:[identifier substringFromIndex:SGAlbumQueueButtonPrefix.length]];
    return SGSpotifyValidURI(uri, @"track") ? uri : nil;
}

// Preflight without allocating a field object for each attacker-controlled tag.
static BOOL skipVarint(const uint8_t *bytes, NSUInteger length, NSUInteger *at, uint64_t *value) {
    *value = 0;
    for (NSUInteger shift = 0; shift < 64 && *at < length; shift += 7) {
        uint8_t byte = bytes[(*at)++];
        if (shift == 63 && (byte & 0xfe)) return NO;
        *value |= (uint64_t)(byte & 127) << shift;
        if (!(byte & 128)) return YES;
    }
    return NO;
}

static const NSUInteger kMaxEnvelopeFields = 16, kMaxReplyDepth = 5;
static NSArray *limitedMessage(NSData *data, NSUInteger depth, NSUInteger fieldsLimit) {
    if (!data || depth > kMaxReplyDepth) return nil;
    const uint8_t *bytes = data.bytes;
    NSUInteger at = 0, fields = 0;
    while (at < data.length) {
        if (++fields > fieldsLimit) return nil;
        uint64_t tag, size;
        if (!skipVarint(bytes, data.length, &at, &tag) || !(tag >> 3)) return nil;
        switch (tag & 7) {
            case 0:
                if (!skipVarint(bytes, data.length, &at, &size)) return nil;
                continue;
            case 1: size = 8; break;
            case 5: size = 4; break;
            case 2:
                if (!skipVarint(bytes, data.length, &at, &size)) return nil;
                break;
            default: return nil;
        }
        if (size > data.length - at) return nil;
        at += (NSUInteger)size;
    }
    return SGPBParse(data);
}

static NSArray *message(NSArray *fields, uint32_t number, NSUInteger depth) {
    SGPBField *field = SGPBFirst(fields, number);
    return field.wire == 2 ? limitedMessage(field.payload, depth, kMaxEnvelopeFields) : nil;
}

NSDictionary<NSString *, NSNumber *> *SGSpotifyCountsInReply(NSData *data, NSArray<NSString *> *tracks) {
    if (!data.length || data.length > SGSpotifyMetadataMaxResponseBytes || tracks.count > SGSpotifyCountBatchLimit) return nil;
    NSArray *root = limitedMessage(data, 0, kMaxEnvelopeFields);
    if (!root) return nil;
    NSSet *wanted = [NSSet setWithArray:tracks];
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableDictionary *counts = [NSMutableDictionary dictionary];
    NSUInteger entries = 0;
    BOOL countExtension = NO, failedEntity = NO;
    for (SGPBField *arrayField in root) {
        if (arrayField.number != 2) continue;
        if (arrayField.wire != 2) return nil;
        NSArray *array = limitedMessage(arrayField.payload, 1, SGSpotifyCountBatchLimit + kMaxEnvelopeFields);
        if (!array) return nil;
        for (SGPBField *field in array) {
            if (field.number == 3 && ++entries > 2 * SGSpotifyCountBatchLimit) return nil;
        }
        SGPBField *kind = SGPBFirst(array, 2);
        if (!kind || kind.wire != 0 || kind.varint != kPlayCountExtension) continue;
        countExtension = YES;
        if (SGPBFirst(array, 1) && !message(array, 1, 2)) return nil;
        SGPBField *providerStatus = SGPBFirst(message(array, 1, 2), 1);
        if (providerStatus && (providerStatus.wire != 0 || providerStatus.varint != 200)) return nil;
        for (SGPBField *entryField in array) {
            if (entryField.number != 3) continue;
            if (entryField.wire != 2) return nil;
            NSArray *entry = limitedMessage(entryField.payload, 2, kMaxEnvelopeFields);
            if (!entry) return nil;
            NSString *uri = SGPBText(SGPBFirst(entry, 2));
            if (![wanted containsObject:uri ?: @""]) continue;
            if ([seen containsObject:uri]) return nil;
            [seen addObject:uri];
            SGPBField *status = SGPBFirst(message(entry, 1, 3), 1);
            if (!status || status.wire != 0) return nil;
            if (status.varint != 200) {
                failedEntity = YES;
                continue;
            }
            NSArray *any = message(entry, 3, 3);
            if (!any) return nil;
            SGPBField *value = SGPBFirst(any, 2);
            if (!value) continue;
            if (value.wire != 2) return nil;
            NSArray *payload = limitedMessage(value.payload, 4, kMaxEnvelopeFields);
            if (!payload) return nil;
            SGPBField *count = SGPBFirst(payload, 3);
            if (count && count.wire == 2) {
                NSArray *wrapped = limitedMessage(count.payload, 5, kMaxEnvelopeFields);
                if (!wrapped) return nil;
                count = SGPBFirst(wrapped, 1);
            }
            if (count && count.wire != 0) return nil;
            NSNumber *number = count && count.varint <= LLONG_MAX ? @(count.varint) : nil;
            if (number) counts[uri] = number;
        }
    }
    // Albums cache a whole response: don't turn an entirely failed batch into a day-long hit.
    if (failedEntity && !counts.count) return nil;
    return countExtension ? counts : nil;
}

void SGSpotifyFetchCounts(NSArray<NSString *> *tracks, SGSpotifyCountTransport transport,
                          dispatch_queue_t queue, SGSpotifyCountsReply done) {
    if (!tracks.count || tracks.count > SGSpotifyCountBatchLimit) { done(nil); return; }
    NSData *body = SGSpotifyExtensionRequest(tracks, @[@(SGSpotifyTrackV4), @(kPlayCountExtension)]);
    transport(SGSpotifyExtendedMetadataPath, body, ^(NSData *reply, NSInteger status, NSError *error) {
        dispatch_async(queue, ^{
            done(status == 200 && !error ? SGSpotifyCountsInReply(reply, tracks) : nil);
        });
    });
}

static BOOL validCounts(id counts) {
    if (![counts isKindOfClass:NSDictionary.class] || [counts count] > SGSpotifyCountBatchLimit) return NO;
    for (id uri in counts) {
        id number = counts[uri];
        if (!SGSpotifyValidURI(uri, @"track") || ![number isKindOfClass:NSNumber.class] ||
            CFGetTypeID((__bridge CFTypeRef)number) == CFBooleanGetTypeID() ||
            [number doubleValue] < 0 || [number unsignedLongLongValue] > (unsigned long long)LLONG_MAX ||
            floor([number doubleValue]) != [number doubleValue]) return NO;
    }
    return YES;
}

@implementation SGSpotifyCountsCache {
    NSURL *_url;
    BOOL _albums;
    NSUInteger _limit;
    NSMutableDictionary *_records;
}
- (instancetype)initWithURL:(NSURL *)url albums:(BOOL)albums {
    if (!(self = [super init])) return nil;
    _url = url;
    _albums = albums;
    _limit = albums ? kCachedAlbums : kCachedTracks;
    return self;
}
- (void)readCache {
    if (_records) return;
    _records = [NSMutableDictionary dictionary];
    NSNumber *size;
    [_url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    if (!size || size.unsignedLongLongValue > kMaxCacheBytes) return;
    NSData *data = [NSData dataWithContentsOfURL:_url];
    id records = data.length && data.length <= kMaxCacheBytes ?
        [NSPropertyListSerialization propertyListWithData:data options:0 format:nil error:nil] : nil;
    if (![records isKindOfClass:NSDictionary.class] || [records count] > _limit) return;
    for (NSString *uri in records) {
        id record = records[uri];
        if (!SGSpotifyValidURI(uri, _albums ? @"album" : @"track") || ![record isKindOfClass:NSDictionary.class] ||
            ![record[@"expires"] isKindOfClass:NSDate.class] || ![record[@"saved"] isKindOfClass:NSDate.class] ||
            !validCounts(record[@"counts"])) continue;
        NSDictionary *counts = record[@"counts"];
        if (!_albums && counts.count && (counts.count != 1 || !counts[uri])) continue;
        if ([record[@"expires"] timeIntervalSinceNow] > 0) _records[uri] = record;
    }
}
- (NSDictionary *)snapshot {
    [self readCache];
    if (_records.count > _limit) {
        NSArray *oldest = [self oldestFirst];
        [_records removeObjectsForKeys:[oldest subarrayWithRange:NSMakeRange(0, _records.count - _limit)]];
    }
    return [_records copy];
}
- (NSArray *)oldestFirst {
    return [_records keysSortedByValueUsingComparator:^NSComparisonResult(id a, id b) {
        return [a[@"saved"] compare:b[@"saved"]];
    }];
}
static NSDictionary *liveCounts(NSDictionary *record) {
    return [record[@"expires"] timeIntervalSinceNow] > 0 ? record[@"counts"] : nil;
}
- (NSDictionary *)countsForURI:(NSString *)uri {
    [self readCache];
    return liveCounts(_records[uri]);
}
- (void)storeCounts:(NSDictionary *)counts forURI:(NSString *)uri {
    [self readCache];
    NSDate *now = NSDate.date;
    _records[uri] = @{@"counts": counts ?: @{}, @"saved": now,
        @"expires": [now dateByAddingTimeInterval:counts ? kCountLifetimeSeconds : kUnavailableLifetimeSeconds]};
}
- (void)save {
    NSArray *oldest = nil;
    NSUInteger index = 0;
    NSData *data;
    while (_records.count) {
        if (_records.count <= _limit) {
            data = [NSPropertyListSerialization dataWithPropertyList:_records format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
            if (data && data.length <= kMaxCacheBytes) break;
        }
        if (!oldest) oldest = [self oldestFirst];
        [_records removeObjectForKey:oldest[index++]];
    }
    if (!_records.count || !_url) return;
    NSError *error;
    BOOL directory = [NSFileManager.defaultManager createDirectoryAtURL:_url.URLByDeletingLastPathComponent
                                          withIntermediateDirectories:YES attributes:nil error:&error];
    if (!directory || ![data writeToURL:_url options:NSDataWritingAtomic error:&error])
        NSLog(@"[spotifyglass] play counts: cache write failed: %@", error.localizedDescription);
}
@end

typedef NSString *(^SGCountListener)(NSDictionary *result);
static const NSUInteger kMaxWaitingRows = 128;
// Collect neighboring layouts and discard transient rows during fast scrolling.
static const int64_t kBatchWindowMillis = 150;
static const int64_t kTrackSaveDelaySeconds = 2;

@implementation SGSpotifyTrackCounts {
    SGSpotifyCountTransport _transport;
    SGSpotifyCountsCache *_cache;
    dispatch_queue_t _queue;
    NSMutableArray<SGCountListener> *_waiting;
    NSDictionary *_snapshot;
    NSObject *_pendingSave;
    BOOL _busy;
}
+ (instancetype)shared {
    static SGSpotifyTrackCounts *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [[self alloc] initWithCacheURL:[SGDataRoot(NSCachesDirectory) URLByAppendingPathComponent:@"TrackCounts.plist"]
            transport:^(NSString *path, NSData *body, SGSpotifyMetadataReply done) { SGSpotifyMetadataRequest(path, body, done); }];
    });
    return shared;
}
- (instancetype)initWithCacheURL:(NSURL *)url transport:(SGSpotifyCountTransport)transport {
    if (!(self = [super init])) return nil;
    _cache = [[SGSpotifyCountsCache alloc] initWithURL:url albums:NO];
    _transport = [transport copy];
    _queue = dispatch_queue_create("retrine.track-counts", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    _waiting = [NSMutableArray array];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(enteredBackground:)
                                              name:@"UIApplicationDidEnterBackgroundNotification" object:nil];
    dispatch_async(_queue, ^{
        NSDictionary *snapshot = [self->_cache snapshot];
        dispatch_async(dispatch_get_main_queue(), ^{ [self publish:snapshot]; });
    });
    return self;
}
- (void)enteredBackground:(NSNotification *)notification {
    dispatch_async(_queue, ^{ [self flushPendingSave]; });
}
- (void)flushPendingSave {
    if (!_pendingSave) return;
    _pendingSave = nil;
    [_cache save];
}
- (void)schedulePersistence:(dispatch_block_t)save onQueue:(dispatch_queue_t)queue {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kTrackSaveDelaySeconds * NSEC_PER_SEC), queue, save);
}
- (void)markDirty {
    if (_pendingSave) return;
    NSObject *token = _pendingSave = [NSObject new];
    [self schedulePersistence:^{
        if (self->_pendingSave == token) [self flushPendingSave];
    } onQueue:_queue];
}
- (void)loadTrack:(NSString *)uri current:(BOOL (^)(void))current completion:(void (^)(NSNumber *))done {
    if (!SGSpotifyValidURI(uri, @"track")) { done(nil); return; }
    NSDictionary *hit = liveCounts(_snapshot[uri]);
    if (hit) {
        if (current()) done(hit[uri]);
        return;
    }
    if (_waiting.count >= kMaxWaitingRows) {
        NSIndexSet *stale = [_waiting indexesOfObjectsPassingTest:^BOOL(SGCountListener listener, NSUInteger i, BOOL *stop) {
            return !listener(nil);
        }];
        [_waiting removeObjectsAtIndexes:stale];
        if (_waiting.count >= kMaxWaitingRows) { done(nil); return; }
    }
    [_waiting addObject:^NSString *(NSDictionary *result) {
        if (!current()) return nil;
        if (result) done(result[uri]);
        return uri;
    }];
    [self schedule];
}
- (void)publish:(NSDictionary *)snapshot {
    _snapshot = snapshot;
    NSArray *listeners = _waiting;
    _waiting = [NSMutableArray array];
    for (SGCountListener listener in listeners) {
        NSString *uri = listener(nil);
        if (!uri) continue;
        NSDictionary *hit = liveCounts(snapshot[uri]);
        if (hit) listener(hit);
        else [_waiting addObject:listener];
    }
    _busy = NO;
    [self schedule];
}
- (void)schedule {
    if (!_snapshot || _busy || !_waiting.count) return;
    _busy = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kBatchWindowMillis * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        NSArray *listeners = self->_waiting;
        self->_waiting = [NSMutableArray array];
        NSMutableOrderedSet *tracks = [NSMutableOrderedSet orderedSet];
        for (SGCountListener listener in listeners) {
            NSString *uri = listener(nil);
            if (uri) [tracks addObject:uri];
        }
        dispatch_async(self->_queue, ^{
            NSArray *missing = tracks.array;
#if DEBUG || SG_DRIVER
            if (missing.count) SGLog(@"track counts: request kind=%llu tracks=%lu",
                (unsigned long long)kPlayCountExtension, (unsigned long)missing.count);
#endif
            SGSpotifyFetchCounts(missing, self->_transport, self->_queue, ^(NSDictionary *counts) {
#if DEBUG || SG_DRIVER
                if (missing.count) SGLog(@"track counts: result kind=%llu matched=%lu/%lu%@",
                    (unsigned long long)kPlayCountExtension, (unsigned long)counts.count, (unsigned long)missing.count,
                    counts ? @"" : @" failed");
#endif
                for (NSString *uri in missing) {
                    NSNumber *count = counts[uri];
                    [self->_cache storeCounts:count ? @{uri: count} : nil forURI:uri];
                }
                NSDictionary *snapshot = [self->_cache snapshot];
                if (missing.count) [self markDirty];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self publish:snapshot];
                    for (SGCountListener listener in listeners) listener(counts ?: @{});
                });
            });
        });
    });
}
@end
