// ListeningStats.h says what Listening stats is. This is the recording: PlayerState's observer is told
// when the track or playing changes, never the position, so a play's length is the continuous time it
// spent playing, and it is written down when the next track takes over. The same track again, on repeat one
// or queued twice in a row, keeps its URI but gets a new playbackId, which changes no flag the observer
// announces, so that boundary is taken from the reports. A seek keeps the playbackId and splits nothing.
//
// A play in progress is also written down when the app terminates or the mod restarts it (SGWillRestartNotification).
// ponytail: a play cut off by Spotify being killed is lost; position polling would catch it.
#import "Core/SGCore.h"
#import "Core/SGDataRoot.h"
#import "Shared/Player/PlayerState.h"
#import "ListeningStats.h"
#import "SGPlayLog.h"
#import "OtherDevices.h"
#import <mach/mach_time.h>
#import <stdatomic.h>

static NSTimeInterval continuousSeconds(void) {
    static mach_timebase_info_data_t timebase;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ mach_timebase_info(&timebase); });
    return (double)mach_continuous_time() * timebase.numer / timebase.denom / NSEC_PER_SEC;
}

static SGPlayLog *sg_log;
static BOOL (^sg_djChoice)(SPTPlayerTrack *, NSString *);

void SGListeningSetDJChoice(BOOL (^chosen)(SPTPlayerTrack *, NSString *)) {
    sg_djChoice = [chosen copy];
}

SGPlayLog *SGListeningLog(void) {
    if (!sg_log) {
        NSURL *file = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"Listening.tsv"];
        if (file) sg_log = [[SGPlayLog alloc] initWithPath:file.path];
    }
    return sg_log;
}

SGPlayLog *SGListeningChosenLog(void) {
    static SGPlayLog *log;
    if (!log) {
        NSURL *file = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"Chosen.tsv"];
        if (file) log = [[SGPlayLog alloc] initWithPath:file.path];
    }
    return log;
}

NSString *SGListeningStatsSummary(void) {
    if (!SGEnabled(SGKeyListeningStats)) return SGL(@"common.off", @"Off");
    // Opening settings shouldn't load the listening history just to count it.
    if (!sg_log.playsGeneration || sg_log.loadError) return SGL(@"common.on", @"On");
    return @(sg_log.plays.count).stringValue;
}

static NSString *stringIn(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

// The playback instance of a state, nil when this Spotify does not give one.
static NSString *playbackIDOf(SPTPlayerState *state) {
    SEL selector = NSSelectorFromString(@"playbackId");
    if (![state respondsToSelector:selector]) return nil;
    NSString *playbackID = stringIn([(NSObject *)state valueForKey:@"playbackId"]);
    return playbackID.length ? playbackID : nil;
}

@interface SGPlayRecorder : NSObject <SGPlayerStateObserver>
@end

@implementation SGPlayRecorder {
    SGPlay *_play;
    double _duration;
    SGPlayClock *_clock;
    NSString *_playbackID; // the playing one's, nil until a state gives it
    NSString *_finishedPlaybackID; // the one finished last: a late report of it is stale, not a replay
    NSString *_replayedURI; // the track reloaded for a higher quality: its next playbackId continues this play
    BOOL _replayPending;    // SGListeningReplayPending(YES) is in flight
    BOOL _replayConsumed;   // the pending reload's new playbackId was already adopted before SGListeningReplayed
    SPTPlayerState *_state;
    BOOL _recordingEnabled;
    BOOL _chosen;
    BOOL _here;
}

static SGPlayRecorder *sg_recorder;

- (instancetype)init {
    if ((self = [super init])) _recordingEnabled = SGEnabled(SGKeyListeningStats);
    return self;
}

// Songs and local files; not ads, episodes or the silence between.
static BOOL isMusic(NSString *uri) {
    return [uri hasPrefix:@"spotify:track:"] || [uri hasPrefix:@"spotify:local:"];
}

// The metadata can come after the track does, so what is missing is filled in on every report.
- (void)fill:(SPTPlayerState *)state {
    SPTPlayerTrack *track = state.track;
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    if (!_play.title.length) _play.title = stringIn(track.trackTitle) ?: stringIn(metadata[@"title"]) ?: @"";
    if (!_play.artist.length) _play.artist = stringIn(metadata[@"artist_name"]) ?: stringIn(track.artistName) ?: @"";
    if (!_play.album.length) _play.album = stringIn(metadata[@"album_title"]) ?: @"";
    if (_duration <= 0) _duration = state.duration;
}

- (void)finishAt:(NSTimeInterval)now {
    BOOL counts = _play.title.length && _play.artist.length && SGPlayCounts(_clock.listenedSeconds, _duration);
    if (_here && _play && (!counts || now > _clock.endedAt + 1) && SGHidden(SGKeyOtherPlays))
        SGOtherDeviceLeft((int64_t)now);
    if (counts) {
        _play.end = (int64_t)_clock.endedAt;
        _play.ms = (int64_t)(_clock.listenedSeconds * 1000);
        [SGListeningLog() record:_play];
        if (_chosen) {
            SGPlay *choice = [SGPlay new];
            choice.uri = _play.uri;
            choice.title = choice.artist = choice.album = @"";
            choice.end = _play.end;
            choice.ms = _play.ms;
            [SGListeningChosenLog() record:choice];
        }
    }
    _play = nil;
    _clock = nil;
    _finishedPlaybackID = _playbackID;
    _playbackID = nil;
}

- (void)setQualityReplayPending:(BOOL)pending {
    _replayPending = pending;
    _replayConsumed = NO;
    _replayedURI = pending ? [_play.uri copy] : nil;
}

- (void)noteQualityReplay {
    if (_replayPending) {
        _replayPending = NO;
        if (!_replayConsumed) _replayedURI = [_play.uri copy];
        _replayConsumed = NO;
    } else {
        _replayedURI = [_play.uri copy];
    }
}

// The playing track began again: same URI, a different playback instance. Reports from other threads can
// arrive late, so the id of the play just finished never starts one.
- (BOOL)replayedIn:(SPTPlayerState *)state {
    NSString *playbackID = playbackIDOf(state);
    return _playbackID && playbackID && ![playbackID isEqualToString:_playbackID] &&
        ![playbackID isEqualToString:_finishedPlaybackID];
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (_playbackID && [playbackIDOf(state) isEqualToString:_finishedPlaybackID]) return;
    _state = state;
    if (![SGURIString(state.track.URI) isEqualToString:_play.uri]) return;
    // Buffering changes are reports, not playerStateDidChange: events.
    [self updateState:state elapsed:continuousSeconds() at:NSDate.date.timeIntervalSince1970];
}

- (void)updateState:(SPTPlayerState *)state elapsed:(NSTimeInterval)elapsed at:(NSTimeInterval)now {
    _state = state;
    if (!_recordingEnabled) return;
    [_clock setPlaying:NO elapsed:elapsed at:now];
    NSString *uri = SGURIString(state.track.URI);
    BOOL same = [uri isEqualToString:_play.uri];
    BOOL replayed = same && [self replayedIn:state];
    if (replayed && _replayedURI && [uri isEqualToString:_replayedURI]) {
        _finishedPlaybackID = _playbackID;
        _playbackID = playbackIDOf(state);
        _replayedURI = nil;
        if (_replayPending) _replayConsumed = YES;
        replayed = NO;
    } else if (!same || replayed) {
        _replayedURI = nil;
        _replayPending = NO;
        _replayConsumed = NO;
        if (_play) [self finishAt:now];
        if (isMusic(uri)) {
            _play = [SGPlay new];
            _play.uri = uri;
            _chosen = sg_djChoice && sg_djChoice(state.track, uri);
            _duration = 0;
            _here = NO;
            _clock = [SGPlayClock new];
        }
    }
    if (!_play) return;
    if (!_playbackID) _playbackID = playbackIDOf(state);
    [self fill:state];
    BOOL loading = [state respondsToSelector:@selector(isLoading)] && state.isLoading;
    BOOL buffering = [state respondsToSelector:@selector(isBuffering)] && state.isBuffering;
    BOOL audible = state.isPlaying && !state.isPaused && !loading && !buffering && !SGPlayerPlaybackIsRemote();
    if (audible) {
        _here = YES;
        double speed = [state respondsToSelector:@selector(playbackSpeed)] ? state.playbackSpeed : 1;
        _clock.secondsPerPlay = speed > 0 ? _duration / speed : _duration;
    }
    [_clock setPlaying:audible elapsed:elapsed at:now];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    [self updateState:state elapsed:continuousSeconds() at:NSDate.date.timeIntervalSince1970];
}

- (void)playbackLocationChanged:(NSNotification *)note {
    // Connect can finish a handoff after the last playing-state report.
    if (_play) [self playerStateDidChange:_state];
}

- (void)historyErased {
    if (![SGURIString(_state.track.URI) isEqualToString:_play.uri]) _playbackID = nil;
    _play = nil;
    _clock = nil;
    _recordingEnabled = SGEnabled(SGKeyListeningStats);
    [self playerStateDidChange:_state];
}

// Only enabled intervals own a play. Finish the old interval before changing
// consent, then start afresh from the latest state without waiting for a report.
- (void)recordingChanged:(BOOL)enabled elapsed:(NSTimeInterval)elapsed at:(NSTimeInterval)now {
    if (enabled == _recordingEnabled) return;
    [_clock setPlaying:NO elapsed:elapsed at:now];
    [self finishAt:now];
    SGOtherDeviceRecording(enabled, (int64_t)now);
    _recordingEnabled = enabled;
    if (enabled) [self updateState:_state elapsed:elapsed at:now];
}

- (void)terminate {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    [_clock setPlaying:NO elapsed:continuousSeconds() at:now];
    [self finishAt:now];
    if (![SGListeningLog() drainForTermination])
        NSLog(@"[spotifyglass] history: final recorder write not confirmed before termination");
    if (sg_djChoice && ![SGListeningChosenLog() drainForTermination])
        NSLog(@"[spotifyglass] history: final chosen song write not confirmed before termination");
}

@end

void SGListeningReplayPending(BOOL pending) {
    [sg_recorder setQualityReplayPending:pending];
}

void SGListeningReplayed(int64_t at) {
    [sg_recorder noteQualityReplay];
    if (SGEnabled(SGKeyListeningStats) && SGHidden(SGKeyOtherPlays)) SGOtherDeviceLeft(at);
}

%ctor {
    static atomic_uint_fast64_t notificationRevision;
    // Accessed only on main, including when the enabled value did not change.
    static uint_fast64_t appliedRevision;
    SGPlayRecorder *recorder = sg_recorder = [SGPlayRecorder new];
    if (!SGEnabled(SGKeyListeningStats)) SGOtherDeviceRecording(NO, (int64_t)NSDate.date.timeIntervalSince1970);
    SGAddPlayerStateObserver(recorder);
    [NSNotificationCenter.defaultCenter addObserver:recorder selector:@selector(playbackLocationChanged:)
        name:SGPlayerPlaybackLocationDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayLogDidEraseNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            if (note.object != sg_log) return;
            SGOtherDeviceErase((int64_t)NSDate.date.timeIntervalSince1970);
            [SGListeningChosenLog() erase];
            // A queued consent transition from before erase cannot restart the clock in the past.
            appliedRevision = atomic_fetch_add_explicit(&notificationRevision, 1, memory_order_relaxed) + 1;
            [recorder historyErased];
        }];
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            // Invalidate before reading: defaults observers have no ordering.
            // Capture each transition on the posting thread; a later main-queue
            // read could miss an off/on pair while main was busy.
            uint_fast64_t revision = atomic_fetch_add_explicit(&notificationRevision, 1, memory_order_relaxed) + 1;
            SGPrefsChanged();
            BOOL enabled = SGEnabled(SGKeyListeningStats);
            NSTimeInterval elapsed = continuousSeconds();
            NSTimeInterval now = NSDate.date.timeIntervalSince1970;
            dispatch_block_t apply = ^{
                // Main can apply a newer notification synchronously before a
                // worker's queued snapshot arrives. Never replay the older one.
                if (revision <= appliedRevision) return;
                appliedRevision = revision;
                [recorder recordingChanged:enabled elapsed:elapsed at:now];
            };
            if (NSThread.isMainThread) apply();
            else dispatch_async(dispatch_get_main_queue(), apply);
        }];
    [NSNotificationCenter.defaultCenter addObserver:recorder selector:@selector(terminate) name:UIApplicationWillTerminateNotification object:nil];
    // A deliberate restart exits without that notification, so it posts its own.
    [NSNotificationCenter.defaultCenter addObserver:recorder selector:@selector(terminate) name:SGWillRestartNotification object:nil];
}
