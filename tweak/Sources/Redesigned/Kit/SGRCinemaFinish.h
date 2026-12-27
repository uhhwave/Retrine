#pragma once
#import "Core/SGCinemaBar.h"
#import "Settings/SGModPage.h"

// Only tint the glass. UIKit supplies the outside edge, refraction and lens.
// The mini's play control and the pre-26 selection need their own inner fill.
static inline void SGRCinemaBarGradient(SGVisualMode mode, CAGradientLayer *layer, BOOL key) {
    SGCinemaBarPalette palette = SGCinemaBarColors(mode);
    CGFloat r, g, b, red, green, blue;
    [SGColorRGB(palette.shade) getRed:&r green:&g blue:&b alpha:NULL];
    [SGColorRGB(palette.ink) getRed:&red green:&green blue:&blue alpha:NULL];
    id (^reflection)(CGFloat) = ^id(CGFloat amount) {
        return (id)[UIColor colorWithRed:r + (red-r)*amount green:g + (green-g)*amount
                                    blue:b + (blue-b)*amount alpha:1].CGColor;
    };
    layer.colors = key ? @[reflection(.23), reflection(.18), reflection(.14), reflection(.17)]
                       : @[reflection(.045), reflection(.015), reflection(0), reflection(.015)];
    layer.locations = @[@0, @.16, @.86, @1];
    if (key) {
        layer.borderWidth = .5;
        layer.borderColor = [UIColor colorWithWhite:1 alpha:.16].CGColor;
    }
    layer.cornerCurve = kCACornerCurveContinuous;
    layer.masksToBounds = YES;
}

static inline CGFloat SGRCinemaBarOpacity(void) {
    if (UIAccessibilityIsReduceTransparencyEnabled() || UIAccessibilityDarkerSystemColorsEnabled()) return 1;
    return .78;
}

// Full-size transport controls retain the original film finishes.
typedef NS_ENUM(NSInteger, SGRCinemaMaterial) {
    SGRCinemaNeon, SGRCinemaStreak, SGRCinemaLine, SGRCinemaEnamel,
    SGRCinemaPoster, SGRCinemaConsole, SGRCinemaTicket
};

typedef struct {
    SGRCinemaMaterial material;
    CGFloat radius, keyRadius;
    NSInteger top, bottom, ink;
} SGRCinemaFinish;

static inline const SGRCinemaFinish *SGRCinemaFinishFor(SGVisualMode mode) {
    static const SGRCinemaFinish finishes[SGModeCount] = {
        [SGModeAfterHours] = {SGRCinemaNeon, 16, 11, 0x073232, 0x082126, 0x88FFF1},
        [SGModeLastRide] = {SGRCinemaStreak, 27, 23, 0x063A2D, 0x05221D, 0xADFFD1},
        [SGModeNightWatch] = {SGRCinemaLine, 10, 6, 0x17324A, 0x0D1729, 0xB2E4FF},
        [SGModeTwistContest] = {SGRCinemaEnamel, 19, 14, 0xFFF1C6, 0xECB064, 0x4B0E20},
        [SGModeTheSignal] = {SGRCinemaLine, 4, 2, 0x431A10, 0x1D0E0B, 0xFFB07C},
        [SGModeBlueSession] = {SGRCinemaPoster, 7, 3, 0xFFC654, 0xFF9652, 0x270E22},
        [SGModeBlackout] = {SGRCinemaConsole, 4, 2, 0x311A3F, 0x201129, 0xFFC08B},
        [SGModeOctoberFlight] = {SGRCinemaEnamel, 32, 28, 0xFFE798, 0xFFAD4D, 0x291B29},
        [SGModeSixthStation] = {SGRCinemaTicket, 12, 8, 0xFFF6DC, 0xE8D6A8, 0x103C40},
        [SGModeJellyfishJam] = {SGRCinemaEnamel, 36, 32, 0xFFF78B, 0xFFCE28, 0x093C5B},
        [SGModeWingsOfLight] = {SGRCinemaStreak, 30, 25, 0x6A4D89, 0x372753, 0xFFF2FF},
        [SGModeWildfire] = {SGRCinemaNeon, 24, 20, 0x521D15, 0x2F1011, 0xFFD49B},
        [SGModeLastFloor] = {SGRCinemaTicket, 6, 3, 0xFFBB6D, 0xF58343, 0x340F0A},
        [SGModeCaravan] = {SGRCinemaLine, 9, 5, 0x3D2B17, 0x19100D, 0xFFCC75},
        [SGModeTimeSignal] = {SGRCinemaConsole, 5, 2, 0x122F20, 0x07180F, 0x7AFFA7},
        [SGModeArrakis] = {SGRCinemaPoster, 14, 10, 0xFAD294, 0xDD9F63, 0x351905},
        [SGModeTotem] = {SGRCinemaStreak, 10, 5, 0x26404D, 0x162026, 0xFFDABA},
    };
    return SGModeFilmStyle(mode) ? &finishes[mode] : NULL;
}

static inline void SGRCinemaGradient(SGVisualMode mode, CAGradientLayer *layer, BOOL tabs, BOOL selected, BOOL play) {
    const SGCinemaStyle *film = SGModeCinema(mode);
    const SGRCinemaFinish *finish = SGRCinemaFinishFor(mode);
    BOOL key = selected || play;
    id glass = (id)SGColorRGB(film->glass).CGColor, glow = (id)SGColorRGB(film->glow).CGColor;
    id top = key ? (id)SGColorRGB(finish->top).CGColor : glow;
    id base = key ? (id)SGColorRGB(finish->bottom).CGColor : glass;
    UIColor *accent = SGColorRGB(film->accent);
    layer.startPoint = CGPointMake(.5, 0);
    layer.endPoint = CGPointMake(.5, 1);
    layer.borderWidth = key ? 1 : .5;
    layer.borderColor = [accent colorWithAlphaComponent:key ? .8 : tabs ? .34 : .52].CGColor;
    layer.locations = nil;
    switch (finish->material) {
        case SGRCinemaLine:
            // A low pool of light over a narrow stripe of sodium, ice or brass.
            if (selected) {
                layer.colors = @[base, top, top, (id)accent.CGColor];
                layer.locations = @[@0, @.87, @.95, @.95];
                layer.borderWidth = .5;
                layer.borderColor = [accent colorWithAlphaComponent:.26].CGColor;
            } else {
                layer.colors = tabs ? @[glass, (id)SGColorRGB(0x07090D).CGColor] : @[top, base];
            }
            break;
        case SGRCinemaNeon:
            // Keep the red sign on the opposite side of the teal reflection.
            layer.startPoint = CGPointMake(0, .4);
            layer.endPoint = CGPointMake(1, .6);
            layer.colors = key ? @[base, top, base] : tabs ? @[glass, glass, glow] : @[glow, glass, glass];
            layer.locations = @[@0, tabs ? @.75 : @.48, @1];
            if (key) layer.borderColor = accent.CGColor;
            break;
        case SGRCinemaEnamel: {
            // A bright curved lip with a softer reflection along the lower edge.
            id lip = key ? (id)SGColorRGB(0xFFF4D2).CGColor : glow;
            layer.colors = tabs ? @[glass, glow, glass] : @[lip, top, base, base, top];
            layer.locations = tabs ? @[@0, @.42, @1] : @[@0, @.14, @.55, @.86, @1];
            if (key) layer.borderColor = SGColorRGB(0xFFEDAE).CGColor;
            break;
        }
        case SGRCinemaConsole:
            // The clock uses the three time-circuit colors. The blackout panel
            // carries its warning band on the upper edge instead.
            if (tabs) {
                layer.startPoint = CGPointZero;
                layer.endPoint = CGPointMake(1, 0);
                if (mode == SGModeTimeSignal) {
                    layer.colors = @[(id)SGColorRGB(0x411516).CGColor, (id)SGColorRGB(0x0B2D1A).CGColor,
                                     (id)SGColorRGB(0x37230C).CGColor];
                } else {
                    layer.colors = @[glass, glow, glass];
                }
            } else {
                id stripe = (id)(key ? accent : SGColorRGB(mode == SGModeTimeSignal ? 0xFF6655 : 0xFF8C42)).CGColor;
                layer.colors = @[stripe, stripe, top, base];
                layer.locations = @[@0, @.045, @.045, @1];
            }
            break;
        case SGRCinemaPoster:
            layer.startPoint = CGPointMake(0, .5);
            layer.endPoint = CGPointMake(1, .5);
            layer.colors = tabs ? @[glass, glass] : @[top, top, base, base];
            layer.locations = tabs ? nil : @[@0, @.18, @.18, @1];
            if (key) layer.borderWidth = .5;
            break;
        case SGRCinemaTicket:
            // Parallel rules echo the railway ticket and the Overlook carpet.
            if (selected) {
                layer.colors = @[base, base, top, top, base, base];
                layer.locations = @[@0, @.07, @.07, @.93, @.93, @1];
            } else {
                layer.colors = tabs ? @[glass, glass, glow] : @[top, base];
                layer.locations = tabs ? @[@0, @.9, @1] : nil;
            }
            break;
        case SGRCinemaStreak:
            layer.startPoint = CGPointMake(0, .15);
            layer.endPoint = CGPointMake(1, .85);
            layer.colors = @[base, top, base];
            layer.locations = @[@0, tabs ? @.79 : @.27, @1];
            break;
    }
}