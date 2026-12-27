#import "SGRKaraokeInternal.h"
#import "LyricsText.h"
#import <NaturalLanguage/NaturalLanguage.h>

static const CGFloat kRowTighten = 2;
// The (oh, aye) hanging under a line: smaller, a little dimmer, and just clear of it.
static const CGFloat kBackingScale = 0.62;
// A cultural note waiting its line's turn, dimmer than a translation waiting: it is read once, not sung along to.
static const CGFloat kNoteDim = 0.22;

// Whether a line is written right to left, told by its first letter the way the Unicode bidi algorithm
// tells a paragraph's direction. Each line is asked on its own, since a song can mix scripts, and the
// phone's language has no say in it.
int SGRKaraokeTextDirection(NSString *text) {
    static NSCharacterSet *rightToLeft, *leftToRight;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *scripts = [NSMutableCharacterSet new];
        [scripts addCharactersInRange:NSMakeRange(0x0590, 0x370)];    // Hebrew, Arabic, Syriac, Thaana, N'Ko and on
        [scripts addCharactersInRange:NSMakeRange(0xFB1D, 0x2E3)];    // Hebrew and Arabic presentation forms
        [scripts addCharactersInRange:NSMakeRange(0xFE70, 0x90)];     // Arabic presentation forms B
        [scripts addCharactersInRange:NSMakeRange(0x10800, 0x800)];   // the old scripts written right to left
        [scripts addCharactersInRange:NSMakeRange(0x1E800, 0x800)];   // Mende Kikakui and Adlam
        NSMutableCharacterSet *letters = [NSCharacterSet.letterCharacterSet mutableCopy];
        [letters formIntersectionWithCharacterSet:scripts.invertedSet];
        leftToRight = [letters copy];
        [scripts formIntersectionWithCharacterSet:NSCharacterSet.letterCharacterSet];
        rightToLeft = [scripts copy];
    });
    NSUInteger right = [text rangeOfCharacterFromSet:rightToLeft].location;
    NSUInteger left = [text rangeOfCharacterFromSet:leftToRight].location;
    return right == left ? 0 : right < left ? 1 : -1;
}

BOOL SGRKaraokeReadsRightToLeft(NSString *text) {
    return SGRKaraokeTextDirection(text) > 0;
}

#pragma mark - how a line is set

// The second and third place's sizes, as shares of the first: Apple Music's 20 and 16 under its 30.
static const CGFloat kSecondShare = 0.67, kThirdShare = 0.54;
static const CGFloat kSoloTranslationShare = 0.62, kSoloTranslationDim = 0.4, kSoloTranslationLit = 0.7;

static CGFloat scaledPoints(CGFloat points, NSInteger scale) {
    return scale == 100 ? points : round(points * scale / 100.0);
}

CGFloat SGRLyricsTextPoints(CGFloat size, NSUInteger rank, NSInteger scale, BOOL soloTranslation) {
    CGFloat base = rank == 0 ? size : round(size * (rank == 1 ? kSecondShare : kThirdShare));
    if (soloTranslation) base = MAX(base, round(size * kSoloTranslationShare));
    return scaledPoints(base, scale);
}

// A brightness times the Text sizes page's share of it, never above white.
static CGFloat brightened(CGFloat alpha, NSInteger brightness) {
    return brightness == 100 ? alpha : MIN(1, alpha * brightness / 100.0);
}

// What hangs off a text (its romanized line, furigana, a cultural note) is set a step lighter than the text.
static UIFontWeight lighterWeight(NSInteger weight) {
    return weight <= 0 ? UIFontWeightRegular : weight == 1 ? UIFontWeightMedium : UIFontWeightSemibold;
}

@implementation SGRKaraokeStyle {
    UIFontWeight _lyricsWeight, _spokenWeight;
}

- (instancetype)initWithSize:(CGFloat)size order:(NSArray<NSNumber *> *)order pronunciation:(BOOL)pronunciation translation:(BOOL)translation
                   romanised:(BOOL)romanised {
    if (!(self = [super init])) return nil;
    _look = SGRLyricsLookNow();
    SGRLyricsTextLook looks[3] = {SGRLyricsTextLookOf(SGRLyricsTextLyrics), SGRLyricsTextLookOf(SGRLyricsTextPronunciation),
                                  SGRLyricsTextLookOf(SGRLyricsTextTranslation)};
    _lyricsWeight = SGRLyricsTextFontWeight(looks[SGRLyricsTextLyrics].weight);
    _spokenWeight = SGRLyricsTextFontWeight(looks[SGRLyricsTextPronunciation].weight);
    _spokenDim = brightened(kDimAlpha, looks[SGRLyricsTextPronunciation].brightness);
    _spokenLit = brightened(kTranslationLit, looks[SGRLyricsTextPronunciation].brightness);
    _spokenSung = brightened(1, looks[SGRLyricsTextPronunciation].brightness);
    BOOL solo = translation && !pronunciation && !romanised &&
        [order indexOfObject:@(SGRLyricsTextLyrics)] < [order indexOfObject:@(SGRLyricsTextTranslation)];
    _translationDim = brightened(solo ? kSoloTranslationDim : kDimAlpha, looks[SGRLyricsTextTranslation].brightness);
    _translationLit = brightened(solo ? kSoloTranslationLit : kTranslationLit, looks[SGRLyricsTextTranslation].brightness);
    _noteDim = brightened(kNoteDim, looks[SGRLyricsTextTranslation].brightness);
    _noteLit = brightened(kTranslationLit, looks[SGRLyricsTextTranslation].brightness);
    _generatesReading = romanised;
    NSMutableArray<NSNumber *> *shown = [NSMutableArray array];
    for (NSUInteger place = 0; place < order.count && place < 3; place++) {
        SGRLyricsText text = order[place].integerValue;
        if (text < SGRLyricsTextLyrics || text > SGRLyricsTextTranslation) continue;
        if ((text == SGRLyricsTextPronunciation && !pronunciation && !romanised) || (text == SGRLyricsTextTranslation && !translation)) continue;
        CGFloat points = SGRLyricsTextPoints(size, shown.count ? place : 0, looks[text].scale, solo && text == SGRLyricsTextTranslation);
        UIFont *font = [UIFont systemFontOfSize:points weight:SGRLyricsTextFontWeight(looks[text].weight)];
        if (text == SGRLyricsTextLyrics) _lyrics = font;
        else if (text == SGRLyricsTextPronunciation) _pronunciation = font;
        else _translation = font;
        [shown addObject:@(text)];
    }
    if (!_lyrics) {   // an order without the lyrics in it is not one to trust
        _lyrics = [UIFont systemFontOfSize:scaledPoints(size, looks[SGRLyricsTextLyrics].scale) weight:_lyricsWeight];
        [shown insertObject:@(SGRLyricsTextLyrics) atIndex:0];
    }
    _order = shown;
    return self;
}

// Furigana over the lyrics and a cultural note under the translation, sized and weighted after the text they belong to.
- (UIFont *)furiganaAt:(CGFloat)points {
    SGRLyricsTextLook look = SGRLyricsTextLookOf(SGRLyricsTextLyrics);
    return [UIFont systemFontOfSize:round(scaledPoints(points, look.scale)) weight:lighterWeight(look.weight)];
}

- (UIFont *)noteAt:(CGFloat)points {
    SGRLyricsTextLook look = SGRLyricsTextLookOf(SGRLyricsTextTranslation);
    return [UIFont systemFontOfSize:round(scaledPoints(points, look.scale)) weight:lighterWeight(look.weight)];
}

- (SGRKaraokeStyle *)backing {
    SGRKaraokeStyle *backing = [SGRKaraokeStyle new];
    backing->_look = _look;
    backing.playerPalette = _playerPalette;
    backing.drawingStyle = _drawingStyle;
    backing->_lyricsWeight = _lyricsWeight;
    backing->_spokenWeight = _spokenWeight;
    backing->_spokenDim = _spokenDim;
    backing->_spokenLit = _spokenLit;
    backing->_spokenSung = _spokenSung;
    backing->_translationDim = _translationDim;
    backing->_translationLit = _translationLit;
    backing->_noteDim = _noteDim;
    backing->_noteLit = _noteLit;
    backing.extras = _extras;
    CGFloat scale = kBackingScale * _look.harmonyScale;
    backing->_lyrics = [UIFont systemFontOfSize:round(_lyrics.pointSize * scale) weight:_lyricsWeight];
    if (_pronunciation) backing->_pronunciation = [UIFont systemFontOfSize:round(_pronunciation.pointSize * scale) weight:_spokenWeight];
    NSMutableArray<NSNumber *> *order = [_order mutableCopy];
    [order removeObject:@(SGRLyricsTextTranslation)];
    backing->_order = order;
    return backing;
}

@end

#pragma mark - where a line's words go

// Between a row of words and the row spelling them out under it, between one such pair and the next,
// and between two texts of a line set apart.
static const CGFloat kPairTighten = 2, kPairGap = 4, kPartGap = 6;

@implementation SGRKaraokeLayout
@end

// Whether the line has a kanji its furigana would read: only then does its row make room above it.
static BOOL hasKanji(SGKaraokeLine *line) {
    NSString *text = SGKaraokeLineText(line);
    return text.length && [text rangeOfString:@"\\p{Han}" options:NSRegularExpressionSearch].location != NSNotFound;
}

// A run of words set in rows as wide as the page: where each goes along its row, which row, and where
// it sits along the sweep, the rows laid end to end. A joined word follows the one before it flush:
// the scripts that do not space their words would otherwise read with a gap between every syllable.
typedef struct {
    CGFloat x, width, offset;
    NSUInteger row;
} SGRPlace;

typedef struct {
    NSUInteger rows, alone;
    double uneven;
    NSUInteger next;
    BOOL loneLast;
} SGRRowsCost;

static BOOL costsMore(SGRRowsCost a, SGRRowsCost b) {
    if (a.rows != b.rows) return a.rows > b.rows;
    if (a.alone != b.alone) return a.alone > b.alone;
    // If a singleton is unavoidable, keep the opening words together even across font fallbacks.
    if (a.loneLast != b.loneLast) return !a.loneLast;
    return a.uneven > b.uneven;
}

// Compare every legal first row with the best remainder. On ties keep the longer first row.
static NSUInteger breakRows(NSArray<SGKaraokeWord *> *words, SGRPlace *places, NSUInteger from, NSUInteger end, CGFloat space, CGFloat width) {
    if (end <= from) return 0;
    CGFloat all = 0;
    for (NSUInteger i = from; i < end; i++) {
        places[i].row = 0;
        all += places[i].width + (i > from && !words[i].joined ? space : 0);
    }
    if (all <= width) return 1;
    BOOL *starts = calloc(end + 1, sizeof(BOOL));
    for (NSUInteger i = from, next; i < end; i = next) {
        CGFloat whole = places[i].width;
        for (next = i + 1; next < end && words[next].joined && !SGKaraokeWrapsBetweenPieces(words[next - 1].text)
             && !SGKaraokeWrapsBetweenPieces(words[next].text); next++) whole += places[next].width;
        for (NSUInteger k = i; k < next; k++) starts[k] = k == i || whole > width;
    }
    starts[end] = YES;
    SGRRowsCost *best = calloc(end + 1, sizeof(SGRRowsCost));
    for (NSUInteger i = end; i-- > from;) {
        if (!starts[i]) continue;
        CGFloat wide = 0;
        NSUInteger held = 0;
        best[i].rows = NSUIntegerMax;
        for (NSUInteger k = i; k < end; k++) {
            wide += places[k].width + (k > i && !words[k].joined ? space : 0);
            held += starts[k];
            if (!starts[k + 1]) continue;
            if (wide > width && held > 1) break;
            SGRRowsCost rest = best[k + 1];
            SGRRowsCost cost = {rest.rows + 1, rest.alone + (held == 1), rest.uneven + (width - wide) * (width - wide),
                                k + 1, rest.rows ? rest.loneLast : held == 1};
            if (!costsMore(cost, best[i])) best[i] = cost;
        }
    }
    for (NSUInteger i = from, row = 0; i < end; row++) {
        NSUInteger next = best[i].next;
        for (; i < next; i++) places[i].row = row;
    }
    NSUInteger rows = best[from].rows;
    free(starts);
    free(best);
    return rows;
}

static CGFloat spaceIn(UIFont *font) {
    return ceil([@" " sizeWithAttributes:@{NSFontAttributeName: font}].width);
}

static NSUInteger flow(NSArray<SGKaraokeWord *> *words, UIFont *font, CGFloat width, SGRPlace *places) {
    NSDictionary *attributes = @{NSFontAttributeName: font};
    CGFloat space = spaceIn(font), x = 0, offset = 0;
    for (NSUInteger i = 0; i < words.count; i++) places[i].width = ceil([words[i].text sizeWithAttributes:attributes].width);
    NSUInteger rows = breakRows(words, places, 0, words.count, space, width);
    for (NSUInteger i = 0; i < words.count; i++) {
        BOOL opens = !i || places[i].row != places[i - 1].row;
        CGFloat lead = opens || words[i].joined ? 0 : space;
        x = opens ? 0 : x + lead;
        offset += lead;
        places[i].x = x;
        places[i].offset = offset;
        x += places[i].width;
        offset += places[i].width;
    }
    return rows;
}

// A contextual reading has no character-by-character dictionary alignment. Divide it by the
// source's grapheme count, using cumulative boundaries so no reading grapheme is lost or repeated.
NSString *SGRKaraokeReadingFragment(NSString *reading, NSString *source, NSRange part) {
    __block NSUInteger count = 0, before = 0, through = 0;
    [source enumerateSubstringsInRange:NSMakeRange(0, source.length) options:NSStringEnumerationByComposedCharacterSequences
        usingBlock:^(NSString *substring, NSRange range, NSRange enclosing, BOOL *stop) {
            count++;
            if (NSMaxRange(range) <= part.location) before++;
            if (NSMaxRange(range) <= NSMaxRange(part)) through++;
        }];
    NSMutableArray<NSNumber *> *boundaries = [NSMutableArray arrayWithObject:@0];
    [reading enumerateSubstringsInRange:NSMakeRange(0, reading.length) options:NSStringEnumerationByComposedCharacterSequences
        usingBlock:^(NSString *substring, NSRange range, NSRange enclosing, BOOL *stop) {
            [boundaries addObject:@(NSMaxRange(range))];
        }];
    NSUInteger graphemes = boundaries.count - 1;
    NSUInteger from = count ? (NSUInteger)round((double)graphemes * before / count) : 0;
    NSUInteger until = count ? (NSUInteger)round((double)graphemes * through / count) : graphemes;
    return [reading substringWithRange:NSMakeRange(boundaries[from].unsignedIntegerValue,
        boundaries[until].unsignedIntegerValue - boundaries[from].unsignedIntegerValue)];
}

// Splits any single word wider than `width` along composed character sequence boundaries so unbroken
// CJK spans and oversized tokens wrap within the viewport instead of clipping off-screen. Normal words
// that fit on a fresh row are left intact; timing is partitioned proportionally by fragment width while
// `spans` preserves (and composes onto any incoming spans) each source word's held span and slice.
static NSArray<SGKaraokeWord *> *fitWords(NSArray<SGKaraokeWord *> *words, UIFont *font, CGFloat width,
                                          NSArray<NSValue *> **ranges, BOOL sliceRanges, NSArray<NSValue *> **spans) {
    if (!words.count || !font || width <= 0) return words;
    NSDictionary *attributes = @{NSFontAttributeName: font};
    BOOL overflow = NO;
    for (SGKaraokeWord *word in words) {
        if (ceil([word.text sizeWithAttributes:attributes].width) > width) {
            overflow = YES;
            break;
        }
    }
    if (!overflow) return words;
    NSArray<NSValue *> *sourceRanges = ranges ? *ranges : nil;
    NSArray<NSValue *> *sourceSpans = spans ? *spans : nil;
    NSMutableArray<SGKaraokeWord *> *fitted = [NSMutableArray arrayWithCapacity:words.count];
    NSMutableArray<NSValue *> *fittedRanges = sourceRanges ? [NSMutableArray arrayWithCapacity:sourceRanges.count] : nil;
    NSMutableArray<NSValue *> *fittedSpans = spans ? [NSMutableArray arrayWithCapacity:words.count] : nil;
    for (NSUInteger i = 0; i < words.count; i++) {
        SGKaraokeWord *word = words[i];
        NSString *text = word.text ?: @"";
        SGRKaraokeWordSpan base = {word.start, word.end, 0, 1};
        if (i < sourceSpans.count) [sourceSpans[i] getValue:&base];
        if (ceil([text sizeWithAttributes:attributes].width) <= width) {
            [fitted addObject:word];
            if (fittedRanges) [fittedRanges addObject:sourceRanges[i]];
            if (fittedSpans) [fittedSpans addObject:[NSValue valueWithBytes:&base objCType:@encode(SGRKaraokeWordSpan)]];
            continue;
        }
        NSMutableArray<NSNumber *> *boundaries = [NSMutableArray arrayWithObject:@0];
        [text enumerateSubstringsInRange:NSMakeRange(0, text.length)
                                 options:NSStringEnumerationByComposedCharacterSequences | NSStringEnumerationSubstringNotRequired
                              usingBlock:^(NSString *substring, NSRange range, NSRange enclosing, BOOL *stop) {
            [boundaries addObject:@(NSMaxRange(range))];
        }];
        if (boundaries.count <= 2) {
            [fitted addObject:word];
            if (fittedRanges) [fittedRanges addObject:sourceRanges[i]];
            if (fittedSpans) [fittedSpans addObject:[NSValue valueWithBytes:&base objCType:@encode(SGRKaraokeWordSpan)]];
            continue;
        }
        NSMutableArray<NSString *> *pieces = [NSMutableArray array];
        NSMutableArray<NSValue *> *pieceRanges = [NSMutableArray array];
        NSMutableArray<NSNumber *> *pieceWidths = [NSMutableArray array];
        CGFloat totalWidth = 0;
        NSUInteger from = 0, total = boundaries.count - 1;
        while (from < total) {
            NSUInteger startUTF16 = boundaries[from].unsignedIntegerValue;
            NSUInteger lo = from + 1, hi = total;
            while (lo < hi) {
                NSUInteger mid = lo + (hi - lo + 1) / 2;
                NSRange candidate = NSMakeRange(startUTF16, boundaries[mid].unsignedIntegerValue - startUTF16);
                if (ceil([[text substringWithRange:candidate] sizeWithAttributes:attributes].width) <= width) lo = mid;
                else hi = mid - 1;
            }
            NSRange part = NSMakeRange(startUTF16, boundaries[lo].unsignedIntegerValue - startUTF16);
            NSString *piece = [text substringWithRange:part];
            CGFloat pieceWidth = MAX(1, ceil([piece sizeWithAttributes:attributes].width));
            [pieces addObject:piece];
            [pieceRanges addObject:[NSValue valueWithRange:part]];
            [pieceWidths addObject:@(pieceWidth)];
            totalWidth += pieceWidth;
            from = lo;
        }
        NSRange origRange = sourceRanges ? sourceRanges[i].rangeValue : NSMakeRange(0, 0);
        NSInteger start = word.start, end = word.end, duration = end > start ? end - start : 0;
        NSInteger cursor = start;
        CGFloat walked = 0, baseSpan = base.to - base.from;
        for (NSUInteger k = 0; k < pieces.count; k++) {
            CGFloat before = walked;
            walked += pieceWidths[k].doubleValue;
            SGKaraokeWord *fragment = [SGKaraokeWord new];
            fragment.text = pieces[k];
            fragment.joined = k == 0 ? word.joined : YES;
            if (duration > 0) {
                fragment.start = k == 0 ? start : cursor;
                NSInteger stop = k + 1 == pieces.count ? end : start + (NSInteger)llround((double)duration * walked / totalWidth);
                fragment.end = MAX(fragment.start, MIN(end, stop));
                cursor = fragment.end;
            } else {
                fragment.start = start;
                fragment.end = end;
            }
            [fitted addObject:fragment];
            if (fittedRanges) {
                NSRange part = pieceRanges[k].rangeValue;
                NSRange mapped = sliceRanges ? NSMakeRange(origRange.location + part.location, part.length) : origRange;
                [fittedRanges addObject:[NSValue valueWithRange:mapped]];
            }
            if (fittedSpans) {
                CGFloat localFrom = totalWidth > 0 ? before / totalWidth : 0;
                CGFloat localTo = k + 1 == pieces.count ? 1 : (totalWidth > 0 ? walked / totalWidth : 1);
                SGRKaraokeWordSpan span = {
                    base.start, base.end,
                    base.from + localFrom * baseSpan,
                    k + 1 == pieces.count ? base.to : base.from + localTo * baseSpan
                };
                [fittedSpans addObject:[NSValue valueWithBytes:&span objCType:@encode(SGRKaraokeWordSpan)]];
            }
        }
    }
    if (fittedRanges) *ranges = fittedRanges;
    if (fittedSpans) *spans = fittedSpans;
    return fitted;
}

// flow remains the owner of wrapping, including joined groups. Only a generated reading whose
// source crosses those rows is split; provider readings retain their timestamp-based alignment.
static NSArray<SGKaraokeWord *> *readingsForRows(NSArray<SGKaraokeWord *> *lyricWords, NSString *text, UIFont *font, CGFloat width,
    NSArray<SGKaraokeWord *> *spoken, NSArray<NSValue *> *wordRanges, NSArray<NSValue *> **readingRanges, NSArray<NSValue *> **spokenSpans) {
    SGRPlace *places = calloc(lyricWords.count + 1, sizeof(SGRPlace));
    flow(lyricWords, font, width, places);
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    NSMutableArray<NSValue *> *spans = [NSMutableArray array];
    BOOL split = NO;
    for (NSUInteger j = 0; j < spoken.count; j++) {
        NSRange source = (*readingRanges)[j].rangeValue;
        NSMutableArray<NSValue *> *fragments = [NSMutableArray array];
        NSUInteger row = NSNotFound;
        for (NSUInteger i = 0; i < lyricWords.count; i++) {
            NSRange overlap = NSIntersectionRange(source, wordRanges[i].rangeValue);
            if (!overlap.length) continue;
            if (row == places[i].row) {
                fragments[fragments.count - 1] = [NSValue valueWithRange:NSUnionRange(fragments.lastObject.rangeValue, overlap)];
            } else {
                [fragments addObject:[NSValue valueWithRange:overlap]];
                row = places[i].row;
            }
        }
        if (fragments.count <= 1) {
            [words addObject:spoken[j]];
            [ranges addObject:(*readingRanges)[j]];
            SGRKaraokeWordSpan span = {spoken[j].start, spoken[j].end, 0, 1};
            [spans addObject:[NSValue valueWithBytes:&span objCType:@encode(SGRKaraokeWordSpan)]];
            continue;
        }
        split = YES;
        BOOL first = YES;
        NSUInteger groupBegin = words.count;
        NSInteger groupStart = NSIntegerMax, groupEnd = 0;
        for (NSUInteger k = 0; k < fragments.count; k++) {
            // Include separators between source words in exactly one fragment.
            NSUInteger from = k ? fragments[k].rangeValue.location : source.location;
            NSUInteger until = k + 1 < fragments.count ? fragments[k + 1].rangeValue.location : NSMaxRange(source);
            NSString *piece = SGRKaraokeReadingFragment(spoken[j].text, [text substringWithRange:source],
                NSMakeRange(from - source.location, until - from));
            if (!piece.length) continue;
            SGKaraokeWord *word = [SGKaraokeWord new];
            word.text = piece;
            // These are existing source-word clocks, not invented subdivisions of a word.
            word.start = NSIntegerMax;
            word.end = 0;
            for (NSUInteger i = 0; i < lyricWords.count; i++) {
                if (!NSIntersectionRange(NSMakeRange(from, until - from), wordRanges[i].rangeValue).length) continue;
                word.start = MIN(word.start, lyricWords[i].start);
                word.end = MAX(word.end, lyricWords[i].end);
            }
            if (word.start == NSIntegerMax) word.start = spoken[j].start;
            groupStart = MIN(groupStart, word.start);
            groupEnd = MAX(groupEnd, word.end);
            word.joined = first ? spoken[j].joined : YES;
            first = NO;
            [words addObject:word];
            [ranges addObject:[NSValue valueWithRange:NSMakeRange(from, until - from)]];
        }
        NSUInteger groupCount = words.count - groupBegin;
        if (groupStart == NSIntegerMax) groupStart = spoken[j].start;
        if (spoken[j].end > spoken[j].start) {
            groupStart = MIN(groupStart, spoken[j].start);
            groupEnd = MAX(groupEnd, spoken[j].end);
        }
        double groupDuration = groupEnd > groupStart ? (double)(groupEnd - groupStart) : 0;
        for (NSUInteger g = 0; g < groupCount; g++) {
            SGKaraokeWord *part = words[groupBegin + g];
            CGFloat sliceFrom = groupDuration > 0
                ? MAX(0, MIN(1, (part.start - groupStart) / groupDuration))
                : (CGFloat)g / MAX(1, groupCount);
            CGFloat sliceTo = g + 1 == groupCount ? 1
                : (groupDuration > 0 ? MAX(sliceFrom, MIN(1, (part.end - groupStart) / groupDuration))
                                     : (CGFloat)(g + 1) / MAX(1, groupCount));
            SGRKaraokeWordSpan span = {groupStart, groupEnd, sliceFrom, sliceTo};
            [spans addObject:[NSValue valueWithBytes:&span objCType:@encode(SGRKaraokeWordSpan)]];
        }
    }
    free(places);
    if (!split) return spoken;
    *readingRanges = ranges;
    if (spokenSpans) *spokenSpans = spans;
    return words;
}

// Written right to left, rows are laid out left to right and turned around, so the first word is at
// the right edge and each row runs leftwards from it. Then each group of rows goes against the line's
// edge, a second voice's against the far one, as Apple Music sets the two sides of a duet apart; a
// group too wide to fit stays where its first word put it.
static void settle(CGRect *frames, NSUInteger *groups, NSUInteger count, NSUInteger groupCount, CGFloat width, BOOL rightToLeft, BOOL right) {
    if (rightToLeft) {
        for (NSUInteger i = 0; i < count; i++) frames[i].origin.x = width - CGRectGetMaxX(frames[i]);
    }
    for (NSUInteger g = 0; g < groupCount; g++) {
        CGRect extent = CGRectNull;
        for (NSUInteger i = 0; i < count; i++) {
            if (groups[i] == g) extent = CGRectUnion(extent, frames[i]);
        }
        if (CGRectIsNull(extent)) continue;
        CGFloat shift = right ? width - CGRectGetMaxX(extent) : -CGRectGetMinX(extent);
        if (right ? shift <= 0 : shift >= 0) continue;
        for (NSUInteger i = 0; i < count; i++) {
            if (groups[i] == g) frames[i].origin.x += shift;
        }
    }
}

// Numbers follow the preceding letters, punctuation the words on both sides.
static BOOL *wordsAgainst(NSArray<SGKaraokeWord *> *words, BOOL rightToLeft) {
    int line = rightToLeft ? 1 : -1, letters = line;
    BOOL *against = NULL;
    NSUInteger neither = 0;
    for (NSUInteger i = 0; i < words.count; i++) {
        int way = SGRKaraokeTextDirection(words[i].text);
        if (!way && [words[i].text rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location != NSNotFound) way = letters;
        if (!way) {
            neither++;
            continue;
        }
        if (way != line) {
            if (!against) against = calloc(words.count, sizeof(BOOL));
            against[i] = YES;
            if (i > neither && against[i - neither - 1]) {
                for (NSUInteger k = i - neither; k < i; k++) against[k] = YES;
            }
        }
        neither = 0;
        letters = way;
    }
    return against;
}

static void turnRuns(const BOOL *against, CGRect *frames, const NSUInteger *rows, NSUInteger count) {
    if (!against) return;
    for (NSUInteger i = 0, end; i < count; i = end) {
        end = i + 1;
        if (!against[i]) continue;
        while (end < count && against[end] && rows[end] == rows[i]) end++;
        CGFloat ends = CGRectGetMinX(frames[i]) + CGRectGetMaxX(frames[end - 1]);
        for (NSUInteger k = i; k < end; k++) frames[k].origin.x = ends - CGRectGetMaxX(frames[k]);
    }
}

static NSArray<NSValue *> *boxedFrames(CGRect *frames, NSUInteger count) {
    NSMutableArray<NSValue *> *boxed = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; i++) [boxed addObject:[NSValue valueWithCGRect:frames[i]]];
    return boxed;
}

static NSArray<NSNumber *> *offsetsOf(SGRPlace *places, NSUInteger count) {
    NSMutableArray<NSNumber *> *offsets = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; i++) [offsets addObject:@(places[i].offset)];
    return offsets;
}

// A text of words on its own, from `top`; returns where it ends.
static CGFloat layRun(NSArray<SGKaraokeWord *> *words, UIFont *font, CGFloat width, BOOL right, CGFloat top,
                      NSArray<NSValue *> **frames, NSArray<NSNumber *> **offsets, CGFloat ruby) {
    NSUInteger count = words.count;
    SGRPlace *places = calloc(count + 1, sizeof(SGRPlace));
    CGRect *rects = calloc(count + 1, sizeof(CGRect));
    NSUInteger *groups = calloc(count + 1, sizeof(NSUInteger));
    NSUInteger rows = flow(words, font, width, places);
    // Furigana sit in room above each row of words: the row is that much taller, the words that much lower in it.
    CGFloat row = ceil(font.lineHeight) - kRowTighten + ruby, high = ceil(font.lineHeight);
    for (NSUInteger i = 0; i < count; i++) {
        rects[i] = CGRectMake(places[i].x, top + ruby + places[i].row * row, places[i].width, high);
        groups[i] = places[i].row;
    }
    NSMutableString *text = [NSMutableString string];
    for (SGKaraokeWord *word in words) [text appendString:word.text];
    BOOL rightToLeft = SGRKaraokeReadsRightToLeft(text);
    BOOL *against = wordsAgainst(words, rightToLeft);
    turnRuns(against, rects, groups, count);
    free(against);
    settle(rects, groups, count, rows, width, rightToLeft, right);
    *frames = boxedFrames(rects, count);
    *offsets = offsetsOf(places, count);
    free(places);
    free(rects);
    free(groups);
    return top + ruby + (rows ? rows - 1 : 0) * row + high;
}

// Pieces of a reading share their leading word's position, in their own reading order.
static void orderUnder(NSArray<SGKaraokeWord *> *under, NSUInteger from, NSUInteger until, const NSUInteger *matched, const CGRect *lead,
                       const BOOL *against, NSUInteger *order, CGFloat *at) {
    for (NSUInteger k = from, end; k < until; k = end) {
        CGFloat x = CGRectGetMinX(lead[matched[k]]);
        for (end = k + 1; end < until && under[end].joined; end++) x = MIN(x, CGRectGetMinX(lead[matched[end]]));
        for (NSUInteger piece = k; piece < end; piece++) at[piece] = x;
    }
    for (NSUInteger k = from; k < until; k++) {
        NSUInteger place = k;
        while (place > from) {
            NSUInteger before = order[place - 1];
            if (at[before] < at[k] || (at[before] == at[k] && !(against && against[k]))) break;
            order[place] = before;
            place--;
        }
        order[place] = k;
    }
}

// Two texts of words where the second spells out the first, or the first the second: each row of the
// leading one with the other's words under it, each under the word it starts with, as Apple Music sets
// its pronunciation, so a syllable reads under the syllable it sounds. Returns where the pair ends.
// leadRuby and underRuby: room for furigana above each row of the lead, or above each row set under it.
static CGFloat layPair(NSArray<SGKaraokeWord *> *lead, UIFont *leadFont, NSArray<SGKaraokeWord *> *under, UIFont *underFont,
                       CGFloat width, BOOL right, CGFloat top, NSArray<NSValue *> **leadFrames, NSArray<NSNumber *> **leadOffsets,
                       NSArray<NSValue *> **underFrames, NSArray<NSNumber *> **underOffsets, CGFloat leadRuby, CGFloat underRuby,
                       NSArray<NSValue *> *leadRanges, NSArray<NSValue *> *underRanges, BOOL underFirst) {
    NSUInteger leads = lead.count, unders = under.count, count = leads + unders;
    SGRPlace *places = calloc(count + 1, sizeof(SGRPlace));
    CGRect *rects = calloc(count + 1, sizeof(CGRect));
    NSUInteger *groups = calloc(count + 1, sizeof(NSUInteger));
    NSUInteger rows = flow(lead, leadFont, width, places);
    flow(under, underFont, width, places + leads);   // for their places along their own sweep
    // Generated readings retain source spans even when every clock is zero. Provider readings,
    // which have no source ranges, retain their timestamp-based alignment.
    NSUInteger *matched = calloc(unders + 1, sizeof(NSUInteger));
    for (NSUInteger j = 0, i = 0; j < unders; j++) {
        if (leadRanges && underRanges) {
            while (i + 1 < leads && NSMaxRange(leadRanges[i].rangeValue) <= underRanges[j].rangeValue.location) i++;
        } else {
            while (i + 1 < leads && lead[i + 1].start <= under[j].start) i++;
        }
        matched[j] = i;
    }
    NSMutableString *text = [NSMutableString string];
    for (SGKaraokeWord *word in lead) [text appendString:word.text];
    BOOL rightToLeft = SGRKaraokeReadsRightToLeft(text);
    BOOL *leadAgainst = wordsAgainst(lead, rightToLeft), *underAgainst = wordsAgainst(under, rightToLeft);
    NSUInteger *order = calloc(unders + 1, sizeof(NSUInteger));
    CGFloat *at = calloc(unders + 1, sizeof(CGFloat));
    CGFloat leadRow = ceil(leadFont.lineHeight) - kRowTighten, leadHigh = ceil(leadFont.lineHeight);
    CGFloat underRow = ceil(underFont.lineHeight) - kRowTighten + underRuby, underHigh = ceil(underFont.lineHeight);
    CGFloat space = spaceIn(underFont);
    CGFloat y = top, bottom = top;
    NSUInteger j = 0, leadStart = 0;
    for (NSUInteger r = 0; r < rows; r++) {
        CGFloat rowTop = y;
        y += leadRuby;
        NSUInteger leadEnd = leadStart;
        while (leadEnd < leads && places[leadEnd].row == r) {
            NSUInteger i = leadEnd++;
            rects[i] = CGRectMake(places[i].x, y, places[i].width, leadHigh);
            groups[i] = r;
        }
        if (leadAgainst) turnRuns(leadAgainst + leadStart, rects + leadStart, groups + leadStart, leadEnd - leadStart);
        bottom = y + leadHigh;
        // Under the row, each word at the start of its own, pushed along past the one before it, and the
        // pieces of one word flush together, the way the row above has them. A row spelled out wider than
        // it is written, as Korean is, cannot keep to its words and still fit: it is set as plain words
        // from the edge instead, in as many rows as it takes.
        NSUInteger from = j, until = j;
        while (until < unders && places[matched[until]].row == r) until++;
        CGFloat underTop = y + leadHigh - kPairTighten + underRuby, reached = 0;
        BOOL fits = YES;
        orderUnder(under, from, until, matched, rects, underAgainst, order, at);
        for (NSUInteger place = from; place < until && fits; place++) {
            NSUInteger k = order[place];
            BOOL flush = place > from && ((order[place - 1] + 1 == k && under[k].joined) || (order[place - 1] == k + 1 && under[k + 1].joined));
            CGFloat x = flush ? reached : MAX(at[k], reached + (reached > 0 ? space : 0));
            rects[leads + k] = CGRectMake(x, underTop, places[leads + k].width, underHigh);
            reached = x + places[leads + k].width;
            fits = reached <= width;
        }
        NSUInteger subRow = 0;
        if (!fits) {
            subRow = breakRows(under, places + leads, from, until, space, width) - 1;
            for (NSUInteger k = from; k < until; k++) {
                NSUInteger row = places[leads + k].row;
                BOOL first = k == from || row != places[leads + k - 1].row;
                CGFloat x = first ? 0 : reached + (under[k].joined ? 0 : space);
                rects[leads + k] = CGRectMake(x, underTop + row * underRow, places[leads + k].width, underHigh);
                reached = x + places[leads + k].width;
                groups[leads + k] = row;
            }
            if (underAgainst) turnRuns(underAgainst + from, rects + leads + from, groups + leads + from, until - from);
        }
        for (NSUInteger k = from; k < until; k++) groups[leads + k] = r;
        j = until;
        BOOL any = until > from;
        if (any) bottom = underTop + subRow * underRow + underHigh;
        // A fragmented generated reading can be the first visible role, but its source rows
        // still own the fragments. Exchange the two blocks inside each row, not their wrapping.
        if (underFirst && any) {
            CGFloat underHeight = bottom - underTop;
            for (NSUInteger k = from; k < until; k++) rects[leads + k].origin.y -= underTop - rowTop;
            for (NSUInteger i = leadStart; i < leadEnd; i++) rects[i].origin.y = rowTop + underHeight - kPairTighten + leadRuby;
            bottom = rowTop + underHeight - kPairTighten + leadRuby + leadHigh;
        }
        leadStart = leadEnd;
        y = any ? bottom + kPairGap : y + leadRow;
    }
    settle(rects, groups, count, rows, width, rightToLeft, right);
    *leadFrames = boxedFrames(rects, leads);
    *underFrames = boxedFrames(rects + leads, unders);
    *leadOffsets = offsetsOf(places, leads);
    *underOffsets = offsetsOf(places + leads, unders);
    free(places);
    free(rects);
    free(groups);
    free(matched);
    free(leadAgainst);
    free(underAgainst);
    free(order);
    free(at);
    return bottom;
}

// A text set as a block, wrapping as a label does, from `top`.
static CGRect blockFrame(NSString *text, UIFont *font, CGFloat width, CGFloat top) {
    CGRect bounds = [text boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin
                                    attributes:@{NSFontAttributeName: font} context:nil];
    return CGRectMake(0, top, width, ceil(bounds.size.height));
}

// U+2028 keeps the rows in one paragraph, with the original base direction.
static NSString *inRows(NSString *text, UIFont *font, CGFloat width) {
    NSDictionary *attributes = @{NSFontAttributeName: font};
    if ([text sizeWithAttributes:attributes].width <= width || [text rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound) return text;
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    CFStringTokenizerRef tokenizer = CFStringTokenizerCreate(NULL, (__bridge CFStringRef)text, CFRangeMake(0, (CFIndex)text.length), kCFStringTokenizerUnitLineBreak, NULL);
    BOOL joined = NO;
    while (CFStringTokenizerAdvanceToNextToken(tokenizer) != kCFStringTokenizerTokenNone) {
        CFRange at = CFStringTokenizerGetCurrentTokenRange(tokenizer);
        NSString *piece = [text substringWithRange:NSMakeRange((NSUInteger)at.location, (NSUInteger)at.length)];
        NSString *said = [piece stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (said.length) {
            SGKaraokeWord *word = [SGKaraokeWord new];
            word.text = said;
            word.joined = joined;
            [words addObject:word];
        }
        joined = said.length && [piece hasSuffix:said];
    }
    CFRelease(tokenizer);
    if (!words.count) return text;
    SGRPlace *places = calloc(words.count, sizeof(SGRPlace));
    NSUInteger count = flow(words, font, width, places);
    NSMutableString *rows = [NSMutableString string];
    for (NSUInteger i = 0; i < words.count; i++) {
        if (places[i].width > width) {
            free(places);
            return text;
        }
        if (i) [rows appendString:places[i].row != places[i - 1].row ? @"\u2028" : words[i].joined ? @"" : @" "];
        [rows appendString:words[i].text];
    }
    free(places);
    if (count == 1 || blockFrame(rows, font, width, 0).size.height > blockFrame(text, font, width, 0).size.height) return text;
    return rows;
}

// The texts a line has, in the style's order, the lyrics and their pronunciation set as a pair where
// the order has them side by side, and the backing row after that. `right` is the side a backing
// row keeps to, its line's; -1 for a line of its own, which takes its side from its voice and script.
SGRKaraokeLayout *SGRKaraokeLayoutForLine(SGKaraokeLine *line, CGFloat width, SGRKaraokeStyle *style, NSInteger right) {
    SGRKaraokeLayout *layout = [SGRKaraokeLayout new];
    layout.right = right >= 0 ? right : alignsRight(line);
    layout.translation = layout.note = CGRectNull;
    SGLyricsPreparedExtras *extras = line.words.count ? style.extras[line.words] : nil;
    SGKaraokeLine *pronunciation = line.pronunciation ?: extras.pronunciation;
    NSArray *wordRanges = line.pronunciation ? nil : extras.wordRanges;
    NSArray *readingRanges = line.pronunciation ? nil : extras.sourceRanges;
    NSArray<NSValue *> *lyricSpans = nil, *spokenSpans = nil;
    NSArray<SGKaraokeWord *> *lyricWords = fitWords(line.words, style.lyrics, width, &wordRanges, YES, &lyricSpans);
    NSArray<SGKaraokeWord *> *spoken = style.pronunciation ? pronunciation.words : nil;
    NSString *translation = style.translation ? line.translation : nil;
    // A translator hands back a line already in the language as it was; the line says it once. It stays
    // translated, so it is not asked again.
    NSString *lineText = SGKaraokeLineText(line);
    if (translation.length && [SGLyricsBareText(translation) isEqualToString:SGLyricsBareText(lineText)]) translation = nil;
    NSMutableArray<NSNumber *> *parts = [NSMutableArray array];
    for (NSNumber *text in style.order) {
        if (text.integerValue == SGRLyricsTextPronunciation && !spoken.count) continue;
        if (text.integerValue == SGRLyricsTextTranslation && !translation.length) continue;
        [parts addObject:text];
    }
    NSArray<NSValue *> *frames;
    NSArray<NSNumber *> *offsets;
    CGFloat y = 0;
    for (NSUInteger p = 0; p < parts.count; p++) {
        SGRLyricsText text = parts[p].integerValue;
        if (p > 0) y += kPartGap;
        if (text == SGRLyricsTextTranslation) {
            layout.translationRows = inRows(translation, style.translation, width);
            layout.translation = blockFrame(layout.translationRows, style.translation, width, y);
            y = CGRectGetMaxY(layout.translation);
            continue;
        }
        BOOL lyrics = text == SGRLyricsTextLyrics;
        BOOL paired = p + 1 < parts.count && parts[p + 1].integerValue != SGRLyricsTextTranslation;
        if (paired) {
            NSArray<NSValue *> *pairedFrames;
            NSArray<NSNumber *> *pairedOffsets;
            NSArray<SGKaraokeWord *> *unfragmented = spoken;
            if (wordRanges && readingRanges)
                spoken = readingsForRows(lyricWords, lineText, style.lyrics, width, spoken, wordRanges, &readingRanges, &spokenSpans);
            spoken = fitWords(spoken, style.pronunciation, width, &readingRanges, NO, &spokenSpans);
            BOOL lyricFlow = lyrics || spoken != unfragmented;
            // The lyrics' rows make room for furigana above them, whichever of the two leads.
            CGFloat ruby = style.furigana && hasKanji(line) ? ceil(style.furigana.lineHeight) : 0;
            y = layPair(lyricFlow ? lyricWords : spoken, lyricFlow ? style.lyrics : style.pronunciation,
                        lyricFlow ? spoken : lyricWords, lyricFlow ? style.pronunciation : style.lyrics,
                        width, layout.right, y, &frames, &offsets, &pairedFrames, &pairedOffsets, lyricFlow ? ruby : 0, lyricFlow ? 0 : ruby,
                        lyricFlow ? wordRanges : readingRanges, lyricFlow ? readingRanges : wordRanges, !lyrics && lyricFlow);
            layout.lyricFrames = lyricFlow ? frames : pairedFrames;
            layout.lyricOffsets = lyricFlow ? offsets : pairedOffsets;
            layout.spokenFrames = lyricFlow ? pairedFrames : frames;
            layout.spokenOffsets = lyricFlow ? pairedOffsets : offsets;
            p++;
            lyrics = YES;
        } else {
            if (!lyrics) spoken = fitWords(spoken, style.pronunciation, width, NULL, NO, &spokenSpans);
            y = layRun(lyrics ? lyricWords : spoken, lyrics ? style.lyrics : style.pronunciation, width, layout.right, y, &frames, &offsets,
                       lyrics && style.furigana && hasKanji(line) ? ceil(style.furigana.lineHeight) : 0);
            if (lyrics) {
                layout.lyricFrames = frames;
                layout.lyricOffsets = offsets;
            } else {
                layout.spokenFrames = frames;
                layout.spokenOffsets = offsets;
            }
        }
        if (lyrics && right < 0 && line.backing.words.count) {
            layout.backingTop = y + kBackingGap;
            layout.backingRoom = kBackingGap + SGRKaraokeLayoutForLine(line.backing, width, style.backing, layout.right).height;
            y += layout.backingRoom;
        }
    }
    layout.lyricWords = lyricWords;
    layout.spokenWords = spoken;
    layout.lyricSpans = lyricSpans;
    layout.spokenSpans = spokenSpans;
    // A cultural note goes last, under everything the line shows, and only for a line of its own.
    if (right < 0 && style.note && line.note.length) {
        layout.note = blockFrame(line.note, style.note, width, y + kPartGap);
        y = CGRectGetMaxY(layout.note);
    }
    layout.height = y;
    return layout;
}

// Taken on main before dispatch: translators and AI results can replace these fields while text is
// measured. Words are immutable once built; the line objects, including their attached runs, are not.
static SGKaraokeLine *layoutSnapshot(SGKaraokeLine *line) {
    if (!line) return nil;
    SGKaraokeLine *copy = [line copy];
    copy.backing = layoutSnapshot(line.backing);
    copy.pronunciation = layoutSnapshot(line.pronunciation);
    return copy;
}

NSArray<SGKaraokeLine *> *SGRKaraokeLayoutSnapshots(NSArray<SGKaraokeLine *> *lines) {
    NSMutableArray<SGKaraokeLine *> *copies = [NSMutableArray arrayWithCapacity:lines.count];
    for (SGKaraokeLine *line in lines) [copies addObject:layoutSnapshot(line)];
    return copies;
}

// Keeper revisions can remove or replace provider text as well as add it. Compare the
// displayed translation strings, not array identity or whether either song has a translation.
BOOL SGRKaraokeTranslationsDiffer(NSArray<SGKaraokeLine *> *before, NSArray<SGKaraokeLine *> *after) {
    for (NSUInteger i = 0; i < before.count; i++) {
        if (![(before[i].translation ?: @"") isEqualToString:(after[i].translation ?: @"")]) return YES;
    }
    return NO;
}

static BOOL sameLineContent(SGKaraokeLine *a, SGKaraokeLine *b, BOOL includeExtras) {
    if (a == b) return YES;
    if (!a || !b || a.start != b.start || a.end != b.end || a.timing != b.timing ||
        a.align != b.align || a.voiceIndex != b.voiceIndex || a.groupNumber != b.groupNumber ||
        a.words.count != b.words.count) return NO;
    if (includeExtras && (a.translationMade != b.translationMade || a.pronunciationMade != b.pronunciationMade ||
        ![(a.translation ?: @"") isEqualToString:b.translation ?: @""] ||
        ![(a.translationLanguage ?: @"") isEqualToString:b.translationLanguage ?: @""] ||
        ![(a.note ?: @"") isEqualToString:b.note ?: @""])) return NO;
    for (NSUInteger i = 0; i < a.words.count; i++) {
        SGKaraokeWord *left = a.words[i], *right = b.words[i];
        if (left.start != right.start || left.end != right.end || left.joined != right.joined ||
            ![(left.text ?: @"") isEqualToString:right.text ?: @""]) return NO;
    }
    return sameLineContent(a.backing, b.backing, includeExtras)
        && (!includeExtras || sameLineContent(a.pronunciation, b.pronunciation, YES));
}

BOOL SGRKaraokeSamePresentedLines(NSArray<SGKaraokeLine *> *a, NSArray<SGKaraokeLine *> *b) {
    if (a.count != b.count) return NO;
    for (NSUInteger i = 0; i < a.count; i++) if (!sameLineContent(a[i], b[i], YES)) return NO;
    return YES;
}

BOOL SGRKaraokeSameSourceLines(NSArray<SGKaraokeLine *> *a, NSArray<SGKaraokeLine *> *b) {
    if (a.count != b.count) return NO;
    for (NSUInteger i = 0; i < a.count; i++) if (!sameLineContent(a[i], b[i], NO)) return NO;
    return YES;
}

@implementation SGRKaraokeRhymeMark
+ (instancetype)markWithRange:(NSRange)range group:(NSUInteger)group {
    SGRKaraokeRhymeMark *mark = [SGRKaraokeRhymeMark new];
    mark->_range = range;
    mark->_group = group;
    return mark;
}
@end

@interface SGRRhymeCandidate : NSObject
@property (nonatomic) NSUInteger line;
@property (nonatomic) NSRange range;
@property (nonatomic, copy) NSString *word;
@property (nonatomic, copy) NSString *sound;
@property (nonatomic) BOOL endWord, english, matched;
@property (nonatomic) NSUInteger group;
@end

@implementation SGRRhymeCandidate
@end

// Match the final vowel and coda, folding common English spelling variants.
static NSString *englishRhymeSound(NSString *word) {
    static NSRegularExpression *ending;
    static NSSet *skip;
    static NSDictionary *sounds;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ending = [NSRegularExpression regularExpressionWithPattern:@"[aeiouy]+[^aeiouy]+e?$|[aeiouy]{2,}$" options:0 error:nil];
        skip = [NSSet setWithArray:[@"the and you your her our their they for with that this are was were have has had can will would could should from but not just yeah ooh hmm" componentsSeparatedByString:@" "]];
        sounds = @{@"love": @"uv", @"above": @"uv", @"glove": @"uv", @"dove": @"uv",
                   @"move": @"oov", @"prove": @"oov", @"through": @"oo", @"blue": @"oo", @"true": @"oo",
                   @"knew": @"oo", @"new": @"oo", @"too": @"oo", @"heart": @"art", @"break": @"ake",
                   @"great": @"ate", @"eight": @"ate", @"weight": @"ate", @"wait": @"ate",
                   @"sea": @"ee", @"free": @"ee", @"see": @"ee", @"sun": @"un", @"one": @"un", @"done": @"un",
                   @"gone": @"on", @"come": @"um", @"some": @"um", @"said": @"ed", @"dead": @"ed", @"head": @"ed",
                   @"sky": @"y", @"fly": @"y", @"high": @"y", @"cry": @"y", @"try": @"y", @"die": @"y", @"lie": @"y", @"eye": @"y",
                   @"eyes": @"ies", @"skies": @"ies", @"lies": @"ies", @"rise": @"ies", @"flies": @"ies", @"cries": @"ies",
                   @"day": @"ay", @"way": @"ay", @"stay": @"ay", @"play": @"ay", @"say": @"ay", @"away": @"ay", @"gray": @"ay", @"grey": @"ay",
                   @"know": @"ow", @"show": @"ow", @"glow": @"ow", @"slow": @"ow", @"flow": @"ow", @"snow": @"ow", @"low": @"ow", @"grow": @"ow", @"blow": @"ow",
                   @"here": @"ear", @"hear": @"ear", @"near": @"ear", @"clear": @"ear", @"fear": @"ear", @"tear": @"ear", @"year": @"ear", @"dear": @"ear",
                   @"more": @"ore", @"door": @"ore", @"floor": @"ore", @"before": @"ore", @"pour": @"ore", @"shore": @"ore", @"roar": @"ore", @"core": @"ore",
                   @"soul": @"ole", @"whole": @"ole", @"control": @"ole", @"roll": @"ole",
                   @"home": @"ome", @"alone": @"one", @"stone": @"one", @"bone": @"one", @"phone": @"one", @"tone": @"one", @"zone": @"one"};
    });
    if ([skip containsObject:word]) return nil;
    NSString *sound = sounds[word];
    if (!sound) {
        NSRange tail = [ending rangeOfFirstMatchInString:word options:0 range:NSMakeRange(0, word.length)];
        if (!tail.length) return nil;
        sound = [word substringWithRange:tail];
        if ([sound isEqual:@"ing"] && word.length > 5) return nil;
        if ([sound isEqual:@"ane"]) sound = @"ain";
        else if ([sound isEqual:@"ite"]) sound = @"ight";
        else if ([sound isEqual:@"ey"]) sound = @"ay";
        else if ([sound isEqual:@"igh"]) sound = @"y";
        else if ([sound isEqual:@"oe"]) sound = @"ow";
    }
    return [@"en:" stringByAppendingString:sound];
}

// Unicode Hangul decomposition on the final syllable: medial vowel (중성) + coda (종성).
static NSString *hangulRhymeSound(NSString *word) {
    if (word.length < 2) return nil;
    unichar ch = [word characterAtIndex:word.length - 1];
    if (ch < 0xAC00 || ch > 0xD7A3) return nil;
    NSUInteger code = (NSUInteger)(ch - 0xAC00);
    NSUInteger medial = (code / 28) % 21;
    NSUInteger finalCoda = code % 28;
    return [NSString stringWithFormat:@"ko:%lu:%lu", (unsigned long)medial, (unsigned long)finalCoda];
}

static BOOL atLineEnd(NSString *text, NSRange range) {
    static NSRegularExpression *trailing;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        trailing = [NSRegularExpression regularExpressionWithPattern:@"^[\\p{P}\\s]*$" options:0 error:nil];
    });
    NSUInteger end = NSMaxRange(range);
    if (end >= text.length) return YES;
    return [trailing firstMatchInString:text options:0 range:NSMakeRange(end, text.length - end)] != nil;
}

static NSDictionary<NSArray *, NSArray<SGRKaraokeRhymeMark *> *> *rhymeMarksForLines(NSArray<SGKaraokeLine *> *lines) {
    static NSRegularExpression *englishWord, *foreign, *hangulWord;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        englishWord = [NSRegularExpression regularExpressionWithPattern:@"\\b[a-z]{3,}\\b" options:0 error:nil];
        foreign = [NSRegularExpression regularExpressionWithPattern:@"[\\p{L}&&[^a-z]]" options:0 error:nil];
        hangulWord = [NSRegularExpression regularExpressionWithPattern:@"[\\uAC00-\\uD7A3]{2,}" options:0 error:nil];
    });
    const NSUInteger nearbyEnd = 3;
    const NSUInteger nearbyInternal = 1;
    NSMutableArray<NSString *> *texts = [NSMutableArray arrayWithCapacity:lines.count];
    NSMutableArray<NSMutableArray<SGRRhymeCandidate *> *> *perLine = [NSMutableArray arrayWithCapacity:lines.count];
    NSMutableDictionary<NSString *, NSMutableArray<SGRRhymeCandidate *> *> *bySound = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSNumber *> *groupsBySound = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSNumber *> *english = [NSMutableDictionary dictionary];
    NLLanguageRecognizer *recognizer = [NLLanguageRecognizer new];
    // Only candidate pairs need line-level evidence, even on an English song.
    BOOL (^isEnglish)(NSString *) = ^BOOL(NSString *text) {
        if (!english[text]) {
            [recognizer reset];
            [recognizer processString:text];
            english[text] = @([recognizer languageHypothesesWithMaximum:1][NLLanguageEnglish].doubleValue >= 0.6);
        }
        return english[text].boolValue;
    };
    NSUInteger nextGroup = 0;
    for (NSUInteger i = 0; i < lines.count; ++i) {
        NSString *text = SGKaraokeLineText(lines[i]) ?: @"";
        [texts addObject:text];
        NSMutableArray<SGRRhymeCandidate *> *lineCandidates = [NSMutableArray array];
        [perLine addObject:lineCandidates];
        if (!text.length || !lines[i].words.count) continue;
        NSString *lower = text.lowercaseString;
        NSRange full = NSMakeRange(0, text.length);
        if (text.length == lower.length && ![foreign firstMatchInString:lower options:0 range:full]) {
            for (NSTextCheckingResult *hit in [englishWord matchesInString:lower options:0 range:full]) {
                NSString *word = [lower substringWithRange:hit.range];
                NSString *sound = englishRhymeSound(word);
                if (!sound) continue;
                SGRRhymeCandidate *c = [SGRRhymeCandidate new];
                c.line = i;
                c.range = hit.range;
                c.word = word;
                c.sound = sound;
                c.endWord = atLineEnd(text, hit.range);
                c.english = YES;
                [lineCandidates addObject:c];
            }
        }
        for (NSTextCheckingResult *hit in [hangulWord matchesInString:text options:0 range:full]) {
            NSString *word = [text substringWithRange:hit.range];
            NSString *sound = hangulRhymeSound(word);
            if (!sound) continue;
            SGRRhymeCandidate *c = [SGRRhymeCandidate new];
            c.line = i;
            c.range = hit.range;
            c.word = word;
            c.sound = sound;
            c.endWord = atLineEnd(text, hit.range);
            c.english = NO;
            [lineCandidates addObject:c];
        }
        for (SGRRhymeCandidate *curr in lineCandidates) {
            NSMutableArray<SGRRhymeCandidate *> *prior = bySound[curr.sound];
            for (NSInteger k = (NSInteger)prior.count - 1; k >= 0; --k) {
                SGRRhymeCandidate *prev = prior[(NSUInteger)k];
                if (i - prev.line > nearbyEnd) break;
                NSUInteger limit = (prev.endWord && curr.endWord) ? nearbyEnd : nearbyInternal;
                if (i - prev.line > limit) continue;
                if ([prev.word caseInsensitiveCompare:curr.word] == NSOrderedSame) continue;
                if (curr.english && (!isEnglish(texts[curr.line]) || !isEnglish(texts[prev.line]))) continue;
                NSNumber *group = groupsBySound[curr.sound];
                if (!group) {
                    group = @(nextGroup++);
                    groupsBySound[curr.sound] = group;
                }
                prev.matched = YES;
                prev.group = group.unsignedIntegerValue;
                curr.matched = YES;
                curr.group = group.unsignedIntegerValue;
            }
            if (!prior) {
                prior = [NSMutableArray array];
                bySound[curr.sound] = prior;
            }
            [prior addObject:curr];
        }
    }
    NSMutableDictionary<NSArray *, NSArray<SGRKaraokeRhymeMark *> *> *matches = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < lines.count; ++i) {
        if (!lines[i].words.count) continue;
        NSMutableArray<SGRKaraokeRhymeMark *> *marks = nil;
        for (SGRRhymeCandidate *c in perLine[i]) {
            if (!c.matched) continue;
            if (!marks) marks = [NSMutableArray array];
            [marks addObject:[SGRKaraokeRhymeMark markWithRange:c.range group:c.group]];
        }
        if (marks.count) matches[lines[i].words] = [marks copy];
    }
    return matches;
}

// Where each line starts in the stack, from the heights alone. Measuring text is safe off the main
// thread, and a song's worth of it is kept off it: the first card of a track lays out while the
// player is opening, and a frame that measured every line then was a frame the animation lost.
// Where each line starts in the stack, and one more: where the stack ends, which the credit follows.
NSArray<NSNumber *> *SGRKaraokeLineTops(NSArray<SGKaraokeLine *> *lines, CGFloat width, SGRKaraokeStyle *style, CGFloat gap,
                                       BOOL progressive, NSArray<NSNumber *> **backingRooms) {
    NSMutableDictionary *extras = [NSMutableDictionary dictionary];
    for (SGKaraokeLine *line in lines) {
        if (line.align == SGKaraokeAlignTrailing) style.duet = YES;
        for (SGKaraokeLine *run in line.backing ? @[line, line.backing] : @[line]) {
            if (!run.words.count) continue;
            extras[run.words] = SGLyricsPrepareExtras(run, style.japanese, style.hangul, style.hiragana,
                (style.generatesReading || (style.study && run == line)) && !run.pronunciation, style.furigana != nil);
        }
    }
    style.extras = extras;
    if (style.highlightRhymes) style.rhymeMarks = rhymeMarksForLines(lines);
    NSMutableArray<NSNumber *> *tops = [NSMutableArray arrayWithCapacity:lines.count + 1];
    NSMutableArray<NSNumber *> *baselines = [NSMutableArray arrayWithCapacity:lines.count];
    NSMutableArray<NSNumber *> *rooms = progressive ? [NSMutableArray arrayWithCapacity:lines.count] : nil;
    CGFloat top = 0;
    for (SGKaraokeLine *line in lines) {
        [tops addObject:@(top)];
        SGRKaraokeLayout *layout = SGRKaraokeLayoutForLine(line, width, style, -1);
        CGFloat origin = CGRectGetMinY(layout.lyricFrames.firstObject.CGRectValue);
        [baselines addObject:@(origin + style.lyrics.ascender)];
        SGKaraokeLine *child = line.backing;
        CGFloat room = progressive && (child.end > child.start || child.start > 0) ? layout.backingRoom : 0;
        if (rooms) [rooms addObject:@(room)];
        top += layout.height - room + gap;
    }
    [tops addObject:@(top)];
    style.lyricBaselines = baselines;
    *backingRooms = rooms;
    return tops;
}
