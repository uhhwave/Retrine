#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Redesigned/Kit/SGROrientation.h"
#import "Shared/Player/PlayerEvents.h"

@interface HarnessPhone : NSObject
+ (instancetype)currentDevice;
@property(nonatomic, readonly) UIUserInterfaceIdiom userInterfaceIdiom;
@end
@implementation HarnessPhone
+ (instancetype)currentDevice { return [self new]; }
- (UIUserInterfaceIdiom)userInterfaceIdiom { return UIUserInterfaceIdiomPhone; }
@end

#define UIDevice HarnessPhone
#import "Redesigned/Kit/SGRSideways.m"
#undef UIDevice

@implementation SGPage @end
NSString *const SGPlayerTransitionNotification = @"player";
NSString *const SGPlayerTransitionEndedNotification = @"playerEnded";
static BOOL playerOpen;
BOOL SGPlayerIsOpen(void) { return playerOpen; }
BOOL SGRIsLandscapePlayer(UIWindow *window) { return NO; }
void SGRTabBarTurned(void) {}

@interface ClientChromeViewController : UIViewController @end
@implementation ClientChromeViewController @end

__attribute__((objc_runtime_name("ContainerUI_RootUIInternalImpl.RootViewController")))
@interface HarnessRoot : UIViewController
@property(nonatomic, strong) UIViewController *overlay;
@end
@implementation HarnessRoot
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
- (UIViewController *)presentedViewController { return self.overlay; }
@end

@interface LandscapePage : UIView @end
@implementation LandscapePage
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsMake(0, 59, 21, 59); }
@end

static void checkPlayerPlacement(HarnessRoot *root) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    __weak UIView *detached;
    @autoreleasepool {
        detached = root.view;
        playerOpen = YES;
        [center postNotificationName:SGPlayerTransitionEndedNotification object:nil];
        root.view = nil;
    }
    HARNESS_CHECK(!detached);
    playerOpen = NO;
    [center postNotificationName:SGPlayerTransitionEndedNotification object:nil];

    root.view.frame = CGRectMake(0, 0, 390, 844);
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:root.view.bounds];
    list.contentSize = CGSizeMake(390, 1600);
    [root.view addSubview:list];
    for (NSNumber *animated in @[@NO, @YES]) {
        list.contentOffset = CGPointMake(0, 240);
        playerOpen = YES;
        if (animated.boolValue) [center postNotificationName:SGPlayerTransitionNotification object:nil];
        [center postNotificationName:SGPlayerTransitionEndedNotification object:nil];
        [root viewWillTransitionToSize:CGSizeMake(844, 390) withTransitionCoordinator:root.transitionCoordinator];
        list.contentOffset = CGPointZero;
        playerOpen = NO;
        if (animated.boolValue) {
            [center postNotificationName:SGPlayerTransitionNotification object:nil];
            HARNESS_CHECK(list.contentOffset.y == 240);
        }
        [center postNotificationName:SGPlayerTransitionEndedNotification object:nil];
        HARNESS_CHECK(list.contentOffset.y == 240);
        list.contentOffset = CGPointMake(0, 80);
        [root viewWillTransitionToSize:CGSizeMake(844, 390) withTransitionCoordinator:root.transitionCoordinator];
        SGRAppPlaceUnderPlayer();
        HARNESS_CHECK(list.contentOffset.y == 80);
    }
    puts("PASS Landscape app: detached root released, animated and immediate close retire placement");
}

void checkRotation(void) {
    HarnessRoot *root = [HarnessRoot new];
    HARNESS_CHECK(root.supportedInterfaceOrientations == UIInterfaceOrientationMaskPortrait);
    [root addChildViewController:[ClientChromeViewController new]];
    if (![NSProcessInfo.processInfo.arguments containsObject:@"-spotifyglass.redesign.landscape"]) {
        HARNESS_CHECK(root.supportedInterfaceOrientations == UIInterfaceOrientationMaskPortrait);
        puts("PASS Landscape app: default keeps the root upright");
        return;
    }
    HARNESS_CHECK(root.supportedInterfaceOrientations == UIInterfaceOrientationMaskAllButUpsideDown);
    root.overlay = [UIViewController new];
    HARNESS_CHECK(root.supportedInterfaceOrientations == UIInterfaceOrientationMaskPortrait);
    root.overlay = nil;
    HARNESS_CHECK(root.supportedInterfaceOrientations == UIInterfaceOrientationMaskAllButUpsideDown);
    puts("PASS Landscape app: sign-in, signed in, blocked screen and dismissal");
    checkPlayerPlacement(root);

    LandscapePage *page = [[LandscapePage alloc] initWithFrame:CGRectMake(0, 0, 844, 390)];
    page.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    CGRect cover = SGRSidewaysCoverIn(page);
    HARNESS_CHECK(CGRectGetMinX(cover) == 102 && CGRectGetMinY(cover) == 24);
    HARNESS_CHECK(cover.size.width > 0 && cover.size.width == cover.size.height);
    SGRHeaderInfo *info = [[SGRHeaderInfo alloc] initWithFrame:SGRSidewaysHeaderIn(page).text];
    [page addSubview:info];
    info.leading = YES;
    [info showTitle:@"Playlist" creator:nil length:@"8 songs" about:nil];
    [info layoutIfNeeded];
    UILabel *title = nil;
    for (UILabel *label in info.subviews)
        if ([label isKindOfClass:UILabel.class] && [label.text isEqual:@"Playlist"]) title = label;
    HARNESS_CHECK(title && !title.hidden && title.textAlignment == NSTextAlignmentLeft);
    CGRect line = [title convertRect:title.bounds toView:page];
    HARNESS_CHECK(CGRectGetMinX(line) == CGRectGetMaxX(cover) + 28 && CGRectGetMaxX(line) == 742);
    HARNESS_CHECK(CGRectGetMinY(line) >= CGRectGetMinY(cover) && CGRectGetMaxY(line) <= CGRectGetMaxY(cover));
    puts("PASS Landscape app: sideways title beside square, clear of both corners");
}
