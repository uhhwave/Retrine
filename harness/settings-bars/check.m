// Settings/SGPageStyle.m's SGInsetForBars against a window with a large view tree: how often a layout walks the
// window, and whether the inset follows a bar that is resized, hidden, removed or added.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Settings/SGPageStyle.h"
#import "harness-fail.h"

static NSUInteger walks;
static NSUInteger classScans;
static NSUInteger nameLookups;
static NSUInteger countQueries;
#define objc_copyClassList(count) (classScans++, objc_copyClassList(count))
#define class_getName(cls) (nameLookups++, class_getName(cls))
#define objc_getClassList(buffer, count) (countQueries++, objc_getClassList(buffer, count))
static dispatch_block_t retry;
#define dispatch_after(deadline, queue, block) ((void)(deadline), (void)(queue), retry = [block copy])
#import "Settings/SGPageStyle.m"
#undef objc_copyClassList
#undef class_getName
#undef objc_getClassList
#undef dispatch_after
#import "audit.inc"

@interface TransitionPresenter : UIViewController
@property BOOL transition;
@property UIViewController *presented;
@end
@implementation TransitionPresenter
- (BOOL)isBeingPresented { return self.transition; }
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(dispatch_block_t)done {
    self.presented = controller;
}
@end

// SGForEachView reads the window's subviews once per walk, so counting that counts the walks.
@interface CountingWindow : UIWindow
@end

@implementation CountingWindow
- (NSArray<__kindof UIView *> *)subviews {
    walks++;
    return [super subviews];
}
@end

static Class barClass(const char *name) {
    Class cls = objc_getClass(name);
    if (cls) return cls;
    cls = objc_allocateClassPair(UIView.class, name, 0);
    objc_registerClassPair(cls);
    return cls;
}

static UIView *addBar(UIView *host, const char *className, CGRect frame) {
    UIView *bar = [[barClass(className) alloc] initWithFrame:frame];
    [host addSubview:bar];
    return bar;
}

static const char *kTabBar = "_TtC23NavigationUI_TabBarImpl10TabBarView";
static const char *kNowPlaying = "_TtC22NowPlaying_BarPageImplP33_CCC0D2EEA6D4725EECD8965E8C38C86D20TouchPassthroughView";

static UITableView *addTable(UIWindow *window) {
    UITableView *table = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, 400, 800)];
    [window addSubview:table];
    return table;
}

static CGFloat inset(UITableView *table) {
    SGInsetForBars(table);
    return table.contentInset.bottom;
}

#define EXPECT_INSET(table, expected, what) do { \
    CGFloat got = inset(table); \
    if (got != (expected)) HARNESS_FAIL(@"%s: inset %g, expected %g", what, got, (CGFloat)(expected)); \
} while (0)

// The walks since the last time this was checked.
#define EXPECT_WALKS(expected, what) do { \
    NSUInteger since = walks; \
    walks = 0; \
    if (since != (expected)) HARNESS_FAIL(@"%s: %lu walks, expected %lu", what, (unsigned long)since, (unsigned long)(expected)); \
} while (0)

@interface PlayerInsetTable : UITableView
@end
@implementation PlayerInsetTable
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsMake(0, 0, 147, 0); }
@end

static void checkInlinePlayer(void) {
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 400, 800)];
    window.traitOverrides.displayScale = 2;
    UITableView *table = [[PlayerInsetTable alloc] initWithFrame:window.bounds];
    [window addSubview:table];
    UIView *tabs = addBar(window, kTabBar, CGRectMake(0, 717, 400, 83));
    UIView *player = addBar(window, kNowPlaying, CGRectMake(0, 653, 400, 64));
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 400, 56)];
    [player addSubview:card];
    SGPlayerBarDrop = ^CGFloat { return card.transform.ty; };
    for (NSNumber *banner in @[@0, @56]) {
        CGFloat height = banner.doubleValue;
        table.frame = CGRectMake(0, 0, 400, 800 - height);
        tabs.frame = CGRectMake(0, 717 - height, 400, 83);
        player.frame = CGRectMake(0, 653 - height, 400, 64);
        CGFloat floating;
        CGFloat expanded = SGBarBottomInsetForView(table, &floating);
        HARNESS_CHECK(floating == 0);
        card.transform = CGAffineTransformMakeTranslation(0, 67);
        HARNESS_CHECK(SGBarBottomInsetForView(table, &floating) == expanded && floating == -64);
        card.transform = CGAffineTransformIdentity;
        HARNESS_CHECK(SGBarBottomInsetForView(table, &floating) == expanded && floating == 0);
    }
    SGPlayerBarDrop = nil;
}

@interface LightPageTheme : NSObject <SGPageTheme>
@end
@implementation LightPageTheme
- (UIUserInterfaceStyle)style { return UIUserInterfaceStyleLight; }
- (UIColor *)canvas { return [UIColor colorWithRed:0.95 green:0.96 blue:0.97 alpha:1]; }
- (UIColor *)card { return UIColor.whiteColor; }
- (UIColor *)primary { return [UIColor colorWithRed:0.08 green:0.09 blue:0.10 alpha:1]; }
- (UIColor *)secondary { return UIColor.darkGrayColor; }
- (UIColor *)accent { return UIColor.systemBlueColor; }
- (UIColor *)hairline { return [UIColor colorWithWhite:0 alpha:0.12]; }
@end

static void checkRestartBar(void) {
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 400, 800)];
    UITableViewController *page = [[UITableViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
    window.rootViewController = nav;
    [window makeKeyAndVisible];
    [nav.view layoutIfNeeded];
    __block BOOL firstChanged = NO, secondChanged = NO;
    SGRestartWillChange(@"settings-bars.test.one", ^id { return @(firstChanged); });
    SGRestartWillChange(@"settings-bars.test.two", ^id { return @(secondChanged); });
    SGShowRestartBar(page, YES);
    HARNESS_CHECK(SGRestartBarRoom(page.tableView) == 0);
    firstChanged = YES;
    SGRestartMayHaveChanged();
    UIView *bar = SGFirstView(nav.view, ^BOOL(UIView *v) { return [NSStringFromClass(v.class) isEqual:@"SGRestartBar"]; });
    UILabel *text = (id)SGFirstView(bar, ^BOOL(UIView *v) { return [v isKindOfClass:UILabel.class]; });
    HARNESS_CHECK(bar && text && SGRestartBarRoom(page.tableView) > 0);
    HARNESS_CHECK([text.text isEqual:@"1 change needs a restart"]);
    HARNESS_CHECK(bar.overrideUserInterfaceStyle == UIUserInterfaceStyleDark && [text.textColor isEqual:UIColor.whiteColor]);
    HARNESS_CHECK(bar.subviews.firstObject.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
    secondChanged = YES;
    SGRestartMayHaveChanged();
    HARNESS_CHECK([text.text isEqual:@"2 changes need a restart"] && SGRestartBarRoom(page.tableView) > 0);
    LightPageTheme *light = [LightPageTheme new];
    SGPageColors = light;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:light];
    HARNESS_CHECK(bar.overrideUserInterfaceStyle == UIUserInterfaceStyleLight && [text.textColor isEqual:light.primary]);
    HARNESS_CHECK(bar.subviews.firstObject.overrideUserInterfaceStyle == UIUserInterfaceStyleLight);
    SGPageColors = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
    HARNESS_CHECK(bar.overrideUserInterfaceStyle == UIUserInterfaceStyleDark && [text.textColor isEqual:UIColor.whiteColor]);
    HARNESS_CHECK(bar.subviews.firstObject.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
    secondChanged = NO;
    SGRestartMayHaveChanged();
    HARNESS_CHECK([text.text isEqual:@"1 change needs a restart"] && SGRestartBarRoom(page.tableView) > 0);
    firstChanged = NO;
    SGRestartMayHaveChanged();
    HARNESS_CHECK(SGRestartBarRoom(page.tableView) == 0 && bar.accessibilityElementsHidden);
    SGShowRestartBar(page, NO);
    window.rootViewController = nil;
}

static void runChecks(void) {
    @autoreleasepool {
        CountingWindow *window = [[CountingWindow alloc] initWithFrame:CGRectMake(0, 0, 400, 800)];
        for (NSString *category in @[UIContentSizeCategoryLarge, UIContentSizeCategoryAccessibilityExtraLarge]) {
            UITraitCollection *traits = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:category];
            [traits performAsCurrentTraitCollection:^{
                UILabel *body = label(@"Notes", UIFontTextStyleBody, UIFontWeightRegular, UIColor.whiteColor);
                CGFloat expected = [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:traits].pointSize;
                HARNESS_CHECK(body.font.pointSize == expected);
            }];
        }
        UIView *a = [UIView new], *b = [UIView new], *c = [UIView new];
        a.frame = c.frame = CGRectMake(50, 0, 20, 20);
        NSMutableArray *stacked = [@[a, b, c] mutableCopy];
        sortButtons(stacked);
        HARNESS_CHECK(([stacked isEqual:@[b, a, c]]));
        // Spotify's tree under the bars: thousands of views that a walk has to pass.
        UIView *content = [[UIImageView alloc] initWithFrame:window.bounds];
        [window addSubview:content];
        for (int i = 0; i < 300; i++) {
            UIView *group = [UIView new];
            [content addSubview:group];
            for (int j = 0; j < 20; j++) [group addSubview:[UIView new]];
        }
        UIView *bars = [[UIView alloc] initWithFrame:window.bounds];
        [window addSubview:bars];
        UITableView *table = addTable(window);
        HARNESS_CHECK(table.window == window);

        UIView *tabBar = addBar(bars, kTabBar, CGRectMake(0, 740, 400, 60));
        walks = 0;
        HARNESS_CHECK(SGHasClass(window, @"CountingWindow") && !walks);
        HARNESS_CHECK(SGHasClass(window, @"TabBarView"));
        HARNESS_CHECK(!SGHasClass(window, @"NeverInThisTree") && !SGHasClass(nil, @"UIView"));
        walks = 0;
        EXPECT_INSET(table, 60, "first layout");
        EXPECT_WALKS(1, "first layout");

        // Scrolling lays the table out on every frame.
        for (int i = 0; i < 500; i++) {
            table.contentOffset = CGPointMake(0, i);
            EXPECT_INSET(table, 60, "scroll");
        }
        EXPECT_WALKS(0, "500 layouts of an unchanged window");

        tabBar.frame = CGRectMake(0, 700, 400, 100);
        EXPECT_INSET(table, 100, "tab bar resized");
        tabBar.alpha = 0;
        EXPECT_INSET(table, 0, "tab bar transparent");
        tabBar.alpha = 1;
        tabBar.hidden = YES;
        EXPECT_INSET(table, 0, "tab bar hidden");
        tabBar.hidden = NO;
        EXPECT_INSET(table, 100, "tab bar shown");
        EXPECT_WALKS(0, "a bar resized, hidden and shown");

        UIView *late = addBar(bars, kNowPlaying, CGRectMake(0, 540, 400, 60));
        UITableView *latePage = addTable(window);
        EXPECT_INSET(latePage, 260, "bar class registered after first layout");
        EXPECT_WALKS(1, "newly discovered bar");
        [late removeFromSuperview];
        EXPECT_INSET(latePage, 100, "late bar removed");
        EXPECT_WALKS(1, "late bar removal");

        // A bar attached mid-page, beside the one remembered, is measured by the next layout.
        UIView *playing = addBar(bars, kNowPlaying, CGRectMake(0, 640, 400, 60));
        EXPECT_INSET(table, 160, "bar attached mid-page");
        EXPECT_WALKS(1, "a bar attached mid-page");
        EXPECT_INSET(table, 160, "mid-page bar again");
        EXPECT_WALKS(0, "layouts after the attach");

        ReportLayout *report = [ReportLayout new];
        report.tableView.frame = table.frame;
        [window addSubview:report.tableView];
        walks = 0;
        [report viewDidLayoutSubviews];
        HARNESS_CHECK(report.tableView.contentInset.bottom == 160);
        EXPECT_WALKS(0, "Report shares the window cache");
        [report.tableView removeFromSuperview];
        walks = 0;

        // A table of a new page finds both.
        UITableView *next = addTable(window);
        EXPECT_INSET(next, 160, "next page");
        EXPECT_INSET(next, 160, "next page again");
        EXPECT_WALKS(0, "a second table");
        playing.frame = CGRectMake(0, 600, 400, 60);
        EXPECT_INSET(next, 200, "now playing bar moved");
        EXPECT_WALKS(0, "a bar moved");

        // A bar taken out of the window is not measured, by any table that had it.
        [playing removeFromSuperview];
        EXPECT_INSET(next, 100, "bar removed");
        EXPECT_INSET(table, 100, "bar removed, first page");
        EXPECT_WALKS(1, "a bar removed");
        EXPECT_INSET(next, 100, "after the removal");
        EXPECT_WALKS(0, "layouts after the removal");

        // A bar released while a table remembers it.
        __weak UIView *weakTemporary;
        UITableView *third = addTable(window);
        @autoreleasepool {
            UIView *temporary = addBar(bars, kNowPlaying, CGRectMake(0, 600, 400, 60));
            weakTemporary = temporary;
            EXPECT_INSET(third, 200, "temporary bar");
            EXPECT_WALKS(1, "a third table");
            [temporary removeFromSuperview];
        }
        HARNESS_CHECK(weakTemporary == nil);
        EXPECT_INSET(third, 100, "temporary bar released");
        EXPECT_WALKS(1, "a bar released");
        EXPECT_INSET(third, 100, "after the release");
        EXPECT_WALKS(0, "layouts after the release");

        CountingWindow *other = [[CountingWindow alloc] initWithFrame:CGRectMake(0, 0, 400, 800)];
        addBar(other, kTabBar, CGRectMake(0, 720, 400, 80));
        walks = 0;

        // No bar at all: layouts walk nothing more, and a bar attached later is found.
        [tabBar removeFromSuperview];
        EXPECT_INSET(next, 0, "no bars");
        EXPECT_WALKS(1, "the last bar removed");
        EXPECT_INSET(next, 0, "no bars again");
        EXPECT_WALKS(0, "layouts with no bar");
        addBar(bars, kNowPlaying, CGRectMake(0, 700, 400, 100));
        EXPECT_INSET(next, 100, "bar attached after none");
        EXPECT_WALKS(1, "a bar attached after none");

        // A table moved to another window measures that window's bars, though no bar came or went since.
        [other addSubview:next];
        walks = 0;
        EXPECT_INSET(next, 80, "table in another window");
        EXPECT_WALKS(1, "a table in another window");

        // A table in no window insets nothing.
        [next removeFromSuperview];
        EXPECT_INSET(next, 0, "no window");
        if (classScans || nameLookups || countQueries)
            HARNESS_FAIL(@"objc_copyClassList: %lu, class_getName: %lu, objc_getClassList: %lu (expected zero)",
                         (unsigned long)classScans, (unsigned long)nameLookups, (unsigned long)countQueries);
    }
    checkInlinePlayer();
    checkRestartBar();
    TransitionPresenter *top = (id)SGTopController();
    SGPresentInformation(top, @"Information", @"Details");
    HARNESS_CHECK(top.presented.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
    top.presented = nil;
    UIView *anchor = [UIView new];
    [top.view addSubview:anchor];
    top.transition = YES;
    SGPresentPopover([UIViewController new], anchor);
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(retry != nil && !top.presented);
        [anchor removeFromSuperview];
        top.transition = NO;
        retry();
        retry = nil;
        HARNESS_CHECK(!top.presented);
        puts("[settings-bars] ok");
        exit(0);
    });
}

@interface CheckApp : UIResponder <UIApplicationDelegate>
@end

@interface SGRHarnessScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SGRHarnessScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [TransitionPresenter new];
    [self.window makeKeyAndVisible];
}
- (void)sceneDidBecomeActive:(UIScene *)scene {
    static BOOL started;
    if (started) return;
    started = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ runChecks(); });
}
@end

@implementation CheckApp
@end

int main(int argc, char **argv) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        HARNESS_FAIL(@"timed out waiting for scene activation or inset checks");
    });
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(CheckApp.class)); }
}
