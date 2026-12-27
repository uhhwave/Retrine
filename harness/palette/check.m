// The field color a page takes from its cover: the main color, not the bottom edge. A blue cover with a
// pale scanner border along its foot, which read by the edge turned the album page gray (device, 2026-09-18).
#import <UIKit/UIKit.h>
#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "../harness-fail.h"

// SGRTokens.m's accent comes from SGRAccent.x, which this does not compile.
UIColor *SGRAccentColor(void) { return UIColor.greenColor; }

static UIImage *cover(void) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(300, 300) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithRed:0.1 green:0.3 blue:0.9 alpha:1] setFill];
        UIRectFill(CGRectMake(0, 0, 300, 300));
        [[UIColor colorWithWhite:0.85 alpha:1] setFill];
        UIRectFill(CGRectMake(0, 255, 300, 45));
    }];
}

// An opaque, scale-one white cover isolates the backdrop's dimming and alpha ramp.
static UIImage *backdropCover(void) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    format.opaque = YES;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(16, 16) format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.whiteColor setFill];
            UIRectFill(CGRectMake(0, 0, 16, 16));
        }];
}

enum { kBackdropWidthPixels = 160, kBackdropHeightPixels = 400 };

static BOOL backdropMatches(UIImage *image, BOOL fullBleed) {
    CGImageRef backdrop = image.CGImage;
    if (!backdrop || CGImageGetWidth(backdrop) != kBackdropWidthPixels || CGImageGetHeight(backdrop) != kBackdropHeightPixels) {
        fprintf(stderr, "FAIL: backdrop must be 160x400 pixels\n");
        return NO;
    }
    uint8_t pixels[kBackdropHeightPixels][kBackdropWidthPixels][4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = CGBitmapContextCreate(pixels, kBackdropWidthPixels, kBackdropHeightPixels, 8, kBackdropWidthPixels * 4, space,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!bitmap) {
        fprintf(stderr, "FAIL: backdrop bitmap context\n");
        return NO;
    }
    CGContextDrawImage(bitmap, CGRectMake(0, 0, kBackdropWidthPixels, kBackdropHeightPixels), backdrop);
    CGContextRelease(bitmap);
    // Independent contract: black rises from 25% to 55% at 55% of the height;
    // opacity stays one until there, then falls linearly to zero. Sample pixel centers.
    // At 400 rows, half a raster pixel shifts even the steeper alpha ramp by
    // less than 1/255; allow that plus one 8-bit rounding/dithering code value.
    const double quantizationBound = 2.0 / 255.0;
    for (NSNumber *row in @[@0, @109, @219, @220, @309, @399]) {
        NSUInteger y = row.unsignedIntegerValue;
        double position = (y + 0.5) / kBackdropHeightPixels;
        double dim = 0.25 + (0.55 - 0.25) * MIN(position / 0.55, 1.0);
        double alpha = fullBleed || position <= 0.55 ? 1.0 : (1.0 - position) / (1.0 - 0.55);
        double expected[] = {(1.0 - dim) * alpha, (1.0 - dim) * alpha, (1.0 - dim) * alpha, alpha};
        for (NSNumber *column in @[@0, @79, @159]) {
            NSUInteger x = column.unsignedIntegerValue;
            for (NSUInteger channel = 0; channel < 4; channel++) {
                double actual = pixels[y][x][channel] / 255.0;
                if (fabs(actual - expected[channel]) > quantizationBound) {
                    fprintf(stderr, "FAIL: backdrop (%lu,%lu) channel %lu: %.6f expected %.6f within 2/255\n",
                        (unsigned long)x, (unsigned long)y, (unsigned long)channel, actual, expected[channel]);
                    return NO;
                }
            }
        }
    }
    printf("backdrop: dimming and alpha ramp match within 2/255\n");
    return YES;
}

static CGFloat linear(CGFloat c) { return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4); }
static CGFloat luminance(CGFloat r, CGFloat g, CGFloat b) { return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b); }

static CGFloat contrast(UIColor *text, UIColor *field) {
    CGFloat r, g, b, a, fr, fg, fb, fa;
    [text getRed:&r green:&g blue:&b alpha:&a];
    [field getRed:&fr green:&fg blue:&fb alpha:&fa];
    CGFloat on = luminance(r * a + fr * (1 - a), g * a + fg * (1 - a), b * a + fb * (1 - a));
    return (on + 0.05) / (luminance(fr, fg, fb) + 0.05);
}

static CGFloat luminanceOf(UIColor *color) {
    CGFloat r, g, b, a;
    [color getRed:&r green:&g blue:&b alpha:&a];
    return luminance(r, g, b);
}

static void checkPage(void) {
    CGFloat worst = 99, dark = 1, light = 0, player = 0;
    for (int i = 0; i < 24 * 3 * 4; i++) {
        UIColor *cover = [UIColor colorWithHue:(i % 24) / 24.0 saturation:(i / 24 % 3) / 2.0 brightness:(i / 72) / 3.0 alpha:1];
        UIColor *page = SGRPageColorFor(cover);
        worst = MIN(worst, contrast(SGRPageSecondary(), page));
        dark = MIN(dark, luminanceOf(page)), light = MAX(light, luminanceOf(page));
        player = MAX(player, luminanceOf(SGRFieldColorFor(cover)));
    }
    HARNESS_CHECK(worst >= 4.5 && dark >= 0.0199 && light <= 0.0801 && player <= 0.0701);
    HARNESS_CHECK(luminanceOf(SGRFieldColorFor(UIColor.blackColor)) == 0);
    UIView *row = [UIView new];
    UILabel *gray = [UILabel new], *white = [UILabel new];
    gray.textColor = [UIColor colorWithWhite:0xB3 / 255.0 alpha:1];
    white.textColor = UIColor.whiteColor;
    [row addSubview:gray];
    [row addSubview:white];
    SGRLiftGrays(row);
    HARNESS_CHECK(contrast(gray.textColor, SGRPageColorFor(UIColor.magentaColor)) >= 4.5 && [white.textColor isEqual:UIColor.whiteColor]);
    CGFloat r, g, b, a;
    [SGRPageColorFor([UIColor colorWithRed:0 green:0 blue:0.03 alpha:1]) getRed:&r green:&g blue:&b alpha:&a];
    HARNESS_CHECK(b - r <= 0.02);
    UIColor *blue = SGRPageColorFor([UIColor colorWithRed:0.1 green:0.2 blue:0.9 alpha:1]);
    UIColor *ink = SGRPagePlayingColor(blue, UIColor.redColor);
    [ink getRed:&r green:&g blue:&b alpha:&a];
    HARNESS_CHECK(b > r + 0.05 && contrast(ink, blue) > 4.49);
    UIColor *mutedBlue = SGRPageColorFor([UIColor colorWithRed:0.36 green:0.38 blue:0.40 alpha:1]);
    ink = SGRPagePlayingColor(mutedBlue, UIColor.magentaColor);
    [ink getRed:&r green:&g blue:&b alpha:&a];
    HARNESS_CHECK(a > 0.8 && b > 0.8 && b > r + 0.15 && contrast(ink, mutedBlue) > 4.49);
    UIColor *neutral = SGRPageColorFor(UIColor.whiteColor);
    HARNESS_CHECK(contrast(SGRPagePlayingColor(neutral, UIColor.redColor), neutral) > 4.49);
    HARNESS_CHECK([SGRPagePlayingColor(UIColor.blackColor, UIColor.redColor) isEqual:UIColor.redColor]);
    printf("page: luminance %.3f to %.3f, contrast %.2f:1, player ceiling %.3f\n", dark, light, worst, player);
}

int main(void) {
    @autoreleasepool {
        checkPage();
        __block int done = 0, fails = 0;
        for (int main = 0; main < 2; main++) {
            SGRPaletteRequest request = {.mainColor = main, .page = main};
            [SGRPalette paletteForImage:cover() request:request completion:^(SGRPalette *palette) {
                CGFloat r, g, b, a;
                [palette.fieldColor getRed:&r green:&g blue:&b alpha:&a];
                BOOL blue = b > r + 0.05 && b > g;
                printf("%s: field %.3f %.3f %.3f, %s\n", main ? "main color" : "bottom edge", r, g, b, blue ? "blue" : "gray");
                if (blue != (BOOL)main) fails++;
                CGFloat limit = SGRIncreaseContrast() ? 0.04 : main ? 0.08 : 0.07;
                if (fabs(luminanceOf(palette.fieldColor) - limit) > 0.001) fails++;
                done++;
            }];
        }
        for (NSNumber *full in @[@NO, @YES]) {
            SGRPaletteRequest request = {.backdropSize = {kBackdropWidthPixels, kBackdropHeightPixels}, .fullBleed = full.boolValue};
            [SGRPalette paletteForImage:backdropCover() request:request completion:^(SGRPalette *palette) {
                if (!backdropMatches(palette.backdrop, full.boolValue)) fails++;
                done++;
            }];
        }
        NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:45];
        while (done < 4 && limit.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        if (done != 4) { fprintf(stderr, "FAIL: received %d of 4 palette completions\n", done); return 1; }
        printf(fails ? "FAIL\n" : "PASS\n");
        return fails;
    }
}
