#pragma once
#include <math.h>

// Coordinates run from 0 to 1 across the glass. Evaluate this small light
// field once for the launch mode. No artwork sampling or scrolling clock.
static inline float homeBeam(float distance, float width) {
    float x = distance / width;
    return expf(-x * x);
}

static inline float homeReflection(SGVisualMode mode, float x, float y) {
    float edge = fminf(fminf(x, 1 - x), fminf(y, 1 - y));
    float u = x - .5f, v = y - .5f;
    switch (mode) {
        case SGModeArrakis: // Sunlit dune and the softer returning ridge.
            return homeBeam(x + .48f*y - .10f, .44f) + .48f*homeBeam(y - .98f + .10f*sinf(6*x), .09f);
        case SGModeTheSignal: {
            float beam = x + .28f*y - .84f;
            return homeBeam(beam, .085f) + .58f*homeBeam(beam + .08f, .019f);
        }
        case SGModeNightWatch:
            return homeBeam(y - .92f, .055f) * (.8f + .62f*cosf(15*x)) + .55f*homeBeam(y - .83f, .032f);
        case SGModePeriapsis:
            return homeBeam(hypotf(x - .76f, y - .91f) - .87f, .047f) + .4f*homeBeam(x, .32f);
        case SGModeNightCity:
            return homeBeam(x + .20f*y, .23f) + homeBeam(1 - x + .22f*(1-y), .32f);
        case SGModeDigitalRain:
            return homeBeam(sinf(23*x), .34f) * (.62f + .38f*cosf(12*x + 3*y));
        case SGModeAfterHours:
            return homeBeam(x + .34f*y - .44f, .044f) + .72f*homeBeam(x + .34f*y - .53f, .025f);
        case SGModeLastRide:
            return homeBeam(y + .52f*x - .86f, .06f) + .6f*homeBeam(y + .52f*x - .72f, .035f);
        case SGModeTwistContest:
            return homeBeam(x - .25f, .19f)*(1-y) + homeBeam(x - .76f, .21f)*y;
        case SGModeBlueSession:
            return homeBeam(sinf(22*(x - .31f*y)), .6f)*homeBeam(x - .35f, .33f);
        case SGModeBlackout:
            return homeBeam(sinf(39*x), .78f)*(.55f + .45f*cosf(9*x))*y;
        case SGModeOctoberFlight:
            return homeBeam(hypotf(x - .18f, y - .91f) - .86f, .036f) + .62f*homeBeam(x + y, .43f);
        case SGModeSixthStation:
            return homeBeam(cosf(12.57f*x), .64f)*(.64f + .36f*cosf(6*y));
        case SGModeJellyfishJam:
            return homeBeam(edge - .09f - .07f*sinf(13*x + 4*y), .057f);
        case SGModeWingsOfLight:
            return homeBeam(fabsf(u) - .09f - .31f*y, .085f);
        case SGModeWildfire:
            return y*y*(.74f + .32f*cosf(11*x) + .18f*sinf(28*x));
        case SGModeLastFloor:
            return homeBeam(fabsf(u) - .37f, .095f)*homeBeam(y - .13f, .65f);
        case SGModeCaravan:
            return homeBeam(x - .24f*y - .21f, .19f)*(.75f + .25f*cosf(117*x - 28*y));
        case SGModeTimeSignal:
            return homeBeam(y - .95f, .031f) + .62f*homeBeam(y - .84f, .029f);
        case SGModeTotem:
            return homeBeam(hypotf(x + .13f, v) - .94f, .038f) + .52f*homeBeam(hypotf(x + .16f, v) - .90f, .025f);
        default: return 0;
    }
}

// Clear the centre of each pane, especially where shortcut titles sit.
static inline float homeGlassAlpha(SGVisualMode mode, float x, float y) {
    float rim = homeBeam(fminf(y, 1-y), .19f);
    float light = homeReflection(mode, x, y);
    return fminf(.36f, (.048f + .23f*rim)*light + .046f*(1-y)*rim);
}