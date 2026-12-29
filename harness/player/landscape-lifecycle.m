#import "landscape-lifecycle.h"
#import "../harness-fail.h"
#import "../harness-wait.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Player/PlayerLandscape.h"
#import "Redesigned/Player/PlayerLyricLine.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRefinements.h"
#import "Shared/LyricsPiP/LyricsPiPOverlay.h"
#import "Settings/SGPage.h"
#import "Shared/CustomVideo/CustomVideo.h"
#import "Shared/Player/PlayerEvents.h"
#import "Redesigned/Lyrics/LyricsTools.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "title-notification-stubs.h"
#import <objc/runtime.h>

extern double landscapeSeek;
extern NSURL *SGTitleHarnessClip;
@interface LandscapeTouch : UITouch
@property(nonatomic) CGPoint at;
@end
@implementation LandscapeTouch
- (CGPoint)locationInView:(UIView *)view { return self.at; }
@end

@interface SGRLandscapeLyricsController : UIViewController <SGPlayerStateObserver>
- (void)rest;
- (void)wake;
- (void)showButtons:(BOOL)shown;
@end

static NSInteger subscriptions = 1; // An independent UIKit client stays subscribed.
static NSMapTable<NSNumber *, UIView *> *shaderViews;
void SGRShaderLandscape(UIView *field, NSDictionary<NSNumber *, UIView *> *views, BOOL bare) {
    shaderViews = [NSMapTable strongToWeakObjectsMapTable];
    for (NSNumber *slot in views) [shaderViews setObject:views[slot] forKey:slot];
}
@implementation LandscapeDevice
+ (instancetype)currentDevice {
    static LandscapeDevice *device;
    if (!device) device = [self new];
    return device;
}
- (UIUserInterfaceIdiom)userInterfaceIdiom {
    return SGRAppTurns() || (getenv("LANDSCAPE_DEVICE") && !strcmp(getenv("LANDSCAPE_DEVICE"), "phone")) ? UIUserInterfaceIdiomPhone : UIUserInterfaceIdiomPad;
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

__weak UIWindow *queueWindow;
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
        SGRKeyLandscapeButton1:@(first), SGRKeyLandscapeButton2:@(second),
        SGRKeySavedMark:@(SGRSavedMarkPlainCheck)} forName:NSArgumentDomain];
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
    HARNESS_CHECK([shown conformsToProtocol:@protocol(SGLyricsPiPOverlay)] && [(id<SGLyricsPiPOverlay>)shown lyricsPiPWindow] == window);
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
    HARNESS_CHECK([[screen valueForKey:@"_actions"] count] == 0);
    UIView *controls = [screen valueForKey:@"_controls"];
    NSArray *transport = @[[screen valueForKey:@"_previous"], [screen valueForKey:@"_play"], [screen valueForKey:@"_next"]];
    for (UIView *button in transport) HARNESS_CHECK([button isDescendantOfView:controls]);
    buttons(SGRLandscapeQueue, SGRLandscapeRepeat);
    [screen.view layoutIfNeeded];
    NSArray<UIButton *> *extras = [screen valueForKey:@"_actions"];
    HARNESS_CHECK(extras.count == 2 && extras.firstObject.tag == SGRLandscapeQueue && extras.lastObject.tag == SGRLandscapeRepeat);
    HARNESS_CHECK([shaderViews objectForKey:@11] == transport[0] && [shaderViews objectForKey:@10] == transport[1] &&
                  [shaderViews objectForKey:@12] == transport[2]);
    HARNESS_CHECK([shaderViews objectForKey:@17] == extras.firstObject && [shaderViews objectForKey:@14] == extras.lastObject);
    buttons(1, 1);
    HARNESS_CHECK([[screen valueForKey:@"_actions"] count] == 1);
    UIButton *queue = [[screen valueForKey:@"_actions"] firstObject];
    [queue sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(queueWindow && queueWindow == landscape(scene));
    [screen rest];
    buttons(3, 4);
    NSArray<UIButton *> *actions = [screen valueForKey:@"_actions"];
    HARNESS_CHECK(actions.count == 2 && !actions.firstObject.alpha && [[screen valueForKey:@"_wake"] isEnabled]);
    [screen wake];
    HARNESS_CHECK(actions.firstObject.alpha && ![[screen valueForKey:@"_wake"] isEnabled]);
    UIButton *shuffle = actions.firstObject, *repeat = actions.lastObject;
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
    nativeSave.accessibilityIdentifier = @"Components.UI.AddToButton";
    [window addSubview:nativeSave];
    SGRGlyphButton *add = [screen valueForKey:@"_add"];
    nativeSave.selected = YES;
    [screen playerStateDidChange:SGPlayerState()];
    [screen.view layoutIfNeeded];
    HARNESS_CHECK([shaderViews objectForKey:@15] == add && !add.hidden && add.selected);
    nativeSave.selected = NO;
    [screen playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(!add.selected);
    buttons(0, 2);
    UIButton *save = [[screen valueForKey:@"_actions"] firstObject];
    UIImage *plus = save.currentImage;
    [save sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(nativeSave.selected && save.currentImage != plus && landscape(scene));
    [screen playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(!add.hidden && [add.glyph.symbol isEqual:@"checkmark"]);
    nativeSave.selected = NO;
    SGTitleHarnessState(@"spotify:track:C", @"Next", @"Artist", NO);
    HARNESS_CHECK([add.glyph.symbol isEqual:@"plus"]);
    HARNESS_CHECK([save.tintColor isEqual:UIColor.whiteColor]);
    nativeSave.selected = YES;
    [screen playerStateDidReport:SGPlayerState()];
    [save sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(picker && subscriptions == 1);
    [nativeSave removeFromSuperview];
    nativeSave = nil;
    SGRPlayerRotateLyrics();
    NSArray<UIButton *> *reopened = [landscape(scene).rootViewController valueForKey:@"_actions"];
    HARNESS_CHECK(reopened.count == 1 && !reopened.firstObject.enabled);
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
    SGRLandscapeCover *cover = [screen valueForKey:@"cover"];
    SGTitleHarnessClip = [NSURL fileURLWithPath:@"/landscape-fixture.mp4"];
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    id firstPlayer = [cover valueForKey:@"player"], firstLooper = [cover valueForKey:@"looper"];
    HARNESS_CHECK(firstPlayer && firstLooper && [cover valueForKey:@"clip"] && field.motionHeld);
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerLandscape:@YES, SGRKeyLyricsLandscape:@NO,
        SGRKeyPlayerBackground:@(SGRPlayerBackgroundAnimated), SGRKeyLandscapeArtworkStyle:@(SGRLandscapeArtworkNone)}
        forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
    [screen.view layoutIfNeeded];
    post(SGRPlayerMotionDidChangeNotification);
    post(SGRNowPlayingArtworkDidChangeNotification);
    HARNESS_CHECK(cover.hidden && cover.suppressesClip && ![cover valueForKey:@"player"] && ![cover valueForKey:@"looper"] &&
                  ![cover valueForKey:@"clip"] && !field.motionHeld);
    background(SGRPlayerBackgroundAnimated);
    [screen.view layoutIfNeeded];
    post(SGRNowPlayingArtworkDidChangeNotification);
    id restoredPlayer = [cover valueForKey:@"player"], restoredLooper = [cover valueForKey:@"looper"];
    HARNESS_CHECK(!cover.hidden && !cover.suppressesClip && !CGRectIsEmpty(cover.bounds) && field.motionHeld &&
                  restoredPlayer && restoredPlayer != firstPlayer && restoredLooper && restoredLooper != firstLooper &&
                  [cover valueForKey:@"clip"]);
    SGTitleHarnessClip = nil;
    SGTitleHarnessState(@"spotify:track:no-clip", @"Song", @"Artist", NO);
    HARNESS_CHECK(field.flows && !field.fluid);
    background(SGRPlayerBackgroundVisualiser);
    HARNESS_CHECK(field.fluid && !field.flows);
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    puts("PASS landscape artwork modes, pause, local backdrops and no-clip field");
}

static void checkTransport(SGRLandscapeLyricsController *screen, CGSize size, CGFloat trailingInset) {
    UIView *view = screen.view;
    screen.additionalSafeAreaInsets = UIEdgeInsetsMake(0, 0, 0, trailingInset);
    view.bounds = (CGRect){CGPointZero, size};
    [view setNeedsLayout];
    [view layoutIfNeeded];
    CGRect row = CGRectNull;
    NSDictionary *buttons = @{@10:@"_play", @11:@"_previous", @12:@"_next", @13:@"_shuffle", @14:@"_repeat"};
    for (NSNumber *slot in buttons) {
        UIView *button = [screen valueForKey:buttons[slot]];
        HARNESS_CHECK(button && [shaderViews objectForKey:slot] == button);
        row = CGRectUnion(row, [button convertRect:button.bounds toView:view]);
    }
    UIView *transport = [shaderViews objectForKey:@20];
    HARNESS_CHECK(transport && !CGRectIsEmpty(row) && CGRectEqualToRect([transport convertRect:transport.bounds toView:view], row));
    CGPoint empty = CGPointMake(CGRectGetMidX(row), 1);
    HARNESS_CHECK(CGRectContainsPoint(view.bounds, empty));
    for (UIView *element in shaderViews.objectEnumerator)
        HARNESS_CHECK(!CGRectContainsPoint([element convertRect:element.bounds toView:view], empty));
}

static void hideRotationButton(BOOL hidden) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *settings = [[defaults volatileDomainForName:NSArgumentDomain] mutableCopy];
    settings[SGRKeyPlayerHideLyricsRotate] = hidden ? @YES : nil;
    [defaults setVolatileDomain:settings forName:NSArgumentDomain];
    post(SGRKeyPlayerHideLyricsRotate);
}

static void checkLyricHit(UIWindowScene *scene) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyPlayerLandscape:@YES, SGRKeyLyricsLandscape:@NO,
        SGRKeyLandscapeProgress:@YES, SGRKeyPlayerLyricLine:@YES, SGRKeyPlayerHideLyricsRotate:@YES} forName:NSArgumentDomain];
    post(NSUserDefaultsDidChangeNotification);
    SGRPlayerShowLandscape(YES);
    SGRLandscapeLyricsController *screen = (id)landscape(scene).rootViewController;
    UIView *view = screen.view;
    view.traitOverrides.displayScale = 2;
    view.bounds = CGRectMake(0, 0, 844, 390);
    [screen viewDidAppear:NO];
    UIView *close = [screen valueForKey:@"_close"], *more = [screen valueForKey:@"_more"];
    HARNESS_CHECK(close.hidden);
    hideRotationButton(NO);
    HARNESS_CHECK(!close.hidden && close.alpha == 1);
    hideRotationButton(YES);
    HARNESS_CHECK(close.hidden);
    [screen showButtons:NO];
    HARNESS_CHECK(close.hidden && !more.alpha);
    [screen showButtons:YES];
    [view setNeedsLayout];
    [view layoutIfNeeded];
    HARNESS_CHECK(close.hidden && more.alpha == 1 && [shaderViews objectForKey:@4] == close);
    HARNESS_CHECK([view hitTest:close.center withEvent:nil] != close);
    UIView *line = [screen valueForKey:@"_line"];
    SGRPlayerScrubber *bar = [screen valueForKey:@"_scrubber"];
    SGRGlyphButton *button = [screen valueForKey:@"_lyricsButton"];
    for (int pass = 0; pass < 2; pass++) {
        [view layoutIfNeeded];
        HARNESS_CHECK([line.accessibilityLabel isEqual:@"Verse"] && !bar.hidden);
        CGPoint top = [line convertPoint:CGPointMake(16, 1) toView:view];
        CGPoint bottom = [line convertPoint:CGPointMake(16, CGRectGetHeight(line.bounds) - 1) toView:view];
        HARNESS_CHECK([view hitTest:top withEvent:nil] == line);
        UIView *hit = [view hitTest:bottom withEvent:nil];
        HARNESS_CHECK(hit == line);
        CGPoint rail = [bar convertPoint:CGPointMake(16, 14) toView:view];
        HARNESS_CHECK([view hitTest:rail withEvent:nil] == bar);
        HARNESS_CHECK([hit accessibilityActivate] && SGRPlayerLyricsOpen() && landscapeSeek == -1);
        UIView *clock = [screen valueForKey:@"_clock"];
        HARNESS_CHECK(CGRectGetMinY(close.frame) > view.safeAreaInsets.top &&
                      close.center.y == more.center.y && clock.center.y == close.center.y);
        HARNESS_CHECK(CGRectGetMinX(close.frame) >= view.safeAreaInsets.left &&
                      CGRectGetMaxX(close.frame) <= CGRectGetMinX(clock.frame) &&
                      CGRectGetMaxY(clock.frame) < CGRectGetMinY(bar.frame));
        button.onTap();
        HARNESS_CHECK(!SGRPlayerLyricsOpen());
    }
    SGRPlayerShowLandscape(NO);
    hideRotationButton(NO);
    puts("PASS landscape lyric and scrubber hits before and after closing lyrics");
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
    SGRPlayerScrubber *progress = [screen valueForKey:@"_scrubber"];
    HARNESS_CHECK(screen && !stage.alpha && clock.hidden && progress.hidden);
    UIView *close = [screen valueForKey:@"_close"];
    HARNESS_CHECK(close && !close.hidden && close.alpha == 1);
    checkTransport(screen, CGSizeMake(667, 375), 0);
    checkTransport(screen, CGSizeMake(932, 430), 64);
    checkBackground(screen);
    HARNESS_CHECK(!app.idleTimerDisabled);
    SGRPlayerShowLandscape(NO);
    [UIView performWithoutAnimation:^{ checkLyricHit(scene); }];
    options(YES);
    HARNESS_CHECK(!app.idleTimerDisabled);
    SGRPlayerShowLandscape(YES);
    screen = (id)landscape(scene).rootViewController;
    [screen loadViewIfNeeded];
    [screen viewDidAppear:NO];
    stage = [screen valueForKey:@"_stage"];
    clock = [screen valueForKey:@"_clock"];
    progress = [screen valueForKey:@"_scrubber"];
    HARNESS_CHECK(stage.superview && !SGRPlayerLyricsOpen() && app.idleTimerDisabled);
    [screen.view layoutIfNeeded];
    UIView *group = [screen valueForKey:@"_controls"];
    HARNESS_CHECK(!group.alpha && [[shaderViews objectForKey:@20] isDescendantOfView:group]);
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
    NSTimer *wall = [screen valueForKey:@"_clockTimer"], *tick = [screen valueForKey:@"_progress"];
    UILabel *elapsed = [progress valueForKey:@"_played"], *remaining = [progress valueForKey:@"_left"];
    HARNESS_CHECK(!clock.hidden && clock.text.length && wall.valid && tick.valid && !progress.hidden && [elapsed.text isEqual:@"0:30"]);
    clock.text = nil;
    [wall fire];
    HARNESS_CHECK(clock.text.length);
    [SGPlayerState() setValue:@64 forKey:@"position"];
    [tick fire];
    HARNESS_CHECK([elapsed.text isEqual:@"1:04"] && [remaining.text isEqual:@"-1:56"]);
    progress.bounds = CGRectMake(0, 0, 180, 52);
    LandscapeTouch *touch = [LandscapeTouch new];
    HARNESS_CHECK([progress beginTrackingWithTouch:touch withEvent:nil]);
    touch.at = CGPointMake(26, 10);
    HARNESS_CHECK([progress continueTrackingWithTouch:touch withEvent:nil]);
    [screen playerStateDidReport:SGPlayerState()];
    [tick fire];
    HARNESS_CHECK(landscapeSeek == -1 && [elapsed.text isEqual:@"1:30"]);
    [progress endTrackingWithTouch:touch withEvent:nil];
    HARNESS_CHECK(landscapeSeek == 90 && ![screen valueForKey:@"_rest"]);
    landscapeSeek = -1;
    HARNESS_CHECK([progress beginTrackingWithTouch:touch withEvent:nil]);
    touch.at = CGPointMake(56, 10);
    HARNESS_CHECK([progress continueTrackingWithTouch:touch withEvent:nil]);
    SGTitleHarnessState(@"spotify:track:B", @"Next", @"Artist", NO);
    touch.at = CGPointMake(71, 10);
    HARNESS_CHECK(![progress continueTrackingWithTouch:touch withEvent:nil]);
    [tick fire];
    [progress endTrackingWithTouch:touch withEvent:nil];
    HARNESS_CHECK(landscapeSeek == -1 && [elapsed.text isEqual:@"0:30"]);
    HARNESS_CHECK([progress beginTrackingWithTouch:touch withEvent:nil]);
    touch.at = CGPointMake(86, 10);
    HARNESS_CHECK([progress continueTrackingWithTouch:touch withEvent:nil]);
    HARNESS_CHECK(landscapeSeek == -1);
    [progress endTrackingWithTouch:touch withEvent:nil];
    HARNESS_CHECK(landscapeSeek == 45);
    HARNESS_CHECK(progress.enabled);
    [progress accessibilityIncrement];
    HARNESS_CHECK(landscapeSeek == 60 && [elapsed.text isEqual:@"1:00"]);
    puts("PASS interrupted scrub, fresh drag and accessibility adjustment");
    UITapGestureRecognizer *wake = [screen valueForKey:@"_wake"];
    UIView *controls = [screen valueForKey:@"_close"];
    [screen rest];
    HARNESS_CHECK(wake.enabled && !controls.alpha && !tick.valid);
    [screen wake];
    HARNESS_CHECK(!wake.enabled && controls.alpha && ![screen valueForKey:@"_rest"]);
    tick = [screen valueForKey:@"_progress"];
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", YES);
    HARNESS_CHECK(!app.idleTimerDisabled && !tick.valid && [elapsed.text isEqual:@"0:30"]);
    SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
    HARNESS_CHECK(app.idleTimerDisabled);
    for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                             UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification]) {
        BOOL sceneEvent = [name isEqual:UISceneWillDeactivateNotification] || [name isEqual:UISceneDidEnterBackgroundNotification];
        wall = [screen valueForKey:@"_clockTimer"];
        tick = [screen valueForKey:@"_progress"];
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
    HARNESS_CHECK(wake.enabled && !controls.alpha);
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
    tick = [screen valueForKey:@"_progress"];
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

static void checkPadDismissal(UIWindowScene *scene, TestPlayer *player) {
    startDismissal(player);
    SGTitleHarnessLyricsClosed = NO;
    // The player transition finishes before UIKit resolves the interactive dismissal, with no later layout.
    post(SGPlayerTransitionEndedNotification);
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(!landscape(scene));
        finishDismissal(player, YES);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(landscape(scene) && subscriptions == 1);
            startDismissal(player);
            SGRPlayerShowLandscape(NO);
            post(UIApplicationWillResignActiveNotification);
            finishDismissal(player, YES);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(!landscape(scene));
                post(UIApplicationDidBecomeActiveNotification);
                HARNESS_CHECK(landscape(scene) && subscriptions == 1);
                startDismissal(player);
                SGRPlayerShowLandscape(NO);
                finishDismissal(player, NO);
                dispatch_async(dispatch_get_main_queue(), ^{
                    SGRPlayerLandscapeLinesChanged();
                    HARNESS_CHECK(!landscape(scene) && subscriptions == 1);
                    puts("PASS iPad split lyrics without acquiring rotation");
                    exit(0);
                });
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

@implementation SGPage @end
@interface ClientChromeViewController : UIViewController @end
@implementation ClientChromeViewController @end
__attribute__((objc_runtime_name("ContainerUI_RootUIInternalImpl.RootViewController")))
@interface LandscapeRoot : UIViewController
@property(nonatomic, strong) UIViewController *overlay;
@end
@implementation LandscapeRoot
- (UIViewController *)presentedViewController { return self.overlay; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end
@interface LandscapeOnlyViewer : UIViewController @end
@implementation LandscapeOnlyViewer
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
@end

static BOOL playerOpen = YES, videoFullscreen;
BOOL SGPlayerIsOpen(void) { return playerOpen; }
@implementation SGCustomVideo
+ (instancetype)shared {
    static SGCustomVideo *video;
    if (!video) video = [self new];
    return video;
}
- (BOOL)fullscreen { return videoFullscreen; }
@end

static UIInterfaceOrientationMask answer(UIWindow *window) {
    UIApplication *app = UIApplication.sharedApplication;
    return [app.delegate application:app supportedInterfaceOrientationsForWindow:window];
}

static void checkTogether(UIWindow *window, TestPlayer *player) {
    UIWindowScene *scene = window.windowScene;
    playerOpen = NO;
    UIWindow *previous = [[UIWindow alloc] initWithWindowScene:scene];
    LandscapeRoot *previousRoot = [LandscapeRoot new];
    previous.rootViewController = previousRoot;
    [previousRoot loadViewIfNeeded];
    previousRoot.overlay = [LandscapeOnlyViewer new];
    LandscapeRoot *root = [LandscapeRoot new];
    window.rootViewController = root;
    [root loadViewIfNeeded];
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskPortrait);
    [root addChildViewController:[ClientChromeViewController new]];
    root.overlay = [UIViewController new];
    root.overlay.modalPresentationStyle = UIModalPresentationFullScreen;
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskPortrait);
    root.overlay = [LandscapeOnlyViewer new];
    root.overlay.modalPresentationStyle = UIModalPresentationFullScreen;
    UIView *container = root.view.superview;
    [root.view removeFromSuperview];
    HARNESS_CHECK(!root.viewIfLoaded.window && window.rootViewController == root);
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskLandscape);
    UIWindow *banner = [[UIWindow alloc] initWithWindowScene:scene];
    banner.rootViewController = [UIViewController new];
    HARNESS_CHECK(answer(banner) == UIInterfaceOrientationMaskPortrait);
    root.overlay = [UIAlertController alertControllerWithTitle:@"Alert" message:nil preferredStyle:UIAlertControllerStyleAlert];
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskAllButUpsideDown);
    HARNESS_CHECK(answer(banner) == UIInterfaceOrientationMaskAllButUpsideDown);
    HARNESS_CHECK(answer(previous) == UIInterfaceOrientationMaskLandscape);
    root.overlay = nil;
    [container addSubview:root.view];
    HARNESS_CHECK(root.view.window == window);
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskAllButUpsideDown);
    puts("PASS delegate preserves detached fullscreen masks across windows, banner behavior and rotation on return");
    [root.view addSubview:player.view];
    [player viewDidLayoutSubviews];
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:root.view.bounds];
    list.contentSize = CGSizeMake(list.bounds.size.width, list.bounds.size.height + 900);
    [root.view insertSubview:list atIndex:0];
    list.contentOffset = CGPointMake(0, 345);
    HARNESS_CHECK(root.supportedInterfaceOrientations == UIInterfaceOrientationMaskAllButUpsideDown);
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskAllButUpsideDown);
    settings(YES, YES);
    videoFullscreen = YES;
    playerOpen = YES;
    post(SGPlayerTransitionNotification);
    SGRPlayerRotateLyrics();
    HARNESS_CHECK(!landscape(scene) && root.supportedInterfaceOrientations == UIInterfaceOrientationMaskPortrait);
    videoFullscreen = NO;
    post(SGCustomVideoClosedNotification);
    UIWindow *shown = landscape(scene);
    HARNESS_CHECK(shown && answer(shown) == UIInterfaceOrientationMaskAllButUpsideDown);
    HARNESS_CHECK(shown.rootViewController.supportedInterfaceOrientations == UIInterfaceOrientationMaskLandscape);
    [[shown.rootViewController valueForKey:@"close"] sendActionsForControlEvents:UIControlEventTouchUpInside];
    post(UIDeviceOrientationDidChangeNotification);
    HARNESS_CHECK(!landscape(scene) && root.supportedInterfaceOrientations == UIInterfaceOrientationMaskPortrait);
    SGRPlayerRotateLyrics();
    HARNESS_CHECK(landscape(scene));
    [root viewWillTransitionToSize:CGSizeMake(390, 844) withTransitionCoordinator:nil];
    list.contentOffset = CGPointZero;
    playerOpen = NO;
    post(SGPlayerTransitionNotification);
    post(SGPlayerTransitionEndedNotification);
    HarnessWhen(@"sideways close restores the page", ^BOOL {
        return !landscape(scene) && window.isKeyWindow && list.contentOffset.y == 345;
    }, ^{
        HARNESS_CHECK(root.supportedInterfaceOrientations == UIInterfaceOrientationMaskAllButUpsideDown);
        puts("PASS app and player share orientation and restore the page");
        exit(0);
    });
}

void checkLandscapeLifecycle(UIWindowScene *scene) {
    static UIWindow *window;
    if (window) return;
    window = ((id<UIWindowSceneDelegate>)scene.delegate).window;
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
    if (SGRAppTurns()) {
        checkTogether(window, player);
        return;
    }
    if (device.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        SGTitleHarnessLyricsClosed = YES;
        settings(YES, NO);
        hideRotationButton(YES);
        SGRPlayerRotateLyrics();
        SGRPlayerShowLandscape(YES);
        HARNESS_CHECK(subscriptions == 1 && !landscape(scene));
        window.bounds = CGRectMake(0, 0, 1133, 744);
        SGTitleHarnessState(@"spotify:track:A", @"Song", @"Artist", NO);
        SGTitleHarnessLyricsClosed = NO;
        SGRPlayerLandscapeLinesChanged();
        UIWindow *wide = landscape(scene);
        HARNESS_CHECK(wide && subscriptions == 1 && !refuseLandscape);
        SGRLandscapeLyricsController *screen = (id)wide.rootViewController;
        screen.view.traitOverrides.displayScale = 2;
        screen.view.bounds = window.bounds;
        [screen.view setNeedsLayout];
        [screen.view layoutIfNeeded];
        UIView *stage = [screen valueForKey:@"_stage"];
        UIView *controls = [screen valueForKey:@"_controls"];
        SGRLandscapeCover *cover = [screen valueForKey:@"_cover"];
        SGRPlayerScrubber *bar = [screen valueForKey:@"_scrubber"];
        HARNESS_CHECK(stage.window && stage.alpha && controls.alpha && !bar.hidden && cover.framed);
        UIView *close = [screen valueForKey:@"_close"];
        HARNESS_CHECK(close && !close.hidden && close.alpha == 1);
        hideRotationButton(NO);
        HARNESS_CHECK(CGRectGetMaxX(cover.frame) < CGRectGetMinX(stage.frame));
        HARNESS_CHECK(CGRectGetMaxY(cover.frame) <= CGRectGetMinY(bar.frame));
        [screen rest];
        HARNESS_CHECK(controls.alpha && ![screen valueForKey:@"_rest"]);
        SGRGlyphButton *button = [screen valueForKey:@"_lyricsButton"];
        button.onTap();
        HARNESS_CHECK(!SGRPlayerLyricsOpen() && !landscape(scene) && subscriptions == 1);
        checkPadDismissal(scene, player);
        return;
    }
    settings(YES, NO);
    HARNESS_CHECK(subscriptions == 2 && landscape(scene));
    HARNESS_CHECK(answer(landscape(scene)) == UIInterfaceOrientationMaskLandscape);
    HARNESS_CHECK(answer(window) == UIInterfaceOrientationMaskPortrait);
    puts("PASS player-only orientation leaves the app upright");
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
