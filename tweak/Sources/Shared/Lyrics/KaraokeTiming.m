#import "KaraokeTiming.h"
#import <objc/runtime.h>
#import "Shared/AdBlock/Protobuf.h"
#import <math.h>

NSString *SGKaraokeOrdinaryKanji(NSString *text) {
    NSMutableString *folded = nil;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (!((c >= 0x2E80 && c <= 0x2FDF) || (c >= 0xF900 && c <= 0xFAFF))) continue;
        NSString *kanji = [NSString stringWithCharacters:&c length:1].precomposedStringWithCompatibilityMapping;
        // A few compatibility ideographs expand to surrogate pairs, changing timed UTF-16 ranges.
        if (kanji.length != 1 || [kanji characterAtIndex:0] == c) continue;
        if (!folded) folded = [text mutableCopy];
        [folded replaceCharactersInRange:NSMakeRange(i, 1) withString:kanji];
    }
    return folded ?: text;
}

@implementation SGKaraokeWord
- (void)setText:(NSString *)text {
    _text = [SGKaraokeOrdinaryKanji(text) copy];
}
@end

@implementation SGKaraokeLine
- (id)copyWithZone:(NSZone *)zone {
    SGKaraokeLine *copy = [SGKaraokeLine new];
    copy.fileOwned = _fileOwned;
    copy.sourceWords = _sourceWords;
    copy.filledWords = _filledWords;
    copy.words = _words;
    copy.start = _start;
    copy.end = _end;
    copy.voice = _voice;
    copy.voiceIndex = _voiceIndex;
    copy.groupNumber = _groupNumber;
    copy.align = _align;
    copy.timing = _timing;
    copy.backing = _backing;
    copy.pronunciation = _pronunciation;
    copy.translation = _translation;
    copy.translationLanguage = _translationLanguage;
    copy.note = _note;
    copy.translationMade = _translationMade;
    copy.pronunciationMade = _pronunciationMade;
    copy.givenText = _givenText;
    return copy;
}
@end

// A line is sung at about this pace and never takes longer than the gap to the next one. A slow
// line gets at least 60 % of its gap, but not more than 1.8x the estimate, so a long instrumental
// after it does not stretch its last word across the break.
static const NSInteger kLineBaseMs = 350, kMsPerLetter = 75;
static const double kMinGapShare = 0.6, kMaxStretch = 1.8;
// Added to every word's letters, for the breath between words and so a one-letter word still shows.
static const NSUInteger kWordWeight = 2;
// A syllable of an unspaced script is one character but a whole beat, so it counts for this many
// letters; without it a Japanese line reads as a handful of letters and its sweep finishes early.
static const NSUInteger kSyllableLetters = 3;

#pragma mark - the model

static NSString *wordsText(NSArray<SGKaraokeWord *> *words) {
    NSMutableString *text = [NSMutableString string];
    for (SGKaraokeWord *word in words) {
        if (text.length && !word.joined) [text appendString:@" "];
        [text appendString:word.text ?: @""];
    }
    return text;
}

NSString *SGKaraokeLineText(SGKaraokeLine *line) { return wordsText(line.words); }
NSString *SGKaraokeSourceText(SGKaraokeLine *line) { return wordsText(line.sourceWords ?: line.words); }
NSString *SGKaraokeFilledText(SGKaraokeLine *line) { return wordsText(line.filledWords ?: line.words); }

// A filled word may coincide with another, unmasked line. Keep its own variant separate
// and the original key readable by clients that know only the starred text.
NSArray<NSString *> *SGKaraokeValueKeys(SGKaraokeLine *line) {
    NSString *source = SGKaraokeSourceText(line);
    if (!line.sourceWords) return @[source];
    NSString *filled = SGKaraokeFilledText(line);
    if ([source isEqual:filled]) return @[source];
    return @[source, [NSString stringWithFormat:@"%@\n%@", source, filled]];
}

NSString *SGKaraokeLineValue(NSDictionary *values, SGKaraokeLine *line) {
    NSArray *keys = SGKaraokeValueKeys(line);
    return values[keys.lastObject] ?: values[keys.firstObject] ?: (line.givenText ? values[line.givenText] : nil);
}

// The letters and digits alone, lowercased: a pronunciation or a translation that reads the same as its
// line is the line again, as an English line of a Japanese song is spelled out as itself.
NSString *SGLyricsBareText(NSString *text) {
    NSMutableString *bare = [NSMutableString string];
    NSCharacterSet *kept = NSCharacterSet.alphanumericCharacterSet;
    NSString *lower = SGKaraokeOrdinaryKanji(text).lowercaseString;
    for (NSUInteger i = 0; i < lower.length; i++) {
        unichar c = [lower characterAtIndex:i];
        if ([kept characterIsMember:c]) [bare appendFormat:@"%C", c];
    }
    return bare;
}

NSString *SGLyricsShownTranslationFor(NSString *translation, NSString *shownText) {
    if (!translation.length) return nil;
    return [SGLyricsBareText(translation) isEqualToString:SGLyricsBareText(shownText)] ? nil : translation;
}

static NSString *translationFamily(NSString *tag) {
    NSArray<NSString *> *parts = [tag.lowercaseString componentsSeparatedByString:@"-"];
    if (![parts.firstObject isEqual:@"zh"] || parts.count == 1) return parts.firstObject;
    NSString *variant = parts[1];
    if ([@[@"hans", @"cn", @"sg"] containsObject:variant]) return @"zh-hans";
    if ([@[@"hant", @"tw", @"hk", @"mo"] containsObject:variant]) return @"zh-hant";
    return tag.lowercaseString;
}

BOOL SGLyricsTranslationMatches(NSString *language, NSString *wanted) {
    if (!language.length) return NO;
    NSString *family = translationFamily(language);
    if ([wanted.lowercaseString isEqual:@"zh"]) return [family hasPrefix:@"zh-"] || [family isEqual:@"zh"];
    return [family isEqual:translationFamily(wanted)];
}

NSString *SGLyricsShownTranslation(SGKaraokeLine *line) {
    NSString *translation = line.translation;
    return translation.length ? SGLyricsShownTranslationFor(translation, SGKaraokeLineText(line)) : nil;
}

NSInteger SGKaraokeSungEnd(SGKaraokeLine *line) {
    return line.backing ? MAX(line.end, line.backing.end) : line.end;
}

BOOL SGLyricsHasTranslations(NSArray<SGKaraokeLine *> *lines) {
    for (SGKaraokeLine *line in lines) {
        if (line.translation.length) return YES;
    }
    return NO;
}

NSString *SGLanguageBase(NSString *tag) {
    NSString *base = [tag componentsSeparatedByString:@"-"].firstObject.lowercaseString;
    return [base isEqualToString:@"yue"] ? @"zh" : base;
}

// Chinese by its script alone: Chinese characters for most of its letters, and no Japanese or Korean ones.
static BOOL readsChinese(NSString *text) {
    NSUInteger han = 0, letters = 0;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if ((c >= 0x3041 && c <= 0x30FA) || (c >= 0xAC00 && c <= 0xD7A3)) return NO;
        han += c >= 0x3400 && c <= 0x9FFF;
        letters += [NSCharacterSet.letterCharacterSet characterIsMember:c];
    }
    return han * 2 > letters;
}

// Fewer characters than this say too little: a wrong guess would hide every translation of the song.
static const NSUInteger kTellsLanguage = 200;

void SGKaraokeDropForeignTranslations(NSArray<SGKaraokeLine *> *lines) {
    NSMutableString *text = [NSMutableString string];
    for (SGKaraokeLine *line in lines) {
        if (line.translation.length && !line.translationMade && text.length < 1000) [text appendFormat:@"%@\n", line.translation];
    }
    if (!text.length) return;
    NSMutableSet<NSString *> *own = [NSMutableSet set];
    for (NSString *tag in NSLocale.preferredLanguages) [own addObject:SGLanguageBase(tag)];
    if (!readsChinese(text) || [own containsObject:@"zh"] || [own containsObject:@"ja"]) {
        if (text.length < kTellsLanguage) return;
        NSString *language = CFBridgingRelease(CFStringTokenizerCopyBestStringLanguage((__bridge CFStringRef)text, CFRangeMake(0, (CFIndex)text.length)));
        if (!language || [own containsObject:SGLanguageBase(language)]) return;
    }
    for (SGKaraokeLine *line in lines) {
        if (!line.translationMade) {
            line.translation = nil;
            line.translationLanguage = nil;
        }
    }
}

NSInteger SGKaraokeLeadLine(NSArray<SGKaraokeLine *> *lines, NSInteger ms) {
    NSInteger last = -1;
    while (last + 1 < (NSInteger)lines.count && lines[(NSUInteger)last + 1].start <= ms) last++;
    for (NSInteger i = 0; i < last; i++) {
        if (SGKaraokeSungEnd(lines[(NSUInteger)i]) > ms) return i;
    }
    return last;
}

NSInteger SGKaraokeMsToChange(NSArray<SGKaraokeLine *> *lines, NSInteger position, NSInteger wordsOf) {
    NSInteger next = NSIntegerMax;
    for (SGKaraokeLine *line in lines) {
        NSInteger sungEnd = SGKaraokeSungEnd(line);
        NSInteger ats[] = {line.start, line.start - SGKaraokeBreakMs, sungEnd, line.end + SGKaraokeBreakMs + 1,
                           sungEnd + SGKaraokeBreakMs + 1};
        for (size_t i = 0; i < sizeof ats / sizeof *ats; i++) {
            if (ats[i] > position && ats[i] < next) next = ats[i];
        }
    }
    if (wordsOf >= 0) {
        for (SGKaraokeWord *word in lines[(NSUInteger)wordsOf].words) {
            if (word.start > position && word.start < next) next = word.start;
        }
    }
    return next == NSIntegerMax ? -1 : next - position;
}

// Japanese, Chinese and Korean, and the punctuation set with them. Kana and Hangul are listed as
// well as the ideographs: a line of either is written without spaces just the same.
static NSCharacterSet *unspacedScript(void) {
    static NSCharacterSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *building = [NSMutableCharacterSet new];
        [building addCharactersInRange:NSMakeRange(0x2E80, 0x160)];   // CJK radicals
        [building addCharactersInRange:NSMakeRange(0x3000, 0x40)];    // CJK punctuation
        [building addCharactersInRange:NSMakeRange(0x3040, 0xC0)];    // hiragana and katakana
        [building addCharactersInRange:NSMakeRange(0x3400, 0x19C0)];  // ideographs, extension A
        [building addCharactersInRange:NSMakeRange(0x4E00, 0x5200)];  // ideographs
        [building addCharactersInRange:NSMakeRange(0xAC00, 0x2BA4)];  // hangul syllables
        [building addCharactersInRange:NSMakeRange(0xF900, 0x200)];   // compatibility ideographs
        [building addCharactersInRange:NSMakeRange(0xFF66, 0x38)];    // halfwidth katakana
        set = [building copy];
    });
    return set;
}

BOOL SGKaraokeUnspacedScript(NSString *text) {
    return text.length && [text rangeOfCharacterFromSet:unspacedScript()].location != NSNotFound;
}

BOOL SGKaraokeWrapsBetweenPieces(NSString *text) {
    static NSCharacterSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *scripts = [unspacedScript() mutableCopy];
        [scripts removeCharactersInRange:NSMakeRange(0xAC00, 0x2BA4)];   // Korean spaces its words
        [scripts addCharactersInRange:NSMakeRange(0x0E00, 0x100)];   // Thai and Lao
        [scripts addCharactersInRange:NSMakeRange(0x1000, 0xA0)];    // Myanmar
        [scripts addCharactersInRange:NSMakeRange(0x1780, 0x80)];    // Khmer
        set = [scripts copy];
    });
    return text.length && [text rangeOfCharacterFromSet:set].location != NSNotFound;
}

@implementation SGKaraokePiece
@end

BOOL SGKaraokeNeedsSpace(NSString *left, NSString *right) {
    if (!left.length || !right.length) return NO;
    unichar a = [left characterAtIndex:left.length - 1], b = [right characterAtIndex:0];
    static NSCharacterSet *prefix, *suffix;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        prefix = [NSCharacterSet characterSetWithCharactersInString:@"([{'’‘“-‐‑/"];
        suffix = [NSCharacterSet characterSetWithCharactersInString:@",.!?;:)]}'’”-‐‑/…、。！？，"];
    });
    if ([prefix characterIsMember:a] || [suffix characterIsMember:b]) return NO;
    if ([unspacedScript() characterIsMember:a] && [unspacedScript() characterIsMember:b])
        return a >= 0xAC00 && a <= 0xD7A3 && b >= 0xAC00 && b <= 0xD7A3 &&
               left.length > 1 && right.length > 1;
    return YES;
}

void SGKaraokeRestoreSpaces(NSArray<SGKaraokePiece *> *pieces, NSString *original) {
    if (!original.length) return;
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSUInteger cursor = 0;
    for (SGKaraokePiece *piece in pieces) {
        if (!piece.text.length) continue;
        NSUInteger from = cursor;
        while (cursor < original.length && [space characterIsMember:[original characterAtIndex:cursor]]) cursor++;
        if (piece.text.length > original.length - cursor ||
            [original compare:piece.text options:NSLiteralSearch range:NSMakeRange(cursor, piece.text.length)]) return;
        if (cursor > from) piece.spaceBefore = YES;
        cursor += piece.text.length;
    }
}

SGKaraokeLine *SGKaraokePieceLine(NSArray<SGKaraokePiece *> *pieces, NSInteger start, NSInteger end) {
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    SGKaraokeWord *open = nil;   // the word the next piece runs on into
    SGKaraokePiece *before = nil;   // the first piece of that word
    NSMutableString *openText = nil;
    BOOL spaced = YES;           // a space has gone by, so the next word is not joined to the last
    for (SGKaraokePiece *piece in pieces) {
        if (piece.spaceBefore) {
            open.text = openText;
            open = nil;
            before = nil;
            openText = nil;
            spaced = YES;
        }
        // A source times a Chinese or Japanese syllable a piece at a time and never spaces them, so
        // running them together would light a line up whole instead of sweeping it.
        BOOL unspaced = SGKaraokeUnspacedScript(piece.text);
        if (piece.text.length && open && !unspaced) {
            open.pieces = [open.pieces ?: @[before] arrayByAddingObject:piece];
            [openText appendString:piece.text];
            open.end = MAX(open.end, piece.end);
        } else if (piece.text.length) {
            open.text = openText;
            SGKaraokeWord *word = [SGKaraokeWord new];
            if (unspaced) word.text = piece.text;
            word.start = piece.start;
            word.end = piece.end;
            word.joined = !spaced;
            [words addObject:word];
            open = unspaced ? nil : word;
            before = piece;
            openText = unspaced ? nil : [piece.text mutableCopy];
            spaced = NO;
        }
        if (!piece.text.length || piece.spaceAfter) {
            open.text = openText;
            open = nil;
            before = nil;
            openText = nil;
            spaced = YES;
        }
    }
    open.text = openText;
    if (!words.count) return nil;
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = words;
    line.start = start;
    line.end = MAX(end, words.lastObject.end);
    return line;
}

#pragma mark - spaces a source left out

// The text's letters and digits, folded, as two spellings of a line are compared, and where each is in the text.
static NSString *lettersAt(NSString *text, NSMutableArray<NSValue *> *places) {
    NSMutableString *letters = [NSMutableString string];
    NSCharacterSet *kept = NSCharacterSet.alphanumericCharacterSet;
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences
                          usingBlock:^(NSString *letter, NSRange range, NSRange around, BOOL *stop) {
        if ([letter rangeOfCharacterFromSet:kept].location != 0) return;
        NSString *folded = [letter stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
        // One place a character of the letters, as a folded letter can be two.
        for (NSUInteger i = 0; i < folded.length; i++) [places addObject:[NSValue valueWithRange:range]];
        [letters appendString:folded];
    }];
    return letters;
}

// The characters between the letter before `at` and that letter.
static NSString *between(NSString *text, NSArray<NSValue *> *places, NSUInteger at) {
    NSUInteger from = NSMaxRange(places[at - 1].rangeValue), to = places[at].rangeValue.location;
    return to > from ? [text substringWithRange:NSMakeRange(from, to - from)] : @"";
}

// Where in `mine`, the characters between two letters, the space goes that `theirs` has there; NSNotFound for nowhere. It goes after
// what closes the word before. A hyphen is the source's own way to write the two, and an apostrophe the start of an ending ('m), but
// where the other text has it before the space.
static NSUInteger spaceIn(NSString *mine, NSString *theirs) {
    static NSCharacterSet *closing, *opening, *apostrophes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        closing = [NSCharacterSet characterSetWithCharactersInString:@",.!?;:)]}\u2026\u201D\u3001\u3002\uFF0C"];
        opening = [NSCharacterSet characterSetWithCharactersInString:@"([{\u201C"];
        apostrophes = [NSCharacterSet characterSetWithCharactersInString:@"'\u2019\u2018"];
    });
    NSUInteger space = [theirs rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location;
    BOOL ends = [[theirs substringToIndex:space] rangeOfCharacterFromSet:apostrophes].location != NSNotFound;
    NSUInteger at = 0;
    while (at < mine.length) {
        unichar c = [mine characterAtIndex:at];
        if (![closing characterIsMember:c] && !(ends && [apostrophes characterIsMember:c])) break;
        at++;
    }
    for (NSUInteger i = at; i < mine.length; i++) if (![opening characterIsMember:[mine characterAtIndex:i]]) return NSNotFound;
    return at;
}

// The word parted at these places in its text, each with its time.
static NSArray<SGKaraokeWord *> *parted(SGKaraokeWord *word, NSArray<NSNumber *> *cuts, NSArray<NSNumber *> *times) {
    NSMutableArray<SGKaraokeWord *> *parts = [NSMutableArray array];
    for (NSUInteger i = 0; i <= cuts.count; i++) {
        NSUInteger from = i ? cuts[i - 1].unsignedIntegerValue : 0, to = i < cuts.count ? cuts[i].unsignedIntegerValue : word.text.length;
        SGKaraokeWord *part = [SGKaraokeWord new];
        part.text = [word.text substringWithRange:NSMakeRange(from, to - from)];
        part.joined = !i && word.joined;
        part.start = i ? times[i - 1].integerValue : word.start;
        part.end = i < cuts.count ? times[i].integerValue : word.end;
        NSMutableArray<SGKaraokePiece *> *own = [NSMutableArray array];
        NSUInteger at = 0;
        NSInteger end = 0;
        for (SGKaraokePiece *piece in word.pieces) {
            if (at >= from && at < to) {
                [own addObject:piece];
                end = MAX(end, piece.end);
            }
            at += piece.text.length;
        }
        // A pause between two pieces is no part of the word before it.
        if (own.count) part.end = MAX(MIN(end, part.end), part.start);
        if (own.count > 1) part.pieces = own;
        [parts addObject:part];
    }
    return parts;
}

// The line with the spaces of `text`, which has the same letters; nil when it has them all.
static SGKaraokeLine *spacedLine(SGKaraokeLine *line, NSString *text, BOOL whole) {
    NSMutableArray<NSValue *> *theirs = [NSMutableArray array];
    lettersAt(text, theirs);
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    BOOL changed = NO;
    NSUInteger letters = 0;   // those of the words before
    for (SGKaraokeWord *word in line.words) {
        NSMutableArray<NSValue *> *places = [NSMutableArray array];
        lettersAt(word.text, places);
        NSMutableArray<NSNumber *> *cuts = [NSMutableArray array], *times = [NSMutableArray array];
        for (NSUInteger i = 1; i < places.count && (whole || word.pieces) && !SGKaraokeWrapsBetweenPieces(word.text); i++) {
            NSString *gap = between(text, theirs, letters + i);
            if ([gap rangeOfCharacterFromSet:space].location == NSNotFound) continue;
            NSUInteger cut = spaceIn(between(word.text, places, i), gap);
            if (cut == NSNotFound) continue;
            cut += NSMaxRange(places[i - 1].rangeValue);
            NSInteger time = word.start + (word.end - word.start) * (NSInteger)i / (NSInteger)places.count;
            if (word.pieces) {
                NSUInteger at = 0;
                SGKaraokePiece *starts = nil;
                for (SGKaraokePiece *piece in word.pieces) {
                    if (at == cut) starts = piece;
                    at += piece.text.length;
                }
                if (!starts) continue;
                time = starts.start;
            }
            [cuts addObject:@(cut)];
            [times addObject:@(time)];
        }
        if (cuts.count) {
            [words addObjectsFromArray:parted(word, cuts, times)];
            changed = YES;
        } else {
            [words addObject:word];
        }
        letters += places.count;
    }
    if (!changed) return nil;
    SGKaraokeLine *copy = [line copy];
    copy.words = words;
    // A translation made for the line before is still its own.
    copy.givenText = line.givenText ?: SGKaraokeLineText(line);
    return copy;
}

NSArray<SGKaraokeLine *> *SGKaraokeSpacedLines(NSArray<SGKaraokeLine *> *lines, NSArray<NSString *> *texts, BOOL whole) {
    NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *byLetters = [NSMutableDictionary dictionary];
    for (NSString *text in texts) {
        NSString *letters = lettersAt(text, nil);
        if (!letters.length) continue;
        NSMutableArray<NSString *> *same = byLetters[letters] ?: (byLetters[letters] = [NSMutableArray array]);
        [same addObject:text];
    }
    NSMutableDictionary<NSString *, NSNumber *> *sung = [NSMutableDictionary dictionary];
    // A line sung again goes with the text's own turn of it.
    SGKaraokeLine *(^spaced)(SGKaraokeLine *) = ^SGKaraokeLine *(SGKaraokeLine *line) {
        NSString *letters = line ? lettersAt(SGKaraokeLineText(line), nil) : @"";
        NSArray<NSString *> *same = byLetters[letters];
        if (!same) return nil;
        NSUInteger turn = sung[letters].unsignedIntegerValue;
        sung[letters] = @(turn + 1);
        return spacedLine(line, same[MIN(turn, same.count - 1)], whole);
    };
    NSMutableArray<SGKaraokeLine *> *all = nil;
    for (NSUInteger i = 0; i < lines.count; i++) {
        SGKaraokeLine *own = spaced(lines[i]), *backing = spaced(lines[i].backing);
        if (!own && !backing) continue;
        if (!all) all = [lines mutableCopy];
        SGKaraokeLine *copy = own ?: [lines[i] copy];
        if (backing) copy.backing = backing;
        all[i] = copy;
    }
    return all;
}

// Thai, Lao, Burmese and Khmer, which leave no space between words either, but whose syllables are a
// letter with marks around it: they are split where the system's dictionary finds a word, not a
// character at a time.
static BOOL dictionaryScript(NSString *text) {
    static NSCharacterSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *building = [NSMutableCharacterSet new];
        [building addCharactersInRange:NSMakeRange(0x0E00, 0x100)];   // Thai and Lao
        [building addCharactersInRange:NSMakeRange(0x1000, 0xA0)];    // Myanmar
        [building addCharactersInRange:NSMakeRange(0x1780, 0x80)];    // Khmer
        set = [building copy];
    });
    return [text rangeOfCharacterFromSet:set].location != NSNotFound;
}

void SGKaraokeAlignVoices(NSArray<SGKaraokeLine *> *lines) {
    NSMutableDictionary<NSString *, SGKaraokeLine *> *heard = [NSMutableDictionary dictionary];
    NSUInteger groups = 0;
    for (SGKaraokeLine *line in SGKaraokeInTimeOrder(lines)) {
        if (!line.voice.length) continue;
        SGKaraokeLine *first = heard[line.voice];
        if (!first) {
            line.voiceIndex = heard.count;
            if (line.groupNumber) line.groupNumber = ++groups;
            heard[line.voice] = line;
        } else {
            line.voiceIndex = first.voiceIndex;
            line.groupNumber = first.groupNumber;
        }
        line.align = line.voiceIndex % 2 ? SGKaraokeAlignTrailing : SGKaraokeAlignLeading;
        line.backing.align = line.align;
    }
}

#pragma mark - estimating the words inside a line

// One UTF-16 unit can become a whole sweep piece in an unspaced script.
static const NSUInteger kMaxTimedRowUnits = 4096;
static const NSUInteger kMaxTimedSheetUnits = 256 * 1024;

static NSUInteger lettersIn(NSString *text) {
    __block NSUInteger count = 0;
    NSCharacterSet *letters = NSCharacterSet.alphanumericCharacterSet, *unspaced = unspacedScript();
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length)
                             options:NSStringEnumerationByComposedCharacterSequences
                          usingBlock:^(NSString *piece, NSRange a, NSRange b, BOOL *stop) {
        if ([unspaced characterIsMember:[piece characterAtIndex:0]]) count += kSyllableLetters;
        else if ([letters characterIsMember:[piece characterAtIndex:0]]) count++;
    }];
    return count;
}

static void appendPiece(NSMutableArray<SGKaraokeWord *> *pieces, NSString *text) {
    if (!text.length) return;
    SGKaraokeWord *word = [SGKaraokeWord new];
    word.text = text;
    [pieces addObject:word];
}

// A token cut at the start of every word the system finds in it, so the pieces still make up the
// whole token: whatever comes between two words stays with the first, whatever comes before the
// first word with it.
static void appendWords(NSMutableArray<SGKaraokeWord *> *pieces, NSString *token) {
    NSMutableArray<NSNumber *> *cuts = [NSMutableArray arrayWithObject:@0];
    __block BOOL first = YES;
    [token enumerateSubstringsInRange:NSMakeRange(0, token.length)
                              options:NSStringEnumerationByWords | NSStringEnumerationSubstringNotRequired
                           usingBlock:^(NSString *word, NSRange range, NSRange enclosing, BOOL *stop) {
        if (!first && range.location > cuts.lastObject.unsignedIntegerValue) [cuts addObject:@(range.location)];
        first = NO;
    }];
    [cuts addObject:@(token.length)];
    for (NSUInteger i = 0; i + 1 < cuts.count; i++) {
        NSUInteger from = cuts[i].unsignedIntegerValue;
        appendPiece(pieces, [token substringWithRange:NSMakeRange(from, cuts[i + 1].unsignedIntegerValue - from)]);
    }
}

// The line split into what the sweep lights one at a time: words where the script spaces them, a
// syllable at a time where it does not, so a Japanese line sweeps instead of lighting up whole, and
// the dictionary's words in Thai and its neighbors, so a long line wraps between them.
// Everything a token holds past its first piece is joined to the one before it.
static NSArray<SGKaraokeWord *> *piecesOf(NSString *line) {
    NSMutableArray<SGKaraokeWord *> *pieces = [NSMutableArray array];
    for (NSString *token in [line componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        if (!token.length) continue;
        NSUInteger first = pieces.count;
        if (!SGKaraokeUnspacedScript(token)) {
            if (dictionaryScript(token)) appendWords(pieces, token);
            else appendPiece(pieces, token);
        } else {
            // Latin letters or digits caught between two syllables stay together as one piece.
            NSMutableString *run = [NSMutableString string];
            NSCharacterSet *unspaced = unspacedScript();
            [token enumerateSubstringsInRange:NSMakeRange(0, token.length)
                                      options:NSStringEnumerationByComposedCharacterSequences
                                   usingBlock:^(NSString *piece, NSRange a, NSRange b, BOOL *stop) {
                if (![unspaced characterIsMember:[piece characterAtIndex:0]]) {
                    [run appendString:piece];
                    return;
                }
                appendPiece(pieces, [run copy]);
                [run setString:@""];
                appendPiece(pieces, piece);
            }];
            appendPiece(pieces, [run copy]);
        }
        for (NSUInteger i = first + 1; i < pieces.count; i++) pieces[i].joined = YES;
    }
    return pieces;
}

BOOL SGKaraokeIsBreak(NSString *text) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return trimmed.length == 0 || [trimmed isEqualToString:@"♪"];
}

// gap is the time to the next line, 0 for the last one.
static SGKaraokeLine *timedLine(NSString *text, NSInteger start, NSInteger gap) {
    if (text.length > kMaxTimedRowUnits) return nil;
    NSArray<SGKaraokeWord *> *words = piecesOf(text);
    NSUInteger weight = 0, letters = 0;
    for (SGKaraokeWord *word in words) {
        NSUInteger count = lettersIn(word.text);
        letters += count;
        weight += count + kWordWeight;
    }
    NSInteger estimate = kLineBaseMs + (NSInteger)letters * kMsPerLetter;
    NSInteger sung = estimate;
    if (gap > 0) {
        sung = MAX((NSInteger)(gap * kMinGapShare), estimate);
        sung = MIN(sung, (NSInteger)(estimate * kMaxStretch));
        sung = MIN(sung, gap);
    }

    double at = start;
    for (SGKaraokeWord *word in words) {
        word.start = (NSInteger)at;
        at += weight ? (double)sung * (lettersIn(word.text) + kWordWeight) / weight : 0;
        word.end = (NSInteger)at;
    }
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = words;
    line.start = start;
    line.end = start + sung;
    line.timing = SGKaraokeTimingLine;
    return line;
}

// Only an isolated clock bracketed by two usable neighbours can borrow their gap.
static BOOL repairStarts(NSMutableArray<NSNumber *> *starts, NSInteger limit) {
    NSUInteger repaired = 0;
    for (NSUInteger i = 0; i < starts.count; i++) {
        NSInteger at = starts[i].integerValue;
        BOOL inside = i && i + 1 < starts.count;
        NSInteger before = inside ? starts[i - 1].integerValue : -1;
        NSInteger after = inside ? starts[i + 1].integerValue : -1;
        BOOL bracket = before >= 0 && before < limit && after <= limit && after > before + 1;
        BOOL inverted = bracket && (at < before || at > after) &&
            (i < 2 || starts[i - 2].integerValue < before) &&
            (i + 2 >= starts.count || starts[i + 2].integerValue > after);
        if (at >= 0 && at <= limit && !inverted) continue;
        if (!bracket || ++repaired * 3 > starts.count) return NO;
        starts[i] = @(before + (after - before) / 2);
    }
    return YES;
}

BOOL SGKaraokeRepairClocks(NSArray<SGKaraokeLine *> *lines, NSInteger limitMs) {
    NSMutableArray *starts = [NSMutableArray arrayWithCapacity:lines.count];
    for (SGKaraokeLine *line in lines) [starts addObject:@(line.start)];
    if (!repairStarts(starts, limitMs)) return NO;
    NSUInteger badLines = 0;
    for (NSUInteger i = 0; i < lines.count; i++) {
        SGKaraokeLine *line = lines[i];
        if (line.timing == SGKaraokeTimingNone) continue;
        NSInteger stop = i + 1 < starts.count ? [starts[i + 1] integerValue] : limitMs;
        NSInteger start = [starts[i] integerValue];
        BOOL moved = start != line.start;
        BOOL stretched = line.end > stop && stop > start && line.end - stop > SGKaraokeBreakMs &&
            !line.voice.length;
        if (start >= limitMs) return NO;
        if (moved || stretched || line.end > limitMs || line.end < start) {
            if (++badLines * 3 > lines.count || stop <= start) return NO;
            line.start = start;
            if (line.end > stop || line.end <= start || stretched) line.end = stop;
            if (line.timing == SGKaraokeTimingLine) {
                SGKaraokeLine *estimate = timedLine(SGKaraokeLineText(line), start, line.end - start);
                if (!estimate) return NO;
                line.words = estimate.words;
            }
        }
        if (line.timing != SGKaraokeTimingWords) continue;
        NSUInteger badWords = 0;
        for (NSUInteger j = 0; j < line.words.count; j++) {
            SGKaraokeWord *word = line.words[j];
            NSInteger before = j ? line.words[j - 1].end : line.start;
            SGKaraokeWord *next = j + 1 < line.words.count ? line.words[j + 1] : nil;
            NSInteger after = next ? next.start : line.end;
            BOOL overlap = next && after > word.start && after < word.end && next.end > after && next.end <= line.end;
            if (word.start >= before && word.end > word.start && word.end <= line.end && !overlap) continue;
            if (after <= before || after > line.end) return NO;
            // Two independently usable beats can share a short release without either clock being lost.
            static const NSInteger maxReleaseOverlapMs = 100;
            BOOL release = overlap && word.start >= before && word.end - after <= maxReleaseOverlapMs &&
                word.end - after < MIN(after - word.start, next.end - word.end);
            if (++badWords * 3 > line.words.count && !(badWords == 1 && release) &&
                !(line.words.count == 1 && (stretched || moved || line.end == limitMs))) return NO;
            if (word.start < before || word.start >= after) word.start = before;
            if (word.end <= word.start || word.end > after) word.end = after;
        }
    }
    return YES;
}

NSArray<SGKaraokeLine *> *SGKaraokeEstimatedLines(NSArray<NSNumber *> *starts, NSArray<NSString *> *texts) {
    // A line listed out of time order is given the gap to the line sung after it, not the one listed after
    // it. The lines stay in the order they were listed: a source pairs them up with its own by position, and
    // the lines are put in time order where they are kept (SGKaraokeInTimeOrder).
    NSUInteger count = MIN(texts.count, starts.count);
    // Count every occurrence, including shared text from a multi-stamp LRC row, before splitting any.
    NSUInteger remaining = kMaxTimedSheetUnits;
    for (NSUInteger i = 0; i < count; i++) {
        NSUInteger units = texts[i].length;
        if (units > remaining || units > kMaxTimedRowUnits) return nil;
        remaining -= units;
    }
    NSMutableArray<SGKaraokeLine *> *lines = [NSMutableArray array];
    NSMutableArray *clocks = [[starts subarrayWithRange:NSMakeRange(0, count)] mutableCopy];
    if (!repairStarts(clocks, SGKaraokeMaxTimeMs)) return nil;
    starts = clocks;
    NSArray<NSNumber *> *ordered = [starts sortedArrayUsingSelector:@selector(compare:)];
    NSMutableDictionary<NSNumber *, NSNumber *> *gaps = [NSMutableDictionary dictionary];
    NSNumber *next = nil;
    for (NSNumber *value in ordered.reverseObjectEnumerator) {
        NSNumber *start = @(value.integerValue);
        if (gaps[start]) continue;
        gaps[start] = next ? @(next.integerValue - start.integerValue) : @0;
        next = start;
    }
    for (NSUInteger i = 0; i < count; i++) {
        if (SGKaraokeIsBreak(texts[i])) continue;
        NSInteger start = starts[i].integerValue, gap = gaps[@(start)].integerValue;
        [lines addObject:timedLine(texts[i], start, gap)];
    }
    return lines.count ? lines : nil;
}

NSArray<SGKaraokeLine *> *SGKaraokeStaticLines(NSArray<NSString *> *texts) {
    NSMutableArray<SGKaraokeLine *> *lines = [NSMutableArray array];
    for (NSString *text in texts) {
        if (![text isKindOfClass:NSString.class] || SGKaraokeIsBreak(text)) continue;
        NSArray<SGKaraokeWord *> *words = piecesOf(text);
        if (!words.count) continue;
        SGKaraokeLine *line = [SGKaraokeLine new];
        line.words = words;
        line.timing = SGKaraokeTimingNone;
        [lines addObject:line];
    }
    return lines.count ? lines : nil;
}

static NSArray<SGKaraokeWord *> *untimedWords(NSArray<SGKaraokeWord *> *words) {
    if (!words) return nil;
    NSMutableArray *plain = [NSMutableArray arrayWithCapacity:words.count];
    for (SGKaraokeWord *word in words) {
        SGKaraokeWord *copy = [SGKaraokeWord new];
        copy.text = word.text;
        copy.joined = word.joined;
        [plain addObject:copy];
    }
    return plain;
}

static SGKaraokeLine *untimedLine(SGKaraokeLine *line) {
    if (!line) return nil;
    SGKaraokeLine *plain = [line copy];
    plain.start = plain.end = 0;
    plain.timing = SGKaraokeTimingNone;
    plain.words = untimedWords(line.words);
    plain.sourceWords = line.sourceWords == line.words ? plain.words : untimedWords(line.sourceWords);
    plain.filledWords = line.filledWords == line.words ? plain.words : untimedWords(line.filledWords);
    plain.backing = untimedLine(line.backing);
    plain.pronunciation = untimedLine(line.pronunciation);
    return plain;
}

NSArray<SGKaraokeLine *> *SGKaraokeLinesUntimed(NSArray<SGKaraokeLine *> *lines) {
    NSMutableArray *plain = [NSMutableArray arrayWithCapacity:lines.count];
    for (SGKaraokeLine *line in lines) {
        if (!SGKaraokeIsBreak(SGKaraokeLineText(line))) [plain addObject:untimedLine(line)];
    }
    return plain.count ? [plain copy] : nil;
}

SGKaraokeTiming SGKaraokeLinesTiming(NSArray<SGKaraokeLine *> *lines) {
    SGKaraokeTiming finest = SGKaraokeTimingNone;
    for (SGKaraokeLine *line in lines) finest = MIN(finest, line.timing);
    return finest;
}

SGKaraokeTiming SGKaraokePublishedTiming(NSArray<SGKaraokeLine *> *lines) {
    if (!lines.count) return SGKaraokeTimingNone;
    static char key;
    NSNumber *cached = objc_getAssociatedObject(lines, &key);
    if (!cached) {
        cached = @(SGKaraokeLinesTiming(lines));
        objc_setAssociatedObject(lines, &key, cached, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return cached.integerValue;
}

NSInteger SGKaraokePublishedLead(NSArray<SGKaraokeLine *> *lines, NSInteger position, NSInteger *msToChange) {
    static NSArray *source;
    static NSInteger from, until, index;
    if (!lines.count) { *msToChange = -1; return -1; }
    if (lines != source || position < from || position >= until) {
        source = lines;
        from = position;
        index = SGKaraokeLeadLine(lines, position);
        NSInteger ms = SGKaraokeMsToChange(lines, position, -1);
        until = ms > 0 ? position + ms : NSIntegerMax;
    }
    *msToChange = until == NSIntegerMax ? -1 : until - position;
    return index;
}

NSString *SGKaraokeTimingName(NSArray<SGKaraokeLine *> *lines) {
    switch (SGKaraokeLinesTiming(lines)) {
        case SGKaraokeTimingWords: return @"word timed";
        case SGKaraokeTimingLine: return @"line timed";
        default: return @"untimed";
    }
}

// Some sources list a line out of its place in time: a chorus written once with its repeats after it,
// or one voice's lines listed after the other's. Everything that reads lines takes them in time order.
NSArray<SGKaraokeLine *> *SGKaraokeInTimeOrder(NSArray<SGKaraokeLine *> *lines) {
    for (NSUInteger i = 1; i < lines.count; i++) {
        if (lines[i].start >= lines[i - 1].start) continue;
        return [lines sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(SGKaraokeLine *a, SGKaraokeLine *b) {
            return a.start < b.start ? NSOrderedAscending : a.start > b.start ? NSOrderedDescending : NSOrderedSame;
        }];
    }
    return lines;
}

#pragma mark - Spotify's own bodies

// Lyrics { 1 data: { 1 time_synchronized, 2 repeated line: { 1 offset_ms, 2 content } }, 2 colors }
// Not time_synchronized, the lines are plain text and their offsets all 0. The flag alone is not
// trusted: Spotify's page body has come without it for lines its JSON calls LINE_SYNCED, so any
// offset past 0 counts as timed too.
static NSArray<SGKaraokeLine *> *fromProtobuf(NSData *body) {
    SGPBField *data = SGPBFirst(SGPBParse(body), 1);
    if (data.wire != 2) return nil;
    NSArray<SGPBField *> *fields = SGPBParse(data.payload);
    BOOL synced = SGPBFirst(fields, 1).varint != 0;
    NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (SGPBField *field in fields) {
        if (field.number != 2 || field.wire != 2) continue;
        NSArray<SGPBField *> *line = SGPBParse(field.payload);
        int32_t start = (int32_t)SGPBFirst(line, 1).varint;
        if (start > 0) synced = YES;
        [starts addObject:@(start)];
        [texts addObject:SGPBText(SGPBFirst(line, 2)) ?: @""];
    }
    return synced ? SGKaraokeEstimatedLines(starts, texts) : SGKaraokeStaticLines(texts);
}

// Spotify's decimal millisecond strings (and integral JSON numbers), never coerced.
static BOOL jsonTime(id value, NSInteger *ms) {
    double number;
    if ([value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()) {
        number = [value doubleValue];
    } else if ([value isKindOfClass:NSString.class] && [value length] && [value length] <= 8) {
        NSCharacterSet *digits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"];
        if ([value rangeOfCharacterFromSet:digits.invertedSet].location != NSNotFound) return NO;
        number = [value doubleValue];
    } else return NO;
    if (!isfinite(number) || number < 0 || number > SGKaraokeMaxTimeMs || floor(number) != number) return NO;
    *ms = (NSInteger)number;
    return YES;
}

// Shilog62's color-lyrics port identifies numChars as UTF-16 units, excluding the
// whitespace between slices. Do not guess a different unit from a mismatching row.
// Incomplete clocks or composed-glyph boundaries use line timing; malformed data
// is rejected instead of silently becoming an estimate.
static BOOL spotifySyllableLine(NSDictionary *row, NSInteger *lineStart, SGKaraokeLine **timed) {
    NSString *text = row[@"words"];
    if (text.length > kMaxTimedRowUnits) return NO;
    id raw = row[@"syllables"];
    if (raw && ![raw isKindOfClass:NSArray.class]) return NO;
    NSArray *syllables = raw;
    id startValue = row[@"startTimeMs"];
    if (!startValue && [syllables.firstObject isKindOfClass:NSDictionary.class])
        startValue = syllables.firstObject[@"startTimeMs"];
    if (!jsonTime(startValue, lineStart)) return NO;
    NSInteger lineEnd = 0;
    if (row[@"endTimeMs"] && !jsonTime(row[@"endTimeMs"], &lineEnd)) return NO;
    // Spotify uses a zero line end for an unspecified end, including timed rows.
    if (lineEnd && lineEnd < *lineStart) return NO;
    if (lineEnd && !SGKaraokeIsBreak(text)) {
        SGKaraokeLine *line = timedLine(text, *lineStart, lineEnd - *lineStart);
        line.end = lineEnd;
        // The estimator treats a zero gap as unknown, not a supplied empty interval.
        if (lineEnd == *lineStart)
            for (SGKaraokeWord *word in line.words) word.start = word.end = *lineStart;
        *timed = line;
    }
    if (!syllables.count) return YES;

    NSCharacterSet *whitespace = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSMutableArray<SGKaraokePiece *> *pieces = [NSMutableArray arrayWithCapacity:syllables.count];
    NSUInteger offset = 0;
    NSInteger previousStart = *lineStart, lastEnd = *lineStart;
    BOOL precise = YES;
    for (id value in syllables) {
        if (![value isKindOfClass:NSDictionary.class]) return NO;
        NSDictionary *syllable = value;
        NSInteger count, start = 0, end = 0;
        if (!jsonTime(syllable[@"numChars"], &count) || count == 0) return NO;
        BOOL hasStart = syllable[@"startTimeMs"] != nil, hasEnd = syllable[@"endTimeMs"] != nil;
        if (hasStart) {
            if (!jsonTime(syllable[@"startTimeMs"], &start) || start < previousStart ||
                (lineEnd && start > lineEnd)) return NO;
            previousStart = start;
        }
        if (hasEnd) {
            if (!jsonTime(syllable[@"endTimeMs"], &end) || end < previousStart ||
                (lineEnd && end > lineEnd)) return NO;
            lastEnd = MAX(lastEnd, end);
        }
        if (!hasStart || !hasEnd || end == start) precise = NO;

        BOOL spaceBefore = NO;
        while (offset < text.length && [whitespace characterIsMember:[text characterAtIndex:offset]]) {
            offset++;
            spaceBefore = YES;
        }
        if ((NSUInteger)count > text.length - offset) return NO;
        NSRange range = NSMakeRange(offset, (NSUInteger)count);
        NSUInteger after = NSMaxRange(range);
        if (after < text.length && CFStringIsSurrogateHighCharacter([text characterAtIndex:after - 1]) &&
            CFStringIsSurrogateLowCharacter([text characterAtIndex:after])) return NO;
        if (!NSEqualRanges(range, [text rangeOfComposedCharacterSequencesForRange:range])) precise = NO;
        SGKaraokePiece *piece = [SGKaraokePiece new];
        piece.text = [text substringWithRange:range];
        piece.start = start;
        piece.end = end;
        piece.spaceBefore = spaceBefore;
        piece.spaceAfter = after < text.length && [whitespace characterIsMember:[text characterAtIndex:after]];
        [pieces addObject:piece];
        offset = after;
    }
    while (offset < text.length && [whitespace characterIsMember:[text characterAtIndex:offset]]) offset++;
    if (offset != text.length) return NO;
    if (precise) {
        SGKaraokeLine *line = SGKaraokePieceLine(pieces, *lineStart, lineEnd ?: lastEnd);
        // The model normalizes whitespace. If that would change the supplied text,
        // retain the existing line estimator rather than publish sliced word timing.
        if ([SGKaraokeLineText(line) isEqualToString:SGKaraokeOrdinaryKanji(text)]) *timed = line;
    }
    return YES;
}

static NSArray<SGKaraokeLine *> *fromJSON(NSData *body) {
    NSDictionary *root = [NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
    NSDictionary *lyrics = [root isKindOfClass:NSDictionary.class] ? root[@"lyrics"] : nil;
    if (![lyrics isKindOfClass:NSDictionary.class]) return nil;
    BOOL synced = [lyrics[@"syncType"] isEqual:@"LINE_SYNCED"];
    BOOL syllableSynced = [lyrics[@"syncType"] isEqual:@"SYLLABLE_SYNCED"];
    if (!synced && !syllableSynced && ![lyrics[@"syncType"] isEqual:@"UNSYNCED"]) return nil;
    if (![lyrics[@"lines"] isKindOfClass:NSArray.class]) return nil;
    NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    NSMutableArray *timed = syllableSynced ? [NSMutableArray array] : nil;
    for (NSDictionary *line in lyrics[@"lines"]) {
        if (![line isKindOfClass:NSDictionary.class]) {
            if (syllableSynced) return nil;
            continue;
        }
        id words = line[@"words"];
        NSInteger start = 0;
        if (syllableSynced) {
            SGKaraokeLine *precise = nil;
            if (![words isKindOfClass:NSString.class] || !spotifySyllableLine(line, &start, &precise)) return nil;
            if (!SGKaraokeIsBreak(words)) [timed addObject:precise ?: NSNull.null];
        } else if (synced && !jsonTime(line[@"startTimeMs"], &start)) return nil;
        [starts addObject:@(start)];
        [texts addObject:[words isKindOfClass:NSString.class] ? words : @""];
    }
    if (!synced && !syllableSynced) return SGKaraokeStaticLines(texts);
    NSArray<SGKaraokeLine *> *estimated = SGKaraokeEstimatedLines(starts, texts);
    if (!syllableSynced || !estimated.count) return estimated;
    for (NSUInteger i = 0; i < timed.count; i++)
        if (timed[i] == NSNull.null) timed[i] = estimated[i];
    return timed.count ? timed : nil;
}

NSArray<SGKaraokeLine *> *SGKaraokeLinesFromBody(NSData *body) {
    if (!body.length) return nil;
    return ((const uint8_t *)body.bytes)[0] == '{' ? fromJSON(body) : fromProtobuf(body);
}
