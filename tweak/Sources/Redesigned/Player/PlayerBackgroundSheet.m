#import "PlayerBackgroundSheet.h"
#import "Player.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Redesigned/Kit/SGROrientation.h"
#import "Redesigned/Lyrics/LyricsLook.h"

@interface SGRBackgroundPage : SGModPage
@property (nonatomic, strong) UISegmentedControl *tabs;
@end

static UISlider *trackingSlider(UIView *view) {
    if ([view isKindOfClass:UISlider.class] && ((UISlider *)view).tracking) return (UISlider *)view;
    for (UIView *child in view.subviews) {
        UISlider *slider = trackingSlider(child);
        if (slider) return slider;
    }
    return nil;
}

static const CGFloat kTabHeaderHorizontalMarginPt = 16.0;
static const CGFloat kTabHeaderTopPaddingPt = 8.0;
static const CGFloat kTabHeaderBottomPaddingPt = 8.0;

@implementation SGRBackgroundPage {
    UIView *_tabHeader;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    if (@available(iOS 26.0, *)) self.tableView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    self.tabs = [[UISegmentedControl alloc] initWithItems:@[
        SGL(@"settings.player.customize.tab.artwork", @"Artwork"),
        SGL(@"settings.player.customize.tab.lyrics", @"Lyrics"),
        SGL(@"settings.player.customize.tab.controls", @"Controls"),
    ]];
    self.tabs.selectedSegmentIndex = 0;
    [self.tabs addTarget:self action:@selector(tabChanged) forControlEvents:UIControlEventValueChanged];
    _tabHeader = [UIView new];
    [_tabHeader addSubview:self.tabs];
    [self layoutTabHeader];
}

- (void)layoutTabHeader {
    if (!_tabHeader || !self.tabs) return;
    CGFloat width = CGRectGetWidth(self.tableView.bounds);
    CGFloat tabWidth = MAX(width - kTabHeaderHorizontalMarginPt * 2, 0);
    CGFloat tabHeight = ceil([self.tabs sizeThatFits:CGSizeMake(tabWidth, CGFLOAT_MAX)].height);
    CGSize targetSize = CGSizeMake(width, kTabHeaderTopPaddingPt + tabHeight + kTabHeaderBottomPaddingPt);
    self.tabs.frame = CGRectMake(kTabHeaderHorizontalMarginPt, kTabHeaderTopPaddingPt, tabWidth, tabHeight);
    if (self.tableView.tableHeaderView == _tabHeader && CGSizeEqualToSize(_tabHeader.frame.size, targetSize)) return;
    _tabHeader.frame = (CGRect){CGPointZero, targetSize};
    self.tableView.tableHeaderView = _tabHeader;
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    [self layoutTabHeader];
}

- (void)updateIntro:(NSString *)intro sections:(NSArray<SGModSection *> *)sections {
    [super updateIntro:intro sections:sections];
    if (self.isViewLoaded && _tabHeader) [self layoutTabHeader];
}

- (void)tabChanged {
    __weak SGModPage *weakSelf = self;
    [self updateIntro:nil sections:SGRPlayerCustomizeSectionsForTab(self.tabs.selectedSegmentIndex, ^SGModPage *{ return weakSelf; })];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[SGRVisualiserStyleDidChangeNotification, SGRLyricsLookDidChangeNotification, SGRLyricsStyleDidChangeNotification]) {
        [center removeObserver:self name:name object:nil];
        [center addObserver:self selector:@selector(tick) name:name object:nil];
    }
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[SGRVisualiserStyleDidChangeNotification, SGRLyricsLookDidChangeNotification, SGRLyricsStyleDidChangeNotification]) {
        [center removeObserver:self name:name object:nil];
    }
}
- (void)tick {
    if (!trackingSlider(self.tableView)) [super tick];
}
- (BOOL)accessibilityPerformEscape {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
    return YES;
}
@end

static __weak UINavigationController *sg_sheet;

@interface SGRBackgroundNavigation : UINavigationController <UISheetPresentationControllerDelegate, UIPopoverPresentationControllerDelegate>
@end
@implementation SGRBackgroundNavigation {
    UIControl *_shield;
}
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller {
    return UIModalPresentationNone;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    UIView *container = self.presentationController.containerView;
    if (self.popoverPresentationController || _shield || !container) return;
    // The undimmed sheet must not pass a pull through to the player.
    _shield = [[UIControl alloc] initWithFrame:container.bounds];
    _shield.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_shield addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [container insertSubview:_shield atIndex:0];
}
- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if (sg_sheet == self) sg_sheet = nil;
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed && sg_sheet == self) sg_sheet = nil;
}
@end

static UIViewController *owner(UIView *source) {
    UIResponder *responder = source;
    while (responder && ![responder isKindOfClass:UIViewController.class]) responder = responder.nextResponder;
    return (UIViewController *)responder;
}

static UIViewController *presenter(UIView *source) {
    UIViewController *host = nil;
    for (UIViewController *candidate = source.window.rootViewController; candidate; candidate = candidate.presentedViewController)
        if ([source isDescendantOfView:candidate.viewIfLoaded]) host = candidate;
    return host;
}

dispatch_block_t SGRPlayerBackgroundPresentation(UIView *anchor, BOOL (^isCurrent)(UIView *)) {
    __weak UIView *source = anchor;
    __weak UIWindow *window = anchor.window;
    __weak UIViewController *player = owner(anchor), *original = presenter(anchor);
    return ^{
        if (sg_sheet || !window || !player || !original) return;
        __block __weak SGModPage *weakPage;
        SGRBackgroundPage *page = [[SGRBackgroundPage alloc] initWithTitle:SGL(@"settings.player.customize", @"Customize Player")
            intro:nil sections:SGRPlayerSheetSections(^SGModPage *{ return weakPage; }) footer:nil];
        weakPage = page;
        SGRBackgroundNavigation *nav = [[SGRBackgroundNavigation alloc] initWithRootViewController:page];
        __weak SGRBackgroundNavigation *weakNav = nav;
        page.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
            primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weakNav dismissViewControllerAnimated:YES completion:nil]; }]];
        BOOL popover = SGRIsLandscapePlayer(window) || window.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPad ||
                       window.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact;
        nav.modalPresentationStyle = popover ? UIModalPresentationPopover : UIModalPresentationPageSheet;
        SGPresentDark(nav);
        if (popover) {
            nav.preferredContentSize = CGSizeMake(340, window.bounds.size.height * 0.8);
            nav.popoverPresentationController.sourceView = source;
            nav.popoverPresentationController.sourceRect = source.bounds;
            nav.popoverPresentationController.delegate = nav;
        } else {
            UISheetPresentationController *sheet = nav.sheetPresentationController;
            sheet.delegate = nav;
            NSString *underCover = @"underCover";
            UISheetPresentationControllerDetent *detent = [UISheetPresentationControllerDetent customDetentWithIdentifier:underCover
                resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
                    CGFloat most = context.maximumDetentValue;
                    CGRect area = SGRPlayerArtworkAreaIn(window);
                    CGFloat height = CGRectIsNull(area) ? most / 2 :
                        window.bounds.size.height - CGRectGetMaxY(area) - window.safeAreaInsets.bottom - 12;
                    return MIN(MAX(height, 280), most * 0.6);
                }];
            sheet.detents = @[detent, UISheetPresentationControllerDetent.largeDetent];
            sheet.selectedDetentIdentifier = underCover;
            sheet.largestUndimmedDetentIdentifier = underCover;
            sheet.prefersGrabberVisible = YES;
        }
        sg_sheet = nav;
        __block NSUInteger attempts = 0;
        __block dispatch_block_t present;
        present = ^{
            UIViewController *from = original;
            BOOL valid = from && source.window && source.window == window && isCurrent(source) && owner(source) == player &&
                player && presenter(source) == from && !player.isBeingDismissed && !from.isBeingDismissed &&
                !SGRPlayerClosePending() && (!SGRPlayerField() || SGRPlayerIsVisible());
            if (valid && (!from.presentedViewController || from.presentedViewController.isBeingDismissed)) {
                if (!from.isBeingPresented && !from.transitionCoordinator && !from.presentedViewController) {
                    [from presentViewController:nav animated:YES completion:nil];
                    present = nil;
                    return;
                }
                // The same one-second settling window as the sound panel.
                if (++attempts < 20) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_main_queue(), present);
                    return;
                }
            }
            sg_sheet = nil;
            present = nil;
        };
        dispatch_async(dispatch_get_main_queue(), present);
    };
}
