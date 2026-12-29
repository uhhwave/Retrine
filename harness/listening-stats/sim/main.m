// Retrine Settings > Listening stats (Shared/ListeningStats) in the simulator: the page on the real Settings/ framework,
// the recorder of ListeningStats.x fed player states by hand, and an export picked through the page's own picker
// delegate. The launch line plays actions, one every 0.7 s from 1 s in; screenshot after.
//
//     THEOS=$HOME/theos ./build-sim.sh && xcrun simctl install <udid> build/sim/ListeningStatsHarness.app
//     xcrun simctl launch <udid> com.retrine.listeningstatsharness [action...]
//
// Actions: erase (the log emptied), seed (a week, a month and a year of plays merged in), record (a track played
// 31 s, one played 5 s, one paused after 10 s for 10 s and played 25 s more, then playback stopped: takes 82 s, so put it
// last), pick (an extended export and a zip of a basic one handed to the picker's delegate as if picked),
// select=<section>.<row> (a tap on a row of the page on top), kind=<0 week|1 month|2 year>, back, forward (the period
// card's controls), pop, bottom, dump (the rows each section shows).
// showcase (four weeks of a chart and 40 days of last year merged in), chart=<0 songs|1 artists|2 albums> (that Top
// heading tapped; checks the chart page opens and ranks), story (Recap opened, last year's story played: checks it
// opens, moves on by VoiceOver's swipe and by itself after 6 s, and closes; takes 11 s), storyopen (only opens it).
// recent (some days of plays with addresses, for Recently played), long (20,000 of them over three years), off and on (Record plays),
// open (Recently played pushed, and how long until its rows are drawn), far (to the middle of the list), appear (the page on top comes on screen again),
// zone (the phone is in Tokyo now), voice (what VoiceOver says of the rows in sight), tell (a play recorded while it is open).
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <stdatomic.h>
#import "../../harness-fail.h"
#import "../../harness-wait.h"
#import "../../timer-lifecycle.h"
#import "../../../NativeDownloads/src/UI/PixiePageNavigation.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Shared/ListeningStats/SGRecap.h"

extern id<SGPlayerStateObserver> SGHarnessObserver;

static BOOL voiceOver;
BOOL UIAccessibilityIsVoiceOverRunning(void) { return voiceOver; }
@interface UIViewController (StoryActions)
- (void)held:(UILongPressGestureRecognizer *)hold;
- (void)dragged:(UIPanGestureRecognizer *)pan;
- (void)tick:(CADisplayLink *)link;
- (void)shareCard;
- (void)stepBack;
- (void)stepForward;
@end
@interface StoryClock : NSObject
@property CFTimeInterval timestamp;
@end
@implementation StoryClock @end
@interface StoryPan : UIPanGestureRecognizer
@property UIGestureRecognizerState phase;
@end
@implementation StoryPan
- (UIGestureRecognizerState)state { return self.phase; }
@end
@interface StoryHold : UILongPressGestureRecognizer
@property UIGestureRecognizerState phase;
@end
@implementation StoryHold
- (UIGestureRecognizerState)state { return self.phase; }
@end

static void findViews(UIView *root, Class kind, NSMutableArray *found) {
    if ([root isKindOfClass:kind]) [found addObject:root];
    for (UIView *sub in root.subviews) findViews(sub, kind, found);
}

static SGPlay *play(int64_t end, int64_t ms, NSString *title, NSString *artist, NSString *album) {
    SGPlay *p = [SGPlay new];
    p.end = end; p.ms = ms; p.title = title; p.artist = artist; p.album = album; p.uri = @"";
    return p;
}

static SPTPlayerState *state(NSString *uri, NSString *title, NSString *artist, double duration, BOOL playing) {
    SPTPlayerTrack *track = [SPTPlayerTrack new];
    [track setValue:uri forKey:@"URI"];
    [track setValue:title forKey:@"trackTitle"];
    [track setValue:artist forKey:@"artistName"];
    [track setValue:@{@"artist_name": artist ?: @"", @"album_title": @"Harness Album"} forKey:@"metadata"];
    SPTPlayerState *s = [SPTPlayerState new];
    [s setValue:track forKey:@"track"];
    [s setValue:@(playing) forKey:@"isPlaying"];
    [s setValue:@(!playing) forKey:@"isPaused"];
    [s setValue:@(duration) forKey:@"duration"];
    return s;
}

// The simulator's picker is a remote service that may never appear, so the page's picker is kept rather than
// presented, and pick hands its delegate the files.
static UIDocumentPickerViewController *SGHarnessPicker;
static __weak UIViewController *pickerOwner;
static BOOL dropPresentation;
static NSUInteger pickerAttempts;
static NSURL *lastExport;

@implementation UIViewController (Harness)
- (UIViewController *)harness_presented {
    return self == pickerOwner && SGHarnessPicker ? SGHarnessPicker : [self harness_presented];
}
- (void)harness_present:(UIViewController *)page animated:(BOOL)animated completion:(void (^)(void))completion {
    if (![page isKindOfClass:UIDocumentPickerViewController.class]) {
        [self harness_present:page animated:animated completion:completion];
        return;
    }
    pickerAttempts++;
    UIDocumentPickerViewController *picker = (id)page;
    lastExport = [(NSObject *)picker.delegate valueForKey:@"temporaryDirectory"];
    if (dropPresentation) return;
    SGHarnessPicker = picker;
    pickerOwner = self;
    if (completion) completion();
}
@end

static void dismissPicker(BOOL swipe) {
    UIDocumentPickerViewController *picker = SGHarnessPicker;
    HARNESS_CHECK(picker && picker.delegate);
    SGHarnessPicker = nil;
    if (swipe) {
        UIPresentationController *presentation = [[UIPresentationController alloc] initWithPresentedViewController:picker presentingViewController:pickerOwner];
        [(id<UIAdaptivePresentationControllerDelegate>)picker.delegate presentationControllerDidDismiss:presentation];
    } else [picker.delegate documentPickerWasCancelled:picker];
}

static BOOL settled(SGModPage *page) {
    return ![[page valueForKey:@"loading"] boolValue] && ![[page valueForKey:@"periodRunning"] boolValue];
}

static void seedPlays(NSArray<SGPlay *> *plays) {
    __block BOOL done = NO;
    [SGListeningLog() merge:plays completion:^(NSUInteger added, NSError *error) {
        HARNESS_CHECK(!error && added == plays.count);
        done = YES;
    }];
    HARNESS_AWAIT(done);
}

static NSArray *monthOfPlays(NSCalendar *calendar, NSInteger year) {
    NSMutableArray *plays = [NSMutableArray array];
    for (NSInteger day = 1; day <= 30; day++) {
        NSDate *date = [calendar dateWithEra:1 year:year month:1 day:day hour:1 minute:0 second:0 nanosecond:0];
        [plays addObject:play(date.timeIntervalSince1970, 40000, @"Daily", @"Artist", @"Album")];
    }
    return plays;
}

static atomic_uint traversals;
static atomic_bool holdNext;
static dispatch_semaphore_t resumeTraversal;
static BOOL failLoad;

@interface MeasuredPlays : NSArray
@property (nonatomic, strong) NSArray *rows;
@end
@implementation MeasuredPlays
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSUInteger)count { return self.rows.count; }
- (id)objectAtIndex:(NSUInteger)index {
    if (!index && !NSThread.isMainThread) {
        atomic_fetch_add(&traversals, 1);
        if (atomic_exchange(&holdNext, NO) &&
            dispatch_semaphore_wait(resumeTraversal, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC)))
            HARNESS_FAIL(@"period worker not released");
    }
    return self.rows[index];
}
@end

@implementation SGPlayLog (Measured)
- (NSArray *)measuredPlays {
    MeasuredPlays *result = [MeasuredPlays new];
    result.rows = [self measuredPlays];
    return result;
}
- (NSError *)measuredError {
    return failLoad ? [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError userInfo:nil] : [self measuredError];
}
@end

static void measureHistory(void) {
    method_exchangeImplementations(class_getInstanceMethod(SGPlayLog.class, @selector(plays)),
                                   class_getInstanceMethod(SGPlayLog.class, @selector(measuredPlays)));
    method_exchangeImplementations(class_getInstanceMethod(SGPlayLog.class, @selector(loadError)),
                                   class_getInstanceMethod(SGPlayLog.class, @selector(measuredError)));
}

static void refreshHistory(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayLogDidChangeNotification object:SGListeningLog()];
}

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UINavigationController *nav;
@end

static NSArray<NSString *> *goesFirst(void) {
    return @[@"erase", @"seed", @"showcase", @"recent", @"long", @"off", @"on"];
}

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    method_exchangeImplementations(class_getInstanceMethod(UIViewController.class, @selector(presentViewController:animated:completion:)),
                                   class_getInstanceMethod(UIViewController.class, @selector(harness_present:animated:completion:)));
    method_exchangeImplementations(class_getInstanceMethod(UIViewController.class, @selector(presentedViewController)),
                                   class_getInstanceMethod(UIViewController.class, @selector(harness_presented)));
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    NSArray<NSString *> *actions = [args subarrayWithRange:NSMakeRange(1, args.count - 1)];
    // erase and seed go before the page is built, so it opens on them.
    for (NSString *action in actions) if ([goesFirst() containsObject:action]) [self run:action];
    self.nav = SAPFallbackPageStack(SGListeningStatsPage());
    self.window.rootViewController = self.nav;
    [self.window makeKeyAndVisible];
    __block NSUInteger i = 0;
    for (NSString *action in actions) {
        if ([goesFirst() containsObject:action]) continue;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((1 + 0.7 * i++) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSLog(@"[harness] %@", action);
            [self run:action];
        });
    }
    return YES;
}

- (UITableView *)table {
    return ((UITableViewController *)self.nav.topViewController).tableView;
}

// Each step of the script after the one before, in seconds from now.
- (void)after:(double)seconds do:(void (^)(void))block {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

- (void)record {
    id<SGPlayerStateObserver> o = SGHarnessObserver;
    NSUInteger before = SGListeningLog().plays.count;
    [o playerStateDidChange:state(@"spotify:track:long", @"Played Long", @"Recorder", 200, YES)];
    [self after:31 do:^{ [o playerStateDidChange:state(@"spotify:track:skip", @"Skipped", @"Recorder", 200, YES)]; }];
    [self after:36 do:^{ [o playerStateDidChange:state(@"spotify:track:paused", @"Paused Between", @"Recorder", 200, YES)]; }];
    [self after:46 do:^{ [o playerStateDidChange:state(@"spotify:track:paused", @"Paused Between", @"Recorder", 200, NO)]; }];
    [self after:56 do:^{ [o playerStateDidChange:state(@"spotify:track:paused", @"Paused Between", @"Recorder", 200, YES)]; }];
    [self after:81 do:^{ [o playerStateDidChange:state(nil, nil, nil, 0, NO)]; }];
    [self after:82 do:^{
        NSArray<SGPlay *> *plays = SGListeningLog().plays;
        NSLog(@"[harness] record: %lu new plays (expected 2: Played Long about 31 s, Paused Between about 35 s; timers run late by up to a few percent)", (unsigned long)(plays.count - before));
        for (SGPlay *p in [plays subarrayWithRange:NSMakeRange(before, plays.count - before)]) {
            NSLog(@"[harness] recorded %@ / %@ / %@ / %@, %lld ms", p.uri, p.title, p.artist, p.album, p.ms);
        }
        [self.table reloadData];
    }];
}

// An extended export and a zip holding a basic one with one play the extended has and one it has not.
- (void)pick {
    NSString *dir = NSTemporaryDirectory();
    int64_t now = time(NULL);
    NSDateFormatter *f = [NSDateFormatter new];
    f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    f.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss'Z'";
    NSString *ts = [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:now - 3600]];
    NSArray *extended = @[@{@"ts": ts, @"ms_played": @180000, @"master_metadata_track_name": @"Imported Song",
                            @"master_metadata_album_artist_name": @"Exporter", @"master_metadata_album_album_name": @"Export Album",
                            @"spotify_track_uri": @"spotify:track:imported"}];
    NSURL *json = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"Streaming_History_Audio_2026.json"]];
    [[NSJSONSerialization dataWithJSONObject:extended options:0 error:nil] writeToURL:json atomically:YES];
    // A stored zip of one file, written by hand: the simulator has no zip tool to run.
    f.dateFormat = @"yyyy-MM-dd HH:mm";
    NSArray *basic = @[@{@"endTime": [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:now - 3600]], @"artistName": @"Exporter",
                         @"trackName": @"Imported Song", @"msPlayed": @180000},
                       @{@"endTime": [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:now - 7200]], @"artistName": @"Exporter",
                         @"trackName": @"Only In Basic", @"msPlayed": @90000}];
    NSData *body = [NSJSONSerialization dataWithJSONObject:basic options:0 error:nil];
    NSData *name = [@"Spotify Account Data/StreamingHistory_music_0.json" dataUsingEncoding:NSUTF8StringEncoding];
    uint32_t crc = 0;   // not checked by the reader
    NSMutableData *zip = [NSMutableData data];
    void (^u16)(uint32_t) = ^(uint32_t v) { uint16_t x = (uint16_t)v; [zip appendBytes:&x length:2]; };
    void (^u32)(uint32_t) = ^(uint32_t v) { [zip appendBytes:&v length:4]; };
    u32(0x04034b50); u16(10); u16(0); u16(0); u16(0); u16(0); u32(crc); u32((uint32_t)body.length); u32((uint32_t)body.length);
    u16((uint32_t)name.length); u16(0); [zip appendData:name]; [zip appendData:body];
    uint32_t central = (uint32_t)zip.length;
    u32(0x02014b50); u16(20); u16(10); u16(0); u16(0); u16(0); u16(0); u32(crc); u32((uint32_t)body.length); u32((uint32_t)body.length);
    u16((uint32_t)name.length); u16(0); u16(0); u16(0); u16(0); u32(0); u32(0); [zip appendData:name];
    uint32_t centralSize = (uint32_t)zip.length - central;
    u32(0x06054b50); u16(0); u16(0); u16(1); u16(1); u32(centralSize); u32(central); u16(0);
    NSURL *zipURL = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"my_spotify_data.zip"]];
    [zip writeToURL:zipURL atomically:YES];

    // The import row presents the picker; it is handed the files the way the system would.
    UIDocumentPickerViewController *picker = SGHarnessPicker;
    HARNESS_CHECK(picker.delegate && picker.allowsMultipleSelection);
    NSUInteger before = SGListeningLog().plays.count;
    NSLog(@"[harness] presented %@, multiple %d", NSStringFromClass(picker.class), picker.allowsMultipleSelection);
    SGHarnessPicker = nil;
    [picker.delegate documentPicker:picker didPickDocumentsAtURLs:@[json, zipURL]];
    // The import row while the files are read, before the merge comes back, and the guard against a second pick.
    UITableView *table = self.table;
    NSIndexPath *importRow = [NSIndexPath indexPathForRow:0 inSection:8];   // Import history
    UITableViewCell *row = [table.dataSource tableView:table cellForRowAtIndexPath:importRow];
    [table.delegate tableView:table didSelectRowAtIndexPath:importRow];
    NSLog(@"[harness] importing: the row reads \"%@\", a second tap %@", [(UILabel *)row.accessoryView text],
          SGHarnessPicker ? @"opens the picker again" : @"is ignored");
    SGModRow *action = ((SGModPage *)self.nav.topViewController).sections[8].rows[0];
    HARNESS_CHECK(!SGHarnessPicker && action.value().length);
    HarnessWhen(@"two unique imported songs", ^BOOL {
        if (action.value()) return NO;
        for (UIView *view in self.nav.view.window.subviews)
            if ([view isKindOfClass:NSClassFromString(@"SGToast")]) return YES;
        return NO;
    }, ^{
        UIView *toast = nil;
        for (UIView *view in self.nav.view.window.subviews)
            if ([view isKindOfClass:NSClassFromString(@"SGToast")]) toast = view;
        NSLog(@"[harness] import says \"%@\"", toast.accessibilityLabel);
        HARNESS_CHECK(SGListeningLog().plays.count == before + 2);
        puts("PASS picker imports extended and basic ZIP, second tap ignored");
        exit(0);
    });
}

// The chart's four weeks, ending a minute ago: moves up and down, New entries and runs in the top 5. Then 40 days
// of last year, for a recap with every card.
- (void)showcase {
    int64_t now = time(NULL), week = 7 * 86400;
    NSDictionary<NSString *, NSArray<NSString *> *> *songs = @{
        @"Kyoto": @[@"Phoebe Bridgers", @"Punisher"], @"Garden Song": @[@"Phoebe Bridgers", @"Punisher"],
        @"Nobody": @[@"Mitski", @"Be the Cowboy"], @"Be Sweet": @[@"Japanese Breakfast", @"Jubilee"],
        @"Paprika": @[@"Japanese Breakfast", @"Jubilee"], @"Sunblind": @[@"Fleet Foxes", @"Shore"],
        @"Simulation Swarm": @[@"Big Thief", @"Dragon New Mountain I Believe In You"], @"Change": @[@"Big Thief", @"Dragon New Mountain I Believe In You"],
        @"715 - CREEKS": @[@"Bon Iver", @"22, A Million"]};
    NSArray<NSDictionary<NSString *, NSNumber *> *> *weeks = @[
        @{@"Kyoto": @9, @"Be Sweet": @7, @"Nobody": @6, @"Paprika": @5, @"Garden Song": @4, @"Simulation Swarm": @3, @"Change": @2, @"715 - CREEKS": @1},
        @{@"Kyoto": @7, @"Nobody": @5, @"Garden Song": @4, @"Be Sweet": @3, @"Sunblind": @2, @"Simulation Swarm": @1},
        @{@"Kyoto": @6, @"Garden Song": @4, @"Nobody": @2},
        @{@"Kyoto": @5, @"Garden Song": @3}];
    NSMutableArray<SGPlay *> *plays = [NSMutableArray array];
    [weeks enumerateObjectsUsingBlock:^(NSDictionary<NSString *, NSNumber *> *counts, NSUInteger back, BOOL *stop) {
        __block int64_t end = now - 60 - (int64_t)back * week;
        [counts enumerateKeysAndObjectsUsingBlock:^(NSString *title, NSNumber *count, BOOL *inner) {
            for (int i = 0; i < count.intValue; i++) {
                [plays addObject:play(end, 200000 + (int64_t)title.length * 4000, title, songs[title][0], songs[title][1])];
                end -= 240;   // apart by more than the 90 s in which an import takes the same song for a duplicate
            }
        }];
    }];
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSDateInterval *lastYear = SGPeriodStep(SGStatsPeriodYear, NSDate.date, -1, calendar);
    // Paprika and Change are left for this week's discoveries.
    NSArray<NSString *> *titles = @[@"Kyoto", @"Nobody", @"Be Sweet", @"Garden Song", @"Sunblind", @"Simulation Swarm", @"715 - CREEKS"];
    for (NSInteger day = 0; day < 40; day++) {
        // Runs of days through the year, 9 in a row in March, in the evening mostly.
        NSInteger offset = day < 9 ? 60 + day : 60 + day * 7;
        NSDate *date = [calendar dateByAddingUnit:NSCalendarUnitDay value:offset toDate:lastYear.startDate options:0];
        for (NSInteger i = 0; i < 2 + day % 4; i++) {
            NSString *title = titles[(NSUInteger)((day + i * i) % (NSInteger)titles.count)];
            NSDate *end = [calendar dateBySettingHour:(i % 3 ? 22 : 8) minute:10 + i * 5 second:0 ofDate:date options:0];
            [plays addObject:play((int64_t)end.timeIntervalSince1970, 210000, title, songs[title][0], songs[title][1])];
        }
    }
    [SGListeningLog() merge:plays completion:^(NSUInteger added, NSError *error) {
        if (error) HARNESS_FAIL(@"showcase merge failed: %@", error);
        NSLog(@"[harness] showcase merged %lu", (unsigned long)added);
    }];
}

// The Top heading of `kind` tapped as a finger would; its chart is checked once loaded.
- (void)chart:(NSInteger)kind {
    UITableView *table = self.table;
    UIView *heading = [table.delegate tableView:table viewForHeaderInSection:2 + kind];
    if (![heading isKindOfClass:UIButton.class]) HARNESS_FAIL(@"the Top heading of section %ld is %@, not a button", (long)(2 + kind), heading.class);
    NSLog(@"[harness] heading \"%@\", hint \"%@\"", heading.accessibilityLabel, heading.accessibilityHint);
    [(UIButton *)heading sendActionsForControlEvents:UIControlEventTouchUpInside];
    NSString *expected = @[@"Top tracks", @"Top artists", @"Top albums"][(NSUInteger)kind];
    HarnessWhen(@"chart page finished navigation and ranked its entries", ^BOOL {
        if (![self.nav.topViewController.title isEqual:expected] || self.nav.transitionCoordinator ||
            self.table.numberOfSections <= 1 || ![self.table numberOfRowsInSection:1]) return NO;
        UITableViewCell *list = [self.table.dataSource tableView:self.table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
        NSMutableArray *entries = [NSMutableArray array];
        findViews(list, NSClassFromString(@"SGChartEntryView"), entries);
        return entries.count != 0;
    }, ^{
        UIViewController *top = self.nav.topViewController;
        if (![top.title isEqualToString:expected]) HARNESS_FAIL(@"the heading opened \"%@\", not %@", top.title, expected);
        UITableView *chart = self.table;
        UITableViewCell *list = [chart.dataSource tableView:chart cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
        NSMutableArray<UIView *> *entries = [NSMutableArray array];
        findViews(list, NSClassFromString(@"SGChartEntryView"), entries);
        NSMutableArray<NSString *> *spoken = [NSMutableArray array];
        for (UIView *entry in entries) [spoken addObject:[NSString stringWithFormat:@"%@ = %@", entry.accessibilityLabel, entry.accessibilityValue]];
        NSInteger rows = (NSInteger)entries.count;
        if (!rows) HARNESS_FAIL(@"the chart ranks nothing");
        UITableViewCell *summary = [chart.dataSource tableView:chart cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        NSMutableArray<UILabel *> *labels = [NSMutableArray array];
        findViews(summary, UILabel.class, labels);
        NSLog(@"[harness] chart \"%@\": summary %@; %ld rows: %@", top.title, [[labels valueForKey:@"text"] componentsJoinedByString:@" | "], (long)rows,
              [spoken componentsJoinedByString:@"; "]);
        NSLog(@"[harness] PASS the heading opens its chart");
    });
}

// Recap opened from the page, then the first year with a recap.
- (void)openStory:(void (^)(UIViewController *story))then {
    [self.table.delegate tableView:self.table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:5]];
    HarnessWhen(@"Recap year list", ^BOOL {
        return [self.nav.topViewController.title isEqual:@"Recap"] && !self.nav.transitionCoordinator && [self.table numberOfRowsInSection:0] > 0;
    }, ^{
        UITableView *years = self.table;
        if (![self.nav.topViewController.title isEqualToString:@"Recap"]) HARNESS_FAIL(@"the Recap row opened \"%@\"", self.nav.topViewController.title);
        for (NSInteger row = 0; row < [years numberOfRowsInSection:0]; row++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:0];
            UITableViewCell *cell = [years.dataSource tableView:years cellForRowAtIndexPath:path];
            NSMutableArray<UILabel *> *labels = [NSMutableArray array];
            findViews(cell, UILabel.class, labels);
            // Beside the title, or under it at the accessibility text sizes.
            NSString *value = [cell.accessoryView isKindOfClass:UILabel.class] ? [(UILabel *)cell.accessoryView text]
                : [[(UIListContentConfiguration *)cell.contentConfiguration secondaryText] componentsSeparatedByString:@"\n"].lastObject;
            NSLog(@"[harness] recap year row: %@ = %@", [[labels valueForKey:@"text"] componentsJoinedByString:@" | "], value);
            if (![value isEqualToString:@"Play"]) continue;
            [years.delegate tableView:years didSelectRowAtIndexPath:path];
            HarnessWhen(@"story presented", ^BOOL {
                return self.nav.presentedViewController.viewIfLoaded.window && !self.nav.presentedViewController.transitionCoordinator;
            }, ^{
                UIViewController *story = self.nav.presentedViewController;
                if (![NSStringFromClass(story.class) isEqualToString:@"SGRecapStoryController"]) HARNESS_FAIL(@"the year opened %@", story.class);
                then(story);
            });
            return;
        }
        HARNESS_FAIL(@"no year has a recap");
    });
}

- (void)story {
    [self openStory:^(UIViewController *story) {
        NSUInteger count = [[story valueForKey:@"count"] unsignedIntegerValue];
        if ([[story valueForKey:@"index"] unsignedIntegerValue] != 0 || count < 3) HARNESS_FAIL(@"the story opened on card %@ of %lu", [story valueForKey:@"index"], (unsigned long)count);
        NSMutableArray<UIView *> *strips = [NSMutableArray array];
        findViews(story.view, NSClassFromString(@"SGStoryProgress"), strips);
        UIView *strip = strips.firstObject;
        [strip accessibilityIncrement];
        if ([[story valueForKey:@"index"] unsignedIntegerValue] != 1) HARNESS_FAIL(@"VoiceOver's swipe up did not move on");
        NSLog(@"[harness] story: %lu cards, now %@ (%@)", (unsigned long)count, strip.accessibilityValue, strip.accessibilityLabel);
        [self after:6.6 do:^{
            if ([[story valueForKey:@"index"] unsignedIntegerValue] != 2) HARNESS_FAIL(@"the story did not move on by itself after 6 s (card %@)", [story valueForKey:@"index"]);
            NSLog(@"[harness] story moved on by itself to %@", strip.accessibilityValue);
            NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
            findViews(story.view, UIButton.class, buttons);
            for (UIButton *button in buttons) if ([button.accessibilityLabel isEqualToString:@"Close"]) [button sendActionsForControlEvents:UIControlEventTouchUpInside];
            HarnessWhen(@"story dismissed", ^BOOL { return !self.nav.presentedViewController; }, ^{
                if (self.nav.presentedViewController) HARNESS_FAIL(@"Close left %@ up", self.nav.presentedViewController.class);
                NSLog(@"[harness] PASS the story opens, moves on and closes");
            });
        }];
    }];
}

- (void)storyBackground {
    Method factory = class_getClassMethod(CADisplayLink.class, @selector(displayLinkWithTarget:selector:));
    IMP original = method_getImplementation(factory);
    NSMutableArray<CADisplayLink *> *links = [NSMutableArray array];
    IMP capture = imp_implementationWithBlock(^CADisplayLink *(id cls, id target, SEL selector) {
        CADisplayLink *link = ((id (*)(id, SEL, id, SEL))original)(cls, @selector(displayLinkWithTarget:selector:), target, selector);
        [links addObject:link];
        return link;
    });
    method_setImplementation(factory, capture);
    [self openStory:^(UIViewController *story) {
        method_setImplementation(factory, original);
        imp_removeBlock(capture);
        HARNESS_CHECK(links.count == 1);
        CADisplayLink *link = links.firstObject;
        HARNESS_CHECK(!link.paused);
        SGHarnessBeginTimerCapture();
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
        HARNESS_CHECK(link.paused);
        sg_testAppState = UIApplicationStateBackground;
        [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
        HARNESS_CHECK(link.paused);
        sg_testAppState = UIApplicationStateActive;
        [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        HARNESS_CHECK(!link.paused);
        [story viewWillDisappear:NO];
        [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        HARNESS_CHECK(link.paused);
        [story viewDidAppear:NO];
        HARNESS_CHECK(!link.paused);
        voiceOver = YES;
        [center postNotificationName:UIAccessibilityVoiceOverStatusDidChangeNotification object:nil];
        HARNESS_CHECK(link.paused);
        voiceOver = NO;
        [center postNotificationName:UIAccessibilityVoiceOverStatusDidChangeNotification object:nil];
        HARNESS_CHECK(!link.paused);
        for (UIGestureRecognizer *gesture in @[[StoryHold new],[StoryPan new]]) {
            for (NSNumber *phase in @[@(UIGestureRecognizerStateBegan),@(UIGestureRecognizerStateCancelled)]) {
                [gesture setValue:phase forKey:@"phase"];
                if ([gesture isKindOfClass:UIPanGestureRecognizer.class]) [story dragged:(id)gesture];
                else [story held:(id)gesture];
                HARNESS_CHECK(link.paused == (phase.integerValue == UIGestureRecognizerStateBegan));
            }
        }
        UIView *strip = [story valueForKey:@"strip"];
        NSUInteger count = [[story valueForKey:@"count"] unsignedIntegerValue];
        for (NSUInteger i=1;i<count;i++) [strip accessibilityIncrement];
        StoryClock *clock = [StoryClock new];
        clock.timestamp = 1; [story tick:(id)clock];
        clock.timestamp = 8; [story tick:(id)clock];
        HARNESS_CHECK(link.paused);
        [strip accessibilityDecrement];
        HARNESS_CHECK(!link.paused);
        [story shareCard];
        HARNESS_CHECK(link.paused);
        SGHarnessEndTimerCapture();
        HarnessWhen(@"share sheet", ^BOOL { return [story.presentedViewController isKindOfClass:UIActivityViewController.class] && !story.presentedViewController.transitionCoordinator; }, ^{
            UIActivityViewController *sheet = (id)story.presentedViewController;
            [sheet dismissViewControllerAnimated:NO completion:^{
                HARNESS_CHECK(!link.paused);
                puts("PASS recap display link lifecycle, accessibility, final card and sharing");
                exit(0);
            }];
        });
    }];
}

- (SGModPage *)yearsWithRow:(SGModRow *)recap {
    SGModPage *years = (id)recap.page();
    [self.nav pushViewController:years animated:NO];
    HARNESS_AWAIT(years.sections[0].rows.firstObject.action != nil);
    return years;
}

- (void)recapEdges:(SGModPage *)page {
    NSTimeZone *original = NSTimeZone.defaultTimeZone;
    NSTimeZone.defaultTimeZone = [NSTimeZone timeZoneWithName:@"Asia/Tokyo"];
    NSCalendar *east = [NSCalendar.currentCalendar copy];
    NSMutableArray *plays = [monthOfPlays(east, 2025) mutableCopy];
    __block NSDate *now = [east dateWithEra:1 year:2025 month:1 day:30 hour:13 minute:0 second:0 nanosecond:0];
    [plays addObject:play(now.timeIntervalSince1970 + 1, 40000, @"Next second", @"Artist", @"Album")];
    Method date = class_getClassMethod(NSDate.class, @selector(date));
    IMP clock = imp_implementationWithBlock(^NSDate *(id cls) { return now; });
    IMP realDate = method_setImplementation(date, clock);
    seedPlays(plays);
    SGModPage *years = [self yearsWithRow:page.sections[5].rows[0]];
    SGModRow *row = years.sections[0].rows.firstObject;
    HARNESS_CHECK([row.title isEqual:@"2025"]);
    NSTimeZone.defaultTimeZone = [NSTimeZone timeZoneWithName:@"America/Los_Angeles"];
    HARNESS_CHECK(![east.timeZone isEqual:NSCalendar.currentCalendar.timeZone]);
    row.action();
    HARNESS_AWAIT(self.nav.presentedViewController.viewIfLoaded.window && !self.nav.presentedViewController.transitionCoordinator);
    UIViewController *story = self.nav.presentedViewController;
    HARNESS_CHECK([story isKindOfClass:NSClassFromString(@"SGRecapStoryController")]);
    SGRecap *result = [story valueForKey:@"recap"];
    HARNESS_CHECK(result.cards.count && result.plays == 30 && result.eligible && SGRecapYearNumber(result.year, east) == 2025);
    [story dismissViewControllerAnimated:NO completion:nil];
    HARNESS_AWAIT(!self.nav.presentedViewController && years.view.window);
    now = [now dateByAddingTimeInterval:1];
    row.action();
    HARNESS_AWAIT(self.nav.presentedViewController.viewIfLoaded.window && !self.nav.presentedViewController.transitionCoordinator);
    story = self.nav.presentedViewController;
    HARNESS_CHECK([story isKindOfClass:NSClassFromString(@"SGRecapStoryController")]);
    HARNESS_CHECK([(SGRecap *)[story valueForKey:@"recap"] plays] == 31);
    [story dismissViewControllerAnimated:NO completion:nil];
    HARNESS_AWAIT(!self.nav.presentedViewController && years.view.window);
    measureHistory();
    resumeTraversal = dispatch_semaphore_create(0);
    atomic_store(&holdNext, YES);
    row.action();
    HARNESS_AWAIT(!atomic_load(&holdNext));
    [SGListeningLog() erase];
    dispatch_semaphore_signal(resumeTraversal);
    HARNESS_AWAIT(![[years valueForKey:@"opening"] boolValue] && !years.sections[0].rows.firstObject.action);
    measureHistory();
    method_setImplementation(date, realDate);
    imp_removeBlock(clock);
    HARNESS_CHECK(!self.nav.presentedViewController);
    NSTimeZone.defaultTimeZone = east.timeZone;
    seedPlays(@[plays.firstObject]);
    HARNESS_AWAIT(years.sections[0].rows.firstObject.action != nil);
    row.action();
    HARNESS_AWAIT(![[years valueForKey:@"opening"] boolValue]);
    HARNESS_CHECK(!self.nav.presentedViewController);
    years.sections[0].rows.firstObject.action();
    HARNESS_AWAIT([self.nav.presentedViewController isKindOfClass:UIAlertController.class]);
    NSTimeZone.defaultTimeZone = original;
    puts("PASS eastern calendar row survives westward move; erased and replaced history reject stale story");
}

- (void)pickerEdges:(SGModPage *)page {
    seedPlays(@[play(1735800000, 40000, @"One", @"Artist", @"Album")]);
    HARNESS_AWAIT(settled(page));
    SGModRow *open = page.sections[8].rows[0], *save = page.sections[8].rows[2], *erase = page.sections[9].rows[0];
    [self.nav pushViewController:[UIViewController new] animated:NO];
    open.action();
    HARNESS_CHECK(!pickerAttempts);
    [self.nav popViewControllerAnimated:NO];
    HARNESS_AWAIT(settled(page));
    erase.action();
    HARNESS_AWAIT([self.nav.presentedViewController isKindOfClass:UIAlertController.class] && !self.nav.presentedViewController.transitionCoordinator);
    open.action();
    save.action();
    HARNESS_CHECK(!pickerAttempts && !save.value());
    [self.nav dismissViewControllerAnimated:NO completion:nil];
    HARNESS_AWAIT(!self.nav.presentedViewController);
    dropPresentation = YES;
    open.action();
    HARNESS_CHECK(pickerAttempts == 1 && !SGHarnessPicker);
    save.action();
    HARNESS_AWAIT(lastExport && !save.value() && ![NSFileManager.defaultManager fileExistsAtPath:lastExport.path]);
    dropPresentation = NO;
    NSUInteger attempts = pickerAttempts;
    save.action();
    HARNESS_CHECK(save.value());
    [self.nav pushViewController:[UIViewController new] animated:NO];
    HARNESS_AWAIT(!save.value() && ![[[NSFileManager.defaultManager subpathsAtPath:NSTemporaryDirectory()] valueForKey:@"lastPathComponent"]
        containsObject:@"Retrine-listening-history.json"]);
    HARNESS_CHECK(pickerAttempts == attempts);
    [self.nav popViewControllerAnimated:NO];
    HARNESS_AWAIT(settled(page));
    open.action();
    UIDocumentPickerViewController *old = SGHarnessPicker;
    id<UIDocumentPickerDelegate> stale = old.delegate;
    HARNESS_CHECK(stale);
    open.action();
    HARNESS_CHECK(SGHarnessPicker == old);
    dismissPicker(YES);
    save.action();
    HARNESS_AWAIT(SGHarnessPicker && lastExport);
    NSURL *folder = lastExport;
    HARNESS_CHECK([NSFileManager.defaultManager fileExistsAtPath:folder.path] && save.value());
    [stale documentPickerWasCancelled:old];
    [stale documentPicker:old didPickDocumentsAtURLs:@[]];
    [(id<UIAdaptivePresentationControllerDelegate>)stale presentationControllerDidDismiss:
        [[UIPresentationController alloc] initWithPresentedViewController:old presentingViewController:self.nav]];
    HARNESS_CHECK(!open.value() && save.value() && [NSFileManager.defaultManager fileExistsAtPath:folder.path]);
    dismissPicker(YES);
    HARNESS_AWAIT(!save.value() && ![NSFileManager.defaultManager fileExistsAtPath:folder.path]);
    open.action();
    dismissPicker(NO);
    SGModPage *years = [self yearsWithRow:page.sections[5].rows[0]];
    Method factory = class_getClassMethod(UIAlertAction.class, @selector(actionWithTitle:style:handler:));
    IMP original = method_getImplementation(factory);
    __block void (^import)(UIAlertAction *);
    IMP capture = imp_implementationWithBlock(^id(id cls, NSString *title, UIAlertActionStyle style, void (^handler)(UIAlertAction *)) {
        if (style == UIAlertActionStyleDefault) import = handler;
        return ((id (*)(id, SEL, id, UIAlertActionStyle, id))original)(cls, @selector(actionWithTitle:style:handler:), title, style, handler);
    });
    method_setImplementation(factory, capture);
    years.sections[0].rows.firstObject.action();
    method_setImplementation(factory, original);
    imp_removeBlock(capture);
    HARNESS_AWAIT([self.nav.presentedViewController isKindOfClass:UIAlertController.class] && !self.nav.presentedViewController.transitionCoordinator);
    HARNESS_CHECK(import);
    [self.nav dismissViewControllerAnimated:NO completion:^{ import(nil); }];
    HARNESS_AWAIT(SGHarnessPicker);
    dismissPicker(NO);
    [self.nav popViewControllerAnimated:NO];
    HARNESS_AWAIT(settled(page));
    erase.action();
    HARNESS_AWAIT([self.nav.presentedViewController isKindOfClass:UIAlertController.class]);
    puts("PASS picker rejects unavailable presenters, releases failed operations, ignores stale delegates and imports from Recap");
}

- (void)aggregateEdges:(SGModPage *)page {
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = [NSTimeZone timeZoneWithName:@"America/New_York"];
    calendar.firstWeekday = 2;
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
    __block NSDate *now = [iso dateFromString:@"2026-03-07T23:30:00-05:00"];
    Method date = class_getClassMethod(NSDate.class, @selector(date));
    Method current = class_getClassMethod(NSCalendar.class, @selector(currentCalendar));
    IMP clock = imp_implementationWithBlock(^NSDate *(id cls) { return now; });
    IMP zone = imp_implementationWithBlock(^NSCalendar *(id cls) { return [calendar copy]; });
    IMP realDate = method_setImplementation(date, clock);
    IMP realCalendar = method_setImplementation(current, zone);
    measureHistory();
    SGSetInt(SGKeyRecapAnnouncement, SGRecapAnnounceOff);
    SGSetInt(SGKeyRecapAnnouncedYear, 0);
    NSMutableArray *plays = [monthOfPlays(calendar, 2025) mutableCopy];
    [plays addObject:play([iso dateFromString:@"2025-12-25T12:00:00-08:00"].timeIntervalSince1970, 65000, @"Before erase", @"Artist", @"Album")];
    [plays addObject:play(now.timeIntervalSince1970, 40000, @"Saturday", @"Artist", @"Album")];
    [plays addObject:play(now.timeIntervalSince1970 + 3600, 50000, @"Sunday", @"Artist", @"Album")];
    seedPlays(plays);
    HARNESS_AWAIT(settled(page));
    SGStats *(^stats)(void) = ^{ return (SGStats *)[page valueForKey:@"stats"]; };
    NSUInteger (^streak)(void) = ^{ return [(SGListeningStreaks *)[page valueForKey:@"streaks"] current]; };
    HARNESS_CHECK(stats().ms == 90000 && streak() == 1 && atomic_load(&traversals));
    atomic_store(&traversals, 0);
    [self.nav pushViewController:[UIViewController new] animated:NO];
    [self.nav popViewControllerAnimated:NO];
    HARNESS_AWAIT(settled(page));
    HARNESS_CHECK(!atomic_load(&traversals));
    now = [iso dateFromString:@"2026-03-08T04:30:00-04:00"];
    refreshHistory();
    HARNESS_AWAIT(settled(page));
    HARNESS_CHECK(streak() == 2 && stats().plays == 2 && atomic_load(&traversals));
    atomic_store(&traversals, 0);
    SGPlay *append = play(now.timeIntervalSince1970, 60000, @"Appended", @"Artist", @"Album");
    [SGListeningLog() record:append];
    HARNESS_AWAIT(settled(page) && stats().plays == 3);
    HARNESS_CHECK(atomic_load(&traversals) && stats().ms == 150000);
    [self.nav pushViewController:[UIViewController new] animated:NO];
    [SGListeningLog() erase];
    [plays addObject:play(now.timeIntervalSince1970, 100000, @"Replaced", @"Artist", @"Album")];
    seedPlays(plays);
    atomic_store(&traversals, 0);
    [self.nav popViewControllerAnimated:NO];
    HARNESS_AWAIT(settled(page));
    HARNESS_CHECK(stats().ms == 190000 && atomic_load(&traversals));
    calendar.firstWeekday = 1;
    refreshHistory();
    HARNESS_AWAIT(settled(page));
    HARNESS_CHECK(stats().ms == 40000);
    [page stepForward];
    HARNESS_AWAIT(settled(page));
    HARNESS_CHECK(stats().ms == 150000);
    calendar.timeZone = [NSTimeZone timeZoneWithName:@"America/Los_Angeles"];
    refreshHistory();
    HARNESS_AWAIT(settled(page));
    HARNESS_CHECK(stats().ms == 100000);

    atomic_store(&traversals, 0);
    [page stepBack];
    HARNESS_AWAIT(settled(page));
    unsigned onePeriod = atomic_exchange(&traversals, 0);
    HARNESS_CHECK(onePeriod && stats().ms == 90000);
    resumeTraversal = dispatch_semaphore_create(0);
    atomic_store(&holdNext, YES);
    [page stepBack];
    HARNESS_AWAIT(!atomic_load(&holdNext));
    [page stepBack]; [page stepBack]; [page stepForward]; [page stepForward]; [page stepForward];
    [page stepForward];
    dispatch_semaphore_signal(resumeTraversal);
    HARNESS_AWAIT(settled(page));
    HARNESS_CHECK(atomic_load(&traversals) == 2 * onePeriod && stats().ms == 100000);
    atomic_store(&holdNext, YES);
    [page stepBack];
    HARNESS_AWAIT(!atomic_load(&holdNext));
    failLoad = YES;
    refreshHistory();
    HARNESS_AWAIT(![[page valueForKey:@"loading"] boolValue] && !stats());
    dispatch_semaphore_signal(resumeTraversal);
    HARNESS_AWAIT(settled(page));
    HARNESS_CHECK(!stats());
    failLoad = NO;
    now = [iso dateFromString:@"2026-01-02T10:00:00-08:00"];
    refreshHistory();
    HARNESS_AWAIT(settled(page));
    SGModRow *recap = page.sections[5].rows[0];
    HARNESS_CHECK(stats() && !recap.markedNewAs);
    SGSetInt(SGKeyRecapAnnouncement, SGRecapAnnounceInSettings);
    refreshHistory();
    HARNESS_AWAIT(settled(page));
    HARNESS_CHECK([recap.markedNewAs isEqual:@"stats.recap.2025"]);
    [self yearsWithRow:recap];
    [self.nav popViewControllerAnimated:NO];
    HARNESS_AWAIT(settled(page));
    HARNESS_CHECK(!recap.markedNewAs && SGInt(SGKeyRecapAnnouncedYear, 0) == 2025);
    atomic_store(&holdNext, YES);
    [page stepBack];
    HARNESS_AWAIT(!atomic_load(&holdNext));
    [SGListeningLog() erase];
    dispatch_semaphore_signal(resumeTraversal);
    HARNESS_AWAIT(settled(page) && stats() && !stats().plays && !streak());
    measureHistory();
    method_setImplementation(date, realDate);
    method_setImplementation(current, realCalendar);
    imp_removeBlock(clock);
    imp_removeBlock(zone);
    printf("PASS aggregation unchanged return 0 traversals; burst %u traversals for two periods; append, replacement, DST, retry, announcement, erase\n", 2 * onePeriod);
}

- (void)detailPages:(SGModPage *)page {
    [SGListeningLog() erase];
    int64_t now = (int64_t)NSDate.date.timeIntervalSince1970;
    seedPlays(@[play(now - 60, 60000, @"Steady", @"Singer", @"Record"),
                play(now - 2 * 86400, 60000, @"Steady", @"Singer", @"Record"),
                play(now - 11 * 86400, 60000, @"Former", @"Singer", @"Record"),
                play(now - 20 * 86400, 60000, @"Older", @"Singer", @"Record")]);
    HARNESS_AWAIT(settled(page));
    SGModRow *week = page.sections[6].rows[1];
    SGModPage *period = (id)week.page();
    [self.nav pushViewController:period animated:NO];
    HARNESS_AWAIT(period.sections.lastObject.rows.firstObject.page != nil);
    SGModRow *track = period.sections.lastObject.rows.firstObject;
    HARNESS_CHECK([track.title containsString:@"Steady"] && [track.value() isEqual:@"2 plays"]);
    NSUInteger rankSection = period.sections.count - 2;
    UITableViewCell *cell = [period tableView:period.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:rankSection]];
    NSMutableArray<UIView *> *plots = [NSMutableArray array];
    findViews(cell, NSClassFromString(@"SGStatsPlot"), plots);
    UIView *plot = plots.firstObject;
    NSString *latest = plot.accessibilityValue;
    [plot accessibilityDecrement];
    HARNESS_CHECK([latest containsString:@"Steady"] && ![plot.accessibilityValue isEqual:latest]);
    SGModPage *one = (id)track.page();
    [self.nav pushViewController:one animated:NO];
    HARNESS_AWAIT(one.sections.firstObject.rows.count == 4);
    HARNESS_CHECK([one.title isEqual:@"Your plays"] && [one.sections.firstObject.rows[0].value() isEqual:@"2"]);
    [self.nav popToViewController:page animated:NO];
    SGModPage *dates = (id)page.sections[6].rows[4].page();
    [self.nav pushViewController:dates animated:NO];
    HARNESS_AWAIT(dates.sections.count > 1);
    UITableViewCell *range = [dates tableView:dates.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    NSMutableArray<UIDatePicker *> *pickers = [NSMutableArray array];
    findViews(range, UIDatePicker.class, pickers);
    HARNESS_CHECK(pickers.count == 2);
    pickers[0].date = [NSDate dateWithTimeIntervalSince1970:now - 21 * 86400];
    [pickers[0] sendActionsForControlEvents:UIControlEventValueChanged];
    HARNESS_AWAIT([dates.sections[1].rows[1].value() isEqual:@"4"]);
    puts("PASS rolling ranks, VoiceOver, Your plays and chosen dates");
}

- (void)waitForRows:(CFAbsoluteTime)start pushed:(double)pushed {
    dispatch_async(dispatch_get_main_queue(), ^{
        UITableView *table = self.table;
        BOOL there = [table.dataSource tableView:table numberOfRowsInSection:0] > 1 && table.visibleCells.count > 1;
        if (!there && CFAbsoluteTimeGetCurrent() - start < 5) return [self waitForRows:start pushed:pushed];
        NSLog(@"[harness] opened: %ld days, %lu cells made, the tap held main %.1f ms, the rows were there after %.0f ms", (long)table.numberOfSections, (unsigned long)table.visibleCells.count, pushed * 1000, (CFAbsoluteTimeGetCurrent() - start) * 1000);
    });
}

- (void)run:(NSString *)action {
    NSArray<NSString *> *parts = [action componentsSeparatedByString:@"="];
    NSString *verb = parts.firstObject, *value = parts.count > 1 ? parts[1] : @"";
    UITableView *table = self.table;
    if ([@[@"recapedges", @"pickeredges", @"aggregateedges", @"detailpages"] containsObject:verb]) {
        SGModPage *page = (id)self.nav.topViewController;
        HarnessWhen(@"initial stats", ^BOOL { return settled(page); }, ^{
            if ([verb isEqual:@"recapedges"]) [self recapEdges:page];
            if ([verb isEqual:@"pickeredges"]) [self pickerEdges:page];
            if ([verb isEqual:@"aggregateedges"]) [self aggregateEdges:page];
            if ([verb isEqual:@"detailpages"]) [self detailPages:page];
            exit(0);
        });
    } else if ([verb isEqualToString:@"erase"]) {
        [SGListeningLog() erase];
    } else if ([verb isEqualToString:@"seed"]) {
        int64_t now = time(NULL), day = 86400;
        NSMutableArray *plays = [NSMutableArray array];
        for (int i = 0; i < 12; i++) [plays addObject:play(now - day - i * 400, 210000, @"Midnight City", @"M83", @"Hurry Up, We're Dreaming")];
        for (int i = 0; i < 7; i++) [plays addObject:play(now - 2 * day - i * 400, 250000, @"Windowlicker", @"Aphex Twin", @"Windowlicker")];
        for (int i = 0; i < 5; i++) [plays addObject:play(now - 3 * day - i * 400, 300000, @"Teardrop", @"Massive Attack", @"Mezzanine")];
        for (int i = 0; i < 9; i++) [plays addObject:play(now - 20 * day - i * 400, 240000, @"Angel", @"Massive Attack", @"Mezzanine")];
        for (int i = 0; i < 30; i++) [plays addObject:play(now - 200 * day - i * 400, 200000, @"Xtal", @"Aphex Twin", @"Selected Ambient Works 85-92")];
        [plays addObject:play(now - 500 * day, 3600000, @"A Very Long Title That Will Not Fit On One Line Of The Row", @"Someone With A Long Name", @"")];
        [SGListeningLog() merge:plays completion:^(NSUInteger added, NSError *error) {
            if (error) { NSLog(@"[harness] seed failed: %@", error); exit(1); }
            NSLog(@"[harness] seeded %lu", (unsigned long)added);
        }];
    } else if ([verb isEqualToString:@"showcase"]) {
        [self showcase];
    } else if ([verb isEqualToString:@"recent"] || [verb isEqualToString:@"long"]) {
        NSArray<NSArray<NSString *> *> *songs = @[@[@"Paper Lanterns", @"The Harbor Lights"], @[@"Slow Tide", @"Mira Vale"], @[@"Eleven Windows", @"North Pier"],
            @[@"Copper Rain", @"Ana Lindqvist"], @[@"A Very Long Title That Will Not Fit On One Line Of The Row", @"Someone With A Long Name, Another Name and a Third One"],
            @[@"Second Summer", @"Glass Orchard"], @[@"Night Bus", @"Tomas Reyes"], @[@"Halfway Home", @"The Harbor Lights"], @[@"Static Garden", @"Low Meadow"]];
        BOOL many = [verb isEqualToString:@"long"];
        int64_t now = time(NULL), count = many ? 20000 : 60;
        NSMutableArray *plays = [NSMutableArray arrayWithCapacity:(NSUInteger)count];
        for (int64_t i = 0; i < count; i++) {
            NSUInteger song = (NSUInteger)(i * 7 + i / 9) % songs.count;
            SGPlay *p = play(now - 600 - i * (many ? 4700 : 9000), 200000, songs[song][0], songs[song][1], @"");
            if (many) p.title = [NSString stringWithFormat:@"%@ %lld", p.title, i % 3000];
            // Night Bus has no address, as in the basic export, and Static Garden no cover.
            if (song != 6) p.uri = [NSString stringWithFormat:@"spotify:track:%@%lu", many ? @(i % 3000) : @"", (unsigned long)song];
            if (song == 8) p.uri = @"spotify:track:bare";
            [plays addObject:p];
        }
        [SGListeningLog() merge:plays completion:^(NSUInteger added, NSError *error) {
            if (error) { NSLog(@"[harness] recent seed failed: %@", error); exit(1); }
            NSLog(@"[harness] seeded %lu", (unsigned long)added);
        }];
    } else if ([verb isEqualToString:@"off"] || [verb isEqualToString:@"on"]) {
        SGSetEnabled(SGKeyListeningStats, [verb isEqualToString:@"on"]);
    } else if ([verb isEqualToString:@"open"]) {
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        [table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:5]];
        double pushed = CFAbsoluteTimeGetCurrent() - start;
        [self waitForRows:start pushed:pushed];
    } else if ([verb isEqualToString:@"far"]) {
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        [table setContentOffset:CGPointMake(0, table.contentSize.height / 2) animated:NO];
        [table layoutIfNeeded];
        NSLog(@"[harness] jumped to %.0f of %.0f pt in %.1f ms, %lu cells", table.contentOffset.y, table.contentSize.height, (CFAbsoluteTimeGetCurrent() - start) * 1000, (unsigned long)table.visibleCells.count);
    } else if ([verb isEqualToString:@"appear"]) {
        UIViewController *top = self.nav.topViewController;
        [top beginAppearanceTransition:NO animated:NO];
        [top endAppearanceTransition];
        [top beginAppearanceTransition:YES animated:NO];
        [top endAppearanceTransition];
    } else if ([verb isEqualToString:@"zone"]) {
        setenv("TZ", "Asia/Tokyo", 1);
        tzset();
        [NSTimeZone resetSystemTimeZone];
    } else if ([verb isEqualToString:@"voice"]) {
        for (UITableViewCell *cell in table.visibleCells) NSLog(@"[harness] VoiceOver: %@%s", cell.accessibilityLabel, cell.accessibilityTraits & UIAccessibilityTraitButton ? ", button" : "");
    } else if ([verb isEqualToString:@"tell"]) {
        [SGListeningLog() record:play(time(NULL), 60000, @"Just Heard", @"North Pier", @"")];
    } else if ([verb isEqualToString:@"chart"]) {
        [self chart:value.integerValue];
    } else if ([verb isEqualToString:@"story"]) {
        [self story];
    } else if ([verb isEqualToString:@"storybackground"]) {
        [self storyBackground];
    } else if ([verb isEqualToString:@"storyopen"]) {
        [self openStory:^(UIViewController *story) { NSLog(@"[harness] story open"); }];
    } else if ([verb isEqualToString:@"storyshare"]) {
        // Share tapped on the first card; the image handed to the share sheet is read back.
        [self openStory:^(UIViewController *story) {
            NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
            findViews(story.view, UIButton.class, buttons);
            for (UIButton *button in buttons) if ([button.accessibilityLabel isEqualToString:@"Share card"]) [button sendActionsForControlEvents:UIControlEventTouchUpInside];
            [self after:2 do:^{
                NSString *tmp = NSTemporaryDirectory();
                for (NSString *path in [NSFileManager.defaultManager subpathsAtPath:tmp]) {
                    if (![path.lastPathComponent hasPrefix:@"Retrine-Recap-"]) continue;
                    UIImage *image = [UIImage imageWithContentsOfFile:[tmp stringByAppendingPathComponent:path]];
                    NSLog(@"[harness] shared %@: %.0f x %.0f px under %@", path.lastPathComponent, image.size.width * image.scale, image.size.height * image.scale,
                          story.presentedViewController.class);
                }
            }];
        }];
    } else if ([verb isEqualToString:@"record"]) {
        [self record];
    } else if ([verb isEqualToString:@"pick"]) {
        [self pick];
    } else if ([verb isEqualToString:@"select"]) {
        NSArray<NSString *> *at = [value componentsSeparatedByString:@"."];
        [table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:at[1].integerValue inSection:at[0].integerValue]];
    } else if ([verb isEqualToString:@"kind"] || [verb isEqualToString:@"back"] || [verb isEqualToString:@"forward"]) {
        // The period card's controls, tapped as a finger would.
        NSMutableArray<UIControl *> *controls = [NSMutableArray array];
        findViews(table, UIControl.class, controls);
        for (UIControl *control in controls) {
            if ([verb isEqualToString:@"kind"] && [control isKindOfClass:UISegmentedControl.class]) {
                ((UISegmentedControl *)control).selectedSegmentIndex = value.integerValue;
                [control sendActionsForControlEvents:UIControlEventValueChanged];
            } else if (![verb isEqualToString:@"kind"] && [control isKindOfClass:UIButton.class] && control.accessibilityLabel.length &&
                       [control.accessibilityLabel hasPrefix:[verb isEqualToString:@"back"] ? @"Previous" : @"Next"]) {
                NSLog(@"[harness] %@ enabled %d", control.accessibilityLabel, control.enabled);
                [control sendActionsForControlEvents:UIControlEventTouchUpInside];
            }
        }
    } else if ([verb isEqualToString:@"pop"]) {
        [self.nav popViewControllerAnimated:YES];
    } else if ([verb isEqualToString:@"bottom"]) {
        CGFloat max = MAX(-table.adjustedContentInset.top, table.contentSize.height - table.bounds.size.height + table.adjustedContentInset.bottom);
        [table setContentOffset:CGPointMake(0, max) animated:NO];
    } else if ([verb isEqualToString:@"dump"]) {
        for (NSInteger section = 0; section < table.numberOfSections; section++) {
            NSMutableArray<NSString *> *rows = [NSMutableArray array];
            for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
                UITableViewCell *cell = [table.dataSource tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
                NSMutableArray<UILabel *> *labels = [NSMutableArray array];
                findViews(cell, UILabel.class, labels);
                NSMutableArray<NSString *> *texts = [NSMutableArray array];
                for (UILabel *label in labels) if (label.text.length) [texts addObject:label.text];
                [rows addObject:[texts componentsJoinedByString:@" | "]];
            }
            NSLog(@"[harness] section %ld: %@", (long)section, [rows componentsJoinedByString:@", "]);
        }
    }
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
    }
}
