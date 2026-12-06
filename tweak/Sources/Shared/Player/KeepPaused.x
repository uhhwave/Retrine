#import "Core/SGCore.h"
#import "DJQueue.h"
#import "PlayerSettings.h"
#import "PlayerState.h"
#import "SpeedPitch.h"
#import <os/lock.h>
#import <stdatomic.h>

NSNotificationName const SGKeepPausedDidChangeNotification = @"spotifyglass.player.keepPausedChanged";

@interface SGSkipQueue : NSObject {
@public
    id playback;
    NSArray<NSString *> *entries;
    NSUInteger current;
}
@end
@implementation SGSkipQueue
@end

typedef enum { Idle, AwaitPlaying, SendingPause, PauseAcknowledged, AwaitPaused } HoldPhase;
typedef enum { CancelEpoch, StateEpoch } ReceiverEpoch;
static os_unfair_lock sg_lock = OS_UNFAIR_LOCK_INIT;
static _Atomic HoldPhase sg_phase;
static uint64_t sg_generation, sg_globalEpoch;
static char sg_epochKeys[StateEpoch + 1];
static BOOL sg_local;
static double sg_rewindFrom;
static __weak id<SPTPlayer> sg_player;
static NSString *sg_destination;
static SGSkipQueue *sg_queue;
static id sg_pausedPlayback;

BOOL SGKeepPausedHolding(void) {
    return atomic_load(&sg_phase) != Idle;
}

static id playbackOf(SPTPlayerState *state) {
    return [state respondsToSelector:@selector(playbackId)] ? [state valueForKey:@"playbackId"] : nil;
}

static void notifyControls(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGKeepPausedDidChangeNotification object:nil];
    });
}

static uint64_t receiverEpoch(id receiver, ReceiverEpoch kind) {
    return [objc_getAssociatedObject(receiver, &sg_epochKeys[kind]) unsignedLongLongValue];
}

static void bumpReceiverEpoch(id receiver, ReceiverEpoch kind) {
    if (receiver) objc_setAssociatedObject(receiver, &sg_epochKeys[kind], @(receiverEpoch(receiver, kind) + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void endHoldLocked(ReceiverEpoch kind) {
    if (sg_phase == Idle) return;
    bumpReceiverEpoch(sg_player, kind);
    ++sg_generation;
    sg_phase = Idle;
    sg_player = nil;
    sg_queue = nil;
    sg_pausedPlayback = nil;
    sg_destination = nil;
    SGPlayerSetHoldMuted(NO);
    notifyControls();
}

static void cancel(id<SPTPlayer> receiver) {
    os_unfair_lock_lock(&sg_lock);
    if (receiver == sg_player) endHoldLocked(CancelEpoch);
    else bumpReceiverEpoch(receiver, CancelEpoch);
    os_unfair_lock_unlock(&sg_lock);
}

static void invalidateLocked(void) {
    ++sg_globalEpoch;
    endHoldLocked(CancelEpoch);
}

void SGSetKeepPausedOnSkip(BOOL on) {
    SGSetEnabled(SGKeyKeepPausedOnSkip, on);
    if (!on) {
        os_unfair_lock_lock(&sg_lock);
        invalidateLocked();
        os_unfair_lock_unlock(&sg_lock);
    }
}

static void finish(uint64_t token) {
    os_unfair_lock_lock(&sg_lock);
    if (sg_generation == token) endHoldLocked(CancelEpoch);
    os_unfair_lock_unlock(&sg_lock);
}

static void armDeadline(uint64_t token) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC),
                   dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ finish(token); });
}

static void updateLocation(void) {
    BOOL local = SGPlayerPlaybackIsLocal();
    os_unfair_lock_lock(&sg_lock);
    sg_local = local;
    if (!local) invalidateLocked();
    os_unfair_lock_unlock(&sg_lock);
}

static const double kPreviousRewindSeconds = 3;

static BOOL rewound(double position, double from) {
    return from >= kPreviousRewindSeconds && position < from - 0.5;
}

@interface SGKeepPausedObserver : NSObject <SGPlayerStateObserver>
@end
@implementation SGKeepPausedObserver
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!SGKeepPausedHolding()) return;
    os_unfair_lock_lock(&sg_lock);
    uint64_t token = sg_generation;
    HoldPhase phase = sg_phase;
    id<SPTPlayer> player = sg_player;
    NSString *wanted = sg_destination;
    SGSkipQueue *queue = sg_queue;
    id acknowledged = sg_pausedPlayback;
    double rewindFrom = sg_rewindFrom;
    os_unfair_lock_unlock(&sg_lock);
    if (!SGFlag(SGKeyKeepPausedOnSkip, NO)) { finish(token); return; }
    id<SPTPlayer> source = nil;
    if ((phase != SendingPause && phase != AwaitPaused && phase != AwaitPlaying) || !player ||
        !SGCurrentPlayerPublication(state, &source) || source != player || !state.track) return;
    id playback = playbackOf(state);
    SPTPlayerState *live = player.state;
    if (!playback || ![playback isEqual:playbackOf(live)]) return;
    if (phase != AwaitPlaying) {
        if (!state.isPaused || !live.isPaused || ![playback isEqual:acknowledged]) return;
        os_unfair_lock_lock(&sg_lock);
        if (sg_generation == token) {
            if (sg_phase == AwaitPaused) endHoldLocked(StateEpoch);
            else if (sg_phase == SendingPause) sg_phase = PauseAcknowledged;
        }
        os_unfair_lock_unlock(&sg_lock);
        return;
    }
    if (!state.isPlaying || state.isPaused || state.isLoading ||
        !live.isPlaying || live.isPaused || live.isLoading) return;
    BOOL samePlayback = [playback isEqual:queue->playback];
    if (rewindFrom) {
        if (!samePlayback || !rewound(state.position, rewindFrom) || !rewound(live.position, rewindFrom)) return;
    } else if (samePlayback || ![wanted isEqual:state.track.UID]) return;

    os_unfair_lock_lock(&sg_lock);
    BOOL current = sg_generation == token && sg_phase == AwaitPlaying;
    if (current) {
        sg_phase = SendingPause;
        sg_pausedPlayback = playback;
        if (rewindFrom) bumpReceiverEpoch(player, StateEpoch);
    }
    os_unfair_lock_unlock(&sg_lock);
    if (!current) return;
    [player pause:nil];
    os_unfair_lock_lock(&sg_lock);
    current = sg_generation == token;
    os_unfair_lock_unlock(&sg_lock);
    if (!current) return;
    [player seekTo:0];
    os_unfair_lock_lock(&sg_lock);
    if (sg_generation == token) {
        if (sg_phase == PauseAcknowledged) endHoldLocked(StateEpoch);
        else {
            sg_phase = AwaitPaused;
            bumpReceiverEpoch(player, StateEpoch);
        }
    }
    os_unfair_lock_unlock(&sg_lock);
}
@end

static NSString *entryUID(id track) {
    return [track respondsToSelector:@selector(UID)] ? [track UID] : nil;
}

static SGSkipQueue *queueOf(SPTPlayerState *state) {
    id playback = playbackOf(state);
    if (!state.track || !playback) return nil;
    SGSkipQueue *queue = [SGSkipQueue new];
    queue->playback = playback;
    NSMutableArray *uids = [NSMutableArray array];
    for (id track in state.reverse) [uids addObject:entryUID(track) ?: @""];
    queue->current = uids.count;
    [uids addObject:entryUID(state.track) ?: @""];
    for (id track in state.future) [uids addObject:entryUID(track) ?: @""];
    queue->entries = uids;
    return queue;
}

static NSString *adjacentUID(SGSkipQueue *queue, NSUInteger cursor, BOOL previous) {
    if (cursor == NSNotFound || (previous ? cursor == 0 : cursor + 1 >= queue->entries.count)) return nil;
    NSString *next = queue->entries[previous ? cursor - 1 : cursor + 1];
    return next.length && ![next isEqual:queue->entries[cursor]] ? next : nil;
}

static void commitSkipLocked(id<SPTPlayer> player, BOOL previous, BOOL dj, BOOL paused, double position, SGSkipQueue *queue) {
    BOOL held = sg_phase != Idle, continuing = held && sg_player == player;
    if (dj || (!continuing && (!paused || !queue))) {
        if (dj && continuing) endHoldLocked(CancelEpoch);
        return;
    }
    BOOL liveAtCursor = !continuing;
    if (continuing && queue && [sg_destination isEqual:queue->entries[queue->current]]) {
        BOOL samePlayback = [queue->playback isEqual:sg_queue->playback];
        // Only after the seek returns is the rewind cursor at zero regardless of the reported position.
        liveAtCursor = sg_rewindFrom ? sg_phase != AwaitPaused && samePlayback && rewound(position, sg_rewindFrom) : !samePlayback;
    }
    if (!queue) queue = sg_queue;
    NSUInteger cursor = queue->current;
    if (continuing && ![sg_destination isEqual:queue->entries[cursor]]) {
        cursor = sg_destination.length ? [queue->entries indexOfObject:sg_destination] : NSNotFound;
    }
    double rewindFrom = previous && liveAtCursor && position >= kPreviousRewindSeconds ? position : 0;
    NSString *wanted = rewindFrom ? queue->entries[cursor] : adjacentUID(queue, cursor, previous);
    if (!wanted.length) {
        if (continuing) endHoldLocked(CancelEpoch);
        return;
    }
    sg_player = player;
    sg_destination = wanted;
    sg_rewindFrom = rewindFrom;
    sg_queue = queue;
    sg_pausedPlayback = nil;
    SGPlayerSetHoldMuted(YES);
    sg_phase = AwaitPlaying;
    armDeadline(++sg_generation);
    if (!held) notifyControls();
}

static void willSkip(id<SPTPlayer> player, id track, BOOL previous) {
    if (track) { cancel(player); return; }
    os_unfair_lock_lock(&sg_lock);
    BOOL local = sg_local;
    uint64_t global = sg_globalEpoch, cancelEpoch = receiverEpoch(player, CancelEpoch);
    uint64_t stateEpoch = receiverEpoch(player, StateEpoch);
    os_unfair_lock_unlock(&sg_lock);
    if (!local || !SGFlag(SGKeyKeepPausedOnSkip, NO)) return;

    const unsigned maxStateReads = 16;
    for (unsigned read = 0; read < maxStateReads; ++read) {
        SPTPlayerState *state = player.state;
        BOOL dj = SGIsDJSession(state), paused = state.isPaused;
        double position = state.position;
        SGSkipQueue *queue = dj ? nil : queueOf(state);
        os_unfair_lock_lock(&sg_lock);
        BOOL cancelled = global != sg_globalEpoch || cancelEpoch != receiverEpoch(player, CancelEpoch);
        uint64_t latest = receiverEpoch(player, StateEpoch);
        BOOL current = latest == stateEpoch;
        if (!cancelled && current) commitSkipLocked(player, previous, dj, paused, position, queue);
        os_unfair_lock_unlock(&sg_lock);
        if (cancelled || current) return;
        stateEpoch = latest;
    }
}

%hook SPTEsperantoPlayer
- (id)skipToNextTrackWithOptions:(id)options track:(id)track loggingParams:(id)params {
    willSkip((id<SPTPlayer>)self, track, NO);
    return %orig;
}
- (id)skipToPreviousTrackWithOptions:(id)options track:(id)track loggingParams:(id)params {
    willSkip((id<SPTPlayer>)self, track, YES);
    return %orig;
}
- (id)resume:(id)options {
    cancel((id<SPTPlayer>)self);
    return %orig;
}
- (id)playContext:(id)context options:(id)options {
    cancel((id<SPTPlayer>)self);
    return %orig;
}
%end

%ctor {
    %init;
    dispatch_async(dispatch_get_main_queue(), ^{
        static SGKeepPausedObserver *observer;
        observer = [SGKeepPausedObserver new];
        SGAddPlayerStateObserver(observer);
        [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerPlaybackLocationDidChangeNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) { updateLocation(); }];
        updateLocation();
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) {
                SGPrefsChanged();
                os_unfair_lock_lock(&sg_lock);
                if (!SGFlag(SGKeyKeepPausedOnSkip, NO)) invalidateLocked();
                os_unfair_lock_unlock(&sg_lock);
            }];
    });
}
