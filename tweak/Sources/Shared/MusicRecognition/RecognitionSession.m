#import "RecognitionSession.h"

@implementation SGMusicMatch
@end

@implementation SGRecognitionSession {
    id<SGRecognitionSource> _source;
    SGMusicEngine _engine;
    BOOL _fallback, _prompting, _pendingGrant;
    NSTimeInterval _clipStart;
}

- (void)dealloc { [_source cancel]; }

- (void)releaseSource {
    ++_generation;
    _prompting = _pendingGrant = NO;
    id<SGRecognitionSource> source = _source;
    _source = nil;
    [source cancel];
}

- (void)cancel {
    [self releaseSource];
    _state = SGMusicReady;
}

- (void)start:(id<SGRecognitionSource>)source engine:(SGMusicEngine)engine authorizedAudD:(BOOL)authorized {
    [self cancel];
    _source = source;
    _engine = engine == SGMusicAudD ? SGMusicAudD : SGMusicShazam;
    _fallback = engine == SGMusicAutomatic && authorized;
    if (_engine == SGMusicAudD && !authorized) {
        [self finish:SGMusicUnavailable match:nil generation:_generation];
        return;
    }
    _state = SGMusicPreparing;
    if (_changed) _changed(_state, nil);
    [_source prepare:self generation:_generation];
}

- (void)requestingPermission:(NSUInteger)generation {
    if (generation == _generation && _state == SGMusicPreparing) _prompting = YES;
}

- (void)activity:(SGMusicActivity)activity generation:(NSUInteger)generation {
    if (generation != _generation) return;
    if (activity == SGMusicActive) {
        if (_pendingGrant) [self permission:YES active:YES generation:generation];
        return;
    }
    // The system permission sheet can take focus without backgrounding the app.
    if (activity == SGMusicInactive && _state == SGMusicPreparing && _prompting) return;
    [self finish:SGMusicReady match:nil generation:generation];
}

- (void)permission:(BOOL)granted active:(BOOL)active generation:(NSUInteger)generation {
    if (generation != _generation || _state != SGMusicPreparing) return;
    if (granted && !active && _prompting) {
        _pendingGrant = YES;
        return;
    }
    _prompting = _pendingGrant = NO;
    if (!granted || ![_source listen:_engine keepAudio:_fallback || _engine == SGMusicAudD]) {
        [self finish:granted ? SGMusicError : SGMusicDenied match:nil generation:generation];
        return;
    }
    if (generation != _generation) return;
    _state = SGMusicListening;
    if (_changed) _changed(_state, nil);
}

- (void)captured:(NSUInteger)generation startedAt:(NSTimeInterval)startedAt {
    if (generation != _generation || _state != SGMusicListening) return;
    _clipStart = startedAt;
    _state = SGMusicMatching;
    [_source stopAudio];
    if (_changed) _changed(_state, nil);
    [_source identify:_engine];
}

- (void)finish:(SGMusicState)state match:(SGMusicMatch *)match generation:(NSUInteger)generation {
    if (generation != _generation || !_source) return;
    if (_state == SGMusicMatching && state == SGMusicUnavailable && _fallback) {
        _fallback = NO;
        _engine = SGMusicAudD;
        [_source identify:_engine];
        return;
    }
    if (state == SGMusicMatched && _engine == SGMusicAudD) match.matchedAt = _clipStart;
    [self releaseSource];
    _state = state;
    if (_changed) _changed(state, match);
}
@end

BOOL SGMusicOfflineError(NSError *error) {
    while (error) {
        if ([error.domain isEqual:NSURLErrorDomain]) {
            switch (error.code) {
                case NSURLErrorNetworkConnectionLost:
                case NSURLErrorNotConnectedToInternet:
                case NSURLErrorDataNotAllowed:
                case NSURLErrorInternationalRoamingOff: return YES;
            }
        }
        error = error.userInfo[NSUnderlyingErrorKey];
    }
    return NO;
}

@implementation SGMusicClock {
    NSTimeInterval _anchor, _offset, _pausedAt;
}
- (instancetype)initWithMatch:(SGMusicMatch *)match {
    if ((self = [super init])) {
        _anchor = match.matchedAt;
        _offset = match.offset;
    }
    return self;
}
- (void)toggleAt:(NSTimeInterval)now {
    if (_paused) _anchor += now - _pausedAt;
    else _pausedAt = now;
    _paused = !_paused;
}
- (NSTimeInterval)secondsAt:(NSTimeInterval)now {
    return _offset + ((_paused ? _pausedAt : now) - _anchor) + _delta;
}
- (NSInteger)lineAt:(NSTimeInterval)now startsMS:(NSArray<NSNumber *> *)starts {
    double ms = [self secondsAt:now] * 1000;
    NSInteger lo = 0, hi = starts.count;
    while (lo < hi) {
        NSInteger mid = lo + (hi - lo) / 2;
        if (starts[mid].doubleValue <= ms) lo = mid + 1;
        else hi = mid;
    }
    return lo - 1;
}
@end
