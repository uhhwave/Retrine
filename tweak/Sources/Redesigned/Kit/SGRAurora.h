#pragma once
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

static inline NSDictionary *SGRAuroraRoles(void) {
    return @{@"canvas":@0x0B171B, @"card":@0x192D2E, @"glass":@0x152726,
             @"primary":@0xF4FCFF, @"secondary":@0xC2D6F4, @"accent":@0x79F1D2};
}

static inline void SGRAuroraGradient(CAGradientLayer *layer, BOOL bar, BOOL selected, BOOL play) {
    // Softly frosted media keys, lit by the green sweep in the photograph.
    NSInteger top = selected ? 0xD7FFF2 : play ? 0x166456 : bar ? 0x203738 : 0x344345;
    NSInteger bottom = selected ? 0x86EEC7 : play ? 0x123D37 : 0x0C191E;
    layer.colors = @[(id)SGColorRGB(top).CGColor, (id)SGColorRGB(bottom).CGColor];
    layer.borderColor = [SGColorRGB(0xB1FFE1) colorWithAlphaComponent:play || selected ? 0.74 : 0.32].CGColor;
    layer.borderWidth = 1;
}

static inline void SGRAuroraReflection(CGContextRef ctx) {
    // Soft curtain glow from the upper corners of the cached 160 pt cover texture.
    CGFloat colors[] = {0.58, 1, 0.89, 0.25, 0.45, 0.56, 1, 0.14, 0, 0, 0, 0};
    CGFloat stops[] = {0, 0.35, 1};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGGradientRef veil = CGGradientCreateWithColorComponents(rgb, colors, stops, 3);
    CGContextDrawLinearGradient(ctx, veil, CGPointMake(0, 0), CGPointMake(120, 128), 0);
    CGGradientRelease(veil);
    CGColorSpaceRelease(rgb);
}