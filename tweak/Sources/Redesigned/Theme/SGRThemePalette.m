#import "SGRTheme.h"
#import "Redesigned/Kit/SGRField.h"
#import "Settings/SGModPage.h"

@interface SGRThemePalette ()
@property (nonatomic) UIUserInterfaceStyle style;
@property (nonatomic, strong) UIColor *canvas, *card, *primary, *secondary, *tertiary, *accent, *glass, *hairline;
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *requested;
@property (nonatomic) NSInteger accentRGB;
@end
@implementation SGRThemePalette
@end

static CGFloat linear(NSInteger component) {
    CGFloat c = (component & 255) / 255.0;
    return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
}

static CGFloat luminance(NSInteger rgb) {
    return 0.2126 * linear(rgb >> 16) + 0.7152 * linear(rgb >> 8) + 0.0722 * linear(rgb);
}

static NSInteger mix(NSInteger a, NSInteger b, CGFloat share) {
    NSInteger result = 0;
    for (int shift = 0; shift <= 16; shift += 8) {
        NSInteger from = (a >> shift) & 255, to = (b >> shift) & 255;
        result |= lround(from + (to - from) * share) << shift;
    }
    return result;
}

// Search the quantized sRGB ramp, not floating-point colors that can round below the threshold.
static NSInteger constrain(NSInteger rgb, BOOL lighter, CGFloat target) {
    if (lighter ? luminance(rgb) >= target : luminance(rgb) <= target) return rgb;
    NSInteger low = 0, high = 255, end = lighter ? 0xFFFFFF : 0;
    while (low + 1 < high) {
        NSInteger mid = (low + high) / 2;
        CGFloat y = luminance(mix(rgb, end, mid / 255.0));
        if (lighter ? y >= target : y <= target) high = mid;
        else low = mid;
    }
    return mix(rgb, end, high / 255.0);
}

static NSDictionary *templateColors(NSString *base, UIColor *artwork) {
    if ([base isEqual:SGRThemeLight])
        return @{@"canvas":@0xF2F4F8, @"card":@0xFFFFFF, @"primary":@0x15171A, @"secondary":@0x515865,
                 @"accent":@(SGRInheritedAccentRGB()), @"glass":@0xE8EEF6};
    if ([base isEqual:SGRThemeArtwork]) {
        CGFloat r, g, b;
        NSInteger field = [artwork getRed:&r green:&g blue:&b alpha:NULL]
            ? (lround(r*255)<<16) | (lround(g*255)<<8) | lround(b*255) : 0x283448;
        return @{@"canvas":@(mix(field, 0, 0.52)), @"card":@(mix(field, 0xFFFFFF, 0.07)),
                 @"primary":@0xFFFFFF, @"secondary":@(mix(field, 0xFFFFFF, 0.68)),
                 @"accent":@(mix(field, 0xFFFFFF, 0.42)), @"glass":@(mix(field, 0xFFFFFF, 0.12))};
    }
    return @{@"canvas":@0, @"card":@0x1C1C1E, @"primary":@0xFFFFFF, @"secondary":@0xB1B1B5,
             @"accent":@(SGRInheritedAccentRGB()), @"glass":@0x292929};
}

SGRThemePalette *SGRThemeResolve(NSDictionary *preset, NSString *page, UIColor *artwork, BOOL increasedContrast) {
    NSMutableDictionary *colors = [templateColors(preset[@"base"], artwork) mutableCopy];
    [colors addEntriesFromDictionary:preset[@"roles"]];
    if (page) [colors addEntriesFromDictionary:preset[@"pages"][page] ?: @{}];
    SGRThemePalette *palette = [SGRThemePalette new];
    palette.requested = colors;
    // Choose the polarity with more contrast available, then bound *all* backgrounds on its side.
    NSInteger canvas = [colors[@"canvas"] integerValue];
    BOOL light = luminance(canvas) + 0.05 >= sqrt(1.05 * 0.05);
    palette.style = light ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    CGFloat surface = light ? (increasedContrast ? 0.45 : 0.35) : (increasedContrast ? 0.075 : 0.10);
    canvas = constrain(canvas, light, surface);
    NSInteger card = constrain([colors[@"card"] integerValue], light, surface);
    NSInteger glass = constrain([colors[@"glass"] integerValue], light, surface);
    palette.canvas = SGColorRGB(canvas);
    palette.card = SGColorRGB(card);
    palette.glass = SGColorRGB(glass);
    // Even the remaining translucent fraction over pure black or white must keep the text readable.
    CGFloat backdrop = luminance(mix(light ? 0 : 0xFFFFFF, glass, SGRThemeGlassOpacity));
    CGFloat worst = light ? MIN(luminance(canvas), MIN(luminance(card), backdrop))
                          : MAX(luminance(canvas), MAX(luminance(card), backdrop));
    CGFloat textRatio = increasedContrast ? 7 : 4.5, lineRatio = increasedContrast ? 4.5 : 3;
    CGFloat ink = (worst + 0.05) * (light ? 1 / textRatio : textRatio) - 0.05;
    CGFloat line = (worst + 0.05) * (light ? 1 / lineRatio : lineRatio) - 0.05;
    palette.primary = SGColorRGB(constrain([colors[@"primary"] integerValue], !light, ink));
    palette.secondary = SGColorRGB(constrain([colors[@"secondary"] integerValue], !light, ink));
    palette.tertiary = SGColorRGB(constrain(card, !light, ink));
    palette.accentRGB = constrain([colors[@"accent"] integerValue], !light, ink);
    palette.accent = SGColorRGB(palette.accentRGB);
    palette.hairline = SGColorRGB(constrain(card, !light, line));
    // The Player also draws its grabber and active discs with ink as a layer fill.
    for (UIColor *fill in @[palette.canvas, palette.card, palette.glass, palette.primary, palette.secondary, palette.tertiary]) {
        SGRPreserveArtworkColor(fill);
        objc_setAssociatedObject((__bridge id)fill.CGColor, SGRThemeFillKey(), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return palette;
}
