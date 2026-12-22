#import "../harness-fail.h"
#import "../../extension/OpenInRetrine/OpenInRetrine.m"

@interface Provider : NSItemProvider
@property(nonatomic, strong) id result;
@end

@implementation Provider
- (BOOL)hasItemConformingToTypeIdentifier:(NSString *)type {
    return [type isEqual:UTTypePlainText.identifier];
}
- (void)loadItemForTypeIdentifier:(NSString *)type options:(NSDictionary *)options
                completionHandler:(NSItemProviderCompletionHandler)completion {
    HARNESS_CHECK(!NSThread.isMainThread);
    completion(self.result, nil);
}
@end

@interface Probe : OIRViewController
@property(nonatomic) BOOL finished;
@property(nonatomic, strong) NSURL *handoff;
@end

@implementation Probe
- (void)openURL:(NSURL *)url {
    HARNESS_CHECK(NSThread.isMainThread && !self.finished);
    self.handoff = url;
    self.finished = YES;
}
- (void)fail:(NSString *)message {
    [self openURL:nil];
}
@end

static void check(NSArray *results, BOOL accepted) {
    Probe *probe = [Probe new];
    NSExtensionItem *item = [NSExtensionItem new];
    NSMutableArray *providers = [NSMutableArray array];
    for (id result in results) {
        Provider *provider = [Provider new];
        provider.result = result;
        [providers addObject:provider];
    }
    item.attachments = providers;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [probe findLink:@[item]];
    });
    while (!probe.finished)
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:NSDate.distantFuture];
    HARNESS_CHECK(accepted ? [probe.handoff.absoluteString isEqual:@"retrine:album:4yP0hdKOZPNshxUOjY0cZj"]
                           : probe.handoff == nil);
}

int main(void) {
    @autoreleasepool {
        NSString *uri = @"spotify:album:4yP0hdKOZPNshxUOjY0cZj";
        NSString *text = [@"추천: " stringByAppendingString:uri];
        NSData *valid = [text dataUsingEncoding:NSUTF8StringEncoding];
        check(@[[NSURL URLWithString:uri]], YES);
        check(@[text], YES);
        check(@[valid], YES);
        NSMutableData *invalid = [valid mutableCopy];
        [invalid appendBytes:" \xff" length:2];
        check(@[invalid], NO);
        NSMutableData *limit = [[uri stringByPaddingToLength:SGMaximumSharedTextBytes
            withString:@" " startingAtIndex:0] dataUsingEncoding:NSUTF8StringEncoding].mutableCopy;
        check(@[limit], YES);
        [limit appendBytes:" " length:1];
        check(@[limit], NO);
        check(@[[@"spotify:internal:startgroupsession" dataUsingEncoding:NSUTF8StringEncoding]], NO);
        check(@[invalid, valid], YES);
        puts("OpenInRetrine: 8 provider cases passed");
    }
}
