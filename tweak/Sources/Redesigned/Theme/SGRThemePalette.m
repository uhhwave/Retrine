#import "SGRTheme.h"
#import "Redesigned/Kit/SGRField.h"
#import "Settings/SGModPage.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"
#import "Shared/AppBackground/SGAppBackground.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"

static void preserveThemeFill(UIColor *fill) {
    SGRPreserveArtworkColor(fill);
    objc_setAssociatedObject((__bridge id)fill.CGColor, SGRThemeFillKey(), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@interface SGRThemePalette ()
@property (nonatomic) UIUserInterfaceStyle style;
@property (nonatomic, strong) UIColor *canvas, *card, *primary, *secondary, *tertiary, *accent, *glass, *hairline;
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *requested;
@property (nonatomic) NSInteger accentRGB;
@end
@implementation SGRThemePalette
- (UIColor *)pressInkWithAlpha:(CGFloat)alpha {
    UIColor *ink = [self.primary colorWithAlphaComponent:alpha];
    // Alpha copies lose the primary's AMOLED and accent exemptions.
    preserveThemeFill(ink);
    return ink;
}
@end

static NSDictionary *templateColors(NSString *base, UIColor *artwork) {
    if ([base isEqual:SGRThemeLight])
        return @{@"canvas":@0xF2F4F8, @"card":@0xFFFFFF, @"primary":@0x15171A, @"secondary":@0x515865,
                 @"accent":@(SGRInheritedAccentRGB()), @"glass":@0xE8EEF6};
    if ([base isEqual:SGRThemeArtwork]) {
        CGFloat r, g, b;
        NSInteger field = [artwork getRed:&r green:&g blue:&b alpha:NULL]
            ? (lround(r*255)<<16) | (lround(g*255)<<8) | lround(b*255) : 0x283448;
        return @{@"canvas":@(SGMixRGB(field, 0, 0.52)), @"card":@(SGMixRGB(field, 0xFFFFFF, 0.07)),
                 @"primary":@0xFFFFFF, @"secondary":@(SGMixRGB(field, 0xFFFFFF, 0.68)),
                 @"accent":@(SGMixRGB(field, 0xFFFFFF, 0.42)), @"glass":@(SGMixRGB(field, 0xFFFFFF, 0.12))};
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
    BOOL light = SGLuminanceRGB(canvas) + 0.05 >= sqrt(1.05 * 0.05);
    palette.style = light ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    CGFloat surface = light ? (increasedContrast ? 0.45 : 0.35) : (increasedContrast ? 0.075 : 0.10);
    canvas = SGConstrainRGB(canvas, light, surface);
    NSInteger card = SGConstrainRGB([colors[@"card"] integerValue], light, surface);
    NSInteger glass = SGConstrainRGB([colors[@"glass"] integerValue], light, surface);
    palette.canvas = SGColorRGB(canvas);
    palette.card = SGColorRGB(card);
    palette.glass = SGColorRGB(glass);
    // Even the remaining translucent fraction over pure black or white must keep the text readable.
    CGFloat backdrop = SGLuminanceRGB(SGMixRGB(light ? 0 : 0xFFFFFF, glass, SGRThemeGlassOpacity));
    CGFloat worst = light ? MIN(SGLuminanceRGB(canvas), MIN(SGLuminanceRGB(card), backdrop))
                          : MAX(SGLuminanceRGB(canvas), MAX(SGLuminanceRGB(card), backdrop));
    // Reserve the full readable surface range for browsing instead of matching the preset's own shades.
    if (SGBackgroundEffectiveMode() != SGBackgroundDefault && ![page isEqual:@"player"])
        worst = light ? MIN(worst, surface) : MAX(worst, surface);
    objc_setAssociatedObject((__bridge id)palette.canvas.CGColor, SGBackgroundCanvasKey(), @(worst), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat textRatio = increasedContrast ? 7 : 4.5, lineRatio = increasedContrast ? 4.5 : 3;
    CGFloat ink = (worst + 0.05) * (light ? 1 / textRatio : textRatio) - 0.05;
    CGFloat line = (worst + 0.05) * (light ? 1 / lineRatio : lineRatio) - 0.05;
    palette.primary = SGColorRGB(SGConstrainRGB([colors[@"primary"] integerValue], !light, ink));
    palette.secondary = SGColorRGB(SGConstrainRGB([colors[@"secondary"] integerValue], !light, ink));
    palette.tertiary = SGColorRGB(SGConstrainRGB(card, !light, ink));
    palette.accentRGB = SGConstrainRGB([colors[@"accent"] integerValue], !light, ink);
    palette.accent = SGColorRGB(palette.accentRGB);
    palette.hairline = SGColorRGB(SGConstrainRGB(card, !light, line));
    // The Player also draws its grabber and active discs with ink as a layer fill.
    for (UIColor *fill in @[palette.canvas, palette.card, palette.glass, palette.primary, palette.secondary, palette.tertiary])
        preserveThemeFill(fill);
    return palette;
}
