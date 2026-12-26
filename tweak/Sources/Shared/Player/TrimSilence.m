#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/Lossless/SGLossless.h"
#import "Shared/Sing/Sing.h"
#import "PlayerSettings.h"
#import "PlayerState.h"
#import "SpeedPitch.h"

static NSTimer *sg_timer;
static NSString *sg_episode;
static double sg_saved, sg_announced;
static CFAbsoluteTime sg_restUntil;
static const double kRestAfterStall = 60, kSaveAt = 5;

static void update(void) {
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    // Spotify also plays audiobook chapters as episodes.
    NSString *episode = !SGPlayerPlaybackIsRemote() && ([uri hasPrefix:@"spotify:episode:"] || [uri hasPrefix:@"spotify:chapter:"]) ? uri : nil;
    BOOL changed = episode != sg_episode && ![episode isEqualToString:sg_episode];
    if (changed) {
        sg_episode = [episode copy];
        sg_restUntil = 0;
    }
    BOOL wanted = episode && SGHidden(SGKeyTrimSilence);
    BOOL playing = wanted && state.isPlaying && !state.isPaused;
    BOOL buffering = playing && [state respondsToSelector:@selector(isBuffering)] && state.isBuffering;
    if (buffering && !state.isLoading) sg_restUntil = CFAbsoluteTimeGetCurrent() + kRestAfterStall;
    BOOL run = playing && !buffering && !state.isLoading && state.playbackSpeed > 0 &&
               CFAbsoluteTimeGetCurrent() >= sg_restUntil && !SGSingRuns() && !SGLosslessPlaying();
    BOOL draining = NO;
    if (!wanted || !state.isPaused || changed)
        draining = SGPlayerSetTrimsSilence(run, changed);
    double saved = SGPlayerTrimTimeSaved();
    if (saved > sg_saved && (saved - sg_saved >= kSaveAt || !playing)) {
        NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
        [store setDouble:[store doubleForKey:SGKeyTrimSilenceSaved] + saved - sg_saved forKey:SGKeyTrimSilenceSaved];
        sg_saved = saved;
    }
    if (!playing && !(draining && !state.isPaused)) {
        [sg_timer invalidate];
        sg_timer = nil;
    } else if (!sg_timer) {
        // Only while playing speech: retime report-driven readers even during long gaps between reports.
        sg_timer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
            update();
            double trimmed = SGPlayerTrimmedSeconds();
            if (trimmed != sg_announced) {
                sg_announced = trimmed;
                if (sg_episode) [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerSilenceTrimmedNotification object:nil];
            }
        }];
        [NSRunLoop.mainRunLoop addTimer:sg_timer forMode:NSRunLoopCommonModes];
    }
    if (changed) sg_announced = SGPlayerTrimmedSeconds();
}

SGModRow *SGTrimSilenceRow(void) {
    SGModRow *row = SGOptionRow(SGL(@"settings.trim_silence.title", @"Trim silence"),
        SGL(@"settings.trim_silence.subtitle", @"Shorten long pauses in podcasts and audiobooks. Music is unchanged."), SGKeyTrimSilence);
    row.changed = ^(BOOL on) { update(); };
    row.appliesAtOnce = YES;
    return row;
}

SGModRow *SGTrimSavedRow(void) {
    return SGSearchIdentified(SGStatRow(SGL(@"settings.trim_silence.saved", @"Time saved by trimming"), ^{
        double total = [NSUserDefaults.standardUserDefaults doubleForKey:SGKeyTrimSilenceSaved] + SGPlayerTrimTimeSaved() - sg_saved;
        return [NSString stringWithFormat:SGL(@"settings.sponsorblock.seconds", @"%.0f s"), total];
    }), SGKeyTrimSilenceSaved);
}

@interface SGTrimSilenceObserver : NSObject <SGPlayerStateObserver>
@end
@implementation SGTrimSilenceObserver
- (void)playerStateDidChange:(SPTPlayerState *)state { update(); }
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (sg_timer && [state respondsToSelector:@selector(isBuffering)] && state.isBuffering) update();
}
@end

__attribute__((constructor)) static void observeSpeech(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static SGTrimSilenceObserver *observer;
        SGAddPlayerStateObserver(observer = [SGTrimSilenceObserver new]);
        for (NSString *name in @[SGSpeedPitchOutputReady, SGPlayerPlaybackLocationDidChangeNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                update();
            }];
        }
        update();
    });
}
