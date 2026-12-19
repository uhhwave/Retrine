#import "SGRMotionPolicy.h"

// Settings selections and queue snaps aren't playback controls. Keep their system taps
// independent of Vibrations > Controls; playback and tab taps go through SGFeedback.
static void feedback(SGRHapticTier tier, BOOL prepare) {
    static UISelectionFeedbackGenerator *selection;
    static UIImpactFeedbackGenerator *impact;
    switch (SGRResolveHaptic(SGRHapticPreference(), tier, YES)) {
        case SGRHapticNone: return;
        case SGRHapticSelection:
            if (!selection) selection = [UISelectionFeedbackGenerator new];
            if (prepare) [selection prepare]; else [selection selectionChanged];
            return;
        case SGRHapticImpact:
        case SGRHapticConfirmation:
            if (!impact) impact = [UIImpactFeedbackGenerator new];
            if (prepare) [impact prepare]; else [impact impactOccurred];
            return;
    }
}

void SGRPlayHaptic(SGRHapticTier tier) { feedback(tier, NO); }
void SGRPrepareHaptic(SGRHapticTier tier) { feedback(tier, YES); }
