#import "Core/SGLocalize.h"
#import "Redesigned/BulkTranslation/BulkSession.h"
#import "Shared/ContextMenu/MenuLayout.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/Lyrics/LyricsStore.h"
#import "Shared/LyricsTranslation/TranslationInventory.h"

static void check(BOOL ok, NSString *why) {
    if (ok) return;
    fprintf(stderr, "FAIL: %s\n", why.UTF8String);
    exit(1);
}

static NSString *const playlist = @"spotify:playlist:0000000000000000000001";
static NSString *const album = @"spotify:album:0000000000000000000002";
static NSString *const nextPage = @"hm://context-resolve/v1/next?cursor=2";
static NSString *identifier(NSUInteger n) { return [NSString stringWithFormat:@"%022lu", (unsigned long)n]; }
static NSDictionary *song(NSUInteger n) {
    return @{@"uri":[@"spotify:track:" stringByAppendingString:identifier(n)],
             @"metadata":@{@"title":@"Fixture", @"artist_name":@"Artist", @"album_title":@"Album", @"duration":@"180000"}};
}
static NSDictionary *context(NSArray *tracks, id next) {
    return @{@"uri":playlist, @"pages":@[@{@"tracks":tracks, @"next_page_url":next ?: @""}]};
}
static void pages(void) {
    check(![[SGRBulkTracks alloc] initWithURI:@"spotify:collection:tracks"], @"Liked Songs is not a playlist context");
    SGRBulkTracks *list = [[SGRBulkTracks alloc] initWithURI:album];
    NSDictionary *named = @{@"uri":song(2)[@"uri"], @"metadata":@{@"title":@"Song", @"artist_name":@"Artist",
        @"album_title":@"Album", @"duration":@"182000"}};
    check([list consume:@{@"uri":album, @"pages":@[
        @{@"tracks":@[song(1), @{@"uri":@"spotify:local:a:b:c:100"}, @{@"uri":@"spotify:episode:0000000000000000000002"}]},
        @{@"tracks":@[named, song(1), @{@"uri":song(4)[@"uri"], @"metadata":@{@"is_local":@"true"}}], @"next_page_url":nextPage}]}], @"multiple inline pages");
    check([list.nextURL.absoluteString isEqual:@"https://spclient.wg.spotify.com/context-resolve/v1/next?cursor=2"], @"Mercury pagination uses Spotify HTTPS");
    check([list consume:@{@"tracks":@[song(3), song(2)]}] && !list.nextURL, @"last page terminates");
    check([[list.tracks valueForKey:@"trackID"] isEqual:@[identifier(1), identifier(2), identifier(3)]], @"ordered unique tracks only");
    SGRBulkTrack *track = list.tracks[1];
    check([track.title isEqual:@"Song"] && [track.artist isEqual:@"Artist"] && [track.album isEqual:@"Album"] &&
          track.seconds == 182, @"name-search fields");
    for (id invalid in @[@"https://spclient.wg.spotify.com.evil.invalid/x", @"http://spclient.wg.spotify.com/x",
                         @"https://spclient.wg.spotify.com:123/x", @"https://a@spclient.wg.spotify.com/x",
                         @"//evil.invalid/path", @"hm://evil.invalid/x", @123]) {
        list = [[SGRBulkTracks alloc] initWithURI:playlist];
        check(![list consume:context(@[song(1)], invalid)], @"reject invalid continuation");
    }
    list = [[SGRBulkTracks alloc] initWithURI:playlist];
    check([list consume:@{@"uri":playlist, @"pages":@[@{@"page_url":nextPage, @"tracks":@[]}]}] && list.nextURL &&
          [list consume:@{@"tracks":@[song(1)]}] && list.tracks.count == 1, @"unresolved inline page");
    list = [[SGRBulkTracks alloc] initWithURI:playlist];
    check([list consume:context(@[song(1)], nextPage)] && ![list consume:@{@"tracks":@[song(2)], @"next_page_url":nextPage}], @"cycle rejected");
    for (id invalid in @[@{@"uri":album, @"pages":@[]}, @{@"uri":playlist, @"pages":@[@{}]},
                          context(@[@42], nil), context((id)@"wrong", nil)]) {
        list = [[SGRBulkTracks alloc] initWithURI:playlist];
        check(![list consume:invalid], @"malformed or mismatched context rejected");
    }
    list = [[SGRBulkTracks alloc] initWithURI:playlist];
    for (NSUInteger i = 0; i < 100; i++) @autoreleasepool {
        NSMutableArray *rows = [NSMutableArray array];
        for (NSUInteger j = 0; j < 100; j++) [rows addObject:song(i * 100 + j)];
        check([list consume:context(rows, i == 99 ? nil : [NSString stringWithFormat:@"/context-resolve/v1/page/%lu", (unsigned long)i])], @"large playlist page");
    }
    check(list.tracks.count == 10000 && !list.nextURL, @"all ten thousand songs retained");
}

NSString *SGL(NSString *key, NSString *english) { return english; }
static void layouts(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *key in @[SGRKeyAlbumMenuLayout, SGRKeyPlaylistMenuLayout]) {
        BOOL album = [key isEqual:SGRKeyAlbumMenuLayout];
        NSDictionary *standard = @{@"main":album ? @[@"spotify", @"bulkTranslate", @"trackColors"] : @[@"spotify", @"bulkTranslate"], @"more":@[], @"hidden":@[]};
        check([SGRMenuLayoutForKey(key) isEqual:standard] && SGRMenuLayoutIsDefault(key, standard), @"reset order");
        NSDictionary *legacy = @{@"main":@[@"spotify.id:9"], @"more":@[@"spotify"]};
        check(SGRMenuLayoutValid(key, legacy), @"old backup accepted");
        [defaults registerDefaults:@{key:legacy}];
        NSArray *restored = album ? @[@"spotify.id:9", @"bulkTranslate", @"trackColors"] : @[@"spotify.id:9", @"bulkTranslate"];
        check([SGRMenuLayoutForKey(key) isEqual:@{@"main":restored, @"more":@[@"spotify"], @"hidden":@[]}], @"old layout gains actions without moving stock rows");
        NSDictionary *custom = @{@"main":album ? @[@"spotify", @"trackColors"] : @[@"spotify"], @"more":@[@"bulkTranslate", @"spotify.id:9"], @"hidden":@[]};
        [defaults registerDefaults:@{key:custom}];
        check(SGRMenuLayoutValid(key, custom) && [SGRMenuEditorLayout(key, [NSMutableDictionary dictionary]) isEqual:custom], @"custom More order");
        check(!SGRMenuLayoutValid(key, @{@"main":@[@"spotify"], @"more":@[@"spotify"]}), @"invalid backup rejected");
    }
    check(![SGRMenuLayoutForKey(SGRKeyPlayerMenuLayout)[@"main"] containsObject:@"bulkTranslate"], @"not a player action");
}

static NSMutableSet *saved;
static NSMutableArray *started, *requests, *pauses, *responses;
static NSMutableArray *sourceAttempts;
static NSArray *order;
static NSInteger sourceStatus;
static BOOL cancelled, available;
static NSNumber *missingHeadersAfter;
static NSUInteger generation, active;
static dispatch_block_t late;

NSArray *SGRAutoTranslationOrder(void) { return @[@(SGRAutoTranslatorGoogle), @(SGRAutoTranslatorClaude)]; }
BOOL SGRAutoTranslationAvailable(SGRAutoTranslator p, NSString *language) { return available && p == SGRAutoTranslatorClaude; }
NSUInteger SGRAutoTranslationRevision(void) { return 1; }
NSUInteger SGRBulkCredentialGeneration(SGRAutoTranslator provider) { return generation; }
NSUInteger SGRBeginTranslationJob(NSString *track, NSString *language) {
    check(!active, @"only one translation may be active");
    return ++active;
}
BOOL SGLyricsTranslationIsCurrent(NSString *track, NSString *language, NSUInteger token) { return token && token == active; }
void SGREndTranslationJob(NSString *track, NSString *language, NSUInteger token) { active = 0; }
void SGRTranslationChanged(NSString *track, NSString *language, NSString *what) {}
NSProgress *SGLyricsSavedTracks(NSArray *tracks, NSString *language, void (^done)(NSSet *)) {
    NSProgress *read = [NSProgress discreteProgressWithTotalUnitCount:tracks.count];
    dispatch_async(dispatch_get_main_queue(), ^{
        NSMutableSet *hits = [NSMutableSet setWithArray:tracks];
        if ([language isEqual:@"ko"]) [hits intersectSet:saved];
        else [hits removeAllObjects];
        if (!read.cancelled) done(hits);
    });
    return read;
}
BOOL SGRLyricsHasWords(SGKaraokeLine *line) { return SGKaraokeLineText(line).length > 0; }
void SGRAnalyzeLyricsLanguage(NSArray *lines, NSString *language, void (^done)(BOOL, NSString *)) {
    NSString *detected = SGKaraokeLineText(lines.firstObject);
    done(![detected isEqual:language], detected);
}
BOOL SGRLyricsShouldTranslate(BOOL foreign) { return foreign; }
BOOL SGRLyricsTranslationAllowed(NSString *track, NSString *detected) { return ![detected isEqual:@"blocked"]; }
@implementation SGLyricsQuery @end
@implementation SGLyricsResult @end
@implementation SGLyricsProvider @end
NSString *const SGLyricsOwnRequestKey = @"own";
NSDictionary *SGSpclientCurrentHeaders(void) {
    if (missingHeadersAfter && requests.count >= missingHeadersAfter.unsignedIntegerValue) return nil;
    return @{@"Accept":@"application/json"};
}
BOOL SGLyricsStandAsideForEevee(void) { return NO; }
BOOL SGEnabled(NSString *key) { return YES; }
NSArray *SGKaraokeLinesForTrack(NSString *track) { return nil; }
id SGLyricsKeptAnswer(NSString *track) { return nil; }
BOOL SGLyricsFetching(NSString *track) { return NO; }
void SGLyricsStoreLoad(NSString *track, void (^done)(NSArray *, NSString *, SGLyricsResult *)) { done(nil, nil, nil); }
NSArray *SGLyricsProviderTranslationsForLanguage(NSArray *lines, NSString *language) { return lines; }
NSArray *SGLyricsOrder(void) { return order; }
NSString *SGLyricsChosenSource(NSString *track) { return nil; }
SGLyricsQuery *SGLyricsQueryFor(NSString *track) {
    SGLyricsQuery *query = [SGLyricsQuery new];
    query.trackID = track;
    return query;
}
SGLyricsProvider *SGLyricsProviderFor(NSString *key) {
    SGLyricsProvider *provider = [SGLyricsProvider new];
    provider.needsName = YES;
    return provider;
}
SGLyricsRequestContext *SGLyricsAskBatch(SGLyricsBatch batch, NSString *key, SGLyricsQuery *query,
    void (^done)(SGBulkReply, SGLyricsResult *, NSTimeInterval)) {
    SGLyricsRequestContext *request = [SGLyricsRequestContext new];
    request.batch = batch;
    NSString *track = query.trackID;
    [sourceAttempts addObject:@[key, track]];
    if ([key isEqual:@"busy"]) {
        NSURL *url = [NSURL URLWithString:@"https://lyrics.invalid/"];
        if (!SGLyricsSkipRateLimitedHost(request, url)) {
            check(sourceStatus != 0, @"bulk lookup must respect an existing playback cooldown");
            NSDictionary *headers = sourceStatus == 429 ? @{@"Retry-After":@"300"} : @{};
            [request noteResponse:[[NSHTTPURLResponse alloc] initWithURL:url statusCode:sourceStatus
                HTTPVersion:nil headerFields:headers] error:nil];
        }
        done(SGBulkRateLimited, nil, request.rateLimitUntil);
    } else if ([track isEqual:identifier(2)]) {
        done(SGBulkMiss, nil, 0);
    } else {
        SGLyricsResult *result = [SGLyricsResult new];
        if ([track isEqual:identifier(3)]) result.instrumental = YES;
        else {
            NSString *text = [track isEqual:identifier(4)] ? @"ko" : [track isEqual:identifier(5)] ? @"blocked" : @"en";
            if ([key isEqual:@"starred"]) text = @"a gr**n lamp";
            if ([key isEqual:@"donor"]) text = @"a green lamp";
            result.karaokeLines = SGKaraokeStaticLines(@[text]);
        }
        if ([track isEqual:identifier(6)]) [saved addObject:track];
        done(result.instrumental ? SGBulkMiss : SGBulkFound, result, 0);
    }
    return request;
}
void SGRBulkTranslate(SGRBulkSession *s, NSArray *lines, void (^done)(BOOL)) {
    NSString *key = s.track.trackID;
    if ([order.firstObject isEqual:@"starred"]) {
        check([SGKaraokeLineText(lines.firstObject) isEqual:@"a green lamp"] &&
              [SGKaraokeSourceText(lines.firstObject) isEqual:@"a gr**n lamp"], @"bulk translates visible words under the source key");
    }
    [started addObject:key];
    [s send:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://translator.invalid/"]]
        translating:YES done:^(NSData *data, NSInteger status, NSError *error) {
            NSDictionary *body = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if ([body[@"partial"] boolValue]) {
                [s send:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://translator.invalid/remainder"]]
                    translating:YES done:^(NSData *tail, NSInteger status, NSError *error) {
                        check(error || status >= 400, @"failed remainder reaches the provider");
                        late = ^{ [saved addObject:key]; done(NO); };
                    }];
                return;
            }
            if (status == 200) [saved addObject:key];
            done(status == 200);
        }];
}

@interface FakeTask : NSObject
@property (nonatomic, copy) dispatch_block_t start;
@property (nonatomic) BOOL hold;
@end
@implementation FakeTask
- (void)resume {
    if (self.hold) late = self.start;
    else dispatch_async(dispatch_get_main_queue(), self.start);
}
- (void)cancel { cancelled = YES; }
@end
NSURLSessionDataTask *SGBoundedRequestTask(NSURLRequest *request, NSTimeInterval timeout, void (^done)(NSData *, NSURLResponse *, NSError *)) {
    check(responses.count > 0, @"unexpected request");
    [requests addObject:request.URL.absoluteString];
    NSArray *reply = responses.firstObject;
    [responses removeObjectAtIndex:0];
    FakeTask *task = [FakeTask new];
    task.hold = [reply[1] isEqual:@{@"hold":@YES}];
    task.start = ^{
        if ([reply[0] integerValue] < 0) {
            done(nil, nil, [NSError errorWithDomain:NSURLErrorDomain code:[reply[0] integerValue] userInfo:nil]);
            return;
        }
        NSHTTPURLResponse *http = [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:[reply[0] integerValue]
            HTTPVersion:nil headerFields:reply.count > 2 ? reply[2] : nil];
        done([NSJSONSerialization dataWithJSONObject:reply[1] options:0 error:nil], http, nil);
    };
    return (id)task;
}

@interface TestSession : SGRBulkSession
@end
@implementation TestSession
- (void)wait:(NSTimeInterval)seconds then:(dispatch_block_t)next {
    if (seconds > 1) [pauses addObject:@(seconds)];
    dispatch_async(dispatch_get_main_queue(), ^{ if (self.active) next(); });
}
@end

static void until(BOOL (^ready)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (!ready()) {
        check(deadline.timeIntervalSinceNow > 0, @"expected batch transition");
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
    }
}
static SGRBulkSession *start(NSArray *replies, NSArray *existing, BOOL enabled) {
    SGLyricsResetHostRateLimits();
    order = @[@"fallback"];
    sourceStatus = 0;
    sourceAttempts = [NSMutableArray array];
    saved = [NSMutableSet setWithArray:existing];
    started = [NSMutableArray array]; requests = [NSMutableArray array]; pauses = [NSMutableArray array];
    responses = [replies mutableCopy];
    cancelled = NO;
    available = enabled;
    late = nil;
    TestSession *s = [TestSession new];
    s.changed = ^{ check(NSThread.isMainThread, @"UI delivery on main"); };
    [s load:playlist language:@"ko"];
    until(^BOOL { return s.stage != SGRBulkLoading; });
    return s;
}
static void cancelWithLateReply(SGRBulkSession *s) {
    until(^BOOL { return late != nil; });
    [s cancel];
    late();
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    until(^BOOL { return drained; });
}
static void sessions(void) {
    for (NSNumber *p in @[@(SGRAutoTranslatorDeepL), @(SGRAutoTranslatorGemini), @(SGRAutoTranslatorClaude), @(SGRAutoTranslatorOpenAI)])
        check(SGRBulkPaid(p.integerValue), @"paid provider warning");
    for (NSNumber *p in @[@(SGRAutoTranslatorGoogle), @(SGRAutoTranslatorBing), @(SGRAutoTranslatorOnDevice), @(SGRAutoTranslatorAppleIntelligence)])
        check(!SGRBulkPaid(p.integerValue), @"free provider confirmation");
    SGRBulkSession *s = start(@[], @[], NO);
    check(s.message.length && !requests.count, @"no provider starts no work");
    NSArray *two = @[@200, context(@[song(7), song(8)], nil)];
    s = start(@[two], @[identifier(7), identifier(8)], YES);
    check(s.stage == SGRBulkFinished && s.saved == 2 && !s.remaining, @"all saved");
    s = start(@[@[@200, context(@[song(1), song(2), song(3)], nextPage)],
        @[@200, @{@"tracks":@[song(3), song(4), song(5), song(6), song(7), song(8)]}],
        @[@404, @{}], @[@429, @{}, @{@"Retry-After":@"9"}], @[@503, @{}], @[@200, @{}], @[@200, @{}]], @[identifier(1)], YES);
    check(s.stage == SGRBulkConfirm && s.provider == SGRAutoTranslatorClaude && s.total == 8 &&
          s.remaining == 7 && s.saved == 1 && !started.count, @"explicit confirmation counts and first ready provider");
    check([requests.lastObject isEqual:@"https://spclient.wg.spotify.com/context-resolve/v1/next?cursor=2"], @"follows continuation");
    [s confirm];
    until(^BOOL { return !s.active; });
    check([started isEqual:@[identifier(7), identifier(8)]] && s.saved == 2 && s.skipped == 4 && s.translated == 2 && !s.failed,
          @"skip saved, concurrent save, instrumental, missing, same-language and blocked songs");
    check([pauses isEqual:@[@9, @4]], @"honor Retry-After and back off after server error");
    s = start(@[two, @[@200, @{}], @[@200, @{}]], @[], YES);
    order = @[@"starred", @"donor", @"fallback"];
    [s confirm];
    until(^BOOL { return !s.active; });
    check(s.translated == 2 && sourceAttempts.count == 4, @"stop at the first complete donor");
    for (NSNumber *status in @[@429, @503, @0]) {
        s = start(@[two, @[@200, @{}], @[@200, @{}]], @[], YES);
        order = @[@"busy", @"fallback"];
        sourceStatus = status.integerValue;
        if (!sourceStatus) {
            NSHTTPURLResponse *limited = [[NSHTTPURLResponse alloc] initWithURL:[NSURL URLWithString:@"https://lyrics.invalid/"]
                statusCode:429 HTTPVersion:nil headerFields:@{@"Retry-After":@"60"}];
            [[SGLyricsRequestContext new] noteResponse:limited error:nil];
        }
        [s confirm];
        until(^BOOL { return !s.active; });
        check([sourceAttempts isEqual:@[@[@"busy", identifier(7)], @[@"fallback", identifier(7)], @[@"fallback", identifier(8)]]] &&
              s.translated == 2 && !pauses.count, @"a source cooldown falls through now and skips that source on the next track");
    }
    NSDictionary *spotify = @{@"lyrics":@{@"syncType":@"UNSYNCED", @"lines":@[@{@"words":@"en"}]}};
    s = start(@[two, @[@200, spotify], @[@200, @{}], @[@200, spotify], @[@200, @{}]], @[], YES);
    order = @[@"busy"];
    sourceStatus = 429;
    [s confirm];
    until(^BOOL { return !s.active; });
    check(s.translated == 2 && [requests[1] containsString:@"/color-lyrics/"] && [requests[3] containsString:@"/color-lyrics/"],
          @"Spotify lyrics remain available when all configured sources are cooling down");
    NSDictionary *named = @{@"uri":song(7)[@"uri"], @"metadata":@{@"title":@"Fixture", @"artist_name":@"Artist"}};
    NSArray *metadata = @[@200, context(@[named, song(8)], nil)];
    NSArray *lyrics = @[@200, context(@[song(2), song(8)], nil)];
    NSArray *success = @[@200, @{}];
    for (NSNumber *status in @[@401, @403, @0, @(NSURLErrorNetworkConnectionLost)]) {
        NSArray *failure = status.integerValue ? @[@[status, @{}]] : @[];
        for (NSNumber *page in @[@0, @1]) {
            missingHeadersAfter = failure.count ? nil : page;
            NSArray *pages = page.integerValue ? @[@[@200, context(@[song(7), song(8)], nextPage)]] : @[];
            s = start([pages arrayByAddingObjectsFromArray:failure], @[], YES);
            check(s.stage == SGRBulkFinished && s.message.length && !s.remaining && !started.count,
                  @"required page failure never offers a partial queue");
        }
        missingHeadersAfter = failure.count ? nil : @1;
        s = start([@[metadata] arrayByAddingObjectsFromArray:[failure arrayByAddingObjectsFromArray:@[success, success]]], @[], YES);
        [s confirm];
        until(^BOOL { return !s.active; });
        check(!s.message && !s.failed && s.translated == 2 && [started isEqual:@[identifier(7), identifier(8)]] &&
              !responses.count && !pauses.count, @"optional metadata failure keeps usable titles for configured sources");
        s = start([@[lyrics] arrayByAddingObjectsFromArray:[failure arrayByAddingObject:success]], @[], YES);
        [s confirm];
        until(^BOOL { return !s.active; });
        check(!s.message && s.failed == 1 && s.translated == 1 && [started isEqual:@[identifier(8)]] && !pauses.count,
              @"missing fallback lyrics fail only the exhausted song");
        missingHeadersAfter = nil;
    }
    s = start(@[lyrics, @[@200, @{@"hold":@YES}]], @[], YES);
    [s confirm];
    cancelWithLateReply(s);
    check(cancelled && s.stage == SGRBulkCancelled && !saved.count && !started.count && !s.failed && s.current == 1,
          @"cancelled Spotify fallback cannot save or advance");
    for (NSArray *failure in @[@[@(NSURLErrorNotConnectedToInternet), @{}], @[@401, @{}], @[@403, @{}], @[@456, @{}], @[@429, @{@"error":@{@"code":@"insufficient_quota"}}]]) {
        s = start(@[two, failure], @[], YES);
        [s confirm];
        until(^BOOL { return !s.active; });
        check(s.failed == 1 && s.message.length && !saved.count && !pauses.count, @"offline, authentication or quota stops before next song");
    }
    NSArray *busy = @[@429, @{}];
    NSArray *partial = @[@200, @{@"partial":@YES}];
    for (NSArray *failures in @[@[@[@(NSURLErrorNetworkConnectionLost), @{}]], @[@[@401, @{}]], @[@[@456, @{}]],
        @[@[@429, @{}, @{@"Retry-After":@"121"}]], @[busy, busy, busy, busy]]) {
        s = start([@[two, partial] arrayByAddingObjectsFromArray:failures], @[], YES);
        [s confirm];
        until(^BOOL { return late != nil || !s.active; });
        check(late && s.active && active && !saved.count && !s.failed && !responses.count,
              @"terminal failure waits for the provider's partial save with the job still current");
        late();
        check(!s.active && !active && s.message.length && !s.translated && s.failed == 1 &&
              [started isEqual:@[identifier(7)]] && [saved containsObject:identifier(7)],
              @"one partial song retained and counted as failed, no request for the next song");
    }
    s = start(@[two, partial, @[@400, @{}], @[@200, @{}]], @[], YES);
    [s confirm];
    until(^BOOL { return late != nil; });
    late();
    until(^BOOL { return !s.active; });
    check(!s.message && s.failed == 1 && s.translated == 1 && saved.count == 2 && requests.count == 4,
          @"a recoverable partial song is retained without hiding failure or blocking the next song");
    s = start(@[two, busy, busy, busy, busy], @[], YES);
    [s confirm];
    until(^BOOL { return !s.active; });
    check([pauses isEqual:@[@2, @4, @8]] && s.message.length && s.failed == 1, @"persistent throttling stops after bounded backoff");
    for (NSDictionary *headers in @[@{}, @{@"Retry-After":@"60"}]) {
        NSArray *down = @[@503, @{}, headers];
        s = start(@[two, down, down, down, down], @[], YES);
        [s confirm];
        until(^BOOL { return !s.active; });
        check([started isEqual:@[identifier(7)]] && s.failed == 1 && [s.message containsString:@"busy"] &&
              [pauses isEqual:headers.count ? @[@60, @60, @60] : @[@2, @4, @8]], @"503 exhaustion stops before contacting the translator for track two");
    }
    NSDictionary *billing = @{@"error":@{@"status":@"RESOURCE_EXHAUSTED", @"message":@"Your daily quota is exhausted. Check billing."}};
    s = start(@[two, @[@429, billing]], @[], YES);
    [s confirm];
    until(^BOOL { return !s.active; });
    check([s.message containsString:@"quota"] && !pauses.count, @"explicit Gemini billing exhaustion is fatal");
    NSDictionary *minute = @{@"error":@{@"status":@"RESOURCE_EXHAUSTED", @"message":@"Check your plan and billing details.",
        @"details":@[@{@"violations":@[@{@"quotaId":@"GenerateRequestsPerMinutePerProjectPerModel"}]}]}};
    s = start(@[two, @[@429, minute], @[@200, @{}], @[@200, @{}]], @[], YES);
    [s confirm];
    until(^BOOL { return !s.active; });
    check(s.translated == 2 && [pauses isEqual:@[@2]], @"per-minute Gemini quota is retriable");
    s = start(@[two, @[@200, @{@"hold":@YES}]], @[], YES);
    [s confirm];
    until(^BOOL { return late != nil; });
    generation++;
    late();
    until(^BOOL { return !s.active; });
    check(s.message.length && !s.failed && !saved.count, @"settings change does not fail the in-flight song");
    s = start(@[two, @[@200, @{}], @[@200, @{@"hold":@YES}]], @[], YES);
    [s confirm];
    cancelWithLateReply(s);
    check(cancelled && s.stage == SGRBulkCancelled && s.translated == 1 && [saved isEqual:[NSSet setWithObject:identifier(7)]],
          @"late result after cancellation cannot alter prior saves");
    s = start(@[two], @[], YES);
    generation++;
    [s confirm];
    check(!s.active && s.message.length && !started.count, @"key replacement invalidates confirmation");
    s = start(@[@[@200, context(@[song(1)], nextPage)], @[@404, @{}]], @[], YES);
    check(!s.active && s.message.length && !started.count, @"failed second page never offers partial work");
    s = start(@[@[@200, context(@[], nil)]], @[], YES);
    check(!s.active && !s.total && s.message.length, @"empty playlist");
}

int main(void) {
    @autoreleasepool {
        layouts();
        pages();
        sessions();
        puts("PASS: bulk lyrics translation — menus, pagination, saved tracks, pacing, failures, cancellation");
    }
    return 0;
}
