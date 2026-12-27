#import <UIKit/UIKit.h>
#import "../harness-wait.h"

__attribute__((objc_runtime_name("NowPlaying_ViewPageImpl.NowPlayingOverlayContainer")))
@interface PlayerOverlay : UIViewController @end
@implementation PlayerOverlay @end

__attribute__((objc_runtime_name("TrackCredits_CreditsPageImpl.CreditsViewController")))
@interface Credits : UIViewController @end
@implementation Credits @end

__attribute__((objc_runtime_name("NavigationUI_SheetImpl.ContainerViewController")))
@interface Sheet : UIViewController @end
@implementation Sheet @end

@interface SPTUBINavigationReason : NSObject @end
@implementation SPTUBINavigationReason
- (instancetype)initWithSourceApplication:(id)source interactionID:(id)interaction { return [super init]; }
@end

@interface SPTLinkDispatcherImplementation : NSObject @end
@implementation SPTLinkDispatcherImplementation
- (void)setMainUILoaded:(BOOL)loaded {}
- (void)navigateToURI:(NSURL *)uri options:(long long)options reason:(id)reason
    completionHandler:(dispatch_block_t)completion resultHandler:(void (^)(NSURL *, long long, id))result {
    if (result) result(uri, options, reason);
    if (completion) completion();
}
@end

static void presentSheet(UIViewController *owner, UIViewController *content, void (^ready)(Sheet *)) {
    Sheet *sheet = [Sheet new];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    [sheet addChildViewController:content];
    content.view.frame = sheet.view.bounds;
    content.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [sheet.view addSubview:content.view];
    [content didMoveToParentViewController:sheet];
    [owner presentViewController:sheet animated:NO completion:^{ ready(sheet); }];
}

static void checkUnchanged(SPTLinkDispatcherImplementation *dispatcher, Sheet *sheet, NSURL *uri, long long options) {
    __block BOOL routed = NO;
    [dispatcher navigateToURI:uri options:options reason:[SPTUBINavigationReason new]
            completionHandler:nil resultHandler:^(NSURL *url, long long received, id reason) {
                routed = received == options;
            }];
    HARNESS_CHECK(routed && sheet.presentingViewController && !sheet.isBeingDismissed);
}

void SGCheckCredits(UIViewController *root) {
    SPTLinkDispatcherImplementation *dispatcher = [SPTLinkDispatcherImplementation new];
    SPTUBINavigationReason *reason = [SPTUBINavigationReason new];
    NSURL *artist = [NSURL URLWithString:@"spotify:artist:0000000000000000000001"];
    presentSheet(root, [Credits new], ^(Sheet *standalone) {
        checkUnchanged(dispatcher, standalone, artist, 5);
        [root dismissViewControllerAnimated:NO completion:^{
            PlayerOverlay *player = [PlayerOverlay new];
            player.modalPresentationStyle = UIModalPresentationOverFullScreen;
            [root presentViewController:player animated:NO completion:^{
                presentSheet(player, [UIViewController new], ^(Sheet *other) {
                    checkUnchanged(dispatcher, other, artist, 5);
                    [player dismissViewControllerAnimated:NO completion:^{
                        presentSheet(player, [Credits new], ^(Sheet *credits) {
                            checkUnchanged(dispatcher, credits, [NSURL URLWithString:@"spotify:album:0000000000000000000002"], 5);
                            checkUnchanged(dispatcher, credits, artist, 1);
                            __block BOOL routed = NO, completed = NO;
                            [dispatcher navigateToURI:artist options:5 reason:reason completionHandler:^{
                                completed = YES;
                            } resultHandler:^(NSURL *uri, long long options, id received) {
                                HARNESS_CHECK(player.presentedViewController == credits && !credits.isBeingDismissed);
                                HARNESS_CHECK(root.presentedViewController == player && !player.isBeingDismissed);
                                HARNESS_CHECK([uri isEqual:artist] && options == 2 && received == reason);
                                routed = YES;
                            }];
                            HARNESS_CHECK(routed && completed);
                            puts("[harness] PASS credits artist dispatch");
                            exit(0);
                        });
                    }];
                });
            }];
        }];
    });
}
