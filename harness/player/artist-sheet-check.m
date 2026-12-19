#import <UIKit/UIKit.h>
#import "Core/SGGlass.h"
#import "Core/SGUIMode.h"
#import "../harness-fail.h"

__attribute__((objc_runtime_name("Artist_ArtistAttributionPageImpl.ArtistAttributionBottomSheetViewController")))
@interface AttributionPage : UIViewController @end
@implementation AttributionPage @end

__attribute__((objc_runtime_name("NavigationUI_SheetImpl.ContainerViewController")))
@interface AttributionContainer : UIViewController
@property(nonatomic) BOOL dismissing;
@property(nonatomic, strong) UIView *containerView;
@end

@implementation AttributionContainer
- (BOOL)isBeingPresented { return !self.dismissing; }
- (BOOL)isBeingDismissed { return self.dismissing; }
- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator { return (id)self; }
- (UIViewController *)viewControllerForKey:(UITransitionContextViewControllerKey)key {
    return [key isEqual:UITransitionContextFromViewControllerKey] ? self : nil;
}
- (BOOL)animateAlongsideTransition:(void (^)(id))animate completion:(void (^)(id))completion {
    animate(self);
    return YES;
}
@end

static BOOL legacySheet;
BOOL SGRHarnessSheetRedesignAvailable(void) { return !legacySheet; }

static void checkAttributionSheet(void) {
    AttributionContainer *sheet = [AttributionContainer new];
    sheet.containerView = [[UIView alloc] initWithFrame:CGRectMake(0,0,390,844)];
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0,642,390,202)];
    [sheet.containerView addSubview:card];
    sheet.view.frame = card.bounds;
    sheet.view.accessibilityIdentifier = @"sheet-view";
    [card addSubview:sheet.view];
    UIViewController *loading = [UIViewController new];
    [sheet addChildViewController:loading];
    [sheet.view addSubview:loading.view];
    [loading didMoveToParentViewController:sheet];
    AttributionPage *artist = [AttributionPage new];
    [loading addChildViewController:artist];
    [loading.view addSubview:artist.view];
    [artist didMoveToParentViewController:loading];
    loading.view.alpha = 0.25;
    artist.view.alpha = 0.5;
    [artist viewDidLayoutSubviews];
    HARNESS_CHECK(loading.view.alpha == 1 && artist.view.alpha == 1);
    if (legacySheet) {
        UIView *plate = sheet.view.subviews.firstObject;
        HARNESS_CHECK([plate isKindOfClass:NSClassFromString(@"SGRSurfacePlate")] &&
                      !plate.hidden && plate.alpha == 1 && CGRectEqualToRect(plate.frame, sheet.view.bounds));
        [plate layoutIfNeeded];
        UIView *pane = plate.subviews.firstObject;
        HARNESS_CHECK(SGIsGlassSurface(pane) && !pane.hidden && pane.alpha == 1 &&
                      CGRectEqualToRect(pane.frame, plate.bounds));
        HARNESS_CHECK([sheet.view.backgroundColor isEqual:UIColor.clearColor] &&
                      [plate.backgroundColor isEqual:UIColor.clearColor]);
    } else {
        UITraitCollection *dark = [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark];
        UIColor *backing = [UIColor.secondarySystemBackgroundColor resolvedColorWithTraitCollection:dark];
        HARNESS_CHECK([sheet.view.backgroundColor isEqual:backing] && CGColorGetAlpha(sheet.view.backgroundColor.CGColor) == 1);
    }
    sheet.dismissing = YES;
    card.frame = CGRectMake(8,836,374,194);
    [artist viewWillDisappear:YES];
    HARNESS_CHECK(CGRectGetMinY(card.frame) == CGRectGetMaxY(sheet.containerView.bounds));
}

void SGRHarnessCheckAttributionSheet(void) {
    HARNESS_CHECK(SGRedesignedUI() && !UIAccessibilityIsReduceTransparencyEnabled());
    checkAttributionSheet();
    legacySheet = YES;
    checkAttributionSheet();
    legacySheet = NO;
}
