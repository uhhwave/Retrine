#import "landscape-lifecycle.h"
#import "../harness-fail.h"
#import "Redesigned/Player/Player.h"
#import "Shared/Player/PlayerEvents.h"
#import "Redesigned/Lyrics/LyricsTools.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "title-notification-stubs.h"
#import <objc/runtime.h>

extern double landscapeSeek;
@interface SGRLandscapeLyricsController : UIViewController <SGPlayerStateObserver>
- (void)rest;
- (void)wake;
@end

static NSInteger subscriptions = 1; // An independent UIKit client stays subscribed.
@implementation LandscapeDevice
+ (instancetype)currentDevice {
    static LandscapeDevice *device;
    if (!device) device = [self new];
    return device;
}
- (UIUserInterfaceIdiom)userInterfaceIdiom {
    return getenv("LANDSCAPE_DEVICE") && !strcmp(getenv("LANDSCAPE_DEVICE"), "phone") ? UIUserInterfaceIdiomPhone : UIUserInterfaceIdiomPad;
}
- (void)beginGeneratingDeviceOrientationNotifications { HARNESS_CHECK(NSThread.isMainThread && ++subscriptions == 2); }
- (void)endGeneratingDeviceOrientationNotifications { HARNESS_CHECK(NSThread.isMainThread && --subscriptions == 1); }
@end

@interface _TtC19NowPlaying_ViewImpl24NowPlayingViewController : UIViewController
@end
@implementation _TtC19NowPlaying_ViewImpl24NowPlayingViewController
@end

static void post(NSNotificationName name) {
    [NSNotificationCenter.defaultCenter postNotificationName:name object:nil];
}
static void settings(BOOL lyrics, BOOL player) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyLyricsLandscape:@(lyrics), SGRKeyPlayerLandscape:@(player)}
                                                  forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
}
static UIWindow *landscape(UIWindowScene *scene) {
    for (UIWindow *window in scene.windows)
        if (window.userInteractionEnabled && !window.hidden &&
            [window.rootViewController isKindOfClass:NSClassFromString(@"SGRLandscapeLyricsController")]) return window;
    return nil;
}

static void options(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerLandscape:@YES, SGRKeyLyricsLandscape:@NO,
        SGRKeyLandscapeClock:@(enabled), SGRKeyLandscapeProgress:@(enabled), SGRKeyLandscapeTapOnly:@(enabled),
        SGRKeyLandscapeLyricsFirst:@(enabled), SGRKeyLandscapeAwake:@(enabled)} forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
}

static void checkDetails(UIWindowScene *scene) {
    UIApplication *app = UIApplication.sharedApplication;
    SGRPlayerShowLandscape(NO);
    SGTitleHarnessLyricsClosed = YES;
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    SGRPlayerShowLandscape(YES);
    SGRLandscapeLyricsController *screen = (id)landscape(scene).rootViewController;
    [screen loadViewIfNeeded];
    UIView *stage = [screen valueForKey:@"_stage"];
    UILabel *clock = [screen valueForKey:@"_clock"];
    UISlider *progress = [screen valueForKey:@"_progress"];
    HARNESS_CHECK(screen && !stage.alpha && clock.hidden && progress.hidden);
    HARNESS_CHECK(!app.idleTimerDisabled);
    SGRPlayerShowLandscape(NO);
    options(YES);
    HARNESS_CHECK(!app.idleTimerDisabled);
    SGRPlayerShowLandscape(YES);
    screen = (id)landscape(scene).rootViewController;
    [screen loadViewIfNeeded];
    [screen viewDidAppear:NO];
    stage = [screen valueForKey:@"_stage"];
    clock = [screen valueForKey:@"_clock"];
    progress = [screen valueForKey:@"_progress"];
    HARNESS_CHECK(stage.superview && !SGRPlayerLyricsOpen() && app.idleTimerDisabled);
    SGTitleHarnessLoading = YES;
    SGRPlayerLandscapeLinesChanged();
    HARNESS_CHECK(!stage.alpha);
    SGTitleHarnessLoading = NO;
    SGTitleHarnessMissingLines = YES;
    SGRPlayerLandscapeLinesChanged();
    HARNESS_CHECK(!stage.alpha);
    SGTitleHarnessMissingLines = NO;
    SGRPlayerLandscapeLinesChanged();
    HARNESS_CHECK(stage.alpha && stage.superview && !SGRPlayerLyricsOpen());
    NSTimer *wall = [screen valueForKey:@"_clockTimer"], *tick = [screen valueForKey:@"_progressTimer"];
    HARNESS_CHECK(!clock.hidden && clock.text.length && wall.valid && tick.valid && !progress.hidden && progress.value == 30);
    clock.text = nil;
    [wall fire];
    HARNESS_CHECK(clock.text.length);
    [SGPlayerState() setValue:@64 forKey:@"position"];
    [tick fire];
    UILabel *elapsed = [screen valueForKey:@"_elapsed"], *remaining = [screen valueForKey:@"_remaining"];
    HARNESS_CHECK(progress.value == 64 && [elapsed.text isEqual:@"1:04"] && [remaining.text isEqual:@"−1:56"]);
    [progress sendActionsForControlEvents:UIControlEventTouchDown];
    progress.value = 90;
    [progress sendActionsForControlEvents:UIControlEventValueChanged];
    [screen playerStateDidReport:SGPlayerState()];
    [tick fire];
    HARNESS_CHECK(progress.value == 90 && landscapeSeek == -1 && [elapsed.text isEqual:@"1:30"]);
    [progress sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(landscapeSeek == 90 && ![screen valueForKey:@"_rest"]);
    landscapeSeek = -1;
    [progress sendActionsForControlEvents:UIControlEventTouchDown];
    progress.value = 120;
    [progress sendActionsForControlEvents:UIControlEventValueChanged];
    SGTitleHarnessState(@"spotify:track:B", @"Next", @"Artist", NO);
    progress.value = 135;
    [progress sendActionsForControlEvents:UIControlEventValueChanged];
    [tick fire];
    HARNESS_CHECK(progress.value == 135 && landscapeSeek == -1);
    [progress sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(landscapeSeek == -1 && progress.value == 30);
    [progress sendActionsForControlEvents:UIControlEventTouchDown];
    progress.value = 45;
    [progress sendActionsForControlEvents:UIControlEventValueChanged];
    HARNESS_CHECK(landscapeSeek == -1);
    [progress sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(landscapeSeek == 45);
    // Catalyst inherits NSObject's no-op accessibilityIncrement. Model the adjustment without a touch.
    HARNESS_CHECK(progress.enabled);
    progress.value = 90;
    [progress sendActionsForControlEvents:UIControlEventValueChanged];
    HARNESS_CHECK(landscapeSeek > 45 && landscapeSeek == progress.value);
    puts("PASS interrupted scrub, fresh drag and accessibility adjustment");
    UIView *shield = [screen valueForKey:@"_shield"], *controls = [screen valueForKey:@"_controls"];
    [screen rest];
    HARNESS_CHECK(shield.superview && !controls.alpha && !tick.valid);
    [screen wake];
    HARNESS_CHECK(!shield.superview && controls.alpha && ![screen valueForKey:@"_rest"]);
    tick = [screen valueForKey:@"_progressTimer"];
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", YES);
    HARNESS_CHECK(!app.idleTimerDisabled && !tick.valid && progress.value == 30);
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    HARNESS_CHECK(app.idleTimerDisabled);
    for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                             UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification]) {
        BOOL sceneEvent = [name isEqual:UISceneWillDeactivateNotification] || [name isEqual:UISceneDidEnterBackgroundNotification];
        wall = [screen valueForKey:@"_clockTimer"];
        tick = [screen valueForKey:@"_progressTimer"];
        [NSNotificationCenter.defaultCenter postNotificationName:name object:sceneEvent ? scene : nil];
        HARNESS_CHECK(!app.idleTimerDisabled && !wall.valid && !tick.valid);
        [NSNotificationCenter.defaultCenter postNotificationName:sceneEvent ? UISceneDidActivateNotification : UIApplicationDidBecomeActiveNotification
                                                          object:sceneEvent ? scene : nil];
        HARNESS_CHECK(app.idleTimerDisabled);
    }
    SGTitleHarnessLyricsClosed = NO;
    options(NO);
    HARNESS_CHECK(!app.idleTimerDisabled && clock.hidden && progress.hidden && ![screen valueForKey:@"_clockTimer"]);
    NSTimer *rest = [screen valueForKey:@"_rest"];
    HARNESS_CHECK(rest.valid);
    [rest fire];
    HARNESS_CHECK(shield.superview && !controls.alpha);
    app.idleTimerDisabled = YES;
    options(YES);
    options(NO);
    HARNESS_CHECK(app.idleTimerDisabled);
    app.idleTimerDisabled = NO;
    NSObject *other = [NSObject new];
    SGRLyricsHoldAwake(other, YES);
    options(YES);
    options(NO);
    HARNESS_CHECK(app.idleTimerDisabled);
    SGRLyricsHoldAwake(other, NO);
    HARNESS_CHECK(!app.idleTimerDisabled);
    options(YES);
    wall = [screen valueForKey:@"_clockTimer"];
    tick = [screen valueForKey:@"_progressTimer"];
    HARNESS_CHECK(app.idleTimerDisabled && wall.valid && tick.valid);
    SGRKaraokeView *lyrics = [screen valueForKey:@"_lyrics"];
    SGRPlayerShowLandscape(NO);
    HARNESS_CHECK(!app.idleTimerDisabled && !wall.valid && !tick.valid && !progress.enabled);
    HARNESS_CHECK(lyrics.window && !lyrics.renderingSuspended);
    SGRPlayerShowLandscape(YES);
    [landscape(scene).rootViewController viewDidAppear:NO];
    HARNESS_CHECK(app.idleTimerDisabled);
    puts("PASS landscape lyrics-first, clock, progress, seek, hide and shared idle timer");
}

void checkLandscapeLifecycle(UIWindowScene *scene) {
    static UIWindow *window;
    if (window) return;
    window = [[UIWindow alloc] initWithWindowScene:scene];
    UIViewController *player = [_TtC19NowPlaying_ViewImpl24NowPlayingViewController new];
    window.rootViewController = player;
    [window makeKeyAndVisible];
    [player viewDidLayoutSubviews];
    LandscapeDevice *device = LandscapeDevice.currentDevice;
    device.orientation = UIDeviceOrientationLandscapeLeft;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
    settings(YES, NO);
    if (device.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
        puts("PASS iPad does not acquire or present");
        exit(0);
    }
    HARNESS_CHECK(subscriptions == 2 && landscape(scene));
    settings(YES, YES);
    settings(NO, YES);
    checkDetails(scene);
    post(UIApplicationDidBecomeActiveNotification);
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(subscriptions == 2);
    post(UIApplicationWillResignActiveNotification);
    HARNESS_CHECK(subscriptions == 1);
    post(UIApplicationDidEnterBackgroundNotification);
    post(UIApplicationWillResignActiveNotification);
    device.orientation = UIDeviceOrientationPortrait;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(subscriptions == 2 && !landscape(scene) && !UIApplication.sharedApplication.idleTimerDisabled);
    post(UIApplicationWillResignActiveNotification);
    device.orientation = UIDeviceOrientationLandscapeRight;
    settings(NO, NO);
    settings(NO, YES);
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
    Method state = class_getInstanceMethod(scene.class, @selector(activationState));
    IMP actual = method_setImplementation(state, imp_implementationWithBlock(^UISceneActivationState(id s) {
        return UISceneActivationStateForegroundInactive;
    }));
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(subscriptions == 2 && !landscape(scene));
    method_setImplementation(state, actual);
    post(UIApplicationWillResignActiveNotification);
    post(UIApplicationDidBecomeActiveNotification);
    UIWindow *shown = landscape(scene);
    options(YES);
    [shown.rootViewController viewDidAppear:NO];
    HARNESS_CHECK(UIApplication.sharedApplication.idleTimerDisabled);
    HARNESS_CHECK(shown && [shown.rootViewController accessibilityPerformEscape]);
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(!landscape(scene) && !UIApplication.sharedApplication.idleTimerDisabled);
    [player viewWillDisappear:NO];
    window.rootViewController = nil;
    post(UIApplicationWillResignActiveNotification);
    HARNESS_CHECK(subscriptions == 1);
    device.orientation = UIDeviceOrientationPortrait;
    post(UIApplicationDidBecomeActiveNotification);
    device.orientation = UIDeviceOrientationLandscapeLeft;
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(!landscape(scene));
    window.rootViewController = player;
    [player viewDidLayoutSubviews];
    post(SGPlayerTransitionEndedNotification);
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(landscape(scene));
        settings(NO, NO);
        HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(landscape(scene) && subscriptions == 1);
        device.orientation = UIDeviceOrientationPortrait;
        post(UIDeviceOrientationDidChangeNotification);
        HARNESS_CHECK(!landscape(scene) && subscriptions == 1);
        device.orientation = UIDeviceOrientationLandscapeRight;
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(landscape(scene) && subscriptions == 1);
        post(UIApplicationWillResignActiveNotification);
        device.orientation = UIDeviceOrientationPortrait;
        post(UIApplicationDidBecomeActiveNotification);
        HARNESS_CHECK(!landscape(scene) && subscriptions == 1);
        puts("PASS iPhone balanced orientation and foreground reconciliation");
        exit(0);
    });
}
