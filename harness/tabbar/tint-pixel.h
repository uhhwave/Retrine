#import <UIKit/UIKit.h>

typedef struct { uint8_t r, g, b, a; } BarPixel;

static inline BarPixel barPixel(UIView *view) {
    BarPixel pixel = {0};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(&pixel, 1, 1, 8, sizeof(pixel), space,
                                                  kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGContextTranslateCTM(context, -CGRectGetMidX(view.bounds), -CGRectGetMidY(view.bounds));
    [view.layer renderInContext:context];
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return pixel;
}
