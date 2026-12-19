#import <UIKit/UIKit.h>
#import "Shared/Haptics/FeedbackPolicy.h"

#define SGRKeyMotionMode @"spotifyglass.redesign.motionMode"

typedef NS_ENUM(NSInteger, SGRMotionMode) {
    SGRMotionStandard, SGRMotionSnappy, SGRMotionReduced,
};

static inline SGRMotionMode SGRMotionPreference(void) {
    NSInteger value = SGInt(SGRKeyMotionMode, SGRMotionStandard);
    return value >= SGRMotionStandard && value <= SGRMotionReduced ? (SGRMotionMode)value : SGRMotionStandard;
}

static inline SGRMotionMode SGRResolveMotion(SGRMotionMode preference, BOOL accessibility, BOOL held) {
    return accessibility || held ? SGRMotionReduced : preference;
}

typedef struct {
    NSTimeInterval duration;
    CGFloat damping;
} SGRMotionTiming;

static inline SGRMotionTiming SGRTimingFor(SGRMotionMode mode, NSTimeInterval seconds, CGFloat damping) {
    if (mode == SGRMotionReduced && damping > 0) return (SGRMotionTiming){0, 1};
    if (mode == SGRMotionSnappy) return (SGRMotionTiming){seconds * 0.75, damping > 0 ? 1 : 0};
    return (SGRMotionTiming){seconds, damping};
}

SGRMotionMode SGRCurrentMotion(void);
void SGRPlayHaptic(SGRHapticTier tier);
void SGRPrepareHaptic(SGRHapticTier tier);
