#import <AudioToolbox/AudioToolbox.h>
#import "../harness-fail.h"
#include <unistd.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdlib.h>

static dispatch_semaphore_t voiceTaken, replaced;
static _Thread_local BOOL holdVoice;
static void *voices[2];
static unsigned voiceFrees;
static uint64_t voiceClock(void) {
    if (holdVoice) {
        holdVoice = NO;
        dispatch_semaphore_signal(voiceTaken);
        dispatch_semaphore_wait(replaced, DISPATCH_TIME_FOREVER);
    }
    return mach_continuous_time();
}
static void observeFree(void *p) {
    for (unsigned i = 0; p && i < 2; i++) if (voices[i] == p) {
        HARNESS_CHECK(pthread_main_np());
        voices[i] = NULL;
        ++voiceFrees;
    }
    free(p);
}

static dispatch_semaphore_t waiting;
static int writerSleep(useconds_t usec) {
    if (waiting) dispatch_semaphore_signal(waiting);
    return usleep(usec);
}

static OSStatus fixtureRender(AudioUnit, AudioUnitRenderActionFlags *, const AudioTimeStamp *, UInt32, UInt32, AudioBufferList *);
static OSStatus fixtureDescription(AudioComponent component, AudioComponentDescription *description) {
    *description = (AudioComponentDescription){kAudioUnitType_Output, kAudioUnitSubType_RemoteIO};
    return noErr;
}
static OSStatus fixtureProperty(AudioUnit unit, AudioUnitPropertyID property, AudioUnitScope scope,
                                AudioUnitElement element, void *data, UInt32 *size) {
    if (property != kAudioUnitProperty_StreamFormat) return kAudioUnitErr_InvalidProperty;
    *(AudioStreamBasicDescription *)data = (AudioStreamBasicDescription){
        48000, kAudioFormatLinearPCM, kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
        4, 1, 4, 1, 32
    };
    return noErr;
}
static char retryObserver;
static dispatch_time_t observeDeadline(dispatch_time_t when, int64_t delay) {
    void (^observe)(int64_t) = (__bridge id)dispatch_get_specific(&retryObserver);
    if (observe) observe(delay);
    return dispatch_time(when, delay);
}
#define dispatch_time observeDeadline
#define AudioComponentInstanceGetComponent(unit) ((AudioComponent)(unit))
#define AudioComponentGetDescription fixtureDescription
#define AudioUnitGetProperty fixtureProperty
#define AudioUnitRender fixtureRender
#define usleep writerSleep
#define mach_continuous_time voiceClock
#define free observeFree
#import "SpeedPitch.m"
#undef free
#undef mach_continuous_time
#undef dispatch_time
#undef usleep

BOOL SGPlayerPlaybackIsRemote(void) { return NO; }
NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"fixture.location";
SPTPlayerState *SGPlayerState(void) { return nil; }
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

static AudioUnit const device = (AudioUnit)1, mixer = (AudioUnit)2, replacement = (AudioUnit)3;
static enum { DisposeMixer, DisposeDevice, Disconnect, Replace } operation;
static enum { Independent, Reentrant, Dependent } mode;
static Output *slot;
static dispatch_semaphore_t entered, controlReturned, disposedSignal;
static atomic_bool active;
static int disposed;
static OSStatus disposeResult;
static int failuresRemaining;
static AudioUnit lastDisposed;
static BOOL concurrent;
static AudioUnit const second = (AudioUnit)5;

static BOOL disposing(void) {
    return operation == DisposeDevice || operation == DisposeMixer;
}

static OSStatus fixtureSet(AudioUnit unit, AudioUnitPropertyID property, AudioUnitScope scope,
                           AudioUnitElement element, const void *data, UInt32 size) {
    HARNESS_CHECK(!active);
    return noErr;
}

static OSStatus fixtureDispose(AudioComponentInstance unit) {
    HARNESS_CHECK(!active);
    ++disposed;
    lastDisposed = unit;
    if (unit == device && outputOf(unit)) {
        Output *other = outputFor((AudioUnit)4);
        HARNESS_CHECK(other && other != slot);
        other->unit = NULL;
    }
    if (disposedSignal) dispatch_semaphore_signal(disposedSignal);
    if (failuresRemaining) {
        --failuresRemaining;
        return kAudioUnitErr_CannotDoInCurrentContext;
    }
    return disposeResult;
}

static OSStatus connectOutput(AudioUnit output, AudioUnit source, UInt32 bus) {
    AudioUnitConnection c = {source, bus, 0};
    return setProperty(output, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, 0, &c, sizeof c);
}

static OSStatus connectSource(AudioUnit source, UInt32 bus) {
    return connectOutput(device, source, bus);
}

static OSStatus change(void) {
    switch (operation) {
        case DisposeMixer: return disposeUnit(mixer);
        case DisposeDevice: return disposeUnit(device);
        case Disconnect: return connectSource(NULL, 0);
        case Replace: return connectSource(replacement, 7);
    }
}

static void waitSignal(dispatch_semaphore_t signal) {
    HARNESS_CHECK(dispatch_semaphore_wait(signal, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
}

static void holdRender(void) {
    active = true;
    uint64_t start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    dispatch_semaphore_signal(entered);
    if (mode == Dependent || concurrent) waitSignal(controlReturned);
    else {
        // Hold the source beyond the old 100 ms budget; a control return is premature.
        HARNESS_CHECK(dispatch_semaphore_wait(controlReturned, dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC)) != 0);
        if (mode == Reentrant) HARNESS_CHECK(change() == (disposing() ? noErr : kAudioUnitErr_CannotDoInCurrentContext));
    }
    if (!concurrent) HARNESS_CHECK(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start > 100 * NSEC_PER_MSEC);
    HARNESS_CHECK(slot->unit == device && slot->source == mixer && slot->taken);
    HARNESS_CHECK(slot->sourceBus == 5 && slot->sourceTime == 123);
    active = false;
}

static OSStatus fixtureRender(AudioUnit unit, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                              UInt32 bus, UInt32 frames, AudioBufferList *data) {
    if (unit == replacement) {
        HARNESS_CHECK(bus == 7);
        *(float *)data->mBuffers[0].mData = 0.75f;
        return noErr;
    }
    HARNESS_CHECK(unit == mixer && bus == 5 && time->mSampleTime == 123);
    if (operation == DisposeDevice) HARNESS_CHECK(!SGRenderGateIdle(&sg_processing));
    holdRender();
    return noErr;
}

static OSStatus stage(UInt32 frames, AudioBufferList *data, SGPlayerPull pull, void *context, bool gap) {
    return pull(context, frames, data, NULL);
}

static void reader(AudioUnitRenderActionFlags *flags, UInt32 frames, AudioBufferList *data) {
    holdRender();
}

static float renderOne(Output *output);

static void exercise(BOOL post) {
    alarm(10);
    disposed = 0;
    HARNESS_CHECK(connectSource(mixer, 5) == noErr);
    slot = outputOf(device);
    slot->sourceTime = 123;
    entered = dispatch_semaphore_create(0);
    controlReturned = dispatch_semaphore_create(0);
    disposedSignal = dispatch_semaphore_create(0);
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    if (post) SGPlayerSetOutputReader(reader);
    else if (operation == DisposeDevice) SGPlayerSetStage(stage);
    if (mode == Reentrant) pthread_mutex_lock(&sg_outputsLock);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        float sample = 1;
        AudioBufferList data = {1, {{1, sizeof sample, &sample}}};
        AudioUnitRenderActionFlags flags = post ? kAudioUnitRenderAction_PostRender : 0;
        AURenderCallback callback = post ? rendered : feed;
        AudioTimeStamp timestamp = {0};
        HARNESS_CHECK(callback(slot, &flags, &timestamp, 0, 1, &data) == noErr);
        dispatch_semaphore_signal(done);
    });
    waitSignal(entered);
    if (mode != Reentrant) {
        OSStatus status = change();
        if (mode == Dependent) {
            HARNESS_CHECK(status == (disposing() ? noErr : kAudioUnitErr_CannotDoInCurrentContext) && !disposed);
            HARNESS_CHECK(outputFor(device) == slot);
            if (post) HARNESS_CHECK(change() == noErr && !disposed);
        } else HARNESS_CHECK(status == noErr && !active);
        dispatch_semaphore_signal(controlReturned);
    }
    waitSignal(done);
    BOOL replacing = mode == Reentrant && operation == DisposeMixer;
    if (replacing) {
        // sg_outputsLock still holds the disposal queue behind this connection.
        HARNESS_CHECK(!disposed && connectSource(replacement, 7) == noErr);
    }
    if (mode == Reentrant) pthread_mutex_unlock(&sg_outputsLock);
    if (post) SGPlayerSetOutputReader(NULL);
    else if (operation == DisposeDevice) SGPlayerSetStage(NULL);
    if (mode != Independent && disposing()) {
        waitSignal(disposedSignal);
        dispatch_sync(sg_outputsQueue, ^{});
    } else if (mode != Independent) HARNESS_CHECK(change() == noErr);
    disposedSignal = nil;
    HARNESS_CHECK(disposed == disposing());
    if (replacing) {
        HARNESS_CHECK(lastDisposed == mixer && renderOne(slot) == 0.75f);
        puts("PASS pending mixer retirement leaves the replacement audible");
    } else if (operation == Replace) HARNESS_CHECK(slot->source == replacement && slot->sourceBus == 7 && slot->sourceTime == 0);
    else HARNESS_CHECK(!slot->source);
    if (operation == DisposeDevice) {
        if (post && mode == Dependent) {
            // A new converter can have the same address without ever being connected to RemoteIO.
            AudioUnit converter = device;
            HARNESS_CHECK(!outputOf(converter));
            HARNESS_CHECK(disposeUnit(converter) == noErr && disposed == 2 && lastDisposed == converter);
            puts("PASS reused address disposed without start or connection");
        }
        HARNESS_CHECK(!outputOf(device) && outputFor(second) == slot);
        slot->unit = NULL;
    }
    else {
        disposed = 0;
        HARNESS_CHECK(disposeUnit(device) == noErr);
    }
    alarm(0);
}

static float renderOne(Output *output) {
    float sample = 1;
    AudioBufferList data = {1, {{1, sizeof sample, &sample}}};
    AudioUnitRenderActionFlags flags = 0;
    HARNESS_CHECK(feed(output, &flags, NULL, 0, 1, &data) == noErr);
    return sample;
}

static void contentionBackoff(void) {
    disposed = 0;
    HARNESS_CHECK(connectSource(mixer, 5) == noErr);
    slot = outputOf(device);
    disposedSignal = dispatch_semaphore_create(0);
    dispatch_semaphore_t capped = dispatch_semaphore_create(0);
    __block unsigned index = 0;
    __attribute__((objc_precise_lifetime)) void (^observe)(int64_t) = ^(int64_t delay) {
        static const int milliseconds[] = {1, 2, 4, 8, 16, 32, 32};
        HARNESS_CHECK(delay == milliseconds[MIN(index, 6)] * NSEC_PER_MSEC);
        if (++index == 7) dispatch_semaphore_signal(capped);
    };
    HARNESS_CHECK(SGRenderGateEnter(&sg_processing));
    dispatch_queue_set_specific(sg_outputsQueue, &retryObserver, (__bridge void *)observe, NULL);
    HARNESS_CHECK(deferDisposal(device) == noErr);
    waitSignal(capped);
    dispatch_queue_set_specific(sg_outputsQueue, &retryObserver, NULL, NULL);
    HARNESS_CHECK(!disposed && disposalPending(device));
    SGRenderGateLeave(&sg_processing);
    waitSignal(disposedSignal);
    dispatch_sync(sg_outputsQueue, ^{});
    HARNESS_CHECK(disposed == 1 && !disposalPending(device));
    disposedSignal = nil;
    puts("PASS render contention backs off to 32 ms and releases the device once");
}

static void deferredFailure(BOOL permanent) {
    alarm(10);
    disposed = 0;
    HARNESS_CHECK(connectSource(mixer, 5) == noErr);
    slot = outputOf(device);
    slot->sourceTime = 123;
    entered = dispatch_semaphore_create(0);
    controlReturned = dispatch_semaphore_create(0);
    disposedSignal = dispatch_semaphore_create(0);
    failuresRemaining = permanent ? INT_MAX : 1;
    mode = Reentrant;
    operation = DisposeDevice;
    SGPlayerSetStage(stage);
    renderOne(slot);
    SGPlayerSetStage(NULL);
    waitSignal(disposedSignal);
    waitSignal(disposedSignal);
    if (permanent) waitSignal(disposedSignal);
    dispatch_sync(sg_outputsQueue, ^{});
    HARNESS_CHECK(!disposalPending(device));
    HARNESS_CHECK(disposed == (permanent ? 3 : 2) && lastDisposed == device);
    disposedSignal = nil;
    failuresRemaining = 0;
    Output *other = outputFor(second);
    HARNESS_CHECK(other && (permanent ? other != slot : other == slot));
    other->unit = NULL;
    if (permanent) {
        HARNESS_CHECK(outputOf(device) == slot && renderOne(slot) == 0);
        disposed = 0;
        HARNESS_CHECK(disposeUnit(device) == noErr && disposed == 1);
        puts("PASS permanent failure stops at three attempts and retains the live device slot");
    } else {
        HARNESS_CHECK(!outputOf(device));
        puts("PASS transient deferred failure recovers without caller retry and releases the slot");
    }
    alarm(0);
}

static void failedDisposal(void) {
    disposed = 0;
    HARNESS_CHECK(connectSource(mixer, 5) == noErr);
    slot = outputOf(device);
    disposeResult = kAudioUnitErr_Uninitialized;
    HARNESS_CHECK(disposeUnit(device) == kAudioUnitErr_Uninitialized);
    disposeResult = noErr;
    HARNESS_CHECK(connectOutput(second, replacement, 7) == noErr);
    HARNESS_CHECK(outputOf(second) != slot && outputOf(device) == slot);
    HARNESS_CHECK(renderOne(slot) == 0);
    disposed = 0;
    HARNESS_CHECK(disposeUnit(device) == noErr);
    disposed = 0;
    HARNESS_CHECK(disposeUnit(second) == noErr);
    puts("PASS failed disposal retains callback slot and cannot pull the new mixer");
}

static void concurrentOutputs(void) {
    alarm(10);
    closeProcessing();
    HARNESS_CHECK(connectSource(mixer, 5) == kAudioUnitErr_CannotDoInCurrentContext);
    HARNESS_CHECK(!outputOf(device));
    openProcessing();
    HARNESS_CHECK(connectOutput(second, replacement, 7) == noErr);
    Output *other = outputOf(second);
    HARNESS_CHECK(connectSource(mixer, 5) == noErr);
    slot = outputOf(device);
    slot->sourceTime = 123;
    slot->running = other->running = true;
    concurrent = YES;
    operation = DisposeDevice;
    entered = dispatch_semaphore_create(0);
    controlReturned = dispatch_semaphore_create(0);
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
    SGPlayerSetStage(stage);
    dispatch_async(queue, ^{
        renderOne(slot);
        dispatch_semaphore_signal(done);
    });
    waitSignal(entered);
    waiting = dispatch_semaphore_create(0);
    dispatch_semaphore_t changed = dispatch_semaphore_create(0);
    dispatch_async(queue, ^{
        HARNESS_CHECK(connectOutput(second, replacement, 8) == noErr);
        dispatch_semaphore_signal(changed);
    });
    waitSignal(waiting);
    HARNESS_CHECK(renderOne(other) == 0.75f);
    dispatch_semaphore_signal(controlReturned);
    waitSignal(done);
    waitSignal(changed);
    SGPlayerSetStage(NULL);
    concurrent = NO;
    closeProcessing();
    waiting = dispatch_semaphore_create(0);
    dispatch_async(queue, ^{
        HARNESS_CHECK(connectOutput(second, replacement, 9) == noErr);
        dispatch_semaphore_signal(changed);
    });
    waitSignal(waiting);
    openProcessing();
    waitSignal(changed);
    waiting = nil;
    HARNESS_CHECK(other->sourceBus == 9);
    disposed = 0;
    HARNESS_CHECK(disposeUnit(second) == noErr);
    disposed = 0;
    HARNESS_CHECK(disposeUnit(device) == noErr);
    alarm(0);
    puts("PASS first-connection refusal, concurrent audible output and brief processing contention");
}

static void voiceRetirement(void) {
    NSData *samples = [NSMutableData dataWithLength:2 * sizeof(float)];
    voiceTaken = dispatch_semaphore_create(0);
    replaced = dispatch_semaphore_create(0);
    for (unsigned round = 0; round < 4; ++round) {
        SGPlayerSpeak(samples, 48000, NO);
        voices[0] = atomic_load(&sg_voice);
        dispatch_semaphore_t finished = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            Format format = {0};
            storeFormat(&format, &(AudioStreamBasicDescription){48000, kAudioFormatLinearPCM,
                kAudioFormatFlagsNativeFloatPacked, 4, 1, 4, 1, 32}, YES);
            float buffer[8192] = {0};
            AudioBufferList data = {1, {{1, sizeof buffer, buffer}}};
            AudioUnitRenderActionFlags flags = 0;
            holdVoice = YES;
            mixVoice(&format, &flags, 1, &data, YES);
            mixVoice(&format, &flags, 8192, &data, YES);
            dispatch_semaphore_signal(finished);
        });
        waitSignal(voiceTaken);
        SGPlayerSpeak(samples, 48000, NO);
        voices[1] = atomic_load(&sg_voice);
        dispatch_semaphore_signal(replaced);
        waitSignal(finished);
        SGPlayerSpeak(nil, 0, NO);
        HARNESS_CHECK(voiceFrees == 2 * (round + 1));
    }
}

int main(void) {
    @autoreleasepool {
        sg_setProperty = fixtureSet;
        sg_dispose = fixtureDispose;
        contentionBackoff();
        for (mode = Independent; mode <= Dependent; ++mode) {
            for (operation = DisposeMixer; operation <= Replace; ++operation) exercise(NO);
            operation = DisposeDevice;
            exercise(YES);
            printf("PASS %s: mixer/output disposal, disconnect, replacement and post-render disposal\n",
                   mode == Independent ? "independent" : mode == Reentrant ? "reentrant" : "dependent");
        }
        deferredFailure(NO);
        deferredFailure(YES);
        failedDisposal();
        concurrentOutputs();
        voiceRetirement();
    }
}
