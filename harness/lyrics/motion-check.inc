#import "Redesigned/Lyrics/SGRKaraokeInternal.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/LyricsMeanings/Meanings.h"

static const CGFloat kExpectedWhiteWaitingAlpha = 0.40;

@interface MotionPlayerPalette : NSObject
@end
@implementation MotionPlayerPalette
- (UIUserInterfaceStyle)style { return UIUserInterfaceStyleLight; }
- (UIColor *)primary { return UIColor.blackColor; }
- (UIColor *)secondary { return UIColor.darkGrayColor; }
@end

extern NSNumber *SGHarnessReducedMotion;

@interface SGRKaraokeView (MotionCheck)
- (void)showPress:(BOOL)down;
- (void)glideTo:(NSInteger)ms;
- (void)restyle;
- (CGFloat)topOfLine:(NSInteger)index;
- (CGFloat)heightOfLine:(NSUInteger)index;
- (void)showLinesInSight;
@end

static CAAnimation *motionFor(CALayer *layer, NSString *path) {
    for (NSString *key in layer.animationKeys) {
        CAPropertyAnimation *motion = (id)[layer animationForKey:key];
        if ([motion isKindOfClass:CAPropertyAnimation.class] && [motion.keyPath hasPrefix:path]) return motion;
    }
    return nil;
}

static UIView *firstMotionWord(SGRKaraokeLineView *row) {
    return [[row valueForKey:@"words"] firstObject];
}

static void wordMotionChecks(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:@{@"size": @32} forKey:SGRKeyLyricsLook];
    SGRLyricsLook look = SGRLyricsLookNow();
    SGRKaraokeLineView *(^render)(SGKaraokeLine *, double) = ^(SGKaraokeLine *line, double ms) {
        SGRKaraokeStyle *style = [[SGRKaraokeStyle alloc] initWithSize:32 order:@[@(SGRLyricsTextLyrics)]
                                                        pronunciation:NO translation:NO romanised:NO];
        SGRKaraokeLineView *row = [[SGRKaraokeLineView alloc] initWithLine:line width:400 style:style under:nil
                                                                   blurred:NO sweepsEstimates:YES];
        row.traitOverrides.displayScale = 2;
        row.active = YES;
        [row showTime:ms];
        return row;
    };
    SGKaraokeLine *held = sungLine(0, @"Hold");
    held.timing = SGKaraokeTimingWords;
    held.words.firstObject.end = held.end = 2400;
    CGAffineTransform original = firstMotionWord(render(held, 3400)).transform;
    check(look.motion == SGRLyricsMotionDefault && original.ty == -2.5 && original.a == 1,
          @"a pre-motion look keeps the original unscaled spring");
    held.backing = sungLine(0, @"Echo echo echo echo echo echo echo echo echo");
    SGRKaraokeLineView *legacy = render(held, 1200);
    UIView *legacyWord = firstMotionWord(legacy), *legacyBacking = [legacy valueForKey:@"backing"];
    CALayer *legacyLit = [[legacyWord valueForKey:@"lit"] layer];
    CGFloat (^edgeWidth)(CALayer *) = ^CGFloat(CALayer *lit) {
        CAGradientLayer *mask = (id)lit.mask;
        return mask.bounds.size.width * (1 - mask.locations[1].doubleValue);
    };
    CGFloat (^waiting)(UIView *) = ^CGFloat(UIView *word) {
        UILabel *letter = [[word valueForKey:@"dim"] subviews].firstObject;
        return CGColorGetAlpha(letter.textColor.CGColor);
    };
    check(legacyLit.shadowRadius == 6.75 && fabs(edgeWidth(legacyLit) - 22) < 0.01 &&
          fabs(waiting(legacyWord) - kExpectedWhiteWaitingAlpha) < 0.01 && fabs(legacyBacking.alpha - 0.8) < 0.01 &&
          [[firstMotionWord((id)legacyBacking) valueForKey:@"font"] pointSize] == 20,
          @"untuned controls use the default glow, feather, dim ink and backing");
    [defaults setObject:@{@"haloReach":@3, @"sweepEdge":@(-1), @"rise":@(NAN), @"lineTrail":@"slow",
                          @"waitingInk":@0, @"harmonyScale":@2, @"harmonyInk":@9, @"unknown":@1} forKey:SGRKeyLyricsLook];
    SGRLyricsLook fine = SGRLyricsLookNow();
    check(fine.haloReach == 2 && fine.sweepEdge == 0.1 && fine.rise == 0 && fine.lineTrail == 1 &&
          fine.waitingInk == 0.6 && fine.harmonyScale == 1.5 && fine.harmonyInk == 1.25,
          @"stored fine controls clamp invalid numbers and ignore non-numbers");
    fine.sweepEdge = 2;
    fine.harmonyInk = 0.6;
    SGRSetLyricsLook(fine, nil);
    SGRKaraokeLineView *tuned = render(held, 1200);
    UIView *wordNow = firstMotionWord(tuned), *child = [tuned valueForKey:@"backing"];
    CALayer *lit = [[wordNow valueForKey:@"lit"] layer];
    check(lit.shadowRadius == 13.5 && lit.shadowOpacity == legacyLit.shadowOpacity, @"spread widens only the halo");
    check(fabs(edgeWidth(lit) - 44) < 0.01, @"soft fill widens the gradient");
    check(wordNow.transform.ty == 0 && legacyWord.transform.ty < 0, @"zero lift leaves a sung word on its baseline");
    check(fabs(waiting(wordNow) - 0.24) < 0.01, @"waiting words dim without disappearing");
    check(fabs(child.alpha - 0.48) < 0.01, @"backing brightness acts on the backing row");
    check(child.bounds.size.height > legacyBacking.bounds.size.height &&
          fabs(CGRectGetMaxY(child.frame) - tuned.bounds.size.height) < 0.01,
          @"larger backing wraps and reserves the entire row height");
    held.backing = nil;
    for (NSUInteger i = 0; i < SGRLyricsLookPresetNames().count; i++) {
        SGRLyricsLook preset = SGRLyricsLookPreset(i);
        check(SGRLyricsLookPresetIndex(preset) == (NSInteger)i, @"a neutral fine look identifies its preset");
        preset.rise = 1.2;
        check(SGRLyricsLookPresetIndex(preset) == -1, @"changing only lift makes the preset custom");
    }
    look.motion = SGRLyricsMotionNatural;
    SGRSetLyricsLook(look, nil);
    SGKaraokeLine *mixed = sungLine(0, @"Go hold go go go");
    mixed.timing = SGKaraokeTimingWords;
    mixed.words[0].end = 160;
    mixed.words[1].end = 2900;
    for (NSUInteger i = 2; i < mixed.words.count; i++) {
        mixed.words[i].start = 2900 + (i - 2) * 160;
        mixed.words[i].end = mixed.words[i].start + 160;
    }
    mixed.end = mixed.words.lastObject.end;
    SGRKaraokeLineView *phrase = render(mixed, 160);
    CGAffineTransform shortRise = firstMotionWord(phrase).transform;
    [phrase showTime:3220];
    NSArray<UIView *> *words = [phrase valueForKey:@"words"];
    CGAffineTransform fast = words[3].transform;
    held.backing = sungLine(0, @"Echo");
    held.backing.timing = SGKaraokeTimingWords;
    held.backing.words.firstObject.end = held.backing.end = 2400;
    SGRKaraokeLineView *natural = render(held, 1200);
    CGAffineTransform lead = firstMotionWord(natural).transform;
    CGAffineTransform backing = firstMotionWord([natural valueForKey:@"backing"]).transform;
    check(lead.ty < shortRise.ty && shortRise.ty < fast.ty && fast.ty < 0 &&
          lead.a > shortRise.a && shortRise.a > fast.a, @"Natural softens equal short notes more in a rapid cluster after a hold");
    check(lead.ty < backing.ty && backing.ty < 0 && lead.a > backing.a, @"backing words move less than the lead");
    [natural showTime:2650];
    CGFloat settling = firstMotionWord(natural).transform.ty;
    [natural showTime:3000];
    check(lead.ty < settling && settling < 0 && CGAffineTransformIsIdentity(firstMotionWord(natural).transform)
          && isinf([natural nextMotionAt:3000]), @"a held note settles and releases the display clock");
    [natural showTime:1200];
    check(CGAffineTransformEqualToTransform(firstMotionWord(natural).transform, lead), @"backward seek restores the held pose");
    look.motion = SGRLyricsMotionExpressive;
    SGRSetLyricsLook(look, nil);
    SGRKaraokeLineView *expressive = render(held, 1200);
    CGAffineTransform peak = firstMotionWord(expressive).transform;
    check(peak.ty < lead.ty && peak.a > lead.a && SGRLyricsLookNow().size == 32,
          @"Expressive enhances a long note without changing text size");
    [expressive showTime:3000];
    CGFloat tail = firstMotionWord(expressive).transform.ty;
    check(peak.ty < tail && tail < 0 && [expressive nextMotionAt:3000] == 3000,
          @"Expressive keeps the clock moving past Natural's landing");
    [expressive showTime:3400];
    check(CGAffineTransformIsIdentity(firstMotionWord(expressive).transform) && isinf([expressive nextMotionAt:3400]),
          @"the extended tail releases the clock after landing");
    [expressive showTime:1200];
    SGHarnessReducedMotion = @YES;
    [expressive showTime:1400];
    UIView *word = firstMotionWord(expressive);
    BOOL still = CGAffineTransformIsIdentity(word.transform);
    for (UIView *letter in [[word valueForKey:@"lit"] subviews]) still &= CGAffineTransformIsIdentity(letter.transform);
    check(still, @"enabling Reduce Motion lands the active word and its letters");
    SGHarnessReducedMotion = @NO;
    held.timing = SGKaraokeTimingLine;
    CGAffineTransform estimated = firstMotionWord(render(held, 1200)).transform;
    check(estimated.ty > lead.ty && estimated.a == 1, @"estimated words avoid long-note emphasis");
    [defaults removeObjectForKey:SGRKeyLyricsLook];
}

static void cueChecks(UIView *host) {
    SGRKaraokeBreakView *cue = [[SGRKaraokeBreakView alloc] initWithFont:[UIFont systemFontOfSize:32]];
    [cue setInk:UIColor.whiteColor];
    cue.traitOverrides.displayScale = 2;
    cue.frame = CGRectMake(0, 0, 320, 44);
    [host addSubview:cue];
    NSArray<CALayer *> *dots = [cue valueForKey:@"dots"];
    CALayer *group = [cue valueForKey:@"group"];
    NSUInteger (^litAt)(double) = ^NSUInteger(double ms) {
        [cue showTime:ms running:NO at:CACurrentMediaTime()];
        [CATransaction flush];
        NSUInteger mask = 0;
        for (NSUInteger i = 0; i < dots.count; i++)
            if (dots[i].presentationLayer.opacity > 0.95) mask |= 1 << i;
        return mask;
    };
    [cue playFrom:1000 to:21000];
    check(litAt(18000) == 0 && group.presentationLayer.opacity > 0.95 && litAt(18600) == 1 &&
          litAt(19200) == 3 && litAt(19800) == 7 && group.presentationLayer.opacity > 0.95,
          @"a long break saves three distinct cues for the lead-in");
    litAt(20500);
    check(group.presentationLayer && group.presentationLayer.opacity < 0.01, @"the cue is gone at row collapse");
    double halfSpeedFrameMs = 500.0 / 120;
    litAt(18380);
    float first = dots.firstObject.presentationLayer.opacity;
    litAt(18380 + halfSpeedFrameMs);
    float second = dots.firstObject.presentationLayer.opacity;
    litAt(18380 + 2 * halfSpeedFrameMs);
    check(first < second && second < dots.firstObject.presentationLayer.opacity,
          @"the first cue advances on consecutive 120 Hz frames at half speed");
    litAt(18380);
    check(fabs(dots.firstObject.presentationLayer.opacity - first) < 0.001,
          @"a paused seek of less than ten milliseconds rewinds the visible cue");
    cue.rightToLeft = YES;
    [cue playFrom:1000 to:8000];
    SGHarnessReducedMotion = @YES;
    check(litAt(5600) == 4 && litAt(6200) == 6 && litAt(6800) == 7 && litAt(5600) == 4 &&
          CATransform3DIsIdentity(group.presentationLayer.transform),
          @"RTL cues rewind in reading order without scaling under Reduce Motion");
    SGHarnessReducedMotion = @NO;
    [cue removeFromSuperview];
}

static void motionChecks(UIWindow *window) {
    extern void SGHarnessPause(BOOL);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray *keys = @[SGRKeyLyricsTranslation, SGRKeyLyricsTextOrder, SGRKeyLyricsPronunciation, SGKeyLyricsRomanised, SGRKeyLyricsLook,
                      SGRKeyLyricsOptionsStyle, SGRKeyLyricsTimestampStyle, SGRKeyLyricsBreakLabels];
    NSDictionary *saved = [defaults dictionaryWithValuesForKeys:keys];
    [defaults removeObjectForKey:SGRKeyLyricsOptionsStyle];
    [defaults removeObjectForKey:SGRKeyLyricsTimestampStyle];
    [defaults setObject:@[@"lyrics", @"pronunciation", @"translation"] forKey:SGRKeyLyricsTextOrder];
    for (NSString *key in @[SGRKeyLyricsTranslation, SGRKeyLyricsPronunciation, SGKeyLyricsRomanised])
        [defaults setBool:NO forKey:key];
    SGHarnessReducedMotion = @NO;
    wordMotionChecks();
    SGHarnessPlayingTrack = @"motion";
    SGKaraokeLine *first = sungLine(84000, @"First");
    first.translation = @"Uno";
    first.pronunciation = sungLine(84000, @"Reading");
    NSMutableArray *lines = [NSMutableArray arrayWithObjects:first, sungLine(86000, @"Second"), nil];
    ((SGKaraokeLine *)lines[1]).translation = [@"Word " stringByPaddingToLength:2000 withString:@"Word " startingAtIndex:0];
    for (NSInteger i = 0; i < 48; ++i) {
        SGKaraokeLine *line = sungLine(3723000 + i * 2000, @"Later");
        line.translation = @"Another verse";
        line.pronunciation = sungLine(line.start, @"Spoken reading");
        [lines addObject:line];
    }
    SGKaraokeKeepLines(SGHarnessPlayingTrack, lines);
    SGHarnessStartClock(84100, 0, -1, 0);
    SGHarnessPause(YES);
    UIViewController *root = [UIViewController new];
    window.rootViewController = root;
    [window makeKeyAndVisible];
    cueChecks(root.view);
    SGRKaraokeView *view = [[SGRKaraokeView alloc] initWithFrame:CGRectMake(0, 0, 560, 320)];
    view.traitOverrides.displayScale = 2;
    [root.view addSubview:view];
    autoTick(view);
    UIScrollView *scroll = [view valueForKey:@"scroll"];
    UIView *(^row)(NSInteger) = ^UIView *(NSInteger i) { return [view valueForKey:@"shown"][@(i)]; };
    HARNESS_AWAIT(!view.hidden && row(2) && (row(0).accessibilityTraits & UIAccessibilityTraitSelected));
    void (^style)(NSString *, NSInteger) = ^(NSString *key, NSInteger mode) {
        SGSetInt(key, mode);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerElementChanged object:key];
        [view layoutIfNeeded];
    };
    UIView *box = [view valueForKey:@"extrasBox"];
    UIButton *options = [view valueForKey:@"extras"];
    check(SGRIsGlassShape(box.subviews.firstObject) && [view.accessibilityElements containsObject:box],
          @"lyrics options default to accessible glass");
    style(SGRKeyLyricsOptionsStyle, 1);
    [view refreshGlass];
    check(!SGRIsGlassShape(box.subviews.firstObject) && CGColorGetAlpha(options.backgroundColor.CGColor) == 0 &&
          options.menu && options.showsMenuAsPrimaryAction && options.accessibilityLabel.length &&
          [view.accessibilityElements containsObject:box] && [view hitTest:box.center withEvent:nil] == options,
          @"bare options keep the accessible menu active after refreshing glass");
    view.extrasHidden = YES;
    check(!options.alpha && !box.userInteractionEnabled, @"bare options tuck with playback controls");
    CGPoint formerOptionsCenter = box.center;
    style(SGRKeyLyricsOptionsStyle, 2);
    view.extrasHidden = NO;
    check(box.hidden && ![view.accessibilityElements containsObject:box],
          @"hidden options stay absent when controls return");
    UIView *scrollHit = [view hitTest:formerOptionsCenter withEvent:nil];
    check([scrollHit isDescendantOfView:scroll],
          [NSString stringWithFormat:@"scrolling can start where hidden options were: %@ hit %@", NSStringFromCGPoint(formerOptionsCenter), scrollHit]);
    style(SGRKeyLyricsOptionsStyle, 0);
    check(!box.hidden && options.alpha == 1 && box.userInteractionEnabled && SGRIsGlassShape(box.subviews.firstObject),
          @"glass options return after hiding");
    CGFloat top = CGRectGetMinY(row(0).frame);
    CGFloat departingTop = CGRectGetMinY(row(2).frame);
    CFTimeInterval held = [scroll.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    scroll.layer.speed = 0;
    scroll.layer.timeOffset = held;
    [defaults setBool:YES forKey:SGRKeyLyricsTranslation];
    [defaults setBool:YES forKey:SGRKeyLyricsPronunciation];
    [view restyle];
    HARNESS_AWAIT(extrasLabel(row(0), @"Uno") && row(1));
    check([motionFor(row(1).layer, @"position") isKindOfClass:CASpringAnimation.class] &&
          fabs(CGRectGetMinY(row(0).frame) - top) < 1 && motionFor(extrasLabel(row(0), @"Uno").layer, @"opacity"),
          @"translation and reading spring the next row while the sung words stay pinned");
    [CATransaction flush];
    [view showLinesInSight];
    CALayer *departing = row(2).layer.presentationLayer;
    check(departing && CGRectGetMinY(row(2).frame) > 2 * CGRectGetHeight(scroll.bounds) &&
          CGRectIntersectsRect(scroll.bounds, departing.frame) && fabs(CGRectGetMinY(departing.frame) - departingTop) < 1,
          @"an initially visible verse keeps its starting position even when its destination is several screens away");
    scroll.layer.timeOffset = held + 0.06;
    [CATransaction flush];
    UILabel *inserting = extrasLabel(row(0), @"Uno");
    CALayer *appearing = inserting.layer.presentationLayer;
    CGFloat initialY = appearing.position.y, initialAlpha = appearing.opacity, fullAlpha = inserting.alpha;
    UIView *outgoing = row(0);
    [defaults setBool:NO forKey:SGRKeyLyricsTranslation];
    [view restyle];
    HARNESS_AWAIT(row(0) && row(0) != outgoing);
    [CATransaction flush];
    UILabel *leaving = extrasLabel(row(0), @"Uno");
    CALayer *removing = leaving.layer.presentationLayer;
    check(initialAlpha > 0 && initialAlpha < fullAlpha && removing &&
          [motionFor(leaving.layer, @"position") isKindOfClass:CASpringAnimation.class] &&
          fabs(removing.position.y - initialY) < 1 && fabs(removing.opacity - initialAlpha) < 0.02,
          @"removal springs from the partially revealed translation's displayed position and opacity");
    scroll.layer.timeOffset = held + 0.10;
    [CATransaction flush];
    CGFloat reverseY = leaving.layer.presentationLayer.position.y, reverseAlpha = leaving.layer.presentationLayer.opacity;
    outgoing = row(0);
    [defaults setBool:YES forKey:SGRKeyLyricsTranslation];
    [view restyle];
    HARNESS_AWAIT(row(0) && row(0) != outgoing);
    [CATransaction flush];
    CALayer *resuming = extrasLabel(row(0), @"Uno").layer.presentationLayer;
    check(reverseAlpha > 0 && reverseAlpha < initialAlpha && resuming &&
          fabs(resuming.position.y - reverseY) < 1 && fabs(resuming.opacity - reverseAlpha) < 0.02 && !leaving.superview,
          @"reinsertion resumes the departing translation without flashing or keeping its old view");
    scroll.layer.speed = 1;
    scroll.layer.timeOffset = 0;
    HARNESS_AWAIT(!row(2));
    check(CGRectGetMinY(row(1).frame) < CGRectGetMaxY(scroll.bounds), @"settled reflow retires the offscreen verse but retains the visible neighbour");
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    UILabel *time = [view valueForKey:@"browseTime"];
    check(!motionFor(row(1).layer, @"position") && [time.text isEqual:@"1:24"] && time.alpha == 1 &&
          !time.isAccessibilityElement && !time.userInteractionEnabled, @"drag settles reflow and shows a passive minute timestamp");
    view.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    [view layoutSubviews];
    BOOL clear = CGRectContainsRect(view.safeAreaLayoutGuide.layoutFrame, time.frame) && CGRectGetMaxX(time.frame) < 280;
    for (NSString *name in @[@"extrasBox", @"sing", @"statusBox"]) {
        UIView *control = [view valueForKey:name];
        if (control) clear &= !CGRectIntersectsRect(control.frame, time.frame);
    }
    check(clear, @"RTL landscape timestamp stays inside the safe area away from corner controls");
    UIView *timestampPlate = [view valueForKey:@"browsePlate"];
    check(SGRIsGlassShape(timestampPlate.subviews.firstObject) && CGRectEqualToRect(timestampPlate.frame, time.frame) && !timestampPlate.userInteractionEnabled,
          @"passive glass follows the timestamp in RTL");
    style(SGRKeyLyricsTimestampStyle, 1);
    check(!timestampPlate.superview && CGColorGetAlpha(time.backgroundColor.CGColor) == 0 && time.alpha == 1 &&
          CGRectEqualToRect(timestampPlate.frame, time.frame), @"bare timestamp stays aligned during browsing");
    style(SGRKeyLyricsTimestampStyle, 2);
    check(!time.alpha && !box.hidden, @"hiding a visible timestamp leaves options alone");
    style(SGRKeyLyricsTimestampStyle, 0);
    timestampPlate = [view valueForKey:@"browsePlate"];
    check(time.alpha == 1 && [time.text isEqual:@"1:24"] && SGRIsGlassShape(timestampPlate.subviews.firstObject),
          @"glass timestamp returns on the same verse");
    SGHarnessReducedMotion = @YES;
    [defaults setBool:NO forKey:SGRKeyLyricsTranslation];
    [view restyle];
    HARNESS_AWAIT(row(0) && !extrasLabel(row(0), @"Uno") && row(2));
    check(!motionFor(row(1).layer, @"position") && extrasLabel(row(0), @"Reading"),
          @"Reduce Motion removes translation without springing the remaining reading");
    scroll.contentOffset = CGPointMake(0, CGRectGetMinY(row(2).frame) + 1);
    check([time.text isEqual:@"1:02:03"], @"scroll advances the timestamp to hours");
    [view followSong];
    check(!time.alpha && !motionFor(scroll.layer, @"bounds") && !scroll.contentOffset.y,
          @"Reduce Motion follows immediately and hides the timestamp");
    SGHarnessReducedMotion = @NO;
    [CATransaction flush];
    HARNESS_AWAIT(row(1) && row(1).layer.presentationLayer);
    SGHarnessTap *tap = [SGHarnessTap new];
    tap.point = [scroll convertPoint:CGPointMake(CGRectGetMidX(row(1).frame), CGRectGetMidY(row(1).frame)) toView:nil];
    id realTap = [view valueForKey:@"tap"];
    [view setValue:tap forKey:@"tap"];
    CGAffineTransform dim = row(1).transform;
    [view showPress:YES];
    CALayer *plate = [view valueForKey:@"pressPlate"];
    check(plate && plate.superlayer == row(1).layer && CGAffineTransformEqualToTransform(dim, row(1).transform),
          @"touch-down lights the dim row without changing its scale");
    [view showPress:NO];
    check(!plate.superlayer, @"touch cancellation clears the highlight");
    [view showPress:YES];
    plate = [view valueForKey:@"pressPlate"];
    [view setValue:realTap forKey:@"tap"];
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    check(plate && !plate.superlayer && CGAffineTransformEqualToTransform(dim, row(1).transform),
          @"beginning a drag releases the press without resetting the dim transform");
    scroll.contentOffset = CGPointMake(0, 50);
    [view followSong];
    check([motionFor(scroll.layer, @"bounds") isKindOfClass:CASpringAnimation.class] &&
          !motionFor(row(1).layer, @"position") && !time.alpha && motionFor(time.layer, @"opacity"),
          @"automatic return has just the viewport spring and fades the timestamp");
    held = [scroll.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    scroll.layer.speed = 0;
    scroll.layer.timeOffset = held;
    [CATransaction flush];
    scroll.layer.timeOffset = held + 0.08;
    [CATransaction flush];
    CGFloat boundaryY = row(1).layer.presentationLayer.position.y - scroll.layer.presentationLayer.bounds.origin.y;
    [view arrangeAt:86000 glide:NO];
    [CATransaction flush];
    CGFloat advancedY = row(1).layer.presentationLayer.position.y - scroll.layer.presentationLayer.bounds.origin.y;
    check(fabs(boundaryY - advancedY) < 1 && fabs(row(1).center.y - advancedY) > 1 &&
          (row(1).accessibilityTraits & UIAccessibilityTraitSelected), @"a focus advance during return preserves the displayed stack");
    scroll.layer.speed = 1;
    scroll.layer.timeOffset = 0;
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    check(!motionFor(scroll.layer, @"bounds") && time.alpha == 1, @"re-grabbing interrupts the viewport spring");
    scroll.contentOffset = CGPointMake(0, 50);
    [view glideTo:86000];
    check(motionFor(scroll.layer, @"bounds") && !motionFor(row(1).layer, @"position") && !time.alpha,
          @"tap during browse returns on one spring");
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    SGHarnessReducedMotion = @YES;
    [view followSong];
    SGHarnessReducedMotion = @NO;
    [view arrangeAt:84100 glide:NO];
    [CATransaction flush];
    CAAnimation *lead = motionFor(row(0).layer, @"position"), *later = motionFor(row(1).layer, @"position");
    check(lead && later && later.beginTime > lead.beginTime, @"normal playback still staggers the following row");
    for (NSNumber *paused in @[@YES, @NO]) {
        SGHarnessPause(paused.boolValue);
        [scroll.delegate scrollViewWillBeginDragging:scroll];
        NSInteger target = paused.boolValue ? 30 : 10;
        scroll.contentOffset = CGPointMake(0, [view topOfLine:target] - 120);
        [CATransaction flush];
        HARNESS_AWAIT(row(target - 1) && row(target) && row(target + 1));
        UIView *above = row(target - 1), *tapped = row(target), *below = row(target + 1);
        [view glideTo:((SGKaraokeLine *)lines[target]).start];
        BOOL populated = row(target - 1) == above && row(target) == tapped && row(target + 1) == below;
        [CATransaction flush];
        [view showLinesInSight];
        check(populated && row(target - 1) == above && row(target) == tapped && row(target + 1) == below &&
              (tapped.accessibilityTraits & UIAccessibilityTraitSelected),
              paused.boolValue ? @"distant paused seek keeps visible neighbours through rebase" :
                                 @"distant playing seek keeps visible neighbours through rebase");
    }
    SGHarnessPause(YES);
    SGHarnessStartClock(3739000, 0, -1, 0);
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    scroll.contentOffset = CGPointMake(0, [view topOfLine:20] + 6);
    HARNESS_AWAIT(row(20) && row(21));
    [CATransaction flush];
    CGFloat (^baseline)(NSInteger) = ^CGFloat(NSInteger index) {
        UILabel *label = extrasLabel(row(index), @"Later");
        CALayer *layer = label.layer.presentationLayer;
        if (!layer || !view.layer.presentationLayer) return NAN;
        return [layer convertPoint:CGPointMake(0, label.font.ascender) toLayer:view.layer.presentationLayer].y;
    };
    CGFloat pinned = baseline(20);
    BOOL stable = [time.text isEqual:@"1:02:39"] && pinned > 0 && CGRectGetMinY(row(20).frame) < scroll.contentOffset.y;
    held = [scroll.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    scroll.layer.speed = 0;
    scroll.layer.timeOffset = held;
    void (^toggle)(NSString *, BOOL, NSInteger) = ^(NSString *key, BOOL on, NSInteger index) {
        UIView *before = row(index);
        [defaults setBool:on forKey:key];
        [view restyle];
        HARNESS_AWAIT(row(index) && before != row(index));
        [CATransaction flush];
        scroll.layer.timeOffset += 0.06;
        [CATransaction flush];
    };
    for (NSNumber *on in @[@YES, @NO, @YES]) {
        toggle(SGRKeyLyricsTranslation, on.boolValue, 20);
        stable &= fabs(baseline(20) - pinned) < 1 && [time.text isEqual:@"1:02:39"] && time.alpha == 1;
    }
    check(stable, @"rapid translation reversals keep the clipped original baseline and timestamp far from the top");
    UILabel *original = extrasLabel(row(20), @"Later");
    scroll.contentOffset = CGPointMake(0, CGRectGetMaxY([original convertRect:original.bounds toView:scroll]) + 3);
    [CATransaction flush];
    CGFloat nextBaseline = baseline(21);
    NSString *beforeTime = time.text;
    CGFloat clipped = CGRectGetMaxY(row(20).frame) - scroll.contentOffset.y;
    CGFloat shift = row(21).layer.presentationLayer.position.y - row(21).center.y;
    toggle(SGRKeyLyricsTranslation, NO, 21);
    CGFloat afterTranslation = baseline(21);
    NSString *translatedTime = time.text;
    toggle(SGRKeyLyricsPronunciation, NO, 21);
    check(clipped > 0 && fabs(shift) > 1 && [beforeTime isEqual:@"1:02:41"] && [translatedTime isEqual:@"1:02:41"] &&
          [time.text isEqual:@"1:02:41"] && fabs(afterTranslation - nextBaseline) < 1 && fabs(baseline(21) - nextBaseline) < 1,
          [NSString stringWithFormat:@"a clipped preceding aside cannot take the next original's browse anchor on removal (clip %.2f shift %.2f, %@ %.2f → %@ %.2f → %@ %.2f)",
           clipped, shift, beforeTime, nextBaseline, translatedTime, afterTranslation, time.text, baseline(21)]);
    CALayer *moving = row(22).layer.presentationLayer;
    scroll.contentOffset = CGPointMake(0, CGRectGetMinY(moving.frame) + 4);
    [CATransaction flush];
    CGFloat returningY = baseline(22);
    BOOL displaced = fabs(moving.position.y - row(22).center.y) > 1 && [time.text isEqual:@"1:02:43"];
    [view followSong];
    [CATransaction flush];
    check(displaced && fabs(baseline(22) - returningY) < 1,
          @"starting a return from a moving original counts the reflow displacement once");
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    scroll.layer.speed = 1;
    scroll.layer.timeOffset = 0;
    HARNESS_AWAIT(!motionFor(row(22).layer, @"position"));
    scroll.contentOffset = CGPointMake(0, [view topOfLine:43] - 40);
    HARNESS_AWAIT(row(43) && !row(11));
    BOOL (^covered)(CGFloat) = ^BOOL(CGFloat offset) {
        BOOL intersects = NO;
        for (NSUInteger i = 0; i < lines.count; i++) {
            CGFloat y = [view topOfLine:i];
            if (y >= offset + scroll.bounds.size.height || y + [view heightOfLine:i] <= offset) continue;
            if (row(i).superview != scroll) return NO;
            intersects = YES;
        }
        return intersects;
    };
    held = [scroll.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    scroll.layer.speed = 0;
    scroll.layer.timeOffset = held;
    [view followSong];
    [CATransaction flush];
    CGFloat initialOffset = scroll.layer.presentationLayer.bounds.origin.y;
    check(initialOffset > scroll.bounds.size.height && covered(0) && covered(initialOffset),
          @"a distant automatic return populates its destination and starting viewport together");
    BOOL filled = YES, aligned = YES;
    for (NSNumber *elapsed in @[@0.05, @0.12, @0.19]) {
        scroll.layer.timeOffset = held + elapsed.doubleValue;
        [CATransaction flush];
        CGFloat offset = scroll.layer.presentationLayer.bounds.origin.y;
        [view showLinesInSight];
        filled &= offset > 0 && offset < initialOffset && covered(offset) && covered(0);
        aligned &= scroll.layer.mask.presentationLayer && fabs(CGRectGetMinY(scroll.layer.mask.presentationLayer.frame) - offset) < 1;
    }
    check(filled, @"skipping display frames mid-return leaves no missing upper rows or missing destination neighbours");
    check(aligned, @"the edge mask tracks the moving viewport on the compositor's timeline");
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    BOOL grabbed = covered(scroll.contentOffset.y);
    [view followSong];
    [CATransaction flush];
    scroll.layer.timeOffset += 0.08;
    [CATransaction flush];
    [view showLinesInSight];
    check(grabbed && covered(0) && covered(scroll.layer.presentationLayer.bounds.origin.y),
          @"re-grabbing and resuming a return keeps both visible bands populated");
    scroll.layer.speed = 1;
    scroll.layer.timeOffset = 0;
    __block NSUInteger ends = 0, flicks = 0;
    view.browsingEnded = ^{
        ends++;
        check(!time.alpha && CGPointEqualToPoint(scroll.contentOffset, CGPointZero),
              @"destructive browse end sees a reset viewport and hidden timestamp");
    };
    view.browsingFlicked = ^(CGFloat velocity) { flicks++; };
    void (^flick)(void) = ^{
        CGPoint target = scroll.contentOffset;
        [scroll.delegate scrollViewWillEndDragging:scroll withVelocity:CGPointMake(0, 1) targetContentOffset:&target];
        [scroll.delegate scrollViewDidEndDragging:scroll willDecelerate:NO];
        [scroll.delegate scrollViewDidEndDecelerating:scroll];
    };
    for (NSUInteger pass = 1; pass <= 2; pass++) {
        [scroll.delegate scrollViewWillBeginDragging:scroll];
        scroll.contentOffset = CGPointMake(0, [view topOfLine:20] + 6);
        HARNESS_AWAIT(row(20) && time.alpha);
        if (pass == 1) {
            UIView *prior = row(20);
            [view restyle];
            HARNESS_AWAIT(row(20) && row(20) != prior);
            [view removeFromSuperview];
            [root.view addSubview:view];
            autoTick(view);
            HARNESS_AWAIT(row(20) && time.alpha);
            check(!ends && scroll.contentOffset.y != 0, @"same-width restyle and temporary detach keep browsing");
        }
        flick();
        check(flicks == pass, @"a fresh browse accepts a flick");
        if (pass == 1) view.frame = CGRectMake(0, 0, 480, 320);
        else {
            SGHarnessPlayingTrack = @"motion-missing";
            SGKaraokeKeepLines(SGHarnessPlayingTrack, nil);
        }
        autoTick(view);
        HarnessDrainLyricsWork();
        flick();
        [view followSong];
        check(ends == pass && flicks == pass && !scroll.contentOffset.y && !time.alpha,
              pass == 1 ? @"width rebuild ends once and ignores late scroll callbacks" :
                          @"track removal ends once without waiting for new lyrics");
    }
    view.browsingEnded = nil;
    view.browsingFlicked = nil;
    SGKaraokeLine *plain = sungLine(0, @"Plain");
    plain.timing = SGKaraokeTimingNone;
    SGHarnessPlayingTrack = @"motion-plain";
    SGKaraokeKeepLines(SGHarnessPlayingTrack, @[plain]);
    autoTick(view);
    HARNESS_AWAIT(view.untimed && row(0));
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    check(!time.alpha, @"plain lyrics have no browse timestamp");
    [view removeFromSuperview];
    [defaults setBool:YES forKey:SGRKeyLyricsTranslation];
    [defaults setBool:YES forKey:SGRKeyLyricsPronunciation];
    SGHarnessReducedMotion = @YES;
    SGHarnessPlayingTrack = @"light-ink";
    first.backing = sungLine(84000, @"Echo");
    SGKaraokeKeepLines(SGHarnessPlayingTrack, @[first, sungLine(86000, @"Next")]);
    [defaults setBool:YES forKey:SGRKeyLyricsBreakLabels];
    SGHarnessStartClock(82000, 0, -1, 0);
    SGRSetTokenTheme(@{@"player": (id)[MotionPlayerPalette new]});
    SGRKaraokeView *player = [[SGRKaraokeView alloc] initWithFrame:CGRectMake(0, 0, 390, 600)];
    player.traitOverrides.displayScale = 2;
    player.sizePlace = SGRLyricsPlacePlayer;
    [root.view addSubview:player];
    autoTick(player);
    HARNESS_AWAIT([[player valueForKey:@"dots"] superview]);
    SGRKaraokeBreakView *cue = [player valueForKey:@"dots"];
    CATextLayer *caption = [cue valueForKey:@"word"];
    BOOL (^cueInk)(UIColor *) = ^BOOL(UIColor *color) {
        for (CALayer *dot in [cue valueForKey:@"dots"])
            if (!CGColorEqualToColor(dot.backgroundColor, color.CGColor) || [dot animationForKey:@"backgroundColor"]) return NO;
        return CGColorEqualToColor(caption.foregroundColor, color.CGColor) && ![caption animationForKey:@"foregroundColor"];
    };
    check(!caption.hidden && cueInk(UIColor.blackColor), @"Light instrumental dots and caption use dark ink");
    SGHarnessStartClock(84100, 0, -1, 0);
    autoTick(player);
    UIView *(^firstRow)(void) = ^UIView * { return [player valueForKey:@"shown"][@0]; };
    HARNESS_AWAIT(firstRow() && extrasLabel(firstRow(), @"Uno"));
    UIView *litRow = firstRow();
    for (NSString *text in @[@"First", @"Reading", @"Echo", @"Uno"]) {
        UILabel *glyph = extrasLabel(litRow, text);
        check([glyph.textColor isEqual:UIColor.darkGrayColor] || [glyph.textColor isEqual:UIColor.blackColor],
              [@"light player ink for " stringByAppendingString:text]);
    }
    UIView *echo = [litRow valueForKey:@"backing"];
    UIColor *echoInk = extrasLabel(echo, @"Echo").textColor;
    CGFloat room = echo.bounds.size.height;
    for (NSUInteger cycle = 0; cycle < 2; cycle++) {
        [(SGRKaraokeLineView *)litRow setBackingRevealed:NO room:room];
        check(!echo.alpha, @"collapsed light backing is hidden");
        [(SGRKaraokeLineView *)litRow setBackingRevealed:YES room:room];
        check(echo.alpha == 1 && [extrasLabel(echo, @"Echo").textColor isEqual:echoInk],
              @"repeated light backing reveal preserves opacity and ink");
    }
    UIView *word = firstMotionWord((id)litRow);
    check([[(UILabel *)[word valueForKey:@"lit"] textColor] isEqual:UIColor.blackColor] &&
          [[(UILabel *)[word valueForKey:@"dim"] textColor] isEqual:UIColor.darkGrayColor], @"sung and waiting ink differ on light canvas");
    UIScrollView *lyrics = [player valueForKey:@"scroll"];
    void (^checkMarks)(UIColor *) = ^(UIColor *ink) {
        SGRKaraokeLineView *line = (id)firstRow();
        SGLyricsMeaning *meaning = [SGLyricsMeaning new];
        meaning.author = SGLyricsMeaningByEditors;
        [line markMeaning:@[meaning]];
        CAShapeLayer *underline = [line valueForKey:@"underline"];
        check(underline && CGColorEqualToColor(underline.strokeColor, [ink colorWithAlphaComponent:0.35].CGColor),
              @"meaning underline follows lyrics ink at 35 percent");
        [CATransaction flush];
        SGHarnessTap *press = [SGHarnessTap new];
        press.point = [line convertPoint:CGPointMake(CGRectGetMidX(line.bounds), CGRectGetMidY(line.bounds)) toView:nil];
        id originalTap = [player valueForKey:@"tap"];
        [player setValue:press forKey:@"tap"];
        [player showPress:YES];
        CALayer *highlight = [player valueForKey:@"pressPlate"];
        check(highlight && CGColorEqualToColor(highlight.backgroundColor, [ink colorWithAlphaComponent:0.08].CGColor),
              @"pressed lyric follows lyrics ink at 8 percent");
        [player showPress:NO];
        [player setValue:originalTap forKey:@"tap"];
    };
    checkMarks(UIColor.blackColor);
    [lyrics.delegate scrollViewWillBeginDragging:lyrics];
    UILabel *stamp = [player valueForKey:@"browseTime"];
    check([stamp.textColor isEqual:UIColor.blackColor] && stamp.text.length, @"light timestamp has dark ink");
    SGRSetTokenTheme(nil);
    [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
    HARNESS_AWAIT(firstRow() && firstRow() != litRow);
    word = firstMotionWord((id)firstRow());
    check([stamp.textColor isEqual:UIColor.whiteColor] && [[(UILabel *)[word valueForKey:@"lit"] textColor] isEqual:UIColor.whiteColor],
          @"Dark restores white timestamp and karaoke ink");
    check(cueInk(UIColor.whiteColor), @"Dark restores the existing instrumental dots and caption without a color animation");
    checkMarks(UIColor.whiteColor);
    [player removeFromSuperview];
    SGHarnessReducedMotion = nil;
    SGHarnessPause(NO);
    for (NSString *key in keys) {
        if (saved[key] == NSNull.null) [defaults removeObjectForKey:key];
        else [defaults setObject:saved[key] forKey:key];
    }
}
