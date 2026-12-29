#import <Foundation/Foundation.h>
#import <stdatomic.h>
#import "SGDSPEngine.h"
atomic_uint HarnessEffectsCalls;
static bool countedEffects(SGDSPEngine *engine, float *left, float *right, uint32_t frames, bool disabling) {
    ++HarnessEffectsCalls;
    return SGDSPEngineProcessLive(engine, left, right, frames, disabling);
}
#define SGDSPEngineProcessLive countedEffects
void (^HarnessBeforeRestart)(void);
static void observedRestart(SGDSPEngine *engine) {
    if (HarnessBeforeRestart) HarnessBeforeRestart();
    SGDSPEngineRestart(engine);
}
#define SGDSPEngineRestart observedRestart
void (^HarnessMaintenanceChanged)(BOOL);
static void maintenanceResume(dispatch_source_t source) {
    dispatch_resume(source);
    if (HarnessMaintenanceChanged) HarnessMaintenanceChanged(YES);
}
static void maintenanceSuspend(dispatch_source_t source) {
    dispatch_suspend(source);
    if (HarnessMaintenanceChanged) HarnessMaintenanceChanged(NO);
}
#define dispatch_resume maintenanceResume
#define dispatch_suspend maintenanceSuspend
#import "AudioEffects.m"

void HarnessAfterSetup(dispatch_block_t callback) {
    dispatch_async(applyQueue(), ^{
        dispatch_async(dispatch_get_main_queue(), callback);
    });
}
