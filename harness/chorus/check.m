#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Player/PlayerChip.h"
#import "Redesigned/Player/PlayerChorus.h"
#import "Redesigned/Player/PlayerLandscape.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"

#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAILED line %d: %s\n", __LINE__, #cond); exit(1); } } while (0)

@interface FakeState : NSObject
@property (nonatomic) double duration, playbackSpeed;
@property (nonatomic) BOOL isPaused;
@end
@implementation FakeState
@end

// This command-line Catalyst process has no UIApplication to deliver UIControl's target actions.
@interface ChorusControl : SGRChorusButton
@end
@implementation ChorusControl
- (void)sendAction:(SEL)action to:(id)target forEvent:(UIEvent *)event {
    CHECK([target methodSignatureForSelector:action].numberOfArguments == 2);
    ((void (*)(id, SEL))[target methodForSelector:action])(target, action);
}
@end

static FakeState *state;
static NSString *track;
static NSArray<SGKaraokeLine *> *lines;
static NSInteger position, delay, route;
static NSMutableArray<NSNumber *> *seeks;
static BOOL enabled = YES, pending;
static id<SGPlayerStateObserver> observer;

NSNotificationName const SGKaraokeLinesKeptNotification = @"kept";
NSNotificationName const SGLyricsOffsetsDidChangeNotification = @"offsets";
SPTPlayerState *SGPlayerState(void) { return (SPTPlayerState *)state; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> value) { observer = value; }
NSString *SGKaraokePlayingTrack(void) { return track; }
NSArray<SGKaraokeLine *> *SGKaraokeLinesForTrack(NSString *key) { return [key isEqual:track] ? lines : nil; }
NSInteger SGKaraokePositionMs(void) { return position; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return [key isEqual:SGKeyLyricsDelay] ? delay : fallback; }
NSInteger SGLyricsTrackOffsetMs(NSString *key) { return [key isEqual:@"c"] ? 4000 : 0; }
NSInteger SGLyricsRouteOffsetMs(void) { return route; }
void SGRSeekTapForget(void) { pending = NO; }
void SGKaraokeSeek(NSInteger ms) {
    CHECK(!pending);
    [seeks addObject:@(ms)];
}
void SGPlayFeedback(SGFeedback feedback) {}
void SGScrubBarBegan(SGScrub *scrub, float position, BOOL song) {}
void SGScrubBarMoved(SGScrub *scrub, float position) {}
static UIView *(^sg_hitFilter)(UIView *, CGPoint);
static UIView *sg_filteredStack;
BOOL SGRFilterHitTest(UIView *view, UIView *(^filter)(UIView *hit, CGPoint point)) {
    sg_filteredStack = view;
    sg_hitFilter = [filter copy];
    return view != nil;
}
static UIView *hitInStack(UIView *stack, CGPoint point) {
    UIView *hit = [stack hitTest:point withEvent:nil];
    return stack == sg_filteredStack && sg_hitFilter ? sg_hitFilter(hit, point) : hit;
}
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
UIColor *SGRSecondary(void) { return UIColor.lightGrayColor; }
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) {
    return [UIFont systemFontOfSize:16 weight:weight];
}
UIFont *SGMonospacedDigitsFont(UIFont *font) {
    return [UIFont monospacedDigitSystemFontOfSize:font.pointSize weight:UIFontWeightMedium];
}
void SGRAnimate(SGRMotion motion, void (^animations)(void), void (^completion)(BOOL)) {
    animations();
    if (completion) completion(YES);
}
BOOL SGEnabled(NSString *key) { return enabled; }
BOOL SGRedesignedUI(void) { return YES; }
NSString *SGL(NSString *key, NSString *english) { return english; }
BOOL SGShownUnder(UIView *view, UIView *root) { return [view isDescendantOfView:root] && !view.hidden; }

static void report(NSInteger ms) {
    position = ms;
    [observer playerStateDidReport:SGPlayerState()];
}

static void waitForLastChorus(void) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:4];
    while (SGRChorusAhead() && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:limit];
    CHECK(!SGRChorusAhead());
}

@interface Touch : NSObject
@property (nonatomic) UIView *view;
@property (nonatomic) CGPoint point;
@end
@implementation Touch
- (CGPoint)locationInView:(UIView *)view { return [view convertPoint:_point fromView:_view.superview]; }
@end

static void checkLandscapeRTL(void) {
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 60)];
    row.traitOverrides.displayScale = 2;
    SGRPlayerScrubber *bar = [[SGRPlayerScrubber alloc] initWithFrame:row.bounds];
    SGRChorusButton *chip = [SGRChorusButton new];
    for (UIView *view in @[row, bar, bar.played, bar.left, chip])
        view.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    [row addSubview:bar];
    [bar showPosition:30 duration:200];
    [bar layoutIfNeeded];
    [row addSubview:chip];
    [chip placeAt:CGPointMake(150, CGRectGetMidY(bar.played.frame)) like:bar.played];
    CHECK(bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
    CHECK(!chip.hidden && !CGRectIsEmpty(chip.frame));
    CHECK(bar.played.textAlignment == NSTextAlignmentLeft && CGRectGetMinX(bar.played.frame) == 0);
    CHECK(bar.left.textAlignment == NSTextAlignmentRight && CGRectGetMaxX(bar.left.frame) == 300);
    CHECK(bar.played.intrinsicContentSize.width < CGRectGetMinX(chip.frame));
    CHECK(300 - bar.left.intrinsicContentSize.width > CGRectGetMaxX(chip.frame));
}

static void checkChips(void) {
    UIView *stack = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 402, 272)];
    stack.traitOverrides.displayScale = 2;
    UIView *unit = [[UIView alloc] initWithFrame:CGRectMake(0, 99, 402, 41)];
    UIView *controls = [[UIView alloc] initWithFrame:CGRectMake(0, 130, 402, 88)];
    UILabel *a = [[UILabel alloc] initWithFrame:CGRectMake(24, 26, 32, 15)];
    UILabel *b = [[UILabel alloc] initWithFrame:CGRectMake(346, 26, 32, 15)];
    a.font = b.font = [UIFont systemFontOfSize:11];
    a.text = b.text = @"0:21";
    [unit addSubview:a];
    [unit addSubview:b];
    [stack addSubview:unit];
    [stack addSubview:controls];
    UIButton *play = [[UIButton alloc] initWithFrame:CGRectMake(169, 16, 64, 64)];
    [controls addSubview:play];
    SGRChorusPlaceBetween(unit, a, b, nil, 5);
    SGRChorusButton *button = (id)unit.subviews.lastObject;
    CHECK([button isKindOfClass:SGRChorusButton.class] && button.center.x == 201);
    CHECK(fabs(button.layer.cornerRadius - button.bounds.size.height / 2) < 0.01);
    CHECK(button.layer.borderWidth > 0);
    button.plain = YES;
    [button placeAt:button.center like:a];
    CHECK(button.layer.cornerRadius == 0 && button.layer.borderWidth == 0);
    button.plain = NO;
    [button placeAt:button.center like:a];
    CHECK(fabs(button.layer.cornerRadius - button.bounds.size.height / 2) < 0.01);
    CGPoint onChorus = [stack convertPoint:button.center fromView:unit];
    CHECK([stack hitTest:onChorus withEvent:nil] == controls && SGRChorusTakes(unit, button.center));
    CHECK(hitInStack(stack, onChorus) == button);
    CGPoint onPlay = CGPointMake(201, 148);
    CHECK([stack hitTest:onPlay withEvent:nil] == play && hitInStack(stack, onPlay) == play);

    UIControl *quality = [[UIControl alloc] initWithFrame:CGRectMake(151, 28, 100, 20)];
    [unit addSubview:quality];
    SGRChipTakesTouches(unit, quality);
    SGRChorusPlaceBetween(unit, a, b, quality, 5);
    CHECK(CGRectGetMaxX(quality.frame) + 8 == CGRectGetMinX(button.frame));
    CHECK(CGRectGetMidX(CGRectUnion(quality.frame, button.frame)) == 201);
    CHECK(!SGRChorusTakes(unit, quality.center));
    CHECK(SGRChipAt(unit, quality.center) == quality);
    CHECK(hitInStack(stack, [stack convertPoint:quality.center fromView:unit]) == quality);
    // Quality chip keeps its face even where play's area starts over it.
    play.frame = CGRectMake(140, 12, 120, 64);
    CHECK(hitInStack(stack, [stack convertPoint:quality.center fromView:unit]) == quality);
    CHECK(SGRChorusFitsBeside(unit, 100, 300));
    b.frame = CGRectMake(165, 26, 32, 15);
    SGRChorusPlaceBetween(unit, a, b, quality, 5);
    CHECK(button.hidden && !SGRChorusTakes(unit, button.center));
}

int main(void) {
    @autoreleasepool {
        SGRChorusStart();
        state = [FakeState new];
        state.duration = 200;
        state.playbackSpeed = 1;
        track = @"a";
        seeks = [NSMutableArray array];
        lines = SGKaraokeStaticLines(@[@"[Chorus]"]);
        [observer playerStateDidChange:SGPlayerState()];
        CHECK(!SGRChorusAhead() && !SGRChorusStretches(400).count);
        lines = SGKaraokeEstimatedLines(@[@10000, @20000, @30000, @40000],
            @[@"[Pre-Chorus]", @"Chorus", @"Chorus", @"[Chorus] words"]);
        SGRChorusRead();
        SGRChorusJump();
        CHECK(!SGRChorusAhead() && !seeks.count);

        NSString *body = @"{\"lyrics\":{\"syncType\":\"LINE_SYNCED\",\"lines\":["
            "{\"startTimeMs\":\"10000\",\"words\":\"First line\"},"
            "{\"startTimeMs\":\"50000\",\"words\":\"[Chorus]\"},"
            "{\"startTimeMs\":\"51000\",\"words\":\"Sung line\"},"
            "{\"startTimeMs\":\"70000\",\"words\":\"[Verse 2]\"},"
            "{\"startTimeMs\":\"71000\",\"words\":\"Another line\"},"
            "{\"startTimeMs\":\"150000\",\"words\":\"[Chorus: Someone]\"},"
            "{\"startTimeMs\":\"151000\",\"words\":\"Sung line\"}]}}";
        lines = SGKaraokeLinesFromBody([body dataUsingEncoding:NSUTF8StringEncoding]);
        [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:@"b"];
        CHECK(!SGRChorusAhead());
        [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:@"a"];
        NSArray<NSValue *> *marks = SGRChorusStretches(400);
        CHECK(SGRChorusAhead() && marks.count == 2);
        CHECK(CGPointEqualToPoint(marks[0].CGPointValue, CGPointMake(100, 140)));
        CHECK(CGPointEqualToPoint(marks[1].CGPointValue, CGPointMake(300, 310)));
        CHECK(SGRChorusStretches(20).count == 1 && SGRChorusStretches(20)[0].CGPointValue.y <= 20);
        checkChips();
        checkLandscapeRTL();

        SGRChorusButton *button = [ChorusControl new];
        pending = YES;
        [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        CHECK([seeks isEqual:@[@50000]]);
        pending = YES;
        CHECK([button accessibilityActivate]);
        CHECK(([seeks isEqual:@[@50000, @150000]]));
        SGRChorusJump();
        CHECK(([seeks isEqual:@[@50000, @150000]]) && !button.hidden);
        report(150200);
        waitForLastChorus();
        CHECK(button.hidden);
        report(2000);
        CHECK(!button.hidden);
        state.playbackSpeed = 2;
        report(147000);
        CHECK(SGRChorusAhead());
        position = 149100;
        waitForLastChorus();
        state.isPaused = YES;
        report(148900);
        CHECK(SGRChorusAhead());
        report(149000);
        CHECK(!SGRChorusAhead());

        report(0);
        delay = 500;
        route = 1500;
        [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsOffsetsDidChangeNotification object:nil];
        CHECK(SGRChorusStretches(400)[0].CGPointValue.x == 104);
        SGRChorusJump();
        CHECK(seeks.lastObject.integerValue == 52000);
        delay = route = 0;
        track = @"c";
        report(0);
        CHECK(SGRChorusStretches(400)[0].CGPointValue.x == 108);
        SGRChorusJump();
        CHECK(seeks.lastObject.integerValue == 54000);
        [observer playerStateDidChange:SGPlayerState()];
        state.duration = 100;
        report(0);
        CHECK(SGRChorusStretches(400).count == 1);
        enabled = NO;
        SGRChorusRead();
        CHECK(!SGRChorusStretches(400).count && !SGRChorusAhead());
        enabled = YES;

        // Separate marks & button toggles (with fallback to SGRKeyPlayerChoruses when unset).
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [defaults removeObjectForKey:SGRKeyPlayerChorusMarks];
        [defaults removeObjectForKey:SGRKeyPlayerChorusButton];
        state.duration = 200;
        state.isPaused = NO;
        state.playbackSpeed = 1;
        track = @"a";
        report(0);
        CHECK(SGRChorusMarksEnabled() && SGRChorusButtonEnabled());
        CHECK(SGRChorusStretches(400).count == 2 && SGRChorusAhead());
        [defaults setBool:NO forKey:SGRKeyPlayerChorusMarks];
        SGRChorusRead();
        CHECK(!SGRChorusMarksEnabled() && SGRChorusButtonEnabled());
        CHECK(!SGRChorusStretches(400).count && SGRChorusAhead());
        [defaults setBool:YES forKey:SGRKeyPlayerChorusMarks];
        [defaults setBool:NO forKey:SGRKeyPlayerChorusButton];
        SGRChorusRead();
        CHECK(SGRChorusMarksEnabled() && !SGRChorusButtonEnabled());
        CHECK(SGRChorusStretches(400).count == 2 && !SGRChorusAhead());
        [defaults setBool:NO forKey:SGRKeyPlayerChorusMarks];
        SGRChorusRead();
        CHECK(!SGRChorusStretches(400).count && !SGRChorusAhead());
        [defaults removeObjectForKey:SGRKeyPlayerChorusMarks];
        [defaults removeObjectForKey:SGRKeyPlayerChorusButton];

        // Repeated-block chorus detection fallback on headingless synced lyrics (>= 8 timed lines).
        NSString *headingless = @"{\"lyrics\":{\"syncType\":\"LINE_SYNCED\",\"lines\":["
            "{\"startTimeMs\":\"5000\",\"words\":\"Walking down the quiet street tonight\"},"
            "{\"startTimeMs\":\"10000\",\"words\":\"City lights are fading out of sight\"},"
            "{\"startTimeMs\":\"20000\",\"words\":\"Hold on to the summer sky!\"},"
            "{\"startTimeMs\":\"26000\",\"words\":\"We can watch the stars collide\"},"
            "{\"startTimeMs\":\"32000\",\"words\":\"Never let the rhythm die\"},"
            "{\"startTimeMs\":\"40000\",\"words\":\"Shadows dancing on the window pane\"},"
            "{\"startTimeMs\":\"46000\",\"words\":\"Listening to the pouring autumn rain\"},"
            "{\"startTimeMs\":\"55000\",\"words\":\"hold on to the summer sky\"},"
            "{\"startTimeMs\":\"61000\",\"words\":\"We can watch the stars collide...\"},"
            "{\"startTimeMs\":\"67000\",\"words\":\"Never let the rhythm die!\"},"
            "{\"startTimeMs\":\"76000\",\"words\":\"Bridge across the silver bay\"},"
            "{\"startTimeMs\":\"84000\",\"words\":\"Hold on to the summer sky\"},"
            "{\"startTimeMs\":\"90000\",\"words\":\"We can watch the stars collide\"},"
            "{\"startTimeMs\":\"96000\",\"words\":\"Never let the rhythm die\"},"
            "{\"startTimeMs\":\"104000\",\"words\":\"Fading softly into morning light\"}]}}";
        lines = SGKaraokeLinesFromBody([headingless dataUsingEncoding:NSUTF8StringEncoding]);
        track = @"d";
        [seeks removeAllObjects];
        report(0);
        NSArray<NSValue *> *repeated = SGRChorusStretches(200);
        CHECK(repeated.count == 3 && SGRChorusAhead());
        CHECK(fabs(repeated[0].CGPointValue.x - 20) < 0.5);
        CHECK(fabs(repeated[1].CGPointValue.x - 55) < 0.5);
        CHECK(fabs(repeated[2].CGPointValue.x - 84) < 0.5);
        SGRChorusJump();
        CHECK([seeks isEqual:@[@20000]]);
        SGRChorusJump();
        CHECK(([seeks isEqual:@[@20000, @55000]]));
        SGRChorusJump();
        CHECK(([seeks isEqual:@[@20000, @55000, @84000]]));

        track = nil;
        SGRChorusRead();
        CHECK(!SGRChorusStretches(400).count);
        printf("chorus: all checks passed\n");
    }
    return 0;
}
