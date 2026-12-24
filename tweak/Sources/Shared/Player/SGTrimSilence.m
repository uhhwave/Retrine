#import <Accelerate/Accelerate.h>
#import <math.h>
#import <stdatomic.h>
#import <stdlib.h>
#import <string.h>
#import "SGTimePitch.h"
#import "SGTrimSilence.h"

static const double kHead = 0.2, kTail = 0.12, kFade = 0.02, kMost = 1, kLeast = 0.1;
static const double kRestAhead = 1, kRestStarved = 10;
static const double kHop = 0.01, kHighPass = 120;
static const float kOverFloor = 8, kUnderSpeech = 22, kSilent = -60, kLoudest = -36;
static const double kHalfLife = 15, kLearn = 3;
static const float kSteady = 2, kTone = 8;
enum {
    kChannels = kSGTimePitchMaxChannels, kSlice = kSGTimePitchMaxFrames,
    kBins = 101, kLevels = 20, kFFTLog2 = 11, kFFT = 1 << kFFTLog2
};

typedef struct { double x1, x2, y1, y2; } Biquad;

struct SGTrimSilence {
    double rate;
    UInt32 channels, hop, fade, mask;
    uint64_t wrote, plays, heard;
    float *ring[kChannels], scratch[kChannels][kSlice], *fadeIn, *fadeOut;
    double b0, b1, b2, a1, a2;
    Biquad pass[kChannels];
    float bins[kBins], keep;
    unsigned learned;
    uint64_t pauseAt;
    unsigned quiet;
    bool clear;
    float levels[kLevels];
    unsigned level;
    bool cutting;
    uint64_t from, to, old;
    UInt32 fading;
    double rest;
    FFTSetup fft;
    float window[kFFT], real[kFFT / 2], imaginary[kFFT / 2], power[kFFT / 2];
    float workReal[kFFT / 2], workImaginary[kFFT / 2];
    atomic_bool on, reset;
    _Atomic float ratio;
    _Atomic uint64_t held, cut;
    atomic_uint cuts, shortPulls;
    float storage[];
};

SGTrimSilence *SGTrimSilenceCreate(double rate, UInt32 channels) {
    if (!(rate >= 8000 && rate <= 384000) || channels < 1 || channels > kChannels) return NULL;
    // At most one second held plus this slice. During a fade the old side also
    // survives the next base pull and the fade, but never another speculative pull.
    UInt32 capacity = 1, fade = (UInt32)(kFade * rate);
    while (capacity < kMost * rate + 2 * kSlice + fade) capacity <<= 1;
    SGTrimSilence *t = calloc(1, sizeof *t + (capacity * channels + 2 * fade) * sizeof(float));
    if (!t) return NULL;
    t->fft = vDSP_create_fftsetup(kFFTLog2, kFFTRadix2);
    if (!t->fft) { free(t); return NULL; }
    t->rate = rate;
    t->channels = channels;
    t->mask = capacity - 1;
    t->hop = (UInt32)(kHop * rate);
    t->fade = fade;
    for (UInt32 c = 0; c < channels; c++) t->ring[c] = t->storage + c * capacity;
    t->fadeIn = t->storage + channels * capacity;
    t->fadeOut = t->fadeIn + fade;
    for (UInt32 i = 0; i < fade; i++) {
        t->fadeIn[i] = (float)sin((i + 0.5) / fade * M_PI_2);
        t->fadeOut[i] = (float)cos((i + 0.5) / fade * M_PI_2);
    }
    double w = 2 * M_PI * kHighPass / rate, alpha = sin(w) / M_SQRT2, a0 = 1 + alpha;
    t->b0 = t->b2 = (1 + cos(w)) / 2 / a0;
    t->b1 = -(1 + cos(w)) / a0;
    t->a1 = -2 * cos(w) / a0;
    t->a2 = (1 - alpha) / a0;
    t->keep = (float)exp2(-kHop / kHalfLife);
    vDSP_hann_window(t->window, kFFT, vDSP_HANN_NORM);
    atomic_store(&t->ratio, 1);
    return t;
}

void SGTrimSilenceFree(SGTrimSilence *t) {
    if (!t) return;
    vDSP_destroy_fftsetup(t->fft);
    free(t);
}

double SGTrimSilenceRate(const SGTrimSilence *t) { return t->rate; }
UInt32 SGTrimSilenceChannels(const SGTrimSilence *t) { return t->channels; }
void SGTrimSilenceSetOn(SGTrimSilence *t, bool on) { atomic_store(&t->on, on); }
bool SGTrimSilenceNeeded(const SGTrimSilence *t) { return atomic_load(&t->on) || atomic_load(&t->held); }
void SGTrimSilenceSetPullRatio(SGTrimSilence *t, double ratio) { atomic_store(&t->ratio, (float)fmax(1, fmin(ratio, 2))); }
double SGTrimSilenceHeld(const SGTrimSilence *t) { return atomic_load(&t->held) / t->rate; }
double SGTrimSilenceCut(const SGTrimSilence *t) { return atomic_load(&t->cut) / t->rate; }
unsigned SGTrimSilenceCuts(const SGTrimSilence *t) { return atomic_load(&t->cuts); }
unsigned SGTrimSilenceShortPulls(const SGTrimSilence *t) { return atomic_load(&t->shortPulls); }

void SGTrimSilenceReset(SGTrimSilence *t) {
    atomic_store(&t->held, 0);
    atomic_store(&t->reset, true);
}

static float levelAt(SGTrimSilence *t, uint64_t at) {
    double sum = 0;
    for (UInt32 c = 0; c < t->channels; c++) {
        Biquad s = t->pass[c];
        for (UInt32 i = 0; i < t->hop; i++) {
            double x = t->ring[c][(at + i) & t->mask];
            double y = t->b0 * x + t->b1 * s.x1 + t->b2 * s.x2 - t->a1 * s.y1 - t->a2 * s.y2;
            s = (Biquad){x, s.x1, y, s.y1};
            sum += y * y;
        }
        t->pass[c] = s;
    }
    return (float)(10 * log10(sum / (t->hop * t->channels) + 1e-12));
}

// Track the show's 5th and 90th percentiles in dB, discounting old levels.
static float threshold(SGTrimSilence *t, float level) {
    float total = 0;
    for (int b = 0; b < kBins; b++) total += t->bins[b] *= t->keep;
    t->bins[(int)fmaxf(0, fminf(level + 100, kBins - 1))] += 1;
    total += 1;
    if (++t->learned < kLearn / kHop) return -INFINITY;
    float under = 0, floor = 0, speech = 0;
    for (int b = 0; b < kBins; b++) {
        if (under < total * 0.05f) floor = b - 100;
        if (under < total * 0.9f) speech = b - 100;
        under += t->bins[b];
    }
    return fmaxf(kSilent, fminf(fminf(floor + kOverFloor, speech - kUnderSpeech), kLoudest));
}

// A moving or tonal bed under speech is not room noise.
static bool isClear(SGTrimSilence *t, uint64_t end) {
    float most, mean, square;
    vDSP_maxv(t->levels, 1, &most, kLevels);
    if (most < kSilent) return true;
    vDSP_meanv(t->levels, 1, &mean, kLevels);
    vDSP_measqv(t->levels, 1, &square, kLevels);
    if (square - mean * mean > kSteady * kSteady) return false;
    vDSP_vclr(t->power, 1, kFFT / 2);
    DSPSplitComplex split = {t->real, t->imaginary}, work = {t->workReal, t->workImaginary};
    UInt32 span = kLevels * t->hop;
    for (UInt32 offset = 0; offset + kFFT <= span; offset += kFFT / 2) {
        uint64_t at = end - span + offset;
        for (UInt32 c = 0; c < t->channels; c++) {
            for (UInt32 i = 0; i < kFFT / 2; i++) {
                split.realp[i] = t->ring[c][(at + 2 * i) & t->mask] * t->window[2 * i];
                split.imagp[i] = t->ring[c][(at + 2 * i + 1) & t->mask] * t->window[2 * i + 1];
            }
            vDSP_fft_zript(t->fft, &split, 1, &work, kFFTLog2, kFFTDirection_Forward);
            vDSP_zvmags(&split, 1, split.realp, 1, kFFT / 2);
            vDSP_vadd(split.realp, 1, t->power, 1, t->power, 1, kFFT / 2);
        }
    }
    int first = (int)(200 * kFFT / t->rate), last = (int)MIN(5000 * kFFT / t->rate, kFFT / 2 - 11);
    for (int b = MAX(first, 11); b < last; b++) {
        float around = 0;
        for (int d = 4; d <= 10; d++) around += t->power[b - d] + t->power[b + d];
        if (t->power[b] > kTone * around / 14) return false;
    }
    return true;
}

static void planCut(SGTrimSilence *t, uint64_t to) {
    uint64_t from = MAX(t->plays, t->pauseAt + (uint64_t)(kHead * t->rate));
    if (t->cutting || t->fading || to < from + (uint64_t)(kLeast * t->rate)) return;
    t->cutting = true;
    t->from = from;
    t->to = to;
}

static void readLevels(SGTrimSilence *t) {
    uint64_t tail = (uint64_t)(kTail * t->rate);
    for (; t->heard + t->hop <= t->wrote; t->heard += t->hop) {
        float level = levelAt(t, t->heard), under = threshold(t, level);
        t->levels[t->level++ % kLevels] = level;
        if (level >= under) {
            if (t->clear) planCut(t, t->heard - tail);
            t->quiet = 0;
            t->clear = false;
            continue;
        }
        if (!t->quiet++) t->pauseAt = t->heard;
        if (t->quiet < kLevels) continue;
        uint64_t end = t->heard + t->hop;
        if (!t->clear && t->quiet % 5 == 0) t->clear = isClear(t, end);
        if (t->clear && !t->cutting && end >= t->plays + (uint64_t)(kMost * t->rate)) {
            t->clear = isClear(t, end);
            if (t->clear) planCut(t, end - tail);
        }
    }
}

static OSStatus pull(SGTrimSilence *t, UInt32 frames, SGTrimSource source, void *context, bool extra) {
    struct { AudioBufferList list; AudioBuffer more; } into;
    into.list.mNumberBuffers = t->channels;
    for (UInt32 c = 0; c < t->channels; c++)
        into.list.mBuffers[c] = (AudioBuffer){1, frames * sizeof(float), t->scratch[c]};
    UInt32 got = frames;
    OSStatus status = source(context, frames, &into.list, &got);
    if (status != noErr) got = 0;
    if (got < frames) {
        atomic_fetch_add(&t->shortPulls, 1);
        t->rest = (extra ? kRestAhead : kRestStarved) * t->rate;
    }
    for (UInt32 c = 0; c < t->channels; c++) {
        UInt32 at = t->wrote & t->mask, first = MIN(got, t->mask + 1 - at);
        memcpy(t->ring[c] + at, t->scratch[c], first * sizeof(float));
        memcpy(t->ring[c], t->scratch[c] + first, (got - first) * sizeof(float));
    }
    t->wrote += got;
    return status;
}

static UInt32 step(SGTrimSilence *t, UInt32 frames, float *const *out, SGTrimSource source, void *context, OSStatus *status) {
    uint64_t held = t->wrote - t->plays;
    bool on = atomic_load(&t->on);
    UInt32 base = frames, extra = 0;
    if (!on) {
        base = held < frames ? frames - (UInt32)held : 0;
        t->cutting = t->clear = false;
        t->quiet = 0;
    } else if (t->rest > 0) {
        t->rest -= frames;
    } else if (t->clear && !t->cutting && !t->fading && held < (uint64_t)(kMost * t->rate)) {
        UInt32 reserve = (UInt32)(kMost * t->rate) - (UInt32)held;
        extra = MIN(reserve, (UInt32)(frames * (atomic_load(&t->ratio) - 1)));
    }
    // An unavailable lookahead must never lose this slice's primary pull.
    if (base) *status = pull(t, base, source, context, false);
    if (extra && t->rest <= 0) pull(t, extra, source, context, true);
    if (on) readLevels(t);
    else t->heard = t->wrote;

    UInt32 done = 0;
    while (done < frames && t->plays < t->wrote) {
        if (t->cutting && t->plays == t->from) {
            t->cutting = false;
            if (t->wrote - t->to >= frames - done) {
                t->old = t->plays;
                t->plays = t->to;
                t->fading = t->fade;
                atomic_fetch_add(&t->cut, t->to - t->from);
                atomic_fetch_add(&t->cuts, 1);
            }
        }
        UInt32 at = t->plays & t->mask;
        UInt32 count = (UInt32)MIN(MIN(frames - done, t->wrote - t->plays), t->mask + 1 - at);
        if (t->cutting) count = (UInt32)MIN(count, t->from - t->plays);
        if (t->fading) {
            count = MIN(count, t->fading);
            UInt32 i0 = t->fade - t->fading;
            for (UInt32 c = 0; c < t->channels; c++) {
                for (UInt32 i = 0; i < count; i++)
                    out[c][done + i] = t->ring[c][(t->old + i) & t->mask] * t->fadeOut[i0 + i] + t->ring[c][at + i] * t->fadeIn[i0 + i];
            }
            t->old += count;
            t->fading -= count;
        } else {
            for (UInt32 c = 0; c < t->channels; c++) memcpy(out[c] + done, t->ring[c] + at, count * sizeof(float));
        }
        t->plays += count;
        done += count;
    }
    for (UInt32 c = 0; c < t->channels; c++) memset(out[c] + done, 0, (frames - done) * sizeof(float));
    return done;
}

OSStatus SGTrimSilencePull(SGTrimSilence *t, UInt32 frames, AudioBufferList *data, UInt32 *sounding, SGTrimSource source, void *context) {
    bool fits = data->mNumberBuffers == t->channels;
    for (UInt32 c = 0; fits && c < t->channels; c++)
        fits = data->mBuffers[c].mData && data->mBuffers[c].mDataByteSize / sizeof(float) >= frames;
    if (!fits) return source(context, frames, data, sounding);
    if (atomic_exchange(&t->reset, false)) {
        t->wrote = t->plays = t->heard = 0;
        t->quiet = t->learned = t->fading = 0;
        t->clear = t->cutting = false;
        t->rest = 0;
        memset(t->bins, 0, sizeof t->bins);
        memset(t->pass, 0, sizeof t->pass);
    }
    UInt32 done = 0;
    OSStatus status = noErr;
    for (UInt32 at = 0; at < frames; at += kSlice) {
        UInt32 count = MIN(kSlice, frames - at);
        float *out[kChannels];
        for (UInt32 c = 0; c < t->channels; c++) out[c] = (float *)data->mBuffers[c].mData + at;
        if (done == at) done += step(t, count, out, source, context, &status);
        else for (UInt32 c = 0; c < t->channels; c++) memset(out[c], 0, count * sizeof(float));
    }
    atomic_store(&t->held, t->wrote - t->plays);
    if (sounding) *sounding = done;
    return done ? noErr : status;
}
