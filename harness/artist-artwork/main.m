#import "../album-notes/catalog-boundary.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#import "Shared/AnimatedArtwork/SGMotionClip.h"

@interface TopSongsCatalog : NSURLProtocol @end
@implementation TopSongsCatalog
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return [request.URL.path isEqual:@"/v1/catalog/us/artists"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    NSURLComponents *url = [NSURLComponents componentsWithURL:self.request.URL resolvingAgainstBaseURL:NO];
    NSMutableDictionary *query = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in url.queryItems) query[item.name] = item.value;
    CHECK([query[@"views"] isEqual:@"top-songs"]);
    NSArray *ids = [query[@"ids"] componentsSeparatedByString:@","];
    BOOL drake = [ids containsObject:@"271256"];
    NSArray *expected = drake ? @[@"1603482457", @"271256"] : @[@"0", @"1", @"2", @"3", @"4", @"lead"];
    CHECK([[NSSet setWithArray:ids] isEqual:[NSSet setWithArray:expected]]);
    NSMutableArray *artists = [NSMutableArray array];
    for (NSString *identifier in ids) {
        NSArray *titles = [identifier isEqual:@"lead"] ? @[@"Signal (feat. Guest)", @"Quiet"] :
                          [identifier isEqual:@"0"] ? @[@"Signal", @"Noise"] : @[];
        // Only the two namesakes with hits, at their US chart positions.
        if (drake) {
            NSUInteger limit = [query[@"limit[top-songs]"] integerValue];
            NSDictionary *chart;
            if ([identifier isEqual:@"271256"]) {
                chart = limit == 25 ? @{@4: @"God's Plan", @11: @"Janice STFU"}
                    : @{@10: @"Janice STFU", @28: @"God's Plan", @36: @"Passionfruit", @47: @"Headlines"};
            } else {
                chart = @{@1: @"God's Plan", @2: @"Headlines", @3: @"From the Morning", @56: @"Passionfruit", @57: @"One Dance"};
            }
            NSMutableArray *ranked = [NSMutableArray array];
            for (NSUInteger rank = 1; rank <= limit; rank++)
                [ranked addObject:chart[@(rank)] ?: [NSString stringWithFormat:@"Other %lu", (unsigned long)rank]];
            titles = ranked;
        }
        NSMutableArray *songs = [NSMutableArray array];
        for (NSString *title in titles) [songs addObject:@{@"attributes": @{@"name": title}}];
        [artists addObject:@{@"id": identifier, @"views": @{@"top-songs": @{@"data": songs}}}];
    }
    NSData *body = [NSJSONSerialization dataWithJSONObject:@{@"data": artists} options:0 error:nil];
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:body];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        CHECK(argc == 2);
        CatalogStart(@(argv[1]));
        CHECK([NSURLProtocol registerClass:TopSongsCatalog.class]);
        // Device facts: 145 releases across three pages. Fillers are synthetic;
        // the two matching titles remain the named fixture facts, not live data.
        NSMutableDictionary *expanded = [CatalogFixture mutableCopy];
        NSMutableDictionary *pages = [expanded[@"artistAlbumPages"] mutableCopy];
        NSMutableArray *second = [pages[@"479756766"][@"25"][@"data"] mutableCopy];
        [second addObject:@{@"attributes": @{@"name": @"Starboy"}}];
        for (NSUInteger index = 3; index < 100; index++)
            [second addObject:@{@"attributes": @{@"name": [NSString stringWithFormat:@"Fixture second %lu", (unsigned long)index]}}];
        NSMutableArray *third = [NSMutableArray array];
        for (NSUInteger index = 0; index < 20; index++)
            [third addObject:@{@"attributes": @{@"name": [NSString stringWithFormat:@"Fixture third %lu", (unsigned long)index]}}];
        pages[@"479756766"] = @{
            @"25": @{@"data": second, @"next": @"/v1/catalog/us/artists/479756766/albums?offset=125"},
            @"125": @{@"data": third}};
        expanded[@"artistAlbumPages"] = pages;
        CatalogFixture = expanded;
        NSMutableArray *records = [NSMutableArray array];
        for (NSDictionary *record in CatalogFixture[@"results"][@"artists"][@"data"]) {
            NSMutableDictionary *joined = [record mutableCopy];
            joined[@"relationships"] = @{@"albums": CatalogFixture[@"artistAlbums"][record[@"id"]]};
            [records addObject:joined];
        }
        CHECK([SGMotionArtistMatch(records, @"Fixture Echo", @[@"Signals", @"Quiet"])[@"id"] isEqual:@"echo-right"]);
        CHECK(SGMotionArtistMatch(records, @"Fixture Echo", @[@"Signals"]) == nil);
        CHECK(SGMotionArtistMatch(records, @"Fixture Echo", @[@"Signals", @"Signals"]) == nil);
        CHECK(SGMotionArtistMatch(records, @"Unknown", @[@"Signals", @"Quiet"]) == nil);
        NSMutableDictionary *tie = [records[0] mutableCopy];
        tie[@"relationships"] = records[1][@"relationships"];
        CHECK(SGMotionArtistMatch(@[tie, records[1]], @"Fixture Echo", @[@"Signals", @"Quiet"]) == nil);
        NSDictionary *folded = @{@"id": @"folded", @"attributes": @{@"name": @"\u200eＴｈｅ Ｗｅｅｋｎｄ\u200e"},
            @"relationships": @{@"albums": @{@"data": @[
                @{@"attributes": @{@"name": @"After Hours (Deluxe)"}},
                @{@"attributes": @{@"name": @"Out Of Time - EP"}}]}}};
        CHECK([SGMotionArtistMatch(@[folded], @"The Weeknd", @[@"AFTER HOURS", @"Out Of Time feat. Tomoko Aran"])[@"id"] isEqual:@"folded"]);
        NSDictionary *withTitles = @{@"id": @"namesake", @"attributes": @{@"name": @"Same Name"},
            @"relationships": @{@"albums": @{@"data": @[
                @{@"attributes": @{@"name": @"Anchor"}},
                @{@"attributes": @{@"name": @"Stay"}},
                @{@"attributes": @{@"name": @"Run"}}]}}};
        CHECK(SGMotionArtistMatch(@[withTitles], @"Same Name", @[@"Anchor", @"Stay with Me"]) == nil);
        CHECK(SGMotionArtistMatch(@[withTitles], @"Same Name", @[@"Anchor", @"Run with Me"]) == nil);
        for (NSString *credit in @[@"Stay (with Guest)", @"Stay [with Guest]", @"Stay (feat. Guest)",
            @"Stay [feat. Guest]", @"Stay (ft. Guest)", @"Stay [ft. Guest]", @"Stay feat. Guest", @"Stay ft. Guest"])
            CHECK([SGMotionArtistMatch(@[withTitles], @"Same Name", @[@"Anchor", credit])[@"id"] isEqual:@"namesake"]);
        CHECK(SGMotionArtistMatch(@[withTitles], @"Same Name", @[@"Anchor", @"Stay (with Guest"]) == nil);

        __block NSUInteger done = 0;
        __block BOOL firstAssetReady = NO;
        NSString *echo = @"spotify:artist:echo";
        SGMotionArtistArtwork(echo, @"Fixture Echo", @[@"Signals", @"Quiet"], NO, 720, YES, YES, ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome waiting) {
            if (waiting == SGMotionArtistArtworkPartial) {
                CHECK((image != nil) != (file != nil));
                firstAssetReady = YES;
                return;
            }
            CHECK(firstAssetReady);
            CHECK(!waiting);
            CHECK(image.size.width == 1 && [file.path isEqual:@"/fixture/clip.mp4"]); done++;
        });
        SGMotionArtistLogo(@"Fixture Echo", 720, ^(UIImage *logo) { done++; });
        CatalogWait(^BOOL { return done == 2; });
        CHECK(CatalogSearches == 1 && CatalogAlbumRequests == 2 && CatalogDownloads == 1);
        CHECK([CatalogAssetPaths containsObject:@"/right-720x720.png"]);
        CHECK([CatalogAssetPaths containsObject:@"/right/master.m3u8"]);
        CHECK(![CatalogAssetPaths containsObject:@"/wrong/master.m3u8"]);
        NSUInteger media = CatalogMediaRequests;
        SGMotionArtistArtwork(@"spotify:artist:namesake", @"Fixture Echo", @[@"Signals"], NO, 720, YES, YES, ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome waiting) {
            CHECK(waiting);
            CHECK(image == nil && file == nil); done++;
        });
        CHECK(done == 3 && CatalogMediaRequests == media);
        CatalogLowData = YES;
        SGMotionArtistArtwork(nil, @"Fixture Still", @[@"First", @"Second"], NO, 720, YES, YES, ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome waiting) {
            if (waiting == SGMotionArtistArtworkPartial) return;
            CHECK(!waiting);
            CHECK(image.size.width == 1 && file == nil); done++;
        });
        CatalogWait(^BOOL { return done == 4; });
        CHECK(CatalogSearches == 2 && CatalogAlbumRequests == 3 && CatalogDownloads == 1);
        CHECK(CatalogArtistRequests == 2);
        SGMotionArtistArtwork(nil, @"The Weeknd", @[@"After Hours", @"Unmatched"], NO, 720, YES, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome waiting) { CHECK(waiting == SGMotionArtistArtworkNeedsEvidence && !image && !file); done++; });
        CatalogWait(^BOOL { return done == 5; });
        CHECK(CatalogAlbumRequests == 8 && CatalogArtistRequests == 2);
        SGMotionArtistArtwork(nil, @"The Weeknd", @[@"After Hours", @"Out Of Time with Tomoko Aran", @"Starboy"], NO, 720, YES, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome waiting) {
                if (waiting == SGMotionArtistArtworkPartial) return;
                CHECK(!waiting && image.size.width == 1 && [file.path isEqual:@"/fixture/clip.mp4"]); done++;
            });
        CatalogWait(^BOOL { return done == 6; });
        CHECK(CatalogSearches == 3 && CatalogAlbumRequests == 8 && CatalogArtistRequests == 3);
        CHECK([CatalogAssetPaths containsObject:@"/weeknd/master.m3u8"]);
        CHECK([CatalogAssetPaths containsObject:@"/weeknd-720x720.png"]);
        SGMotionArtistArtwork(nil, @"The Weeknd", @[@"After Hours", @"Out Of Time"], NO, 720, NO, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome waiting) { CHECK(!waiting && file); done++; });
        CatalogWait(^BOOL { return done == 7; });
        CHECK(CatalogSearches == 3 && CatalogAlbumRequests == 8 && CatalogArtistRequests == 3);
        SGMotionArtistArtwork(nil, @"Budget Artist", @[@"First", @"Second"], NO, 720, YES, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome waiting) { CHECK(waiting == SGMotionArtistArtworkMetadataFailed && !image && !file); done++; });
        CatalogWait(^BOOL { return done == 8; });
        CHECK(CatalogAlbumRequests == 11 && CatalogArtistRequests == 3);
        SGMotionArtistArtwork(nil, @"Failure Artist", @[@"First", @"Second"], NO, 720, NO, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome outcome) {
                CHECK(outcome == SGMotionArtistArtworkMetadataFailed && !file); done++;
            });
        CatalogWait(^BOOL { return done == 9; });
        CHECK(CatalogAlbumRequests == 13 && CatalogArtistRequests == 3);
        // A new page can retry the failed exact namesake. The successful main
        // candidate remains cached; its releases need no second request.
        NSMutableDictionary *recovered = [CatalogFixture mutableCopy];
        NSMutableDictionary *statuses = [recovered[@"artistAlbumStatuses"] mutableCopy];
        statuses[@"retry-error"] = @404;
        statuses[@"nonexact-error"] = @200;
        recovered[@"artistAlbumStatuses"] = statuses;
        CatalogFixture = recovered;
        SGMotionArtistArtwork(nil, @"Failure Artist", @[@"First", @"Second"], NO, 720, NO, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome outcome) {
                CHECK(outcome == SGMotionArtistArtworkFinished && file); done++;
            });
        CatalogWait(^BOOL { return done == 10; });
        CHECK(CatalogAlbumRequests == 14 && CatalogArtistRequests == 4);
        SGMotionArtistArtwork(nil, @"The Weeknd Tribute", @[@"First", @"Second"], NO, 720, NO, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome outcome) {
                CHECK(outcome == SGMotionArtistArtworkNeedsEvidence && !file); done++;
            });
        CatalogWait(^BOOL { return done == 11; });
        CHECK(CatalogAlbumRequests == 15 && CatalogArtistRequests == 4);
        NSDictionary *first = @{@"attributes": @{@"name": @"First"}};
        NSDictionary *secondTitle = @{@"attributes": @{@"name": @"Second"}};
        NSDictionary *artist = @{@"id": @"lead", @"attributes": @{
            @"name": @"Shared", @"editorialVideo": @{@"motionArtistSquare1x1": @{
                @"video": @"https://fixture.invalid/shared/master.m3u8"}}},
            @"relationships": @{@"albums": @{@"next": @"/v1/catalog/us/artists/lead/albums?offset=25",
                                                @"data": @[first, secondTitle]}}};
        NSMutableArray *shared = [NSMutableArray arrayWithObject:artist];
        for (NSUInteger i = 0; i < 5; i++)
            [shared addObject:@{@"id": @(i).stringValue, @"attributes": @{@"name": @"shared"},
                @"relationships": @{@"albums": @{@"data": @[first]}}}];
        CatalogFixture = @{@"results": @{@"artists": @{@"data": shared}}};
        for (NSArray *tracks in @[@[@"Signal", @"Signal (feat. Guest)"], @[@"Signal", @"Missing"],
                                  @[@"Signal", @"Noise", @"Quiet"], @[@"First", @"Second"]]) {
            __block BOOL rejected = NO;
            SGMotionArtistArtwork(nil, @"Shared", tracks, YES, 720, NO, YES,
                ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome outcome) {
                    CHECK(!image && !file && outcome == SGMotionArtistArtworkNeedsEvidence);
                    rejected = YES;
                });
            CatalogWait(^BOOL { return rejected; });
        }
        __block BOOL verified = NO;
        SGMotionArtistArtwork(nil, @"Shared", @[@"Signal", @"Quiet"], YES, 720, NO, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome outcome) {
                CHECK(outcome == SGMotionArtistArtworkFinished && file);
                verified = YES;
            });
        CatalogWait(^BOOL { return verified; });
        CHECK([CatalogAssetPaths containsObject:@"/shared/master.m3u8"]);
        puts("artist artwork: two distinct top songs select one of six; duplicate, single, tied and album-only matches refused");
        NSDictionary *drake = @{@"id": @"271256", @"attributes": @{@"name": @"Drake",
            @"editorialVideo": @{@"motionArtistSquare1x1": @{@"video": @"https://fixture.invalid/drake/master.m3u8"}}}};
        NSDictionary *other = @{@"id": @"1603482457", @"attributes": @{@"name": @"Drake"}};
        CatalogFixture = @{@"results": @{@"artists": @{@"data": @[other, drake]}}};
        NSArray *popular = @[@"One Dance", @"Janice STFU", @"Passionfruit", @"God's Plan", @"Headlines"];
        for (NSArray *tracks in @[@[@"God's Plan", @"Headlines", @"Passionfruit"],
                                  [popular arrayByAddingObject:@"From the Morning"]]) {
            __block BOOL rejected = NO;
            SGMotionArtistArtwork(nil, @"Drake", tracks, YES, 720, NO, YES,
                ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome outcome) {
                    CHECK(outcome == SGMotionArtistArtworkNeedsEvidence && !file);
                    rejected = YES;
                });
            CatalogWait(^BOOL { return rejected; });
        }
        __block BOOL playable = NO;
        SGMotionArtistArtwork(nil, @"Drake", popular, YES, 720, NO, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome outcome) {
                CHECK(outcome == SGMotionArtistArtworkFinished && [file.path isEqual:@"/fixture/clip.mp4"]);
                playable = YES;
            });
        CatalogWait(^BOOL { return playable; });
        CHECK([CatalogAssetPaths containsObject:@"/drake/master.m3u8"]);
        puts("artist artwork: Drake chart overlap requires two exclusive tracks and no conflicting hits");
        SGMotionArtistArtwork(nil, @"Shared", @[@"First", @"Second"], NO, 720, NO, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome outcome) {
                CHECK(outcome == SGMotionArtistArtworkFinished && !image && file); done++;
            });
        CatalogWait(^BOOL { return done == 12; });
        CHECK([CatalogAssetPaths containsObject:@"/shared/master.m3u8"]);
        NSDictionary *rival = @{@"id": @"rival", @"attributes": @{@"name": @"Rival"},
            @"relationships": @{@"albums": @{@"next": @"/v1/catalog/us/artists/rival/albums?offset=25", @"data": @[first]}}};
        NSMutableDictionary *lead = [artist mutableCopy];
        lead[@"attributes"] = @{@"name": @"Rival"};
        CatalogFixture = @{@"results": @{@"artists": @{@"data": @[lead, rival]}},
                           @"artistAlbums": @{@"rival": @{@"data": @[first, secondTitle]}}};
        SGMotionArtistArtwork(nil, @"Rival", @[@"First", @"Second"], NO, 720, NO, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome outcome) {
                CHECK(outcome == SGMotionArtistArtworkNeedsEvidence && !file); done++;
            });
        CatalogWait(^BOOL { return done == 13; });
        CHECK(SGMotionArtistHasMatch(echo, @"Fixture Echo") && !SGMotionArtistHasMatch(echo, @"Shared"));
        __block BOOL reopened = NO;
        SGMotionArtistArtwork(echo, @"Fixture Echo", @[], NO, 720, YES, YES,
            ^(UIImage *image, NSURL *file, SGMotionArtistArtworkOutcome outcome) {
                if (outcome == SGMotionArtistArtworkPartial) return;
                CHECK(outcome == SGMotionArtistArtworkFinished && image && [file.path isEqual:@"/fixture/clip.mp4"]);
                reopened = YES;
            });
        CatalogWait(^BOOL { return reopened; });
        puts("artist artwork: proven page reopens before rows; a namesake still requires evidence");
        puts("artist artwork: six namesakes resolved from search; incomplete rival checked before accepting a match");
        puts("artist artwork: 145-release match + 404/empty namesakes succeeds; non-exact failure excluded; exact network failure blocks and retries only its uncached lookup on a new page");
        puts("artist artwork: Weeknd namesake marks, credits/suffixes, 25-release pagination, resource-only motion, cached re-match and 3-page budget passed");
        CHECK(SGMotionHeaderMayPlay(YES, YES, NO, NO, YES));
        CHECK(!SGMotionHeaderMayPlay(YES, YES, YES, NO, YES));
        CHECK(!SGMotionHeaderMayPlay(YES, YES, NO, YES, YES));
        CHECK(!SGMotionHeaderMayPlay(NO, YES, NO, NO, YES));
        CHECK(!SGMotionHeaderMayPlay(YES, NO, NO, NO, YES));
        CHECK(!SGMotionHeaderMayPlay(YES, YES, NO, NO, NO));
        __block NSUInteger answers = 0;
        CatalogStatus = 503;
        SGMotionArtistLogoLookup(@"No artist by this name", 720, nil, ^(UIImage *logo, BOOL definitive) {
            CHECK(!logo && !definitive); answers++;
        });
        CatalogWait(^BOOL { return answers == 1; });
        CatalogStatus = 200;
        for (NSString *body in @[@"{\"results\":", @"[]"]) {
            CatalogFixture = @{@"searchResponseBody": body};
            __block BOOL delivered = NO;
            SGMotionArtistLogoLookup(@"No artist by this name", 720, nil, ^(UIImage *logo, BOOL definitive) {
                CHECK(!logo && !definitive);
                delivered = YES;
            });
            CatalogWait(^BOOL { return delivered; });
        }
        CatalogFixture = @{@"results": @{@"artists": @{@"data": @[]}}};
        for (NSUInteger i = 0; i < 2; i++) SGMotionArtistLogoLookup(@"No artist by this name", 720, nil, ^(UIImage *logo, BOOL definitive) {
            CHECK(!logo && definitive); answers++;
        });
        CatalogWait(^BOOL { return answers == 3; });
        SGMotionArtistLogoLookup(@"No artist by this name", 720, nil, ^(UIImage *logo, BOOL definitive) {
            CHECK(!logo && definitive); answers++;
        });
        CHECK(answers == 4);
        [NSURLProtocol unregisterClass:TopSongsCatalog.class];
        // The size read follows the outstanding artist-album writes on the catalog's serial queue.
        __block BOOL persisted = NO;
        SGMotionCacheBytes(^(uint64_t bytes) { CHECK(bytes > 0); persisted = YES; });
        CatalogWait(^BOOL { return persisted; });
        CatalogFinish();
        puts("artist artwork: namesakes, insufficient/tied evidence, motion/still independence, shared logo query, Low Data requests and playback gates passed");
    }
    return 0;
}
