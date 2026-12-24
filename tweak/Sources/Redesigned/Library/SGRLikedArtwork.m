#import "SGRLikedArtwork.h"
#import "Redesigned/Kit/SGRDrawnCover.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Settings/SGModPage.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"

// The first pair is Spotify's own diagonal gradient, for the header until the picture is in.
static const uint32_t kGradients[][2] = {
    [SGRLikedDefault] = {0x4100F5, 0xC3F0D9},
    [SGRLikedSunset] = {0xE0482E, 0x6D1B7B},
    [SGRLikedOcean] = {0x0A84C6, 0x0B2A6F},
    [SGRLikedForest] = {0x2E8B57, 0x0B3D2E},
    [SGRLikedBerry] = {0xD6336C, 0x4A1259},
    [SGRLikedGraphite] = {0x6E7480, 0x1C1E24},
};

NSArray<UIColor *> *SGRLikedGradientColors(NSInteger style) {
    if (style == SGRLikedAccent) {
        // A temporary page accent would feed the cover's own color back into it.
        NSInteger rgb = SGRPickedAccentRGB();
        return @[SGColorRGB(SGConstrainRGB(rgb, NO, 0.25)), SGColorRGB(SGConstrainRGB(rgb, NO, 0.04))];
    }
    return @[SGColorRGB(kGradients[style][0]), SGColorRGB(kGradients[style][1])];
}

// The same image for the same colors: both the hero and the field go by its identity.
UIImage *SGRLikedGradient(NSInteger style) {
    static UIImage *art, *heart;
    static NSInteger drawn;
    NSInteger key = style == SGRLikedAccent ? SGRLikedAccent + SGRPickedAccentRGB() : style;
    if (art && drawn == key) return art;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:SGRAccentDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (SGRLikedStyle() != SGRLikedAccent || drawn == SGRLikedAccent + SGRPickedAccentRGB()) return;
            [NSNotificationCenter.defaultCenter postNotificationName:SGRLikedStyleChanged object:art];
        }];
    });
    if (!heart) heart = SGRCoverGlyph(@"heartActive", @"heart.fill", UIColor.whiteColor, 201.0 / 640);
    if (!heart) return nil;
    drawn = key;
    NSArray<UIColor *> *colors = SGRLikedGradientColors(style);
    return art = SGRGlyphCover(heart, ^(CGContextRef context) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[(id)colors.firstObject.CGColor, (id)colors.lastObject.CGColor], NULL);
        CGContextDrawLinearGradient(context, gradient, CGPointZero, CGPointMake(SGRGlyphCoverSide, SGRGlyphCoverSide), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
    });
}
