#import "RadioStream.h"
#import "RadioPlacement.h"
#import "Core/SGUIMode.h"
#import "Shared/Player/PlayerState.h"

NSNotificationName const SGRRadioDidChange = @"SGRRadioDidChange";

__attribute__((constructor)) static void observePlacement(void) {
    if (!SGRedesignedUI()) return;
    __block SGRRadioPlacement previous = SGRRadioLocation();
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRRadioPlacement next = SGRRadioLocation();
            if (previous == next) return;
            previous = next;
            [NSNotificationCenter.defaultCenter postNotificationName:SGRRadioPlacementChanged object:nil];
        });
    }];
}

static BOOL spotifyActive(SPTPlayerState *state) {
    return !state.isPaused && (state.isPlaying || state.isLoading);
}

static id<SPTPlayer> spotifyPlayer(void) {
    id<SPTPlayer> source = SGPublishedPlayer();
    return [source respondsToSelector:@selector(pause:)] ? source : SGPlayerInstance();
}

static BOOL spotifyBusy(void) {
    id<SPTPlayer> player = spotifyPlayer();
    return spotifyActive(SGPlayerState()) || ([player respondsToSelector:@selector(state)] && spotifyActive(player.state));
}

@interface SGRRadioPlayer () <SGPlayerStateObserver>
@end

@implementation SGRRadioPlayer {
    SGRRadioStream *_stream;
    NSUInteger _source;
    NSTimer *_deadline;
}

+ (instancetype)shared {
    static SGRRadioPlayer *player;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        player = [SGRRadioPlayer new];
        SGAddPlayerStateObserver(player);
        [NSNotificationCenter.defaultCenter addObserver:player selector:@selector(placementChanged:) name:SGRRadioPlacementChanged object:nil];
    });
    return player;
}

- (void)placementChanged:(NSNotification *)note {
    if (SGRRadioLocation() == SGRRadioDisabled) [self stop];
}

- (BOOL)active {
    return _state == SGRRadioWaitingForSpotify || _state == SGRRadioBuffering || _state == SGRRadioPlaying;
}

- (void)publish {
    [NSNotificationCenter.defaultCenter postNotificationName:SGRRadioDidChange object:self];
}

- (void)closeStream {
    SGRRadioStream *stream = _stream;
    _stream = nil;
    if (stream) [stream closeRestoringAudioCategory:!spotifyBusy()];
    _track = nil;
}

- (void)enter:(SGRRadioState)state {
    [_deadline invalidate];
    _deadline = nil;
    _state = state;
    if (state == SGRRadioWaitingForSpotify || state == SGRRadioBuffering) {
        // A pause command may never publish a reply, and a silent live socket may never fail.
        NSTimeInterval pauseReplySeconds = 6, bufferSeconds = 20;
        NSTimeInterval seconds = state == SGRRadioWaitingForSpotify ? pauseReplySeconds : bufferSeconds;
        _deadline = [NSTimer scheduledTimerWithTimeInterval:seconds repeats:NO block:^(NSTimer *timer) {
            if (state == SGRRadioWaitingForSpotify) [self enter:SGRRadioFailed];
            else [self stream:self->_stream changed:SGRRadioFailed];
        }];
    }
    [self publish];
}

- (void)connect {
    if (SGRRadioLocation() == SGRRadioDisabled || spotifyBusy()) {
        [self stop];
        return;
    }
    SGRRadioStream *stream = [SGRRadioStream new];
    _stream = stream;
    [self enter:SGRRadioBuffering];
    if (stream == _stream && self.active) [stream start:_station.streams[_source] station:_station.name];
}

- (void)play:(SGRStation *)station {
    if (!station || SGRRadioLocation() == SGRRadioDisabled) return;
    [self closeStream];
    _station = station;
    _source = 0;
    if (!spotifyBusy()) {
        [self connect];
        return;
    }
    id<SPTPlayer> player = spotifyPlayer();
    if (![player respondsToSelector:@selector(pause:)]) {
        [self enter:SGRRadioFailed];
        return;
    }
    [self enter:SGRRadioWaitingForSpotify];
    if (_state == SGRRadioWaitingForSpotify) [player pause:nil];
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (state != SGPlayerState() || !_station) return;
    if (_state == SGRRadioWaitingForSpotify) {
        if (state && !spotifyBusy()) [self connect];
    } else if (spotifyActive(state)) [self stop];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    // Every publication is handled before change-only observers, including an unchanged pause reply.
}

- (void)toggle {
    if (self.active) {
        [_stream pause];
        [self enter:SGRRadioPaused];
    } else [self play:_station];
}

- (void)stop {
    if (!_station) return;
    [self closeStream];
    _station = nil;
    [self enter:SGRRadioStopped];
}

- (void)stream:(SGRRadioStream *)stream changed:(SGRRadioState)state {
    if (stream != _stream || !self.active || state == _state) return;
    if (state == SGRRadioFailed) {
        [self closeStream];
        if (++_source < _station.streams.count) {
            [self connect];
            return;
        }
    }
    [self enter:state];
}

- (void)stream:(SGRRadioStream *)stream metadata:(NSString *)track {
    if (stream != _stream || !self.active || [_track isEqual:track]) return;
    _track = track;
    [self publish];
}

- (void)stream:(SGRRadioStream *)stream request:(SGRRadioState)state {
    if (stream != _stream) return;
    if (state == SGRRadioStopped) [self stop];
    else if ((state == SGRRadioPaused && self.active) || (state == SGRRadioPlaying && !self.active)) [self toggle];
}
@end
