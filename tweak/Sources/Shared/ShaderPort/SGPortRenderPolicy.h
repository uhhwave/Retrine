#import "SGPortPerformance.h"

typedef struct {
    BOOL inactive, sceneInactive;
} SGPortRenderState;

static inline void SGPortObserveRenderState(id observer, SEL selector) {
    for (NSString *name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification,
                             UIApplicationDidEnterBackgroundNotification, UISceneDidActivateNotification,
                             UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification,
                             UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeHiddenNotification,
                             NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:observer selector:selector name:name object:nil];
}

// Will-resign notifications precede the corresponding UIKit state changes.
static inline BOOL SGPortUpdateRenderState(SGPortRenderState *state, UIWindow *window, NSNotification *note) {
    NSString *name = note.name;
    if ([name isEqual:UIApplicationWillResignActiveNotification] || [name isEqual:UIApplicationDidEnterBackgroundNotification])
        state->inactive = YES;
    if ([name isEqual:UIApplicationDidBecomeActiveNotification]) state->inactive = NO;
    if ([name isEqual:UISceneWillDeactivateNotification] || [name isEqual:UISceneDidEnterBackgroundNotification] ||
        [name isEqual:UISceneDidActivateNotification]) {
        if (note.object != window.windowScene) return NO;
        state->sceneInactive = ![name isEqual:UISceneDidActivateNotification];
    }
    return YES;
}

static inline BOOL SGPortRenderAllowed(SGPortRenderState state, UIWindow *window) {
    return !state.inactive && !state.sceneInactive && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        (!window.windowScene || window.windowScene.activationState == UISceneActivationStateForegroundActive) && !SGCloverPaused();
}

static inline BOOL SGPortVisible(UIView *view) {
    for (UIView *host = view; host; host = host.superview) {
        if (host.hidden || host.alpha < .01) return NO;
    }
    return YES;
}

// Offscreen workers serialize the last eligibility check and commit with main-thread invalidation.
static inline BOOL SGPortRenderCheck(NSProgress *job, BOOL (^eligible)(void), id<MTLCommandBuffer> command) {
    if (job.cancelled) return NO;
    __block BOOL allowed;
    dispatch_sync(dispatch_get_main_queue(), ^{
        allowed = !job.cancelled && eligible();
        if (allowed && command) [command commit];
    });
    return allowed;
}
