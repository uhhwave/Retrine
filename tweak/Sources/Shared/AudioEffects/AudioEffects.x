// Audio effects on Spotify's sound (AudioEffects.h): every buffer Spotify's output unit finishes runs
// through SGDSPEngine before it reaches the speaker.
//
// Spotify plays through Core Audio units of its own (AudioUnitDriver2 in the binary: converter, EQ, mixer
// and a RemoteIO output unit, started with AudioOutputUnitStart), with no Objective-C method between it and
// the unit, and it can run two such chains at once, one per sample rate. Shared/Player keeps them apart and
// names the music's output (SGPlayerMusicOutput); that one gets a render notify. After each render the notify
// reads the buffer bound for the speaker into float lanes, runs the engine over them and writes them back, in
// place: the way the first version of Pitch worked on the phone. A notify stays on a unit that was the music's
// once and does nothing there, so one engine never runs on two render threads. Speed and pitch feeds the
// unit's input, so its sound reaches the notify changed. After the engine, with the switch on or off, the notify
// hands the music's buffer mixed to mono to one reader (SGAudioSetOutputReader), the player's Visualizer, which
// only reads it.
//
// The engine is made the first time the output starts with the master switch on, at the output's rate,
// and lives as long as Spotify: the render thread may be holding it at any time. With the switch off the
// notify returns straight away, and the engine releases its effects. Silence goes through the engine too, so a
// reverb or a convolver rings out after a track stops.
//
// Settings apply as they change: SGDSPApply marks the effect, and a serial queue reads its keys a moment
// later and sets them, so a slider dragged across comes down to the last few values. The queue also makes
// the engine, follows the output to a new sample rate, and once a second frees what the effects replaced.
//
// Threading: the notify runs on the render thread and touches only atomics, its scratch lanes and the
// engine's render side. Spotify starts its output on a thread of its own. The effects are set on the queue;
// SGDSPApply and the curves are main thread; SGDSPStatus and SGDSPError any thread.
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import <os/lock.h>
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "Core/SGFileName.h"
#import "Core/SGLocalize.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/SGPCMRead.h"
#import "Shared/Player/SGAudioFormat.h"
#import "AudioEffects.h"
#import "AudioEffectsApply.h"
#import "AudioEffectsPresets.h"
#import "SGDSPEngine.h"

// A burst of changes to a setting is gathered this long before it applies.
static const double kApplyAfter = 0.03;
// How often a summary of the engine's work goes to the log while it runs.
static const double kSummaryEvery = 60;
static atomic_bool sg_offRequested;

enum { kScratchFrames = 4096 };

#pragma mark - shared between the threads

typedef enum { SGOutputUnseen, SGOutputPCM, SGOutputUnsupported } SGOutputState;

static _Atomic(SGDSPEngine *) sg_engine;       // made once on the queue, never freed
static atomic_bool sg_running;                 // the switch on and the engine set up for the output
static atomic_uint_fast64_t sg_restartRequested, sg_restartComplete;
enum { Live, Draining, Drained };
static atomic_int sg_transition;
static atomic_int sg_outputState;
static BOOL sg_reachable;                      // Shared/Player reaches Spotify's output
// The format of the buffers the notify gets: the rate, and the layout packed into one word so the render
// thread never reads half of a change (flags in the low 32 bits, then channels, then bytes per sample).
static atomic_uint_fast64_t sg_rateBits;
static atomic_uint_fast64_t sg_layout;

static os_unfair_lock sg_errorLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, NSString *> *sg_errors;

static void storeDouble(atomic_uint_fast64_t *slot, double value) {
    uint64_t bits;
    memcpy(&bits, &value, sizeof bits);
    atomic_store(slot, bits);
}

static double loadDouble(atomic_uint_fast64_t *slot) {
    uint64_t bits = atomic_load_explicit(slot, memory_order_relaxed);
    double value;
    memcpy(&value, &bits, sizeof value);
    return value;
}

#pragma mark - the render thread

#pragma mark - the output's sound, read (AudioEffects.h)

static _Atomic(SGAudioOutputReader) sg_reader;
static os_unfair_lock sg_readerLock = OS_UNFAIR_LOCK_INIT;
static float sg_mono[kScratchFrames];

static void readOutput(AudioUnitRenderActionFlags *flags, UInt32 frames, AudioBufferList *data);

void SGAudioSetOutputReader(SGAudioOutputReader reader) {
    os_unfair_lock_lock(&sg_readerLock);
    if (reader) {
        atomic_store_explicit(&sg_reader, reader, memory_order_release);
        SGPlayerSetOutputReader(readOutput);
    } else {
        SGPlayerSetOutputReader(NULL);
        atomic_store_explicit(&sg_reader, NULL, memory_order_release);
    }
    os_unfair_lock_unlock(&sg_readerLock);
}

// The buffer, as the effects left it, mixed to mono for the reader: its first two channels, or its one.
static void readOut(SGAudioOutputReader reader, AudioUnitRenderActionFlags flags, UInt32 frames, const AudioBufferList *data) {
    uint64_t layout = atomic_load_explicit(&sg_layout, memory_order_relaxed);
    UInt32 formatFlags = (UInt32)layout, channels = (UInt32)(layout >> 32) & 0xffff, bytes = (UInt32)(layout >> 48);
    BOOL isFloat = (formatFlags & kAudioFormatFlagIsFloat) != 0, split = (formatFlags & kAudioFormatFlagIsNonInterleaved) != 0;
    UInt32 fraction = (formatFlags & kLinearPCMFormatFlagsSampleFractionMask) >> kLinearPCMFormatFlagsSampleFractionShift;
    if ((bytes != 2 && bytes != 4) || channels < 1 || !SGPCMLayoutFits(data, frames, channels, bytes, split)) return;
    BOOL silent = (flags & kAudioUnitRenderAction_OutputIsSilence) != 0;
    double rate = loadDouble(&sg_rateBits);
    const void *first = data->mBuffers[0].mData, *second = split && channels > 1 ? data->mBuffers[1].mData : first;
    UInt32 stride = split ? 1 : channels, secondOffset = !split && channels > 1 ? 1 : 0;
    for (UInt32 done = 0; done < frames;) {
        UInt32 count = MIN(frames - done, (UInt32)kScratchFrames);
        for (UInt32 i = 0; i < count; i++) {
            UInt32 at = (done + i) * stride;
            sg_mono[i] = silent ? 0 : 0.5f * (SGPCMReadSample(first, at, bytes, isFloat, fraction) + SGPCMReadSample(second, at + secondOffset, bytes, isFloat, fraction));
        }
        reader(sg_mono, count, rate);
        done += count;
    }
}

// Shared/Player admits these callbacks, with its always-run per-output control
// between the effects and the reader. Refusal bypasses effects, never attenuation.
static uint64_t sg_processedAt;

BOOL SGAudioMusicAlone(uint64_t hostTime, float *mono, uint32_t frames) {
    if (hostTime != sg_processedAt) return NO;
    SGDSPEngine *engine = atomic_load_explicit(&sg_engine, memory_order_acquire);
    return engine && SGDSPEngineMusic(engine, mono, frames);
}

static BOOL renderEffects(float *left, float *right, UInt32 frames, double rate, uint64_t hostTime) {
    if (atomic_load_explicit(&sg_running, memory_order_acquire) &&
        atomic_load_explicit(&sg_restartComplete, memory_order_acquire) == atomic_load_explicit(&sg_restartRequested, memory_order_acquire)) {
        SGDSPEngine *engine = atomic_load_explicit(&sg_engine, memory_order_acquire);
        // A new rate is being set up on the queue: until then the sound passes as it is.
        if (engine && SGDSPEngineSampleRate(engine) == rate) {
            int state = atomic_load(&sg_transition);
            if (state == Drained) return NO;
            if (SGDSPEngineProcessLive(engine, left, right, frames, state == Draining))
                atomic_store(&sg_transition, Drained);
            sg_processedAt = hostTime;
            return YES;
        }
    }
    return NO;
}

static void readOutput(AudioUnitRenderActionFlags *flags, UInt32 frames, AudioBufferList *data) {
    SGAudioOutputReader reader = atomic_load_explicit(&sg_reader, memory_order_acquire);
    if (reader) readOut(reader, *flags, frames, data);
}

#pragma mark - Spotify's audio thread

static void applyStartedOutput(void);

// The format the notify's buffers are in, which is the RemoteIO unit's output side (element 0, output scope):
// the hardware's, not the one Spotify hands the unit (the input scope). In the simulator a 44.1 kHz client
// comes out at 48 kHz, and a 16-bit interleaved one as float, a buffer per channel (harness/audio-effects/sim).
// Answers whether the engine can take it.
static BOOL readFormat(AudioUnit unit) {
    AudioStreamBasicDescription format = {0}, client = {0};
    UInt32 size = sizeof format;
    OSStatus status = AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, &size);
    size = sizeof client;
    AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &client, &size);
    UInt32 bytes = format.mBitsPerChannel / 8;
    BOOL takes = status == noErr && format.mFormatID == kAudioFormatLinearPCM && format.mSampleRate > 0 && format.mChannelsPerFrame >= 1
                 && (bytes == 2 || bytes == 4) && ((format.mFormatFlags & kAudioFormatFlagIsFloat) || (format.mFormatFlags & kAudioFormatFlagIsSignedInteger));
    // Spotify starts its output again after every pause; the format is logged when it is not the last one.
    // Spotify's thread and a format change's may both be here.
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    static NSString *logged;
    NSString *text = [NSString stringWithFormat:@"dsp: Spotify's output renders %@, from %@ Spotify hands it%@", SGAudioFormatText(format),
                      SGAudioFormatText(client), takes ? @"" : [NSString stringWithFormat:@"; not a format the engine takes (status %d), its sound passes as it is", (int)status]];
    os_unfair_lock_lock(&lock);
    BOOL changed = ![text isEqualToString:logged];
    logged = text;
    os_unfair_lock_unlock(&lock);
    if (changed) SGLog(@"%@", text);
    if (!takes) {
        atomic_store(&sg_layout, 0);
        atomic_store(&sg_outputState, SGOutputUnsupported);
        return NO;
    }
    storeDouble(&sg_rateBits, format.mSampleRate);
    atomic_store(&sg_layout, (uint64_t)format.mFormatFlags | (uint64_t)(format.mChannelsPerFrame & 0xffff) << 32 | (uint64_t)bytes << 48);
    atomic_store(&sg_outputState, SGOutputPCM);
    return YES;
}

// The music's output started, changed or changed format (Shared/Player): its format read, the notify on it.
static void listenTo(AudioUnit unit) {
    BOOL started = unit && SGPlayerMusicOutputRunning() && readFormat(unit);
    // Shared/Player holds the output lock here. Publish before it opens processing; never wait for main.
    atomic_fetch_add_explicit(&sg_restartRequested, 1, memory_order_release);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (started) applyStartedOutput();
        else SGDSPApply(SGKeyDSP);
    });
}

#pragma mark - errors

// An effect's name in the log, by its switch key.
static NSString *effectName(NSString *effect) {
    NSDictionary<NSString *, NSString *> *names = @{
        SGKeyDSPCompander: @"compander", SGKeyDSPBass: @"bass boost", SGKeyDSPEqualizer: @"equalizer", SGKeyDSPGraphicEq: @"graphic EQ",
        SGKeyDSPConvolver: @"convolver", SGKeyDSPDDC: @"DDC", SGKeyDSPLiveprog: @"Liveprog", SGKeyDSPReverb: @"reverb",
        SGKeyDSPStereoWide: @"stereo widening", SGKeyDSPCrossfeed: @"crossfeed", SGKeyDSPTube: @"analog modeling",
        SGKeyDSPAmbient: @"ambient sound",
    };
    return names[effect] ?: effect;
}

static NSString *liveprogRunawayMessage(void) {
    return SGL(@"settings.audioeffects.liveprog.runaway", @"This script took too long and was turned off.");
}

static NSString *engineMessage(NSString *message) {
    if ([message isEqualToString:@"This script took too long to start."])
        return SGL(@"settings.audioeffects.liveprog.starttimeout", @"This script took too long to start.");
    if ([message isEqualToString:@"This script took too long and was turned off."]) return liveprogRunawayMessage();
    if ([message isEqualToString:@"This effect produced non-finite audio and was turned off."])
        return SGL(@"settings.audioeffects.error.stopped", @"This effect stopped working, so it was turned off. Change one of its settings to try it again");
    if ([message isEqualToString:@"Not in AutoEq's GraphicEQ format (\"GraphicEQ: 20 -1.2; 21 -1.1; ...\")"])
        return SGL(@"settings.audioeffects.error.graphic_format", @"Not in AutoEq's GraphicEQ format (\"GraphicEQ: 20 -1.2; 21 -1.1; ...\")");
    if ([message isEqualToString:@"Not enough memory for the curve"])
        return SGL(@"settings.audioeffects.error.curve_memory", @"Not enough memory for the curve");
    if ([message isEqualToString:@"Not enough memory for the impulse response"])
        return SGL(@"settings.audioeffects.error.impulse_memory", @"Not enough memory for the impulse response");
    if ([message isEqualToString:@"Not enough memory for the DDC file"])
        return SGL(@"settings.audioeffects.error.ddc_memory", @"Not enough memory for the DDC file");
    if ([message isEqualToString:@"Not enough memory for the script"])
        return SGL(@"settings.audioeffects.error.script_memory", @"Not enough memory for the script");
    if ([message isEqualToString:@"The DDC file could not be read"])
        return SGL(@"settings.audioeffects.error.ddc_read", @"The DDC file could not be read");
    if ([message isEqualToString:@"The script could not be read"])
        return SGL(@"settings.audioeffects.error.script_read", @"The script could not be read");
    if ([message isEqualToString:@"Not a ViPER DDC file: it needs filters for SR_44100 and SR_48000, five numbers each"])
        return SGL(@"settings.audioeffects.error.ddc_format", @"Not a ViPER DDC file: it needs filters for SR_44100 and SR_48000, five numbers each");
    if ([message isEqualToString:@"The DDC file's filters are not stable either way their feedback is read"])
        return SGL(@"settings.audioeffects.error.ddc_unstable", @"The DDC file's filters are not stable either way their feedback is read");
    if ([message isEqualToString:@"The impulse response could not be read: a WAV or FLAC file of 1, 2 or 4 channels"])
        return SGL(@"settings.audioeffects.error.impulse_read", @"The impulse response could not be read: a WAV or FLAC file of 1, 2 or 4 channels");
    if ([message isEqualToString:@"The impulse response is empty"])
        return SGL(@"settings.audioeffects.error.impulse_empty", @"The impulse response is empty");
    if ([message isEqualToString:@"The impulse response is silent"])
        return SGL(@"settings.audioeffects.error.impulse_silent", @"The impulse response is silent");
    if ([message isEqualToString:@"No @sample section: Liveprog runs a script's @sample on every sample"])
        return SGL(@"settings.audioeffects.error.sample_missing", @"No @sample section: Liveprog runs a script's @sample on every sample");
    return message;
}

static void setErrorLogged(NSString *effect, NSString *message, NSString *logged) {
    os_unfair_lock_lock(&sg_errorLock);
    if (!sg_errors) sg_errors = [NSMutableDictionary dictionary];
    BOOL changed = ![sg_errors[effect] isEqualToString:message];
    sg_errors[effect] = message;
    os_unfair_lock_unlock(&sg_errorLock);
    if (changed && message) SGLog(@"dsp: %@ did not take: %@", effectName(effect), logged);
}

static void setError(NSString *effect, NSString *message) {
    setErrorLogged(effect, message, message);
}

NSString *SGDSPError(NSString *switchKey) {
    if (!switchKey) return nil;
    os_unfair_lock_lock(&sg_errorLock);
    NSString *message = sg_errors[switchKey];
    os_unfair_lock_unlock(&sg_errorLock);
    // Error readers are off the render thread. The engine only publishes an
    // atomic trip there; its config timer collects the bypassed VM as usual.
    // A failed load takes precedence over the previous VM's retained trip.
    if (!message && [switchKey isEqualToString:SGKeyDSPLiveprog]) {
        SGDSPEngine *engine = atomic_load_explicit(&sg_engine, memory_order_acquire);
        const char *reason = SGDSPEngineLiveprogError(engine);
        if (reason) return engineMessage(@(reason));
    }
    return message ? engineMessage(message) : nil;
}

#pragma mark - the queue: setting the effects

static NSString *onOff(BOOL on) {
    return on ? @"on" : @"off";
}

static NSString *gainsText(NSArray<NSNumber *> *gains) {
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:gains.count];
    for (NSNumber *gain in gains) [parts addObject:[NSString stringWithFormat:@"%g", gain.doubleValue]];
    return [parts componentsJoinedByString:@" "];
}

static NSString *choice(NSArray<NSString *> *names, NSString *key) {
    NSInteger index = (NSInteger)SGDSPNumber(key);
    return index >= 0 && index < (NSInteger)names.count ? names[index] : @(index).stringValue;
}

// A file effect's file, from its library by name: its path, nil and an error when there is none to read.
static NSString *libraryFile(SGDSPFileKind kind, NSString *effect, BOOL on) {
    NSString *name = SGDSPString(SGDSPFileKey(kind));
    if (!on) return nil;
    if (!name.length) {
        setError(effect, @"No file is chosen");
        return nil;
    }
    NSString *path = SGIsFileName(name) ? [SGDSPLibraryDirectory(kind) stringByAppendingPathComponent:name] : nil;
    if (!path || ![NSFileManager.defaultManager fileExistsAtPath:path]) {
        setErrorLogged(effect, [NSString stringWithFormat:@"%@ is not in the library any more", name], @"file missing from library");
        return nil;
    }
    return path;
}

// A text file with a NUL after it, for the parsers.
extern NSMutableData *SGDSPReadTextFile(NSURL *url, NSError **error);
static NSData *textFile(NSString *path) {
    NSMutableData *data = SGDSPReadTextFile([NSURL fileURLWithPath:path], nil);
    [data appendBytes:"" length:1];
    return data;
}

static void applyOutput(SGDSPEngine *engine) {
    double gain = SGDSPNumber(SGKeyDSPPostGain), threshold = SGDSPNumber(SGKeyDSPLimiterThreshold), release = SGDSPNumber(SGKeyDSPLimiterRelease);
    SGPlayerSetOutputControl(SGDSPSwitch(SGKeyDSP), gain, threshold, release);
    // Set again on every start of Spotify's output; logged when it changed.
    static NSString *logged;
    NSString *text = [NSString stringWithFormat:@"dsp: output gain %+.1f dB, limiter at %.1f dB releasing in %.1f ms", gain, threshold, release];
    if (![text isEqualToString:logged]) SGLog(@"%@", text);
    logged = text;
}

static void setEffect(SGDSPEngine *engine, NSString *effect, BOOL on) {
    char error[300] = "";
    BOOL ok = YES;
    NSString *what = @"";
    if ([effect isEqualToString:SGKeyDSPCompander]) {
        NSArray<NSNumber *> *gains = SGDSPGains(SGKeyDSPCompanderGains);
        double values[7];
        for (int i = 0; i < 7; i++) values[i] = gains[i].doubleValue;
        double time = SGDSPNumber(SGKeyDSPCompanderTime);
        SGDSPEngineSetCompander(engine, on, time, SGDSPCompanderFrequencies, values);
        what = [NSString stringWithFormat:@"compander %@, %.2f s, amounts %@", onOff(on), time, gainsText(gains)];
    } else if ([effect isEqualToString:SGKeyDSPBass]) {
        double gain = SGDSPNumber(SGKeyDSPBassGain);
        SGDSPEngineSetBassBoost(engine, on, gain);
        what = [NSString stringWithFormat:@"bass boost %@, %.1f dB", onOff(on), gain];
    } else if ([effect isEqualToString:SGKeyDSPEqualizer]) {
        NSArray<NSNumber *> *gains = SGDSPGains(SGKeyDSPEqualizerGains);
        double values[15];
        for (int i = 0; i < 15; i++) values[i] = gains[i].doubleValue;
        SGDSPEngineSetEqualizer(engine, on, SGDSPEqualizerFrequencies, values);
        what = [NSString stringWithFormat:@"equalizer %@, gains %@", onOff(on), gainsText(gains)];
    } else if ([effect isEqualToString:SGKeyDSPGraphicEq]) {
        NSString *nodes = SGDSPString(SGKeyDSPGraphicEqNodes);
        ok = SGDSPEngineSetGraphicEq(engine, on, nodes.UTF8String, error, sizeof error);
        NSUInteger count = [nodes componentsSeparatedByString:@";"].count;
        what = [NSString stringWithFormat:@"Graphic EQ %@, about %lu points", onOff(on), (unsigned long)(count > 1 ? count - 1 : count)];
    } else if ([effect isEqualToString:SGKeyDSPConvolver]) {
        NSString *path = libraryFile(SGDSPFileImpulseResponse, effect, on);
        if (on && !path) {
            SGDSPEngineSetConvolver(engine, false, NULL, 0, error, sizeof error);
            return;
        }
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        ok = SGDSPEngineSetConvolver(engine, on, path.fileSystemRepresentation, (int)SGDSPNumber(SGKeyDSPConvolverMode), error, sizeof error);
        what = [NSString stringWithFormat:@"convolver %@%@", onOff(on), on ? [NSString stringWithFormat:@", %@ read in %.0f ms",
                choice(SGDSPConvolverModeNames(), SGKeyDSPConvolverMode), (CFAbsoluteTimeGetCurrent() - start) * 1000] : @""];
    } else if ([effect isEqualToString:SGKeyDSPDDC]) {
        NSString *path = libraryFile(SGDSPFileDDC, effect, on);
        if (on && !path) {
            SGDSPEngineSetDDC(engine, false, NULL, error, sizeof error);
            return;
        }
        NSData *text = on ? textFile(path) : nil;
        ok = SGDSPEngineSetDDC(engine, on, text.bytes, error, sizeof error);
        what = [NSString stringWithFormat:@"DDC %@", onOff(on)];
    } else if ([effect isEqualToString:SGKeyDSPLiveprog]) {
        NSString *path = libraryFile(SGDSPFileLiveprog, effect, on);
        if (on && !path) {
            SGDSPEngineSetLiveprog(engine, false, NULL, error, sizeof error);
            return;
        }
        NSData *script = on ? textFile(path) : nil;
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        ok = SGDSPEngineSetLiveprog(engine, on, script.bytes, error, sizeof error);
        what = [NSString stringWithFormat:@"Liveprog %@%@", onOff(on), on ? [NSString stringWithFormat:@", compiled in %.0f ms",
                (CFAbsoluteTimeGetCurrent() - start) * 1000] : @""];
    } else if ([effect isEqualToString:SGKeyDSPReverb]) {
        SGDSPEngineSetReverb(engine, on, (int)SGDSPNumber(SGKeyDSPReverbPreset), (float)SGDSPNumber(SGKeyDSPReverbAmount));
        what = [NSString stringWithFormat:@"reverb %@, %@", onOff(on), choice(SGDSPReverbPresetNames(), SGKeyDSPReverbPreset)];
    } else if ([effect isEqualToString:SGKeyDSPStereoWide]) {
        double level = SGDSPNumber(SGKeyDSPStereoWideLevel);
        SGDSPEngineSetStereoWide(engine, on && level != 50, level);
        what = [NSString stringWithFormat:@"stereo widening %@, %.0f%%", onOff(on), level];
    } else if ([effect isEqualToString:SGKeyDSPCrossfeed]) {
        SGDSPEngineSetCrossfeed(engine, on, (int)SGDSPNumber(SGKeyDSPCrossfeedMode));
        what = [NSString stringWithFormat:@"crossfeed %@, %@", onOff(on), choice(SGDSPCrossfeedModeNames(), SGKeyDSPCrossfeedMode)];
    } else if ([effect isEqualToString:SGKeyDSPTube]) {
        double drive = SGDSPNumber(SGKeyDSPTubeDrive);
        SGDSPEngineSetTube(engine, on, drive);
        what = [NSString stringWithFormat:@"analog modeling %@, %.1f dB", onOff(on), drive];
    } else if ([effect isEqualToString:SGKeyDSPAmbient]) {
        double level = SGDSPNumber(SGKeyDSPAmbientLevel);
        SGDSPEngineSetAmbient(engine, on, (int)SGDSPNumber(SGKeyDSPAmbientSound), level);
        what = [NSString stringWithFormat:@"ambient sound %@, %@, %.0f%%", onOff(on), choice(SGDSPAmbientSoundNames(), SGKeyDSPAmbientSound), level];
    } else {
        return;
    }
    setError(effect, ok ? nil : @(error));
    if (ok) SGLog(@"dsp: %@", what);
}

static NSString *const kSlotKeys[SlotCount] = {
    [SlotBass] = SGKeyDSPBass, [SlotEqualizer] = SGKeyDSPEqualizer, [SlotGraphicEq] = SGKeyDSPGraphicEq,
    [SlotDDC] = SGKeyDSPDDC, [SlotCompander] = SGKeyDSPCompander, [SlotTube] = SGKeyDSPTube,
    [SlotLiveprog] = SGKeyDSPLiveprog, [SlotWide] = SGKeyDSPStereoWide, [SlotCrossfeed] = SGKeyDSPCrossfeed,
    [SlotConvolver] = SGKeyDSPConvolver, [SlotReverb] = SGKeyDSPReverb, [SlotAmbient] = SGKeyDSPAmbient,
};

static unsigned slotMask(NSString *effect) {
    for (int s = 0; s < SlotCount; s++) if ([effect isEqualToString:kSlotKeys[s]]) return 1u << s;
    return 0;
}

static void reportFault(SGDSPEngine *engine, NSString *effect) {
    const char *reason = [effect isEqualToString:SGKeyDSPLiveprog] ? SGDSPEngineLiveprogError(engine) : NULL;
    setError(effect, reason ? @(reason) : @"This effect produced non-finite audio and was turned off.");
}

static void applyEffect(SGDSPEngine *engine, NSString *effect) {
    if (SGDSPEngineReadStats(engine, false).numericalFaults & slotMask(effect)) {
        reportFault(engine, effect);
        return;
    }
    setEffect(engine, effect, SGDSPSwitch(effect));
}

#pragma mark - the queue: the engine

static dispatch_queue_t applyQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("spotifyglass.dsp", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    return queue;
}

static void applyAll(SGDSPEngine *engine) {
    applyOutput(engine);
    for (NSString *effect in SGDSPEffectSwitches()) applyEffect(engine, effect);
}

// Retire replaced or faulted states without reapplying a failed setting.
static void tend(void) {
    SGDSPEngine *engine = atomic_load(&sg_engine);
    SGDSPEngineCollect(engine);
    static uint64_t blocks;
    static CFAbsoluteTime summarized;
    SGDSPEngineStats stats = SGDSPEngineReadStats(engine, true);
    for (int s = 0; s < SlotCount; s++)
        if (stats.numericalFaults & (1u << s)) reportFault(engine, kSlotKeys[s]);
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (stats.blocks != blocks && now - summarized >= kSummaryEvery) {
        summarized = now;
        SGLog(@"dsp: %llu blocks processed, %llu passed dry while settings changed, %.2f ms a block (%.1f%% of its time), %.2f ms at most",
              stats.blocks - blocks, stats.dry, stats.averageMS, stats.load * 100, stats.peakMS);
        blocks = stats.blocks;
    }
}

// The engine is read out periodically while it runs. With the switch off there is nothing in it to
// read, so the source is suspended rather than left ticking for the rest of the app's life: the engine
// is never freed, and a timer tied to its making would outlive every use of it. Only ever touched from
// applyMaster, which is to say on applyQueue().
static dispatch_source_t sg_tendTimer;
static BOOL sg_tending;

static void setTending(BOOL on) {
    if (!sg_tendTimer || on == sg_tending) return;
    sg_tending = on;
    if (on) dispatch_resume(sg_tendTimer);
    else dispatch_suspend(sg_tendTimer);
}

// The switch and the output's format: the engine made or moved to the output's rate, everything set when
// it was, and the notify let in or kept out. Answers whether every effect was set.
static BOOL applyMaster(void) {
    static BOOL awaitingDrain;
    uint64_t generation = atomic_load_explicit(&sg_restartRequested, memory_order_acquire);
    SGDSPEngine *engine = atomic_load(&sg_engine);
    BOOL on = SGDSPSwitch(SGKeyDSP);
    BOOL reset = atomic_exchange(&sg_offRequested, false);
    if (awaitingDrain) return YES;
    if (!on || reset || atomic_load(&sg_transition) != Live) {
        if (atomic_load(&sg_running) && generation == atomic_load(&sg_restartComplete) && SGPlayerMusicOutputRunning()) {
            int live = Live;
            atomic_compare_exchange_strong(&sg_transition, &live, Draining);
            if (atomic_load(&sg_transition) == Draining) {
                // Only the render thread knows when the last delayed frame has faded.
                // Recheck on the writer after one fade duration, never dispatch from render.
                awaitingDrain = YES;
                double seconds = kSGDSPEngineBlock / SGDSPEngineSampleRate(engine);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), applyQueue(), ^{
                    awaitingDrain = NO;
                    applyMaster();
                });
                return YES;
            }
        }
        // A callback that already fetched renderEffects must not mix after the limiter is removed.
        BOOL wasRunning = atomic_exchange(&sg_running, false);
        SGPlayerSetOutputEffects(NULL);
        SGPlayerSetOutputControl(NO, 0, 0, 100);
        setTending(NO);
        if (!on) {
            if (engine) SGDSPEngineReset(engine);
            if (wasRunning) SGLog(@"dsp: off, Spotify's sound passes as it is");
            return NO;
        }
    }
    double rate = loadDouble(&sg_rateBits);
    if (!SGPlayerMusicOutputRunning() || atomic_load(&sg_outputState) != SGOutputPCM || rate <= 0) {
        atomic_store(&sg_running, false);
        setTending(NO);
        if (engine) SGDSPEngineCollect(engine);
        SGLog(@"dsp: on, waiting for Spotify to start its output");
        return NO;
    }
    BOOL everything = NO;
    if (!engine) {
        engine = SGDSPEngineCreate(rate);
        if (!engine) {
            SGLog(@"dsp: the engine could not be made at %.0f Hz", rate);
            return NO;
        }
        SGLog(@"dsp: engine made at %.0f Hz, blocks of %d frames, so the sound is %.1f ms later", rate, kSGDSPEngineBlock,
              kSGDSPEngineBlock / rate * 1000);
        atomic_store(&sg_engine, engine);
        // A source comes up suspended; setTending below is what starts it.
        sg_tendTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, applyQueue());
        const uint64_t interval = 5 * NSEC_PER_SEC;
        dispatch_source_set_timer(sg_tendTimer, dispatch_time(DISPATCH_TIME_NOW, interval), interval, NSEC_PER_SEC);
        dispatch_source_set_event_handler(sg_tendTimer, ^{
            tend();
        });
        everything = YES;
    } else if (SGDSPEngineSampleRate(engine) != rate) {
        SGDSPEngineSetSampleRate(engine, rate);
        SGLog(@"dsp: the engine follows the output to %.0f Hz", rate);
        everything = YES;
    } else if (!atomic_load(&sg_running) || generation != atomic_load(&sg_restartComplete)) {
        SGDSPEngineReset(engine);
        everything = YES;
    }
    if (everything) {
        applyAll(engine);
        SGDSPEngineRestart(engine);
        atomic_store_explicit(&sg_restartComplete, generation, memory_order_release);
    } else applyOutput(engine);
    if (!SGPlayerMusicOutputRunning() || generation != atomic_load(&sg_restartRequested)) {
        setTending(NO);
        return everything;
    }
    if (!atomic_load(&sg_running)) {
        atomic_store(&sg_transition, Live);
        atomic_store_explicit(&sg_running, true, memory_order_release);
        SGLog(@"dsp: on");
    }
    setTending(YES);
    SGPlayerSetOutputEffects(renderEffects);
    return everything;
}

static os_unfair_lock sg_pendingLock = OS_UNFAIR_LOCK_INIT;
static NSMutableOrderedSet<NSString *> *sg_pending;
static BOOL sg_drainScheduled;
static unsigned sg_userChanges;

static void drain(void) {
    os_unfair_lock_lock(&sg_pendingLock);
    NSArray<NSString *> *effects = sg_pending.array;
    unsigned userChanges = sg_userChanges;
    sg_userChanges = 0;
    sg_pending = nil;
    sg_drainScheduled = NO;
    os_unfair_lock_unlock(&sg_pendingLock);
    // Consume explicit intent before a master/rate update can applyAll and return.
    // Output notifications enqueue only SGKeyDSP and never clear quarantine.
    SGDSPEngine *engine = atomic_load(&sg_engine);
    if (userChanges & (1u << SlotLiveprog)) SGDSPEngineLiveprogUserChange(engine);
    if (engine && userChanges) {
        unsigned retry = userChanges & SGDSPEngineReadStats(engine, false).numericalFaults;
        for (int s = 0; s < SlotCount; s++)
            if (retry & (1u << s)) setEffect(engine, kSlotKeys[s], NO);
    }
    if ([effects containsObject:SGKeyDSP] && applyMaster()) return;
    if (!engine || !SGDSPSwitch(SGKeyDSP)) {
        for (NSString *effect in effects) if (userChanges & slotMask(effect)) setError(effect, nil);
        return;
    }
    for (NSString *effect in effects) {
        if (![effect isEqualToString:SGKeyDSP]) applyEffect(engine, effect);
    }
}

void SGDSPApply(NSString *effect) {
    if (!effect) return;
    // An off/on pair may coalesce into one drain that sees only the final on setting.
    if ([effect isEqualToString:SGKeyDSP] && !SGDSPSwitch(SGKeyDSP))
        atomic_store(&sg_offRequested, true);
    os_unfair_lock_lock(&sg_pendingLock);
    if (!sg_pending) sg_pending = [NSMutableOrderedSet orderedSet];
    [sg_pending addObject:effect];
    if (![effect isEqualToString:SGKeyDSP] && !SGDSPFollowingPreset()) sg_userChanges |= slotMask(effect);
    BOOL schedule = !sg_drainScheduled;
    sg_drainScheduled = YES;
    os_unfair_lock_unlock(&sg_pendingLock);
    if (schedule) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kApplyAfter * NSEC_PER_SEC)), applyQueue(), ^{
        drain();
    });
}

#pragma mark - what the page shows

NSString *SGDSPStatus(void) {
    if (!SGDSPSwitch(SGKeyDSP)) return SGL(@"common.off", @"Off");
    if (atomic_load(&sg_outputState) == SGOutputUnsupported) return SGL(@"settings.audioeffects.status.unsupported_output", @"Spotify's output is in a format the engine does not take");
    SGDSPEngine *engine = atomic_load(&sg_engine);
    if (!sg_reachable) return SGL(@"settings.audioeffects.status.unreachable", @"Unavailable: Spotify's output could not be reached");
    if (!engine || !atomic_load(&sg_running)) return SGL(@"settings.audioeffects.status.waiting_for_playback", @"Waiting for Spotify to play");
    double rate = SGDSPEngineSampleRate(engine);
    double load = SGDSPEngineReadStats(engine, false).load;
    return [NSString stringWithFormat:SGL(@"settings.audioeffects.status.running_format", @"Running at %@ kHz, %.1f%% load"), [NSString stringWithFormat:@"%g", rate / 1000], load * 100];
}

void SGDSPEqualizerResponse(NSArray<NSNumber *> *gains, NSInteger count, double *frequencies, double *decibels) {
    if (count <= 0 || !frequencies || !decibels) return;
    double values[15] = {0};
    for (NSUInteger i = 0; i < 15 && i < gains.count; i++) values[i] = gains[i].doubleValue;
    SGDSPEngineEqualizerCurve(SGDSPEqualizerFrequencies, values, (int)count, frequencies, decibels);
}

void SGDSPCompanderResponse(NSArray<NSNumber *> *gains, NSInteger count, double *frequencies, double *values) {
    if (count <= 0 || !frequencies || !values) return;
    double bands[7] = {0};
    for (NSUInteger i = 0; i < 7 && i < gains.count; i++) bands[i] = gains[i].doubleValue;
    SGDSPEngineCompanderCurve(SGDSPCompanderFrequencies, bands, (int)count, frequencies, values);
}

// The output audio goes to now, for the corrections remembered per output (AutoEq.m).
static void followRoute(void) {
    AVAudioSessionPortDescription *port = AVAudioSession.sharedInstance.currentRoute.outputs.firstObject;
    if (port) SGAutoEqOutputChanged(port.UID, port.portName);
}

%ctor {
    // Posted on the audio session's thread: handed to main without waiting, so it cannot deadlock against main.
    [NSNotificationCenter.defaultCenter addObserverForName:AVAudioSessionRouteChangeNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{ followRoute(); });
    }];
    dispatch_async(dispatch_get_main_queue(), ^{
        followRoute();
    });
    sg_reachable = SGPlayerWatchMusicOutput(listenTo);
    if (!sg_reachable) {
        SGLog(@"dsp: Spotify's output cannot be reached, the effects cannot reach its sound");
        return;
    }
    SGLog(@"dsp: listening for Spotify's output unit (%@)", SGDSPSwitch(SGKeyDSP) ? @"on" : @"off");
}

static void applyStartedOutput(void) {
    followRoute();
    SGDSPApply(SGKeyDSP);
}
