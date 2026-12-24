#import "SGArtworkStudio.h"
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/SGArtistLogoMedia.h"
#import <CoreImage/CoreImage.h>

static CGFloat bounded(CGFloat value, CGFloat low, CGFloat high, CGFloat standard) {
    return isfinite(value) ? MIN(high, MAX(low, value)) : standard;
}
SGArtworkDesign SGArtworkClamp(SGArtworkDesign d) {
    d.x = bounded(d.x, 0, 1, SGArtworkDefault.x);
    d.y = bounded(d.y, 0, 1, SGArtworkDefault.y);
    d.scale = bounded(d.scale, SGArtworkMinScale, SGArtworkMaxScale, SGArtworkDefault.scale);
    if (d.effect < SGArtworkOriginal || d.effect > SGArtworkWhiteLogo) d.effect = SGArtworkOriginal;
    return d;
}
NSString *SGArtworkEffectName(SGArtworkEffect effect) {
    switch (effect) {
        case SGArtworkOriginal: return SGL(@"settings.artist.logo.original", @"Original");
        case SGArtworkShadow: return SGL(@"studio.shadow", @"Clean Shadow");
        case SGArtworkGlow: return SGL(@"studio.glow", @"Soft Glow");
        case SGArtworkGlass: return SGL(@"studio.glass", @"Glass Tint");
        case SGArtworkVignette: return SGL(@"studio.vignette", @"Soft Vignette");
        case SGArtworkMonochrome: return SGL(@"studio.monochrome", @"Monochrome Contrast");
        case SGArtworkWhiteLogo: return SGL(@"settings.artist.logo.white", @"White");
    }
}
static UIGraphicsImageRenderer *renderer(CGSize size) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    return [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
}
static void gradient(CGContextRef ctx, SGArtworkEffect effect, CGSize size) {
    UIColor *start = UIColor.clearColor, *end = [UIColor.blackColor colorWithAlphaComponent:0.65];
    if (effect == SGArtworkGlow) end = [UIColor.whiteColor colorWithAlphaComponent:0.55];
    if (effect == SGArtworkGlass) {
        start = [UIColor colorWithRed:0.7 green:0.94 blue:1 alpha:0.48];
        end = [UIColor colorWithRed:0.24 green:0.41 blue:1 alpha:0.23];
    }
    NSArray *colors = @[(__bridge id)start.CGColor, (__bridge id)end.CGColor];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGGradientRef g = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
    CGPoint center = CGPointMake(size.width / 2, size.height / 2);
    if (effect == SGArtworkShadow)
        CGContextDrawLinearGradient(ctx, g, center, CGPointMake(center.x, size.height), 0);
    else if (effect == SGArtworkGlass)
        CGContextDrawLinearGradient(ctx, g, CGPointZero, CGPointMake(size.width, size.height), 0);
    else
        CGContextDrawRadialGradient(ctx, g, center, MIN(center.x, center.y) / 2, center, hypot(center.x, center.y), 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(space);
}
UIImage *SGArtworkOverlay(SGArtworkEffect effect, CGSize size) {
    return [renderer(size) imageWithActions:^(UIGraphicsImageRendererContext *context) {
        gradient(context.CGContext, effect, size);
    }];
}
CIImage *SGArtworkMonochromeImage(CIImage *source) {
    return [source imageByApplyingFilter:@"CIColorControls" withInputParameters:@{
        kCIInputSaturationKey:@0, kCIInputContrastKey:@1.35
    }];
}
static UIImage *monochrome(UIImage *image, UIColor *tint) {
    static CIContext *context;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        context = [CIContext contextWithOptions:@{kCIContextWorkingColorSpace:(__bridge id)rgb, kCIContextUseSoftwareRenderer:@YES}];
        CGColorSpaceRelease(rgb);
    });
    CIImage *gray = SGArtworkMonochromeImage([CIImage imageWithCGImage:image.CGImage]);
    if (tint) {
        CGFloat r, g, b;
        [tint getRed:&r green:&g blue:&b alpha:NULL];
        gray = [[gray imageByApplyingFilter:@"CIColorClamp" withInputParameters:@{}]
            imageByApplyingFilter:@"CIColorMatrix" withInputParameters:@{
                @"inputRVector":[CIVector vectorWithX:0.7*r Y:0 Z:0 W:0],
                @"inputGVector":[CIVector vectorWithX:0 Y:0.7*g Z:0 W:0],
                @"inputBVector":[CIVector vectorWithX:0 Y:0 Z:0.7*b W:0],
                @"inputBiasVector":[CIVector vectorWithX:0.2*r Y:0.2*g Z:0.2*b W:0]}];
    }
    CGImageRef pixels = [context createCGImage:gray fromRect:gray.extent];
    if (!pixels) return nil;
    UIImage *output = [UIImage imageWithCGImage:pixels];
    CGImageRelease(pixels);
    return output;
}
static CGFloat shadowRadius(CGSize size) { return MIN(size.width, size.height) * 0.08; }
static UIImage *render(UIImage *image, SGArtworkDesign design, CGFloat maxPixels, BOOL cover, UIColor *tint, BOOL padLogo) {
    CGSize source = image.size;
    if (source.width <= 0 || source.height <= 0) return nil;
    SGArtworkDesign d = SGArtworkClamp(design);
    if (d.effect == SGArtworkWhiteLogo) {
        tint = UIColor.whiteColor;
        d.effect = SGArtworkOriginal;
    }
    if (d.effect == SGArtworkMonochrome) {
        image = monochrome(image, tint);
        if (!image) return nil;
        d.effect = SGArtworkOriginal;
    } else if (tint) image = [image imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGFloat ratio = MIN(1, maxPixels / MAX(source.width, source.height));
    if (ratio == 1 && d.x == 0.5 && d.y == 0.5 && d.scale == 1 && d.effect == SGArtworkOriginal) return image;
    CGSize size = CGSizeMake(ceil(source.width * ratio), ceil(source.height * ratio));
    CGFloat w = size.width * d.scale, h = size.height * d.scale;
    CGFloat dx = (0.5 - d.x) * w, dy = (0.5 - d.y) * h;
    CGFloat radius = shadowRadius(size);
    BOOL halo = !cover && (d.effect == SGArtworkShadow || d.effect == SGArtworkGlow);
    if (padLogo) {
        CGFloat margin = halo ? ceil(radius * 4) : 0;
        size.width += 2 * (ceil(fabs(dx)) + margin);
        size.height += 2 * (ceil(fabs(dy)) + margin);
    }
    return [renderer(size) imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef ctx = context.CGContext;
        CGRect bounds = (CGRect){CGPointZero, size};
        if (cover) {
            [image drawInRect:bounds];
            [[UIColor.blackColor colorWithAlphaComponent:0.66] setFill];
            UIRectFillUsingBlendMode(bounds, kCGBlendModeNormal);
        }
        CGRect target = CGRectMake((size.width - w) / 2 + dx, (size.height - h) / 2 + dy, w, h);
        if (halo) {
            BOOL glow = d.effect == SGArtworkGlow;
            CGContextSetShadowWithColor(ctx, CGSizeMake(0, glow ? 0 : radius / 2), radius,
                (glow ? UIColor.whiteColor : UIColor.blackColor).CGColor);
        }
        [image drawInRect:target];
        if (d.effect == SGArtworkOriginal) return;
        CGContextSetShadowWithColor(ctx, CGSizeZero, 0, NULL);
        CGContextSetBlendMode(ctx, kCGBlendModeSourceAtop);
        gradient(ctx, d.effect, size);
    }];
}
UIImage *SGArtworkRender(UIImage *image, SGArtworkDesign design, CGFloat maxPixels, BOOL cover) {
    return render(image, design, maxPixels, cover, nil, NO);
}
UIImage *SGArtworkRenderLogo(UIImage *image, SGArtworkDesign design, CGRect *ink,
                             SGArtistLogoAdjustments *adjustments, UIColor *accent, CGFloat thumbnailPixels) {
    if (!image || (!thumbnailPixels && design.effect == SGArtworkOriginal && design.x == 0.5 && design.y == 0.5)) return image;
    if (adjustments->trim) {
        CGRect crop = CGRectApplyAffineTransform(*ink, CGAffineTransformMakeScale(image.size.width, image.size.height));
        CGImageRef cut = CGImageCreateWithImageInRect(image.CGImage, CGRectIntegral(crop));
        if (!cut) return nil;
        image = [UIImage imageWithCGImage:cut];
        CGImageRelease(cut);
        adjustments->trim = NO;
    }
    UIColor *tint = adjustments->tint == SGArtistLogoTintAccent ? accent :
        adjustments->tint == SGArtistLogoTintWhite ? UIColor.whiteColor : nil;
    adjustments->tint = SGArtistLogoTintOriginal;
    design.scale = 1;
    UIImage *logo = render(image, design, thumbnailPixels ?: CGFLOAT_MAX, NO, tint, YES);
    if (thumbnailPixels) {
        SGArtworkDesign scale = SGArtworkDefault;
        scale.scale = adjustments->scale;
        return SGArtworkRender(logo, scale, thumbnailPixels, NO);
    }
    *ink = SGArtistLogoMeasureInk(logo);
    return logo;
}
