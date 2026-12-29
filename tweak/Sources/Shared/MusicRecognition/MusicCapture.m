#import "AudD.h"
#import "Core/SGPrefs.h"
#import "Shared/Player/PlayerState.h"
#import <Network/Network.h>
#import <ShazamKit/ShazamKit.h>

enum { clipSeconds = 8, tapFrames = 2048 };

static void eraseClip(AVAudioPCMBuffer *clip) {
    // A failed conversion may have written samples without publishing a frame length.
    if (clip) SGMusicErasePCM(clip.floatChannelData[0], clip.frameCapacity);
}

// The tap never queues audio. Only the converted mono samples survive until the clip is complete.
@interface SGMusicInput : NSObject
@property (nonatomic, readonly) NSTimeInterval startedAt;
- (instancetype)initWithFormat:(AVAudioFormat *)input;
- (BOOL)append:(AVAudioPCMBuffer *)buffer atTime:(AVAudioTime *)time level:(float *)level complete:(BOOL *)complete;
- (AVAudioPCMBuffer *)take;
@end

@implementation SGMusicInput {
    AVAudioConverter *_converter;
    AVAudioPCMBuffer *_clip;
}
- (instancetype)initWithFormat:(AVAudioFormat *)input {
    if (!(self = [super init])) return nil;
    AVAudioFormat *mono = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:SGMusicSampleRateHz channels:1];
    _converter = [[AVAudioConverter alloc] initFromFormat:input toFormat:mono];
    _clip = [[AVAudioPCMBuffer alloc] initWithPCMFormat:mono frameCapacity:clipSeconds * SGMusicSampleRateHz];
    return _converter && _clip ? self : nil;
}
- (BOOL)append:(AVAudioPCMBuffer *)buffer atTime:(AVAudioTime *)time level:(float *)level complete:(BOOL *)complete {
    @synchronized (self) {
        if (!_clip || _clip.frameLength == _clip.frameCapacity) return YES;
        if (![buffer.format isEqual:_converter.inputFormat]) return NO;
        AVAudioFrameCount frames = ceil(buffer.frameLength * SGMusicSampleRateHz / buffer.format.sampleRate);
        if (!frames) return YES;
        if (!_startedAt) _startedAt = time.isHostTimeValid ? [AVAudioTime secondsForHostTime:time.hostTime] :
            CACurrentMediaTime() - buffer.frameLength / buffer.format.sampleRate;
        AVAudioPCMBuffer *output = [[AVAudioPCMBuffer alloc] initWithPCMFormat:_clip.format frameCapacity:frames];
        __block BOOL supplied = NO;
        @try {
            AVAudioConverterOutputStatus result = [_converter convertToBuffer:output error:NULL
                withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount packets, AVAudioConverterInputStatus *status) {
                    if (supplied) { *status = AVAudioConverterInputStatus_NoDataNow; return nil; }
                    supplied = YES;
                    *status = AVAudioConverterInputStatus_HaveData;
                    return buffer;
                }];
            if (result == AVAudioConverterOutputStatus_Error) return NO;
            AVAudioFrameCount count = MIN(output.frameLength, _clip.frameCapacity - _clip.frameLength);
            *level = SGMusicRMS(output.floatChannelData[0], count);
            memcpy(_clip.floatChannelData[0] + _clip.frameLength, output.floatChannelData[0], count * sizeof(float));
            _clip.frameLength += count;
            *complete = _clip.frameLength == _clip.frameCapacity;
            return YES;
        } @finally {
            eraseClip(output);
        }
    }
}
- (AVAudioPCMBuffer *)take {
    @synchronized (self) {
        AVAudioPCMBuffer *clip = _clip;
        _clip = nil;
        _converter = nil;
        return clip;
    }
}
@end

static BOOL spotifyPlaying(void) {
    SPTPlayerState *state = SGPlayerState();
    return state.isPlaying && !state.isPaused && !SGPlayerPlaybackIsRemote();
}

static AVAudioSessionCategoryOptions captureOptions(AVAudioSession *audio) {
    AVAudioSessionCategoryOptions options = AVAudioSessionCategoryOptionMixWithOthers |
        AVAudioSessionCategoryOptionAllowBluetoothA2DP | AVAudioSessionCategoryOptionAllowAirPlay;
    for (AVAudioSessionPortDescription *output in audio.currentRoute.outputs) {
        // Enabling HFP alongside A2DP would switch active stereo headphones to their call profile.
        if ([output.portType isEqual:AVAudioSessionPortBluetoothHFP]) options |= AVAudioSessionCategoryOptionAllowBluetoothHFP;
        if ([output.portType isEqual:AVAudioSessionPortBuiltInSpeaker]) options |= AVAudioSessionCategoryOptionDefaultToSpeaker;
    }
    return options;
}

@interface SGMusicCaptureSource : NSObject <SGRecognitionSource, SHSessionDelegate>
@end
@implementation SGMusicCaptureSource {
    __weak SGRecognitionSession *_owner;
    NSUInteger _generation;
    nw_path_monitor_t _network;
    BOOL _requested, _tapped, _keepAudio, _changedCategory, _activated;
    NSMutableArray *_observers;
    AVAudioEngine *_engine;
    AVAudioSession *_audio;
    AVAudioSessionCategory _category;
    AVAudioSessionMode _mode;
    AVAudioSessionCategoryOptions _options;
    SGMusicInput *_input;
    SHSession *_shazam;
    NSMutableData *_wav;
    SGAudDTransfer *_transfer;
}
- (void)finish:(SGMusicState)state match:(SGMusicMatch *)match {
    [_owner finish:state match:match generation:_generation];
}
- (void)requestPermission {
    __weak SGMusicCaptureSource *weak = self;
    void (^reply)(BOOL) = ^(BOOL granted) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGMusicCaptureSource *source = weak;
            if (!source) return;
            UIApplicationState state = UIApplication.sharedApplication.applicationState;
            if (state == UIApplicationStateBackground) [source finish:SGMusicReady match:nil];
            else [source->_owner permission:granted active:state == UIApplicationStateActive generation:source->_generation];
        });
    };
    if (@available(iOS 17, *)) {
        AVAudioApplicationRecordPermission value = AVAudioApplication.sharedInstance.recordPermission;
        if (value == AVAudioApplicationRecordPermissionUndetermined) {
            [_owner requestingPermission:_generation];
            [AVAudioApplication requestRecordPermissionWithCompletionHandler:reply];
        } else reply(value == AVAudioApplicationRecordPermissionGranted);
    } else {
        AVAudioSession *audio = AVAudioSession.sharedInstance;
        if (audio.recordPermission == AVAudioSessionRecordPermissionUndetermined) {
            [_owner requestingPermission:_generation];
            [audio requestRecordPermission:reply];
        } else reply(audio.recordPermission == AVAudioSessionRecordPermissionGranted);
    }
}
- (void)prepare:(SGRecognitionSession *)session generation:(NSUInteger)generation {
    _owner = session;
    _generation = generation;
    __weak SGMusicCaptureSource *weak = self;
    _observers = [NSMutableArray array];
    for (NSString *event in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                              UIApplicationDidBecomeActiveNotification]) {
        SGMusicActivity activity = [event isEqual:UIApplicationWillResignActiveNotification] ? SGMusicInactive :
            [event isEqual:UIApplicationDidEnterBackgroundNotification] ? SGMusicBackground : SGMusicActive;
        [_observers addObject:[NSNotificationCenter.defaultCenter addObserverForName:event object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) {
                SGMusicCaptureSource *source = weak;
                if (source) [source->_owner activity:activity generation:generation];
            }]];
    }
    _network = nw_path_monitor_create();
    nw_path_monitor_set_queue(_network, dispatch_get_main_queue());
    nw_path_monitor_set_update_handler(_network, ^(nw_path_t path) {
        SGMusicCaptureSource *source = weak;
        if (!source || !source->_owner) return;
        if (nw_path_get_status(path) != nw_path_status_satisfied) { [source finish:SGMusicOffline match:nil]; return; }
        if (source->_requested) return;
        source->_requested = YES;
        [source requestPermission];
    });
    nw_path_monitor_start(_network);
}
- (BOOL)listen:(SGMusicEngine)engine keepAudio:(BOOL)keepAudio {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    _keepAudio = keepAudio;
    _audio = AVAudioSession.sharedInstance;
    _category = _audio.category;
    _mode = _audio.mode;
    _options = _audio.categoryOptions;
    AVAudioSessionCategoryOptions options = captureOptions(_audio);
    if (![_category isEqual:AVAudioSessionCategoryPlayAndRecord] || ![_mode isEqual:AVAudioSessionModeDefault] || _options != options) {
        _changedCategory = [_audio setCategory:AVAudioSessionCategoryPlayAndRecord mode:AVAudioSessionModeDefault options:options error:NULL];
        if (!_changedCategory) return NO;
    }
    _activated = [_audio setActive:YES error:NULL];
    if (!_activated || !_audio.inputAvailable) return NO;
    _engine = [AVAudioEngine new];
    AVAudioInputNode *node = _engine.inputNode;
    AVAudioFormat *format = [node outputFormatForBus:0];
    if (!format.channelCount || !(format.sampleRate > 0)) return NO;
    SGMusicInput *input = _input = [[SGMusicInput alloc] initWithFormat:format];
    if (!input) return NO;
    __weak SGMusicCaptureSource *weak = self;
    for (NSString *event in @[AVAudioSessionRouteChangeNotification, AVAudioSessionInterruptionNotification,
                              AVAudioSessionMediaServicesWereLostNotification, AVAudioEngineConfigurationChangeNotification]) {
        id object = [event isEqual:AVAudioEngineConfigurationChangeNotification] ? _engine : _audio;
        [_observers addObject:[NSNotificationCenter.defaultCenter addObserverForName:event object:object queue:nil
            usingBlock:^(NSNotification *note) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    SGMusicCaptureSource *source = weak;
                    if (!source || !source->_engine) return;
                    if ([event isEqual:AVAudioSessionRouteChangeNotification] &&
                        [note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue] == AVAudioSessionRouteChangeReasonCategoryChange &&
                        source->_audio.inputAvailable && [source->_audio.category isEqual:AVAudioSessionCategoryPlayAndRecord]) return;
                    [source finish:SGMusicError match:nil];
                });
            }]];
    }
    @try {
        [node installTapOnBus:0 bufferSize:tapFrames format:nil block:^(AVAudioPCMBuffer *buffer, AVAudioTime *time) {
            @autoreleasepool {
                float level = 0;
                BOOL complete = NO;
                BOOL ok = [input append:buffer atTime:time level:&level complete:&complete];
                dispatch_async(dispatch_get_main_queue(), ^{
                    SGMusicCaptureSource *source = weak;
                    if (!source || source->_input != input) return;
                    SGRecognitionSession *session = source->_owner;
                    if (session.generation != source->_generation) return;
                    if (!ok) { [source finish:SGMusicError match:nil]; return; }
                    if (session.meter) session.meter(level);
                    if (complete) [session captured:source->_generation startedAt:input.startedAt];
                });
            }
        }];
        _tapped = YES;
        id<SPTPlayer> player = SGPlayerInstance();
        if (SGEnabled(SGKeyMusicPause) && spotifyPlaying() && [player respondsToSelector:@selector(pause:)])
            [player pause:nil];
        if (![_engine startAndReturnError:NULL]) return NO;
    } @catch (NSException *exception) {
        // AVAudioEngine raises if the hardware format changes between inspection and tap installation.
        return NO;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, SGMusicMaxSeconds * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        SGMusicCaptureSource *source = weak;
        if (source && source->_engine) [source finish:SGMusicMiss match:nil];
    });
    return YES;
}
- (void)stopAudio {
    if (_tapped) [_engine.inputNode removeTapOnBus:0];
    _tapped = NO;
    [_engine stop];
    [_engine reset];
    _engine = nil;
    if (_audio) {
        if (_activated && !spotifyPlaying())
            [_audio setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:NULL];
        if (_changedCategory) [_audio setCategory:_category mode:_mode options:_options error:NULL];
        _activated = _changedCategory = NO;
        _audio = nil;
    }
}
- (void)cancel {
    _owner = nil;
    for (id observer in _observers) [NSNotificationCenter.defaultCenter removeObserver:observer];
    _observers = nil;
    if (_network) nw_path_monitor_cancel(_network);
    _network = nil;
    [self stopAudio];
    eraseClip([_input take]);
    _input = nil;
    _shazam.delegate = nil;
    _shazam = nil;
    [_transfer cancel];
    _transfer = nil;
    SGMusicErase(_wav);
    _wav = nil;
}
- (void)identify:(SGMusicEngine)engine {
    __weak SGMusicCaptureSource *weak = self;
    AVAudioPCMBuffer *clip = [_input take];
    _input = nil;
    if (clip && _keepAudio) _wav = SGMusicWAV(clip.floatChannelData[0], clip.frameLength);
    if (engine == SGMusicShazam) {
        SHSignatureGenerator *generator = [SHSignatureGenerator new];
        BOOL appended = [generator appendBuffer:clip atTime:nil error:NULL];
        eraseClip(clip);
        if (!appended) { [self finish:SGMusicError match:nil]; return; }
        _shazam = [SHSession new];
        _shazam.delegate = self;
        [_shazam matchSignature:generator.signature];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, SGMusicMaxSeconds * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            SGMusicCaptureSource *source = weak;
            if (source && source->_shazam) [source finish:SGMusicUnavailable match:nil];
        });
        return;
    }
    eraseClip(clip);
    _shazam.delegate = nil;
    _shazam = nil;
    _transfer = [SGAudDTransfer new];
    [_transfer send:_wav token:SGMusicToken() completion:^(SGMusicState result, SGMusicMatch *match) {
        SGMusicCaptureSource *source = weak;
        if (!source) return;
        [source finish:result match:match];
    }];
    _wav = nil;
}
- (void)session:(SHSession *)session didFindMatch:(SHMatch *)match {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (session != self->_shazam) return;
        SHMatchedMediaItem *item = match.mediaItems.firstObject;
        if (!item.title.length || !item.artist.length) { [self finish:SGMusicMiss match:nil]; return; }
        SGMusicMatch *song = [SGMusicMatch new];
        song.title = item.title;
        song.artist = item.artist;
        id album = item[@"album"];
        if ([album isKindOfClass:NSString.class]) song.album = album;
        song.isrc = item.isrc;
        song.artworkURL = item.artworkURL;
        song.offset = item.predictedCurrentMatchOffset;
        song.matchedAt = CACurrentMediaTime();
        [self finish:SGMusicMatched match:song];
    });
}
- (void)session:(SHSession *)session didNotFindMatchForSignature:(SHSignature *)signature error:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (session != self->_shazam) return;
        SGMusicState state = !error ? SGMusicMiss : SGMusicOfflineError(error) ? SGMusicOffline : SGMusicUnavailable;
        if ([error.domain isEqual:SHErrorDomain] && (error.code == SHErrorCodeSignatureInvalid ||
            error.code == SHErrorCodeSignatureDurationInvalid || error.code == SHErrorCodeInvalidAudioFormat ||
            error.code == SHErrorCodeAudioDiscontinuity)) state = SGMusicError;
        [self finish:state match:nil];
    });
}
@end

id<SGRecognitionSource> SGMusicCapture(void) { return [SGMusicCaptureSource new]; }
