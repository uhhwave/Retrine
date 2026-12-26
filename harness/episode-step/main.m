#import "Core/SGCore.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AlbumQueue/AlbumQueueNotice.h"
#import "Shared/Player/SGAlbumPlaces.h"
#import "Shared/Player/EpisodeStep.h"
#import "Shared/Player/SleepTimer.h"
#import "../sleep-timer/clock.h"
#import "../harness-fail.h"

static NSString *const episode = @"spotify:episode:one";
static NSString *const song = @"spotify:track:one";
static NSString *const other = @"spotify:episode:two";
static SGAccountScope *account;
static UIViewController *controller;
static id<SGPlayerStateObserver> observer;
static SPTPlayerState *state;
static BOOL enabled = YES, remote;
static NSMutableArray<NSNumber *> *seeks;
static SGPlace *played;
static NSString *title, *label;
static dispatch_block_t action;
static NSMutableArray<void (^)(NSString *)> *deferred;

@implementation UIViewController @end
@implementation UIView @end
@implementation UIWindow @end
@implementation UIWindowScene @end
@implementation SPTPlayerState @end
@implementation SPTPlayerTrack @end
@implementation SGAccountScope
+ (instancetype)current { return account; }
@end
NSNotificationName const SGAccountDidChange = @"account";
NSNotificationName const UISceneDidActivateNotification = @"activated";
UIViewController *SGTopController(void) { return controller; }
NSString *SGL(NSString *key, NSString *english) { return english; }
void SGRequireClasses(NSArray *names) {}
NSString *SGURIString(id uri) { return uri; }
SPTPlayerState *SGPlayerState(void) { return state; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> watch) { observer = watch; }
BOOL SGPlayerPlaybackIsRemote(void) { return remote; }
BOOL SGEnabled(NSString *key) { return enabled; }
double SGSponsorBlockStepBack(double from, double to) { return to; }
void SGSleepTimerNoteStepBack(double seconds) {}
NSString *SGSpokenTime(double seconds) { return @"ten minutes"; }
void SGGoToPlace(SGPlace *place) { played = place; }

@interface TestPlayer : NSObject @end
@implementation TestPlayer
- (void)seekTo:(double)position {
    SGEpisodeSeeked();
    [seeks addObject:@(position)];
}
@end
id SGPlayer(void) { return [TestPlayer new]; }

static void leave(void) {
    NSArray *blocks = deferred;
    deferred = [NSMutableArray array];
    NSString *last = title;
    title = nil;
    action = nil;
    for (void (^block)(NSString *) in blocks) block(last);
}
@implementation SGGlassNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)text detail:(NSString *)detail symbol:(NSString *)symbol {
    title = text;
}
+ (void)offerIn:(UIWindow *)window title:(NSString *)text detail:(NSString *)detail label:(NSString *)spoken symbol:(NSString *)symbol action:(dispatch_block_t)run {
    title = text;
    label = spoken;
    action = run;
}
+ (BOOL)whenOfferLeaves:(void (^)(NSString *))block {
    if (!action) return NO;
    [deferred addObject:block];
    return YES;
}
+ (void)hideTitled:(NSString *)text { if ([title isEqual:text]) leave(); }
@end

static void signIn(NSString *key) {
    account = [SGAccountScope new];
    [account setValue:key forKey:@"key"];
    [NSNotificationCenter.defaultCenter postNotificationName:SGAccountDidChange object:nil];
}
static void report(NSString *uri, double seconds, BOOL paused, BOOL loading) {
    state = [SPTPlayerState new];
    SPTPlayerTrack *track = [SPTPlayerTrack new];
    [track setValue:uri forKey:@"URI"];
    [track setValue:@"context" forKey:@"provider"];
    [state setValue:track forKey:@"track"];
    [state setValue:@"spotify:show:test" forKey:@"contextURI"];
    [state setValue:@(paused) forKey:@"isPaused"];
    [state setValue:@(!paused) forKey:@"isPlaying"];
    [state setValue:@(loading) forKey:@"isLoading"];
    [state setValue:@(seconds) forKey:@"positionAsOfTimestamp"];
    [state setValue:@(seconds) forKey:@"position"];
    [observer playerStateDidReport:state];
}
static void play(NSString *uri, double seconds) {
    report(uri, seconds, NO, NO);
    HarnessClockAdvance(1);
}
static void stopped(double seconds, double age) {
    report(episode, seconds, YES, NO);
    HarnessClockAdvance(age);
    [seeks removeAllObjects];
}
static void front(BOOL active) {
    UIWindowScene *scene = controller.view.window.windowScene;
    scene.activationState = active ? UISceneActivationStateForegroundActive : UISceneActivationStateBackground;
    if (active) [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidActivateNotification object:scene];
}
static void steps(void) {
    HARNESS_CHECK(!SGEpisodeStep(299) && SGEpisodeStep(300) == 5 && SGEpisodeStep(3599) == 5);
    HARNESS_CHECK(SGEpisodeStep(3600) == 10 && SGEpisodeStep(21599) == 10 && SGEpisodeStep(21600) == 15);
    play(episode, 600);
    stopped(600, 400);
    play(episode, 600);
    HARNESS_CHECK([seeks isEqual:@[@595]]);
    stopped(595, 5);
    play(episode, 595);
    HARNESS_CHECK(!seeks.count);
    stopped(4, 30000);
    play(episode, 4);
    HARNESS_CHECK([seeks isEqual:@[@0]]);
    stopped(600, 30000);
    play(episode, 592);
    HARNESS_CHECK([seeks isEqual:@[@585]]);
    for (NSNumber *position in @[@580, @900, @0]) {
        stopped(600, 30000);
        play(episode, position.doubleValue);
        HARNESS_CHECK(!seeks.count);
    }
    stopped(600, 30000);
    SGEpisodeSeeked();
    play(episode, 595);
    HARNESS_CHECK(!seeks.count);
    stopped(600, 30000);
    report(episode, 600, NO, NO);
    HarnessClockAdvance(.08);
    report(episode, 600, YES, NO);
    HarnessClockAdvance(1);
    HARNESS_CHECK(!seeks.count);
    play(episode, 600);
    HARNESS_CHECK([seeks isEqual:@[@585]]);
    stopped(600, 400);
    report(episode, 0, NO, YES);
    HarnessClockAdvance(1);
    play(episode, 600);
    HARNESS_CHECK([seeks isEqual:@[@595]]);
    stopped(600, 400);
    remote = YES;
    play(episode, 600);
    remote = NO;
    play(episode, 600);
    HARNESS_CHECK(!seeks.count);
    stopped(600, 400);
    play(song, 50);
    report(song, 60, YES, NO);
    HarnessClockAdvance(30000);
    play(song, 60);
    HARNESS_CHECK(!seeks.count);
    play(episode, 600);
    HARNESS_CHECK([seeks isEqual:@[@585]]);
}

static void timers(void) {
    enabled = NO;
    SGEpisodeTimerSet(state);
    SGEpisodeTimerEnded();
    stopped(1500, 30000);
    front(NO);
    play(episode, 1500);
    HARNESS_CHECK(!seeks.count && !title);
    front(YES);
    HARNESS_CHECK([title isEqual:@"Go back to 10:00"] && [label containsString:@"ten minutes"]);
    action();
    HARNESS_CHECK([seeks isEqual:@[@600]]);
    leave();
    front(YES);
    HARNESS_CHECK(!title);
    play(episode, 600);
    SGEpisodeTimerSet(state);
    stopped(1500, 0);
    SGEpisodeTimerEnded();
    HarnessClockAdvance(400);
    title = @"Go back to song";
    action = ^{};
    play(other, 100);
    HARNESS_CHECK([title isEqual:@"Go back to song"]);
    leave();
    HARNESS_CHECK([title isEqual:@"Go back to 10:00"]);
    title = @"Added";
    leave();
    HARNESS_CHECK([title isEqual:@"Go back to 10:00"]);
    action();
    HARNESS_CHECK([played.track isEqual:episode] && played.seconds == 600);
    leave();
    play(episode, 600);
    SGEpisodeTimerSet(state);
    SGEpisodeTimerEnded();
    stopped(630, 400);
    play(episode, 630);
    HARNESS_CHECK(!title);
    enabled = YES;
    stopped(600, 30000);
    signIn(@"one");
    play(episode, 600);
    HARNESS_CHECK([seeks isEqual:@[@585]]);
    SGEpisodeTimerSet(state);
    SGEpisodeTimerEnded();
    stopped(1500, 30000);
    signIn(@"two");
    play(episode, 1500);
    HARNESS_CHECK(!seeks.count && !title);
}

int main(int argc, char **argv) { @autoreleasepool {
    HarnessClockStart();
    controller = [UIViewController new];
    controller.view = [UIView new];
    controller.view.window = [UIWindow new];
    controller.view.window.windowScene = [UIWindowScene new];
    seeks = [NSMutableArray array];
    deferred = [NSMutableArray array];
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    if (argc == 1) [store removeObjectForKey:SGKeyEpisodePause];
    signIn(@"one");
    if (argc == 1) {
        steps();
        timers();
        signIn(@"one");
        play(episode, 600);
        SGEpisodeTimerSet(state);
        SGEpisodeTimerEnded();
        stopped(2000, 0);
        NSMutableDictionary *pause = [[store dictionaryForKey:SGKeyEpisodePause] mutableCopy];
        HARNESS_CHECK(pause[@"timer"] != nil);
        pause[@"at"] = @(NSDate.date.timeIntervalSince1970 - 30000);
        [store setObject:pause forKey:SGKeyEpisodePause];
    } else {
        play(episode, 2000);
        HARNESS_CHECK([seeks isEqual:@[@1985]] && [title isEqual:@"Go back to 10:00"]);
        HARNESS_CHECK(![store objectForKey:SGKeyEpisodePause]);
    }
    [store synchronize];
    puts("PASS: episode rewind and timer offers");
    return 0;
} }
