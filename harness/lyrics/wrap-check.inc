// Included by translation-check.m. How the real line view wraps its words into rows: a word timed syllable by
// syllable (the items after the first joined) is never split across two rows unless it is wider than a row.
// Widths are measured from the style's own font, so the rows below hold at any font; a line view is made
// as wide as the row each case wants.
#import "Redesigned/Lyrics/SGRKaraokeInternal.h"
extern NSNumber *SGHarnessReducedMotion;

static SGKaraokeLine *wrapLine(NSArray<NSString *> *texts, NSIndexSet *joined) {
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    NSInteger at = 0;
    for (NSUInteger i = 0; i < texts.count; i++) {
        SGKaraokeWord *word = [SGKaraokeWord new];
        word.text = texts[i];
        word.joined = [joined containsIndex:i];
        word.start = at;
        word.end = at + 200;
        at += 200;
        [words addObject:word];
    }
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = words;
    line.start = 0;
    line.end = at;
    line.timing = SGKaraokeTimingWords;
    return line;
}

static CGFloat wrapWide(NSString *text, UIFont *font) {
    return ceil([text sizeWithAttributes:@{NSFontAttributeName: font}].width);
}

static UIView *wrapView(SGKaraokeLine *line, CGFloat width, id style) {
    UIView *view = ((id (*)(id, SEL, id, CGFloat, id, id, BOOL, BOOL))objc_msgSend)([NSClassFromString(@"SGRKaraokeLineView") alloc],
        NSSelectorFromString(@"initWithLine:width:style:under:blurred:sweepsEstimates:"), line, width, style, nil, NO, NO);
    view.traitOverrides.displayScale = 2;
    return view;
}

static void wrapExtras(id style, SGKaraokeLine *line, NSArray<SGLyricsRuby *> *ruby, NSString *reading) {
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    NSUInteger start = 0;
    for (SGKaraokeWord *word in line.words) {
        if (start && !word.joined) start++;
        [ranges addObject:[NSValue valueWithRange:NSMakeRange(start, word.text.length)]];
        start += word.text.length;
    }
    SGKaraokeLine *spoken = reading ? wrapLine(@[reading], NSIndexSet.indexSet) : nil;
    SGLyricsPreparedExtras *extras = ((id (*)(id, SEL, id, id, id, id))objc_msgSend)([SGLyricsPreparedExtras alloc],
        NSSelectorFromString(@"initWithPronunciation:ranges:wordRanges:ruby:"), spoken,
        spoken ? @[[NSValue valueWithRange:NSMakeRange(0, start)]] : @[], ranges, ruby);
    [style setValue:@{line.words: extras} forKey:@"extras"];
}

static void wrapRubyCheck(id style, NSArray<NSString *> *texts, CGFloat width, NSString *reading,
                          NSArray<NSString *> *expected, NSArray<NSNumber *> *anchors, BOOL right) {
    SGKaraokeLine *line = wrapLine(texts, [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(1, texts.count - 1)]);
    if (right) line.align = SGKaraokeAlignTrailing;
    SGLyricsRuby *ruby = [SGLyricsRuby new];
    ruby.range = NSMakeRange(0, SGKaraokeLineText(line).length);
    ruby.reading = reading;
    wrapExtras(style, line, @[ruby], nil);
    UIView *view = wrapView(line, width, style);
    NSArray<UILabel *> *labels = [view valueForKey:@"furigana"];
    NSArray<UIView *> *words = [view valueForKey:@"lyricWords"];
    NSArray *actual = [labels valueForKey:@"text"];
    check([actual isEqual:expected],
        [NSString stringWithFormat:@"wrapped ruby preserves whole reading graphemes: %@ (expected %@)", actual, expected]);
    BOOL placed = labels.count == anchors.count;
    for (NSUInteger i = 0; i < MIN(labels.count, anchors.count); i++) {
        CGRect frame = [labels[i] convertRect:labels[i].bounds toView:view];
        CGRect word = words[anchors[i].unsignedIntegerValue].frame;
        placed &= fabs(CGRectGetMaxY(frame) - CGRectGetMinY(word)) < 0.01 &&
            CGRectGetMinX(frame) >= -0.01 && CGRectGetMaxX(frame) <= width + 0.01;
    }
    check(placed, @"every ruby fragment is above its own row and inside that row's horizontal bounds");
}

// The rows and sweep offsets the line view gives each word, as the row's index by the word view's centre.
static void wrapPlaces(NSArray<NSString *> *texts, NSIndexSet *joined, CGFloat width, id style, NSArray<NSNumber *> **rows, NSArray<NSNumber *> **offsets) {
    UIView *lineView = wrapView(wrapLine(texts, joined), width, style);
    NSMutableArray<NSNumber *> *ys = [NSMutableArray array], *found = [NSMutableArray array], *sweep = [NSMutableArray array];
    for (UIView *word in [lineView valueForKey:@"words"]) {
        if (![ys containsObject:@(word.center.y)]) [ys addObject:@(word.center.y)];
    }
    [ys sortUsingSelector:@selector(compare:)];
    for (UIView *word in [lineView valueForKey:@"words"]) {
        [found addObject:@([ys indexOfObject:@(word.center.y)])];
        [sweep addObject:[word valueForKey:@"offset"]];
    }
    *rows = found;
    *offsets = sweep;
}

static NSString *acrossRow(NSArray<UIView *> *words) {
    NSArray *across = [words sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@(a.center.x) compare:@(b.center.x)];
    }];
    NSMutableString *text = [NSMutableString string];
    UIView *left = nil;
    for (UIView *word in across) {
        if (left) {
            CGFloat gap = CGRectGetMinX(word.frame) - CGRectGetMaxX(left.frame);
            if (gap < 0 || left.center.y != word.center.y) return nil;
            [text appendString:gap ? @" " : @"+"];
        }
        [text appendString:[word valueForKeyPath:@"word.text"]];
        left = word;
    }
    return text;
}

static void mixedRowChecks(SGRKaraokeStyle *style) {
    for (NSArray *pair in @[
        @[@"يا صديقي we go home", @"we go home صديقي يا"],
        @[@"Oh يا صديقي yes", @"Oh صديقي يا yes"],
        @[@"ليلة Road 66", @"Road 66 ليلة"],
        @[@"يا one - two - ليلة", @"ليلة - one - two يا"],
    ]) {
        SGKaraokeLine *line = wrapLine([pair[0] componentsSeparatedByString:@" "], nil);
        NSArray *words = [wrapView(line, 700, style) valueForKey:@"lyricWords"];
        check([acrossRow(words) isEqual:pair[1]], [NSString stringWithFormat:@"mixed verse reads in visual order: %@", pair[1]]);
    }
    SGKaraokeLine *arabic = wrapLine(@[@"مرحبا", @"يا", @"صديقي"], nil);
    arabic.pronunciation = wrapLine(@[@"mar", @"haba", @"ya", @"sadiqi"], [NSIndexSet indexSetWithIndex:1]);
    arabic.pronunciation.words[0].end = arabic.pronunciation.words[1].start = 100;
    arabic.pronunciation.words[1].end = arabic.pronunciation.words[2].start = 200;
    arabic.pronunciation.words[2].end = arabic.pronunciation.words[3].start = 400;
    SGRKaraokeStyle *paired = [[SGRKaraokeStyle alloc] initWithSize:30 order:@[@0,@1] pronunciation:YES translation:NO romanised:NO];
    NSArray *words = [wrapView(arabic, 700, paired) valueForKey:@"words"];
    check(words.count == 7 && [acrossRow([words subarrayWithRange:NSMakeRange(3, 4)]) isEqual:@"sadiqi ya mar+haba"],
          @"a Latin reading keeps joined syllables in order under their Arabic word");
    SGKaraokeLine *held = wrapLine(@[@"Oh", @"صديقي", @"yes"], nil);
    held.words[1].end = held.words[2].start = 2000;
    held.words[2].end = held.end = 2200;
    SGRKaraokeLineView *view = (id)wrapView(held, 700, style);
    view.active = YES;
    [view showTime:1100];
    UIView *lit = [[view valueForKey:@"words"][1] valueForKey:@"lit"];
    CAGradientLayer *fill = (id)lit.layer.mask;
    check([lit isKindOfClass:UILabel.class] && fill.startPoint.x == 1 && fill.endPoint.x == 0,
          @"a held Arabic word in an English line stays joined and fills from the right");
}

static NSData *sweepPixels(UIView *row) {
    const CGFloat scale = 2;
    size_t width = ceil(scale * row.bounds.size.width), height = ceil(scale * row.bounds.size.height);
    NSMutableData *pixels = [NSMutableData dataWithLength:4 * width * height];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, 4 * width, space,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    CGContextScaleCTM(context, scale, scale);
    [row.layer renderInContext:context];
    CGContextRelease(context);
    return pixels;
}

static void sweepFrameChecks(SGRKaraokeStyle *style) {
    SGKaraokeLine *line = wrapLine(@[@"Paper", @"boats", @"drift", @"under", @"lamps"], nil);
    SGRKaraokeLineView *row = (id)wrapView(line, 400, style);
    row.active = YES;
    NSArray<UIView *> *words = [row valueForKey:@"words"];
    NSArray<UIView *> *ink = [words valueForKey:@"lit"];
    NSData *start = nil;
    for (NSNumber *ms in @[@0, @500, @1000, @100]) {
        [row showTime:ms.doubleValue];
        NSData *drawn = sweepPixels(row);
        if (!ms.integerValue) start = drawn;
        if (ms.integerValue == 500)
            check(!ink[0].hidden && !ink[0].layer.mask && !ink[1].hidden && !ink[1].layer.mask &&
                  !ink[2].hidden && ink[2].layer.mask && ink[3].hidden && ink[4].hidden,
                  @"only the word being sung needs a visible sweep mask");
        if (ms.integerValue == 1000) check(![start isEqual:drawn], @"the sweep changes the rendered ink");
        if (ms.integerValue == 100)
            check(!ink[0].hidden && ink[0].layer.mask && !ink[0].layer.mask.animationKeys.count && ink[1].hidden,
                  @"a backward seek restores the feather immediately");

        SGRKaraokeLineView *reference = (id)wrapView(line, 400, style);
        reference.active = YES;
        [reference showTime:ms.doubleValue];
        for (UIView *word in [reference valueForKey:@"words"]) {
            UIView *lit = [word valueForKey:@"lit"];
            lit.hidden = NO;
            lit.layer.mask = [word valueForKey:@"fill"];
        }
        NSData *masked = sweepPixels(reference);
        const uint8_t *a = drawn.bytes, *b = masked.bytes;
        int difference = 0;
        for (NSUInteger i = 0; i < drawn.length; i++) difference = MAX(difference, abs(a[i] - b[i]));
        // A mask adds another alpha rounding pass.
        check(difference <= 2, [NSString stringWithFormat:@"trimmed sweep matches fully masked pixels at %@ ms (max delta %d)", ms, difference]);
    }
}

static void wrapChecks(void) {
    id style = ((id (*)(id, SEL, CGFloat, NSArray *, BOOL, BOOL, BOOL))objc_msgSend)([NSClassFromString(@"SGRKaraokeStyle") alloc],
        NSSelectorFromString(@"initWithSize:order:pronunciation:translation:romanised:"), 30, SGRLyricsTextOrder(), NO, NO, NO);
    UIFont *font = [style valueForKey:@"lyrics"];
    CGFloat space = wrapWide(@" ", font);
    NSArray<NSNumber *> *rows, *offsets;
    mixedRowChecks(style);
    sweepFrameChecks(style);

    CGFloat three = 3 * wrapWide(@"word", font) + 2 * space + 1;
    wrapPlaces(@[@"word", @"word", @"word", @"word"], nil, three, style, &rows, &offsets);
    check([rows isEqual:@[@0,@0,@1,@1]], @"four words that fit three across leave no orphan");
    wrapPlaces(@[@"あ", @"あ", @"あ", @"あ"], [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(1, 3)],
               3 * wrapWide(@"あ", font) + 1, style, &rows, &offsets);
    check([rows isEqual:@[@0,@0,@1,@1]], @"four joined kana balance without spaces");
    SGKaraokeLine *aside = wrapLine(@[@"la"], nil);
    aside.translation = @"word word word word";
    SGRKaraokeStyle *translated = [[SGRKaraokeStyle alloc] initWithSize:30 order:@[@0,@2] pronunciation:NO translation:YES romanised:NO];
    CGFloat translationWidth = 3 * wrapWide(@"word", translated.translation) + 2 * wrapWide(@" ", translated.translation) + 1;
    UIView *row = wrapView(aside, translationWidth, translated);
    UILabel *translation = [row valueForKey:@"translation"];
    check([translation.text isEqual:@"word word\u2028word word"] && [row.accessibilityValue isEqual:@"word word word word"] &&
          CGRectGetMaxY(translation.frame) <= row.bounds.size.height,
          @"balanced translation rows fit the view and VoiceOver reads the original text");

    // One syllable still fits where its row ends and the next does not: "cra" + "zy" goes down whole, "one two" stays.
    CGFloat edge = wrapWide(@"one", font) + space + wrapWide(@"two", font) + space + wrapWide(@"cra", font) + wrapWide(@"zy", font) - 1;
    wrapPlaces(@[@"one", @"two", @"cra", @"zy"], [NSIndexSet indexSetWithIndex:3], edge, style, &rows, &offsets);
    check([rows isEqualToArray:@[@0, @0, @1, @1]], [NSString stringWithFormat:@"a syllable run at the row's edge goes down whole: rows %@", [rows componentsJoinedByString:@","]]);
    CGFloat two = wrapWide(@"one", font) + space, run = two + wrapWide(@"two", font);
    check(offsets.count == 4 && fabs(offsets[2].doubleValue - run) < 0.01 && fabs(offsets[3].doubleValue - (run + wrapWide(@"cra", font))) < 0.01,
          [NSString stringWithFormat:@"the moved run's sweep offsets follow the row before it: %@", [offsets componentsJoinedByString:@","]]);

    // A run wider than a row is broken inside, where it does not fit.
    CGFloat wide = wrapWide(@"mmmm", font);
    wrapPlaces(@[@"a", @"mmmm", @"mmmm", @"mmmm"], [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(2, 2)], 2 * wide + 1, style, &rows, &offsets);
    check([rows isEqualToArray:@[@0, @0, @1, @1]], [NSString stringWithFormat:@"a run wider than a row breaks inside: rows %@", [rows componentsJoinedByString:@","]]);

    // A line of an unspaced script, every item joined to the one before, wraps at the row's width.
    CGFloat kana = wrapWide(@"あ", font);
    wrapPlaces(@[@"あ", @"あ", @"あ", @"あ", @"あ", @"あ", @"あ", @"あ"], [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(1, 7)], 3 * kana + 1, style, &rows, &offsets);
    check([rows isEqualToArray:@[@0, @0, @0, @1, @1, @1, @2, @2]], [NSString stringWithFormat:@"a fully joined line wraps: rows %@", [rows componentsJoinedByString:@","]]);

    // Words with nothing joined wrap one by one, as before.
    wrapPlaces(@[@"mmmm", @"mmmm", @"mmmm", @"mmmm"], [NSIndexSet indexSet], 2 * wide + space + 1, style, &rows, &offsets);
    check([rows isEqualToArray:@[@0, @0, @1, @1]], [NSString stringWithFormat:@"words that are not joined wrap as before: rows %@", [rows componentsJoinedByString:@","]]);

    [style setValue:[UIFont systemFontOfSize:12] forKey:@"furigana"];
    CGFloat han = wrapWide(@"甲", font), edgeTwo = 2 * han + 1;
    wrapRubyCheck(style, @[@"甲", @"乙", @"丙", @"丁"], 3 * han + 1, @"あいうえ",
        @[@"あい", @"うえ"], @[@0, @2], NO);
    wrapRubyCheck(style, @[@"甲", @"乙", @"丙", @"丁"], edgeTwo, @"か\u3099きくけ",
        @[@"か\u3099き", @"くけ"], @[@0, @2], NO);
    wrapRubyCheck(style, @[@"甲", @"乙", @"丙"], han + 1, @"あいうえおか",
        @[@"あい", @"うえ", @"おか"], @[@0, @1, @2], YES);
    wrapRubyCheck(style, @[@"𠮷", @"野", @"家"], wrapWide(@"𠮷", font) + wrapWide(@"野", font) + 1,
        @"よしのや", @[@"よしの", @"や"], @[@0, @2], NO);
    wrapRubyCheck(style, @[@"甲", @"乙"], edgeTwo, @"あいうえおかきくけこさしすせそたちつてとなにぬねの",
        @[@"あいうえおかきくけこさしすせそたちつてとなにぬねの"], @[@0], NO);

    // A known per-character reading is authoritative; do not redistribute it over the compound.
    SGKaraokeLine *known = wrapLine(@[@"甲", @"乙"], [NSIndexSet indexSetWithIndex:1]);
    SGLyricsRuby *first = [SGLyricsRuby new], *second = [SGLyricsRuby new];
    first.range = NSMakeRange(0, 1); first.reading = @"こう";
    second.range = NSMakeRange(1, 1); second.reading = @"おつ";
    wrapExtras(style, known, @[first, second], nil);
    UIView *knownView = wrapView(known, han + 1, style);
    check([[[knownView valueForKey:@"furigana"] valueForKey:@"text"] isEqual:@[@"こう", @"おつ"]],
          @"known character readings remain intact across rows");

    // Generated pronunciation uses the same source-row boundaries, not just the first source word.
    id paired = ((id (*)(id, SEL, CGFloat, NSArray *, BOOL, BOOL, BOOL))objc_msgSend)([NSClassFromString(@"SGRKaraokeStyle") alloc],
        NSSelectorFromString(@"initWithSize:order:pronunciation:translation:romanised:"), 30, @[@0, @1], YES, NO, NO);
    SGKaraokeLine *compound = wrapLine(@[@"甲", @"乙", @"丙", @"丁"],
        [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(1, 3)]);
    wrapExtras(paired, compound, @[], @"a\u0301bcd");
    UIView *pairedView = wrapView(compound, edgeTwo, paired);
    NSArray<UIView *> *all = [pairedView valueForKey:@"words"];
    NSArray<UIView *> *spoken = all.count >= 4 ? [all subarrayWithRange:NSMakeRange(4, all.count - 4)] : @[];
    check([[[spoken valueForKey:@"word"] valueForKey:@"text"] isEqual:@[@"a\u0301b", @"cd"]],
          @"generated pronunciation splits a wrapped compound without splitting a combining grapheme");
    check([[[spoken valueForKey:@"word"] valueForKey:@"start"] isEqual:@[@0, @400]] &&
          [[[spoken valueForKey:@"word"] valueForKey:@"end"] isEqual:@[@400, @800]],
          @"pronunciation fragments retain the source words' clocks without invented sub-word timing");
    BOOL aligned = spoken.count == 2;
    if (aligned) {
        aligned = CGRectGetMinY(spoken[0].frame) > CGRectGetMinY(all[0].frame) &&
            CGRectGetMaxY(spoken[0].frame) < CGRectGetMinY(all[2].frame) &&
            CGRectGetMinY(spoken[1].frame) > CGRectGetMinY(all[2].frame);
        for (UIView *word in spoken)
            aligned &= CGRectGetMinX(word.frame) >= -0.01 && CGRectGetMaxX(word.frame) <= edgeTwo + 0.01;
    }
    check(aligned, @"each generated pronunciation fragment follows its source row within the row bounds");

    id above = ((id (*)(id, SEL, CGFloat, NSArray *, BOOL, BOOL, BOOL))objc_msgSend)([NSClassFromString(@"SGRKaraokeStyle") alloc],
        NSSelectorFromString(@"initWithSize:order:pronunciation:translation:romanised:"), 30, @[@1, @0], YES, NO, NO);
    wrapExtras(above, compound, @[], @"a\u0301bcd");
    CGFloat aboveWidth = 2 * wrapWide(@"甲", [above valueForKey:@"lyrics"]) + 1;
    UIView *aboveView = wrapView(compound, aboveWidth, above);
    NSArray<UIView *> *aboveWords = [aboveView valueForKey:@"words"];
    BOOL aboveAligned = aboveWords.count == 6;
    if (aboveAligned) {
        aboveAligned = CGRectGetMinY(aboveWords[4].frame) < CGRectGetMinY(aboveWords[0].frame) &&
            CGRectGetMinY(aboveWords[5].frame) > CGRectGetMaxY(aboveWords[0].frame) &&
            CGRectGetMinY(aboveWords[5].frame) < CGRectGetMinY(aboveWords[2].frame);
    }
    check(aboveAligned, @"pronunciation-first order places each fragment above its own source row");

    // Issue #302: an unspaced CJK line delivered as a single word wraps within the viewport without
    // losing characters, breaking sweep continuity, or breaking sourceOffsetAt:.
    NSString *cjkLine = @"我喝來喝去可樂還是要剩一點";
    SGKaraokeLine *singleCJK = wrapLine(@[cjkLine], NSIndexSet.indexSet);
    singleCJK.words.firstObject.start = 1000;
    singleCJK.words.firstObject.end = 4900;
    singleCJK.start = 1000;
    singleCJK.end = 4900;
    CGFloat cjkWidth = 10 * wrapWide(@"我", font) + 1;
    UIView *cjkView = wrapView(singleCJK, cjkWidth, style);
    NSArray<UIView *> *cjkWords = [cjkView valueForKey:@"lyricWords"];
    NSMutableString *rebuiltCJK = [NSMutableString string];
    BOOL cjkFits = cjkWords.count >= 2;
    BOOL cjkTimes = cjkWords.count >= 2;
    CGFloat expectedOffset = 0;
    NSInteger prevEnd = 1000;
    NSMutableSet<NSNumber *> *cjkRowYs = [NSMutableSet set];
    for (NSUInteger i = 0; i < cjkWords.count; i++) {
        UIView *wView = cjkWords[i];
        SGKaraokeWord *w = [wView valueForKey:@"word"];
        [rebuiltCJK appendString:w.text ?: @""];
        [cjkRowYs addObject:@(round(CGRectGetMinY(wView.frame)))];
        cjkFits &= CGRectGetMinX(wView.frame) >= -0.01 && CGRectGetMaxX(wView.frame) <= cjkWidth + 0.01;
        CGFloat off = [[wView valueForKey:@"offset"] doubleValue];
        cjkFits &= fabs(off - expectedOffset) < 0.01;
        expectedOffset += wView.bounds.size.width;
        cjkTimes &= (i == 0 ? !w.joined : w.joined) && w.start == prevEnd && w.end >= w.start;
        prevEnd = w.end;
    }
    cjkTimes &= prevEnd == 4900;
    check([rebuiltCJK isEqualToString:cjkLine] && cjkRowYs.count >= 2 && cjkFits,
          @"single-token unspaced CJK line wraps across rows within viewport width with continuous sweep offsets");
    check(cjkTimes, @"wrapped single-token CJK fragments partition timing monotonically from start to end");
    NSUInteger hitSecondRow = ((NSUInteger (*)(id, SEL, CGPoint))objc_msgSend)(cjkView,
        NSSelectorFromString(@"sourceOffsetAt:"), cjkWords.lastObject.center);
    check(hitSecondRow != NSNotFound && hitSecondRow < cjkLine.length && hitSecondRow > 0,
          @"sourceOffsetAt: resolves taps on wrapped fragments without indexing past line.words");

    // Reported second overflowing Traditional Chinese line also wraps cleanly.
    NSString *cjkSecond = @"一年前的我們過得那麼快樂";
    UIView *cjkSecondView = wrapView(wrapLine(@[cjkSecond], NSIndexSet.indexSet), cjkWidth, style);
    NSArray<UIView *> *cjkSecondWords = [cjkSecondView valueForKey:@"lyricWords"];
    BOOL cjkSecondFits = cjkSecondWords.count >= 2;
    for (UIView *wView in cjkSecondWords)
        cjkSecondFits &= CGRectGetMinX(wView.frame) >= -0.01 && CGRectGetMaxX(wView.frame) <= cjkWidth + 0.01;
    check(cjkSecondFits && [[[cjkSecondWords valueForKey:@"word"] valueForKey:@"text"] componentsJoinedByString:@""].length == cjkSecond.length,
          @"second reported unspaced CJK line wraps within viewport width");

    // Oversized unbroken non-CJK token wraps on composed character boundaries without splitting combining marks.
    NSString *longToken = @"Supercalifragilisticexpialidocious";
    CGFloat narrowWidth = 8 * wrapWide(@"m", font);
    UIView *longView = wrapView(wrapLine(@[longToken], NSIndexSet.indexSet), narrowWidth, style);
    NSArray<UIView *> *longWords = [longView valueForKey:@"lyricWords"];
    BOOL longFits = longWords.count >= 2;
    for (UIView *wView in longWords)
        longFits &= CGRectGetMinX(wView.frame) >= -0.01 && CGRectGetMaxX(wView.frame) <= narrowWidth + 0.01;
    check(longFits && [[[[longWords valueForKey:@"word"] valueForKey:@"text"] componentsJoinedByString:@""] isEqualToString:longToken],
          @"oversized unbroken non-CJK token wraps within viewport width without losing characters");

    NSString *combining = @"a\u0301b\u0301c\u0301d\u0301e\u0301f\u0301";
    CGFloat combWidth = 2 * wrapWide(@"a\u0301", font) + 1;
    UIView *combView = wrapView(wrapLine(@[combining], NSIndexSet.indexSet), combWidth, style);
    NSArray<UIView *> *combWords = [combView valueForKey:@"lyricWords"];
    BOOL combIntact = combWords.count >= 2;
    for (UIView *wView in combWords) {
        NSString *piece = [[wView valueForKey:@"word"] text];
        combIntact &= piece.length > 0 && [piece characterAtIndex:0] != 0x0301 &&
            CGRectGetMaxX(wView.frame) <= combWidth + 0.01;
    }
    check(combIntact && [[[[combWords valueForKey:@"word"] valueForKey:@"text"] componentsJoinedByString:@""] isEqualToString:combining],
          @"oversized token splitting preserves composed character sequences");

    // Duet right-aligned oversized CJK line and RTL oversized token both stay right-aligned within [0, width].
    SGKaraokeLine *duetCJK = wrapLine(@[cjkLine], NSIndexSet.indexSet);
    duetCJK.align = SGKaraokeAlignTrailing;
    UIView *duetView = wrapView(duetCJK, cjkWidth, style);
    NSArray<UIView *> *duetWords = [duetView valueForKey:@"lyricWords"];
    BOOL duetRight = duetWords.count >= 2;
    for (UIView *wView in duetWords)
        duetRight &= CGRectGetMinX(wView.frame) >= -0.01 && fabs(CGRectGetMaxX(wView.frame) - cjkWidth) < 0.01;
    check(duetRight, @"duet right-aligned oversized CJK line aligns each wrapped row to the trailing edge");

    NSString *rtlToken = @"مرحباأهلاوسهلابكمجميعا";
    CGFloat rtlWidth = 8 * wrapWide(@"م", font);
    UIView *rtlView = wrapView(wrapLine(@[rtlToken], NSIndexSet.indexSet), rtlWidth, style);
    NSArray<UIView *> *rtlWords = [rtlView valueForKey:@"lyricWords"];
    BOOL rtlRight = rtlWords.count >= 2;
    for (UIView *wView in rtlWords)
        rtlRight &= CGRectGetMinX(wView.frame) >= -0.01 && fabs(CGRectGetMaxX(wView.frame) - rtlWidth) < 0.01;
    check(rtlRight && [[[[rtlWords valueForKey:@"word"] valueForKey:@"text"] componentsJoinedByString:@""] isEqualToString:rtlToken],
          @"oversized RTL token wraps right-aligned within viewport width");

    // Paired generated pronunciation and backing vocals on an oversized single-token CJK line both wrap within bounds.
    SGKaraokeLine *pairedCJK = wrapLine(@[cjkLine], NSIndexSet.indexSet);
    pairedCJK.backing = wrapLine(@[cjkSecond], NSIndexSet.indexSet);
    wrapExtras(paired, pairedCJK, @[], @"wohelaihequkelehaishengyidian");
    UIView *pairedCJKView = wrapView(pairedCJK, cjkWidth, paired);
    NSArray<UIView *> *pairedAll = [pairedCJKView valueForKey:@"words"];
    NSArray<UIView *> *pairedLyrics = [pairedCJKView valueForKey:@"lyricWords"];
    NSArray<UIView *> *pairedSpoken = [pairedAll subarrayWithRange:NSMakeRange(pairedLyrics.count, pairedAll.count - pairedLyrics.count)];
    BOOL pairedFits = pairedLyrics.count >= 2 && pairedSpoken.count >= 2;
    for (UIView *wView in pairedAll)
        pairedFits &= CGRectGetMinX(wView.frame) >= -0.01 && CGRectGetMaxX(wView.frame) <= cjkWidth + 0.01;
    UIView *backingView = [pairedCJKView valueForKey:@"backing"];
    NSArray<UIView *> *backingWords = [backingView valueForKey:@"lyricWords"];
    CGFloat narrowBackingWidth = 5 * wrapWide(@"一", [font fontWithSize:round(font.pointSize * 0.62)]);
    SGKaraokeLine *narrowParent = wrapLine(@[@"hi"], NSIndexSet.indexSet);
    narrowParent.backing = wrapLine(@[cjkSecond], NSIndexSet.indexSet);
    UIView *narrowBackingParent = wrapView(narrowParent, narrowBackingWidth, style);
    NSArray<UIView *> *narrowBackingWords = [[narrowBackingParent valueForKey:@"backing"] valueForKey:@"lyricWords"];
    BOOL backingFits = backingWords.count >= 1 && narrowBackingWords.count >= 2;
    for (UIView *wView in narrowBackingWords)
        backingFits &= CGRectGetMinX(wView.frame) >= -0.01 && CGRectGetMaxX(wView.frame) <= narrowBackingWidth + 0.01;
    check(pairedFits && backingFits, @"paired pronunciation and backing vocals wrap oversized tokens within row bounds");

    // Held-word glow, letter-wave, and motion continuity across wrapped fragments (issue #302 B1).
    NSNumber *savedReduced = SGHarnessReducedMotion;
    SGRLyricsLook savedLook = SGRLyricsLookNow();
    SGHarnessReducedMotion = @NO;
    SGRLyricsLook motionLook = savedLook;
    motionLook.glow = motionLook.wave = 1;
    motionLook.motion = SGRLyricsMotionNatural;
    SGRSetLyricsLook(motionLook, nil);
    style = [[SGRKaraokeStyle alloc] initWithSize:30 order:SGRLyricsTextOrder() pronunciation:NO translation:NO romanised:NO];

    // 1) Held word (1200 ms >= 900 ms) split into two fragments each < 900 ms still glows and waves continuously.
    SGKaraokeLine *shortHeld = wrapLine(@[cjkLine], NSIndexSet.indexSet);
    shortHeld.words.firstObject.start = 1000;
    shortHeld.words.firstObject.end = 2200;
    shortHeld.start = 1000;
    shortHeld.end = 2200;
    CGFloat halfCJKWidth = 7 * wrapWide(@"我", font) + 1;
    SGRKaraokeLineView *heldView = (SGRKaraokeLineView *)wrapView(shortHeld, halfCJKWidth, style);
    heldView.active = YES;
    NSArray<UIView *> *heldWords = [heldView valueForKey:@"lyricWords"];
    BOOL eachSub900 = heldWords.count == 2;
    for (UIView *wView in heldWords) {
        SGKaraokeWord *w = [wView valueForKey:@"word"];
        eachSub900 &= (w.end - w.start) < 900;
    }
    NSArray<UILabel *> *frag0Letters = heldWords.count == 2 ? [heldWords[0] valueForKey:@"litLetters"] : nil;
    NSArray<UILabel *> *frag1Letters = heldWords.count == 2 ? [heldWords[1] valueForKey:@"litLetters"] : nil;
    check(eachSub900 && frag0Letters.count > 0 && frag1Letters.count > 0,
          @"wrapped held word >= 900 ms keeps letter-wave on fragments individually shorter than 900 ms");

    [heldView showTime:1400];
    CGFloat glow0At1400 = [[heldWords[0] valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat wave0FirstAt1400 = frag0Letters.firstObject.transform.ty;
    CGFloat wave1LastAt1400 = frag1Letters.lastObject.transform.ty;
    check(glow0At1400 > 0 && wave0FirstAt1400 < 0 && wave1LastAt1400 == 0,
          @"wrapped held word glows and lifts early letters while later row letters wait for the sweep");

    [heldView showTime:1900];
    CGFloat glow0At1900 = [[heldWords[0] valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat glow1At1900 = [[heldWords[1] valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat wave0FirstAt1900 = frag0Letters.firstObject.transform.ty;
    CGFloat wave1FirstAt1900 = frag1Letters.firstObject.transform.ty;
    double nextAt1900 = [heldView nextMotionAt:1900];
    check(glow0At1900 > glow0At1400 && fabs(glow0At1900 - glow1At1900) < 0.001 &&
          wave0FirstAt1900 < 0 && wave1FirstAt1900 < 0 && nextAt1900 == 1900,
          @"wrapped held word keeps continuous glow, wave, and motion across the fragment boundary");

    [heldView showTime:2150];
    CGFloat peakGlow = [[heldWords[0] valueForKey:@"lit"] layer].shadowOpacity;
    [heldView showTime:2425];
    CGFloat fadeGlow0 = [[heldWords[0] valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat fadeGlow1 = [[heldWords[1] valueForKey:@"lit"] layer].shadowOpacity;
    [heldView showTime:2750];
    CGFloat endGlow0 = [[heldWords[0] valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat endGlow1 = [[heldWords[1] valueForKey:@"lit"] layer].shadowOpacity;
    check(fadeGlow0 > 0 && fadeGlow0 < peakGlow && fabs(fadeGlow0 - fadeGlow1) < 0.001 &&
          endGlow0 == 0 && endGlow1 == 0 && frag0Letters.firstObject.transform.ty == 0 && frag1Letters.lastObject.transform.ty == 0,
          @"wrapped held word fades glow and lands letter-wave together after the original word ends");

    // 2) Longer held word (3000 ms) with each fragment >= 900 ms does not restart glow or lift at fragment boundary.
    SGKaraokeLine *longHeld = wrapLine(@[cjkLine], NSIndexSet.indexSet);
    longHeld.words.firstObject.start = 1000;
    longHeld.words.firstObject.end = 4000;
    longHeld.start = 1000;
    longHeld.end = 4000;
    SGRKaraokeLineView *longHeldView = (SGRKaraokeLineView *)wrapView(longHeld, halfCJKWidth, style);
    longHeldView.active = YES;
    NSArray<UIView *> *longHeldWords = [longHeldView valueForKey:@"lyricWords"];
    SGKaraokeWord *firstLongFrag = [longHeldWords.firstObject valueForKey:@"word"];
    [longHeldView showTime:firstLongFrag.end - 50];
    CGFloat beforeCut0 = [[longHeldWords[0] valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat beforeCut1 = [[longHeldWords[1] valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat liftBefore0 = longHeldWords[0].transform.ty;
    CGFloat liftBefore1 = longHeldWords[1].transform.ty;
    [longHeldView showTime:firstLongFrag.end + 50];
    CGFloat afterCut0 = [[longHeldWords[0] valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat afterCut1 = [[longHeldWords[1] valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat liftAfter0 = longHeldWords[0].transform.ty;
    CGFloat liftAfter1 = longHeldWords[1].transform.ty;
    check(beforeCut0 > 0 && fabs(beforeCut0 - beforeCut1) < 0.001 &&
          afterCut0 >= beforeCut0 && fabs(afterCut0 - afterCut1) < 0.001 &&
          liftBefore0 < 0 && fabs(liftBefore0 - liftBefore1) < 0.01 &&
          liftAfter0 < 0 && fabs(liftAfter0 - liftAfter1) < 0.01,
          @"long wrapped held word does not restart glow or drop lift across fragment boundaries");

    // 3) Paired generated reading on a 1200 ms wrapped CJK lyric retains continuous glow, wave, and motion
    // across row fragments, and composes spans monotonically when fitWords splits a reading fragment again.
    SGKaraokeLine *pairedHeld = wrapLine(@[cjkLine], NSIndexSet.indexSet);
    pairedHeld.words.firstObject.start = 1000;
    pairedHeld.words.firstObject.end = 2200;
    pairedHeld.start = 1000;
    pairedHeld.end = 2200;
    wrapExtras(paired, pairedHeld, @[], @"wohelaihequkelehaishengyidian");
    SGKaraokeLine *pairedSpokenModel = ((SGLyricsPreparedExtras *)[paired valueForKey:@"extras"][pairedHeld.words]).pronunciation;
    pairedSpokenModel.words.firstObject.start = 1000;
    pairedSpokenModel.words.firstObject.end = 2200;
    pairedSpokenModel.start = 1000;
    pairedSpokenModel.end = 2200;
    SGRKaraokeLineView *pairedHeldView = (SGRKaraokeLineView *)wrapView(pairedHeld, halfCJKWidth, paired);
    pairedHeldView.active = YES;
    NSArray<UIView *> *pairedHeldAll = [pairedHeldView valueForKey:@"words"];
    NSArray<UIView *> *pairedHeldLyrics = [pairedHeldView valueForKey:@"lyricWords"];
    NSArray<UIView *> *pairedHeldSpoken = [pairedHeldAll subarrayWithRange:NSMakeRange(pairedHeldLyrics.count, pairedHeldAll.count - pairedHeldLyrics.count)];
    NSArray<UILabel *> *spoken0Letters = pairedHeldSpoken.count >= 2 ? [pairedHeldSpoken.firstObject valueForKey:@"litLetters"] : nil;
    NSArray<UILabel *> *spoken1Letters = pairedHeldSpoken.count >= 2 ? [pairedHeldSpoken.lastObject valueForKey:@"litLetters"] : nil;
    [pairedHeldView showTime:1400];
    CGFloat spGlow0At1400 = [[pairedHeldSpoken.firstObject valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat spWave0At1400 = spoken0Letters.firstObject.transform.ty;
    CGFloat spWave1At1400 = spoken1Letters.lastObject.transform.ty;
    [pairedHeldView showTime:1900];
    CGFloat spGlow0At1900 = [[pairedHeldSpoken.firstObject valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat spGlow1At1900 = [[pairedHeldSpoken.lastObject valueForKey:@"lit"] layer].shadowOpacity;
    CGFloat spWave0At1900 = spoken0Letters.firstObject.transform.ty;
    CGFloat spWave1At1900 = spoken1Letters.firstObject.transform.ty;
    [pairedHeldView showTime:2750];
    CGFloat spGlowEnd = [[pairedHeldSpoken.lastObject valueForKey:@"lit"] layer].shadowOpacity;
    check(pairedHeldSpoken.count >= 2 && spoken0Letters.count > 0 && spoken1Letters.count > 0 &&
          spGlow0At1400 > 0 && spWave0At1400 < 0 && spWave1At1400 == 0 &&
          spGlow0At1900 > spGlow0At1400 && fabs(spGlow0At1900 - spGlow1At1900) < 0.001 &&
          spWave0At1900 < 0 && spWave1At1900 < 0 && spGlowEnd == 0 && spoken1Letters.lastObject.transform.ty == 0,
          @"paired generated reading split by readingsForRows retains continuous glow, wave, and motion across rows");

    // When a readingsForRows fragment also exceeds width and is split again by fitWords, spans compose cleanly in [0, 1].
    wrapExtras(paired, pairedHeld, @[], @"wohelaihequkelehaishengyidianwohelaihequkelehaishengyidian");
    pairedSpokenModel = ((SGLyricsPreparedExtras *)[paired valueForKey:@"extras"][pairedHeld.words]).pronunciation;
    pairedSpokenModel.words.firstObject.start = 1000;
    pairedSpokenModel.words.firstObject.end = 2200;
    pairedSpokenModel.start = 1000;
    pairedSpokenModel.end = 2200;
    SGRKaraokeLayout *composedLayout = SGRKaraokeLayoutForLine(pairedHeld, halfCJKWidth, paired, -1);
    BOOL spansComposed = composedLayout.spokenSpans.count >= 3 && composedLayout.spokenSpans.count == composedLayout.spokenWords.count;
    CGFloat prevTo = 0;
    for (NSUInteger i = 0; i < composedLayout.spokenSpans.count; i++) {
        SGRKaraokeWordSpan span;
        [composedLayout.spokenSpans[i] getValue:&span];
        spansComposed &= span.start == 1000 && span.end == 2200 &&
            span.from >= -0.001 && span.to <= 1.001 && span.from <= span.to &&
            fabs(span.from - prevTo) < 0.001;
        prevTo = span.to;
    }
    spansComposed &= fabs(prevTo - 1.0) < 0.001;
    check(spansComposed, @"readingsForRows followed by fitWords composes spokenSpans monotonically across [0, 1]");

    SGHarnessReducedMotion = savedReduced;
    SGRSetLyricsLook(savedLook, nil);
}
