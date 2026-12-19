// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
#import <Metal/Metal.h>

static NSString *const SGPerformanceKey = @"spotifyglass.shaderport.performance";
static NSString *const SGPerformanceChanged = @"CloverPerformanceChanged";

static inline BOOL SGCloverPaused(void) {
    NSProcessInfo *process = NSProcessInfo.processInfo;
    return process.lowPowerModeEnabled || process.thermalState >= NSProcessInfoThermalStateSerious;
}

typedef NS_ENUM(NSInteger, SGPerformanceMode) {
    SGAutomatic, SGBatterySaver, SGBalanced, SGQuality
};

static inline SGPerformanceMode SGSelectedMode(void) {
    NSInteger mode = [NSUserDefaults.standardUserDefaults integerForKey:SGPerformanceKey];
    return mode >= SGAutomatic && mode <= SGQuality ? (SGPerformanceMode)mode : SGAutomatic;
}

static inline SGPerformanceMode SGDeviceMode(id<MTLDevice> device) {
    if (@available(iOS 17.0, *)) {
        if ([device supportsFamily:MTLGPUFamilyApple9]) return SGQuality;
    }
    return [device supportsFamily:MTLGPUFamilyApple6] ? SGBalanced : SGBatterySaver;
}

typedef struct {
    NSInteger fps, motionHz;
    CGFloat scale;
} SGPerformanceLimits;

static inline SGPerformanceLimits SGLimits(SGPerformanceMode mode, NSProcessInfoThermalState heat) {
    if (mode == SGBatterySaver) return (SGPerformanceLimits){20, 15, .4};
    if (heat >= NSProcessInfoThermalStateFair) return (SGPerformanceLimits){20, 20, .55};
    if (mode == SGQuality) return (SGPerformanceLimits){60, 60, 1};
    return (SGPerformanceLimits){30, 30, .55};
}
