#import "Diagnostics/SGDriverCommand.h"
#import "Core/SGLog.h"
#import "../harness-fail.h"
#import <stdatomic.h>
#import "run-main.inc"

// Exercise the driver's command classification with its real log ring, without UIKit or a phone.
int main(void) {
    @autoreleasepool {
        NSDictionary *discovery = @{@"key": @"spotifyglass.driver.token"};
        for (NSString *parameter in @[@"value", @"text", @"remove"]) {
            // Even an empty text or a zero-valued remove parameter is a mutation.
            HARNESS_CHECK(!SGDriverCommandIsReadOnly(@"pref", @{@"key": @"spotifyglass.test", parameter: @""}));
        }
        HARNESS_CHECK(!SGDriverCommandIsReadOnly(@"tap", @{}));
        HARNESS_CHECK(SGDriverCommandIsReadOnly(@"mv.pip", @{@"arg": @"state"}));
        for (NSString *action in @[@"pause", @"play", @"skip", @"restore", @"close"])
            HARNESS_CHECK(!SGDriverCommandIsReadOnly(@"mv.pip", @{@"arg": action}));
        for (NSString *command in @[@"find", @"state", @"screenshot", @"log", @"wait", @"pip.frame", @"mv.pip"])
            HARNESS_CHECK(SGDriverCommandIsReadOnly(command, @{}));

        uint64_t actionSeq = 0;
        SGLogRemember(@"before action");
        NSArray *commands = @[@"pref", @"tap", @"pref", @"wait"];
        for (NSString *command in commands) {
            NSDictionary *params = [command isEqualToString:@"pref"] ? discovery : @{};
            if (!SGDriverCommandIsReadOnly(command, params)) actionSeq = SGLogLastSeq();
            if ([command isEqualToString:@"tap"]) SGLogRemember(@"action completed");
            if ([command isEqualToString:@"wait"]) {
                NSArray *lines = SGLogRecent(actionSeq);
                HARNESS_CHECK(lines.count == 1);
                HARNESS_CHECK([lines[0][@"text"] isEqualToString:@"action completed"]);
            }
        }
        __block BOOL ran = NO;
        dispatch_semaphore_t expired = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            HARNESS_CHECK(!SGRunOnMain(0, ^{ ran = YES; }));
            dispatch_semaphore_signal(expired);
        });
        HARNESS_CHECK(dispatch_semaphore_wait(expired, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(!ran);
            NSLog(@"driver command checks passed");
            exit(0);
        });
    }
    dispatch_main();
}
