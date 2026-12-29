// PlayerState.h names the hooks and why they are the ones.
#import "Core/SGCore.h"
#import "PlayerState.h"
#import "PlayerVoice.h"
#import <os/lock.h>
#import <stdatomic.h>
#import <math.h>

static _Atomic uint64_t sg_reportIngress;
static os_unfair_lock sg_sourceLock = OS_UNFAIR_LOCK_INIT;
static _Atomic uint64_t sg_sourceDomain;
static __weak id sg_reportingPlayer;
static BOOL sg_platformReported, sg_identifiedSource;
static uint64_t sg_publishedDomain, sg_publishedTicket, sg_fenceTicket;
static double sg_publishedWall = NAN;
static void publish(SPTPlayerState *state);
static __weak id<SPTPlayer> sg_publishedPlayer;
static uint64_t sg_publicationSerial, sg_notifyingSerial;
uint64_t SGPlayerPublicationSerial(void) { return sg_publicationSerial; }
uint64_t SGPlayerPublishedSourceEpoch(void) {
    return sg_publishedDomain == atomic_load(&sg_sourceDomain) ? sg_publishedDomain : 0;
}

id<SPTPlayer> SGPublishedPlayer(void) {
    return sg_publishedPlayer;
}

static void publishFrom(id player, SPTPlayerState *state) {
    uint64_t outer = sg_notifyingSerial;
    sg_notifyingSerial = ++sg_publicationSerial;
    sg_publishedPlayer = player;
    @try { publish(state); }
    @finally { sg_notifyingSerial = outer; }
}

BOOL SGCurrentPlayerPublication(SPTPlayerState *snapshot, id<SPTPlayer> *source) {
    if (snapshot != SGPlayerState() || (sg_notifyingSerial && sg_notifyingSerial != sg_publicationSerial)) return NO;
    *source = sg_publishedPlayer;
    return YES;
}

#ifndef SG_PLAYER_REPORT_FIXTURE
#import "Shared/Player/SGPlaybackTransitions.h"
#import <time.h>

NSString *SGURIString(id uri) {
    if ([uri isKindOfClass:NSString.class]) return uri;
    if ([uri isKindOfClass:NSURL.class]) return ((NSURL *)uri).absoluteString;
    return nil;
}

NSArray<SPTPlayerTrack *> *SGPlayerUpcomingTracks(SPTPlayerState *state, NSUInteger limit) {
    NSMutableArray<SPTPlayerTrack *> *tracks = [NSMutableArray array];
    id future = [state respondsToSelector:@selector(future)] ? state.future : nil;
    for (id track in [future isKindOfClass:NSArray.class] ? future : @[]) {
        if (![track isKindOfClass:objc_getClass("SPTPlayerTrack")]) continue;
        if (![(SPTPlayerTrack *)track trackTitle].length || !SGURIString([(SPTPlayerTrack *)track URI])) continue;
        [tracks addObject:track];
        if (tracks.count == limit) break;
    }
    return tracks;
}

SPTPlayerTrack *SGPlayerUpNextIn(SPTPlayerState *state) {
    id future = [state respondsToSelector:@selector(future)] ? state.future : nil;
    id next = [future isKindOfClass:NSArray.class] ? [future firstObject] : nil;
    if (![next isKindOfClass:objc_getClass("SPTPlayerTrack")]) return nil;
    NSString *uri = SGURIString([next URI]);
    return uri.length && ![uri isEqualToString:SGURIString(state.track.URI)] ? next : nil;
}

// Uses Spotify's combined options request (as the on-screen Repeat control does) so repeat changes
// apply in one command, including on radio/autoplay contexts overridden by RadioModes.
id SGPlayerAdvanceRepeat(id<SPTPlayer> player, SPTPlayerOptions *options) {
    if (!player) return nil;
    id state = SGPlayerState();
    BOOL allowContext = !SGPlayerRestricted(state, @"disallowTogglingRepeatContext");
    BOOL allowTrack = !SGPlayerRestricted(state, @"disallowTogglingRepeatTrack");
    if (!allowContext && !allowTrack) return nil;
    BOOL track = allowTrack && !options.repeatingTrack && (options.repeatingContext || !allowContext);
    BOOL context = allowContext && !options.repeatingTrack && (!options.repeatingContext || track);
    Class overridesClass = NSClassFromString(@"SPTPlayerOptionOverrides");
    if (overridesClass && [overridesClass instancesRespondToSelector:@selector(setRepeatingContext:)] &&
        [overridesClass instancesRespondToSelector:@selector(setRepeatingTrack:)]) {
        BOOL hasLogging = [player respondsToSelector:@selector(setOptions:loggingParams:)];
        if (hasLogging || [player respondsToSelector:@selector(setOptions:)]) {
            SPTPlayerOptionOverrides *overrides = [overridesClass new];
            overrides.repeatingContext = @(context);
            overrides.repeatingTrack = @(track);
            return hasLogging ? [player setOptions:overrides loggingParams:nil] : [player setOptions:overrides];
        }
    }
    if (track) return [player setRepeatingTrack:YES];
    if (context) return [player setRepeatingContext:YES];
    id contextResult = allowContext ? [player setRepeatingContext:NO] : nil;
    id trackResult = options.repeatingTrack && allowTrack ? [player setRepeatingTrack:NO] : nil;
    return allowContext ? contextResult : trackResult;
}

static NSHashTable<id<SGPlayerStateObserver>> *sg_reportObservers, *sg_upNextObservers, *sg_changeObservers;
static os_unfair_lock sg_stateLock = OS_UNFAIR_LOCK_INIT;
static SPTPlayerState *sg_playerState;
// The first player seen, weak: the app owns it.
static __weak id sg_playerInstance;
static NSString *sg_upNextURI, *sg_upNextCurrentURI;

void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    if (!observer) return;
    if (!sg_reportObservers) {
        sg_reportObservers = [NSHashTable weakObjectsHashTable];
        sg_upNextObservers = [NSHashTable weakObjectsHashTable];
        sg_changeObservers = [NSHashTable weakObjectsHashTable];
    }
    if ([observer respondsToSelector:@selector(playerStateDidReport:)]) [sg_reportObservers addObject:observer];
    if ([observer respondsToSelector:@selector(playerUpNextDidChange:)]) [sg_upNextObservers addObject:observer];
    if ([observer respondsToSelector:@selector(playerStateDidChange:)]) [sg_changeObservers addObject:observer];
}

SPTPlayerState *SGPlayerState(void) {
    os_unfair_lock_lock(&sg_stateLock);
    SPTPlayerState *snapshot = sg_playerState;
    os_unfair_lock_unlock(&sg_stateLock);
    return snapshot;
}

id SGPlayerInstance(void) {
    return sg_playerInstance;
}

static BOOL sameURI(NSString *a, NSString *b) {
    return a == b || [a isEqualToString:b];
}

typedef struct {
    uint64_t uptimeNS;
    double speed;
    BOOL paused, playing, loading, shuffling;
} PlaybackTransition;

enum { PlaybackTransitionCapacity = 64 };
static PlaybackTransition transitions[PlaybackTransitionCapacity];
static uint64_t transitionCount;

NSString *SGPlaybackTransitionDiagnostics(void) {
    NSCAssert(NSThread.isMainThread, @"Playback diagnostics require the main thread");
    if (!transitionCount) return @"(none)\n";
    NSMutableString *text = [NSMutableString string];
    uint64_t first = transitionCount - MIN(transitionCount, PlaybackTransitionCapacity);
    uint64_t startNS = transitions[first % PlaybackTransitionCapacity].uptimeNS;
    for (uint64_t i = first; i < transitionCount; i++) {
        PlaybackTransition entry = transitions[i % PlaybackTransitionCapacity];
        [text appendFormat:@"+%llums paused=%d playing=%d loading=%d shuffling=%d speed=%.17g\n",
            (entry.uptimeNS - startNS) / NSEC_PER_MSEC, entry.paused, entry.playing,
            entry.loading, entry.shuffling, entry.speed];
    }
    return text;
}

static BOOL updateStateIdentity(SPTPlayerState *state) {
    static NSString *lastTrack, *lastContext;
    static BOOL initialized, lastPaused, lastPlaying, lastLoading, lastShuffling;
    static double lastSpeed;
    SPTPlayerOptions *options = [state respondsToSelector:@selector(options)] ? state.options : nil;
    BOOL shuffling = [options respondsToSelector:@selector(shufflingContext)] && options.shufflingContext;
    NSString *track = SGURIString(state.track.URI), *context = SGURIString(state.contextURI);
    BOOL paused = state.isPaused, playing = state.isPlaying;
    BOOL loading = [state respondsToSelector:@selector(isLoading)] && state.isLoading;
    double speed = [state respondsToSelector:@selector(playbackSpeed)] ? state.playbackSpeed : 1.;
    // Match %a: signed zeros differ, but all NaNs share one identity.
    BOOL sameSpeed = (speed == lastSpeed && signbit(speed) == signbit(lastSpeed)) ||
                     (isnan(speed) && isnan(lastSpeed));
    BOOL sameScalars = paused == lastPaused && playing == lastPlaying && loading == lastLoading &&
                       shuffling == lastShuffling && sameSpeed;
    if (initialized && sameScalars && sameURI(track, lastTrack) && sameURI(context, lastContext)) return NO;
    if (initialized && !sameScalars) {
        transitions[transitionCount++ % PlaybackTransitionCapacity] = (PlaybackTransition){
            clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW), isnan(speed) ? NAN : speed,
            paused, playing, loading, shuffling
        };
    }
    initialized = YES;
    lastTrack = [track copy];
    lastContext = [context copy];
    lastPaused = paused;
    lastPlaying = playing;
    lastLoading = loading;
    lastShuffling = shuffling;
    lastSpeed = speed;
    return YES;
}

static void publish(SPTPlayerState *state) {
    static NSArray<id<SGPlayerStateObserver>> *pendingNext, *pendingChanges;
    static NSUInteger nextIndex, changeIndex;
    uint64_t serial = sg_notifyingSerial;
    {
        os_unfair_lock_lock(&sg_stateLock);
        __attribute__((objc_precise_lifetime, unused)) SPTPlayerState *previous = sg_playerState;
        sg_playerState = state;
        os_unfair_lock_unlock(&sg_stateLock);
    }
    for (id<SGPlayerStateObserver> observer in sg_reportObservers.allObjects) {
        if (serial != sg_publicationSerial) return;
        [observer playerStateDidReport:state];
    }
    if (serial != sg_publicationSerial) return;
    NSString *next = SGURIString(SGPlayerUpNextIn(state).URI);
    NSString *current = SGURIString(state.track.URI);
    if (!sameURI(next, sg_upNextURI) || !sameURI(current, sg_upNextCurrentURI)) {
        sg_upNextURI = [next copy];
        sg_upNextCurrentURI = [current copy];
        nextIndex = 0;
        pendingNext = sg_upNextObservers.allObjects;
    }
    while (nextIndex < pendingNext.count) {
        if (serial != sg_publicationSerial) return;
        [pendingNext[nextIndex++] playerUpNextDidChange:state];
    }
    if (serial != sg_publicationSerial) return;
    pendingNext = nil;
    if (updateStateIdentity(state)) {
        changeIndex = 0;
        pendingChanges = sg_changeObservers.allObjects;
        [NSNotificationCenter.defaultCenter postNotificationName:@"spotifyglass.playerStateChanged" object:state];
    }
    while (changeIndex < pendingChanges.count) {
        if (serial != sg_publicationSerial) return;
        [pendingChanges[changeIndex++] playerStateDidChange:state];
    }
    if (serial == sg_publicationSerial) pendingChanges = nil;
}
#endif

static void publishReport(id player, SPTPlayerState *state, uint64_t domain, uint64_t ticket) {
    if (domain != atomic_load(&sg_sourceDomain)) return;
    if (domain != sg_publishedDomain) {
        sg_publishedDomain = domain;
        sg_fenceTicket = sg_publishedTicket = 0;
        sg_publishedWall = NAN;
    }
    if (ticket <= sg_fenceTicket) return;
    double wall = state.timestamp ? state.timestamp.timeIntervalSinceReferenceDate : NAN;
    BOOL newer = ticket > sg_publishedTicket;
    BOOL conflict = isfinite(wall) && isfinite(sg_publishedWall) && wall != sg_publishedWall && (wall > sg_publishedWall) != newer;
    if (conflict && [player respondsToSelector:@selector(state)]) {
        uint64_t fence = atomic_load(&sg_reportIngress);
        id current = [(id<SPTPlayer>)player state];
        if (domain != atomic_load(&sg_sourceDomain) || sg_publishedTicket > fence || sg_fenceTicket >= fence) return;
        if ([current isKindOfClass:objc_getClass("SPTPlayerState")]) {
            sg_fenceTicket = sg_publishedTicket = fence;
            SPTPlayerState *snapshot = current;
            sg_publishedWall = snapshot.timestamp ? snapshot.timestamp.timeIntervalSinceReferenceDate : NAN;
            if (snapshot != SGPlayerState() || player != sg_publishedPlayer) publishFrom(player, snapshot);
            return;
        }
    }
    if (!newer) return;
    sg_publishedTicket = ticket;
    sg_publishedWall = wall;
    publishFrom(player, state);
}

static dispatch_block_t captureReport(id player, id state, BOOL platform, uint64_t *ingress) {
    if (![state isKindOfClass:objc_getClass("SPTPlayerState")]) return nil;
    os_unfair_lock_lock(&sg_sourceLock);
    if (!platform && sg_platformReported) {
        os_unfair_lock_unlock(&sg_sourceLock);
        return nil;
    }
    if ((platform && !sg_platformReported) || (player && sg_identifiedSource && player != sg_reportingPlayer)) {
        ++sg_sourceDomain;
        sg_reportingPlayer = nil;
        sg_identifiedSource = NO;
    }
    if (platform) sg_platformReported = YES;
    if (player) {
        sg_reportingPlayer = player;
        sg_identifiedSource = YES;
    }
    uint64_t domain = sg_sourceDomain;
    uint64_t ticket = atomic_fetch_add(&sg_reportIngress, 1) + 1;
    if (ingress) *ingress = ticket;
    os_unfair_lock_unlock(&sg_sourceLock);
    return ^{ publishReport(player, state, domain, ticket); };
}

static void deliverReport(dispatch_block_t apply) {
    if (!apply) return;
    if (NSThread.isMainThread) apply();
    else dispatch_async(dispatch_get_main_queue(), apply);
}

static void report(id player, id state, BOOL platform) {
    deliverReport(captureReport(player, state, platform, NULL));
}

typedef void (^SGPlatformPresentation)(id platform, id player, id state);
static SPTPlayerState *(*sg_lens)(id,SPTPlayerState *);
static __weak id sg_platform, sg_endpointPlayer;
static uint64_t sg_endpointDomain;

id<SGNowPlayingPlayer> SGNowPlayingPlayer(void) {
    return sg_platform;
}
static SGPlatformPresentation sg_present;
static _Atomic uint64_t sg_completions;
static _Atomic NSUInteger sg_writers;
static char sg_nonMainReceiver;
static uint64_t sg_version, sg_shownTicket, sg_shownVersion, sg_shownCompletion;
static BOOL sg_draining, sg_scheduled;

static void drainPresentation(void);
static void scheduleDrain(void) {
    if (sg_scheduled) return;
    sg_scheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ sg_scheduled = NO; drainPresentation(); });
}
static void drainPresentation(void) {
    id receiver = sg_platform, player = sg_publishedPlayer;
    uint64_t ticket = sg_publishedTicket, version = sg_version, writers = atomic_load(&sg_completions);
    if (sg_draining || atomic_load(&sg_writers) || !receiver || !player || player != sg_endpointPlayer ||
        sg_endpointDomain != SGPlayerPublishedSourceEpoch() || objc_getAssociatedObject(receiver,&sg_nonMainReceiver) ||
        ticket != atomic_load(&sg_reportIngress) ||
        (ticket == sg_shownTicket && version == sg_shownVersion && writers == sg_shownCompletion)) return;
    atomic_fetch_add(&sg_writers,1);
    sg_draining = YES;
    @try {
        SPTPlayerState *raw = SGPlayerState();
        id shown = sg_lens ? sg_lens(player,raw) : raw;
        if (ticket == atomic_load(&sg_reportIngress)) sg_present(receiver,player,shown);
    } @finally {
        uint64_t completed = atomic_fetch_add(&sg_completions,1)+1;
        atomic_fetch_sub(&sg_writers,1);
        sg_draining = NO;
        if (completed == writers+1 && ticket == sg_publishedTicket && version == sg_version) {
            sg_shownTicket = ticket; sg_shownVersion = version; sg_shownCompletion = completed;
        } else scheduleDrain();
    }
}
void SGSetPlayerStateLens(SPTPlayerState *(*lens)(id,SPTPlayerState *)) { sg_lens = lens; ++sg_version; }
void SGPlayerProjectionChanged(void) { ++sg_version; scheduleDrain(); }

void SGRetellPlayerState(void) {
    if (!NSThread.isMainThread || sg_draining) return;
    ++sg_version;
    drainPresentation();
}

static void platformCallback(id platform, id player, id state, SGPlatformPresentation original) {
    atomic_fetch_add(&sg_writers,1);
    uint64_t ticket = 0;
    dispatch_block_t captured = captureReport(player, state, YES, &ticket);
    BOOL main = NSThread.isMainThread;
    if (platform && !main) objc_setAssociatedObject(platform,&sg_nonMainReceiver,@YES,OBJC_ASSOCIATION_RETAIN);
    BOOL eligible = platform && main && captured && !objc_getAssociatedObject(platform,&sg_nonMainReceiver);
    id shown = state;
    if (eligible && ticket == atomic_load(&sg_reportIngress)) {
        sg_platform = platform; sg_present = original;
        sg_endpointPlayer = player; sg_endpointDomain = atomic_load(&sg_sourceDomain);
        if (sg_lens) shown = sg_lens(player,state);
    }
    uint64_t version = main ? sg_version : 0;
    @try { original(platform,player,shown); }
    @finally {
        uint64_t completed = atomic_fetch_add(&sg_completions,1)+1;
        atomic_fetch_sub(&sg_writers,1);
        deliverReport(^{
            if (captured) captured();
            if (player == sg_publishedPlayer && ticket == sg_publishedTicket && completed == atomic_load(&sg_completions)) {
                BOOL inlineProjection = eligible && shown != state && state == SGPlayerState() && version == sg_version;
                if (inlineProjection || shown == (sg_lens ? sg_lens(player,SGPlayerState()) : SGPlayerState())) {
                    sg_shownTicket = ticket; sg_shownVersion = sg_version; sg_shownCompletion = completed;
                    return;
                }
            }
            scheduleDrain();
        });
    }
}

#ifdef SG_PLAYER_REPORT_FIXTURE
void SGRHarnessPlatformCallback(id player, id state, dispatch_block_t original) {
    platformCallback(nil, player, state, ^(id platform, id source, id shown) { original(); });
}
#endif

#ifndef SG_PLAYER_REPORT_FIXTURE
@interface SGPlayerObserver : NSObject
@end

@implementation SGPlayerObserver
- (void)player:(id)player stateDidChange:(id)state {
    report(player, state, NO);
}
@end

static SGPlayerObserver *sg_ownObserver;
static __weak id sg_player;

id SGPlayer(void) {
    return sg_player;
}

%hook _TtC23NowPlaying_PlatformImpl28StatefulPlayerImplementation
- (void)player:(id)player stateDidChange:(id)state {
    void (*imp)(id, SEL, id, id) = &%orig;
    platformCallback(self, player, state, ^(id platform, id source, id shown) {
        imp(platform, @selector(player:stateDidChange:), source, SGPlayerVoiceShown(shown));
    });
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SGLog(@"player state: from %@, a %@, on the main thread %d", [player class], [state class], NSThread.isMainThread);
    });
}
%end

// Observers are added from several threads as the app starts; the first player seen is the one
// watched, the way KaraokeSource.x takes the first player the app asks.
%hook SPTEsperantoPlayer
- (void)addPlayerObserver:(id)observer {
    %orig;
    id player = self;
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    os_unfair_lock_lock(&lock);
    if (!sg_playerInstance) {
        sg_playerInstance = player;
        dispatch_async(dispatch_get_main_queue(), ^{
            sg_player = player;
            sg_ownObserver = [SGPlayerObserver new];
            [(id<SPTPlayer>)player addPlayerObserver:sg_ownObserver];
            id state = [player respondsToSelector:@selector(state)] ? [(id<SPTPlayer>)player state] : nil;
            if (state) report(player, state, NO);
        });
    }
    os_unfair_lock_unlock(&lock);
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"_TtC23NowPlaying_PlatformImpl28StatefulPlayerImplementation", @"SPTEsperantoPlayer", @"SPTPlayerState"]);
}

// SPTPlayerState has no device/locality field. Connect's own state observer supplies it.
// These selectors and the BOOL getter are present in Spotify 9.1.90's Objective-C metadata.
@protocol SGPlayerConnectLocation <NSObject>
- (BOOL)isPlayingLocally;
- (void)addStateObserver:(id)observer;
@end

NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"SGPlayerPlaybackLocationDidChangeNotification";
static BOOL sg_localPlayback;
static BOOL sg_reportedRemotePlayback;
static __weak id<SGPlayerConnectLocation> sg_connectManager;

BOOL SGPlayerPlaybackIsLocal(void) {
    return sg_localPlayback;
}

BOOL SGPlayerPlaybackIsRemote(void) {
    return sg_connectManager != nil && !sg_localPlayback;
}

static void updateLocation(id<SGPlayerConnectLocation> manager) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (manager != sg_connectManager) return;
        BOOL wasLocal = sg_localPlayback;
        sg_localPlayback = [manager isPlayingLocally];
        BOOL remote = SGPlayerPlaybackIsRemote();
        if (sg_localPlayback == wasLocal && remote == sg_reportedRemotePlayback) return;
        sg_reportedRemotePlayback = remote;
        [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerPlaybackLocationDidChangeNotification object:nil];
    });
}

@interface SGPlayerConnectObserver : NSObject
@end
@implementation SGPlayerConnectObserver
- (void)aggregator:(id<SGPlayerConnectLocation>)aggregator didUpdateAggregatorState:(id)state {
    updateLocation(aggregator);
}
@end

static SGPlayerConnectObserver *sg_connectObserver;
%group SGPlayerConnectLocationHooks
%hook _TtC22Connect_AggregatorImpl24ConnectAggregatorManager
- (void)addStateObserver:(id)observer {
    %orig;
    if (observer == sg_connectObserver) return;
    id<SGPlayerConnectLocation> manager = (id)self;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (sg_connectManager == manager) return;
        sg_connectManager = manager;
        if (!sg_connectObserver) sg_connectObserver = [SGPlayerConnectObserver new];
        [manager addStateObserver:sg_connectObserver];
        updateLocation(manager);
    });
}
%end
%end

%ctor {
    Class cls = NSClassFromString(@"_TtC22Connect_AggregatorImpl24ConnectAggregatorManager");
    Method local = class_getInstanceMethod(cls, @selector(isPlayingLocally));
    Method add = class_getInstanceMethod(cls, @selector(addStateObserver:));
    char type[16] = {0};
    if (local) method_getReturnType(local, type, sizeof(type));
    if (!local || !add || strcmp(type, @encode(BOOL)) ||
        method_getNumberOfArguments(local) != 2 || method_getNumberOfArguments(add) != 3) return;
    %init(SGPlayerConnectLocationHooks);
}
#endif
