#include "Redesigned/Kit/SGRFrameClock.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

static void cadence(int hz, int rate) {
    SGRFrameClock clock = {0};
    double refresh = 1.0 / hz, start = 100;
    int draws = 0;
    for (int i = 0; i < hz * 10; ++i) {
        double now = start + i * refresh;
        double dt = SGRFrameStep(&clock, now, refresh, rate);
        if (dt < 0) continue;
        assert(fabs(now - start - (double)draws / rate) < refresh + 1e-6);
        ++draws;
    }
    assert(draws == 10 * rate);
}

int main(void) {
    const int screens[] = {60, 80, 90, 120};
    const int rates[] = {15, 20, 30, 60};
    for (int i = 0; i < 4; ++i)
        for (int j = 0; j < 4; ++j) cadence(screens[i], rates[j]);

    SGRFrameClock clock = {0};
    double tick = 1.0 / 120;
    // A small amount of jitter at the requested rate must not halve it.
    for (int i = 0; i <= 300; ++i) {
        double now = 10 + i / 30.0 + (i % 2 ? .0005 : 0);
        assert(SGRFrameStep(&clock, now, tick, 30) >= 0);
    }
    assert(SGRFrameStep(&clock, 20, tick, 30) < 0);
    assert(SGRFrameStep(&clock, 20 + 4*tick, tick, 20) < 0);
    assert(SGRFrameStep(&clock, 20 + 6*tick, tick, 20) > 0);
    assert(SGRFrameStep(&clock, 20 + 8*tick, tick, 60) > 0);
    assert(SGRFrameStep(&clock, 30, tick, 20) == .1);
    assert(SGRFrameStep(&clock, 30 + tick, tick, 20) < 0);
    assert(SGRFrameStep(&clock, 30 + 6*tick, tick, 20) > 0);
    clock = (SGRFrameClock){0};
    assert(SGRFrameStep(&clock, 100, tick, 15) == 0);
    puts("PASS display cadence, jitter, rate changes, stalls and restart");
}
