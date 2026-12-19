#import <UIKit/UIKit.h>

typedef NS_ENUM(NSUInteger, SGRBarPhase) {
    SGRBarExpanded, SGRBarInline, SGRBarDetached,
    SGRBarPresenting, SGRBarPresented, SGRBarDismissing,
};

typedef struct {
    SGRBarPhase phase;
    SGRBarPhase beforePlayer;
    CGRect slotInWindow;
    NSUInteger generation;
} SGRBarVisualState;

static const CGFloat SGRBarMinimumWidthPt = 100;

static inline BOOL SGRBarCovered(SGRBarVisualState state) {
    return state.phase == SGRBarPresenting || state.phase == SGRBarPresented || state.phase == SGRBarDismissing;
}

static inline BOOL SGRBarValidSlot(SGRBarVisualState state, CGRect slot, CGRect window, BOOL visible) {
    if (slot.size.width < SGRBarMinimumWidthPt || CGRectIsEmpty(slot) || !CGRectContainsRect(window, slot)) return NO;
    // A hidden source is expected under the player, but only at the geometry it covered.
    return SGRBarCovered(state) ? CGRectEqualToRect(slot, state.slotInWindow) : visible;
}

static inline SGRBarPhase SGRBarPlacement(SGRBarVisualState state) {
    return SGRBarCovered(state) ? state.beforePlayer : state.phase;
}

static inline void SGRBarPlace(SGRBarVisualState *state, SGRBarPhase placement) {
    if (SGRBarCovered(*state)) state->beforePlayer = placement;
    else state->phase = placement;
}

static inline BOOL SGRBarReceivePlayer(SGRBarVisualState *state, NSUInteger generation, BOOL open, BOOL ended, CGRect slot) {
    if (generation < state->generation) return NO;
    if (!SGRBarCovered(*state)) {
        state->beforePlayer = state->phase;
        state->slotInWindow = slot;
    }
    state->generation = generation;
    if (!ended) state->phase = open ? SGRBarPresenting : SGRBarDismissing;
    else state->phase = open ? SGRBarPresented : state->beforePlayer;
    return YES;
}
