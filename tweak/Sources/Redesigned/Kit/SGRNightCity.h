#pragma once
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

static inline NSDictionary *SGRNightCityRoles(void) {
    return @{@"canvas":@0x090514, @"card":@0x281332, @"glass":@0x1B102C,
             @"primary":@0xFCFAFF, @"secondary":@0xDECDEF, @"accent":@0xFFA3DF};
}

static inline void SGRNightCityGradient(CAGradientLayer *layer, BOOL bar, BOOL selected, BOOL play) {
    // The glass catches the projection on the left and the violet skyline on the right.
    BOOL lit = play || selected;
    layer.startPoint = CGPointMake(0, 0.3);
    layer.endPoint = CGPointMake(1, 0.7);
    layer.colors = @[(id)SGColorRGB(play ? 0xAC1B69 : selected ? 0x822061 : 0x541442).CGColor,
                     (id)SGColorRGB(lit ? 0x64194F : bar ? 0x2D1133 : 0x3B1541).CGColor,
                     (id)SGColorRGB(lit ? 0x411C65 : 0x1B102C).CGColor,
                     (id)SGColorRGB(selected ? 0x392D77 : 0x2F2359).CGColor];
    layer.locations = @[@0, @0.34, @0.72, @1];
    layer.borderColor = [SGColorRGB(play ? 0xFFA3DF : 0xB7A2FF) colorWithAlphaComponent:lit ? 0.95 : 0.55].CGColor;
    layer.borderWidth = lit ? 1.5 : 1;
}

static inline void SGRNightCityReflection(CGContextRef ctx) {
    // Projector spill and fine rain at the edge of the sleeve.
    CGFloat colors[] = {1, .16, .65, .24, 1, .16, .65, 0, .55, .46, 1, 0, .55, .46, 1, .21};
    CGFloat stops[] = {0, 0.18, 0.82, 1};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGGradientRef light = CGGradientCreateWithColorComponents(rgb, colors, stops, 4);
    CGContextDrawLinearGradient(ctx, light, CGPointMake(0, 0), CGPointMake(160, 160), 0);
    CGGradientRelease(light);
    CGColorSpaceRelease(rgb);
    CGContextSaveGState(ctx);
    CGContextSetLineWidth(ctx, 1.5);
    CGContextSetRGBStrokeColor(ctx, 1, 0.46, 0.71, 0.53);
    CGContextMoveToPoint(ctx, 6, 0);
    CGContextAddLineToPoint(ctx, 10, 44);
    CGContextMoveToPoint(ctx, 15, 7);
    CGContextAddLineToPoint(ctx, 16, 23);
    CGContextStrokePath(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.73, 0.65, 1, 0.53);
    CGContextMoveToPoint(ctx, 146, 107);
    CGContextAddLineToPoint(ctx, 151, 160);
    CGContextMoveToPoint(ctx, 138, 135);
    CGContextAddLineToPoint(ctx, 139, 151);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
}