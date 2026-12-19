#import "Navbar.h"
#if SG_CLOVER
#import "Shared/ShaderPort/SGShaderPort.h"
#endif

static inline BOOL SGRBarAmbienceEnabled(void) {
#if SG_CLOVER
    return [NSUserDefaults.standardUserDefaults boolForKey:SGKeyShaderPortAmbience];
#else
    return NO;
#endif
}

static inline NSInteger SGRBackdropMaximum(NSString *key) {
    return [key isEqual:SGRKeyNavbarRange] ? 176 : 100;
}

static inline NSInteger SGRBackdropValue(NSString *key) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID() ||
        !isfinite([value doubleValue])) {
        if ([key isEqual:SGRKeyNavbarRange]) return SGRBarFadeAbovePt;
        return [key isEqual:SGRKeyNavbarStrength] ? 50 : 0;
    }
    return lround(fmin(SGRBackdropMaximum(key), fmax(0, [value doubleValue])));
}

@interface SGRBarBackdrop : UIView
- (void)refresh;
@end
