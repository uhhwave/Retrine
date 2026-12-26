// Real page callbacks and conditional rows; preview cycling belongs to the activity, not this check.
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "Core/SGViewTree.h"
#import "Settings/SGModPage.h"
#import "Shared/LiveActivity/LiveActivity.h"
#import "Shared/LiveActivity/SGLiveActivityPreview.h"
#import "../timer-lifecycle.h"
#import "../reduce-motion-fixture.h"

extern BOOL HarnessActivityEnabled;

static void previewBackgroundChecks(UIWindow *window) {
    harnessMotion = allowMotion;
    SGHarnessBeginTimerCapture();
    SGLiveActivityPreview *preview = [SGLiveActivityPreview new];
    [window addSubview:preview];
    preview.running = YES;
    HARNESS_CHECK(SGHarnessLiveTimers() == 1);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    HARNESS_CHECK(SGHarnessLiveTimers() == 0);
    sg_testAppState = UIApplicationStateBackground;
    [preview reload];
    HARNESS_CHECK(SGHarnessLiveTimers() == 0);
    sg_testAppState = UIApplicationStateActive;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_CHECK(SGHarnessLiveTimers() == 1);
    [preview removeFromSuperview];
    HARNESS_CHECK(SGHarnessLiveTimers() == 0);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_CHECK(SGHarnessLiveTimers() == 0);
    preview.running = NO;
    SGHarnessEndTimerCapture();
    puts("PASS activity preview stops in background and off-window");
}

static SGModRow *row(SGModPage *page, NSString *title) {
    for (SGModSection *section in page.sections)
        for (SGModRow *item in section.rows)
            if ([item.title isEqualToString:title]) return item;
    HARNESS_FAIL(@"Missing row %@", title);
}

static void pick(SGModPage *page, NSString *title, NSString *choice) {
    SGModRow *item = row(page, title);
    HARNESS_CHECK(item.chosen && item.value && [item.menu containsObject:choice]);
    UITableView *table = page.tableView;
    for (NSInteger section = 0; section < table.numberOfSections; section++) {
        for (NSInteger index = 0; index < [table numberOfRowsInSection:section]; index++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:section];
            UITableViewCell *cell = [table.dataSource tableView:table cellForRowAtIndexPath:path];
            UIButton *button = (id)SGFirstView(cell.accessoryView, ^BOOL(UIView *view) {
                return [view isKindOfClass:UIButton.class] && ((UIButton *)view).menu &&
                    [view.accessibilityLabel isEqualToString:title];
            });
            if (!button) continue;
            HARNESS_CHECK(cell.userInteractionEnabled && button.userInteractionEnabled && button.enabled);
            for (UIMenuElement *option in button.menu.children) {
                if (![option.title isEqualToString:choice]) continue;
                HARNESS_CHECK([option isKindOfClass:UIAction.class]);
                [button sendAction:(UIAction *)option];
                HARNESS_CHECK([item.value() isEqualToString:choice]);
                return;
            }
            HARNESS_FAIL(@"Missing %@ option %@", title, choice);
        }
    }
    HARNESS_FAIL(@"Missing menu %@", title);
}

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    if ([NSProcessInfo.processInfo.arguments containsObject:@"background-check"]) {
        self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
        self.window.traitOverrides.displayScale = 2;
        self.window.rootViewController = [UIViewController new];
        [self.window makeKeyAndVisible];
        dispatch_async(dispatch_get_main_queue(), ^{
            previewBackgroundChecks(self.window);
            exit(0);
        });
        return YES;
    }
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    for (NSString *key in store.dictionaryRepresentation)
        if ([key hasPrefix:@"spotifyglass.liveActivity"]) [store removeObjectForKey:key];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.traitOverrides.displayScale = 2;
    SGModPage *page = (SGModPage *)SGLiveActivitySettingsPage();
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:page];
    [self.window makeKeyAndVisible];
    dispatch_async(dispatch_get_main_queue(), ^{
        [page loadViewIfNeeded];
        [page viewWillAppear:NO];
        // The install warning and enable switch are mutually exclusive. This
        // standalone harness has no bundled widget and exercises the warning path.
        HARNESS_CHECK(row(page, @"Missing from this install").visible());
        HARNESS_CHECK(!row(page, @"Turned off in iOS Settings").visible());
        HARNESS_CHECK(!row(page, @"Live Activity").visible());
        HARNESS_CHECK([page.tableView numberOfRowsInSection:0] == 6);
        SGSetEnabled(SGKeyLiveActivity, YES);
        row(page, @"Live Activity").changed(YES);
        HARNESS_CHECK(HarnessActivityEnabled);
        pick(page, @"Live Activity text size", @"Large");
        pick(page, @"Without lyrics", @"Track");
        pick(page, @"Alignment", @"Left");
        pick(page, @"Colors", @"Plain");

        pick(page, @"Shows", @"Queue");
        HARNESS_CHECK([page.tableView numberOfRowsInSection:0] == 2);
        HARNESS_CHECK([page.tableView numberOfRowsInSection:1] == 4);
        HARNESS_CHECK([row(page, @"Explicit badge").key isEqualToString:SGKeyLiveActivityExplicitBadge]);
        pick(page, @"Shows", @"Control menu");
        HARNESS_CHECK([page.tableView numberOfRowsInSection:0] == 2);
        pick(page, @"Shows", @"Lyrics");
        HARNESS_CHECK([page.tableView numberOfRowsInSection:0] == 6);
        HARNESS_CHECK([row(page, @"Without lyrics").value() isEqualToString:@"Track"]);
        HARNESS_CHECK([row(page, @"Live Activity text size").value() isEqualToString:@"Large"]);
        SGSetEnabled(SGKeyLiveActivity, NO);
        row(page, @"Live Activity").changed(NO);
        HARNESS_CHECK(!HarnessActivityEnabled);
        puts("PASS Live Activity callbacks and conditional rows");
        fflush(stdout);
        exit(0);
    });
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class)); }
}
