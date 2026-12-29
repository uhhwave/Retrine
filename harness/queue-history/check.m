// The Music queue page's History across picks (issue #82, item 4): a song picked out of Continue Playing, a song of
// History played again, Spotify's own History rewound or begun anew, and the motion of a pick. The production
// PlayerQueue.m with Spotify as the only behavioral double; harness/player/queue-check.m keeps the list's other checks.
#import <UIKit/UIKit.h>
#import "../album-covers/automatic-stills.h"
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/AlbumQueue/AlbumQueueNotice.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/DJQueue.h"
#import "Shared/Player/SleepTimer.h"
#import "Redesigned/Player/PlayerMix.h"
#import "Redesigned/Player/PlayerQueue.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "../harness-fail.h"

NSNotificationName const SGDJQueueDidChangeNotification = @"fixture.djQueue";
SGDJPlayableSnapshot *SGDJQueuePlayableSnapshot(void) { return nil; }
BOOL SGDJQueueSelectOccurrence(SGDJPlayableSnapshot *snapshot, NSUInteger index) { return NO; }
BOOL SGPlayerVoice(void) { return NO; }
void SGPlayFeedback(NSInteger feedback) {}
BOOL SGOpenSpotifyURI(NSURL *uri) { return NO; }
UIColor *SGRPlayerLitColor(void) { return UIColor.systemGreenColor; }
id SGRMenuStyle(id style, UIView *view) { return style; }
void SGAskToErase(NSString *title, NSString *message, NSString *button, void (^then)(void)) {}
BOOL SGAutoplayNow(void) { return NO; }
void SGAddAutoplayObserver(id observer) {}
void SGRemoveAutoplayObserver(id observer) {}
void SGSetAutoplay(BOOL on, void (^done)(NSInteger error)) { if (done) done(0); }
static void (^metadataHandler)(NSData *body, void (^done)(NSData *data, NSInteger status, NSError *error));
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, void (^done)(NSData *data, NSInteger status, NSError *error)) {
    if (metadataHandler) metadataHandler(body, done);
    else if (done) done(nil, 0, nil);
    return ^{};
}
@implementation SGGlassNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {}
@end

@implementation SPTPlayerTrack
@end
@implementation SPTPlayerState
@end
@implementation SGRGlyphView
- (instancetype)initWithSymbol:(NSString *)symbol pointSize:(CGFloat)size weight:(UIImageSymbolWeight)weight {
    return [super initWithFrame:CGRectZero];
}
- (void)setSymbol:(NSString *)symbol animated:(BOOL)animated {}
@end
@interface QueueTrack : SPTPlayerTrack
@property(nonatomic, copy) NSString *UID;
@end
@implementation QueueTrack
@synthesize UID = _queueUID;
@end
@interface QueueState : SPTPlayerState
@property NSString *queueRevision;
@property NSString *playbackId;
@end
@implementation QueueState
@end
@interface SPTCommandOptions : NSObject
@property (nonatomic) BOOL overrideRestrictions;
@end
@implementation SPTCommandOptions
@end
@interface QueueTask : NSObject
@property (nonatomic, copy) void (^ok)(id);
@property (nonatomic, copy) void (^err)(NSError *);
@end
@implementation QueueTask
- (id)addCallback:(void (^)(id))ok { self.ok = ok; return self; }
- (id)addErrorCallback:(void (^)(NSError *))err { self.err = err; return self; }
@end
@interface SPTSkipPrevOptions : NSObject
@property (nonatomic) BOOL overrideRestrictions;
@end
@implementation SPTSkipPrevOptions
@end
@interface QueueSnapshot : NSObject <NSCopying>
@property SPTPlayerTrack *track;
@property NSArray *prevTracks;
@property NSArray *nextTracks;
@end
@implementation QueueSnapshot
- (id)copyWithZone:(NSZone *)zone {
    QueueSnapshot *copy = [QueueSnapshot new];
    copy.track = self.track;
    copy.prevTracks = self.prevTracks;
    copy.nextTracks = self.nextTracks;
    return copy;
}
@end
// Records the commands; the checks then report what Spotify would.
@interface QueuePlayer : NSObject
@property QueueSnapshot *currentQueue;
@property SPTPlayerTrack *skippedTo, *rewoundTo;
@property NSMutableArray<NSArray<SPTPlayerTrack *> *> *writtenQueues;
@property NSMutableArray<SPTPlayerTrack *> *addedTracks;
@property QueueTask *pendingWriteTask;
@property BOOL deferWrite, editable;
@end
@implementation QueuePlayer
- (BOOL)respondsToSelector:(SEL)aSelector {
    if (aSelector == @selector(setQueue:options:)) return self.editable;
    return [super respondsToSelector:aSelector];
}
- (instancetype)init {
    if ((self = [super init])) {
        _writtenQueues = [NSMutableArray array];
        _addedTracks = [NSMutableArray array];
    }
    return self;
}
- (void)fetchQueue:(void (^)(id))callback on:(dispatch_queue_t)queue { callback(self.currentQueue); }
- (id)setQueue:(QueueSnapshot *)queue options:(id)options {
    [self.writtenQueues addObject:queue.nextTracks ?: @[]];
    self.currentQueue = queue;
    if (self.deferWrite) {
        self.pendingWriteTask = [QueueTask new];
        return self.pendingWriteTask;
    }
    return nil;
}
- (id)addToQueue:(SPTPlayerTrack *)track {
    [self.addedTracks addObject:track];
    return nil;
}
- (id)skipToNextTrackWithOptions:(id)options track:(SPTPlayerTrack *)track { self.skippedTo = track; return nil; }
- (id)skipToPreviousTrackWithOptions:(id)options track:(SPTPlayerTrack *)track { self.rewoundTo = track; return nil; }
@end

static QueueState *state;
static QueuePlayer *player;
static NSHashTable *observers;
static UIWindow *window;
static int checked;
SPTPlayerState *SGPlayerState(void) { return state; }
id SGPlayerInstance(void) { return player; }
id<SPTPlayer> SGPublishedPlayer(void) { return (id)player; }
id SGPlayer(void) { return player; }
id SGPlayerAdvanceRepeat(id<SPTPlayer> value, SPTPlayerOptions *options) { return nil; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    if (!observers) observers = [NSHashTable weakObjectsHashTable];
    [observers addObject:observer];
}
NSString *SGURIString(id uri) { return [uri isKindOfClass:NSURL.class] ? [uri absoluteString] : uri; }
NSArray *SGPlayerUpcomingTracks(SPTPlayerState *value, NSUInteger limit) { return value.future ?: @[]; }
NSString *SGL(NSString *key, NSString *english) { return english; }
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
BOOL SGEnabled(NSString *key) { return SGFlag(key, YES); }
NSInteger SGInt(NSString *key, NSInteger fallback) { return fallback; }
UIVisualEffect *SGRGlassEffect(void) { return [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]; }
void SGSetEnabled(NSString *key, BOOL on) {}
void SGPresentDark(UIViewController *controller) { controller.overrideUserInterfaceStyle = UIUserInterfaceStyleDark; }
UIViewController *SGTopController(void) { return window.rootViewController; }
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
SGRThemePalette *SGRThemeForPage(NSString *page) { return nil; }
UIColor *SGRAccent(void) { return UIColor.greenColor; }
CGRect SGRSettledPlayerRect(UIWindow *window) { return CGRectNull; }
NSNotificationName const SGRPlayerVisibilityDidChangeNotification = @"FixturePlayerVisibility";
NSNotificationName const SGRAccentDidChangeNotification = @"FixtureAccentChange";
UIColor *SGRSecondary(void) { return UIColor.grayColor; }
UIColor *SGRStockSecondary(void) { return [UIColor colorWithWhite:1 alpha:0.65]; }
const CGFloat SGRGrid = 8;
const NSTimeInterval SGRCrossfade = 0;
BOOL SGRIncreaseContrast(void) { return NO; }
BOOL SGRReduceMotion(void) { return NO; }
// Motion: by default each animation lands at once and its completion is held until flushed, so a check can look at
// where it sends things. With realMotion it runs as SGRMotionLayout does (a 0.45 s critically damped spring), and the
// largest row offset it starts from is kept.
static BOOL realMotion;
static CGFloat startedFrom;
static NSMutableArray *heldCompletions;
static UITableView *watchedTable;
void SGRAnimate(SGRMotion motion, void (^animations)(void), void (^completion)(BOOL finished)) {
    if (!animations) return;
    if (realMotion) {
        for (UITableViewCell *cell in watchedTable.visibleCells) startedFrom = MAX(startedFrom, cell.transform.ty);
        [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                         animations:animations completion:completion];
        return;
    }
    animations();
    if (!completion) return;
    if (!heldCompletions) heldCompletions = [NSMutableArray array];
    [heldCompletions addObject:[completion copy]];
}
static void flushMotion(void) {
    NSArray *held = heldCompletions;
    heldCompletions = nil;
    for (void (^completion)(BOOL) in held) completion(YES);
}
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) {
    return [UIFont preferredFontForTextStyle:style];
}
SGTransitionFacts *SGAutoMixCurrentTransition(void) { return nil; }
BOOL SGAutoMixAccountAllows(void) { return YES; }
void SGAutoMixApply(BOOL on) {}
SGSleepTimerMode SGSleepTimerCurrentMode(void) { return SGSleepTimerOff; }
NSUInteger SGSleepTimerRevision(void) { return 0; }
void SGSleepTimerAdd(NSTimeInterval seconds) {}
NSDate *SGSleepTimerEnd(void) { return nil; }
void SGSetSleepTimer(SGSleepTimerMode mode, NSTimeInterval seconds) {}
BOOL SGRMixShowsQueue(void) { return NO; }
BOOL SGRMixTrackIs(SPTPlayerTrack *track, NSString *uri, NSString *uid) { return NO; }
BOOL SGTransitionSettingsRead(SGTransitionSettings *settings) { return NO; }
const CGFloat SGRRadiusThumb = 6;
static void (^coverLoadHandler)(NSURL *url, void (^done)(UIImage *image));
NSURL *SGRPlayerTrackCoverURL(SPTPlayerTrack *track, NSString *album, BOOL small) { return nil; }
NSProgress *SGRLoadTrackCover(NSURL *url, void (^done)(UIImage *image)) {
    if (coverLoadHandler) coverLoadHandler(url, done);
    else done(nil);
    return nil;
}
NSNotificationName const SGAutoMixTransitionDidChangeNotification = @"queue-history.mix";
NSNotificationName const SGAutoMixPlayerOptionsDidChangeNotification = @"queue-history.options";
NSNotificationName const SGTransitionSettingsDidChangeNotification = @"queue-history.transition-settings";

@interface SGRPlayerQueueController : UITableViewController
- (SPTPlayerTrack *)trackAt:(NSIndexPath *)path;
- (CGFloat)restOffset;
@end

static void check(BOOL condition, NSString *message) {
    checked++;
    printf("%s %s\n", condition ? "PASS" : "FAIL", message.UTF8String);
    fflush(stdout);
    if (!condition) HARNESS_FAIL(@"%@", message);
}

// A song of a context, its uri and uid its name unless a uid is given (a second report of one song can carry another).
static QueueTrack *song(NSString *name) {
    QueueTrack *track = [QueueTrack new];
    track.UID = name;
    [track setValue:[@"spotify:track:" stringByAppendingString:name] forKey:@"URI"];
    [track setValue:name forKey:@"trackTitle"];
    [track setValue:@"context" forKey:@"provider"];
    return track;
}
static QueueTrack *again(QueueTrack *track, NSString *uid) {
    QueueTrack *copy = song(track.trackTitle);
    copy.UID = uid;
    return copy;
}
static NSArray<QueueTrack *> *songs(NSString *prefix, NSInteger count) {
    NSMutableArray *list = [NSMutableArray array];
    for (NSInteger i = 0; i < count; i++) [list addObject:song([NSString stringWithFormat:@"%@%ld", prefix, (long)i])];
    return list;
}

static NSUInteger revision;
// Spotify reports `current` playing, `past` its History oldest first and `future`.
static void spotify(SPTPlayerTrack *current, NSArray *past, NSArray *future) {
    [state setValue:current forKey:@"track"];
    [state setValue:past forKey:@"reverse"];
    [state setValue:future forKey:@"future"];
    player.currentQueue.track = current;
    player.currentQueue.prevTracks = past;
    player.currentQueue.nextTracks = future;
    state.queueRevision = [NSString stringWithFormat:@"%lu", (unsigned long)++revision];
    for (id<SGPlayerStateObserver> observer in observers.allObjects)
        if ([observer respondsToSelector:@selector(playerStateDidReport:)]) [observer playerStateDidReport:state];
}

static SGRPlayerQueueController *list;

static NSInteger sectionWhere(BOOL (^test)(id group)) {
    NSArray *groups = [list valueForKey:@"groups"];
    for (NSUInteger i = 0; i < groups.count; i++) if (test(groups[i])) return (NSInteger)i;
    return NSNotFound;
}
static NSArray<NSString *> *names(NSArray<SPTPlayerTrack *> *tracks) {
    NSMutableArray *values = [NSMutableArray array];
    for (SPTPlayerTrack *track in tracks) [values addObject:track.trackTitle];
    return values;
}
static NSArray<NSString *> *history(void) {
    NSInteger section = sectionWhere(^BOOL(id group) { return [[group valueForKey:@"history"] boolValue]; });
    if (section == NSNotFound) return @[];
    return names([[list valueForKey:@"groups"][(NSUInteger)section] valueForKey:@"tracks"]);
}
static NSInteger upcomingSection(void) {
    return sectionWhere(^BOOL(id group) { return [[group valueForKey:@"upcoming"] boolValue]; });
}
static NSIndexPath *upcoming(NSInteger row) { return [NSIndexPath indexPathForRow:row inSection:upcomingSection()]; }
static NSIndexPath *historyRow(NSString *name) {
    NSInteger section = sectionWhere(^BOOL(id group) { return [[group valueForKey:@"history"] boolValue]; });
    NSUInteger at = [history() indexOfObject:name];
    if (section == NSNotFound || at == NSNotFound) HARNESS_FAIL(@"no History row %@", name);
    return [NSIndexPath indexPathForRow:(NSInteger)at inSection:section];
}
static void tap(NSIndexPath *path) {
    [list tableView:list.tableView didSelectRowAtIndexPath:path];
}
static void settle(void) {
    flushMotion();
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    flushMotion();
    [list.tableView layoutIfNeeded];
}
static NSString *joined(NSArray<NSString *> *values) { return [values componentsJoinedByString:@" "]; }
static void expectHistory(NSArray<NSString *> *expected, NSString *what) {
    check([history() isEqual:expected], [NSString stringWithFormat:@"%@ (History: %@)", what, joined(history())]);
}
static NSArray<UIView *> *snapshotClips(void) {
    NSMutableArray *clips = [NSMutableArray array];
    for (UIView *view in list.tableView.subviews) {
        if (view.clipsToBounds && view.layer.zPosition == 50 && ![view isKindOfClass:UITableViewCell.class]) [clips addObject:view];
    }
    return clips;
}

// Wait for WindowServer to commit the freshly shown window's initial frame so snapshotViewAfterScreenUpdates:NO
// sees rendered rows the way a user tapping a visible row does.
static void waitForInitialPaint(void) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2.0];
    NSTimeInterval frameInterval = 1.0 / window.windowScene.screen.maximumFramesPerSecond;
    for (;;) {
        [CATransaction flush];
        UITableViewCell *first = [list.tableView cellForRowAtIndexPath:upcoming(0)];
        UITableViewCell *second = [list.tableView cellForRowAtIndexPath:upcoming(1)];
        if (first.layer.presentationLayer && second.layer.presentationLayer &&
            [first snapshotViewAfterScreenUpdates:NO] && [second snapshotViewAfterScreenUpdates:NO]) return;
        if (deadline.timeIntervalSinceNow <= 0) break;
        // WindowServer presentation need not wake an otherwise idle run loop.
        NSDate *nextFrame = [NSDate dateWithTimeIntervalSinceNow:frameInterval];
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[nextFrame earlierDate:deadline]];
    }
    HARNESS_FAIL(@"initial queue rows did not render before snapshot check");
}

static void run(void) {
    player = [QueuePlayer new];
    player.currentQueue = [QueueSnapshot new];
    state = [QueueState new];
    state.playbackId = @"playback";
    NSArray<QueueTrack *> *past = songs(@"h", 3), *context = songs(@"c", 12);
    QueueTrack *playing = song(@"now");
    spotify(playing, past, context);

    UIViewController *page = SGRPlayerQueuePage();
    page.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [window.rootViewController addChildViewController:page];
    page.view.frame = window.rootViewController.view.bounds;
    [window.rootViewController.view addSubview:page.view];
    [page didMoveToParentViewController:window.rootViewController];
    SGRPlayerQueuePageConfigure(page, 90, nil);
    [page.view layoutIfNeeded];
    list = (SGRPlayerQueueController *)page.childViewControllers.firstObject;
    watchedTable = list.tableView;
    settle();
    waitForInitialPaint();
    expectHistory(@[@"h0", @"h1", @"h2"], @"History starts as Spotify reports it");

    // 1. A song further down Continue Playing, Spotify keeping the songs skipped as played.
    check(fabs(list.tableView.contentOffset.y - [list restOffset]) < 1, @"the list opens at rest");
    tap(upcoming(2));
    check(player.skippedTo == context[2], @"a song to come skips ahead to that song");
    spotify(context[2], [past arrayByAddingObjectsFromArray:@[playing, context[0], context[1]]], [context subarrayWithRange:NSMakeRange(3, 9)]);
    NSArray<UIView *> *clips = snapshotClips();
    UIView *skippedSnap = clips.firstObject.subviews.firstObject;
    check(clips.count == 1 && clips.firstObject.subviews.count == 2 && skippedSnap.alpha < 0.01 && skippedSnap.transform.ty < -1,
          [NSString stringWithFormat:@"the two songs skipped are carried up with the rows and fade instead of vanishing (%lu pictures, moved %.0f)",
                                     (unsigned long)clips.firstObject.subviews.count, skippedSnap.transform.ty]);
    check(CGRectGetMinY(clips.firstObject.frame) - list.tableView.contentOffset.y >= 0,
          @"their pictures are cut off where the songs to come begin");
    settle();
    check(snapshotClips().count == 0, @"the pictures are gone once the motion ends");
    expectHistory(@[@"h0", @"h1", @"h2", @"now"], @"the song that was playing joins History; the songs skipped stay out");

    // 2. A song picked out of autoplay: Spotify begins another History, empty, then one of its own.
    NSArray<QueueTrack *> *autoplay = songs(@"a", 6);
    for (QueueTrack *track in autoplay) [track setValue:@"autoplay" forKey:@"provider"];
    spotify(context[2], [past arrayByAddingObjectsFromArray:@[playing, context[0], context[1]]],
            [[context subarrayWithRange:NSMakeRange(3, 2)] arrayByAddingObjectsFromArray:autoplay]);
    settle();
    NSArray *groups = [list valueForKey:@"groups"];
    check([names([groups[(NSUInteger)upcomingSection() + 1] valueForKey:@"tracks"]) isEqual:names(autoplay)],
          @"autoplay's songs stand under their own heading");
    tap([NSIndexPath indexPathForRow:3 inSection:upcomingSection() + 1]);
    check(player.skippedTo == autoplay[3], @"the autoplay song picked is skipped to");
    spotify(context[2], [past arrayByAddingObjectsFromArray:@[playing, context[0], context[1]]], autoplay);
    expectHistory(@[@"h0", @"h1", @"h2", @"now"], @"the report before Spotify moves leaves History as it was");
    QueueTrack *started = again(autoplay[3], @"a3-started");
    spotify(started, @[again(autoplay[0], @"a0-x"), again(autoplay[1], @"a1-x"), again(autoplay[2], @"a2-x")], [autoplay subarrayWithRange:NSMakeRange(4, 2)]);
    settle();
    expectHistory(@[@"h0", @"h1", @"h2", @"now", @"c2"], @"a new context's History keeps the songs played before it and leaves its skipped songs out");
    spotify(autoplay[4], @[again(autoplay[0], @"a0-x"), again(autoplay[1], @"a1-x"), again(autoplay[2], @"a2-x"), started], @[autoplay[5]]);
    settle();
    expectHistory(@[@"h0", @"h1", @"h2", @"now", @"c2", @"a3"], @"songs Spotify records after the pick join History in the order played");

    // 3. Songs of History played again. Spotify holds a3 in its History, a4 is to come, and "now" is kept by the page only.
    UITableViewCell *kept = [list tableView:list.tableView cellForRowAtIndexPath:historyRow(@"now")];
    player.skippedTo = player.rewoundTo = nil;
    tap(historyRow(@"now"));
    check(!player.rewoundTo && !player.skippedTo && kept.accessibilityTraits == UIAccessibilityTraitStaticText,
          @"a row only the page keeps, which Spotify has neither behind nor to come, plays nothing and reads as text");
    tap(historyRow(@"a3"));
    check(player.rewoundTo == started && !player.skippedTo, @"a song in Spotify's History is played again by going back to Spotify's own song");
    settle();
    spotify(started, @[again(autoplay[0], @"a0-x"), again(autoplay[1], @"a1-x"), again(autoplay[2], @"a2-x")], @[autoplay[4], autoplay[5]]);
    settle();
    expectHistory(@[@"h0", @"h1", @"h2", @"now", @"c2", @"a4"],
                  @"Spotify rewinding keeps every song played: the song played again leaves its place, the one that was playing joins");
    // a4 is now to come again, and only the page lists it as History.
    player.skippedTo = player.rewoundTo = nil;
    tap(historyRow(@"a4"));
    check(player.skippedTo == autoplay[4] && !player.rewoundTo, @"a row only the page keeps, to come in Spotify's queue, is skipped ahead to");
    spotify(autoplay[4], @[again(autoplay[0], @"a0-x"), again(autoplay[1], @"a1-x"), again(autoplay[2], @"a2-x"), started], @[autoplay[5]]);
    settle();
    expectHistory(@[@"h0", @"h1", @"h2", @"now", @"c2", @"a3"], @"played from the songs to come, History still holds every song played but the one playing");

    // A pick while the page still carries History: before Spotify moves, a new revision shows the same History.
    QueueTrack *extra = song(@"x");
    tap(upcoming(0));
    check(player.skippedTo == autoplay[5], @"the next song is picked");
    spotify(autoplay[4], @[again(autoplay[0], @"a0-x"), again(autoplay[1], @"a1-x"), again(autoplay[2], @"a2-x"), started], @[autoplay[5], extra]);
    settle();
    expectHistory(@[@"h0", @"h1", @"h2", @"now", @"c2", @"a3"], @"a report before the song picked plays leaves the carried History in place");
    spotify(autoplay[5], @[again(autoplay[0], @"a0-x"), again(autoplay[1], @"a1-x"), again(autoplay[2], @"a2-x"), started, autoplay[4]], @[extra]);
    settle();
    expectHistory(@[@"h0", @"h1", @"h2", @"now", @"c2", @"a3", @"a4"], @"then the song that was playing joins it");

    // 4. Clear hides what is shown; songs played after it show again.
    [list performSelector:@selector(clearHistory)];
    settle();
    expectHistory(@[], @"Clear empties History");
    spotify(extra, @[again(autoplay[0], @"a0-x"), again(autoplay[1], @"a1-x"), again(autoplay[2], @"a2-x"), started, autoplay[4], autoplay[5]], @[]);
    settle();
    expectHistory(@[@"a5"], @"Clear keeps hidden what it hid, and the song that was playing joins once it moves on");

    // Clear between a pick and Spotify moving: the song still playing is not lost.
    NSArray<QueueTrack *> *pending = songs(@"k", 4);
    spotify(pending[0], @[], [pending subarrayWithRange:NSMakeRange(1, 3)]);
    settle();
    tap(upcoming(1));
    [list performSelector:@selector(clearHistory)];
    settle();
    spotify(pending[2], @[pending[0], pending[1]], @[pending[3]]);
    settle();
    expectHistory(@[@"k0"], @"Clear before the song picked plays keeps the song that was playing for History");

    // 1. Spotify going back from outside (the lock screen, another device) while the page carries History.
    NSArray<QueueTrack *> *outside = songs(@"r", 6);
    spotify(outside[2], @[outside[0], outside[1]], [outside subarrayWithRange:NSMakeRange(3, 3)]);
    settle();
    tap(upcoming(1));
    spotify(outside[4], @[outside[0], outside[1], outside[2], outside[3]], @[outside[5]]);
    settle();
    expectHistory(@[@"r0", @"r1", @"r2"], @"the carry is shown once the song picked plays");
    spotify(outside[1], @[outside[0]], [outside subarrayWithRange:NSMakeRange(2, 4)]);
    settle();
    check([list valueForKey:@"carry"] == nil, @"going back past what the carry stood on lets the carry go");
    expectHistory(@[@"r0"], @"History is Spotify's again, in its order, without the song playing");

    // 5. A song skipped by a pick and played later is no longer hidden.
    NSArray<QueueTrack *> *fresh = songs(@"f", 6);
    QueueTrack *base = song(@"base");
    spotify(base, @[], fresh);
    settle();
    tap(upcoming(3));
    spotify(fresh[3], @[base, fresh[0], fresh[1], fresh[2]], [fresh subarrayWithRange:NSMakeRange(4, 2)]);
    settle();
    check(![history() containsObject:@"f1"], @"a song skipped by a pick is not History");
    spotify(fresh[1], @[base, fresh[0]], @[fresh[2], fresh[3], fresh[4], fresh[5]]);
    spotify(fresh[2], @[base, fresh[0], fresh[1]], @[fresh[3], fresh[4], fresh[5]]);
    settle();
    check([history() containsObject:@"f1"], [NSString stringWithFormat:@"a skipped song played later is History (%@)", joined(history())]);

    // 6. The carry lets go once Spotify has recorded ten songs of its own, and History is Spotify's again.
    NSArray<QueueTrack *> *plain = songs(@"p", 14);
    spotify(plain[0], @[], [plain subarrayWithRange:NSMakeRange(1, 13)]);
    settle();
    tap(upcoming(0));
    spotify(plain[1], @[plain[0]], [plain subarrayWithRange:NSMakeRange(2, 12)]);
    BOOL held9 = NO;
    for (NSInteger i = 2; i <= 11; i++) {
        spotify(plain[i], [plain subarrayWithRange:NSMakeRange(0, (NSUInteger)i)], [plain subarrayWithRange:NSMakeRange((NSUInteger)i + 1, 13 - (NSUInteger)i)]);
        if (i == 10) held9 = [list valueForKey:@"carry"] != nil;
    }
    settle();
    check(held9 && [list valueForKey:@"carry"] == nil, @"the carry holds through nine songs Spotify records and lets go at ten");
    expectHistory(names([plain subarrayWithRange:NSMakeRange(1, 10)]), @"History is then Spotify's ten most recent");
    spotify(plain[11], [plain subarrayWithRange:NSMakeRange(0, 4)], @[]);
    settle();
    expectHistory(@[@"p0", @"p1", @"p2", @"p3"], @"a shorter History from Spotify for the same song is shown as reported");

    // 7. A pick that does not take: Spotify plays something else, and History is Spotify's again.
    NSArray<QueueTrack *> *other = songs(@"o", 5);
    spotify(other[0], @[], [other subarrayWithRange:NSMakeRange(1, 4)]);
    settle();
    tap(upcoming(2));
    spotify(other[1], @[other[0]], [other subarrayWithRange:NSMakeRange(2, 3)]);
    settle();
    expectHistory(@[@"o0"], @"a pick Spotify did not follow carries nothing");

    // 8. A report reloading the rows mid-slide carries on from where they stand, not from a straight line's guess.
    NSArray<QueueTrack *> *slide = songs(@"s", 14);
    spotify(slide[0], @[], [slide subarrayWithRange:NSMakeRange(1, 13)]);
    settle();
    realMotion = YES;
    startedFrom = 0;
    tap(upcoming(3));
    spotify(slide[4], @[slide[0], slide[1], slide[2], slide[3]], [slide subarrayWithRange:NSMakeRange(5, 9)]);
    CGFloat first = startedFrom;
    CFTimeInterval began = CACurrentMediaTime();
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.08]];
    CGFloat (^onScreen)(void) = ^CGFloat {
        CGFloat most = 0;
        for (UITableViewCell *cell in list.tableView.visibleCells) most = MAX(most, cell.layer.presentationLayer.transform.m42);
        return most;
    };
    CGFloat shown = onScreen();
    CGFloat linear = first * (1 - (CACurrentMediaTime() - began) / 0.45);
    startedFrom = 0;
    // Spotify's queue answers with songs to come that differ from its state's: the rows are reloaded.
    spotify(slide[4], @[slide[1], slide[2], slide[3]], [slide subarrayWithRange:NSMakeRange(5, 8)]);
    CGFloat second = startedFrom;
    check(first > 50 && shown > 0.5 && shown < linear - 5 && fabs(second - shown) <= 2,
          [NSString stringWithFormat:@"a reload mid-slide starts the new rows where the old ones stood on screen (slid %.0f, on screen %.1f, straight line %.1f, started from %.1f)",
                                     first, shown, linear, second]);
    check([[list valueForKey:@"slideRemaining"] doubleValue] == 0, @"the distance carried on is used up by that slide");
    // Still sliding, the list is moved off rest: the next reload is not placed, and leaves nothing behind for a later one.
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
    CGFloat stillShown = onScreen();
    UITableView *slid = list.tableView;
    slid.contentOffset = CGPointMake(0, [list restOffset] + 30);
    startedFrom = 0;
    spotify(slide[4], @[slide[1], slide[2], slide[3]], [slide subarrayWithRange:NSMakeRange(5, 7)]);
    check(stillShown > 0.5 && startedFrom == 0 && [[list valueForKey:@"slideRemaining"] doubleValue] == 0,
          [NSString stringWithFormat:@"a reload not placed mid-slide keeps no distance for a later slide (on screen %.1f)", stillShown]);
    realMotion = NO;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.6]];

    // 9. Picked with History pulled down: the list glides back to rest at the tap.
    NSArray<QueueTrack *> *glide = songs(@"g", 8);
    spotify(glide[3], @[glide[0], glide[1], glide[2]], [glide subarrayWithRange:NSMakeRange(4, 4)]);
    settle();
    UITableView *table = list.tableView;
    CGFloat rest = [list restOffset];
    table.contentOffset = CGPointMake(0, rest - 150);
    tap(upcoming(1));
    BOOL returning = [[list valueForKey:@"returning"] boolValue];
    spotify(glide[5], @[glide[0], glide[1], glide[2], glide[3], glide[4]], @[glide[6], glide[7]]);
    BOOL held = [list valueForKey:@"heldShow"] != nil;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.2]];
    settle();
    check(returning && held && fabs(table.contentOffset.y - [list restOffset]) < 1 && [names([list valueForKey:@"tracks"]) isEqual:@[@"g6", @"g7"]],
          @"a pick with History pulled down glides to rest and shows the change from there");

    // 10. B1: SGQueueEditor + SGQueueKeyNow on advancing/repeating queues and concurrent additions.
    {
        player.editable = YES;
        QueueTrack *(^makeTrack)(NSString *, NSString *, NSString *, NSString *) = ^QueueTrack *(NSString *uri, NSString *uid, NSString *title, NSString *provider) {
            QueueTrack *t = [QueueTrack new];
            [t setValue:uri forKey:@"URI"];
            t.UID = uid;
            if (title) [t setValue:title forKey:@"trackTitle"];
            [t setValue:@"Artist" forKey:@"artistName"];
            if (provider) [t setValue:provider forKey:@"provider"];
            return t;
        };
        QueueTrack *nowT = makeTrack(@"spotify:track:now", @"unow", @"Now", @"context");
        QueueTrack *a1 = makeTrack(@"spotify:track:a", @"u1", @"A1", @"context");
        QueueTrack *b1 = makeTrack(@"spotify:track:b", @"u2", @"B1", @"context");
        QueueTrack *a2 = makeTrack(@"spotify:track:a", @"u1", @"A2", @"context");
        QueueTrack *b2 = makeTrack(@"spotify:track:b", @"u2", @"B2", @"context");
        QueueTrack *a3 = makeTrack(@"spotify:track:a", @"u1", @"A3", @"context");
        spotify(nowT, @[], @[a1, b1, a2, b2]);
        settle();
        [player.writtenQueues removeAllObjects];
        // Capture Remove action on a2 (second occurrence of u1), then advance queue past a1 before firing.
        NSArray *groups = [list valueForKey:@"groups"];
        id upcomingGroup = nil;
        for (id g in groups) if ([[g valueForKey:@"upcoming"] boolValue]) upcomingGroup = g;
        SEL menuSel = NSSelectorFromString(@"menuGroupsForTrack:group:row:sourceView:");
        NSArray<NSArray<UIAction *> *> *menuA2 = ((id (*)(id, SEL, id, id, NSInteger, id))objc_msgSend)(list, menuSel, a2, upcomingGroup, 2, table);
        UIAction *removeA2 = menuA2.lastObject.firstObject;
        NSArray<NSArray<UIAction *> *> *menuA1 = ((id (*)(id, SEL, id, id, NSInteger, id))objc_msgSend)(list, menuSel, a1, upcomingGroup, 0, table);
        UIAction *removeA1 = menuA1.lastObject.firstObject;
        // Queue advances: a1 is now playing; live queue is [b1, a2, b2, a3].
        spotify(a1, @[nowT], @[b1, a2, b2, a3]);
        settle();
        // Firing stale removeA1 (already played) must NOT write.
        [removeA1 performWithSender:nil target:nil];
        settle();
        check(player.writtenQueues.count == 0, @"removing an already-played song via captured menu is a no-op");
        // Firing removeA2 must remove a2 (not a3) via SGQueueKeyNow + SGQueueEditor.
        [removeA2 performWithSender:nil target:nil];
        settle();
        check(player.writtenQueues.count == 1 && [names(player.writtenQueues.lastObject) isEqual:@[@"B1", @"B2", @"A3"]],
              @"removing a repeating occurrence after queue advance deletes the exact occurrence");
        // Concurrent add while clearQueuedTracks is in flight must serialize after the clear.
        QueueTrack *q1 = makeTrack(@"spotify:track:q1", @"uq1", @"Q1", @"queue");
        QueueTrack *add1 = makeTrack(@"spotify:track:add1", @"uadd1", @"Add1", @"context");
        spotify(nowT, @[], @[q1, b1]);
        settle();
        [player.writtenQueues removeAllObjects];
        [player.addedTracks removeAllObjects];
        player.deferWrite = YES;
        ((void (*)(id, SEL))objc_msgSend)(list, NSSelectorFromString(@"clearQueuedTracks"));
        ((void (*)(id, SEL, id))objc_msgSend)(list, NSSelectorFromString(@"addTrackToQueue:"), add1);
        settle();
        check(player.writtenQueues.count == 1 && player.addedTracks.count == 0,
              @"concurrent add waits behind an in-flight queue clear");
        QueueTask *task = player.pendingWriteTask;
        player.deferWrite = NO;
        if (task.ok) task.ok(@YES);
        spotify(nowT, @[], @[b1]);
        settle();
        check(player.addedTracks.count == 1 && [SGURIString(player.addedTracks.firstObject.URI) isEqual:@"spotify:track:add1"],
              @"queued add runs once the in-flight clear settles");
        // Remove A, then drag B before A's write acknowledges: final committed queue keeps A removed AND B moved.
        QueueTrack *dA = makeTrack(@"spotify:track:dA", @"udA", @"DA", @"context");
        QueueTrack *dB = makeTrack(@"spotify:track:dB", @"udB", @"DB", @"context");
        QueueTrack *dC = makeTrack(@"spotify:track:dC", @"udC", @"DC", @"context");
        QueueTrack *dD = makeTrack(@"spotify:track:dD", @"udD", @"DD", @"context");
        spotify(nowT, @[], @[dA, dB, dC, dD]);
        settle();
        [player.writtenQueues removeAllObjects];
        player.deferWrite = YES;
        id dragGroup = nil;
        for (id g in [list valueForKey:@"groups"]) if ([[g valueForKey:@"upcoming"] boolValue]) dragGroup = g;
        NSArray<NSArray<UIAction *> *> *menuDA = ((id (*)(id, SEL, id, id, NSInteger, id))objc_msgSend)(list, menuSel, dA, dragGroup, 0, table);
        [menuDA.lastObject.firstObject performWithSender:nil target:nil];
        settle();
        check(player.writtenQueues.count == 1 && [names(player.writtenQueues.lastObject) isEqual:@[@"DB", @"DC", @"DD"]],
              @"remove A writes [DB, DC, DD] and waits for ack");
        // Now drag DB (row 0 in remaining upcoming [DB, DC, DD]) to row 2 (after DD) before A's write acknowledges.
        NSIndexPath *dragFrom = upcoming(0), *dragTo = upcoming(2);
        ((void (*)(id, SEL, id, id))objc_msgSend)(list, NSSelectorFromString(@"tableView:willBeginReorderingRowAtIndexPath:"), table, dragFrom);
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(list, NSSelectorFromString(@"tableView:moveRowAtIndexPath:toIndexPath:"), table, dragFrom, dragTo);
        ((void (*)(id, SEL, id, id))objc_msgSend)(list, NSSelectorFromString(@"tableView:didEndReorderingRowAtIndexPath:"), table, dragTo);
        settle();
        check(player.writtenQueues.count == 1, @"drag B queues behind in-flight remove A without bypassing SGQueueEditor");
        QueueTask *removeTask = player.pendingWriteTask;
        player.deferWrite = NO;
        if (removeTask.ok) removeTask.ok(@YES);
        spotify(nowT, @[], @[dB, dC, dD]);
        settle();
        check(player.writtenQueues.count == 2 && [names(player.writtenQueues.lastObject) isEqual:@[@"DC", @"DD", @"DB"]],
              @"final committed queue keeps A removed and places B at its dragged position");
    }

    // 11. B3: Address-only track and episode resolve metadata (title, subtitle, cover, menu actions).
    {
        NSData *(^varint)(uint64_t) = ^NSData *(uint64_t v) {
            NSMutableData *d = [NSMutableData data];
            do { uint8_t b = v & 0x7f; v >>= 7; if (v) b |= 0x80; [d appendBytes:&b length:1]; } while (v);
            return d;
        };
        NSData *(^bytesField)(uint32_t, NSData *) = ^NSData *(uint32_t num, NSData *payload) {
            NSMutableData *d = [NSMutableData data];
            [d appendData:varint((num << 3) | 2)];
            [d appendData:varint(payload.length)];
            [d appendData:payload];
            return d;
        };
        NSData *(^strField)(uint32_t, NSString *) = ^NSData *(uint32_t num, NSString *s) {
            return bytesField(num, [s dataUsingEncoding:NSUTF8StringEncoding]);
        };
        NSData *(^varintField)(uint32_t, uint64_t) = ^NSData *(uint32_t num, uint64_t v) {
            NSMutableData *d = [NSMutableData data];
            [d appendData:varint((num << 3) | 0)];
            [d appendData:varint(v)];
            return d;
        };
        uint8_t id16[16] = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1};
        uint8_t cov20[20]; memset(cov20, 0xab, 20);
        NSData *img = [NSMutableData data];
        { NSMutableData *m = [NSMutableData data]; [m appendData:bytesField(1, [NSData dataWithBytes:cov20 length:20])]; [m appendData:varintField(3, 600)]; img = m; }
        NSData *imgGroup = bytesField(1, img);
        // Track message: name(2), album(3){id(1), covers(17){image(1)}}, artist(4){id(1), name(2)}
        NSMutableData *albumMsg = [NSMutableData data];
        [albumMsg appendData:bytesField(1, [NSData dataWithBytes:id16 length:16])];
        [albumMsg appendData:bytesField(17, imgGroup)];
        NSMutableData *artistMsg = [NSMutableData data];
        [artistMsg appendData:bytesField(1, [NSData dataWithBytes:id16 length:16])];
        [artistMsg appendData:strField(2, @"Named Artist")];
        NSMutableData *trackMsg = [NSMutableData data];
        [trackMsg appendData:strField(2, @"Named Song")];
        [trackMsg appendData:bytesField(3, albumMsg)];
        [trackMsg appendData:bytesField(4, artistMsg)];
        // Episode message: name(2), cover(68){image(1)}, show(71){id(1), name(2)}
        NSMutableData *showMsg = [NSMutableData data];
        [showMsg appendData:bytesField(1, [NSData dataWithBytes:id16 length:16])];
        [showMsg appendData:strField(2, @"Named Show")];
        NSMutableData *epMsg = [NSMutableData data];
        [epMsg appendData:strField(2, @"Named Episode")];
        [epMsg appendData:bytesField(68, imgGroup)];
        [epMsg appendData:bytesField(71, showMsg)];
        NSData *(^wrapReply)(uint64_t, NSString *, NSString *, NSData *) = ^NSData *(uint64_t kind, NSString *type, NSString *uri, NSData *msg) {
            NSMutableData *any = [NSMutableData data];
            [any appendData:strField(1, [@"type.googleapis.com/spotify.metadata." stringByAppendingString:type])];
            [any appendData:bytesField(2, msg)];
            NSMutableData *entity = [NSMutableData data];
            [entity appendData:bytesField(1, varintField(1, 200))];
            [entity appendData:strField(2, uri)];
            [entity appendData:bytesField(3, any)];
            NSMutableData *ext = [NSMutableData data];
            [ext appendData:varintField(2, kind)];
            [ext appendData:bytesField(3, entity)];
            return bytesField(2, ext);
        };
        NSString *addrTrackURI = @"spotify:track:addr1", *addrEpURI = @"spotify:episode:ep1";
        NSMutableArray<NSURL *> *loadedCoverURLs = [NSMutableArray array];
        UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
        fmt.scale = 1;
        UIImage *resolvedCoverImage = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(40, 40) format:fmt]
            imageWithActions:^(UIGraphicsImageRendererContext *ctx) { [UIColor.greenColor setFill]; UIRectFill(CGRectMake(0, 0, 40, 40)); }];
        coverLoadHandler = ^(NSURL *url, void (^done)(UIImage *image)) {
            if (url) [loadedCoverURLs addObject:url];
            done(resolvedCoverImage);
        };
        metadataHandler = ^(NSData *body, void (^done)(NSData *, NSInteger, NSError *)) {
            NSString *raw = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding] ?: @"";
            if ([raw containsString:addrEpURI]) done(wrapReply(12, @"Episode", addrEpURI, epMsg), 200, nil);
            else if ([raw containsString:addrTrackURI]) done(wrapReply(10, @"Track", addrTrackURI, trackMsg), 200, nil);
            else done(nil, 404, nil);
        };
        QueueTrack *nowT = [QueueTrack new];
        [nowT setValue:@"spotify:track:now2" forKey:@"URI"]; nowT.UID = @"unow2";
        [nowT setValue:@"Now2" forKey:@"trackTitle"]; [nowT setValue:@"Artist" forKey:@"artistName"];
        QueueTrack *addrTrack = [QueueTrack new];
        [addrTrack setValue:addrTrackURI forKey:@"URI"]; addrTrack.UID = @"uaddr1"; [addrTrack setValue:@"context" forKey:@"provider"];
        QueueTrack *addrEp = [QueueTrack new];
        [addrEp setValue:addrEpURI forKey:@"URI"]; addrEp.UID = @"uep1"; [addrEp setValue:@"context" forKey:@"provider"];
        spotify(nowT, @[], @[addrTrack, addrEp]);
        settle();
        NSArray *shown = [list valueForKey:@"tracks"];
        check(shown.count == 2, @"address-only track and episode are retained in queue");
        // Trigger willDisplayCell metadata fetches and wait for main-queue reload.
        [table layoutIfNeeded];
        settle();
        NSIndexPath *p0 = upcoming(0), *p1 = upcoming(1);
        UIListContentConfiguration *c0 = (id)[table cellForRowAtIndexPath:p0].contentConfiguration;
        UIListContentConfiguration *c1 = (id)[table cellForRowAtIndexPath:p1].contentConfiguration;
        check([c0.text isEqual:@"Named Song"] && [c0.secondaryText isEqual:@"Named Artist"],
              @"address-only track resolves title and artist in cell");
        check([c1.text isEqual:@"Named Episode"] && [c1.secondaryText isEqual:@"Named Show"],
              @"address-only episode resolves title and show name in cell");
        NSDictionary *metaMap = [list valueForKey:@"meta"];
        NSURL *trackCover = [metaMap[addrTrackURI] valueForKey:@"coverURL"];
        NSURL *epCover = [metaMap[addrEpURI] valueForKey:@"coverURL"];
        check([trackCover.absoluteString hasPrefix:@"https://i.scdn.co/image/"] &&
              [epCover.absoluteString hasPrefix:@"https://i.scdn.co/image/"],
              @"resolved track and episode metadata populate scdn cover URLs");
        check([loadedCoverURLs containsObject:trackCover] && [loadedCoverURLs containsObject:epCover] &&
              c0.image == resolvedCoverImage && c1.image == resolvedCoverImage,
              @"image loader downloads resolved fallback coverURL and updates cell artwork");
        coverLoadHandler = nil;
        id upcomingGroup = nil;
        for (id g in [list valueForKey:@"groups"]) if ([[g valueForKey:@"upcoming"] boolValue]) upcomingGroup = g;
        SEL menuSel = NSSelectorFromString(@"menuGroupsForTrack:group:row:sourceView:");
        NSArray<NSArray<UIAction *> *> *tMenus = ((id (*)(id, SEL, id, id, NSInteger, id))objc_msgSend)(list, menuSel, addrTrack, upcomingGroup, 0, table);
        NSArray<NSArray<UIAction *> *> *eMenus = ((id (*)(id, SEL, id, id, NSInteger, id))objc_msgSend)(list, menuSel, addrEp, upcomingGroup, 1, table);
        NSMutableSet *tTitles = [NSMutableSet set], *eTitles = [NSMutableSet set];
        for (NSArray<UIAction *> *g in tMenus) for (UIAction *a in g) [tTitles addObject:a.title];
        for (NSArray<UIAction *> *g in eMenus) for (UIAction *a in g) [eTitles addObject:a.title];
        check([tTitles containsObject:@"Go to Album"] && [tTitles containsObject:@"Go to Artist"] && [tTitles containsObject:@"Share"],
              @"resolved address-only track exposes Go to Album, Go to Artist, and Share");
        check([eTitles containsObject:@"Go to Show"] && [eTitles containsObject:@"Share"],
              @"resolved address-only episode exposes Go to Show and Share");
        metadataHandler = nil;
    }

    printf("queue history checks: %d of %d right -- PASS\n", checked, checked);
    fflush(stdout);
    exit(0);
}

@interface QueueApp : UIResponder <UIApplicationDelegate>
@end
@implementation QueueApp
- (UIWindow *)window { return window; }
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 402, 600)];
    window.rootViewController = [UIViewController new];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sceneActivated:) name:UISceneDidActivateNotification object:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        HARNESS_FAIL(@"queue history checks did not finish");
    });
    return YES;
}
- (void)sceneActivated:(NSNotification *)note {
    if (note.object != window.windowScene) return;
    [NSNotificationCenter.defaultCenter removeObserver:self name:UISceneDidActivateNotification object:nil];
    // Let the launch transaction finish before run() spins the run loop for row presentation.
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) { run(); }];
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(QueueApp.class)); }
}
