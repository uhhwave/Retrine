#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Navbar/Navbar.h"
#import <objc/runtime.h>
#import "../harness-fail.h"

static NSMutableDictionary *prefs;
static BOOL redesigned = YES;
NSInteger SGInt(NSString *key, NSInteger fallback) { return prefs[key] ? [prefs[key] integerValue] : fallback; }
BOOL SGEnabled(NSString *key) { return SGInt(key, YES); }
BOOL SGRedesignedUI(void) { return redesigned; }
double SGHapticsStrength(NSString *key) { return 1; }
UIColor *SGRAccentColor(void) { return nil; }

static void motion(void) {
    SGRMotionMode normal = SGRResolveMotion(SGRMotionPreference(), NO, NO);
    HARNESS_CHECK(normal == SGRMotionStandard);
    SGRMotionTiming press = SGRMotionToken(SGRMotionPress, normal);
    HARNESS_CHECK(press.duration == .32 && press.damping == .62);
    HARNESS_CHECK(SGRMotionToken(SGRMotionLayout, normal).duration == .45);
    SGRMotionTiming bar = SGRMotionToken(SGRMotionBar, normal);
    HARNESS_CHECK(bar.duration >= .30 && bar.duration <= .40 && bar.damping == 1);
    HARNESS_CHECK(SGRMotionToken(SGRMotionFade, normal).duration == .35);
    prefs[SGRKeyMotionMode] = @(SGRMotionSnappy);
    SGRMotionMode quick = SGRResolveMotion(SGRMotionPreference(), NO, NO);
    press = SGRMotionToken(SGRMotionPress, quick);
    HARNESS_CHECK(press.duration == .24 && press.damping == 1);
    SGRMotionTiming quickBar = SGRMotionToken(SGRMotionBar, quick);
    HARNESS_CHECK(quickBar.duration > 0 && quickBar.duration < bar.duration && quickBar.damping == 1);
    HARNESS_CHECK(SGRMotionToken(SGRMotionFade, quick).duration < .35);
    HARNESS_CHECK(SGRResolveMotion(quick, YES, NO) == SGRMotionReduced);
    HARNESS_CHECK(SGRResolveMotion(quick, NO, YES) == SGRMotionReduced);
    prefs[SGRKeyMotionMode] = @(SGRMotionReduced);
    HARNESS_CHECK(SGRReduceMotion());
    HARNESS_CHECK(SGRMotionToken(SGRMotionFade, SGRCurrentMotion()).duration == .35);
    for (NSNumber *role in @[@(SGRMotionLayout), @(SGRMotionPress), @(SGRMotionBar)]) {
        __block int state = 0;
        SGRAnimate(role.integerValue, ^{ state = 1; }, ^(BOOL finished) {
            HARNESS_CHECK(finished && state == 1);
            state = 2;
        });
        HARNESS_CHECK(state == 2);
    }
    __block BOOL settled = NO;
    SGRAnimateLayout(nil, ^{}, ^(BOOL finished) { settled = finished; });
    HARNESS_CHECK(settled);
}

static NSMutableArray *taps;
static void selection(id self, SEL cmd) { [taps addObject:@"selection"]; }
static void impact(id self, SEL cmd) { [taps addObject:@"impact"]; }
static void scaledImpact(id self, SEL cmd, CGFloat intensity) { [taps addObject:@(intensity)]; }

static void haptics(void) {
    taps = [NSMutableArray array];
    method_setImplementation(class_getInstanceMethod(UISelectionFeedbackGenerator.class, @selector(selectionChanged)), (IMP)selection);
    method_setImplementation(class_getInstanceMethod(UIImpactFeedbackGenerator.class, @selector(impactOccurred)), (IMP)impact);
    method_setImplementation(class_getInstanceMethod(UIImpactFeedbackGenerator.class, @selector(impactOccurredWithIntensity:)), (IMP)scaledImpact);
    SGRPlayTabSelection();
    SGPlayFeedback(SGFeedbackAdd);
    SGRPlayHaptic(SGRHapticImpact);
    HARNESS_CHECK(([taps isEqual:@[@0.7, @0.8, @"impact"]]));
    [taps removeAllObjects];
    prefs[SGRKeyHapticPolicy] = @(SGRHapticLight);
    SGRPlayTabSelection();
    SGPlayFeedback(SGFeedbackRelease);
    SGRPlayHaptic(SGRHapticImpact);
    HARNESS_CHECK(([taps isEqual:@[@"selection", @"selection", @"selection"]]));
    [taps removeAllObjects];
    prefs[SGRKeyNavbarHaptics] = @NO;
    SGRPlayTabSelection();
    prefs[SGRKeyNavbarHaptics] = @YES;
    prefs[SGKeyControlHaptics] = @NO;
    SGRPlayTabSelection();
    SGPlayFeedback(SGFeedbackSkip);
    HARNESS_CHECK(!taps.count);
    SGRPlayHaptic(SGRHapticSelection);
    HARNESS_CHECK([taps isEqual:@[@"selection"]]);
    [taps removeAllObjects];
    prefs[SGKeyControlHaptics] = @YES;
    prefs[SGRKeyHapticPolicy] = @(SGRHapticOff);
    SGRPlayTabSelection();
    SGPlayFeedback(SGFeedbackSkip);
    SGRPlayHaptic(SGRHapticSelection);
    HARNESS_CHECK(!taps.count);
    redesigned = NO;
    SGPlayFeedback(SGFeedbackSkip);
    HARNESS_CHECK([taps isEqual:@[@1]]);
}

int main(void) {
    @autoreleasepool {
        prefs = [NSMutableDictionary dictionary];
        motion();
        haptics();
        puts("PASS motion tiers, reduced completions, feedback tiers, tab and Controls gates, native isolation");
    }
    return 0;
}
