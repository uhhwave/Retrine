// Real JSON transport and NetEase provider; only NSURLSession and the external keeper are doubles.
#import "Core/SGCore.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/LyricsSources/LyricsHosts.h"
#import "Shared/Haptics/SGHapticTrack.m"
#import <stdatomic.h>
#import <objc/runtime.h>
#import "../harness-fail.h"
#define CHECK HARNESS_CHECK
static NSData *(^reply)(NSURLRequest *);
static NSInteger replyStatus = 200;
static NSError *replyError;
static NSURL *redirectTarget;
static BOOL splitAtLimit;
static _Atomic NSUInteger decoded;
static IMP originalJSON, originalLineStart, originalXML, originalMatches;
static BOOL watchModels;
static void checkedLineStart(id line, SEL selector, NSInteger start) {
    if (watchModels) CHECK(!NSThread.isMainThread);
    ((void (*)(id, SEL, NSInteger))originalLineStart)(line, selector, start);
}
static BOOL checkedXML(id object, SEL selector) {
    CHECK(!NSThread.isMainThread);
    return ((BOOL (*)(id, SEL))originalXML)(object, selector);
}
static id checkedMatches(NSRegularExpression *regex, SEL selector, NSString *text, NSMatchingOptions options, NSRange range) {
    if ([regex.pattern hasPrefix:@"<tr"]) CHECK(!NSThread.isMainThread);
    return ((id (*)(id, SEL, NSString *, NSMatchingOptions, NSRange))originalMatches)(regex, selector, text, options, range);
}

static NSMutableArray *heldTokenTasks;
static BOOL holdMacro, holdAllTasks, fixturePathBlocked;
static NSString *holdSearchTitle;
static NSUInteger isrcLookups;
BOOL SGOptionalWorkPathKnownUnsatisfied(void) { return fixturePathBlocked; }
@interface TransportApp : NSObject
@property (nonatomic) UIApplicationState applicationState;
@property (nonatomic) BOOL requireMainThread;
@end
@implementation TransportApp
- (UIApplicationState)applicationState {
    if (self.requireMainThread) CHECK(NSThread.isMainThread);
    return _applicationState;
}
@end
static TransportApp *transportApp;
static id transportSharedApplication(id self, SEL _cmd) { return transportApp; }
@interface TransportTask : NSObject
@property (nonatomic, strong) NSURLRequest *originalRequest;
@property (nonatomic, copy) dispatch_block_t work;
@property (nonatomic, strong) dispatch_semaphore_t finished;
@property (nonatomic) BOOL cancelled, hold;
- (void)resume;
- (void)cancel;
@end
@implementation TransportTask
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _finished = dispatch_semaphore_create(0);
    return self;
}
- (void)resume {
    if (holdSearchTitle && [[[NSString alloc] initWithData:self.originalRequest.HTTPBody encoding:NSUTF8StringEncoding]
            containsString:holdSearchTitle]) self.hold = YES;
    if (self.hold) [heldTokenTasks addObject:self];
    else dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ self.work(); });
}
- (void)cancel { self.cancelled = YES; }
@end
@interface TransportSession : NSObject
@property (nonatomic, strong) id<NSURLSessionDataDelegate> delegate;
@property (nonatomic, strong) NSOperationQueue *queue;
@property (nonatomic) NSTimeInterval resourceTimeout;
+ (instancetype)sharedSession;
+ (instancetype)sessionWithConfiguration:(NSURLSessionConfiguration *)configuration delegate:(id)delegate delegateQueue:(NSOperationQueue *)queue;
- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request;
- (void)finishTasksAndInvalidate;
- (TransportTask *)dataTaskWithRequest:(NSURLRequest *)request
                    completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))done;
@end
@implementation TransportSession
+ (instancetype)sharedSession { return [self new]; }
+ (instancetype)sessionWithConfiguration:(NSURLSessionConfiguration *)configuration delegate:(id)delegate delegateQueue:(NSOperationQueue *)queue {
    CHECK(!configuration.HTTPCookieStorage && !configuration.URLCache && !configuration.URLCredentialStorage && !configuration.HTTPShouldSetCookies);
    TransportSession *session = [self new];
    session.resourceTimeout = configuration.timeoutIntervalForResource;
    session.delegate = delegate;
    session.queue = queue ?: [NSOperationQueue new];
    session.queue.maxConcurrentOperationCount = 1;
    return session;
}
- (void)finishTasksAndInvalidate { self.delegate = nil; }
- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request {
    if (SGLyricsProviderURLAllowed(request.URL)) CHECK(SGLyricsRequestIsMarked(request));
    if (SGLyricsBiniFileURLAllowed(request.URL) && [request.URL.path hasPrefix:@"/s/"]) {
        if ([request.URL.path hasSuffix:@"/sync"]) {
            CHECK(request.timeoutInterval > 5 && self.resourceTimeout > 5 && self.resourceTimeout == request.timeoutInterval);
        } else if ([request.URL.path hasSuffix:@".lrc"]) CHECK(request.timeoutInterval == 5 && self.resourceTimeout == 5);
    }
    TransportTask *task = [TransportTask new];
    task.originalRequest = request;
    task.hold = holdAllTasks || (heldTokenTasks && [request.URL.path hasSuffix:holdMacro ? @"macro.subtitles.get" : @"token.get"]);
    __weak TransportTask *weakTask = task;
    task.work = ^{
        TransportTask *activeTask = weakTask;
        NSData *data = reply(request);
        __block NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:replyStatus HTTPVersion:@"HTTP/1.1" headerFields:replyStatus == 530 ? nil : @{@"Retry-After": @"7"}];
        [self.queue addOperationWithBlock:^{
            CHECK(!NSThread.isMainThread);
            if (redirectTarget) {
                NSURLRequest *next = [NSURLRequest requestWithURL:redirectTarget];
                [self.delegate URLSession:(id)self task:(id)activeTask willPerformHTTPRedirection:response newRequest:next
                    completionHandler:^(NSURLRequest *allowed) {
                        if (!allowed) return;
                        CHECK([allowed.URL isEqual:redirectTarget] && [[allowed valueForHTTPHeaderField:@"client-token"] isEqual:@"fixture"]);
                        response = [[NSHTTPURLResponse alloc] initWithURL:allowed.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];
                    }];
            }
            [self.delegate URLSession:(id)self dataTask:(id)activeTask didReceiveResponse:response completionHandler:^(NSURLSessionResponseDisposition disposition) {
                CHECK(disposition == NSURLSessionResponseAllow);
                if (splitAtLimit) {
                    const NSUInteger limit = 2 * 1024 * 1024;
                    [self.delegate URLSession:(id)self dataTask:(id)activeTask didReceiveData:[data subdataWithRange:NSMakeRange(0, limit)]];
                    CHECK(!activeTask.cancelled);
                    [self.delegate URLSession:(id)self dataTask:(id)activeTask didReceiveData:[data subdataWithRange:NSMakeRange(limit, 1)]];
                    CHECK(activeTask.cancelled);
                } else if (data) [self.delegate URLSession:(id)self dataTask:(id)activeTask didReceiveData:data];
                [self.delegate URLSession:(id)self task:(id)activeTask didCompleteWithError:replyError];
                dispatch_semaphore_signal(activeTask.finished);
            }];
        }];
    };
    return (NSURLSessionDataTask *)task;
}
- (TransportTask *)dataTaskWithRequest:(NSURLRequest *)request
                    completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))done {
    if (SGLyricsProviderURLAllowed(request.URL)) CHECK(SGLyricsRequestIsMarked(request));
    TransportTask *task = [TransportTask new];
    task.originalRequest = request;
    task.hold = holdAllTasks || (heldTokenTasks && [request.URL.path hasSuffix:holdMacro ? @"macro.subtitles.get" : @"token.get"]);
    __weak TransportTask *weakTask = task;
    task.work = ^{
        TransportTask *activeTask = weakTask;
        NSData *body = reply(request);
        done(body, [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:replyStatus HTTPVersion:@"HTTP/1.1"
            headerFields:@{@"Retry-After": @"7"}], replyError);
        dispatch_semaphore_signal(activeTask.finished);
    };
    return task;
}
@end
@interface TransportJSON : NSObject
+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)options error:(NSError **)error;
+ (BOOL)isValidJSONObject:(id)value;
+ (NSData *)dataWithJSONObject:(id)value options:(NSJSONWritingOptions)options error:(NSError **)error;
@end
@implementation TransportJSON
+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)options error:(NSError **)error {
    CHECK(!NSThread.isMainThread);
    atomic_fetch_add(&decoded, 1);
    return ((id (*)(id, SEL, NSData *, NSJSONReadingOptions, NSError **))originalJSON)(NSJSONSerialization.class, _cmd, data, options, error);
}
+ (BOOL)isValidJSONObject:(id)value { return [NSJSONSerialization isValidJSONObject:value]; }
+ (NSData *)dataWithJSONObject:(id)value options:(NSJSONWritingOptions)options error:(NSError **)error {
    return [NSJSONSerialization dataWithJSONObject:value options:options error:error];
}
@end
static const NSTimeInterval kTimeout = SGLyricsRequestTimeoutSeconds;
static NSUserDefaults *probeDefaults;
static NSString *probeSuite;
static void clearProbeDefaults(void) { [probeDefaults removePersistentDomainForName:probeSuite]; }
@interface ProbeDefaults : NSObject
+ (NSUserDefaults *)standardUserDefaults;
@end
@implementation ProbeDefaults
+ (NSUserDefaults *)standardUserDefaults { return probeDefaults; }
@end
#define NSURLSession TransportSession
#import "Shared/LyricsSources/SGBoundedRequest.m"
#import "Shared/LyricsSources/LyricsTransport.inc"
#import "Shared/LyricsSources/Bugs.m"
// NetEase has its own 3-second request policy.
#define kTimeout kNetEaseTimeout
#import "Shared/LyricsSources/NetEase.m"
#undef kTimeout
#define kTimeout kMusixmatchTimeout
#define kBreakMs kMusixmatchBreakMs
#define requestFor musixmatchRequestFor
#define NSUserDefaults ProbeDefaults
#import "Shared/LyricsSources/Musixmatch.m"
#undef NSUserDefaults
#undef requestFor
#undef kBreakMs
#undef kTimeout
#undef NSURLSession
BOOL SGLocalFileIs(NSString *uri) { return NO; }
NSDictionary *SGLocalFileInfo(NSString *uri) { return nil; }
@implementation SGLyricsResult
@end
@implementation SGLyricsQuery
@end
void SGLyricsPageLines(NSArray *lines, NSArray **starts, NSArray **texts) {
    NSMutableArray *at = [NSMutableArray array], *words = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) { [at addObject:@(line.start)]; [words addObject:SGKaraokeLineText(line)]; }
    *starts = at; *texts = words;
}
static NSString *fixtureISRC;
static BOOL holdISRC, cancelledISRC, failedISRC;
static void (^heldISRC)(NSString *, BOOL);
void SGSpotifyISRC(NSString *uri, NSUInteger tries, void (^done)(NSString *)) { done(fixtureISRC); }
dispatch_block_t SGSpotifyISRCWithOutcome(NSString *uri, NSUInteger tries, void (^done)(NSString *, BOOL)) {
    isrcLookups++;
    if (holdISRC) heldISRC = done;
    else done(fixtureISRC, failedISRC);
    return ^{ cancelledISRC = YES; heldISRC = nil; };
}
static dispatch_block_t plusHedge;
static void plusAfter(dispatch_time_t delay, dispatch_queue_t queue, dispatch_block_t block) {
    CHECK(queue == dispatch_get_main_queue() && delay == 750 * NSEC_PER_MSEC);
    plusHedge = block;
}
#define dispatch_time(now, delta) (delta)
#define dispatch_after plusAfter
#import "Shared/LyricsSources/LyricsPlus.m"
#undef dispatch_after
static dispatch_block_t openDeadline;
static BOOL catalogDelivered;
static void openAfter(dispatch_time_t delay, dispatch_queue_t queue, dispatch_block_t block) {
    CHECK(queue == dispatch_get_main_queue() && delay > 0 && delay < SGLyricsRequestTimeoutSeconds * NSEC_PER_SEC);
    openDeadline = block;
}
static void observeCatalog(id (^work)(void), void (^done)(id)) {
    SGLyricsTransform(work, ^(id value) {
        done(value);
        catalogDelivered = YES;
    });
}
#define dispatch_after openAfter
#define SGLyricsTransform observeCatalog
#import "Shared/LyricsSources/OpenLyrics.m"
#undef SGLyricsTransform
#undef dispatch_after
#undef dispatch_time
NSString *SGLyricsTranslationLanguage(void) { return nil; }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
static NSDictionary *storedTranslations;
static NSDate *storedTranslationDate;
static BOOL translationsExpired;
void SGLyricsCacheReadTranslations(NSString *track, NSString *language, void (^done)(NSDictionary *, NSDate *, BOOL)) {
    done(storedTranslations[track][language], storedTranslationDate, translationsExpired);
}
void SGLyricsCacheSaveTranslations(NSString *track, NSString *language, NSDictionary *lines, NSDate *fetchedAt) {
    storedTranslations = @{track:@{language:lines}};
    storedTranslationDate = fetchedAt;
}
static void waitFor(BOOL *finished) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!*finished && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    CHECK(*finished);
}
static NSData *json(id value) { return [NSJSONSerialization dataWithJSONObject:value options:0 error:nil]; }

static SGLyricsResult *amllAnswer(NSString *track, NSInteger seconds) {
    SGLyricsQuery *query = SGLyricsQuery.new;
    query.trackID = track;
    query.title = @"Not sent";
    query.seconds = seconds;
    query.requestContext = SGLyricsRequestContext.new;
    __block BOOL finished = NO;
    __block SGLyricsResult *answer;
    SGAMLLAsk(query, ^(SGLyricsResult *result) {
        CHECK(NSThread.isMainThread && !finished);
        answer = result;
        finished = YES;
    });
    waitFor(&finished);
    return answer;
}

static void checkAMLL(void) {
    NSString *lang = NSLocale.preferredLanguages.firstObject ?: @"en-US";
    NSString *ttml = [NSString stringWithFormat:@"<tt xmlns=\"http://www.w3.org/ns/ttml\" xmlns:ttm=\"http://www.w3.org/ns/ttml#metadata\">"
        "<body><div><p begin=\"00:01.000\" end=\"00:03.000\" ttm:agent=\"v1\">"
        "<span begin=\"00:01.000\" end=\"00:02.000\">made</span> <span begin=\"00:02.000\" end=\"00:03.000\">up</span>"
        "<span ttm:role=\"x-translation\" xml:lang=\"%@\">编的</span><span ttm:role=\"x-roman\">meido appu</span>"
        "<span ttm:role=\"x-bg\"><span begin=\"00:02.500\" end=\"00:03.000\">(oh)</span></span></p>"
        "<p begin=\"00:04.000\" end=\"00:06.000\" ttm:agent=\"v2\"><span begin=\"00:04.000\" end=\"00:06.000\">words</span></p></div></body></tt>", lang];
    __block NSInteger requests = 0;
    __block NSString *xml = ttml;
    reply = ^NSData *(NSURLRequest *request) {
        requests++;
        CHECK(SGLyricsRequestIsMarked(request) && [request.URL.host isEqual:@"api.amll.dev"]);
        CHECK([request.URL.path isEqual:@"/v1/lyrics/get"] && request.URL.query.length == 32 &&
            [request.URL.query hasPrefix:@"spotifyId="] && !request.HTTPBody.length);
        return json(@{@"data": @{@"lyrics": xml}});
    };
    replyStatus = 200;
    SGLyricsResult *got = amllAnswer(@"aaaaaaaaaaaaaaaaaaaaa1", 2);
    CHECK(got.synced && got.wordTimed && got.karaokeLines.count == 2);
    CHECK(got.karaokeLines[0].words.count == 2 && [got.karaokeLines[0].translation isEqual:@"编的"]);
    CHECK(got.karaokeLines[0].pronunciation && got.karaokeLines[0].backing);
    CHECK(got.karaokeLines[0].align != got.karaokeLines[1].align);
    CHECK(!amllAnswer(@"aaaaaaaaaaaaaaaaaaaaa2", 1) && !amllAnswer(@"aaaaaaaaaaaaaaaaaaaaa2", 1) && requests == 2);
    CHECK(amllAnswer(@"aaaaaaaaaaaaaaaaaaaaa3", 0));
    CHECK(!amllAnswer(@"spotify:local:a:b:c:1", 200) && requests == 3);
    NSString *missing = @"bbbbbbbbbbbbbbbbbbbbb1";
    replyStatus = 404;
    CHECK(!amllAnswer(missing, 200) && !amllAnswer(missing, 200) && requests == 4);
    SGAMLLForget(missing);
    replyStatus = 200;
    xml = @"<tt><body><p begin=";
    CHECK(!amllAnswer(missing, 200) && !amllAnswer(missing, 200) && requests == 5);
    xml = ttml;
    for (NSNumber *status in @[@429, @503]) {
        replyStatus = status.integerValue;
        CHECK(!amllAnswer(@"ccccccccccccccccccccc1", 200));
        SGLyricsResetHostRateLimits();
    }
    replyStatus = 200;
    CHECK(amllAnswer(@"ccccccccccccccccccccc1", 200) && requests == 8);
    puts("AMLL: marked id-only request, TTML voices and extras, duration, remembered misses, forget and transient errors passed");
}

static void checkUpstream404(void) {
    for (NSString *upstream in @[@"RTO", @"BAD", @"NOT_FOUND"]) {
        replyStatus = 404;
        reply = ^NSData *(NSURLRequest *request) {
            return json(@{@"error": @{@"status": @404, @"message": @"Lyrics not found in sources: qapple, qq, deezer"},
                          @"processingTime": @{@"sourcesStatus": @{@"qq": @{@"status": upstream}}}});
        };
        SGLyricsQuery *query = [SGLyricsQuery new];
        query.title = @"Fixture"; query.artist = @"Singer"; query.seconds = 200;
        query.requestContext = [SGLyricsRequestContext new];
        __block BOOL finished = NO;
        SGLyricsPlusAsk(query, ^(SGLyricsResult *result) { CHECK(!result); finished = YES; });
        waitFor(&finished);
        CHECK(query.requestContext.failed == ![upstream isEqual:@"NOT_FOUND"]);
        CHECK((query.requestContext.emptyNameSearch != nil) == [upstream isEqual:@"NOT_FOUND"]);
    }
    replyStatus = 200;
    puts("LyricsPlus probe: upstream RTO/BAD in 404 is failure; healthy 404 stays searchable");
}

static SGLyricsResult *probeAnswer(SGLyricsAsk ask, SGLyricsRequestContext *context) {
    SGLyricsQuery *query = [SGLyricsQuery new];
    query.trackID = NSUUID.UUID.UUIDString;
    query.title = @"Fixture"; query.artist = @"Singer"; query.seconds = 200;
    query.requestContext = context;
    __block BOOL finished = NO;
    __block SGLyricsResult *answer;
    ask(query, ^(SGLyricsResult *result) { answer = result; finished = YES; });
    waitFor(&finished);
    return answer;
}

static void checkTokenCancellation(void) {
    holdISRC = YES; cancelledISRC = NO;
    SGLyricsQuery *bini = [SGLyricsQuery new];
    bini.trackID = @"0000000000000000000001";
    bini.requestContext = [SGLyricsRequestContext new];
    SGBiniLyricsAsk(bini, ^(SGLyricsResult *result) { CHECK(NO); });
    [bini.requestContext cancelRequests];
    CHECK(cancelledISRC);
    holdISRC = NO;
    [probeDefaults removeObjectForKey:@"spotifyglass.musixmatch.token"];
    heldTokenTasks = [NSMutableArray array];
    NSMutableArray<SGLyricsQuery *> *queries = [NSMutableArray array];
    for (NSUInteger i = 0; i < 2; i++) {
        SGLyricsQuery *query = [SGLyricsQuery new];
        query.trackID = NSUUID.UUID.UUIDString;
        query.requestContext = [SGLyricsRequestContext new];
        [queries addObject:query];
        SGMusixmatchAsk(query, ^(SGLyricsResult *result) { CHECK(!result); });
    }
    TransportTask *task = heldTokenTasks.firstObject;
    CHECK(task);
    [queries[0].requestContext cancelRequests];
    CHECK(!task.cancelled);
    [queries[1].requestContext cancelRequests];
    CHECK(task.cancelled);
    heldTokenTasks = nil;
    puts("shared token: cancelling one subscriber preserves the other; last subscriber cancels transport");
}

static void checkProbeShapes(void) {
    // Reduced, redacted response shapes from design/lyrics-proton; lyric text is synthetic.
    for (NSNumber *status in @[@403, @500, @502]) {
        replyStatus = status.integerValue;
        reply = ^NSData *(NSURLRequest *request) {
            if ([status isEqual:@500]) return json(@{@"status": @500, @"error": @"Internal Server Error",
                @"exception": @"java.lang.NullPointerException", @"message": @"No message available", @"path": @"/api/getSearchList"});
            if ([status isEqual:@502]) return [@"error code: 502" dataUsingEncoding:NSUTF8StringEncoding];
            return [@"<!DOCTYPE html><html><title>Just a moment...</title><body>Enable JavaScript and cookies to continue</body></html>"
                dataUsingEncoding:NSUTF8StringEncoding];
        };
        SGLyricsRequestContext *context = [SGLyricsRequestContext new];
        CHECK(!probeAnswer(SGGeniusAsk, context) && context.failed && !context.emptyNameSearch);
        SGLyricsResetHostRateLimits();
    }
    replyStatus = 200;
    for (NSNumber *code in @[@(NSURLErrorNetworkConnectionLost), @(NSURLErrorTimedOut)]) {
        replyError = [NSError errorWithDomain:NSURLErrorDomain code:code.integerValue userInfo:nil];
        reply = ^NSData *(NSURLRequest *request) { return nil; };
        SGLyricsRequestContext *context = [SGLyricsRequestContext new];
        __block BOOL finished = NO;
        SGLyricsGetJSONIn(context, [NSURL URLWithString:@"https://pipe.deezer.com/api"], nil,
            ^(id root) { CHECK(!root && context.failed); finished = YES; });
        waitFor(&finished);
    }
    replyError = nil;
    reply = ^NSData *(NSURLRequest *request) { return json(@{@"code": @2001, @"subcode": @0,
        @"data": @{@"song": @{@"itemlist": @[]}}}); };
    SGLyricsRequestContext *context = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGQQMusicAsk, context) && context.failed);
    for (NSNumber *lyricCode in @[@10006, @0]) {
        __block BOOL plain = NO;
        reply = ^NSData *(NSURLRequest *request) {
            if ([request.URL.host isEqual:@"c.y.qq.com"]) {
                CHECK([[request valueForHTTPHeaderField:@"Referer"] isEqual:@"https://y.qq.com/"]);
                return json(@{@"code": @0, @"subcode": @0, @"data": @{@"song": @{@"itemlist": @[
                    @{@"id": @"21", @"name": @"Fixture", @"singer": @"Singer"}]}}});
            }
            NSString *wire = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
            if ([wire containsString:@"CgiGetTrackInfo"]) return json(@{@"code": @0, @"req": @{@"code": @0, @"data": @{@"tracks": @[
                @{@"id": @21, @"name": @"Fixture", @"singer": @[@{@"name": @"Singer"}], @"interval": @206}]}}});
            CHECK([wire containsString:plain ? @"\"qrc\":0" : @"\"qrc\":1"]);
            NSString *lyric = plain ? @"WzAwOjAxXUxSQw==" : @"9BCD223398A0FF7E";
            plain = YES;
            return json(@{@"code": @0, @"music.musichallSong.PlayLyricInfo.GetPlayLyricInfo":
                @{@"code": lyricCode, @"data": @{@"lyric": lyric}}});
        };
        context = [SGLyricsRequestContext new];
        SGLyricsResult *result = probeAnswer(SGQQMusicAsk, context);
        if (lyricCode.integerValue) CHECK(!result && context.failed);
        else CHECK(result.synced && [result.texts.firstObject isEqual:@"LRC"] && !context.failed);
    }
    replyStatus = 404;
    reply = ^NSData *(NSURLRequest *request) {
        return json(@{@"success": @NO, @"error": @"Lyrics not found", @"code": @"NOT_FOUND"});
    };
    context = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGUnisonAsk, context) && !context.failed);
    replyStatus = 200;
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqual:@"www.genie.co.kr"])
            return [@"<tr class='list' songid='7'><a class='title' title='Fixture'>Fixture</a><a class='artist'>Singer</a></tr>"
                dataUsingEncoding:NSUTF8StringEncoding];
        return [@"NOT FOUND LYRICS" dataUsingEncoding:NSUTF8StringEncoding];
    };
    context = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGGenieAsk, context) && !context.failed);
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.path containsString:@"search"]) return json(@{@"code": @200, @"result": @{@"songs": @[
            @{@"id": @4, @"name": @"Fixture", @"duration": @200000, @"artists": @[@{@"name": @"Singer"}]},
            @{@"id": @5, @"name": @"Fixture", @"duration": @201000, @"artists": @[@{@"name": @"Singer"}]},
            @{@"id": @6, @"name": @"Fixture", @"duration": @202000, @"artists": @[@{@"name": @"Singer"}]}]}});
        if ([request.URL.query containsString:@"id=5"]) { replyStatus = 429; return nil; }
        CHECK([request.URL.query containsString:@"id=4"]);
        return json(@{@"code": @200, @"lrc": @{@"lyric": @"[00:01]Only line timing"}});
    };
    context = [SGLyricsRequestContext new];
    NSTimeInterval started = NSDate.date.timeIntervalSince1970;
    SGLyricsResult *saved = probeAnswer(SGNetEaseAsk, context);
    CHECK(saved.synced && [saved.texts.firstObject isEqual:@"Only line timing"] && !context.failed);
    CHECK(context.rateLimitUntil >= started + 7 && context.rateLimitUntil <= NSDate.date.timeIntervalSince1970 + 7);
    replyStatus = 200;
    fixtureISRC = @"FIXTUREISRC";
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.path isEqual:@"/s/FIXTUREISRC.ttml"]) { replyStatus = 404; return nil; }
        replyStatus = 200;
        if ([request.URL.host isEqual:@"lrc.red"] && [request.URL.path isEqual:@"/api/v1"]) return json(@{@"results": @[
            @{@"lyricsUrl": @"https://lrc.red/s/name-fallback.ttml", @"timing_type": @"word", @"duration": @200}]});
        return [@"<tt timing=\"Word\"><body><div><p begin=\"1s\" end=\"2s\"><span begin=\"1s\" end=\"2s\">Name fallback</span></p></div></body></tt>"
            dataUsingEncoding:NSUTF8StringEncoding];
    };
    context = [SGLyricsRequestContext new];
    SGLyricsResult *named = probeAnswer(^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
        query.trackID = @"1234567890123456789012";
        SGBiniLyricsAsk(query, done);
    }, context);
    CHECK(!context.failed && [SGKaraokeLineText(named.karaokeLines.firstObject) isEqual:@"Name fallback"]);
    reply = ^NSData *(NSURLRequest *request) {
        CHECK([request.URL.path isEqual:@"/s/FIXTUREISRC.ttml"]);
        return [@"<tt xmlns:lrc=\"http://lrc.red/lyric-ttml-internal\" lrc:timing=\"None\"><body><div><p>Exact words</p></div></body></tt>" dataUsingEncoding:NSUTF8StringEncoding];
    };
    context = SGLyricsRequestContext.new;
    SGLyricsResult *plain = probeAnswer(^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
        query.trackID = @"1234567890123456789012";
        SGBiniLyricsAsk(query, done);
    }, context);
    CHECK(!context.failed && !plain.synced && !plain.wordTimed && [plain.texts.firstObject isEqual:@"Exact words"]);
    fixtureISRC = nil;
    [probeDefaults setObject:@"fixture-token" forKey:@"spotifyglass.musixmatch.token"];
    replyStatus=429;
    reply=^NSData *(NSURLRequest *request){return nil;};
    context=SGLyricsRequestContext.new;
    NSTimeInterval before=NSDate.date.timeIntervalSince1970;
    CHECK(!probeAnswer(SGMusixmatchAsk,context));
    CHECK(context.rateLimitUntil>=before+7 && !context.definiteMiss && SGMusixmatchQuiet());
    SGLyricsResetHostRateLimits();
    CHECK(!SGMusixmatchQuiet());
    replyStatus=403;
    reply=^NSData *(NSURLRequest *request){return [@"<html>" dataUsingEncoding:NSUTF8StringEncoding];};
    context=SGLyricsRequestContext.new;
    CHECK(!probeAnswer(SGMusixmatchAsk,context) && context.failed && SGMusixmatchQuiet());
    CHECK([[probeDefaults stringForKey:@"spotifyglass.musixmatch.token"] isEqualToString:@"fixture-token"]);
    SGLyricsResetHostRateLimits();
    replyStatus=200;
    reply=^NSData *(NSURLRequest *request){
        return json(@{@"message":@{@"header":@{@"status_code":@200},@"body":@{@"macro_calls":@{
            @"matcher.track.get":@{@"message":@{@"header":@{@"status_code":@404}}}}}}});
    };
    context=SGLyricsRequestContext.new;
    CHECK(!probeAnswer(SGMusixmatchAsk,context) && context.definiteMiss && !context.failed);
    for (NSNumber *matcherCode in @[@400, @200]) {
        reply = ^NSData *(NSURLRequest *request) {
            if ([request.URL.path hasSuffix:@"token.get"])
                return json(@{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"user_token": @"fixture-token"}}});
            id calls = @{
                @"matcher.track.get": @{@"message": @{@"header": @{@"status_code": matcherCode}, @"body": @""}},
                @"track.richsync.get": @{@"message": @{@"header": @{@"status_code": @404}, @"body": @""}},
                @"track.subtitles.get": @{@"message": @{@"header": @{@"status_code": matcherCode},
                    @"body": [matcherCode isEqual:@400] ? @"" : @{@"subtitle_list": @[@{@"subtitle": @{@"subtitle_body":
                        @"[{\"text\":\"Available subtitles\",\"time\":{\"total\":1}},{\"text\":\"\",\"time\":{\"total\":2}}]"}}]}}}
            };
            return json(@{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"macro_calls": calls}}});
        };
        context = [SGLyricsRequestContext new];
        SGLyricsResult *answer = probeAnswer(SGMusixmatchAsk, context);
        CHECK(context.failed == [matcherCode isEqual:@400]);
        if ([matcherCode isEqual:@400]) CHECK(!answer);
        if ([matcherCode isEqual:@200]) CHECK([SGKaraokeLineText(answer.karaokeLines.firstObject) isEqual:@"Available subtitles"]);
    }
    puts("probe shapes: challenges, upstream errors, resets/timeouts, QQ 2001, healthy misses and missing timing capability passed");
}
static void checkSameTrackCancellation(void) {
    for (NSNumber *macro in @[@NO, @YES]) for (NSUInteger cancelledIndex = 0; cancelledIndex < 2; cancelledIndex++) {
        holdMacro = macro.boolValue;
        heldTokenTasks = [NSMutableArray array];
        if (holdMacro) [probeDefaults setObject:@"fixture-token" forKey:@"spotifyglass.musixmatch.token"];
        else [probeDefaults removeObjectForKey:@"spotifyglass.musixmatch.token"];
        replyStatus = 200;
        reply = ^NSData *(NSURLRequest *request) {
            if ([request.URL.path hasSuffix:@"token.get"])
                return json(@{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"user_token": @"fixture-token"}}});
            return json(@{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"macro_calls": @{
                @"track.lyrics.get": @{@"message": @{@"header": @{@"status_code": @200},
                    @"body": @{@"lyrics": @{@"lyrics_body": @"Surviving subscriber"}}}}
            }}}});
        };
        NSString *track = NSUUID.UUID.UUIDString;
        NSMutableArray *contexts = [NSMutableArray array];
        __block BOOL received = NO;
        for (NSUInteger index = 0; index < 2; index++) {
            SGLyricsQuery *query = [SGLyricsQuery new];
            query.trackID = track;
            query.requestContext = [SGLyricsRequestContext new];
            [contexts addObject:query.requestContext];
            SGMusixmatchAsk(query, ^(SGLyricsResult *result) {
                CHECK(index != cancelledIndex);
                CHECK([SGKaraokeLineText(result.karaokeLines.firstObject) isEqual:@"Surviving subscriber"]);
                CHECK(!query.requestContext.failed);
                received = YES;
            });
        }
        TransportTask *task = heldTokenTasks.firstObject;
        CHECK(task != nil);
        [contexts[cancelledIndex] cancelRequests];
        CHECK(!task.cancelled);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), task.work);
        waitFor(&received);
        heldTokenTasks = nil;
    }
    holdMacro = NO;
    puts("same-track subscribers: either subscriber detaches during token or macro without cancelling the survivor");
}
static void checkBackgroundHostRateLimit(void) {
    SGLyricsResetHostRateLimits();
    Method sharedApp = class_getClassMethod(UIApplication.class, @selector(sharedApplication));
    IMP originalSharedApp = method_setImplementation(sharedApp, (IMP)transportSharedApplication);
    transportApp = [TransportApp new];
    transportApp.applicationState = UIApplicationStateBackground;

    // 1. LyricsPlus mirror 1 returns 429 on track 1 -> mirror 2 wins cleanly.
    // On track 2 in background, mirror 1 receives 0 requests and mirror 2 still wins.
    __block NSUInteger mirror1Hits = 0, mirror2Hits = 0;
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqual:@"lyricsplus.binimum.org"]) {
            mirror1Hits++;
            replyStatus = 429;
            return nil;
        }
        CHECK([request.URL.host isEqual:@"lyricsplus.prjktla.my.id"]);
        mirror2Hits++;
        replyStatus = 200;
        return json(@{@"type": @"Word", @"lyrics": @[
            @{@"text": @"Mirror Two", @"time": @1000, @"duration": @1000, @"syllabus": @[
                @{@"text": @"Mirror Two", @"time": @1000, @"duration": @1000}]}]});
    };
    SGLyricsRequestContext *ctx1 = [SGLyricsRequestContext new];
    SGLyricsResult *r1 = probeAnswer(SGLyricsPlusAsk, ctx1);
    CHECK(r1 && !ctx1.failed && mirror1Hits == 1 && mirror2Hits == 1);
    preferredPlusHost = nil;
    SGLyricsRequestContext *ctx2 = [SGLyricsRequestContext new];
    SGLyricsResult *r2 = probeAnswer(SGLyricsPlusAsk, ctx2);
    CHECK(r2 && !ctx2.failed && mirror1Hits == 1 && mirror2Hits == 2);
    preferredPlusHost = nil;

    // 2. Unison returns 429 on track 1 -> track 2 skips unison.boidu.dev (0 hits, marked failed
    // with rateLimitUntil so it never turns into a miss), while unrelated lrclib.net still wins.
    __block NSUInteger unisonHits = 0, lrclibHits = 0;
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqual:@"unison.boidu.dev"]) {
            unisonHits++;
            replyStatus = 429;
            return nil;
        }
        if ([request.URL.host isEqual:@"lrclib.net"]) {
            lrclibHits++;
            replyStatus = 200;
            return json(@{@"id": @9, @"trackName": @"Fixture", @"artistName": @"Singer", @"duration": @200, @"syncedLyrics": @"[00:01]Healthy\n[00:02]"});
        }
        return nil;
    };
    SGLyricsRequestContext *u1 = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGUnisonAsk, u1) && u1.failed && unisonHits == 1);
    SGLyricsRequestContext *u2 = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGUnisonAsk, u2) && u2.failed && u2.rateLimitUntil > 0 && !u2.emptyNameSearch && unisonHits == 1);
    SGLyricsRequestContext *l2 = [SGLyricsRequestContext new];
    CHECK(probeAnswer(SGLrcLibAsk, l2) && !l2.failed && lrclibHits == 1);

    // 3. Foreground playback shares the cooldown; deliberate requests and Pixie do not.
    transportApp.applicationState = UIApplicationStateActive;
    SGLyricsRequestContext *uFg = [SGLyricsRequestContext new];
    probeAnswer(SGUnisonAsk, uFg);
    CHECK(uFg.failed && uFg.rateLimitUntil > 0 && unisonHits == 1);
    SGLyricsRequestContext *manual = [SGLyricsRequestContext new];
    manual.userInitiated = YES;
    probeAnswer(SGUnisonAsk, manual);
    CHECK(unisonHits == 2);
    transportApp.applicationState = UIApplicationStateBackground;
    SGLyricsRequestContext *uBulk = [SGLyricsRequestContext new];
    uBulk.batch = SGLyricsBatchPixie;
    probeAnswer(SGUnisonAsk, uBulk);
    CHECK(unisonHits == 3);

    // 4. spclient.wg.spotify.com 429 skips BiniLyrics ISRC lookup in background -> name search wins.
    SGLyricsRequestContext *sp = [SGLyricsRequestContext new];
    NSHTTPURLResponse *sp429 = [[NSHTTPURLResponse alloc] initWithURL:[NSURL URLWithString:@"https://spclient.wg.spotify.com/color-lyrics/v2/track/x"]
        statusCode:429 HTTPVersion:@"HTTP/2" headerFields:@{@"Retry-After": @"30"}];
    [sp noteResponse:sp429 error:nil];
    isrcLookups = 0;
    replyStatus = 200;
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqual:@"lrc.red"] && [request.URL.path isEqual:@"/api/v1"]) return json(@{@"results": @[
            @{@"lyricsUrl": @"https://lrc.red/s/bini-bg.ttml", @"timing_type": @"word", @"duration": @200}]});
        return [@"<tt timing=\"Word\"><body><div><p begin=\"1s\" end=\"2s\"><span begin=\"1s\" end=\"2s\">Name wins</span></p></div></body></tt>" dataUsingEncoding:NSUTF8StringEncoding];
    };
    SGLyricsRequestContext *biniCtx = [SGLyricsRequestContext new];
    SGLyricsResult *biniRes = probeAnswer(^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
        query.trackID = @"1234567890123456789012";
        SGBiniLyricsAsk(query, done);
    }, biniCtx);
    CHECK(isrcLookups == 0 && biniRes && !biniCtx.failed && [SGKaraokeLineText(biniRes.karaokeLines.firstObject) isEqual:@"Name wins"]);

    replyStatus = 200;
    SGLyricsResetHostRateLimits();
    transportApp = nil;
    method_setImplementation(sharedApp, originalSharedApp);
    puts("host 429 isolation: mirror failover, cross-track skip, unrelated host, manual/bulk exemption and BiniLyrics ISRC skip passed");
}

static void completeHeldTaskAndDrain(TransportTask *task) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), task.work);
    CHECK(dispatch_semaphore_wait(task.finished, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0);
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    waitFor(&drained);
}

static NSDictionary *queryFields(NSURL *url) {
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems)
        fields[item.name] = item.value;
    return fields;
}

static void checkMirrorHealth(void) {
    SGLyricsResetHostRateLimits();
    preferredPlusHost = nil;
    NSArray *hosts = @[@"lyricsplus.binimum.org", @"lyricsplus.prjktla.my.id", @"lyrics.geeked.wtf"];
    for (NSString *host in hosts) {
        CHECK([SGLyricsProviderHosts() containsObject:host]);
        for (NSString *pattern in @[@"https://%@/", @"http://%@/", @"https://%@.invalid/", @"https://%@:8443/"]) {
            NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:pattern, host]];
            CHECK(SGLyricsProviderURLAllowed(url) == [pattern isEqual:@"https://%@/"]);
        }
    }
    NSMutableArray *attempts = [NSMutableArray array];
    reply = ^NSData *(NSURLRequest *request) {
        [attempts addObject:request.URL.host];
        replyStatus = 200;
        replyError = nil;
        if ([request.URL.host isEqual:hosts[0]]) replyError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
        if ([request.URL.host isEqual:hosts[1]]) replyStatus = 503;
        return json(@{@"type": @"Line", @"lyrics": @[@{@"time": @1000, @"duration": @1000, @"text": @"Third"}]});
    };
    CHECK([probeAnswer(SGLyricsPlusAsk, SGLyricsRequestContext.new).texts.firstObject isEqual:@"Third"]);
    CHECK([attempts isEqual:hosts]);
    CHECK(SGLyricsHostHealth(hosts[0]) == SGLyricsHostDegraded && SGLyricsHostHealth(hosts[1]) == SGLyricsHostCooling);
    preferredPlusHost = hosts[0];
    [attempts removeAllObjects];
    CHECK(probeAnswer(SGLyricsPlusAsk, SGLyricsRequestContext.new) && [attempts isEqual:@[hosts[2]]]);
    NSURL *spotify = [NSURL URLWithString:@"https://spclient.wg.spotify.com/"];
    NSHTTPURLResponse *limited = [[NSHTTPURLResponse alloc] initWithURL:spotify statusCode:429 HTTPVersion:nil
        headerFields:@{@"Retry-After": @"20"}];
    SGLyricsRequestContext *context = SGLyricsRequestContext.new;
    for (NSUInteger i = 0; i < 3; i++) [context noteResponse:limited error:nil];
    CHECK(SGLyricsHostHealth(spotify.host) == SGLyricsHostCooling &&
          SGLyricsHostRateLimitUntil(spotify.host) == context.rateLimitUntil);
    NSURL *mxm = [NSURL URLWithString:@"https://apic-appmobile.musixmatch.com/"];
    NSHTTPURLResponse *down = [[NSHTTPURLResponse alloc] initWithURL:mxm statusCode:530 HTTPVersion:nil headerFields:nil];
    for (NSUInteger i = 0; i < 3; i++) [SGLyricsRequestContext.new noteResponse:down error:nil];
    context = SGLyricsRequestContext.new;
    CHECK(!probeAnswer(SGMusixmatchAsk, context) && context.failed && context.recoveryUnavailable && context.originUnavailable);
    preferredPlusHost = nil;
    SGLyricsResetHostRateLimits();
    puts("LyricsPlus: HTTPS allowlist, timeout then 503 fallback and degraded preference demotion passed");
}

static NSString *const syncTrack = @"1234567890123456789012";
static SGLyricsResult *probeSync(NSString *code, NSData *data) {
    reply = ^NSData *(NSURLRequest *request) {
        CHECK([request.HTTPMethod isEqual:@"POST"] && !request.HTTPShouldHandleCookies);
        CHECK(([request.URL.path isEqual:[NSString stringWithFormat:@"/s/%@/sync", code]]));
        return data;
    };
    __block BOOL received = NO;
    __block SGLyricsResult *answer;
    CHECK(SGBiniRequestSync(syncTrack, code, ^(SGLyricsResult *result) {
        CHECK(NSThread.isMainThread && !received);
        answer = result;
        received = YES;
    }));
    waitFor(&received);
    return answer;
}

static void checkGeneratedLyrics(NSString *xml) {
    NSDictionary *wordRow = @{@"text": @"Say hi!", @"start": @1, @"end": @2.5, @"words": @[
        @{@"word": @"Say", @"start": @"1.025", @"end": @1.405},
        @{@"word": @"hi!", @"start": @1.5, @"end": @2.25}]};
    NSDictionary *syllableRow = @{@"text": @"안녕 세상", @"startTimeMs": @2600, @"endTimeMs": @4900,
        @"syllables": @[@{@"text": @"안", @"startMs": @2600, @"endMs": @3100},
                        @{@"text": @"녕", @"startMs": @3100, @"endMs": @3400},
                        @{@"text": @"세상", @"startMs": @3550, @"endMs": @4899}]};
    SGLyricsResult *answer = probeSync(@"GBABC2400001", json(@{@"isrc": @"gbabc2400001", @"success": @YES,
        @"data": @{@"lyrics": @{@"lines": @[wordRow, syllableRow]}}}));
    CHECK(answer.synced && answer.wordTimed && [answer.texts isEqual:(@[@"Say hi!", @"안녕 세상"])]);
    SGKaraokeLine *line = answer.karaokeLines.firstObject;
    CHECK(line.start == 1000 && line.end == 2500 && line.words.firstObject.start == 1025 && line.words.firstObject.end == 1405);
    line = answer.karaokeLines.lastObject;
    CHECK(line.start == 2600 && line.end == 4900 && line.words[1].joined && !line.words.lastObject.joined && line.words.lastObject.end == 4899);
    answer = probeSync(@"GBABC2400002", json(@{@"timeUnit": @"ms", @"lyrics": @[
        @{@"text": @"One", @"words": @[@{@"text": @"One", @"start": @30, @"end": @100}]}]}));
    CHECK(answer.wordTimed && answer.karaokeLines.firstObject.start == 30 && answer.karaokeLines.firstObject.end == 100);
    answer = probeSync(@"GBABC2400009", json(@{@"timeUnit": @"ms", @"lyrics": @[
        @{@"text": @"\u2F3Cと", @"words": @[@{@"text": @"\u2F3C", @"start": @30, @"end": @100},
                                         @{@"text": @"と", @"start": @120, @"end": @190}]}]}));
    CHECK(answer.wordTimed && [answer.texts.firstObject isEqual:@"心と"] && answer.karaokeLines.firstObject.words.lastObject.start == 120);
    answer = probeSync(@"GBABC2400003", [xml dataUsingEncoding:NSUTF8StringEncoding]);
    CHECK(answer.wordTimed && [answer.texts.firstObject isEqual:@"Generated"]);
    NSDictionary *badBeat = @{@"startMs":@(-100), @"endMs":@90000000, @"word":@"there"};
    NSDictionary *firstBeat = @{@"startMs":@1000, @"endMs":@1200, @"word":@"Hello"};
    NSDictionary *lastBeat = @{@"startMs":@1800, @"endMs":@2000, @"word":@"again"};
    answer = probeSync(@"GBABC2400004", json(@{@"lines":@[@{@"words":@[firstBeat, badBeat, lastBeat]}]}));
    line = answer.karaokeLines.firstObject;
    CHECK([SGKaraokeLineText(line) isEqual:@"Hello there again"] && line.words[1].start == 1200 && line.words[1].end == 1800);
    CHECK(!probeSync(@"GBABC2400005", json(@{@"lines":@[@{@"words":@[firstBeat, badBeat, badBeat, lastBeat]}]})));
    answer = probeSync(@"GBABC2400006", json(@{@"lines":@[@{@"words":@[firstBeat,
        @{@"word":@"there", @"startMs":@1300, @"endMs":@40000}, lastBeat]}]}));
    CHECK(answer.karaokeLines.firstObject.words[1].end == 1800);
    for (NSString *field in @[@"syllables", @"words"]) {
        NSDictionary *joined = @{field:@[@{@"text":@"wan", @"startMs":@1000, @"endMs":@1200},
                                          @{@"text":@"ted", @"startMs":@1200, @"endMs":@1500},
                                          @{@"text":@" now", @"startMs":@1500, @"endMs":@2000}]};
        answer = probeSync([field isEqual:@"words"] ? @"GBABC2400007" : @"GBABC2400008", json(@{@"lines":@[joined]}));
        CHECK([answer.texts.firstObject isEqual:@"wanted now"] && answer.karaokeLines.firstObject.words[1].joined);
    }
    puts("Generated sync: isolated invalid or overlapping beats repaired; adjacent corruption rejected");
    NSUInteger sequence = 10;
    for (id invalid in @[
        @{@"status": @"queued", @"ttml": xml}, @{@"success": @NO, @"lyrics": xml},
        @{@"error": @"failed", @"lines": @[wordRow]}, @{@"isrc": @"GBABC2400001", @"ttml": xml},
        @{@"data": @{@"isrc": NSNull.null, @"lines": @[wordRow]}},
        @{@"lyrics": @{@"metadata": @{@"isrc": @"GBABC2400002"}, @"lines": @[wordRow]}},
        @{@"trackId": @"2234567890123456789012", @"lines": @[wordRow]},
        @{@"timeUnit": @"samples", @"lines": @[wordRow]},
        @{@"lines": @[syllableRow, wordRow]}, @{@"lines": @[wordRow, @{@"text": @"Untimed"}]},
        @{@"lines": @[@{@"text": @"Say hi", @"words": wordRow[@"words"]}]},
        @{@"lines": @[@{@"text": @"Say hi!", @"start": @1.1, @"end": @3, @"words": wordRow[@"words"]}]},
        @{@"lines": @[@{@"start": @1, @"end": @2, @"words": wordRow[@"words"]}]},
        @{@"lines": @[@{@"syllables": @[@{@"text": @"a", @"start": @1, @"end": @2},
                                          @{@"text": @"b", @"start": @1.8, @"end": @3}]}]},
        @{@"ttml": @"<tt><body><p begin=\"1s\" end=\"2s\">Not words</p></body></tt>"},
        @{@"ttml": @"<tt><body><p begin=\"1s\" end=\"2s\"><span begin=\"1s\" end=\"3s\">Outside</span></p></body></tt>"}
    ]) {
        NSString *code = [NSString stringWithFormat:@"GBABC24%05lu", (unsigned long)sequence++];
        if (probeSync(code, json(invalid))) HARNESS_FAIL(@"accepted invalid sync: %@", invalid);
    }
    for (NSDictionary *bad in @[@{@"start": @NO, @"end": @1}, @{@"start": @"1x", @"end": @2},
                                @{@"start": @-1, @"end": @1}, @{@"start": @1, @"end": @1},
                                @{@"start": @86400, @"end": @86401}, @{@"startMs": @20, @"endMs": @19},
                                @{@"startMs": @20, @"end": @2}, @{@"start": @1}]) {
        NSMutableDictionary *word = bad.mutableCopy;
        word[@"text"] = @"x";
        NSString *code = [NSString stringWithFormat:@"GBABC24%05lu", (unsigned long)sequence++];
        if (probeSync(code, json(@{@"lines": @[@{@"words": @[word]}]}))) HARNESS_FAIL(@"accepted invalid clock: %@", bad);
    }
}

static void checkBiniTransport(void) {
    SGLyricsResetHostRateLimits();
    fixtureISRC = @"USUG11904206";
    SGLyricsAsk lookup = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
        query.trackID = @"1234567890123456789012";
        SGBiniLyricsAsk(query, done);
    };
    NSArray *paths = @[@"/s/USUG11904206.ttml", @"/s/USUG11904206.lrc"];
    for (NSString *lrc in @[@"[ar:Singer]\n[00:01.25]<00:01.25>First <00:01.70>word<00:01.99>\n[00:02]Second",
                            @"", @"[00:01]", @"[00:77]Bad", @"[00:01]<00:70.00>Bad", @"[00:01]<00:01.50>",
                            @"[00:01]Bad\nunrelated text", @"<html>Oops</html>"]) {
        NSMutableArray *requests = [NSMutableArray array];
        reply = ^NSData *(NSURLRequest *request) {
            CHECK([request.HTTPMethod isEqual:@"GET"] && SGLyricsBiniFileURLAllowed(request.URL));
            [requests addObject:request.URL.path];
            if ([request.URL.path isEqual:paths[0]]) { replyStatus = 404; return nil; }
            replyStatus = 200;
            if ([request.URL.path isEqual:paths[1]]) return [lrc dataUsingEncoding:NSUTF8StringEncoding];
            CHECK([request.URL.path isEqual:@"/api/v1"]);
            return json(@{@"results": @[]});
        };
        SGLyricsResult *answer = probeAnswer(lookup, SGLyricsRequestContext.new);
        if ([lrc hasPrefix:@"[ar:"]) {
            CHECK([requests isEqual:paths] && answer.synced && !answer.wordTimed && answer.karaokeLines.firstObject.start == 1250);
            CHECK([SGKaraokeLineText(answer.karaokeLines.firstObject) isEqual:@"First word"] && [answer.texts.firstObject isEqual:@"First word"]);
        } else CHECK(!answer && [requests isEqual:[paths arrayByAddingObject:@"/api/v1"]]);
    }
    fixtureISRC = nil;
    NSString *otherTrack = @"2234567890123456789012";
    NSString *isrc = @"USUG11904206";
    NSString *xml = @"<tt timing=\"Word\"><body><div><p begin=\"1s\" end=\"2s\"><span begin=\"1s\" end=\"2s\">Generated</span></p></div></body></tt>";
    NSData *valid = json(@{@"ttml": xml});
    reply = ^NSData *(NSURLRequest *request) {
        CHECK([request.HTTPMethod isEqual:@"POST"] && SGLyricsBiniFileURLAllowed(request.URL));
        return [request.URL.path isEqual:@"/s/USUG11904206/sync"] ? valid : json(@{@"lyrics": xml, @"isrc": @"USUG11904207"});
    };
    heldTokenTasks = [NSMutableArray array];
    holdAllTasks = YES;
    __block BOOL received = NO;
    CHECK(!SGBiniRequestSync(syncTrack, @"../../sync", nil) && !SGBiniRequestSync(@"not a track", isrc, nil));
    CHECK(SGBiniRequestSync(syncTrack, isrc, ^(SGLyricsResult *result) {
        CHECK(result.wordTimed && [result.texts.firstObject isEqual:@"Generated"]);
        received = YES;
    }));
    CHECK(!SGBiniRequestSync(otherTrack, isrc.lowercaseString, nil) && heldTokenTasks.count == 1);
    __block BOOL otherReceived = NO;
    CHECK(SGBiniRequestSync(otherTrack, @"USUG11904207", ^(SGLyricsResult *result) {
        CHECK(result.wordTimed && [result.texts.firstObject isEqual:@"Generated"]);
        otherReceived = YES;
    }));
    CHECK(heldTokenTasks.count == 2);
    completeHeldTaskAndDrain(heldTokenTasks.lastObject);
    waitFor(&otherReceived);
    CHECK(!received && !SGBiniRequestSync(otherTrack, isrc, nil));
    completeHeldTaskAndDrain(heldTokenTasks.firstObject);
    waitFor(&received);
    CHECK(!SGBiniRequestSync(otherTrack, isrc, nil) && !SGBiniRequestSync(syncTrack, @"USUG11904207", nil));
    heldTokenTasks = nil;
    holdAllTasks = NO;
    checkGeneratedLyrics(xml);
    NSUInteger sequence = 0;
    for (NSArray *sample in @[@[@202, valid], @[@200, json(@{@"status": @"queued"})], @[@200, json(@{@"lyrics": @42})],
                             @[@200, [@"not JSON" dataUsingEncoding:NSUTF8StringEncoding]], @[@200, json(@{@"ttml": @"<tt/>"})],
                             @[@200, valid, @YES], @[@302, valid], @[@429, valid], @[@503, valid]]) {
        NSString *code = [NSString stringWithFormat:@"USUG119%05lu", (unsigned long)sequence++];
        replyStatus = [sample[0] integerValue];
        replyError = sample.count == 3 ? [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil] : nil;
        NSTimeInterval start = NSDate.date.timeIntervalSince1970;
        CHECK(!probeSync(code, sample[1]));
        CHECK(!SGBiniRequestSync(otherTrack, code, nil));
        if (replyStatus == 429 || replyStatus == 503) {
            CHECK(SGLyricsHostRateLimitUntil(@"lrc.red") >= start + 7 && !SGBiniRequestSync(otherTrack, @"USUG11904208", nil));
            SGLyricsResetHostRateLimits();
            replyStatus = 200;
            CHECK(probeSync(code, valid).wordTimed);
        }
    }
    replyStatus = 200;
    puts("BiniLyrics: TTML 404 to LRC, malformed fallback, sync concurrency, deduplication, queued/error handling and cooldowns passed");
}

static void checkPlusWindow(void) {
    preferredPlusHost = nil;
    SGLyricsResetHostRateLimits();
    heldTokenTasks = [NSMutableArray array];
    holdAllTasks = YES;
    isrcLookups = 0;
    fixtureISRC = @"USUG11904206";
    SGLyricsQuery *q = [SGLyricsQuery new];
    q.title = @"Fixture"; q.artist = @"Singer feat. Extra"; q.seconds = 200; q.album = @"Record & More";
    q.trackID = @"1234567890123456789012";
    q.requestContext = SGLyricsRequestContext.new;
    __block BOOL received = NO;
    replyStatus = 200;
    reply = ^NSData *(NSURLRequest *request) {
        return json(@{@"type": @"Line", @"lyrics": @[@{@"time": @300, @"duration": @500, @"text": @"Won"}]});
    };
    SGLyricsPlusAsk(q, ^(SGLyricsResult *result) {
        CHECK(!received && [result.texts.firstObject isEqual:@"Won"]);
        received = YES;
    });
    TransportTask *slow = heldTokenTasks.firstObject;
    CHECK(isrcLookups == 1 && heldTokenTasks.count == 1 && [slow.originalRequest.URL.host isEqual:@"lyricsplus.binimum.org"]);
    CHECK([queryFields(slow.originalRequest.URL) isEqual:(@{@"title": @"Fixture", @"artist": @"Singer",
        @"album": @"Record & More", @"duration": @"200.000", @"isrc": fixtureISRC})]);
    plusHedge();
    TransportTask *second = heldTokenTasks.lastObject;
    CHECK(heldTokenTasks.count == 2 && [second.originalRequest.URL.host isEqual:@"lyricsplus.prjktla.my.id"]);
    plusHedge();
    TransportTask *fast = heldTokenTasks.lastObject;
    CHECK(heldTokenTasks.count == 3 && [fast.originalRequest.URL.host isEqual:@"lyrics.geeked.wtf"]);
    CHECK([queryFields(fast.originalRequest.URL) isEqual:queryFields(slow.originalRequest.URL)]);
    completeHeldTaskAndDrain(fast);
    waitFor(&received);
    CHECK(slow.cancelled && second.cancelled && !fast.cancelled);
    completeHeldTaskAndDrain(second);
    completeHeldTaskAndDrain(slow);
    [heldTokenTasks removeAllObjects];
    for (NSString *scenario in @[@"batch", @"non-track", @"missing"]) {
        q.requestContext = SGLyricsRequestContext.new;
        if ([scenario isEqual:@"batch"]) q.requestContext.batch = SGLyricsBatchPixie;
        q.trackID = [scenario isEqual:@"non-track"] ? @"short" : @"1234567890123456789012";
        if ([scenario isEqual:@"missing"]) fixtureISRC = nil;
        SGLyricsPlusAsk(q, ^(SGLyricsResult *r) { CHECK(NO); });
        TransportTask *sticky = heldTokenTasks.firstObject;
        CHECK([sticky.originalRequest.URL.host isEqual:@"lyrics.geeked.wtf"]);
        CHECK([queryFields(sticky.originalRequest.URL) isEqual:(@{@"title": @"Fixture", @"artist": @"Singer",
            @"album": @"Record & More", @"duration": @"200.000"})]);
        CHECK(isrcLookups == ([scenario isEqual:@"missing"] ? 2 : 1));
        [q.requestContext cancelRequests];
        plusHedge();
        CHECK(sticky.cancelled && heldTokenTasks.count == 1);
        completeHeldTaskAndDrain(sticky);
        [heldTokenTasks removeAllObjects];
    }
    holdISRC = YES; cancelledISRC = NO;
    q.requestContext = SGLyricsRequestContext.new;
    SGLyricsPlusAsk(q, ^(SGLyricsResult *r) { CHECK(NO); });
    [q.requestContext cancelRequests];
    CHECK(cancelledISRC && !heldTokenTasks.count);
    holdISRC = NO;
    preferredPlusHost = nil;
    plusHedge = nil;
    holdAllTasks = NO;
    heldTokenTasks = nil;
    puts("LyricsPlus: held primary, 750 ms hedge, sticky winner, cancellation and ISRC with metadata passed");
}

static void coolDownSpotify(void) {
    SGLyricsRequestContext *spotify = SGLyricsRequestContext.new;
    [spotify noteResponse:[[NSHTTPURLResponse alloc] initWithURL:[NSURL URLWithString:@"https://spclient.wg.spotify.com/"]
        statusCode:429 HTTPVersion:nil headerFields:@{@"Retry-After": @"30"}] error:nil];
}

static void checkPlusISRCFailure(void) {
    fixtureISRC = nil;
    failedISRC = YES;
    isrcLookups = 0;
    SGLyricsAsk ask = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
        query.trackID = @"1234567890123456789012";
        SGLyricsPlusAsk(query, done);
    };
    for (NSString *scenario in @[@"hit", @"miss", @"cooldown"]) {
        BOOL hit = [scenario isEqual:@"hit"], cooldown = [scenario isEqual:@"cooldown"];
        if (cooldown) coolDownSpotify();
        replyStatus = hit ? 200 : 404;
        reply = ^NSData *(NSURLRequest *request) {
            NSDictionary *params = queryFields(request.URL);
            CHECK(!params[@"isrc"] && [params[@"title"] isEqual:@"Fixture"]);
            if (hit) return json(@{@"type": @"Line", @"lyrics": @[@{@"time": @100, @"duration": @200, @"text": @"Found"}]});
            return json(@{@"error": @{@"status": @404}});
        };
        SGLyricsRequestContext *context = SGLyricsRequestContext.new;
        SGLyricsResult *result = probeAnswer(ask, context);
        CHECK(!context.emptyNameSearch && !context.definiteMiss);
        if (hit) CHECK([result.texts.firstObject isEqual:@"Found"] && !context.failed);
        else CHECK(!result && context.failed);
        if (cooldown) CHECK(isrcLookups == 2 && context.rateLimitUntil > NSDate.date.timeIntervalSince1970);
    }
    failedISRC = NO;
    preferredPlusHost = nil;
    SGLyricsResetHostRateLimits();
    replyStatus = 200;
    puts("LyricsPlus: failed ISRC permits hits; failed and cooled-down ISRC misses remain temporary");
}

static void deliverCatalog(TransportTask *task) {
    CHECK(task && !task.cancelled);
    catalogDelivered = NO;
    completeHeldTaskAndDrain(task);
    waitFor(&catalogDelivered);
}

static NSDictionary<NSString *, TransportTask *> *openRequests(void) {
    NSMutableDictionary *tasks = [NSMutableDictionary dictionary];
    for (TransportTask *task in heldTokenTasks) tasks[task.originalRequest.URL.path] = task;
    CHECK(tasks[@"/v1/lyrics"] && tasks[@"/get"] && tasks[@"/search"] && openDeadline);
    return tasks;
}

static void checkOpenRecording(NSDictionary *word) {
    NSString *title = @"Seven (feat. Latto) (Explicit Ver.)";
    for (NSString *scenario in @[@"deferred", @"primary", @"mismatch", @"length", @"failure", @"name", @"empty",
                                 @"local", @"batch", @"cooldown", @"cancel", @"deadline"]) {
        SGLyricsResetHostRateLimits();
        heldTokenTasks = [NSMutableArray array];
        BOOL primary = [scenario isEqual:@"primary"], name = [scenario isEqual:@"name"], empty = [scenario isEqual:@"empty"];
        BOOL deferred = [scenario isEqual:@"deferred"], expire = [scenario isEqual:@"deadline"], cancel = [scenario isEqual:@"cancel"];
        BOOL local = [scenario isEqual:@"local"], batch = [scenario isEqual:@"batch"], cooldown = [scenario isEqual:@"cooldown"];
        isrcLookups = 0;
        holdISRC = deferred || expire || cancel;
        cancelledISRC = NO;
        failedISRC = [scenario isEqual:@"failure"];
        fixtureISRC = failedISRC ? nil : [scenario isEqual:@"mismatch"] ? @"USA2P2330094" : @" USA2P2330093\n";
        reply = ^NSData *(NSURLRequest *request) {
            replyStatus = 200;
            NSString *path = request.URL.path;
            if ([path isEqual:@"/search"]) return json(@{@"results": @[]});
            if ([path isEqual:@"/v1/lyrics"]) {
                if (deferred) return json(@{@"primary": @{@"title": title, @"artist": @"Other",
                                                           @"isrc": @"USA2P2330094", @"plain": @"Other song"}});
                if (!primary) return json(@{@"count": @0, @"tracks": @[]});
                return json(@{@"primary": @{@"title": title, @"artist": @"Jung Kook", @"isrc": @"USA2P2330093",
                                            @"syncLevel": @"word", @"timed": @[word]}});
            }
            CHECK([path isEqual:@"/get"]);
            if (empty) {
                replyStatus = 404;
                return json(@{@"status": @404, @"detail": @"no lyrics found"});
            }
            return json(@{@"track": @{@"title": name ? @"Seven (Explicit Ver.)" : title, @"artist": name ? @"정국" : @"Jung Kook",
                                       @"isrc": @" usa2p2330093 ", @"duration": [scenario isEqual:@"length"] ? @188 : @183},
                          @"meta": @{@"level": @"word"}, @"lines": @[word]});
        };
        SGLyricsQuery *query = SGLyricsQuery.new;
        query.trackID = local ? @"spotify:local:A::S:183" : @"2HRgqmZQC0MC7GeNuDIXHN";
        query.title = title; query.artist = @"정국"; query.seconds = 183;
        SGLyricsRequestContext *context = SGLyricsRequestContext.new;
        if (batch) context.batch = SGLyricsBatchPixie;
        query.requestContext = context;
        __block BOOL received = NO;
        __block SGLyricsResult *result;
        SGOpenLyricsAsk(query, ^(SGLyricsResult *value) {
            CHECK(!received && NSThread.isMainThread);
            received = YES;
            result = value;
        });
        NSDictionary<NSString *, TransportTask *> *tasks = openRequests();
        CHECK(!isrcLookups);
        if (cooldown) coolDownSpotify();
        if (primary) deliverCatalog(tasks[@"/v1/lyrics"]);
        else {
            deliverCatalog(tasks[@"/get"]);
            if (cancel) {
                void (^late)(NSString *, BOOL) = heldISRC;
                CHECK(late && !received);
                [context cancelRequests];
                CHECK(cancelledISRC && tasks[@"/v1/lyrics"].cancelled && tasks[@"/search"].cancelled);
                late(fixtureISRC, NO);
                openDeadline();
                openDeadline = nil;
                CHECK(!received);
                continue;
            }
            if (!name) {
                deliverCatalog(tasks[@"/v1/lyrics"]);
                deliverCatalog(tasks[@"/search"]);
            }
        }
        if (local || batch || name || empty || cooldown || [scenario isEqual:@"length"]) CHECK(!isrcLookups);
        else CHECK(isrcLookups == 1);
        if (holdISRC) {
            CHECK(!received && heldISRC && !cancelledISRC);
            if (expire) {
                openDeadline();
                CHECK(cancelledISRC);
            } else {
                void (^resolve)(NSString *, BOOL) = heldISRC;
                resolve(fixtureISRC, NO);
            }
        }
        if (!received || context.failed || context.rateLimitUntil)
            HARNESS_FAIL(@"Open Lyrics %@: received=%d failed=%d rateLimitUntil=%g", scenario, received, context.failed, context.rateLimitUntil);
        if (primary || deferred || name) CHECK(result.wordTimed && [result.texts.firstObject isEqual:@"Sunrise now"]);
        else if (empty) CHECK(!result && context.emptyNameSearch && !context.definiteMiss);
        else CHECK(!result && context.definiteMiss && !context.emptyNameSearch);
        openDeadline = nil;
    }
    holdISRC = failedISRC = NO;
    fixtureISRC = nil;
}

static void checkOpenLyrics(void) {
    replyStatus = 200;
    NSDictionary *track = @{@"title": @"Fixture", @"artist": @"Singer", @"duration": @200};
    NSDictionary *word = @{@"text": @"Sunrise now", @"start": @1000, @"end": @2100, @"agent": @"v1",
        @"words": @[@{@"text": @"Sun", @"start": @1000, @"end": @1200},
                    @{@"text": @"rise", @"start": @1200, @"end": @1440},
                    @{@"text": @"now", @"start": @1600, @"end": @2100}]};
    NSDictionary *echo = @{@"text": @"Echo", @"start": @1700, @"end": @2000, @"isBackground": @YES,
        @"words": @[@{@"text": @"Echo", @"start": @1700, @"end": @2000}]};
    holdAllTasks = YES;
    for (NSString *scenario in @[@"primary", @"mux", @"apple", @"line", @"plain", @"miss", @"bad", @"gateway", @"partial", @"limited"]) {
        SGLyricsResetHostRateLimits();
        heldTokenTasks = [NSMutableArray array];
        reply = ^NSData *(NSURLRequest *request) {
            CHECK(SGLyricsRequestIsMarked(request));
            replyStatus = 200;
            NSURL *url = request.URL;
            NSDictionary *fields = queryFields(url);
            if ([url.host isEqual:@"api.liriqo-alfarrizi.my.id"]) {
                CHECK([url.path isEqual:@"/v1/lyrics"] && [fields[@"title"] isEqual:@"Fixture"] &&
                      [fields[@"artist"] isEqual:@"Singer"] && [fields[@"duration"] isEqual:@"200"]);
                if ([scenario isEqual:@"apple"]) { replyStatus = 403; return nil; }
                if ([scenario isEqual:@"limited"]) { replyStatus = 429; return nil; }
                NSMutableDictionary *primary = track.mutableCopy;
                primary[@"syncLevel"] = @"word";
                primary[@"timed"] = @[@{@"text": @"作曲：Fixture", @"start": @0}, word, echo];
                if ([scenario isEqual:@"plain"]) {
                    primary[@"timed"] = @[];
                    primary[@"plain"] = @"Lyrics by: Someone\nReal text\nMore";
                } else if (![scenario isEqual:@"primary"]) primary[@"artist"] = @"Other";
                return json(@{@"primary": primary});
            }
            if ([url.host isEqual:@"api.lrcmux.dev"]) {
                CHECK([url.path isEqual:@"/get"] && [fields[@"artist"] isEqual:@"Singer"]);
                if ([scenario isEqual:@"plain"]) { replyStatus = 503; return nil; }
                if ([scenario isEqual:@"gateway"]) { replyStatus = 404; return json(@{@"error": @"Gateway routing failure"}); }
                if ([scenario isEqual:@"partial"] || [scenario isEqual:@"limited"]) {
                    replyStatus = 404;
                    return json(@{@"title": @"Not Found", @"status": @404, @"detail": @"no lyrics found"});
                }
                if ([scenario isEqual:@"bad"]) return json(@{@"track": track, @"lines": @[@42]});
                NSMutableDictionary *match = track.mutableCopy;
                BOOL line = [scenario isEqual:@"line"];
                if (!line && ![scenario isEqual:@"mux"]) match[@"duration"] = @240;
                NSMutableDictionary *row = word.mutableCopy;
                if (line) row[@"text"] = @"Sunrise now and later";
                return json(@{@"track": match, @"meta": @{@"level": @"word"}, @"lines": @[row]});
            }
            if ([url.host isEqual:@"itunes.apple.com"]) {
                CHECK([url.path isEqual:@"/search"] && [fields[@"term"] isEqual:@"Fixture Singer"]);
                if (![scenario isEqual:@"apple"]) return json(@{@"results": @[]});
                return json(@{@"results": @[
                    @{@"trackId": @1, @"trackName": @"Fixture (Remix)", @"artistName": @"Singer", @"trackTimeMillis": @200000},
                    @{@"trackId": @2, @"trackName": @"Fixture", @"artistName": @"Singer", @"trackTimeMillis": @250000},
                    @{@"trackId": @3, @"trackName": @"Fixture", @"artistName": @"Singer", @"trackTimeMillis": @200020}]});
            }
            CHECK([url.host isEqual:@"lyrics.paxsenix.org"] && [url.path isEqual:@"/apple-music/lyrics"] && [fields[@"id"] isEqual:@"3"]);
            return json(@{@"type": @"Syllable", @"metadata": @{@"duration": @200000,
                @"agents": @[@{@"id": @"V1000", @"type": @"group"}]}, @"content": @[
                @{@"timestamp": @4000, @"text": @"All", @"agent": @"v1000"},
                @{@"timestamp": @1000, @"endtime": @2100, @"agent": @"v1", @"text": @[
                    @{@"text": @"Sun", @"timestamp": @1000, @"endtime": @1200, @"part": @YES},
                    @{@"text": @"rise", @"timestamp": @1200, @"endtime": @1440, @"part": @NO},
                    @{@"text": @"now", @"timestamp": @1600, @"endtime": @2100, @"part": @NO}],
                  @"backgroundText": @[@{@"text": @"Echo", @"timestamp": @1700, @"endtime": @2000}]},
                @{@"timestamp": @2200, @"text": @"Second", @"agent": @"v2"},
                @{@"timestamp": @2200, @"text": @"Third", @"agent": @"v3"}]});
        };
        SGLyricsRequestContext *context = SGLyricsRequestContext.new;
        SGLyricsQuery *query = SGLyricsQuery.new;
        query.title = @"Fixture"; query.artist = @"Singer"; query.seconds = 200;
        query.requestContext = context;
        __block SGLyricsResult *result;
        __block BOOL received = NO;
        NSTimeInterval started = NSDate.date.timeIntervalSince1970;
        SGOpenLyricsAsk(query, ^(SGLyricsResult *value) {
            CHECK(!received && NSThread.isMainThread);
            result = value;
            received = YES;
        });
        query.title = @"Different song"; query.seconds = 900;
        NSDictionary<NSString *, TransportTask *> *tasks = openRequests();
        if ([scenario isEqual:@"mux"]) {
            deliverCatalog(tasks[@"/get"]);
            CHECK(received && tasks[@"/v1/lyrics"].cancelled && tasks[@"/search"].cancelled);
        } else if ([scenario isEqual:@"line"] || [scenario isEqual:@"partial"]) {
            deliverCatalog(tasks[@"/get"]);
            deliverCatalog(tasks[@"/search"]);
            CHECK(!received && !tasks[@"/v1/lyrics"].cancelled);
            openDeadline();
            CHECK(received && tasks[@"/v1/lyrics"].cancelled);
        } else {
            deliverCatalog(tasks[@"/v1/lyrics"]);
            if ([scenario isEqual:@"primary"]) CHECK(received && tasks[@"/get"].cancelled && tasks[@"/search"].cancelled);
            else {
                deliverCatalog(tasks[@"/get"]);
                deliverCatalog(tasks[@"/search"]);
                if ([scenario isEqual:@"apple"]) deliverCatalog(heldTokenTasks.lastObject);
            }
        }
        CHECK(received);
        openDeadline();
        openDeadline = nil;
        if ([scenario isEqual:@"bad"] || [scenario isEqual:@"gateway"] ||
            [scenario isEqual:@"partial"] || [scenario isEqual:@"limited"]) {
            CHECK(!result && context.failed && !context.emptyNameSearch && !context.definiteMiss);
            if ([scenario isEqual:@"limited"]) CHECK(context.rateLimitUntil >= started + 7);
        } else if ([scenario isEqual:@"miss"]) CHECK(!result && !context.failed && !context.emptyNameSearch && context.definiteMiss);
        else if ([scenario isEqual:@"plain"]) CHECK(!context.failed && !result.synced && [result.texts isEqual:(@[@"Real text", @"More"])]);
        else if ([scenario isEqual:@"line"]) CHECK(!context.failed && result.synced && !result.wordTimed && result.karaokeLines.firstObject.start == 1000 &&
            [result.texts.firstObject isEqual:@"Sunrise now and later"]);
        else {
            SGKaraokeLine *line = result.karaokeLines.firstObject;
            CHECK(result.wordTimed && !context.failed && [result.provider isEqual:@"Open Lyrics"]);
            if ([scenario isEqual:@"apple"]) {
                CHECK([[result.karaokeLines valueForKey:@"voice"] isEqual:(@[@"v1",@"v2",@"v3",@"v1000"])]);
                CHECK([[result.karaokeLines valueForKey:@"voiceIndex"] isEqual:(@[@0,@1,@2,@3])]);
                CHECK([[result.karaokeLines valueForKey:@"align"] isEqual:(@[@0,@1,@0,@1])]);
                CHECK(result.karaokeLines.lastObject.groupNumber == 1);
            } else CHECK(result.karaokeLines.count == 1);
            CHECK([SGKaraokeLineText(line) isEqual:@"Sunrise now"] && line.words[1].end == 1440);
            if (![scenario isEqual:@"mux"]) CHECK(line.backing.start == 1700 && [SGKaraokeLineText(line.backing) isEqual:@"Echo"]);
        }
    }
    checkOpenRecording(word);
    holdAllTasks = NO;
    heldTokenTasks = nil;
    replyStatus = 200;
    SGLyricsResetHostRateLimits();
    puts("Open Lyrics: parallel catalogs, ISRC matching, sibling cancellation, timed fallback, credits, backing vocals and miss classification passed");
}

static void checkSubrequestCancellation(void) {
    SGLyricsResetHostRateLimits();
    // LyricsPlus: cancelling during mirror 1 suppresses mirror 2 and late delivery.
    heldTokenTasks = [NSMutableArray array];
    holdAllTasks = YES;
    __block NSUInteger deliveries = 0;
    replyStatus = 404;
    reply = ^NSData *(NSURLRequest *request) {
        return json(@{@"error": @{@"status": @404}, @"processingTime": @{@"sourcesStatus": @{@"qq": @{@"status": @"NOT_FOUND"}}}});
    };
    SGLyricsQuery *q = [SGLyricsQuery new];
    q.title = @"Fixture"; q.artist = @"Singer"; q.seconds = 200;
    q.requestContext = [SGLyricsRequestContext new];
    SGLyricsPlusAsk(q, ^(SGLyricsResult *r) { deliveries++; });
    CHECK(heldTokenTasks.count == 1);
    TransportTask *first = heldTokenTasks.firstObject;
    [q.requestContext cancelRequests];
    CHECK(first.cancelled);
    completeHeldTaskAndDrain(first);
    CHECK(heldTokenTasks.count == 1 && deliveries == 0);

    [heldTokenTasks removeAllObjects];
    q.requestContext = SGLyricsRequestContext.new;
    q.trackID = @"2HRgqmZQC0MC7GeNuDIXHN";
    SGOpenLyricsAsk(q, ^(SGLyricsResult *r) { deliveries++; });
    [q.requestContext cancelRequests];
    for (TransportTask *task in heldTokenTasks) {
        CHECK(task.cancelled);
        completeHeldTaskAndDrain(task);
    }
    openDeadline();
    openDeadline = nil;
    CHECK(heldTokenTasks.count == 3 && deliveries == 0);

    // LrcLib: cancelling during /api/get suppresses /api/search.
    [heldTokenTasks removeAllObjects];
    deliveries = 0;
    q = [SGLyricsQuery new];
    q.title = @"Fixture"; q.artist = @"Singer"; q.seconds = 200;
    q.requestContext = [SGLyricsRequestContext new];
    SGLrcLibAsk(q, ^(SGLyricsResult *r) { deliveries++; });
    CHECK(heldTokenTasks.count == 1);
    first = heldTokenTasks.firstObject;
    [q.requestContext cancelRequests];
    CHECK(first.cancelled);
    completeHeldTaskAndDrain(first);
    CHECK(heldTokenTasks.count == 1 && deliveries == 0);

    // BiniLyrics: cancelling during lrc.red ISRC fetch suppresses searchByName.
    [heldTokenTasks removeAllObjects];
    deliveries = 0;
    fixtureISRC = @"CANCELISRC";
    q = [SGLyricsQuery new];
    q.trackID = @"1234567890123456789012"; q.title = @"Fixture"; q.artist = @"Singer"; q.seconds = 200;
    q.requestContext = [SGLyricsRequestContext new];
    SGBiniLyricsAsk(q, ^(SGLyricsResult *r) { deliveries++; });
    CHECK(heldTokenTasks.count == 1);
    first = heldTokenTasks.firstObject;
    [q.requestContext cancelRequests];
    CHECK(first.cancelled);
    completeHeldTaskAndDrain(first);
    CHECK(heldTokenTasks.count == 1 && deliveries == 0);
    fixtureISRC = nil;

    // NetEase: cancelling during cloudsearch/pc suppresses song/lyric/v1.
    [heldTokenTasks removeAllObjects];
    deliveries = 0;
    replyStatus = 200;
    reply = ^NSData *(NSURLRequest *request) {
        return json(@{@"code": @200, @"result": @{@"songs": @[
            @{@"id": @4, @"name": @"Fixture", @"duration": @200000, @"artists": @[@{@"name": @"Singer"}]}]}});
    };
    q = [SGLyricsQuery new];
    q.title = @"Fixture"; q.artist = @"Singer"; q.seconds = 200;
    q.requestContext = [SGLyricsRequestContext new];
    SGNetEaseAsk(q, ^(SGLyricsResult *r) { deliveries++; });
    CHECK(heldTokenTasks.count == 1);
    first = heldTokenTasks.firstObject;
    [q.requestContext cancelRequests];
    CHECK(first.cancelled);
    completeHeldTaskAndDrain(first);
    CHECK(heldTokenTasks.count == 1 && deliveries == 0);

    holdAllTasks = NO;
    heldTokenTasks = nil;
    puts("subrequest cancellation: LyricsPlus, LRCLIB, BiniLyrics and NetEase suppress chained children on cancel");
}

static void checkDefinitiveMissClassification(void) {
    SGLyricsResetHostRateLimits();
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqual:@"lyricsplus.binimum.org"]) { replyStatus = 429; return nil; }
        replyStatus = 404;
        return json(@{@"error": @{@"status": @404}});
    };
    for (NSUInteger i = 0; i < 2; i++) {
        SGLyricsRequestContext *limited = SGLyricsRequestContext.new;
        CHECK(!probeAnswer(SGLyricsPlusAsk, limited) && limited.failed && !limited.emptyNameSearch &&
              limited.rateLimitUntil > NSDate.date.timeIntervalSince1970);
    }
    SGLyricsResetHostRateLimits();
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqual:@"lyricsplus.binimum.org"]) { replyStatus = 530; return nil; }
        replyStatus = 404;
        return json(@{@"error": @{@"status": @404}, @"processingTime": @{@"sourcesStatus": @{@"qq": @{@"status": @"NOT_FOUND"}}}});
    };
    for (NSUInteger i = 0; i < 2; i++) {
        SGLyricsRequestContext *clean = SGLyricsRequestContext.new;
        CHECK(!probeAnswer(SGLyricsPlusAsk, clean) && !clean.failed && clean.emptyNameSearch && !clean.rateLimitUntil);
    }
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 404;
        return json(@{@"error": @{@"status": @404}, @"processingTime": @{@"sourcesStatus": @{@"qq": @{@"status": @"BAD"}}}});
    };
    SGLyricsRequestContext *down = SGLyricsRequestContext.new;
    CHECK(!probeAnswer(SGLyricsPlusAsk, down) && down.failed && down.recoveryUnavailable && !down.emptyNameSearch);
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        return json(@{@"type": @"None", @"lyrics": @[@{@"text": @"A verse", @"time": @0, @"duration": @0}],
                      @"processingTime": @{@"sourcesStatus": @{@"qq": @{@"status": @"BAD"}}}});
    };
    SGLyricsRequestContext *hit = SGLyricsRequestContext.new;
    SGLyricsResult *verse = probeAnswer(SGLyricsPlusAsk, hit);
    CHECK([verse.texts.firstObject isEqual:@"A verse"] && !verse.synced && !hit.failed);
    preferredPlusHost = nil;
    SGLyricsResetHostRateLimits();
    // Generic HTML 404 is NEVER a definitive miss for LyricsPlus, Unison, or LRCLIB search.
    replyStatus = 404;
    reply = ^NSData *(NSURLRequest *request) {
        return [@"<html><body>404 Not Found</body></html>" dataUsingEncoding:NSUTF8StringEncoding];
    };
    SGLyricsRequestContext *lp = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGLyricsPlusAsk, lp) && lp.failed && !lp.emptyNameSearch);
    SGLyricsRequestContext *un = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGUnisonAsk, un) && un.failed && !un.emptyNameSearch);
    SGLyricsRequestContext *lrcSearch = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
        query.seconds = 0;
        SGLrcLibAsk(query, done);
    }, lrcSearch) && lrcSearch.failed && !lrcSearch.emptyNameSearch);

    // Exact /api/get 404 followed by well-formed empty [] on /api/search IS a definitive miss.
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.path isEqual:@"/api/get"]) { replyStatus = 404; return nil; }
        replyStatus = 200;
        return json(@[]);
    };
    SGLyricsRequestContext *lrcMiss = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGLrcLibAsk, lrcMiss) && !lrcMiss.failed && lrcMiss.emptyNameSearch != nil);

    // Genie HTML error page (HTTP 200 without empty marker or list rows) and 404 on lyrics endpoint fail.
    replyStatus = 200;
    reply = ^NSData *(NSURLRequest *request) {
        return [@"<html><body>Service temporarily unavailable</body></html>" dataUsingEncoding:NSUTF8StringEncoding];
    };
    SGLyricsRequestContext *genieErr = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGGenieAsk, genieErr) && genieErr.failed && !genieErr.emptyNameSearch);
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqual:@"www.genie.co.kr"]) {
            replyStatus = 200;
            return [@"<tr class='list' songid='7'><a class='title' title='Fixture'>Fixture</a><a class='artist'>Singer</a></tr>" dataUsingEncoding:NSUTF8StringEncoding];
        }
        replyStatus = 404;
        return [@"<html>Not Found</html>" dataUsingEncoding:NSUTF8StringEncoding];
    };
    SGLyricsRequestContext *genie404 = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGGenieAsk, genie404) && genie404.failed);

    // S1-01: Bugs timed 404 + plain empty must fail (never definiteMiss); Bugs timed 200 empty + plain 200 empty confirms definiteMiss.
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.path hasSuffix:@"/getSearchList"]) {
            replyStatus = 200;
            return json(@{@"list": @[@{@"track_id": @9001, @"track_title": @"Fixture", @"len": @"3:20", @"artists": @[@{@"artist_nm": @"Singer"}]}]});
        }
        if ([request.URL.path containsString:@"/lyrics/T/"]) {
            replyStatus = 404;
            return [@"<html>Not Found</html>" dataUsingEncoding:NSUTF8StringEncoding];
        }
        replyStatus = 200;
        return json(@{@"lyrics": @""});
    };
    SGLyricsRequestContext *bugs404 = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGBugsAsk, bugs404) && bugs404.failed && !bugs404.definiteMiss && !bugs404.emptyNameSearch);
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        if ([request.URL.path hasSuffix:@"/getSearchList"]) {
            return json(@{@"list": @[@{@"track_id": @9002, @"track_title": @"Fixture", @"len": @"3:20", @"artists": @[@{@"artist_nm": @"Singer"}]}]});
        }
        return json(@{@"lyrics": @""});
    };
    SGLyricsRequestContext *bugsEmpty = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGBugsAsk, bugsEmpty) && !bugsEmpty.failed && bugsEmpty.definiteMiss);

    // S1-01 (round 2): Bugs HTTP-200 error JSON (no "lyrics" field) fails and never confirms definiteMiss.
    for (NSNumber *errorOnTimed in @[@NO, @YES]) {
        reply = ^NSData *(NSURLRequest *request) {
            replyStatus = 200;
            if ([request.URL.path hasSuffix:@"/getSearchList"]) {
                return json(@{@"list": @[@{@"track_id": @9003, @"track_title": @"Fixture", @"len": @"3:20", @"artists": @[@{@"artist_nm": @"Singer"}]}]});
            }
            BOOL isTimed = [request.URL.path containsString:@"/lyrics/T/"];
            if (isTimed == errorOnTimed.boolValue) return json(@{@"error": @"service unavailable", @"ret_code": @(-1)});
            return json(@{@"lyrics": @""});
        };
        SGLyricsRequestContext *bugsErrJson = [SGLyricsRequestContext new];
        CHECK(!probeAnswer(SGBugsAsk, bugsErrJson) && bugsErrJson.failed && !bugsErrJson.definiteMiss && !bugsErrJson.emptyNameSearch);
    }

    // S1-01 (round 2): LrcLib pinned lookup generic HTML 404 and HTTP-200 error JSON fail; TrackNotFound JSON 404 confirms definiteMiss.
    replyStatus = 404;
    reply = ^NSData *(NSURLRequest *request) { return [@"<html><body>404 Not Found</body></html>" dataUsingEncoding:NSUTF8StringEncoding]; };
    SGLyricsRequestContext *pinHtml404 = [SGLyricsRequestContext new];
    __block BOOL pinDone = NO;
    SGLrcLibGetIDIn(pinHtml404, @42, ^(SGLyricsResult *r) { CHECK(!r); pinDone = YES; });
    waitFor(&pinDone);
    CHECK(pinHtml404.failed && !pinHtml404.definiteMiss);

    replyStatus = 200;
    reply = ^NSData *(NSURLRequest *request) { return json(@{@"error": @"upstream error"}); };
    SGLyricsRequestContext *pinErr200 = [SGLyricsRequestContext new];
    pinDone = NO;
    SGLrcLibGetIDIn(pinErr200, @42, ^(SGLyricsResult *r) { CHECK(!r); pinDone = YES; });
    waitFor(&pinDone);
    CHECK(pinErr200.failed && !pinErr200.definiteMiss);

    replyStatus = 404;
    reply = ^NSData *(NSURLRequest *request) {
        return json(@{@"statusCode": @404, @"name": @"TrackNotFound", @"message": @"Failed to find specified track"});
    };
    SGLyricsRequestContext *pinNotFound = [SGLyricsRequestContext new];
    pinDone = NO;
    SGLrcLibGetIDIn(pinNotFound, @42, ^(SGLyricsResult *r) { CHECK(!r); pinDone = YES; });
    waitFor(&pinDone);
    CHECK(!pinNotFound.failed && pinNotFound.definiteMiss);

    // S1-01 (round 3): Matching-ID record with nonempty unparseable syncedLyrics and no plainLyrics stays retryable;
    // matching-ID record with explicitly empty lyric fields confirms definiteMiss.
    replyStatus = 200;
    reply = ^NSData *(NSURLRequest *request) {
        return json(@{@"id": @42, @"syncedLyrics": @"unparseable-without-stamps", @"plainLyrics": NSNull.null, @"instrumental": @NO});
    };
    SGLyricsRequestContext *pinUnparseable = [SGLyricsRequestContext new];
    pinDone = NO;
    SGLrcLibGetIDIn(pinUnparseable, @42, ^(SGLyricsResult *r) { CHECK(!r); pinDone = YES; });
    waitFor(&pinDone);
    CHECK(pinUnparseable.failed && !pinUnparseable.definiteMiss);

    reply = ^NSData *(NSURLRequest *request) {
        return json(@{@"id": @42, @"syncedLyrics": NSNull.null, @"plainLyrics": @"", @"instrumental": @NO});
    };
    SGLyricsRequestContext *pinEmptyFields = [SGLyricsRequestContext new];
    pinDone = NO;
    SGLrcLibGetIDIn(pinEmptyFields, @42, ^(SGLyricsResult *r) { CHECK(!r); pinDone = YES; });
    waitFor(&pinDone);
    CHECK(!pinEmptyFields.failed && pinEmptyFields.definiteMiss);

    // Round 2 regression: Musixmatch HTTP-200 with empty macro_calls (or matcher-only without lyrics subcalls)
    // is neither definiteMiss nor cached in sg_kept — the same track remains retryable.
    [probeDefaults setObject:@"fixture-token" forKey:@"spotifyglass.musixmatch.token"];
    for (NSNumber *emptyMacro in @[@YES, @NO]) {
        __block NSUInteger macroHits = 0;
        NSString *mxmTrack = [@"mxm-empty-" stringByAppendingString:NSUUID.UUID.UUIDString];
        replyStatus = 200;
        reply = ^NSData *(NSURLRequest *request) {
            macroHits++;
            if (macroHits == 1) {
                NSDictionary *calls = emptyMacro.boolValue ? @{} : @{
                    @"matcher.track.get": @{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"track": @{@"track_name": @"Fixture"}}}}
                };
                return json(@{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"macro_calls": calls}}});
            }
            return json(@{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"macro_calls": @{
                @"matcher.track.get": @{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"track": @{@"track_name": @"Fixture"}}}},
                @"track.lyrics.get": @{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"lyrics": @{@"lyrics_body": @"Retried line"}}}}
            }}}});
        };
        SGLyricsRequestContext *mxm1 = [SGLyricsRequestContext new];
        SGLyricsResult *r1 = probeAnswer(^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
            query.trackID = mxmTrack;
            SGMusixmatchAsk(query, done);
        }, mxm1);
        CHECK(!r1.karaokeLines.count && !mxm1.definiteMiss && macroHits == 1);
        if (emptyMacro.boolValue) CHECK(mxm1.failed);
        CHECK(!sg_kept[mxmTrack]);
        SGLyricsRequestContext *mxm2 = [SGLyricsRequestContext new];
        SGLyricsResult *r2 = probeAnswer(^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
            query.trackID = mxmTrack;
            SGMusixmatchAsk(query, done);
        }, mxm2);
        CHECK(macroHits == 2 && [SGKaraokeLineText(r2.karaokeLines.firstObject) isEqual:@"Retried line"]);
    }

    replyStatus = 200;
    puts("definitive miss classification: generic/HTML 404s and error pages fail; well-formed misses remain misses");
}

static void checkRound1TransportRegressions(void) {
    SGLyricsResetHostRateLimits();
    Method sharedApp = class_getClassMethod(UIApplication.class, @selector(sharedApplication));
    IMP originalSharedApp = method_setImplementation(sharedApp, (IMP)transportSharedApplication);
    transportApp = [TransportApp new];
    transportApp.applicationState = UIApplicationStateActive;
    transportApp.requireMainThread = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];

    // S1-02: Known-down path blocks foreground sends (shared transport, Musixmatch, NetEase, BiniLyrics ISRC)
    // and mid-chain LyricsPlus mirror failover after connectivity drops between mirrors.
    __block NSUInteger sends = 0;
    replyStatus = 200;
    reply = ^NSData *(NSURLRequest *request) { sends++; return nil; };
    fixturePathBlocked = YES;
    isrcLookups = 0;
    [probeDefaults setObject:@"fixture-token" forKey:@"spotifyglass.musixmatch.token"];
    SGLyricsRequestContext *uDown = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGUnisonAsk, uDown) && uDown.failed && !uDown.definiteMiss && sends == 0);
    SGLyricsRequestContext *mDown = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGMusixmatchAsk, mDown) && mDown.failed && !mDown.definiteMiss && sends == 0);
    SGLyricsRequestContext *nDown = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGNetEaseAsk, nDown) && nDown.failed && !nDown.definiteMiss && sends == 0);
    SGLyricsRequestContext *bDown = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
        query.trackID = @"1234567890123456789012";
        SGBiniLyricsAsk(query, done);
    }, bDown) && bDown.failed && !bDown.definiteMiss && sends == 0 && isrcLookups == 0);

    fixturePathBlocked = NO;
    __block NSUInteger m1Hits = 0, m2Hits = 0;
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqual:@"lyricsplus.binimum.org"]) {
            m1Hits++;
            replyStatus = 404;
            fixturePathBlocked = YES;
            return json(@{@"error": @{@"status": @404}, @"processingTime": @{@"sourcesStatus": @{@"qq": @{@"status": @"RTO"}}}});
        }
        m2Hits++;
        replyStatus = 200;
        return nil;
    };
    SGLyricsRequestContext *lpDrop = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGLyricsPlusAsk, lpDrop) && lpDrop.failed && m1Hits == 1 && m2Hits == 0);
    fixturePathBlocked = NO;

    // S1-06: Translation cancellation during matcher.track.get and page 1 suppresses follow-up requests and cache;
    // multi-subscriber detach preserves survivor; 429 records apic-appmobile.musixmatch.com in host cooldown.
    [probeDefaults setObject:@"fixture-token" forKey:@"spotifyglass.musixmatch.token"];
    heldTokenTasks = [NSMutableArray array];
    holdAllTasks = YES;
    NSString *trCancelMatcher = [@"trm-" stringByAppendingString:NSUUID.UUID.UUIDString];
    __block NSUInteger trDeliveries = 0;
    replyStatus = 200;
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.path hasSuffix:@"matcher.track.get"]) {
            return json(@{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"track": @{@"commontrack_id": @4441}}}});
        }
        return json(@{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"translations_list": @[
            @{@"translation": @{@"snippet": @"Hello", @"description": @"Hola"}}]}}});
    };
    SGLyricsRequestContext *tCtx1 = [SGLyricsRequestContext new];
    SGMusixmatchTranslationsIn(tCtx1, trCancelMatcher, @"es", ^(NSDictionary *byLine, NSDate *at) { trDeliveries++; });
    CHECK(heldTokenTasks.count == 1 && [((TransportTask *)heldTokenTasks.firstObject).originalRequest.URL.path hasSuffix:@"matcher.track.get"]);
    TransportTask *matcherTask = heldTokenTasks.firstObject;
    [tCtx1 cancelRequests];
    CHECK(matcherTask.cancelled);
    completeHeldTaskAndDrain(matcherTask);
    CHECK(heldTokenTasks.count == 1 && trDeliveries == 0);
    // Cache was not populated by cancelled matcher: a fresh request still starts matcher.track.get.
    [heldTokenTasks removeAllObjects];
    SGLyricsRequestContext *tCtx2 = [SGLyricsRequestContext new];
    SGMusixmatchTranslationsIn(tCtx2, trCancelMatcher, @"es", ^(NSDictionary *byLine, NSDate *at) { trDeliveries++; });
    CHECK(heldTokenTasks.count == 1);
    [tCtx2 cancelRequests];
    completeHeldTaskAndDrain(heldTokenTasks.firstObject);
    [heldTokenTasks removeAllObjects];

    // Cancel during page 1 (>=20 lines would trigger page 2): page 2 never starts and cache stays empty.
    NSString *trCancelPage = [@"trp-" stringByAppendingString:NSUUID.UUID.UUIDString];
    sg_commontracks[trCancelPage] = @"5551";
    NSMutableArray *twenty = [NSMutableArray array];
    for (NSUInteger i = 0; i < 20; i++) {
        [twenty addObject:@{@"translation": @{@"snippet": [NSString stringWithFormat:@"Line %lu", (unsigned long)i],
                                              @"description": [NSString stringWithFormat:@"Linea %lu", (unsigned long)i]}}];
    }
    reply = ^NSData *(NSURLRequest *request) {
        return json(@{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"translations_list": twenty}}});
    };
    SGLyricsRequestContext *pCtx = [SGLyricsRequestContext new];
    SGMusixmatchTranslationsIn(pCtx, trCancelPage, @"es", ^(NSDictionary *byLine, NSDate *at) { trDeliveries++; });
    CHECK(heldTokenTasks.count == 1 && [((TransportTask *)heldTokenTasks.firstObject).originalRequest.URL.path hasSuffix:@"crowd.track.translations.get"]);
    TransportTask *page1Task = heldTokenTasks.firstObject;
    [pCtx cancelRequests];
    CHECK(page1Task.cancelled);
    completeHeldTaskAndDrain(page1Task);
    CHECK(heldTokenTasks.count == 1 && trDeliveries == 0 && !sg_translations[[trCancelPage stringByAppendingString:@"|es"]]);
    [heldTokenTasks removeAllObjects];

    // Multi-subscriber detach keeps survivor alive until completion.
    NSString *trShared = [@"trs-" stringByAppendingString:NSUUID.UUID.UUIDString];
    sg_commontracks[trShared] = @"5552";
    reply = ^NSData *(NSURLRequest *request) {
        return json(@{@"message": @{@"header": @{@"status_code": @200}, @"body": @{@"translations_list": @[
            @{@"translation": @{@"snippet": @"Hello", @"description": @"Hola"}}]}}});
    };
    __block NSDictionary *survivorReply = nil;
    SGLyricsRequestContext *subDrop = [SGLyricsRequestContext new], *subKeep = [SGLyricsRequestContext new];
    SGMusixmatchTranslationsIn(subDrop, trShared, @"es", ^(NSDictionary *byLine, NSDate *at) { CHECK(NO); });
    SGMusixmatchTranslationsIn(subKeep, trShared, @"es", ^(NSDictionary *byLine, NSDate *at) { survivorReply = byLine; });
    CHECK(heldTokenTasks.count == 1);
    TransportTask *sharedTask = heldTokenTasks.firstObject;
    [subDrop cancelRequests];
    CHECK(!sharedTask.cancelled);
    completeHeldTaskAndDrain(sharedTask);
    CHECK([survivorReply[@"hello"] isEqual:@"Hola"]);
    SGMusixmatchForget(trShared);
    survivorReply = nil;
    NSDate *originalTranslation = storedTranslationDate = [NSDate dateWithTimeIntervalSinceNow:-3600];
    SGMusixmatchTranslationsIn(nil, trShared, @"es", ^(NSDictionary *found, NSDate *at) {
        CHECK([at isEqual:originalTranslation]);
        survivorReply = found;
    });
    CHECK([survivorReply[@"hello"] isEqual:@"Hola"] && heldTokenTasks.count == 1);
    storedTranslationDate = nil;
    __block NSDate *memoDate;
    SGMusixmatchTranslationsIn(nil, trShared, @"es", ^(NSDictionary *found, NSDate *at) { memoDate = at; });
    CHECK([memoDate isEqual:originalTranslation]);
    holdAllTasks = NO;
    heldTokenTasks = nil;

    // HTTP 429 on translation page records apic-appmobile.musixmatch.com cooldown and skips cache.
    SGLyricsResetHostRateLimits();
    NSString *tr429 = [@"tr429-" stringByAppendingString:NSUUID.UUID.UUIDString];
    sg_commontracks[tr429] = @"5553";
    replyStatus = 429;
    reply = ^NSData *(NSURLRequest *request) { return nil; };
    __block BOOL tr429Done = NO;
    SGLyricsRequestContext *c429 = [SGLyricsRequestContext new];
    SGMusixmatchTranslationsIn(c429, tr429, @"es", ^(NSDictionary *byLine, NSDate *at) { CHECK(!byLine); tr429Done = YES; });
    waitFor(&tr429Done);
    CHECK(SGLyricsHostRateLimitUntil(@"apic-appmobile.musixmatch.com") > 0 && c429.rateLimitUntil > 0);
    CHECK(!sg_translations[[tr429 stringByAppendingString:@"|es"]]);
    SGLyricsResetHostRateLimits();
    translationsExpired = YES;
    NSDate *oldTranslation = storedTranslationDate = [NSDate dateWithTimeIntervalSinceNow:-31 * 86400];
    SGMusixmatchForget(trShared);
    __block BOOL staleDone = NO;
    SGMusixmatchTranslationsIn(nil, trShared, @"es", ^(NSDictionary *found, NSDate *at) {
        CHECK([found[@"hello"] isEqual:@"Hola"] && [at isEqual:oldTranslation]);
        staleDone = YES;
    });
    waitFor(&staleDone);
    translationsExpired = NO;
    storedTranslations = nil;

    // An HTTP cooldown is not a credential refusal.
    SGLyricsResetHostRateLimits();
    sg_quietUntil = nil; sg_quiets = 0;
    [probeDefaults removeObjectForKey:@"spotifyglass.musixmatch.token"];
    transportApp.applicationState = UIApplicationStateActive;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    __block NSUInteger tokenHits = 0;
    replyStatus = 429;
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.path hasSuffix:@"token.get"]) tokenHits++;
        return nil;
    };
    SGLyricsRequestContext *fgTok1 = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGMusixmatchAsk, fgTok1) && fgTok1.failed && tokenHits == 1 && sg_quietUntil == nil);
    SGLyricsRequestContext *fgTok2 = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGMusixmatchAsk, fgTok2) && fgTok2.failed && tokenHits == 1);

    // Background token.get 429 relies on host cooldown without poisoning foreground token-refusal backoff.
    SGLyricsResetHostRateLimits();
    sg_quietUntil = nil; sg_quiets = 0;
    transportApp.applicationState = UIApplicationStateBackground;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    SGLyricsRequestContext *bgTok1 = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGMusixmatchAsk, bgTok1) && bgTok1.failed && tokenHits == 2 && sg_quietUntil == nil);
    SGLyricsRequestContext *bgTok2 = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGMusixmatchAsk, bgTok2) && bgTok2.failed && bgTok2.rateLimitUntil > 0 && tokenHits == 2);
    transportApp.applicationState = UIApplicationStateActive;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    SGLyricsRequestContext *fgRetry = [SGLyricsRequestContext new];
    fgRetry.userInitiated = YES;
    CHECK(!probeAnswer(SGMusixmatchAsk, fgRetry) && tokenHits == 3);
    SGLyricsResetHostRateLimits();
    replyStatus = 503;
    CHECK(!probeAnswer(SGMusixmatchAsk, [SGLyricsRequestContext new]) && tokenHits == 4);
    SGLyricsRequestContext *retry503 = [SGLyricsRequestContext new];
    retry503.userInitiated = YES;
    CHECK(!probeAnswer(SGMusixmatchAsk, retry503) && tokenHits == 5);
    sg_quietUntil = nil; sg_quiets = 0;

    // Cross N4: Off-main calls to host cooldown and path gate never touch UIApplication.applicationState.
    SGLyricsResetHostRateLimits();
    NSURL *offMainURL = [NSURL URLWithString:@"https://offmain.example/lyrics"];
    NSHTTPURLResponse *offMain429 = [[NSHTTPURLResponse alloc] initWithURL:offMainURL statusCode:429 HTTPVersion:@"HTTP/2" headerFields:@{@"Retry-After": @"30"}];
    [[SGLyricsRequestContext new] noteResponse:offMain429 error:nil];
    transportApp.applicationState = UIApplicationStateBackground;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    fixturePathBlocked = YES;
    dispatch_semaphore_t offDone = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CHECK(!NSThread.isMainThread);
        CHECK(SGLyricsHostCooldownActive(@"offmain.example", NO));
        CHECK(!SGLyricsHostCooldownActive(@"offmain.example", YES));
        SGLyricsRequestContext *offCtx = [SGLyricsRequestContext new];
        CHECK(SGLyricsSkipRateLimitedHost(offCtx, offMainURL) && offCtx.failed && offCtx.rateLimitUntil > 0);
        CHECK(SGLyricsRemotePathBlocked());
        dispatch_semaphore_signal(offDone);
    });
    CHECK(dispatch_semaphore_wait(offDone, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0);
    transportApp.applicationState = UIApplicationStateActive;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    fixturePathBlocked = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CHECK(!NSThread.isMainThread);
        CHECK(SGLyricsHostCooldownActive(@"offmain.example", NO));
        SGLyricsRequestContext *offCtx2 = [SGLyricsRequestContext new];
        CHECK(SGLyricsSkipRateLimitedHost(offCtx2, offMainURL) && offCtx2.failed);
        CHECK(!SGLyricsRemotePathBlocked());
        dispatch_semaphore_signal(offDone);
    });
    CHECK(dispatch_semaphore_wait(offDone, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0);

    replyStatus = 200;
    SGLyricsResetHostRateLimits();
    transportApp = nil;
    method_setImplementation(sharedApp, originalSharedApp);
    puts("round 1 transport regressions: Bugs 404, send-time path gate, translation cancel/429, fg token backoff and off-main safety passed");
}

static NSData *alsongSearchXML(NSArray<NSDictionary *> *items) {
    if (!items.count) {
        return [@"<?xml version=\"1.0\" encoding=\"utf-8\"?>"
                @"<soap:Envelope xmlns:soap=\"http://schemas.xmlsoap.org/soap/envelope/\">"
                @"<soap:Body><GetResembleLyricList2Response xmlns=\"ALSongWebServer\" /></soap:Body></soap:Envelope>"
                dataUsingEncoding:NSUTF8StringEncoding];
    }
    NSMutableString *xml = [NSMutableString stringWithString:
        @"<?xml version=\"1.0\" encoding=\"utf-8\"?>"
        @"<soap:Envelope xmlns:soap=\"http://schemas.xmlsoap.org/soap/envelope/\">"
        @"<soap:Body><GetResembleLyricList2Response xmlns=\"ALSongWebServer\"><GetResembleLyricList2Result>"];
    for (NSDictionary *item in items) {
        [xml appendFormat:@"<ST_SEARCHLYRIC_LIST><lyricID>%@</lyricID><title>%@</title><artist>%@</artist><album>%@</album></ST_SEARCHLYRIC_LIST>",
            item[@"id"], item[@"title"] ?: @"", item[@"artist"] ?: @"", item[@"album"] ?: @""];
    }
    [xml appendString:@"</GetResembleLyricList2Result></GetResembleLyricList2Response></soap:Body></soap:Envelope>"];
    return [xml dataUsingEncoding:NSUTF8StringEncoding];
}

static NSData *alsongLyricXML(NSString *lyric) {
    if (!lyric) {
        return [@"<?xml version=\"1.0\" encoding=\"utf-8\"?>"
                @"<soap:Envelope xmlns:soap=\"http://schemas.xmlsoap.org/soap/envelope/\">"
                @"<soap:Body><GetLyricByID2Response xmlns=\"ALSongWebServer\">"
                @"<GetLyricByID2Result>true</GetLyricByID2Result>"
                @"<output><lyricID>0</lyricID><title /></output>"
                @"</GetLyricByID2Response></soap:Body></soap:Envelope>"
                dataUsingEncoding:NSUTF8StringEncoding];
    }
    BOOL empty = !lyric.length;
    NSString *lyricTag = empty ? @"<lyric />" : [NSString stringWithFormat:@"<lyric><![CDATA[%@]]></lyric>", lyric];
    return [[NSString stringWithFormat:
        @"<?xml version=\"1.0\" encoding=\"utf-8\"?>"
        @"<soap:Envelope xmlns:soap=\"http://schemas.xmlsoap.org/soap/envelope/\">"
        @"<soap:Body><GetLyricByID2Response xmlns=\"ALSongWebServer\">"
        @"<GetLyricByID2Result>%@</GetLyricByID2Result>"
        @"<output><lyricID>%@</lyricID><title>%@</title>%@<artist /><album /></output>"
        @"</GetLyricByID2Response></soap:Body></soap:Envelope>",
        empty ? @"false" : @"true", empty ? @"" : @"1", empty ? @"" : @"Fixture", lyricTag]
        dataUsingEncoding:NSUTF8StringEncoding];
}

static void checkAlsongTransport(void) {
    SGLyricsResetHostRateLimits();
    Method sharedApp = class_getClassMethod(UIApplication.class, @selector(sharedApplication));
    IMP originalSharedApp = method_setImplementation(sharedApp, (IMP)transportSharedApplication);
    transportApp = [TransportApp new];
    transportApp.applicationState = UIApplicationStateActive;

    // 1. SGLyricsProviderURLAllowed strict HTTP scoping: only lyrics.alsong.co.kr on port 80.
    CHECK(SGLyricsProviderURLAllowed([NSURL URLWithString:@"http://lyrics.alsong.co.kr/alsongwebservice/service1.asmx"]));
    CHECK(SGLyricsProviderURLAllowed([NSURL URLWithString:@"http://lyrics.alsong.co.kr:80/alsongwebservice/service1.asmx"]));
    CHECK(!SGLyricsProviderURLAllowed([NSURL URLWithString:@"http://lyrics.alsong.co.kr:8080/alsongwebservice/service1.asmx"]));
    CHECK(!SGLyricsProviderURLAllowed([NSURL URLWithString:@"http://user@lyrics.alsong.co.kr/alsongwebservice/service1.asmx"]));
    CHECK(!SGLyricsProviderURLAllowed([NSURL URLWithString:@"http://lrclib.net/api/get/1"]));
    CHECK(!SGLyricsProviderURLAllowed([NSURL URLWithString:@"http://itunes.apple.com/search?term=a"]));
    CHECK(SGLyricsProviderURLAllowed([NSURL URLWithString:@"https://itunes.apple.com/search?term=a"]));

    // 2. HTTP 200 with nil data never crashes (ALSong XML & iTunes JSON) and fails ALSong cleanly.
    replyStatus = 200;
    replyError = nil;
    reply = ^NSData *(NSURLRequest *request) { return nil; };
    SGLyricsRequestContext *nilCtx = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGAlsongAsk, nilCtx) && nilCtx.failed && !nilCtx.emptyNameSearch && !nilCtx.definiteMiss);
    // Also exercise HTTP 200 nil data specifically on iTunes lookup after valid empty ALSong search.
    __block NSUInteger itunesHits = 0;
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqualToString:@"itunes.apple.com"]) { itunesHits++; replyStatus = 200; return nil; }
        replyStatus = 200;
        return alsongSearchXML(@[]);
    };
    SGLyricsRequestContext *itunesNilCtx = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGAlsongAsk, itunesNilCtx) && itunesHits > 0 && !itunesNilCtx.failed && itunesNilCtx.emptyNameSearch != nil);

    // 3. Both namespaces failing (404 / malformed XML) sets failed without emptyNameSearch.
    for (NSNumber *mode in @[@0, @1]) {
        __block NSUInteger attempts = 0;
        reply = ^NSData *(NSURLRequest *request) {
            attempts++;
            if (mode.integerValue == 0) { replyStatus = 404; return [@"<html>404</html>" dataUsingEncoding:NSUTF8StringEncoding]; }
            replyStatus = 200; return [@"<not-soap/>" dataUsingEncoding:NSUTF8StringEncoding];
        };
        SGLyricsRequestContext *ctx = [SGLyricsRequestContext new];
        SGLyricsQuery *q = [SGLyricsQuery new];
        q.title = @"Fixture"; q.artist = @""; q.seconds = 180; q.requestContext = ctx;
        __block BOOL done = NO;
        __block SGLyricsResult *got = nil;
        SGAlsongAsk(q, ^(SGLyricsResult *r) { got = r; done = YES; });
        waitFor(&done);
        CHECK(!got && attempts == 2 && ctx.failed && !ctx.emptyNameSearch && !ctx.definiteMiss);
    }

    // A manual pick may try the other namespace on the same host.
    reply = ^NSData *(NSURLRequest *request) {
        NSString *soapAction = [request valueForHTTPHeaderField:@"SOAPAction"];
        if ([soapAction hasPrefix:@"ALSongWebServer/"]) { replyStatus = 429; return [@"slow down" dataUsingEncoding:NSUTF8StringEncoding]; }
        replyStatus = 200;
        if ([soapAction hasSuffix:@"/GetResembleLyricList2"]) return alsongSearchXML(@[@{@"id": @"1", @"title": @"Fixture", @"artist": @"Singer"}]);
        return alsongLyricXML(@"[00:01.00]NS1 wins");
    };
    SGLyricsRequestContext *ns1Ctx = [SGLyricsRequestContext new];
    ns1Ctx.userInitiated = YES;
    SGLyricsResult *ns1Res = probeAnswer(SGAlsongAsk, ns1Ctx);
    CHECK(ns1Res && !ns1Ctx.failed && ns1Ctx.rateLimitUntil == 0 && [SGKaraokeLineText(ns1Res.karaokeLines.firstObject) isEqualToString:@"NS1 wins"]);

    SGLyricsResetHostRateLimits();
    reply = ^NSData *(NSURLRequest *request) { replyStatus = 429; return [@"slow down" dataUsingEncoding:NSUTF8StringEncoding]; };
    SGLyricsRequestContext *both429 = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGAlsongAsk, both429) && both429.failed && both429.rateLimitUntil > 0 && !both429.emptyNameSearch);
    SGLyricsResetHostRateLimits();

    // 5. iTunes 429/500 never taints parent failed or rateLimitUntil.
    itunesHits = 0;
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqualToString:@"itunes.apple.com"]) { itunesHits++; replyStatus = 429; return [@"rate limited" dataUsingEncoding:NSUTF8StringEncoding]; }
        replyStatus = 200;
        return alsongSearchXML(@[]);
    };
    SGLyricsRequestContext *itunes429Ctx = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGAlsongAsk, itunes429Ctx) && itunesHits > 0 && !itunes429Ctx.failed && itunes429Ctx.rateLimitUntil == 0 && itunes429Ctx.emptyNameSearch != nil);
    SGLyricsResetHostRateLimits();

    // 6. Mixed error + valid empty in both orders is temporary; usable sheet after search error wins untainted.
    // Order A: (title, artist) fails -> (title, @"") valid empty => failed && !emptyNameSearch.
    reply = ^NSData *(NSURLRequest *request) {
        NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
        if ([body containsString:@"<artist><![CDATA[Singer]]></artist>"]) { replyStatus = 500; return [@"err" dataUsingEncoding:NSUTF8StringEncoding]; }
        replyStatus = 200;
        return alsongSearchXML(@[]);
    };
    SGLyricsRequestContext *mixA = [SGLyricsRequestContext new];
    mixA.userInitiated = YES;
    CHECK(!probeAnswer(SGAlsongAsk, mixA) && mixA.failed && !mixA.emptyNameSearch);

    // Order B: (title, artist) valid empty -> (title, @"") fails => failed && !emptyNameSearch.
    reply = ^NSData *(NSURLRequest *request) {
        NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
        if ([body containsString:@"<artist><![CDATA[Singer]]></artist>"]) { replyStatus = 200; return alsongSearchXML(@[]); }
        replyStatus = 500;
        return [@"err" dataUsingEncoding:NSUTF8StringEncoding];
    };
    SGLyricsRequestContext *mixB = [SGLyricsRequestContext new];
    mixB.userInitiated = YES;
    CHECK(!probeAnswer(SGAlsongAsk, mixB) && mixB.failed && !mixB.emptyNameSearch);

    // Order C: (title, artist) fails -> (title, @"") returns usable sheet => sheet wins with !failed.
    reply = ^NSData *(NSURLRequest *request) {
        NSString *soapAction = [request valueForHTTPHeaderField:@"SOAPAction"];
        NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
        if ([soapAction hasSuffix:@"/GetResembleLyricList2"] && [body containsString:@"<artist><![CDATA[Singer]]></artist>"]) {
            replyStatus = 500; return [@"err" dataUsingEncoding:NSUTF8StringEncoding];
        }
        replyStatus = 200;
        if ([soapAction hasSuffix:@"/GetResembleLyricList2"]) return alsongSearchXML(@[@{@"id": @"7", @"title": @"Fixture", @"artist": @"Other"}]);
        return alsongLyricXML(@"[00:01.00]Title only wins");
    };
    SGLyricsRequestContext *mixC = [SGLyricsRequestContext new];
    mixC.userInitiated = YES;
    SGLyricsResult *mixCRes = probeAnswer(SGAlsongAsk, mixC);
    CHECK(mixCRes && !mixC.failed && [SGKaraokeLineText(mixCRes.karaokeLines.firstObject) isEqualToString:@"Title only wins"]);

    // 7. Non-empty search with empty candidates sets definiteMiss (not emptyNameSearch); empty candidate cannot mask transport failure.
    SGLyricsResetHostRateLimits();
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        NSString *soapAction = [request valueForHTTPHeaderField:@"SOAPAction"];
        if ([soapAction hasSuffix:@"/GetResembleLyricList2"])
            return alsongSearchXML(@[@{@"id": @"1", @"title": @"Fixture", @"artist": @"Singer"}, @{@"id": @"2", @"title": @"Fixture", @"artist": @"Singer"}]);
        return alsongLyricXML(@"");
    };
    SGLyricsRequestContext *defMiss = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGAlsongAsk, defMiss) && !defMiss.failed && defMiss.definiteMiss && !defMiss.emptyNameSearch);

    reply = ^NSData *(NSURLRequest *request) {
        NSString *soapAction = [request valueForHTTPHeaderField:@"SOAPAction"];
        NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
        if ([soapAction hasSuffix:@"/GetResembleLyricList2"]) {
            replyStatus = 200;
            return alsongSearchXML(@[@{@"id": @"1", @"title": @"Fixture", @"artist": @"Singer"}, @{@"id": @"2", @"title": @"Fixture", @"artist": @"Singer"}]);
        }
        if ([body containsString:@"<![CDATA[1]]>"]) { replyStatus = 200; return alsongLyricXML(@""); }
        replyStatus = 500; return [@"err" dataUsingEncoding:NSUTF8StringEncoding];
    };
    SGLyricsRequestContext *maskedFail = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGAlsongAsk, maskedFail) && maskedFail.failed && !maskedFail.definiteMiss && !maskedFail.emptyNameSearch);
    SGLyricsResetHostRateLimits();

    // R2: Malformed search payload inside GetResembleLyricList2Result fails over to ns-1 instead of empty.
    __block NSUInteger nsAttempts = 0;
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        NSString *soapAction = [request valueForHTTPHeaderField:@"SOAPAction"];
        if ([soapAction hasSuffix:@"/GetResembleLyricList2"]) {
            nsAttempts++;
            if ([soapAction hasPrefix:@"ALSongWebServer/"]) {
                return [@"<?xml version=\"1.0\" encoding=\"utf-8\"?><soap:Envelope xmlns:soap=\"http://schemas.xmlsoap.org/soap/envelope/\"><soap:Body><GetResembleLyricList2Response xmlns=\"ALSongWebServer\"><GetResembleLyricList2Result><error>bad</error></GetResembleLyricList2Result></GetResembleLyricList2Response></soap:Body></soap:Envelope>" dataUsingEncoding:NSUTF8StringEncoding];
            }
            return alsongSearchXML(@[@{@"id": @"1", @"title": @"Fixture", @"artist": @"Singer"}]);
        }
        return alsongLyricXML(@"[00:01.00]NS1 recovered");
    };
    SGLyricsRequestContext *r2Failover = [SGLyricsRequestContext new];
    SGLyricsResult *r2Res = probeAnswer(SGAlsongAsk, r2Failover);
    CHECK(r2Res && nsAttempts == 2 && !r2Failover.failed && [SGKaraokeLineText(r2Res.karaokeLines.firstObject) isEqualToString:@"NS1 recovered"]);

    // R3: Nonempty undecodable candidate or >3 candidates (unexamined remain) must NOT confirm definiteMiss.
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        NSString *soapAction = [request valueForHTTPHeaderField:@"SOAPAction"];
        NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
        if ([soapAction hasSuffix:@"/GetResembleLyricList2"])
            return alsongSearchXML(@[@{@"id": @"1", @"title": @"Fixture", @"artist": @"Singer"}, @{@"id": @"2", @"title": @"Fixture", @"artist": @"Singer"}]);
        return [body containsString:@"<![CDATA[1]]>"] ? alsongLyricXML(@"") : alsongLyricXML(@"plain untimed text");
    };
    SGLyricsRequestContext *undecMiss = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGAlsongAsk, undecMiss) && !undecMiss.failed && !undecMiss.definiteMiss && !undecMiss.emptyNameSearch);

    __block NSUInteger fourFetchCount = 0;
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        if ([request.URL.host isEqualToString:@"itunes.apple.com"]) return json(@{@"results": @[]});
        NSString *soapAction = [request valueForHTTPHeaderField:@"SOAPAction"];
        if ([soapAction hasSuffix:@"/GetResembleLyricList2"]) {
            return alsongSearchXML(@[
                @{@"id": @"1", @"title": @"Fixture", @"artist": @"Singer"},
                @{@"id": @"2", @"title": @"Fixture", @"artist": @"Singer"},
                @{@"id": @"3", @"title": @"Fixture", @"artist": @"Singer"},
                @{@"id": @"4", @"title": @"Fixture", @"artist": @"Singer"},
            ]);
        }
        fourFetchCount++;
        return alsongLyricXML(@"");
    };
    SGLyricsRequestContext *unexaminedMiss = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGAlsongAsk, unexaminedMiss) && fourFetchCount == 3 && !unexaminedMiss.failed && !unexaminedMiss.definiteMiss && !unexaminedMiss.emptyNameSearch);

    // R4: Title-only returning rows all rejected by matching asks only for the original name, with no emptyNameSearch.
    itunesHits = 0;
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        if ([request.URL.host isEqualToString:@"itunes.apple.com"]) { itunesHits++; return json(@{@"results": @[]}); }
        NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
        if ([body containsString:@"<artist><![CDATA[Singer]]></artist>"]) return alsongSearchXML(@[]);
        return alsongSearchXML(@[@{@"id": @"91", @"title": @"Completely Unrelated", @"artist": @"Other"}]);
    };
    SGLyricsRequestContext *rejectedRows = [SGLyricsRequestContext new];
    CHECK(!probeAnswer(SGAlsongAsk, rejectedRows) && itunesHits == 1 && !rejectedRows.failed && !rejectedRows.emptyNameSearch && rejectedRows.definiteMiss);

    // 8. Bare-title continuation searches by name without repeating iTunes.
    itunesHits = 0;
    NSMutableSet<NSData *> *payloads = [NSMutableSet set];
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        if ([request.URL.host isEqualToString:@"itunes.apple.com"]) { itunesHits++; return json(@{@"results": @[]}); }
        NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
        CHECK([body containsString:@"<title><![CDATA[Song]]></title>"]);
        CHECK(![payloads containsObject:request.HTTPBody]);
        [payloads addObject:request.HTTPBody];
        return alsongSearchXML(@[]);
    };
    SGLyricsRequestContext *bareCtx = [SGLyricsRequestContext new];
    SGLyricsQuery *strict = SGLyricsQuery.new;
    strict.title = @"Song (feat. Guest)"; strict.artist = @"Singer"; strict.seconds = 200; strict.requestContext = bareCtx;
    __block BOOL strictDone = NO;
    SGAlsongAsk(strict, ^(SGLyricsResult *r) { CHECK(!r); strictDone = YES; });
    waitFor(&strictDone);
    CHECK(itunesHits > 0 && bareCtx.emptyNameSearch != nil && payloads.count == 2);
    NSUInteger itunesBeforeBare = itunesHits;
    SGLyricsAsk continuation = bareCtx.emptyNameSearch;
    bareCtx.emptyNameSearch = nil;
    SGLyricsQuery *bareQ = [SGLyricsQuery new];
    bareQ.title = @"Song"; bareQ.artist = @"Singer"; bareQ.seconds = 200; bareQ.requestContext = bareCtx;
    __block BOOL bareDone = NO;
    continuation(bareQ, ^(SGLyricsResult *r) { CHECK(!r); bareDone = YES; });
    waitFor(&bareDone);
    CHECK(itunesHits == itunesBeforeBare && !bareCtx.failed && bareCtx.emptyNameSearch != nil);
    CHECK(payloads.count == 2);
    puts("ALSong: guest-stripped retry emitted no duplicate SOAP payloads");

    // 9. Manual SGAlsongSearch: displayed (title, artist) first (keeps "(feat. X)"), then the original name, no iTunes on error, cancellable.
    __block NSMutableArray<NSString *> *manualOrder = [NSMutableArray array];
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        if ([request.URL.host isEqualToString:@"itunes.apple.com"]) {
            [manualOrder addObject:@"itunes"];
            return json(@{@"results": @[@{@"trackName": @"CatalogTitle", @"artistName": @"CatalogArtist", @"trackTimeMillis": @200000}]});
        }
        NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
        [manualOrder addObject:body];
        if ([body containsString:@"<![CDATA[Song (feat. X)]]>"])
            return alsongSearchXML(@[@{@"id": @"55", @"title": @"Song (feat. X)", @"artist": @"Singer"}]);
        return alsongSearchXML(@[]);
    };
    __block BOOL manualDone = NO;
    __block NSArray<NSDictionary *> *manualHits = nil;
    SGAlsongSearch(@"  Song (feat. X)  ", @"  Singer  ", 200, ^(NSArray<NSDictionary *> *records) { manualHits = records; manualDone = YES; });
    waitFor(&manualDone);
    CHECK(manualHits.count == 1 && [manualHits[0][@"id"] isEqualToString:@"55"] && !manualHits[0][@"score"]);
    CHECK(manualOrder.count == 2 && [manualOrder.lastObject isEqualToString:@"itunes"]);

    // Manual transport failure: returns @[] without calling iTunes.
    [manualOrder removeAllObjects];
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqualToString:@"itunes.apple.com"]) { [manualOrder addObject:@"itunes"]; replyStatus = 200; return json(@{@"results": @[]}); }
        [manualOrder addObject:@"alsong"];
        replyStatus = 500;
        return [@"err" dataUsingEncoding:NSUTF8StringEncoding];
    };
    manualDone = NO;
    SGAlsongSearch(@"FailSong", @"Singer", 200, ^(NSArray<NSDictionary *> *records) { manualHits = records; manualDone = YES; });
    waitFor(&manualDone);
    CHECK(manualHits && manualHits.count == 0 && ![manualOrder containsObject:@"itunes"]);

    // Manual valid zero: tries iTunes after ALSong zero, then queries ALSong with catalog spelling.
    [manualOrder removeAllObjects];
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        if ([request.URL.host isEqualToString:@"itunes.apple.com"]) {
            [manualOrder addObject:@"itunes"];
            return json(@{@"results": @[@{@"trackName": @"ナナヲアカリ曲", @"artistName": @"ナナヲアカリ", @"trackTimeMillis": @200000}]});
        }
        NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
        [manualOrder addObject:@"alsong"];
        if ([body containsString:@"<![CDATA[ナナヲアカリ曲]]>"])
            return alsongSearchXML(@[@{@"id": @"88", @"title": @"ナナヲアカリ曲", @"artist": @"ナナヲアカリ"}]);
        return alsongSearchXML(@[]);
    };
    manualDone = NO;
    SGAlsongSearch(@"나나오 노래", @"나나오", 200, ^(NSArray<NSDictionary *> *records) { manualHits = records; manualDone = YES; });
    waitFor(&manualDone);
    CHECK(manualHits.count == 1 && [manualHits[0][@"id"] isEqualToString:@"88"]);
    CHECK([manualOrder.firstObject isEqualToString:@"alsong"] && [manualOrder containsObject:@"itunes"]);

    // A romanized track is searched by its Japanese names.
    SGLyricsResetHostRateLimits();
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        if ([request.URL.host isEqualToString:@"itunes.apple.com"])
            return json(@{@"results": @[
                @{@"trackName": @"歌ってみた", @"artistName": @"別人", @"trackTimeMillis": @90000},
                @{@"trackName": @"Blue Bird", @"artistName": @"いきものがかり", @"trackTimeMillis": @200000},
                @{@"trackName": @"ブルーバード", @"artistName": @"いきものがかり", @"trackTimeMillis": @201000}]});
        NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
        if ([[request valueForHTTPHeaderField:@"SOAPAction"] hasSuffix:@"/GetLyricByID2"])
            return alsongLyricXML([body containsString:@"<![CDATA[71]]>"] ? @"[00:01.00]Japanese wins" : @"[00:01.00]Wrong song");
        if ([body containsString:@"<![CDATA[ブルーバード]]>"] && [body containsString:@"<![CDATA[いきものがかり]]>"])
            return alsongSearchXML(@[@{@"id": @"71", @"title": @"ブルーバード", @"artist": @"いきものがかり"}]);
        // A sheet under the given names too: the Japanese one still goes first.
        return alsongSearchXML(@[@{@"id": @"70", @"title": @"Blue Bird", @"artist": @"Ikimonogakari"}]);
    };
    SGLyricsResult *(^asked)(NSString *, NSString *) = ^SGLyricsResult *(NSString *title, NSString *artist) {
        SGLyricsQuery *query = [SGLyricsQuery new];
        query.title = title; query.artist = artist; query.seconds = 200; query.requestContext = [SGLyricsRequestContext new];
        __block BOOL answered = NO;
        __block SGLyricsResult *got = nil;
        SGAlsongAsk(query, ^(SGLyricsResult *r) { got = r; answered = YES; });
        waitFor(&answered);
        return got;
    };
    SGLyricsResult *original = asked(@"Blue Bird", @"Ikimonogakari");
    CHECK(original && !original.doubtful && [SGKaraokeLineText(original.karaokeLines.firstObject) isEqualToString:@"Japanese wins"]);
    // Neither a stalled nor a refused optional search can cost the first sheet. An empty
    // first sheet must still be a confirmed miss, not the optional search's 429.
    for (NSNumber *scenario in @[@0, @1, @2]) {
        heldTokenTasks = [NSMutableArray array];
        holdSearchTitle = scenario.integerValue == 0 ? @"ブルーバード" : nil;
        __block BOOL refused = NO;
        reply = ^NSData *(NSURLRequest *request) {
            replyStatus = 200;
            if ([request.URL.host isEqual:@"itunes.apple.com"])
                return json(@{@"results": @[@{@"trackName": @"ブルーバード", @"artistName": @"Singer", @"trackTimeMillis": @200000}]});
            if ([[request valueForHTTPHeaderField:@"SOAPAction"] hasSuffix:@"/GetLyricByID2"])
                return alsongLyricXML(scenario.integerValue == 2 ? @"" : @"[00:01.00]First sheet");
            NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
            if ([body containsString:@"ブルーバード"]) { refused = YES; replyStatus = 429; return nil; }
            return alsongSearchXML(@[@{@"id": @"70", @"title": @"Fixture", @"artist": @"Singer"}]);
        };
        SGLyricsRequestContext *context = SGLyricsRequestContext.new;
        context.userInitiated = YES;
        SGLyricsResult *first = probeAnswer(SGAlsongAsk, context);
        if (holdSearchTitle) CHECK(heldTokenTasks.count == 1 && [(TransportTask *)heldTokenTasks.firstObject cancelled]);
        else CHECK(refused);
        CHECK(!context.failed && !context.rateLimitUntil);
        if (scenario.integerValue == 2) CHECK(!first && context.definiteMiss);
        else CHECK([SGKaraokeLineText(first.karaokeLines.firstObject) isEqual:@"First sheet"]);
        heldTokenTasks = nil;
        holdSearchTitle = nil;
        SGLyricsResetHostRateLimits();
    }
    // A long title alone is reliable only when the sheet runs through most of the song.
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        if ([request.URL.host isEqual:@"itunes.apple.com"]) return json(@{@"results": @[]});
        if ([[request valueForHTTPHeaderField:@"SOAPAction"] hasSuffix:@"/GetLyricByID2"]) {
            NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
            return alsongLyricXML([body containsString:@"<![CDATA[72]]>"] ? @"[00:01.00]Short" : @"[02:30.00]Complete");
        }
        return alsongSearchXML(@[@{@"id": @"72", @"title": @"Starlight", @"artist": @"Other"},
                                 @{@"id": @"73", @"title": @"Starlight (별빛)", @"artist": @"Other"}]);
    };
    SGLyricsResult *complete = asked(@"Starlight", @"Singer");
    CHECK(!complete.doubtful && [SGKaraokeLineText(complete.karaokeLines.firstObject) isEqual:@"Complete"]);
    // A Japanese title's Latin recording suffix is not a translation.
    NSDictionary *studio = @{@"id": @"74", @"title": @"夜に駆ける", @"artist": @"YOASOBI"};
    NSDictionary *live = @{@"id": @"75", @"title": @"夜に駆ける - Live", @"artist": @"YOASOBI"};
    __block NSArray *versions = @[live];
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        if ([request.URL.host isEqual:@"itunes.apple.com"])
            return json(@{@"results": @[@{@"trackName": @"夜に駆ける", @"artistName": @"YOASOBI", @"trackTimeMillis": @200000}]});
        if ([[request valueForHTTPHeaderField:@"SOAPAction"] hasSuffix:@"/GetLyricByID2"]) {
            NSString *body = [[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding];
            return alsongLyricXML([body containsString:@"<![CDATA[74]]>"] ? @"[02:30.00]Studio" : @"[02:30.00]Live");
        }
        return alsongSearchXML(versions);
    };
    CHECK(!asked(@"夜に駆ける", @"YOASOBI"));
    versions = @[studio];
    CHECK(!asked(@"夜に駆ける - Live", @"YOASOBI"));
    versions = @[studio, live];
    SGLyricsResult *concert = asked(@"夜に駆ける - Live", @"YOASOBI");
    CHECK(!concert.doubtful && [SGKaraokeLineText(concert.karaokeLines.firstObject) isEqual:@"Live"]);
    // Without a match of both names, what ALSong has is only a guess.
    reply = ^NSData *(NSURLRequest *request) {
        replyStatus = 200;
        if ([request.URL.host isEqualToString:@"itunes.apple.com"]) return json(@{@"results": @[]});
        if ([[request valueForHTTPHeaderField:@"SOAPAction"] hasSuffix:@"/GetLyricByID2"]) return alsongLyricXML(@"[00:01.00]Guess");
        return alsongSearchXML(@[@{@"id": @"70", @"title": @"Lemon", @"artist": @"Someone Else"}]);
    };
    SGLyricsResult *guess = asked(@"Lemon", @"Kenshi Yonezu");
    CHECK(guess && guess.doubtful);
    guess = asked(@"Lemon (레몬송)", @"Kenshi Yonezu");
    CHECK(guess && guess.doubtful);
    guess = asked(@"Lemon", @"Someone Else");
    CHECK(guess && !guess.doubtful);

    // 10. Cancellation: mid-flight (search, iTunes, manual search) suppresses fallback and delivery.
    heldTokenTasks = [NSMutableArray array];
    holdAllTasks = YES;
    __block NSUInteger deliveries = 0;
    replyStatus = 500;
    reply = ^NSData *(NSURLRequest *request) { return [@"err" dataUsingEncoding:NSUTF8StringEncoding]; };
    SGLyricsQuery *cancelQ = [SGLyricsQuery new];
    cancelQ.title = @"Fixture"; cancelQ.artist = @"Singer"; cancelQ.seconds = 200;
    cancelQ.requestContext = [SGLyricsRequestContext new];
    SGAlsongAsk(cancelQ, ^(SGLyricsResult *r) { deliveries++; });
    CHECK(heldTokenTasks.count == 1);
    TransportTask *held = heldTokenTasks.firstObject;
    [cancelQ.requestContext cancelRequests];
    CHECK(held.cancelled);
    completeHeldTaskAndDrain(held);
    CHECK(heldTokenTasks.count == 1 && deliveries == 0);

    // Manual SGAlsongSearch cancellation via returned SGLyricsRequestContext.
    [heldTokenTasks removeAllObjects];
    deliveries = 0;
    replyStatus = 200;
    reply = ^NSData *(NSURLRequest *request) { return alsongSearchXML(@[@{@"id": @"1", @"title": @"Fixture", @"artist": @"Singer"}]); };
    SGLyricsRequestContext *manualCtx = SGAlsongSearch(@"Fixture", @"Singer", 200, ^(NSArray<NSDictionary *> *records) { deliveries++; });
    CHECK(manualCtx && heldTokenTasks.count == 1);
    held = heldTokenTasks.firstObject;
    [manualCtx cancelRequests];
    CHECK(held.cancelled);
    completeHeldTaskAndDrain(held);
    CHECK(heldTokenTasks.count == 1 && deliveries == 0);

    // Post-transform / between-stage cancellation: cancel during iTunes lookup suppresses catalog ALSong request.
    [heldTokenTasks removeAllObjects];
    deliveries = 0;
    replyStatus = 200;
    reply = ^NSData *(NSURLRequest *request) {
        if ([request.URL.host isEqualToString:@"itunes.apple.com"])
            return json(@{@"results": @[@{@"trackName": @"CatalogSong", @"artistName": @"CatalogArtist", @"trackTimeMillis": @200000}]});
        return alsongSearchXML(@[]);
    };
    cancelQ = [SGLyricsQuery new];
    cancelQ.title = @"OnlyTitle"; cancelQ.artist = @""; cancelQ.seconds = 200;
    cancelQ.requestContext = [SGLyricsRequestContext new];
    SGAlsongAsk(cancelQ, ^(SGLyricsResult *r) { deliveries++; });
    CHECK(heldTokenTasks.count == 1);
    completeHeldTaskAndDrain(heldTokenTasks[0]);
    // Pump until iTunes task is enqueued.
    NSDate *waitItunes = [NSDate dateWithTimeIntervalSinceNow:5];
    while (heldTokenTasks.count < 2 && waitItunes.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    CHECK(heldTokenTasks.count == 2);
    TransportTask *itunesTask = heldTokenTasks[1];
    CHECK([itunesTask.originalRequest.URL.host isEqualToString:@"itunes.apple.com"]);
    [cancelQ.requestContext cancelRequests];
    CHECK(itunesTask.cancelled);
    completeHeldTaskAndDrain(itunesTask);
    CHECK(heldTokenTasks.count == 2 && deliveries == 0);

    holdAllTasks = NO;
    heldTokenTasks = nil;
    replyStatus = 200;
    SGLyricsResetHostRateLimits();
    transportApp = nil;
    method_setImplementation(sharedApp, originalSharedApp);
    puts("ALSong transport: HTTP scoping, nil-data/off-main decode, ns failover/429, iTunes isolation, mixed error/empty, bare continuation, manual search and cancellation passed");
}

int main(void) {
    @autoreleasepool {
        NSString *suite = [@"retrine.lyrics.probe." stringByAppendingString:NSUUID.UUID.UUIDString];
        probeSuite = suite;
        probeDefaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        atexit(clearProbeDefaults);
        checkTokenCancellation();
        checkSameTrackCancellation();
        // Classification covers legacy adapters too; worker-thread checks below belong to shared transforms.
        checkUpstream404();
        checkProbeShapes();
        checkAMLL();
        atomic_store(&sg_failures, 0);
        Method jsonMethod = class_getClassMethod(NSJSONSerialization.class, @selector(JSONObjectWithData:options:error:));
        originalJSON = method_setImplementation(jsonMethod, class_getMethodImplementation(object_getClass(TransportJSON.class), @selector(JSONObjectWithData:options:error:)));
        originalLineStart = method_setImplementation(class_getInstanceMethod(SGKaraokeLine.class, @selector(setStart:)), (IMP)checkedLineStart);
        originalXML = method_setImplementation(class_getInstanceMethod(NSXMLParser.class, @selector(parse)), (IMP)checkedXML);
        originalMatches = method_setImplementation(class_getInstanceMethod(NSRegularExpression.class, @selector(matchesInString:options:range:)), (IMP)checkedMatches);
        NSURL *url = [NSURL URLWithString:@"https://fixture.invalid/lyrics"];
        __block BOOL checked = NO;
        replyStatus = 307;
        reply = ^NSData *(NSURLRequest *request) { CHECK([[request valueForHTTPHeaderField:@"client-token"] isEqual:@"fixture"]); return nil; };
        for (NSString *address in @[@"https://FIXTURE.invalid:443/final", @"https://other.invalid/final",
                                     @"https://fixture.invalid:444/final", @"http://fixture.invalid:443/final"]) {
            redirectTarget = [NSURL URLWithString:address];
            NSInteger expected = [address isEqual:@"https://FIXTURE.invalid:443/final"] ? 200 : 307;
            checked = NO;
            SGLyricsGetJSONReply(url, @{@"client-token": @"fixture"}, ^(id root, NSHTTPURLResponse *response) {
                CHECK(response.statusCode == expected); checked = YES;
            });
            waitFor(&checked);
        }
        redirectTarget = nil;
        replyStatus = 200;
        checked = NO;
        reply = ^NSData *(NSURLRequest *request) { return [NSMutableData dataWithLength:2 * 1024 * 1024 + 1]; };
        splitAtLimit = YES;
        [SGBoundedRequestTask([NSURLRequest requestWithURL:url], 0, ^(NSData *data, NSURLResponse *response, NSError *error) {
            CHECK(!data && error.code == NSURLErrorDataLengthExceedsMaximum);
            dispatch_async(dispatch_get_main_queue(), ^{ checked = YES; });
        }) resume];
        waitFor(&checked);
        splitAtLimit = NO;
        atomic_store(&sg_failures, 0);
        NSString *large = [@"a" stringByPaddingToLength:500000 withString:@"a" startingAtIndex:0];
        reply = ^NSData *(NSURLRequest *request) { return json(@{@"text": large, @"candidate": @17}); };
        __block BOOL finished = NO;
        SGLyricsGetJSONTransform(url, nil, ^id(id root) {
            CHECK(!NSThread.isMainThread);
            CHECK([root[@"text"] length] == 500000);
            return root[@"candidate"];
        }, ^(id value) { CHECK(NSThread.isMainThread && [value isEqual:@17]); finished = YES; });
        waitFor(&finished);
        CHECK(atomic_load(&decoded) == 1);
        finished = NO;
        SGLyricsPostJSON(url, nil, @{@"ask": @YES}, ^(id root) {
            CHECK(NSThread.isMainThread && [root[@"candidate"] isEqual:@17]); finished = YES;
        });
        waitFor(&finished);
        replyStatus = 429;
        finished = NO;
        SGLyricsGetJSONReply(url, nil, ^(id root, NSHTTPURLResponse *response) {
            CHECK(NSThread.isMainThread && response.statusCode == 429);
            CHECK([response.allHeaderFields[@"Retry-After"] isEqual:@"7"] && [root[@"candidate"] isEqual:@17]);
            finished = YES;
        });
        waitFor(&finished);
        CHECK(atomic_load(&sg_failures) == 1);
        // A provider's refusal is not evidence that the recording has no lyrics.
        replyStatus = 403;
        SGLyricsRequestContext *blocked = [SGLyricsRequestContext new];
        finished = NO;
        SGLyricsGetJSONIn(blocked, url, nil, ^(id root) {
            CHECK(!root && blocked.failed);
            finished = YES;
        });
        waitFor(&finished);
        replyStatus = 200;
        reply = ^NSData *(NSURLRequest *request) { return [@"{broken" dataUsingEncoding:NSUTF8StringEncoding]; };
        SGLyricsRequestContext *malformed = [SGLyricsRequestContext new];
        finished = NO;
        SGLyricsGetJSONIn(malformed, url, nil, ^(id root) {
            CHECK(!root && malformed.failed);
            finished = YES;
        });
        waitFor(&finished);
        finished = NO;
        SGLyricsGetJSON(url, nil, ^(id root) { CHECK(NSThread.isMainThread && !root); finished = YES; });
        waitFor(&finished);
        finished = NO;
        SGLyricsPostJSON(url, nil, [NSObject new], ^(id root) { CHECK(NSThread.isMainThread && !root); finished = YES; });
        waitFor(&finished);
        finished = NO;
        SGLyricsGetText(url, ^(NSString *text) { CHECK(NSThread.isMainThread && [text isEqual:@"{broken"]); finished = YES; });
        waitFor(&finished);
        reply = ^NSData *(NSURLRequest *request) {
            CHECK(request.timeoutInterval == 3);
            if ([request.URL.path isEqual:@"/api/cloudsearch/pc"]) return json(@{@"result": @{@"songs": @[
                @{@"id": @1, @"name": @"Different", @"duration": @200000, @"artists": @[@{@"name": @"Singer"}]},
                @{@"id": @2, @"name": @"Fixture (Live)", @"duration": @200000, @"artists": @[@{@"name": @"Singer"}]},
                @{@"id": @3, @"name": @42, @"duration": @200000, @"artists": @[@{@"name": @"Singer"}]},
                @{@"id": @4, @"name": @" Fixture! ", @"duration": @200000, @"artists": @[@{@"name": @"Singer"}]}
            ]}});
            CHECK([request.URL.query containsString:@"id=4"]);
            return json(@{@"yrc": @{@"lyric": @"[1234,1000](1234,200,0)Hello"}});
        };
        SGLyricsQuery *query = [SGLyricsQuery new];
        query.title = @"Fixture"; query.artist = @"Singer"; query.seconds = 200;
        finished = NO;
        SGNetEaseAsk(query, ^(SGLyricsResult *result) {
            CHECK(NSThread.isMainThread && result.wordTimed);
            CHECK(result.karaokeLines[0].words[0].start == 1234 && result.karaokeLines[0].words[0].end == 1434);
            finished = YES;
        });
        waitFor(&finished);
        {
            typeof(reply) saved = reply;
            SGLyricsQuery *han = [SGLyricsQuery new];
            han.artist = @"JJ Lin"; han.title = @"修煉愛情"; han.seconds = 200;
            reply = ^NSData *(NSURLRequest *request) {
                if ([request.URL.path isEqual:@"/api/cloudsearch/pc"]) return json(@{@"code": @200, @"result": @{@"songs": @[
                    @{@"id": @10, @"name": @"修炼爱情", @"dt": @200000, @"ar": @[@{@"name": @"林俊杰", @"alias": @[@"Other"]}]},
                    @{@"id": @12, @"name": @"修炼爱情", @"dt": @203000, @"ar": @[@{@"name": @"林俊杰"}]}]}});
                CHECK([request.URL.query containsString:@"id=12"]);
                return json(@{@"code": @200, @"yrc": @{@"lyric": @"[1000,1000](1000,1000,0)Original"}});
            };
            __block BOOL received = NO;
            SGNetEaseAsk(han, ^(SGLyricsResult *result) { CHECK(result.wordTimed); received = YES; });
            waitFor(&received);
            han.seconds = 199;
            received = NO;
            SGNetEaseAsk(han, ^(SGLyricsResult *result) { CHECK(!result); received = YES; });
            waitFor(&received);
            han.seconds = 200;
            reply = ^NSData *(NSURLRequest *request) {
                if ([request.URL.path isEqual:@"/api/cloudsearch/pc"]) return json(@{@"result": @{@"songs": @[
                    @{@"id": @20, @"name": @"修炼爱情", @"dt": @200000, @"ar": @[@{@"name": @"別人"}]},
                    @{@"id": @21, @"name": @"修炼爱情", @"dt": @202000, @"ar": @[@{@"name": @"林俊杰", @"alias": @[@"JJ Lin"]}]}]}});
                if ([request.URL.query containsString:@"id=21"]) return json(@{@"lrc": @{@"lyric": @"[00:01]Original"}});
                return json(@{@"yrc": @{@"lyric": @"[1000,1000](1000,1000,0)Cover"}});
            };
            received = NO;
            SGNetEaseAsk(han, ^(SGLyricsResult *result) { CHECK([result.texts.firstObject isEqual:@"Original"]); received = YES; });
            waitFor(&received);
            reply = saved;
        }
        watchModels = YES;
        // Each real adapter sees the same captured query even if the source walk learns new names.
        for (NSUInteger provider = 0; provider < 6; provider++) {
            query.title = @"Fixture"; query.artist = @"Singer"; query.seconds = 200;
            query.trackID = provider == 5 ? @"1234567890123456789012" : @"fixture";
            fixtureISRC = provider == 5 ? @"ISRC123" : nil;
            reply = ^NSData *(NSURLRequest *request) {
                NSString *host = request.URL.host, *path = request.URL.path;
                if ([host isEqual:@"lrclib.net"]) {
                    NSDictionary *record = @{@"id": @7, @"trackName": @"Fixture", @"artistName": @"Singer", @"duration": @200, @"syncedLyrics": @"[00:01]Hello\n[00:02]"};
                    return json(provider == 1 ? @[record] : record);
                }
                if ([host hasPrefix:@"lyricsplus."]) return json(@{@"type": @"Word", @"lyrics": @[
                    @{@"text": @"Hello", @"time": @1000, @"duration": @1000, @"syllabus": @[
                        @{@"text": @"Hello", @"time": @1000, @"duration": @1000}]}]});
                if ([host isEqual:@"www.genie.co.kr"]) return [@"<tr class='list' songid='7'><a class='title' title='Fixture'>Fixture</a><a class='artist'>Singer</a></tr>" dataUsingEncoding:NSUTF8StringEncoding];
                if ([host isEqual:@"dn.genie.co.kr"]) return [@"callback({\"1000\":\"Hello\",\"2000\":\"\"})" dataUsingEncoding:NSUTF8StringEncoding];
                if ([host isEqual:@"lrc.red"] && [path isEqual:@"/api/v1"]) return json(@{@"results": @[
                    @{@"lyricsUrl": @"https://lrc.red/s/unknown.ttml", @"timing_type": @"word", @"duration": NSNull.null},
                    @{@"lyricsUrl": @"https://lrc.red/s/lyrics.ttml", @"timing_type": @"word", @"duration": @202}]});
                CHECK([path hasSuffix:@".ttml"]);
                if ([path isEqual:@"/unknown.ttml"])
                    return [@"<tt timing=\"Word\"><body><div><p begin=\"1s\" end=\"2s\"><span begin=\"1s\" end=\"2s\">Unknown</span></p></div></body></tt>" dataUsingEncoding:NSUTF8StringEncoding];
                return [@"<tt timing=\"Word\"><body><div><p begin=\"1s\" end=\"2s\"><span begin=\"1s\" end=\"2s\">Hello</span></p></div></body></tt>" dataUsingEncoding:NSUTF8StringEncoding];
            };
            finished = NO;
            void (^receive)(SGLyricsResult *) = ^(SGLyricsResult *result) {
                CHECK(NSThread.isMainThread && result.karaokeLines.count == 1);
                CHECK(result.karaokeLines.firstObject.start == 1000);
                CHECK([SGKaraokeLineText(result.karaokeLines.firstObject) isEqual:@"Hello"]);
                if (provider == 2 || provider >= 4) CHECK(result.wordTimed);
                finished = YES;
            };
            if (provider == 0) SGLrcLibAsk(query, receive);
            else if (provider == 1) {
                query.seconds = 0;
                SGLrcLibAsk(query, receive);
            } else if (provider == 2) SGLyricsPlusAsk(query, receive);
            else if (provider == 3) SGGenieAsk(query, receive);
            else SGBiniLyricsAsk(query, receive);
            query.title = @"Changed"; query.artist = @"Other"; query.seconds = 900;
            waitFor(&finished);
        }
        [probeDefaults removePersistentDomainForName:suite];
        checkOpenLyrics();
        checkBiniTransport();
        checkMirrorHealth();
        checkPlusWindow();
        checkPlusISRCFailure();
        checkBackgroundHostRateLimit();
        checkSubrequestCancellation();
        checkDefinitiveMissClassification();
        checkRound1TransportRegressions();
        checkAlsongTransport();
        puts("Shared transport: worker decoding/models, main delivery, LRCLIB/LyricsPlus/Genie/BiniLyrics and NetEase passed");
    }
    return 0;
}
