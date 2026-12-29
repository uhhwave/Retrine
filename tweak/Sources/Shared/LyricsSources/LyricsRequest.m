#import "LyricsSources.h"
#import "LyricsHosts.h"
#import "RetryAfter.h"
#import <os/lock.h>

@interface SGLyricsHostLimit : NSObject
@property (nonatomic) NSTimeInterval until;
@property (nonatomic) NSTimeInterval streakExpiry;
@property (nonatomic) NSUInteger streak;
@property (nonatomic) NSUInteger pauseCount;
@property (nonatomic) BOOL originUnavailable;
@end
@implementation SGLyricsHostLimit
@end

static os_unfair_lock sg_hostRateLimitLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, SGLyricsHostLimit *> *sg_hostRateLimits;
static const NSUInteger kMaxRateLimitedHosts = 64;
static const NSUInteger kDisableAfterFailures = 3;
static const NSTimeInterval kHealthWindowSeconds = 10 * 60;

// Standalone host checks that omit Core/SGOptionalWork.m link against this fallback.
__attribute__((weak)) BOOL SGOptionalWorkPathKnownUnsatisfied(void) { return NO; }

static NSString *normalizedHost(NSString *host) {
    NSString *lower = host.lowercaseString;
    return lower.length ? lower : nil;
}

static void noteHostOutcome(NSString *host, BOOL failed, BOOL slow, NSTimeInterval until, BOOL originUnavailable) {
    NSString *key = normalizedHost(host);
    if (!key) return;
    BOOL provider = [SGLyricsProviderHosts() containsObject:key];
    if (!provider && !until) return;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    os_unfair_lock_lock(&sg_hostRateLimitLock);
    SGLyricsHostLimit *limit = sg_hostRateLimits[key];
    if (!failed && !slow) {
        // A concurrent success must not shorten another request's Retry-After.
        limit.streak = 0;
        limit.streakExpiry = 0;
        if (limit.until <= now) {
            limit.pauseCount = 0;
            [sg_hostRateLimits removeObjectForKey:key];
        }
        os_unfair_lock_unlock(&sg_hostRateLimitLock);
        return;
    }
    if (!sg_hostRateLimits) sg_hostRateLimits = [NSMutableDictionary dictionary];
    if (!limit && sg_hostRateLimits.count >= kMaxRateLimitedHosts) {
        NSString *earliestKey = nil;
        NSTimeInterval earliest = DBL_MAX;
        for (NSString *existing in sg_hostRateLimits) {
            NSTimeInterval deadline = sg_hostRateLimits[existing].until;
            if (deadline < earliest) { earliest = deadline; earliestKey = existing; }
        }
        if (earliestKey) [sg_hostRateLimits removeObjectForKey:earliestKey];
    }
    if (!limit) sg_hostRateLimits[key] = limit = [SGLyricsHostLimit new];
    if (provider) {
        limit.streak = failed ? (limit.streakExpiry > now ? limit.streak + 1 : 1) : 0;
        limit.streakExpiry = now + kHealthWindowSeconds;
    }
    if (until > now) {
        limit.originUnavailable = originUnavailable && (limit.until <= now || limit.originUnavailable);
        limit.until = MAX(limit.until, until);
    }
    os_unfair_lock_unlock(&sg_hostRateLimitLock);
}

static SGLyricsHostState hostState(NSString *host, NSTimeInterval *deadline, BOOL *originUnavailable) {
    NSString *key = normalizedHost(host);
    if (!key) return SGLyricsHostHealthy;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    os_unfair_lock_lock(&sg_hostRateLimitLock);
    SGLyricsHostLimit *stored = sg_hostRateLimits[key];
    BOOL cooling = stored.until > now;
    BOOL degraded = stored.streakExpiry > now;
    BOOL disabled = degraded && stored.streak >= kDisableAfterFailures;
    if (deadline) *deadline = MAX(cooling ? stored.until : 0, disabled ? stored.streakExpiry : 0);
    if (originUnavailable) *originUnavailable = cooling && stored.originUnavailable;
    if (stored && !degraded && !cooling) [sg_hostRateLimits removeObjectForKey:key];
    os_unfair_lock_unlock(&sg_hostRateLimitLock);
    return disabled ? SGLyricsHostDisabled : cooling ? SGLyricsHostCooling :
        degraded ? SGLyricsHostDegraded : SGLyricsHostHealthy;
}

SGLyricsHostState SGLyricsHostHealth(NSString *host) {
    return hostState(host, NULL, NULL);
}

NSTimeInterval SGLyricsHostRateLimitUntil(NSString *host) {
    NSTimeInterval until = 0;
    hostState(host, &until, NULL);
    return until;
}

BOOL SGLyricsHostCooldownActive(NSString *host, BOOL exempt) {
    return !exempt && SGLyricsHostRateLimitUntil(host) > 0;
}

BOOL SGLyricsSkipRateLimitedHost(SGLyricsRequestContext *context, NSURL *url) {
    if (context.batch == SGLyricsBatchPixie || context.userInitiated) return NO;
    BOOL originUnavailable = NO;
    NSTimeInterval until = 0;
    SGLyricsHostState state = hostState(url.host, &until, &originUnavailable);
    if (until <= 0) return NO;
    [context noteFailure:YES];
    context.originUnavailable = originUnavailable;
    if (state == SGLyricsHostDisabled) context.recoveryUnavailable = YES;
    context.rateLimitUntil = MAX(context.rateLimitUntil, until);
    return YES;
}

BOOL SGLyricsRemotePathBlocked(void) {
    return SGOptionalWorkPathKnownUnsatisfied();
}

NSTimeInterval SGLyricsPauseHost(NSString *host, NSTimeInterval basePause, NSTimeInterval maxPause) {
    NSString *key = normalizedHost(host);
    if (!key || basePause <= 0) return 0;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    os_unfair_lock_lock(&sg_hostRateLimitLock);
    if (!sg_hostRateLimits) sg_hostRateLimits = [NSMutableDictionary dictionary];
    SGLyricsHostLimit *limit = sg_hostRateLimits[key];
    if (!limit) sg_hostRateLimits[key] = limit = [SGLyricsHostLimit new];
    NSTimeInterval pause = MIN(basePause * (1 << MIN(limit.pauseCount, (NSUInteger)4)), MAX(basePause, maxPause));
    limit.pauseCount++;
    limit.until = MAX(limit.until, now + pause);
    NSTimeInterval until = limit.until;
    os_unfair_lock_unlock(&sg_hostRateLimitLock);
    return until;
}

void SGLyricsResetHostRateLimits(void) {
    os_unfair_lock_lock(&sg_hostRateLimitLock);
    [sg_hostRateLimits removeAllObjects];
    os_unfair_lock_unlock(&sg_hostRateLimitLock);
}

BOOL SGLyricsReplyFailed(NSURLResponse *response, NSError *error) {
    NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
    return error || (status && (status < 200 || status >= 300) && status != 404);
}

@implementation SGLyricsRequestContext {
    BOOL _failed;
    BOOL _nameSearchFailed;
    SGLyricsAsk _emptyNameSearch;
    NSMutableArray<NSURLSessionTask *> *_tasks;
    BOOL _cancelled;
    BOOL _finished;
    NSMutableArray<dispatch_block_t> *_cancellations;
}
+ (SGLyricsRequestContext *)childOf:(SGLyricsRequestContext *)parent {
    SGLyricsRequestContext *child = [SGLyricsRequestContext new];
    child.batch = parent.batch;
    child.userInitiated = parent.userInitiated;
    return child;
}
- (BOOL)failed { @synchronized (self) { return _failed; } }
- (BOOL)cancelled { @synchronized (self) { return _cancelled; } }
- (SGLyricsAsk)emptyNameSearch { @synchronized (self) { return _nameSearchFailed ? nil : _emptyNameSearch; } }
- (void)setEmptyNameSearch:(SGLyricsAsk)search { @synchronized (self) { _emptyNameSearch = [search copy]; } }
- (void)noteFailure:(BOOL)failed { if (failed) @synchronized (self) { _failed = YES; } }
- (BOOL)trackTask:(NSURLSessionTask *)task {
    BOOL cancelled;
    @synchronized (self) {
        cancelled = _cancelled || _finished;
        if (!cancelled) {
            if (!_tasks) _tasks = [NSMutableArray array];
            [_tasks addObject:task];
        }
    }
    if (cancelled) [task cancel];
    return !cancelled;
}
- (void)cancelRequests {
    NSArray *tasks;
    NSArray<dispatch_block_t> *actions;
    @synchronized (self) {
        if (_cancelled || _finished) return;
        _cancelled = YES;
        _failed = YES;
        tasks = [_tasks copy];
        _tasks = nil;
        actions = [_cancellations copy];
        _cancellations = nil;
    }
    for (NSURLSessionTask *task in tasks) [task cancel];
    for (dispatch_block_t action in actions) action();
}
- (void)onCancel:(dispatch_block_t)action {
    BOOL cancelled;
    @synchronized (self) {
        cancelled = _cancelled;
        if (!cancelled && !_finished) {
            if (!_cancellations) _cancellations = [NSMutableArray array];
            [_cancellations addObject:[action copy]];
        }
    }
    if (cancelled) action();
}
- (void)finishRequests {
    @synchronized (self) {
        _finished = YES;
        _tasks = nil;
        _cancellations = nil;
    }
}
- (void)noteResponse:(NSURLResponse *)response error:(NSError *)error {
    [self noteResponse:response error:error URL:response.URL elapsed:0];
}
- (void)noteResponse:(NSURLResponse *)response error:(NSError *)error URL:(NSURL *)url elapsed:(NSTimeInterval)seconds {
    if (self.cancelled) {
        if (self.batch != SGLyricsBatchPixie && seconds >= SGLyricsHedgeDelaySeconds &&
            [error.domain isEqual:NSURLErrorDomain] && error.code == NSURLErrorCancelled)
            noteHostOutcome(url.host, YES, YES, 0, NO);
        return;
    }
    [self noteFailure:SGLyricsReplyFailed(response, error)];
    if ([error.domain isEqual:NSURLErrorDomain] && error.code == NSURLErrorTimedOut) self.timedOut = YES;
    NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
    if (error || (status && (status < 200 || status >= 300) && status != 404))
        @synchronized (self) { _nameSearchFailed = YES; }
    BOOL pixie = self.batch == SGLyricsBatchPixie;
    self.originUnavailable = !error && status == 530 && ![(NSHTTPURLResponse *)response valueForHTTPHeaderField:@"Retry-After"].length;
    NSTimeInterval until = 0;
    if (!error && (status == 429 || (!pixie && status >= 500 && status < 600))) {
        NSTimeInterval pause = SGRetryAfterSeconds((NSHTTPURLResponse *)response, 60);
        until = NSDate.date.timeIntervalSince1970 + MAX(1, pause);
        self.rateLimitUntil = MAX(self.rateLimitUntil, until);
    }
    if (pixie) return;
    BOOL slow = seconds >= SGLyricsHedgeDelaySeconds;
    BOOL networkFailure = [error.domain isEqual:NSURLErrorDomain] && (error.code == NSURLErrorTimedOut ||
        error.code == NSURLErrorCannotConnectToHost || error.code == NSURLErrorCannotFindHost ||
        error.code == NSURLErrorNetworkConnectionLost);
    if (networkFailure || (!error && (until || (status >= 200 && status < 300) || status == 404)))
        noteHostOutcome(url.host, networkFailure || until, slow, until, self.originUnavailable);
}
@end

@implementation SGLyricsLease {
    BOOL _retired;
}
- (void)invalidate { @synchronized (self) { _retired = YES; } }
- (BOOL)isCurrent { @synchronized (self) { return !_retired; } }
@end
