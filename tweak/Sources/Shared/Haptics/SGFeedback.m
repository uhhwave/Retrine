// The taps of Vibrations > Controls, one per kind of control, from UIKit's feedback generators, so they
// feel like the rest of iOS: impacts for a press that does something, selection ticks for a value moving
// under the finger (Apple's Playing haptics: impact complements a physical action, selection a changing
// value). Starting playback is a crisp tap and stopping it a soft one, so the two can be told apart
// without looking.
//
// Controls' strength scales every impact's intensity. A selection tick has no intensity to scale, so under
// 100% it becomes a rigid impact, the nearest thing UIKit has to it, at about a tick's weight times the
// strength; at 100% it stays the system's own tick.
#import "Core/SGCore.h"
#import "Haptics.h"
#import "FeedbackPolicy.h"
#import <objc/runtime.h>

typedef struct {
    NSInteger style;      // a UIImpactFeedbackStyle, or kSelection
    CGFloat intensity;
} Tap;

static const NSInteger kSelection = -1;
// A rigid impact at this intensity stands in for a selection tick (a bet: UIKit gives the tick no number).
static const CGFloat kTickIntensity = 0.5;

static Tap tapFor(SGFeedback feedback) {
    switch (feedback) {
        case SGFeedbackPlay: return (Tap){UIImpactFeedbackStyleRigid, 0.8};
        case SGFeedbackPause: return (Tap){UIImpactFeedbackStyleSoft, 1};
        case SGFeedbackSkip: return (Tap){UIImpactFeedbackStyleLight, 1};
        case SGFeedbackToggle: return (Tap){kSelection, 1};
        case SGFeedbackAdd: return (Tap){UIImpactFeedbackStyleMedium, 0.8};
        case SGFeedbackGrab: return (Tap){UIImpactFeedbackStyleLight, 0.7};
        case SGFeedbackDetent: return (Tap){kSelection, 1};
        case SGFeedbackEdge: return (Tap){UIImpactFeedbackStyleRigid, 0.6};
        case SGFeedbackRelease: return (Tap){UIImpactFeedbackStyleSoft, 0.8};
        case SGFeedbackFull: return (Tap){UIImpactFeedbackStyleHeavy, 1};   // the one heavy tap: nothing else feels like it
    }
    return (Tap){kSelection, 1};
}

static Tap tapAtStrength(SGFeedback feedback) {
    Tap tap = tapFor(feedback);
    double strength = SGHapticsStrength(SGKeyControlStrength);
    if (strength >= 1) return tap;
    if (tap.style == kSelection) return (Tap){UIImpactFeedbackStyleRigid, kTickIntensity * strength};
    return (Tap){tap.style, tap.intensity * strength};
}

static UIFeedbackGenerator *generatorFor(NSInteger style) {
    static NSMutableDictionary<NSNumber *, UIFeedbackGenerator *> *generators;
    if (!generators) generators = [NSMutableDictionary dictionary];
    UIFeedbackGenerator *generator = generators[@(style)];
    if (!generator) {
        generator = style == kSelection ? [UISelectionFeedbackGenerator new] : [[UIImpactFeedbackGenerator alloc] initWithStyle:(UIImpactFeedbackStyle)style];
        generators[@(style)] = generator;
    }
    return generator;
}

static BOOL controlTap(SGFeedback feedback, Tap *tap) {
    SGRHapticPolicy policy = SGRedesignedUI() ? SGRHapticPreference() : SGRHapticStandard;
    SGRHapticTier requested = feedback == SGFeedbackAdd ? SGRHapticConfirmation : SGRHapticImpact;
    SGRHapticTier tier = SGRResolveHaptic(policy, requested, SGEnabled(SGKeyControlHaptics));
    if (tier == SGRHapticNone) return NO;
    *tap = tapAtStrength(tier == SGRHapticSelection ? SGFeedbackDetent : feedback);
    return YES;
}

void SGPlayFeedback(SGFeedback feedback) {
    Tap tap;
    if (!controlTap(feedback, &tap)) return;
    UIFeedbackGenerator *generator = generatorFor(tap.style);
    if (tap.style == kSelection) [(UISelectionFeedbackGenerator *)generator selectionChanged];
    else [(UIImpactFeedbackGenerator *)generator impactOccurredWithIntensity:tap.intensity];
}

void SGPrepareFeedback(SGFeedback feedback) {
    Tap tap;
    if (controlTap(feedback, &tap)) [generatorFor(tap.style) prepare];
}

// How close to either end a bar is at it, and how far past a boundary it must go to tick again.
static const float kScrubEdge = 0.005f, kScrubHysteresis = 0.004f;

static BOOL scrubWithin(float edge, float position) {
    return position <= edge || position >= 1 - edge;
}

void SGScrubBarBegan(SGScrub *scrub, float position, BOOL song) {
    if (!scrub) return;
    *scrub = (SGScrub){.tenth = (int)floor(MIN(position, 0.9999f) * 10), .at = position, .atEdge = scrubWithin(kScrubEdge, position), .song = song};
    SGPlayFeedback(SGFeedbackGrab);
    SGPrepareFeedback(SGFeedbackDetent);
}

void SGScrubBarMoved(SGScrub *scrub, float position) {
    if (!scrub) return;
    // Left again only a little further in, so a finger resting where the end begins plays it once.
    if (scrubWithin(scrub->atEdge ? kScrubEdge + kScrubHysteresis : kScrubEdge, position)) {
        if (!scrub->atEdge || (position > 0.5f) != (scrub->at > 0.5f))
            SGPlayFeedback(!scrub->song && position > 0.5f ? SGFeedbackFull : SGFeedbackEdge);
        scrub->atEdge = YES;
        scrub->at = position;
        scrub->tenth = (int)floor(MIN(position, 0.9999f) * 10);
        return;
    }
    scrub->atEdge = NO;
    scrub->at = position;
    int tenth = (int)floor(position * 10);
    if (tenth == scrub->tenth) return;
    float boundary = (tenth > scrub->tenth ? tenth : scrub->tenth) / 10.0f;
    if (fabsf(position - boundary) < kScrubHysteresis) return;
    scrub->tenth = tenth;
    scrub->ticks++;
    SGPlayFeedback(SGFeedbackDetent);
}

static float sliderPosition(UISlider *slider) {
    float span = slider.maximumValue - slider.minimumValue;
    return span > 0 ? (slider.value - slider.minimumValue) / span : 0;
}

@interface SGVolumeFeedback : NSObject
@end

@implementation SGVolumeFeedback {
    SGScrub _scrub;
    BOOL _dragging;
}
- (void)begin:(UISlider *)slider {
    _dragging = YES;
    SGScrubBarBegan(&_scrub, sliderPosition(slider), NO);
}
- (void)changed:(UISlider *)slider {
    if (!_dragging) return;
    SGScrubBarMoved(&_scrub, sliderPosition(slider));
}
- (void)end:(UISlider *)slider {
    if (_dragging) SGPlayFeedback(SGFeedbackRelease);
    _dragging = NO;
}
- (void)cancel:(UISlider *)slider { _dragging = NO; }
@end

void SGInstallVolumeFeedback(UISlider *slider) {
    static char key;
    if (!slider || objc_getAssociatedObject(slider, &key)) return;
    SGVolumeFeedback *feedback = [SGVolumeFeedback new];
    objc_setAssociatedObject(slider, &key, feedback, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [slider addTarget:feedback action:@selector(begin:) forControlEvents:UIControlEventTouchDown];
    [slider addTarget:feedback action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
    [slider addTarget:feedback action:@selector(end:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [slider addTarget:feedback action:@selector(cancel:) forControlEvents:UIControlEventTouchCancel];
}
