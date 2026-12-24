#import <UIKit/UIKit.h>
#import "Core/SGGlass.h"
#import "Core/SGUIMode.h"
#import "../harness-fail.h"
#import "../harness-wait.h"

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
@property(nonatomic) BOOL realSheet, popover, interactive, cancelled;
@property(nonatomic) NSUInteger depth, invalidations, animations;
@property(nonatomic, copy) void (^alongside)(id);
@property(nonatomic, copy) void (^completion)(id);
@property(nonatomic) CGFloat detentHeight;
@property(nonatomic) BOOL animatedResize;
@end

@implementation AttributionContainer
- (void)viewDidLoad {
    [super viewDidLoad];
    if (!self.realSheet) self.view.bounds = CGRectZero;
    self.view.accessibilityIdentifier = @"sheet-view";
    self.view.backgroundColor = UIColor.whiteColor;
}
- (UISheetPresentationController *)sheetPresentationController {
    if (self.realSheet) return super.sheetPresentationController;
    return self.popover ? nil : (id)self;
}
- (void)animateChanges:(void (^)(void))changes {
    self.animations++;
    self.depth++;
    HARNESS_CHECK(self.depth == 1);
    changes();
    self.depth--;
}
- (void)invalidateDetents {
    self.invalidations++;
    self.animatedResize = self.depth == 1;
}
- (void)preferredContentSizeDidChangeForChildContentContainer:(id<UIContentContainer>)child {
    if (!self.sheetPresentationController) {
        self.preferredContentSize = child.preferredContentSize;
        return;
    }
    self.detentHeight = child.preferredContentSize.height;
    [self.sheetPresentationController invalidateDetents];
}
- (BOOL)isBeingPresented { return self.realSheet ? super.isBeingPresented : !self.presented && !self.dismissing; }
- (BOOL)isBeingDismissed { return self.realSheet ? super.isBeingDismissed : self.dismissing; }
- (BOOL)initiallyInteractive { return self.interactive; }
- (BOOL)isInteractive { return self.interactive; }
- (BOOL)isCancelled { return self.cancelled; }
- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator {
    return self.realSheet ? super.transitionCoordinator : (self.dismissing || self.interactive ? (id)self : nil);
}
- (UIViewController *)viewControllerForKey:(UITransitionContextViewControllerKey)key {
    return [key isEqual:UITransitionContextFromViewControllerKey] ? self : nil;
}
- (BOOL)animateAlongsideTransition:(void (^)(id))animate completion:(void (^)(id))completion {
    HARNESS_CHECK(!self.completion);
    self.alongside = animate;
    self.completion = completion;
    return YES;
}
- (void)finishCancelled:(BOOL)cancelled {
    self.cancelled = cancelled;
    self.interactive = NO;
    self.dismissing = NO;
    HARNESS_CHECK(self.completion);
    self.completion(self);
    self.alongside = nil;
    self.completion = nil;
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
    HARNESS_CHECK(sheet.detentHeight == 144);
    rows.frame = CGRectMake(0, 0, 390, 128);
    page.preferredContentSize = CGSizeMake(0, 144);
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
    NSUInteger initial = sheet.invalidations;
    HARNESS_CHECK(initial == 2 && !sheet.animations);
    rows.frame = CGRectMake(0, 0, 390, 192);
    page.preferredContentSize = CGSizeMake(0, 208);
    HARNESS_CHECK(sheet.detentHeight == 208 && sheet.animatedResize);
    HARNESS_CHECK(sheet.invalidations == initial + 1 && sheet.animations == 1 && !sheet.depth);
    sheet.interactive = YES;
    CGPoint center = card.center;
    sheet.dismissing = YES;
    [artist viewWillDisappear:YES];
    card.frame = CGRectMake(8,836,374,194);
    HARNESS_CHECK(sheet.alongside);
    sheet.alongside(sheet);
    HARNESS_CHECK(CGRectGetMinY(card.frame) == 844);
    rows.frame = CGRectZero;
    page.preferredContentSize = CGSizeMake(0, 16);
    HARNESS_CHECK(sheet.invalidations == initial + 1);
    [sheet finishCancelled:YES];
    HARNESS_CHECK(CGPointEqualToPoint(center, card.center) && page.preferredContentSize.height == 208);
    HARNESS_CHECK(sheet.detentHeight == 208 && sheet.invalidations == initial + 2 && sheet.animations == 1);
    rows.frame = CGRectMake(0, 0, 390, 192);
    sheet.interactive = YES;
    page.preferredContentSize = CGSizeMake(0, 248);
    sheet.dismissing = YES;
    [artist viewWillDisappear:YES];
    card.frame = CGRectMake(8,836,374,194);
    HARNESS_CHECK(sheet.alongside);
    sheet.alongside(sheet);
    HARNESS_CHECK(CGRectGetMinY(card.frame) == 844);
    page.preferredContentSize = CGSizeMake(0, 280);
    rows.frame = CGRectZero;
    page.preferredContentSize = CGSizeMake(0, 16);
    HARNESS_CHECK(sheet.invalidations == initial + 2 && sheet.animations == 1);
    [sheet finishCancelled:YES];
    HARNESS_CHECK(CGPointEqualToPoint(center, card.center) && page.preferredContentSize.height == 280);
    HARNESS_CHECK(sheet.detentHeight == 280 && sheet.invalidations == initial + 3 && sheet.animations == 1);
    rows.frame = CGRectMake(0, 0, 390, 224);
    sheet.popover = YES;
    page.preferredContentSize = CGSizeMake(350, 240);
    HARNESS_CHECK(CGSizeEqualToSize(sheet.preferredContentSize, CGSizeMake(350,240)) && sheet.invalidations == initial + 3);
    sheet.popover = NO;
    sheet.dismissing = YES;
    [artist viewWillDisappear:YES];
    page.preferredContentSize = CGSizeMake(0, 320);
    card.frame = CGRectMake(8,836,374,194);
    HARNESS_CHECK(sheet.alongside);
    sheet.alongside(sheet);
    [sheet finishCancelled:NO];
    HARNESS_CHECK(CGRectGetMinY(card.frame) == CGRectGetMaxY(sheet.containerView.bounds));
    HARNESS_CHECK(sheet.invalidations == initial + 3 && sheet.animations == 1);
}

void SGRHarnessCheckAttributionSheet(UIViewController *root, dispatch_block_t done) {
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
    HARNESS_CHECK(other.detentHeight == 240 && !other.animatedResize);

    AttributionContainer *sheet = [AttributionContainer new];
    sheet.realSheet = YES;
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    AttributionHost *host = [AttributionHost new];
    host.URI = [NSURL URLWithString:@"spotify:artist-attribution:track:two"];
    host.preferredContentSize = CGSizeMake(0, 160);
    [sheet addChildViewController:host];
    [sheet.view addSubview:host.view];
    [host didMoveToParentViewController:sheet];
    UISheetPresentationController *presentation = sheet.sheetPresentationController;
    HARNESS_CHECK([presentation isKindOfClass:UISheetPresentationController.class]);
    presentation.detents = @[[UISheetPresentationControllerDetent customDetentWithIdentifier:@"rows"
        resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
            return host.preferredContentSize.height;
        }]];
    [root presentViewController:sheet animated:NO completion:^{
        CGFloat start = CGRectGetHeight(sheet.view.bounds);
        HARNESS_CHECK(start >= 160 && sheet.view.window);
        host.preferredContentSize = CGSizeMake(0, 288);
        HarnessWhen(@"artist sheet grows with its content", ^BOOL {
            return CGRectGetHeight(sheet.view.bounds) >= start + 127;
        }, ^{
            HARNESS_CHECK(sheet.detentHeight == 288);
            [sheet dismissViewControllerAnimated:NO completion:done];
        });
    }];
}
