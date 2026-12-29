#import <MediaPlayer/MediaPlayer.h>
#import "Core/SGCore.h"
#import "../now-playing/activity-clock.h"
#include "producer.inc"
#undef date
#undef sharedApplication
#undef timeIntervalSinceNow
#undef dateWithTimeIntervalSinceNow
#undef UIImageJPEGRepresentation

#define Check(condition) do { if (!(condition)) { \
    fprintf(stderr, "producer:%d: %s\n", __LINE__, #condition); exit(EXIT_FAILURE); \
} } while (0)

@interface App : NSObject
@property UIApplicationState applicationState;
@end
@implementation App
@end
static App *app;
@implementation UIApplication (ActivityClock)
+ (UIApplication *)activityApplication { return (id)app; }
@end

static NSTimeInterval now = 100000, due;
static dispatch_block_t fire;
@implementation NSDate (ActivityClock)
+ (NSDate *)activityDate { return [NSDate dateWithTimeIntervalSince1970:now]; }
+ (NSDate *)activityDateWithTimeIntervalSinceNow:(NSTimeInterval)t { return [self.activityDate dateByAddingTimeInterval:t]; }
- (NSTimeInterval)activityTimeIntervalSinceNow { return [self timeIntervalSinceDate:NSDate.activityDate]; }
@end
dispatch_time_t HarnessActivityTime(dispatch_time_t when, int64_t delta) {
    return (when == DISPATCH_TIME_NOW ? (dispatch_time_t)(now * NSEC_PER_SEC) : when) + delta;
}
void HarnessActivitySetTimer(dispatch_source_t timer, dispatch_time_t start, uint64_t interval, uint64_t leeway) {
    due = start == DISPATCH_TIME_FOREVER ? INFINITY : start / (double)NSEC_PER_SEC;
}
void HarnessActivityHandler(dispatch_source_t timer, dispatch_block_t handler) { fire = handler; }
NSData *HarnessActivityJPEGRepresentation(UIImage *image, CGFloat quality) { return UIImageJPEGRepresentation(image, quality); }

static BOOL showing = YES, accept = YES, pip;
static NSUInteger attempts, ends, exits;
static NSDate *started;
static NSTimeInterval stale;
static NSString *sentTitle;
@implementation SGLiveActivityBridge
+ (BOOL)isShowing { return showing; }
+ (NSString *)showingID { return showing ? @"card" : nil; }
+ (BOOL)mayBeLeft { return YES; }
+ (BOOL)canStart { return YES; }
+ (NSDate *)startedAtFor:(NSString *)identifier { return started; }
+ (void)end { Check(NSThread.isMainThread); ends++; showing = NO; }
+ (void)endBeforeExit { Check(NSThread.isMainThread); exits++; }
+ (BOOL)showWithView:(NSInteger)view paused:(BOOL)paused line:(NSString *)line nextLine:(NSString *)nextLine
              titles:(NSArray *)titles artists:(NSArray *)artists uris:(NSArray *)uris
                 tab:(NSInteger)tab title:(NSString *)title artist:(NSString *)artist shuffle:(BOOL)shuffle repeatMode:(NSInteger)repeatMode
            timerEnd:(NSDate *)timerEnd timerEndOfTrack:(BOOL)timerEndOfTrack timerEndOfAlbum:(BOOL)timerEndOfAlbum
   timerEndOfChapter:(NSNumber *)timerEndOfChapter
                tint:(NSString *)tint trackStart:(NSDate *)trackStart trackEnd:(NSDate *)trackEnd pausedAt:(NSNumber *)pausedAt
         translation:(NSString *)translation cover:(NSData *)cover textSize:(NSInteger)textSize
           alignment:(NSInteger)alignment noLyrics:(BOOL)noLyrics withoutLyrics:(NSInteger)withoutLyrics
              colors:(NSInteger)colors accent:(NSString *)accent progressBar:(BOOL)progressBar explicitBadge:(BOOL)explicitBadge
          staleAfter:(NSTimeInterval)staleAfter showing:(NSString *)identifier {
    Check(NSThread.isMainThread && (showing ? [identifier isEqual:@"card"] : !identifier));
    attempts++;
    stale = staleAfter;
    sentTitle = title;
    if (!accept) return NO;
    if (!showing) started = NSDate.activityDate;
    showing = YES;
    return YES;
}
@end

static NSArray *upcoming;
static SPTPlayerTrack *skippedTo;
@interface Report : NSObject
@property(nonatomic) Report *track;
@property(nonatomic) NSString *trackTitle, *URI;
@property(nonatomic) BOOL isPaused, isPlaying, isLoading;
@property(nonatomic) double position, positionAsOfTimestamp;
@end
@implementation Report
- (double)playbackSpeed { return 1; }
- (NSString *)artistName { return @"Artist"; }
- (id)state { return self; }
- (id)skipToNextTrackWithOptions:(id)options track:(SPTPlayerTrack *)track {
    skippedTo = track;
    return nil;
}
@end
static Report *state;
static id<SGPlayerStateObserver> observer;
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> value) { observer = value; }
SPTPlayerState *SGPlayerState(void) { return (id)state; }
NSString *SGURIString(id uri) { return uri; }
NSArray *SGPlayerUpcomingTracks(SPTPlayerState *s, NSUInteger limit) { return upcoming ?: @[]; }
id SGPlayerAdvanceRepeat(id<SPTPlayer> player, SPTPlayerOptions *options) { return nil; }
id SGKaraokePlayer(void) { return nil; }
id SGPlayer(void) { return upcoming ? state : nil; }
SGShownTrack *SGShownTrackNow(void) { return nil; }
void SGShownTrackArtwork(SGShownTrack *track, void (^done)(UIImage *)) { done(nil); }
NSString *SGKaraokePlayingTrack(void) { return nil; }
NSInteger SGKaraokePositionMs(void) { return -1; }
NSInteger SGKaraokeDelayMs(void) { return 0; }
BOOL SGKaraokeLookupEnded(NSString *track) { return NO; }
void SGKaraokeRequestLyrics(NSString *track) {}
id SGKaraokeObserveLinesKept(void (^changed)(NSNotification *)) { return nil; }
NSArray *SGKaraokeLinesForTrack(NSString *track) { return nil; }
SGKaraokeTiming SGKaraokePublishedTiming(NSArray *lines) { return SGKaraokeTimingNone; }
NSInteger SGKaraokePublishedLead(NSArray *lines, NSInteger position, NSInteger *ms) { *ms = -1; return -1; }
NSString *SGKaraokeLineText(SGKaraokeLine *line) { return @""; }
NSInteger SGKaraokeSungEnd(SGKaraokeLine *line) { return line.end; }
NSString *SGLyricsShownTranslation(SGKaraokeLine *line) { return nil; }
SGKaraokeLine *SGLyricsShownLine(NSString *track, NSArray *lines, NSInteger index, SGKaraokeLine **under) { return nil; }
NSString *SGLyricsShownLineTag(void) { return @""; }
NSString *SGLyricsGeminiLanguage(void) { return @""; }
void SGLyricsLoadTranslation(NSString *track, NSString *language, NSArray *lines, BOOL (^current)(void), void (^done)(void)) {}
BOOL SGLyricsPiPActive(void) { return pip; }
BOOL SGLiveActivityAllowedByInstall(void) { return YES; }
SGSleepTimerMode SGSleepTimerCurrentMode(void) { return SGSleepTimerOff; }
NSNotificationName const SGPodcastChaptersDidLoadNotification = @"harness.chapters";
void SGPodcastChaptersPrefetch(NSString *uri) {}
SGPodcastChapter *SGPodcastChapterAt(SPTPlayerState *state, NSInteger position) { return nil; }
NSDate *SGSleepTimerEnd(void) { return nil; }
void SGSetSleepTimer(SGSleepTimerMode mode, NSTimeInterval seconds) {}
void SGSleepTimerAdd(NSTimeInterval seconds) {}
BOOL SGSingOn(void) { return NO; }
double SGSingLeadOf(SPTPlayerState *s) { return 0; }
NSString *SGSingMissing(void) { return nil; }
void SGSetSingOn(BOOL on) {}
BOOL SGLikePlayingTrack(void) { return NO; }
void SGVitrineDJShortcut(NSString *ask, NSMutableDictionary *reply) { reply[@"failed"] = @"DJ unavailable in fixture"; }
NSString *SGL(NSString *key, NSString *english) { return english; }
void SGPrefsChanged(void) {}
void SGMigrateKey(NSString *from, NSString *to) {}
BOOL SGFlag(NSString *key, BOOL fallback) { return [key isEqual:SGKeyLiveActivity] || fallback; }
BOOL SGEnabled(NSString *key) { return NO; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return [key isEqual:SGKeyLiveActivityView] ? SGLiveActivityQueue : fallback; }
#define Note(name) NSNotificationName const name = @#name
Note(SGWillRestartNotification);
Note(SGLyricsPiPDidChangeNotification);
Note(SGLyricsAIResultDidChangeNotification);
Note(SGLyricsTranslationSavedNotification);
Note(SGLyricsTranslationsDidChangeNotification);
Note(SGLyricsReadingsDidChangeNotification);
Note(SGLyricsLanguageDidChangeNotification);
Note(SGKaraokeLookupReadyNotification);
Note(SGLyricsOffsetsDidChangeNotification);
Note(SGNowPlayingInfoDidChangeNotification);
Note(SGPlayerSpeedDidChangeNotification);

static void drain(void) {
    dispatch_async(dispatch_get_main_queue(), ^{ CFRunLoopStop(CFRunLoopGetMain()); });
    CFRunLoopRun();
}
static void post(NSNotificationName name) {
    [NSNotificationCenter.defaultCenter postNotificationName:name object:nil];
}
static void report(Report *track, BOOL playing) {
    state.track = track;
    state.isPlaying = playing;
    state.isPaused = !playing;
    [observer playerStateDidReport:(id)state];
    drain();
}
static void advance(NSTimeInterval seconds) {
    Check(due == now + seconds);
    now = due;
    fire();
}
static id tapQueue(NSNumber *offset) {
    skippedTo = nil;
    NSMutableDictionary *reply = [NSMutableDictionary dictionary];
    NSMutableDictionary *info = [@{@"reply": reply} mutableCopy];
    info[@"offset"] = offset;
    [NSNotificationCenter.defaultCenter postNotificationName:@"SGLiveActivityPlay" object:@"spotify:track:a" userInfo:info];
    Check([reply[@"said"] isEqual:@""]);
    return skippedTo;
}
static void checkQueueTaps(void) {
    Report *first = [Report new], *middle = [Report new], *last = [Report new];
    first.URI = last.URI = @"spotify:track:a";
    middle.URI = @"spotify:track:b";
    upcoming = @[first, middle, last];
    Check(tapQueue(@2) == last);
    Check(tapQueue(nil) == first);
    Check(tapQueue(@1) == first);
    upcoming = @[middle, last];
    Check(tapQueue(@2) == last);
    Check(tapQueue(@(-1)) == last);
    upcoming = @[middle];
    Check(tapQueue(@0) == nil);
    upcoming = nil;
}
static void rejectedUpdate(UIApplicationState mode, NSTimeInterval window) {
    app.applicationState = mode;
    started = NSDate.activityDate;
    NSUInteger before = attempts;
    accept = NO;
    post(mode == UIApplicationStateBackground ? UIApplicationDidEnterBackgroundNotification : UIApplicationDidBecomeActiveNotification);
    Check(attempts == before + 1 && !sg_shown && !sg_lastSent && !sg_sentQuiet && !sg_refusedAt);
    NSString *first = sentTitle;
    accept = YES;
    advance(20);
    Check(attempts == before + 2 && [sentTitle isEqual:first] && stale == window);
    post(SGPlayerSpeedDidChangeNotification);
    Check(attempts == before + 2);
}

int main(void) {
    @autoreleasepool {
        app = [App new];
        app.applicationState = UIApplicationStateBackground;
        started = NSDate.activityDate;
        launchProducer();
        drain();
        Check(observer && showing && !ends && !attempts);
        NSMutableDictionary *reply = [NSMutableDictionary dictionary];
        [NSNotificationCenter.defaultCenter postNotificationName:@"SGLiveActivityAction" object:@"toggle" userInfo:@{@"reply": reply}];
        Check(!reply.count);
        [NSNotificationCenter.defaultCenter postNotificationName:@"SGLiveActivityPlay" object:@"spotify:track:a" userInfo:@{@"reply": reply}];
        Check(!reply.count);
        [NSNotificationCenter.defaultCenter postNotificationName:@"SGLiveActivityAction" object:@"tab:0" userInfo:@{@"reply": reply}];
        Check([reply[@"said"] isEqual:@""]);
        SGSetLiveActivityEnabled(NO);
        SGSetLiveActivityEnabled(YES);
        SGSetLiveActivityEnabled(NO);
        SGSetLiveActivityEnabled(YES);
        post(SGWillRestartNotification);
        Check(exits == 1 && ends == 2);
        post(UIApplicationWillTerminateNotification);
        Check(exits == 2 && ends == 2);

        app.applicationState = UIApplicationStateActive;
        state = [Report new];
        Report *song = [Report new];
        song.URI = @"spotify:track:a";
        song.trackTitle = @"Song";
        report(song, YES);
        Check(showing && attempts == 1);
        report(song, NO);
        Check(showing && due == now + 20);
        pip = YES;
        post(SGLyricsPiPDidChangeNotification);
        drain();
        pip = NO;
        post(SGLyricsPiPDidChangeNotification);
        drain();
        Check(showing && ends == 2 && isinf(due));
        report(song, YES);
        Check(due == now + 20);
        song.trackTitle = nil;
        report(song, YES);
        state.isLoading = YES;
        report(nil, NO);
        Check(showing && ends == 2);
        state.isLoading = NO;
        report(nil, NO);
        report(nil, NO);
        Check(!showing && ends == 3 && isinf(due));
        song.trackTitle = @"Song";
        report(song, YES);
        Check(showing && [sentTitle isEqual:@"Song"]);

        rejectedUpdate(UIApplicationStateActive, 60);
        started = [NSDate activityDateWithTimeIntervalSinceNow:-3598];
        post(UIApplicationDidBecomeActiveNotification);
        advance(2);
        Check(ends == 4 && showing);
        rejectedUpdate(UIApplicationStateBackground, 28500);
        advance(28480);
        Check(ends == 5 && !showing);

        app.applicationState = UIApplicationStateActive;
        accept = NO;
        NSUInteger before = attempts;
        post(UIApplicationDidBecomeActiveNotification);
        post(SGPlayerSpeedDidChangeNotification);
        Check(attempts == before + 1 && !sg_shown && !sg_lastSent && !sg_sentQuiet);
        advance(10);
        Check(attempts == before + 2);
        accept = YES;
        song.URI = @"spotify:track:b";
        song.trackTitle = @"Next";
        report(song, YES);
        Check(showing && [sentTitle isEqual:@"Next"]);
        NSUInteger beforePiP = ends;
        pip = YES;
        post(SGLyricsPiPDidChangeNotification);
        drain();
        report(song, NO);
        Check(showing && ends == beforePiP);
        pip = NO;
        post(SGLyricsPiPDidChangeNotification);
        drain();
        Check(showing && ends == beforePiP && isinf(due));
        report(nil, NO);
        Check(!showing && ends == beforePiP + 1 && !sg_pipResumePending);
        report(nil, NO);
        Check(ends == beforePiP + 1);
        report(song, YES);
        Check(showing && due == now + 20);
        NSUInteger beforeGap = ends;
        report(nil, YES);
        Check(showing && due == now + 10);
        now += 9;
        report(song, YES);
        Check(showing && ends == beforeGap && due > now + 1);
        report(nil, YES);
        now += 30;
        fire();
        Check(showing && ends == beforeGap);
        advance(10);
        Check(!showing && ends == beforeGap + 1 && isinf(due));
        checkQueueTaps();
        SGSetLiveActivityEnabled(NO);
        puts("PASS live activity producer: exit, playback, retries and deadlines");
    }
}
