#import <UIKit/UIKit.h>
#import "Core/SGGlass.h"
#import "Core/SGUIMode.h"
#import "../harness-fail.h"

__attribute__((objc_runtime_name("Artist_ArtistAttributionPageImpl.ArtistAttributionBottomSheetViewController")))
@interface AttributionPage : UIViewController @end
@implementation AttributionPage @end

__attribute__((objc_runtime_name("Tome_PageLoaderViewImpl.SpinnerLoadingView")))
@interface AttributionSpinner : UIViewController @end
@implementation AttributionSpinner @end

@interface AttributionHost : UIViewController
@property(nonatomic, strong) NSURL *URI;
@end
@implementation AttributionHost @end

__attribute__((objc_runtime_name("NavigationUI_SheetImpl.ContainerViewController")))
@interface AttributionContainer : UIViewController
@property(nonatomic) BOOL dismissing;
@property(nonatomic) BOOL presented;
@property(nonatomic, strong) UIView *containerView;
@property(nonatomic) BOOL animatingChanges;
@property(nonatomic) CGFloat detentHeight;
@property(nonatomic) BOOL animatedResize;
@end

@implementation AttributionContainer
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.bounds = CGRectZero;
    self.view.accessibilityIdentifier = @"sheet-view";
    self.view.backgroundColor = UIColor.whiteColor;
}
- (UISheetPresentationController *)sheetPresentationController { return (id)self; }
- (void)animateChanges:(void (^)(void))changes {
    self.animatingChanges = YES;
    changes();
    self.animatingChanges = NO;
}
- (void)preferredContentSizeDidChangeForChildContentContainer:(id<UIContentContainer>)child {
    self.detentHeight = child.preferredContentSize.height;
    self.animatedResize = self.animatingChanges;
}
- (BOOL)isBeingPresented { return !self.presented && !self.dismissing; }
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
    AttributionHost *page = [AttributionHost new];
    page.URI = [NSURL URLWithString:@"spotify:artist-attribution:track:one"];
    [sheet addChildViewController:page];
    UIViewController *loading = [UIViewController new];
    [page addChildViewController:loading];
    AttributionSpinner *spinner = [AttributionSpinner new];
    [loading addChildViewController:spinner];
    [sheet loadViewIfNeeded];
    HARNESS_CHECK(CGColorGetAlpha(sheet.view.backgroundColor.CGColor) == 1 &&
                  ![sheet.view.backgroundColor isEqual:UIColor.whiteColor]);
    HARNESS_CHECK(page.preferredContentSize.height == 144);
    sheet.view.frame = card.bounds;
    [card addSubview:sheet.view];
    [sheet.view addSubview:page.view];
    [page didMoveToParentViewController:sheet];
    [page.view addSubview:loading.view];
    [loading didMoveToParentViewController:page];
    page.preferredContentSize = CGSizeMake(0, 358);
    [sheet preferredContentSizeDidChangeForChildContentContainer:page];
    HARNESS_CHECK(sheet.detentHeight == 144);
    [spinner removeFromParentViewController];
    AttributionPage *artist = [AttributionPage new];
    [loading addChildViewController:artist];
    [loading.view addSubview:artist.view];
    [artist didMoveToParentViewController:loading];
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0;
    fade.toValue = @1;
    fade.duration = 0.3;
    [artist.view.layer addAnimation:fade forKey:@"fadeIn"];
    UIView *rows = [UIView new];
    rows.accessibilityIdentifier = @"Encore.StackView";
    [artist.view addSubview:rows];
    page.preferredContentSize = CGSizeMake(0, 16);
    [sheet preferredContentSizeDidChangeForChildContentContainer:page];
    HARNESS_CHECK(sheet.detentHeight == 144);
    rows.frame = CGRectMake(0, 0, 390, 128);
    page.preferredContentSize = CGSizeMake(0, 144);
    [sheet preferredContentSizeDidChangeForChildContentContainer:page];
    HARNESS_CHECK(sheet.detentHeight == 144 && !sheet.animatedResize);
    loading.view.alpha = 0.25;
    artist.view.alpha = 0.5;
    [artist viewDidLayoutSubviews];
    HARNESS_CHECK(![artist.view.layer animationForKey:@"fadeIn"]);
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
    sheet.presented = YES;
    rows.frame = CGRectMake(0, 0, 390, 192);
    page.preferredContentSize = CGSizeMake(0, 208);
    [sheet preferredContentSizeDidChangeForChildContentContainer:page];
    HARNESS_CHECK(sheet.detentHeight == 208 && sheet.animatedResize);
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
    AttributionContainer *other = [AttributionContainer new];
    AttributionHost *page = [AttributionHost new];
    page.URI = [NSURL URLWithString:@"spotify:album:one"];
    [other addChildViewController:page];
    HARNESS_CHECK([other.view.backgroundColor isEqual:UIColor.whiteColor]);
    page.preferredContentSize = CGSizeMake(0, 240);
    [other preferredContentSizeDidChangeForChildContentContainer:page];
    HARNESS_CHECK(other.detentHeight == 240 && !other.animatedResize);
}
