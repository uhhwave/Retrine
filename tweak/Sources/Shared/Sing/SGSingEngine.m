#import <pthread.h>
#import <stdatomic.h>
#import "SGSingEngine.h"
#import "SGSingSeparator.h"
#import "Shared/AudioEffects/SGDSPEffects.h"
#import "Shared/Player/SGOutputControl.h"

enum { kMaxRate = 96000, kRing = 10 * kMaxRate, kFilterHz = 400, kPadding = kMaxRate / kFilterHz };
static const unsigned rates[] = {kSGSingRate, 48000, 88200, kMaxRate};
enum { kRates = sizeof rates / sizeof rates[0] };

typedef struct {
    unsigned step, phases, radius;
    float *weights;
} Resampler;

typedef struct {
    unsigned rate, ticks, window, hop, block, reserve, edge;
    float delay, shadowExponent;
    Resampler down, up;
    SGDSPReverb *room;
} ClientRate;

// A centered Blackman-Harris sinc at 21 kHz. The 5 ms support puts the first
// stopband null about 800 Hz from cutoff. Phase zero is centered on input[0],
// not delayed by the half-filter length.
static bool prepareFilter(Resampler *filter, unsigned input, unsigned output) {
    unsigned divisor = input, b = output;
    while (b) {
        unsigned remainder = divisor % b;
        divisor = b;
        b = remainder;
    }
    unsigned phases = output / divisor, radius = (input + kFilterHz - 1) / kFilterHz;
    *filter = (Resampler){input / divisor, phases, radius, calloc(phases * 2 * radius, sizeof(float))};
    if (!filter->weights) return false;
    for (unsigned phase = 0; phase < phases; phase++) {
        float *weights = filter->weights + phase * 2 * radius;
        double sum = 0;
        for (unsigned i = 0; i < 2 * radius; i++) {
            double d = (double)i + 1 - radius - (double)phase / phases;
            double a = M_PI * d / radius, x = 2 * M_PI * 21000 * d / input;
            double window = 0.35875 + 0.48829 * cos(a) + 0.14128 * cos(2*a) + 0.01168 * cos(3*a);
            weights[i] = fabs(d) < radius ? window * (x ? sin(x) / x : 1) : 0;
            sum += weights[i];
        }
        for (unsigned i = 0; i < 2 * radius; i++) weights[i] /= sum;
    }
    return true;
}

static void convertWindow(const Resampler *filter, const float *input, float *output, unsigned count) {
    unsigned taps = filter->radius * 2;
    for (unsigned i = 0, time = 0; i < count; i++, time += filter->step) {
        const float *samples = input + time / filter->phases + 1 - filter->radius;
        const float *weights = filter->weights + (time % filter->phases) * taps;
        double sum = 0;
#pragma clang loop vectorize(enable)
        for (unsigned j = 0; j < taps; j++) sum += (double)samples[j] * weights[j];
        output[i] = sum;
    }
}
// The lead asked for over a window: this many times the model's average time, and this much more. Just before each
// window lands, the vocals separated ahead of what plays are down to half the model's time and the spare, which must
// stay above the reserve with room for a window that comes in late.
static const double kLeadPerModelTime = 1.5, kLeadSpare = 0.75;
// The vocals come in and go out over this long, so the switch and the lead filling do not click.
static const float kFadeSeconds = 0.1f;
// A start has no vocals to subtract yet. -20 dB keeps the song audible without a full-volume vocal entrance.
// Duck in 20 ms; crossfade into the separated mix (or back to dry) in kFadeSeconds. Six seconds of rendered audio
// is the whole allowance, including a model still loading: loading it must not renew the quiet hold.
static const float kStartGain = 0.1f, kStartAttackSeconds = 0.02f;
// Changes in what Spotify's clock runs ahead of what plays, kept for SGSingEngineLeadAt: a fill or two's worth, as
// it is read soon after each report; and the moments last asked about, kept for as long as their report stands.
enum { kHistory = 1024, kAsked = 8 };
// Hysteresis, so a model about as fast as the song fades the vocals out once rather than at every window: the mix
// goes back to the song as it is when the vocals separated ahead of what plays fall under the reserve (more than
// the fade), and comes back to them only with a full hop separated ahead, which the lead (a window, 1.5 times the
// model's time and the spare) reaches just as each window lands. Allow one window to fill on startup, then
// budget the wait for the first mix separately from later shortages. A steady mix renews the latter budget.
// While a faster copy is on its way (SGSingEngineHoldBudget) none is spent, and the budget starts full once it is in.
enum { kBehindSeconds = 8 };
// The loudness the Sing page draws: per tenth of a second of the song, kept for the last kLevelSlots of them.
enum { kLevelSlots = 128 };
static const double kMinWindowWaitSeconds = 0.060, kMaxWindowWaitSeconds = 0.120;
// Spatial voice: at 90 degrees the pan goes this far of the way to one ear, the far ear hears the voice this
// many frames late (0.65 ms, sound's way around a head) and through a one-pole low-pass of this coefficient
// (about 3 kHz); the angle glides to where it is set over this long.
static const float kVoiceWidth = 0.5f;
static const float kVoiceShadow = 0.35f;
static const float kVoiceGlideSeconds = 0.05f;
// Distance and Room, with Spatial voice on: the voice is at its own level at kNearest and quieter farther off, by the
// square root of the distance (gentler than a free field's 1/d, so the far end still sings); the room's share grows from
// half of Room's at the nearest to all of it at the farthest. The room is AUReverb2's medium room, wet only, fed the
// voice's middle so its tail stays put as the head turns, and let ring kRoomTailSeconds after the voice stops reaching it.
static const float kNearest = 1, kFarthest = 6.5f;
static const int kRoomPreset = 2;
static const float kRoomTailSeconds = 4;

struct SGSingEngine {
    ClientRate configs[kRates];
    _Atomic(const ClientRate *) config;
    _Atomic uint64_t sequence, writtenTicks, requested, acknowledged;
    _Atomic uint64_t pinned, reserved;   // oldest input being copied, end of render's write reservation
    float *left, *right, *vocalsLeft, *vocalsRight;   // rings, a frame at position p at p % kRing

    // Positions in frames of Spotify's sound since the engine was made: what was pulled, what was played,
    // and up to where the vocals are in.
    _Atomic uint64_t written, played, ready;
    _Atomic uint64_t base;        // where the worker starts over, at the latest flush
    atomic_uint generation;       // counts the flushes
    atomic_bool on, paused, hasSeparator;
    atomic_bool mixing, gaveUp;   // the render's, for the stats and Sing.x
    atomic_bool freshBudget;      // switched on again: the render starts the budget over
    atomic_bool budgetHeld;       // a faster copy is on its way: falling behind spends no budget
    _Atomic uint64_t spent;       // the render's `recovering`, for the stats
    _Atomic uint64_t dropped;     // ticks of held sound never played: flushes
    _Atomic uint64_t aheadStops;  // renders whose reading ahead stopped where Spotify's mixer had no sound yet
    // What Spotify's clock had counted past what plays, at each render that changed it (written less played,
    // plus dropped: a flush leaves it as it was), with when; `historyCount` counts the entries made.
    struct { _Atomic double at; _Atomic uint64_t ahead; } history[kHistory];
    _Atomic uint64_t historyCount;
    struct { double when; uint64_t ahead; } asked[kAsked];
    unsigned askedNext;
    atomic_uint levelBits, targetLead, voiceAngleBits;
    atomic_bool spatial;                // Spatial voice on: Distance and Room apply
    atomic_uint distanceBits, roomBits; // meters, and 0 to 1
    atomic_uint widthBits;              // the instruments' stereo width, 1 as the song has it
    SGDSPReverb *room;                  // NULL where AUReverb2 is missing (the Mac): no room
    float *send[2];                     // the room's input and output, kSGDSPEffectMaxFrames each
    float directGain, sendGain, width;  // the render's, gliding to what Distance, Room and width ask for
    uint64_t roomTail;                  // frames the room still rings after the voice stops reaching it
    _Atomic double leadCap;

    // The render thread's own.
    atomic_bool running;
    float amount, vocalsGain, otherGain;
    float startGain;              // gain of the dry side only; the separated side is never attenuated
    bool quietStart;              // until the first mix or the deadline; Behind never rearms it
    uint64_t startFrames;         // rendered frames since switch-on or flush, including time without a model
    bool established;             // the vocals have been in since the rings last started over or the work resumed
    unsigned filling;             // startup frames allowed for the first window
    bool wasWorking;              // the last render's: working resumed (after a heat hold, a new model) starts over
    uint64_t recovering, steady;  // frames short of vocals since they were in, and frames in with them since
    float voiceAngle;             // where the voice is now, gliding to voiceAngleBits
    float shadowLeft, shadowRight;   // the low-passes' last outputs, an ear each
    uint64_t ahead;               // the last entry made in `history`

    // The worker's.
    pthread_t worker;
    atomic_bool alive;
    pthread_mutex_t lock;        // the separator, the error, `asked` and the worker's parking predicate
    pthread_cond_t wake;
    atomic_bool playbackPaused;   // parks the worker and suspends budgeting without requesting dry playback
    void *separator;              // retained
    NSString *error;
    float *window[2], *vocals[2], *modelInput[2], *modelOutput[2];

    _Atomic uint64_t windows, failures, dryFrames, averageMicroseconds;

    // The worker's loudness of the vocals and the rest per block, the block's number written last; and the next
    // block it measures.
    struct { uint64_t block; unsigned generation; float vocals, rest; } levels[kLevelSlots];
    uint64_t nextLevel;
};

static float loadFloat(atomic_uint *slot) {
    uint32_t bits = atomic_load_explicit(slot, memory_order_relaxed);
    float value;
    memcpy(&value, &bits, sizeof value);
    return value;
}

#pragma mark - the render thread

// Starts the rings over where the mixer is now.
static void startOver(SGSingEngine *engine, uint64_t request) {
    const ClientRate *old = atomic_load(&engine->config);
    engine->roomTail = 0;
    engine->shadowLeft = engine->shadowRight = engine->voiceAngle = 0;
    engine->recovering = engine->steady = 0;
    atomic_store(&engine->spent, 0);
    engine->startGain = 1;
    engine->wasWorking = false;
    uint64_t written = atomic_load(&engine->written);
    if (old) atomic_fetch_add(&engine->dropped, (written - atomic_load(&engine->played)) * old->ticks);
    atomic_store(&engine->played, written);
    atomic_store(&engine->base, written);
    atomic_store(&engine->ready, written);
    atomic_store(&engine->acknowledged, request);
    atomic_fetch_add(&engine->generation, 1);
    engine->amount = 0;
    engine->quietStart = true;
    engine->startFrames = 0;
    engine->established = false;
    atomic_store(&engine->mixing, false);
}

// `count` frames from the mixer into the rings at `at`, in up to two runs where the ring wraps. With `kept`, it stops
// at the first part the mixer marks silent and sets the frames before it.
static OSStatus pullInto(SGSingEngine *engine, uint64_t at, uint64_t count, SGSingPull pull, void *context, uint64_t *kept) {
    if (kept) *kept = 0;
    while (count) {
        uint64_t index = at % kRing, run = MIN(count, kRing - index);
        UInt32 sounding = (UInt32)run;
        OSStatus status = pull(context, (UInt32)run, engine->left + index, engine->right + index, kept ? &sounding : NULL);
        if (status != noErr) return status;
        if (kept) *kept += sounding;
        if (sounding < run) return noErr;
        at += run;
        count -= run;
    }
    return noErr;
}

// The gains for a level: the vocals up to 1, then the rest down to nothing at 2.
static void gainsFor(float level, float *vocals, float *other) {
    level = fmaxf(0, fminf(level, 2));
    *vocals = fminf(level, 1);
    *other = level <= 1 ? 1 : 2 - level;
}

// Where the voice is put at an angle: each ear's gain, delay in frames and low-pass coefficient (1 passes).
typedef struct {
    float gain[2], delay[2], shadow[2];
} Placement;

static Placement placementAt(const ClientRate *cfg, float angle) {
    if (angle == 0) return (Placement){{1, 1}, {0, 0}, {1, 1}};
    // From -1 (the left ear) to 1 (the right): behind sounds as the front does, as it does to two ears.
    float side = sinf(angle), far = fabsf(side);
    // Equal power, with straight ahead at 1 each: the gains' squares always add up to 2.
    float pan = (kVoiceWidth * side + 1) * (float)M_PI_4;
    float gainLeft = (float)M_SQRT2 * cosf(pan), gainRight = (float)M_SQRT2 * sinf(pan);
    float delay = far * cfg->delay, pole = far * (1 - kVoiceShadow);
    float shadow = 1 - (cfg->rate == kSGSingRate ? pole : powf(pole, cfg->shadowExponent));
    return side > 0 ? (Placement){{gainLeft, gainRight}, {delay, 0}, {shadow, 1}}
                    : (Placement){{gainLeft, gainRight}, {0, delay}, {1, shadow}};
}

// The vocals' middle at `position`.
static inline float middleAt(SGSingEngine *engine, uint64_t position) {
    uint64_t index = position % kRing;
    return (engine->vocalsLeft[index] + engine->vocalsRight[index]) * 0.5f;
}

// The vocals' middle `delay` frames before `position`, between two frames; at once where that is before the
// rings started over at `base`, whose frames are a different moment's.
static inline float middleBefore(SGSingEngine *engine, uint64_t position, uint64_t base, float delay) {
    uint64_t whole = (uint64_t)delay;
    float part = delay - (float)whole;
    if (position < base + whole + 1) return middleAt(engine, position);
    return middleAt(engine, position - whole) * (1 - part) + middleAt(engine, position - whole - 1) * part;
}

OSStatus SGSingEngineRender(SGSingEngine *engine, UInt32 frames, float *left, float *right, SGSingPull pull, void *context) {
    // Larger than any slice an output asks for, and more than the rings leave room for: passed as it is.
    const ClientRate *cfg = atomic_load(&engine->config);
    if (!cfg || !frames || frames > cfg->rate / 4) return pull(context, frames, left, right, NULL);
    bool on = atomic_load_explicit(&engine->on, memory_order_relaxed);
    uint64_t request = atomic_load(&engine->requested);
    if (request != atomic_load(&engine->acknowledged) || (!engine->running && on)) {
        atomic_fetch_add(&engine->sequence, 1);
        startOver(engine, request);
        engine->running = on;
        atomic_fetch_add(&engine->sequence, 1);
    }
    if (!engine->running) return pull(context, frames, left, right, NULL);
    if (atomic_exchange_explicit(&engine->freshBudget, false, memory_order_relaxed)) {
        engine->wasWorking = false;
        engine->quietStart = true;
        engine->startFrames = 0;
    }

    uint64_t written = atomic_load_explicit(&engine->written, memory_order_relaxed);
    uint64_t played = atomic_load_explicit(&engine->played, memory_order_relaxed);
    uint64_t held = written - played;
    bool working = on && !atomic_load_explicit(&engine->paused, memory_order_relaxed)
                   && atomic_load_explicit(&engine->hasSeparator, memory_order_relaxed)
                   && !atomic_load_explicit(&engine->gaveUp, memory_order_relaxed);
    // Separating: up to twice what plays while the lead fills, half while a shorter target is reached. Not separating
    // (off, held, given up, no model), what plays: the lead held plays on as it is, nothing skipped, until a flush
    // (Spotify seeks, skips, stops, or Sing.x seeks it back to what is heard at a pause), and none is built. Either way
    // never more than the cap, which it drains down to at half speed, every frame still played.
    // The acquire of requested above also observes the cap set before a command's flush.
    double seconds = atomic_load_explicit(&engine->leadCap, memory_order_relaxed);
    int64_t cap = seconds * cfg->rate < kRing ? (int64_t)(seconds * cfg->rate) : kRing;
    int64_t target = atomic_load_explicit(&engine->targetLead, memory_order_relaxed);
    bool capped = cap < target;
    int64_t want = MIN(working ? target : (int64_t)held, cap) - (int64_t)held;
    int64_t count = (int64_t)frames + MAX(-(int64_t)frames / 2, MIN(want, (int64_t)frames));
    count = MAX(count, (int64_t)frames - (int64_t)held);
    count = MIN(count, (int64_t)(kRing - cfg->window) - (int64_t)held);
    if (count > 0) {
        atomic_store(&engine->reserved, written + count);
        uint64_t pinned = atomic_load(&engine->pinned);
        // A suspended copier must never block audio or race a full lap of the ring.
        if (pinned != UINT64_MAX && written + count > pinned + kRing) {
            atomic_fetch_add(&engine->sequence, 1);
            startOver(engine, request);
            atomic_fetch_add(&engine->sequence, 1);
            return pull(context, frames, left, right, NULL);
        }
        // What this render plays and the lead does not hold is pulled whatever it is. The rest reads ahead, and a part of
        // it the mixer marks silent is sound Spotify has not decoded yet: it is not taken into the lead, and reading ahead
        // stops there until the next render.
        uint64_t need = (uint64_t)MIN(count, MAX(0, (int64_t)frames - (int64_t)held)), ahead = 0;
        OSStatus status = pullInto(engine, written, need, pull, context, NULL);
        if (status == noErr && (uint64_t)count > need) {
            status = pullInto(engine, written + need, (uint64_t)count - need, pull, context, &ahead);
            if (ahead < (uint64_t)count - need) atomic_fetch_add_explicit(&engine->aheadStops, 1, memory_order_relaxed);
        }
        if (status != noErr) {
            memset(left, 0, frames * sizeof(float));
            memset(right, 0, frames * sizeof(float));
            return status;
        }
        written += need + ahead;
    }

    uint64_t ready = atomic_load_explicit(&engine->ready, memory_order_acquire);
    int64_t ahead = (int64_t)ready - (int64_t)played;
    // Work that resumes (cooled down, a model loaded again) has no vocals ahead yet: that is a start, not falling behind.
    if (working && !engine->wasWorking) {
        engine->established = false;
        engine->filling = cfg->window;
        engine->recovering = engine->steady = 0;
    }
    engine->wasWorking = working;
    bool mixing = atomic_load_explicit(&engine->mixing, memory_order_relaxed);
    if (mixing && (!working || ahead < (int64_t)(cfg->reserve + frames))) {
        mixing = false;
        engine->steady = 0;
    } else if (!mixing && working && ahead >= cfg->hop) mixing = true;
    unsigned budget = kBehindSeconds * cfg->rate;
    if (mixing) {
        engine->steady += frames;
        if (!engine->established || engine->steady >= budget) engine->recovering = 0;
        engine->established = true;
        engine->filling = 0;
    } else if (capped || atomic_load_explicit(&engine->budgetHeld, memory_order_relaxed)) {
        // Short of vocals for the cap, not the model: none of the budget is spent.
        engine->recovering = 0;
    } else if (working && !atomic_load_explicit(&engine->playbackPaused, memory_order_relaxed)) {
        unsigned fill = MIN(engine->filling, frames);
        engine->filling -= fill;
        engine->recovering += frames - fill;
        if (engine->recovering >= budget) atomic_store_explicit(&engine->gaveUp, true, memory_order_relaxed);
    }
    atomic_store_explicit(&engine->mixing, mixing, memory_order_relaxed);
    atomic_store_explicit(&engine->spent, engine->recovering, memory_order_relaxed);
    // First success ends the start, even if the model subsequently falls behind. Do not rearm when a model loads
    // or a pause ends: only an explicit switch-on or flush gets another bounded quiet start.
    if (mixing) engine->quietStart = false;
    float vocalsTo, otherTo;
    float level = loadFloat(&engine->levelBits);
    gainsFor(level, &vocalsTo, &otherTo);
    bool quiet = on && level != 1 && !atomic_load_explicit(&engine->paused, memory_order_relaxed)
                 && !atomic_load_explicit(&engine->gaveUp, memory_order_relaxed) && engine->quietStart;
    float vocalsStep = (vocalsTo - engine->vocalsGain) / frames, otherStep = (otherTo - engine->otherGain) / frames;
    float directTo = 1, sendTo = 0, widthTo = 1;
    if (atomic_load_explicit(&engine->spatial, memory_order_relaxed)) {
        widthTo = loadFloat(&engine->widthBits);
        float distance = fmaxf(kNearest, loadFloat(&engine->distanceBits)), room = loadFloat(&engine->roomBits);
        directTo = sqrtf(kNearest / distance);
        sendTo = engine->room ? room * (0.5f + 0.5f * (distance - kNearest) / (kFarthest - kNearest)) : 0;
    }
    float directStep = (directTo - engine->directGain) / frames, sendStep = (sendTo - engine->sendGain) / frames;
    float widthStep = (widthTo - engine->width) / frames;
    bool sending = false;
    float fade = 1.0f / (kFadeSeconds * cfg->rate), amountTo = on && mixing ? 1 : 0;

    // The voice's angle glides the short way round toward the one set, and lands on it; within the buffer
    // each ear's gain, delay and low-pass move in a straight line from where the angle was to where it is.
    float angleTo = loadFloat(&engine->voiceAngleBits), angleFrom = engine->voiceAngle;
    float turn = remainderf(angleTo - angleFrom, 2 * (float)M_PI);
    float angle = fabsf(turn) < 1e-4f ? angleTo : remainderf(angleFrom + turn * (1 - expf(-(float)frames / (kVoiceGlideSeconds * cfg->rate))), 2 * (float)M_PI);
    engine->voiceAngle = angle;
    bool placed = angleFrom != 0 || angle != 0;
    Placement from = placementAt(cfg, angleFrom), to = placementAt(cfg, angle);
    uint64_t base = atomic_load_explicit(&engine->base, memory_order_relaxed);

    uint64_t dry = 0;
    for (UInt32 i = 0; i < frames; i++) {
        uint64_t position = played + i, index = position % kRing;
        float x = engine->left[index], y = engine->right[index];
        engine->vocalsGain += vocalsStep;
        engine->otherGain += otherStep;
        engine->directGain += directStep;
        engine->sendGain += sendStep;
        engine->width += widthStep;
        bool holding = quiet && engine->startFrames < 6 * cfg->rate;
        if (on && engine->quietStart && engine->startFrames < 6 * cfg->rate) engine->startFrames++;
        // Keep the quiet dry side throughout the crossfade, rather than raising the original vocals while the
        // separated side fades in. Once fully mixed its weight is zero, so restoring its gain is inaudible.
        if (amountTo == 0) {
            float toGain = holding ? kStartGain : 1;
            float step = (1 - kStartGain) / ((holding ? kStartAttackSeconds : kFadeSeconds) * cfg->rate);
            engine->startGain += fmaxf(-step, fminf(toGain - engine->startGain, step));
        }
        float voiceSend = 0;
        if (position < ready) {
            engine->amount += fmaxf(-fade, fminf(amountTo - engine->amount, fade));
            float a = engine->amount, otherGain = engine->otherGain - 1;
            float v = engine->vocalsLeft[index], w = engine->vocalsRight[index];
            // The vocals where they are to sound: as separated straight ahead.
            float placedLeft = v, placedRight = w;
            if (placed) {
                float t = (float)(i + 1) / (float)frames, sides = (v - w) * 0.5f;
                float leftIn = middleBefore(engine, position, base, from.delay[0] + (to.delay[0] - from.delay[0]) * t);
                float rightIn = middleBefore(engine, position, base, from.delay[1] + (to.delay[1] - from.delay[1]) * t);
                engine->shadowLeft += (from.shadow[0] + (to.shadow[0] - from.shadow[0]) * t) * (leftIn - engine->shadowLeft);
                engine->shadowRight += (from.shadow[1] + (to.shadow[1] - from.shadow[1]) * t) * (rightIn - engine->shadowRight);
                placedLeft = (from.gain[0] + (to.gain[0] - from.gain[0]) * t) * engine->shadowLeft + sides;
                placedRight = (from.gain[1] + (to.gain[1] - from.gain[1]) * t) * engine->shadowRight - sides;
            } else {
                engine->shadowLeft = engine->shadowRight = (v + w) * 0.5f;
            }
            float voice = engine->vocalsGain * engine->directGain;
            voiceSend = a * engine->vocalsGain * engine->sendGain * (v + w) * 0.5f;
            // Instruments width: the rest's side (half its left less its right) scaled, its middle kept.
            float side = (engine->width - 1) * ((x - v) - (y - w)) * 0.5f * engine->otherGain;
            float dryGain = (1 - a) * (engine->startGain - 1);
            // Preserve float headroom; only the downstream output control limits the final signal.
            left[i] = x + x * dryGain + a * (voice * placedLeft - v + otherGain * (x - v) + side);
            right[i] = y + y * dryGain + a * (voice * placedRight - w + otherGain * (y - w) - side);
            if (a == 1) engine->startGain = 1;
        } else {
            engine->amount = 0;
            left[i] = x * engine->startGain;
            right[i] = y * engine->startGain;
            dry += working;
        }
        if (engine->room) {
            engine->send[0][i % kSGDSPEffectMaxFrames] = voiceSend;
            // Room's setting may stay on while the buffered lead plays dry. Only samples actually
            // fed to the room renew its tail, including the last samples of the vocal fade.
            if (voiceSend != 0) engine->roomTail = (uint64_t)(kRoomTailSeconds * cfg->rate);
            sending |= engine->roomTail > 0;
            if (voiceSend == 0 && engine->roomTail > 0) engine->roomTail--;
        }
        // The room's next stretch, once its input is full or the buffer ends: rung through and added.
        if (sending && ((i + 1) % kSGDSPEffectMaxFrames == 0 || i + 1 == frames)) {
            UInt32 count = i % kSGDSPEffectMaxFrames + 1, first = i + 1 - count;
            memcpy(engine->send[1], engine->send[0], count * sizeof(float));
            SGDSPReverbRun(engine->room, engine->send[0], engine->send[1], count);
            for (UInt32 j = 0; j < count; j++) {
                left[first + j] += engine->send[0][j];
                right[first + j] += engine->send[1][j];
            }
            sending = false;
        }
    }
    engine->directGain = directTo;
    engine->sendGain = sendTo;
    engine->width = widthTo;
    engine->vocalsGain = vocalsTo;
    engine->otherGain = otherTo;
    played += frames;
    atomic_fetch_add(&engine->sequence, 1);
    atomic_fetch_add(&engine->writtenTicks, (written - atomic_load(&engine->written)) * cfg->ticks);
    atomic_store(&engine->written, written);
    atomic_store_explicit(&engine->played, played, memory_order_release);
    if (dry) atomic_fetch_add_explicit(&engine->dryFrames, dry, memory_order_relaxed);
    uint64_t counted = (written - played) * cfg->ticks + atomic_load_explicit(&engine->dropped, memory_order_relaxed);
    if (counted != engine->ahead) {
        engine->ahead = counted;
        uint64_t n = atomic_load_explicit(&engine->historyCount, memory_order_relaxed);
        atomic_store_explicit(&engine->history[n % kHistory].at, CFAbsoluteTimeGetCurrent(), memory_order_relaxed);
        atomic_store_explicit(&engine->history[n % kHistory].ahead, counted, memory_order_relaxed);
        atomic_store_explicit(&engine->historyCount, n + 1, memory_order_release);
    }
    // The lead given back and the vocals faded out: a straight pull from the next render on.
    if (!on && played == written && engine->startGain == 1) engine->running = false;
    atomic_fetch_add(&engine->sequence, 1);
    return noErr;
}

#pragma mark - the worker

// The lead that keeps the vocals in ahead of what plays: a window, then the model's time and some spare.
static void updateTarget(SGSingEngine *engine, const ClientRate *cfg, double modelSeconds) {
    double seconds = 2 + modelSeconds * kLeadPerModelTime + kLeadSpare;
    atomic_store(&engine->targetLead, (unsigned)(cfg->rate * fmax(2.5, fmin(seconds, 6))));
}

// The loudness (RMS of both channels) of the vocals and of the rest, per block not measured yet from `start`, where
// the window just separated begins, to `ready`; read from the worker's own copy of the window and its vocals, as the
// render may have pulled new sound over the rings there while the model ran.
static void measureLevels(SGSingEngine *engine, const ClientRate *cfg, unsigned generation, uint64_t start) {
    unsigned block = cfg->block;
    engine->nextLevel = MAX(engine->nextLevel, (start + block - 1) / block);
    // Finish the block crossing `ready` too: the window's half-second overlap holds its remaining samples.
    // Otherwise an unaligned hop leaves that block unfinished here and skips it at the next window's start.
    for (; engine->nextLevel * block < start + cfg->hop; engine->nextLevel++) {
        double vocals = 0, rest = 0;
        for (uint64_t p = engine->nextLevel * block; p < (engine->nextLevel + 1) * block; p++) {
            uint64_t i = p - start;
            float v = engine->vocals[0][i], w = engine->vocals[1][i], x = engine->window[0][i] - v, y = engine->window[1][i] - w;
            vocals += v * v + w * w;
            rest += x * x + y * y;
        }
        __typeof__(engine->levels[0]) *slot = &engine->levels[engine->nextLevel % kLevelSlots];
        *slot = (__typeof__(*slot)){engine->nextLevel + 1, generation, sqrt(vocals / (2 * block)), sqrt(rest / (2 * block))};
    }
}

static bool copyWindow(SGSingEngine *engine, const ClientRate *cfg, uint64_t start, uint64_t base) {
    unsigned pad = cfg->down.radius, before = MIN(start - base, pad);
    uint64_t first = start - before;
    atomic_store(&engine->pinned, first);
    // Paired with render's reserve-then-check: one side must see the other's reservation.
    if (atomic_load(&engine->reserved) > first + kRing) {
        atomic_store(&engine->pinned, UINT64_MAX);
        return false;
    }
    unsigned count = before + cfg->window + pad, index = first % kRing, run = MIN(count, kRing - index);
    for (int c = 0; c < 2; c++) {
        const float *ring = c ? engine->right : engine->left;
        float *window = engine->window[c];
        memcpy(window - before, ring + index, run * sizeof(float));
        memcpy(window - before + run, ring, (count - run) * sizeof(float));
        for (int i = before + 1; i <= (int)pad; i++) window[-i] = window[i - 2 * (int)before];
    }
    atomic_store(&engine->pinned, UINT64_MAX);
    return true;
}

static BOOL separateWindow(SGSingEngine *engine, const ClientRate *cfg, SGSingSeparator *separator, NSError **error) {
    bool convert = cfg->rate != kSGSingRate;
    float **input = convert ? engine->modelInput : engine->window;
    float **output = convert ? engine->modelOutput : engine->vocals;
    if (convert) {
        for (int c = 0; c < 2; c++) convertWindow(&cfg->down, engine->window[c], input[c], kSGSingWindowFrames);
    }
    if (![separator separateLeft:input[0] right:input[1] vocalsLeft:output[0] vocalsRight:output[1] error:error]) return NO;
    for (int c = 0; c < 2; c++) {
        float *v = output[c];
        for (int i = 0; i < kSGSingWindowFrames; i++) if (!isfinite(v[i])) v[i] = 0;
        if (!convert) continue;
        for (int i = 1; i <= (int)cfg->up.radius; i++) {
            v[-i] = v[i];
            v[kSGSingWindowFrames - 1 + i] = v[kSGSingWindowFrames - 1 - i];
        }
        convertWindow(&cfg->up, v, engine->vocals[c], cfg->window);
    }
    return YES;
}

static void *work(void *argument) {
    SGSingEngine *engine = argument;
    pthread_setname_np("spotifyglass.sing");
    unsigned generation = UINT_MAX;
    uint64_t start = 0, previousEnd = 0, base = 0;
    for (;;) {
        pthread_mutex_lock(&engine->lock);
        SGSingSeparator *separator;
        const ClientRate *cfg;
        uint64_t ready;
        for (;;) {
            if (!atomic_load(&engine->alive)) {
                pthread_mutex_unlock(&engine->lock);
                return NULL;
            }
            cfg = atomic_load(&engine->config);
            if (!SGSingEngineSeparating(engine) || engine->playbackPaused) {
                pthread_cond_wait(&engine->wake, &engine->lock);
                continue;
            }
            unsigned now = atomic_load(&engine->generation);
            if (now != generation) {
                generation = now;
                start = previousEnd = base = atomic_load(&engine->base);
                engine->nextLevel = 0;
                // A render flush silences the send until this generation publishes its first hop.
                if (cfg->room) SGDSPReverbReset(cfg->room);
            }
            uint64_t written = atomic_load_explicit(&engine->written, memory_order_acquire);
            uint64_t played = atomic_load_explicit(&engine->played, memory_order_relaxed);
            if (start < played) start = previousEnd = played;
            uint64_t end = start + cfg->window + cfg->down.radius;
            if (written >= end) {
                ready = atomic_load(&engine->ready);
                if (ready > start || atomic_load(&engine->generation) != generation || !copyWindow(engine, cfg, start, base)) continue;
                separator = (__bridge SGSingSeparator *)engine->separator;
                break;
            }
            // The mixer can supply twice the played frames while building lead. Render never signals.
            double seconds = fmin(kMaxWindowWaitSeconds, fmax(kMinWindowWaitSeconds, (end - written) / (2.0 * cfg->rate)));
            struct timespec delay = {.tv_nsec = (long)(seconds * 1e9)};
            pthread_cond_timedwait_relative_np(&engine->wake, &engine->lock, &delay);
        }
        pthread_mutex_unlock(&engine->lock);
        CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
        NSString *failure = nil;
        @autoreleasepool {
            NSError *error;
            if (!separateWindow(engine, cfg, separator, &error)) failure = error.localizedDescription ?: @"The model failed";
        }
        double took = CFAbsoluteTimeGetCurrent() - began;
        pthread_mutex_lock(&engine->lock);
        if (atomic_load(&engine->generation) != generation) {
            pthread_mutex_unlock(&engine->lock);
            continue;
        }
        engine->error = failure;
        if (failure) {
            atomic_fetch_add(&engine->failures, 1);
            pthread_mutex_unlock(&engine->lock);
            usleep(1000000);
            continue;
        }
        uint64_t windows = atomic_fetch_add(&engine->windows, 1);
        uint64_t average = atomic_load(&engine->averageMicroseconds);
        average = windows ? (uint64_t)(average * 0.8 + took * 1e6 * 0.2) : (uint64_t)(took * 1e6);
        atomic_store(&engine->averageMicroseconds, average);
        updateTarget(engine, cfg, average / 1e6);
        // The rings past `ready` are the worker's: the render thread reads only below it.
        unsigned overlap = cfg->window - cfg->hop;
        for (unsigned i = 0; i < cfg->window - cfg->edge; i++) {
            uint64_t position = start + i, index = position % kRing;
            if (position < previousEnd) {
                float a = i < cfg->edge ? 0 : (float)(i - cfg->edge) / (overlap - 2 * cfg->edge);
                engine->vocals[0][i] = engine->vocalsLeft[index] * (1 - a) + engine->vocals[0][i] * a;
                engine->vocals[1][i] = engine->vocalsRight[index] * (1 - a) + engine->vocals[1][i] * a;
            }
            engine->vocalsLeft[index] = engine->vocals[0][i];
            engine->vocalsRight[index] = engine->vocals[1][i];
        }
        measureLevels(engine, cfg, generation, start - base);
        previousEnd = start + cfg->window - cfg->edge;
        start += cfg->hop;
        // A concurrent render flush moves ready to written, strictly beyond the old hop.
        atomic_compare_exchange_strong(&engine->ready, &ready, start);
        pthread_mutex_unlock(&engine->lock);
    }
}

#pragma mark - any thread

bool SGSingEngineSupportsRate(double rate) {
    for (unsigned i = 0; i < kRates; i++) if (rates[i] == rate) return true;
    return false;
}

void SGSingEngineChangeOutput(SGSingEngine *engine, double rate) {
    const ClientRate *cfg = NULL;
    for (unsigned i = 0; i < kRates; i++) if (rates[i] == rate) cfg = &engine->configs[i];
    pthread_mutex_lock(&engine->lock);
    if (engine->room) SGDSPReverbReset(engine->room);
    engine->room = cfg ? cfg->room : NULL;
    engine->error = nil;
    atomic_fetch_add(&engine->sequence, 1);
    startOver(engine, atomic_load(&engine->requested));
    engine->running = false;
    atomic_store(&engine->config, cfg);
    if (cfg) updateTarget(engine, cfg, atomic_load(&engine->windows) ? atomic_load(&engine->averageMicroseconds) / 1e6 : 1);
    atomic_fetch_add(&engine->sequence, 1);
    pthread_cond_signal(&engine->wake);
    pthread_mutex_unlock(&engine->lock);
}

SGSingEngine *SGSingEngineCreate(void) {
    SGSingEngine *engine = calloc(1, sizeof *engine);
    if (!engine) return NULL;
    if (pthread_mutex_init(&engine->lock, NULL) != 0) {
        free(engine);
        return NULL;
    }
    if (pthread_cond_init(&engine->wake, NULL) != 0) {
        pthread_mutex_destroy(&engine->lock);
        free(engine);
        return NULL;
    }
    engine->left = calloc(kRing, sizeof(float));
    engine->right = calloc(kRing, sizeof(float));
    engine->vocalsLeft = calloc(kRing, sizeof(float));
    engine->vocalsRight = calloc(kRing, sizeof(float));
    for (int c = 0; c < 2; c++) {
        engine->window[c] = calloc(2 * (kMaxRate + kPadding), sizeof(float));
        engine->vocals[c] = calloc(2 * kMaxRate, sizeof(float));
        engine->modelInput[c] = calloc(kSGSingWindowFrames, sizeof(float));
        engine->modelOutput[c] = calloc(kSGSingWindowFrames + 2 * kPadding, sizeof(float));
        engine->send[c] = calloc(kSGDSPEffectMaxFrames, sizeof(float));
        if (engine->window[c]) engine->window[c] += kPadding;
        if (engine->modelOutput[c]) engine->modelOutput[c] += kPadding;
        if (!engine->window[c] || !engine->vocals[c] || !engine->modelInput[c] || !engine->modelOutput[c] || !engine->send[c]) {
            SGSingEngineDestroy(engine);
            return NULL;
        }
    }
    engine->vocalsGain = engine->otherGain = engine->directGain = engine->width = 1;
    engine->startGain = 1;
    storeFloat(&engine->widthBits, 1);
    storeFloat(&engine->levelBits, 1);
    storeFloat(&engine->distanceBits, kNearest);
    for (unsigned i = 0; i < kRates; i++) {
        unsigned rate = rates[i];
        ClientRate *cfg = &engine->configs[i];
        *cfg = (ClientRate){.rate = rate, .ticks = kSGSingTicksPerSecond / rate, .window = 2 * rate, .hop = 3 * rate / 2,
                            .block = rate / 10, .reserve = 12 * rate / 100, .delay = 0.00065f * rate,
                            .shadowExponent = (float)kSGSingRate / rate};
        if (rate != kSGSingRate) {
            if (!prepareFilter(&cfg->down, rate, kSGSingRate) || !prepareFilter(&cfg->up, kSGSingRate, rate)) {
                SGSingEngineDestroy(engine);
                return NULL;
            }
            cfg->edge = (cfg->up.radius * rate + kSGSingRate - 1) / kSGSingRate;
        }
        cfg->room = SGDSPReverbCreate(rate, kRoomPreset, 0);
        if (cfg->room) SGDSPReverbSetSend(cfg->room, kRoomPreset);
    }
    atomic_store(&engine->config, &engine->configs[0]);
    engine->room = engine->configs[0].room;
    updateTarget(engine, &engine->configs[0], 1);
    atomic_store(&engine->pinned, UINT64_MAX);
    atomic_store(&engine->leadCap, INFINITY);
    atomic_store(&engine->alive, true);
    if (!engine->left || !engine->right || !engine->vocalsLeft || !engine->vocalsRight || pthread_create(&engine->worker, NULL, work, engine) != 0) {
        atomic_store(&engine->alive, false);
        engine->worker = NULL;
        SGSingEngineDestroy(engine);
        return NULL;
    }
    return engine;
}

void SGSingEngineDestroy(SGSingEngine *engine) {
    if (!engine) return;
    pthread_mutex_lock(&engine->lock);
    atomic_store(&engine->alive, false);
    pthread_cond_signal(&engine->wake);
    pthread_mutex_unlock(&engine->lock);
    if (engine->worker) pthread_join(engine->worker, NULL);
    if (engine->separator) CFRelease(engine->separator);
    engine->error = nil;
    for (int c = 0; c < 2; c++) {
        if (engine->window[c]) free(engine->window[c] - kPadding);
        if (engine->modelOutput[c]) free(engine->modelOutput[c] - kPadding);
        free(engine->modelInput[c]);
        free(engine->vocals[c]);
    }
    free(engine->left);
    free(engine->right);
    free(engine->vocalsLeft);
    free(engine->vocalsRight);
    for (unsigned i = 0; i < kRates; i++) {
        SGDSPReverbFree(engine->configs[i].room);
        free(engine->configs[i].down.weights);
        free(engine->configs[i].up.weights);
    }
    free(engine->send[0]);
    free(engine->send[1]);
    pthread_cond_destroy(&engine->wake);
    pthread_mutex_destroy(&engine->lock);
    free(engine);
}

void SGSingEngineSetSeparator(SGSingEngine *engine, SGSingSeparator *separator) {
    void *retained = separator ? (void *)CFBridgingRetain(separator) : NULL;
    pthread_mutex_lock(&engine->lock);
    void *old = engine->separator;
    engine->separator = retained;
    atomic_store(&engine->hasSeparator, retained != NULL);
    if (old != retained) pthread_cond_signal(&engine->wake);
    pthread_mutex_unlock(&engine->lock);
    // Released outside the lock; the worker holds its own reference while it runs one.
    if (old) CFRelease(old);
}

void SGSingEngineSetOn(SGSingEngine *engine, bool on) {
    pthread_mutex_lock(&engine->lock);
    // Switched on again, it tries again with a full budget.
    if (atomic_exchange(&engine->on, on) != on) {
        if (on) {
            atomic_store(&engine->freshBudget, true);
            atomic_store(&engine->gaveUp, false);
        }
        pthread_cond_signal(&engine->wake);
    }
    pthread_mutex_unlock(&engine->lock);
}

void SGSingEngineHoldBudget(SGSingEngine *engine, bool held) {
    atomic_store(&engine->budgetHeld, held);
}

bool SGSingEngineGaveUp(SGSingEngine *engine) {
    return atomic_load(&engine->gaveUp);
}

bool SGSingEngineOn(SGSingEngine *engine) {
    return atomic_load(&engine->on);
}

bool SGSingEngineSeparating(SGSingEngine *engine) {
    return engine && atomic_load(&engine->config) && atomic_load(&engine->on) && !atomic_load(&engine->paused)
        && atomic_load(&engine->hasSeparator) && !atomic_load(&engine->gaveUp);
}

void SGSingEngineSetLevel(SGSingEngine *engine, float level) {
    storeFloat(&engine->levelBits, level);
}

void SGSingEngineSetSpatial(SGSingEngine *engine, bool on, float meters, float room, float width) {
    storeFloat(&engine->widthBits, isfinite(width) ? fminf(2, fmaxf(0, width)) : 1);
    storeFloat(&engine->distanceBits, isfinite(meters) ? fminf(kFarthest, fmaxf(kNearest, meters)) : kNearest);
    storeFloat(&engine->roomBits, isfinite(room) ? fminf(1, fmaxf(0, room)) : 0);
    atomic_store(&engine->spatial, on);
}

void SGSingEngineSetVoiceAngle(SGSingEngine *engine, float radians) {
    storeFloat(&engine->voiceAngleBits, isfinite(radians) ? remainderf(radians, 2 * (float)M_PI) : 0);
}

void SGSingEngineSetPaused(SGSingEngine *engine, bool paused) {
    pthread_mutex_lock(&engine->lock);
    if (atomic_exchange(&engine->paused, paused) != paused) pthread_cond_signal(&engine->wake);
    pthread_mutex_unlock(&engine->lock);
}

void SGSingEngineSetPlaybackPaused(SGSingEngine *engine, bool paused) {
    pthread_mutex_lock(&engine->lock);
    if (engine->playbackPaused != paused) {
        engine->playbackPaused = paused;
        pthread_cond_signal(&engine->wake);
    }
    pthread_mutex_unlock(&engine->lock);
}

void SGSingEngineSetLeadCap(SGSingEngine *engine, double seconds) {
    atomic_store(&engine->leadCap, fmax(0, seconds));
}

void SGSingEngineFlush(SGSingEngine *engine) {
    atomic_fetch_add(&engine->requested, 1);
}

typedef struct {
    const ClientRate *cfg;
    uint64_t written, played, writtenTicks, held, dropped, sequence;
    bool pending, running;
} SingClock;

static SingClock readClock(SGSingEngine *engine) {
    SingClock clock;
    for (;;) {
        clock.sequence = atomic_load(&engine->sequence);
        if (clock.sequence & 1) continue;
        clock.cfg = atomic_load(&engine->config);
        clock.written = atomic_load(&engine->written);
        clock.played = atomic_load(&engine->played);
        clock.writtenTicks = atomic_load(&engine->writtenTicks);
        clock.dropped = atomic_load(&engine->dropped);
        clock.running = atomic_load(&engine->running);
        clock.pending = atomic_load(&engine->requested) != atomic_load(&engine->acknowledged);
        if (clock.sequence == atomic_load(&engine->sequence)) break;
    }
    clock.held = clock.cfg ? (clock.written - clock.played) * clock.cfg->ticks : 0;
    return clock;
}

double SGSingEngineLead(SGSingEngine *engine) {
    if (!engine) return 0;
    SingClock clock = readClock(engine);
    return clock.pending ? 0 : (double)clock.held / kSGSingTicksPerSecond;
}

double SGSingEngineLeadAt(SGSingEngine *engine, CFAbsoluteTime when) {
    if (!engine) return 0;
    pthread_mutex_lock(&engine->lock);
    uint64_t ahead = 0;
    bool known = false;
    for (unsigned i = 0; i < kAsked && !known; i++) {
        if (engine->asked[i].when == when) ahead = engine->asked[i].ahead, known = true;
    }
    SingClock clock = readClock(engine);
    while (!known) {
        // What the clock had counted past what played at `when`: the last entry made by then, none before the first;
        // kept for the next time the same report is read.
        // ponytail: a `when` first asked about more than kHistory changes on reads the oldest kept; Sing.x reads the
        // player's state twice a second while on.
        uint64_t n = atomic_load_explicit(&engine->historyCount, memory_order_acquire);
        for (uint64_t k = n; k > 0 && n - k < kHistory; k--) {
            __typeof__(engine->history[0]) *entry = &engine->history[(k - 1) % kHistory];
            ahead = atomic_load_explicit(&entry->ahead, memory_order_relaxed);
            if (atomic_load_explicit(&entry->at, memory_order_relaxed) <= when) break;
            if (k == 1) ahead = 0;
        }
        if (clock.sequence == atomic_load(&engine->sequence)) {
            engine->asked[engine->askedNext++ % kAsked] = (__typeof__(engine->asked[0])){when, ahead};
            break;
        }
        clock = readClock(engine);
    }
    pthread_mutex_unlock(&engine->lock);
    // Less what was dropped since, which what plays skipped, a flush asked for with it.
    int64_t dropped = clock.dropped + (clock.pending ? clock.held : 0);
    return ((int64_t)ahead - dropped) / (double)kSGSingTicksPerSecond;
}

SGSingEngineStats SGSingEngineReadStats(SGSingEngine *engine) {
    SingClock clock;
    uint64_t ready, spent, target;
    bool mixing;
    do {
        clock = readClock(engine);
        ready = atomic_load(&engine->ready);
        spent = atomic_load(&engine->spent);
        target = atomic_load(&engine->targetLead);
        mixing = atomic_load(&engine->mixing);
    } while (clock.sequence != atomic_load(&engine->sequence));
    double rate = clock.cfg ? clock.cfg->rate : 0;
    return (SGSingEngineStats){
        .lead = clock.pending ? 0 : (double)clock.held / kSGSingTicksPerSecond,
        .targetLead = rate ? target / rate : 0,
        .ready = rate ? ((double)ready - clock.played) / rate : 0,
        .averageMS = atomic_load(&engine->averageMicroseconds) / 1000.0,
        .voiceAngle = loadFloat(&engine->voiceAngleBits),
        .windows = atomic_load(&engine->windows),
        .failures = atomic_load(&engine->failures),
        .dryFrames = atomic_load(&engine->dryFrames),
        .dropped = clock.dropped / (double)kSGSingTicksPerSecond,
        .aheadStops = atomic_load(&engine->aheadStops),
        .written = clock.written, .played = clock.played,
        .writtenTicks = clock.writtenTicks, .playedTicks = clock.writtenTicks - clock.held,
        .flushPending = clock.pending, .running = clock.running,
        .mixing = mixing,
        .budgetSpent = rate ? spent / rate : 0,
        .budgetHeld = atomic_load(&engine->budgetHeld),
    };
}

NSString *SGSingEngineError(SGSingEngine *engine) {
    pthread_mutex_lock(&engine->lock);
    NSString *error = engine->error;
    pthread_mutex_unlock(&engine->lock);
    return error;
}

void SGSingEngineReadLevels(SGSingEngine *engine, float *vocals, float *rest, int count) {
    pthread_mutex_lock(&engine->lock);
    SingClock clock;
    unsigned generation;
    uint64_t base;
    do {
        clock = readClock(engine);
        generation = atomic_load(&engine->generation);
        base = atomic_load(&engine->base);
    } while (clock.sequence != atomic_load(&engine->sequence));
    uint64_t now = clock.cfg ? (clock.played - base) / clock.cfg->block : 0;
    for (int k = 0; k < count; k++) {
        uint64_t block = now + k + 1 - (uint64_t)count;
        __typeof__(engine->levels[0]) *slot = &engine->levels[block % kLevelSlots];
        bool known = !clock.pending && slot->generation == generation && now + 1 >= (uint64_t)count - k && slot->block == block + 1;
        vocals[k] = known ? slot->vocals : 0;
        rest[k] = known ? slot->rest : 0;
    }
    pthread_mutex_unlock(&engine->lock);
}
