#import "Core/SGPrefs.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/SponsorBlock/SponsorBlock.h"
#import "EpisodeStep.h"
#import "SGPlace.h"
#import "SleepTimer.h"

static const double kMovedSeconds = 10, kTimerPauseSeconds = 10;
static const double kNearSeconds = 60, kNightSeconds = 12 * 3600;
// A paused video can report a brief play during loading or a seek.
static const double kStablePlaySeconds = 0.5;

static NSDictionary *sPause, *sTimerPlace;
static double sTimerEnded;
static NSString *sPlaying;
static BOOL sPlays;
static SPTPlayerState *sLast;
static NSUInteger sGeneration;
static SGAccountScope *sAccount;

double SGEpisodeStep(double pause) {
    return pause < 5 * 60 ? 0 : pause < 3600 ? 5 : pause < 6 * 3600 ? 10 : 15;
}

static double now(void) { return [NSDate dateWithTimeIntervalSinceNow:0].timeIntervalSince1970; }

static void keep(NSDictionary *pause) {
    if (!sAccount || sAccount != SGAccountScope.current) return;
    NSMutableDictionary *owned = [pause mutableCopy];
    owned[@"account"] = sAccount.key;
    sPause = owned;
    CFPreferencesSetAppValue((__bridge CFStringRef)SGKeyEpisodePause, (__bridge CFDictionaryRef)owned, kCFPreferencesCurrentApplication);
}

static NSString *episodeIn(SPTPlayerState *state) {
    NSString *uri = SGURIString(state.track.URI);
    return [uri hasPrefix:@"spotify:episode:"] ? uri : nil;
}

void SGEpisodeTimerSet(SPTPlayerState *state) {
    NSString *episode = episodeIn(state);
    sTimerEnded = 0;
    sTimerPlace = episode && sAccount ? @{@"episode": episode, @"seconds": @(state.isPaused ? state.positionAsOfTimestamp : state.position),
        @"context": [SGPlace placeIn:state].context ?: episode, @"account": sAccount.key} : nil;
}

static BOOL justStopped(void) { return sPause && now() - [sPause[@"at"] doubleValue] < kTimerPauseSeconds; }

static void endedBy(NSDictionary *place) {
    NSMutableDictionary *pause = [sPause mutableCopy];
    pause[@"timer"] = place;
    keep(pause);
    sTimerPlace = nil;
    sTimerEnded = 0;
}

void SGEpisodeTimerEnded(void) {
    if (!episodeIn(sLast)) sTimerPlace = nil;
    if (!sTimerPlace) return;
    if (justStopped()) endedBy(sTimerPlace);
    else sTimerEnded = now();
}

void SGEpisodeTimerKept(NSDictionary *place) {
    if (sPause[@"timer"] || ![place[@"account"] isEqual:sAccount.key]) return;
    if (!sPause) keep(@{@"episode": place[@"episode"], @"at": @(now())});
    endedBy(place);
}

void SGEpisodeSeeked(void) {
    if (sPlays || !sPause[@"seconds"] || ![sPause[@"episode"] isEqual:episodeIn(sLast)]) return;
    NSMutableDictionary *pause = [sPause mutableCopy];
    pause[@"seconds"] = nil;
    keep(pause);
}

static BOOL timerJustEnded(void) { return sTimerPlace && sTimerEnded > 0 && now() - sTimerEnded < kTimerPauseSeconds; }

static void stopped(NSString *episode, SPTPlayerState *at) {
    NSDictionary *timer = timerJustEnded() ? sTimerPlace : sPause[@"timer"];
    NSMutableDictionary *pause = [@{@"episode": episode, @"seconds": @(SGReportedSeconds(at)), @"at": @(now())} mutableCopy];
    pause[@"timer"] = timer;
    if (timerJustEnded()) sTimerPlace = nil;
    keep(pause);
}

static void started(NSString *episode, SPTPlayerState *state) {
    NSDictionary *pause = sPause, *timer = pause[@"timer"];
    BOOL same = [pause[@"episode"] isEqual:episode];
    if (!pause || (!same && (!timer || justStopped()))) return;
    NSMutableDictionary *left = same ? nil : [pause mutableCopy];
    left[@"timer"] = nil;
    keep(left);
    if (SGPlayerPlaybackIsRemote()) return;
    double seconds = SGReportedSeconds(state), age = now() - [pause[@"at"] doubleValue];
    if (same && pause[@"seconds"] && SGEnabled(SGKeyEpisodeStep)) {
        double step = SGEpisodeStep(age), stoppedAt = [pause[@"seconds"] doubleValue];
        double to = MAX(0, stoppedAt - step);
        if (step > 0 && seconds > to + 1 && seconds < stoppedAt + kMovedSeconds) {
            to = SGSponsorBlockStepBack(seconds, to);
            if (to >= 0 && to < seconds) {
                SGSleepTimerNoteStepBack(to);
                [(id<SPTPlayer>)SGPlayer() seekTo:to];
            }
        }
    }
    if (timer && ([timer[@"episode"] isEqual:episode] ? fabs(seconds - [timer[@"seconds"] doubleValue]) > kNearSeconds
                                                      : age < kNightSeconds)) SGOfferTimerPlace(timer);
}

@interface SGEpisodeWatch : NSObject <SGPlayerStateObserver>
@end
@implementation SGEpisodeWatch
- (void)accountChanged {
    SGAccountScope *account = SGAccountScope.current;
    if (account == sAccount) return;
    sAccount = account;
    sTimerPlace = nil;
    sPlaying = nil;
    sPlays = NO;
    sLast = nil;
    sGeneration++;
    NSDictionary *pause = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyEpisodePause];
    sPause = [pause[@"account"] isEqual:account.key] ? pause : nil;
}
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!sAccount || sAccount != SGAccountScope.current) return;
    NSString *episode = episodeIn(state), *playing = state.isPlaying && !state.isPaused ? episode : nil, *before = sPlaying;
    SPTPlayerState *last = sLast;
    if (state.isLoading && ![playing isEqual:before]) playing = nil;
    sLast = state;
    sPlaying = playing;
    if (before == playing || [before isEqual:playing]) return;
    if (sPlays || (before && timerJustEnded())) stopped(before, [before isEqual:episode] ? state : last);
    sPlays = NO;
    NSUInteger generation = ++sGeneration;
    if (playing) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kStablePlaySeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation != sGeneration || sAccount != SGAccountScope.current) return;
        sPlays = YES;
        started(playing, sLast);
    });
}
@end

__attribute__((constructor)) static void sg_watchEpisodes(void) {
    static SGEpisodeWatch *watch;
    watch = [SGEpisodeWatch new];
    [NSNotificationCenter.defaultCenter addObserver:watch selector:@selector(accountChanged) name:SGAccountDidChange object:nil];
    [watch accountChanged];
    SGAddPlayerStateObserver(watch);
}
