#import "AlbumSpotifyCounts.h"
#import "AlbumCountdown.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumTracks.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"
#import "Core/SGDataRoot.h"
#import "Core/SGLog.h"

static const NSUInteger kMaxUpcomingAlbums = 64;
static const NSUInteger kMaxPendingAlbums = 16, kMaxAlbumWaiters = 16;

@implementation SGRAlbumTrackIndex {
    NSDictionary *_byURI, *_byTitle;
}
+ (instancetype)fromMetadata:(NSData *)json {
    NSMutableOrderedSet *tracks = [NSMutableOrderedSet orderedSet];
    NSMutableDictionary *uris = [NSMutableDictionary dictionary], *names = [NSMutableDictionary dictionary];
    __block BOOL allTitlesKnown = YES;
    __block NSUInteger highest = 0, count = 0;
    NSDictionary *album = SGSpotifyVisitAlbum(json, ^BOOL(NSString *uri, NSString *name, NSUInteger position) {
        [tracks addObject:uri];
        NSNumber *number = @(position);
        uris[uri] = uris[uri] ? @0 : number;
        if (name.length) names[name] = names[name] ? @0 : number;
        else allTitlesKnown = NO;
        highest = MAX(highest, position);
        count++;
        return tracks.count <= SGSpotifyCountBatchLimit;
    });
    if (!album || !tracks.count) return nil;
    SGRAlbumTrackIndex *index = [self new];
    index->_tracks = tracks.array;
    index->_trackCount = count;
    id year = [album[@"date"] isKindOfClass:NSDictionary.class] ? album[@"date"][@"year"] : nil;
    if ([year isKindOfClass:NSNumber.class] && [year integerValue] > 0) index->_releaseYear = year;
    index->_releaseDate = SGRAlbumReleaseDate(album[@"date"]);
    index->_highestNumber = highest;
    index->_byURI = uris;
    index->_byTitle = allTitlesKnown ? names : nil;
    return index;
}
- (NSNumber *)numberForURI:(NSString *)uri title:(NSString *)title {
    NSNumber *number = uri ? _byURI[uri] : title ? _byTitle[title] : nil;
    return number.unsignedIntegerValue ? number : nil;
}
@end

NSArray<NSString *> *SGRAlbumMetadataTracks(NSData *json) {
    return [SGRAlbumTrackIndex fromMetadata:json].tracks;
}

NSNotificationName const SGRAlbumReleaseDateDidChange = @"SGRAlbumReleaseDateDidChange";
static NSCache<NSString *, NSDate *> *upcoming;

NSDate *SGRAlbumKnownReleaseDate(NSString *uri) {
    return uri ? [upcoming objectForKey:uri] : nil;
}

static void rememberRelease(NSString *uri, NSDate *date) {
    NSDate *previous = SGRAlbumKnownReleaseDate(uri);
    if (!date || [previous isEqual:date]) return;
    if (date.timeIntervalSinceNow > 0) {
        if (!upcoming) {
            upcoming = [NSCache new];
            upcoming.countLimit = kMaxUpcomingAlbums;
        }
        [upcoming setObject:date forKey:uri];
    } else if (previous) {
        [upcoming removeObjectForKey:uri];
    } else return;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRAlbumReleaseDateDidChange object:uri];
}

@implementation SGRAlbumCountsStore {
    SGSpotifyCountsCache *_cache;
    SGSpotifyCountTransport _transport;
    dispatch_queue_t _queue;
    NSMutableDictionary *_pending, *_pendingIndexes;
}
- (instancetype)initWithCacheURL:(NSURL *)url transport:(SGSpotifyCountTransport)transport {
    if (!(self = [super init])) return nil;
    _cache = [[SGSpotifyCountsCache alloc] initWithURL:url albums:YES];
    _transport = [transport copy];
    _queue = dispatch_queue_create("retrine.album-counts", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    _pending = [NSMutableDictionary dictionary];
    _pendingIndexes = [NSMutableDictionary dictionary];
    return self;
}
- (void)finishAlbum:(NSString *)uri counts:(NSDictionary *)counts {
    [_cache storeCounts:counts forURI:uri];
    [_cache save];
    NSArray *waiters = [_pending[uri] copy];
    [_pending removeObjectForKey:uri];
    dispatch_async(dispatch_get_main_queue(), ^{
        for (SGSpotifyCountsReply done in waiters) done(counts);
    });
}
- (void)loadTrackIndex:(NSString *)uri completion:(void (^)(SGRAlbumTrackIndex *))done {
    NSString *path = SGSpotifyAlbumMetadataPath(uri);
    if (!path) { done(nil); return; }
    dispatch_async(_queue, ^{
        NSMutableArray *waiters = self->_pendingIndexes[uri];
        if (waiters) {
            if (waiters.count < kMaxAlbumWaiters) [waiters addObject:[done copy]];
            else dispatch_async(dispatch_get_main_queue(), ^{ done(nil); });
            return;
        }
        if (self->_pendingIndexes.count >= kMaxPendingAlbums) {
            dispatch_async(dispatch_get_main_queue(), ^{ done(nil); });
            return;
        }
        self->_pendingIndexes[uri] = [NSMutableArray arrayWithObject:[done copy]];
        self->_transport(path, nil, ^(NSData *json, NSInteger status, NSError *error) {
            dispatch_async(self->_queue, ^{
                SGRAlbumTrackIndex *index = status == 200 && !error ? [SGRAlbumTrackIndex fromMetadata:json] : nil;
                NSArray *callbacks = self->_pendingIndexes[uri];
                [self->_pendingIndexes removeObjectForKey:uri];
                dispatch_async(dispatch_get_main_queue(), ^{
                    rememberRelease(uri, index.releaseDate);
                    for (void (^callback)(SGRAlbumTrackIndex *) in callbacks) callback(index);
                });
            });
        });
    });
}
- (void)loadExplicitRating:(SGRAlbumTrackIndex *)index completion:(void (^)(NSNumber *))done {
    NSData *body = SGSpotifyExtensionRequest(index.tracks, @[@(SGSpotifyTrackV4)]);
    _transport(SGSpotifyExtendedMetadataPath, body, ^(NSData *reply, NSInteger status, NSError *error) {
        dispatch_async(self->_queue, ^{
            enum { kTrackExplicit = 9 };
            NSSet *wanted = [NSSet setWithArray:index.tracks];
            NSMutableDictionary<NSString *, NSNumber *> *ratings = [NSMutableDictionary dictionary];
            __block NSUInteger explicit = 0, clean = 0, omitted = 0;
            __block NSString *invalid = nil;
            NSString *failure = error ? @"transport error" : status != 200 ? @"HTTP error" : nil;
            if (!failure) failure = SGSpotifyVisitTracks(reply, wanted, ^BOOL(NSString *uri, NSArray *track) {
                if (!track.count) { invalid = @"empty Track"; return NO; }
                // Track.explicit is an optional proto2 bool: absent means false on a decoded Track.
                SGPBField *flag = nil;
                for (SGPBField *field in track) {
                    if (field.number != kTrackExplicit) continue;
                    if (field.wire != 0 || field.varint > 1 || (flag && flag.varint != field.varint)) {
                        invalid = @"invalid or conflicting explicit field";
                        return NO;
                    }
                    flag = field;
                }
                NSNumber *value = @(flag.varint == 1);
                if (ratings[uri]) {
                    if (![ratings[uri] isEqual:value]) invalid = @"conflicting track ratings";
                    return NO;
                }
                ratings[uri] = value;
                if (!flag) omitted++;
                else if (value.boolValue) explicit++;
                else clean++;
                return NO;
            });
            failure = failure ?: invalid;
            if (!failure && (!wanted.count || ratings.count != wanted.count)) failure = @"incomplete track coverage";
            NSNumber *rating = failure ? nil : @(explicit > 0);
            SGLog(@"album notes: TRACK_V4 HTTP=%ld error=%ld matched=%lu/%lu explicit=%lu clean=%lu omitted=%lu outcome=%@",
                (long)status, (long)error.code, (unsigned long)ratings.count, (unsigned long)wanted.count,
                (unsigned long)explicit, (unsigned long)clean, (unsigned long)omitted,
                failure ?: (explicit ? @"explicit" : @"clean"));
            dispatch_async(dispatch_get_main_queue(), ^{ done(rating); });
        });
    });
}
- (void)loadAlbum:(NSString *)uri completion:(SGSpotifyCountsReply)done {
    NSString *path = SGSpotifyAlbumMetadataPath(uri);
    if (!path) { done(nil); return; }
    dispatch_async(_queue, ^{
        NSDictionary *cached = [self->_cache countsForURI:uri];
        if (cached) {
            dispatch_async(dispatch_get_main_queue(), ^{ done(cached); });
            return;
        }
        NSMutableArray *waiters = self->_pending[uri];
        if (waiters) {
            if (waiters.count < kMaxAlbumWaiters) [waiters addObject:[done copy]];
            else dispatch_async(dispatch_get_main_queue(), ^{ done(nil); });
            return;
        }
        if (self->_pending.count >= kMaxPendingAlbums) {
            dispatch_async(dispatch_get_main_queue(), ^{ done(nil); });
            return;
        }
        self->_pending[uri] = [NSMutableArray arrayWithObject:[done copy]];
        [self loadTrackIndex:uri completion:^(SGRAlbumTrackIndex *index) {
            dispatch_async(self->_queue, ^{
                SGSpotifyFetchCounts(index.tracks, self->_transport, self->_queue, ^(NSDictionary *counts) {
                    [self finishAlbum:uri counts:counts];
                });
            });
        }];
    });
}
@end

SGRAlbumCountsStore *SGRAlbumSpotifyCountsStore(void) {
    static SGRAlbumCountsStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *base = SGDataRoot(NSCachesDirectory);
        if (base) store = [[SGRAlbumCountsStore alloc] initWithCacheURL:[base URLByAppendingPathComponent:@"AlbumCounts.plist"]
            transport:^(NSString *path, NSData *body, SGSpotifyMetadataReply done) { SGSpotifyMetadataRequest(path, body, done); }];
    });
    return store;
}

@implementation SGRAlbumCountPage {
    SGRAlbumCountsStore *_store;
    NSUInteger _generation;
}
- (instancetype)initWithStore:(SGRAlbumCountsStore *)store {
    if (!(self = [super init])) return nil;
    _store = store;
    return self;
}
- (void)followAlbum:(NSString *)uri changed:(dispatch_block_t)changed {
    if ([_albumURI isEqual:uri] || (!_albumURI && !uri)) return;
    _albumURI = [uri copy];
    _counts = nil;
    NSUInteger generation = ++_generation;
    changed();
    if (!SGSpotifyAlbumMetadataPath(uri)) return;
    __weak SGRAlbumCountPage *weakSelf = self;
    [_store loadAlbum:uri completion:^(NSDictionary *counts) {
        SGRAlbumCountPage *page = weakSelf;
        if (!page || page->_generation != generation) return;
        page->_counts = [counts copy];
        changed();
    }];
}
@end
