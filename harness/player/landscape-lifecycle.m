#import "landscape-lifecycle.h"
#import "../harness-fail.h"
#import "../harness-wait.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Kit/SGRKit.h"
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

@interface LandscapeDismissal : NSObject
@property(nonatomic) BOOL isCancelled;
@property(nonatomic, copy) void (^completion)(id<UIViewControllerTransitionCoordinatorContext>);
@end
@implementation LandscapeDismissal
- (BOOL)isInteractive { return YES; }
- (BOOL)animateAlongsideTransition:(id)animation completion:(void (^)(id<UIViewControllerTransitionCoordinatorContext>))completion {
    self.completion = completion;
    return YES;
}
@end

@interface _TtC19NowPlaying_ViewImpl24NowPlayingViewController : UIViewController
@property(nonatomic) LandscapeDismissal *dismissal;
@end
@implementation _TtC19NowPlaying_ViewImpl24NowPlayingViewController
- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator { return (id)self.dismissal; }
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

static __weak UIWindow *queueWindow;
static UIControl *nativeSave;
static BOOL picker;
void SGRPlayerShowQueue(UIView *from, BOOL fromBar) {
    HARNESS_CHECK(!fromBar);
    queueWindow = from.window;
}
UIControl *SGRPlayerSaveControl(void) { return nativeSave; }
NSString *SGRFireControl(UIControl *control) {
    HARNESS_CHECK(control == nativeSave);
    if (control.selected) picker = control.window.isKeyWindow && !landscape(control.window.windowScene);
    else control.selected = YES;
    return @"primary action";
}

static void buttons(NSInteger first, NSInteger second) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerLandscape:@NO, SGRKeyLyricsLandscape:@NO,
        SGRKeyLandscapeButton1:@(first), SGRKeyLandscapeButton2:@(second)} forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
}

@interface RepeatRestrictions : NSObject
@property(nonatomic) BOOL disallowTogglingRepeatContext, disallowTogglingRepeatTrack;
@end
@implementation RepeatRestrictions
@end

static void checkRepeat(SGRLandscapeLyricsController *screen, UIButton *repeat, BOOL blockContext, BOOL blockTrack, NSArray *modes) {
    RepeatRestrictions *rules = [RepeatRestrictions new];
    rules.disallowTogglingRepeatContext = blockContext;
    rules.disallowTogglingRepeatTrack = blockTrack;
    [SGPlayerState() setValue:rules forKey:@"restrictions"];
    [screen playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(repeat.enabled == (modes.count > 0));
    for (NSNumber *mode in modes) {
        [repeat sendActionsForControlEvents:UIControlEventTouchUpInside];
        [screen playerStateDidReport:SGPlayerState()];
        SPTPlayerOptions *options = SGPlayerState().options;
        HARNESS_CHECK(options.repeatingTrack == (mode.integerValue == 2));
        HARNESS_CHECK(options.repeatingContext == (mode.integerValue == 1 || (mode.integerValue == 2 && !blockContext)));
        HARNESS_CHECK([repeat.tintColor isEqual:mode.integerValue ? UIColor.systemGreenColor : UIColor.whiteColor]);
    }
}

static void checkManual(UIWindow *window) {
    UIWindowScene *scene = window.windowScene;
    LandscapeDevice *device = LandscapeDevice.currentDevice;
    SGRPlayerRotateLyrics();
    UIWindow *shown = landscape(scene);
    HARNESS_CHECK(shown && subscriptions == 2);
    post(UIDeviceOrientationDidChangeNotification);
    post(UIApplicationWillResignActiveNotification);
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(landscape(scene) == shown);
    device.orientation = UIDeviceOrientationLandscapeRight;
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(landscape(scene) == shown);
    device.orientation = UIDeviceOrientationPortrait;
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(!landscape(scene) && subscriptions == 1);
    SGRPlayerRotateLyrics();
    HARNESS_CHECK([landscape(scene).rootViewController accessibilityPerformEscape] && subscriptions == 1);
    HARNESS_CHECK(!landscape(scene));
    SGRPlayerRotateLyrics();
    SGRLandscapeLyricsController *screen = (id)landscape(scene).rootViewController;
    [screen loadViewIfNeeded];
    UIStackView *controls = [screen valueForKey:@"_controls"];
    HARNESS_CHECK(controls.arrangedSubviews.count == 3);
    buttons(1, 1);
    HARNESS_CHECK(controls.arrangedSubviews.count == 4);
    UIButton *queue = (id)controls.arrangedSubviews.firstObject;
    [queue sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(queueWindow && queueWindow == landscape(scene));
    [screen rest];
    buttons(3, 4);
    HARNESS_CHECK(controls.arrangedSubviews.count == 5 && !controls.alpha && [[screen valueForKey:@"_shield"] superview]);
    [screen wake];
    HARNESS_CHECK(controls.alpha && ![[screen valueForKey:@"_shield"] superview]);
    UIButton *shuffle = (id)controls.arrangedSubviews.firstObject, *repeat = (id)controls.arrangedSubviews.lastObject;
    NSTimer *timer = [screen valueForKey:@"_rest"];
    [shuffle sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkRepeat(screen, repeat, NO, NO, @[@1, @2, @0]);
    checkRepeat(screen, repeat, NO, YES, @[@1, @0]);
    checkRepeat(screen, repeat, YES, NO, @[@2, @0]);
    checkRepeat(screen, repeat, YES, YES, @[]);
    puts("PASS repeat 0-1-2-0, 0-1-0, 0-2-0 and disabled");
    HARNESS_CHECK(!timer.valid && [[screen valueForKey:@"_rest"] isValid] && SGPlayerState().options.shufflingContext &&
                  [shuffle.tintColor isEqual:UIColor.systemGreenColor]);
    nativeSave = [UIControl new];
    [window addSubview:nativeSave];
    buttons(0, 2);
    UIButton *save = (id)controls.arrangedSubviews.firstObject;
    UIImage *plus = save.currentImage;
    [save sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(nativeSave.selected && save.currentImage != plus && landscape(scene));
    nativeSave.selected = NO;
    SGTitleHarnessState(@"spotify:track:C", @"Next", @"Artist", NO);
    HARNESS_CHECK([save.tintColor isEqual:UIColor.whiteColor]);
    nativeSave.selected = YES;
    [screen playerStateDidReport:SGPlayerState()];
    [save sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(picker && subscriptions == 1);
    [nativeSave removeFromSuperview];
    nativeSave = nil;
    SGRPlayerRotateLyrics();
    UIStackView *reopened = [landscape(scene).rootViewController valueForKey:@"_controls"];
    HARNESS_CHECK(reopened.arrangedSubviews.count == 4 && ![(UIButton *)reopened.arrangedSubviews.firstObject isEnabled]);
    [landscape(scene).rootViewController accessibilityPerformEscape];
    settings(NO, NO);
    puts("PASS manual entry, alignment, escape, live action slots, queue window and native picker handoff");
}

static void options(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerLandscape:@YES, SGRKeyLyricsLandscape:@NO,
        SGRKeyLandscapeClock:@(enabled), SGRKeyLandscapeProgress:@(enabled), SGRKeyLandscapeTapOnly:@(enabled),
        SGRKeyLandscapeLyricsFirst:@(enabled), SGRKeyLandscapeAwake:@(enabled)} forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
}

static void background(SGRPlayerBackgroundKind kind) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerLandscape:@YES, SGRKeyLyricsLandscape:@NO,
        SGRKeyPlayerBackground:@(kind)} forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
}

static void checkBackground(SGRLandscapeLyricsController *screen) {
    SGRArtworkField *field = [screen valueForKey:@"_field"];
    background(SGRPlayerBackgroundFluid);
    HARNESS_CHECK(field.fluid && !field.flows && !field.motionHeld);
    background(SGRPlayerBackgroundStill);
    HARNESS_CHECK(!field.fluid && !field.flows);
    background(SGRPlayerBackgroundColours);
    HARNESS_CHECK(field.flows && !field.fluid);
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", YES);
    HARNESS_CHECK(field.motionHeld);
    background(SGRPlayerBackgroundBlack);
    UIView *black = field.subviews.lastObject;
    HARNESS_CHECK(black.tag == SGRPlayerBackgroundBlack && field.backdropCovered);
    background(SGRPlayerBackgroundPhoto);
    UIView *photo = field.subviews.lastObject;
    HARNESS_CHECK(!black.superview && photo.tag == SGRPlayerBackgroundPhoto);
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    post(NSUserDefaultsDidChangeNotification);
    HARNESS_CHECK(photo.superview == field && field.motionHeld && field.backdropCovered);
    background(SGRPlayerBackgroundAnimated);
    HARNESS_CHECK(!photo.superview && !field.backdropCovered && !field.motionHeld && field.fluid);
    SGTitleHarnessState(@"spotify:track:no-clip", @"Song", @"Artist", NO);
    HARNESS_CHECK(field.flows && !field.fluid);
    background(SGRPlayerBackgroundVisualiser);
    HARNESS_CHECK(field.fluid && !field.flows);
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    puts("PASS landscape artwork modes, pause, local backdrops and no-clip field");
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
    checkBackground(screen);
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

typedef _TtC19NowPlaying_ViewImpl24NowPlayingViewController TestPlayer;
extern BOOL landscapeTransitioning;

static LandscapeDismissal *startDismissal(TestPlayer *player) {
    player.dismissal = [LandscapeDismissal new];
    [player viewWillDisappear:YES];
    HARNESS_CHECK(player.dismissal.completion);
    return player.dismissal;
}

static void finishDismissal(TestPlayer *player, BOOL cancelled) {
    LandscapeDismissal *transition = player.dismissal;
    transition.isCancelled = cancelled;
    transition.completion((id)transition);
    player.dismissal = nil;
}

static void checkReplacement(UIWindow *window, TestPlayer *player) {
    UIWindowScene *scene = window.windowScene;
    [player viewDidLayoutSubviews];
    startDismissal(player);
    TestPlayer *replacement = [TestPlayer new];
    [window addSubview:replacement.view];
    [replacement viewDidLayoutSubviews];
    finishDismissal(player, YES);
    dispatch_async(dispatch_get_main_queue(), ^{
        [replacement viewWillDisappear:NO];
        [replacement.view removeFromSuperview];
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(!landscape(scene));
        __weak TestPlayer *weakPlayer;
        LandscapeDismissal *transition;
        @autoreleasepool {
            TestPlayer *temporary = [TestPlayer new];
            weakPlayer = temporary;
            [window addSubview:temporary.view];
            [temporary viewDidLayoutSubviews];
            transition = startDismissal(temporary);
            [temporary.view removeFromSuperview];
        }
        HarnessWhen(@"dismissed player deallocation", ^BOOL { return !weakPlayer; }, ^{
            transition.isCancelled = YES;
            transition.completion((id)transition);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(!landscape(scene));
                puts("PASS completed dismissal, player replacement and weak cancellation");
                puts("PASS iPhone balanced orientation and foreground reconciliation");
                exit(0);
            });
        });
    });
}

static void checkDismissal(UIWindow *window, TestPlayer *player) {
    UIWindowScene *scene = window.windowScene;
    LandscapeDevice *device = LandscapeDevice.currentDevice;
    settings(NO, YES);
    startDismissal(player);
    device.orientation = UIDeviceOrientationLandscapeLeft;
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(!landscape(scene));
    finishDismissal(player, YES);
    HARNESS_CHECK(!landscape(scene));
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(landscape(scene));
        SGRPlayerShowLandscape(NO);
        landscapeTransitioning = YES;
        startDismissal(player);
        finishDismissal(player, YES);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(!landscape(scene));
            landscapeTransitioning = NO;
            post(SGPlayerTransitionEndedNotification);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(landscape(scene));
                puts("PASS sideways cancellation without layout waits for both transition gates");
                device.orientation = UIDeviceOrientationPortrait;
                post(UIDeviceOrientationDidChangeNotification);
                startDismissal(player);
                finishDismissal(player, NO);
                dispatch_async(dispatch_get_main_queue(), ^{
                    SGRPlayerShowLandscape(YES);
                    HARNESS_CHECK(!landscape(scene));
                    checkReplacement(window, player);
                });
            });
        });
    });
}

typedef void (^GeometryError)(NSError *);
static GeometryError refuseLandscape, refusePortrait;
static UIInterfaceOrientation sceneOrientation = UIInterfaceOrientationPortrait;

static void checkGeometry(UIWindow *window, TestPlayer *player) {
    UIWindowScene *scene = window.windowScene;
    NSError *error = [NSError errorWithDomain:@"harness.geometry" code:1 userInfo:nil];
    SGRPlayerShowLandscape(YES);
    UIWindow *old = landscape(scene);
    HARNESS_CHECK(old && old.alpha == 0 && refuseLandscape);
    GeometryError stale = refuseLandscape;
    SGRPlayerShowLandscape(NO);
    SGRPlayerShowLandscape(YES);
    UIWindow *current = landscape(scene);
    HARNESS_CHECK(current && old != current && refusePortrait);
    stale(error);
    refusePortrait(error);
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(landscape(scene) == current && current.alpha == 0);
        refuseLandscape(error);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(!landscape(scene) && current.alpha == 0);
            SGRPlayerShowLandscape(YES);
            UIView *view = landscape(scene).rootViewController.view;
            view.bounds = CGRectMake(0, 0, 390, 844);
            [view layoutIfNeeded];
            sceneOrientation = UIInterfaceOrientationLandscapeLeft;
            refuseLandscape(error);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(!landscape(scene));
                SGRPlayerShowLandscape(YES);
                UIWindow *valid = landscape(scene);
                UIView *content = valid.rootViewController.view;
                content.bounds = CGRectMake(0, 0, 844, 390);
                [content setNeedsLayout];
                [content layoutIfNeeded];
                HARNESS_CHECK(valid.alpha == 1);
                refuseLandscape(error);
                dispatch_async(dispatch_get_main_queue(), ^{
                    HARNESS_CHECK(landscape(scene) == valid && valid.alpha == 1);
                    puts("PASS stale, portrait-return, refused, unlaid and already-landscape geometry");
                    sceneOrientation = UIInterfaceOrientationPortrait;
                    SGRPlayerShowLandscape(NO);
                    checkDismissal(window, player);
                });
            });
        });
    });
}

void checkLandscapeLifecycle(UIWindowScene *scene) {
    static UIWindow *window;
    if (window) return;
    window = [[UIWindow alloc] initWithWindowScene:scene];
    TestPlayer *player = [TestPlayer new];
    method_setImplementation(class_getInstanceMethod(scene.class, @selector(interfaceOrientation)),
        imp_implementationWithBlock(^UIInterfaceOrientation(id s) { return sceneOrientation; }));
    method_setImplementation(class_getInstanceMethod(scene.class, @selector(requestGeometryUpdateWithPreferences:errorHandler:)),
        imp_implementationWithBlock(^(id s, UIWindowSceneGeometryPreferencesIOS *prefs, GeometryError handler) {
            if (prefs.interfaceOrientations == UIInterfaceOrientationMaskLandscape) refuseLandscape = handler;
            else refusePortrait = handler;
        }));
    window.rootViewController = player;
    [window makeKeyAndVisible];
    [player viewDidLayoutSubviews];
    LandscapeDevice *device = LandscapeDevice.currentDevice;
    device.orientation = UIDeviceOrientationLandscapeLeft;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
    settings(YES, NO);
    if (device.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        SGRPlayerRotateLyrics();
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
        checkManual(window);
        checkGeometry(window, player);
    });
}
