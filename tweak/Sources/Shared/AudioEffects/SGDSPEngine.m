// SGDSPEngine.h says what this is; SGDSPEffects.h lists the effects.
#import "SGDSPEngine.h"
#import <mach/mach_time.h>
#import <math.h>
#import <pthread.h>
#import <stdatomic.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>
#import <dispatch/dispatch.h>
#import "Shared/Player/SGRenderGate.h"
#import "Shared/Player/SGOutputControl.h"
#import "SGDSPConvolver.h"
#import "SGDSPEffects.h"
#import "SGDSPFilters.h"

extern bool SGDSPLiveprogTripped(const SGDSPLiveprog *liveprog);
extern void SGDSPLiveprogRunPair(SGDSPLiveprog *leaving, float *fromLeft, float *fromRight,
                                 SGDSPLiveprog *state, float *left, float *right, uint32_t frames);

_Static_assert(kSGDSPEngineBlock == kSGDSPConvolverBlock && kSGDSPEngineBlock == kSGDSPEffectMaxFrames, "one block size throughout");

// The FIFO the processed blocks wait in: a power of two holding the primed block, the one being handed out
// and the one just made, with room to spare.
enum { kRingBlocks = 8, kRing = kRingBlocks * kSGDSPEngineBlock };

static void runConvolver(void *state, float *left, float *right, uint32_t frames) {
    SGDSPConvolverProcess(state, left, right);
}

static void freeConvolver(void *state) {
    SGDSPConvolverFree(state);
}

static const struct {
    SGDSPRun run;
    SGDSPFree free;
} kKinds[SlotCount] = {
    [SlotBass] = {SGDSPBassRun, free},
    [SlotEqualizer] = {SGDSPEqualizerRun, free},
    [SlotGraphicEq] = {runConvolver, freeConvolver},
    [SlotDDC] = {SGDSPCascadeRun, SGDSPCascadeFree},
    [SlotCompander] = {SGDSPCompanderRun, free},
    [SlotTube] = {SGDSPTubeRun, free},
    [SlotLiveprog] = {SGDSPLiveprogRun, SGDSPLiveprogFree},
    [SlotWide] = {SGDSPWideRun, free},
    [SlotCrossfeed] = {SGDSPCrossfeedRun, free},
    [SlotConvolver] = {runConvolver, freeConvolver},
    [SlotReverb] = {SGDSPReverbRun, SGDSPReverbFree},
    [SlotAmbient] = {SGDSPAmbientRun, free},
};

typedef struct {
    void *state;      // running; NULL while off
    void *leaving;    // what `state` replaced: faded out over the next block, then the config side's to free
    bool fade;        // the next block crossfades from `leaving` to `state`, NULL being the dry sound
} Effect;

static void freeEffect(SGDSPSlot slot, Effect retired) {
    if (retired.state) kKinds[slot].free(retired.state);
    if (retired.leaving) kKinds[slot].free(retired.leaving);
}

struct SGDSPEngine {
    pthread_mutex_t lock;             // config writers only
    SGRenderGate effectsGate;         // bounded render admission; config waits for the old block
    atomic_uint_fast64_t rateBits;
    atomic_bool restart;
    double rate, releaseMS;           // the config side's

    // Under the lock.
    Effect effects[SlotCount];
    SGOutputSettings configuredOutput;
    bool resetOutput;

    // The render thread's alone.
    SGOutputSettings outputSettings;
    SGOutputEnvelope outputEnvelope;
    float lastWetLeft, lastWetRight;
    bool wasDry;
    uint32_t fill;                    // frames in the block being gathered
    uint32_t liveMix;
    uint64_t written, read;           // frames into and out of the ring, the written ones a block ahead
    float blockLeft[kSGDSPEngineBlock], blockRight[kSGDSPEngineBlock];
    float fromLeft[kSGDSPEngineBlock], fromRight[kSGDSPEngineBlock];
    float ringLeft[kRing], ringRight[kRing];
    float ringMusic[kRing];
    bool ringAmbient[kRingBlocks];

    atomic_uint_fast64_t blocks, dry, faults;
    atomic_uint numericalFaults;
    atomic_uint_fast64_t averageBits, peakNanos;
    atomic_bool liveprogTripped;
    atomic_bool collectPending;  // a fade finished with an old state, or a slot tripped
    unsigned liveprogOverBudget;
    bool liveprogTailPending;
    float liveprogTailLeft, liveprogTailRight;
};

enum { kLiveprogConsecutiveBlocks = 8, kLiveprogStartSeconds = 2 };
static const char kLiveprogRunError[] = "This script took too long and was turned off.";
static const char kNumericalError[] = "This effect produced non-finite audio and was turned off.";
static const char kLiveprogStartError[] = "This script took too long to start.";
// The host has one selected script. Rebuilding its engine must not retry a
// quarantined script; only its explicit switch/file action clears this latch.
enum { LiveprogOK, LiveprogOverBudget, LiveprogNonFinite };
static atomic_int sg_liveprogQuarantined;

static double sg_nanosPerTick;
static float sg_ramp[kSGDSPEngineBlock];   // a crossfade's, half a cosine from 0 to 1

static void startOnce(void) {
    mach_timebase_info_data_t timebase;
    mach_timebase_info(&timebase);
    sg_nanosPerTick = (double)timebase.numer / timebase.denom;
    for (int i = 0; i < kSGDSPEngineBlock; i++) sg_ramp[i] = (float)(0.5 - 0.5 * cos(M_PI * (i + 1) / kSGDSPEngineBlock));
}

static void storeDouble(atomic_uint_fast64_t *slot, double value) {
    uint64_t bits;
    memcpy(&bits, &value, sizeof bits);
    atomic_store_explicit(slot, bits, memory_order_relaxed);
}

static double loadDouble(const atomic_uint_fast64_t *slot) {
    uint64_t bits = atomic_load_explicit((atomic_uint_fast64_t *)slot, memory_order_relaxed);
    double value;
    memcpy(&value, &bits, sizeof value);
    return value;
}

static void copyError(char *error, size_t errorSize, const char *text) {
    if (error && errorSize) snprintf(error, errorSize, "%s", text);
}

static bool validRate(double rate) {
    return rate >= 8000 && rate <= 384000;
}

static void beginConfig(SGDSPEngine *engine) {
    pthread_mutex_lock(&engine->lock);
    SGRenderGateClose(&engine->effectsGate);
    while (!SGRenderGateIdle(&engine->effectsGate)) usleep(100);
}

static void endConfig(SGDSPEngine *engine) {
    SGRenderGateOpen(&engine->effectsGate);
    pthread_mutex_unlock(&engine->lock);
}

// Copied only on admitted blocks. On a missed adoption the render thread keeps
// its previous complete configuration, including gain and limiting.
static void adoptOutput(SGDSPEngine *engine) {
    engine->outputSettings = engine->configuredOutput;
    if (engine->resetOutput) {
        engine->outputEnvelope = (SGOutputEnvelope){engine->outputSettings.gain, 1};
        engine->resetOutput = false;
    }
}

#pragma mark - making one

// The FIFO back to one block of silence ahead of the first frame in.
static void startOver(SGDSPEngine *engine) {
    engine->outputEnvelope.threshold = 0;
    engine->lastWetLeft = engine->lastWetRight = 0;
    engine->wasDry = false;
    engine->fill = 0;
    engine->liveMix = 0;
    engine->read = 0;
    engine->written = kSGDSPEngineBlock;
    memset(engine->ringLeft, 0, kSGDSPEngineBlock * sizeof(float));
    memset(engine->ringRight, 0, kSGDSPEngineBlock * sizeof(float));
    engine->ringAmbient[0] = false;
}

SGDSPEngine *SGDSPEngineCreate(double sampleRate) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (!validRate(sampleRate)) return NULL;
    pthread_once(&once, startOnce);
    SGDSPEngine *engine = calloc(1, sizeof *engine);
    if (!engine || pthread_mutex_init(&engine->lock, NULL) != 0) {
        free(engine);
        return NULL;
    }
    engine->rate = sampleRate;
    storeDouble(&engine->rateBits, sampleRate);
    engine->outputEnvelope = (SGOutputEnvelope){1, 1};
    SGDSPEngineSetOutput(engine, 0, -0.1, 60);
    adoptOutput(engine);
    startOver(engine);
    return engine;
}

// Every effect off at once, with nothing to fade: what was running is freed.
static void dropAll(SGDSPEngine *engine, double rate) {
    Effect dropped[SlotCount];
    beginConfig(engine);
    for (int s = 0; s < SlotCount; s++) {
        Effect *effect = &engine->effects[s];
        dropped[s] = *effect;
        *effect = (Effect){0};
    }
    engine->liveprogOverBudget = 0;
    engine->liveprogTailPending = false;
    engine->liveprogTailLeft = engine->liveprogTailRight = 0;
    engine->rate = rate;
    storeDouble(&engine->rateBits, rate);
    engine->configuredOutput.release = (float)exp(-1000 / (engine->releaseMS * rate));
    atomic_store_explicit(&engine->collectPending, false, memory_order_relaxed);
    engine->resetOutput = true;
    endConfig(engine);
    for (int s = 0; s < SlotCount; s++) freeEffect(s, dropped[s]);
}

void SGDSPEngineFree(SGDSPEngine *engine) {
    if (!engine) return;
    dropAll(engine, engine->rate);
    pthread_mutex_destroy(&engine->lock);
    free(engine);
}

double SGDSPEngineSampleRate(const SGDSPEngine *engine) {
    return loadDouble(&engine->rateBits);
}

void SGDSPEngineSetSampleRate(SGDSPEngine *engine, double sampleRate) {
    if (validRate(sampleRate) && sampleRate != engine->rate) dropAll(engine, sampleRate);
}

void SGDSPEngineReset(SGDSPEngine *engine) {
    dropAll(engine, engine->rate);
}

void SGDSPEngineCollect(SGDSPEngine *engine) {
    if (!atomic_load_explicit(&engine->collectPending, memory_order_acquire)) return;
    Effect done[SlotCount] = {0};
    beginConfig(engine);
    // Only an admitted render can set this. A later fade or trip will request the next collection.
    atomic_store_explicit(&engine->collectPending, false, memory_order_relaxed);
    unsigned faults = atomic_load_explicit(&engine->numericalFaults, memory_order_acquire);
    for (int s = 0; s < SlotCount; s++) {
        Effect *effect = &engine->effects[s];
        if ((faults & (1u << s)) || (s == SlotLiveprog && atomic_load_explicit(&engine->liveprogTripped, memory_order_relaxed))) {
            done[s] = *effect;
            *effect = (Effect){0};
            continue;
        }
        if (effect->fade || !effect->leaving) continue;
        done[s].leaving = effect->leaving;
        effect->leaving = NULL;
    }
    endConfig(engine);
    for (int s = 0; s < SlotCount; s++) freeEffect(s, done[s]);
}

#pragma mark - the render thread

static bool isSound(const float *left, const float *right) {
    // Catch a runaway before a downstream filter overflows. Unsigned IEEE magnitudes put NaNs above infinity.
    const uint32_t maxMagnitude = 0x501502f9; // 1e10f
    uint32_t bad = 0;
    for (uint32_t i = 0; i < kSGDSPEngineBlock; i++) {
        uint32_t l, r;
        memcpy(&l, &left[i], sizeof l);
        memcpy(&r, &right[i], sizeof r);
        bad |= ((l & 0x7fffffff) > maxMagnitude) | ((r & 0x7fffffff) > maxMagnitude);
    }
    return !bad;
}

static bool crossfade(SGDSPEngine *engine, SGDSPSlot slot, float *left, float *right, bool heldTail) {
    Effect *effect = &engine->effects[slot];
    if (heldTail) {
        // Never execute a runaway VM again, even to fade it out. Continue from
        // its last finite output sample through the same cosine leaving ramp.
        for (uint32_t i = 0; i < kSGDSPEngineBlock; i++) {
            engine->fromLeft[i] = engine->liveprogTailLeft;
            engine->fromRight[i] = engine->liveprogTailRight;
        }
    } else {
        memcpy(engine->fromLeft, left, sizeof engine->fromLeft);
        memcpy(engine->fromRight, right, sizeof engine->fromRight);
        if (slot == SlotLiveprog && effect->leaving && effect->state) {
            SGDSPLiveprogRunPair(effect->leaving, engine->fromLeft, engine->fromRight, effect->state, left, right, kSGDSPEngineBlock);
        } else {
            if (effect->leaving) kKinds[slot].run(effect->leaving, engine->fromLeft, engine->fromRight, kSGDSPEngineBlock);
            if (effect->state) kKinds[slot].run(effect->state, left, right, kSGDSPEngineBlock);
        }
        effect->fade = false;
        if (effect->leaving) {
            atomic_store_explicit(&engine->collectPending, true, memory_order_release);
            if (!isSound(engine->fromLeft, engine->fromRight)) return false;
        }
    }
    for (uint32_t i = 0; i < kSGDSPEngineBlock; i++) {
        left[i] = engine->fromLeft[i] + ((double)left[i] - engine->fromLeft[i]) * sg_ramp[i];
        right[i] = engine->fromRight[i] + ((double)right[i] - engine->fromRight[i]) * sg_ramp[i];
    }
    return true;
}

// The gain, moving to a new one over the block, then a limiter with no lookahead: it clamps a peak the
// sample it comes, stereo linked, and lets go at the release's pace.
static void output(SGDSPEngine *engine, float *left, float *right) {
    SGOutputProcess(&engine->outputEnvelope, engine->outputSettings, left, right, kSGDSPEngineBlock);
}

// A failed leaving state is retired by its completed fade, not charged to its replacement.
static bool process(SGDSPEngine *engine, float *left, float *right) {
    unsigned faults = atomic_load_explicit(&engine->numericalFaults, memory_order_relaxed);
    for (int s = 0; s < SlotCount; s++) {
        if (faults & (1u << s)) continue;
        Effect *effect = &engine->effects[s];
        if (s == SlotLiveprog) {
            if (engine->liveprogTailPending) {
                crossfade(engine, SlotLiveprog, left, right, true);
                engine->liveprogTailPending = false;
                continue;
            }
            if (atomic_load_explicit(&engine->liveprogTripped, memory_order_relaxed)) continue;
        }
        bool leavingOK = true;
        bool fading = effect->fade;
        if (s == SlotAmbient && (fading || effect->state)) {
            uint32_t at = engine->written & (kRing - 1);
            for (uint32_t i = 0; i < kSGDSPEngineBlock; i++) engine->ringMusic[at + i] = 0.5f * (left[i] + right[i]);
            engine->ringAmbient[at / kSGDSPEngineBlock] = true;
        }
        uint64_t start = s == SlotLiveprog ? mach_absolute_time() : 0;
        if (fading) leavingOK = crossfade(engine, s, left, right, false);
        else if (effect->state) kKinds[s].run(effect->state, left, right, kSGDSPEngineBlock);
        else continue;
        bool finite = isSound(left, right);
        if (s == SlotLiveprog) {
            double nanos = (mach_absolute_time() - start) * sg_nanosPerTick;
            double durationNanos = kSGDSPEngineBlock / engine->rate * 1e9;
            bool leavingFailed = !leavingOK || (fading && SGDSPLiveprogTripped(effect->leaving));
            engine->liveprogOverBudget = !leavingFailed && nanos > durationNanos * 0.5 ? engine->liveprogOverBudget + 1 : 0;
            bool slow = SGDSPLiveprogTripped(effect->state) || (!leavingFailed && effect->state &&
                (nanos > durationNanos || engine->liveprogOverBudget >= kLiveprogConsecutiveBlocks));
            if (slow || !finite) {
                engine->liveprogTailPending = finite && leavingOK;
                engine->liveprogTailLeft = left[kSGDSPEngineBlock - 1];
                engine->liveprogTailRight = right[kSGDSPEngineBlock - 1];
                atomic_store_explicit(&sg_liveprogQuarantined, slow ? LiveprogOverBudget : LiveprogNonFinite, memory_order_release);
                atomic_store_explicit(&engine->liveprogTripped, true, memory_order_release);
                atomic_store_explicit(&engine->collectPending, true, memory_order_release);
            }
        }
        if (!finite) {
            atomic_fetch_or_explicit(&engine->numericalFaults, 1u << s, memory_order_release);
            atomic_store_explicit(&engine->collectPending, true, memory_order_release);
            return false;
        }
        if (!leavingOK) return false;
    }
    return true;
}

// The gathered block through admitted effects, then output control, into the ring. The ring is a
// whole number of blocks and blocks are written whole, so a block never wraps.
static void runBlock(SGDSPEngine *engine, bool outputControl) {
    uint64_t at = engine->written & (kRing - 1);
    float *left = engine->ringLeft + at, *right = engine->ringRight + at;
    engine->ringAmbient[at / kSGDSPEngineBlock] = false;
    memcpy(left, engine->blockLeft, sizeof engine->blockLeft);
    memcpy(right, engine->blockRight, sizeof engine->blockRight);
    bool finite = isSound(left, right);
    bool dry = !SGRenderGateEnter(&engine->effectsGate);
    if (dry) {
        atomic_fetch_add_explicit(&engine->dry, 1, memory_order_relaxed);
    } else {
        uint64_t start = mach_absolute_time();
        adoptOutput(engine);
        if (finite) finite = process(engine, left, right);
        SGRenderGateLeave(&engine->effectsGate);
        uint64_t nanos = (uint64_t)((mach_absolute_time() - start) * sg_nanosPerTick);
        double average = loadDouble(&engine->averageBits);
        storeDouble(&engine->averageBits, average ? average + (nanos - average) * 0.05 : nanos);
        if (nanos > atomic_load_explicit(&engine->peakNanos, memory_order_relaxed)) {
            atomic_store_explicit(&engine->peakNanos, nanos, memory_order_relaxed);
        }
        atomic_fetch_add_explicit(&engine->blocks, 1, memory_order_relaxed);
    }
    // If a publication overlaps this block, decay the last wet contribution
    // into bypass, then fade the chain back in on readmission.
    if (finite && dry != engine->wasDry) {
        for (uint32_t i = 0; i < kSGDSPEngineBlock; i++) {
            if (dry) {
                left[i] += engine->lastWetLeft * (1 - sg_ramp[i]);
                right[i] += engine->lastWetRight * (1 - sg_ramp[i]);
            } else {
                left[i] = engine->blockLeft[i] + (left[i] - engine->blockLeft[i]) * sg_ramp[i];
                right[i] = engine->blockRight[i] + (right[i] - engine->blockRight[i]) * sg_ramp[i];
            }
        }
        finite = isSound(left, right);
    }
    engine->wasDry = dry;
    const unsigned last = kSGDSPEngineBlock - 1;
    engine->lastWetLeft = finite ? left[last] - engine->blockLeft[last] : 0;
    engine->lastWetRight = finite ? right[last] - engine->blockRight[last] : 0;
    if (!finite) {
        memset(left, 0, sizeof engine->blockLeft);
        engine->ringAmbient[at / kSGDSPEngineBlock] = false;
        memset(right, 0, sizeof engine->blockRight);
        atomic_fetch_add_explicit(&engine->faults, 1, memory_order_relaxed);
    }
    // Output control never passes dry, even when an effect configuration is busy
    // or every optional effect is off.
    if (outputControl) output(engine, left, right);
    engine->written += kSGDSPEngineBlock;
}

typedef enum { FullOutput, EffectsOnly, FadeIn, FadeOut } ProcessMode;

static void processFrames(SGDSPEngine *engine, float *left, float *right, uint32_t frames, ProcessMode mode) {
    if (atomic_exchange_explicit(&engine->restart, false, memory_order_acquire)) startOver(engine);
    uint32_t in = 0, out = 0;
    while (in < frames) {
        uint32_t take = kSGDSPEngineBlock - engine->fill;
        if (take > frames - in) take = frames - in;
        memcpy(engine->blockLeft + engine->fill, left + in, take * sizeof(float));
        memcpy(engine->blockRight + engine->fill, right + in, take * sizeof(float));
        engine->fill += take;
        in += take;
        if (engine->fill == kSGDSPEngineBlock) {
            runBlock(engine, mode == FullOutput);
            engine->fill = 0;
        }
        // As many frames out as came in: the ring is always a block ahead, so it has them, and the frames
        // overwritten were copied into the block already.
        while (out < in) {
            uint32_t at = (uint32_t)(engine->read & (kRing - 1));
            uint32_t count = in - out;
            if (count > kRing - at) count = kRing - at;
            if (mode == FadeOut || (mode == FadeIn && engine->liveMix < kSGDSPEngineBlock)) {
                bool ambient = engine->ringAmbient[at / kSGDSPEngineBlock];
                for (uint32_t i = 0; i < count; ++i) {
                    if (mode == FadeOut) {
                        if (engine->liveMix) --engine->liveMix;
                    } else if (engine->read + i >= kSGDSPEngineBlock && engine->liveMix < kSGDSPEngineBlock) ++engine->liveMix;
                    float mix = engine->liveMix ? sg_ramp[engine->liveMix - 1] : 0;
                    float l = left[out + i], r = right[out + i];
                    left[out + i] = l + mix * (engine->ringLeft[at + i] - l);
                    right[out + i] = r + mix * (engine->ringRight[at + i] - r);
                    if (ambient) {
                        float dry = (l + r) * 0.5f;
                        engine->ringMusic[at + i] = dry + mix * (engine->ringMusic[at + i] - dry);
                    } else {
                        engine->ringLeft[at + i] = left[out + i];
                        engine->ringRight[at + i] = right[out + i];
                    }
                }
            } else {
                memcpy(left + out, engine->ringLeft + at, count * sizeof(float));
                memcpy(right + out, engine->ringRight + at, count * sizeof(float));
            }
            engine->read += count;
            out += count;
        }
    }
}

void SGDSPEngineRestart(SGDSPEngine *engine) {
    atomic_store_explicit(&engine->restart, true, memory_order_release);
}

void SGDSPEngineProcess(SGDSPEngine *engine, float *left, float *right, uint32_t frames) {
    processFrames(engine, left, right, frames, FullOutput);
}

void SGDSPEngineProcessEffects(SGDSPEngine *engine, float *left, float *right, uint32_t frames) {
    processFrames(engine, left, right, frames, EffectsOnly);
}

bool SGDSPEngineProcessLive(SGDSPEngine *engine, float *left, float *right, uint32_t frames, bool disabling) {
    processFrames(engine, left, right, frames, disabling ? FadeOut : FadeIn);
    return disabling && !engine->liveMix;
}

bool SGDSPEngineMusic(const SGDSPEngine *engine, float *mono, uint32_t frames) {
    if (!frames || frames > engine->read || engine->written - engine->read + frames > kRing) return false;
    uint64_t from = engine->read - frames;
    bool ambient = false;
    for (uint64_t b = from / kSGDSPEngineBlock; b <= (engine->read - 1) / kSGDSPEngineBlock; b++)
        ambient |= engine->ringAmbient[b % kRingBlocks];
    if (!ambient) return false;
    for (uint32_t i = 0; i < frames; i++) {
        uint32_t at = (from + i) & (kRing - 1);
        mono[i] = engine->ringAmbient[at / kSGDSPEngineBlock] ? engine->ringMusic[at]
            : 0.5f * (engine->ringLeft[at] + engine->ringRight[at]);
    }
    return true;
}

SGDSPEngineStats SGDSPEngineReadStats(SGDSPEngine *engine, bool takePeak) {
    SGDSPEngineStats stats = {
        .blocks = atomic_load_explicit(&engine->blocks, memory_order_relaxed),
        .dry = atomic_load_explicit(&engine->dry, memory_order_relaxed),
        .faults = atomic_load_explicit(&engine->faults, memory_order_relaxed),
        .numericalFaults = atomic_load_explicit(&engine->numericalFaults, memory_order_acquire),
        .averageMS = loadDouble(&engine->averageBits) / 1e6,
        .peakMS = (takePeak ? atomic_exchange_explicit(&engine->peakNanos, 0, memory_order_relaxed)
                            : atomic_load_explicit(&engine->peakNanos, memory_order_relaxed)) / 1e6,
    };
    double blockMS = kSGDSPEngineBlock / SGDSPEngineSampleRate(engine) * 1000;
    stats.load = stats.averageMS / blockMS;
    return stats;
}

#pragma mark - setting the effects

// A new state for the slot (NULL: off), crossfaded in over the next block. A fade still to be heard keeps
// what is heard now as its start, and the state it was going to drops.
static bool install(SGDSPEngine *engine, SGDSPSlot slot, void *state) {
    Effect *effect = &engine->effects[slot];
    void *dropped;
    beginConfig(engine);
    // Recheck under admission: a slot can trip while its replacement is being prepared.
    if ((atomic_load_explicit(&engine->numericalFaults, memory_order_relaxed) & (1u << slot)) ||
        (slot == SlotLiveprog && SGDSPEngineLiveprogError(engine))) {
        Effect retired = *effect;
        *effect = (Effect){0};
        if (!state && slot != SlotLiveprog)
            atomic_fetch_and_explicit(&engine->numericalFaults, ~(1u << slot), memory_order_release);
        endConfig(engine);
        freeEffect(slot, retired);
        if (state) kKinds[slot].free(state);
        return state == NULL;
    }
    if (slot == SlotLiveprog) engine->liveprogOverBudget = 0;
    if (effect->fade) {
        dropped = effect->state;
    } else {
        dropped = effect->leaving;
        effect->leaving = effect->state;
    }
    effect->state = state;
    effect->fade = effect->leaving || state;
    endConfig(engine);
    if (dropped) kKinds[slot].free(dropped);
    SGDSPEngineCollect(engine);
    return true;
}

// The running state, under the lock, for a setter to change in place; NULL (and the lock released) when off.
static void *running(SGDSPEngine *engine, SGDSPSlot slot) {
    beginConfig(engine);
    void *state = (atomic_load_explicit(&engine->numericalFaults, memory_order_relaxed) & (1u << slot))
        ? NULL : engine->effects[slot].state;
    if (!state) endConfig(engine);
    return state;
}

void SGDSPEngineSetOutput(SGDSPEngine *engine, double postGainDB, double limiterThresholdDB, double limiterReleaseMS) {
    beginConfig(engine);
    engine->releaseMS = fmax(limiterReleaseMS, 0.1);
    engine->configuredOutput.gain = (float)pow(10, postGainDB / 20);
    engine->configuredOutput.threshold = (float)pow(10, fmin(limiterThresholdDB, 0) / 20);
    engine->configuredOutput.release = (float)exp(-1000 / (engine->releaseMS * engine->rate));
    endConfig(engine);
}

void SGDSPEngineSetCompander(SGDSPEngine *engine, bool on, double timeConstant, const double frequencies[7], const double gains[7]) {
    if (!on) {
        install(engine, SlotCompander, NULL);
        return;
    }
    SGDSPCompander *compander = running(engine, SlotCompander);
    if (compander) {
        SGDSPCompanderSet(compander, timeConstant, gains);
        endConfig(engine);
        return;
    }
    install(engine, SlotCompander, SGDSPCompanderCreate(engine->rate, timeConstant, frequencies, gains));
}

void SGDSPEngineSetBassBoost(SGDSPEngine *engine, bool on, double maxGainDB) {
    if (!on) {
        install(engine, SlotBass, NULL);
        return;
    }
    SGDSPBass *bass = running(engine, SlotBass);
    if (bass) {
        SGDSPBassSet(bass, maxGainDB);
        endConfig(engine);
        return;
    }
    install(engine, SlotBass, SGDSPBassCreate(engine->rate, maxGainDB));
}

void SGDSPEngineSetEqualizer(SGDSPEngine *engine, bool on, const double frequencies[15], const double gains[15]) {
    if (!on) {
        install(engine, SlotEqualizer, NULL);
        return;
    }
    SGBiquad bands[15];
    SGDSPDesignEqualizer(engine->rate, frequencies, gains, bands);
    install(engine, SlotEqualizer, SGDSPEqualizerCreate(bands));
}

void SGDSPEngineSetReverb(SGDSPEngine *engine, bool on, int preset, float amount) {
    install(engine, SlotReverb, on ? SGDSPReverbCreate(engine->rate, preset, amount) : NULL);
}

void SGDSPEngineSetAmbient(SGDSPEngine *engine, bool on, int sound, double levelPercent) {
    if (!on || levelPercent <= 0) {
        install(engine, SlotAmbient, NULL);
        return;
    }
    SGDSPAmbient *ambient = running(engine, SlotAmbient);
    if (ambient) {
        bool same = SGDSPAmbientSet(ambient, sound, levelPercent);
        endConfig(engine);
        if (same) return;
    }
    install(engine, SlotAmbient, SGDSPAmbientCreate(engine->rate, sound, levelPercent));
}

void SGDSPEngineSetStereoWide(SGDSPEngine *engine, bool on, double levelPercent) {
    install(engine, SlotWide, on ? SGDSPWideCreate(engine->rate, levelPercent) : NULL);
}

void SGDSPEngineSetCrossfeed(SGDSPEngine *engine, bool on, int preset) {
    install(engine, SlotCrossfeed, on ? SGDSPCrossfeedCreate(engine->rate, preset) : NULL);
}

void SGDSPEngineSetTube(SGDSPEngine *engine, bool on, double driveDB) {
    install(engine, SlotTube, on ? SGDSPTubeCreate(engine->rate, driveDB) : NULL);
}

#pragma mark - effects that read something

bool SGDSPEngineSetGraphicEq(SGDSPEngine *engine, bool on, const char *nodes, char *error, size_t errorSize) {
    if (!on) {
        install(engine, SlotGraphicEq, NULL);
        return true;
    }
    SGDSPGraphicCurve curve;
    if (!SGDSPParseGraphicEq(nodes, &curve)) {
        install(engine, SlotGraphicEq, NULL);
        copyError(error, errorSize, "Not in AutoEq's GraphicEQ format (\"GraphicEQ: 20 -1.2; 21 -1.1; ...\")");
        return false;
    }
    int taps = 0;
    float *impulse = SGDSPDesignGraphicEq(&curve, engine->rate, &taps);
    SGDSPFreeGraphicEq(&curve);
    const float *responses[1] = {impulse};
    SGDSPConvolver *convolver = impulse ? SGDSPConvolverCreate(responses, 1, (size_t)taps) : NULL;
    free(impulse);
    bool installed = install(engine, SlotGraphicEq, convolver);
    if (!installed) copyError(error, errorSize, kNumericalError);
    else if (!convolver) copyError(error, errorSize, "Not enough memory for the curve");
    return installed && convolver;
}

bool SGDSPEngineSetConvolver(SGDSPEngine *engine, bool on, const char *path, int mode, char *error, size_t errorSize) {
    if (!on) {
        install(engine, SlotConvolver, NULL);
        return true;
    }
    SGDSPImpulse impulse;
    SGDSPImpulseMode kind = mode == 1 ? SGDSPImpulseTrimmed : mode == 2 ? SGDSPImpulseMinimumPhase : SGDSPImpulseOriginal;
    if (!SGDSPReadImpulse(path, engine->rate, kind, &impulse, error, errorSize)) {
        install(engine, SlotConvolver, NULL);
        return false;
    }
    SGDSPConvolver *convolver = SGDSPConvolverCreate((const float *const *)impulse.responses, impulse.paths, impulse.length);
    SGDSPFreeImpulse(&impulse);
    bool installed = install(engine, SlotConvolver, convolver);
    if (!installed) copyError(error, errorSize, kNumericalError);
    else if (!convolver) copyError(error, errorSize, "Not enough memory for the impulse response");
    return installed && convolver;
}

bool SGDSPEngineSetDDC(SGDSPEngine *engine, bool on, const char *text, char *error, size_t errorSize) {
    if (!on) {
        install(engine, SlotDDC, NULL);
        return true;
    }
    SGDSPDDC ddc;
    if (!text || !SGDSPParseDDC(text, &ddc, error, errorSize)) {
        if (!text) copyError(error, errorSize, "The DDC file could not be read");
        install(engine, SlotDDC, NULL);
        return false;
    }
    int count = 0;
    SGBiquad *sections = SGDSPDDCFor(&ddc, engine->rate, &count);
    SGDSPFreeDDC(&ddc);
    SGDSPCascade *cascade = sections ? SGDSPCascadeCreate(sections, count) : NULL;
    bool installed = install(engine, SlotDDC, cascade);
    if (!installed) copyError(error, errorSize, kNumericalError);
    else if (!cascade) copyError(error, errorSize, "Not enough memory for the DDC file");
    return installed && cascade;
}

// A load job owns its script and VM, never the engine. After abandonment only
// the worker may dispose of it, including when the engine has already gone away.
typedef enum { LoadWaiting, LoadComplete, LoadAbandoned } LoadPhase;
typedef struct {
    atomic_int phase;
    char *script;
    double rate;
    uint64_t started;
    bool expired;
    bool slow;
    SGDSPLiveprog *result;
    char error[300];
} LiveprogLoad;
static atomic_bool sg_liveprogLoading;

const char *SGDSPEngineLiveprogError(const SGDSPEngine *engine) {
    int reason = atomic_load_explicit(&sg_liveprogQuarantined, memory_order_acquire);
    if (reason == LiveprogNonFinite) return kNumericalError;
    return (reason || (engine && atomic_load_explicit(&engine->liveprogTripped, memory_order_acquire))) ? kLiveprogRunError : NULL;
}

void SGDSPEngineLiveprogUserChange(SGDSPEngine *engine) {
    Effect retired = {0};
    if (engine) {
        beginConfig(engine);
        if (atomic_exchange_explicit(&engine->liveprogTripped, false, memory_order_acq_rel)) {
            retired = engine->effects[SlotLiveprog];
            engine->effects[SlotLiveprog] = (Effect){0};
            atomic_fetch_and_explicit(&engine->numericalFaults, ~(1u << SlotLiveprog), memory_order_release);
        }
        engine->liveprogOverBudget = 0;
    }
    atomic_store_explicit(&sg_liveprogQuarantined, LiveprogOK, memory_order_release);
    if (engine) endConfig(engine);
    // The cached-tail transition is independent of VM lifetime and quarantine.
    freeEffect(SlotLiveprog, retired);
}

bool SGDSPEngineSetLiveprog(SGDSPEngine *engine, bool on, const char *script, char *error, size_t errorSize) {
    if (!on) {
        install(engine, SlotLiveprog, NULL);
        return true;
    }
    const char *quarantine = SGDSPEngineLiveprogError(engine);
    if (quarantine) {
        install(engine, SlotLiveprog, NULL);
        copyError(error, errorSize, quarantine);
        return false;
    }
    if (atomic_exchange_explicit(&sg_liveprogLoading, true, memory_order_acq_rel)) {
        copyError(error, errorSize, kLiveprogStartError);
        return false;
    }
    LiveprogLoad *job = calloc(1, sizeof *job);
    if (!job || (script && !(job->script = strdup(script)))) {
        free(job);
        atomic_store(&sg_liveprogLoading, false);
        copyError(error, errorSize, "Not enough memory for the script");
        return false;
    }
    job->rate = engine->rate;
    job->started = mach_absolute_time();
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, kLiveprogStartSeconds * NSEC_PER_SEC);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        job->result = SGDSPLiveprogCreate(job->script, job->rate, &job->slow, job->error, sizeof job->error);
        free(job->script);
        // The waiting thread may itself be descheduled at its deadline. A late
        // worker must not publish its VM just because it won that wake-up race.
        job->expired = (mach_absolute_time() - job->started) * sg_nanosPerTick > kLiveprogStartSeconds * 1e9;
        int waiting = LoadWaiting;
        if (!atomic_compare_exchange_strong_explicit(&job->phase, &waiting, LoadComplete,
                                                     memory_order_release, memory_order_relaxed)) {
            SGDSPLiveprogFree(job->result);
            free(job);
        }
        atomic_store_explicit(&sg_liveprogLoading, false, memory_order_release);
        dispatch_semaphore_signal(finished);
    });
    if (dispatch_semaphore_wait(finished, deadline)) {
        int waiting = LoadWaiting;
        if (atomic_compare_exchange_strong_explicit(&job->phase, &waiting, LoadAbandoned,
                                                    memory_order_acq_rel, memory_order_acquire)) {
            copyError(error, errorSize, kLiveprogStartError);
            return false;
        }
    }
    SGDSPLiveprog *liveprog = job->result;
    // Running out of startup work is the same refusal as the deadline: the previous script stays.
    if (job->expired || job->slow) {
        SGDSPLiveprogFree(liveprog);
        free(job);
        copyError(error, errorSize, kLiveprogStartError);
        return false;
    }
    if (!liveprog) copyError(error, errorSize, job->error);
    free(job);
    bool installed = install(engine, SlotLiveprog, liveprog);
    if (!installed) copyError(error, errorSize, SGDSPEngineLiveprogError(engine));
    return liveprog != NULL && installed;
}

#pragma mark - curves

void SGDSPEngineEqualizerCurve(const double bandFrequencies[15], const double gains[15], int count, double *frequencies, double *decibels) {
    if (count <= 0) return;
    SGDSPLogFrequencies(count, frequencies);
    SGBiquad bands[15];
    SGDSPDesignEqualizer(48000, bandFrequencies, gains, bands);
    for (int i = 0; i < count; i++) decibels[i] = SGBiquadGainDB(bands, 15, 48000, frequencies[i]);
}

void SGDSPEngineCompanderCurve(const double bandFrequencies[7], const double gains[7], int count, double *frequencies, double *values) {
    if (count <= 0) return;
    SGDSPLogFrequencies(count, frequencies);
    for (int i = 0; i < count; i++) values[i] = SGDSPSmoothCurve(bandFrequencies, gains, 7, frequencies[i]);
}
