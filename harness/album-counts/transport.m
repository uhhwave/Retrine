#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <stdatomic.h>
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/SpotifyMetadata/SGSpotifyCollection.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"

static void check(BOOL ok, NSString *reason) {
    if (!ok) { fprintf(stderr, "FAIL transport: %s\n", reason.UTF8String); exit(1); }
}
typedef NS_ENUM(NSUInteger, FixtureMode) { Good, WrongHost, CrossRedirect, SameRedirect, TooLongHeader, TooLongStream, AtLimit };
static FixtureMode mode;
static NSUInteger headersRead;
static _Atomic NSUInteger httpRequests;
static BOOL allowConstrained = YES;
static NSMutableArray<void (^)(NSDictionary *)> *heldHeaderCallbacks;
static SGAccountScope *currentAccount, *headerAccount;
@implementation SGAccountScope
+ (instancetype)current { return currentAccount; }
@end
NSNotificationName const SGAccountDidChange = @"fixture.account";
NSNotificationName const SGScopedHeadersDidChange = @"fixture.headers";
SGAccountScope *SGSpclientHeaderAccount(void) { return headerAccount; }
NSDictionary *SGSpclientCurrentHeaders(void) {
    return @{@"Authorization": @"fixture-only", @"X-Scope": headerAccount == currentAccount ? @"current" : @"old"};
}
NSString *const SGLyricsOwnRequestKey = @"own";
void SGSpclientHeaders(void (^use)(NSDictionary *headers)) {
    headersRead++;
    if (heldHeaderCallbacks) [heldHeaderCallbacks addObject:[use copy]];
    else use(@{@"Authorization": @"fixture-only"});
}

@interface MetadataProtocol : NSURLProtocol @end
@implementation MetadataProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    atomic_fetch_add(&httpRequests, 1);
    NSURL *url = self.request.URL;
    if (currentAccount) check([[self.request valueForHTTPHeaderField:@"X-Scope"] isEqual:@"current"], @"DJ sent a request with old headers");
    check(self.request.allowsConstrainedNetworkAccess == allowConstrained, @"respects caller's Low Data Mode policy");
    check([url.scheme isEqual:@"https"] && [url.host isEqual:@"spclient.wg.spotify.com"], @"request must have the fixed Spotify origin");
    if ([url.path isEqual:@"/collection/v2/paging"]) {
        check([self.request.HTTPMethod isEqual:@"POST"], @"collection reads use POST");
        for (NSString *name in @[@"Accept", @"Content-Type"])
            check([[self.request valueForHTTPHeaderField:name] isEqual:@"application/vnd.collection-v2.spotify.proto"], @"collection wire type");
    }
    check([self.request valueForHTTPHeaderField:@"Authorization"] != nil, @"fixture headers delivered only to Spotify");
    if (mode == CrossRedirect || mode == SameRedirect) {
        NSURL *destination = [NSURL URLWithString:mode == CrossRedirect ? @"https://attacker.invalid/collect" : @"https://spclient.wg.spotify.com/other"];
        NSHTTPURLResponse *redirect = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:302 HTTPVersion:@"HTTP/1.1"
            headerFields:@{@"Location": destination.absoluteString}];
        [self.client URLProtocol:self wasRedirectedToRequest:[NSURLRequest requestWithURL:destination] redirectResponse:redirect];
        return;
    }
    NSURL *responseURL = mode == WrongHost ? [NSURL URLWithString:@"https://spclient.wg.spotify.com.attacker.invalid/metadata"] : url;
    NSDictionary *fields = mode == TooLongHeader ? @{@"Content-Length": @"2097153"} : @{};
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:responseURL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:fields];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    if (mode == TooLongHeader) return; // The delegate must cancel without waiting for a body or EOF.
    if (mode == TooLongStream || mode == AtLimit) {
        NSData *chunk = [NSMutableData dataWithLength:65536];
        NSUInteger chunks = mode == AtLimit ? 32 : 33;
        for (NSUInteger i = 0; i < chunks; i++) [self.client URLProtocol:self didLoadData:chunk];
        if (mode == TooLongStream) return; // Cancellation is required before EOF.
    } else [self.client URLProtocol:self didLoadData:[@"{}" dataUsingEncoding:NSUTF8StringEncoding]];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end

// NSURLProtocol on this host withholds a header-only synthetic response until EOF. Exercise
// incremental cancellation at NSURLSession's delegate boundary instead, without inventing an EOF.
@interface StreamingSession : NSObject
@property (nonatomic, strong) id<NSURLSessionDataDelegate> delegate;
@property (nonatomic) BOOL cancelled;
- (id)dataTaskWithRequest:(NSURLRequest *)request;
- (void)invalidateAndCancel;
@end
@interface StreamingTask : NSObject
@property (nonatomic, strong) StreamingSession *session;
@property (nonatomic, strong) NSURLRequest *request;
- (void)resume;
@end
@implementation StreamingSession
- (id)dataTaskWithRequest:(NSURLRequest *)request {
    StreamingTask *task = [StreamingTask new];
    task.session = self;
    task.request = request;
    return task;
}
- (void)invalidateAndCancel {
    self.cancelled = YES;
    self.delegate = nil;
}
@end
@implementation StreamingTask
- (void)resume {
    dispatch_async(dispatch_get_main_queue(), ^{
        StreamingSession *session = self.session;
        id<NSURLSessionDataDelegate> delegate = session.delegate;
        NSDictionary *headers = mode == TooLongHeader ? @{@"Content-Length": @"2097153"} : @{};
        NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:headers];
        [delegate URLSession:(id)session dataTask:(id)self didReceiveResponse:response completionHandler:^(NSURLSessionResponseDisposition disposition) {
            if (mode == TooLongHeader) check(disposition == NSURLSessionResponseCancel, @"oversized declared length is refused before body delivery");
        }];
        if (mode == TooLongStream) {
            NSData *chunk = [NSMutableData dataWithLength:65536];
            for (NSUInteger i = 0; i < 33 && !session.cancelled; i++)
                [delegate URLSession:(id)session dataTask:(id)self didReceiveData:chunk];
        }
        check(session.cancelled, @"oversized stream must cancel the session before EOF");
        // No didCompleteWithError or EOF: failure must already have been delivered by the size guard.
    });
}
@end

@interface NSURLSession (StreamingFixture)
+ (NSURLSession *)fixture_sessionWithConfiguration:(NSURLSessionConfiguration *)configuration
                                         delegate:(id<NSURLSessionDelegate>)delegate delegateQueue:(NSOperationQueue *)queue;
@end
@implementation NSURLSession (StreamingFixture)
+ (NSURLSession *)fixture_sessionWithConfiguration:(NSURLSessionConfiguration *)configuration
                                         delegate:(id<NSURLSessionDelegate>)delegate delegateQueue:(NSOperationQueue *)queue {
    if (mode == TooLongHeader || mode == TooLongStream) {
        StreamingSession *session = [StreamingSession new];
        session.delegate = (id)delegate;
        return (id)session;
    }
    return [self fixture_sessionWithConfiguration:configuration delegate:delegate delegateQueue:queue];
}
@end

@interface NSURLSessionConfiguration (Fixture)
+ (instancetype)fixture_ephemeralSessionConfiguration;
@end
@implementation NSURLSessionConfiguration (Fixture)
+ (instancetype)fixture_ephemeralSessionConfiguration {
    NSURLSessionConfiguration *configuration = [self fixture_ephemeralSessionConfiguration];
    configuration.protocolClasses = @[MetadataProtocol.class];
    return configuration;
}
@end

static NSData *ask(NSString *path, NSData *body, NSInteger expectedError) {
    __block BOOL finished = NO;
    __block NSData *result;
    SGSpotifyMetadataReply reply = ^(NSData *data, NSInteger status, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            check(error.code == expectedError, [NSString stringWithFormat:@"expected error %ld, got %@", (long)expectedError, error]);
            check(expectedError ? data == nil : status == 200, @"failed transfers expose no body; success carries HTTP 200");
            result = data;
            finished = YES;
        });
    };
    if (!path) SGSpotifyReadArtistPage(body, reply);
    else if (allowConstrained) SGSpotifyMetadataRequest(path, body, reply);
    else SGSpotifyMetadataRequestAllowConstrained(path, body, NO, reply);
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:45];
    while (!finished && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    check(finished, [NSString stringWithFormat:@"transfer must finish, including cancellation before EOF (mode=%lu, path=%@)",
                    (unsigned long)mode, path]);
    return result;
}
int main(void) {
    @autoreleasepool {
        method_exchangeImplementations(class_getClassMethod(NSURLSessionConfiguration.class, @selector(ephemeralSessionConfiguration)),
                                       class_getClassMethod(NSURLSessionConfiguration.class, @selector(fixture_ephemeralSessionConfiguration)));
        method_exchangeImplementations(class_getClassMethod(NSURLSession.class, @selector(sessionWithConfiguration:delegate:delegateQueue:)),
                                       class_getClassMethod(NSURLSession.class, @selector(fixture_sessionWithConfiguration:delegate:delegateQueue:)));
        NSString *get = @"/metadata/4/album/00000000000000000000000000000001?market=from_token";
        for (NSString *bad in @[@"@attacker.invalid/", @"//attacker.invalid/", @"/other",
             [get stringByAppendingString:@"\n"], [get stringByAppendingString:@"&host=attacker.invalid"],
             @"/metadata/4/album/%2e%2e?market=from_token"]) ask(bad, nil, 1);
        ask(get, [NSData data], 1);
        ask(SGSpotifyExtendedMetadataPath, nil, 1);
        ask(@"/collection/v2/write", [NSData data], 1);
        ask(@"/collection/v2/paging", nil, 1);
        ask(@"/collection/v2/paging", [NSData data], 1);
        check(headersRead == 0, @"rejected paths cannot request captured credentials");
        allowConstrained = NO;
        check(ask(nil, [@"fixture" dataUsingEncoding:NSUTF8StringEncoding], 0).length == 2, @"allowed collection page returns body");
        check([ask(get, nil, 0) isEqual:[@"{}" dataUsingEncoding:NSUTF8StringEncoding]], @"allowed album endpoint returns body");
        allowConstrained = YES;
        check(ask(SGSpotifyExtendedMetadataPath, [NSData data], 0).length == 2, @"allowed extension endpoint returns body");
        mode = WrongHost; ask(get, nil, 3);
        mode = CrossRedirect; ask(get, nil, 2);
        mode = SameRedirect; ask(get, nil, 2);
        mode = TooLongHeader; ask(get, nil, 4);
        mode = TooLongStream; ask(get, nil, 4);
        mode = AtLimit; check(ask(get, nil, 0).length == 2097152, @"exactly 2 MiB remains accepted");
        mode = Good;
        __block BOOL cancelled = NO;
        dispatch_block_t cancel = SGSpotifyMetadataRequest(get, nil, ^(NSData *data, NSInteger status, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                check(!data && error.code == NSURLErrorCancelled, @"cancelled metadata exposes cancellation, not a missing record");
                cancelled = YES;
            });
        });
        cancel();
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:45];
        while (!cancelled && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
        check(cancelled, @"metadata cancellation reaches the active transfer");

        // Header-only 3s deadline & removable waiters behind one shared SGSpclientHeaders subscription:
        // expired and cancelled waiters must not start HTTP transfers or fire twice when late headers arrive.
        heldHeaderCallbacks = [NSMutableArray array];
        NSUInteger headersBefore = headersRead, httpBefore = atomic_load(&httpRequests);
        __block NSUInteger expiredCalls = 0, cancelledBeforeHeadersCalls = 0;
        CFTimeInterval waitStart = CFAbsoluteTimeGetCurrent();
        currentAccount = [SGAccountScope new];
        headerAccount = [SGAccountScope new];
        __block BOOL djExpired = NO;
        SGSpotifyDJMetadata(NSData.data, ^(NSData *data, NSInteger status, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                check(!data && !status && error.code == 5, @"a stale account expires through the header deadline");
                djExpired = YES;
            });
        });
        SGSpotifyMetadataRequestAllowConstrained(get, nil, NO, ^(NSData *data, NSInteger status, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                check(data == nil && status == 0 && [error.domain isEqual:@"Retrine.SpotifyMetadata"] && error.code == 5,
                      @"header timeout must deliver transient error code 5, never an empty 200");
                expiredCalls++;
            });
        });
        dispatch_block_t cancelEarly = SGSpotifyMetadataRequestAllowConstrained(get, nil, NO, ^(NSData *data, NSInteger status, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{ cancelledBeforeHeadersCalls++; });
        });
        check(headersRead == headersBefore + 1 && heldHeaderCallbacks.count == 1,
              @"concurrent metadata waiters share one SGSpclientHeaders subscription");
        cancelEarly();
        deadline = [NSDate dateWithTimeIntervalSinceNow:15];
        while ((!djExpired || expiredCalls == 0) && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        CFTimeInterval elapsed = CFAbsoluteTimeGetCurrent() - waitStart;
        check(expiredCalls == 1 && elapsed >= 2.5 && elapsed < 10.0, @"header-only waiter expires near 3s deadline");
        check(atomic_load(&httpRequests) == httpBefore && cancelledBeforeHeadersCalls == 0,
              @"no HTTP request before headers; cancelled waiter never fires");
        check(djExpired, @"DJ metadata must fail when headers never change");
        currentAccount = nil;

        // Register one live waiter and one cancelled waiter before delivering late headers.
        __block NSUInteger liveCalls = 0;
        dispatch_block_t cancelSecond = SGSpotifyMetadataRequestAllowConstrained(get, nil, NO, ^(NSData *data, NSInteger status, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{ cancelledBeforeHeadersCalls++; });
        });
        allowConstrained = NO;
        SGSpotifyMetadataRequestAllowConstrained(get, nil, NO, ^(NSData *data, NSInteger status, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                check(!error && status == 200 && [data isEqual:[@"{}" dataUsingEncoding:NSUTF8StringEncoding]],
                      @"live waiter succeeds once headers arrive");
                liveCalls++;
            });
        });
        cancelSecond();
        NSArray<void (^)(NSDictionary *)> *callbacks = [heldHeaderCallbacks copy];
        heldHeaderCallbacks = nil;
        check(callbacks.count == 1, @"still only one shared provider callback");
        for (void (^cb)(NSDictionary *) in callbacks) cb(@{@"Authorization": @"fixture-only"});
        deadline = [NSDate dateWithTimeIntervalSinceNow:10];
        while (liveCalls == 0 && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        __block BOOL drained = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
        while (!drained && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
        check(drained && liveCalls == 1 && expiredCalls == 1 && cancelledBeforeHeadersCalls == 0 &&
              atomic_load(&httpRequests) == httpBefore + 1,
              @"late headers start only the live waiter; expired and cancelled waiters never run or double-fire");

        allowConstrained = YES;
        currentAccount = [SGAccountScope new];
        __block NSUInteger djReplies = 0;
        SGSpotifySearch(@"track", @"fixture", ^(NSData *answer) {
            check(answer.length > 0, @"DJ search resumes with current headers");
            djReplies++;
        });
        SGSpotifyJSON(@"playlist/v2/section/fixture", ^(id json, NSInteger status) {
            check(json && status == 200, @"DJ playlist resumes with current headers");
            djReplies++;
        });
        headerAccount = currentAccount;
        [NSNotificationCenter.defaultCenter postNotificationName:SGScopedHeadersDidChange object:headerAccount];
        deadline = [NSDate dateWithTimeIntervalSinceNow:10];
        while (djReplies < 2 && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        check(djReplies == 2 && atomic_load(&httpRequests) == httpBefore + 3, @"only live DJ waiters resume");
        puts("metadata transport: endpoint, response origin, redirects, streaming bounds, scoped headers and 3s header deadline passed");
    }
    return 0;
}
