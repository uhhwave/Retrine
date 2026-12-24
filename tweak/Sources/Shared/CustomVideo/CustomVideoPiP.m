#import "CustomVideoPiP.h"
#import "Shared/Player/PlayerState.h"

static const CMTimeScale kClockScale = 1000;
static const CMTimeScale kFrameUpdatesPerSecond = 60;
static const double kSeekDeadlineSeconds = 2;
static const double kSeekArrivalToleranceSeconds = 0.75;
static char possibleContext;

@interface SGCustomVideoPiP () <AVPlayerItemOutputPullDelegate>
@end

// AVPlayerLayer PiP controls AVPlayer directly. A sample-buffer source gives Spotify
// explicit play/pause and relative seek requests; AVKit supplies no track buttons.
@implementation SGCustomVideoPiP {
    AVPlayerItemVideoOutput *_output;
    id _frames;
    CMTimebaseRef _clock;
    double _duration, _seekTarget;
    void (^_seekCompletion)(void);
}

+ (Class)layerClass { return AVSampleBufferDisplayLayer.class; }

- (instancetype)initWithControllerClass:(Class)controllerClass {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.userInteractionEnabled = NO;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    AVSampleBufferDisplayLayer *layer = (id)self.layer;
    if (CMTimebaseCreateWithSourceClock(NULL, CMClockGetHostTimeClock(), &_clock) != noErr) return nil;
    layer.controlTimebase = _clock;
    AVPictureInPictureControllerContentSource *source = [[AVPictureInPictureControllerContentSource alloc]
        initWithSampleBufferDisplayLayer:layer playbackDelegate:self];
    _controller = [[controllerClass alloc] initWithContentSource:source];
    [_controller addObserver:self forKeyPath:@"pictureInPicturePossible" options:0 context:&possibleContext];
    return _controller ? self : nil;
}

- (void)dealloc {
    [_controller removeObserver:self forKeyPath:@"pictureInPicturePossible" context:&possibleContext];
    self.player = nil;
    if (_clock) CFRelease(_clock);
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &possibleContext) {
        [super observeValueForKeyPath:path ofObject:object change:change context:context];
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.availabilityChanged) self.availabilityChanged();
    });
}

- (void)setPlayer:(AVPlayer *)player {
    if (player == _player) return;
    [self completeSeek];
    if (_frames) [_player removeTimeObserver:_frames];
    _frames = nil;
    if (_output) {
        [_player.currentItem removeOutput:_output];
        // A new track can start at or before the queued timestamps. Keep the
        // current image visible until its replacement is decoded.
        [self.renderer flush];
    }
    _output = nil;
    _player = player;
    _primed = NO;
#if SG_DRIVER
    CVPixelBufferRelease(_lastFrame);
    _lastFrame = NULL;
#endif
    if (!player) return;
    _output = [[AVPlayerItemVideoOutput alloc] initWithPixelBufferAttributes:@{
        (id)kCVPixelBufferIOSurfacePropertiesKey: @{}
    }];
    [player.currentItem addOutput:_output];
    [_output setDelegate:self queue:dispatch_get_main_queue()];
    [_output requestNotificationOfMediaDataChangeWithAdvanceInterval:0];
    [self observeFrames];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_primed) [self displayFrame];
}

- (void)outputMediaDataWillChange:(AVPlayerItemOutput *)output {
    if (output == _output) [self displayFrame];
}

- (void)setAcceptingCommands:(BOOL)accepting {
    _acceptingCommands = accepting;
    if (!accepting) [self completeSeek];
    [self observeFrames];
}

- (void)observeFrames {
    if (_frames) [_player removeTimeObserver:_frames];
    _frames = nil;
    if (!_player || (_primed && !_acceptingCommands)) return;
    // A display link stops with the foreground scene. Observe the decoder's clock instead.
    __weak typeof(self) weak = self;
    _frames = [_player addPeriodicTimeObserverForInterval:CMTimeMake(1, kFrameUpdatesPerSecond)
        queue:dispatch_get_main_queue() usingBlock:^(CMTime time) { [weak displayFrame]; }];
}

- (id<AVQueuedSampleBufferRendering>)renderer {
    AVSampleBufferDisplayLayer *layer = (id)self.layer;
    if (@available(iOS 17.0, *)) return layer.sampleBufferRenderer;
    return layer;
}

- (AVQueuedSampleBufferRenderingStatus)sampleLayerStatus {
    AVSampleBufferDisplayLayer *layer = (id)self.layer;
    if (@available(iOS 17.0, *)) return layer.sampleBufferRenderer.status;
    return layer.status;
}

- (void)displayFrame {
    // Adding a layer to its window can discard a frame consumed offscreen, with no
    // replacement coming for a paused item.
    if (!_acceptingCommands && (!self.window || CGRectIsEmpty(self.bounds))) return;
    id<AVQueuedSampleBufferRendering> renderer = self.renderer;
    if (self.sampleLayerStatus == AVQueuedSampleBufferRenderingStatusFailed) [renderer flush];
    CMTime time = _player.currentTime;
    if (!renderer.readyForMoreMediaData || ![_output hasNewPixelBufferForItemTime:time]) return;
    CVPixelBufferRef pixel = [_output copyPixelBufferForItemTime:time itemTimeForDisplay:NULL];
    if (!pixel) return;
    CMVideoFormatDescriptionRef format = NULL;
    CMSampleBufferRef frame = NULL;
    // These are already decoded, current pixels. Schedule them on the layer's
    // Spotify timebase; AVFoundation discourages DisplayImmediately with a timebase.
    CMSampleTimingInfo timing = {kCMTimeInvalid, CMTimebaseGetTime(_clock), kCMTimeInvalid};
    OSStatus status = CMVideoFormatDescriptionCreateForImageBuffer(NULL, pixel, &format);
    if (status == noErr) status = CMSampleBufferCreateReadyWithImageBuffer(NULL, pixel, format, &timing, &frame);
    CVPixelBufferRelease(pixel);
    if (format) CFRelease(format);
    if (status != noErr) return;
    [renderer enqueueSampleBuffer:frame];
#if SG_DRIVER
    _enqueuedFrames++;
    CVPixelBufferRelease(_lastFrame);
    _lastFrame = CVPixelBufferRetain(CMSampleBufferGetImageBuffer(frame));
    _lastFramePTS = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(frame));
#endif
    CFRelease(frame);
    if (!_primed) {
        _primed = YES;
        if (!_acceptingCommands) [self observeFrames];
        if (_availabilityChanged) _availabilityChanged();
    }
}

#if SG_DRIVER
// Read a sparse luma grid only on inspection, never lock the decoder on every frame.
- (NSNumber *)lastFrameLuma {
    CVPixelBufferRef pixel = _lastFrame;
    if (!pixel) return nil;
    OSType type = CVPixelBufferGetPixelFormatType(pixel);
    BOOL bgra = type == kCVPixelFormatType_32BGRA;
    BOOL tenBit = type == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange || type == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange;
    if (!bgra && !tenBit && type != kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange &&
        type != kCVPixelFormatType_420YpCbCr8BiPlanarFullRange) return nil;
    if (CVPixelBufferLockBaseAddress(pixel, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess) return nil;
    const uint8_t *base = bgra ? CVPixelBufferGetBaseAddress(pixel) : CVPixelBufferGetBaseAddressOfPlane(pixel, 0);
    size_t stride = bgra ? CVPixelBufferGetBytesPerRow(pixel) : CVPixelBufferGetBytesPerRowOfPlane(pixel, 0);
    const size_t grid = 8;
    double total = 0;
    for (size_t y = 0; y < grid; y++) {
        const uint8_t *row = base + stride * ((2 * y + 1) * CVPixelBufferGetHeight(pixel) / (2 * grid));
        for (size_t x = 0; x < grid; x++) {
            size_t i = (2 * x + 1) * CVPixelBufferGetWidth(pixel) / (2 * grid);
            if (bgra) total += 0.0722 * row[4*i] + 0.7152 * row[4*i+1] + 0.2126 * row[4*i+2];
            else total += tenBit ? ((const uint16_t *)row)[i] >> 8 : row[i];
        }
    }
    CVPixelBufferUnlockBaseAddress(pixel, kCVPixelBufferLock_ReadOnly);
    return @(total / (grid * grid));
}
#endif

- (void)updatePosition:(double)position duration:(double)duration rate:(double)rate {
    if (!isfinite(position)) return;
    BOOL changed = CMTimebaseGetRate(_clock) != rate || duration != _duration;
    _duration = duration;
    CMTimebaseSetTime(_clock, CMTimeMakeWithSeconds(position, kClockScale));
    CMTimebaseSetRate(_clock, rate);
    [self displayFrame];
    if (_seekCompletion && !SGPlayerState().isLoading && fabs(position - _seekTarget) <= kSeekArrivalToleranceSeconds) [self completeSeek];
    if (changed) [_controller invalidatePlaybackState];
}

- (BOOL)pictureInPictureControllerShouldProhibitBackgroundAudioPlayback:(AVPictureInPictureController *)controller {
    return NO;
}

- (void)pictureInPictureController:(AVPictureInPictureController *)controller setPlaying:(BOOL)playing {
    if (!_acceptingCommands || !_player) return;
    id<SPTPlayer> player = SGPlayerInstance();
    SPTPlayerState *state = SGPlayerState();
    if (!state) return;
    if (playing && state.isPaused) [player resume:nil];
    else if (!playing && !state.isPaused) [player pause:nil];
}

- (BOOL)pictureInPictureControllerIsPlaybackPaused:(AVPictureInPictureController *)controller {
    return !_clock || CMTimebaseGetRate(_clock) == 0;
}

- (CMTimeRange)pictureInPictureControllerTimeRangeForPlayback:(AVPictureInPictureController *)controller {
    double time = CMTimeGetSeconds(CMTimebaseGetTime(_clock));
    double end = MAX(_duration, time + 1);
    return CMTimeRangeMake(kCMTimeZero, CMTimeMakeWithSeconds(end, kClockScale));
}

- (void)pictureInPictureController:(AVPictureInPictureController *)controller didTransitionToRenderSize:(CMVideoDimensions)size {
}

- (void)pictureInPictureController:(AVPictureInPictureController *)controller skipByInterval:(CMTime)interval
                completionHandler:(void (^)(void))completion {
    SPTPlayerState *state = SGPlayerState();
    double delta = CMTimeGetSeconds(interval);
    double position = _seekCompletion ? _seekTarget : state.isPlaying && !state.isPaused ? state.position : state.positionAsOfTimestamp;
    id<SPTPlayer> player = SGPlayerInstance();
    if (!_acceptingCommands || !_player || ![player respondsToSelector:@selector(seekTo:)] ||
        !isfinite(delta) || !isfinite(position) || !isfinite(state.duration) || state.duration <= 0) {
        completion();
        return;
    }
    [self completeSeek];
    _seekTarget = MIN(state.duration, MAX(0, position + delta));
    _seekCompletion = [completion copy];
    // A rejected Spotify seek may never publish a position. AVKit still requires an acknowledgement.
    [self performSelector:@selector(completeSeek) withObject:nil afterDelay:kSeekDeadlineSeconds];
    [player seekTo:_seekTarget];
}

- (void)completeSeek {
    if (!_seekCompletion) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(completeSeek) object:nil];
    void (^completion)(void) = _seekCompletion;
    _seekCompletion = nil;
    completion();
}
@end
