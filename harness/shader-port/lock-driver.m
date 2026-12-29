#import <UIKit/UIKit.h>

NSBundle *SGResourceBundle(void) { return nil; }

int64_t cardDeadline;
__weak dispatch_source_t cardTimer;
static dispatch_time_t cueTime(dispatch_time_t start, int64_t delta) {
    cardDeadline = delta;
    return dispatch_time(start, delta);
}
static void armCue(dispatch_source_t source, dispatch_time_t at, uint64_t repeat, uint64_t leeway) {
    cardTimer = source;
    dispatch_source_set_timer(source, at, repeat, leeway);
}
#define dispatch_time cueTime
#define dispatch_source_set_timer armCue
BOOL harnessLockReducedMotion;
#define UIAccessibilityIsReduceMotionEnabled() harnessLockReducedMotion
#import "Shared/ShaderPort/SGPortLockScreen.m"
#undef UIAccessibilityIsReduceMotionEnabled
#undef dispatch_time
#undef dispatch_source_set_timer
