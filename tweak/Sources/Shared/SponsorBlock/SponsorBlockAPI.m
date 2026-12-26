// Hash-prefix lookup adapted from EeveeSpotifyReincarnated's GPL-3 SponsorBlockAPI (0d9feaa).
#import "SponsorBlock.h"
#import "Shared/AnimatedArtwork/SGCatalogStore.h"

static const NSUInteger kMaximumResponseBytes = 2 * 1024 * 1024;
static const NSTimeInterval kSavedLife = 30 * 24 * 3600;

static NSString *savedKey(NSString *server, NSString *episode, NSSet<NSString *> *categories) {
    NSArray *ordered = [categories.allObjects sortedArrayUsingSelector:@selector(compare:)];
    return [NSString stringWithFormat:@"sponsorblock|%@|%@|%@", server, episode, [ordered componentsJoinedByString:@","]];
}

void SGSponsorBlockSavedSegments(NSString *episodeID, NSSet<NSString *> *categories, SGSponsorBlockReply reply) {
    NSString *server = SGSponsorBlockServer();
    SGCatalogRead(savedKey(server, episodeID, categories), kSavedLife, ^id(id value) {
        if (![value isKindOfClass:NSData.class]) return nil;
        NSArray *segments = SGSponsorBlockParse(value, 200, episodeID, server, NO);
        return segments.count ? segments : nil;
    }, ^(NSArray *segments, BOOL found) { reply(segments ?: @[]); });
}

@interface SGSponsorBlockTransfer : NSObject <NSURLSessionDataDelegate>
@property (nonatomic, copy) NSString *episodeID;
@property (nonatomic, copy) NSString *server;
@property (nonatomic) BOOL editor;
@property (nonatomic, copy) NSString *cacheKey;
@property (nonatomic, copy) SGSponsorBlockReply reply;
@property (nonatomic, strong) NSMutableData *body;
@property (nonatomic) NSInteger status;
@end

@implementation SGSponsorBlockTransfer
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
    didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    self.status = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
    completion(response.expectedContentLength > (int64_t)kMaximumResponseBytes ? NSURLSessionResponseCancel : NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (data.length > kMaximumResponseBytes - self.body.length) { [task cancel]; return; }
    [self.body appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    NSArray *segments = error ? nil : SGSponsorBlockParse(self.body, self.status, self.episodeID, self.server, self.editor);
    if (segments && self.cacheKey) {
        // Never persist unrelated episodes sharing the request's hash prefix.
        NSMutableArray *rows = [NSMutableArray array];
        for (SGSponsorBlockSegment *s in segments) {
            [rows addObject:@{@"segment": @[@(s.start), @(s.end)], @"category": s.category,
                              @"actionType": s.actionType, @"UUID": s.uuid}];
        }
        NSData *data = rows.count ? [NSJSONSerialization dataWithJSONObject:@[@{@"videoID": self.episodeID, @"segments": rows}]
                                                                    options:0 error:nil] : nil;
        SGCatalogSave(self.cacheKey, data);
    }
    SGSponsorBlockReply reply = self.reply;
    self.reply = nil;
    dispatch_async(dispatch_get_main_queue(), ^{ reply(segments); });
    [session finishTasksAndInvalidate];
}
@end

void SGSponsorBlockFetchSegments(NSString *episodeID, NSSet<NSString *> *categories, BOOL editor, SGSponsorBlockReply reply) {
    NSString *server = SGSponsorBlockServer();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSURLRequest *request = SGSponsorBlockRequest(episodeID, categories, server, editor);
        if (!request) { dispatch_async(dispatch_get_main_queue(), ^{ reply(@[]); }); return; }
        NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.HTTPCookieStorage = nil;
        config.URLCredentialStorage = nil;
        config.URLCache = nil;
        config.timeoutIntervalForRequest = config.timeoutIntervalForResource = request.timeoutInterval;
        SGSponsorBlockTransfer *transfer = [SGSponsorBlockTransfer new];
        transfer.server = server; transfer.editor = editor;
        if (!editor) transfer.cacheKey = savedKey(server, episodeID, categories);
        transfer.episodeID = episodeID; transfer.reply = reply; transfer.body = [NSMutableData data];
        NSURLSession *session = [NSURLSession sessionWithConfiguration:config delegate:transfer delegateQueue:nil];
        [[session dataTaskWithRequest:request] resume];
    });
}
