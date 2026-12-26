// Align the two songs in order, allowing for omitted lines, split rows and backing vocals.
// Only a matching word in matching surroundings can supply letters for stars.
#import "LyricsWordMatch.h"

static const NSInteger kFarMs = 8000;
// One byte per cell for the alignment path.
static const NSUInteger kMostCells = 1 << 25;

typedef struct {
    uint32_t word, stem, row;
    NSInteger start;
    NSRange range;
    BOOL masked, leads, spelled, dash;
} SGToken;

@interface SGWordSheet : NSObject
@property (nonatomic, strong) NSMutableArray<NSString *> *rows;
@property (nonatomic, strong) NSMutableData *tokens;
@property (nonatomic, strong) NSMutableArray<NSArray<NSString *> *> *letters;
@property (nonatomic) NSUInteger masked;
@end

@implementation SGWordSheet
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _rows = [NSMutableArray array];
    _tokens = [NSMutableData data];
    _letters = [NSMutableArray array];
    return self;
}
- (const SGToken *)words { return _tokens.bytes; }
- (NSUInteger)count { return _tokens.length / sizeof(SGToken); }
@end

static NSRange letterAt(NSString *text, NSUInteger i) {
    BOOL plain = [text characterAtIndex:i] < 0x80 && (i + 1 == text.length || [text characterAtIndex:i + 1] < 0x80);
    return plain ? NSMakeRange(i, 1) : [text rangeOfComposedCharacterSequenceAtIndex:i];
}

static BOOL isStar(NSString *letter) {
    return [letter isEqual:@"*"] || [letter isEqual:@"＊"];
}

static BOOL apostrophe(NSString *letter) {
    return [letter isEqual:@"'"] || [letter isEqual:@"’"];
}

static BOOL isLetter(NSString *letter) {
    return letter.length && [letter rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet.invertedSet].location == NSNotFound;
}

static BOOL inWord(NSString *letter) {
    unichar c = [letter characterAtIndex:0];
    if (isStar(letter) || apostrophe(letter) || c == '*') return YES;
    UTF32Char whole = letter.length > 1 && CFStringIsSurrogateHighCharacter(c)
        ? CFStringGetLongCharacterForSurrogatePair(c, [letter characterAtIndex:1]) : c;
    return [NSCharacterSet.alphanumericCharacterSet longCharacterIsMember:whole];
}

static NSArray<NSString *> *lettersOf(NSString *word) {
    NSMutableArray *letters = [NSMutableArray array];
    for (NSUInteger i = 0; i < word.length;) {
        NSRange range = letterAt(word, i);
        NSString *letter = [word substringWithRange:range];
        if (!apostrophe(letter)) [letters addObject:letter];
        i = NSMaxRange(range);
    }
    return letters;
}

// Fold one composed letter at a time: ß and a ligature each occupy one place, even after folding.
static NSString *folded(NSString *letter) {
    if (isStar(letter)) return @"*";
    NSString *bare = [letter stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
    return [bare isEqual:@"*"] ? letter : bare;
}

static BOOL isMasked(NSArray<NSString *> *letters) {
    NSUInteger count = letters.count, stars = 0;
    for (NSString *letter in letters) stars += isStar(letter);
    if (!stars || count < 2) return NO;
    if (stars < count && isStar(letters.firstObject) && isStar(letters.lastObject)) return NO;
    for (NSUInteger i = 0; i + 1 < count; i++) {
        if (!isStar(letters[i])) continue;
        if (isStar(letters[i + 1]) || (i && isLetter(letters[i - 1]) && isLetter(letters[i + 1]))) return YES;
    }
    return NO;
}

static uint32_t numberOf(NSString *word, NSMutableDictionary *numbers) {
    NSNumber *number = numbers[word];
    if (!number) numbers[word] = number = @(numbers.count + 1);
    return number.unsignedIntValue;
}

static NSArray<NSTextCheckingResult *> *dashesIn(NSString *text) {
    if (![text containsString:@"–"] && ![text containsString:@"-"]) return nil;
    static NSRegularExpression *dash;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dash = [NSRegularExpression regularExpressionWithPattern:@"(?<![^\\s(\\[\"“])[–-](ed|s|['’]s|in['’])?(?=[,.!?;:)\\]\"”…]*(?:\\s|$))"
            options:NSRegularExpressionCaseInsensitive error:nil];
    });
    return [dash matchesInString:text options:0 range:NSMakeRange(0, text.length)];
}

// A lone dash can be a pause; a suffix or an immediate comma distinguishes a censored sheet.
static BOOL dashesHideWords(NSArray<NSString *> *texts) {
    for (NSString *text in texts) {
        for (NSTextCheckingResult *match in dashesIn(text)) {
            NSUInteger end = NSMaxRange(match.range);
            if (match.range.length > 1 || (end < text.length && [text characterAtIndex:end] == ',')) return YES;
        }
    }
    return NO;
}

static void addRow(SGWordSheet *sheet, NSString *text, NSInteger start, BOOL dashes, NSMutableDictionary *numbers) {
    uint32_t row = (uint32_t)sheet.rows.count;
    [sheet.rows addObject:text];
    BOOL leads = YES;
    NSEnumerator *matches = dashes ? dashesIn(text).objectEnumerator : nil;
    NSTextCheckingResult *next = matches.nextObject;
    for (NSUInteger i = 0; i < text.length;) {
        NSUInteger from = i;
        NSRange letter = letterAt(text, i);
        BOOL dash = next && i == next.range.location;
        if (dash) {
            i = NSMaxRange(next.range);
            next = matches.nextObject;
        }
        while (!dash && inWord([text substringWithRange:letter])) {
            i = NSMaxRange(letter);
            if (i == text.length) break;
            letter = letterAt(text, i);
        }
        if (i == from) {
            i = NSMaxRange(letter);
            continue;
        }
        NSRange range = NSMakeRange(from, i - from);
        NSMutableArray *letters = [NSMutableArray array];
        for (NSString *each in lettersOf([text substringWithRange:range])) [letters addObject:folded(each)];
        if (dash) [letters replaceObjectsInRange:NSMakeRange(0, 1) withObjectsFromArray:@[@"*", @"*", @"*", @"*"]];
        BOOL masked = isMasked(letters);
        if (!masked) [letters removeObject:@"*"];
        NSString *bare = [letters componentsJoinedByString:@""];
        if (!bare.length) continue;
        BOOL spelled = YES;
        for (NSString *each in letters) spelled = spelled && isLetter(each);
        SGToken token = {numberOf(bare, numbers), bare.length >= 4 ? numberOf([bare substringToIndex:4], numbers) : 0,
                         row, start, range, masked, leads, spelled, dash};
        [sheet.tokens appendBytes:&token length:sizeof token];
        [sheet.letters addObject:letters];
        sheet.masked += masked;
        leads = NO;
    }
}

static NSArray *rowsOf(NSArray<SGKaraokeLine *> *lines) {
    NSMutableArray *rows = [NSMutableArray arrayWithCapacity:lines.count];
    for (SGKaraokeLine *line in lines) {
        BOOL timed = line.timing != SGKaraokeTimingNone;
        [rows addObject:@[SGKaraokeLineText(line), @(timed ? line.start : -1)]];
        if (line.backing) [rows addObject:@[SGKaraokeLineText(line.backing), @(timed ? line.backing.start : -1)]];
    }
    return rows;
}

static SGWordSheet *sheetOf(NSArray *rows, NSMutableDictionary *numbers) {
    SGWordSheet *sheet = SGWordSheet.new;
    NSMutableArray *texts = [NSMutableArray arrayWithCapacity:rows.count];
    for (NSArray *row in rows) [texts addObject:row[0]];
    BOOL dashes = dashesHideWords(texts);
    for (NSArray *row in rows) addRow(sheet, row[0], [row[1] integerValue], dashes, numbers);
    return sheet;
}

NSUInteger SGLyricsMaskedWords(NSArray<NSString *> *texts) {
    NSUInteger masked = 0;
    BOOL dashes = dashesHideWords(texts);
    for (NSString *text in texts) {
        if (![text containsString:@"*"] && ![text containsString:@"＊"] && !(dashes && dashesIn(text).count)) continue;
        SGWordSheet *sheet = SGWordSheet.new;
        addRow(sheet, text, -1, dashes, [NSMutableDictionary dictionary]);
        masked += sheet.masked;
    }
    return masked;
}

BOOL SGLyricsStarred(NSArray<SGKaraokeLine *> *lines, NSArray<NSString *> *texts) {
    if (SGLyricsMaskedWords(texts)) return YES;
    for (SGKaraokeLine *line in lines) {
        if (SGLyricsMaskedWords(@[SGKaraokeLineText(line)])) return YES;
        if (line.backing && SGLyricsMaskedWords(@[SGKaraokeLineText(line.backing)])) return YES;
    }
    return NO;
}

static SGKaraokeLine *selectLine(SGKaraokeLine *line, BOOL filled) {
    if (!line) return nil;
    NSArray *words = filled ? line.filledWords : line.sourceWords;
    SGKaraokeLine *backing = selectLine(line.backing, filled);
    if ((!words || words == line.words) && backing == line.backing) return line;
    SGKaraokeLine *copy = [line copy];
    copy.words = words ?: line.words;
    copy.backing = backing;
    return copy;
}

NSArray *SGLyricsSelectWords(NSArray<SGKaraokeLine *> *lines, BOOL filled) {
    NSMutableArray *changed = nil;
    for (NSUInteger i = 0; i < lines.count; i++) {
        SGKaraokeLine *line = selectLine(lines[i], filled);
        if (line == lines[i]) continue;
        if (!changed) changed = [lines mutableCopy];
        changed[i] = line;
    }
    return changed.copy ?: lines;
}

// Four stars, possibly followed by a short suffix, are Apple's mark for a word of any length.
static BOOL fits(NSArray<NSString *> *mask, NSArray<NSString *> *word) {
    NSUInteger stars = 0, count = mask.count;
    while (stars < count && [mask[stars] isEqual:@"*"]) stars++;
    NSUInteger after = count - stars;
    BOOL any = stars == 4 && after <= 2 && [mask indexOfObject:@"*" inRange:NSMakeRange(stars, after)] == NSNotFound;
    if (any ? word.count < after + 2 : word.count != count) return NO;
    for (NSUInteger i = any ? stars : 0; i < count; i++)
        if (![mask[i] isEqual:@"*"] && ![mask[i] isEqual:word[word.count - (count - i)]]) return NO;
    return YES;
}

enum { kSame = 6, kFits = 4, kNear = 2, kGap = -2, kOther = -3, kNever = -100 };

// The best alignment's opposite index for every word, or -1 across a gap.
static NSData *opposites(SGWordSheet *a, SGWordSheet *b) {
    NSUInteger n = a.count, m = b.count;
    if (!n || !m || n > kMostCells / m) return nil;
    const SGToken *of = a.words, *from = b.words;
    NSMutableData *path = [NSMutableData dataWithLength:(n + 1) * (m + 1)];
    NSMutableData *scores = [NSMutableData dataWithLength:2 * (m + 1) * sizeof(int32_t)];
    enum { kPair, kSkipOurs, kSkipTheirs };
    uint8_t *steps = path.mutableBytes;
    int32_t *above = scores.mutableBytes, *row = above + m + 1;
    for (NSUInteger j = 1; j <= m; j++) above[j] = (int32_t)j * kGap;
    for (NSUInteger i = 1; i <= n; i++) {
        SGToken ours = of[i - 1];
        uint8_t *step = steps + i * (m + 1);
        row[0] = (int32_t)i * kGap;
        for (NSUInteger j = 1; j <= m; j++) {
            SGToken theirs = from[j - 1];
            int32_t best = above[j] + kGap;
            step[j] = kSkipOurs;
            if (row[j - 1] + kGap > best) {
                best = row[j - 1] + kGap;
                step[j] = kSkipTheirs;
            }
            int32_t pair;
            if (ours.start >= 0 && theirs.start >= 0 && labs(ours.start - theirs.start) > kFarMs) pair = kNever;
            else if (ours.word == theirs.word) pair = ours.masked ? kNear : kSame;
            else if (ours.masked) pair = theirs.spelled && fits(a.letters[i - 1], b.letters[j - 1]) ? kFits : kNever;
            else pair = ours.stem && ours.stem == theirs.stem ? kNear : kOther;
            if (above[j - 1] + pair >= best) {
                best = above[j - 1] + pair;
                step[j] = kPair;
            }
            row[j] = best;
        }
        int32_t *spare = above;
        above = row;
        row = spare;
    }
    NSMutableData *found = [NSMutableData dataWithLength:n * sizeof(int32_t)];
    int32_t *opposite = found.mutableBytes;
    memset(opposite, 0xFF, found.length);
    for (NSUInteger i = n, j = m; i && j;) {
        uint8_t step = steps[i * (m + 1) + j];
        if (step == kPair) opposite[--i] = (int32_t)--j;
        else if (step == kSkipOurs) i--;
        else j--;
    }
    return found;
}

// Without visible letters both sides must agree. Otherwise one side and a second nearby match suffice.
static BOOL samePlace(SGWordSheet *a, SGWordSheet *b, const int32_t *opposite, NSInteger i, NSInteger j, BOOL letters) {
    const SGToken *of = a.words, *from = b.words;
    NSInteger n = (NSInteger)a.count, m = (NSInteger)b.count;
    BOOL (^same)(NSInteger, NSInteger) = ^BOOL(NSInteger x, NSInteger y) {
        return x >= 0 && x < n && y >= 0 && y < m && opposite[x] == y && !of[x].masked && !from[y].masked
            && (of[x].word == from[y].word || (of[x].stem && of[x].stem == from[y].stem));
    };
    NSUInteger sides = 0, close = 0;
    for (NSInteger way = -1; way <= 1; way += 2) {
        NSInteger x = i + way, y = j + way;
        while (x >= 0 && x < n && of[x].masked && opposite[x] == y) {
            x += way;
            y += way;
        }
        sides += x < 0 || x >= n || same(x, y);
        for (NSInteger d = 1; d <= 3; d++) close += same(i + way * d, j + way * d);
    }
    return letters ? sides && close >= 2 : sides == 2 && close;
}

static BOOL shouts(NSString *row) {
    NSUInteger upper = 0;
    for (NSString *letter in lettersOf(row)) {
        if (![letter isEqual:letter.uppercaseString]) return NO;
        upper += ![letter isEqual:letter.lowercaseString];
    }
    return upper >= 2;
}

// Map each star's position to its share of the replacement so syllable clocks stay in place.
static BOOL spell(NSString *row, SGToken ours, NSString *theirs, BOOL theyLead, NSMutableDictionary *into) {
    BOOL (^hides)(NSString *) = ^BOOL(NSString *letter) {
        return isStar(letter) || (ours.dash && ([letter isEqual:@"-"] || [letter isEqual:@"–"]));
    };
    NSArray<NSString *> *mask = lettersOf([row substringWithRange:ours.range]);
    NSUInteger stars = 0;
    for (NSString *letter in mask) stars += hides(letter);
    NSUInteger shown = mask.count - stars;
    NSMutableArray *written = [lettersOf(theirs) mutableCopy];
    [written removeObject:@"*"];
    [written removeObject:@"＊"];
    NSString *word = [written componentsJoinedByString:@""];
    BOOL capital = NO;
    if (shouts(row)) word = word.uppercaseString;
    else if (!hides(mask.firstObject)) word = word.lowercaseString;
    else {
        if ((written.count > 1 && [word isEqual:word.uppercaseString]) || (theyLead && !ours.leads)) word = word.lowercaseString;
        capital = ours.leads;
    }
    NSMutableArray<NSString *> *letters = [lettersOf(word) mutableCopy];
    if (capital) letters[0] = letters[0].uppercaseString;
    if (letters.count != written.count || lettersOf(letters[0]).count != 1) return NO;
    NSUInteger hidden = letters.count - shown, at = 0;
    NSUInteger end = NSMaxRange(ours.range);
    for (NSUInteger i = ours.range.location; i < end;) {
        NSRange range = letterAt(row, i);
        NSString *letter = [row substringWithRange:range];
        if (!hides(letter)) {
            at += !apostrophe(letter);
            i = NSMaxRange(range);
            continue;
        }
        NSUInteger run = 1;
        while (i + run < end && hides([row substringWithRange:letterAt(row, i + run)])) run++;
        if (run != stars && hidden != stars) return NO;
        NSUInteger share = run == stars ? hidden : run;
        for (NSUInteger k = 0; k < run; k++) {
            NSUInteger first = (k * share + run - 1) / run, last = ((k + 1) * share + run - 1) / run;
            into[@(i + k)] = [[letters subarrayWithRange:NSMakeRange(at + first, last - first)] componentsJoinedByString:@""];
        }
        at += share;
        i += run;
    }
    return YES;
}

static NSDictionary *lettersFrom(SGWordSheet *a, SGWordSheet *b) {
    if (!a.masked) return nil;
    NSData *found = opposites(a, b);
    if (!found) return nil;
    const int32_t *opposite = found.bytes;
    const SGToken *of = a.words, *from = b.words;
    NSMutableDictionary *rows = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < a.count; i++) {
        SGToken ours = of[i];
        if (!ours.masked || opposite[i] < 0) continue;
        SGToken theirs = from[opposite[i]];
        if (theirs.masked || !theirs.spelled || !fits(a.letters[i], b.letters[(NSUInteger)opposite[i]])) continue;
        NSString *mask = [a.letters[i] componentsJoinedByString:@""];
        BOOL letters = [mask rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].length && ![mask hasPrefix:@"****"];
        if (!samePlace(a, b, opposite, (NSInteger)i, opposite[i], letters)) continue;
        NSString *said = [b.rows[theirs.row] substringWithRange:theirs.range];
        NSMutableDictionary *into = rows[@(ours.row)] ?: [NSMutableDictionary dictionary];
        if (spell(a.rows[ours.row], ours, said, theirs.leads, into)) rows[@(ours.row)] = into;
    }
    return rows.count ? rows : nil;
}

static NSString *rewritten(NSString *text, NSUInteger offset, NSDictionary *letters) {
    NSMutableString *full = [text mutableCopy];
    for (NSUInteger i = text.length; i-- > 0;) {
        NSString *letter = letters[@(offset + i)];
        if (letter) [full replaceCharactersInRange:NSMakeRange(i, 1) withString:letter];
    }
    return full;
}

static SGKaraokeLine *filledLine(SGKaraokeLine *line, NSDictionary *letters) {
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray arrayWithCapacity:line.words.count];
    NSUInteger offset = 0;
    for (SGKaraokeWord *word in line.words) {
        if (offset && !word.joined) offset++;
        SGKaraokeWord *full = SGKaraokeWord.new;
        full.text = rewritten(word.text ?: @"", offset, letters);
        full.start = word.start;
        full.end = word.end;
        full.joined = word.joined;
        offset += word.text.length;
        if (word.text.length && !full.text.length) words.lastObject.end = word.end;
        else [words addObject:full];
    }
    SGKaraokeLine *copy = [line copy];
    copy.sourceWords = line.sourceWords ?: line.words;
    copy.words = words;
    copy.filledWords = copy.words;
    return copy;
}

static NSArray *applyLetters(NSArray<SGKaraokeLine *> *lines, NSDictionary *letters) {
    if (!letters) return lines;
    NSMutableArray *full = [NSMutableArray arrayWithCapacity:lines.count];
    NSUInteger row = 0;
    for (SGKaraokeLine *line in lines) {
        NSDictionary *own = letters[@(row++)], *backing = line.backing ? letters[@(row++)] : nil;
        SGKaraokeLine *copy = own ? filledLine(line, own) : backing ? [line copy] : line;
        if (backing) copy.backing = filledLine(line.backing, backing);
        [full addObject:copy];
    }
    return full.copy;
}

static NSArray *filledTexts(NSArray<NSString *> *texts, NSArray<NSNumber *> *starts, SGWordSheet *from, NSMutableDictionary *numbers) {
    SGWordSheet *ours = SGWordSheet.new;
    BOOL timed = starts.count == texts.count && [[starts valueForKeyPath:@"@max.integerValue"] integerValue] > 0;
    BOOL dashes = dashesHideWords(texts);
    for (NSUInteger i = 0; i < texts.count; i++) addRow(ours, texts[i], timed ? starts[i].integerValue : -1, dashes, numbers);
    NSDictionary *letters = lettersFrom(ours, from);
    if (!letters) return texts;
    NSMutableArray *full = [texts mutableCopy];
    for (NSNumber *row in letters) full[row.unsignedIntegerValue] = rewritten(texts[row.unsignedIntegerValue], 0, letters[row]);
    return full.copy;
}

void SGLyricsMatchWords(NSArray<SGKaraokeLine *> *lines, NSArray<SGKaraokeLine *> *from,
    NSArray<NSString *> *texts, NSArray<NSNumber *> *starts, void (^done)(NSArray *, NSArray *)) {
    for (SGKaraokeLine *line in lines) {
        if (line.fileOwned || line.backing.fileOwned) { done(lines, texts); return; }
    }
    // Annotations can change during alignment. Only strings and clocks cross to the worker;
    // copy the current lines when applying its substitutions on main.
    NSArray *rows = rowsOf(lines), *other = rowsOf(from);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSMutableDictionary *numbers = [NSMutableDictionary dictionary];
        SGWordSheet *ours = sheetOf(rows, numbers), *theirs = sheetOf(other, numbers);
        NSDictionary *letters = lettersFrom(ours, theirs);
        NSArray *page = texts;
        if (SGLyricsMaskedWords(page)) {
            if (letters) {
                NSMutableArray *full = [rows mutableCopy];
                for (NSNumber *index in letters) {
                    NSArray *row = rows[index.unsignedIntegerValue];
                    full[index.unsignedIntegerValue] = @[rewritten(row[0], 0, letters[index]), row[1]];
                }
                ours = sheetOf(full, numbers);
            }
            page = filledTexts(page, starts, ours, numbers);
            if (SGLyricsMaskedWords(page)) page = filledTexts(page, starts, theirs, numbers);
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(applyLetters(lines, letters), page); });
    });
}
