#import <mach/mach_time.h>
#import <os/lock.h>
#import "../harness-fail.h"
#import "Shared/Player/SGTrimSilence.h"

extern bool sg_rendering;
extern unsigned sg_forbidden;
static uint32_t seed;
static double unit(void) { return (seed = seed * 1664525 + 1013904223) / 4294967296.0; }
static double noise(void) { return unit() + unit() + unit() + unit() - 2; }
static double gainOf(double db) { return pow(10, db / 20); }

typedef struct {
    double rate;
    size_t frames;
    float *sound[2], *speech;
} Show;
typedef enum { Room, Hum, Pad, Piano, Drums } Bed;

static Show makeShow(double rate, double seconds, double floorDB, Bed bed, double bedDB) {
    Show show = {rate, (size_t)(seconds * rate)};
    for (int c = 0; c < 2; c++) show.sound[c] = calloc(show.frames, sizeof(float));
    show.speech = calloc(show.frames, sizeof(float));
    HARNESS_CHECK(show.sound[0] && show.sound[1] && show.speech);
    static const double pauses[] = {0.3, 0.5, 0.8, 1.2, 0.4, 2, 0.6, 3.5, 0.9, 0.25};
    seed = 7;
    size_t at = (size_t)(0.2 * rate);
    for (int sentence = 0; at < show.frames; sentence++) {
        int syllables = 8 + (int)(unit() * 14);
        for (int s = 0; s < syllables && at < show.frames; s++) {
            size_t length = (size_t)((0.09 + 0.16 * unit()) * rate);
            double pitch = 95 + 60 * unit(), loud = gainOf(-14 - 8 * unit()), formant = 400 + 1500 * unit();
            bool hiss = unit() < 0.2;
            for (int h = 1; !hiss && h * pitch < 4000; h++) {
                double gain = exp(-pow((h * pitch - formant) / 700, 2)) * 0.5 + (h < 4 ? 0.15 : 0);
                for (size_t i = 0; i < length && at + i < show.frames; i++)
                    show.speech[at + i] += gain * sin(2 * M_PI * h * pitch * i / rate);
            }
            for (size_t i = 0; i < length && at + i < show.frames; i++)
                show.speech[at + i] = loud * sin(M_PI * i / length) * (hiss ? noise() * 0.3 : show.speech[at + i]);
            at += length;
            if (unit() < 0.4) at += (size_t)((0.04 + 0.07 * unit()) * rate);
        }
        at += (size_t)(pauses[sentence % 10] * rate);
    }
    double level = gainOf(floorDB) / 0.58, loud = gainOf(bedDB), low[2] = {0};
    for (size_t i = 0; i < show.frames; i++) {
        double t = i / rate, music = 0;
        if (bed == Hum) music = loud * (sin(2 * M_PI * 50 * t) + 0.3 * sin(2 * M_PI * 100 * t));
        if (bed == Pad) for (int n = 0; n < 4; n++) music += loud * 0.7 * sin(2 * M_PI * (double[]){220, 277.18, 329.63, 440}[n] * t);
        if (bed == Piano) {
            double u = fmod(t, 0.4);
            music = loud * 3 * exp(-6 * u) * sin(2 * M_PI * 261.63 * pow(2, ((int)(t / 0.4) * 7 % 12) / 12.0) * u);
        }
        for (int c = 0; c < 2; c++) {
            low[c] += 0.3 * (noise() - low[c]);
            double drums = bed == Drums ? loud * 5 * exp(-30 * fmod(t, 0.25)) * noise() : 0;
            show.sound[c][i] = show.speech[i] * (c ? 0.9f : 1) + (float)(level * 1.5 * low[c] + music + drums);
        }
    }
    return show;
}

static void freeShow(Show show) {
    free(show.sound[0]);
    free(show.sound[1]);
    free(show.speech);
}

typedef struct {
    Show show;
    size_t at;
    double queued, refill;
    bool failAhead;
    size_t available;
    unsigned failures;
} Source;

static OSStatus pull(void *context, UInt32 frames, AudioBufferList *data, UInt32 *sounding) {
    Source *s = context;
    if (s->failAhead && s->at + frames > s->available) {
        s->failures++;
        return -1;
    }
    UInt32 got = (UInt32)MIN(frames, s->show.frames - s->at);
    if (s->refill) got = MIN(got, (UInt32)s->queued);
    s->queued -= got;
    for (UInt32 b = 0; b < data->mNumberBuffers; b++)
        memcpy(data->mBuffers[b].mData, s->show.sound[b] + s->at, got * sizeof(float));
    s->at += got;
    *sounding = got;
    return noErr;
}

static UInt32 bufferSize(size_t index, int pattern) {
    static const UInt32 odd[] = {470, 471, 512, 1024, 256, 941};
    return pattern == 0 ? 1024 : pattern == 1 ? 4096 : pattern == 2 ? odd[index % 6] : 9001;
}

typedef struct { float *out[2]; size_t frames; } Run;
typedef enum { Off, Unity, On, Drain, Seek, AheadFailure } Mode;

static Run play(Show show, SGTrimSilence *trim, int pattern, Mode mode, double refill, unsigned channels) {
    Source s = {show, 0, show.rate, refill, mode == AheadFailure, 0, 0};
    Run run = {0};
    for (int c = 0; c < 2; c++) run.out[c] = calloc(show.frames + 9001, sizeof(float));
    HARNESS_CHECK(run.out[0] && run.out[1]);
    SGTrimSilenceSetOn(trim, mode != Off);
    SGTrimSilenceSetPullRatio(trim, mode == Unity ? 1 : 2);
    unsigned unmapped = 0;
    sg_forbidden = 0;
    mach_timebase_info_data_t timebase;
    mach_timebase_info(&timebase);
    double micros = 0;
    NSMutableArray<NSNumber *> *times = [NSMutableArray array];
    for (size_t n = 0; s.at < show.frames; n++) {
        HARNESS_CHECK(run.frames < show.frames);
        if (mode == Seek && n == 1000) {
            s.at = 80 * show.rate;
            SGTrimSilenceReset(trim);
            HARNESS_CHECK(SGTrimSilenceHeld(trim) == 0);
        }
        if (mode == Drain && run.frames >= 30 * show.rate) SGTrimSilenceSetOn(trim, false);
        UInt32 frames = bufferSize(n, pattern), sounding = 0;
        struct { AudioBufferList list; AudioBuffer more; } data = {
            {channels, {{1, frames * 4, run.out[0] + run.frames}}}, {1, frames * 4, run.out[1] + run.frames}};
        size_t before = s.at;
        s.available = before + frames;
        if (refill) s.queued = MIN(s.queued + frames * refill, show.rate);
        sg_rendering = true;
        uint64_t start = mach_absolute_time();
        OSStatus status = SGTrimSilenceNeeded(trim) ? SGTrimSilencePull(trim, frames, &data.list, &sounding, pull, &s)
                                                     : pull(&s, frames, &data.list, &sounding);
        double elapsed = (mach_absolute_time() - start) * (double)timebase.numer / timebase.denom / 1e3;
        sg_rendering = false;
        micros += elapsed;
        [times addObject:@(elapsed)];
        HARNESS_CHECK(!status && (s.at == show.frames || sounding == frames));
        HARNESS_CHECK(s.at - before <= 2 * frames);
        run.frames += sounding;
        size_t playing = s.at - (size_t)llround(SGTrimSilenceHeld(trim) * show.rate);
        HARNESS_CHECK(playing <= show.frames);
        if (sounding == frames && playing && run.out[0][run.frames - 1] != show.sound[0][playing - 1]) unmapped++;
        if (mode == Seek && n == 1000)
            HARNESS_CHECK(!memcmp(run.out[0] + n * 1024, show.sound[0] + (size_t)(80 * show.rate), 4096));
    }
    HARNESS_CHECK(!sg_forbidden && unmapped <= SGTrimSilenceCuts(trim));
    if (mode == On && pattern < 2 && !refill) {
        double rare = [times sortedArrayUsingSelector:@selector(compare:)][times.count - 1 - times.count / 1000].doubleValue;
        printf("%.0f Hz, %u frames: mean %.1f us, p99.9 %.1f us\n", show.rate, bufferSize(0, pattern), micros / times.count, rare);
    }
    if (mode == AheadFailure) HARNESS_CHECK(s.failures > 0);
    if (mode == Off || mode == Unity || mode == AheadFailure)
        for (int c = 0; c < 2; c++) HARNESS_CHECK(!memcmp(run.out[c], show.sound[c], show.frames * 4));
    if (mode == Drain) {
        HARNESS_CHECK(SGTrimSilenceCuts(trim) > 3 && !SGTrimSilenceNeeded(trim));
        size_t last = (size_t)(10 * show.rate);
        HARNESS_CHECK(run.frames >= last && !memcmp(run.out[0] + run.frames - last, show.sound[0] + show.frames - last, last * 4));
    }
    return run;
}

static double bend(const float *x, size_t count) {
    double most = 0;
    for (size_t i = 1; i + 1 < count; i++) most = MAX(most, fabs(x[i - 1] - 2.0 * x[i] + x[i + 1]));
    return most;
}

static void verifyCuts(Run run, Show show, double reported) {
    size_t in = 0, fade = (size_t)(0.02 * show.rate), cut = 0;
    for (size_t i = 0; i < run.frames && in < show.frames; i++, in++) {
        if (run.out[0][i] == show.sound[0][in]) continue;
        size_t to = in + 1, most = MIN(show.frames - fade - 8, in + (size_t)(1.5 * show.rate));
        HARNESS_CHECK(i >= 4 && i + fade + 8 <= run.frames);
        while (to < most && memcmp(run.out[0] + i + fade, show.sound[0] + to + fade, 8 * sizeof(float))) to++;
        HARNESS_CHECK(to < most);
        cut += to - in;
        for (size_t j = in; j < to; j++) HARNESS_CHECK(show.speech[j] == 0);
        for (size_t j = 0; j < fade; j++) {
            double phase = M_PI_2 * (j + 0.5) / fade;
            double expected = show.sound[0][in + j] * cos(phase) + show.sound[0][to + j] * sin(phase);
            HARNESS_CHECK(fabs(run.out[0][i + j] - expected) < 1e-7);
        }
        size_t before = in, after = to;
        while (before && !show.speech[before - 1]) before--;
        while (after < show.frames && !show.speech[after]) after++;
        HARNESS_CHECK((in - before + after - to) / show.rate >= 0.3);
        double plain = bend(show.sound[0] + in, MIN((size_t)(0.15 * show.rate), to - in));
        HARNESS_CHECK(!plain || bend(run.out[0] + i - 4, fade + 8) < 1.5 * plain);
        i += fade - 1;
        in = to + fade - 1;
    }
    HARNESS_CHECK(fabs(cut / show.rate - reported) < 1e-6 * reported + 1e-9);
}

static void exercise(Show show, int pattern, Mode mode, double refill, bool music, bool expectCut, unsigned channels) {
    SGTrimSilence *trim = SGTrimSilenceCreate(show.rate, channels);
    HARNESS_CHECK(trim);
    Run run = play(show, trim, pattern, mode, refill, channels);
    double cut = SGTrimSilenceCut(trim);
    if (mode == On && !refill && channels == 2) verifyCuts(run, show, cut);
    if (expectCut) HARNESS_CHECK(cut > 5);
    if (music || mode == Off || mode == Unity) HARNESS_CHECK(cut == 0);
    if (refill) printf("refill %.2fx: %u short pulls, no starvation\n", refill, SGTrimSilenceShortPulls(trim));
    free(run.out[0]);
    free(run.out[1]);
    SGTrimSilenceFree(trim);
}

int main(void) {
    @autoreleasepool {
        os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
        sg_rendering = true;
        void *volatile control = malloc(10);
        free(control);
        os_unfair_lock_lock(&lock);
        os_unfair_lock_unlock(&lock);
        sg_rendering = false;
        HARNESS_CHECK(sg_forbidden == 3);
        for (unsigned i = 0; i < 4; i++) {
            double rate = (double[]){22050, 24000, 56000, 120000}[i];
            Show show = makeShow(rate, 120, -62, Room, 0);
            exercise(show, 1, On, 0, false, true, 2);
            freeShow(show);
        }
        for (int r = 0; r < 2; r++) {
            double rate = r ? 48000 : 44100;
            Show speech = makeShow(rate, 180, -62, Room, 0);
            for (int pattern = 0; pattern < 4; pattern++) {
                exercise(speech, pattern, On, 0, false, true, 2);
                for (Mode mode = Off; mode <= Drain; mode++) if (mode != On)
                    exercise(speech, pattern, mode, 0, false, false, 2);
            }
            exercise(speech, 0, Seek, 0, false, true, 2);
            exercise(speech, 0, AheadFailure, 0, false, false, 2);
            for (int q = 0; q < 3; q++) exercise(speech, 0, On, (double[]){2.4, 1.2, 1.02}[q], false, false, 2);
            freeShow(speech);
            for (int n = 0; n < 5; n++) {
                double floor = (double[]){-200, -75, -48, -58, -36}[n];
                Show show = makeShow(rate, 180, floor, n == 3 ? Hum : Room, -45);
                exercise(show, 0, On, 0, false, floor < -36, 2);
                freeShow(show);
            }
            for (Bed bed = Pad; bed <= Drums; bed++) for (double level = -50; level <= -30; level += 10) {
                Show show = makeShow(rate, 180, -70, bed, level);
                exercise(show, 0, On, 0, true, false, 2);
                freeShow(show);
            }
            Show edge = makeShow(r ? 384000 : 8000, 12, -75, Room, 0);
            exercise(edge, 3, On, 0, false, false, 1);
            freeShow(edge);
        }
        puts("PASS trim silence DSP, music beds, draining, seek, queue and render calls");
    }
    return 0;
}
