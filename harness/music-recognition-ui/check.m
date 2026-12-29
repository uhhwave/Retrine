#import "Shared/MusicRecognition/MusicRecognitionSheet.h"
#import "Shared/MusicRecognition/MusicResults.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/VitrineDJ/SGDJRequest.h"
#import "Core/SGLocalize.h"
#import "Settings/SGSettingsIndex.h"
#import "../harness-wait.h"

@implementation SGLyricsResult
@end
NSArray<SGDJFound *> *SGDJFoundIn(NSData *answer) { HARNESS_FAIL(@"unexpected Spotify search"); }
void SGMusicResolve(SGMusicMatch *song, void (^done)(NSString *)) { done(@"spotify:track:0123456789012345678901"); }
void SGMusicLyrics(SGMusicMatch *song, void (^done)(SGLyricsResult *, BOOL)) {
    SGLyricsResult *result = [SGLyricsResult new];
    result.texts = @[@"Before", @"Current line · 지금 표시되는 아주 긴 가사 한 줄", @"Next"];
    result.starts = @[@0, @500, @60000];
    result.synced = YES;
    done(result, NO);
}

@interface Fixture : NSObject <SGRecognitionSource>
@property (nonatomic, weak) SGRecognitionSession *session;
@property (nonatomic) NSUInteger generation;
@property (nonatomic) BOOL active, cancelled;
@end
@implementation Fixture
- (void)prepare:(SGRecognitionSession *)session generation:(NSUInteger)generation {
    _session = session;
    _generation = generation;
    [session permission:YES active:YES generation:generation];
}
- (BOOL)listen:(SGMusicEngine)engine keepAudio:(BOOL)audio { _active = YES; return YES; }
- (void)stopAudio { _active = NO; }
- (void)cancel { _cancelled = YES; [self stopAudio]; }
- (void)identify:(SGMusicEngine)engine {
    HARNESS_CHECK(!_active);
    SGMusicMatch *song = [SGMusicMatch new];
    song.title = @"A long title with room for a second line";
    song.artist = @"아티스트 이름이 길어도 겹치지 않아요";
    song.offset = 1;
    song.matchedAt = CACurrentMediaTime();
    [_session finish:SGMusicMatched match:song generation:_generation];
}
@end

static Fixture *input;
id<SGRecognitionSource> SGMusicCapture(void) { return input = [Fixture new]; }

static UIView *find(UIView *root, Class type, NSString *text) {
    NSString *seen = [root isKindOfClass:UILabel.class] ? ((UILabel *)root).text : root.accessibilityLabel;
    if ([root isKindOfClass:type] && (!text || [seen isEqual:text])) return root;
    for (UIView *child in root.subviews) {
        UIView *match = find(child, type, text);
        if (match) return match;
    }
    return nil;
}
static void checkStack(UIStackView *stack) {
    CGRect last = CGRectNull;
    for (UIView *view in stack.arrangedSubviews) {
        CGRect frame = view.frame;
        HARNESS_CHECK(!CGRectIsEmpty(frame) && CGRectContainsRect(CGRectInset(stack.bounds, -1, -1), frame));
        HARNESS_CHECK(!CGRectIntersectsRect(last, frame));
        last = frame;
        if ([view isKindOfClass:UIStackView.class]) checkStack((id)view);
        UILabel *label = [view isKindOfClass:UILabel.class] ? (id)view : nil;
        if ([view isKindOfClass:UIButton.class]) {
            HARNESS_CHECK(view.accessibilityLabel.length && frame.size.height >= 44);
            label = ((UIButton *)view).titleLabel;
        }
        if (label) {
            HARNESS_CHECK(label.bounds.size.width > 0);
            CGSize fit = [label sizeThatFits:CGSizeMake(label.bounds.size.width, CGFLOAT_MAX)];
            HARNESS_CHECK(fit.height <= label.bounds.size.height + 1 && fit.width <= label.bounds.size.width + 1);
        }
    }
}
static void layout(SGMusicRecognitionSheet *sheet) {
    [sheet.view layoutIfNeeded];
    UIStackView *stack = (id)find(sheet.view, UIStackView.class, nil);
    HARNESS_CHECK(stack && sheet.traitCollection.displayScale == 2);
    checkStack(stack);
    UIScrollView *scroll = (id)stack.superview;
    HARNESS_CHECK([scroll isKindOfClass:UIScrollView.class] && CGRectGetMaxY(stack.frame) <= scroll.contentSize.height + 1);
}
static void tap(SGMusicRecognitionSheet *sheet, NSString *title) {
    UIButton *button = (id)find(sheet.view, UIButton.class, title);
    HARNESS_CHECK(button != nil);
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
}
void SGMusicSheetCheck(UINavigationController *nav) {
    NSString *language = NSProcessInfo.processInfo.arguments.lastObject;
    HARNESS_CHECK([SGLanguage() isEqual:language]);
    SGModPage *root = (id)nav.topViewController;
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:root];
    while (index.running) [index step];
    HARNESS_CHECK(([[[index hitsForQuery:@"AudD"] valueForKey:@"place"] containsObject:@[@"page.musicRecognition", @"musicRecognition.audd"]]));
    SGMusicClear(NSUserDefaults.standardUserDefaults);
    SGMusicRecognitionSheet *sheet = [SGMusicRecognitionSheet new];
    sheet.traitOverrides.displayScale = 2;
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    sheet.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    [root presentViewController:sheet animated:NO completion:^{
        HARNESS_CHECK(!input);
        layout(sheet);
        HarnessWhen(@"recognition in foreground", ^BOOL {
            return UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
        }, ^{
            tap(sheet, SGL(@"recognition.now", @"Identify Song Now"));
            HARNESS_CHECK(input.active && find(sheet.view, UILabel.class, SGL(@"settings.headgestures.try.listening", @"Listening…")));
            input.session.meter(0.8);
            layout(sheet);
            NSDictionary *errors = @{
                @(SGMusicDenied):SGL(@"recognition.denied", @"Allow microphone access in Settings to identify songs."),
                @(SGMusicOffline):SGL(@"recognition.offline", @"You’re offline. Connect to the internet and try again."),
                @(SGMusicUnavailable):SGL(@"recognition.unavailable", @"Service unavailable. Add or check your AudD key in Music Recognition settings, or search in Spotify.")
            };
            for (NSNumber *state in errors) {
                [input.session finish:state.integerValue match:nil generation:input.generation];
                HARNESS_CHECK(input.cancelled && !input.active && find(sheet.view, UILabel.class, errors[state]));
                HARNESS_CHECK(find(sheet.view, UIButton.class, SGL(@"recognition.search", @"Search in Spotify")));
                if (state.integerValue == SGMusicDenied)
                    HARNESS_CHECK(find(sheet.view, UIButton.class, SGL(@"settings.translation.download.open", @"Open Settings")));
                layout(sheet);
                tap(sheet, SGL(@"settings.lyrics.retry", @"Retry"));
                HARNESS_CHECK(input.active);
            }
            [input.session captured:input.generation startedAt:CACurrentMediaTime()];
            HARNESS_CHECK(!input.active && input.cancelled);
            HarnessWhen(@"large detent and live lines", ^BOOL {
                UITableView *lines = (id)find(sheet.view, UITableView.class, nil);
                return [sheet.sheetPresentationController.selectedDetentIdentifier isEqual:UISheetPresentationControllerDetentIdentifierLarge] &&
                    lines.visibleCells.count && !sheet.transitionCoordinator;
            }, ^{
                layout(sheet);
                UITableView *lines = (id)find(sheet.view, UITableView.class, nil);
                HARNESS_CHECK([lines numberOfRowsInSection:0] == 3);
                HARNESS_CHECK([lines cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]].contentView.alpha == 1);
                HARNESS_CHECK([lines cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]].contentView.alpha < 1);
                NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
                NSTimer *timer = [sheet valueForKey:@"timer"];
                HARNESS_CHECK(timer.valid);
                tap(sheet, SGL(@"settings.player.landscape.pause", @"Pause"));
                HARNESS_CHECK(!timer.valid);
                [center postNotificationName:UIApplicationWillResignActiveNotification object:UIApplication.sharedApplication];
                [center postNotificationName:UIApplicationDidBecomeActiveNotification object:UIApplication.sharedApplication];
                HARNESS_CHECK(![sheet valueForKey:@"timer"]);
                SGMusicClock *clock = [sheet valueForKey:@"clock"];
                clock.delta += 0.75 - [clock secondsAt:CACurrentMediaTime()];
                tap(sheet, @"−0.5 s");
                HARNESS_CHECK([lines cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]].contentView.alpha == 1);
                tap(sheet, @"+0.5 s");
                HARNESS_CHECK([lines cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]].contentView.alpha == 1);
                HARNESS_CHECK(![sheet valueForKey:@"timer"]);
                tap(sheet, SGL(@"settings.dj.model.resume", @"Resume"));
                for (NSNotificationName name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification]) {
                    timer = [sheet valueForKey:@"timer"];
                    HARNESS_CHECK(timer.valid);
                    [center postNotificationName:name object:UIApplication.sharedApplication];
                    HARNESS_CHECK(!timer.valid && ![sheet valueForKey:@"timer"]);
                    BOOL background = [name isEqual:UIApplicationDidEnterBackgroundNotification];
                    clock.delta += (background ? 1 : 61) - [clock secondsAt:CACurrentMediaTime()];
                    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:UIApplication.sharedApplication];
                    NSIndexPath *current = [NSIndexPath indexPathForRow:background ? 1 : 2 inSection:0];
                    HARNESS_CHECK([lines cellForRowAtIndexPath:current].contentView.alpha == 1);
                }
                timer = [sheet valueForKey:@"timer"];
                HARNESS_CHECK(timer.valid);
                tap(sheet, SGL(@"recognition.again", @"Listen Again"));
                HARNESS_CHECK(input.active && !timer.valid);
                [sheet dismissViewControllerAnimated:NO completion:^{
                    HARNESS_CHECK(!input.active && input.cancelled);
                    SGMusicClear(NSUserDefaults.standardUserDefaults);
                    printf("Music recognition sheet: %s ok\n", language.UTF8String);
                    exit(0);
                }];
            });
        });
    }];
}
