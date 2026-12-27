#pragma once
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

// Tokyo Stereo uses the material palette of an early portable cassette deck.
// The orange cue always means transport, the phosphor green means playback.
static inline NSDictionary *SGRTokyoStereoRoles(void) {
    return @{@"canvas":@0x0E1416, @"card":@0x1A2428, @"glass":@0x141C20,
             @"primary":@0xF4F3ED, @"secondary":@0xC1D1CD, @"accent":@0x70F7CB};
}

static inline void SGRTokyoStereoGradient(CAGradientLayer *face, BOOL bar, BOOL selected, BOOL play) {
    face.borderWidth = 1;
    face.borderColor = SGColorRGB(selected ? 0xFFAE60 : 0x747D80).CGColor;
    if (play) {
        // A recessed orange key inside a machined collar.
        face.type = kCAGradientLayerRadial;
        face.startPoint = CGPointMake(0.5,0.5);
        face.endPoint = CGPointMake(1,1);
        face.colors = @[(id)SGColorRGB(0xFFBC6C).CGColor, (id)SGColorRGB(0xFF8C37).CGColor,
                        (id)SGColorRGB(0xC45016).CGColor, (id)SGColorRGB(0x0B1012).CGColor,
                        (id)SGColorRGB(0x131D20).CGColor, (id)SGColorRGB(0xF4ECE0).CGColor,
                        (id)SGColorRGB(0x838E92).CGColor, (id)SGColorRGB(0x181C20).CGColor];
        face.locations = @[@0, @0.67, @0.75, @0.77, @0.81, @0.83, @0.94, @1];
    } else if (selected) {
        // A satin aluminium key and its orange index stripe.
        face.colors = @[(id)SGColorRGB(0xFFFFFF).CGColor, (id)SGColorRGB(0xE7E6DD).CGColor,
                        (id)SGColorRGB(0xBDC5C6).CGColor, (id)SGColorRGB(0xE4E4DA).CGColor,
                        (id)SGColorRGB(0x373C3F).CGColor, (id)SGColorRGB(0xFF832E).CGColor];
        face.locations = @[@0, @0.07, @0.68, @0.89, @0.91, @0.92];
    } else {
        face.colors = @[(id)SGColorRGB(0xADB4B4).CGColor, (id)SGColorRGB(bar ? 0x374044 : 0x525D63).CGColor,
                        (id)SGColorRGB(bar ? 0x1D252A : 0x343E44).CGColor, (id)SGColorRGB(0x141B1F).CGColor,
                        (id)SGColorRGB(0x080D10).CGColor, (id)SGColorRGB(0x535B5D).CGColor];
        face.locations = @[@0, @0.05, @0.13, @0.86, @0.94, @1];
    }
}

// Clear cassette case. Only the hinge, trim and small colour index touch
// the artwork. All sizes share the same texture in the running app.
static inline void SGRTokyoStereoSleeve(CGContextRef ctx) {
    CGContextSetRGBFillColor(ctx,0.035,0.05,0.06,0.86);
    CGContextFillRect(ctx,CGRectMake(0,0,10,160));
    CGContextSetRGBFillColor(ctx,0.85,0.90,0.89,0.68);
    CGContextFillRect(ctx,CGRectMake(2,0,1,160));
    CGContextFillRect(ctx,CGRectMake(9,0,1.5,160));
    CGContextFillRect(ctx,CGRectMake(10,1,149,1.5));
    CGContextSetRGBFillColor(ctx,1,0.49,0.16,1);
    CGContextFillRect(ctx,CGRectMake(3,13,5,24));
    CGContextSetRGBFillColor(ctx,0.44,0.97,0.80,1);
    CGContextFillRect(ctx,CGRectMake(3,39,5,9));
    CGContextSetRGBFillColor(ctx,1,1,1,0.033);
    CGContextMoveToPoint(ctx,11,2);
    CGContextAddLineToPoint(ctx,124,2);
    CGContextAddLineToPoint(ctx,11,52);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
}