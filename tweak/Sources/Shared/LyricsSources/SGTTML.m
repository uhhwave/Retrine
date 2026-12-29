// TTML, the shape Apple Music writes its lyrics in and the one BiniLyrics, AMLL and Unison serve.
//
// <p begin="0:13.148" end="0:15.705" ttm:agent="v1">
//   <span begin="0:13.148" end="0:13.385">You</span> <span …>called</span>
//   <span ttm:role="x-bg"><span begin="0:15.083" end="0:15.401">(Aye,</span> …</span>
// </p>
//
// Two things here exist in no other source the mod reads. ttm:agent names the voice, which is how a
// duet ends up on two sides of the page; a span with the x-bg role holds the backing vocals sung
// under the line. The third is quieter but matters more: the spans of a Japanese or Chinese line sit
// flush against each other with no whitespace between them, and that is the only way to tell that a
// syllable continues a word rather than starting one.
//
// The head can carry the lines again in two more ways, each keyed to its line by the itunes:key of
// the <p> (lrc:key in lrc.red's copies): Apple's translations, as text, and its pronunciations (transliterations), spelled in the
// Latin alphabet and timed by spans that start with the words of the line they spell out.
//
// <iTunesMetadata><translations><translation xml:lang="en-US"><text for="L1">I'm so drunk …
// <transliterations><transliteration xml:lang="ja-Latn"><text for="L1"><span begin=…>zenbu</span> …
#import <stdlib.h>
#import <xlocale.h>
#import "LyricsSources.h"

static NSString *translationLanguage(NSArray<NSString *> *languages, BOOL any);

// A begin or end: seconds ("1.241"), minutes ("0:01.241"), hours ("1:02:03.456"), or a clock value
// with a unit after it ("1.5s", "500ms"). Negative on a value that is none of these.
static NSInteger msOfClock(NSString *clock) {
    NSString *text = [clock stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return -1;
    char written[65];
    if (![text getCString:written maxLength:sizeof written encoding:NSASCIIStringEncoding]) return -1;
    size_t length = strlen(written);
    double scale = 1000, total = 0;
    if (length > 1 && !strcmp(written + length - 2, "ms")) {
        scale = 1;
        written[length - 2] = 0;
    } else if (written[length - 1] == 's') {
        written[length - 1] = 0;
    }
    int parts = 0;
    for (char *part = written;; part++) {
        size_t digits = strspn(part, "0123456789.");
        char after = part[digits];
        if (!digits || (after && after != ':') || ++parts > 3) return -1;
        char *end = NULL;
        double component = strtod_l(part, &end, NULL);
        if (end != part + digits || !isfinite(component) || component < 0) return -1;
        total = total * 60 + component;
        part += digits;
        if (!after) break;
    }
    double ms = total * (parts > 1 ? 1000 : scale);
    return isfinite(ms) && ms >= 0 && ms <= SGKaraokeMaxTimeMs ? (NSInteger)llround(ms) : -1;
}

// The words of one container: a <p>, or the x-bg span inside it.
@interface SGTTMLContainer : NSObject
@property (nonatomic, strong) NSMutableArray<SGKaraokeWord *> *words;
@property (nonatomic, strong) NSMutableString *untimed;
@property (nonatomic, strong) NSMutableString *word;
@property (nonatomic) NSInteger wordStart, wordEnd;
@property (nonatomic) NSUInteger wordDepth;
@property (nonatomic, copy) NSString *translation, *language, *roman;
@property (nonatomic) BOOL spaced;   // whitespace has gone by, so the next word is not joined
@property (nonatomic) NSInteger begins, ends;
@end

@implementation SGTTMLContainer
- (void)applyAnnotations:(SGKaraokeLine *)line {
    if (!line) return;
    if (_translation.length && ![SGLyricsBareText(_translation) isEqual:SGLyricsBareText(SGKaraokeLineText(line))]) {
        line.translation = _translation;
        line.translationLanguage = _language;
    }
    if (_roman.length) line.pronunciation = SGLyricsPronunciation(nil, _roman, line);
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _words = [NSMutableArray array];
    _untimed = [NSMutableString string];
    _spaced = YES;
    _begins = _ends = -1;
    return self;
}

- (void)flushUntil:(NSInteger)end {
    if (!_untimed.length || !_words.count) return;
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    BOOL attached = !_spaced && ![space characterIsMember:[_untimed characterAtIndex:0]];
    NSMutableArray *pieces = [[_untimed componentsSeparatedByCharactersInSet:space] mutableCopy];
    [pieces removeObject:@""];
    SGKaraokeWord *last = _words.lastObject;
    if (attached && pieces.count) {
        last.text = [last.text stringByAppendingString:pieces.firstObject];
        [pieces removeObjectAtIndex:0];
    }
    NSInteger room = end - last.end, count = pieces.count;
    for (NSInteger i = 0; i < count; i++) {
        if (room < count) {
            last.text = [last.text stringByAppendingFormat:@" %@", pieces[i]];
            continue;
        }
        SGKaraokeWord *word = [SGKaraokeWord new];
        word.text = pieces[i];
        word.start = last.end + room * i / count;
        word.end = last.end + room * (i + 1) / count;
        [_words addObject:word];
    }
    _spaced = [space characterIsMember:[_untimed characterAtIndex:_untimed.length - 1]];
    [_untimed setString:@""];
}
@end

// A translation's or a pronunciation's text for one line, as read from the head.
@interface SGTTMLText : NSObject
@property (nonatomic, copy) NSArray<SGKaraokeWord *> *words, *backingWords;   // the timed spans
@property (nonatomic, copy) NSString *plain;                                  // every character
@property (nonatomic) BOOL backingOnly;
@end

@implementation SGTTMLText
@end

// What a <text> of the head is: a line again, in another language or spelled out.
typedef NS_ENUM(NSInteger, SGTTMLPart) {
    SGTTMLPartNone,
    SGTTMLPartTranslation,
    SGTTMLPartPronunciation,
};

@interface SGTTMLReader : NSObject <NSXMLParserDelegate>
@property (nonatomic) BOOL exhausted;
@property (nonatomic, strong) NSMutableSet<NSString *> *groups;
@property (nonatomic, strong) NSMutableArray<SGKaraokeLine *> *lines;
@property (nonatomic, strong) NSMutableArray *keys;   // each line's itunes:key, NSNull where it has none
// By language, in the order the document lists them, then by the key of the line.
@property (nonatomic, strong) NSMutableArray<NSString *> *translationLanguages, *pronunciationLanguages;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, SGTTMLText *> *> *translations, *pronunciations;
@property (nonatomic) BOOL translated;   // a translation, in the head or in a line, in any language
@property (nonatomic) BOOL anyTranslation;   // take one in any language, with "Any" on the Lyrics page
@property (nonatomic) BOOL unnamed;   // a translation taken names no language
@end

@implementation SGTTMLReader {
    NSMutableArray<SGTTMLContainer *> *_stack;   // the <p>, then its x-bg span while one is open
    SGTTMLContainer *_backing;                   // the x-bg container of the line being read
    NSInteger _lineStart, _lineEnd;
    NSString *_voice;
    NSString *_key;                              // the <p>'s itunes:key, or the <text>'s for
    SGTTMLPart _part, _reading;                  // the head's list open, and what the <text> read belongs to
    NSString *_language;                         // the xml:lang of that list
    NSMutableString *_plain;                     // every character of the line, for a line-timed <p>
    NSMutableString *_annotation;
    NSString *_annotationLanguage;
    BOOL _isTranslation;
    NSUInteger _bgDepth, _annotationDepth, _elementDepth, _elements;
    BOOL _byModel, _untimed;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _lines = [NSMutableArray array];
    _groups = [NSMutableSet set];
    _keys = [NSMutableArray array];
    _stack = [NSMutableArray array];
    _translationLanguages = [NSMutableArray array];
    _pronunciationLanguages = [NSMutableArray array];
    _translations = [NSMutableDictionary dictionary];
    _pronunciations = [NSMutableDictionary dictionary];
    return self;
}

// A <p>, or a <text> of the head, starts: both are read into the same containers.
- (void)openLine {
    [_stack removeAllObjects];
    [_stack addObject:[SGTTMLContainer new]];
    _backing = nil;
    _bgDepth = 0;
    _plain = [NSMutableString string];
}

- (SGTTMLContainer *)top {
    return _stack.lastObject;
}

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element namespaceURI:(NSString *)uri
 qualifiedName:(NSString *)qualified attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    if (++_elementDepth > 64 || ++_elements > 65536) {
        self.exhausted = YES;
        [parser abortParsing];
        return;
    }
    if (_annotationDepth) return;
    if (_elementDepth == 1 && [element isEqualToString:@"tt"]) {
        _untimed = [attributes[@"lrc:timing"] isEqual:@"None"];
        for (NSString *name in attributes) {
            if (([name isEqualToString:@"byModel"] || [name hasSuffix:@":byModel"]) &&
                [attributes[name] isEqualToString:@"true"]) _byModel = YES;
        }
    }
    if ([element isEqual:@"ttm:agent"] || [element isEqual:@"agent"]) {
        NSString *identifier = attributes[@"xml:id"] ?: attributes[@"id"];
        if (identifier.length && [attributes[@"type"].lowercaseString isEqual:@"group"]) [_groups addObject:identifier];
    }
    if ([element isEqualToString:@"p"]) {
        [self openLine];
        _reading = SGTTMLPartNone;
        _lineStart = msOfClock(attributes[@"begin"]);
        _lineEnd = msOfClock(attributes[@"end"]);
        _voice = attributes[@"ttm:agent"] ?: attributes[@"agent"];
        _key = attributes[@"itunes:key"] ?: attributes[@"lrc:key"] ?: attributes[@"key"];
        return;
    }
    BOOL translation = [element isEqualToString:@"translation"];
    if (translation || [element isEqualToString:@"transliteration"]) {
        _part = translation ? SGTTMLPartTranslation : SGTTMLPartPronunciation;
        _language = attributes[@"xml:lang"] ?: attributes[@"lang"] ?: @"";
        return;
    }
    if ([element isEqualToString:@"text"] && _part != SGTTMLPartNone && attributes[@"for"].length) {
        [self openLine];
        _reading = _part;
        _key = attributes[@"for"];
        return;
    }
    if (![element isEqualToString:@"span"] || !_stack.count) return;
    NSString *role = attributes[@"ttm:role"] ?: attributes[@"role"];
    if ([role isEqual:@"x-translation"] || [role isEqual:@"x-roman"]) {
        _annotationDepth = _elementDepth;
        _isTranslation = [role isEqual:@"x-translation"];
        _annotationLanguage = attributes[@"xml:lang"] ?: attributes[@"lang"];
        if (_reading == SGTTMLPartNone && !self.top.word) _annotation = NSMutableString.string;
        return;
    }
    if ([role isEqualToString:@"x-bg"] && !_bgDepth) {
        if (!_backing) {
            _backing = [SGTTMLContainer new];
            _backing.begins = msOfClock(attributes[@"begin"]);
        }
        _backing.ends = msOfClock(attributes[@"end"]);
        [_stack addObject:_backing];
        _bgDepth = _elementDepth;
        return;
    }
    // Ordinary nested spans belong to the word around them.
    SGTTMLContainer *into = self.top;
    if (into.word) return;
    NSInteger start = msOfClock(attributes[@"begin"]), end = msOfClock(attributes[@"end"]);
    if (start < 0 && !attributes[@"begin"]) return;
    into.word = [NSMutableString string];
    into.wordStart = start;
    into.wordEnd = attributes[@"end"] ? end : start;
    into.wordDepth = _elementDepth;
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)characters {
    if (!_stack.count) return;
    if (characters.length > 16384 - (_annotationDepth ? _annotation : _plain).length) {
        self.exhausted = YES;
        [parser abortParsing];
        return;
    }
    if (_annotationDepth) {
        [_annotation appendString:characters];
        return;
    }
    [_plain appendString:characters];
    SGTTMLContainer *into = self.top;
    [(into.word ?: into.untimed) appendString:characters];
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)element namespaceURI:(NSString *)uri
 qualifiedName:(NSString *)qualified {
    _elementDepth--;
    if (_annotationDepth) {
        if (_elementDepth < _annotationDepth) {
            NSString *text = [_annotation stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (text.length && _isTranslation) {
                self.translated = YES;
                BOOL allowed = _annotationLanguage.length
                    ? translationLanguage(@[_annotationLanguage], _anyTranslation) != nil
                    : !SGLyricsTranslationLanguage();
                if (!self.top.translation && allowed) {
                    if (!_annotationLanguage.length) self.unnamed = YES;
                    self.top.translation = text;
                    self.top.language = _annotationLanguage;
                }
            } else if (text.length && !self.top.roman) self.top.roman = text;
            _annotationDepth = 0;
            _annotation = nil;
        }
        return;
    }
    if ([element isEqualToString:@"p"]) {
        [self finishLine];
        [_stack removeAllObjects];
        return;
    }
    if ([element isEqualToString:@"text"] && _reading != SGTTMLPartNone) {
        [self finishText];
        [_stack removeAllObjects];
        _reading = SGTTMLPartNone;
        return;
    }
    if ([element isEqualToString:@"translation"] || [element isEqualToString:@"transliteration"]) {
        _part = SGTTMLPartNone;
        return;
    }
    if (![element isEqualToString:@"span"] || !_stack.count) return;
    SGTTMLContainer *into = self.top;
    if (into.word && _elementDepth < into.wordDepth) {
        NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
        NSMutableString *content = into.word;
        [into flushUntil:into.wordStart];
        if (into.untimed.length && [content stringByTrimmingCharactersInSet:space].length) {
            [content insertString:into.untimed atIndex:0];
            [into.untimed setString:@""];
        }
        NSString *text = [content stringByTrimmingCharactersInSet:space];
        if (content.length && [space characterIsMember:[content characterAtIndex:0]]) into.spaced = YES;
        if (text.length) {
            SGKaraokeWord *word = [SGKaraokeWord new];
            word.text = text;
            word.start = into.wordStart;
            word.end = into.wordEnd;
            word.joined = into.words.count > 0 && !into.spaced;
            [into.words addObject:word];
            into.spaced = [space characterIsMember:[content characterAtIndex:content.length - 1]];
        }
        into.word = nil;
    }
    if (_elementDepth < _bgDepth) {
        [_stack removeLastObject];
        _bgDepth = 0;
    }
}

- (SGKaraokeLine *)lineFrom:(NSArray<SGKaraokeWord *> *)words {
    if (!words.count) return nil;
    for (NSUInteger i = 1; i < words.count; i++)
        if (words[i].joined && words[i].start - words[i - 1].end >= SGLyricsPageBreakMs &&
            SGKaraokeNeedsSpace(words[i - 1].text, words[i].text)) words[i].joined = NO;
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = words;
    line.start = words.firstObject.start;
    line.end = MAX(words.lastObject.end, line.start);
    return line;
}

- (void)finishLine {
    SGTTMLContainer *main = _stack.firstObject;
    [main flushUntil:_lineEnd];
    [_backing flushUntil:_backing.ends >= 0 ? _backing.ends : _lineEnd];
    if (_backing && !main.words.count && [main.untimed rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet].location == NSNotFound) {
        main = _backing;
        _backing = nil;
    }
    SGKaraokeLine *line = [self lineFrom:main.words];
    // A document timed only by the line has no spans: its words are estimated, as Spotify's are.
    if (!line) {
        NSString *text = [main.untimed stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!text.length) return;
        if (_lineStart < 0) {
            if (!_untimed) return;
            line = SGKaraokeStaticLines(@[text]).firstObject;
        } else {
            NSInteger end = MAX(_lineEnd, _lineStart);
            line = [SGKaraokeEstimatedLines(@[@(_lineStart), @(end)], @[text, @""]) firstObject];
        }
        if (!line) return;
    }
    if (_lineStart >= 0) line.start = _lineStart;
    if (_lineEnd > line.start) line.end = _lineEnd;
    line.voice = _voice;
    line.backing = [self lineFrom:_backing.words];
    NSString *backingText = [_backing.untimed stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (backingText.length) {
        NSInteger start = _backing.begins >= 0 ? _backing.begins : line.start;
        NSInteger end = _backing.ends >= 0 ? _backing.ends : line.end;
        line.backing = SGKaraokeEstimatedLines(@[@(start), @(MAX(start, end))], @[backingText, @""]).firstObject;
    }
    if (_byModel && !_backing) {
        NSMutableIndexSet *backingIndexes = [NSMutableIndexSet indexSet];
        NSUInteger opened = NSNotFound;
        for (NSUInteger i = 0; i < line.words.count; i++) {
            NSString *text = line.words[i].text;
            if (opened == NSNotFound && [text hasPrefix:@"("]) opened = i;
            if (opened != NSNotFound && [text containsString:@")"]) {
                [backingIndexes addIndexesInRange:NSMakeRange(opened, i - opened + 1)];
                opened = NSNotFound;
            }
        }
        if (backingIndexes.count && backingIndexes.count < line.words.count) {
            NSMutableArray<SGKaraokeWord *> *mainWords = [NSMutableArray array];
            NSMutableArray<SGKaraokeWord *> *backingWords = [NSMutableArray array];
            [line.words enumerateObjectsUsingBlock:^(SGKaraokeWord *word, NSUInteger i, BOOL *stop) {
                [([backingIndexes containsIndex:i] ? backingWords : mainWords) addObject:word];
            }];
            mainWords.firstObject.joined = NO;
            backingWords.firstObject.joined = NO;
            line.words = mainWords;
            line.backing = [self lineFrom:backingWords];
            line.backing.timing = line.timing;
        }
    }
    [main applyAnnotations:line];
    [_backing applyAnnotations:line.backing];
    [_lines addObject:line];
    [_keys addObject:_key ?: (id)NSNull.null];
}

- (void)finishText {
    [_stack.firstObject flushUntil:-1];
    [_backing flushUntil:_backing.ends];
    BOOL translation = _reading == SGTTMLPartTranslation;
    NSMutableArray<NSString *> *languages = translation ? _translationLanguages : _pronunciationLanguages;
    NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, SGTTMLText *> *> *byLanguage = translation ? _translations : _pronunciations;
    if (translation) self.translated = YES;
    if (!byLanguage[_language]) {
        byLanguage[_language] = [NSMutableDictionary dictionary];
        [languages addObject:_language];
    }
    SGTTMLText *text = [SGTTMLText new];
    text.words = _stack.firstObject.words;
    text.backingWords = _backing.words;
    text.backingOnly = text.backingWords.count && !text.words.count &&
        [_stack.firstObject.untimed rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet].location == NSNotFound;
    // Whitespace as it would read: the head's text is set out over lines like any XML.
    NSArray<NSString *> *pieces = [_plain componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    text.plain = [[pieces filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]] componentsJoinedByString:@" "];
    byLanguage[_language][_key] = text;
}

@end

#pragma mark - what the head adds to the lines

// The one of the languages that is the wanted one, whichever the region ("en" takes "en-US") and for Chinese the script asked for,
// and none in any other.
static NSString *languageLike(NSString *wanted, NSArray<NSString *> *languages) {
    for (NSString *language in languages) {
        if ([language caseInsensitiveCompare:wanted] == NSOrderedSame) return language;
    }
    for (NSString *language in languages) {
        if (SGLyricsTranslationMatches(language, wanted)) return language;
    }
    return nil;
}

// The language to take the translation in: the Lyrics page's, or with "Any" the first of the iPhone's the document has. One that
// names no language ("") comes last there, and is looked at once the lines are read (SGKaraokeDropForeignTranslations). `any`
// takes the document's first whatever it is.
static NSString *translationLanguage(NSArray<NSString *> *languages, BOOL any) {
    NSString *chosen = SGLyricsTranslationLanguage();
    if (chosen.length) return languageLike(chosen, languages);
    if (any) return languages.firstObject;
    for (NSString *own in NSLocale.preferredLanguages) {
        NSString *language = languageLike(own, languages);
        if (language) return language;
    }
    return [languages containsObject:@""] ? @"" : nil;
}

// A pronunciation in the Latin alphabet over any other ("ja-Latn" before "ja-Hira").
static NSString *pronunciationLanguage(NSArray<NSString *> *languages) {
    for (NSString *language in languages) {
        if ([language.lowercaseString hasSuffix:@"-latn"]) return language;
    }
    return languages.firstObject;
}

static NSArray<NSNumber *> *wordBoundaries(NSArray<SGKaraokeWord *> *pieces) {
    NSMutableArray *cuts = [NSMutableArray arrayWithObject:@0];
    for (NSUInteger i = 1; i < pieces.count; i++) if (!pieces[i].joined) [cuts addObject:@(i)];
    [cuts addObject:@(pieces.count)];
    return cuts;
}

static void alignGroup(SGKaraokeLine *reading, NSRange tokens, SGKaraokeLine *source, NSRange beats) {
    NSUInteger n = beats.length, m = tokens.length;
    // Fewer tokens cover whole beats. Extra tokens divide just their beat, never the silence between beats.
    for (NSUInteger i = 0; i < MIN(m, n); i++) {
        NSUInteger first = tokens.location + (m > n ? i * m / n : i);
        NSUInteger past = tokens.location + (m > n ? (i + 1) * m / n : i + 1);
        NSInteger start = source.words[beats.location + (m > n ? i : i * n / m)].start;
        NSInteger end = source.words[beats.location + (m > n ? i : (i + 1) * n / m - 1)].end;
        if (end - start < (NSInteger)(past - first)) {
            // Even a millisecond-wide source beat can carry several written characters.
            NSMutableString *text = [reading.words[first].text mutableCopy];
            for (NSUInteger j = first + 1; j < past; j++) {
                if (!reading.words[j].joined) [text appendString:@" "];
                [text appendString:reading.words[j].text];
            }
            reading.words[first].text = text;
            for (NSUInteger j = first + 1; j < past; j++) reading.words[j].text = nil;
            past = first + 1;
        }
        for (NSUInteger j = first; j < past; j++) {
            reading.words[j].start = start + (end - start) * (j - first) / (past - first);
            reading.words[j].end = start + (end - start) * (j + 1 - first) / (past - first);
        }
    }
}

static void alignReading(SGKaraokeLine *reading, SGKaraokeLine *source) {
    if (!reading.words.count || !source.words.count || source.timing != SGKaraokeTimingWords) return;
    NSInteger cursor = source.start;
    for (SGKaraokeWord *word in source.words) {
        if (word.start < cursor || word.end <= word.start || word.end > source.end) return;
        cursor = word.end;
    }
    NSArray<NSNumber *> *tokens = wordBoundaries(reading.words), *beats = wordBoundaries(source.words);
    if (tokens.count == beats.count) {
        for (NSUInteger i = 1; i < tokens.count; i++) {
            NSUInteger t = tokens[i - 1].unsignedIntegerValue, b = beats[i - 1].unsignedIntegerValue;
            alignGroup(reading, NSMakeRange(t, tokens[i].unsignedIntegerValue - t),
                       source, NSMakeRange(b, beats[i].unsignedIntegerValue - b));
        }
    } else {
        alignGroup(reading, NSMakeRange(0, reading.words.count), source, NSMakeRange(0, source.words.count));
    }
    reading.words = [reading.words filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"text != nil"]];
    reading.timing = SGKaraokeTimingWords;
}

SGKaraokeLine *SGLyricsPronunciation(NSArray<SGKaraokeWord *> *words, NSString *plain, SGKaraokeLine *of) {
    NSString *said = words.count ? nil : plain;
    SGKaraokeLine *line = nil;
    if (words.count) {
        line = [SGKaraokeLine new];
        line.words = words;
    } else if (said.length) {
        line = [SGKaraokeEstimatedLines(@[@(of.start), @(MAX(of.end, of.start))], @[said, @""]) firstObject];
        alignReading(line, of);
    }
    if (!line || [SGLyricsBareText(SGKaraokeLineText(line)) isEqualToString:SGLyricsBareText(SGKaraokeLineText(of))]) return nil;
    line.start = of.start;
    line.end = MAX(of.end, line.words.lastObject.end);
    line.align = of.align;
    return line;
}

static NSArray *timedSpelling(NSString *text, SGKaraokeLine *fresh) {
    NSMutableArray *words = [NSMutableArray array];
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSUInteger cursor = 0;
    for (SGKaraokeWord *beat in fresh.words) {
        NSUInteger letters = SGLyricsBareText(beat.text).length;
        if (!letters) continue;
        NSUInteger start = cursor;
        while (cursor < text.length && letters) {
            if ([NSCharacterSet.alphanumericCharacterSet characterIsMember:[text characterAtIndex:cursor]]) letters--;
            cursor++;
        }
        if (letters) return fresh.words;
        while (cursor < text.length && ![NSCharacterSet.alphanumericCharacterSet characterIsMember:[text characterAtIndex:cursor]] &&
            ![space characterIsMember:[text characterAtIndex:cursor]]) cursor++;
        SGKaraokeWord *word = SGKaraokeWord.new;
        word.start = beat.start;
        word.end = beat.end;
        word.text = [text substringWithRange:NSMakeRange(start, cursor - start)];
        word.joined = start && ![space characterIsMember:[text characterAtIndex:start - 1]];
        [words addObject:word];
        while (cursor < text.length && [space characterIsMember:[text characterAtIndex:cursor]]) cursor++;
    }
    return cursor == text.length && words.count ? words : fresh.words;
}

static NSUInteger voiceCountThroughLine(SGKaraokeLine *line) {
    if (line.voice.length) return line.voiceIndex + 1;
    return line.align == SGKaraokeAlignTrailing ? 2 : 0;
}

NSArray<SGKaraokeLine *> *SGLyricsMergeTiming(NSArray<SGKaraokeLine *> *shown, NSArray<SGKaraokeLine *> *fresh) {
    if (!shown.count || shown.count != fresh.count || shown == fresh) return fresh;
    BOOL upgrade = NO;
    NSUInteger oldVoices = 0, newVoices = 0, oldGroups = 0, newGroups = 0;
    for (NSUInteger i = 0; i < fresh.count; i++) {
        if (fresh[i].timing < shown[i].timing) upgrade = YES;
        oldVoices = MAX(oldVoices, voiceCountThroughLine(shown[i]));
        newVoices = MAX(newVoices, voiceCountThroughLine(fresh[i]));
        oldGroups = MAX(oldGroups, shown[i].groupNumber);
        newGroups = MAX(newGroups, fresh[i].groupNumber);
    }
    if (!upgrade) return fresh;
    // Voice ordinals belong to a whole sheet, never mix two providers' numbering.
    BOOL keepVoices = oldVoices > newVoices || (oldVoices == newVoices && oldGroups > newGroups);
    NSMutableArray *merged = nil;
    for (NSUInteger i = 0; i < fresh.count; i++) {
        SGKaraokeLine *old = shown[i], *timed = fresh[i];
        if (old.fileOwned || timed.fileOwned) return fresh;
        NSString *original = SGKaraokeLineText(old), *incoming = SGKaraokeLineText(timed);
        BOOL same = [original isEqual:incoming];
        if (!same && ![SGLyricsBareText(original) isEqual:SGLyricsBareText(incoming)]) return fresh;
        if (!keepVoices && same && !old.translation && !old.pronunciation && !old.note && !old.backing) continue;
        SGKaraokeLine *line = [timed copy];
        if (keepVoices) {
            line.voice = old.voice;
            line.voiceIndex = old.voiceIndex;
            line.groupNumber = old.groupNumber;
            line.align = old.align;
        }
        if (!same) line.words = timedSpelling(original, timed);
        if (old.translation) {
            line.translation = old.translation;
            line.translationMade = old.translationMade;
            line.translationLanguage = old.translationLanguage;
        }
        line.note = old.note ?: timed.note;
        BOOL nativeReading = timed.pronunciation && !timed.pronunciationMade &&
            timed.pronunciation.timing == SGKaraokeTimingWords;
        if (old.pronunciation && !nativeReading) {
            line.pronunciation = timed.timing == old.timing && timed.start == old.start && timed.end == old.end &&
                (timed.timing != SGKaraokeTimingWords || timed.words == old.words)
                ? old.pronunciation : SGLyricsPronunciation(nil, SGKaraokeLineText(old.pronunciation), line);
            line.pronunciationMade = line.pronunciation && old.pronunciationMade;
        }
        if (old.backing) line.backing = timed.backing ?
            SGLyricsMergeTiming(@[old.backing], @[timed.backing]).firstObject : old.backing;
        if (line.backing && line.backing.align != line.align) {
            line.backing = [line.backing copy];
            line.backing.align = line.align;
        }
        if (!merged) merged = [fresh mutableCopy];
        merged[i] = line;
    }
    return merged ? [merged copy] : fresh;
}

static void addHead(SGTTMLReader *reader) {
    NSString *translated = translationLanguage(reader.translationLanguages, reader.anyTranslation);
    if (translated && !translated.length) reader.unnamed = YES;
    NSString *spelt = pronunciationLanguage(reader.pronunciationLanguages);
    NSDictionary<NSString *, SGTTMLText *> *translations = translated ? reader.translations[translated] : nil;
    NSDictionary<NSString *, SGTTMLText *> *pronunciations = spelt ? reader.pronunciations[spelt] : nil;
    if (!translations.count && !pronunciations.count) return;
    [reader.lines enumerateObjectsUsingBlock:^(SGKaraokeLine *line, NSUInteger i, BOOL *stop) {
        id key = reader.keys[i];
        if (key == NSNull.null) return;
        NSString *translation = translations[key].plain;
        NSString *said = SGKaraokeLineText(line);
        if (line.backing) said = [said stringByAppendingFormat:@" %@", SGKaraokeLineText(line.backing)];
        if (translation.length && ![SGLyricsBareText(translation) isEqualToString:SGLyricsBareText(said)]) {
            line.translation = translation;
            line.translationLanguage = translated;
        }
        SGTTMLText *pronunciation = pronunciations[key];
        if (!pronunciation) return;
        if (!pronunciation.backingOnly) line.pronunciation = SGLyricsPronunciation(pronunciation.words, pronunciation.plain, line);
        else if (!line.backing) line.pronunciation = SGLyricsPronunciation(pronunciation.backingWords, nil, line);
        if (line.backing && pronunciation.backingWords.count) line.backing.pronunciation = SGLyricsPronunciation(pronunciation.backingWords, nil, line.backing);
    }];
}

void SGLyricsApplyAgents(NSArray<SGKaraokeLine *> *lines, id agents) {
    NSDictionary *byID = [agents isKindOfClass:NSDictionary.class] ? agents : nil;
    if (byID || [agents isKindOfClass:NSArray.class]) {
        NSMutableDictionary *exact = [NSMutableDictionary dictionary], *folded = [NSMutableDictionary dictionary];
        for (id item in agents) {
            id agent = byID ? byID[item] : item;
            id rawID = byID ? item : SGLyricsField(agent, @"id");
            NSString *identifier = SGLyricsString(rawID, 64) ?: SGLyricsDecimalID(rawID);
            if (!identifier.length) continue;
            NSString *alias = SGLyricsString(SGLyricsField(agent, @"alias"), 64);
            exact[identifier] = agent;
            folded[identifier.lowercaseString] = agent;
            if (alias.length && !folded[alias.lowercaseString]) folded[alias.lowercaseString] = agent;
        }
        for (SGKaraokeLine *line in lines) {
            if (!line.voice.length) continue;
            id agent = exact[line.voice] ?: folded[line.voice.lowercaseString];
            if ([SGLyricsString(SGLyricsField(agent, @"type"), 64).lowercaseString isEqual:@"group"])
                line.groupNumber = 1;
        }
    }
    SGKaraokeAlignVoices(lines);
}

static SGTTMLReader *readerOf(NSString *xml, BOOL anyTranslation) {
    const NSUInteger maxBytes = 4 * 1024 * 1024;
    if (![xml isKindOfClass:NSString.class] || !xml.length || xml.length > maxBytes ||
        [xml lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > maxBytes ||
        [xml rangeOfString:@"<!DOCTYPE" options:NSLiteralSearch].location != NSNotFound ||
        [xml rangeOfString:@"\0" options:NSLiteralSearch].location != NSNotFound) return nil;
    NSData *data = [xml dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) return nil;
    SGTTMLReader *reader = [SGTTMLReader new];
    reader.anyTranslation = anyTranslation;
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    parser.delegate = reader;
    // The TTML namespaces carry nothing the reader needs, and the prefixes it matches on
    // ("ttm:agent") only survive while they are left alone.
    parser.shouldProcessNamespaces = NO;
    parser.shouldResolveExternalEntities = NO;
    if (![parser parse] || reader.exhausted) return nil;
    if (!reader.lines.count) return nil;
    for (SGKaraokeLine *line in reader.lines) {
        if (line.timing != SGKaraokeTimingWords) continue;
        for (NSUInteger i = 0; i < line.words.count; i++) {
            SGKaraokeWord *word = line.words[i];
            if (word.end == word.start)
                word.end = i + 1 < line.words.count ? line.words[i + 1].start : line.end;
        }
    }
    if (!SGKaraokeRepairClocks(reader.lines, SGKaraokeMaxTimeMs)) return nil;
    for (SGKaraokeLine *line in reader.lines)
        if (line.voice.length && [reader.groups containsObject:line.voice]) line.groupNumber = 1;
    SGKaraokeAlignVoices(reader.lines);
    addHead(reader);
    if (reader.unnamed && !anyTranslation && !SGLyricsTranslationLanguage()) SGKaraokeDropForeignTranslations(reader.lines);
    return reader;
}

NSArray<SGKaraokeLine *> *SGTTMLLines(NSString *xml) {
    return readerOf(xml, NO).lines;
}

NSArray<SGKaraokeLine *> *SGTTMLLinesForImport(NSString *xml) {
    SGTTMLReader *reader = readerOf(xml, NO);
    // The listener chose this file: a translation in a language that is not the iPhone's is better than none of its own.
    if (reader.translated && !SGLyricsTranslationLanguage() && !SGLyricsHasTranslations(reader.lines)) reader = readerOf(xml, YES);
    return reader.lines;
}
