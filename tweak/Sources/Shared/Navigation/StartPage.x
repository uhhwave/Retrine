// Opening the start page: a tap on its tab as soon as the bar has it, the same tap a finger makes. A tab the user added
// opens a link, so it waits for Spotify's link dispatcher as well.
#import "Core/SGCore.h"
#import "BarTabs.h"
#import "StartPage.h"
#import "TabItems.h"

// The bar fills up over a few passes. A tab that is not on it this long after the first of them was hidden or removed,
// and Spotify stays where it started.
static const CFTimeInterval kWait = 5;

BOOL SGStartPagePending;
static CFTimeInterval sg_firstPlaced;
static BOOL sg_linksReady;

static NSString *picked(void) {
    NSString *tab = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyStartPage];
    return [tab isKindOfClass:NSString.class] && tab.length ? tab : nil;
}

static BOOL isOpen(UIView *item) {
    UILabel *label = (UILabel *)SGFirstView(item, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && ((UILabel *)view).text.length;
    });
    return label && SGTabLabelActive(label);
}

static void openTab(void) {
    if (!SGStartPagePending) return;
    if (sg_firstPlaced && CACurrentMediaTime() - sg_firstPlaced > kWait) {
        SGStartPagePending = NO;
        SGLog(@"start page: the tab is not on the bar, staying on Spotify's own");
        return;
    }
    UIView *item = SGBarTab(picked());
    if (!item || item.hidden) return;
    if (!SGBarTabHasPage(item)) {
        SGStartPagePending = NO;
        SGLog(@"start page: the tab opens no page any more, staying on Spotify's own");
        return;
    }
    BOOL added = [item isKindOfClass:UIControl.class];
    if (added && !sg_linksReady) return;
    if (!added && isOpen(item)) {
        SGStartPagePending = NO;
        return;
    }
    [UIView performWithoutAnimation:^{
        // An item whose tap is not wired up yet is tried again on the bar's next pass. Settled before the tap, as what
        // it opens goes through the hooks below.
        if (!SGTabRouteTap(item, NO)) return;
        SGStartPagePending = NO;
        if (!SGTabRouteTap(item, YES)) return;
        [NSNotificationCenter.defaultCenter postNotificationName:SGStartPageOpenedNotification object:item];
        SGLog(@"start page: opened %@", SGBarTabID(item));
    }];
}

void SGStartPageTabsPlaced(void) {
    if (!SGStartPagePending) return;
    if (!sg_firstPlaced) sg_firstPlaced = CACurrentMediaTime();
    // Out of the layout pass this is called from: the tap changes the page under it.
    dispatch_async(dispatch_get_main_queue(), ^{ openTab(); });
}

void SGStartPageGiveUp(void) {
    if (!SGStartPagePending) return;
    SGStartPagePending = NO;
    SGLog(@"start page: this launch has a page of its own, or the user went first");
}

%group StartPage
%hook SGStartSceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    // Reading the links and activities hands Links.x the ones it takes over, which gives up through it.
    if (options.URLContexts.count || options.userActivities.count || options.notificationResponse
        || options.shortcutItem || options.handoffUserActivityType) SGStartPageGiveUp();
    %orig;
}

// The same arriving after the scene connected and before the start page opened.
- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)contexts {
    SGStartPageGiveUp();
    %orig;
}

- (void)scene:(UIScene *)scene continueUserActivity:(NSUserActivity *)activity {
    SGStartPageGiveUp();
    %orig;
}

- (void)windowScene:(UIWindowScene *)scene performActionForShortcutItem:(UIApplicationShortcutItem *)item completionHandler:(void (^)(BOOL))done {
    SGStartPageGiveUp();
    %orig;
}
%end

// A notification tapped after the scene connected.
%hook SGStartAppDelegate
- (void)userNotificationCenter:(id)center didReceiveNotificationResponse:(id)response withCompletionHandler:(void (^)(void))done {
    SGStartPageGiveUp();
    %orig;
}
%end

%hook UIApplication
- (void)sendEvent:(UIEvent *)event {
    if (SGStartPagePending) {
        BOOL began = event.type == UIEventTypePresses;
        for (UITouch *touch in event.allTouches) if (touch.phase == UITouchPhaseBegan) began = YES;
        if (began) SGStartPageGiveUp();
    }
    %orig;
}
%end

%hook SPTLinkDispatcherImplementation
- (void)setMainUILoaded:(BOOL)loaded {
    %orig;
    sg_linksReady = loaded;
    if (loaded && SGStartPagePending) dispatch_async(dispatch_get_main_queue(), ^{ openTab(); });
}
%end
%end

// A page opened with no touch, by VoiceOver or a keyboard: anything over a tab's first page.
%group StartPagePushes
%hook SPNavigationController
- (void)pushViewController:(UIViewController *)page animated:(BOOL)animated {
    if (((UINavigationController *)self).viewControllers.count) SGStartPageGiveUp();
    %orig;
}
%end
%end

%ctor {
    if (!picked()) return;
    // Without the scene's own say a link could be opened over, so a host that lacks a method keeps its own start.
    Class scene = NSClassFromString(@"MusicApp_ContainerWiring.SpotifySceneDelegate"), links = NSClassFromString(@"SPTLinkDispatcherImplementation");
    for (NSString *name in @[@"scene:willConnectToSession:options:", @"scene:openURLContexts:", @"scene:continueUserActivity:",
                             @"windowScene:performActionForShortcutItem:completionHandler:"]) {
        if (class_getInstanceMethod(scene, NSSelectorFromString(name))) continue;
        SGLog(@"start page: the scene delegate has no %@", name);
        return;
    }
    Class app = NSClassFromString(@"MusicApp_ContainerWiring.SpotifyAppDelegate");
    if (!class_getInstanceMethod(app, NSSelectorFromString(@"userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:"))) {
        SGLog(@"start page: the app delegate takes no notification taps");
        return;
    }
    if (!class_getInstanceMethod(links, @selector(setMainUILoaded:))) return;
    SGStartPagePending = YES;
    %init(StartPage, SGStartSceneDelegate = scene, SGStartAppDelegate = app);
    if (NSClassFromString(@"SPNavigationController")) %init(StartPagePushes);
}
