#import "../harness-fail.h"
#import "Redesigned/Radio/RadioStream.h"
#import "Redesigned/Radio/RadioPlacement.h"
#import "Shared/Player/PlayerState.h"

static NSNumber *placement;
BOOL SGRedesignedUI(void) { return YES; }
NSInteger SGInt(NSString *key, NSInteger fallback) {
    return placement && [key isEqual:@"spotifyglass.redesign.radio.placement"] ? placement.integerValue : fallback;
}

static SGRRadioStream *live;
static NSURL *url;
static BOOL paused, playbackCategory;
@implementation SGRRadioStream
{
    BOOL _previousCategory;
}
- (void)start:(NSURL *)source station:(NSString *)name {
    HARNESS_CHECK(!live && !SGPlayerState().isPlaying);
    _previousCategory = playbackCategory;
    playbackCategory = YES;
    live = self;
    url = source;
    paused = NO;
}
- (void)pause { paused = YES; }
- (void)closeRestoringAudioCategory:(BOOL)restore {
    if (restore) playbackCategory = _previousCategory;
    if (live == self) live = nil;
}
@end

@interface Spotify : NSObject
@property BOOL isPlaying, isPaused, isLoading;
@property BOOL pauseRequested;
@end
@implementation Spotify
- (id)pause:(id)options { self.pauseRequested = YES; return nil; }
- (id)state { return self; }
@end

static Spotify *spotify;
static id<SGPlayerStateObserver> observer;
id<SPTPlayer> SGPublishedPlayer(void) { return (id)spotify; }
id SGPlayerInstance(void) { return spotify; }
SPTPlayerState *SGPlayerState(void) { return (id)spotify; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> recipient) { observer = recipient; }

static void report(BOOL playing) {
    spotify.isPlaying = playing;
    spotify.isPaused = !playing;
    [observer playerStateDidReport:SGPlayerState()];
}

static void catalog(void) {
    NSArray<SGRStation *> *all = SGRStations(SGRRadioAll);
    NSMutableSet *urls = [NSMutableSet set];
    for (SGRStation *station in all) {
        HARNESS_CHECK(station.name.length && station.streams.count);
        for (NSURL *source in station.streams) {
            HARNESS_CHECK([source.scheme isEqual:@"https"] && source.host.length && ![urls containsObject:source]);
            [urls addObject:source];
        }
    }
    for (NSInteger filter = SGRRadioChill; filter < SGRRadioFilterCount; filter++)
        HARNESS_CHECK(SGRStations(filter).count);
    HARNESS_CHECK(([[SGRStations(SGRRadioFocus) valueForKey:@"name"] isEqual:@[@"laut.fm · Lofi", @"WQXR"]]));
    HARNESS_CHECK(([[SGRStations(SGRRadioAmbient) valueForKey:@"name"] isEqual:@[@"Ambient Modern", @"Ambient Sleeping Pill"]]));
}

int main(void) {
    @autoreleasepool {
        catalog();
        spotify = [Spotify new];
        SGRStation *station = SGRStations(SGRRadioClassical).firstObject;
        SGRRadioPlayer *player = SGRRadioPlayer.shared;
        [player play:station];
        HARNESS_CHECK(!live && player.state == SGRRadioStopped && SGRRadioLocation() == SGRRadioDisabled);
        placement = @1;
        HARNESS_CHECK(SGRRadioLocation() == SGRRadioTab);
        report(YES);
        [player play:station];
        HARNESS_CHECK(spotify.pauseRequested && !live && player.state == SGRRadioWaitingForSpotify);
        report(NO);
        HARNESS_CHECK(live && player.state == SGRRadioBuffering);
        SGRRadioStream *first = live;
        [player stream:first changed:SGRRadioFailed];
        HARNESS_CHECK(live && live != first && [url.absoluteString isEqual:@"https://stream.wqxr.org/wqxr.aac"]);
        [player stream:live changed:SGRRadioPlaying];
        [player stream:live metadata:@"Symphony"];
        [player stream:first metadata:@"Stale"];
        [player stream:first changed:SGRRadioFailed];
        HARNESS_CHECK([player.track isEqual:@"Symphony"] && player.state == SGRRadioPlaying);
        [player toggle];
        HARNESS_CHECK(paused && player.state == SGRRadioPaused);
        [player stream:live request:SGRRadioPlaying];
        HARNESS_CHECK(live && !paused && [url.absoluteString isEqual:@"https://stream.wqxr.org/wqxr"]);
        [player stream:live changed:SGRRadioPlaying];
        report(YES);
        HARNESS_CHECK(!live && !player.station && player.state == SGRRadioStopped);
        HARNESS_CHECK(playbackCategory);
        [player play:station];
        [player stop];
        report(NO);
        HARNESS_CHECK(!live && player.state == SGRRadioStopped);
        playbackCategory = NO;
        [player play:station];
        spotify.isLoading = YES;
        spotify.isPaused = NO;
        [observer playerStateDidReport:SGPlayerState()];
        HARNESS_CHECK(!live && playbackCategory);
        spotify.isLoading = NO;
        report(NO);
        playbackCategory = NO;
        placement = @2;
        HARNESS_CHECK(SGRRadioLocation() == SGRRadioHome);
        [player play:SGRStations(SGRRadioLoFi).firstObject];
        [player stream:live changed:SGRRadioFailed];
        HARNESS_CHECK(!live && player.state == SGRRadioFailed);
        [player toggle];
        HARNESS_CHECK(live && player.state == SGRRadioBuffering);
        placement = @0;
        [NSNotificationCenter.defaultCenter postNotificationName:SGRRadioPlacementChanged object:nil];
        HARNESS_CHECK(!live && !player.station && !player.active && !playbackCategory);
        placement = @3;
        HARNESS_CHECK(SGRRadioLocation() == SGRRadioDisabled);
        puts("PASS live radio catalog, filters, placement, handoff, fallback, controls and retry");
    }
}
