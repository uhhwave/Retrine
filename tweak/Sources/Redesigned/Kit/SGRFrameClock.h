#pragma once

// Display-link timestamps are on the display clock. Keep the next draw on that
// timeline even if an individual tick lands a little early or late. Restarting
// the interval at every draw loses frames when the two rates don't divide evenly.
typedef struct {
    double last, next, rate;
} SGRFrameClock;

// Negative skips this tick, zero is the first draw after starting or resuming.
// A busy renderer must check availability before advancing its clock.
static inline double SGRFrameStep(SGRFrameClock *clock, double now, double refresh, double rate) {
    if (rate <= 0) return -1;
    double period = 1 / rate;
    if (!clock->rate) {
        *clock = (SGRFrameClock){now, now + period, rate};
        return 0;
    }
    double elapsed = now - clock->last;
    double due = rate == clock->rate ? clock->next : clock->last + period;
    double tolerance = refresh / 2 < period / 4 ? refresh / 2 : period / 4;
    if (elapsed <= 0 || now + tolerance + 1e-6 < due) return -1;
    // Drop missed deadlines after a stall. Never schedule a burst to catch up.
    clock->next = (now - due > period / 2 ? now : due) + period;
    clock->last = now;
    clock->rate = rate;
    return elapsed < .1 ? elapsed : .1;
}
