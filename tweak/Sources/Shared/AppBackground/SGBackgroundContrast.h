#import <UIKit/UIKit.h>

static inline CGFloat SGLinearComponent(NSInteger component) {
    CGFloat c = (component & 255) / 255.0;
    return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
}

static inline CGFloat SGLuminanceRGB(NSInteger rgb) {
    return 0.2126 * SGLinearComponent(rgb >> 16) + 0.7152 * SGLinearComponent(rgb >> 8) + 0.0722 * SGLinearComponent(rgb);
}

static inline NSInteger SGMixRGB(NSInteger a, NSInteger b, CGFloat share) {
    NSInteger result = 0;
    for (int shift = 0; shift <= 16; shift += 8) {
        NSInteger from = (a >> shift) & 255, to = (b >> shift) & 255;
        result |= lround(from + (to - from) * share) << shift;
    }
    return result;
}

// Search the quantized sRGB ramp: rounding after the search can miss the contrast target.
static inline CGFloat SGBackgroundBlend(NSInteger rgb, BOOL lighter, CGFloat target) {
    if (lighter ? SGLuminanceRGB(rgb) >= target : SGLuminanceRGB(rgb) <= target) return 0;
    NSInteger low = 0, high = 255, end = lighter ? 0xFFFFFF : 0;
    while (low + 1 < high) {
        NSInteger mid = (low + high) / 2;
        CGFloat y = SGLuminanceRGB(SGMixRGB(rgb, end, mid / 255.0));
        if (lighter ? y >= target : y <= target) high = mid;
        else low = mid;
    }
    return high / 255.0;
}

static inline NSInteger SGConstrainRGB(NSInteger rgb, BOOL lighter, CGFloat target) {
    return SGMixRGB(rgb, lighter ? 0xFFFFFF : 0, SGBackgroundBlend(rgb, lighter, target));
}
