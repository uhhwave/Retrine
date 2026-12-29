#import "WebRemote.h"
#import "SGRemotePlayback.h"
#import "SGRemoteServer.h"
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGLastTrack.h"
#import "Shared/Keyboard/Keyboard.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import <AVFoundation/AVFoundation.h>
#import <Network/Network.h>

extern NSNotificationName const SGKaraokeLookupReadyNotification;

static const NSUInteger queueLimit = 20;
static NSString *listeningURL;
static int lastError;
NSString *SGWebRemoteURL(void) { return listeningURL; }
int SGWebRemoteError(void) { return lastError; }

static NSDictionary *describe(SPTPlayerTrack *track, BOOL small) {
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    return SGRemoteTrack(track, SGURIString(track.URI), SGTrackUID(track), SGTrackPicture(metadata, small));
}

static BOOL perform(NSDictionary *command) {
    SPTPlayerState *state = SGPlayerState();
    NSArray *tracks = [command[@"action"] isEqual:@"playQueue"] ? SGPlayerUpcomingTracks(state, queueLimit) : nil;
    return SGRemotePerform(command, SGPlayerInstance(), state, tracks, ^BOOL(NSNumber *level, BOOL up) {
        return SGSetSystemVolume(level ? level.floatValue : SGKeyboardVolumeAfterStep(AVAudioSession.sharedInstance.outputVolume, up));
    });
}

@interface SGWebRemoteFeed : NSObject <SGPlayerStateObserver>
@property (nonatomic, weak) SGRemoteServer *server;
@property (nonatomic) NSString *trackID;
@property (nonatomic) NSDictionary *lyrics;
@property (nonatomic) BOOL pending;
@end

@implementation SGWebRemoteFeed
- (instancetype)init {
    if ((self = [super init])) {
        SGAddPlayerStateObserver(self);
        for (NSString *name in @[SGKaraokeLinesKeptNotification, SGRAutoTranslationDidChangeNotification,
                                 SGLyricsTranslationSavedNotification, SGLyricsTranslationRemovedNotification,
                                 SGLyricsTranslationsDidChangeNotification,
                                 SGLyricsOffsetsDidChangeNotification, SGLyricsWordTimingDidChangeNotification,
                                 SGLyricsReadingsDidChangeNotification, SGLyricsRomanisedDidChangeNotification,
                                 SGKaraokeLookupReadyNotification, SGLyricsDidReloadNotification]) {
            [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(lyricsChanged:) name:name object:nil];
        }
        [AVAudioSession.sharedInstance addObserver:self forKeyPath:@"outputVolume" options:0 context:NULL];
    }
    return self;
}
- (void)dealloc {
    [AVAudioSession.sharedInstance removeObserver:self forKeyPath:@"outputVolume"];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    dispatch_async(dispatch_get_main_queue(), ^{ [self.server stateChanged]; });
}
- (void)lyricsChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.server) return;
        if (([note.name isEqual:SGLyricsTranslationSavedNotification] || [note.name isEqual:SGLyricsTranslationRemovedNotification]) &&
            ![note.object isEqual:SGKaraokeLinesTrack(SGKaraokePlayingTrack())]) return;
        self.lyrics = nil;
        if ([note.name isEqual:SGKaraokeLookupReadyNotification] || [note.name isEqual:SGLyricsDidReloadNotification])
            [self requestMissingLyrics];
        [self.server stateChanged];
    });
}
- (void)refreshTrack {
    NSString *track = SGKaraokePlayingTrack();
    if ([track isEqual:_trackID] || (!track && !_trackID)) return;
    _trackID = track;
    _lyrics = nil;
    [self requestMissingLyrics];
}
- (void)requestMissingLyrics {
    if (_trackID.length && !SGKaraokeLinesForTrack(_trackID).count) SGKaraokeRequestLyrics(_trackID);
}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (_pending) return;
    _pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.pending = NO;
        if (!self.server) return;
        [self refreshTrack];
        [self.server stateChanged];
    });
}
- (void)playerStateDidChange:(SPTPlayerState *)state { [self playerStateDidReport:state]; }
- (void)prepareLyrics {
    NSString *track = _trackID;
    NSArray *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    NSArray *ordered = SGKaraokeInTimeOrder(lines);
    NSDictionary *initial = _lyrics = SGRemoteLyrics(ordered, SGKaraokeDelayMs());
    if (!lines.count) return;
    NSString *language = SGLyricsGeminiLanguage();
    NSArray *copies = [[NSArray alloc] initWithArray:ordered copyItems:YES];
    __weak SGWebRemoteFeed *weak = self;
    SGLyricsLoadTranslation(SGKaraokeLinesTrack(track), language, copies, ^BOOL {
        return weak.server && weak.lyrics == initial && [track isEqual:SGKaraokePlayingTrack()] &&
            lines == SGKaraokeLinesForTrack(track) && [language isEqual:SGLyricsGeminiLanguage()];
    }, ^{
        NSDictionary *translated = SGRemoteLyrics(copies, SGKaraokeDelayMs());
        if ([initial isEqual:translated]) return;
        weak.lyrics = translated;
        [weak.server stateChanged];
    });
}
+ (NSDictionary *)snapshotForTrack:(NSString *)trackID lyrics:(NSDictionary *)lyrics {
    SPTPlayerState *state = SGPlayerState();
    NSMutableArray *queue = [NSMutableArray array];
    for (SPTPlayerTrack *track in SGPlayerUpcomingTracks(state, queueLimit)) {
        NSMutableDictionary *row = [describe(track, YES) mutableCopy];
        row[@"index"] = @(queue.count);
        [queue addObject:row];
    }
    return SGRemotePlayback(state, describe(state.track, NO), trackID, SGKaraokePositionMs(),
                            AVAudioSession.sharedInstance.outputVolume, queue, lyrics);
}
- (NSDictionary *)snapshot {
    [self refreshTrack];
    if (!_lyrics) [self prepareLyrics];
    return [SGWebRemoteFeed snapshotForTrack:_trackID lyrics:_lyrics];
}
@end

@interface SGWebRemote : NSObject
@property (nonatomic) id lyricsReader;
@property (nonatomic) SGRemoteServer *server;
@property (nonatomic) SGWebRemoteFeed *feed;
@property (nonatomic) nw_path_monitor_t monitor;
@end

@implementation SGWebRemote
- (instancetype)init {
    if ((self = [super init])) {
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIApplicationDidEnterBackgroundNotification, UIApplicationWillTerminateNotification, SGWillRestartNotification])
            [center addObserver:self selector:@selector(stop:) name:name object:nil];
        for (NSString *name in @[UIApplicationWillEnterForegroundNotification, UIApplicationDidBecomeActiveNotification])
            [center addObserver:self selector:@selector(start:) name:name object:nil];
    }
    return self;
}
- (void)close {
    [_server stop];
    _server = nil;
    listeningURL = nil;
    lastError = 0;
}
- (void)stop:(NSNotification *)note {
    if (_monitor) nw_path_monitor_cancel(_monitor);
    _monitor = nil;
    [self close];
}
- (void)viewersChanged:(BOOL)present {
    if (present) {
        _lyricsReader = SGKaraokeAcquireReader();
        _feed = [SGWebRemoteFeed new];
        _feed.server = _server;
    } else {
        _feed.server = nil;
        _feed = nil;
        _lyricsReader = nil;
    }
}
- (SGRemoteServer *)serverWithResources:(NSURL *)resources {
    __weak SGWebRemote *weak = self;
    return [[SGRemoteServer alloc] initWithResources:resources state:^NSDictionary *{
        SGWebRemoteFeed *feed = weak.feed;
        if (feed) return [feed snapshot];
        NSString *track = SGKaraokePlayingTrack();
        // Without a permanent reader the cache can outlive a deleted import until SSE reconnects.
        NSArray *lines = track && SGKaraokeRuns() ? SGKaraokeLinesForTrack(track) : nil;
        return [SGWebRemoteFeed snapshotForTrack:track lyrics:SGRemoteLyrics(SGKaraokeInTimeOrder(lines), SGKaraokeDelayMs())];
    } control:^BOOL(NSDictionary *command) { return perform(command); }
      viewers:^(BOOL present) { [weak viewersChanged:present]; }];
}
- (void)listen {
    [self close];
    NSString *key = SGWebRemotePasscode();
    if (!key.length) { lastError = EACCES; return; }
    _server = [self serverWithResources:[SGResourceBundle().resourceURL URLByAppendingPathComponent:@"WebRemote"]];
    [_server start:SGWebRemotePort() passcode:SGHidden(SGKeyWebRemoteOpen) ? nil : key status:^(NSString *url, int error) {
        lastError = error;
        listeningURL = url;
    }];
}
- (void)start:(NSNotification *)note {
    if ([note.name isEqual:UIApplicationDidBecomeActiveNotification]) [_feed requestMissingLyrics];
    if (_monitor || !SGHidden(SGKeyWebRemote)) return;
    _monitor = nw_path_monitor_create();
    __weak SGWebRemote *weak = self;
    __weak nw_path_monitor_t monitor = _monitor;
    nw_path_monitor_set_queue(_monitor, dispatch_get_main_queue());
    nw_path_monitor_set_update_handler(_monitor, ^(nw_path_t path) {
        SGWebRemote *owner = weak;
        if (owner.monitor && owner.monitor == monitor) [owner listen];
    });
    nw_path_monitor_start(_monitor);
}
@end

void SGWebRemoteApply(void) {
    static SGWebRemote *remote;
    [remote stop:nil];
    remote = nil;
    if (!SGHidden(SGKeyWebRemote)) return;
    remote = [SGWebRemote new];
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) [remote start:nil];
}

__attribute__((constructor)) static void loadWebRemote(void) {
    if (SGHidden(SGKeyWebRemote)) dispatch_async(dispatch_get_main_queue(), ^{ SGWebRemoteApply(); });
}
