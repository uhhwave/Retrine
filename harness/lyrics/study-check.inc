#import "Redesigned/Lyrics/WordStudy.h"
extern NSUInteger SGHarnessStudyRequests;
extern void (^SGHarnessStudyResponse)(BOOL, SGLyricsStudyReply);

@interface SGStudyPreview : SGRKaraokeView
@end
@implementation SGStudyPreview
- (NSInteger)positionMs { return 1250; }
@end

static BOOL studyVisible(SGRKaraokeView *page, SGRWordStudy *strip) {
    SGRKaraokeLineView *active = [page valueForKey:@"shown"][@(strip.index)];
    UIView *next = [page valueForKey:@"shown"][@(strip.index + 1)];
    CGRect frame = [strip convertRect:strip.bounds toView:page];
    CGFloat bottom = page.bounds.size.height * 0.9;
    if (!strip || !active.active || CGRectGetMinY(frame) < page.bounds.size.height * 0.1 ||
        CGRectGetMaxY(frame) > bottom || CGRectGetMaxY(active.frame) > CGRectGetMinY(strip.frame) ||
        (next && CGRectGetMaxY(strip.frame) > CGRectGetMinY(next.frame))) return NO;
    UIScrollView *pages = [strip.subviews.firstObject isKindOfClass:UIScrollView.class] ? (id)strip.subviews.firstObject : nil;
    UIView *content = pages ?: strip;
    BOOL visible = NO;
    for (UILabel *chip in content.subviews) {
        if (![chip isKindOfClass:UILabel.class]) continue;
        CGRect label = [chip convertRect:chip.bounds toView:strip];
        if (CGRectIsEmpty(CGRectIntersection(strip.bounds, label))) continue;
        if (!CGRectContainsRect(strip.bounds, label) || [chip sizeThatFits:CGSizeMake(label.size.width, CGFLOAT_MAX)].height > label.size.height) {
            NSLog(@"Study label %@ needs %@ in %@, strip %@", chip.text,
                  NSStringFromCGSize([chip sizeThatFits:CGSizeMake(label.size.width, CGFLOAT_MAX)]),
                  NSStringFromCGRect(label), NSStringFromCGRect(strip.bounds));
            return NO;
        }
        visible = YES;
    }
    return visible;
}

static BOOL studyPairVisible(SGRKaraokeView *page, NSUInteger index, NSString *meaning) {
    SGRWordStudy *strip = [page valueForKey:@"study"];
    SGRKaraokeLineView *line = [page valueForKey:@"shown"][@0];
    NSArray<UIView *> *words = [line valueForKey:@"lyricWords"];
    UIView *controls = [page valueForKey:@"extrasBox"];
    if (!controls.window || controls.hidden || !controls.userInteractionEnabled || words.count != 5 ||
        !studyVisible(page, strip)) return NO;
    CGRect usable = CGRectMake(0, 23, 340, CGRectGetMinY(controls.frame) - 23);
    UIView *word = words[index];
    CGRect glyph = [word convertRect:word.bounds toView:page];
    CGRect band = [strip convertRect:strip.bounds toView:page];
    if (word.hidden || [[word valueForKey:@"lit"] isHidden] || !CGRectContainsRect(usable, glyph) ||
        !CGRectContainsRect(usable, band) || !CGRectContainsRect(line.bounds, word.frame) ||
        CGRectIntersectsRect(glyph, band)) return NO;
    for (UIView *other in words) {
        if (other != word && !other.hidden && CGRectIntersectsRect(glyph, [other convertRect:other.bounds toView:page])) return NO;
    }
    UIView *content = [strip.subviews.firstObject isKindOfClass:UIScrollView.class] ? strip.subviews.firstObject : strip;
    for (UILabel *label in content.subviews) {
        if (![label isKindOfClass:UILabel.class] || ![label.text containsString:meaning]) continue;
        return [label.backgroundColor isEqual:UIColor.labelColor] &&
               CGRectContainsRect(band, [label convertRect:label.bounds toView:page]);
    }
    return NO;
}

// Catalyst can return the unscaled caption font even under an Accessibility XL trait override.
static IMP systemStudyFont;
static UIFont *studyAccessibilityFont(UIFontMetrics *metrics, SEL selector, UIFont *font, UITraitCollection *traits) {
    if ([traits.preferredContentSizeCategory isEqual:UIContentSizeCategoryAccessibilityExtraLarge])
        return [font fontWithSize:42];
    return ((UIFont *(*)(id, SEL, UIFont *, UITraitCollection *))systemStudyFont)(metrics, selector, font, traits);
}

static BOOL studyTextOnPages(NSArray<NSString *> *pages, NSString *expected) {
    NSUInteger page = 0;
    for (NSString *line in [expected componentsSeparatedByString:@"\n"]) {
        NSMutableString *visible = [NSMutableString string];
        while (visible.length < line.length && page < pages.count) [visible appendString:pages[page++]];
        if (![visible isEqual:line]) return NO;
    }
    return page == pages.count;
}

static BOOL studyPagesFit(SGRKaraokeView *page, NSUInteger active) {
    SGRWordStudy *strip = [page valueForKey:@"study"];
    UIScrollView *pages = (id)strip.subviews.firstObject;
    if (![pages isKindOfClass:UIScrollView.class] || !CGRectEqualToRect(pages.frame, strip.bounds)) return NO;
    NSArray *offsets = @[@0, @9, @18, @28, @39];
    NSMutableArray<NSMutableArray<NSString *> *> *texts = [NSMutableArray array];
    for (NSUInteger i = 0; i < offsets.count; i++) [texts addObject:[NSMutableArray array]];
    CGFloat width = pages.bounds.size.width;
    NSUInteger highlighted = 0;
    for (CGFloat x = 0; x < pages.contentSize.width; x += width) {
        pages.contentOffset = CGPointMake(x, 0);
        if (!studyVisible(page, strip)) return NO;
        for (UILabel *label in pages.subviews) {
            if (![label isKindOfClass:UILabel.class] || CGRectIsEmpty(CGRectIntersection(pages.bounds, label.frame))) continue;
            if (!CGRectContainsRect(pages.bounds, label.frame) || label.font.pointSize != 42) {
                NSLog(@"Study label %@ at %.1fpt in %@, page %@", label.text, label.font.pointSize,
                      NSStringFromCGRect(label.frame), NSStringFromCGRect(pages.bounds));
                return NO;
            }
            CGPoint point = [pages convertPoint:label.center toView:strip];
            NSUInteger token = [offsets indexOfObject:@([strip sourceOffsetAt:point])];
            BOOL lit = [label.backgroundColor isEqual:UIColor.labelColor] && [label.textColor isEqual:UIColor.systemBackgroundColor];
            if (token == NSNotFound || lit != (token == active)) {
                NSLog(@"Study token %@ at %@ hit %lu, lit %d, singing %lu", label.text, NSStringFromCGPoint(point),
                      (unsigned long)token, lit, (unsigned long)active);
                return NO;
            }
            if (lit) highlighted++;
            [texts[token] addObject:label.text];
        }
    }
    BOOL complete = highlighted > 1 &&
        studyTextOnPages(texts[0], @"sunshine · sʌnʃaɪn · sunlight that warms the earth\nand brightens the sky") &&
        studyTextOnPages(texts[1], @"mountain · maʊntən · peak") &&
        studyTextOnPages(texts[2], @"evergreen · ɛvərɡriːn · tree") &&
        studyTextOnPages(texts[3], @"waterfalls · wɔtərfɔlz · cascades") &&
        studyTextOnPages(texts[4], @"moonlight · muːnlaɪt · light reflected by the moon\non the quiet sea") &&
        [strip.accessibilityLabel isEqual:@"sunshine\nsʌnʃaɪn\nsunlight that warms the earth\nand brightens the sky. "
            "mountain\nmaʊntən\npeak. evergreen\nɛvərɡriːn\ntree. waterfalls\nwɔtərfɔlz\ncascades. "
            "moonlight\nmuːnlaɪt\nlight reflected by the moon\non the quiet sea"];
    if (!complete) NSLog(@"Study content %@, VoiceOver %@, lit pages %lu", texts, strip.accessibilityLabel, (unsigned long)highlighted);
    return complete;
}

static void compactStudyChecks(UIViewController *root) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id look = [defaults objectForKey:SGRKeyLyricsLook];
    [defaults setObject:@{@"size":@40, @"anchor":@(SGRLyricsAnchorCenter)} forKey:SGRKeyLyricsLook];
    CGRect viewport = CGRectMake(0, 0, 340, 230);
    SGRKaraokeView *preview = [[SGStudyPreview alloc] initWithSampleLines:SGRLyricsSampleLines() length:SGRLyricsSampleLength()];
    preview.frame = viewport;
    preview.traitOverrides.displayScale = 2;
    [root.view addSubview:preview];
    autoTick(preview);
    HARNESS_AWAIT([preview valueForKey:@"study"]);
    SGRKaraokeLineView *first = [preview valueForKey:@"shown"][@0];
    check(first.lyricBounds.size.height > 80 && studyVisible(preview, [preview valueForKey:@"study"]),
          @"centered 40pt wrapped preview keeps the current gloss inside the 230pt card's opaque region");
    [preview removeFromSuperview];

    SGHarnessStartClock(300, 0, -1, 0);
    SGKaraokeKeepLines(@"harness", @[sungLine(0, @"one two three"), sungLine(4000, @"next")]);
    SGRKaraokeView *page = [[SGRKaraokeView alloc] initWithFrame:viewport];
    page.traitOverrides.displayScale = 2;
    page.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryExtraExtraExtraLarge;
    page.sizePlace = SGRLyricsPlacePlayer;
    __block SGLyricsStudyReply reply;
    SGHarnessStudyResponse = ^(BOOL retry, SGLyricsStudyReply done) { reply = done; };
    [root.view addSubview:page];
    autoTick(page);
    HARNESS_AWAIT(reply && [page valueForKey:@"study"]);
    SGRWordStudy *strip = [page valueForKey:@"study"];
    CGFloat before = strip.bounds.size.height;
    NSArray *rows = @[@[@"wʌn", @"first number", @"cardinal"], @[@"tuː", @"second number", @"cardinal"],
                      @[@"θriː", @"third number", @"cardinal"]];
    reply(rows, NO);
    check(strip.bounds.size.height != before && [strip.accessibilityLabel containsString:@"first number"] &&
          studyVisible(page, strip), @"async gloss growth refits the compact player at enlarged Dynamic Type");
    [page removeFromSuperview];
    reply = nil;
    id share = [defaults objectForKey:SGRKeyLyricsSizePlayer];
    [defaults removeObjectForKey:SGRKeyLyricsSizePlayer];
    SGKaraokeLine *verse = sungLine(0, @"sunshine mountain evergreen waterfalls moonlight");
    SGKaraokeKeepLines(@"harness", @[verse, sungLine(4000, @"next")]);
    page = [[SGRKaraokeView alloc] initWithFrame:viewport];
    page.traitOverrides.displayScale = 2;
    page.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    page.sizePlace = SGRLyricsPlacePlayer;
    [root.view addSubview:page];
    autoTick(page);
    HARNESS_AWAIT(reply && [page valueForKey:@"study"] && !page.hidden);
    autoTick(page);
    SGRKaraokeLineView *line = [page valueForKey:@"shown"][@0];
    NSMutableSet *levels = [NSMutableSet set];
    for (UIView *glyph in [line valueForKey:@"lyricWords"]) [levels addObject:@(glyph.center.y)];
    check(levels.count == 5 && line.lyricBounds.size.height > 220 && studyPairVisible(page, 0, @"sunshine"),
          @"five wrapped 40pt rows: opening word and offline gloss clear the compact player controls");
    strip = [page valueForKey:@"study"];
    before = strip.bounds.size.height;
    reply(@[@[@"sʌnʃaɪn", @"햇살", @"noun"], @[@"maʊntən", @"산", @"noun"],
            @[@"ɛvərɡriːn", @"상록수", @"noun"], @[@"wɔtərfɔlz", @"폭포", @"noun"],
            @[@"muːnlaɪt", @"달빛", @"noun"]], NO);
    check(strip.bounds.size.height > before && studyPairVisible(page, 0, @"햇살"),
          @"async meaning growth keeps the opening glyph and its gloss visible together");
    SGHarnessStartClock(2250, 0, -1, 0);
    autoTick(page);
    check(studyPairVisible(page, 4, @"달빛"), @"the last sung glyph and its gloss follow the clock inside the same viewport");
    [page removeFromSuperview];
    reply = nil;
    SGHarnessStartClock(300, 0, -1, 0);
    Method metrics = class_getInstanceMethod(UIFontMetrics.class, @selector(scaledFontForFont:compatibleWithTraitCollection:));
    systemStudyFont = method_setImplementation(metrics, (IMP)studyAccessibilityFont);
    page = [[SGRKaraokeView alloc] initWithFrame:viewport];
    page.traitOverrides.displayScale = 2;
    page.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraLarge;
    page.sizePlace = SGRLyricsPlacePlayer;
    [root.view addSubview:page];
    autoTick(page);
    HARNESS_AWAIT(reply && [page valueForKey:@"study"] && !page.hidden);
    autoTick(page);
    reply(@[@[@"sʌnʃaɪn", @"sunlight that warms the earth\nand brightens the sky", @"noun"],
            @[@"maʊntən", @"peak", @"noun"], @[@"ɛvərɡriːn", @"tree", @"noun"],
            @[@"wɔtərfɔlz", @"cascades", @"noun"], @[@"muːnlaɪt", @"light reflected by the moon\non the quiet sea", @"noun"]], NO);
    check(studyPairVisible(page, 0, @"sunshine"), @"Accessibility XL: opening glyph and first page clear controls");
    check(studyPagesFit(page, 0),
          @"Accessibility XL: opening glyph and all measured continuation pages clear controls and preserve text, hits, highlighting and VoiceOver");
    SGHarnessStartClock(2250, 0, -1, 0);
    autoTick(page);
    check(studyPairVisible(page, 4, @"moonlight"), @"Accessibility XL: final glyph and first page clear controls");
    check(studyPagesFit(page, 4),
          @"Accessibility XL: the last sung glyph selects and lights all pages of its own multiline meaning");
    method_setImplementation(metrics, systemStudyFont);
    [page removeFromSuperview];
    if (share) [defaults setObject:share forKey:SGRKeyLyricsSizePlayer];
    SGHarnessStudyResponse = nil;
    if (look) [defaults setObject:look forKey:SGRKeyLyricsLook];
    else [defaults removeObjectForKey:SGRKeyLyricsLook];
}

static void studyChecks(UIWindow *window) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id saved = [defaults objectForKey:SGRKeyLyricsStudy];
    [defaults removeObjectForKey:SGRKeyLyricsStudy];
    SGHarnessStartClock(250, 0, -1, 0);
    SGKaraokeLine *line = sungLine(0, @"one two three four five six");
    line.align = SGKaraokeAlignTrailing;
    line.translation = @"하나 둘 셋 넷 다섯 여섯";
    line.pronunciation = sungLine(0, @"wʌn tuː θriː fɔːr faɪv sɪks");
    NSMutableArray *song = [NSMutableArray arrayWithObjects:line, sungLine(4000, @"next line"), nil];
    for (NSInteger i = 2; i <= 64; i++) [song addObject:sungLine(4000 * i, [NSString stringWithFormat:@"line %ld", (long)i])];
    SGKaraokeKeepLines(@"harness", song);
    UIViewController *root = [UIViewController new];
    window.rootViewController = root;
    [window makeKeyAndVisible];
    SGRKaraokeView *page = [[SGRKaraokeView alloc] initWithFrame:CGRectMake(0, 0, 250, 750)];
    page.traitOverrides.displayScale = 2;
    [root.view addSubview:page];
    HARNESS_AWAIT(SGViewForegroundActive(page));
    autoTick(page);
    HARNESS_AWAIT([page valueForKey:@"tops"] != nil);
    autoTick(page);
    SGRKaraokeLineView *(^row)(NSInteger) = ^SGRKaraokeLineView *(NSInteger i) { return [page valueForKey:@"shown"][@(i)]; };
    HARNESS_AWAIT(row(0).active && row(1));
    check(!SGHarnessStudyRequests && ![page valueForKey:@"study"] && !row(0).studyText && row(0).copyText,
          @"study defaults off with no study view or lookup and stock line actions");
    [defaults setBool:YES forKey:SGRKeyLyricsStudy];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsStyleDidChangeNotification object:nil];
    HARNESS_AWAIT([page valueForKey:@"study"] && row(1));
    SGRWordStudy *strip = [page valueForKey:@"study"];
    BOOL fits = CGRectGetMaxY(row(0).frame) <= CGRectGetMinY(strip.frame) &&
        CGRectGetMaxY(strip.frame) <= CGRectGetMinY(row(1).frame);
    CGFloat right = 0;
    for (UIView *chip in strip.subviews) {
        fits &= CGRectContainsRect(strip.bounds, chip.frame);
        for (UIView *other in strip.subviews) if (chip != other) fits &= !CGRectIntersectsRect(chip.frame, other.frame);
        right = MAX(right, CGRectGetMaxX(chip.frame));
    }
    check(fits && strip.index == 0 && SGHarnessStudyRequests == 1 && right == strip.bounds.size.width &&
          strip.subviews.count >= 6 && CGRectGetMinY(strip.subviews[5].frame) > CGRectGetMinY(strip.subviews.firstObject.frame),
          @"only the active duet line has a trailing, wrapped strip with room before the next line");
    check([page.accessibilityElements containsObject:strip] && [strip.accessibilityLabel containsString:@"wʌn"] &&
          [strip.accessibilityLabel containsString:@"하나"] && row(0).studyText && row(0).editText,
          @"offline readings, translation and both study and edit actions are accessible");
    if (strip.subviews.count >= 2) {
        UIView *chip = strip.subviews[1];
        SGReaderHold *hold = [SGReaderHold new];
        hold.point = [chip convertPoint:CGPointMake(CGRectGetMidX(chip.bounds), CGRectGetMidY(chip.bounds)) toView:nil];
        [page held:hold];
        HARNESS_AWAIT(root.presentedViewController.view.window && !root.presentedViewController.transitionCoordinator);
        UINavigationController *sheet = (id)root.presentedViewController;
        UITableViewController *list = (id)sheet.topViewController;
        NSString *(^title)(NSInteger) = ^NSString *(NSInteger i) {
            UITableViewCell *cell = [list tableView:list.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:i inSection:0]];
            return ((UIListContentConfiguration *)cell.contentConfiguration).text;
        };
        check([title(0) isEqual:@"one two three four five six"] && [title(1) containsString:@"Mod Settings › API keys"] &&
              [title(2) isEqual:@"two  ·  tuː"] && list.navigationItem.leftBarButtonItem,
              @"holding the second token presents it first with full line, setup guidance and line menu access");
        UIBarButtonItem *done = list.navigationItem.rightBarButtonItem;
        [UIApplication.sharedApplication sendAction:done.action to:done.target from:done forEvent:nil];
        check(extrasWait(^BOOL { return !root.presentedViewController && !sheet.view.window && !root.transitionCoordinator; }),
              @"Done dismisses the study sheet");
    }
    SGHarnessStartClock(4250, 0, -1, 0);
    autoTick(page);
    check(extrasWait(^BOOL { return row(1).active && !strip.superview; }) &&
          [(SGRWordStudy *)[page valueForKey:@"study"] index] == 1, @"advancing the clock moves the study strip off the old line");
    [page removeFromSuperview];
    NSUInteger detached = SGHarnessStudyRequests;
    [defaults setBool:NO forKey:SGRKeyLyricsStudy];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsStyleDidChangeNotification object:nil];
    SGHarnessStartClock(8250, 0, -1, 0);
    [root.view addSubview:page];
    autoTick(page);
    HARNESS_AWAIT(row(2).active && !row(2).studyText);
    check(SGHarnessStudyRequests == detached && ![page valueForKey:@"study"],
          @"a disabled detached page reopens on an uncached line without a study lookup");
    __block SGLyricsStudyReply retried;
    SGHarnessStudyResponse = ^(BOOL retry, SGLyricsStudyReply done) {
        if (retry) retried = done;
        else done(nil, YES);
    };
    [defaults setBool:YES forKey:SGRKeyLyricsStudy];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsStyleDidChangeNotification object:nil];
    HARNESS_AWAIT([page valueForKey:@"study"] && row(2).studyText);
    SGRWordStudy *paused = [page valueForKey:@"study"];
    check(row(2).studyText(), @"failed active line still opens its breakdown");
    HARNESS_AWAIT(root.presentedViewController.view.window && !root.presentedViewController.transitionCoordinator);
    UITableViewController *list = (id)((UINavigationController *)root.presentedViewController).topViewController;
    [list tableView:list.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    HARNESS_AWAIT(retried != nil);
    NSUInteger retryCount = SGHarnessStudyRequests;
    retried(@[@[@"laɪn", @"행", @"noun"], @[@"tuː", @"둘", @"number"]], NO);
    UIBarButtonItem *done = list.navigationItem.rightBarButtonItem;
    [UIApplication.sharedApplication sendAction:done.action to:done.target from:done forEvent:nil];
    HARNESS_AWAIT(!root.presentedViewController && !list.view.window && !root.transitionCoordinator);
    check([page valueForKey:@"study"] == paused && [paused.accessibilityLabel containsString:@"행"] &&
          [paused.subviews.firstObject.backgroundColor isEqual:UIColor.labelColor] &&
          SGHarnessStudyRequests == retryCount, @"sheet retry refreshes the same paused strip without another lookup");
    SGHarnessStudyResponse = nil;

    SGRKaraokeLineView *original = row(2);
    check(original.studyText(), @"reopen the original line for actions");
    HARNESS_AWAIT(root.presentedViewController.view.window && !root.presentedViewController.transitionCoordinator);
    list = (id)((UINavigationController *)root.presentedViewController).topViewController;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsStyleDidChangeNotification object:nil];
    HARNESS_AWAIT(row(2) && row(2) != original);
    SGHarnessStartClock(256250, 0, -1, 0);
    autoTick(page);
    HARNESS_AWAIT(!row(2) && row(64).active);
    UIMenu *menu = list.navigationItem.leftBarButtonItem.menu;
    __block NSString *selected;
    SGHarnessLyricCardPresented = ^(NSArray<SGRLyricCardLine *> *cards, NSUInteger picked) {
        if (picked < cards.count) selected = cards[picked].text;
    };
    check(itemIn(menu, @"Copy") && itemIn(menu, @"Share") && itemIn(menu, @"Edit") &&
          tap(itemIn(menu, @"Share as Card")) && extrasWait(^BOOL { return [selected isEqual:@"line 2"]; }),
          @"line actions still select the original lyric after a restyle and eviction during playback");
    SGHarnessLyricCardPresented = nil;
    [page removeFromSuperview];
    compactStudyChecks(root);
    SGRKaraokeStyle *style = [[SGRKaraokeStyle alloc] initWithSize:30 order:@[@(SGRLyricsTextLyrics)]
        pronunciation:NO translation:NO romanised:NO];
    style.study = YES;
    SGKaraokeLine *arabic = sungLine(0, @"نور القمر");
    SGKaraokeLine *sample = SGRLyricsSampleLines().firstObject;
    NSArray *rooms;
    SGKaraokeLine *numbers = sungLine(0, @"one two");
    SGRKaraokeLineTops(@[arabic, sample, numbers], 320, style, 16, NO, &rooms);
    SGHarnessStudyResponse = ^(BOOL retry, SGLyricsStudyReply done) {
        done(@[@[@"wʌn", @"first number", @"cardinal"], @[@"tuː", @"second number", @"cardinal"]], NO);
    };
    SGRWordStudy *cached = [[SGRWordStudy alloc] initWithLine:numbers index:2 style:style width:320 size:30 preview:NO];
    cached.traitOverrides.displayScale = 2;
    __block BOOL resized = NO;
    [cached loadWithResize:^{ resized = YES; }];
    SGHarnessStudyResponse = nil;
    check(cached && !resized && !cached.subviews.count, @"cached study rows wait for fitting without a resize");
    [cached showTime:650];
    [cached fitBelowLine:0 viewport:0 compact:NO];
    UIView *chip = cached.subviews.lastObject;
    check([cached.accessibilityLabel containsString:@"second number"] &&
          [chip.backgroundColor isEqual:UIColor.labelColor], @"first fit at initial dimensions shows the cached current token");
    [cached fitBelowLine:0 viewport:0 compact:NO];
    check(chip == cached.subviews.lastObject, @"equal fit reuses cached chips");
    [cached fitBelowLine:0 viewport:320 compact:NO];
    check(chip != cached.subviews.lastObject && [cached.subviews.lastObject.backgroundColor isEqual:UIColor.labelColor],
          @"viewport change refits and retains highlight");
    NSUInteger requests = SGHarnessStudyRequests;
    SGRWordStudy *(^preview)(SGKaraokeLine *) = ^SGRWordStudy *(SGKaraokeLine *song) {
        SGRWordStudy *band = [[SGRWordStudy alloc] initWithLine:song index:0 style:style width:320 size:30 preview:YES];
        band.traitOverrides.displayScale = 2;
        [band loadWithResize:^{}];
        [band fitBelowLine:0 viewport:320 compact:NO];
        return band;
    };
    SGRWordStudy *rtl = preview(arabic);
    check(CGRectGetMaxX(rtl.subviews.firstObject.frame) == 320 &&
          CGRectGetMaxX(rtl.subviews.lastObject.frame) < CGRectGetMinX(rtl.subviews.firstObject.frame),
          @"Arabic tokens read right to left from the right edge");
    SGRWordStudy *demo = preview(sample);
    check(CGRectGetMinX(demo.subviews.firstObject.frame) == 0 && [demo.accessibilityLabel containsString:@"laɪt"] &&
          [demo.accessibilityLabel containsString:@"glow"] && requests == SGHarnessStudyRequests,
          @"the leading preview has pronunciation and meaning without contacting AI");
    SGHarnessStartClock(0, 1, -1, 0);
    if (saved) [defaults setObject:saved forKey:SGRKeyLyricsStudy];
    else [defaults removeObjectForKey:SGRKeyLyricsStudy];
}
