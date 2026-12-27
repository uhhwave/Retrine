#import "SGRModeRail.h"

static void tile(NSInteger rgb, CGRect rect, CGFloat radius) {
    [SGColorRGB(rgb) setFill];
    [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius] fill];
}

static void dot(NSInteger rgb, CGFloat x, CGFloat y, CGFloat radius) {
    [SGColorRGB(rgb) setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x-radius, y-radius, 2*radius, 2*radius)] fill];
}

// A 28pt canvas keeps the same thumb travel across all the silhouettes.
// The slider owns the bitmap. No layer, redraw or callback follows the drag.
UIImage *SGRModeSliderThumb(SGVisualMode mode) {
    if (!mode) return nil;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(28, 28)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *drawing) {
        CGContextRef ctx = drawing.CGContext;
        if (SGModeFilmStyle(mode)) {
            const SGCinemaStyle *film = SGModeCinema(mode);
            if (film->rail == SGModePixelCity || film->rail == SGModeDigitalRain || film->rail == SGModeLunaXP) {
                tile(film->glass, CGRectMake(4,1,20,26), 4);
                tile(film->accent, CGRectMake(7,4,14,20), 2);
                for (int y = 9; y < 21; y += 4) tile(film->glass, CGRectMake(10,y,8,1.5), 0);
            } else {
                dot(film->glass,14,14,13);
                dot(film->accent,14,14,11);
                dot(film->glow,14,14,8);
                dot(film->accent,14,14,4);
            }
            return;
        }
        switch (mode) {
            case SGModeLunaXP: {
                CGPoint pointer[] = {{5,1},{23,1},{23,17},{14,27},{5,17}};
                CGContextAddLines(ctx, pointer, sizeof(pointer) / sizeof(pointer[0]));
                CGContextClosePath(ctx);
                [SGColorRGB(0xF8F8F0) setFill];
                [SGColorRGB(0x16458E) setStroke];
                CGContextSetLineWidth(ctx, 1.5);
                CGContextDrawPath(ctx, kCGPathFillStroke);
                tile(0x42AB39, CGRectMake(6,2,16,5), 0);
                tile(0x98E85C, CGRectMake(6,2,16,2), 0);
                for (int x = 10; x <= 18; x += 4) tile(0x8899AE, CGRectMake(x,10,1,7), 0);
                break;
            }
            case SGModeNightCity:
                dot(0x14142E,14,14,13);
                dot(0xC6B8FF,14,14,11);
                dot(0x161329,14,14,9);
                dot(0xFFA3DF,14,14,5);
                break;
            case SGModeTokyoStereo:
                tile(0xB0BCC6, CGRectMake(3,1,22,26), 3);
                tile(0x101621, CGRectMake(4,2,20,24), 2);
                tile(0x394350, CGRectMake(5,3,18,7), 1);
                tile(0x202736, CGRectMake(5,18,18,6), 1);
                tile(0xFF6827, CGRectMake(12,3,4,22), 1);
                tile(0xFFCA85, CGRectMake(13,4,2,20), 0);
                break;
            case SGModePixelCity:
                tile(0x161128, CGRectMake(2,2,24,24), 0);
                tile(0xCA7425, CGRectMake(4,4,20,20), 0);
                tile(0xFFD048, CGRectMake(4,4,20,17), 0);
                tile(0xFFF6BF, CGRectMake(4,4,20,3), 0);
                tile(0x362635, CGRectMake(9,12,10,3), 0);
                tile(0x362635, CGRectMake(12,9,3,10), 0);
                break;
            case SGModePeriapsis:
                dot(0x0D1523, 14,14,10);
                dot(0xEADBC5, 14,14,8);
                dot(0xB38864, 16,15,5);
                CGContextTranslateCTM(ctx,14,14);
                CGContextRotateCTM(ctx,-0.38);
                [SGColorRGB(0xFFF1D5) setStroke];
                CGContextSetLineWidth(ctx,1.5);
                CGContextStrokeEllipseInRect(ctx,CGRectMake(-13,-3,26,6));
                break;
            case SGModeDigitalRain:
                tile(0x62FF91, CGRectMake(4,2,20,24), 0);
                tile(0x031B0E, CGRectMake(6,4,16,20), 0);
                tile(0x62FF91, CGRectMake(10,8,8,12), 0);
                break;
            case SGModeSundown:
                dot(0x341C1B,14,14,13);
                dot(0xFFF1C3,14,14,12);
                dot(0xA92F24,14,14,9);
                dot(0xF7CE8A,14,14,5);
                dot(0x391F19,14,14,2);
                break;
            case SGModeAurora:
                CGContextTranslateCTM(ctx,14,14);
                CGContextRotateCTM(ctx,M_PI_4);
                tile(0x153C44, CGRectMake(-10,-10,20,20), 5);
                tile(0xAEF8DF, CGRectMake(-9,-9,18,18), 5);
                tile(0x1F806E, CGRectMake(-5,-5,10,10), 3);
                break;
            case SGModeAeroDay:
            case SGModeAeroNight:
            case SGModeBubbles: {
                BOOL bubble = mode == SGModeBubbles;
                dot(0x123451,14,14,13);
                dot(0xECFBFF,14,14,12);
                dot(bubble ? 0x28779D : mode == SGModeAeroNight ? 0x194C82 : 0x007DC2,14,14,10.5);
                dot(bubble ? 0x7EE2ED : 0x67D1FF,14,17,7);
                [[UIColor colorWithWhite:1 alpha:0.72] setFill];
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(7,5,14,7)] fill];
                if (bubble) dot(0xFFFFFF,20,18,2);
                break;
            }
            default: break;
        }
    }];
}