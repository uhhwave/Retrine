#pragma once
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

static inline NSDictionary *SGRSundownRoles(void) {
    return @{@"canvas":@0x1D1312, @"card":@0x382222, @"glass":@0x311A16,
             @"primary":@0xFFF7E9, @"secondary":@0xF6C9BB, @"accent":@0xFFB65B};
}

static inline void SGRSundownGradient(CAGradientLayer *layer, BOOL bar, BOOL selected, BOOL play) {
    // A diner jukebox's chrome lip, cream keys and red enamel surround.
    NSInteger face = selected ? 0xFFF5D4 : play ? 0xCE4237 : bar ? 0x8D3028 : 0x674539;
    NSInteger bottom = selected ? 0xFFD992 : play ? 0x8C211D : bar ? 0x591B19 : 0x3D2921;
    layer.colors = @[(id)SGColorRGB(0xFFF6DE).CGColor, (id)SGColorRGB(face).CGColor,
                     (id)SGColorRGB(bottom).CGColor, (id)SGColorRGB(0x291D18).CGColor,
                     (id)SGColorRGB(0xD7C4A8).CGColor];
    layer.locations = @[@0, @0.07, @0.91, @0.95, @1];
    layer.borderWidth = 1;
    layer.borderColor = SGColorRGB(selected ? 0xFFE7BA : 0xCDAF87).CGColor;
}

static inline void SGRSundownReflection(CGContextRef ctx) {
    CGContextSetRGBStrokeColor(ctx, 1, 0.93, 0.76, 0.88);
    CGContextStrokeRectWithWidth(ctx, CGRectMake(3, 3, 154, 154), 5);
}