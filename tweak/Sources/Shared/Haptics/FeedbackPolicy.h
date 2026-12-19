#import "Core/SGPrefs.h"

#define SGRKeyHapticPolicy @"spotifyglass.redesign.hapticPolicy"

typedef NS_ENUM(NSInteger, SGRHapticPolicy) {
    SGRHapticStandard, SGRHapticLight, SGRHapticOff,
};

typedef NS_ENUM(NSInteger, SGRHapticTier) {
    SGRHapticNone, SGRHapticSelection, SGRHapticImpact, SGRHapticConfirmation,
};

static inline SGRHapticPolicy SGRHapticPreference(void) {
    NSInteger value = SGInt(SGRKeyHapticPolicy, SGRHapticStandard);
    return value >= SGRHapticStandard && value <= SGRHapticOff ? (SGRHapticPolicy)value : SGRHapticStandard;
}

static inline SGRHapticTier SGRResolveHaptic(SGRHapticPolicy policy, SGRHapticTier tier, BOOL enabled) {
    if (!enabled || policy == SGRHapticOff || tier == SGRHapticNone) return SGRHapticNone;
    return policy == SGRHapticLight ? SGRHapticSelection : tier;
}
