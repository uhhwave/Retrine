#import "CustomVideoPlayback.h"

static const double kDriftSeconds = 0.25, kClockIntervalSeconds = 0.5;
static const CMTimeScale kVideoScale = 600;

// Never pass an audio track to AVPlayer, including while it is preparing a new item.
static AVPlayerItem *pictureOnly(NSURL *file) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:file options:nil];
    AVAssetTrack *source = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    if (!asset.playable || !source || !CMTIME_IS_NUMERIC(source.timeRange.duration) ||
        CMTimeCompare(source.timeRange.duration, kCMTimeZero) <= 0) return nil;
    AVMutableComposition *picture = [AVMutableComposition composition];
    AVMutableCompositionTrack *video = [picture addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
    if (![video insertTimeRange:source.timeRange ofTrack:source atTime:source.timeRange.start error:nil]) return nil;
    video.preferredTransform = source.preferredTransform;
    if (CGAffineTransformIsIdentity(video.preferredTransform)) return [AVPlayerItem playerItemWithAsset:picture];
    // Composite once so the PiP pixel output gets the same upright image as AVPlayerLayer.
    picture.naturalSize = CGRectApplyAffineTransform((CGRect){CGPointZero, source.naturalSize}, video.preferredTransform).size;
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:picture];
    item.videoComposition = [AVVideoComposition videoCompositionWithPropertiesOfAsset:picture];
    return item;
}

@implementation SGCustomVideoPlayback {
    SGCustomVideoStore *_store;
    NSURL *_file;
    NSString *_key;
    NSTimer *_clock;
    BOOL _inactive, _background, _awaitingAutomatic, _seeking, _failed;
    double _duration, _seekLatency;
}

- (instancetype)initWithStore:(SGCustomVideoStore *)store {
    if (!(self = [super init])) return nil;
    _store = store;
    _inactive = UIApplication.sharedApplication.applicationState != UIApplicationStateActive;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                              UIApplicationDidBecomeActiveNotification]) {
        [center addObserver:self selector:@selector(activity:) name:name object:nil];
    }
    SGAddPlayerStateObserver(self);
    return self;
}

- (void)activity:(NSNotification *)note {
    BOOL inactive = ![note.name isEqual:UIApplicationDidBecomeActiveNotification];
    if (!_inactive && inactive) _awaitingAutomatic = _automatic && !_floating;
    _inactive = inactive;
    _background = [note.name isEqual:UIApplicationDidEnterBackgroundNotification];
    if (!inactive) _awaitingAutomatic = _restoring = NO;
    [self refresh];
}

- (void)setRestoring:(BOOL)restoring {
    _restoring = restoring && _inactive;
}

- (AVPlayer *)newPlayerWithItem:(AVPlayerItem *)item {
    return [AVPlayer playerWithPlayerItem:item];
}

- (void)stop:(BOOL)failed {
    [_clock invalidate];
    _clock = nil;
    _player.preventsDisplaySleepDuringVideoPlayback = NO;
    [_player pause];
    _player = nil;
    _seeking = NO;
    _seekLatency = 0;
    _failed = failed;
    if (_display) _display(nil, failed);
}

- (void)dealloc {
    [_clock invalidate];
    [_player pause];
}

- (double)seekClock {
    return CACurrentMediaTime();
}

- (BOOL)readyAtPosition:(double)position {
    if (_seeking || _player.currentItem.status != AVPlayerItemStatusReadyToPlay || !isfinite(position)) return NO;
    return fabs(CMTimeGetSeconds(_player.currentTime) - MIN(MAX(0, position), _duration)) <= kDriftSeconds;
}

- (void)sync:(SPTPlayerState *)state correcting:(BOOL)correcting expected:(double)expected {
    AVPlayer *player = _player;
    if (!player) return;
    if (player.status == AVPlayerStatusFailed || player.currentItem.status == AVPlayerItemStatusFailed) {
        [self stop:YES];
        return;
    }
    // AVKit can announce an automatic start after backgrounding. Keep its prepared
    // source, but do not decode or poll indefinitely if iOS declines to start PiP.
    if (_background && _awaitingAutomatic) {
        player.preventsDisplaySleepDuringVideoPlayback = NO;
        [player pause];
        [_clock invalidate];
        _clock = nil;
        return;
    }
    if (!_clock) {
        __weak typeof(self) weak = self;
        _clock = [NSTimer scheduledTimerWithTimeInterval:kClockIntervalSeconds repeats:YES block:^(NSTimer *timer) {
            [weak sync:SGPlayerState()];
        }];
    }
    double speed = [state respondsToSelector:@selector(playbackSpeed)] ? state.playbackSpeed : 1;
    BOOL loading = [state respondsToSelector:@selector(isLoading)] && state.isLoading;
    BOOL playing = state.isPlaying && !state.isPaused && !loading && isfinite(speed) && speed > 0;
    double position = playing ? state.position : state.positionAsOfTimestamp;
    if ((_fullscreen || _floating) && _progress) _progress(position, state.duration, playing ? speed : 0);
    BOOL advancing = playing && isfinite(position) && position < _duration;
    if (!advancing && player.rate != 0) [player pause];
    player.preventsDisplaySleepDuringVideoPlayback = _fullscreen && !_inactive && advancing && player.timeControlStatus == AVPlayerTimeControlStatusPlaying;
    if (!isfinite(position) || _seeking) return;
    double target = MIN(MAX(0, position), _duration);
    double now = CMTimeGetSeconds(player.currentTime);
    BOOL continuous = advancing && isfinite(expected) && fabs(position - expected) <= kDriftSeconds;
    double tolerance = advancing ? kDriftSeconds : 1.0 / kVideoScale;
    if (!(correcting && continuous) && (!isfinite(now) || fabs(now - target) > tolerance)) {
        _seeking = YES;
        double start = [self seekClock];
        if (advancing) target = MIN(target + speed * _seekLatency, _duration);
        __weak typeof(self) weak = self;
        __weak AVPlayer *seeking = player;
        [player seekToTime:CMTimeMakeWithSeconds(target, kVideoScale) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero
            completionHandler:^(BOOL finished) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    SGCustomVideoPlayback *owner = weak;
                    if (!owner || !seeking || owner.player != seeking) return;
                    owner->_seeking = NO;
                    if (!finished) return;
                    double elapsed = [owner seekClock] - start;
                    if (advancing) owner->_seekLatency = elapsed;
                    [owner sync:SGPlayerState() correcting:continuous expected:advancing ? position + speed * elapsed : NAN];
                });
            }];
    }
    if (advancing && player.rate != (float)speed) player.rate = speed;
}

- (void)sync:(SPTPlayerState *)state {
    [self sync:state correcting:NO expected:NAN];
}

- (void)refresh {
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    if (_floating || !_fullscreen) _awaitingAutomatic = NO;
    if (!_fullscreen) _restoring = NO;
    NSURL *file = !_inactive || _floating || _restoring || _awaitingAutomatic ? [_store fileForTrack:uri] : nil;
    if (_inactive && !_floating && _awaitingAutomatic && ![file isEqual:_file]) file = nil;
    NSString *key = file ? SGCustomVideoKey(uri) : nil;
    if (file && !_visible(key)) file = nil;
    if (!file && !_file) return;
    if ([file isEqual:_file]) {
        if (_failed) _display(nil, YES);
        else [self sync:state];
        return;
    }
    _key = key;
    _file = file;
    [self stop:NO];
    if (!file) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        AVPlayerItem *item = pictureOnly(file);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_file != file) return;
            if (!item) {
                [self stop:YES];
                return;
            }
            self->_duration = CMTimeGetSeconds(item.asset.duration);
            AVPlayer *player = [self newPlayerWithItem:item];
            player.muted = YES;
            player.volume = 0;
            player.preventsDisplaySleepDuringVideoPlayback = NO;
            player.allowsExternalPlayback = NO;
            self->_player = player;
            self.display(player, NO);
            [self sync:SGPlayerState()];
        });
    });
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!_file) return;
    if ([_key isEqual:SGCustomVideoKey(SGURIString(state.track.URI))]) [self sync:state];
    else [self refresh];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    [self refresh];
}
@end
