// The mic button's glyph and gestures, with the fingers of ../../tabbar/touch.m: the Sing mark drawn at a pinned 2x
// display scale for each state and mode, the turning ring for every wait, a tap's brief turn of the ring on and its
// cleanup, a tap off, the press-and-swipe pill with its fill following the finger both ways and stepping over as sung,
// the pill going back on release and whenever the mic goes unseen or tucked, no words on the mic, and Reduce Motion.
#import <UIKit/UIKit.h>
#import "Redesigned/Lyrics/SGRSingButton.h"
#import "Shared/Sing/Sing.h"
#import "../../harness-wait.h"
#import "../../tabbar/touch.h"

void SGSingHarnessReduceMotion(BOOL reduce);
UIViewController *SGTopController(void);

static const CGFloat kPill = 176;   // the pill's height, pt

static void setState(SGSingState state) {
    [NSUserDefaults.standardUserDefaults setInteger:state forKey:@"state"];
    [NSNotificationCenter.defaultCenter postNotificationName:SGSingChangedNotification object:nil];
}

static UIButton *glyphButton(SGRSingButton *mic) { return [mic valueForKey:@"button"]; }
static UIImage *glyphOf(SGRSingButton *mic) { return glyphButton(mic).configuration.image; }
static CAShapeLayer *ringOf(SGRSingButton *mic) { return [mic valueForKey:@"ring"]; }
static BOOL starting(SGRSingButton *mic) { return [mic valueForKey:@"activation"] != nil; }
static BOOL expanded(SGRSingButton *mic) { return [[mic valueForKey:@"expanded"] boolValue]; }
static BOOL holding(SGRSingButton *mic) { return [[mic valueForKey:@"holding"] boolValue]; }
static BOOL hasCollapseTimer(SGRSingButton *mic) { return [mic valueForKey:@"collapseTimer"] != nil; }
static UIView *glassOf(SGRSingButton *mic) { return mic.subviews.firstObject; }
static UIView *trackOf(SGRSingButton *mic) { return [mic valueForKey:@"track"]; }
static UIView *fillOf(SGRSingButton *mic) { return [mic valueForKey:@"fill"]; }

static CGPoint middleOf(UIView *view) {
    return [view convertPoint:CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds)) toView:nil];
}

static void idle(NSTimeInterval seconds) {
    NSTimeInterval end = NSProcessInfo.processInfo.systemUptime + seconds;
    HarnessRunUntil(^BOOL { return NSProcessInfo.processInfo.systemUptime >= end; });
}

static BOOL sameColor(UIColor *a, UIColor *b) {
    UITraitCollection *dark = [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark];
    CGFloat ar, ag, ab, aa, br, bg, bb, ba;
    if (![[a resolvedColorWithTraitCollection:dark] getRed:&ar green:&ag blue:&ab alpha:&aa]) return NO;
    if (![[b resolvedColorWithTraitCollection:dark] getRed:&br green:&bg blue:&bb alpha:&ba]) return NO;
    return fabs(ar - br) < 0.01 && fabs(ag - bg) < 0.01 && fabs(ab - bb) < 0.01 && fabs(aa - ba) < 0.01;
}

static BOOL still(CALayer *layer) {
    if (layer.animationKeys.count) return NO;
    for (CALayer *sublayer in layer.sublayers) if (!still(sublayer)) return NO;
    return YES;
}

// Nothing of the shape's own place or size moving: the glass may animate its material on its own.
static BOOL shapeStill(UIView *view) {
    for (NSString *key in view.layer.animationKeys)
        if ([key hasPrefix:@"bounds"] || [key hasPrefix:@"position"]) return NO;
    return YES;
}

static BOOL near(float a, float b) { return fabsf(a - b) < 0.001f; }

static void visibleText(UIView *view, NSMutableArray<NSString *> *found) {
    if (view.hidden || view.alpha == 0) return;
    if ([view isKindOfClass:UILabel.class] && [(UILabel *)view text].length) [found addObject:[(UILabel *)view text]];
    for (UIView *subview in view.subviews) visibleText(subview, found);
}

static void checkNoWords(SGRSingButton *mic, NSString *what) {
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    visibleText(mic, found);
    if (found.count) HARNESS_FAIL(@"%@: the mic shows words: %@", what, found);
}

// What a glyph's alpha covers, in pixels.
typedef struct {
    double coverage;          // the sum of alpha, in whole pixels
    size_t opaque, edge;      // pixels fully covered, and partly
    size_t faint;             // pixels near 35% alpha
    CGRect ink;               // the box around every covered pixel
    size_t width, height;
    NSData *alpha;
} Ink;

static Ink inkOf(UIImage *image) {
    CGImageRef cg = image.CGImage;
    Ink ink = {.width = CGImageGetWidth(cg), .height = CGImageGetHeight(cg), .ink = CGRectNull};
    NSMutableData *alpha = [NSMutableData dataWithLength:ink.width * ink.height];
    CGContextRef context = CGBitmapContextCreate(alpha.mutableBytes, ink.width, ink.height, 8, ink.width, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    CGContextDrawImage(context, CGRectMake(0, 0, ink.width, ink.height), cg);
    CGContextRelease(context);
    const uint8_t *a = alpha.bytes;
    for (size_t y = 0; y < ink.height; y++) {
        for (size_t x = 0; x < ink.width; x++) {
            uint8_t value = a[y * ink.width + x];
            if (!value) continue;
            ink.coverage += value / 255.0;
            if (value == 255) ink.opaque++;
            else ink.edge++;
            if (abs((int)value - 89) <= 20) ink.faint++;
            ink.ink = CGRectUnion(ink.ink, CGRectMake(x, y, 1, 1));
        }
    }
    ink.alpha = alpha;
    return ink;
}

static Ink sg_guide;   // the mark as sung, for the swipes' marks to be told from

// The Sing mark, not a symbol: a template, square, on whole points in the circle, its ink centered and crisp.
static Ink checkMark(SGRSingButton *mic, NSString *what) {
    UIImage *image = glyphOf(mic);
    CGFloat side = mic.bounds.size.width;
    if (!image || image.isSymbolImage) HARNESS_FAIL(@"%@: no drawn Sing mark (%@)", what, image);
    if (image.renderingMode != UIImageRenderingModeAlwaysTemplate) HARNESS_FAIL(@"%@: the mark is not a template", what);
    if (image.scale != 2) HARNESS_FAIL(@"%@: drawn at %gx, not the pinned 2x", what, image.scale);
    CGSize size = image.size;
    if (size.width != size.height || size.width < 0.4 * side || size.width > 0.65 * side)
        HARNESS_FAIL(@"%@: a %@ mark in a %g pt circle", what, NSStringFromCGSize(size), side);
    if (fmod(side - size.width, 2) != 0) HARNESS_FAIL(@"%@: a %g pt mark sits off whole points in %g pt", what, size.width, side);
    Ink ink = inkOf(image);
    CGFloat dx = CGRectGetMidX(ink.ink) - ink.width / 2.0, dy = CGRectGetMidY(ink.ink) - ink.height / 2.0;
    // A pixel at 2x is half a point: the ink's middle within a point of the mark's.
    if (fabs(dx) > 2 || fabs(dy) > 2) HARNESS_FAIL(@"%@: ink off center by %.1f, %.1f px (%@)", what, dx, dy, NSStringFromCGRect(ink.ink));
    if (CGRectGetWidth(ink.ink) < 0.8 * ink.width || CGRectGetHeight(ink.ink) < 0.8 * ink.height)
        HARNESS_FAIL(@"%@: the ink fills only %@ of %zu px", what, NSStringFromCGRect(ink.ink), ink.width);
    // Drawn at its own resolution, solid pixels outnumber the antialiased rim; a scaled-up image is mostly rim.
    if (ink.opaque < ink.edge) HARNESS_FAIL(@"%@: blurred, %zu solid pixels to %zu edge", what, ink.opaque, ink.edge);
    return ink;
}

static void show(SGRSingButton *mic, SGSingState state, float level) {
    SGSetSingLevel(level);
    setState(state);
    [mic layoutIfNeeded];
}

static void checkGlyphs(SGRSingButton *mic) {
    UIColor *accent = UIColor.systemGreenColor;
    show(mic, SGSingStateOff, 1);
    Ink off = checkMark(mic, @"off");
    if (!sameColor(glyphButton(mic).tintColor, UIColor.whiteColor)) HARNESS_FAIL(@"off: tinted %@", glyphButton(mic).tintColor);
    show(mic, SGSingStateSinging, 1);
    Ink guide = checkMark(mic, @"as sung");
    if (!sameColor(glyphButton(mic).tintColor, accent)) HARNESS_FAIL(@"singing: tinted %@, not the accent", glyphButton(mic).tintColor);
    // Off has the head open, on has it solid: the same mark with less ink.
    if (!(off.coverage < guide.coverage) || [off.alpha isEqual:guide.alpha]) HARNESS_FAIL(@"off and on read alike: %.0f and %.0f px", off.coverage, guide.coverage);
    show(mic, SGSingStateSinging, 2);
    Ink vocals = checkMark(mic, @"vocals only");
    if (!(vocals.coverage > guide.coverage)) HARNESS_FAIL(@"vocals only is not bolder than as sung: %.0f and %.0f px", vocals.coverage, guide.coverage);
    show(mic, SGSingStateSinging, 0);
    Ink gone = checkMark(mic, @"vocals gone");
    if (!(gone.coverage < guide.coverage) || gone.faint < gone.width * gone.height / 100)
        HARNESS_FAIL(@"vocals gone has no faint sparkles: %.0f px against %.0f, %zu faint", gone.coverage, guide.coverage, gone.faint);
    if (guide.faint >= gone.faint) HARNESS_FAIL(@"as sung is as faint as vocals gone");
    show(mic, SGSingStateSinging, 0.5);
    if (![inkOf(glyphOf(mic)).alpha isEqual:guide.alpha]) HARNESS_FAIL(@"the vocals at half draw another mark than as sung");

    show(mic, SGSingStateNoModel, 1);
    checkMark(mic, @"no model");
    if (!sameColor(glyphButton(mic).tintColor, [UIColor.whiteColor colorWithAlphaComponent:0.7])) HARNESS_FAIL(@"no model: not dimmed");
    show(mic, SGSingStateWaiting, 1);
    checkMark(mic, @"waiting");
    if (!sameColor(glyphButton(mic).tintColor, [UIColor.whiteColor colorWithAlphaComponent:0.7])) HARNESS_FAIL(@"waiting: not dimmed");
    show(mic, SGSingStatePreparing, 1);
    checkMark(mic, @"preparing");
    if (ringOf(mic).opacity != 1) HARNESS_FAIL(@"preparing: no ring");
    // Every wait is the mark under the same turning ring: no symbol of its own.
    for (NSNumber *wait in @[@(SGSingStateBuffering), @(SGSingStateBehind)]) {
        show(mic, wait.integerValue, 0.5);
        NSString *what = [NSString stringWithFormat:@"state %@", wait];
        checkMark(mic, what);
        if (ringOf(mic).opacity != 1 || ringOf(mic).strokeEnd != 0.25f || ![ringOf(mic) animationForKey:@"turn"])
            HARNESS_FAIL(@"%@: no turning ring (opacity %g, turn %@)", what, ringOf(mic).opacity, [ringOf(mic) animationForKey:@"turn"]);
    }
    show(mic, SGSingStateUnavailable, 1);
    if (!glyphOf(mic).isSymbolImage || !sameColor(glyphButton(mic).tintColor, [UIColor.whiteColor colorWithAlphaComponent:0.5]))
        HARNESS_FAIL(@"unavailable: not the dimmed struck-through symbol");
    show(mic, SGSingStateFailed, 1);
    if (!glyphOf(mic).isSymbolImage || !sameColor(glyphButton(mic).tintColor, UIColor.systemYellowColor)) HARNESS_FAIL(@"failed: not the yellow warning");

    // The 38 pt circle has its own mark, on whole points and centered as well.
    SGRSingButton *small = [[SGRSingButton alloc] initWithFrame:CGRectMake(20, 200, 38, 38)];
    small.traitOverrides.displayScale = 2;
    [mic.superview addSubview:small];
    [small updateTraitsIfNeeded];
    show(small, SGSingStateSinging, 1);
    checkMark(small, @"38 pt");
    [small removeFromSuperview];
    sg_guide = guide;
    puts("PASS glyphs");
}

static void tapOn(SGRSingButton *mic) {
    SGHarnessTap(mic.window, middleOf(mic));
    HARNESS_AWAIT(SGSingOn());
}

// A tap from off: the ring turns at once and briefly, white over the mark, then gives way to the lit mark. From as
// sung, where Sing would rest, the tap turns the vocals down. The turn is timed from Sing's switching on, which the
// tap's start comes with, so however late the injected touch arrives is not counted.
static void checkTapOn(SGRSingButton *mic) {
    show(mic, SGSingStateOff, 1);
    __block NSTimeInterval started = 0;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGSingChangedNotification object:nil queue:nil
                                                               usingBlock:^(NSNotification *note) {
        if (!started && SGSingOn() && starting(mic)) started = NSProcessInfo.processInfo.systemUptime;
    }];
    tapOn(mic);
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    if (!started) HARNESS_FAIL(@"Sing came on with no start of the ring");
    HARNESS_CHECK(starting(mic) && ringOf(mic).opacity == 1);
    HARNESS_CHECK([ringOf(mic) animationForKey:@"turn"] != nil);
    HARNESS_CHECK(sameColor(glyphButton(mic).tintColor, UIColor.whiteColor));
    if (!near(SGSingLevel(), 0.15f)) HARNESS_FAIL(@"turned on from as sung at %.2f", SGSingLevel());
    HARNESS_AWAIT(!starting(mic));
    NSTimeInterval spun = NSProcessInfo.processInfo.systemUptime - started;
    if (spun < 0.3 || spun > 1) HARNESS_FAIL(@"the start turned for %.2f s", spun);
    HARNESS_CHECK(ringOf(mic).opacity == 0 && sameColor(glyphButton(mic).tintColor, UIColor.systemGreenColor));
    HARNESS_AWAIT(![ringOf(mic) animationForKey:@"turn"]);
    // From any other level the tap leaves the level alone.
    show(mic, SGSingStateOff, 0.4f);
    tapOn(mic);
    HARNESS_CHECK(near(SGSingLevel(), 0.4f));
    HARNESS_AWAIT(!starting(mic));
    puts("PASS tap on");
}

// Each way the start can be cut short leaves no timer and nothing turning.
static void startThen(SGRSingButton *mic, NSString *what, BOOL allStill, void (^cut)(void), void (^undo)(void)) {
    show(mic, SGSingStateOff, 1);
    tapOn(mic);
    NSTimer *timer = [mic valueForKey:@"activation"];
    if (!timer.valid) HARNESS_FAIL(@"%@: no start to cut", what);
    cut();
    if (starting(mic) || timer.valid) HARNESS_FAIL(@"%@: the start's timer outlived it", what);
    if ([ringOf(mic) animationForKey:@"turn"]) HARNESS_FAIL(@"%@: the ring still turns", what);
    if (allStill && (!still(ringOf(mic)) || !still(glyphButton(mic).layer)))
        HARNESS_FAIL(@"%@: still animating: ring %@, glyph %@", what, ringOf(mic).animationKeys, glyphButton(mic).layer.animationKeys);
    undo();
}

static void checkStartEnds(SGRSingButton *mic) {
    UIView *host = mic.superview;
    startThen(mic, @"resigning active", YES, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    }, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        // Back, the lit mark at once: no fade left over from before.
        HARNESS_CHECK(ringOf(mic).opacity == 0 && ![ringOf(mic) animationForKey:@"opacity"]);
        HARNESS_CHECK(sameColor(glyphButton(mic).tintColor, UIColor.systemGreenColor));
    });
    startThen(mic, @"the scene backgrounded", YES, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidEnterBackgroundNotification object:mic.window.windowScene];
    }, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidActivateNotification object:mic.window.windowScene];
        HARNESS_CHECK(ringOf(mic).opacity == 0);
    });
    startThen(mic, @"tucked", NO, ^{ mic.tucked = YES; }, ^{ mic.tucked = NO; });
    startThen(mic, @"out of the window", YES, ^{ [mic removeFromSuperview]; }, ^{ [host addSubview:mic]; });
    startThen(mic, @"tapped off", NO, ^{
        SGHarnessTap(mic.window, middleOf(mic));
        HARNESS_AWAIT(!SGSingOn());
    }, ^{
        HARNESS_CHECK(ringOf(mic).opacity == 0);
    });

    // Let go mid-start, it goes: nothing it started holds it.
    __weak SGRSingButton *gone;
    @autoreleasepool {
        SGRSingButton *other = [[SGRSingButton alloc] initWithFrame:CGRectMake(20, 300, 44, 44)];
        [host addSubview:other];
        [other layoutIfNeeded];
        setState(SGSingStateOff);
        [other performSelector:@selector(tapped)];
        HARNESS_CHECK(starting(other));
        [other removeFromSuperview];
        gone = other;
    }
    HARNESS_AWAIT(gone == nil);
    puts("PASS start cut short");
}

static void checkTapOff(SGRSingButton *mic) {
    show(mic, SGSingStateSinging, 1);
    SGHarnessTap(mic.window, middleOf(mic));
    HARNESS_AWAIT(!SGSingOn());
    HARNESS_CHECK(!starting(mic) && ringOf(mic).opacity == 0 && sameColor(glyphButton(mic).tintColor, UIColor.whiteColor));
    puts("PASS tap off");
}

// A finger down on the mic and moved up `rise` points in 10 pt moves, still down.
static UITouch *pressAndRise(SGRSingButton *mic, CGFloat rise) {
    CGPoint from = middleOf(mic);
    UITouch *touch = SGHarnessTouchDown(mic.window, from);
    for (CGFloat y = 10; y <= rise; y += 10) {
        idle(0.03);
        SGHarnessTouchMove(touch, CGPointMake(from.x, from.y - y));
    }
    return touch;
}

static void drag(SGRSingButton *mic, CGFloat dx, CGFloat dy) {
    CGPoint from = middleOf(mic);
    SGHarnessDrag(mic.window, from, CGPointMake(from.x + dx, from.y + dy), 0.25);
    // The drag's moves come on the main queue's clock: all of them, and the lift, are in by then.
    idle(0.4);
}

static void checkFill(SGRSingButton *mic, NSString *what) {
    CGFloat want = kPill * SGSingLevel() / 2, filled = fillOf(mic).frame.size.height;
    if (fabs(filled - want) > 0.5 || fabs(CGRectGetMaxY(fillOf(mic).frame) - trackOf(mic).bounds.size.height) > 0.5)
        HARNESS_FAIL(@"%@: fill %@ in %@ for %.2f", what, NSStringFromCGRect(fillOf(mic).frame), NSStringFromCGRect(trackOf(mic).bounds), SGSingLevel());
}

// Pressed and moved, the mic is the pill at once, with no hold: its glass standing on the mic's bottom edge, the level
// and its fill following the finger up and down and never at as sung. Let go, it is the mic again, Sing as it was.
static void checkPill(SGRSingButton *mic) {
    UIWindow *window = mic.window;
    CGFloat side = mic.bounds.size.width;
    show(mic, SGSingStateSinging, 0.5f);
    HARNESS_CHECK(!expanded(mic) && glassOf(mic).bounds.size.height == side && trackOf(mic).alpha == 0);
    checkNoWords(mic, @"the mic");
    CGPoint from = middleOf(mic);
    UITouch *touch = SGHarnessTouchDown(window, from);
    float last = SGSingLevel();
    for (CGFloat y = 10; y <= 100; y += 10) {
        idle(0.03);
        SGHarnessTouchMove(touch, CGPointMake(from.x, from.y - y));
        float level = SGSingLevel();
        if (near(level, 1)) HARNESS_FAIL(@"up %.0f pt the level is as sung", y);
        if (expanded(mic) && !(level > last)) HARNESS_FAIL(@"up %.0f pt the level stayed at %.2f", y, level);
        if (expanded(mic)) last = level;
    }
    if (!expanded(mic) || !(last > 1.5f)) HARNESS_FAIL(@"up 100 pt: pill %d at %.2f", expanded(mic), last);
    UIView *glass = glassOf(mic);
    if (![glass isKindOfClass:UIVisualEffectView.class] || glass.bounds.size.height != kPill || glass.bounds.size.width != side ||
        fabs(CGRectGetMaxY(glass.frame) - CGRectGetMaxY(mic.bounds)) > 0.5)
        HARNESS_FAIL(@"the pill's glass is %@ in the mic's %@", NSStringFromCGRect(glass.frame), NSStringFromCGRect(mic.bounds));
    HARNESS_CHECK(trackOf(mic).alpha == 1 && CGRectEqualToRect(trackOf(mic).frame, glass.frame));
    checkFill(mic, @"up");
    HARNESS_CHECK(sameColor(glyphButton(mic).tintColor, UIColor.blackColor));
    HARNESS_CHECK(ringOf(mic).opacity == 0);
    checkNoWords(mic, @"the pill");
    // Back down past the bottom: down every move, over as sung, to the vocals gone.
    for (CGFloat y = 90; y >= -80; y -= 10) {
        idle(0.03);
        SGHarnessTouchMove(touch, CGPointMake(from.x, from.y - y));
        float level = SGSingLevel();
        if (near(level, 1)) HARNESS_FAIL(@"down to %.0f pt the level is as sung", y);
        if (last > 0 && !(level < last)) HARNESS_FAIL(@"down to %.0f pt the level stayed at %.2f", y, level);
        last = level;
    }
    HARNESS_CHECK(SGSingLevel() == 0);
    checkFill(mic, @"down");
    HARNESS_CHECK(sameColor(glyphButton(mic).tintColor, UIColor.systemGreenColor));
    // A level moved from elsewhere while the pill shows moves its fill.
    SGSetSingLevel(0.5f);
    HARNESS_AWAIT(fabs(fillOf(mic).frame.size.height - kPill / 4) < 0.5);
    SGSetSingLevel(0);
    HARNESS_AWAIT(fillOf(mic).frame.size.height == 0);
    SGHarnessTouchUp(touch, CGPointMake(from.x, from.y + 80));
    // Auto-collapse: after finger lift, holding is NO, pill stays expanded with an active collapse timer.
    HARNESS_CHECK(expanded(mic) && !holding(mic) && hasCollapseTimer(mic));
    // While expanded, touches along the upper pill track are admitted and tapping adjusts the level.
    CGPoint upperTrack = [mic convertPoint:CGPointMake(side / 2, -kPill * 0.6) toView:nil];
    HARNESS_CHECK([[window hitTest:upperTrack withEvent:nil] isDescendantOfView:mic]);
    SGHarnessTap(window, upperTrack);
    HARNESS_AWAIT(SGSingLevel() > 1.0f);
    HARNESS_CHECK(expanded(mic) && hasCollapseTimer(mic) && !near(SGSingLevel(), 1.0f));
    // Wait for auto-collapse deadline (~2.4s).
    HARNESS_AWAIT(!expanded(mic));
    HARNESS_CHECK(!hasCollapseTimer(mic) && glassOf(mic).bounds.size.height == side && trackOf(mic).alpha == 0);
    HARNESS_AWAIT(shapeStill(glassOf(mic)) && still(trackOf(mic).layer));
    idle(0.2);
    HARNESS_CHECK(SGSingOn() && !starting(mic));
    // Retracted, the mic takes no touch above itself.
    CGPoint above = [mic convertPoint:CGPointMake(side / 2, -30) toView:nil];
    HARNESS_CHECK(![[window hitTest:above withEvent:nil] isDescendantOfView:mic]);

    // Peek briefly expands the pill and schedules auto-collapse; tapping bottom mic circle while expanded turns Sing off and collapses.
    [mic peekPill];
    HARNESS_CHECK(expanded(mic) && !holding(mic) && hasCollapseTimer(mic));
    SGHarnessTap(window, from);
    HARNESS_AWAIT(!SGSingOn() && !expanded(mic) && !hasCollapseTimer(mic));

    // A swipe right up is the vocals alone, a swipe right down the vocals gone; Sing stays on, no start.
    show(mic, SGSingStateSinging, 0.5f);
    drag(mic, 0, -250);
    HARNESS_CHECK(SGSingLevel() == 2 && SGSingOn() && !starting(mic));
    if (!(inkOf(glyphOf(mic)).coverage > sg_guide.coverage)) HARNESS_FAIL(@"swiped up, the mark is not the vocals alone");
    HARNESS_AWAIT(!expanded(mic));
    drag(mic, 0, 250);
    HARNESS_CHECK(SGSingLevel() == 0 && SGSingOn() && !starting(mic));
    HARNESS_AWAIT(!expanded(mic));

    // From off, a swipe moves the level and leaves Sing off: no tap, no start.
    show(mic, SGSingStateOff, 0.5f);
    drag(mic, 0, -60);
    HARNESS_AWAIT(!expanded(mic));
    idle(0.2);
    HARNESS_CHECK(SGSingLevel() > 0.5f && !SGSingOn() && !starting(mic));

    // Sideways is no swipe of the mic's.
    show(mic, SGSingStateSinging, 0.5f);
    drag(mic, -120, 0);
    idle(0.3);
    HARNESS_CHECK(near(SGSingLevel(), 0.5f) && !expanded(mic) && SGSingOn());

    // A finger held still is no hold to open anything: nothing shows, and let go it is a tap.
    UITouch *hold = SGHarnessTouchDown(window, from);
    idle(0.8);
    HARNESS_CHECK(!expanded(mic) && trackOf(mic).alpha == 0);
    SGHarnessTouchUp(hold, from);
    HARNESS_AWAIT(!SGSingOn());
    HARNESS_CHECK(near(SGSingLevel(), 0.5f));

    // Where Sing cannot run, a swipe says why as the tap does, and moves nothing.
    show(mic, SGSingStateUnavailable, 0.5f);
    drag(mic, 0, -70);
    HARNESS_AWAIT([SGTopController() isKindOfClass:UIAlertController.class]);
    HARNESS_CHECK(near(SGSingLevel(), 0.5f) && !SGSingOn() && !expanded(mic) && trackOf(mic).alpha == 0);
    [SGTopController() dismissViewControllerAnimated:NO completion:nil];
    HARNESS_AWAIT(![SGTopController() isKindOfClass:UIAlertController.class]);
    puts("PASS pill");
}

// VoiceOver's steps step over as sung as the finger does, and read the level.
static void checkVoiceOver(SGRSingButton *mic) {
    show(mic, SGSingStateSinging, 0.9f);
    [mic accessibilityIncrement];
    if (!near(SGSingLevel(), 1.1f)) HARNESS_FAIL(@"up from 0.9 to %.2f", SGSingLevel());
    HARNESS_CHECK([mic.accessibilityValue containsString:SGSingLevelText(SGSingLevel())]);
    [mic accessibilityDecrement];
    if (!near(SGSingLevel(), 0.9f)) HARNESS_FAIL(@"down from 1.1 to %.2f", SGSingLevel());
    show(mic, SGSingStateSinging, 2);
    [mic accessibilityIncrement];
    HARNESS_CHECK(SGSingLevel() == 2);
    puts("PASS VoiceOver");
}

// Each way the mic can go unseen or tucked under a finger takes the pill back at once and ends the finger's swipe.
static void pillThen(SGRSingButton *mic, NSString *what, BOOL allStill, void (^cut)(void), void (^undo)(void)) {
    show(mic, SGSingStateSinging, 0.5f);
    CGPoint from = middleOf(mic);
    UITouch *touch = pressAndRise(mic, 30);
    if (!expanded(mic)) HARNESS_FAIL(@"%@: no pill to cut", what);
    float level = SGSingLevel();
    cut();
    if (expanded(mic) || hasCollapseTimer(mic) || holding(mic) || glassOf(mic).bounds.size.height != mic.bounds.size.width || trackOf(mic).alpha != 0)
        HARNESS_FAIL(@"%@: the pill outlived it (%@)", what, NSStringFromCGRect(glassOf(mic).frame));
    if (allStill && (!still(glassOf(mic).layer) || !still(trackOf(mic).layer)))
        HARNESS_FAIL(@"%@: still animating: glass %@, track %@", what, glassOf(mic).layer.animationKeys, trackOf(mic).layer.animationKeys);
    SGHarnessTouchMove(touch, CGPointMake(from.x, from.y - 100));
    SGHarnessTouchUp(touch, CGPointMake(from.x, from.y - 100));
    idle(0.1);
    if (!near(SGSingLevel(), level) || expanded(mic)) HARNESS_FAIL(@"%@: the finger moved the level on to %.2f", what, SGSingLevel());
    undo();
}

static void checkPillEnds(SGRSingButton *mic) {
    UIView *host = mic.superview;
    pillThen(mic, @"resigning active", YES, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    }, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    });
    pillThen(mic, @"the scene backgrounded", YES, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidEnterBackgroundNotification object:mic.window.windowScene];
    }, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidActivateNotification object:mic.window.windowScene];
    });
    pillThen(mic, @"tucked", NO, ^{ mic.tucked = YES; }, ^{ mic.tucked = NO; });
    pillThen(mic, @"out of the window", YES, ^{ [mic removeFromSuperview]; }, ^{ [host addSubview:mic]; });
    HARNESS_CHECK(mic.userInteractionEnabled && glassOf(mic).bounds.size.height == mic.bounds.size.width);
    puts("PASS pill cut short");
}

// Under Reduce Motion the start is a quarter ring standing still, and the mic is the pill and the mic again at once.
static void checkReduceMotion(SGRSingButton *mic) {
    SGSingHarnessReduceMotion(YES);
    show(mic, SGSingStateOff, 1);
    tapOn(mic);
    CAShapeLayer *ring = ringOf(mic);
    HARNESS_CHECK(starting(mic) && ring.opacity == 1 && ring.strokeEnd == 0.25f && ![ring animationForKey:@"turn"]);
    HARNESS_AWAIT(!starting(mic));
    HARNESS_CHECK(ring.opacity == 0);
    show(mic, SGSingStateBehind, 0.5f);
    HARNESS_CHECK(ring.opacity == 1 && ring.strokeEnd == 0.25f && ![ring animationForKey:@"turn"]);
    show(mic, SGSingStateSinging, 0.5f);
    CGPoint from = middleOf(mic);
    UITouch *touch = pressAndRise(mic, 40);
    HARNESS_CHECK(expanded(mic) && holding(mic) && glassOf(mic).bounds.size.height == kPill && shapeStill(glassOf(mic)) && shapeStill(trackOf(mic)));
    SGHarnessTouchUp(touch, CGPointMake(from.x, from.y - 40));
    HARNESS_CHECK(expanded(mic) && !holding(mic) && hasCollapseTimer(mic));
    HARNESS_AWAIT(!expanded(mic));
    HARNESS_CHECK(!hasCollapseTimer(mic) && shapeStill(glassOf(mic)) && shapeStill(trackOf(mic)));
    HARNESS_CHECK(SGSingLevel() > 0.5f && !near(SGSingLevel(), 1));
    SGSingHarnessReduceMotion(NO);
    puts("PASS reduce motion");
}

void SGCheckSingButton(SGRSingButton *mic) {
    SGSingHarnessReduceMotion(NO);
    mic.traitOverrides.displayScale = 2;
    [mic updateTraitsIfNeeded];
    [mic setNeedsLayout];
    checkGlyphs(mic);
    checkTapOn(mic);
    checkStartEnds(mic);
    checkTapOff(mic);
    checkPill(mic);
    checkVoiceOver(mic);
    checkPillEnds(mic);
    checkReduceMotion(mic);
    NSLog(@"[harness] PASS sing button: glyphs, waits, tap on and off, start cleanup, pill, VoiceOver, pill cleanup, Reduce Motion");
    fflush(stdout);
    exit(0);
}
