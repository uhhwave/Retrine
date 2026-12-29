// -translationCheck 1: the lyrics menu's translations, driven through the real SGRKaraokeView's menu items with two
// views on one song (the player's and the full screen page's), against stubs.m's saved translations and job tokens.
// Prints PASS and FAIL lines and quits with the number of failures. Alerts are caught, never shown.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "Core/SGViewTree.h"
#import "../harness-wait.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Redesigned/Player/PlayerElements.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Lyrics/LyricsText.h"
#import "Redesigned/Kit/SGRDownload.h"
#if __has_include("Redesigned/Lyrics/AutoTranslation.h")
#import "Redesigned/Lyrics/AutoTranslation.h"
#define SG_HARNESS_AUTO_TRANSLATION 1
#endif
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "lyrics-player-events.inc"
#if TARGET_OS_MACCATALYST
#import "Settings/SGModPage.h"
#import "lyrics-style.inc"
#endif

extern NSMutableDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *SGHarnessSavedTranslations;
extern void (^SGHarnessGoogle)(NSArray<SGKaraokeLine *> *lines, void (^done)(NSArray<NSString *> *translations, NSString *error));
void SGHarnessDeleteAllTranslations(void);
NSUInteger SGHarnessTranslationJobs(void);
void SGKaraokeKeepLines(NSString *trackID, NSArray<SGKaraokeLine *> *lines);

typedef void (^SGHarnessDone)(NSArray<NSString *> *, NSString *);
static int sg_failed;
static UIAlertController *sg_alert;
static UIViewController *sg_sheet;
static SGHarnessDone sg_held;

static void check(BOOL ok, NSString *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
    if (!ok) sg_failed++;
}

// Spotify's AddToButton owner exposes its Swift enum as one byte.
@interface HarnessAddToButton : NSObject {
@public
    uint8_t currentStatus;
}
- (void)performAction;
@end
@implementation HarnessAddToButton
- (void)performAction {}
@end

static void addToLookupChecks(void) {
    HarnessAddToButton *saved = [HarnessAddToButton new], *unsaved = [HarnessAddToButton new];
    saved->currentStatus = 1;
    UIButton *root = [UIButton new], *nested = [UIButton new], *sibling = [UIButton new];
    UIView *branch = [UIView new];
    [root addTarget:unsaved action:@selector(performAction) forControlEvents:UIControlEventTouchUpInside];
    [nested addTarget:saved action:@selector(performAction) forControlEvents:UIControlEventTouchUpInside];
    [sibling addTarget:unsaved action:@selector(performAction) forControlEvents:UIControlEventTouchUpInside];
    root.accessibilityIdentifier = @"Components.UI.AddToButton";
    nested.accessibilityIdentifier = @"Components.UI.AddToButton.saved";
    sibling.accessibilityIdentifier = @"Components.UI.AddToButton";
    [root addSubview:branch];
    [branch addSubview:nested];
    [root addSubview:sibling];
    BOOL added = YES;
    check(SGRReadAddTo(root, &added) && !added, @"AddTo lookup includes the root before descendants");
    root.accessibilityIdentifier = nil;
    check(SGRReadAddTo(root, &added) && added, @"AddTo lookup takes the first depth-first prefix match");
    [branch removeFromSuperview];
    check(SGRReadAddTo(root, &added) && !added, @"AddTo lookup reads the current tree without a cached match");
    check(!SGRReadAddTo(nil, &added), @"AddTo lookup rejects a missing root");
}

static void caught(UIViewController *self, SEL _cmd, UIViewController *shown, BOOL animated, void (^completion)(void)) {
    if ([shown isKindOfClass:UIAlertController.class]) sg_alert = (UIAlertController *)shown;
    else sg_sheet = shown;
}

static SGKaraokeLine *sungLine(NSInteger start, NSString *text) {
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    NSInteger at = start;
    for (NSString *piece in [text componentsSeparatedByString:@" "]) {
        SGKaraokeWord *word = [SGKaraokeWord new];
        word.text = piece;
        word.start = at;
        word.end = at + 450;
        at += 500;
        [words addObject:word];
    }
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = words;
    line.start = start;
    line.end = at;
    return line;
}

static NSArray<UIMenuElement *> *everyItem(UIMenu *menu) {
    NSMutableArray<UIMenuElement *> *all = [NSMutableArray array];
    for (UIMenuElement *child in menu.children) {
        [all addObject:child];
        if ([child isKindOfClass:UIMenu.class]) [all addObjectsFromArray:everyItem((UIMenu *)child)];
    }
    return all;
}
static UIMenu *menuOf(SGRKaraokeView *view) { return ((UIButton *)[view valueForKey:@"extras"]).menu; }
static UIMenuElement *itemIn(UIMenu *menu, NSString *title) {
    for (UIMenuElement *item in everyItem(menu)) if ([item.title isEqualToString:title]) return item;
    return nil;
}
static UIMenuElement *item(SGRKaraokeView *view, NSString *title) { return itemIn(menuOf(view), title); }
// The translators offered at the menu's own level, outside Translate Again.
static BOOL offeredFlat(SGRKaraokeView *view, NSString *title) {
    for (UIMenuElement *group in menuOf(view).children) {
        if (![group isKindOfClass:UIMenu.class]) continue;
        for (UIMenuElement *child in ((UIMenu *)group).children) if ([child.title isEqualToString:title] && [child isKindOfClass:UIAction.class]) return YES;
    }
    return NO;
}
static BOOL tap(UIMenuElement *element) {
    if (![element isKindOfClass:UIAction.class]) return NO;
    UIAction *action = (UIAction *)element;
    void (^handler)(UIAction *) = [action valueForKey:@"handler"];
    if (!handler) return NO;
    handler(action);
    return YES;
}
static BOOL confirmRemoval(UIMenuElement *element) {
    sg_alert = nil;
    if (!tap(element)) return NO;
    HARNESS_AWAIT(sg_alert);
    UIAlertController *alert = sg_alert;
    sg_alert = nil;
    if (![alert.title isEqual:@"Remove This Translation?"]) return NO;
    for (UIAlertAction *action in alert.actions) {
        if (action.style != UIAlertActionStyleDestructive || ![action.title isEqual:@"Remove"] || !action.enabled) continue;
        void (^handler)(UIAlertAction *) = [action valueForKey:@"handler"];
        if (!handler) return NO;
        handler(action);
        return YES;
    }
    return NO;
}
static BOOL again(SGRKaraokeView *view, NSString *translator) {
    UIMenuElement *menu = item(view, @"Translate Again");
    return [menu isKindOfClass:UIMenu.class] && tap(itemIn((UIMenu *)menu, translator));
}
static BOOL spinning(SGRKaraokeView *view) { return ((UIButton *)[view valueForKey:@"extras"]).configuration.showsActivityIndicator; }
static BOOL shown(void) { return [NSUserDefaults.standardUserDefaults boolForKey:SGRKeyLyricsTranslation]; }
static NSString *translations(NSArray<SGKaraokeLine *> *lines) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) [out addObject:[NSString stringWithFormat:@"%@%@", line.translation ?: @"-", line.translationMade ? @"*" : @""]];
    return [out componentsJoinedByString:@" | "];
}
static NSArray<NSString *> *markAll(NSArray<SGKaraokeLine *> *lines, NSString *mark) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) [out addObject:[mark stringByAppendingString:SGKaraokeLineText(line)]];
    return out;
}
static void googleAnswers(NSString *mark) {
    SGHarnessGoogle = ^(NSArray<SGKaraokeLine *> *lines, SGHarnessDone done) { done(markAll(lines, mark), nil); };
}
static void googleHolds(void) {
    SGHarnessGoogle = ^(NSArray<SGKaraokeLine *> *lines, SGHarnessDone done) { sg_held = done; };
}

#ifdef SG_HARNESS_AUTO_TRANSLATION
#include "auto-check.inc"
#endif
#include "review-check.inc"
#include "wrap-check.inc"
#include "round-one-check.inc"
#include "model-budget-check.inc"
#include "reader-check.inc"
#ifdef SGRKeyLyricsStudy
#include "study-check.inc"
#endif
#include "timed-idle-check.inc"
#include "progressive-backing-check.inc"
#include "motion-check.inc"
#include "timing-check.inc"
#ifdef SG_HARNESS_LYRICS_TOOLS
#include "tools-check.inc"
#ifdef SGRKeyLyricsRhymes
#include "preview-check.inc"
#endif
#endif

static void readingClocks(void) {
    for (NSArray *row in @[@[@"안", @"녕", @"안녕", @"an nyeong"], @[@"日", @"本", @"日本", @"にほん"],
                           @[@"你", @"好", @"你好", @"니하오"], @[@"Hello", @"world", @"Hello world", @"헬로 월드"],
                           @[@"Привет", @"мир", @"Привет мир", @"privet mir"], @[@"오늘", @"하루", @"오늘 하루", @"oneul haru"],
                           @[@"夜", @"sky", @"夜 sky", @"よる sky"], @[@"Hi,", @"Bob!", @"Hi, Bob!", @"하이 밥!"]]) {
        NSString *xml = [NSString stringWithFormat:@"<tt><p begin='1' end='6'><span begin='1.2' end='1.6'>%@</span><span begin='4.8' end='5.2'>%@</span></p></tt>", row[0], row[1]];
        SGKaraokeLine *source = SGTTMLLines(xml).firstObject;
        SGKaraokeLine *reading = SGLyricsPronunciation(nil, row[3], source);
        BOOL ordered = reading.words.count >= 2;
        NSInteger cursor = 0;
        for (SGKaraokeWord *word in reading.words) {
            ordered &= word.start >= cursor && word.end > word.start && (word.end <= 1600 || word.start >= 4800);
            cursor = word.end;
        }
        check([SGKaraokeLineText(source) isEqual:row[2]] && [SGKaraokeLineText(reading) isEqual:row[3]] &&
            ordered && reading.timing == SGKaraokeTimingWords && reading.words.firstObject.start == 1200 &&
            reading.words.lastObject.end == 5200 && !SGLyricsPronunciation(nil, row[2], source),
            [@"reading follows source beats: " stringByAppendingString:row[2]]);
        if ([row[2] isEqual:@"夜 sky"]) {
            check(reading.words.count == 3 && [reading.words[0].text isEqual:@"よ"] && reading.words[0].end == 1400 &&
                [reading.words[1].text isEqual:@"る"] && reading.words[1].start == 1400 && reading.words[1].end == 1600 &&
                reading.words[1].joined && !reading.words[2].joined && [reading.words[2].text isEqual:@"sky"] &&
                reading.words[2].start == 4800 && reading.words[2].end == 5200, @"reading groups stay inside their word clocks");
        }
    }
    SGKaraokeLine *source = SGTTMLLines(@"<tt><p><span begin='1' end='2'>wan</span><span begin='2' end='3'>ted</span> <span begin='4' end='5'>now</span></p></tt>").firstObject;
    SGKaraokeLine *reading = SGLyricsPronunciation(nil, @"원해", source);
    check([SGKaraokeLineText(source) isEqual:@"wanted now"] && reading.words[1].joined &&
        reading.words[1].start == 2000 && reading.words[1].end == 5000, @"fewer reading units cover whole beats");
    SGKaraokeLine *old = SGKaraokeEstimatedLines(@[@0], @[@"Wanted now!"]).firstObject;
    old.pronunciation = SGLyricsPronunciation(nil, @"원 티드 나우", old);
    old.note = @"context";
    old.voice = @"chorus"; old.voiceIndex = 3; old.groupNumber = 1; old.align = SGKaraokeAlignTrailing;
    SGKaraokeLine *merged = SGLyricsMergeTiming(@[old], @[source]).firstObject;
    check([merged.voice isEqual:@"chorus"] && merged.voiceIndex == 3 && merged.groupNumber == 1 &&
          merged.align == SGKaraokeAlignTrailing, @"untagged timing upgrade preserves the whole singer identity");
    check([SGKaraokeLineText(merged) isEqual:@"Wanted now!"] && [merged.note isEqual:@"context"] &&
        !merged.pronunciationMade && merged.pronunciation.words.lastObject.end == 5000 &&
        old.pronunciation.timing == SGKaraokeTimingLine, @"normalized timing upgrade keeps spelling and provider reading");
    NSArray<SGKaraokeLine *> *lines = SGKaraokeEstimatedLines(@[@1000, @(-2), @5000], @[@"One", @"Two", @"Three"]);
    check(lines.count == 3 && lines[1].start == 3000 && !SGKaraokeEstimatedLines(@[@(-1), @(-2), @300], @[@"A", @"B", @"C"]),
        @"isolated clock repaired but corrupt track rejected");
    lines = SGTTMLLines(@"<tt><p><span begin='1' end='1.55'>Oh</span> <span begin='1.5' end='2'>no</span></p>"
        "<p><span begin='3' end='3.2'>Ba</span><span begin='3.2' end='4'>by</span></p>"
        "<p><span begin='5' end='5.4'>사랑</span><span begin='5.4' end='6'>해</span></p></tt>");
    check(lines.count == 3 && [SGKaraokeLineText(lines[1]) isEqual:@"Baby"] && lines[1].words[1].joined &&
        [SGKaraokeLineText(lines[2]) isEqual:@"사랑해"] && lines[2].words[1].joined, @"adjacent Latin and Hangul spans stay joined");
    check(lines.count == 3 && lines[0].words[0].end == 1500 && lines[0].words[1].start == 1500 &&
        lines[0].end == 2000 && !SGTTMLLines(@"<tt><p><span begin='1' end='2'>A</span> "
            "<span begin='1.5' end='2.5'>B</span> <span begin='2' end='3'>C</span></p></tt>"),
        @"short overlap is repaired without licensing adjacent invalid beats");
    NSArray<SGKaraokeLine *> *annotated = SGKaraokeEstimatedLines(@[@1000, @3000, @5000], @[@"Oh no", @"Baby", @"사랑해"]);
    for (SGKaraokeLine *line in annotated) {
        line.translation = @"translation";
        line.translationLanguage = @"en";
        line.translationMade = YES;
        line.note = @"note";
        line.pronunciation = SGLyricsPronunciation(nil, @"a b", line);
        line.pronunciationMade = YES;
    }
    NSArray<SGKaraokeLine *> *mixed = @[lines[0], lines[1], SGKaraokeEstimatedLines(@[@5000], @[@"사랑해"]).firstObject];
    NSArray<SGKaraokeLine *> *upgraded = SGLyricsMergeTiming(annotated, mixed);
    BOOL kept = upgraded.count == 3;
    for (NSUInteger i = 0; i < upgraded.count; i++) {
        SGKaraokeLine *line = upgraded[i];
        kept &= [line.translation isEqual:@"translation"] && [line.translationLanguage isEqual:@"en"] && line.translationMade &&
            [line.note isEqual:@"note"] && line.pronunciationMade && [SGKaraokeLineText(line.pronunciation) isEqual:@"a b"] &&
            annotated[i].timing == SGKaraokeTimingLine && annotated[i].pronunciation.timing == SGKaraokeTimingLine &&
            line != annotated[i] && ![mixed[i] translation];
    }
    check(kept && upgraded[0].pronunciation.words[1].start == 1500 && upgraded[1].pronunciation.words[1].start == 3200 &&
        upgraded[2].pronunciation.timing == SGKaraokeTimingLine, @"mixed timing keeps annotations without mutating either snapshot");
    SGKaraokeLine *native = [lines[0] copy];
    native.pronunciation = SGTTMLLines(@"<tt><p><span begin='1.1' end='1.9'>native</span></p></tt>").firstObject;
    SGKaraokeLine *winner = SGLyricsMergeTiming(@[annotated[0]], @[native]).firstObject;
    check(!winner.pronunciationMade && [SGKaraokeLineText(winner.pronunciation) isEqual:@"native"] &&
        winner.pronunciation.words.firstObject.start == 1100, @"native word-timed reading wins over AI");

    check(SGKaraokeVideoKeepsTimes(120000, 122000) && !SGKaraokeVideoKeepsTimes(122001, 120000) &&
          !SGKaraokeVideoKeepsTimes(0, 0), @"only known video cuts within two seconds keep the recording clock");
    SGKaraokeLine *recording = sungLine(3000, @"filled words");
    recording.sourceWords = sungLine(3000, @"****** words").words;
    recording.filledWords = recording.words;
    recording.backing = sungLine(3500, @"echo");
    recording.translation = @"Test";
    recording.translationMade = YES;
    NSArray<SGKaraokeLine *> *untimed = SGKaraokeLinesUntimed(@[recording, sungLine(4000, @"♪")]);
    SGKaraokeLine *video = untimed.firstObject;
    check(untimed.count == 1 && video.timing == SGKaraokeTimingNone && !video.start && !video.words.lastObject.end &&
          video.backing.timing == SGKaraokeTimingNone && !video.backing.start &&
          [SGKaraokeLineText(video) isEqual:@"filled words"] && [SGKaraokeSourceText(video) isEqual:@"****** words"] &&
          [video.translation isEqual:@"Test"] && video.translationMade && recording.words.firstObject.start == 3000,
          @"a different video cut keeps text variants and annotations without borrowing or changing the recording clocks");
}

static void finishTranslationCheck(void) {
    printf("%d failed\n", sg_failed);
    exit(sg_failed);
}

void SGHarnessRunTranslationCheck(UIWindow *window) {
#if defined(SG_HARNESS_LYRICS_TOOLS) && defined(SGRKeyLyricsRhymes)
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"previewOnly"]) {
        previewChecks(window);
        exit(sg_failed);
    }
#endif
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"progressiveBackingOnly"]) {
        [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
            progressiveBackingChecks(window);
            finishTranslationCheck();
        }];
        return;
    }
    if (getenv("SG_LYRICS_TIMED_IDLE_ONLY")) {
        [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
            timedIdleChecks(window);
            finishTranslationCheck();
        }];
        return;
    }
    modelBudgetChecks();
    if (getenv("SG_LYRICS_MODEL_BUDGET_ONLY")) {
        finishTranslationCheck();
    }
    if (getenv("SG_LYRICS_ROUND_ONE_ONLY")) {
        [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:NO block:^(NSTimer *timer) {
            roundOneChecks(window);
            finishTranslationCheck();
        }];
        return;
    }
    if (getenv("SG_LYRICS_WRAP_ONLY")) {
        wrapChecks();
        finishTranslationCheck();
    }
    readingClocks();
#if TARGET_OS_MACCATALYST
    check(appleMusicMarks(styleSliders()), @"Adjust style marks the 30 pt Apple Music preset on every slider");
#endif
    addToLookupChecks();
    if (getenv("SG_LYRICS_REVIEW_ONLY")) {
        [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:NO block:^(NSTimer *timer) {
            reviewChecks(window);
            finishTranslationCheck();
        }];
        return;
    }
    NSUserDefaults *args = NSUserDefaults.standardUserDefaults;
    NSDictionary *domain = [args volatileDomainForName:NSArgumentDomain];
    NSMutableDictionary *fixture = [domain mutableCopy];
    fixture[SGRKeyLyricsLineCorrections] = @{@"pre-fold": @{@"1000|\u2F3Cと手 ****|1": @"心の手"}};
    [args setVolatileDomain:fixture forName:NSArgumentDomain];
    SGRKaraokeView *corrected = [[SGRKaraokeView alloc] initWithFrame:CGRectZero];
    [corrected setValue:@"pre-fold" forKey:@"track"];
    SGKaraokeLine *green = sungLine(1000, @"心と手 green"), *blue = sungLine(1000, @"心と手 blue");
    green.sourceWords = blue.sourceWords = sungLine(1000, @"\u2F3Cと手 ****").words;
    green.filledWords = green.words;
    blue.filledWords = blue.words;
    [corrected setValue:@[green, blue] forKey:@"lines"];
    NSArray<SGKaraokeLine *> *shownLines = [corrected valueForKey:@"shownLines"];
    check([SGKaraokeLineText(shownLines.firstObject) isEqual:@"心と手 green"] &&
          [SGKaraokeLineText(shownLines.lastObject) isEqual:@"心の手"],
          @"a saved radical-key correction still targets the right filled repeat");
    SGKaraokeLine *unfilled = sungLine(1000, @"\u2F3Cと手 ****");
    [corrected setValue:@[unfilled, [unfilled copy]] forKey:@"lines"];
    shownLines = [corrected valueForKey:@"shownLines"];
    check([SGKaraokeLineText(shownLines.firstObject) isEqual:@"心と手 ****"] &&
          [SGKaraokeLineText(shownLines.lastObject) isEqual:@"心の手"],
          @"the same correction survives switching off the fill");
    [args setVolatileDomain:domain forName:NSArgumentDomain];
    for (NSString *key in @[@"translateTo", SGRKeyLyricsTranslation]) [args removeObjectForKey:key];
#ifdef SG_HARNESS_AUTO_TRANSLATION
    [args removeObjectForKey:SGRKeyLyricsAutoTranslation];
    [args removeObjectForKey:SGRKeyLyricsAutoTranslationOrder];
#endif
#ifdef SGRKeyLyricsStudy
    studyChecks(window);
#endif
    [args setBool:YES forKey:@"gemini"];
    [args setDouble:0 forKey:@"geminiDelay"];
    [args setBool:YES forKey:SGKeyLyricsGoogleTranslate];
    [args setBool:YES forKey:SGKeyLyricsTranslateEverySong];
    method_setImplementation(class_getInstanceMethod(UIViewController.class, @selector(presentViewController:animated:completion:)), (IMP)caught);

    SGKaraokeLine *source = sungLine(1000, @"uno dos");
    source.translation = @"one two";
    NSArray<SGKaraokeLine *> *lines = @[source, sungLine(4000, @"tres cuatro"), sungLine(7000, @"cinco seis"), sungLine(10000, @"siete ocho")];
    SGKaraokeKeepLines(@"harness", lines);

    UIViewController *root = [UIViewController new];
    window.rootViewController = root;
    [window makeKeyAndVisible];
    HARNESS_AWAIT(window.windowScene && SGViewForegroundActive(root.view));
    CGRect bounds = root.view.bounds;
    SGRKaraokeView *player = [[SGRKaraokeView alloc] initWithFrame:CGRectMake(0, 0, bounds.size.width, bounds.size.height / 2)];
    SGRKaraokeView *page = [[SGRKaraokeView alloc] initWithFrame:CGRectMake(0, bounds.size.height / 2, bounds.size.width, bounds.size.height / 2)];
    __block BOOL rotated = NO;
    UIAction *rotateAction = [UIAction actionWithHandler:^(UIAction *action) { rotated = YES; }];
    player.sizePlace = SGRLyricsPlacePlayer;
    [player addRotationAction:rotateAction];
    page.sizePlace = SGRLyricsPlaceFullScreen;
    [page addRotationAction:rotateAction];
    check(![page valueForKey:@"rotate"], @"fullscreen lyrics do not offer portrait rotation");
    for (SGRKaraokeView *view in @[player, page]) {
        // Each real lyrics host owns its siblings' opacity. Let both views reach their on-screen state.
        UIView *host = [[UIView alloc] initWithFrame:view.frame];
        [root.view addSubview:host];
        view.frame = host.bounds;
        [host addSubview:view];
        autoTick(view);
    }
    check(extrasWait(^BOOL { return !player.hidden && !page.hidden; }), @"both manual translation menus are on screen");
    UIButton *rotate = [player valueForKey:@"rotate"];
    UIView *rotateBox = rotate.superview;
    CGRect originalFrame = player.frame;
    player.frame = CGRectMake(0, 0, 320, 375);
    player.traitOverrides.displayScale = 2;
    for (NSNumber *rtl in @[@NO, @YES]) {
        player.semanticContentAttribute = rtl.boolValue ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        [player setNeedsLayout];
        [player layoutIfNeeded];
        UIView *note = [player valueForKey:@"statusBox"];
        check(rotate.window && rotate.currentImage, @"portrait rotation glyph is visible");
        check(CGRectContainsRect(player.bounds, rotateBox.frame) &&
              (rtl.boolValue ? CGRectGetMinX(rotateBox.frame) > CGRectGetMaxX(note.frame) : CGRectGetMaxX(rotateBox.frame) < CGRectGetMinX(note.frame)) &&
              !CGRectIntersectsRect(rotateBox.frame, [[player valueForKey:@"extrasBox"] frame]) &&
              !CGRectIntersectsRect(rotateBox.frame, [[player valueForKey:@"sing"] frame]), @"rotation clears extras, status and mic");
    }
    check(SGRIsGlassShape(rotateBox.subviews.firstObject) && CGSizeEqualToSize(rotateBox.bounds.size, CGSizeMake(38, 38)) &&
          CGRectEqualToRect(rotateBox.bounds, rotate.frame) && [player hitTest:rotateBox.center withEvent:nil] == rotate,
          @"rotation has a 38pt glass backing and hits the button");
    id oldStyle = [args objectForKey:SGRKeyLyricsOptionsStyle];
    for (NSNumber *style in @[@1, @2]) {
        SGSetInt(SGRKeyLyricsOptionsStyle, style.integerValue);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerElementChanged object:SGRKeyLyricsOptionsStyle];
        [player layoutIfNeeded];
        [player refreshGlass];
        check(!SGRIsGlassShape(rotateBox.subviews.firstObject) && rotate.tintColor &&
              [player.accessibilityElements containsObject:rotateBox] && [player hitTest:rotateBox.center withEvent:nil] == rotate,
              @"rotation remains accessible in solid and hidden options styles");
    }
    [args setObject:oldStyle forKey:SGRKeyLyricsOptionsStyle];
    SGPrefsChanged();
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerElementChanged object:SGRKeyLyricsOptionsStyle];
    [player layoutIfNeeded];
    player.extrasHidden = YES;
    check(!rotate.alpha && !rotateBox.userInteractionEnabled, @"lyrics-only mode hides rotation");
    player.extrasHidden = NO;
    [player refreshGlass];
    [rotate sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    check(rotated && rotate.alpha && rotateBox.userInteractionEnabled && SGRIsGlassShape(rotateBox.subviews.firstObject),
          @"rotation returns with glass and dispatches the host action");
    player.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    player.frame = originalFrame;
    NSArray<SGRKaraokeView *> *views = @[player, page];
    BOOL (^both)(BOOL (^)(SGRKaraokeView *)) = ^BOOL(BOOL (^test)(SGRKaraokeView *)) { return test(player) && test(page); };
    NSDictionary *(^saved)(void) = ^NSDictionary * { return SGHarnessSavedTranslations[@"harness|en"]; };
    // The full screen page holds other copies of the song's lines, as a source's refined lines come in as copies.
    NSMutableArray<SGKaraokeLine *> *copies = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) [copies addObject:[line copy]];
    [page setValue:copies forKey:@"lines"];
    ((void (*)(id, SEL))objc_msgSend)(page, NSSelectorFromString(@"timeLines"));

    // Before any translation: the translators at the top, nothing to replace or remove.
    check(offeredFlat(player, @"Translate with Google") && !item(player, @"Translate Again") && !item(player, @"Remove Translation"),
          @"untranslated: the translators are offered, nothing to replace or remove");
    check([item(player, @"Show Translation").subtitle isEqualToString:@"For all songs"], @"Show Translation says it is for all songs");

    // Google: the lines without one take it, the source's line keeps its own, and only made lines are saved.
    googleAnswers(@"G: ");
    check(tap(item(player, @"Translate with Google")), @"Translate with Google is tapped");
    check([translations(lines) isEqualToString:@"one two | G: tres cuatro* | G: cinco seis* | G: siete ocho*"], translations(lines));
    check([translations(copies) isEqualToString:translations(lines)], @"the other view's own copies take it from what is saved");
    check(saved().count == 3 && !saved()[@"uno dos"], @"the three made lines are saved, the source's is not");
    check(shown(), @"the translation is switched on");
    check(both(^BOOL(SGRKaraokeView *v) { return [[v valueForKey:@"madeTranslation"] boolValue] && !spinning(v); }), @"both views know of it, neither spins");
    check(!offeredFlat(player, @"Translate with Google") && !offeredFlat(page, @"Translate with Gemini"), @"the translators leave the top level");
    UIMenuElement *gemini = itemIn((UIMenu *)item(page, @"Translate Again"), @"Translate with Gemini");
    check([gemini.subtitle isEqualToString:@"Sends the lyrics to Google"], @"Translate Again offers Gemini, saying where the lyrics go");
    UIMenuElement *remove = item(page, @"Remove Translation");
    check([remove.subtitle isEqualToString:@"This song only"] && (((UIAction *)remove).attributes & UIMenuElementAttributesDestructive), @"Remove Translation is offered, for this song only");
    check([item(page, @"Hide Translation").subtitle isEqualToString:@"For all songs"], @"Hide Translation says it is for all songs");

    // Another service replaces what was made, never the source's line.
    check(again(page, @"Translate with Gemini"), @"Translate Again with Gemini is tapped in the other view");
    check([translations(lines) isEqualToString:@"one two | Gemini: tres cuatro* | Gemini: cinco seis* | Gemini: siete ocho*"], translations(lines));
    check([translations(copies) isEqualToString:translations(lines)], @"and the view that asked has it in its own copies");
    check([saved()[@"cinco seis"] isEqualToString:@"Gemini: cinco seis"], @"the replacement is saved");

    // A failed replacement keeps every line and says so.
    NSString *before = translations(lines);
    NSDictionary *savedBefore = saved();
    SGHarnessGoogle = ^(NSArray<SGKaraokeLine *> *sent, SGHarnessDone done) { done(nil, @"boom"); };
    sg_alert = nil;
    check(again(player, @"Translate with Google"), @"Translate Again with Google is tapped");
    check([translations(lines) isEqualToString:before] && [saved() isEqualToDictionary:savedBefore], @"a failure changes no line and nothing saved");
    check([sg_alert.title isEqualToString:@"No Translation"] && [sg_alert.message containsString:@"keep their previous translation"], @"its alert says the lines keep their translation");
    check(SGHarnessTranslationJobs() == 0 && !spinning(player) && !spinning(page), @"the job ended and nothing spins");

    // A partial answer replaces only the lines it has.
    SGHarnessGoogle = ^(NSArray<SGKaraokeLine *> *sent, SGHarnessDone done) { done(@[@"", @"G2: tres cuatro", @"", @""], @"part"); };
    sg_alert = nil;
    again(player, @"Translate with Google");
    check([translations(lines) isEqualToString:@"one two | G2: tres cuatro* | Gemini: cinco seis* | Gemini: siete ocho*"], translations(lines));
    check([sg_alert.title isEqualToString:@"Partly Translated"] && [sg_alert.message containsString:@"keep their previous translation"], @"its alert says it is partly translated");

    // While a job works: both spin, no translator is offered, Remove is; hiding it then stands through the answer.
    googleHolds();
    again(player, @"Translate with Google");
    check(both(^BOOL(SGRKaraokeView *v) { return spinning(v) && !item(v, @"Translate Again") && item(v, @"Remove Translation"); }),
          @"working: both views spin, offer no translator, and offer Remove");
    tap(item(page, @"Hide Translation"));
    check(!shown(), @"hidden while it works");
    SGHarnessDone held = sg_held;
    held(markAll(lines, @"G3: "), nil);
    check([translations(lines) isEqualToString:@"one two | G3: tres cuatro* | G3: cinco seis* | G3: siete ocho*"], translations(lines));
    check(!shown(), @"the answer leaves the translation hidden");
    // A second answer to an ended job changes nothing.
    sg_alert = nil;
    held(markAll(lines, @"late: "), @"late");
    check([translations(lines) hasPrefix:@"one two | G3: "] && [saved()[@"tres cuatro"] isEqualToString:@"G3: tres cuatro"] && !sg_alert, @"a late second answer changes nothing");

    // Asking switches the translation on; Remove while it works stops it, and its answer is dropped.
    again(player, @"Translate with Google");
    check(shown(), @"asking switches the translation back on");
    check(confirmRemoval(item(page, @"Remove Translation")), @"confirm removal while a translation is running");
    check([translations(lines) isEqualToString:@"one two | - | - | -"], translations(lines));
    check([translations(copies) isEqualToString:translations(lines)], @"in both views' lines");
    check(!saved() && SGHarnessTranslationJobs() == 0, @"its saved translation and its job are gone");
    check(both(^BOOL(SGRKaraokeView *v) { return !spinning(v) && !item(v, @"Remove Translation") && offeredFlat(v, @"Translate with Google"); }),
          @"both views stop, Remove goes and the translators are back");
    sg_alert = nil;
    sg_held(markAll(lines, @"stale: "), @"stale");
    check([translations(lines) isEqualToString:@"one two | - | - | -"] && !saved() && !sg_alert, @"the removed job's answer changes nothing");

    // Another language overtakes a job: its answer is dropped and its token ended.
    googleAnswers(@"G4: ");
    tap(item(player, @"Translate with Google"));
    googleHolds();
    again(player, @"Translate with Google");
    [args setObject:@"fr" forKey:@"translateTo"];
    for (SGRKaraokeView *view in views) ((void (*)(id, SEL))objc_msgSend)(view, NSSelectorFromString(@"translationsChanged"));
    check(!spinning(player) && !spinning(page), @"in another language nothing spins");
    sg_held(markAll(lines, @"stale: "), nil);
    check(SGHarnessTranslationJobs() == 0 && !SGHarnessSavedTranslations[@"harness|fr"], @"its answer is dropped and its job ended");
    [args removeObjectForKey:@"translateTo"];
    for (SGRKaraokeView *view in views) ((void (*)(id, SEL))objc_msgSend)(view, NSSelectorFromString(@"translationsChanged"));
    check([translations(lines) isEqualToString:@"one two | G4: tres cuatro* | G4: cinco seis* | G4: siete ocho*"], translations(lines));

    // Deleting every saved translation ends the job too.
    again(page, @"Translate with Google");
    SGHarnessDeleteAllTranslations();
    check(!spinning(player) && !spinning(page), @"deleting them all stops the spinner");
    sg_held(markAll(lines, @"stale: "), nil);
    check([translations(lines) isEqualToString:@"one two | - | - | -"] && !saved(), @"and the job's answer is dropped");

    // AI completion must reach views sharing the objects as well as a view holding its own copies.
    [args setBool:YES forKey:@"ai"];
    [args setBool:YES forKey:@"aiCheck"];
    [args setBool:YES forKey:SGKeyLyricsCulturalNotes];
    SGRKaraokeView *shared = [[SGRKaraokeView alloc] initWithFrame:CGRectZero];
    [shared setValue:@"harness" forKey:@"track"];
    [shared setValue:lines forKey:@"lines"];
    NSArray *aiViews = @[player, page, shared];
    for (SGRKaraokeView *view in aiViews) ((void (*)(id, SEL))objc_msgSend)(view, NSSelectorFromString(@"timeLines"));
    check(tap(itemIn((UIMenu *)item(player, @"Write Pronunciation"), @"Gemini")), @"AI pronunciation requested");
    check([[page valueForKey:@"hasSpoken"] boolValue] && [[shared valueForKey:@"hasSpoken"] boolValue], @"AI pronunciation flags update in copied and shared views");
    check(lines[1].pronunciation && [SGKaraokeLineText(lines[1].pronunciation) isEqualToString:SGKaraokeLineText(((SGKaraokeLine *)copies[1]).pronunciation)], @"AI pronunciation reaches the other array");
    check(tap(itemIn((UIMenu *)item(player, @"Explain References"), @"Gemini")), @"AI notes requested");
    check([[page valueForKey:@"hasNotes"] boolValue] && [[shared valueForKey:@"hasNotes"] boolValue], @"AI note flags update in copied and shared views");
    check(lines[1].note.length && [lines[1].note isEqualToString:((SGKaraokeLine *)copies[1]).note], @"AI notes reach the other array");
    [args setBool:NO forKey:@"ai"];

    // A menu kept from before the view moved to another song acts on the song it was offered for, or not at all.
    googleAnswers(@"G5: ");
    tap(item(player, @"Translate with Google"));
    UIMenuElement *oldRemove = item(player, @"Remove Translation");
    UIMenuElement *oldAgain = itemIn((UIMenu *)item(player, @"Translate Again"), @"Translate with Google");
    SGHarnessSavedTranslations[@"other|en"] = @{@"x": @"y"};
    [player setValue:@"other" forKey:@"track"];
    __block BOOL sent = NO;
    SGHarnessGoogle = ^(NSArray<SGKaraokeLine *> *sentLines, SGHarnessDone done) { sent = YES; };
    check(tap(oldAgain) && !sent && SGHarnessTranslationJobs() == 0, @"an old Translate Again sends nothing for the new song");
    check(confirmRemoval(oldRemove) && !saved() && [SGHarnessSavedTranslations[@"other|en"] isEqualToDictionary:@{@"x": @"y"}],
          @"an old Remove deletes the song it was offered for, not the new one");
    check([translations(copies) isEqualToString:@"one two | - | - | -"], @"and the view still on that song goes back to its lyrics");

    // A timer leaves the dispatch-main callback before the automatic tests pump their nested run loop.
    // Otherwise queued translator completions cannot run while this main-queue block is still executing.
    [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:NO block:^(NSTimer *timer) {
        wrapChecks();
        reviewChecks(window);
#ifdef SG_HARNESS_AUTO_TRANSLATION
        autoCheck(window);
#endif
        roundOneChecks(window);
        readerChecks(window);
        timedIdleChecks(window);
        progressiveBackingChecks(window);
        motionChecks(window);
        timingChecks(window);
#ifdef SG_HARNESS_LYRICS_TOOLS
        toolsChecks(window);
#ifdef SGRKeyLyricsRhymes
        previewChecks(window);
#endif
#endif
        finishTranslationCheck();
    }];
}
