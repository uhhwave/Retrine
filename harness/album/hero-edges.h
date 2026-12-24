// A full-bleed hero over a flat cover, drawn over the page's color, down its middle at 2x. White status text reads
// at 4.5:1 and the title at 4.5:1; between the two the picture eases into the page: no row darker than both the cover
// and the page (a dark lid or band), and no fall steeper than a white cover's gentle ramp. The same with the page
// scrolled up under the status bar, of the part still on screen.
#import <UIKit/UIKit.h>
#import "../harness-fail.h"

static const CGFloat kEdgeScale = 2, kEdgeStatusY = 30, kEdgeStatusEnd = 140, kEdgeTitleRise = 56;
static const double kEdgeTextContrast = 4.5, kEdgeRounding = 0.1;
// Levels of 255: 8-bit rounding of the layers over one another, and the most a channel changes a point, taken over
// kEdgeSpan points since the Mac draws a gradient in stairs.
static const double kEdgeDarker = 3, kEdgeTopSlope = 2.5, kEdgeFootSlope = 3;
static const size_t kEdgeSpan = 8;
static const CGFloat kEdgeScrolls[] = {0, 30, 40, 80, 160, 0};

static double edgeWhiteContrast(const double rgb[3]) {
    static const double weights[] = {0.2126, 0.7152, 0.0722};
    double luminance = 0;
    for (int c = 0; c < 3; c++) {
        double v = rgb[c] / 255;
        luminance += weights[c] * (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4));
    }
    return 1.05 / (luminance + 0.05);
}

static void edgeLevels(UIColor *color, double out[3]) {
    CGFloat r, g, b;
    HARNESS_CHECK([color getRed:&r green:&g blue:&b alpha:NULL]);
    out[0] = r * 255, out[1] = g * 255, out[2] = b * 255;
}

// RGB levels a row, `scale` rows a point, of `hero` drawn over `page`.
static NSData *edgeRows(UIView *hero, UIColor *page, CGFloat scale) {
    size_t rows = (size_t)lround(hero.bounds.size.height * scale);
    NSMutableData *pixels = [NSMutableData dataWithLength:rows * 4], *levels = [NSMutableData dataWithLength:rows * 3 * sizeof(double)];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(pixels.mutableBytes, 1, rows, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    HARNESS_CHECK(c);
    CGContextTranslateCTM(c, 0, rows);
    CGContextScaleCTM(c, scale, -scale);
    CGContextTranslateCTM(c, -CGRectGetMidX(hero.bounds), 0);
    [hero.layer renderInContext:c];
    CGContextRelease(c);
    const uint8_t *bytes = pixels.bytes;
    double under[3], *out = levels.mutableBytes;
    edgeLevels(page, under);
    for (size_t row = 0; row < rows; row++)
        for (int k = 0; k < 3; k++) out[row * 3 + k] = bytes[row * 4 + k] + under[k] * (1 - bytes[row * 4 + 3] / 255.0);
    return levels;
}

static void checkHeroEdges(NSString *name, UIView *hero, UIColor *cover, UIColor *page, CGFloat scrolled) {
    double picture[3], under[3];
    edgeLevels(cover, picture);
    edgeLevels(page, under);
    NSData *levels = edgeRows(hero, page, kEdgeScale);
    const double *rgb = levels.bytes;
    size_t rows = levels.length / (3 * sizeof(double)), span = kEdgeSpan * (size_t)kEdgeScale;
    size_t first = (size_t)(scrolled * kEdgeScale);
    HARNESS_CHECK(fabs([hero convertPoint:CGPointZero toView:nil].y + scrolled) < 0.01);
    double top = 0, foot = 0, darker = 0;
    for (size_t row = first; row < rows; row++) {
        for (int c = 0; c < 3; c++) {
            double dark = MIN(picture[c], under[c]) - rgb[row * 3 + c];
            if (dark > kEdgeDarker)
                HARNESS_FAIL(@"%@ up %.0fpt: %c at %.1fpt is %.0f, %.0f darker than both the cover and the page", name, scrolled, "RGB"[c],
                             row / kEdgeScale, rgb[row * 3 + c], dark);
            darker = MAX(darker, dark);
            if (row < first + span) continue;
            double slope = fabs(rgb[row * 3 + c] - rgb[(row - span) * 3 + c]) / kEdgeSpan;
            double *steepest = row < first + kEdgeStatusEnd * kEdgeScale ? &top : &foot;
            *steepest = MAX(*steepest, slope);
        }
    }
    if (top > kEdgeTopSlope) HARNESS_FAIL(@"%@ up %.0fpt: the top changes %.2f levels a point (limit %.1f)", name, scrolled, top, kEdgeTopSlope);
    if (foot > kEdgeFootSlope) HARNESS_FAIL(@"%@ up %.0fpt: the foot changes %.2f levels a point (limit %.1f)", name, scrolled, foot, kEdgeFootSlope);
    double status = edgeWhiteContrast(rgb + (first + (size_t)(kEdgeStatusY * kEdgeScale)) * 3);
    double title = edgeWhiteContrast(rgb + (rows - (size_t)(kEdgeTitleRise * kEdgeScale)) * 3);
    if (MIN(status, title) < kEdgeTextContrast - kEdgeRounding)
        HARNESS_FAIL(@"%@ up %.0fpt: white text reads at %.2f in the status bar and %.2f at the title", name, scrolled, status, title);
    NSLog(@"[harness] PASS %@ hero edges up %.0fpt: top %.2f and foot %.2f levels a point, %.1f darker, status %.2f, title %.2f",
          name, scrolled, top, foot, darker, status, title);
}

static NSDictionary<NSString *, UIColor *> *edgeCovers(void) {
    return @{@"violet": [UIColor colorWithRed:146 / 255.0 green:106 / 255.0 blue:176 / 255.0 alpha:1],
             @"orange": [UIColor colorWithRed:240 / 255.0 green:150 / 255.0 blue:70 / 255.0 alpha:1],
             @"magenta": [UIColor colorWithRed:1 green:0 blue:1 alpha:1],
             @"white": [UIColor colorWithRed:1 green:1 blue:1 alpha:1],
             @"black": [UIColor colorWithRed:0 green:0 blue:0 alpha:1]};
}

static UIImage *edgeCover(UIColor *color) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat new];
    format.scale = 1;
    format.opaque = YES;
    CGRect square = CGRectMake(0, 0, 300, 300);
    return [[[UIGraphicsImageRenderer alloc] initWithBounds:square format:format] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [color setFill];
        [c fillRect:square];
    }];
}
