#import "SGRLikedArtwork.h"
#import "Redesigned/Kit/SGRDrawnCover.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Settings/SGModPage.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"

UIImage *SGRLikedArtworkForStyle(NSInteger style) {
    static UIImage *images[SGRLikedSunset];
    if (style >= SGRLikedSunset) return SGRLikedGradient(style);
    if (!images[style]) {
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
        format.scale = 4;
        format.opaque = YES;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(100, 100) format:format];
        images[style] = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGGradientRef gradient = CGGradientCreateWithColorComponents(space, SGRLikedStops[style], NULL, 3);
            CGContextDrawLinearGradient(context.CGContext, gradient, CGPointZero, CGPointMake(100, 100), 0);
            CGGradientRelease(gradient);
            if (style) {
                CGContextRef ctx = context.CGContext;
                const CGFloat depth[] = {0.02,0.07,0.22,0.38, 0.02,0.07,0.22,0.14, 0.36,0.93,1,0.30};
                gradient = CGGradientCreateWithColorComponents(space, depth, NULL, 3);
                CGContextDrawLinearGradient(ctx, gradient, CGPointMake(50, 34), CGPointMake(50, 100), kCGGradientDrawsBeforeStartLocation);
                CGGradientRelease(gradient);
                CGContextSaveGState(ctx);
                CGContextAddEllipseInRect(ctx, CGRectMake(-55, -53, 190, 88));
                CGContextClip(ctx);
                const CGFloat sheen[] = {1,1,1,0.65, 0.78,0.95,1,0.08};
                gradient = CGGradientCreateWithColorComponents(space, sheen, NULL, 2);
                CGContextDrawLinearGradient(ctx, gradient, CGPointZero, CGPointMake(0, 35), 0);
                CGGradientRelease(gradient);
                CGContextRestoreGState(ctx);
                CGContextSetShadowWithColor(ctx, CGSizeMake(0, 2), 5, [UIColor colorWithWhite:0 alpha:0.45].CGColor);
            }
            CGColorSpaceRelease(space);

            UIBezierPath *heart = [UIBezierPath bezierPath];
            [heart moveToPoint:CGPointMake(50, 75)];
            [heart addCurveToPoint:CGPointMake(22, 42) controlPoint1:CGPointMake(46, 73) controlPoint2:CGPointMake(22, 57)];
            [heart addCurveToPoint:CGPointMake(50, 34) controlPoint1:CGPointMake(22, 25) controlPoint2:CGPointMake(41, 21)];
            [heart addCurveToPoint:CGPointMake(78, 42) controlPoint1:CGPointMake(59, 21) controlPoint2:CGPointMake(78, 25)];
            [heart addCurveToPoint:CGPointMake(50, 75) controlPoint1:CGPointMake(78, 57) controlPoint2:CGPointMake(54, 73)];
            [UIColor.whiteColor setFill];
            [heart fill];
        }];
    }
    return images[style];
}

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
