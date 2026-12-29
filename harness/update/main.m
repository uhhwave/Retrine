// The Updates page and the launch notice on the simulator, with the real check running against the
// repo's GitHub Releases. The build it claims to be is SG_VERSION, set by build.sh, so `0.18.0`
// shows a version behind the newest and `99.0.0` shows one that is current. `wipe` clears what an
// earlier run stored, so it starts as a phone that has never checked does; `notice` puts a plain
// screen up and runs SGWatchForUpdates() over it, the way the settings %ctor does inside Spotify;
// `recheck` taps Check now five seconds in.
#import <UIKit/UIKit.h>
#import "App/About/About.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"
#import "../harness-wait.h"
#import "../timer-lifecycle.h"
#import "cache-check.inc"

static NSInteger opaqueRGB(UIColor *color, UIView *view) {
    CGFloat r, g, b, a;
    UIColor *resolved = [color resolvedColorWithTraitCollection:view.traitCollection];
    if (![resolved getRed:&r green:&g blue:&b alpha:&a] || a != 1)
        HARNESS_FAIL(@"Expected opaque sRGB on %@, got %@ (resolved %@)", view.class, color, resolved);
    return (lround(r * 255) << 16) | (lround(g * 255) << 8) | lround(b * 255);
}

#import "installer-check.inc"

// Spotify's welcome tour is not built here, and nothing holds the screen against the notice.
BOOL SGOnboardingShowing(void) {
    return NO;
}

NSString *SGSpotifyVersion(void) {
    return [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
}

@interface UpdateLightTheme : NSObject <SGPageTheme>
@end
@implementation UpdateLightTheme
- (UIUserInterfaceStyle)style { return UIUserInterfaceStyleLight; }
- (UIColor *)canvas { return SGColorRGB(0xF2F4F8); }
- (UIColor *)card { return UIColor.whiteColor; }
- (UIColor *)primary { return SGColorRGB(0x15171A); }
- (UIColor *)secondary { return SGColorRGB(0x515865); }
- (UIColor *)accent { return SGColorRGB(0x00652C); }
- (UIColor *)hairline { return UIColor.grayColor; }
@end

static void checkContrast(UIView *view, UIColor *ink) {
    HARNESS_CHECK(view.window && !view.hidden && !CGRectIsEmpty(view.bounds));
    UIView *surface = view.superview;
    while (surface && (!surface.backgroundColor ||
        CGColorGetAlpha([surface.backgroundColor resolvedColorWithTraitCollection:surface.traitCollection].CGColor) < 1))
        surface = surface.superview;
    CGFloat fg = SGLuminanceRGB(opaqueRGB(ink, view));
    CGFloat bg = SGLuminanceRGB(opaqueRGB(surface.backgroundColor, surface));
    HARNESS_CHECK((MAX(fg, bg) + 0.05) / (MIN(fg, bg) + 0.05) >= 4.5);
}

static void checkAppearance(UITableViewController *page, BOOL light) {
    [page.view layoutIfNeeded];
    HARNESS_CHECK(page.traitCollection.userInterfaceStyle == (light ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark));
    UITableView *table = page.tableView;
    UIColor *expected = light ? SGColorRGB(0xF2F4F8) : UIColor.blackColor;
    if (![page.view.backgroundColor isEqual:expected])
        NSLog(@"Updates %@ %@: root %@ (%@), table %@, expected %@, glass %d",
              page.navigationController.presentingViewController ? @"modal" : @"pushed", light ? @"Light" : @"Dark",
              page.view.class, page.view.backgroundColor, table.backgroundColor, expected, SGOnGlassSheet(page));
    HARNESS_CHECK(opaqueRGB(table.backgroundColor, table) == (light ? 0xF2F4F8 : 0));
    UILabel *hero = visibleNote(page.view, @"Retrine 1.0.0-beta.37");
    UILabel *status = visibleNote(page.view, @"Update available · Spotify 1.0");
    UIImageView *badge = (id)SGFirstView(status.superview, ^BOOL(UIView *view) {
        return [view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image;
    });
    UILabel *tick = (id)SGFirstView(page.view, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqual:@"1.0.0-beta.37"];
    });
    UILabel *certificate = visibleNote(page.view, @"Certificate");
    checkContrast(hero, hero.textColor);
    checkContrast(status, status.textColor);
    checkContrast(badge, badge.tintColor);
    checkContrast(tick, tick.textColor);
    checkContrast(certificate, certificate.textColor);
}

static void checkCommunity(UITableView *table) {
    BOOL korean = [NSUserDefaults.standardUserDefaults integerForKey:SGKeyLanguage] == 2;
    HARNESS_CHECK([table numberOfSections] == 3 && [table numberOfRowsInSection:2] == 2);
    UILabel *header = [table.delegate tableView:table viewForHeaderInSection:2].subviews.firstObject;
    HARNESS_CHECK([header.text isEqualToString:korean ? @"커뮤니티" : @"Community"]);
    NSArray<NSArray<NSString *> *> *rows = @[
        @[@"Discord", korean ? @"질문, 설치 도움 및 베타 소식" : @"Questions, setup help, and beta news", @"bubble.left.and.bubble.right"],
        @[@"Telegram", korean ? @"질문, 설치 도움 및 릴리스 소식" : @"Questions, setup help, and release news", @"paperplane"],
    ];
    for (NSUInteger i = 0; i < rows.count; i++) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:(NSInteger)i inSection:2];
        [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
        [table layoutIfNeeded];
        UITableViewCell *cell = [table cellForRowAtIndexPath:path];
        HARNESS_CHECK(cell.accessibilityTraits & UIAccessibilityTraitButton);
        UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
        HARNESS_CHECK([content.text isEqualToString:rows[i][0]] && [content.secondaryText isEqualToString:rows[i][1]]);
        HARNESS_CHECK([UIImage systemImageNamed:rows[i][2]] != nil);
        HARNESS_CHECK([UIImagePNGRepresentation(content.image) isEqualToData:UIImagePNGRepresentation(SGTileImage(rows[i][2]))]);
        [table.delegate tableView:table didSelectRowAtIndexPath:path];
    }
}

static void checkCommunityOnScreen(UITableView *table) {
    NSArray<NSString *> *links = @[@"https://discord.gg/mWHvvFhBrz", @"https://t.me/RetrineChat"];
    NSMutableArray<NSString *> *opened = [NSMutableArray array];
    method_setImplementation(class_getInstanceMethod(UIApplication.class, @selector(openURL:options:completionHandler:)),
        imp_implementationWithBlock(^(UIApplication *app, NSURL *url, NSDictionary *options, void (^completion)(BOOL)) {
            [opened addObject:url.absoluteString];
        }));
    HarnessWhen(@"the Updates page on screen", ^BOOL {
        // A nil scene reads as foreground active, whose value is 0.
        return table.window.windowScene && table.window.windowScene.activationState == UISceneActivationStateForegroundActive;
    }, ^{
        checkCommunity(table);
        HarnessWhen(@"both community links", ^BOOL { return opened.count == 2; }, ^{
            HARNESS_CHECK([opened isEqual:links]);
            [opened removeAllObjects];
            [NSNotificationCenter.defaultCenter postNotificationName:SGUpdateCheckedNotification object:nil];
            checkCommunity(table);
            HarnessWhen(@"both community links after a check landed", ^BOOL { return opened.count == 2; }, ^{
                HARNESS_CHECK([opened isEqual:links]);
                fputs("PASS Updates community section\n", stderr);
                exit(0);
            });
        });
    });
}

@interface Delegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation Delegate

// What the notice comes up over: a stand-in for whatever Spotify has on screen when it opens.
static UIViewController *plainScreen(void) {
    UIViewController *screen = [UIViewController new];
    screen.view.backgroundColor = UIColor.blackColor;
    UILabel *label = [UILabel new];
    label.text = @"Spotify";
    label.textColor = [UIColor colorWithWhite:1 alpha:0.35];
    label.font = [UIFont systemFontOfSize:22 weight:UIFontWeightSemibold];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [screen.view addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.centerXAnchor constraintEqualToAnchor:screen.view.centerXAnchor],
        [label.centerYAnchor constraintEqualToAnchor:screen.view.centerYAnchor],
    ]];
    return screen;
}

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
    if ([arguments containsObject:@"cache-check"]) {
        checkCache([arguments containsObject:@"legacy"]);
        exit(0);
    }
    BOOL community = [arguments containsObject:@"community"];
    BOOL installer = [arguments containsObject:@"installer"];
    BOOL layoutCheck = [arguments containsObject:@"layout-check"];
    if (community || installer || layoutCheck || [arguments containsObject:@"footers"] || [arguments containsObject:@"background-check"]) {
        // Fresh cached releases keep SGUpdatePage's normal check offline, over what the launch arguments set.
        NSMutableDictionary *domain = [[NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain] mutableCopy];
        [domain addEntriesFromDictionary:@{
            @"spotifyglass.update.checkedBuild": @(SG_VERSION),
            @"spotifyglass.update.checked": @(NSDate.date.timeIntervalSince1970),
            @"spotifyglass.update.releases": @[entry(@"99.0.0", @"A cached fix")],
        }];
        if (installer) {
            interceptChecks();
            [domain removeObjectForKey:@"spotifyglass.update.releases"];
            NSMutableDictionary *beta = [entry(@(SG_VERSION), @"Beta fix") mutableCopy];
            [beta removeObjectForKey:@"kitDigests"];
            [NSUserDefaults.standardUserDefaults setObject:@[entry(@"99.0.0", @"Stable fix"), beta,
                entry(@"0.9.1", @"Old fix"), entry(@"0.9.0", @"First fix")] forKey:@"spotifyglass.update.releases"];
            [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyUpdateBetas];
        }
        [NSUserDefaults.standardUserDefaults setVolatileDomain:domain forName:NSArgumentDomain];
        UITableViewController *page = (UITableViewController *)SGUpdatePage();
        if ([arguments containsObject:@"background-check"]) {
            SGHarnessCheckPageBackground(page);
            puts("PASS update page refresh stops in background and resumes only when visible");
            exit(0);
        }
        UITableView *table = page.tableView;
        if (community || installer || layoutCheck) {
            self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
            self.window.traitOverrides.displayScale = 2;
            self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:page];
            [self.window makeKeyAndVisible];
            if (installer) checkInstaller(table);
            else if (layoutCheck) checkSettingsCardLayout(table);
            else checkCommunityOnScreen(table);
            return YES;
        }
        NSInteger sections = [table.dataSource numberOfSectionsInTableView:table];
        HARNESS_CHECK(sections == 3);
        for (NSInteger section = 0; section < sections; section++) {
            HARNESS_CHECK([table.delegate tableView:table viewForFooterInSection:section] == nil);
            HARNESS_CHECK([table.delegate tableView:table heightForFooterInSection:section] == CGFLOAT_MIN);
        }
        NSLog(@"[harness] update footers PASS");
        exit(0);
    }
    // `versions`: the comparison the check sorts and decides by, then quits.
    if ([arguments containsObject:@"versions"]) {
        NSArray<NSArray<NSString *> *> *newer = @[
            @[@"0.21.2", @"0.21.1"], @[@"1.0.0", @"0.50.0"], @[@"1.0.0-beta.2", @"1.0.0-beta.1"],
            @[@"1.0.0-beta.10", @"1.0.0-beta.9"], @[@"1.0.0", @"1.0.0-beta.9"], @[@"1.0.0-rc.1", @"1.0.0-beta.9"],
            @[@"1.0.1-beta.1", @"1.0.0"], @[@"1.0.0-beta.1.1", @"1.0.0-beta.1"], @[@"1.1", @"1.0.9"],
            // Beta to beta to release, and on past it: each step is newer than the one before, so the
            // reverse, a downgrade, never is.
            @[@"1.0.0-beta.2", @"1.0.0-beta.1"], @[@"1.0.0", @"1.0.0-beta.2"], @[@"1.0.1-beta.1", @"1.0.0"],
            @[@"1.0.1", @"1.0.1-beta.1"], @[@"1.1.0-beta.1", @"1.0.1"], @[@"1.0.0-beta.1", @"0.50.0"],
        ];
        NSUInteger wrong = 0;
        for (NSArray<NSString *> *pair in newer) {
            if (!SGVersionIsNewer(pair[0], pair[1]) || SGVersionIsNewer(pair[1], pair[0])) {
                wrong++;
                NSLog(@"[harness] versions: WRONG %@ should be newer than %@", pair[0], pair[1]);
            }
        }
        for (NSString *same in @[@"1.0.0", @"1.0.0-beta.1", @"0.21.1"]) {
            if (SGVersionIsNewer(same, same)) { wrong++; NSLog(@"[harness] versions: WRONG %@ newer than itself", same); }
        }
        if (SGVersionIsNewer(@"1.0", @"1.0.0") || SGVersionIsNewer(@"1.0.0", @"1.0")) { wrong++; NSLog(@"[harness] versions: WRONG 1.0 and 1.0.0 differ"); }
        NSLog(@"[harness] versions: %lu wrong -- %@", (unsigned long)wrong, wrong ? @"FAIL" : @"PASS");
        exit(wrong ? 1 : 0);
    }
    // `releases`: what a reply and a stored list leave for the build it is, then quits. Build it as
    // 1.0.0 and as 1.0.0-beta.1; the checks name which they expect of each.
    if ([arguments containsObject:@"releases"]) {
        BOOL beta = strchr(SG_VERSION, '-') != NULL;
        NSUInteger wrong = 0;
        // As a phone that has never checked nor touched Include betas, whatever a crashed run left.
        for (NSString *key in @[@"spotifyglass.update.checked", @"spotifyglass.update.releases", SGKeyUpdateBetas, @"spotifyglass.stock"])
            [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
        // Twenty-five betas, newest first, with a stable 1.1.0 in 22nd place.
        NSMutableArray *reply = [NSMutableArray array];
        for (int i = 25; i >= 1; i--) {
            [reply addObject:@{@"tag_name": [NSString stringWithFormat:@"v2.0.0-beta.%d", i], @"prerelease": @YES, @"draft": @NO}];
            if (i == 5) [reply addObject:@{@"tag_name": @"v1.1.0", @"prerelease": @NO, @"draft": @NO}];
        }
        NSArray<NSDictionary *> *kept = SGUpdateReleasesFrom([NSJSONSerialization dataWithJSONObject:reply options:0 error:NULL]);
        NSString *expected = beta ? @"2.0.0-beta.25" : @"1.1.0";
        if (kept.count != (beta ? 20 : 1) || ![kept.firstObject[@"version"] isEqualToString:expected]) {
            wrong++; NSLog(@"[harness] releases: WRONG kept %lu, newest %@, expected %@", (unsigned long)kept.count, kept.firstObject[@"version"], expected);
        }
        // Only betas: a release build has nothing newer, which is an empty list and not a failure.
        NSArray *onlyBetas = [reply filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"prerelease == YES"]];
        kept = SGUpdateReleasesFrom([NSJSONSerialization dataWithJSONObject:onlyBetas options:0 error:NULL]);
        if (!kept || kept.count != (beta ? 20 : 0)) { wrong++; NSLog(@"[harness] releases: WRONG only betas left %@", kept); }
        if (SGUpdateReleasesFrom([@"{\"message\":\"Not Found\"}" dataUsingEncoding:NSUTF8StringEncoding])) {
            wrong++; NSLog(@"[harness] releases: WRONG an error object read as releases");
        }
        // A list a beta stored, one entry before the prerelease mark existed: a release build sees neither.
        NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
        [store setObject:@[@{@"version": @"1.1.0-beta.2", @"prerelease": @YES}, @{@"version": @"1.1.0-beta.1"}, @{@"version": @"1.0.0", @"prerelease": @NO}]
                  forKey:@"spotifyglass.update.releases"];
        [store setDouble:NSDate.date.timeIntervalSince1970 forKey:@"spotifyglass.update.checked"];
        NSString *newer = SGUpdateVersion(), *status = SGUpdateStatus();
        if (beta ? ![newer isEqualToString:@"1.1.0-beta.2"] : (newer != nil || ![status isEqualToString:@"Up to date"])) {
            wrong++; NSLog(@"[harness] releases: WRONG the stored list reads %@ (%@)", newer, status);
        }
        [store setObject:@[] forKey:@"spotifyglass.update.releases"];
        if (![SGUpdateStatus() isEqualToString:@"Up to date"]) { wrong++; NSLog(@"[harness] releases: WRONG an empty check reads %@", SGUpdateStatus()); }
        if (SGUpdateIncludesBetas() != beta) { wrong++; NSLog(@"[harness] releases: WRONG Include betas starts %d", SGUpdateIncludesBetas()); }

        // Include betas switched the other way from the build's default: the reply keeps what the other
        // kind of build would.
        [store setBool:!beta forKey:SGKeyUpdateBetas];
        kept = SGUpdateReleasesFrom([NSJSONSerialization dataWithJSONObject:reply options:0 error:NULL]);
        expected = beta ? @"1.1.0" : @"2.0.0-beta.25";
        if (kept.count != (beta ? 1 : 20) || ![kept.firstObject[@"version"] isEqualToString:expected]) {
            wrong++; NSLog(@"[harness] releases: WRONG switched, kept %lu, newest %@, expected %@", (unsigned long)kept.count, kept.firstObject[@"version"], expected);
        }
        // A beta tag GitHub has not marked is still a beta.
        kept = SGUpdateReleasesFrom([@"[{\"tag_name\":\"v3.0.0-beta.1\",\"prerelease\":false}]" dataUsingEncoding:NSUTF8StringEncoding]);
        if (kept.count != (beta ? 0 : 1)) { wrong++; NSLog(@"[harness] releases: WRONG an unmarked beta tag, switched, left %@", kept); }

        // What is offered out of a stored list, with the switch on and off. The columns after the list
        // are a beta build (1.0.0-beta.1) on, off, then a release build (1.0.0) on, off; "-" is nothing.
        NSDictionary *pre = @{@"prerelease": @YES}, *final = @{@"prerelease": @NO};
        NSArray *offers = @[
            @[@[@[@"1.0.0-beta.2", pre]], @"1.0.0-beta.2", @"-", @"-", @"-"],
            @[@[@[@"1.0.0", final], @[@"1.0.0-beta.2", pre]], @"1.0.0", @"1.0.0", @"-", @"-"],
            @[@[@[@"1.0.1-beta.1", pre], @[@"1.0.0", final]], @"1.0.1-beta.1", @"1.0.0", @"1.0.1-beta.1", @"-"],
            @[@[@[@"1.0.0-beta.9", @{}]], @"1.0.0-beta.9", @"-", @"-", @"-"],   // stored before the mark
            @[@[@[@"1.1.0", final], @[@"1.0.1-beta.1", pre]], @"1.1.0", @"1.1.0", @"1.1.0", @"1.1.0"],
            @[@[@[@"0.9.0", final]], @"-", @"-", @"-", @"-"],
            @[@[], @"-", @"-", @"-", @"-"],
        ];
        for (NSArray *offer in offers) {
            NSMutableArray *stored = [NSMutableArray array], *versions = [NSMutableArray array];
            for (NSArray *entry in offer[0]) {
                NSMutableDictionary *release = [entry[1] mutableCopy];
                release[@"version"] = entry[0];
                [stored addObject:release];
                [versions addObject:entry[0]];
            }
            [store setObject:stored forKey:@"spotifyglass.update.releases"];
            NSString *list = [versions componentsJoinedByString:@", "];
            for (int on = 1; on >= 0; on--) {
                [store setBool:on forKey:SGKeyUpdateBetas];
                NSString *want = offer[(beta ? 1 : 3) + (on ? 0 : 1)];
                NSString *got = SGUpdateVersion() ?: @"-";
                BOOL saysBeta = SGUpdateNewestRelease().prerelease;
                BOOL right = [got isEqualToString:want] && (!SGUpdateVersion() || saysBeta == [got containsString:@"-"]);
                if (!right) wrong++;
                NSLog(@"[harness] releases: %@betas %s, stored [%@]: offered %@%@, expected %@", right ? @"" : @"WRONG ",
                      on ? "on" : "off", list, got, saysBeta && SGUpdateVersion() ? @" as a beta" : @"", want);
            }
        }
        for (NSString *key in @[@"spotifyglass.update.checked", @"spotifyglass.update.releases", SGKeyUpdateBetas]) [store removeObjectForKey:key];
        NSLog(@"[harness] releases as %s: %lu wrong -- %@", SG_VERSION, (unsigned long)wrong, wrong ? @"FAIL" : @"PASS");
        exit(wrong ? 1 : 0);
    }
    if ([arguments containsObject:@"wipe"]) {
        for (NSString *key in @[@"spotifyglass.update.checked", @"spotifyglass.update.releases", @"spotifyglass.update.told"])
            [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    }
    BOOL noticeCache = [arguments containsObject:@"notice-cache-check"];
    BOOL notice = noticeCache || [arguments containsObject:@"notice"];
    if (noticeCache) {
        NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
        [store setObject:@[entry(@"1.0.0-beta.36", @"Cached")] forKey:@"spotifyglass.update.releases"];
        [store setObject:@"1.0.0-beta.36" forKey:@"spotifyglass.update.told"];
        [store setBool:YES forKey:SGKeyUpdateBetas];
        [store setBool:YES forKey:SGKeyUpdateNotice];
        [store removeObjectForKey:@"spotifyglass.update.checked"];
        HARNESS_CHECK([SGUpdateVersion() isEqual:@"1.0.0-beta.36"]);
        interceptChecks();
        HarnessWhen(@"new release announcement", ^BOOL {
            UIViewController *shown = self.window.rootViewController.presentedViewController;
            return shown.viewIfLoaded.window && !shown.transitionCoordinator;
        }, ^{
            UIViewController *root = self.window.rootViewController;
            UIView *sheet = root.presentedViewController.view;
            HARNESS_CHECK([SGUpdateVersion() isEqual:@"1.0.0-beta.37"]);
            HARNESS_CHECK([[store stringForKey:@"spotifyglass.update.told"] isEqual:@"1.0.0-beta.37"]);
            HARNESS_CHECK(visibleNote(sheet, @"Retrine update available") && visibleNote(sheet, @"Beta"));
            HARNESS_CHECK(visibleNote(sheet, @"1.0.0-beta.35 → 1.0.0-beta.37"));
            HARNESS_CHECK([visibleNote(sheet, @"New fix").text isEqual:@"New fix"] && visibleNote(sheet, @"Third"));
            HARNESS_CHECK(!visibleNote(sheet, @"Fourth") && visibleNote(sheet, @"and 2 more improvements"));
            HARNESS_CHECK(visibleNote(sheet, @"Spotify 1.0") && control(sheet, @"Not now").enabled);
            UIButton *update = control(sheet, @"Update");
            HARNESS_CHECK(update.window && update.enabled && CGRectGetHeight(update.bounds) >= 48);
            SGPageColors = [UpdateLightTheme new];
            [update sendActionsForControlEvents:UIControlEventTouchUpInside];
            HarnessWhen(@"announcement replaced by modal installer", ^BOOL {
                UIViewController *modal = root.presentedViewController;
                return [modal isKindOfClass:UINavigationController.class] && !modal.transitionCoordinator &&
                    visibleNote(modal.viewIfLoaded, @"Retrine 1.0.0-beta.37");
            }, ^{
                UINavigationController *nav = (id)root.presentedViewController;
                HARNESS_CHECK(nav.topViewController.navigationItem.leftBarButtonItem && !sheet.window);
                UITableViewController *modal = (id)nav.topViewController;
                checkAppearance(modal, YES);
                SGPageColors = nil;
                [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
                checkAppearance(modal, NO);
                [root dismissViewControllerAnimated:NO completion:^{
                    UITableViewController *pushed = (id)SGUpdatePage();
                    [(UINavigationController *)root pushViewController:pushed animated:NO];
                    HarnessWhen(@"pushed Updates page", ^BOOL {
                        return pushed.viewIfLoaded.window && !pushed.transitionCoordinator;
                    }, ^{
                        checkAppearance(pushed, NO);
                        SGPageColors = [UpdateLightTheme new];
                        [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
                        checkAppearance(pushed, YES);
                        puts("PASS new release sheet opens Updates; Light and Dark contrast in modal and pushed pages");
                        exit(0);
                    });
                }];
            });
        });
    }
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.traitOverrides.displayScale = 2;
    UINavigationController *stack = [[UINavigationController alloc] initWithRootViewController:notice ? plainScreen() : SGUpdatePage()];
    stack.navigationBar.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.rootViewController = stack;
    self.window.backgroundColor = UIColor.blackColor;
    [self.window makeKeyAndVisible];
    if (notice) SGWatchForUpdates();
    if ([arguments containsObject:@"recheck"])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SGCheckForUpdate(YES);
        });
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, NSStringFromClass(UpdateApplication.class), NSStringFromClass(Delegate.class));
    }
}
