// Shared/Gestures/TapActionStore.m and TapActions.x, Shared/Navigation/BarTabs.m, TabRoute.m and StartPage.x over
// stand-ins for Spotify's tab items, now playing bar, delegates, page stack and link dispatcher.
#import <UIKit/UIKit.h>
#import "Core/SGPrefs.h"
#import "Shared/Gestures/TapActions.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Navigation/BarTabs.h"
#import "Shared/Navigation/StartPage.h"
#import "Shared/Navigation/StockNavbar.h"
#import "Shared/Navigation/TabItems.h"
#import "../harness-fail.h"
#import <objc/message.h>

static BOOL redesigned = YES;
static int performed, haptics;
static SGGestureAction lastAction;
static NSString *opened;
BOOL SGRedesignedUI(void) { return redesigned; }
void SGLog(NSString *format, ...) {}
void SGLogLong(NSString *tag, NSString *text) {}
void SGRequireClasses(NSArray *names) {}
void SGPlayFeedback(SGFeedback feedback) { haptics++; }
void SGKeyboardOpenSearch(void) { opened = @"search"; }
BOOL SGOpenSpotifyURI(NSURL *uri) { opened = uri.absoluteString; return YES; }
void SGGesturePerform(SGGestureAction action, BOOL tell) { lastAction = action; performed++; }

// Spotify's item answers its recognizer through this class (TabRoute.m takes no other).
__attribute__((objc_runtime_name("_TtC23NavigationUI_TabBarImpl19TabBarItemElementUI")))
@interface ItemElement : NSObject
@property (nonatomic) int taps;
@end
@implementation ItemElement
- (void)handleTap { self.taps++; }
@end

__attribute__((objc_runtime_name("_TtC18NowPlaying_BarImpl27NowPlayingBarViewController")))
@interface NowPlayingBar : UIViewController
@property (nonatomic) int opens;
@end
@implementation NowPlayingBar
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; }
- (void)didPerformTap { self.opens++; }
@end

static int delivered;
__attribute__((objc_runtime_name("_TtC24MusicApp_ContainerWiring20SpotifySceneDelegate")))
@interface SceneDelegate : NSObject
@end
@implementation SceneDelegate
- (void)scene:(id)scene willConnectToSession:(id)session options:(id)options { delivered++; }
- (void)scene:(id)scene openURLContexts:(id)contexts { delivered++; }
- (void)scene:(id)scene continueUserActivity:(id)activity { delivered++; }
- (void)windowScene:(id)scene performActionForShortcutItem:(id)item completionHandler:(id)done { delivered++; }
@end

__attribute__((objc_runtime_name("_TtC24MusicApp_ContainerWiring18SpotifyAppDelegate")))
@interface AppDelegate : NSObject
@end
@implementation AppDelegate
- (void)userNotificationCenter:(id)center didReceiveNotificationResponse:(id)response withCompletionHandler:(id)done { delivered++; }
@end

@interface SPNavigationController : NSObject
@property (nonatomic) NSArray *viewControllers;
@end
@implementation SPNavigationController
- (void)pushViewController:(id)page animated:(BOOL)animated {
    self.viewControllers = [self.viewControllers ?: @[] arrayByAddingObject:page];
}
@end

// UIKit's own delivery of an event is out before the hooks go in: there is no application to deliver one.
@interface UIApplication (NoDelivery)
@end
@implementation UIApplication (NoDelivery)
+ (void)load {
    class_replaceMethod(self, @selector(sendEvent:), imp_implementationWithBlock(^(id app, id event) {}), "v@:@");
}
@end

@interface Finger : NSObject
@property (nonatomic) UITouchPhase phase;
@end
@implementation Finger
@end
@interface Event : NSObject
@property (nonatomic) UIEventType type;
@property (nonatomic) NSSet *allTouches;
@end
@implementation Event
@end

static void touch(UITouchPhase phase) {
    static id app;
    if (!app) app = class_createInstance(UIApplication.class, 0);
    Finger *finger = [Finger new];
    finger.phase = phase;
    Event *event = [Event new];
    event.allTouches = [NSSet setWithObject:finger];
    ((void (*)(id, SEL, id))class_getMethodImplementation(UIApplication.class, @selector(sendEvent:)))(app, @selector(sendEvent:), event);
}

@interface SPTLinkDispatcherImplementation : NSObject
@end
@implementation SPTLinkDispatcherImplementation
- (void)setMainUILoaded:(BOOL)loaded {}
@end

// What UIKit's connection options answer, which only UIKit can make.
@interface Options : NSObject
@property (nonatomic) NSSet *URLContexts, *userActivities;
@property (nonatomic) id notificationResponse, shortcutItem;
@property (nonatomic) NSString *handoffUserActivityType;
@end
@implementation Options
@end

@interface AddedTab : UIControl
@property (nonatomic) int taps;
@end
@implementation AddedTab
- (void)tapped {}
// UIKit passes an action on through the application, which a command line program has none of.
- (void)sendAction:(SEL)action to:(id)target forEvent:(UIEvent *)event { self.taps++; }
@end

static void settle(NSTimeInterval seconds) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static UIView *row;
static UIView *item(NSString *title, ItemElement *element, CGFloat white) {
    UIView *view = [UIView new];
    UILabel *label = [UILabel new];
    label.text = title;
    label.textColor = [UIColor colorWithWhite:white alpha:1];
    [view addSubview:label];
    [view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:element action:@selector(handleTap)]];
    [row addSubview:view];
    return view;
}

#pragma mark - the start page

static void place(NSString *title, UIView *view) {
    SGBarTabPlaced(SGBarStockTabID(title, SGStockNavbarPage(title)), nil, view);
}

static void startPage(NSString *way) {
    ItemElement *home = [ItemElement new], *search = [ItemElement new];
    UIView *homeItem = item(@"홈", home, 1), *searchItem = item(@"검색하기", search, 0xB3 / 255.0);
    AddedTab *added = [AddedTab new];
    [added addTarget:added action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:added];
    NSString *link = [way isEqual:@"queue"] ? @"spotify:now-playing:queue" : [way isEqual:@"create"] ? @"spotify:create-menu"
        : [way isEqual:@"recognition"] ? @"retrine:music-recognition" : @"spotify:collection:tracks";
    void (^pass)(void) = ^{
        place(@"홈", homeItem);
        place(@"검색하기", searchItem);
        SGBarTabPlaced(@"added-tab", link, added);
        SGStartPageTabsPlaced();
        settle(0.05);
    };
    SceneDelegate *scene = [SceneDelegate new];
    if ([way isEqual:@"stock"]) {
        HARNESS_CHECK(!SGStartPagePending);
        pass();
        [scene scene:nil openURLContexts:nil];
        HARNESS_CHECK(!home.taps && !search.taps && !added.taps && delivered == 1);
        return;
    }
    HARNESS_CHECK(SGStartPagePending);
    if ([way isEqual:@"opens"]) {
        [scene scene:nil willConnectToSession:nil options:[Options new]];
        HARNESS_CHECK(SGStartPagePending && delivered == 1);
        // What a launch does by itself: a tab's first page, and a touch that began elsewhere.
        SPNavigationController *stack = [SPNavigationController new];
        [stack pushViewController:@"home" animated:NO];
        touch(UITouchPhaseEnded);
        SGStartPageTabsPlaced();   // a pass before Spotify's items have their labels
        settle(0.05);
        HARNESS_CHECK(SGStartPagePending);
        pass();
        HARNESS_CHECK(search.taps == 1 && !home.taps && !SGStartPagePending);
        pass();
        HARNESS_CHECK(search.taps == 1);
    } else if ([way isEqual:@"open-already"]) {
        pass();
        HARNESS_CHECK(!home.taps && !SGStartPagePending);
    } else if ([way isEqual:@"added"]) {
        pass();
        HARNESS_CHECK(!added.taps && SGStartPagePending);
        [[SPTLinkDispatcherImplementation new] setMainUILoaded:YES];
        settle(0.05);
        HARNESS_CHECK(added.taps == 1 && !SGStartPagePending);
    } else if ([way isEqual:@"touched-before-links"] || [way isEqual:@"queue"] || [way isEqual:@"create"] || [way isEqual:@"recognition"]) {
        pass();
        if ([way hasPrefix:@"touched"]) touch(UITouchPhaseBegan);
        HARNESS_CHECK(!SGStartPagePending);
        [[SPTLinkDispatcherImplementation new] setMainUILoaded:YES];
        pass();
        HARNESS_CHECK(!added.taps && !home.taps && !search.taps);
    } else if ([way isEqual:@"hidden"]) {
        searchItem.hidden = YES;
        pass();
        HARNESS_CHECK(!search.taps && SGStartPagePending);
        settle(5.1);
        pass();
        HARNESS_CHECK(!SGStartPagePending);
        searchItem.hidden = NO;
        pass();
        HARNESS_CHECK(!search.taps && !home.taps);
    } else {
        Options *options = [Options new];
        if ([way isEqual:@"link"]) [scene scene:nil openURLContexts:nil];
        else if ([way isEqual:@"activity"]) [scene scene:nil continueUserActivity:nil];
        else if ([way isEqual:@"shortcut"]) [scene windowScene:nil performActionForShortcutItem:nil completionHandler:nil];
        else if ([way isEqual:@"touch"]) { touch(UITouchPhaseBegan); delivered++; }
        else if ([way isEqual:@"tap-unseen"]) { SGTapWaits(@"tab:home", ^{}, nil); delivered++; }
        else if ([way isEqual:@"notification"])
            [[AppDelegate new] userNotificationCenter:nil didReceiveNotificationResponse:nil withCompletionHandler:nil];
        else if ([way isEqual:@"push"]) {
            SPNavigationController *stack = [SPNavigationController new];
            stack.viewControllers = @[@"home"];
            [stack pushViewController:@"album" animated:YES];
            delivered += stack.viewControllers.count == 2;
        }
        else if ([way isEqual:@"taken-over"]) { SGStartPageGiveUp(); delivered++; }
        else {
            if ([way isEqual:@"connect-notification"]) options.notificationResponse = @"response";
            else if ([way isEqual:@"connect-shortcut"]) options.shortcutItem = @"shortcut";
            else HARNESS_FAIL(@"no such start: %@", way);
            [scene scene:nil willConnectToSession:nil options:options];
        }
        HARNESS_CHECK(delivered == 1 && !SGStartPagePending);
        pass();
        HARNESS_CHECK(!search.taps && !home.taps);
    }
}

#pragma mark - the bar's tabs and their taps

static void tabs(void) {
    HARNESS_CHECK([SGBarStockTabID(@"홈", SGStockNavbarPage(@"홈")) isEqual:@"tab:home"]);
    HARNESS_CHECK([SGBarStockTabID(@"Suche", SGStockNavbarPage(@"Suche")) isEqual:@"tab:search"]);
    HARNESS_CHECK([SGBarStockTabID(@"Search", @"spotify:find") isEqual:@"tab:search"]);
    HARNESS_CHECK([SGBarStockTabID(@"Your Library", @"spotify:collection") isEqual:@"tab:collection"]);
    HARNESS_CHECK([SGBarStockTabID(@"Create", @"spotify:internal:playlist-creation-container") isEqual:@"tab:create"]);
    HARNESS_CHECK([SGBarStockTabID(@"Premium", @"spotify:upsell:premium_in_app_destination") isEqual:@"tab:upsell"]);
    HARNESS_CHECK([SGBarStockTabID(@"New one", nil) isEqual:@"New one"]);

    UIView *view = [UIView new];
    [row addSubview:view];
    SGBarTabPlaced(@"tab:home", nil, view);
    SGBarTabPlaced(@"tab:search", nil, view);
    HARNESS_CHECK(SGBarTab(@"tab:search") == view && [SGBarTabID(view) isEqual:@"tab:search"] && !SGBarTab(@"tab:home"));
    [view removeFromSuperview];
    HARNESS_CHECK(!SGBarTab(@"tab:search") && !SGBarTab(@"never"));

    NSArray *pages = SGBarTabsWithPage(@[@{@"id": @"tab:home"}, @{@"id": @"tab:create"}, @{@"id": @"tab:upsell"},
        @{@"id": @"own", @"uri": @"spotify:collection:tracks"}, @{@"id": @"queue", @"uri": @"spotify:now-playing:queue"},
        @{@"id": @"recognition", @"uri": @"spotify:retrine:music-recognition"}]);
    HARNESS_CHECK([[pages valueForKey:@"id"] isEqual:(@[@"tab:home", @"own"])]);
}

static void store(NSArray *list) {
    if (list) [NSUserDefaults.standardUserDefaults setObject:list forKey:@"spotifyglass.taps"];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:@"spotifyglass.taps"];
}

static void waits(void) {
    __block int singles = 0, twices = 0;
    void (^single)(void) = ^{ singles++; };
    void (^twice)(void) = ^{ twices++; };
    HARNESS_CHECK(!SGTapAnySet() && !SGTapWaits(@"tab:home", single, nil));
    SGSetTapAction(@"tab:search", SGTapDouble, SGTapQueue);
    SGSetTapAction(@"tab:search", SGTapHold, SGGestureLike);
    SGSetTapAction(@"tab:home", SGTapHold, SGGestureLike);
    HARNESS_CHECK(SGTapActionOf(@"tab:search", SGTapDouble) == SGTapQueue && SGTapActionOf(@"tab:search", SGTapHold) == SGGestureLike);
    HARNESS_CHECK(!SGTapActionOf(@"tab:home", SGTapHold) && !SGTapActionOf(@"own", SGTapDouble));
    HARNESS_CHECK(!SGTapWaits(@"own", single, nil) && !SGTapWaits(nil, single, nil));
    HARNESS_CHECK(SGTapWaits(@"tab:search", single, twice) && !singles);
    settle(0.4);
    HARNESS_CHECK(singles == 1 && !opened && !twices);
    SGTapWaits(@"tab:search", single, twice);
    SGTapWaits(@"tab:search", single, twice);
    settle(0.4);
    HARNESS_CHECK(singles == 1 && [opened isEqual:@"spotify:now-playing:queue"] && twices == 1);
    // A tap on another tab drops the waiting one; one on the now playing bar runs it at once, and only once.
    SGTapWaits(@"tab:search", single, nil);
    SGTapWaits(@"own", single, nil);
    settle(0.4);
    HARNESS_CHECK(singles == 1);
    SGTapWaits(@"tab:search", single, nil);
    SGTapWaits(SGTapNowPlayingBar, single, nil);
    HARNESS_CHECK(singles == 2);
    settle(0.4);
    HARNESS_CHECK(singles == 2);
    // Lyrics are the redesign's; the native look keeps the pick and does nothing with it.
    SGSetTapAction(@"own", SGTapDouble, SGTapLyrics);
    HARNESS_CHECK(SGTapActionOf(@"own", SGTapDouble) == SGTapLyrics);
    redesigned = NO;
    HARNESS_CHECK(!SGTapWaits(@"own", single, nil) && SGTapPickedOf(@"own", SGTapDouble) == SGTapLyrics);
    SGSetTapAction(@"own", SGTapDouble, 104);
    HARNESS_CHECK([SGTapActionChoices(NO) containsObject:@104] && [SGTapActionChoices(YES) containsObject:@104]);
    SGTapPerform(@"own", SGTapDouble);
    HARNESS_CHECK([opened isEqual:@"retrine:music-recognition"]);
    redesigned = YES;
    SGSetTapAction(@"own", SGTapDouble, SGGestureNothing);
    SGSetTapAction(@"tab:search", SGTapDouble, SGGestureNothing);
    SGSetTapAction(@"tab:search", SGTapHold, SGGestureNothing);
    SGSetTapAction(@"tab:home", SGTapHold, SGGestureNothing);
    HARNESS_CHECK(!SGTapAnySet());

    // Lists from a settings file edited by hand, or another build's.
    store(@[@"text", @7, @{@"double": @8}, @{@"place": @3, @"double": @8}, @{@"place": @"tab:search", @"double": @"8", @"hold": @[@8]},
            @{@"place": @"tab:collection", @"double": @50, @"hold": @(-1)}, @{@"place": @"own", @"double": @102, @"hold": @8}]);
    HARNESS_CHECK(!SGTapActionOf(@"tab:search", SGTapDouble) && !SGTapActionOf(@"tab:search", SGTapHold));
    HARNESS_CHECK(!SGTapActionOf(@"tab:collection", SGTapDouble) && !SGTapActionOf(@"tab:collection", SGTapHold));
    HARNESS_CHECK(!SGTapActionOf(@"own", SGTapDouble) && SGTapActionOf(@"own", SGTapHold) == 8);
    HARNESS_CHECK([SGTapActionName(50) isEqual:@"Nothing"] && [SGTapActionName(-1) isEqual:@"Nothing"] && [SGTapActionName(8) isEqual:@"Like"]);
    store(nil);
    // The numbers already stored for the player's double tap zones.
    HARNESS_CHECK(SGGestureSeekBack == 1 && SGGesturePlayPause == 3 && SGGestureRepeat == 7 && SGGestureLike == 8);
    HARNESS_CHECK([SGGestureActionNames()[7] isEqual:@"Repeat"] && [SGGestureActionNames()[8] isEqual:@"Like"]);
}

static void nowPlayingBar(void) {
    opened = nil;
    NowPlayingBar *bar = [NowPlayingBar new];
    bar.view.frame = CGRectMake(0, 0, 300, 60);
    [bar viewDidLayoutSubviews];
    HARNESS_CHECK(!bar.view.gestureRecognizers.count && !bar.view.accessibilityCustomActions.count);
    [bar didPerformTap];
    HARNESS_CHECK(bar.opens == 1);

    SGSetTapAction(SGTapNowPlayingBar, SGTapDouble, SGTapSearch);
    SGSetTapAction(SGTapNowPlayingBar, SGTapHold, SGGestureNextTrack);
    [bar viewDidLayoutSubviews];
    [bar viewDidLayoutSubviews];
    HARNESS_CHECK(bar.view.gestureRecognizers.count == 1);
    NSArray *spoken = [bar.view.accessibilityCustomActions valueForKey:@"name"];
    HARNESS_CHECK([spoken isEqual:(@[@"Search with keyboard", @"Next track"])]);
    [bar didPerformTap];
    HARNESS_CHECK(bar.opens == 1);
    settle(0.4);
    HARNESS_CHECK(bar.opens == 2 && !opened);
    [bar didPerformTap];
    [bar didPerformTap];
    settle(0.4);
    HARNESS_CHECK(bar.opens == 2 && [opened isEqual:@"search"]);
    SGTapHeld(SGTapNowPlayingBar);
    HARNESS_CHECK(haptics == 1 && performed == 1 && lastAction == SGGestureNextTrack);

    // Set back: the hold takes no touch, VoiceOver offers nothing and a tap is immediate again.
    store(nil);
    [bar viewDidLayoutSubviews];
    UIGestureRecognizer *hold = bar.view.gestureRecognizers.firstObject;
    HARNESS_CHECK(![hold.delegate gestureRecognizer:hold shouldReceiveTouch:[UITouch new]]);
    HARNESS_CHECK(!bar.view.accessibilityCustomActions.count);
    [bar didPerformTap];
    HARNESS_CHECK(bar.opens == 3);
}

static NSUInteger tapReads;
@interface NSUserDefaults (Counted)
@end
@implementation NSUserDefaults (Counted)
- (NSArray *)counted_arrayForKey:(NSString *)key {
    tapReads += [key isEqual:@"spotifyglass.taps"];
    return [self counted_arrayForKey:key];
}
@end

// A pass of the bar with nothing changed reads no setting and leaves the spoken actions as they are; a write made
// past the settings pages, as an import's are, is taken up by the next pass.
static void quiet(void) {
    method_exchangeImplementations(class_getInstanceMethod(NSUserDefaults.class, @selector(arrayForKey:)),
                                   class_getInstanceMethod(NSUserDefaults.class, @selector(counted_arrayForKey:)));
    store(@[@{@"place": @"nowPlayingBar", @"double": @4}]);
    NowPlayingBar *bar = [NowPlayingBar new];
    bar.view.frame = CGRectMake(0, 0, 300, 60);
    [bar viewDidLayoutSubviews];
    UIAccessibilityCustomAction *action = bar.view.accessibilityCustomActions.firstObject;
    HARNESS_CHECK([action.name isEqual:@"Next track"] && tapReads);
    tapReads = 0;
    for (int i = 0; i < 20; i++) [bar viewDidLayoutSubviews];
    HARNESS_CHECK(!tapReads && bar.view.accessibilityCustomActions.firstObject == action);
    store(@[@{@"place": @"nowPlayingBar", @"double": @5}]);
    [bar viewDidLayoutSubviews];
    HARNESS_CHECK([bar.view.accessibilityCustomActions.firstObject.name isEqual:@"Previous track"]);
    store(@[@{@"place": @"nowPlayingBar", @"hold": @5}]);
    [bar viewDidLayoutSubviews];
    action = bar.view.accessibilityCustomActions.firstObject;
    lastAction = SGGestureNothing;
    HARNESS_CHECK(action.actionHandler && action.actionHandler(action) && lastAction == SGGesturePreviousTrack);
    store(nil);
    [bar viewDidLayoutSubviews];
    HARNESS_CHECK(!bar.view.accessibilityCustomActions.count);
}

// A finger's tap on one of Spotify's items: the mod's recognizer when it takes the touch, as Spotify's waits for it to
// fail, else Spotify's.
static void tapItem(UIView *view, ItemElement *element) {
    for (UIGestureRecognizer *tap in view.gestureRecognizers) {
        if (![tap isKindOfClass:UITapGestureRecognizer.class] || !tap.delegate) continue;
        if (![tap.delegate gestureRecognizer:tap shouldReceiveTouch:[UITouch new]]) continue;
        ((void (*)(id, SEL, id))objc_msgSend)(tap.delegate, NSSelectorFromString(@"tapped:"), tap);
        return;
    }
    [element handleTap];
}

static void lastTapWins(void) {
    ItemElement *search = [ItemElement new], *library = [ItemElement new];
    UIView *searchItem = item(@"Search", search, 1), *libraryItem = item(@"Your Library", library, 0.7);
    __block int own = 0;
    void (^openOwn)(void) = ^{ own++; };
    store(@[@{@"place": @"tab:search", @"double": @101}, @{@"place": @"own", @"double": @101}]);
    SGTapAttach(searchItem, @"tab:search");
    SGTapAttach(libraryItem, @"tab:collection");

    opened = nil;
    tapItem(searchItem, search);
    HARNESS_CHECK(!search.taps);
    settle(0.4);
    HARNESS_CHECK(search.taps == 1 && !opened);
    tapItem(searchItem, search);
    tapItem(searchItem, search);
    settle(0.4);
    HARNESS_CHECK(search.taps == 1 && [opened isEqual:@"spotify:now-playing:queue"]);

    // Held back on one of Spotify's tabs or the user's own, then a tab with no double tap of its own, which opens at once.
    tapItem(searchItem, search);
    tapItem(libraryItem, library);
    HARNESS_CHECK(library.taps == 1);
    settle(0.4);
    HARNESS_CHECK(search.taps == 1 && library.taps == 1);
    HARNESS_CHECK(SGTapWaits(@"own", openOwn, nil));
    tapItem(libraryItem, library);
    HARNESS_CHECK(library.taps == 2);
    settle(0.4);
    HARNESS_CHECK(!own && library.taps == 2);
    tapItem(searchItem, search);
    HARNESS_CHECK(!SGTapWaits(@"plain", openOwn, nil));
    settle(0.4);
    HARNESS_CHECK(search.taps == 1);
    store(nil);
}

// Spotify's item in the native look: the taps are the mod's own recognizer's, and passing a tap on never sends it.
static void attached(void) {
    ItemElement *element = [ItemElement new];
    UIView *view = item(@"Search", element, 1);
    SGTapAttach(view, @"tab:search");
    HARNESS_CHECK(view.gestureRecognizers.count == 1);
    SGSetTapAction(@"tab:search", SGTapDouble, SGTapQueue);
    SGSetTapAction(@"tab:search", SGTapHold, SGGestureLike);
    SGTapAttach(view, @"tab:search");
    SGTapAttach(view, @"tab:search");
    HARNESS_CHECK(view.gestureRecognizers.count == 3);
    HARNESS_CHECK(SGTabRouteTap(view, YES) && element.taps == 1);
    store(nil);
}

static void swipes(void) {
    opened = nil;
    performed = 0;
    haptics = 0;
    lastAction = SGGestureNothing;
    HARNESS_CHECK(SGTapTakesSwipeSide(@"tab:search") && SGTapTakesSwipeSide(@"retrine.radio") && !SGTapTakesSwipeSide(SGTapNowPlayingBar));

    SGSetTapAction(@"tab:search", SGTapSwipeUp, SGTapQueue);
    SGSetTapAction(@"tab:search", SGTapSwipeSide, SGGestureNextTrack);
    SGSetTapAction(@"retrine.radio", SGTapSwipeUp, SGTapSearch);
    SGSetTapAction(SGTapNowPlayingBar, SGTapSwipeUp, SGGesturePlayPause);
    SGSetTapAction(SGTapNowPlayingBar, SGTapSwipeSide, SGGestureNextTrack);
    HARNESS_CHECK(SGTapActionOf(@"tab:search", SGTapSwipeUp) == SGTapQueue);
    HARNESS_CHECK(SGTapActionOf(@"tab:search", SGTapSwipeSide) == SGGestureNextTrack);
    HARNESS_CHECK(SGTapActionOf(@"retrine.radio", SGTapSwipeUp) == SGTapSearch);
    HARNESS_CHECK(SGTapActionOf(SGTapNowPlayingBar, SGTapSwipeUp) == SGGesturePlayPause);
    HARNESS_CHECK(SGTapActionOf(SGTapNowPlayingBar, SGTapSwipeSide) == SGGestureNothing);

    SGTapSwiped(@"tab:search", SGTapSwipeUp);
    HARNESS_CHECK(haptics == 1 && [opened isEqual:@"spotify:now-playing:queue"]);
    SGTapSwiped(@"tab:search", SGTapSwipeSide);
    HARNESS_CHECK(haptics == 2 && performed == 1 && lastAction == SGGestureNextTrack);
    SGTapSwiped(SGTapNowPlayingBar, SGTapSwipeSide);
    HARNESS_CHECK(haptics == 2 && performed == 1);

    ItemElement *el = [ItemElement new];
    UIView *tab = item(@"Search", el, 1);
    SGTapAttach(tab, @"tab:search");
    int swipeCount = 0;
    for (UIGestureRecognizer *r in tab.gestureRecognizers) {
        if ([r isKindOfClass:UISwipeGestureRecognizer.class]) {
            swipeCount++;
            HARNESS_CHECK([r.delegate gestureRecognizer:r shouldReceiveTouch:[UITouch new]]);
        }
    }
    HARNESS_CHECK(swipeCount == 3);

    NowPlayingBar *bar = [NowPlayingBar new];
    bar.view.frame = CGRectMake(0, 0, 300, 60);
    [bar viewDidLayoutSubviews];
    int barSwipes = 0;
    for (UIGestureRecognizer *r in bar.view.gestureRecognizers) {
        if ([r isKindOfClass:UISwipeGestureRecognizer.class]) {
            barSwipes++;
            HARNESS_CHECK(((UISwipeGestureRecognizer *)r).direction == UISwipeGestureRecognizerDirectionUp);
            HARNESS_CHECK([r.delegate gestureRecognizer:r shouldReceiveTouch:[UITouch new]]);
        }
    }
    HARNESS_CHECK(barSwipes == 1);
    NSArray *spoken = [bar.view.accessibilityCustomActions valueForKey:@"name"];
    HARNESS_CHECK([spoken isEqual:(@[@"Play or pause"])]);

    store(nil);
    for (UIGestureRecognizer *r in tab.gestureRecognizers) {
        if ([r isKindOfClass:UISwipeGestureRecognizer.class])
            HARNESS_CHECK(![r.delegate gestureRecognizer:r shouldReceiveTouch:[UITouch new]]);
    }
    [bar viewDidLayoutSubviews];
    HARNESS_CHECK(!bar.view.accessibilityCustomActions.count);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *way = argc > 1 ? @(argv[1]) : @"taps";
        row = [UIView new];
        if ([way isEqual:@"taps"]) {
            store(nil);
            tabs();
            waits();
            nowPlayingBar();
            quiet();
            attached();
            lastTapWins();
            swipes();
        } else startPage(way);
        printf("tap actions, %s: ok\n", way.UTF8String);
    }
    return 0;
}
