#pragma once
#import <UIKit/UIKit.h>
#import "SGLocalize.h"

#define SGKeyVisualMode @"spotifyglass.redesign.visualMode"
#define SGKeyModeStrengths @"spotifyglass.redesign.visualMode.strengths"
#define SGModeStrengthDidChange @"SGModeStrengthDidChange"
#define SGKeyModePlayerBackground @"spotifyglass.redesign.visualMode.playerBackground"
// Persisted choice indices. Append new modes before SGModeCount.
typedef NS_ENUM(NSInteger, SGVisualMode) {
    SGModeNormal, SGModeAeroDay, SGModeAeroNight, SGModePixelCity, SGModeBubbles,
    SGModeNightCity, SGModePeriapsis, SGModeDigitalRain, SGModeAurora, SGModeSundown, SGModeLunaXP,
    SGModeTokyoStereo,
    SGModeAfterHours, SGModeLastRide, SGModeNightWatch, SGModeTwistContest,
    SGModeTheSignal, SGModeBlueSession, SGModeBlackout, SGModeOctoberFlight,
    SGModeSixthStation, SGModeJellyfishJam, SGModeWingsOfLight, SGModeWildfire,
    SGModeLastFloor, SGModeCaravan, SGModeTimeSignal, SGModeArrakis,
    SGModeTotem,
    SGModeCount,
};

SGVisualMode SGCurrentVisualMode(void);

// Movie and scene names match the bundled Cinema shaders.
typedef struct {
    __unsafe_unretained NSString *film, *scene, *poster;
    NSInteger glass, glow, accent;
    SGVisualMode rail;
} SGCinemaStyle;

const SGCinemaStyle *SGModeCinema(SGVisualMode mode);
static inline BOOL SGModeFilmStyle(SGVisualMode mode) {
    return mode >= SGModeAfterHours && mode < SGModeCount;
}
static inline BOOL SGAeroMode(void) {
    SGVisualMode mode = SGCurrentVisualMode();
    return mode == SGModeAeroDay || mode == SGModeAeroNight;
}

static inline CGFloat SGModeSceneLimit(SGVisualMode mode, BOOL contrast) {
    if (mode == SGModeSundown) return contrast ? 0.35 : 0.50;
    if (mode == SGModePeriapsis) return contrast ? 0.36 : 0.62;
    if (contrast) return 0.42;
    if (SGModeFilmStyle(mode)) return 0.62;
    switch (mode) {
        case SGModePixelCity: return 0.58;
        case SGModeAurora: return 0.62;
        case SGModeNightCity: return 0.62;
        case SGModeTokyoStereo: return 0.53;
        case SGModeDigitalRain: return 0.60;
        case SGModeBubbles: return 0.56;
        case SGModeLunaXP: return 0.62;
        default: return 0.76;
    }
}

static inline CGFloat SGModeSceneOpacity(BOOL contrast) {
    return SGModeSceneLimit(SGCurrentVisualMode(), contrast);
}

static inline CGFloat SGModePlayerOpacity(SGVisualMode mode, BOOL subdued, NSInteger strength) {
    if (!mode) return 0;
    CGFloat cap = (mode == SGModeAeroDay || mode == SGModeLunaXP) ? 0.40 : MIN(0.62, SGModeSceneLimit(mode, NO));
    // A dark dusk poster with the faces above the fade. Lyrics and
    // increased contrast retain the common subdued exposure.
    if (mode == SGModeBlueSession) cap = 0.72;
    return (subdued ? 0.28 : cap) * MIN(100, MAX(0, strength)) / 100.0;
}

static inline NSString *SGModeWallpaperName(SGVisualMode mode) {
    switch (mode) {
        case SGModeAeroDay: return @"Modes/AeroDay.jpg";
        case SGModeAeroNight: return @"Modes/AeroNight.jpg";
        case SGModePixelCity: return @"Modes/PixelCity.jpg";
        case SGModeBubbles: return @"Modes/Bubbles.jpg";
        case SGModeNightCity: return @"Modes/NightCity.jpg";
        case SGModePeriapsis: return @"Modes/Periapsis.jpg";
        case SGModeDigitalRain: return @"Modes/DigitalRain.jpg";
        case SGModeAurora: return @"Modes/Aurora.jpg";
        case SGModeSundown: return @"Modes/Sundown.jpg";
        case SGModeLunaXP: return @"Modes/LunaXP.jpg";
        case SGModeTokyoStereo: return @"Modes/TokyoStereo.jpg";
        case SGModeAfterHours: return @"Modes/AfterHours.jpg";
        case SGModeLastRide: return @"Modes/LastRide.jpg";
        case SGModeNightWatch: return @"Modes/NightWatch.jpg";
        case SGModeTwistContest: return @"Modes/TwistContest.jpg";
        case SGModeTheSignal: return @"Modes/TheSignal.jpg";
        case SGModeBlueSession: return @"Modes/BlueSession.jpg";
        case SGModeBlackout: return @"Modes/Blackout.jpg";
        case SGModeOctoberFlight: return @"Modes/OctoberFlight.jpg";
        case SGModeSixthStation: return @"Modes/SixthStation.jpg";
        case SGModeJellyfishJam: return @"Modes/JellyfishJam.png";
        case SGModeWingsOfLight: return @"Modes/WingsOfLight.jpg";
        case SGModeWildfire: return @"Modes/Wildfire.jpg";
        case SGModeLastFloor: return @"Modes/LastFloor.jpg";
        case SGModeCaravan: return @"Modes/Caravan.jpg";
        case SGModeTimeSignal: return @"Modes/TimeSignal.jpg";
        case SGModeArrakis: return @"Modes/Arrakis.jpg";
        case SGModeTotem: return @"Modes/Totem.jpg";
        default: return nil;
    }
}

static inline NSString *SGModePhotoKey(SGVisualMode mode) {
    return SGModeWallpaperName(mode).lastPathComponent.stringByDeletingPathExtension;
}

// Percentages are stored by photo name, independent of picker order.
NSInteger SGModePhotoStrength(SGVisualMode mode);
UIImage *SGModePickerPhoto(NSBundle *bundle, SGVisualMode mode);
UIImage *SGModeActivePhoto(NSBundle *bundle);
UIImage *SGModePhotoPreview(NSBundle *bundle, SGVisualMode mode);
NSDictionary<NSString *, NSString *> *SGModePhotoCredit(NSBundle *bundle, SGVisualMode mode);

static inline UIImage *SGModeWallpaper(void) {
    if (!SGCurrentVisualMode()) return nil;
    static NSBundle *bundle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ bundle = SGResourceBundle(); });
    return SGModeActivePhoto(bundle);
}