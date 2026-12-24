// Anchors the playing track's lossless file again whenever the anchor stops holding: a new track, a seek, a resume.
// Only at normal speed with Karaoke off and Stage changing nothing.
#import "Core/SGCore.h"
#import <objc/runtime.h>
#import "Shared/Player/PlayerState.h"
#import "Shared/Sing/Sing.h"
#import "Shared/Player/SpeedPitch.h"
#import "SGLossless.h"
#import "SGLosslessFileGeneration.h"
#import "SGLosslessStore.h"
#import "LosslessQuality.h"

static const int kTries = 3;
static const double kRetrySeconds = 2;
static dispatch_queue_t sg_storeQueue;

static BOOL same(id a, id b) { return a == b || [a isEqual:b]; }
static NSString *resolve(NSArray *request, NSArray **generation) {
    return request.count ? SGLosslessStoreFile(request[0], request[1], [request[2] doubleValue], generation) : nil;
}

static void validateMatches(NSString *path, NSArray *generation, NSString *nextPath, NSArray *nextGeneration,
                            void (^apply)(BOOL changed, BOOL nextChanged)) {
    // Let queued membership events run before revalidating the generations read during lookup.
    dispatch_async(sg_storeQueue, ^{
        BOOL changed = path && ![generation isEqual:SGLosslessFileGeneration(path)];
        BOOL nextChanged = nextPath && ![nextGeneration isEqual:SGLosslessFileGeneration(nextPath)];
        dispatch_async(dispatch_get_main_queue(), ^{ apply(changed, nextChanged); });
    });
}

static BOOL supportsReplacement(SPTPlayerState *state) {
    return fabs(state.playbackSpeed - 1) <= 0.001 && !SGSingChangesSound();
}

static NSArray *currentRequest(SPTPlayerState *state) {
    NSString *uri = SGURIString(state.track.URI);
    return uri ? @[uri, state.track.trackTitle ?: @"", @(state.duration)] : @[];
}

static double nextDuration(SPTPlayerTrack *track) {
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    id value = [metadata isKindOfClass:NSDictionary.class] ? metadata[@"duration"] : nil;
    if (![value isKindOfClass:NSString.class] && ![value isKindOfClass:NSNumber.class]) return 0;
    NSScanner *scanner = [NSScanner scannerWithString:[value description]];
    scanner.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    double ms;
    return [scanner scanDouble:&ms] && scanner.isAtEnd && isfinite(ms) && ms > 0 ? ms / 1000.0 : 0;
}

static NSArray *nextRequest(SPTPlayerState *state) {
    id future = [state respondsToSelector:@selector(future)] ? state.future : nil;
    id first = [future isKindOfClass:NSArray.class] ? [future firstObject] : nil;
    SPTPlayerTrack *item = [first isKindOfClass:objc_getClass("SPTPlayerTrack")] ? first : nil;
    NSString *uri = SGURIString(item.URI);
    return uri ? @[uri, item.trackTitle ?: @"", @(nextDuration(item))] : @[];
}

@interface SGLosslessCoordinator : NSObject <SGPlayerStateObserver>
- (void)start;
@end

@implementation SGLosslessCoordinator {
    NSArray *_current, *_next;
    NSArray *_storeCurrent; // Store queue only.
    NSString *_path, *_nextPath;
    NSArray *_generation, *_nextGeneration;
    NSMutableDictionary<NSString *, NSArray *> *_mismatches;
    uint64_t _epoch, _token, _revision, _waitToken;
    uint64_t _pendingFirstSoundLife, _pendingFirstSoundEpoch;
    uint64_t _timerAuthLife, _timerAuthEpoch;
    int _failures, _correlationFailures;
    double _retryAt;
    BOOL _eligible, _storeUnavailable, _confirmed, _nextPending, _reconcileScheduled, _pendingRefresh, _reconcileRequested;
    NSNumber *_lower;
    NSTimer *_epochCheck, *_retryTimer;
}

- (void)updateQuality:(SPTPlayerState *)state {
    BOOL lower = _nextPath && supportsReplacement(state) && !SGSingRuns() && ![_nextGeneration isEqual:_mismatches[_next.firstObject]];
    if (lower && _nextPending) return;
    if ([_lower isEqual:@(lower)]) return;
    _lower = @(lower);
    SGLosslessLowerQuality(lower);
}

- (void)cancelRetry {
    [_retryTimer invalidate];
    _retryTimer = nil;
    _retryAt = 0;
}

- (void)stopReconcileTimer {
    [_epochCheck invalidate];
    _epochCheck = nil;
    _timerAuthLife = 0;
    _timerAuthEpoch = 0;
}

- (void)ensureReconcileTimerWithLife:(uint64_t)life epoch:(uint64_t)authEpoch {
    _timerAuthLife = life;
    _timerAuthEpoch = authEpoch;
    if (_epochCheck) return;
    __weak typeof(self) weakSelf = self;
    _epochCheck = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        SGLosslessCoordinator *strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_epochCheck != timer) return;
        if (strongSelf->_timerAuthLife) {
            [strongSelf scheduleFirstSoundReconcile:strongSelf->_timerAuthLife epoch:strongSelf->_timerAuthEpoch];
        } else {
            [strongSelf scheduleReconcile:NO];
        }
    }];
    _epochCheck.tolerance = 0.3;
}

- (void)cancelWait {
    ++_waitToken;
    SGLosslessStopObservingSource();
}

- (void)scheduleDrain {
    if (_reconcileScheduled) return;
    _reconcileScheduled = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGLosslessCoordinator *strongSelf = weakSelf;
        if (!strongSelf) return;
        BOOL doRefresh = strongSelf->_pendingRefresh;
        BOOL unqualified = strongSelf->_reconcileRequested;
        uint64_t life = unqualified ? 0 : strongSelf->_pendingFirstSoundLife;
        uint64_t authEpoch = unqualified ? 0 : strongSelf->_pendingFirstSoundEpoch;
        strongSelf->_reconcileScheduled = NO;
        strongSelf->_pendingRefresh = NO;
        strongSelf->_reconcileRequested = NO;
        strongSelf->_pendingFirstSoundLife = 0;
        strongSelf->_pendingFirstSoundEpoch = 0;
        [strongSelf reconcile:SGPlayerState() refresh:doRefresh authorizedLife:life authorizedEpoch:authEpoch];
    });
}

- (void)scheduleReconcile:(BOOL)refresh {
    _reconcileRequested = YES;
    if (refresh) _pendingRefresh = YES;
    [self scheduleDrain];
}

- (void)scheduleFirstSoundReconcile:(uint64_t)soundedLife epoch:(uint64_t)soundedEpoch {
    _pendingFirstSoundLife = soundedLife;
    _pendingFirstSoundEpoch = soundedEpoch;
    [self scheduleDrain];
}

- (SGPlayerSourceState)observeSource:(uint64_t *)lifetime {
    uint64_t myWait = ++_waitToken;
    __weak typeof(self) weakSelf = self;
    return SGLosslessObserveSource(lifetime, ^BOOL(uint64_t soundedLife) {
        SGLosslessCoordinator *strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_waitToken != myWait) return NO;
        uint64_t wakeEpoch = SGPlayerSourceEpoch();
        uint64_t curLife = 0;
        if (SGPlayerSourceStatus(&curLife) != SGPlayerSourceStateSounding || curLife != soundedLife) return NO;
        [strongSelf scheduleFirstSoundReconcile:soundedLife epoch:wakeEpoch];
        return YES;
    });
}

- (void)armRetryTimerForDelay:(double)delay authorizedLife:(uint64_t)life authorizedEpoch:(uint64_t)authEpoch {
    if (_retryTimer) return;
    double interval = fmax(0.0, delay);
    uint64_t retryEpoch = _epoch;
    NSString *retryPath = _path;
    NSArray *retryGeneration = _generation;
    __weak typeof(self) weakSelf = self;
    _retryTimer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:NO block:^(NSTimer *timer) {
        SGLosslessCoordinator *strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_retryTimer != timer) return;
        strongSelf->_retryTimer = nil;
        strongSelf->_retryAt = 0;
        if (!strongSelf->_eligible || strongSelf->_epoch != retryEpoch
            || !same(strongSelf->_path, retryPath) || !same(strongSelf->_generation, retryGeneration)) return;
        if (life) [strongSelf scheduleFirstSoundReconcile:life epoch:authEpoch];
        else [strongSelf scheduleReconcile:NO];
    }];
}

- (void)reset:(BOOL)release {
    if (_token || release) SGLosslessCancel(_token, release);
    _token = 0;
    _failures = 0;
    _correlationFailures = 0;
    [self cancelRetry];
}

- (void)failed:(uint64_t)token reason:(SGLosslessAnchorFailure)reason {
    if (_token != token || _epoch != SGPlayerSourceEpoch()) return;
    ++_failures;
    BOOL retry = _eligible && _confirmed && _path && _failures < kTries;
    BOOL mismatch = reason == SGLosslessAnchorCorrelation;
    SGLosslessCancel(token, !retry || !mismatch);
    _token = 0;
    [self cancelRetry];
    if (mismatch && ++_correlationFailures == kTries) {
        if (!_mismatches) _mismatches = [NSMutableDictionary dictionary];
        _mismatches[_current.firstObject] = _generation;
        [self updateQuality:SGPlayerState()];
    }
    if (!retry) {
        [self cancelWait];
        _eligible = NO;
        [self stopReconcileTimer];
        return;
    }
    _retryAt = NSProcessInfo.processInfo.systemUptime + kRetrySeconds;
    uint64_t curLife = 0;
    SGPlayerSourceState sourceState = [self observeSource:&curLife];
    if (sourceState != SGPlayerSourceStateSounding) {
        if (sourceState == SGPlayerSourceStateSilent) {
            [self reset:NO];
        }
        _eligible = NO;
        [self stopReconcileTimer];
        return;
    }
    uint64_t curEpoch = SGPlayerSourceEpoch();
    _eligible = YES;
    [self ensureReconcileTimerWithLife:curLife epoch:curEpoch];
    [self armRetryTimerForDelay:kRetrySeconds authorizedLife:curLife authorizedEpoch:curEpoch];
}

- (void)play:(SPTPlayerState *)state authorizedLife:(uint64_t)authorizedLife authorizedEpoch:(uint64_t)authorizedEpoch {
    uint64_t epoch = SGPlayerSourceEpoch();
    BOOL baseEligible = _path && state.isPlaying && !state.isPaused && supportsReplacement(state);
    if (!baseEligible) {
        [self cancelWait];
        if (_eligible || _epoch != epoch || _token || _failures || _retryAt) {
            [self reset:NO];
            _eligible = NO;
            _epoch = epoch;
        }
        [self stopReconcileTimer];
        return;
    }
    if (!_confirmed) {
        [self cancelWait];
        if (_epoch != epoch) {
            [self reset:NO];
            _epoch = epoch;
        }
        if (!_token) {
            _eligible = NO;
            [self stopReconcileTimer];
        }
        return;
    }
    if (_token) {
        if (_epoch == epoch && SGPlayerSourceStatus(NULL) == SGPlayerSourceStateSounding) {
            _eligible = YES;
            [self ensureReconcileTimerWithLife:0 epoch:0];
            return;
        }
        [self reset:NO];
        _epoch = epoch;
    } else if (_epoch != epoch) {
        [self reset:NO];
        _epoch = epoch;
    }
    if (authorizedLife) {
        uint64_t curLife = 0;
        SGPlayerSourceState curState = SGPlayerSourceStatus(&curLife);
        if (curState != SGPlayerSourceStateSounding
            || curLife != authorizedLife
            || epoch != authorizedEpoch) {
            [self reset:NO];
            _eligible = NO;
            _epoch = epoch;
            [self stopReconcileTimer];
            if (curState == SGPlayerSourceStateUnknown) {
                uint64_t nextLife = 0;
                SGPlayerSourceState nextState = [self observeSource:&nextLife];
                if (nextState == SGPlayerSourceStateSounding) {
                    [self scheduleFirstSoundReconcile:nextLife epoch:SGPlayerSourceEpoch()];
                }
            } else if (curState == SGPlayerSourceStateSilent) {
                if ([self observeSource:NULL] == SGPlayerSourceStateSounding) [self cancelWait];
            } else {
                [self cancelWait];
            }
            return;
        }
    }
    double now = NSProcessInfo.processInfo.systemUptime;
    if (_failures >= kTries) {
        [self cancelWait];
        [self cancelRetry];
        _eligible = NO;
        [self stopReconcileTimer];
        return;
    }
    if (now < _retryAt) {
        uint64_t retryLife = 0;
        SGPlayerSourceState st = SGPlayerSourceStatus(&retryLife);
        if (st != SGPlayerSourceStateSounding) {
            [_retryTimer invalidate];
            _retryTimer = nil;
            if (st == SGPlayerSourceStateSilent) {
                [self reset:NO];
                _eligible = NO;
                [self stopReconcileTimer];
                if ([self observeSource:NULL] == SGPlayerSourceStateSounding) [self cancelWait];
                return;
            }
            st = [self observeSource:&retryLife];
            if (st != SGPlayerSourceStateSounding) {
                if (st == SGPlayerSourceStateSilent) {
                    [self reset:NO];
                }
                _eligible = NO;
                _epoch = SGPlayerSourceEpoch();
                [self stopReconcileTimer];
                return;
            }
        }
        uint64_t timerLife = authorizedLife ?: (_timerAuthLife ?: retryLife);
        uint64_t timerEpoch = authorizedLife ? authorizedEpoch : (_timerAuthLife ? _timerAuthEpoch : SGPlayerSourceEpoch());
        _eligible = YES;
        [self ensureReconcileTimerWithLife:timerLife epoch:timerEpoch];
        [self armRetryTimerForDelay:_retryAt - now authorizedLife:timerLife authorizedEpoch:timerEpoch];
        return;
    }
    uint64_t curLife = 0;
    SGPlayerSourceState sourceState = [self observeSource:&curLife];
    if (sourceState != SGPlayerSourceStateSounding
        || (authorizedLife && (curLife != authorizedLife || SGPlayerSourceEpoch() != authorizedEpoch))) {
        uint64_t curEpoch = SGPlayerSourceEpoch();
        if (authorizedLife || sourceState == SGPlayerSourceStateSilent || _epoch != curEpoch) {
            if (sourceState != SGPlayerSourceStateUnknown && sourceState != SGPlayerSourceStateSilent) [self cancelWait];
            [self reset:NO];
        } else {
            [self cancelRetry];
        }
        _eligible = NO;
        _epoch = curEpoch;
        [self stopReconcileTimer];
        return;
    }
    _eligible = YES;
    [self ensureReconcileTimerWithLife:0 epoch:0];
    [self cancelRetry];
    uint64_t token = SGLosslessReserve(&epoch);
    if (_epoch != epoch) [self reset:NO];
    _epoch = epoch;
    uint64_t postLife = 0;
    SGPlayerSourceState postState = SGPlayerSourceStatus(&postLife);
    BOOL lifeMismatch = authorizedLife && postLife != authorizedLife;
    BOOL epochMismatch = authorizedLife && epoch != authorizedEpoch;
    if (postState != SGPlayerSourceStateSounding
        || lifeMismatch
        || epochMismatch
        || !SGLosslessCurrent(token, epoch)) {
        BOOL keepSilent = (postState == SGPlayerSourceStateSilent);
        BOOL rearm = (postState == SGPlayerSourceStateUnknown)
            || (!lifeMismatch && !keepSilent && (epochMismatch || !SGLosslessCurrent(token, epoch)));
        if (keepSilent) [self observeSource:NULL];
        SGLosslessCancel(token, NO);
        [self reset:NO];
        _eligible = NO;
        _epoch = SGPlayerSourceEpoch();
        [self stopReconcileTimer];
        if (keepSilent && SGPlayerSourceStatus(NULL) == SGPlayerSourceStateSounding) {
            [self cancelWait];
        } else if (rearm) {
            uint64_t nextLife = 0;
            SGPlayerSourceState nextState = [self observeSource:&nextLife];
            if (nextState == SGPlayerSourceStateSounding) {
                [self scheduleFirstSoundReconcile:nextLife epoch:SGPlayerSourceEpoch()];
            }
        }
        return;
    }
    _token = token;
    NSString *path = _path;
    NSArray *generation = _generation;
    NSString *track = _current[0];
    double hint = state.position;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error;
        SGLosslessAnchorFailure reason;
        NSDictionary *anchored = SGLosslessAnchorReserved(token, epoch, path, hint, &error, &reason);
        BOOL unchanged = [generation isEqual:SGLosslessFileGeneration(path)];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_token != token || !SGLosslessCurrent(token, epoch)) return;
            if (!unchanged) {
                [self reset:YES];
                [self scheduleReconcile:YES];
                return;
            }
            if (anchored) {
                [self->_mismatches removeObjectForKey:track];
                [self updateQuality:SGPlayerState()];
                double fileSeconds = [anchored[@"file_seconds"] doubleValue];
                dispatch_async(sg_storeQueue, ^{
                    NSArray *request = self->_storeCurrent;
                    if (!SGLosslessCurrent(token, epoch) || ![track isEqual:request.firstObject]) return;
                    NSArray *resolvedGeneration;
                    NSString *resolved = resolve(request, &resolvedGeneration);
                    if (![resolved isEqualToString:path] || ![generation isEqual:resolvedGeneration]) return;
                    if (SGLosslessCurrent(token, epoch) && SGLosslessStoreRemember(track, path))
                        SGLog(@"lossless: playing %@ from %.2f s", path.lastPathComponent, fileSeconds);
                });
            } else {
                [self failed:token reason:reason];
                SGLog(@"lossless: no anchor (%@)", error);
            }
        });
    });
}

- (void)reconcile:(SPTPlayerState *)state refresh:(BOOL)refresh authorizedLife:(uint64_t)authorizedLife authorizedEpoch:(uint64_t)authorizedEpoch {
    NSArray *current = currentRequest(state);
    NSArray *next = nextRequest(state);
    uint64_t revision = SGLosslessStoreRevision();
    BOOL c = ![current isEqual:_current], n = ![next isEqual:_next];
    refresh |= _revision != revision || (_storeUnavailable && (c || n));
    _revision = revision;
    if (!same(current.firstObject, _current.firstObject)) { [self reset:YES]; _path = nil; _generation = nil; }
    if (!same(next.firstObject, _next.firstObject)) { _nextPath = nil; _nextGeneration = nil; }
    if (refresh || c || n) {
        _storeUnavailable = NO;
        if (refresh || c) { _current = current; _confirmed = NO; }
        if (refresh || n) { _next = next; _nextPending = YES; }
        dispatch_async(sg_storeQueue, ^{
            if (refresh || c) self->_storeCurrent = current;
            BOOL ready = SGLosslessStoreObserve(sg_storeQueue, ^{ [self scheduleReconcile:NO]; });
            NSArray *generation, *nextGeneration;
            NSString *path = (refresh || c) ? resolve(self->_storeCurrent, &generation) : nil;
            NSString *nextPath = (refresh || n) ? resolve(next, &nextGeneration) : nil;
            validateMatches(path, generation, nextPath, nextGeneration, ^(BOOL changed, BOOL nextChanged) {
                if (revision != SGLosslessStoreRevision()) return;
                BOOL applyCurrent = (refresh || c) && self->_current == current && [current isEqual:currentRequest(SGPlayerState())];
                BOOL applyNext = (refresh || n) && self->_next == next && [next isEqual:nextRequest(SGPlayerState())];
                if (!applyCurrent && !applyNext) return;
                if ((applyCurrent && changed) || (applyNext && nextChanged)) {
                    [self scheduleReconcile:YES];
                    return;
                }
                self->_storeUnavailable = !ready;
                if (applyCurrent) {
                    self->_confirmed = YES;
                    if (!same(self->_path, path) || !same(self->_generation, generation)) {
                        [self reset:YES]; self->_path = path; self->_generation = generation;
                    }
                    [self scheduleReconcile:NO];
                }
                if (applyNext) {
                    self->_nextPending = NO;
                    self->_nextPath = nextPath;
                    self->_nextGeneration = nextGeneration;
                    [self updateQuality:SGPlayerState()];
                }
            });
        });
    }
    [self updateQuality:state];
    [self play:state authorizedLife:authorizedLife authorizedEpoch:authorizedEpoch];
}

// Reconcile after all PlayerState observers finish, because publish iterates an unordered weak hash table.
- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (_storeUnavailable) [self scheduleReconcile:YES];
}
- (void)playerStateDidReport:(SPTPlayerState *)state { [self scheduleReconcile:NO]; }

- (void)start {
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[SGLosslessSourceDidChange, SGPlayerSpeedDidChangeNotification, UIApplicationWillEnterForegroundNotification]) {
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            BOOL foreground = [name isEqual:UIApplicationWillEnterForegroundNotification];
            if (NSThread.isMainThread) [self scheduleReconcile:self->_storeUnavailable || foreground];
            else dispatch_async(dispatch_get_main_queue(), ^{
                [self scheduleReconcile:self->_storeUnavailable || foreground];
            });
        }];
    }
    [center addObserverForName:SGLosslessWriterFailed object:nil queue:nil usingBlock:^(NSNotification *note) {
        uint64_t token = [note.object unsignedLongLongValue];
        if (NSThread.isMainThread) [self failed:token reason:SGLosslessAnchorTransient];
        else dispatch_async(dispatch_get_main_queue(), ^{ [self failed:token reason:SGLosslessAnchorTransient]; });
    }];
    [self scheduleReconcile:YES];
}
@end

%ctor {
    if (!SGHidden(SGKeyLossless)) return;
    sg_storeQueue = dispatch_queue_create("spotifyglass.lossless.store", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    dispatch_async(dispatch_get_main_queue(), ^{
        static SGLosslessCoordinator *coordinator;
        coordinator = [SGLosslessCoordinator new];
        [coordinator start];
    });
}
