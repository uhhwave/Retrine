// The player's lyric viewport must not follow the artwork pager between tracks.
// lyrics-layout-check.sh includes the production measurement section unchanged.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../harness-fail.h"

static UIViewController *sg_info, *sg_duration, *sg_floating, *sg_header;
static __weak UIView *sg_host;
static BOOL sg_moving, sg_preparingFade, sg_touching, sg_flickedAlone;
static NSUInteger sg_openGeneration;
static NSTimer *sg_rest;
static char kOverlayKey;
@interface SGRPlayerLyricsOverlay : UIView
@property (nonatomic) UIView *thumb;
@property (nonatomic) UIView *stage, *cover;
@end
@implementation SGRPlayerLyricsOverlay
@end
static UIView *sg_titleElement;
static char kColumnKey;
static CGRect artworkArea, artworkCover;
static const CGFloat SGRSideMargin = 24, SGRGrid = 8;
static const CGFloat SGRRadiusArtwork = 12, SGRRadiusCover = 8;
static CGFloat SGRPlayerCoverScale(void) { return 0.80; }
static CGFloat SGRPlayerCoverRadius(void) { return SGRRadiusArtwork; }
static BOOL cinemaSleeve;
static CGFloat SGRPlayerCoverRadiusFor(CGFloat side, BOOL thumbnail) {
    if (cinemaSleeve) return MIN(7 * (thumbnail ? 1 : .80), side * .06);
    return thumbnail ? SGRRadiusCover : SGRPlayerCoverRadius() * SGRPlayerCoverScale();
}
UIStackView *SGRowIn(UIView *view) { return [view isKindOfClass:UIStackView.class] ? (UIStackView *)view : nil; }
static void SGRShownTitleSlide(CGFloat slide) {}
CGRect SGFrameIn(UIView *view, UIView *host) { return [view convertRect:view.bounds toView:host]; }
static CGRect SGRPlayerArtworkAreaIn(UIView *host) { return artworkArea; }
static CGRect SGRPlayerCoverFrameIn(UIView *host) { return artworkCover; }
static BOOL wideIn(UIView *host) { return NO; }
static CGRect wideColumn(UIView *host) { return CGRectZero; }
static BOOL sg_alone, sg_queuePage, sg_open, sg_wide;
static BOOL keepsTitle(void) { return NO; }
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *key) { return nil; }
static NSHashTable<UIView *> *sg_faded;
static NSArray<UIView *> *fadingViews(void) { return @[]; }
// The live header rows' bottom in the player (PlayerArtwork.x); none by default.
static CGFloat sg_liveRowBottom = -CGFLOAT_MAX;
static CGFloat SGRPlayerLiveRowBottomIn(UIView *view) { return sg_liveRowBottom; }

// A player on an iPhone's screen, its own window while it is measured: the thumbnail is placed from the grabber there.
static BOOL sg_measuring;
@interface HarnessShownPlayer : UIView
@end
@implementation HarnessShownPlayer
- (UIWindow *)window { return sg_measuring ? (UIWindow *)self : [super window]; }
- (UITraitCollection *)traitCollection {
    return sg_measuring ? [UITraitCollection traitCollectionWithUserInterfaceIdiom:UIUserInterfaceIdiomPhone] : [super traitCollection];
}
@end
// The same on an iPad's screen, whose safe area is asked of its window's layout regions: a window with no corner controls.
@interface HarnessIPadPlayer : HarnessShownPlayer
@end
@implementation HarnessIPadPlayer
- (UITraitCollection *)traitCollection {
    return sg_measuring ? [UITraitCollection traitCollectionWithUserInterfaceIdiom:UIUserInterfaceIdiomPad] : [super traitCollection];
}
- (UIEdgeInsets)edgeInsetsForLayoutRegion:(UIViewLayoutRegion *)layoutRegion API_AVAILABLE(ios(26.0)) {
    return UIEdgeInsetsZero;
}
@end

// A controlled clock for the page turn's fades: SGRAnimate sets the model values at once and holds its completion until
// the check delivers it. A later fade of the same view takes over from where it is drawn, and the one it took over from
// is delivered unfinished, as UIKit's fades beginning from the current state are. A fade changing nothing is delivered
// in its turn, as UIKit calls its completion with nothing to animate.
typedef NS_ENUM(NSInteger, SGRMotion) { SGRMotionFade };
@interface HarnessFade : NSObject
// Each view whose alpha it changes, with the most it can be drawn at while it runs.
@property (nonatomic) NSMapTable<UIView *, NSNumber *> *froms;
@property (nonatomic) BOOL superseded;
@property (nonatomic, copy) void (^completion)(BOOL finished);
@end
@implementation HarnessFade
@end
// A page that remembers the room over its toggles it was last laid out with, as the queue page lays its list out, and
// where its list is scrolled (0 at rest). It must enter the stage readied for it and at its size, as the lines must
// enter the window anchored and sized, the rows they restore on entering placed for there.
static UIView *sg_turnStage;
@interface HarnessPage : UIView
@property (nonatomic) CGFloat head, laidHead, offset;
@property (nonatomic) BOOL readied;
@end
@implementation HarnessPage
- (void)layoutSubviews {
    [super layoutSubviews];
    self.laidHead = self.head;
}
- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    if (self.superview != sg_turnStage) {
        self.readied = NO;
        return;
    }
    if (!self.readied || !CGRectEqualToRect(self.frame, sg_turnStage.bounds))
        HARNESS_FAIL(@"a page entered the stage readied %d at %@, the stage %@", self.readied, NSStringFromCGRect(self.frame),
                     NSStringFromCGRect(sg_turnStage.bounds));
}
@end
static NSMutableArray<HarnessFade *> *sg_fades;
static HarnessPage *sg_pageA, *sg_pageB;
// What a turn carries over the stage (the thumbnail and the title row), when the check gives it one.
static UIView *sg_carried;
static NSMapTable<UIView *, NSValue *> *sg_drawnFrames;

static NSNumber *runningFrom(UIView *view) {
    for (HarnessFade *fade in sg_fades.reverseObjectEnumerator) {
        NSNumber *from = [fade.froms objectForKey:view];
        if (from) return from;
    }
    return nil;
}

static BOOL drawnAnywhere(UIView *view) {
    return view.superview && (view.alpha > 0 || runningFrom(view).doubleValue > 0);
}

static BOOL drawn(UIView *page) {
    return page.superview == sg_turnStage && drawnAnywhere(page);
}

// Never both pages drawn at once, and a page is drawn laid out on the stage with the room it was readied for, and stays
// where it was first drawn as the stage is laid out for the other. What is carried stays where it was first drawn for
// as long as it is drawn.
static void checkTurnStep(NSString *step) {
    if (drawn(sg_pageA) && drawn(sg_pageB))
        HARNESS_FAIL(@"%@: both pages drawn, alphas %.2f and %.2f", step, sg_pageA.alpha, sg_pageB.alpha);
    UIView *root = sg_turnStage.superview;
    if (drawnAnywhere(sg_carried)) {
        CGRect frame = [sg_carried convertRect:sg_carried.bounds toView:root];
        NSValue *first = [sg_drawnFrames objectForKey:sg_carried];
        if (first && !CGRectEqualToRect(frame, first.CGRectValue))
            HARNESS_FAIL(@"%@: what is carried drawn at %@ moved to %@", step, NSStringFromCGRect(first.CGRectValue), NSStringFromCGRect(frame));
        if (!first) [sg_drawnFrames setObject:[NSValue valueWithCGRect:frame] forKey:sg_carried];
    } else if (sg_carried) {
        [sg_drawnFrames removeObjectForKey:sg_carried];
    }
    CGRect stage = [sg_turnStage convertRect:sg_turnStage.bounds toView:root];
    for (HarnessPage *page in @[sg_pageA, sg_pageB]) {
        if (page.superview != sg_turnStage && runningFrom(page).doubleValue > 0)
            HARNESS_FAIL(@"%@: a page left the stage while it was still fading out", step);
        if (drawn(page) && page.laidHead != page.head)
            HARNESS_FAIL(@"%@: page drawn laid out for a room of %.0f over its toggles, readied for %.0f", step, page.laidHead, page.head);
        if (!drawn(page)) {
            [sg_drawnFrames removeObjectForKey:page];
            continue;
        }
        CGRect frame = [page convertRect:page.bounds toView:root];
        NSValue *first = [sg_drawnFrames objectForKey:page];
        if (!first && !CGRectEqualToRect(frame, stage))
            HARNESS_FAIL(@"%@: page drawn at %@, not laid out on the stage %@", step, NSStringFromCGRect(frame), NSStringFromCGRect(stage));
        if (first && !CGRectEqualToRect(frame, first.CGRectValue))
            HARNESS_FAIL(@"%@: page drawn at %@ moved to %@", step, NSStringFromCGRect(first.CGRectValue), NSStringFromCGRect(frame));
        if (!first) [sg_drawnFrames setObject:[NSValue valueWithCGRect:frame] forKey:page];
    }
}

void SGRAnimate(SGRMotion motion, void (^animations)(void), void (^completion)(BOOL finished)) {
    NSMutableArray<UIView *> *views = [NSMutableArray arrayWithObjects:sg_pageA, sg_pageB, nil];
    if (sg_carried) [views addObject:sg_carried];
    NSMutableArray<NSNumber *> *before = [NSMutableArray array];
    for (UIView *view in views) [before addObject:@(view.alpha)];
    animations();
    HarnessFade *fade = [HarnessFade new];
    fade.froms = [NSMapTable strongToStrongObjectsMapTable];
    fade.completion = completion;
    [views enumerateObjectsUsingBlock:^(UIView *view, NSUInteger i, BOOL *stop) {
        if (view.alpha == before[i].doubleValue) return;
        CGFloat from = MAX(before[i].doubleValue, runningFrom(view).doubleValue);
        for (HarnessFade *running in sg_fades) {
            if (![running.froms objectForKey:view]) continue;
            [running.froms removeObjectForKey:view];
            running.superseded = YES;
        }
        [fade.froms setObject:@(from) forKey:view];
    }];
    [sg_fades addObject:fade];
    checkTurnStep(@"a fade begins");
}

static void deliverFades(NSUInteger count) {
    while (sg_fades.count && count--) {
        HarnessFade *fade = sg_fades.firstObject;
        [sg_fades removeObjectAtIndex:0];
        checkTurnStep(@"a fade ends");
        if (fade.completion) fade.completion(!fade.superseded);
        checkTurnStep(@"a fade's completion ran");
    }
}

static UIView *transcriptIn(UIView *host) { return nil; }
static void setAlone(BOOL alone, BOOL animated) { sg_alone = alone; }
static void forgetPreview(void) {}
static void leaveWide(UIView *host) {}
static void SGRPlayerCancelTrackMotion(void) {}
static void SGRPlayerLyricsChanged(void) {}
static void replaceCoverList(BOOL replaced) {}
static void fadeFloating(BOOL faded) {}

#include "lyrics-layout-production.inc"

// Issue #71: the AI DJ's header keeps its buttons on screen over the lyrics. With its live row reaching under where the
// grabber puts the thumbnail, the thumbnail stands 8 pt under the row and the title beside it clears the row too; with
// no live row (the ordinary header put away) the thumbnail stays 33 pt down (7 + 4 + 22 under the safe area's top).
static void checkLiveHeader(void) {
    UIView *player = [[HarnessShownPlayer alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    [player addSubview:sg_info.view];
    [player addSubview:sg_duration.view];
    artworkArea = CGRectMake(0, 106, 390, 444);
    artworkCover = CGRectMake(24, 150, 342, 342);
    sg_measuring = YES;
    SGRLyricsLayout put = layoutIn(player, NO);
    sg_liveRowBottom = 98;
    SGRLyricsLayout dj = layoutIn(player, NO);
    sg_measuring = NO;
    sg_liveRowBottom = -CGFLOAT_MAX;
    if (!put.ok || CGRectGetMinY(put.thumb) != 33)
        HARNESS_FAIL(@"no live header row: thumbnail %@, expected its top at 33", NSStringFromCGRect(put.thumb));
    CGFloat titleTop = CGRectGetMinY(sg_info.view.frame) + dj.lift;
    if (!dj.ok || CGRectGetMinY(dj.thumb) != 106 || titleTop < 98 || CGRectGetMinY(dj.stage) < CGRectGetMaxY(dj.thumb))
        HARNESS_FAIL(@"live header row to 98: thumbnail %@ (expected its top at 106), title top %.1f, lines from %.1f",
                     NSStringFromCGRect(dj.thumb), titleTop, CGRectGetMinY(dj.stage));
    NSLog(@"PASS thumbnail at 33 under the put-away header, at 106 under a live row to 98 with the title from %.1f", titleTop);
}

// Issue #71: the queue page's list carries the thumbnail and the title up with it. Under a live header row to 98 (the
// thumbnail resting at 106) they are gone by the time they reach the row rather than drawn over it; with the header put
// away they still fade over 40 pt, half seen 20 pt up.
static void checkQueueRide(void) {
    UIView *player = [[HarnessShownPlayer alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    [player addSubview:sg_info.view];
    [player addSubview:sg_duration.view];
    artworkArea = CGRectMake(0, 106, 390, 444);
    artworkCover = CGRectMake(24, 150, 342, 342);
    sg_open = YES;
    sg_queuePage = YES;
    sg_measuring = YES;
    SGRLyricsLayout put = layoutIn(player, NO);
    sg_liveRowBottom = 98;
    SGRLyricsLayout dj = layoutIn(player, NO);
    sg_measuring = NO;
    sg_liveRowBottom = -CGFLOAT_MAX;
    if (!put.ok || !dj.ok) HARNESS_FAIL(@"queue page has no layout: put away %d, live row %d", put.ok, dj.ok);
    sg_pageShift = 0;
    if (pageRideAlpha(dj) != 1) HARNESS_FAIL(@"queue at rest under a live row: alpha %.2f, expected 1", pageRideAlpha(dj));
    sg_pageShift = 20;
    if (fabs(pageRideAlpha(put) - 0.5) > 0.001)
        HARNESS_FAIL(@"put-away header, list 20 pt up: alpha %.2f, expected 0.50", pageRideAlpha(put));
    CGFloat titleRest = CGRectGetMinY(sg_info.view.frame) + dj.lift;
    for (CGFloat shift = 0.5; shift <= 104; shift += 0.5) {
        sg_pageShift = shift;
        CGFloat top = MIN(CGRectGetMinY(dj.thumb), titleRest) - shift;
        if (top < 98 && pageRideAlpha(dj) > 0)
            HARNESS_FAIL(@"live row to 98, list %.1f pt up: thumbnail and title from %.1f drawn at alpha %.2f", shift, top,
                         pageRideAlpha(dj));
    }
    sg_pageShift = 0;
    sg_open = NO;
    sg_queuePage = NO;
    NSLog(@"PASS the scrolled queue fades the thumbnail and title out before a live row's bottom, over 40 pt without one");
}

// Issue #95: the thumbnail and the title row keep where they are seen through a page turn until they are hidden. Turned
// from a queue scrolled 30 pt to the lines, they hold at 30 as the list goes on to 50 under them; turned back to the
// queue before they were hidden, they still hold at 30 rather than jump to 50, and ride at 50 once settled hidden. From
// a queue at rest, nothing holds.
static void checkHeldRide(void) {
    sg_open = YES;
    sg_queuePage = YES;
    sg_pageShift = 30;
    BOOL toLines = turnRide(NO, NO);
    CGFloat heldToLines = pageShift();
    sg_pageShift = 50;
    CGFloat underLines = pageShift();
    BOOL back = turnRide(YES, YES);
    CGFloat heldBack = pageShift();
    settleRide();
    CGFloat settled = pageShift();
    sg_pageShift = 0;
    BOOL fromRest = turnRide(NO, NO);
    CGFloat atRest = pageShift();
    sg_open = NO;
    sg_queuePage = NO;
    settleRide();
    if (!toLines || heldToLines != 30 || underLines != 30 || !back || heldBack != 30 || settled != 50 || fromRest || atRest != 0)
        HARNESS_FAIL(@"held ride: to the lines moves %d at %.0f, %.0f as the list goes on; back moves %d at %.0f, settled at %.0f; "
                     @"from rest moves %d at %.0f", toLines, heldToLines, underLines, back, heldBack, settled, fromRest, atRest);
    NSLog(@"PASS the thumbnail and title hold where they are seen through a turn and its reversal, and ride on once hidden");
}

// Issue #95: Spotify's artwork band reaches up behind its header row, which a phone's player puts away for the grabber.
// There the thumbnail stands 22 pt under the grabber's bottom (7 + 4 under the safe area's top) as the Music app's
// collapsed artwork does, not under the put-away row (8 pt under its bottom at 48, 45 pt under the grabber), and the
// lines start at its bottom. An iPad's header, stationary while its window resizes, still keeps it under the row.
static SGRLyricsLayout layoutUnderHeader(UIView *player) {
    UIViewController *header = [UIViewController new];
    header.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 48)];
    [player addSubview:header.view];
    [player addSubview:sg_info.view];
    [player addSubview:sg_duration.view];
    sg_header = header;
    artworkArea = CGRectMake(0, 0, 390, 550);
    artworkCover = CGRectMake(24, 150, 342, 342);
    sg_measuring = YES;
    SGRLyricsLayout l = layoutIn(player, NO);
    sg_measuring = NO;
    sg_header = nil;
    return l;
}

static void checkHeaderUnderGrabber(void) {
    SGRLyricsLayout phone = layoutUnderHeader([[HarnessShownPlayer alloc] initWithFrame:CGRectMake(0, 0, 390, 844)]);
    SGRLyricsLayout pad = layoutUnderHeader([[HarnessIPadPlayer alloc] initWithFrame:CGRectMake(0, 0, 390, 844)]);
    CGFloat grabberBottom = 7 + 4;
    if (!phone.ok || CGRectGetMinY(phone.thumb) - grabberBottom != 22 || CGRectGetMinY(phone.stage) != CGRectGetMaxY(phone.thumb))
        HARNESS_FAIL(@"phone, band behind the put-away header: thumbnail %@ (%.1f pt under the grabber, expected 22), lines from %.1f",
                     NSStringFromCGRect(phone.thumb), CGRectGetMinY(phone.thumb) - grabberBottom, CGRectGetMinY(phone.stage));
    if (!pad.ok || CGRectGetMinY(pad.thumb) != 48 + 8)
        HARNESS_FAIL(@"iPad, band behind the header to 48: thumbnail %@, expected its top at 56", NSStringFromCGRect(pad.thumb));
    NSLog(@"PASS thumbnail 22 pt under the grabber on a phone over its put-away header, under an iPad's header at 56");
}

// An iPad's player in a column in the middle of its window: the lines, the queue page and the lines alone take the title
// row's width. A phone's take the player's, whatever its row measures.
static void checkColumn(void) {
    CGRect placed = sg_info.view.frame;
    sg_info.view.frame = CGRectMake(150, 550, 400, 64);
    CGRect across[2][3];
    UIView *players[] = {[[HarnessIPadPlayer alloc] initWithFrame:CGRectMake(0, 0, 700, 844)],
                         [[HarnessShownPlayer alloc] initWithFrame:CGRectMake(0, 0, 700, 844)]};
    artworkArea = CGRectMake(150, 106, 400, 444);
    artworkCover = CGRectMake(174, 150, 352, 352);
    for (NSUInteger i = 0; i < 2; i++) {
        [players[i] addSubview:sg_info.view];
        [players[i] addSubview:sg_duration.view];
        sg_measuring = YES;
        SGRLyricsLayout lines = layoutIn(players[i], NO);
        sg_queuePage = YES;
        SGRLyricsLayout queue = layoutIn(players[i], NO);
        sg_queuePage = NO;
        HARNESS_CHECK(lines.ok && queue.ok);
        across[i][0] = lines.stage;
        across[i][1] = queue.stage;
        across[i][2] = aloneStage(players[i], lines);
        sg_measuring = NO;
    }
    sg_info.view.frame = placed;
    for (NSUInteger page = 0; page < 3; page++) {
        CGRect pad = across[0][page], phone = across[1][page];
        if (pad.origin.x != 150 || pad.size.width != 400) HARNESS_FAIL(@"iPad page %lu outside the column: %@", (unsigned long)page, NSStringFromCGRect(pad));
        if (phone.origin.x != 0 || phone.size.width != 700) HARNESS_FAIL(@"phone page %lu not the player's width: %@", (unsigned long)page, NSStringFromCGRect(phone));
    }
    NSLog(@"PASS lines, queue and lines alone keep to an iPad's column and to a phone's whole width");
}

// Issue #95: the page turns from the lines (A) to the queue (B) and back as the Music app's does: the page going fades
// out whole, where it stands as the stage is laid out for the other (the queue's stage starts 72 pt higher), before the
// one coming fades in, never both drawn; the one coming enters the stage readied and sized for it, is drawn only laid
// out on it, the queue with the room over its toggles it was readied for, and never moves. Readying the queue puts its
// list back at rest, so a queue turned back to before it was gone keeps where it was scrolled. Turned back and forth
// again before a turn ended, the last page asked for ends drawn whole, alone.
static NSUInteger sg_shownCount;
static const CGRect kLinesStage = {{0, 105}, {390, 400}}, kQueueStage = {{0, 33}, {390, 472}};
static const CGFloat kQueueHead = 88, kLinesHead = 12, kScrolled = 120;

static void (^readying(HarnessPage *page))(void) {
    return ^{
        page.readied = YES;
        page.head = page == sg_pageB ? kQueueHead : kLinesHead;
        page.offset = 0;
        [page setNeedsLayout];
    };
}

static void turnTo(HarnessPage *page, NSString *step) {
    BOOL queue = page == sg_pageB;
    turnStage((SGRStageTurn){
        .stage = sg_turnStage, .coming = page, .going = queue ? sg_pageA : sg_pageB, .comingIn = page.superview == sg_turnStage,
        .animated = YES,
        .place = ^{ sg_turnStage.frame = queue ? kQueueStage : kLinesStage; },
        .prepare = readying(page),
        .shown = ^{ sg_shownCount++; },
    });
    checkTurnStep(step);
}

static void expectScrolled(CGFloat offset, NSString *scenario) {
    if (sg_pageB.offset != offset) HARNESS_FAIL(@"%@: the queue's list at %.0f, expected %.0f", scenario, sg_pageB.offset, offset);
}

static void expectSettled(UIView *page, NSString *scenario) {
    deliverFades(NSUIntegerMax);
    UIView *other = page == sg_pageA ? sg_pageB : sg_pageA;
    if (page.superview != sg_turnStage || page.alpha != 1 || drawn(other) || other.superview == sg_turnStage || sg_shownCount != 1)
        HARNESS_FAIL(@"%@: the last page asked for in the stage %d at alpha %.2f, the other drawn %d, in the stage %d; shown %lu times",
                     scenario, page.superview == sg_turnStage, page.alpha, drawn(other), other.superview == sg_turnStage,
                     (unsigned long)sg_shownCount);
    sg_shownCount = 0;
}

static UIView *sg_turnRoot;   // the player holding the stage, kept for every turn check

static void checkPageTurn(void) {
    sg_turnRoot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    sg_turnRoot.traitOverrides.displayScale = 3;
    sg_turnStage = [[UIView alloc] initWithFrame:kLinesStage];
    [sg_turnRoot addSubview:sg_turnStage];
    sg_pageA = [[HarnessPage alloc] initWithFrame:CGRectMake(0, 0, 10, 10)];
    sg_pageB = [[HarnessPage alloc] initWithFrame:CGRectMake(0, -88, 390, 488)];
    sg_fades = [NSMutableArray array];
    sg_drawnFrames = [NSMapTable strongToStrongObjectsMapTable];
    turnStage((SGRStageTurn){.stage = sg_turnStage, .coming = sg_pageA, .going = sg_pageB, .prepare = readying(sg_pageA)});
    if (sg_pageA.superview != sg_turnStage || sg_pageA.alpha != 1 || sg_fades.count)
        HARNESS_FAIL(@"the page opening on A: in the stage %d at alpha %.2f with %lu fades", sg_pageA.superview == sg_turnStage,
                     sg_pageA.alpha, (unsigned long)sg_fades.count);
    checkTurnStep(@"opened on A");
    turnTo(sg_pageB, @"A to B");
    expectSettled(sg_pageB, @"A to B");
    expectScrolled(0, @"A to B");
    sg_pageB.offset = kScrolled;
    turnTo(sg_pageA, @"B to A");
    turnTo(sg_pageB, @"back to B while B fades out");
    expectSettled(sg_pageB, @"B to A to B before B was gone");
    expectScrolled(kScrolled, @"B to A to B before B was gone");
    turnTo(sg_pageA, @"B to A");
    deliverFades(1);
    turnTo(sg_pageB, @"back to B while A fades in");
    expectSettled(sg_pageB, @"B to A to B while A came in");
    expectScrolled(0, @"B to A to B while A came in");
    NSLog(@"PASS the page turn fades one page out where it stands before the other in, laid out and readied first, and "
          @"settles on the last asked for");

    // Another owner takes the stage while A fades out for B (the player widened into two columns, or closed): it puts A
    // back, whole, and the abandoned turn's completions leave it there.
    turnTo(sg_pageA, @"B to A");
    expectSettled(sg_pageA, @"B to A");
    turnTo(sg_pageB, @"A to B, taken over before A is gone");
    abandonStageTurn();
    sg_pageA.alpha = 1;
    sg_pageB.alpha = 1;
    [sg_pageB removeFromSuperview];
    sg_turnStage.frame = kLinesStage;
    sg_pageA.frame = sg_turnStage.bounds;
    [sg_drawnFrames removeAllObjects];
    checkTurnStep(@"taken over");
    deliverFades(NSUIntegerMax);
    if (sg_pageA.superview != sg_turnStage || sg_pageA.alpha != 1 || sg_shownCount)
        HARNESS_FAIL(@"taken over mid turn: A in the stage %d at alpha %.2f, the abandoned turn's arrival ran %lu times",
                     sg_pageA.superview == sg_turnStage, sg_pageA.alpha, (unsigned long)sg_shownCount);
    NSLog(@"PASS a stage taken over mid turn keeps what its new owner shows");
    turnTo(sg_pageB, @"close before queue enters");
    abandonStageTurn();
    clearStage(sg_turnStage);
    HARNESS_CHECK(!sg_turnStage.subviews.count && sg_pageA.alpha == 1 && sg_pageB.alpha == 1);
    [sg_drawnFrames removeAllObjects];
    sg_turnStage.frame = kLinesStage;
    turnStage((SGRStageTurn){.stage = sg_turnStage, .coming = sg_pageA, .going = sg_pageB, .prepare = readying(sg_pageA)});
    HarnessFade *abandoned = sg_fades.firstObject;
    [sg_fades removeObject:abandoned];
    checkTurnStep(@"reopened on lyrics");
    turnTo(sg_pageB, @"queue after reopening");
    expectSettled(sg_pageB, @"the new queue must not wait on a closed page");
    abandoned.completion(NO);
    HARNESS_CHECK(sg_pageB.superview == sg_turnStage && sg_pageB.alpha == 1 && !sg_pageA.superview);
    turnTo(sg_pageA, @"lyrics again");
    expectSettled(sg_pageA, @"lyrics again");
}

// Issue #95: the thumbnail and the title row, carried over the stage, move only once they are off the screen. Riding a
// queue scrolled 10 pt, they fade out with it as the page turns to the lines (to go back to rest); turned back to the
// queue before that fade out ended, its list now at 25, they keep at 10 until the fade out has really ended (their alpha
// reads 0 from its start), and only then go to 25 and fade back in with the queue.
static void carryTo(HarnessPage *page, BOOL moves, CGFloat shift, NSString *step) {
    BOOL queue = page == sg_pageB;
    UIView *carried = sg_carried;
    turnStage((SGRStageTurn){
        .stage = sg_turnStage, .coming = page, .going = queue ? sg_pageA : sg_pageB, .comingIn = page.superview == sg_turnStage,
        .animated = YES,
        .place = ^{ sg_turnStage.frame = queue ? kQueueStage : kLinesStage; },
        .prepare = readying(page),
        .carried = @[carried],
        .settle = moves ? ^{ carried.transform = CGAffineTransformMakeTranslation(0, -shift); } : nil,
        .arrive = ^{ carried.alpha = 1; },
        .shown = ^{ sg_shownCount++; },
    });
    checkTurnStep(step);
}

static void checkCarriedReversal(void) {
    sg_carried = [[UIView alloc] initWithFrame:CGRectMake(24, 33, 72, 72)];
    [sg_turnStage.superview addSubview:sg_carried];
    carryTo(sg_pageB, NO, 0, @"A to B, carrying the thumbnail");
    expectSettled(sg_pageB, @"A to B, carrying the thumbnail");
    // The list carries it 10 pt up, as it rides.
    sg_carried.transform = CGAffineTransformMakeTranslation(0, -10);
    [sg_drawnFrames removeObjectForKey:sg_carried];
    checkTurnStep(@"riding at 10");
    carryTo(sg_pageA, YES, 0, @"B to A, the thumbnail going back to rest");
    carryTo(sg_pageB, YES, 25, @"back to B before the thumbnail was hidden, the list at 25");
    expectSettled(sg_pageB, @"B to A to B carrying the thumbnail");
    if (sg_carried.transform.ty != -25 || sg_carried.alpha != 1)
        HARNESS_FAIL(@"the thumbnail ends at %.0f, alpha %.2f; expected 25 up, whole", -sg_carried.transform.ty, sg_carried.alpha);
    NSLog(@"PASS the thumbnail turned back mid fade out keeps where it is seen until it is hidden, then rides on");

    // The same reversal, then the lines asked for again before the queue's fade out ended, by a turn that moves nothing
    // over the stage (the player not measurable as the cover's cell is built again): the queue, its alpha reading 0,
    // stays in the stage until its own fade out has ended, and the lines come in only then.
    sg_carried.transform = CGAffineTransformMakeTranslation(0, -10);
    [sg_drawnFrames removeObjectForKey:sg_carried];
    checkTurnStep(@"riding at 10");
    carryTo(sg_pageA, YES, 0, @"B to A, the thumbnail going back to rest");
    carryTo(sg_pageB, YES, 25, @"back to B before the thumbnail was hidden");
    turnTo(sg_pageA, @"to A again before B was gone, moving nothing carried");
    expectSettled(sg_pageA, @"B to A to B to A before B was gone");
    [sg_carried removeFromSuperview];
    sg_carried = nil;
    NSLog(@"PASS a page fading out leaves the stage only once its own fade out has ended");
}

static void checkPausedPanels(UIView *host) {
    host.traitOverrides.displayScale = 3;
    artworkArea = CGRectMake(0, 106, 393, 444);
    artworkCover = CGRectMake(70.575, 196.575, 251.85, 251.85);
    sg_open = YES;
    UIView *thumb = [[UIView alloc] initWithFrame:artworkCover];
    for (NSNumber *queue in @[@NO, @YES, @NO]) {
        turnRide(queue.boolValue, NO);
        SGRLyricsLayout layout = layoutIn(host, NO);
        HARNESS_CHECK(layout.ok && fabs(thumbRadius(layout, NO) - 9.6) < 0.001);
        thumb.transform = pageThumbTransform(layout);
        placeTitleRow(layout);
        HARNESS_CHECK(fabs(thumb.frame.origin.x - 24) < 0.001 && fabs(thumb.frame.origin.y - 114) < 0.001 &&
                      fabs(thumb.frame.size.width - 72) < 0.001 && fabs(thumbRadius(layout, YES) * thumb.transform.a - 8) < 0.001);
        CGRect title = SGFrameIn(sg_titleElement, host);
        HARNESS_CHECK(title.origin.x == 112 && title.origin.y == 118 && CGRectGetMaxY(layout.stage) == 606);
    }
    sg_open = NO;
    placeTitleRow((SGRLyricsLayout){0});
    HARNESS_CHECK(CGRectEqualToRect(SGFrameIn(sg_titleElement, host), CGRectMake(24, 550, 260, 64)));
    NSLog(@"PASS paused panel round trip: sleeve corners, collapsed frame, title origin and clearance over duration");
}

static void checkReusedQueueRow(UIView *host) {
    sg_host = host;
    SGRPlayerLyricsOverlay *overlay = [SGRPlayerLyricsOverlay new];
    overlay.thumb = [UIView new];
    [host addSubview:overlay];
    objc_setAssociatedObject(host, &kOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    sg_open = sg_queuePage = YES;
    sg_pageLayout = layoutIn(host, NO);
    sg_pageShift = 80;
    ridePage();
    UIViewController *original = sg_info;
    UIView *title = sg_titleElement;
    HARNESS_CHECK(original.view.alpha == 0 && original.view.transform.ty < 0 && title.transform.tx > 0);
    [original.view.layer addAnimation:[CABasicAnimation animationWithKeyPath:@"opacity"] forKey:@"opacity"];
    sg_info = [UIViewController new];
    sg_info.view = [[UIView alloc] initWithFrame:original.view.bounds];
    sg_titleElement = [UIView new];
    [sg_info.view addSubview:sg_titleElement];
    ridePage();
    HARNESS_CHECK(original.view.alpha == 1 && ![original.view.layer animationForKey:@"opacity"] &&
                  CGAffineTransformIsIdentity(original.view.transform) && CGAffineTransformIsIdentity(title.transform));
    HARNESS_CHECK(sg_info.view.alpha == 0 && sg_info.view.transform.ty < 0);
    UIView *next = [UIView new];
    adoptLyricsHost(next);
    HARNESS_CHECK(sg_host == next && !sg_open && !sg_queuePage && !overlay.superview &&
                  sg_info.view.alpha == 1 && CGAffineTransformIsIdentity(sg_info.view.transform) &&
                  CGAffineTransformIsIdentity(sg_titleElement.transform));
    sg_info = original;
    sg_titleElement = title;
    objc_setAssociatedObject(host, &kOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @autoreleasepool {
        UIView *lost = [UIView new];
        adoptLyricsHost(lost);
        sg_open = sg_alone = sg_moving = YES;
        placeTitleRow(sg_pageLayout);
        HARNESS_CHECK(original.view.transform.ty < 0);
    }
    HARNESS_CHECK(!sg_host);
    adoptLyricsHost(host);
    HARNESS_CHECK(!sg_open && !sg_alone && !sg_moving && CGAffineTransformIsIdentity(original.view.transform) &&
                  CGAffineTransformIsIdentity(title.transform));
    sg_host = nil;
}

int main(void) {
    @autoreleasepool {
        UIView *host = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
        sg_info = [UIViewController new];
        sg_info.view = [[UIView alloc] initWithFrame:CGRectMake(0, 550, 393, 64)];
        sg_duration = [UIViewController new];
        sg_duration.view = [[UIView alloc] initWithFrame:CGRectMake(0, 614, 393, 40)];
        sg_titleElement = [[UIView alloc] initWithFrame:CGRectMake(24, 0, 260, 64)];
        [host addSubview:sg_info.view];
        [host addSubview:sg_duration.view];
        [sg_info.view addSubview:sg_titleElement];
        // Both sides of a native cover-page transition, plus the settled page.
        for (NSNumber *x in @[@0, @32, @(-62), @393, @(-393)]) {
            artworkArea = CGRectMake(x.doubleValue, 106, 393, 444);
            artworkCover = CGRectMake(x.doubleValue + 24, 150, 345, 345);
            SGRLyricsLayout layout = layoutIn(host, NO);
            // Lyrics start at the bottom of the collapsed cover (114 + 72),
            // and end 8 pt above the duration unit when there is no slider.
            CGRect expected = CGRectMake(0, 186, 393, 420);
            if (!layout.ok || !CGRectEqualToRect(layout.stage, expected)) {
                HARNESS_FAIL(@"artwork x=%@: lyric viewport %@, expected %@", x,
                             NSStringFromCGRect(layout.stage), NSStringFromCGRect(expected));
            }
        }
        NSLog(@"PASS lyric viewport stays at {0,186,393,420} throughout cover paging");
        checkPausedPanels(host);
        checkReusedQueueRow(host);
        // A newly laid-out row was not in the original fade set; it must stay hidden and wake only if it fits.
        UIView *volume = [UIView new];
        sg_alone = YES;
        SGRPlayerLyricsFadeView(volume, YES);
        if (volume.alpha != 0) HARNESS_FAIL(@"new volume row covers lyrics");
        sg_alone = NO;
        fadeControls(NO);
        if (volume.alpha != 1) HARNESS_FAIL(@"fitting volume row did not wake");
        sg_alone = YES;
        SGRPlayerLyricsFadeView(volume, YES);
        SGRPlayerLyricsFadeView(volume, NO);
        sg_alone = NO;
        fadeControls(NO);
        if (volume.alpha != 0) HARNESS_FAIL(@"volume without room woke over controls");
        NSLog(@"PASS volume created while lyrics are alone stays hidden and wakes only with room");
        checkLiveHeader();
        checkQueueRide();
        checkHeaderUnderGrabber();
        checkColumn();
        checkHeldRide();
        checkPageTurn();
        checkCarriedReversal();
    }
    return 0;
}
