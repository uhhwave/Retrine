#pragma once
#import "SGVisualMode.h"

// Shadow and highlight from each Home still. These include the three films
// shared with the original collection. Player controls use their own palette.
typedef struct {
    NSInteger shade, ink;
} SGCinemaBarPalette;

static inline SGCinemaBarPalette SGCinemaBarColors(SGVisualMode mode) {
    static const SGCinemaBarPalette colors[SGModeCount] = {
        [SGModeNightCity]     = {0x221B28, 0xF2D2EB},
        [SGModePeriapsis]     = {0x191A20, 0xEFDECA},
        [SGModeDigitalRain]   = {0x14201C, 0xBDECCF},
        [SGModeAfterHours]    = {0x192023, 0xF7CDBE},
        [SGModeLastRide]      = {0x17201D, 0xCBE7D6},
        [SGModeNightWatch]    = {0x131D2B, 0xBBDFFF},
        [SGModeTwistContest]  = {0x241C25, 0xF6D3DA},
        [SGModeTheSignal]     = {0x221E1D, 0xFBD6BC},
        [SGModeBlueSession]   = {0x201D29, 0xE0D4F1},
        [SGModeBlackout]      = {0x1D1A27, 0xDCC8F5},
        [SGModeOctoberFlight] = {0x191E2C, 0xF7E2B4},
        [SGModeSixthStation]  = {0x192329, 0xC6E8F4},
        [SGModeJellyfishJam]  = {0x142429, 0xB3F3ED},
        [SGModeWingsOfLight]  = {0x281C27, 0xF8D2E7},
        [SGModeWildfire]      = {0x221B18, 0xF6D2A6},
        [SGModeLastFloor]     = {0x241E1C, 0xEED9C2},
        [SGModeCaravan]       = {0x221D18, 0xEFD2AA},
        [SGModeTimeSignal]    = {0x151D29, 0xC3E9FB},
        [SGModeArrakis]       = {0x261F1B, 0xF8DCB0},
        [SGModeTotem]         = {0x211F1E, 0xEFDECB},
    };
    return colors[mode];
}

// The first three films already ship with their own scenes. Only the
// remaining films need the mode-specific reflection program.
static inline NSString *SGCinemaBarEffect(SGVisualMode mode) {
    switch (mode) {
        case SGModeNightCity: return @"retrine.tab.city";
        case SGModePeriapsis: return @"retrine.tab.periapsis";
        case SGModeDigitalRain: return @"retrine.tab.rain";
        default: return SGModeCinema(mode) ? @"retrine.tab.film" : nil;
    }
}