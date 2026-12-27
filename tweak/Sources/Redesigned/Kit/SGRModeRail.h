#pragma once
#import "Core/SGVisualMode.h"
#import "Settings/SGModPage.h"

// One static silhouette. The slider continues to own progress, scrubbing and RTL.
static inline CGFloat SGRModeRailHeight(SGVisualMode mode) {
    if (SGModeFilmStyle(mode)) mode = SGModeCinema(mode)->rail;
    switch (mode) {
        case SGModeBubbles: return 14;
        case SGModeAurora:
        case SGModePixelCity:
        case SGModeLunaXP: return 10;
        case SGModeDigitalRain:
        case SGModePeriapsis: return 9;
        case SGModeNightCity: return 8;
        case SGModeSundown: return 8;
        case SGModeTokyoStereo: return 11;
        default: return 0;
    }
}

static inline CAShapeLayer *SGRModeRailMask(SGVisualMode mode, CGSize size) {
    if (SGModeFilmStyle(mode)) mode = SGModeCinema(mode)->rail;
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = (CGRect){CGPointZero, size};
    // Append the ticks to one path, even on a wide iPad slider.
    CGMutablePathRef path = CGPathCreateMutable();
    CGFloat width = size.width, height = size.height, mid = height / 2;
    if (mode == SGModeBubbles || mode == SGModeAurora) {
        NSInteger count = MAX(1, lround(width / (mode == SGModeBubbles ? 23 : 64)));
        CGFloat step = width / count;
        mask.lineWidth = 4;
        mask.strokeColor = UIColor.blackColor.CGColor;
        mask.fillColor = NULL;
        CGPathMoveToPoint(path, NULL, 0, mid);
        for (NSInteger i = 0; i < count; ++i) {
            CGFloat y = mid + (i % 2 ? 1 : -1) * (mid - 2) * 4/3;
            CGPathAddCurveToPoint(path, NULL, (i+0.36)*step, y, (i+0.64)*step, y, (i+1)*step, mid);
        }
    } else if (mode == SGModePeriapsis) {
        // Fine markings below an uninterrupted time line.
        CGPathAddRect(path, NULL, CGRectMake(0, 0, width, 3));
        NSInteger divisions = MAX(1, lround(width / 30)) * 5;
        for (NSInteger i = 0; i <= divisions; ++i) {
            CGFloat x = (width - 1) * i / divisions;
            CGPathAddRect(path, NULL, CGRectMake(x, 4, 1, i % 5 ? 2 : 5));
        }
    } else if (mode == SGModeNightCity) {
        // The bridge in perspective, with the handrail carrying the time.
        CGPathAddRect(path, NULL, CGRectMake(0, 0, width, 2.5));
        CGPathAddRect(path, NULL, CGRectMake(0, height - 1, width, 1));
        NSInteger posts = MAX(1, lround(width / 18));
        CGFloat span = width / posts;
        for (NSInteger i = 0; i < posts; ++i) {
            CGFloat x = (i + .5) * span;
            CGPathMoveToPoint(path, NULL, x - 2, height - 1);
            CGPathAddLineToPoint(path, NULL, x + 1, 2.5);
            CGPathAddLineToPoint(path, NULL, x + 2.5, 2.5);
            CGPathAddLineToPoint(path, NULL, x - .5, height - 1);
            CGPathCloseSubpath(path);
        }
    } else if (mode == SGModeTokyoStereo) {
        // Twin rows of lights are cut into the same mask. Both channels
        // represent track position, including when playback is paused.
        NSInteger count = MAX(1, lround(width / 7));
        CGFloat step = width / count, h = (height - 2) / 2;
        for (NSInteger i = 0; i < count; ++i) {
            CGFloat x = i * step + 0.75;
            CGPathAddRect(path, NULL, CGRectMake(x, 0, step - 1.5, h));
            CGPathAddRect(path, NULL, CGRectMake(x, height - h, step - 1.5, h));
        }
    } else {
        BOOL road = mode == SGModeSundown;
        if (road) {
            CGPathAddRect(path, NULL, CGRectMake(0, 0, width, 1.5));
            CGPathAddRect(path, NULL, CGRectMake(0, height-1.5, width, 1.5));
        }
        CGFloat spacing = road ? 18 : mode == SGModeDigitalRain ? 5 : mode == SGModeLunaXP ? 9 : 14;
        NSInteger count = MAX(1, lround(width / spacing));
        CGFloat step = width / count;
        for (NSInteger i = 0; i < count; ++i) {
            CGFloat h = road ? 2 : mode == SGModeDigitalRain ? (i % 4 ? 5 : height) : height;
            CGFloat gap = road ? step * 0.4 : mode == SGModePixelCity ? 2 : 1;
            CGRect cell = CGRectMake(i*step + gap/2, mid - h/2, step - gap, h);
            if (mode == SGModeLunaXP) CGPathAddRoundedRect(path, NULL, cell, 1.5, 1.5);
            else CGPathAddRect(path, NULL, cell);
        }
    }
    mask.path = path;
    CGPathRelease(path);
    return mask;
}

UIImage *SGRModeSliderThumb(SGVisualMode mode);

// Use the player accent even on light pages such as Luna and Aero Day.
static inline UIColor *SGRModeRailInk(SGVisualMode mode) {
    if (SGModeFilmStyle(mode)) return SGColorRGB(SGModeCinema(mode)->accent);
    switch (mode) {
        case SGModeAeroDay:
        case SGModeAeroNight: return SGColorRGB(0x75DAFF);
        case SGModePixelCity: return SGColorRGB(0xFFD048);
        case SGModeBubbles: return SGColorRGB(0x8DEEDC);
        case SGModeNightCity: return SGColorRGB(0xFFA3DF);
        case SGModeTokyoStereo: return SGColorRGB(0x70F7CB);
        case SGModePeriapsis: return SGColorRGB(0xEADBC5);
        case SGModeDigitalRain: return SGColorRGB(0x62FF91);
        case SGModeAurora: return SGColorRGB(0x79F1D2);
        case SGModeSundown: return SGColorRGB(0xFFB65B);
        case SGModeLunaXP: return SGColorRGB(0x94E657);
        default: return UIColor.whiteColor;
    }
}

// The amber cue rides on the existing progress fill. It never observes
// playback or fires its own timer. Use the same cue at all three sizes.
static inline void SGRTokyoStereoPlaceCue(CALayer *fill, BOOL rtl) {
    CALayer *cue = fill.sublayers.firstObject;
    if (!cue) {
        cue = [CALayer layer];
        cue.backgroundColor = SGColorRGB(0xFF923F).CGColor;
        [fill addSublayer:cue];
    }
    CGFloat width = CGRectGetWidth(fill.bounds), tip = MIN(12, width);
    CGRect frame = CGRectMake(rtl ? 0 : width - tip, 0, tip, CGRectGetHeight(fill.bounds));
    if (!CGRectEqualToRect(cue.frame, frame)) cue.frame = frame;
}

// The picker and the landscape slider each own one of these. Only the filled
// rectangle advances. The path belongs to the entire track and stays still.
static inline CALayer *SGRModeMakeRail(SGVisualMode mode) {
    CALayer *track = [CALayer layer], *fill = [CALayer layer];
    track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.28].CGColor;
    track.masksToBounds = YES;
    fill.backgroundColor = SGRModeRailInk(mode).CGColor;
    [track addSublayer:fill];
    return track;
}

static inline void SGRModePlaceRail(CALayer *rail, SGVisualMode mode, CGRect bounds, CGFloat share, BOOL rtl) {
    if (!rail) return;
    CGFloat h = SGRModeRailHeight(mode), height = h ?: 4;
    CGFloat width = CGRectGetWidth(bounds);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    rail.hidden = width < 4;
    if (!rail.hidden) {
        CGRect frame = CGRectMake(bounds.origin.x, CGRectGetMidY(bounds) - height / 2, width, height);
        if (!CGRectEqualToRect(rail.frame, frame)) rail.frame = frame;
        if (h && (!rail.mask || !CGSizeEqualToSize(rail.mask.bounds.size, frame.size)))
            rail.mask = SGRModeRailMask(mode, frame.size);
        if (!h) rail.cornerRadius = height / 2;
        CGFloat played = width * (isfinite(share) ? MAX(0, MIN(1, share)) : 0);
        CGRect fill = CGRectMake(rtl ? width - played : 0, 0, played, height);
        if (!CGRectEqualToRect(rail.sublayers.firstObject.frame, fill))
            rail.sublayers.firstObject.frame = fill;
        if (mode == SGModeTokyoStereo) SGRTokyoStereoPlaceCue(rail.sublayers.firstObject, rtl);
    }
    [CATransaction commit];
}