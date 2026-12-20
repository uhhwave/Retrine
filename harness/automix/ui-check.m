#import <UIKit/UIKit.h>
static BOOL reduced;
#define UIAccessibilityIsReduceMotionEnabled() reduced
#import "quality.inc"
#import "Shared/AutoMix/SGTransitionGlow.m"

#define REQUIRE(test) do { if (!(test)) { fprintf(stderr,"FAIL line %d: %s\n", __LINE__, #test); exit(1); } } while (0)

@interface Fixture : NSObject
@property (nonatomic) SGTransitionPhase phase;
@property (nonatomic, copy) NSString *URI;
@property (nonatomic, strong) NSNumber *bitrateLevel;
@end
@implementation Fixture
- (id)track { return self; }
- (id)playbackQuality { return self; }
@end

static Fixture *fixture;
static BOOL quality, showProgress;
static id<SGPlayerStateObserver> observer;
static UIViewController *presenter;
static dispatch_block_t presented;
NSNotificationName const SGAutoMixActivityDidChangeNotification = @"activity";
NSNotificationName const SGAutoMixPlayerOptionsDidChangeNotification = @"options";
NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"location";
NSString *const SGPlayerTransitionNotification = @"transition";
NSString *const SGPlayerTransitionEndedNotification = @"transitionEnded";
NSString *SGL(NSString *key, NSString *english) { return english; }
BOOL SGFlag(NSString *key, BOOL fallback) { return [key isEqual:SGKeyAutoMixShowProgress] ? showProgress : quality; }
SGTransitionActivity *SGAutoMixCurrentActivity(void) { return (id)fixture; }
BOOL SGPlayerPlaybackIsLocal(void) { return YES; }
BOOL SGPlayerPlaybackIsRemote(void) { return NO; }
SPTPlayerState *SGPlayerState(void) { return (id)fixture; }
NSString *SGURIString(id value) { return value; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> watcher) { observer = watcher; }
void SGShapeGlass(UIView *glass, CGFloat radius, BOOL capsule) {}
void SGPresentPopover(UIViewController *panel, UIView *from) {
    panel.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [presenter presentViewController:panel animated:NO completion:^{
        dispatch_async(dispatch_get_main_queue(), presented);
    }];
}

@interface FixtureSlider : UISlider
@property (nonatomic) BOOL scrubbing;
@end
@implementation FixtureSlider
- (BOOL)isTracking { return self.scrubbing; }
- (CGRect)trackRectForBounds:(CGRect)bounds { return CGRectMake(2, 12, 296, 4); }
@end

@interface DurationView : UIView
@property (nonatomic) BOOL redesigned;
@end
@implementation DurationView
- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.redesigned) SGAudioQualityPlaceRedesignedBadge(self, 2);
    else SGAudioQualityPlaceBadge(self);
}
@end

static void phase(SGTransitionPhase value) {
    fixture.phase = value;
    [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixActivityDidChangeNotification object:nil];
    for (UIView *view in presenter.view.subviews) [view layoutIfNeeded];
}

static void checkGlow(void) {
    UIView *host = [[UIView alloc] initWithFrame:CGRectMake(10, 10, 340, 80)];
    [presenter.view addSubview:host];
    FixtureSlider *slider = [[FixtureSlider alloc] initWithFrame:CGRectMake(20, 10, 300, 32)];
    [host addSubview:slider];
    SGTransitionGlowPlace(slider, nil, UIColor.whiteColor);
    REQUIRE(host.subviews.count == 1);
    showProgress = YES;
    SGTransitionGlowPlace(slider, nil, UIColor.whiteColor);
    [slider enumerateEventHandlers:^(UIAction *action, id target, SEL selector, UIControlEvents events, BOOL *stop) {
        REQUIRE(!(events & (UIControlEventTouchUpInside | UIControlEventValueChanged)));
    }];
    UIView *glow = host.subviews.lastObject;
    CAGradientLayer *gradient = (id)glow.layer.sublayers.firstObject;
    REQUIRE(glow.hidden && !gradient.animationKeys.count && !glow.userInteractionEnabled && glow.accessibilityElementsHidden);
    phase(SGTransitionMixing);
    REQUIRE(!glow.hidden && glow.layer.shadowPath && CGRectEqualToRect(glow.frame, CGRectMake(22, 22, 296, 4)));
    CABasicAnimation *ltr = (id)[gradient animationForKey:gradient.animationKeys.firstObject];
    REQUIRE(ltr && [ltr.fromValue[1] doubleValue] < [ltr.toValue[1] doubleValue]);
    slider.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    SGTransitionGlowPlace(slider, nil, UIColor.whiteColor);
    CABasicAnimation *rtl = (id)[gradient animationForKey:gradient.animationKeys.firstObject];
    REQUIRE([rtl.fromValue[1] doubleValue] > [rtl.toValue[1] doubleValue]);
    reduced = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    REQUIRE(!glow.hidden && glow.layer.shadowOpacity > 0 && !gradient.animationKeys.count);
    reduced = NO;
    slider.scrubbing = YES;
    SGTransitionGlowSetScrubbing(slider, YES);
    REQUIRE(glow.hidden && !gradient.animationKeys.count);
    slider.scrubbing = NO;
    SGTransitionGlowSetScrubbing(slider, NO);
    REQUIRE(!glow.hidden && gradient.animationKeys.count);
    host.hidden = YES;
    REQUIRE(glow.hidden && !gradient.animationKeys.count);
    host.hidden = NO;
    REQUIRE(!glow.hidden);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    REQUIRE(glow.hidden && !gradient.animationKeys.count);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    showProgress = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixPlayerOptionsDidChangeNotification object:nil];
    REQUIRE(!glow.superview && !gradient.animationKeys.count);
    showProgress = YES;
    UIView *rail = [[UIView alloc] initWithFrame:CGRectMake(2, 12, 296, 4)];
    [slider addSubview:rail];
    SGTransitionGlowPlace(slider, rail, UIColor.whiteColor);
    glow = slider.subviews.lastObject;
    gradient = (id)glow.layer.sublayers.firstObject;
    REQUIRE(!glow.hidden && CGRectEqualToRect(glow.frame, rail.frame) && gradient.animationKeys.count);
    rail.hidden = YES;
    REQUIRE(glow.hidden && !gradient.animationKeys.count);
    rail.hidden = NO;
    REQUIRE(!glow.hidden);
    [host removeFromSuperview];
    REQUIRE(glow.hidden && !gradient.animationKeys.count);
    phase(SGTransitionIdle);
}

static DurationView *unit(BOOL redesigned) {
    DurationView *unit = [[DurationView alloc] initWithFrame:CGRectMake(0, 100, 320, 80)];
    unit.redesigned = redesigned;
    [presenter.view addSubview:unit];
    for (NSString *name in @[@"now-playing-time-take-label", @"now-playing-time-remaning-label"]) {
        UIView *time = [[UIView alloc] initWithFrame:CGRectMake(unit.subviews.count ? 260 : 20, 30, 40, 20)];
        time.accessibilityIdentifier = name;
        [unit addSubview:time];
    }
    [unit layoutIfNeeded];
    return unit;
}

static void checkBadge(void) {
    DurationView *native = unit(NO);
    REQUIRE(!SGAudioQualityShownBadge(native));
    phase(SGTransitionMixing);
    SGAudioQualityBadge *badge = (id)SGAudioQualityShownBadge(native);
    REQUIRE(badge && [badge.text isEqual:@"Mixing"]);
    REQUIRE(fabs(badge.center.x - 160) <= 0.5);
    REQUIRE([badge glyphIn:badge.font] && [badge.accessibilityLabel isEqual:@"Mixing into the next song"]);
    REQUIRE(!badge.tap.enabled && !badge.accessibilityActivate && !badge.accessibilityHint);
    phase(SGTransitionIdle);
    REQUIRE(!SGAudioQualityShownBadge(native));
    [native removeFromSuperview];

    quality = YES;
    fixture.URI = @"spotify:track:a";
    fixture.bitrateLevel = @5;
    SGAudioQualitySettingChanged();
    DurationView *redesigned = unit(YES);
    badge = (id)SGAudioQualityShownBadge(redesigned);
    presented = ^{
        REQUIRE(presenter.presentedViewController && !presenter.presentedViewController.isBeingDismissed);
        phase(SGTransitionCrossfading);
        REQUIRE(SGAudioQualityShownBadge(redesigned) == badge && [badge.text isEqual:@"Crossfading"] && [badge glyphIn:badge.font]);
        REQUIRE(!badge.tap.enabled && !badge.accessibilityActivate && badge.accessibilityTraits == UIAccessibilityTraitStaticText);
        REQUIRE([badge pointInside:CGPointMake(2, 2) withEvent:nil] && !badge.accessibilityHint);
        fixture.URI = @"spotify:track:b";
        fixture.bitrateLevel = @3;
        [observer playerStateDidReport:SGPlayerState()];
        reduced = YES;
        phase(SGTransitionIdle);
        REQUIRE([badge.text isEqual:@"High Quality"] && badge.tap.enabled && badge.accessibilityTraits == UIAccessibilityTraitButton);
        REQUIRE([badge.accessibilityHint isEqual:@"Shows the details"]);
        dispatch_block_t dismissed = ^{
            REQUIRE(!presenter.presentedViewController);
            puts("PASS: glow, RTL, Reduce Motion, visibility, scrubbing, quality swap and restoration");
            exit(0);
        };
        id<UIViewControllerTransitionCoordinator> transition = presenter.presentedViewController.transitionCoordinator;
        if (![transition animateAlongsideTransition:nil completion:^(id context) { dispatch_async(dispatch_get_main_queue(), dismissed); }])
            dispatch_async(dispatch_get_main_queue(), dismissed);
    };
    REQUIRE([badge.text isEqual:@"Lossless"] && badge.accessibilityActivate);
}

@interface TransitionScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation TransitionScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.traitOverrides.displayScale = 2;
    presenter = [UIViewController new];
    self.window.rootViewController = presenter;
    [self.window makeKeyAndVisible];
}
- (void)sceneDidBecomeActive:(UIScene *)scene {
    dispatch_async(dispatch_get_main_queue(), ^{
        fixture = [Fixture new];
        [UIView setAnimationsEnabled:NO];
        checkGlow();
        checkBadge();
    });
}
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            fprintf(stderr, "FAIL: Catalyst scene or popover did not present\n");
            exit(1);
        });
        return UIApplicationMain(argc, argv, nil, nil);
    }
}
