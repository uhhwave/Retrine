extern void SGHarnessPause(BOOL);

@interface SGRKaraokeView (TimingCheck)
- (double)clockMs;
@end

@interface SGScriptedLyrics : SGRKaraokeView
@property (nonatomic) NSInteger positionMs;
@property (nonatomic) CFTimeInterval frameTime;
@end
@implementation SGScriptedLyrics
- (void)startLink {}
@end

static double correctedClock(NSInteger hz) {
    SGScriptedLyrics *view = [[SGScriptedLyrics alloc] initWithFrame:CGRectZero];
    view.frameTime = 100;
    view.positionMs = 1000;
    [view clockMs];
    double ms = 0;
    for (NSInteger i = 1; i <= hz / 2; ++i) {
        view.frameTime = 100 + (double)i / hz;
        view.positionMs = 1100 + lround(1000.0 * i / hz);
        ms = [view clockMs];
    }
    return ms;
}

static void timingChecks(UIWindow *window) {
    SGHarnessPause(NO);
    double normal = correctedClock(60), smooth = correctedClock(120);
    check(normal > 1580 && normal < 1600 && fabs(normal - smooth) < 0.5,
          @"a 100 ms player correction eases by the same amount over half a second at 60 and 120 Hz");

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id creditSetting = [defaults objectForKey:SGKeyLyricsCredit];
    [defaults setBool:YES forKey:SGKeyLyricsCredit];
    SGScriptedLyrics *view = [[SGScriptedLyrics alloc] initWithFrame:CGRectMake(0, 0, 560, 1200)];
    [defaults setObject:creditSetting forKey:SGKeyLyricsCredit];
    view.traitOverrides.displayScale = 2;
    view.frameTime = 100;
    view.positionMs = 1000;
    [view clockMs];
    SGHarnessPause(YES);
    view.frameTime += 1;
    view.positionMs = 1080;
    double paused = [view clockMs];
    view.positionMs = 1079;
    view.frameTime += 1;
    check(paused == 1080 && [view clockMs] == 1079, @"a paused one-millisecond scrub lands immediately without progressive backings");
    SGHarnessPause(NO);
    SGHarnessStartClock(0, 2, -1, 0);
    view.frameTime += 0.1;
    view.positionMs = 1100;
    double resumed = [view clockMs];
    view.frameTime += 0.1;
    view.positionMs = 1300;
    check(resumed == 1100 && fabs([view clockMs] - 1300) < 0.01, @"resuming at 2x advances from the resumed reading, not the pause epoch");
    view.frameTime += 0.1;
    view.positionMs = 100;
    check([view clockMs] == 100, @"a playing seek starts a new clock immediately");

    SGHarnessPlayingTrack = @"focus-budget";
    SGHarnessReducedMotion = @NO;
    NSArray *starts = @[@0, @1000, @1150, @1200, @2200, @2550];
    NSArray *ends = @[@1000, @1150, @1950, @2250, @2550, @2950];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSUInteger i = 0; i < starts.count; i++) {
        SGKaraokeLine *line = sungLine([starts[i] integerValue], @"Verse");
        line.end = line.words.firstObject.end = [ends[i] integerValue];
        [lines addObject:line];
    }
    for (NSInteger i = 0; i < 8; i++) [lines addObject:sungLine(2950 + 1000 * i, @"Later")];
    SGKaraokeKeepLines(SGHarnessPlayingTrack, lines);
    SGHarnessStartClock(0, 1, -1, 0);
    view.positionMs = 0;
    UIViewController *root = [UIViewController new];
    window.rootViewController = root;
    [window makeKeyAndVisible];
    [root.view addSubview:view];
    autoTick(view);
    UIView *(^row)(NSInteger) = ^UIView *(NSInteger i) { return [view valueForKey:@"shown"][@(i)]; };
    HARNESS_AWAIT(([view tick], row(13) != nil));
    UIScrollView *scroll = [view valueForKey:@"scroll"];
    [CATransaction flush];
    void (^resumeLayer)(void) = ^{
        scroll.layer.timeOffset -= [scroll.layer.superlayer convertTime:CACurrentMediaTime() fromLayer:nil];
        scroll.layer.speed = 1;
    };
    double (^wave)(NSInteger, double, NSInteger, double) = ^double(NSInteger ms, double rate, NSInteger lead, double deadline) {
        SGHarnessStartClock(ms, rate, -1, 0);
        view.frameTime += (ms - view.positionMs) / (1000 * rate);
        view.positionMs = ms;
        // UIKit converts delays into layer time at installation. A frozen parent maps them all to zero.
        [view tick];
        [CATransaction flush];
        CAAnimation *first = motionFor(row(lead).layer, @"position");
        CAAnimation *last = motionFor(row(lead + 8).layer, @"position");
        BOOL staggered = first && last && last.beginTime > first.beginTime && first.duration > 0;
        double total = staggered ? last.beginTime - first.beginTime + last.duration / last.speed : NAN;
        scroll.layer.speed = 0;
        scroll.layer.timeOffset = first.beginTime + deadline;
        [CATransaction flush];
        CGFloat error = 0;
        for (NSInteger i = lead; i <= lead + 8; ++i) {
            CALayer *layer = row(i).layer;
            error = MAX(error, fabs(layer.presentationLayer.position.y - layer.position.y));
        }
        resumeLayer();
        return error < 0.5 ? total : NAN;
    };
    double rapid = wave(1000, 1, 1, 0.15);
    check(rapid <= 0.151, @"the whole cascade settles inside a 150 ms line");
    double overlap = wave(1150, 1, 2, 0.8);
    check(overlap > 0.5 && overlap <= 0.801, @"an overlapping entrance does not shorten the lead's 800 ms focus");
    double late = wave(2100, 2, 3, 0.075);
    check(late <= 0.076, @"late 2x focus uses only the remaining 75 ms, including the final row delay");
    double slow = wave(2350, 0.5, 4, 0.4);
    check(slow > 0.2 && slow <= 0.401, @"half-speed focus has 400 ms to settle");

    BOOL (^accelerate)(BOOL) = ^BOOL(BOOL pausedScrub) {
        NSInteger lead = pausedScrub ? 4 : 5;
        NSInteger start = pausedScrub ? 2350 : 2550;
        if (pausedScrub) SGHarnessPause(YES);
        else SGHarnessStartClock(start, 0.5, -1, 0);
        view.positionMs = start;
        view.frameTime += 0.4;
        [view tick];
        [CATransaction flush];
        CAAnimation *first = motionFor(row(lead).layer, @"position");
        scroll.layer.speed = 0;
        scroll.layer.timeOffset = first.beginTime + 0.04;
        [CATransaction flush];
        UILabel *credit = [view valueForKey:@"credit"];
        NSArray<UIView *> *stack = [[[view valueForKey:@"shown"] allValues] arrayByAddingObject:credit];
        BOOL moving = first && !credit.hidden && stack.count == lines.count + 1;
        NSMutableArray<NSNumber *> *before = [NSMutableArray array];
        for (UIView *item in stack) {
            CGFloat y = item.layer.presentationLayer.position.y;
            moving &= fabs(y - item.layer.position.y) > 0.5;
            [before addObject:@(y)];
        }
        if (pausedScrub) SGHarnessPause(NO);
        else view.positionMs += 20;
        SGHarnessStartClock(view.positionMs, 2, -1, 0);
        view.frameTime += 0.04;
        [view tick];
        [CATransaction flush];
        BOOL continuous = YES, settled = YES;
        for (NSUInteger i = 0; i < stack.count; ++i)
            continuous &= fabs(stack[i].layer.presentationLayer.position.y - before[i].doubleValue) < 0.5;
        scroll.layer.timeOffset += pausedScrub ? 0.1 : 0.19;
        [CATransaction flush];
        for (UIView *item in stack)
            settled &= fabs(item.layer.presentationLayer.position.y - item.layer.position.y) < 0.5;
        resumeLayer();
        return moving && continuous && settled;
    };
    check(accelerate(NO), @"0.5x to 2x after 40 ms keeps every row and credit continuous and settled at 230 ms");
    check(accelerate(YES), @"resuming a paused scrub at 2x keeps every row and credit continuous and settled in 100 ms");
    [view glideTo:1000];
    view.positionMs = 1000;
    view.frameTime += 0.04;
    [view tick];
    [CATransaction flush];
    CAAnimation *tap = motionFor(row(1).layer, @"position");
    check(tap && tap.duration / tap.speed > 0.3, @"an explicit tap keeps its glide across several fast lines");
    id savedLook = [defaults objectForKey:SGRKeyLyricsLook];
    SGRLyricsLook look = SGRLyricsLookNow();
    look.lineTrail = 2;
    UIView *old = row(3);
    SGHarnessReducedMotion = @YES;
    SGRSetLyricsLook(look, nil);
    HARNESS_AWAIT(row(3) && row(3) != old && row(4));
    [view glideTo:2200];
    [CATransaction flush];
    check(!motionFor(row(4).layer, @"position"), @"Reduce Motion disables even the longest cascade");
    SGHarnessReducedMotion = @NO;
    [view glideTo:1000];
    [CATransaction flush];
    CAAnimation *lead = motionFor(row(1).layer, @"position"), *following = motionFor(row(3).layer, @"position");
    check(lead && following && fabs(following.beginTime - lead.beginTime - 0.20) < 0.01,
          @"double cascade delays the second following line by 200 ms");
    [defaults setObject:savedLook forKey:SGRKeyLyricsLook];
    [view removeFromSuperview];
    SGHarnessReducedMotion = nil;
    SGHarnessStartClock(0, 1, -1, 0);
}
