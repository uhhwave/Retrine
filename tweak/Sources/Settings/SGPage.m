#import "SGPage.h"
#import "SGPageStyle.h"
#import "SGPageTheme.h"
#import "SGRestartBar.h"
#import "Core/SGCore.h"
#import <objc/runtime.h>
#import "../../../NativeDownloads/src/UI/PixiePageNavigation.h"


// Spotify's navigation controller asserts that everything on its stack is one of its own pages
// (SPNavigationController.m:645, "[viewController conformsToProtocol:@protocol(SPTPageController)]"),
// and the tab bar asks it for that page on every tab tap to log the interaction. A plain view
// controller of the mod's pushed onto that stack therefore takes the app down the next time a tab
// is pressed, from wherever it was left. The pages below answer the protocol's two questions
// instead and are registered as conforming at load; if the protocol is gone they are presented
// rather than pushed, so a rename in some later Spotify costs the push, not the app.

void (^SGSettingsBarLayout)(SGPage *page);

static NSDictionary *withInk(NSDictionary *attributes, UIColor *ink) {
    NSMutableDictionary *updated = attributes.mutableCopy ?: [NSMutableDictionary dictionary];
    updated[NSForegroundColorAttributeName] = ink;
    return updated;
}

static UINavigationBarAppearance *pageBar(UINavigationBarAppearance *original) {
    UINavigationBarAppearance *bar = original.copy ?: [UINavigationBarAppearance new];
    bar.backgroundEffect = nil;
    bar.backgroundImage = nil;
    bar.backgroundColor = SGPageColors.canvas;
    bar.shadowColor = SGPageColors.hairline;
    bar.titleTextAttributes = withInk(bar.titleTextAttributes, SGPagePrimary());
    bar.largeTitleTextAttributes = withInk(bar.largeTitleTextAttributes, SGPagePrimary());
    UIImage *back = [bar.backIndicatorImage imageWithTintColor:SGPageColors.accent renderingMode:UIImageRenderingModeAlwaysOriginal];
    [bar setBackIndicatorImage:back transitionMaskImage:bar.backIndicatorTransitionMaskImage];
    for (UIBarButtonItemAppearance *button in @[bar.buttonAppearance, bar.backButtonAppearance, bar.doneButtonAppearance]) {
        button.normal.titleTextAttributes = withInk(button.normal.titleTextAttributes, SGPageColors.accent);
        button.highlighted.titleTextAttributes = withInk(button.highlighted.titleTextAttributes, SGPagePrimary());
    }
    return bar;
}

static void styleFallback(UINavigationController *nav) {
    UIUserInterfaceStyle style = SGPageColors.style ?: UIUserInterfaceStyleDark;
    nav.overrideUserInterfaceStyle = style;
    if (@available(iOS 17, *)) nav.presentationController.traitOverrides.userInterfaceStyle = style;
    else nav.presentationController.overrideTraitCollection = [UITraitCollection traitCollectionWithUserInterfaceStyle:style];
}

static char kPageKey;

BOOL SGIsPage(id object) {
    return [object isKindOfClass:SGPage.class] || objc_getAssociatedObject(object, &kPageKey) != nil;
}

void SGPageLoads(UITableViewController *page) {
    if (![page isKindOfClass:SGPage.class]) objc_setAssociatedObject(page, &kPageKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    page.overrideUserInterfaceStyle = SGPageColors.style ?: UIUserInterfaceStyleDark;
    SGDressTable(page.tableView);
    if (SGOnGlassSheet(page)) page.tableView.backgroundColor = UIColor.clearColor;
}

void SGPageAppears(UITableViewController *page) {
    if (SGOnGlassSheet(page)) page.tableView.backgroundColor = UIColor.clearColor;
    UINavigationController *nav = page.navigationController;
    if (nav && (nav.presentingViewController.presentedViewController != nav || SAPIsFallbackPageStack(nav))) SGShowRestartBar(page, YES);
}

void SGPageGoes(UITableViewController *page) {
    UIViewController *next = page.navigationController.topViewController;
    if (next == page || !SGIsPage(next)) SGShowRestartBar(page, NO);
}

// A page's name in the bar, its type shrunk to fit: UIKit's own title cuts a long one ("Заблокированные исполнители и
// треки", or many at the large text sizes). A title view gets the room the bar's buttons leave.
@interface SGPageTitle : UILabel
- (void)shrinkToFit;
@end

@implementation SGPageTitle

// As far as 11 pt: at the largest text sizes the bar's type is over twice its usual one.
- (void)shrinkToFit {
    [super setAdjustsFontSizeToFitWidth:YES];
    [super setMinimumScaleFactor:MIN(1, 11 / self.font.pointSize)];
}

// UIKit turns both off as the bar takes the label for its title.
- (void)setAdjustsFontSizeToFitWidth:(BOOL)adjusts { [self shrinkToFit]; }
- (void)setMinimumScaleFactor:(CGFloat)factor { [self shrinkToFit]; }

@end

@implementation SGPage {
    NSTimer *_refreshTimer;
    BOOL _refreshVisible, _refreshActive;
    UINavigationBarAppearance *_standard, *_edge, *_compact, *_compactEdge;
    BOOL _ownsAppearance;
}

- (void)fitTitle {
    // Below iOS 26 the redesign puts its capsule on UIKit's own title (Redesigned/Pages/ModPageBar.x).
    if (SGRedesignedUI() && SGBelowiOS26()) return;
    UINavigationItem *item = self.navigationItem;
    UINavigationBar *bar = self.navigationController.navigationBar;
    // A page with a title view of its own keeps it.
    if (!bar || (item.titleView && ![item.titleView isKindOfClass:SGPageTitle.class])) return;
    SGPageTitle *label = (SGPageTitle *)item.titleView;
    if (!label) {
        if (!self.title.length) return;
        label = [SGPageTitle new];
        label.textAlignment = NSTextAlignmentCenter;
        label.accessibilityTraits = UIAccessibilityTraitHeader;
    }
    NSDictionary *look = (item.standardAppearance ?: bar.standardAppearance).titleTextAttributes;
    label.font = look[NSFontAttributeName] ?: [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    label.textColor = look[NSForegroundColorAttributeName] ?: SGPagePrimary();
    [label shrinkToFit];
    label.text = self.title;
    [label sizeToFit];
    item.titleView = label;
}

- (void)setTitle:(NSString *)title {
    [super setTitle:title];
    [self fitTitle];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _refreshActive = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(refreshResigned) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(refreshBecameActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(pageThemeChanged:) name:SGPageThemeDidChange object:nil];
    [self pageThemeChanged:nil];
}

- (void)updatePageBar {
    if (!SGPageColors && !_ownsAppearance) return;
    UINavigationItem *item = self.navigationItem;
    UINavigationController *nav = self.navigationController;
    if (SAPIsFallbackPageStack(nav)) styleFallback(nav);
    if (!SGPageColors) {
        item.standardAppearance = _standard;
        item.scrollEdgeAppearance = _edge;
        item.compactAppearance = _compact;
        item.compactScrollEdgeAppearance = _compactEdge;
        _standard = _edge = _compact = _compactEdge = nil;
        _ownsAppearance = NO;
        return;
    }
    if (!_ownsAppearance) {
        _standard = item.standardAppearance;
        _edge = item.scrollEdgeAppearance;
        _compact = item.compactAppearance;
        _compactEdge = item.compactScrollEdgeAppearance;
        _ownsAppearance = YES;
    }
    UINavigationBar *bar = nav.navigationBar;
    UINavigationBarAppearance *standard = _standard ?: bar.standardAppearance;
    item.standardAppearance = pageBar(standard);
    item.scrollEdgeAppearance = pageBar(_edge ?: bar.scrollEdgeAppearance ?: standard);
    item.compactAppearance = pageBar(_compact ?: bar.compactAppearance ?: standard);
    item.compactScrollEdgeAppearance = pageBar(_compactEdge ?: bar.compactScrollEdgeAppearance ?: _compact ?: standard);
}

- (void)pageThemeChanged:(NSNotification *)note {
    SGPageLoads(self);
    [self updatePageBar];
    [self fitTitle];
    if (note) [self.tableView reloadData];
}

- (void)updateRefreshTimer {
    [_refreshTimer invalidate];
    _refreshTimer = nil;
    if (!_refreshVisible || !_refreshActive || !_refreshSelector) return;
    _refreshTimer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:_refreshSelector userInfo:nil repeats:YES];
}

- (void)setRefreshSelector:(SEL)selector {
    _refreshSelector = selector;
    [self updateRefreshTimer];
}

- (void)refreshResigned {
    // WillResignActive precedes UIApplication's state change.
    _refreshActive = NO;
    [self updateRefreshTimer];
}

- (void)refreshBecameActive {
    _refreshActive = YES;
    [self updateRefreshTimer];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (SGSettingsBarLayout) SGSettingsBarLayout(self);
    [self updatePageBar];
    [self fitTitle];
    _refreshVisible = YES;
    SGPageAppears(self);
    [self updateRefreshTimer];
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    SGFitPageColumn(self);
}

- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path {
    if (SGOnGlassSheet(self)) cell.backgroundColor = [SGPagePrimary() colorWithAlphaComponent:0.08];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (SGSettingsBarLayout) SGSettingsBarLayout(self);
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    SGPageGoes(self);
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _refreshVisible = NO;
    [self updateRefreshTimer];
}

- (void)dealloc {
    [_refreshTimer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) {
        [self.tableView reloadData];
        [self fitTitle];
    }
}

- (NSString *)spt_pageIdentifier {
    return @"spotifyglass";
}

- (NSURL *)spt_pageURI {
    return [NSURL URLWithString:@"spotify:internal:spotifyglass"];
}

@end

void SGRegisterPages(void) {
    if (!SAPSpotifyPageContract(SGPage.class, YES)) SGLog(@"SPTPageController unavailable or incompatible; presenting mod pages");
}

void SGShowPage(UIViewController *owner, UIViewController *page) {
    if (!page) return;
    if (SAPCanPushPage(owner.navigationController,page)) [owner.navigationController pushViewController:page animated:YES];
    else {
        UINavigationController *nav = SAPFallbackPageStack(page);
        SGPresentDark(nav);
        if (SGPageColors) styleFallback(nav);
        [owner presentViewController:nav animated:YES completion:nil];
    }
}
