@interface SGRKaraokeView (BackingCheck)
- (void)arrangeAt:(double)ms glide:(BOOL)glide;
- (void)syncSungRowsAt:(double)ms;
- (void)followSong;
- (void)scheduleLink;
@end

static BOOL backingVisible(UIView *child) {
    return fabs(child.alpha - 0.8) < 0.000001;
}

static UIView *asideChild(UIView *row, NSString *text) {
    UIView *child = extrasLabel(row, text);
    while (child && child.superview != row) child = child.superview;
    return child;
}

static void progressiveBackingChecks(UIWindow *window) {
    extern id SGPlayerState(void);
    extern void SGHarnessPause(BOOL);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray *keys = @[SGRKeyLyricsProgressiveBacking, SGRKeyLyricsTextOrder, SGRKeyLyricsTranslation,
        SGRKeyLyricsPronunciation, SGKeyLyricsRomanised, SGKeyLyricsCulturalNotes, SGKeyLyricsCredit,
        SGKeyLyricsDelay, SGRKeyLyricsAutoTranslation, SGRKeyLyricsLook, SGRKeyLyricsStyle, SGRKeyLyricsColors];
    NSDictionary *saved = [defaults dictionaryWithValuesForKeys:keys];
    for (NSString *key in keys) [defaults removeObjectForKey:key];
    for (NSString *key in @[SGRKeyLyricsTranslation, SGRKeyLyricsPronunciation, SGKeyLyricsCulturalNotes, SGKeyLyricsCredit])
        [defaults setBool:YES forKey:key];
    [defaults setObject:@[@"lyrics", @"translation", @"pronunciation"] forKey:SGRKeyLyricsTextOrder];
    [defaults setObject:@{@"spacing": @12} forKey:SGRKeyLyricsLook];
    SGHarnessPlayingTrack = @"backing-geometry";
    SGKaraokeLine *lead = sungLine(0, @"Lead");
    lead.backing = sungLine(5000, @"Echo");
    lead.backing.end = 8000;
    lead.pronunciation = sungLine(0, @"Reading");
    lead.translation = @"Translated";
    SGLyricsSaveAI(@"notes", SGHarnessPlayingTrack, SGLyricsGeminiLanguage(), @{@"Lead": @"Note"});
    SGKaraokeLine *next = sungLine(7500, @"Response");
    next.end = 11000;
    next.backing = sungLine(0, @"Untimed");
    next.backing.timing = SGKaraokeTimingNone;
    next.backing.end = 0;
    NSMutableArray *lines = [NSMutableArray arrayWithObjects:lead, next, nil];
    for (NSInteger i = 2; i <= 40; ++i) [lines addObject:sungLine(10000 + i * 1000, @"Verse")];
    SGKaraokeLine *together = lines[2];
    together.backing = sungLine(together.start, @"Together");
    together.backing.timing = SGKaraokeTimingLine;
    together.pronunciation = sungLine(together.start, @"Unison");
    together.translation = @"In unison";
    SGKaraokeLine *last = lines.lastObject;
    last.backing = sungLine(last.start + 1000, @"Last echo");
    SGKaraokeKeepLines(SGHarnessPlayingTrack, lines);
    SGHarnessStartClock(1000, 0, -1, 0);
    SGHarnessPause(YES);
    UIViewController *root = [UIViewController new];
    window.rootViewController = root;
    [window makeKeyAndVisible];
    SGRKaraokeView *view = [[SGRKaraokeView alloc] initWithFrame:CGRectMake(0, 0, 420, 320)];
    view.traitOverrides.displayScale = 2;
    [root.view addSubview:view];
    autoTick(view);
    UIView *(^row)(NSUInteger) = ^UIView *(NSUInteger i) { return [view valueForKey:@"shown"][@(i)]; };
    UIView *(^child)(NSUInteger) = ^UIView *(NSUInteger i) { return [row(i) valueForKey:@"backing"]; };
    UIView *(^ink)(NSUInteger) = ^UIView *(NSUInteger i) {
        return [[[child(i) valueForKey:@"words"] firstObject] valueForKey:@"lit"];
    };
    HARNESS_AWAIT(row(1) && extrasLabel(row(0), @"Note") && extrasLabel(row(0), @"Reading"));
    [view arrangeAt:1000 glide:NO];
    CGFloat full = row(0).bounds.size.height, room = child(0).bounds.size.height + 4;
    CGFloat nextTop = CGRectGetMinY(row(1).frame), pinned = CGRectGetMinY(row(0).frame);
    CGFloat invalidHeight = row(1).bounds.size.height;
    UIScrollView *scroll = [view valueForKey:@"scroll"];
    UILabel *credit = [view valueForKey:@"credit"];
    NSArray *asides = @[@"Translated", @"Reading", @"Note"];
    CGFloat asideY[3];
    for (NSUInteger i = 0; i < asides.count; ++i) {
        UIView *aside = asideChild(row(0), asides[i]);
        check(aside != nil, [NSString stringWithFormat:@"%@ exists before collapse", asides[i]]);
        asideY[i] = aside.center.y;
    }
    check(backingVisible(child(0)) && [row(0).accessibilityValue containsString:@"Echo"],
          @"unset preference shows the full backing before its cue");
    void (^scrub)(NSInteger) = ^(NSInteger ms) {
        SGHarnessStartClock(ms, 0, -1, 0);
        [SGPlayerState() setValue:@(ms / 1000.) forKey:@"positionAsOfTimestamp"];
        [view playerStateDidReport:SGPlayerState()];
        [view tick];
    };
    HARNESS_AWAIT([view valueForKey:@"link"] != nil);
    [view scheduleLink];
    scrub(7850);
    check(!ink(0).hidden && ink(0).alpha == 1 && !ink(0).layer.mask &&
          isinf([(SGRKaraokeLineView *)row(0) nextMotionAt:7850]),
          @"an early last syllable holds full ink without keeping the display clock running");
    check(ink(1) && !ink(1).hidden && !ink(1).layer.mask, @"untimed backing lights whole with its parent");
    check((row(0).accessibilityTraits & UIAccessibilityTraitSelected) && (row(1).accessibilityTraits & UIAccessibilityTraitSelected),
          @"a paused scrub selects both overlapping rows before the new display link's first callback");
    scrub(8050);
    check(ink(0).hidden || !ink(0).alpha, @"the completed echo fades with its parent");
    check(row(0) && !(row(0).accessibilityTraits & UIAccessibilityTraitSelected) && (row(1).accessibilityTraits & UIAccessibilityTraitSelected),
          @"a paused scrub past the backing's end selects only the response on the first tick");
    UILabel *(^dim)(UIView *) = ^UILabel *(UIView *line) {
        return [[[line valueForKey:@"words"] firstObject] valueForKey:@"dim"];
    };
    BOOL (^outlined)(UIView *) = ^BOOL(UIView *line) {
        return [[dim(line).attributedText attribute:NSStrokeWidthAttributeName atIndex:0 effectiveRange:NULL] doubleValue] > 0;
    };
    UIView *previous = row(0);
    SGRSetLyricsStyle(@"outline");
    HARNESS_AWAIT(row(0) && row(0) != previous && row(1));
    check(!outlined(row(0)) && !outlined(child(0)) && outlined(row(1)), @"restyling fills past lead and echo, not the current sweep base");
    scrub(1000);
    check(outlined(row(0)) && outlined(child(0)) && outlined(row(1)) && ink(0).hidden,
          @"rewinding resets the sweep base, the pre-cue echo and the upcoming line");
    scrub(8050);
    check(!outlined(row(0)) && !outlined(child(0)) && outlined(row(2)), @"jumping over a cue fills only past lines");
    previous = row(0);
    SGRSetLyricsVoiceRGB(SGRLyricsBacking, 0x00FFFF);
    SGRSetLyricsColorMode(SGRLyricsColorCustom);
    HARNESS_AWAIT(row(0) && row(0) != previous);
    CGFloat red, green, blue, alpha;
    check(!outlined(child(0)) && [dim(child(0)).textColor getRed:&red green:&green blue:&blue alpha:&alpha] &&
          red == 0 && green == 1 && blue == 1 && alpha > 0 && alpha < 1,
          @"completed Outline uses the custom backing hue at inactive brightness");
    previous = row(0);
    SGRSetLyricsColorMode(SGRLyricsColorWhite);
    HARNESS_AWAIT(row(0) && row(0) != previous);
    check(!outlined(child(0)) && [dim(child(0)).textColor getRed:&red green:&green blue:&blue alpha:&alpha] &&
          red == 1 && green == 1 && blue == 1, @"white restyle keeps completed backing filled");
    previous = row(0);
    SGRSetLyricsColorMode(SGRLyricsColorDefault);
    SGRSetLyricsStyle(@"neon");
    HARNESS_AWAIT(row(0) && row(0) != previous);
    scrub(1000);
    void (^toggle)(BOOL) = ^(BOOL on) {
        UIView *old = row(0);
        [defaults setBool:on forKey:SGRKeyLyricsProgressiveBacking];
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsTextDidChangeNotification object:nil];
        HARNESS_AWAIT(row(0) && row(0) != old);
    };
    toggle(YES);
    [view arrangeAt:4699 glide:NO];
    CGFloat creditTop = CGRectGetMinY(credit.frame), inset = scroll.contentInset.bottom;
    check(child(0).alpha == 0 && !row(0).clipsToBounds && row(0).bounds.size.height == full - room &&
          fabs(CGRectGetMinY(row(1).frame) - (nextTop - room)) < 0.01 && ![row(0).accessibilityValue containsString:@"Echo"],
          [NSString stringWithFormat:@"before onset no space is reserved inside or after the lead row (height %.3f / %.3f, next %.3f / %.3f)",
           row(0).bounds.size.height, full - room, CGRectGetMinY(row(1).frame), nextTop - room]);
    for (NSUInteger i = 0; i < asides.count; ++i) {
        UIView *aside = asideChild(row(0), asides[i]);
        check(aside && fabs(aside.center.y - (asideY[i] - room)) < 0.01,
              [NSString stringWithFormat:@"%@ shifts into the collapsed backing space", asides[i]]);
    }
    check(backingVisible(child(1)) && row(1).bounds.size.height == invalidHeight,
          @"a child without timing keeps its full row on a timed sheet");
    [view arrangeAt:4700 glide:NO];
    check(credit.text.length && fabs(CGRectGetMinY(credit.frame) - (creditTop + room)) < 0.01 &&
          fabs(scroll.contentInset.bottom - (inset + room)) < 0.01, @"the credit and scroll extent gain exactly the revealed room");
    check(backingVisible(child(0)) && row(0).bounds.size.height == full &&
          CGRectGetMinY(row(0).frame) == pinned && CGRectGetMinY(row(1).frame) == nextTop,
          @"on the first reveal millisecond the lead stays pinned and the next row moves by exactly the child and its gap");
    [view arrangeAt:8499 glide:NO];
    CGFloat nextFocus = CGRectGetMinY(row(1).frame), lower = CGRectGetMinY(row(2).frame);
    [view arrangeAt:8500 glide:NO];
    check(nextFocus == pinned && CGRectGetMinY(row(1).frame) == nextFocus && CGRectGetMinY(row(2).frame) == lower &&
          row(0).bounds.size.height == full - room && child(0).alpha == 0,
          @"at the exclusive collapse boundary the previous row shrinks without moving the focus or lower rows");
    scrub(6000);
    check(backingVisible(child(0)) && row(0).bounds.size.height == full, @"paused backward scrub reopens the backing");
    scrub(4699);
    scrub(4700);
    check(backingVisible(child(0)), @"the first tick of a paused forward scrub lands exactly on the cue");
    scrub(4699);
    check(child(0).alpha == 0, @"the first tick of a paused backward scrub lands just before the cue");
    scrub(4700);
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    scrub(1000);
    check(backingVisible(child(0)) && CGRectGetMinY(row(1).frame) == nextTop, @"hand browsing freezes the open backing and its row spacing");
    [view followSong];
    check(child(0).alpha == 0 && fabs(CGRectGetMinY(row(1).frame) - (nextTop - room)) < 0.01, @"following playback reconciles the frozen layout");
    check(!row(40), @"the distant verse starts outside the materialized viewport");
    scrub(51000);
    check(row(40) && backingVisible(child(40)) && [row(40).accessibilityValue containsString:@"Last echo"],
          @"a row virtualized into an active cue is already expanded");
    scrub(1000);
    toggle(NO);
    check(backingVisible(child(0)) && row(0).bounds.size.height == full && CGRectGetMinY(row(1).frame) == nextTop,
          @"switching off live restores the original row and spacing");
    toggle(YES);
    SGRLyricsLook look = SGRLyricsLookNow();
    look.spacing = 40;
    SGRSetLyricsLook(look, nil);
    // Publication is dispatched to main. This cue is on the still-displayed 12 pt stack.
    scrub(4700);
    check(backingVisible(child(0)) && CGRectGetMinY(row(0).frame) == pinned && CGRectGetMinY(row(1).frame) == nextTop,
          @"the focused top stays pinned during a cue while the new spacing is being measured");
    HARNESS_AWAIT(fabs(CGRectGetMinY(row(1).frame) - (nextTop + 28)) < 0.01);

    scrub(together.start - 301);
    UIView *duet = row(2);
    UIView *word = asideChild(duet, @"Unison");
    CGFloat tuckedY = word.center.y;
    CFTimeInterval held = [duet.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    duet.layer.speed = 0;
    duet.layer.timeOffset = held;
    scrub(together.start - 300);
    [CATransaction flush];
    duet.layer.timeOffset = held + 0.3;
    [CATransaction flush];
    CALayer *shown = word.layer.presentationLayer;
    CGFloat singingY = shown.position.y;
    BOOL moving = shown && fabs(singingY - tuckedY) > 0.01 && fabs(singingY - word.center.y) > 0.01;
    scrub(together.start);
    [CATransaction flush];
    shown = word.layer.presentationLayer;
    check(moving && (duet.accessibilityTraits & UIAccessibilityTraitSelected) && shown && fabs(shown.position.y - singingY) < 0.01,
          @"activating a co-starting lead preserves the pronunciation's in-flight reveal position");
    duet.layer.speed = 1;
    duet.layer.timeOffset = 0;
    scrub(together.backing.end + 100);
    check(backingVisible(child(2)) && ink(2) && !ink(2).hidden && !ink(2).layer.mask,
          @"line-timed backing stays filled between its end and progressive collapse");
    SGHarnessPlayingTrack = @"backing-plain";
    SGKaraokeLine *plain = sungLine(0, @"Plain");
    plain.timing = SGKaraokeTimingNone;
    plain.backing = sungLine(20000, @"Unscheduled");
    SGKaraokeKeepLines(SGHarnessPlayingTrack, @[plain]);
    autoTick(view);
    HARNESS_AWAIT([row(0).accessibilityLabel isEqual:@"Plain"]);
    check(view.untimed && backingVisible(child(0)) && CGRectGetMaxY(child(0).frame) == row(0).bounds.size.height,
          @"replacement with untimed lyrics always keeps the entire backing visible");

    NSString *path = [NSBundle.mainBundle pathForResource:@"duet" ofType:@"ttml"];
    NSArray<SGKaraokeLine *> *fixture = SGTTMLLines([NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil]);
    NSUInteger cue = [fixture indexOfObjectPassingTest:^BOOL(SGKaraokeLine *line, NSUInteger index, BOOL *stop) {
        return line.start == 63280 && line.end == 64269 && line.backing.end == 63380;
    }];
    if (!fixture || cue == NSNotFound) HARNESS_FAIL(@"Missing duet.ttml L24");
    SGHarnessPlayingTrack = @"backing-duet";
    SGKaraokeKeepLines(SGHarnessPlayingTrack, fixture);
    scrub(63340);
    HARNESS_AWAIT(row(cue) && child(cue));
    BOOL (^echoLit)(void) = ^BOOL {
        return ink(cue) && !ink(cue).hidden && ink(cue).alpha > 0 && child(cue).alpha > 0;
    };
    for (NSNumber *progressive in @[@NO, @YES]) {
        UIView *old = row(cue);
        [defaults setBool:progressive.boolValue forKey:SGRKeyLyricsProgressiveBacking];
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsTextDidChangeNotification object:nil];
        HARNESS_AWAIT(row(cue) && row(cue) != old);
        scrub(63340);
        check(echoLit(), @"duet L24: paused seek into the backing lights its ink");
        [view arrangeAt:63380 glide:NO];
        [view syncSungRowsAt:63380];
        check(backingVisible(child(cue)) && echoLit() && !ink(cue).layer.mask && (row(cue).accessibilityTraits & UIAccessibilityTraitSelected),
              @"duet L24: backing holds its full fill at its exclusive end while the lead keeps singing");
        scrub(63340);
        check(echoLit() && ink(cue).layer.mask, @"duet L24: a backward seek resumes the echo sweep");
        scrub(64000);
        check(echoLit() == !progressive.boolValue && (row(cue).accessibilityTraits & UIAccessibilityTraitSelected) &&
              (progressive.boolValue ? child(cue).alpha == 0 : backingVisible(child(cue))),
              @"duet L24: a paused forward seek retains the echo unless progressively collapsed");
    }

    SGHarnessPlayingTrack = @"backing-deadlines";
    lead = sungLine(0, @"Long lead");
    lead.end = 50000;
    lead.backing = sungLine(20000, @"Harmony");
    lead.backing.end = 35000;
    SGKaraokeKeepLines(SGHarnessPlayingTrack, @[lead]);
    scrub(35000);
    HARNESS_AWAIT([row(0).accessibilityLabel isEqual:@"Long lead"]);
    for (NSString *style in @[@"neon", @"outline"]) {
        if (![SGRLyricsStyleNow() isEqual:style]) {
            previous = row(0);
            SGRSetLyricsStyle(style);
            HARNESS_AWAIT(row(0) && row(0) != previous);
        }
        [UIView performWithoutAnimation:^{ scrub(35000); }];
        CALayer *parent = row(0).layer;
        CFTimeInterval start = [parent convertTime:CACurrentMediaTime() fromLayer:nil];
        parent.speed = 0;
        parent.timeOffset = start;
        [CATransaction flush];
        scrub(35500);
        [CATransaction flush];
        parent.timeOffset = start + 0.1;
        [CATransaction flush];
        CALayer *fading = child(0).layer.presentationLayer;
        check(fading.opacity > 0 && fading.opacity < 0.8 && !ink(0).hidden && ink(0).alpha == 1 && !ink(0).layer.mask,
              [NSString stringWithFormat:@"%@ completed ink stays filled during the progressive fade", style]);
        parent.timeOffset = start + 1;
        [CATransaction flush];
        check(child(0).layer.presentationLayer.opacity == 0 && isinf([(SGRKaraokeLineView *)row(0) nextMotionAt:35500]),
              @"settled collapse is hidden and does not keep the clock moving");
        parent.speed = 1;
        parent.timeOffset = 0;
        scrub(19000);
        check(child(0).alpha == 0 && (ink(0).hidden || !ink(0).alpha), @"rewinding while collapsed clears completed ink");
        scrub(19700);
        check(backingVisible(child(0)) && (ink(0).hidden || !ink(0).alpha), @"a pre-cue reveal never shows stale fill");
        scrub(20200);
        check(!ink(0).hidden && ink(0).layer.mask, @"the revealed backing sweeps again");
    }
    SGHarnessPause(NO);
    for (NSNumber *boundary in @[@19700, @35500]) {
        SGHarnessStartClock(boundary.integerValue - 5000, 1, -1, 0);
        [view playerStateDidReport:SGPlayerState()];
        autoTick(view);
        HARNESS_AWAIT([row(0).accessibilityLabel isEqual:@"Long lead"] && [[view valueForKey:@"boundaryWake"] isValid]);
        NSTimer *wake = [view valueForKey:@"boundaryWake"];
        CADisplayLink *link = [view valueForKey:@"link"];
        double scheduled = SGKaraokePositionMs() + wake.fireDate.timeIntervalSinceNow * 1000;
        check(link.paused && fabs(scheduled - boundary.doubleValue) <= (link.targetTimestamp - link.timestamp) * 1000 + 5,
              [NSString stringWithFormat:@"parked sheet schedules its next display frame for backing boundary %@", boundary]);
    }
    [view removeFromSuperview];
    for (NSString *key in keys) {
        if (saved[key] == NSNull.null) [defaults removeObjectForKey:key];
        else [defaults setObject:saved[key] forKey:key];
    }
}
