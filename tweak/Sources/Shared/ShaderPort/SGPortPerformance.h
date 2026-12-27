// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
#import <Metal/Metal.h>
#import "SGShaderPort.h"

static NSString *const SGPerformanceKey = @"spotifyglass.shaderport.performance";
static NSString *const SGPerformanceChanged = @"CloverPerformanceChanged";

static inline NSProcessInfoThermalState SGShaderHeat(void) {
    NSProcessInfoThermalState state = NSProcessInfo.processInfo.thermalState;
    if ((state == NSProcessInfoThermalStateFair || state == NSProcessInfoThermalStateSerious) &&
        [NSUserDefaults.standardUserDefaults boolForKey:SGKeyShaderPortHeatOverride]) return NSProcessInfoThermalStateNominal;
    return state;
}

static inline BOOL SGCloverPaused(void) {
    NSProcessInfo *process = NSProcessInfo.processInfo;
    return process.lowPowerModeEnabled || SGShaderHeat() >= NSProcessInfoThermalStateSerious;
}

typedef struct {
    int level, expensive, cheap;
} SGPortLoad;

static inline float SGPortBudgetRate(SGPortLoad load, float peak) {
    return peak / (1 + .5f*load.level);
}

static inline BOOL SGPortMeasure(SGPortLoad *load, double gpuSeconds, float fps) {
    enum { slowFrames = 8, recoveryFrames = 90, maxLevel = 3 };
    if (!(gpuSeconds > 0)) return NO;
    double share = gpuSeconds*fps;
    load->expensive = share > 1 && load->level < maxLevel ? load->expensive+1 : 0;
    load->cheap = share < .45 && load->level > 0 ? load->cheap+1 : 0;
    if (load->expensive < slowFrames && load->cheap < recoveryFrames) return NO;
    load->level += load->expensive ? 1 : -1;
    load->expensive = load->cheap = 0;
    return YES;
}

typedef NS_ENUM(NSInteger, SGPerformanceMode) {
    SGAutomatic, SGBatterySaver, SGBalanced, SGQuality
};

static inline SGPerformanceMode SGSelectedMode(void) {
    NSInteger mode = [NSUserDefaults.standardUserDefaults integerForKey:SGPerformanceKey];
    return mode >= SGAutomatic && mode <= SGQuality ? (SGPerformanceMode)mode : SGAutomatic;
}

static inline SGPerformanceMode SGDeviceMode(id<MTLDevice> device) {
    return [device supportsFamily:MTLGPUFamilyApple6] ? SGBalanced : SGBatterySaver;
}

typedef struct {
    NSInteger fps, motionHz;
    CGFloat scale, miniScale;
} SGPerformanceLimits;

static inline SGPerformanceLimits SGLimits(SGPerformanceMode mode, NSProcessInfoThermalState heat) {
    if (mode == SGBatterySaver || heat >= NSProcessInfoThermalStateFair) return (SGPerformanceLimits){20, 15, .4, 1};
    if (mode == SGQuality) return (SGPerformanceLimits){60, 60, 1, CGFLOAT_MAX};
    return (SGPerformanceLimits){30, 30, .55, 1.25};
}

typedef NS_OPTIONS(NSUInteger, SGPortSlowdownReason) {
    SGPortSlowdownNone            = 0,
    SGPortSlowdownGPULoad         = 1 << 0,
    SGPortSlowdownThermal         = 1 << 1,
    SGPortSlowdownLowPower        = 1 << 2,
    SGPortSlowdownReduceMotion    = 1 << 3,
    SGPortSlowdownOptimizeShaders = 1 << 4,
    SGPortSlowdownIdleRail        = 1 << 5,
};

typedef struct {
    SGShaderPortSpot spot;
    double gpuMilliseconds;
    float effectiveFPS;
    float targetFPS;
    float renderScale;
    int slowdownLevel;
    SGPortSlowdownReason reasons;
    NSProcessInfoThermalState thermalState;
    int touchCount;
    int elementCount;
} SGPortShaderHealth;

static inline BOOL SGShaderOptimizeEnabled(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:SGKeyShaderPortOptimize];
}

static inline BOOL SGShaderDebugHUDEnabled(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:SGKeyShaderPortDebugHUD];
}

static inline SGPerformanceLimits SGLimitsForOptimize(SGPerformanceMode mode, NSProcessInfoThermalState heat, BOOL optimize) {
    SGPerformanceLimits limits = SGLimits(mode, heat);
    if (!optimize) return limits;
    limits.fps = MIN(limits.fps, 30);
    limits.motionHz = MIN(limits.motionHz, 30);
    limits.scale = MIN(limits.scale, limits.scale * 0.75);
    limits.miniScale = MIN(limits.miniScale, 1.0);
    return limits;
}

static inline BOOL SGPortMeasureWithOptimize(SGPortLoad *load, double gpuSeconds, float fps, BOOL optimize) {
    if (!optimize) return SGPortMeasure(load, gpuSeconds, fps);
    enum { slowFrames = 4, recoveryFrames = 120, maxLevel = 3 };
    if (!(gpuSeconds > 0)) return NO;
    double share = gpuSeconds * fps;
    load->expensive = share > 0.80 && load->level < maxLevel ? load->expensive + 1 : 0;
    load->cheap = share < 0.35 && load->level > 0 ? load->cheap + 1 : 0;
    if (load->expensive < slowFrames && load->cheap < recoveryFrames) return NO;
    load->level += load->expensive ? 1 : -1;
    load->expensive = load->cheap = 0;
    return YES;
}

static inline SGPortSlowdownReason SGPortComputeSlowdownReasons(SGPortLoad load,
                                                                NSProcessInfoThermalState effectiveHeat,
                                                                BOOL lowPower,
                                                                BOOL reduceMotion,
                                                                BOOL optimize,
                                                                BOOL idleRail) {
    SGPortSlowdownReason reasons = SGPortSlowdownNone;
    if (load.level > 0) reasons |= SGPortSlowdownGPULoad;
    if (effectiveHeat >= NSProcessInfoThermalStateFair) reasons |= SGPortSlowdownThermal;
    if (lowPower) reasons |= SGPortSlowdownLowPower;
    if (reduceMotion) reasons |= SGPortSlowdownReduceMotion;
    if (optimize) reasons |= SGPortSlowdownOptimizeShaders;
    if (idleRail) reasons |= SGPortSlowdownIdleRail;
    return reasons;
}
