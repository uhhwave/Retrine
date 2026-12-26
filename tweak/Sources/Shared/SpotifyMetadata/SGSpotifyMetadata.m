#import "SGSpotifyMetadata.h"
#import "SGSpotifyCollection.h"
#import "SGScopedHeaders.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Core/SGLog.h"
#import "Shared/LyricsSources/LyricsSources.h"

static NSString *const kMetadataHost = @"spclient.wg.spotify.com";
static NSString *const kCollectionPage = @"/collection/v2/paging";

static NSError *metadataError(NSInteger code, NSString *reason) {
    return [NSError errorWithDomain:@"Retrine.SpotifyMetadata" code:code userInfo:@{NSLocalizedDescriptionKey: reason}];
}

static NSURL *metadataURL(NSString *path, BOOL post) {
    NSURLComponents *url = [NSURLComponents new];
    url.scheme = @"https";
    url.host = kMetadataHost;
    if (post && [path isEqual:SGSpotifyExtendedMetadataPath]) {
        url.path = SGSpotifyExtendedMetadataPath;
    } else if (!post && [path isKindOfClass:NSString.class] &&
               [path rangeOfString:@"^/metadata/4/album/[0-9a-f]{32}\\?market=from_token\\z"
                           options:NSRegularExpressionSearch].location != NSNotFound) {
        url.path = [path componentsSeparatedByString:@"?"].firstObject;
        url.queryItems = @[[NSURLQueryItem queryItemWithName:@"market" value:@"from_token"]];
    } else return nil;
    return url.URL;
}

@interface SGSpotifyMetadataTransfer : NSObject <NSURLSessionDataDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSMutableData *bytes;
@property (nonatomic, copy) SGSpotifyMetadataReply done;
@property (nonatomic) NSInteger status;
- (void)finish:(NSError *)error;
@end

@implementation SGSpotifyMetadataTransfer
- (void)finish:(NSError *)error {
    SGSpotifyMetadataReply done = self.done;
    if (!done) return;
    self.done = nil;
    NSData *bytes = error ? nil : [self.bytes copy];
    self.bytes = nil;
    [self.session invalidateAndCancel];
    self.session = nil;
    done(bytes, self.status, error);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
 willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
    [self finish:metadataError(2, @"Spotify metadata redirects are not allowed.")];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
 didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    NSURL *url = response.URL;
    if (![response isKindOfClass:NSHTTPURLResponse.class] || ![url.scheme isEqual:@"https"] ||
        ![url.host isEqual:kMetadataHost] || (url.port && url.port.integerValue != 443)) {
        completionHandler(NSURLSessionResponseCancel);
        [self finish:metadataError(3, @"Spotify metadata response origin did not match.")];
        return;
    }
    self.status = ((NSHTTPURLResponse *)response).statusCode;
    if (response.expectedContentLength > (int64_t)SGSpotifyMetadataMaxResponseBytes) {
        completionHandler(NSURLSessionResponseCancel);
        [self finish:metadataError(4, @"Spotify metadata response exceeds 2 MiB.")];
        return;
    }
    self.bytes = [NSMutableData data];
    completionHandler(NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (!self.done) return;
    if (data.length > SGSpotifyMetadataMaxResponseBytes - self.bytes.length) {
        [self finish:metadataError(4, @"Spotify metadata response exceeds 2 MiB.")];
        return;
    }
    [self.bytes appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    [self finish:error];
}
@end

static const NSTimeInterval kMetadataHeaderWaitSeconds = 3.0;

@interface SGSpotifyMetadataWaiter : NSObject
@property (nonatomic, strong) NSURL *url;
@property (nonatomic, strong) NSData *body;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *stamps;
@property (nonatomic) BOOL scoped;
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic) BOOL allowConstrained;
@property (nonatomic, copy) SGSpotifyMetadataReply done;
@property (nonatomic, strong) dispatch_source_t headerTimer;
@property (nonatomic, strong) NSURLSessionDataTask *task;
@property (nonatomic) BOOL cancelled;
- (void)startWithHeaders:(NSDictionary<NSString *, NSString *> *)headers;
@end

@implementation SGSpotifyMetadataWaiter
- (void)startWithHeaders:(NSDictionary<NSString *, NSString *> *)headers {
    if (self.headerTimer) {
        dispatch_source_cancel(self.headerTimer);
        self.headerTimer = nil;
    }
    if (self.cancelled || !self.done) return;
    SGSpotifyMetadataReply done = self.done;
    self.done = nil;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:self.url];
    request.allowsConstrainedNetworkAccess = self.allowConstrained;
    request.allHTTPHeaderFields = headers;
    NSString *format = [self.url.path isEqual:kCollectionPage] ?
        @"application/vnd.collection-v2.spotify.proto" : @"application/x-protobuf";
    if (self.body) {
        request.HTTPMethod = @"POST";
        request.HTTPBody = self.body;
        [request setValue:format forHTTPHeaderField:@"Content-Type"];
    }
    [request setValue:(self.body || self.stamps) ? format : @"application/json" forHTTPHeaderField:@"Accept"];
    for (NSString *name in self.stamps) [request setValue:self.stamps[name] forHTTPHeaderField:name];
    if ([self.url.path hasPrefix:@"/color-lyrics/"]) [NSURLProtocol setProperty:@YES forKey:SGLyricsOwnRequestKey inRequest:request];
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.URLCache = nil;
    configuration.HTTPCookieStorage = nil;
    configuration.URLCredentialStorage = nil;
    SGSpotifyMetadataTransfer *transfer = [SGSpotifyMetadataTransfer new];
    transfer.done = done;
    transfer.session = [NSURLSession sessionWithConfiguration:configuration delegate:transfer delegateQueue:nil];
    self.task = [transfer.session dataTaskWithRequest:request];
    [self.task resume];
}
@end

// Main queue only: shared provider subscription with removable per-request waiters so
// cancelled or expired requests never stay retained by SGSpclientHeaders.
static NSMutableDictionary<NSUUID *, SGSpotifyMetadataWaiter *> *sg_headerWaiters;
static BOOL sg_waitingForHeaders;

dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    return SGSpotifyMetadataRequestAllowConstrained(path, body, YES, done);
}

static void startScopedRequests(void) {
    for (NSUUID *key in sg_headerWaiters.allKeys) {
        SGSpotifyMetadataWaiter *waiter = sg_headerWaiters[key];
        if (!waiter.scoped) continue;
        SGAccountScope *account = SGAccountScope.current;
        if (!account) continue;
        if (!waiter.account) waiter.account = account;
        if (waiter.account != account || SGSpclientHeaderAccount() != account) continue;
        [sg_headerWaiters removeObjectForKey:key];
        [waiter startWithHeaders:SGSpclientCurrentHeaders()];
    }
}

static dispatch_block_t request(NSURL *url, NSData *body, BOOL allowConstrained, NSDictionary *stamps, BOOL scoped, SGSpotifyMetadataReply done) {
    NSUUID *key = NSUUID.UUID;
    SGSpotifyMetadataWaiter *waiter = [SGSpotifyMetadataWaiter new];
    waiter.body = body;
    waiter.stamps = stamps;
    waiter.scoped = scoped;
    if (scoped) waiter.account = SGAccountScope.current;
    waiter.allowConstrained = allowConstrained;
    waiter.done = done;
    void (^start)(void) = ^{
        if (waiter.cancelled) return;
        if (!url) {
            SGSpotifyMetadataReply reply = waiter.done;
            waiter.done = nil;
            if (reply) dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                reply(nil, 0, metadataError(1, @"Unsupported Spotify metadata endpoint."));
            });
            return;
        }
        waiter.url = url;
        if (!sg_headerWaiters) sg_headerWaiters = [NSMutableDictionary dictionary];
        sg_headerWaiters[key] = waiter;
        __weak SGSpotifyMetadataWaiter *weakWaiter = waiter;
        dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kMetadataHeaderWaitSeconds * NSEC_PER_SEC)),
                                  DISPATCH_TIME_FOREVER, 0);
        dispatch_source_set_event_handler(timer, ^{
            SGSpotifyMetadataWaiter *pending = weakWaiter;
            if (!pending || sg_headerWaiters[key] != pending) return;
            [sg_headerWaiters removeObjectForKey:key];
            if (pending.headerTimer) {
                dispatch_source_cancel(pending.headerTimer);
                pending.headerTimer = nil;
            }
            SGSpotifyMetadataReply reply = pending.done;
            pending.done = nil;
            if (reply) dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                reply(nil, 0, metadataError(5, @"Spotify metadata headers unavailable within deadline."));
            });
        });
        waiter.headerTimer = timer;
        dispatch_resume(timer);
        if (scoped) {
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                for (NSString *event in @[SGAccountDidChange, SGScopedHeadersDidChange])
                    [NSNotificationCenter.defaultCenter addObserverForName:event object:nil queue:nil
                        usingBlock:^(NSNotification *note) { startScopedRequests(); }];
            });
            startScopedRequests();
            return;
        }
        if (sg_waitingForHeaders) return;
        sg_waitingForHeaders = YES;
        SGSpclientHeaders(^(NSDictionary<NSString *, NSString *> *headers) {
            sg_waitingForHeaders = NO;
            for (NSUUID *pending in sg_headerWaiters.allKeys) {
                SGSpotifyMetadataWaiter *entry = sg_headerWaiters[pending];
                if (entry.scoped) continue;
                [sg_headerWaiters removeObjectForKey:pending];
                [entry startWithHeaders:headers];
            }
        });
    };
    if (NSThread.isMainThread) start();
    else dispatch_async(dispatch_get_main_queue(), start);
    return ^{
        void (^cancel)(void) = ^{
            waiter.cancelled = YES;
            [sg_headerWaiters removeObjectForKey:key];
            if (waiter.headerTimer) {
                dispatch_source_cancel(waiter.headerTimer);
                waiter.headerTimer = nil;
            }
            waiter.done = nil;
            [waiter.task cancel];
            waiter.task = nil;
        };
        if (NSThread.isMainThread) cancel();
        else dispatch_async(dispatch_get_main_queue(), cancel);
    };
}

dispatch_block_t SGSpotifyMetadataRequestAllowConstrained(NSString *path, NSData *body, BOOL allowConstrained,
                                                          SGSpotifyMetadataReply done) {
    return request(metadataURL(path, body != nil), body, allowConstrained, nil, NO, done);
}

dispatch_block_t SGSpotifyReadArtistPage(NSData *body, SGSpotifyMetadataReply done) {
    NSURLComponents *url = [NSURLComponents new];
    url.scheme = @"https";
    url.host = kMetadataHost;
    url.path = kCollectionPage;
    return request(body.length ? url.URL : nil, body, NO, nil, NO, done);
}

void SGSpotifyDJMetadata(NSData *body, SGSpotifyMetadataReply done) {
    request(metadataURL(SGSpotifyExtendedMetadataPath, body != nil), body, YES, nil, YES, done);
}

void SGSpotifyRecentPlays(SGSpotifyMetadataReply done) {
    NSURLComponents *url = [NSURLComponents new];
    url.scheme = @"https";
    url.host = kMetadataHost;
    url.path = @"/playlist/v2/list/recents/page";
    request(url.URL, nil, YES, @{}, YES, done);
}

void SGSpotifyJSON(NSString *path, void (^done)(id json, NSInteger status)) {
    request([NSURL URLWithString:[@"https://spclient.wg.spotify.com/" stringByAppendingString:path]], nil, YES, nil, YES, ^(NSData *data, NSInteger status, NSError *error) {
        id json = status == 200 && data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        // Without the path's end, which can hold a search the user typed. The error's description holds the whole address.
        if (!json) SGLog(@"spotify metadata: %@ status %ld, %@ %ld", path.stringByDeletingLastPathComponent, (long)status, error.domain, (long)error.code);
        dispatch_async(dispatch_get_main_queue(), ^{ done(json, status); });
    });
}

void SGSpotifySearch(NSString *types, NSString *words, void (^done)(NSData *answer)) {
    NSString *query = [words stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
    NSString *address = [NSString stringWithFormat:@"https://spclient.wg.spotify.com/searchview/v3/search?entity_types=%@&limit=20&locale=en&query=%@", types, query];
    // Without these two the server answers 400.
    NSDictionary *stamps = @{@"x-search-request-id": NSUUID.UUID.UUIDString.lowercaseString,
                             @"x-search-timestamp": [NSString stringWithFormat:@"%lld", (long long)(NSDate.date.timeIntervalSince1970 * 1000)]};
    request([NSURL URLWithString:address], nil, YES, stamps, YES, ^(NSData *data, NSInteger status, NSError *error) {
        NSData *answer = status == 200 && data.length ? data : nil;
        if (!answer) SGLog(@"spotify metadata: a search, status %ld, %@ %ld", (long)status, error.domain, (long)error.code);
        dispatch_async(dispatch_get_main_queue(), ^{ done(answer); });
    });
}
