#pragma once
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

static inline NSDictionary *SGRPeriapsisRoles(void) {
    return @{@"canvas":@0x080D18, @"card":@0x192334, @"glass":@0x162232,
             @"primary":@0xF8F6F1, @"secondary":@0xCFD5DE, @"accent":@0xEADBC5};
}

static inline void SGRPeriapsisGradient(CAGradientLayer *layer, BOOL bar, BOOL selected, BOOL play) {
    if (selected) {
        layer.startPoint = CGPointMake(0.28, 0);
        layer.endPoint = CGPointMake(0.72, 1);
        layer.colors = @[(id)SGColorRGB(0xB7CDE3).CGColor, (id)SGColorRGB(0xFFFAEC).CGColor,
                         (id)SGColorRGB(0xE4BF91).CGColor];
        layer.borderWidth = 1;
        layer.borderColor = SGColorRGB(0xFFFAEC).CGColor;
        return;
    }
    layer.startPoint = CGPointMake(0.30, 0);
    layer.endPoint = CGPointMake(0.70, 1);
    layer.colors = @[(id)SGColorRGB(play ? 0x755032 : bar ? 0x263544 : 0x394659).CGColor,
                     (id)SGColorRGB(play ? 0x322D32 : 0x111B29).CGColor,
                     (id)SGColorRGB(play ? 0x263544 : 0x080D18).CGColor];
    layer.borderWidth = 1;
    layer.borderColor = [SGColorRGB(play ? 0xEADBC5 : 0xBFCFDF) colorWithAlphaComponent:play ? 0.90 : 0.46].CGColor;
}

static inline void SGRPeriapsisReflection(CGContextRef ctx) {
    // A thin warm glow along the top curve and a faint starfield in the dark corners.
    CGFloat colors[] = {0.99, 0.87, 0.68, 0.25, 0.72, 0.84, 1, 0.14, 0, 0, 0, 0};
    CGFloat stops[] = {0, 0.32, 1};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGGradientRef arc = CGGradientCreateWithColorComponents(rgb, colors, stops, 3);
    CGContextDrawRadialGradient(ctx, arc, CGPointMake(20, -10), 8, CGPointMake(20, -10), 130, 0);
    CGGradientRelease(arc);
    CGColorSpaceRelease(rgb);
    CGContextSetRGBFillColor(ctx, 0.98, 0.96, 0.92, 0.50);
    const CGPoint stars[] = {{14, 18}, {32, 10}, {140, 26}, {146, 138}, {22, 144}, {128, 148}};
    for (size_t i = 0; i < sizeof(stars) / sizeof(stars[0]); i++)
        CGContextFillEllipseInRect(ctx, CGRectMake(stars[i].x, stars[i].y, 2, 2));
}