#import <UIKit/UIKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import "Headers/SPTPlayer.h"
#import "SGTrimSilence.h"
#import "Shared/Sing/SGSingStage.h"
#import "../harness-fail.h"

static double sg_now = 1000;
static double sampleRate = 44100;
static size_t cursor;
static float *samples;
static size_t capacity;
static BOOL markers;
static BOOL nativeConnection;
static dispatch_semaphore_t publishing, discarded;
static size_t renderStart;
static void waitFor(dispatch_semaphore_t step) {
    HARNESS_CHECK(dispatch_semaphore_wait(step, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
}
static double fixtureHeld(const SGTrimSilence *trim) {
    double held = SGTrimSilenceHeld(trim);
    if (publishing && cursor > renderStart) {
        dispatch_semaphore_signal(publishing);
        waitFor(discarded);
    }
    return held;
}
static float marker(AudioUnit source, size_t i) {
    float sign = source == (AudioUnit)3 ? -1 : 1;
    return sign * (i < 4 * 44100 ? (i % 2 ? 0.1f : -0.1f) : (float)(i + 1) * 1e-10f);
}

static OSStatus describeComponent(AudioComponent component, AudioComponentDescription *description) {
    *description = (AudioComponentDescription){kAudioUnitType_Output, kAudioUnitSubType_RemoteIO};
    return noErr;
}
static OSStatus getProperty(AudioUnit unit, AudioUnitPropertyID property, AudioUnitScope scope, AudioUnitElement element, void *data, UInt32 *size) {
    if (property != kAudioUnitProperty_StreamFormat) return kAudioUnitErr_InvalidProperty;
    *(AudioStreamBasicDescription *)data = (AudioStreamBasicDescription){sampleRate, kAudioFormatLinearPCM,
        kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32};
    if (nativeConnection && unit == (AudioUnit)2) ((AudioStreamBasicDescription *)data)->mChannelsPerFrame = 1;
    return noErr;
}
static OSStatus fixtureSet(AudioUnit unit, AudioUnitPropertyID property, AudioUnitScope scope, AudioUnitElement element, const void *data, UInt32 size) {
    return noErr;
}
static OSStatus render(AudioUnit unit, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time, UInt32 bus, UInt32 frames, AudioBufferList *data) {
    if (cursor + frames > capacity) return kAudio_ParamError;
    for (UInt32 b = 0; b < data->mNumberBuffers; b++) {
        if (markers) for (UInt32 i = 0; i < frames; i++) ((float *)data->mBuffers[b].mData)[i] = marker(unit, cursor + i);
        else memcpy(data->mBuffers[b].mData, samples + cursor, frames * sizeof(float));
    }
    cursor += frames;
    return noErr;
}
#define CFAbsoluteTimeGetCurrent() sg_now
#define clock_gettime_nsec_np(clock) ((uint64_t)(sg_now * NSEC_PER_SEC))
#define AudioComponentInstanceGetComponent(unit) ((AudioComponent)(unit))
#define AudioComponentGetDescription describeComponent
#define AudioUnitGetProperty getProperty
#define AudioUnitRender render
#define SGTrimSilenceHeld fixtureHeld
#import "SpeedPitch.m"
#undef SGTrimSilenceHeld
#import "Shared/Player/TrimSilence.m"
#undef AudioUnitRender
#undef CFAbsoluteTimeGetCurrent

static BOOL remote;
static BOOL trimEnabled, sing, lossless;
BOOL SGHidden(NSString *key) { return trimEnabled; }
BOOL SGSingRuns(void) { return sing; }
BOOL SGLosslessPlaying(void) { return lossless; }
NSString *SGURIString(id value) { return [value description]; }
NSString *SGL(NSString *key, NSString *english) { return english; }
SGModRow *SGOptionRow(NSString *title, NSString *subtitle, NSString *key) { return nil; }
SGModRow *SGStatRow(NSString *title, NSString *(^value)(void)) { return nil; }
SGModRow *SGSearchIdentified(SGModRow *row, NSString *identifier) { return row; }
BOOL SGPlayerPlaybackIsRemote(void) { return remote; }
NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"fixture.location";
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
void SGSpeedPitchSongValuesChanged(NSString *control) {}
BOOL SGEnabled(NSString *key) { return NO; }
void SGSetEnabled(NSString *key, BOOL on) {}
BOOL SGJailbroken(void) { return NO; }
BOOL SGRebindImport(const char *name, void *fn, void **orig) { return NO; }
BOOL SGHookFunctionsInline(SGInlineHook *h, size_t n) { return NO; }
BOOL SGHookFunctionInline(SGInlineHook *h) { return NO; }
void *SGInlineHookOriginal(const SGInlineHook *h) { return NULL; }
BOOL SGCalledFromMainExecutable(void *pc) { return NO; }
void SGRequireClasses(NSArray *classes) {}

static NSString *uri = @"spotify:episode:test";
@implementation SPTPlayerTrack
- (id)URI { return uri; }
@end

@interface SPTPlayerState ()
@property (nonatomic) double asOf, speed;
@property (nonatomic) BOOL paused;
@property (nonatomic, strong) NSDate *stamp;
@end
static SPTPlayerTrack *track;
@implementation SPTPlayerState
- (SPTPlayerTrack *)track { return track; }
- (BOOL)isPaused { return self.paused; }
- (BOOL)isPlaying { return YES; }
- (BOOL)isLoading { return NO; }
- (BOOL)isBuffering { return self.speed == 0; }
- (NSDate *)timestamp { return self.stamp; }
- (double)playbackSpeed { return self.paused ? 0 : self.speed; }
- (double)positionAsOfTimestamp { return self.asOf; }
- (double)position { return self.positionAsOfTimestamp + (sg_now - self.stamp.timeIntervalSinceReferenceDate) * self.playbackSpeed; }
@end
@interface SPTEsperantoPlayer : NSObject
@end
@implementation SPTEsperantoPlayer
- (id)seekTo:(double)position relative:(long long)relative options:(id)options creatorTimestampPositionMs:(double)creator { return nil; }
- (id)skipToNextTrackWithOptions:(id)options track:(id)track loggingParams:(id)params { return nil; }
- (id)skipToPreviousTrackWithOptions:(id)options track:(id)track loggingParams:(id)params { return nil; }
- (id)stop { return nil; }
@end

static SPTPlayerState *snapshot;
SPTPlayerState *SGPlayerState(void) { return snapshot; }
static SGSpeedObserver *observer;
static double own, startPosition, previousSpeed;
static size_t firstFrame, transition;
static double mediaAt(size_t frame) {
    size_t before = MIN(frame, transition);
    return startPosition + ((before - firstFrame) * previousSpeed + (frame - before) * own) / sampleRate;
}
static void reportAt(double position, BOOL paused) {
    snapshot = [SPTPlayerState new];
    snapshot.asOf = position;
    snapshot.speed = own;
    snapshot.paused = paused;
    snapshot.stamp = [NSDate dateWithTimeIntervalSinceReferenceDate:sg_now];
}

static void anchor(double position) {
    firstFrame = transition = cursor;
    startPosition = position;
    reportAt(position, NO);
    [observer playerStateDidReport:snapshot];
    HARNESS_CHECK(fabs(snapshot.position - position) < 0.002);
}

static void seek(double position) {
    [[SPTEsperantoPlayer new] seekTo:position relative:0 options:nil creatorTimestampPositionMs:0];
    sg_now += 0.05;
    anchor(position);
}

static float *renderFrames(UInt32 frames, BOOL stopped) {
    static float left[8192], right[8192];
    HARNESS_CHECK(frames && frames <= 8192);
    struct { AudioBufferList list; AudioBuffer more; } data = {{2, {{1, frames * 4, left}}}, {1, frames * 4, right}};
    AudioUnitRenderActionFlags flags = 0;
    Output *output = music();
    sg_now += frames / (sampleRate * SGPlayerSpeed());
    HARNESS_CHECK(SGPlayerBeginProcessing(atomic_load(&output->unit)));
    OSStatus status = pullChain(output, atomic_load(&output->source), NULL, frames, &data.list, &flags, atomic_load(&sg_workMask));
    SGPlayerEndProcessing();
    HARNESS_CHECK(!status && !!(flags & kAudioUnitRenderAction_OutputIsSilence) == stopped);
    return left;
}

static void playFor(double seconds) {
    double worst = 0;
    for (double end = sg_now + seconds; sg_now < end;) {
        renderFrames((UInt32)(1024 * SGPlayerSpeed()), NO);
        size_t playing = cursor - (sg_trim ? (size_t)llround(SGTrimSilenceHeld(sg_trim) * sampleRate) : 0);
        HARNESS_CHECK(playing > firstFrame && playing <= capacity);
        double truth = mediaAt(playing);
        worst = MAX(worst, fabs(snapshot.position - truth));
    }
    if (worst > 0.002) HARNESS_FAIL(@"%.1fs: %.4fs clock error at %.2fx / %.2fx native", seconds, worst, SGPlayerSpeed(), own);
}

static void quiet(double seconds) {
    double position = snapshot.position;
    for (double end = sg_now + seconds; sg_now < end; sg_now += 0.1)
        HARNESS_CHECK(fabs(snapshot.position - position) < 0.002);
}

static void location(BOOL away) {
    remote = away;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerPlaybackLocationDidChangeNotification object:nil];
}

static void testEligibility(void) {
    SGTrimSilenceObserver *speech = [SGTrimSilenceObserver new];
    own = 1;
    reportAt(0, NO);
    [speech playerStateDidChange:snapshot];
    HARNESS_CHECK(!(atomic_load(&sg_workMask) & kWorkTrim));
    trimEnabled = YES;
    [speech playerStateDidChange:snapshot];
    HARNESS_CHECK(atomic_load(&sg_workMask) & kWorkTrim);
    sing = YES;
    [speech playerStateDidChange:snapshot];
    HARNESS_CHECK(!(atomic_load(&sg_workMask) & kWorkTrim));
    sing = NO;
    lossless = YES;
    [speech playerStateDidChange:snapshot];
    HARNESS_CHECK(!(atomic_load(&sg_workMask) & kWorkTrim));
    lossless = NO;
    uri = @"spotify:chapter:book";
    [speech playerStateDidChange:snapshot];
    HARNESS_CHECK(atomic_load(&sg_workMask) & kWorkTrim);
    snapshot.speed = 0;
    [speech playerStateDidReport:snapshot];
    snapshot.speed = 1;
    [speech playerStateDidChange:snapshot];
    HARNESS_CHECK(!(atomic_load(&sg_workMask) & kWorkTrim));
    uri = @"spotify:episode:another";
    [speech playerStateDidChange:snapshot];
    HARNESS_CHECK(atomic_load(&sg_workMask) & kWorkTrim);
    uri = @"spotify:track:music";
    [speech playerStateDidChange:snapshot];
    HARNESS_CHECK(!(atomic_load(&sg_workMask) & (kWorkTrim | kWorkClock)));
    uri = @"spotify:episode:test";
}

static void test(double ours, double native) {
    own = native;
    cursor = 0;
    sg_now += 100;
    seek(100);
    HARNESS_CHECK(SGPlayerSetTrimsSilence(YES, YES));
    HARNESS_CHECK(SGTrySetPlayerSpeed(ours));
    double before = SGPlayerTrimTimeSaved();
    playFor(60);
    double saved = SGPlayerTrimTimeSaved() - before;
    printf("%.2fx / %.2fx native: %.2f s saved in a minute\n", ours, own, saved);
    HARNESS_CHECK(ours == 2 ? saved == 0 : saved > 3 / ours);
    double place = snapshot.position;
    reportAt(startPosition + (cursor - firstFrame) / sampleRate * own, YES);
    HARNESS_CHECK(fabs(snapshot.position - place) < 0.002);
    quiet(10);
    reportAt(startPosition + (cursor - firstFrame) / sampleRate * own, NO);
    quiet(5);
    playFor(20);
    seek(900);
    playFor(30);
    transition = cursor;
    previousSpeed = own;
    own *= 1.2;
    reportAt(mediaAt(cursor), NO);
    [observer playerStateDidReport:snapshot];
    playFor(30);
    SGPlayerSetTrimsSilence(NO, NO);
    playFor(30);
    HARNESS_CHECK(SGPlayerSetTrimsSilence(YES, NO));
    playFor(30);
    location(YES);
    SGPlayerSetTrimsSilence(NO, YES);
    reportAt(2000, NO);
    HARNESS_CHECK(snapshot.playbackSpeed == own);
    sg_now += 30;
    double back = 2000 + 30 * own;
    HARNESS_CHECK(fabs(snapshot.position - back) < 0.002);
    reportAt(back, NO);
    sg_now += 0.25;
    location(NO);
    firstFrame = transition = cursor;
    startPosition = back + 0.25 * own * ours;
    HARNESS_CHECK(SGPlayerSetTrimsSilence(YES, YES));
    playFor(20);
    SGPlayerSetTrimsSilence(NO, YES);
    HARNESS_CHECK(SGTrySetPlayerSpeed(1));
}

static void testStall(double late) {
    cursor = 0;
    own = 1;
    seek(100);
    HARNESS_CHECK(SGPlayerSetTrimsSilence(YES, YES));
    playFor(30);
    [[SPTEsperantoPlayer new] seekTo:900 relative:0 options:nil creatorTimestampPositionMs:0];
    sg_now += 0.05;
    reportAt(900, NO);
    SPTPlayerState *buffering = snapshot;
    buffering.speed = 0;
    sg_now += 0.3;
    reportAt(900 - late, NO);
    sg_now += late;
    [observer playerStateDidReport:buffering];
    [observer playerStateDidReport:snapshot];
    firstFrame = transition = cursor;
    startPosition = 900;
    playFor(60);
    SGPlayerSetTrimsSilence(NO, NO);
    playFor(5);
    double place = snapshot.position;
    reportAt(place, NO);
    snapshot.speed = 0;
    [observer playerStateDidReport:snapshot];
    quiet(3);
    HARNESS_CHECK(fabs(snapshot.position - place) < 0.002);
}

static void reconnect(AudioUnit source) {
    AudioUnitConnection c = {source, 0, 0};
    HARNESS_CHECK(setProperty((AudioUnit)1, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &c, sizeof c) == noErr);
}

static size_t prime(double speed) {
    markers = YES;
    static unsigned episode;
    uri = [NSString stringWithFormat:@"spotify:episode:markers%u", ++episode];
    own = 1;
    sg_now += 100;
    cursor = 0;
    seek(100);
    HARNESS_CHECK(SGTrySetPlayerSpeed(speed));
    [[SGTrimSilenceObserver new] playerStateDidChange:snapshot];
    size_t heard = 0;
    UInt32 slice = (UInt32)(1024 * speed);
    while (cursor - heard < 4096 && heard < 6 * sampleRate) {
        renderFrames(slice, NO);
        heard += slice;
    }
    HARNESS_CHECK(cursor - heard == 4096);
    HARNESS_CHECK(fabs(snapshot.position - (100 + heard / sampleRate)) < 0.002);
    return heard;
}

static void testVoice(void) {
    HARNESS_CHECK(SGTrySetPlayerSpeed(1));
    size_t start = prime(1);
    SGPlayerSetOutputControl(NO, 0, 0, 100);
    HARNESS_CHECK(SGPlayerSetTrimsSilence(NO, NO));
    enum { frames = 2048 };
    float words[3 * frames], left[frames], right[frames];
    for (int i = 0; i < 3 * frames; i++) words[i] = 0.5f;
    SGPlayerSpeak([NSData dataWithBytes:words length:sizeof words], sampleRate, NO);
    struct { AudioBufferList list; AudioBuffer more; } data = {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
    AudioTimeStamp stamp = {0};
    // Two buffers drain the held episode, then the voice is the only render work.
    for (int i = 1; i <= 3; ++i) {
        if (i == 3) HARNESS_CHECK(!atomic_load(&sg_workMask));
        AudioUnitRenderActionFlags flags = kAudioUnitRenderAction_PreRender;
        HARNESS_CHECK(!rendered(music(), &flags, &stamp, 0, frames, &data.list));
        flags = 0;
        sg_now += frames / sampleRate;
        HARNESS_CHECK(!feed(music(), &flags, &stamp, 0, frames, &data.list));
        flags |= kAudioUnitRenderAction_PostRender;
        HARNESS_CHECK(!rendered(music(), &flags, &stamp, 0, frames, &data.list));
        HARNESS_CHECK(left[0] > 0.39f && left[0] == right[0]);
        HARNESS_CHECK(cursor == start + (i < 3 ? 4096 : 6144));
        HARNESS_CHECK(llround(SGTrimSilenceHeld(sg_trim) * sampleRate) == (i == 1 ? 2048 : 0));
        HARNESS_CHECK(fabs(snapshot.position - mediaAt(start + i * frames)) < 0.002);
    }
    SGPlayerSpeak(nil, 0, NO);
    markers = NO;
    puts("PASS DJ survives trim drain and standalone render with exact pull, held frames and progress");
}

static void testStageFade(const AudioStreamBasicDescription *format) {
    // A fresh output starts at the requested sleep gain, without a previous stream's ramp or DJ ducking.
    Output *output = &sg_outputs[1];
    storeFormat(&output->hardware, format, YES);
    atomic_store(&output->unit, (AudioUnit)1);
    atomic_store(&sg_music, output);
    MixerPull context = {.output = output};
    SGSingStage *stage = SGSingStageCreate();
    HARNESS_CHECK(stage);
    float left[kSGStageFrames] = {0}, right[kSGStageFrames] = {0}, amount[kSGStageFrames];
    struct { AudioBufferList list; AudioBuffer more; } data = {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
    for (int i = 0; i < kSGStageFrames; i++) amount[i] = 1;
    for (int p = 0; p < SGStageParts; p++) {
        SGSingStageSetPlace(stage, p, (SGStageSpot){90, 1});
        for (int c = 0; c < 2; c++) {
            float *lane = SGSingStageInput(stage, p, c);
            for (int i = 0; i < kSGStageFrames; i++) lane[i] = 0.3f;
        }
    }
    SGPlayerSetGain(0.95f);
    for (int dsp = 0; dsp <= 1; dsp++) {
        SGPlayerSetOutputControl(dsp, 0, 0, 100);
        AudioUnitRenderActionFlags flags = kAudioUnitRenderAction_PreRender;
        AudioTimeStamp stamp = {0};
        renderNotification(output, &flags, kSGStageFrames, &data.list, &stamp);
        SGSingStageSetDownstreamLimiter(stage, SGPlayerStageHasOutputLimiter(&context));
        SGSingStageRun(stage, sampleRate, left, right, amount, kSGStageFrames);
        float before = right[kSGStageFrames - 1];
        if (dsp) HARNESS_CHECK(before > 1.1f);
        flags = kAudioUnitRenderAction_PostRender;
        renderNotification(output, &flags, kSGStageFrames, &data.list, &stamp);
        for (int i = 0; i < kSGStageFrames; i++) HARNESS_CHECK(fabsf(left[i]) <= 1 && fabsf(right[i]) <= 1);
        HARNESS_CHECK(fabsf(right[kSGStageFrames - 1] - fminf(1, before) * 0.95f) < 1e-5f);
        printf("PASS Stage with DSP %s, 0.95 sleep fade: %.3f to %.3f\n", dsp ? "on" : "off", before, right[kSGStageFrames - 1]);
    }
    SGSingStageFree(stage);
    SGPlayerSetOutputControl(NO, 0, 0, 100);
    SGPlayerSetGain(1);
    atomic_store(&sg_music, NULL);
    atomic_store(&output->unit, NULL);
}

static void checkMarkers(float *pcm, AudioUnit source, size_t at, UInt32 count) {
    for (UInt32 i = 0; i < count; i++) if (pcm[i] != marker(source, at + i))
        HARNESS_FAIL(@"PCM discontinuity at %zu: %.9g vs %.9g", at + i, pcm[i], marker(source, at + i));
}

static void testBoundaries(void) {
    AudioUnit source = (AudioUnit)2;
    prime(1);
    double decoded = mediaAt(cursor);
    size_t start = cursor;
    sampleRate = 88200;
    invalidateFormat(music(), (AudioUnit)1, 0);
    checkMarkers(renderFrames(1024, NO), source, start, 1024);
    HARNESS_CHECK(fabs(snapshot.position - (decoded + 1024 / sampleRate)) < 0.002);
    reconnect(source);
    HARNESS_CHECK(SGPlayerSetTrimsSilence(YES, NO));
    checkMarkers(renderFrames(1024, NO), source, start + 1024, 1024);
    double expected = decoded + 2048 / sampleRate;
    HARNESS_CHECK(fabs(snapshot.position - expected) < 0.002);
    reportAt(expected, NO);
    HARNESS_CHECK(fabs(snapshot.position - expected) < 0.002);
    sampleRate = 44100;
    reconnect(source);
    prime(1);
    size_t next = cursor;
    reconnect((AudioUnit)3);
    checkMarkers(renderFrames(1024, NO), (AudioUnit)3, next, 1024);
    reconnect(source);
    for (NSString *item in @[@"spotify:episode:next", @"spotify:track:next", @"spotify:ad:next"]) {
        start = prime(1);
        uri = item;
        reportAt(4096 / sampleRate, NO);
        [[SGTrimSilenceObserver new] playerStateDidChange:snapshot];
        checkMarkers(renderFrames(6144, NO), source, start, 6144);
        HARNESS_CHECK(cursor == start + 6144);
        HARNESS_CHECK(fabs(snapshot.position - 6144 / sampleRate) < 0.002);
    }
    prime(1);
    cursor = 7 * sampleRate;
    seek(300);
    checkMarkers(renderFrames(1024, NO), source, 7 * sampleRate, 1024);
    prime(1);
    [[SPTEsperantoPlayer new] skipToNextTrackWithOptions:nil track:nil loggingParams:nil];
    cursor = 8 * sampleRate;
    checkMarkers(renderFrames(1024, NO), source, 8 * sampleRate, 1024);
    puts("PASS 44.1→88.2 kHz invalidation/intervening render/settlement, mixer, episode/music/ad transitions, seek and skip");
}

static void testNative(void) {
    prime(1);
    nativeConnection = YES;
    invalidateFormat(music(), (AudioUnit)1, 0);
    reconnect((AudioUnit)2);
    HARNESS_CHECK(!atomic_load(&music()->taken));
    HARNESS_CHECK(fabs(snapshot.position - mediaAt(cursor)) < 0.002);
    float left[1024], right[1024];
    struct { AudioBufferList list; AudioBuffer more; } data = {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
    for (int i = 0; i < 4; ++i) {
        if (i == 2) HARNESS_CHECK(!SGPlayerSetTrimsSilence(YES, NO));
        AudioUnitRenderActionFlags flags = kAudioUnitRenderAction_PreRender;
        HARNESS_CHECK(!rendered(music(), &flags, NULL, 0, 1024, &data.list));
        HARNESS_CHECK(!render((AudioUnit)2, &flags, NULL, 0, 1024, &data.list));
        sg_now += 1024 / sampleRate;
        flags = kAudioUnitRenderAction_PostRender;
        HARNESS_CHECK(!rendered(music(), &flags, NULL, 0, 1024, &data.list));
        HARNESS_CHECK(fabs(snapshot.position - mediaAt(cursor)) < 0.002);
    }
    reportAt(mediaAt(cursor), NO);
    HARNESS_CHECK(fabs(snapshot.position - mediaAt(cursor)) < 0.002);
    nativeConnection = NO;
    reconnect((AudioUnit)2);
    size_t next = cursor;
    checkMarkers(renderFrames(1024, NO), (AudioUnit)2, next, 1024);
    puts("PASS native fallback, sounding frames before and after handback, next report and reconnection");
}

static void testDiscard(void) {
    for (int held = 0; held <= 1; ++held) {
        prime(1);
        if (!held) seek(200);
        renderStart = cursor;
        publishing = dispatch_semaphore_create(0);
        discarded = dispatch_semaphore_create(0);
        dispatch_semaphore_t finished = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            renderFrames(1024, NO);
            dispatch_semaphore_signal(finished);
        });
        waitFor(publishing);
        seek(300);
        dispatch_semaphore_signal(discarded);
        waitFor(finished);
        publishing = discarded = nil;
        HARNESS_CHECK(fabs(snapshot.position - 300) < 0.002);
        reportAt(300, YES);
        HARNESS_CHECK(SGPlayerSetTrimsSilence(YES, YES));
        [observer playerStateDidReport:snapshot];
        HARNESS_CHECK(fabs(snapshot.positionAsOfTimestamp - 300) < 0.002);
        reportAt(300, NO);
        [observer playerStateDidReport:snapshot];
        size_t next = cursor;
        checkMarkers(renderFrames(1024, NO), (AudioUnit)2, next, 1024);
        HARNESS_CHECK(fabs(snapshot.position - (300 + 1024 / sampleRate)) < 0.002);
    }
    puts("PASS discard at render publication with zero and nonzero starting lead");
}

static void testPausedToggle(void) {
    for (int reenable = 0; reenable <= 1; ++reenable) {
        prime(1);
        seek(500);
        renderFrames(1024, NO);
        double heard = mediaAt(cursor);
        reportAt(heard, YES);
        [observer playerStateDidReport:snapshot];
        trimEnabled = NO;
        update();
        for (int second = 1; second <= 10; ++second) {
            sg_now += 1;
            if (reenable && second == 5) {
                trimEnabled = YES;
                update();
            }
            HARNESS_CHECK(fabs(snapshot.position - heard) < 0.002);
            HARNESS_CHECK(fabs(snapshot.positionAsOfTimestamp - heard) < 0.002);
        }
        reportAt(heard, NO);
        update();
        [observer playerStateDidReport:snapshot];
        HARNESS_CHECK(fabs(snapshot.position - heard) < 0.002);
        HARNESS_CHECK(fabs(snapshot.positionAsOfTimestamp - heard) < 0.002);
        renderFrames(1024, NO);
        HARNESS_CHECK(fabs(snapshot.position - mediaAt(cursor)) < 0.002);
        trimEnabled = YES;
    }
    puts("PASS both getters throughout ten-second paused disable, disable/re-enable and resume");
}

static void testHeldClock(double speed) {
    size_t start = prime(speed);
    double heard = snapshot.position;
    reportAt(mediaAt(cursor), YES);
    [observer playerStateDidReport:snapshot];
    HARNESS_CHECK(fabs(snapshot.positionAsOfTimestamp - heard) < 0.002 && fabs(snapshot.position - heard) < 0.002);
    renderFrames(1024, YES);
    reportAt(mediaAt(cursor), NO);
    [observer playerStateDidReport:snapshot];
    transition = cursor;
    previousSpeed = own;
    own = 2;
    sg_now += 0.001;
    reportAt(mediaAt(cursor), NO);
    [observer playerStateDidReport:snapshot];
    for (int i = 0; i < 6; i++) {
        checkMarkers(renderFrames(1024, NO), (AudioUnit)2, start, 1024);
        start += 1024;
        HARNESS_CHECK(fabs(snapshot.position - mediaAt(start)) < 0.002);
    }
    start = prime(speed);
    heard = snapshot.position;
    reportAt(mediaAt(cursor), NO);
    snapshot.speed = 0;
    [observer playerStateDidReport:snapshot];
    [[SGTrimSilenceObserver new] playerStateDidChange:snapshot];
    for (int i = 0; i < 16; i++) {
        renderFrames(1024, YES);
        HARNESS_CHECK(fabs(snapshot.position - heard) < 0.002);
    }
    sg_now += 10;
    reportAt(mediaAt(cursor), NO);
    [observer playerStateDidReport:snapshot];
    [[SGTrimSilenceObserver new] playerStateDidChange:snapshot];
    HARNESS_CHECK(fabs(snapshot.position - heard) < 0.002);
    for (int i = 0; i < 6; ++i) {
        checkMarkers(renderFrames(1024, NO), (AudioUnit)2, start, 1024);
        start += 1024;
        HARNESS_CHECK(fabs(snapshot.position - mediaAt(start)) < 0.002);
    }
    printf("PASS held pause, native speed and buffering/resume %.2fx\n", speed);
}

static void testOff(void) {
    size_t start = prime(1);
    SGPlayerSetTrimsSilence(NO, NO);
    checkMarkers(renderFrames(4096, NO), (AudioUnit)2, start, 4096);
    HARNESS_CHECK(!(atomic_load(&sg_workMask) & (kWorkTrim | kWorkClock)));
    HARNESS_CHECK(fabs(snapshot.position - mediaAt(cursor)) < 0.002);
    seek(500);
    SGPlayerSetTrimsSilence(YES, YES);
    renderFrames(1024, NO);
    double heard = snapshot.position;
    SGPlayerSetTrimsSilence(NO, NO);
    HARNESS_CHECK(!(atomic_load(&sg_workMask) & (kWorkTrim | kWorkClock)));
    HARNESS_CHECK(fabs(snapshot.position - heard) < 0.002);
    markers = NO;
    puts("PASS trim-only clock and render demand released before cutting and after drain");
}

int main(void) {
    @autoreleasepool {
        track = [SPTPlayerTrack new];
        observer = [SGSpeedObserver new];
        capacity = (size_t)(600 * sampleRate);
        samples = calloc(capacity, sizeof(float));
        HARNESS_CHECK(samples);
        srand48(3);
        for (size_t i = 0; i < capacity;) {
            size_t voice = i + (size_t)(2 * sampleRate), pause = voice + (size_t)((0.4 + 1.6 * drand48()) * sampleRate);
            for (; i < voice && i < capacity; i++) samples[i] = (float)((drand48() - 0.5) * 0.4);
            for (; i < pause && i < capacity; i++) samples[i] = (float)((drand48() - 0.5) * 0.002);
        }
        Output *output = &sg_outputs[0];
        AudioStreamBasicDescription format = {sampleRate, kAudioFormatLinearPCM,
            kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 2, 32};
        testStageFade(&format);
        storeFormat(&output->client, &format, YES);
        storeFormat(&output->hardware, &format, YES);
        atomic_store(&output->unit, (AudioUnit)1);
        atomic_store(&output->source, (AudioUnit)2);
        atomic_store(&output->chunk, 4096);
        atomic_store(&output->taken, true);
        atomic_store(&sg_music, output);
        sg_setProperty = fixtureSet;
        testEligibility();
        testBoundaries();
        testNative();
        testDiscard();
        testPausedToggle();
        testHeldClock(1);
        testHeldClock(1.5);
        testOff();
        test(1, 1);
        test(1.5, 1);
        test(1, 1.5);
        test(1, 3);
        test(2, 1);
        testStall(0);
        testStall(0.5);
        uri = @"spotify:track:test";
        seek(100);
        HARNESS_CHECK(SGTrySetPlayerSpeed(1.5));
        playFor(60);
        quiet(5);
        playFor(20);
        seek(900);
        reportAt(900, YES);
        quiet(3);
        reportAt(900, NO);
        quiet(1);
        playFor(20);
        testVoice();
        free(samples);
        puts("PASS playback position, pause, seek, speed, handback, delayed reports and stalls");
    }
    return 0;
}
