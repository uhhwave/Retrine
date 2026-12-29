// The Sing page (Shared/Sing/SingSettings.m) and the Stage page under it, with its drawing
// (SGStageView.m), on the real Settings/ framework; stubs.m stands in for Sing's state and plays the head's
// motion. The launch line sets things up and then plays actions, one every 0.7 s from 1 s in; screenshot after.
//
//     ./build.sh && xcrun simctl install <udid> build/StagePageHarness.app
//     xcrun simctl launch <udid> com.vojta.stagepageharness [setup...] [action...]
//
// Setup: keep (the stored Sing keys stay; otherwise they are cleared first), on (Stage and its Head tracking on), allowed or
// denied (what Motion & Fitness answers; unasked otherwise, so the drawing never listens), head=sweep (the head
// turning 45 degrees each way every 6 s), head=<degrees> (still, then turned that far left at 2 s and held), width=<points>
// (the window that narrow, centered), slow (animations at a tenth of their speed).
// Actions: stage (the Stage page opened, as Mod Settings does), move=<SGStagePlace>.<degrees>.<tenths of a meter> (a part placed), toggle=<section>.<row> (that row's switch flipped the way a tap
// does), pop, dump (the rows, the header's height and what VoiceOver reads on the drawing, to the log), lines (how the Sing card's lines move over the
// next 5 s: the frames where they jump back or ahead, to the log), scroll[=<points further>] (the Voice model section scrolled to), choose=<SGSingModelKind> and press=<a card button's title, _ for a space>
// (a tap on that card, after scroll).
// The Sing page's card: state=<SGSingState number> (Sing on for the states that are on), level=<0 to 2>, playing,
// paused=<MB> (no model, a stopped download that kept that much), title=<text> (the track's title, _ for a space), none (no track
// and none ever played), last (no track, Holocene the last one played), chunk=<ms> (the engine's tenths moving on in
// renders this long), model=<SGSingModelKind>, waiting, checking, failed (the last download), others=<MB> (the models
// not chosen), busy (the main thread held up to 30 ms at a time).
#import <AVFAudio/AVFAudio.h>
#import <CoreMotion/CoreMotion.h>
#import <objc/runtime.h>
#import <UIKit/UIKit.h>
#import <stdlib.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Player/SGLastTrack.h"
#import "Shared/Sing/Sing.h"
#import "Shared/Sing/SGSingCache.h"
#import "Redesigned/Player/PlayerSingStagePanel.h"
#import "../harness-wait.h"

extern int sg_stageShownCount;

extern CMAuthorizationStatus sg_motionAllowed;
extern SGSingState sg_singState;
extern long long sg_pausedBytes;
extern BOOL sg_playing;
extern double (^sg_headYaw)(double seconds);
extern double sg_renderChunk;
extern NSString *sg_trackTitle;
extern long sg_newestTenth;
extern BOOL sg_noTrack;
extern BOOL sg_waiting, sg_checking, sg_failed;
extern long long sg_otherBytes;

static void findViews(UIView *root, Class kind, NSMutableArray *found) {
    if ([root isKindOfClass:kind]) [found addObject:root];
    for (UIView *sub in root.subviews) findViews(sub, kind, found);
}

static void checkMixBar(SGStageView *stage, NSUInteger parts) {
    [stage layoutIfNeeded];
    NSMutableArray<NSValue *> *occupied = [NSMutableArray array];
    for (NSString *key in @[@"stage", @"caption", @"back"]) {
        UIView *view = [stage valueForKey:key];
        if (!view.hidden) [occupied addObject:[NSValue valueWithCGRect:view.frame]];
    }
    NSUInteger visible = 0;
    for (UIView *mark in [stage valueForKey:@"marks"]) {
        UIButton *mute = [mark valueForKey:@"mute"], *solo = [mark valueForKey:@"solo"];
        UILabel *title = [mark valueForKey:@"mixTitle"];
        HARNESS_CHECK(mute.hidden == mark.hidden && solo.hidden == mark.hidden && title.hidden == mark.hidden);
        if (mark.hidden) continue;
        ++visible;
        HARNESS_CHECK([title.text isEqual:mark.accessibilityLabel] && CGRectContainsRect(stage.bounds, title.frame));
        for (NSValue *rect in occupied) HARNESS_CHECK(!CGRectIntersectsRect(rect.CGRectValue, title.frame));
        [occupied addObject:[NSValue valueWithCGRect:title.frame]];
        for (UIButton *button in @[mute, solo]) {
            HARNESS_CHECK(button.enabled && button.alpha == 1 && button.accessibilityLabel.length);
            HARNESS_CHECK(button.frame.size.width >= 30 && button.frame.size.height >= 44);
            HARNESS_CHECK(CGRectContainsRect(stage.bounds, button.frame));
            for (NSValue *rect in occupied) HARNESS_CHECK(!CGRectIntersectsRect(rect.CGRectValue, button.frame));
            [occupied addObject:[NSValue valueWithCGRect:button.frame]];
            HARNESS_CHECK([stage hitTest:button.center withEvent:nil] == button);
        }
        SGStagePlace place = (SGStagePlace)[[mark valueForKey:@"place"] integerValue];
        [mute sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(mute.selected && SGStageMuted(place) && mark.alpha < 1);
        [solo sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(!mute.selected && solo.selected && SGStageSoloed(place) && mark.alpha == 1);
        for (UIView *other in [stage valueForKey:@"marks"])
            if (other != mark && !other.hidden) HARNESS_CHECK(other.alpha < 1);
        [solo sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(!SGStageSoloed(place));
    }
    HARNESS_CHECK(visible == parts);
}

static void checkMixActions(UIView *mark) {
    NSString *initial = mark.accessibilityValue;
    SGStagePlace place = (SGStagePlace)[[mark valueForKey:@"place"] integerValue];
    UIAccessibilityCustomAction *mute = nil, *solo = nil;
    for (UIAccessibilityCustomAction *action in mark.accessibilityCustomActions) {
        if ([action.name isEqual:[NSString stringWithFormat:SGL(@"player.mixer.mute_format", @"Mute %@"), mark.accessibilityLabel]]) mute = action;
        if ([action.name isEqual:[NSString stringWithFormat:SGL(@"player.mixer.solo_format", @"Solo %@"), mark.accessibilityLabel]]) solo = action;
    }
    HARNESS_CHECK(mute && solo);
    if (!SGStageOn()) {
        HARNESS_CHECK(!mute.actionHandler(mute) && !solo.actionHandler(solo));
        return;
    }
    HARNESS_CHECK(mute.actionHandler(mute) && SGStageMuted(place) && [mark.accessibilityValue containsString:SGL(@"settings.stage.muted", @"Muted")]);
    HARNESS_CHECK(solo.actionHandler(solo) && SGStageSoloed(place) && [mark.accessibilityValue containsString:SGL(@"settings.stage.solo", @"Solo")]);
    HARNESS_CHECK(solo.actionHandler(solo) && [mark.accessibilityValue isEqual:initial]);
}

// The Sing card's lines read every frame: where one tenth of the song is on screen (its place in the levels drawn,
// from the newest tenth the stub handed out at the card's last read, and the line's slide on screen), and how it
// moved from the frame before: back to the right, or on by more than twice the pace, is a jump.
@interface LinesProbe : NSObject
@property (nonatomic, weak) UIView *card;
@end

extern BOOL sg_quiet, sg_spatialize;
extern NSUInteger sg_loudnessReads;
extern double sg_loud;
extern int sg_solo;

static double linear(double c) { return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4); }
@interface SGStageView (Harness)
- (void)holdPart:(SGStagePlace)place at:(SGStageSpot)spot;
@end

@implementation LinesProbe {
    long _tenth;
    double _lastX, _lastTime, _travelled, _time;
    int _frames, _back, _ahead, _resting;
}
- (void)tick:(CADisplayLink *)link {
    // What the card drew in this turn of the run loop, committed, so the slide on screen goes with the levels read.
    [CATransaction flush];
    UIView *graph = [self.card valueForKey:@"graph"];
    CALayer *line = [self.card valueForKey:@"vocals"];
    NSNumber *slide = [line.presentationLayer valueForKeyPath:@"transform.translation.x"];
    CGFloat step = graph.bounds.size.width / 47;
    if (!_tenth) _tenth = sg_newestTenth - 10;
    double x = (_tenth - sg_newestTenth + 48) * step + slide.doubleValue, now = CACurrentMediaTime();
    if (_lastTime > 0) {
        double dx = x - _lastX, pace = step * (now - _lastTime) / 0.1;
        if (dx > 0.5) _back++;
        else if (-dx > 2 * pace + 0.5) _ahead++;
        else if (fabs(dx) < 0.05) _resting++;
        _travelled -= dx;
        _time += now - _lastTime;
        _frames++;
    }
    _lastX = x;
    _lastTime = now;
}
- (void)report {
    CGFloat step = ((UIView *)[self.card valueForKey:@"graph"]).bounds.size.width / 47;
    NSLog(@"[harness] lines over %d frames: %d jumped back, %d jumped ahead, %d resting, at %.2f tenths a tenth of a second",
          _frames, _back, _ahead, _resting, _time > 0 ? _travelled / step / (_time / 0.1) : 0);
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UINavigationController *nav;
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    if (![args containsObject:@"keep"]) {
        for (NSString *key in store.dictionaryRepresentation.allKeys) {
            if ([key hasPrefix:@"spotifyglass.sing"] || [key hasPrefix:@"retrine.sing.stage."]) [store removeObjectForKey:key];
        }
    }
    CGFloat width = 0;
    NSMutableArray<NSString *> *actions = [NSMutableArray array];
    for (NSString *arg in [args subarrayWithRange:NSMakeRange(1, args.count - 1)]) {
        if ([arg isEqualToString:@"on"]) {
            SGSetEnabled(SGKeyStage, YES);
            SGSetEnabled(SGKeyStageHead, YES);
        }
        else if ([arg isEqualToString:@"allowed"]) sg_motionAllowed = CMAuthorizationStatusAuthorized;
        else if ([arg isEqualToString:@"denied"]) sg_motionAllowed = CMAuthorizationStatusDenied;
        else if ([arg isEqualToString:@"head=sweep"]) sg_headYaw = ^double(double t) { return M_PI_4 * sin(2 * M_PI * t / 6); };
        else if ([arg hasPrefix:@"head="]) {
            double turn = [arg substringFromIndex:5].doubleValue * M_PI / 180;
            sg_headYaw = ^double(double t) {
                double s = fmin(1, fmax(0, (t - 2) / 0.6));
                return turn * s * s * (3 - 2 * s);
            };
        } else if ([arg hasPrefix:@"width="]) width = [arg substringFromIndex:6].doubleValue;
        else if ([arg hasPrefix:@"state="]) {
            sg_singState = (SGSingState)[arg substringFromIndex:6].integerValue;
            SGSetEnabled(SGKeySing, sg_singState > SGSingStateOff);
        } else if ([arg hasPrefix:@"level="]) SGSetSingLevel([arg substringFromIndex:6].floatValue);
        else if ([arg hasPrefix:@"paused="]) {
            sg_singState = SGSingStateNoModel;
            sg_pausedBytes = [arg substringFromIndex:7].longLongValue * 1000 * 1000;
        } else if ([arg hasPrefix:@"model="]) [store setInteger:[arg substringFromIndex:6].integerValue forKey:SGKeySingModel];
        else if ([arg isEqualToString:@"waiting"]) sg_waiting = YES;
        else if ([arg isEqualToString:@"checking"]) sg_checking = YES;
        else if ([arg isEqualToString:@"quiet"]) sg_quiet = YES;
        else if ([arg isEqualToString:@"spatialize"]) sg_spatialize = YES;
        else if ([arg isEqualToString:@"failed"]) {
            sg_singState = SGSingStateNoModel;
            sg_failed = YES;
        } else if ([arg hasPrefix:@"others="]) sg_otherBytes = [arg substringFromIndex:7].longLongValue * 1000 * 1000;
        else if ([arg isEqualToString:@"playing"]) sg_playing = YES;
        else if ([arg hasPrefix:@"chunk="]) sg_renderChunk = [arg substringFromIndex:6].doubleValue / 1000;
        else if ([arg hasPrefix:@"title="]) sg_trackTitle = [[arg substringFromIndex:6] stringByReplacingOccurrencesOfString:@"_" withString:@" "];
        else if ([arg isEqualToString:@"none"] || [arg isEqualToString:@"last"]) {
            sg_noTrack = YES;
            if ([arg isEqualToString:@"none"]) [store removeObjectForKey:SGKeyLastTrack];
            else [store setObject:@{@"uri": @"spotify:track:last", @"title": @"Holocene", @"artist": @"Bon Iver"} forKey:SGKeyLastTrack];
        }
        else if (![@[@"keep", @"slow", @"on", @"busy"] containsObject:arg]) [actions addObject:arg];
    }
    // busy: the main thread held up to 30 ms at a time, about every 50 ms, as Spotify's own work holds it.
    if ([args containsObject:@"busy"]) {
        NSTimer *busy = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) { usleep(arc4random_uniform(30000)); }];
        [NSRunLoop.mainRunLoop addTimer:busy forMode:NSRunLoopCommonModes];
    }

    CGRect screen = UIScreen.mainScreen.bounds;
    self.window = [[UIWindow alloc] initWithFrame:width > 0 ? CGRectMake((screen.size.width - width) / 2, 0, width, screen.size.height) : screen];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.traitOverrides.displayScale = 2;
    self.nav = [[UINavigationController alloc] initWithRootViewController:SGSingSettingsPage()];
    self.window.rootViewController = self.nav;
    [self.window makeKeyAndVisible];
    if ([args containsObject:@"slow"]) self.window.layer.speed = 0.1;
    if ([actions containsObject:@"check-page"]) {
        HarnessWhen(@"Karaoke page", ^BOOL { return self.nav.topViewController.view.window != nil; }, ^{
            UITableView *table = self.table;
            NSIndexPath *target = nil;
            for (NSInteger section = 0; section < table.numberOfSections; section++) {
                for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
                    NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:section];
                    UITableViewCell *cell = [table.dataSource tableView:table cellForRowAtIndexPath:path];
                    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
                    findViews(cell.contentView, UILabel.class, labels);
                    for (UILabel *label in labels) {
                        if ([label.text isEqualToString:SGL(@"settings.stage.title", @"Stage")]) target = path;
                    }
                }
            }
            HARNESS_CHECK(target);
            [table.delegate tableView:table didSelectRowAtIndexPath:target];
            HarnessWhen(@"Stage sheet", ^BOOL {
                return self.nav.presentedViewController.view.window && !self.nav.presentedViewController.isBeingPresented;
            }, ^{
                UINavigationController *sheet = (id)self.nav.presentedViewController;
                HARNESS_CHECK([sheet isKindOfClass:UINavigationController.class]);
                HARNESS_CHECK([sheet.topViewController.title isEqual:SGL(@"settings.stage.title", @"Stage")]);
                HARNESS_CHECK(sheet.overrideUserInterfaceStyle == UIUserInterfaceStyleDark && self.nav.viewControllers.count == 1);
                NSMutableArray *marks = [NSMutableArray array];
                findViews(sheet.view, NSClassFromString(@"SGStageMark"), marks);
                HARNESS_CHECK([[marks filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"hidden == NO"]] count] == 4);
                [sheet.view layoutIfNeeded];
                SGStageView *stage = [sheet.topViewController valueForKey:@"stage"];
                checkMixBar(stage, 4);
                checkMixActions(marks.firstObject);
                SGToggleStageMute(SGStageVoice);
                UIButton *back = [stage valueForKey:@"back"];
                HARNESS_CHECK(back.alpha == 1);
                [back sendActionsForControlEvents:UIControlEventTouchUpInside];
                HARNESS_CHECK(!SGStageMuted(SGStageVoice) && back.alpha == 0);
                SGSetStageOn(NO);
                [stage refresh];
                checkMixActions(marks.firstObject);
                HARNESS_CHECK(![[marks.firstObject valueForKey:@"mute"] isEnabled] && ![[marks.firstObject valueForKey:@"solo"] isEnabled]);
                SGSetStageOn(YES);
                [stage refresh];
                for (NSNumber *width in @[@320, @390, @768]) {
                    for (NSNumber *style in @[@(UIUserInterfaceStyleLight), @(UIUserInterfaceStyleDark)]) {
                        SGStageView *sample = [SGStageView new];
                        sample.overrideUserInterfaceStyle = style.integerValue;
                        sample.traitOverrides.displayScale = 2;
                        sample.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraExtraLarge;
                        sample.frame = (CGRect){CGPointZero, [sample sizeThatFits:CGSizeMake(width.doubleValue, CGFLOAT_MAX)]};
                        checkMixBar(sample, 4);
                    }
                }
                SGModRow *source = nil, *reverb = nil, *echo = nil;
                NSMutableArray<SGModRow *> *slots = [NSMutableArray array];
                NSMutableDictionary<NSString *, SGModRow *> *levels = [NSMutableDictionary dictionary];
                for (SGModSection *section in ((SGModPage *)sheet.topViewController).sections) {
                    for (SGModRow *row in section.rows) {
                        if ([row.searchIdentifier isEqual:SGKeyStageBands]) source = row;
                        if ([row.searchIdentifier isEqual:SGKeyStageReverb]) reverb = row;
                        if ([row.searchIdentifier isEqual:SGKeyStageRoom]) echo = row;
                        if ([row.searchIdentifier hasPrefix:@"retrine.sing.stage.preset."]) [slots addObject:row];
                        if ([row.searchIdentifier hasSuffix:@".gain"]) levels[row.searchIdentifier] = row;
                    }
                }
                HARNESS_CHECK(source && source.menu.count == 2 && reverb && echo);
                SGModRow *voice = levels[@"retrine.sing.stage.voice.gain"], *band = levels[@"retrine.sing.stage.band.gain"];
                SGModRow *drums = levels[@"retrine.sing.stage.drums.gain"], *bass = levels[@"retrine.sing.stage.bass.gain"];
                SGModRow *other = levels[@"retrine.sing.stage.other.gain"];
                HARNESS_CHECK(voice && band && drums && bass && other);
                for (SGModRow *level in levels.allValues) {
                    HARNESS_CHECK(level.minimum == 0 && level.maximum == 200 && [level.neutral isEqual:@100]);
                    HARNESS_CHECK([level.waitsOn isEqual:SGKeyStage] && level.number() == 100);
                }
                HARNESS_CHECK(voice.visible() && drums.visible() && bass.visible() && other.visible() && !band.visible());
                drums.setNumber(150);
                HARNESS_CHECK(SGStageGainOf(SGStageDrums) == 1.5f && drums.number() == 150);
                SGSetSingChosenModel(SGSingModelFull);
                HARNESS_CHECK(voice.visible() && band.visible() && !drums.visible() && !bass.visible() && !other.visible());
                band.setNumber(75);
                HARNESS_CHECK(SGStageGainOf(SGStageBand) == .75f && band.number() == 75);
                source.chosen(1);
                HARNESS_CHECK(SGHidden(SGKeyStageBands));
                HARNESS_CHECK(voice.visible() && drums.visible() && bass.visible() && other.visible() && !band.visible());
                HARNESS_CHECK(drums.number() == 150 && other.number() == 100);
                SGSetSingChosenModel(SGSingModelCombined);
                reverb.setNumber(75);
                echo.setNumber(25);
                HARNESS_CHECK(reverb.number() == 75 && echo.number() == 25);
                source.chosen(0);
                HARNESS_CHECK(!SGHidden(SGKeyStageBands) && SGStageOn());
                HARNESS_CHECK(slots.count == 3 && slots[1].action);
                SGSaveStagePreset(1, @"Desk");
                HARNESS_CHECK([slots[1].value() containsString:@"Desk"]);
                slots[1].action();
                HarnessWhen(@"Stage slot editor", ^BOOL {
                    return sheet.presentedViewController.view.window && !sheet.presentedViewController.isBeingPresented;
                }, ^{
                    UIAlertController *alert = (id)sheet.presentedViewController;
                    HARNESS_CHECK([alert isKindOfClass:UIAlertController.class] && [alert.textFields.firstObject.text isEqual:@"Desk"]);
                    NSArray *commands = [alert.actions valueForKey:@"title"];
                    HARNESS_CHECK([commands containsObject:SGL(@"settings.stage.preset.apply", @"Apply")] &&
                                  [commands containsObject:SGL(@"settings.stage.preset.save", @"Save current layout")] &&
                                  [commands containsObject:SGL(@"common.delete", @"Delete")]);
                    [self.nav dismissViewControllerAnimated:NO completion:^{
                        HARNESS_CHECK(!self.nav.presentedViewController);
                        puts("PASS Stage page navigation and Combined placement");
                        exit(0);
                    }];
                });
            });
        });
        return YES;
    }

    [actions enumerateObjectsUsingBlock:^(NSString *action, NSUInteger i, BOOL *stop) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((1 + 0.7 * i) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSLog(@"[harness] %@", action);
            [self run:action];
        });
    }];
    return YES;
}

- (UITableView *)table {
    return ((UITableViewController *)self.nav.topViewController).tableView;
}

- (void)run:(NSString *)action {
    NSArray<NSString *> *parts = [action componentsSeparatedByString:@"="];
    NSString *verb = parts.firstObject, *value = parts.count > 1 ? parts[1] : @"";
    UITableView *table = self.table;
    if ([verb isEqualToString:@"stage"]) {
        [self.nav pushViewController:SGStageSettingsPage(YES) animated:NO];
    } else if ([verb isEqualToString:@"toggle"]) {
        NSArray<NSString *> *at = [value componentsSeparatedByString:@"."];
        UITableViewCell *cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:at[1].integerValue inSection:at[0].integerValue]];
        NSMutableArray<UISwitch *> *switches = [NSMutableArray array];
        findViews(cell, UISwitch.class, switches);
        UISwitch *toggle = switches.firstObject;
        [toggle setOn:!toggle.on animated:YES];
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
    } else if ([verb isEqualToString:@"choose"] || [verb isEqualToString:@"press"]) {
        // On the Voice model card, scrolled to before: a segment chosen or a button pressed the way a tap does.
        BOOL choose = [verb isEqualToString:@"choose"];
        NSString *title = [value stringByReplacingOccurrencesOfString:@"_" withString:@" "];
        NSMutableArray *found = [NSMutableArray array];
        findViews([table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:2]], choose ? UISegmentedControl.class : UIButton.class, found);
        for (UIControl *control in found) {
            if (choose) {
                ((UISegmentedControl *)control).selectedSegmentIndex = value.integerValue;
                [control sendActionsForControlEvents:UIControlEventValueChanged];
                continue;
            }
            UIButton *button = (UIButton *)control;
            NSString *shown = (button.configuration.attributedTitle ?: [button attributedTitleForState:UIControlStateNormal]).string;
            if (![shown isEqualToString:title]) continue;
            [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        }
        NSLog(@"[harness] %@: %lu controls", action, (unsigned long)found.count);
    } else if ([verb isEqualToString:@"scroll"]) {
        // The Voice model section's header at the top of what shows.
        // Under the pinned card; at the accessibility sizes the card scrolls away with the rows.
        CGFloat lead = SGAccessibilityTextSize() ? 0 : table.tableHeaderView.bounds.size.height;
        CGFloat y = [table rectForSection:1].origin.y - table.adjustedContentInset.top - lead;
        [table setContentOffset:CGPointMake(0, y + value.doubleValue) animated:NO];
        NSLog(@"[harness] section %@ inset %.0f lead %.0f, scrolled to %.0f", NSStringFromCGRect([table rectForSection:1]), table.adjustedContentInset.top, lead, y);
    } else if ([verb isEqualToString:@"move"]) {
        // move=<SGStagePlace>.<degrees>.<tenths of a meter>: a part placed as VoiceOver's steps place it.
        NSArray<NSString *> *to = [value componentsSeparatedByString:@"."];
        NSMutableArray<SGStageView *> *stages = [NSMutableArray array];
        findViews(self.window, SGStageView.class, stages);
        SGSetStageSpot(to[0].intValue, (SGStageSpot){to[1].floatValue, to[2].floatValue / 10});
        [stages.firstObject placeMarksAnimated:YES];
    } else if ([verb isEqualToString:@"hold"]) {
        // hold=<SGStagePlace>.<degrees>.<tenths of a meter>: a part in the hand there, not let go.
        NSArray<NSString *> *to = [value componentsSeparatedByString:@"."];
        NSMutableArray<SGStageView *> *stages = [NSMutableArray array];
        findViews(self.window, SGStageView.class, stages);
        [stages.firstObject holdPart:to[0].intValue at:(SGStageSpot){to[1].floatValue, to[2].floatValue / 10}];
    } else if ([verb isEqualToString:@"venue"]) {
        SGSetInt(SGKeyStageVenue, value.integerValue);
        NSMutableArray<SGStageView *> *stages = [NSMutableArray array];
        findViews(self.window, SGStageView.class, stages);
        [stages.firstObject refresh];
    } else if ([verb isEqualToString:@"lowpower"]) {
        // lowpower=<0 or 1>: Low Power Mode, which the simulator has no switch for, announced off the main thread as iOS does.
        BOOL low = value.boolValue;
        class_replaceMethod(object_getClass(NSProcessInfo.processInfo), @selector(isLowPowerModeEnabled),
                            imp_implementationWithBlock(^BOOL(NSProcessInfo *info) { return low; }), "B@:");
        NSLog(@"[harness] %@ says Low Power Mode is %@", object_getClass(NSProcessInfo.processInfo), NSProcessInfo.processInfo.lowPowerModeEnabled ? @"on" : @"off");
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
        });
    } else if ([verb isEqualToString:@"spatial"]) {
        sg_spatialize = value.boolValue;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:AVAudioSessionSpatialPlaybackCapabilitiesChangedNotification object:nil];
        });
    } else if ([verb isEqualToString:@"reads"]) {
        // How often the lights read the loudness since the last time this was asked.
        static double last;
        double now = CACurrentMediaTime();
        NSLog(@"[harness] loudness read %lu times in %.1f s", (unsigned long)sg_loudnessReads, last ? now - last : 0);
        last = now;
        sg_loudnessReads = 0;
    } else if ([verb isEqualToString:@"voiceover"]) {
        // Each part as VoiceOver reads it, then moved by every means VoiceOver has.
        NSMutableArray<UIView *> *marks = [NSMutableArray array];
        findViews(self.window, NSClassFromString(@"SGStageMark"), marks);
        for (UIView *mark in marks) {
            if (mark.hidden) continue;
            NSMutableArray *said = [NSMutableArray arrayWithObject:mark.accessibilityValue];
            [mark accessibilityIncrement];
            [said addObject:mark.accessibilityValue];
            [mark accessibilityDecrement];
            [mark accessibilityDecrement];
            [said addObject:mark.accessibilityValue];
            for (UIAccessibilityCustomAction *each in mark.accessibilityCustomActions) {
                if ([each.name isEqual:[[mark valueForKey:@"mute"] accessibilityLabel]] || [each.name isEqual:[[mark valueForKey:@"solo"] accessibilityLabel]]) continue;
                each.actionHandler(each);
                [said addObject:[NSString stringWithFormat:@"%@: %@", each.name, mark.accessibilityValue]];
            }
            checkMixActions(mark);
            NSLog(@"[harness] %@ (%@): %@", mark.accessibilityLabel, mark.accessibilityTraits & UIAccessibilityTraitAdjustable ? @"adjustable" : @"not adjustable", [said componentsJoinedByString:@" | "]);
        }
    } else if ([verb isEqualToString:@"loud"]) {
        sg_loud = value.doubleValue / 100;
        sg_solo = -1;
    } else if ([verb isEqualToString:@"solo"]) {
        sg_loud = 1;
        sg_solo = value.intValue;
    } else if ([verb isEqualToString:@"names"]) {
        // Each name left out or drawn over another part or name; and white's contrast on the brightest point under each, by WCAG,
        // with the floor's gray in the middle of its light.
        NSMutableArray<UIView *> *marks = [NSMutableArray array];
        findViews(self.window, NSClassFromString(@"SGStageMark"), marks);
        UIView *stage = marks.firstObject.superview;
        [marks filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(UIView *mark, NSDictionary *b) { return !mark.hidden; }]];
        NSArray<UILabel *> *names = [marks valueForKey:@"name"];
        // The light alone: the drawings' own white lines hidden.
        for (UIView *mark in marks) mark.layer.opacity = 0;
        for (UILabel *name in names) name.hidden = YES;
        size_t w = (size_t)stage.bounds.size.width, h = (size_t)stage.bounds.size.height;
        NSMutableData *pixels = [NSMutableData dataWithLength:w * h * 4];
        uint8_t *p = pixels.mutableBytes;
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef context = CGBitmapContextCreate(p, w, h, 8, w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGContextTranslateCTM(context, 0, h);
        CGContextScaleCTM(context, 1, -1);
        UIGraphicsPushContext(context);
        [stage drawViewHierarchyInRect:stage.bounds afterScreenUpdates:YES];
        UIGraphicsPopContext();
        CGContextRelease(context);
        CGColorSpaceRelease(space);
        NSMutableArray *said = [NSMutableArray array];
        for (NSUInteger i = 0; i < marks.count; i++) {
            UILabel *name = names[i];
            name.hidden = NO;
            marks[i].layer.opacity = 1;
            double most = 0;
            for (int y = (int)CGRectGetMinY(name.frame); y < CGRectGetMaxY(name.frame); y++) for (int x = (int)CGRectGetMinX(name.frame); x < CGRectGetMaxX(name.frame); x++)
                if (x >= 0 && y >= 0 && x < (int)w && y < (int)h) most = fmax(most, linear(p[(y * w + x) * 4] / 255.0));
            CGPoint at = marks[i].center;
            NSMutableString *line = [NSMutableString stringWithFormat:@"%@ %.1f:1 floor %d", name.text, 1.05 / (most + 0.05), p[((size_t)at.y * w + (size_t)at.x) * 4]];
            if (name.alpha < 1) [line appendString:@" NAME MISSING"];
            for (NSUInteger j = 0; j < marks.count; j++) if (j != i && names[j].alpha > 0 && CGRectIntersectsRect(name.frame, names[j].frame)) [line appendFormat:@" OVER %@", names[j].text];
            [said addObject:line];
        }
        NSLog(@"[harness] names, %.0f pt, venue %ld: %@", self.window.bounds.size.width, (long)SGStageVenueNow(), [said componentsJoinedByString:@" | "]);
    } else if ([verb isEqualToString:@"picture"]) {
        // The window into <value>.png in Documents: for one wider than the screen (width=768).
        UIView *root = self.window;
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
        format.scale = 2;
        UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:root.bounds.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [root drawViewHierarchyInRect:root.bounds afterScreenUpdates:NO];
        }];
        NSString *path = [NSHomeDirectory() stringByAppendingFormat:@"/Documents/%@.png", value];
        [UIImagePNGRepresentation(image) writeToFile:path atomically:YES];
    } else if ([verb isEqualToString:@"lines"]) {
        NSMutableArray<UIView *> *cards = [NSMutableArray array];
        findViews(self.window, NSClassFromString(@"SGSingCard"), cards);
        if (!cards.count) return;
        LinesProbe *probe = [LinesProbe new];
        probe.card = cards.firstObject;
        CADisplayLink *link = [CADisplayLink displayLinkWithTarget:probe selector:@selector(tick:)];
        [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [link invalidate];
            [probe report];
        });
    } else if ([verb isEqualToString:@"pop"]) {
        [self.nav popViewControllerAnimated:YES];
    } else if ([verb isEqualToString:@"m9panel"]) {
        // Exercise Saved Karaoke subpage + SGRPlayerSingStagePanelView at portrait (390x460) and compact landscape (340x185).
        NSURL *tmpCache = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
        SGSingCacheUse(tmpCache, 500LL * 1000 * 1000);
        SGSingCacheOpenWithMetadata(@"spotify:track:m9ui", @"UI Track", @"UI Artist", @"m9model", @"Instruments", 3, nil, YES, YES, ^(SGSingSong *song) {
            static uint8_t p[16 * kSGSingPrintBytes], m[16 * kSGSingMaskBands * 2 * 3];
            [song addFrames:16 from:0 to:[song addSegmentAt:0] prints:p masks:m];
            [song flush];
            SGSingCacheWait();
            HARNESS_CHECK(SGSingCacheEntries().count == 1);

            // 1. Saved Karaoke subpage (live self.nav Karaoke page -> Saved Karaoke row).
            UITableView *singTable = ((UITableViewController *)self.nav.topViewController).tableView;
            NSIndexPath *target = nil;
            for (NSInteger section = 0; section < singTable.numberOfSections; section++) {
                for (NSInteger row = 0; row < [singTable numberOfRowsInSection:section]; row++) {
                    NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:section];
                    UITableViewCell *cell = [singTable.dataSource tableView:singTable cellForRowAtIndexPath:path];
                    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
                    findViews(cell.contentView, UILabel.class, labels);
                    for (UILabel *label in labels) {
                        if ([label.text isEqualToString:SGL(@"settings.karaoke.saved.title", @"Saved Karaoke")]) target = path;
                    }
                }
            }
            HARNESS_CHECK(target);
            [singTable.delegate tableView:singTable didSelectRowAtIndexPath:target];
            HarnessWhen(@"Saved Karaoke sheet", ^BOOL {
                return self.nav.presentedViewController.view.window && !self.nav.presentedViewController.isBeingPresented;
            }, ^{
                UINavigationController *sheet = (id)self.nav.presentedViewController;
                HARNESS_CHECK([sheet isKindOfClass:UINavigationController.class]);
                UIViewController *savedVC = sheet.topViewController;
                [savedVC.view layoutIfNeeded];
                UITableView *savedTable = ((UITableViewController *)savedVC).tableView;
                HARNESS_CHECK(savedTable.numberOfSections == 3 && [savedTable numberOfRowsInSection:0] == 3 && [savedTable numberOfRowsInSection:1] == 1);
                [self.nav dismissViewControllerAnimated:NO completion:^{
                    HARNESS_CHECK(!self.nav.presentedViewController);

                    // 2. SGRPlayerSingStagePanelView at portrait (390x460) and compact landscape (340x185).
                sg_stageShownCount = 0;
                SGSetSingOn(YES);
                SGSetStageOn(YES);
                for (int modelMode = 0; modelMode < 2; modelMode++) {
                    SGSetSingChosenModel(modelMode == 0 ? SGSingModelStems : SGSingModelFull);
                    CGSize sizes[2] = {CGSizeMake(390, 460), CGSizeMake(340, 185)};
                    for (int sz = 0; sz < 2; sz++) {
                        UIViewController *vc = [[NSClassFromString(@"SGRSingStageController") alloc] init];
                        vc.view.frame = (CGRect){CGPointZero, sizes[sz]};
                        [self.window addSubview:vc.view];
                        [vc viewWillAppear:NO];
                        [vc.view layoutIfNeeded];
                        SGRPlayerSingStagePanelView *panel = [vc valueForKey:@"panel"];
                        UIScrollView *mixerScroll = [panel valueForKey:@"mixerScroll"];
                        NSArray<UIView *> *strips = [panel valueForKey:@"strips"];
                        UIView *banner = [panel valueForKey:@"voiceOnlyBanner"];
                        UIButton *mixerReset = [panel valueForKey:@"mixerReset"];
                        HARNESS_CHECK(mixerReset && mixerReset.frame.size.width > 0 && mixerReset.frame.size.height > 0);
                        CGRect resetInPanel = [mixerReset convertRect:mixerReset.bounds toView:panel];
                        HARNESS_CHECK(CGRectContainsRect(CGRectInset(panel.bounds, -1, -1), resetInPanel));
                        HARNESS_CHECK(mixerScroll.contentSize.height >= mixerScroll.bounds.size.height - 1);
                        CGRect scrollContent = CGRectMake(-1, -1, mixerScroll.contentSize.width + 2, mixerScroll.contentSize.height + 2);
                        UIButton *guitarMute = nil, *pianoSolo = nil, *vocalsMute = nil, *vocalsSolo = nil;
                        for (UIView *strip in strips) {
                            if (strip.hidden) continue;
                            HARNESS_CHECK(CGRectGetMaxY(strip.frame) <= mixerScroll.contentSize.height + 1);
                            if (!banner.hidden) HARNESS_CHECK(!CGRectIntersectsRect(strip.frame, banner.frame));
                            UIButton *muteBtn = [strip valueForKey:@"muteButton"];
                            UIButton *soloBtn = [strip valueForKey:@"soloButton"];
                            if (!muteBtn.hidden && !soloBtn.hidden) {
                                HARNESS_CHECK(muteBtn.frame.size.width > 0 && muteBtn.frame.size.height > 0);
                                HARNESS_CHECK(soloBtn.frame.size.width > 0 && soloBtn.frame.size.height > 0);
                                HARNESS_CHECK(!CGRectIntersectsRect(muteBtn.frame, soloBtn.frame));
                                HARNESS_CHECK(CGRectContainsRect(CGRectInset(strip.bounds, -1, -1), muteBtn.frame));
                                HARNESS_CHECK(CGRectContainsRect(CGRectInset(strip.bounds, -1, -1), soloBtn.frame));
                                HARNESS_CHECK(CGRectContainsRect(scrollContent, [muteBtn convertRect:muteBtn.bounds toView:mixerScroll]));
                                HARNESS_CHECK(CGRectContainsRect(scrollContent, [soloBtn convertRect:soloBtn.bounds toView:mixerScroll]));
                                SGSingStem stem = (SGSingStem)[[strip valueForKey:@"stem"] integerValue];
                                if (stem == SGSingStemGuitar) guitarMute = muteBtn;
                                if (stem == SGSingStemPiano) pianoSolo = soloBtn;
                                if (stem == SGSingStemVocals) { vocalsMute = muteBtn; vocalsSolo = soloBtn; }
                            }
                        }
                        // Exercise actual Mute, Solo, and Reset UIButton controls on SGRPlayerSingStagePanelView.
                        if (modelMode == 0) {
                            HARNESS_CHECK(guitarMute && pianoSolo);
                            [guitarMute sendActionsForControlEvents:UIControlEventTouchUpInside];
                            HARNESS_CHECK(SGSingStemMuted(SGSingStemGuitar));
                            [pianoSolo sendActionsForControlEvents:UIControlEventTouchUpInside];
                            HARNESS_CHECK(SGSingSoloStem() == SGSingStemPiano);
                            [mixerReset sendActionsForControlEvents:UIControlEventTouchUpInside];
                            HARNESS_CHECK(!SGSingStemMuted(SGSingStemGuitar) && SGSingSoloStem() == -1);
                        } else {
                            HARNESS_CHECK(vocalsMute && vocalsSolo);
                            [vocalsMute sendActionsForControlEvents:UIControlEventTouchUpInside];
                            HARNESS_CHECK(SGSingStemMuted(SGSingStemVocals));
                            [vocalsSolo sendActionsForControlEvents:UIControlEventTouchUpInside];
                            HARNESS_CHECK(SGSingSoloStem() == SGSingStemVocals);
                            [mixerReset sendActionsForControlEvents:UIControlEventTouchUpInside];
                            HARNESS_CHECK(!SGSingStemMuted(SGSingStemVocals) && SGSingSoloStem() == -1);
                        }

                        // Stage tab + SGStageShown balance across tab switch, cancelled dismissal, and final teardown.
                        panel.selectedTab = 1;
                        [vc.view layoutIfNeeded];
                        HARNESS_CHECK(sg_stageShownCount == 1);
                        SGStageView *stage = [panel valueForKey:@"stageView"];
                        checkMixBar(stage, modelMode ? 2 : 4);
                        UISlider *level = [panel valueForKey:@"levelSlider"];
                        level.value = 150;
                        [level sendActionsForControlEvents:UIControlEventValueChanged];
                        HARNESS_CHECK(SGStageGainOf(SGStageVoice) == 1.5f);
                        UIButton *save = [panel valueForKey:@"savePreset"];
                        HARNESS_CHECK(save.enabled && save.menu.children.count == 3);
                        [save sendAction:(UIAction *)save.menu.children[2]];
                        HARNESS_CHECK(SGStageHasPreset(2));
                        SGSetStageGain(SGStageVoice, 1);
                        [panel layoutIfNeeded];
                        UIScrollView *scroll = [panel valueForKey:@"stageScroll"];
                        UIScrollView *chips = [panel valueForKey:@"presetChips"];
                        UIView *content = [panel valueForKey:@"stageContent"];
                        HARNESS_CHECK(scroll.contentSize.height > scroll.bounds.size.height && !chips.hidden);
                        for (UIView *control in @[stage.superview, level, save, chips]) {
                            HARNESS_CHECK(!CGRectIsEmpty(control.frame) && CGRectContainsRect(content.bounds, control.frame));
                            for (UIView *other in content.subviews) if (other != control && !other.hidden)
                                HARNESS_CHECK(!CGRectIntersectsRect(other.frame, control.frame));
                        }
                        [scroll scrollRectToVisible:chips.frame animated:NO];
                        UIButton *chip = [[chips valueForKey:@"buttons"] firstObject];
                        HARNESS_CHECK(chip && CGRectContainsRect(scroll.bounds, [chip convertRect:chip.bounds toView:scroll]));
                        [chip sendActionsForControlEvents:UIControlEventTouchUpInside];
                        HARNESS_CHECK(SGStageActivePreset() == 2 && level.value == 150);
                        UIMenu *deletions = (UIMenu *)save.menu.children.lastObject;
                        HARNESS_CHECK([deletions isKindOfClass:UIMenu.class] && [deletions.title isEqual:SGL(@"common.delete", @"Delete")]);
                        HARNESS_CHECK(deletions.children.count == 1);
                        UIAction *remove = (UIAction *)deletions.children.firstObject;
                        HARNESS_CHECK([remove.title isEqual:SGStagePresetName(2)] && (remove.attributes & UIMenuElementAttributesDestructive));
                        [save sendAction:remove];
                        HARNESS_CHECK(!SGStageHasPreset(2) && SGStageActivePreset() == -1 && chips.hidden && save.menu.children.count == 3);
                        SGStageResetAll();
                        SGApplyStageSeat(SGStageSeatFrontRow);
                        HARNESS_CHECK(SGStageSeatNow() == SGStageSeatFrontRow && SGStageVenueNow() == SGStageVenueClub);
                        // Cancelled dismissal: teardown then viewWillAppear must restore sg_stageShownCount to 1.
                        [panel teardown];
                        HARNESS_CHECK(sg_stageShownCount == 0);
                        [vc viewWillAppear:NO];
                        HARNESS_CHECK(sg_stageShownCount == 1);
                        // Switching back to Mixer tab balances to 0.
                        panel.selectedTab = 0;
                        HARNESS_CHECK(sg_stageShownCount == 0);
                        [vc.view removeFromSuperview];
                        HARNESS_CHECK(sg_stageShownCount == 0);
                    }
                }
                [NSFileManager.defaultManager removeItemAtURL:tmpCache error:nil];
                puts("PASS m9panel: Saved Karaoke subpage + Mixer/Stage panel portrait & compact landscape + SGStageShown balance");
                fflush(stdout);
                exit(0);
                }];
            });
        });
    } else if ([verb isEqualToString:@"dump"]) {
        UIView *header = table.tableHeaderView;
        NSLog(@"[harness] header %@ %.0fx%.0f; VoiceOver reads \"%@\", \"%@\"", NSStringFromClass(header.class), header.bounds.size.width,
              header.bounds.size.height, header.accessibilityLabel, header.accessibilityValue);
        for (NSInteger section = 0; section < table.numberOfSections; section++) {
            NSMutableArray<NSString *> *rows = [NSMutableArray array];
            for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
                UITableViewCell *cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
                NSMutableArray<UILabel *> *labels = [NSMutableArray array];
                findViews(cell.contentView, UILabel.class, labels);
                NSMutableArray<NSString *> *texts = [NSMutableArray array];
                for (UILabel *label in labels) if (label.text.length) [texts addObject:label.text];
                [rows addObject:[texts componentsJoinedByString:@" / "]];
            }
            NSLog(@"[harness] section %ld: %@", (long)section, [rows componentsJoinedByString:@", "]);
        }
    }
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        // The redesign's look: black, the redesign's own accent.
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyRedesign];
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
    }
}
