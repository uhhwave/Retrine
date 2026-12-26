#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import "Redesigned/Album/AlbumSpotifyCounts.h"
#import "Core/SGPrefs.h"
#import "Shared/SpotifyMetadata/SGStreamNumber.h"
#import "Shared/SongStats/SongStats.h"

@interface UIView : NSObject
@property (nonatomic, weak) UIView *window;
@property (nonatomic, copy) NSString *streams;
@end
@implementation UIView
- (BOOL)isDescendantOfView:(UIView *)cell { return self.window == cell; }
@end
static void SGShowStreams(UIView *row, NSString *number) { row.streams = number; }
#import "Shared/SongStats/StreamBinding.inc"

BOOL SGRPageFullCover(NSString *key);
static NSString *const album = @"spotify:album:0000000000000000000001";
static NSString *const one = @"spotify:track:0000000000000000000001";
static NSString *const two = @"spotify:track:0000000000000000000002";
static NSString *const missing = @"spotify:track:0000000000000000000003";
static NSString *const albumKey = @"spotifyglass.redesign.album.fullCover";
static NSString *const playlistKey = @"spotifyglass.redesign.playlist.fullCover";
static NSString *const legacyKey = @"spotifyglass.redesign.fullBleedCovers";
static NSString *const migratedKey = @"spotifyglass.redesign.fullBleedCovers.migrated";
static NSUInteger checks;

static void check(BOOL ok, NSString *why) {
    if (!ok) { fprintf(stderr, "FAIL %s\n", why.UTF8String); exit(1); }
    checks++;
}
static void waitFor(BOOL (^finished)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:45];
    while (!finished() && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    check(finished(), @"asynchronous result completed");
}
static NSData *json(id value) {
    return [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
}
static NSData *metadata(void) {
    return json(@{@"disc": @[
        @{@"track": @[@{@"uri": one}, @{@"gid": @"00000000000000000000000000000002"}]},
        @{@"track": @[@{@"uri": one}, @{@"uri": missing}]}]});
}
static SGPBField *entry(NSString *uri, NSData *payload, NSUInteger status) {
    NSData *any = SGPBSerialize(@[SGPBString(1, @"fixture.PlayCount"), SGPBBytes(2, payload)]);
    return SGPBBytes(3, SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, status)])),
        SGPBString(2, uri), SGPBBytes(3, any)]));
}
static NSData *replyWith(NSArray *entries, NSUInteger kind) {
    return SGPBSerialize(@[SGPBBytes(2, SGPBSerialize([@[SGPBVarint(2, kind)] arrayByAddingObjectsFromArray:entries]))]);
}
static NSArray *validEntries(void) {
    // Independent literal wire bytes: field 3 = 12,345; field 3 -> field 1 = 300.
    const uint8_t scalar[] = {0x18, 0xb9, 0x60}, wrapped[] = {0x1a, 0x03, 0x08, 0xac, 0x02};
    return @[entry(one, [NSData dataWithBytes:scalar length:sizeof(scalar)], 200),
             entry(two, [NSData dataWithBytes:wrapped length:sizeof(wrapped)], 200)];
}
static NSData *reply(void) {
    return replyWith(validEntries(), 185);
}
static NSData *mixedReply(void) {
    SGPBField *missingEntry = SGPBBytes(3, SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 404)])),
                                                           SGPBString(2, missing)]));
    NSArray *valid = validEntries();
    return replyWith(@[SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 200)])), valid[0], missingEntry, valid[1]], 185);
}
// The live transport must not run in a fixture-only check.
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    check(NO, @"no live transport");
    return ^{};
}
static NSDictionary *load(SGRAlbumCountsStore *store, NSString *uri) {
    __block BOOL ready = NO;
    __block NSDictionary *result;
    [store loadAlbum:uri completion:^(NSDictionary *counts) {
        check(NSThread.isMainThread, @"results delivered on main");
        result = counts;
        ready = YES;
    }];
    waitFor(^BOOL{ return ready; });
    return result;
}
static void coverChecks(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    for (NSString *key in @[albumKey, playlistKey, legacyKey, migratedKey, SGKeyStock]) [prefs removeObjectForKey:key];
    SGPrefsChanged();
    check(!SGRPageFullCover(albumKey) && SGRPageFullCover(playlistKey), @"fresh install: album card, playlist full screen");
    for (NSNumber *old in @[@NO, @YES]) {
        [prefs removeObjectForKey:migratedKey];
        [prefs removeObjectForKey:albumKey]; [prefs removeObjectForKey:playlistKey];
        [prefs setObject:old forKey:legacyKey]; SGPrefsChanged();
        check(SGRPageFullCover(albumKey) == old.boolValue && SGRPageFullCover(playlistKey) == old.boolValue,
              @"both choices inherit the legacy layout");
        check([[prefs objectForKey:legacyKey] isEqual:old] && [prefs boolForKey:migratedKey],
              @"rollback data retained with a separate migration marker");
        SGSetEnabled(albumKey, !old.boolValue);
        check(SGRPageFullCover(albumKey) != old.boolValue && SGRPageFullCover(playlistKey) == old.boolValue,
              @"later edits do not replay migration");
    }
    [prefs removeObjectForKey:migratedKey];
    [prefs setObject:@NO forKey:legacyKey]; SGSetEnabled(albumKey, YES); [prefs removeObjectForKey:playlistKey];
    check(SGRPageFullCover(albumKey) && !SGRPageFullCover(playlistKey), @"migration preserves an already-chosen page");
    for (int a = 0; a < 2; a++) for (int p = 0; p < 2; p++) {
        SGSetInt(albumKey, a); SGSetInt(playlistKey, p);
        check(SGRPageFullCover(albumKey) == a && SGRPageFullCover(playlistKey) == p, @"four independent cover combinations");
    }
    [prefs removeObjectForKey:playlistKey];
    [prefs setObject:@NO forKey:legacyKey];
    SGPrefsChanged();
    check(SGRPageFullCover(playlistKey), @"retained rollback data is inert even when a destination is absent");
    for (NSString *key in @[albumKey, playlistKey, legacyKey, migratedKey]) [prefs removeObjectForKey:key];
    SGSetEnabled(SGKeyStock, YES);
    check(!SGRPageFullCover(albumKey) && !SGRPageFullCover(playlistKey), @"reset preserves stock fallback");
    [prefs removeObjectForKey:SGKeyStock]; SGPrefsChanged();
}
@interface ManualTrackStore : SGSpotifyTrackCounts
@property (nonatomic, strong) dispatch_queue_t persistenceQueue;
@property (nonatomic, copy) dispatch_block_t deadline;
@property (nonatomic) NSUInteger scheduled;
@end
@implementation ManualTrackStore
- (void)schedulePersistence:(dispatch_block_t)save onQueue:(dispatch_queue_t)queue {
    self.scheduled++;
    self.persistenceQueue = queue;
    self.deadline = save;
}
- (void)fireDeadline {
    dispatch_block_t save = self.deadline;
    self.deadline = nil;
    dispatch_async(self.persistenceQueue, save);
    [self awaitPersistence];
}
- (void)awaitPersistence {
    __block BOOL finished = NO;
    dispatch_async(self.persistenceQueue, ^{
        dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; });
    });
    waitFor(^BOOL { return finished; });
}
@end

static void persistenceChecks(NSURL *dir) {
    NSURL *url = [dir URLByAppendingPathComponent:@"bounded.plist"];
    NSMutableDictionary *seed = [NSMutableDictionary dictionary];
    NSDate *now = NSDate.date;
    for (int i = 1; i <= 2048; i++) {
        NSString *uri = [NSString stringWithFormat:@"spotify:track:%022d", i];
        seed[uri] = @{@"counts": @{uri: @7}, @"saved": [now dateByAddingTimeInterval:-3000 + i],
                      @"expires": [now dateByAddingTimeInterval:i == 2 ? -1 : 3600]};
    }
    check([seed writeToURL:url atomically:YES], @"seed full track cache");
    NSData *original = [NSData dataWithContentsOfURL:url];
    __block NSUInteger requests = 0;
    ManualTrackStore *store = [[ManualTrackStore alloc] initWithCacheURL:url transport:^(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
        requests++;
        done(nil, 404, nil);
    }];
    BOOL (^live)(void) = ^BOOL { return YES; };
    __block NSUInteger received = 0;
    void (^negative)(NSNumber *) = ^(NSNumber *count) {
        check(!count && NSThread.isMainThread, @"expired or missing track delivered on main");
        received++;
    };
    [store loadTrack:two current:live completion:negative];
    waitFor(^BOOL { return received == 1; });
    [store loadTrack:two current:live completion:negative];
    check(received == 2 && requests == 1, @"negative entry available immediately before persistence");
    NSString *next = @"spotify:track:0000000000000000002049";
    [store loadTrack:next current:live completion:negative];
    waitFor(^BOOL { return received == 3; });
    [store loadTrack:one current:live completion:negative];
    waitFor(^BOOL { return received == 4; });
    check(requests == 3 && store.scheduled == 1 && [[NSData dataWithContentsOfURL:url] isEqual:original],
          @"oldest row evicted in memory, successive batches keep first deadline without writing");
    [store fireDeadline];
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfURL:url];
    check(saved.count == 2048 && saved[one] && saved[two] && saved[next] && !saved[missing],
          @"one coalesced write contains all batches within the track limit");
    [store loadTrack:missing current:live completion:negative];
    waitFor(^BOOL { return received == 5; });
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidEnterBackgroundNotification" object:nil];
    [store awaitPersistence];
    check([NSDictionary dictionaryWithContentsOfURL:url][missing] != nil, @"background flush precedes deadline");
    NSFileHandle *file = [NSFileHandle fileHandleForReadingFromURL:url error:nil];
    [store fireDeadline];
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil];
    struct stat info;
    check(file && !fstat(file.fileDescriptor, &info) && info.st_ino == attributes.fileSystemFileNumber,
          @"old deadline does not replace the flushed file");
    [file closeFile];
}

static void streamChecks(NSURL *dir) {
    check([SGStreamNumber(@12345678901) isEqual:@"12,345,678,901"] && [SGStreamNumber(@0) isEqual:@"0"] &&
          !SGStreamNumber(nil), @"grouped 64-bit counts distinguish zero from missing");
    NSArray *switches = @[SGKeyPlaylistStreams, SGKeyLikedStreams, SGKeyArtistLikedStreams, SGKeySearchStreams, SGKeyAlbumStreams];
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    for (NSString *key in switches) [prefs removeObjectForKey:key];
    [prefs removeObjectForKey:SGKeyPopularLimit];
    [prefs removeObjectForKey:SGKeyHidePopularStreams];
    SGPrefsChanged();
    check(!SGPopularLimit() && !SGFlag(SGKeyHidePopularStreams, NO), @"artist defaults leave Spotify in control");
    for (NSString *key in switches) {
        check(!SGStreamsEnabled(key, YES) && !SGStreamsEnabled(key, NO), @"new screens start off");
        SGSetEnabled(key, YES);
        check(SGStreamsEnabled(key, YES) && SGStreamsEnabled(key, NO) == ![key isEqual:SGKeyAlbumStreams],
              @"redesigned album keeps its own count source and placement");
        for (NSString *other in switches)
            if (![key isEqual:other]) check(!SGStreamsEnabled(other, YES), @"screen opt-ins stay independent");
        SGSetEnabled(key, NO);
    }
    SGSetInt(SGKeyPopularLimit, 11);
    check(SGPopularLimit() == 0, @"unsupported limit preserves native pagination");
    SGSetInt(SGKeyPopularLimit, 10);
    check(SGPopularLimit() == 10, @"full expanded list is selectable");
    for (NSString *key in switches) [prefs removeObjectForKey:key];
    [prefs removeObjectForKey:SGKeyPopularLimit];
    SGPrefsChanged();

    NSURL *url = [dir URLByAppendingPathComponent:@"tracks.plist"];
    __block SGSpotifyMetadataReply waiting;
    __block NSUInteger delivered = 0;
    SGSpotifyCountTransport transport = ^(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
        dispatch_async(dispatch_get_main_queue(), ^{
            check(!waiting && [path isEqual:@"/extended-metadata/v0/extended-metadata"], @"only one POST may be in flight");
            NSArray *entries = SGPBParse(body);
            NSMutableArray *uris = [NSMutableArray array];
            for (SGPBField *entity in entries) [uris addObject:SGPBText(SGPBFirst(SGPBParse(entity.payload), 1))];
            check([uris isEqual:@[one, two, missing]], @"visible rows form one batch without duplicates or stale rows");
            waiting = done;
        });
    };
    SGSpotifyTrackCounts *store = [[SGSpotifyTrackCounts alloc] initWithCacheURL:url transport:transport];
    UIView *cell = [UIView new], *row = [UIView new];
    cell.window = cell;
    row.window = cell;
    bindTrack(cell, row, one, store);
    BOOL (^live)(void) = ^BOOL { return YES; };
    [store loadTrack:@"spotify:track:0000000000000000000004" current:^BOOL { return NO; }
          completion:^(NSNumber *value) { check(NO, @"discarded row received result"); }];
    __block BOOL attached = YES;
    [store loadTrack:one current:^BOOL { return attached; } completion:^(NSNumber *value) { check(NO, @"reused cell updated"); }];
    void (^first)(NSNumber *) = ^(NSNumber *value) {
        check(NSThread.isMainThread && [value isEqual:@12345], @"duplicate row receives its own count on main");
        delivered++;
    };
    [store loadTrack:one current:live completion:first];
    [store loadTrack:two current:live completion:^(NSNumber *value) {
        check([value isEqual:@300], @"second track decodes independently");
        delivered++;
    }];
    [store loadTrack:missing current:live completion:^(NSNumber *value) {
        check(!value, @"missing counts stay absent");
        delivered++;
    }];
    waitFor(^BOOL { return waiting != nil; });
    [store loadTrack:one current:live completion:first];
    bindTrack(cell, row, two, store);
    attached = NO;
    waiting(mixedReply(), 200, nil);
    waitFor(^BOOL { return delivered == 4; });
    check([row.streams isEqual:@"300"], @"a filtered row rebound during the batch shows its current result on delivery");
    unbind(cell);
    check(!row.streams, @"a detached playlist cell restores its subtitle");
    bindTrack(cell, row, one, store);
    check([row.streams isEqual:@"12,345"], @"scroll-back renders in the same layout without a batch delay");
    UIView *other = [UIView new];
    other.window = cell;
    bindTrack(cell, other, two, store);
    check(!row.streams && [other.streams isEqual:@"300"], @"narrowing a playlist search moves the count to the replacement row");
    bindTrack(cell, row, two, store);
    check(!other.streams && [row.streams isEqual:@"300"], @"broadening the search preserves the same track count");
    waitFor(^BOOL { return [NSFileManager.defaultManager fileExistsAtPath:url.path]; });
    NSDictionary *disk = [NSDictionary dictionaryWithContentsOfURL:url];
    check([disk[one][@"expires"] timeIntervalSinceDate:disk[one][@"saved"]] == 86400 &&
          [disk[two][@"expires"] timeIntervalSinceDate:disk[two][@"saved"]] == 86400 &&
          [disk[missing][@"expires"] timeIntervalSinceDate:disk[missing][@"saved"]] == 300,
          @"mixed batch caches both successes for 24 hours and only the 404 for 5 minutes");
    store = [[SGSpotifyTrackCounts alloc] initWithCacheURL:url transport:transport];
    [store loadTrack:one current:live completion:first];
    [store loadTrack:two current:live completion:^(NSNumber *value) {
        check([value isEqual:@300], @"a valid entry following a 404 survives cache recreation");
        delivered++;
    }];
    [store loadTrack:missing current:live completion:^(NSNumber *value) {
        check(!value, @"negative cache survives recreation");
        delivered++;
    }];
    waitFor(^BOOL { return delivered == 7; });
    waiting = nil;
    persistenceChecks(dir);
}

int main(void) {
    @autoreleasepool {
        coverChecks();
        check([SGSpotifyAlbumMetadataPath(album) isEqual:@"/metadata/4/album/00000000000000000000000000000001?market=from_token"], @"album base62 converted to 128-bit GID");
        check(!SGSpotifyAlbumMetadataPath(@"spotify:album:ZZZZZZZZZZZZZZZZZZZZZZ"), @"overflowing identity rejected");
        check(!SGSpotifyAlbumMetadataPath(one), @"a track cannot stand in for an album");
        check([SGRAlbumMetadataTracks(metadata()) isEqual:@[one, two, missing]], @"multi-disc and repeated tracks normalize by URI/GID");
        SGRAlbumTrackIndex *index = [SGRAlbumTrackIndex fromMetadata:json(@{@"disc": @[
            @{@"track": @[@{@"uri": one, @"name": @"Shared", @"available": @NO},
                         @{@"uri": two, @"name": @"Unique"}]},
            @{@"track": @[@{@"uri": missing, @"name": @"Shared"}]}]})];
        check([[index numberForURI:one title:nil] isEqual:@1] && [[index numberForURI:two title:nil] isEqual:@2] &&
              [[index numberForURI:missing title:nil] isEqual:@1], @"greyed rows count; disc position restarts");
        check(index.highestNumber == 2, @"the widest number is the longest disc's last, not the album's track count");
        check([[index numberForURI:nil title:@"Unique"] isEqual:@2] && ![index numberForURI:nil title:@"Shared"] &&
              ![index numberForURI:@"spotify:track:0000000000000000000004" title:@"Unique"],
              @"only a missing URI and a unique title can use title fallback");
        check(![[SGRAlbumTrackIndex fromMetadata:metadata()] numberForURI:one title:nil],
              @"ambiguous URI never picks a disc");
        check(!SGRAlbumMetadataTracks(json(@{@"disc": @[@{@"track": @[@{@"uri": one, @"gid": @"00000000000000000000000000000002"}]}]})),
              @"conflicting identities rejected");
        check(!SGRAlbumMetadataTracks(json(@{@"disc": @"wrong"})), @"malformed album response rejected");
        NSMutableArray *tooMany = [NSMutableArray array];
        for (NSUInteger i = 0; i < 501; i++) [tooMany addObject:@{@"uri": [NSString stringWithFormat:@"spotify:track:%022lu", (unsigned long)i]}];
        check(!SGRAlbumMetadataTracks(json(@{@"disc": @[@{@"track": tooMany}]})), @"album request budget refuses more than 500 tracks");
        NSDictionary *counts = SGSpotifyCountsInReply(reply(), @[one, two, missing]);
        check([counts isEqual:@{one: @12345, two: @300}], @"count kind 185 field 3 and wrapped 3.1 decode without inventing missing counts");
        check(!SGSpotifyCountsInReply(nil, @[one]), @"absent reply is unavailable");
        const uint8_t billions[] = {0x18, 0x93, 0xc6, 0xea, 0xab, 0x15};
        NSData *large = [NSData dataWithBytes:billions length:sizeof(billions)];
        check([SGStreamNumber(SGSpotifyCountsInReply(replyWith(@[entry(one, large, 200)], 185), @[one])[one])
              isEqual:@"5,729,067,795"], @"kind 185 preserves a play count larger than 32 bits through formatting");
        const uint8_t zero[] = {0x18, 0}, malformed[] = {0x1a, 0x80};
        check([SGSpotifyCountsInReply(replyWith(@[entry(one, [NSData dataWithBytes:zero length:2], 200)], 185), @[one])[one] isEqual:@0],
              @"explicit zero is distinct from unavailable");
        check(!SGSpotifyCountsInReply(replyWith([validEntries() arrayByAddingObject:
              entry(missing, [NSData dataWithBytes:malformed length:2], 200)], 185), @[one, two, missing]),
              @"malformed nested response rejects even a partially valid batch");
        check(!SGSpotifyCountsInReply(replyWith([validEntries() arrayByAddingObject:
              SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 503)]))], 185), @[one, two]),
              @"failed provider rejects the whole batch");
        check(!SGSpotifyCountsInReply(replyWith([validEntries() arrayByAddingObject:entry(one, NSData.data, 404)], 185), @[one, two]),
              @"contradictory statuses for the same track reject the batch");
        check(!SGSpotifyCountsInReply(replyWith([validEntries() arrayByAddingObject:
              entry(two, [NSData dataWithBytes:zero length:2], 200)], 185), @[one, two]),
              @"conflicting counts for the same track reject the batch");
        const uint8_t overflow[] = {0x18, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x02};
        check(!SGSpotifyCountsInReply(replyWith(@[entry(one, [NSData dataWithBytes:overflow length:sizeof(overflow)], 200)], 185), @[one]),
              @"overflowing count varint is unavailable, not zero");
        NSData *tooDeep = SGPBSerialize(@[SGPBBytes(3, SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 7)]))]))]);
        check(!SGSpotifyCountsInReply(replyWith(@[entry(one, tooDeep, 200)], 185), @[one]), @"count nesting cannot exceed the scalar wrapper");
        NSMutableArray *manyEntries = [NSMutableArray array];
        for (NSUInteger i = 0; i < 500; i++) [manyEntries addObject:entry(one, [NSData dataWithBytes:zero length:2], 200)];
        NSData *oneArray = SGPBFirst(SGPBParse(replyWith(manyEntries, 185)), 2).payload;
        NSData *overBudget = SGPBSerialize(@[SGPBBytes(2, oneArray), SGPBBytes(2, oneArray),
            SGPBBytes(2, SGPBFirst(SGPBParse(replyWith(@[entry(one, [NSData dataWithBytes:zero length:2], 200)], 185)), 2).payload)]);
        check(!SGSpotifyCountsInReply(overBudget, @[one]), @"more than 1000 reply entries rejected, including duplicate identities");
        check(SGSpotifyCountsInReply(replyWith(@[entry(one, [NSData dataWithBytes:zero length:2], 404)], 185), @[one]).count == 0,
              @"failed entity remains unavailable");
        check(SGSpotifyCountsInReply(replyWith(@[entry(one, [NSData dataWithBytes:zero length:2], 200)], 10), @[one]).count == 0,
              @"TRACK_V4 is not a count");
        check([SGSpotifyTrackFromMenu(@"Components.UI.ContextMenuButton-0000000000000000000001") isEqual:one],
              @"track menu identity, not title, supplies URI");
        check(!SGSpotifyTrackFromMenu(@"Components.UI.ContextMenuButton-A song title"), @"titles are not identities");

        NSString *fixtureRoot = getenv("ALBUM_COUNTS_FIXTURE_ROOT") ? @(getenv("ALBUM_COUNTS_FIXTURE_ROOT")) : NSTemporaryDirectory();
        NSURL *dir = [NSURL fileURLWithPath:[fixtureRoot stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
        NSURL *cache = [dir URLByAppendingPathComponent:@"counts.plist"];
        __block NSUInteger requests = 0;
        SGSpotifyCountTransport transport = ^(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
            dispatch_async(dispatch_get_main_queue(), ^{
                requests++;
                if (body) {
                    NSArray *entities = SGPBParse(body);
                    check(entities.count == 3, @"batched request deduplicates repeated tracks");
                    for (SGPBField *entity in entities) {
                        NSArray *fields = SGPBParse(entity.payload);
                        check(fields.count == 3, @"each entity requests exactly two extensions");
                        check(SGPBFirst(SGPBParse(((SGPBField *)fields[1]).payload), 1).varint == 10 &&
                              SGPBFirst(SGPBParse(((SGPBField *)fields[2]).payload), 1).varint == 185, @"metadata and play-count extension kinds");
                    }
                }
                done(body ? mixedReply() : metadata(), 200, nil);
            });
        };
        SGRAlbumCountsStore *store = [[SGRAlbumCountsStore alloc] initWithCacheURL:cache transport:transport];
        check([load(store, album) isEqual:@{one: @12345, two: @300}] && requests == 2,
              @"one GET and one POST retain all available songs on an album with a 404");
        check([load(store, album)[one] isEqual:@12345] && requests == 2, @"cache avoids another request");
        for (NSUInteger i = 2; i <= 65; i++) load(store, [NSString stringWithFormat:@"spotify:album:%022lu", (unsigned long)i]);
        waitFor(^BOOL{ return [NSDictionary dictionaryWithContentsOfURL:cache][@"spotify:album:0000000000000000000065"] != nil; });
        NSDictionary *disk = [NSDictionary dictionaryWithContentsOfURL:cache];
        check(disk.count == 64 && !disk[album], @"disk cache evicts oldest album at 64 entries");
        check([NSData dataWithContentsOfURL:cache].length <= 2 * 1024 * 1024, @"disk cache bounded to 2 MiB");
        store = [[SGRAlbumCountsStore alloc] initWithCacheURL:cache transport:transport];
        NSUInteger before = requests;
        load(store, @"spotify:album:0000000000000000000065");
        check(requests == before, @"cache survives provider recreation");
        load(store, album);
        check(requests == before + 2, @"evicted album fetches exactly one new batch");

        __block NSUInteger failedRequests = 0;
        SGRAlbumCountsStore *failed = [[SGRAlbumCountsStore alloc] initWithCacheURL:[dir URLByAppendingPathComponent:@"failed.plist"]
            transport:^(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
                failedRequests++;
                done(nil, 503, nil);
            }];
        check(!load(failed, album)[one] && !load(failed, album)[one] && failedRequests == 1, @"failed request is unavailable and not repeatedly fetched");
        for (NSNumber *providerFailure in @[@NO, @YES]) {
            NSURL *failureCache = [dir URLByAppendingPathComponent:providerFailure.boolValue ? @"provider.plist" : @"entity.plist"];
            NSData *failureReply = providerFailure.boolValue
                ? SGPBSerialize(@[SGPBBytes(2, SGPBSerialize(@[SGPBVarint(2, 185),
                    SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 503)]))]))])
                : replyWith(@[entry(one, [NSData data], 503)], 185);
            SGRAlbumCountsStore *unavailable = [[SGRAlbumCountsStore alloc] initWithCacheURL:failureCache
                transport:^(NSString *path, NSData *body, SGSpotifyMetadataReply done) { done(body ? failureReply : metadata(), 200, nil); }];
            check(!load(unavailable, album), @"HTTP 200 with failed extension status is a failure");
            waitFor(^BOOL{ return [NSDictionary dictionaryWithContentsOfURL:failureCache][album] != nil; });
            NSDictionary *record = [NSDictionary dictionaryWithContentsOfURL:failureCache][album];
            check([record[@"expires"] timeIntervalSinceDate:record[@"saved"]] == 300, @"failed extension uses five-minute cooldown");
        }

        NSMutableArray<SGSpotifyMetadataReply> *held = [NSMutableArray array];
        SGRAlbumCountsStore *late = [[SGRAlbumCountsStore alloc] initWithCacheURL:[dir URLByAppendingPathComponent:@"late.plist"]
            transport:^(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (body) done(reply(), 200, nil);
                    else [held addObject:[done copy]];
                });
            }];
        SGRAlbumCountPage *page = [[SGRAlbumCountPage alloc] initWithStore:late];
        [page followAlbum:album changed:^{}];
        [page followAlbum:@"spotify:album:0000000000000000000002" changed:^{}];
        waitFor(^BOOL{ return held.count == 2; });
        held[1](metadata(), 200, nil);
        waitFor(^BOOL{ return page.counts != nil; });
        held[0](nil, 503, nil);
        // A completion behind the first request's finish establishes that its late callback has run.
        load(late, album);
        check([page.albumURI isEqual:@"spotify:album:0000000000000000000002"] && [page.counts[one] isEqual:@12345],
              @"late old album reply cannot clear or replace a new page's counts");
        [page followAlbum:nil changed:^{}];
        check(page.counts == nil, @"page without an identity drops previous counts");
        NSError *error;
        streamChecks(dir);
        check([NSFileManager.defaultManager removeItemAtURL:dir error:&error], @"fixture cache removed");
        printf("album counts: %lu checks passed\n", (unsigned long)checks);
    }
    return 0;
}
