// Whether a song a catalog offers is the track playing, for the searches that answer with whole songs
// and no id to match on: Genius's (Genius.m, LyricsMeanings/Meanings.m) and LRCLIB's (LrcLib.m). Genius's
// search is here too, since both of its askers share it.
#import "Core/SGCore.h"
#import "LyricsSources.h"
#import "Shared/Lyrics/Lyrics.h"

NSString *SGLyricsMatchKey(NSString *text) {
    static NSCharacterSet *dropped;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *building = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
        [building formUnionWithCharacterSet:NSCharacterSet.punctuationCharacterSet];
        [building formUnionWithCharacterSet:NSCharacterSet.symbolCharacterSet];
        dropped = [building copy];
    });
    if (![text isKindOfClass:NSString.class]) return @"";
    return [[text.lowercaseString componentsSeparatedByCharactersInSet:dropped] componentsJoinedByString:@""];
}

NSString *SGLyricsHansTitle(NSString *title) {
    if (![title isKindOfClass:NSString.class]) return @"";
    return [title canBeConvertedToEncoding:NSASCIIStringEncoding] ? title : [title stringByApplyingTransform:@"Hant-Hans" reverse:NO];
}

NSString *SGLyricsChineseTitleKey(NSString *title) {
    return SGLyricsMatchKey(SGLyricsHansTitle(title));
}

NSString *SGLyricsChineseTitleKeyWithoutGuest(NSString *title) {
    if (![title isKindOfClass:NSString.class]) return @"";
    NSString *trimmed = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) return @"";
    NSString *closers = @")]）】", *openers = @"([（【";
    NSRange pair = [closers rangeOfString:[trimmed substringFromIndex:trimmed.length - 1]];
    if (pair.location != NSNotFound) {
        static NSCharacterSet *brackets;
        static NSRegularExpression *guest;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            brackets = [NSCharacterSet characterSetWithCharactersInString:[openers stringByAppendingString:closers]];
            guest = [NSRegularExpression regularExpressionWithPattern:@"^(?:ft\\.?|feat\\.?|featuring)\\s+\\S"
                options:NSRegularExpressionCaseInsensitive error:nil];
        });
        NSRange open = [trimmed rangeOfCharacterFromSet:brackets options:NSBackwardsSearch range:NSMakeRange(0, trimmed.length - 1)];
        if (open.location != NSNotFound && [trimmed characterAtIndex:open.location] == [openers characterAtIndex:pair.location]) {
            NSRange body = NSMakeRange(NSMaxRange(open), trimmed.length - 1 - NSMaxRange(open));
            if ([guest firstMatchInString:trimmed options:0 range:body]) title = [trimmed substringToIndex:open.location];
        }
    }
    return SGLyricsChineseTitleKey(title);
}

BOOL SGLyricsOtherScriptCredit(NSString *credit, NSString *lead) {
    NSString *artist = SGLyricsMatchKey(lead), *name = SGLyricsMatchKey(credit);
    return [artist canBeConvertedToEncoding:NSASCIIStringEncoding] &&
        [artist rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location != NSNotFound &&
        [name rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location != NSNotFound &&
        [name rangeOfString:@"\\p{Latin}" options:NSRegularExpressionSearch].location == NSNotFound;
}

// Of two match keys: the track's artist is written in a to z (digits allowed beside them) and the credited name in
// another script with none of those letters. One way only: these catalogs name a Chinese artist in Chinese, so a
// Latin name there against a Chinese one from Spotify is somebody else.
static BOOL otherScript(NSString *name, NSString *lead) {
    static NSCharacterSet *letters;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ letters = [NSCharacterSet characterSetWithRange:NSMakeRange('a', 26)]; });
    return [lead canBeConvertedToEncoding:NSASCIIStringEncoding] && [lead rangeOfCharacterFromSet:letters].location != NSNotFound
        && ![name canBeConvertedToEncoding:NSASCIIStringEncoding] && [name rangeOfCharacterFromSet:letters].location == NSNotFound;
}

BOOL SGLyricsOtherScript(NSString *credited, NSString *artist) {
    return otherScript(SGLyricsMatchKey(credited), SGLyricsMatchKey(SGLyricsLeadArtist(artist)));
}

NSString *SGLyricsWithoutGuests(NSString *title) {
    if (![title isKindOfClass:NSString.class]) return @"";
    static NSRegularExpression *credits, *trailing, *versionTail;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *boundary = @"(?:[.．]\\s*|\\s+|(?=[\\p{Hangul}\\p{Han}\\p{Kana}]))";
        NSString *marker = [@"(?:feat(?:uring)?|ft|with|prod)" stringByAppendingString:boundary];
        NSString *part = [NSString stringWithFormat:@"\\s*%@[^()\\[\\]（）【】〔〕]+", marker];
        NSString *brackets = [NSString stringWithFormat:@"(?i)\\s*(?:\\(%@\\)|\\[%@\\]|（%@）|【%@】|〔%@〕)", part, part, part, part, part];
        credits = [NSRegularExpression regularExpressionWithPattern:brackets options:0 error:nil];
        versionTail = [NSRegularExpression regularExpressionWithPattern:@"\\s+[-–—]\\s+(.+)$" options:0 error:nil];
        NSString *suffix = [NSString stringWithFormat:@"(?i)(?<=.)(?<![\\p{Latin}\\p{N}])(?:[-–—]\\s*%@|(?:feat(?:uring)?|ft)%@|prod[.．]\\s*)[^()\\[\\]（）【】〔〕]+?(?=\\s*[(\\[（【〔]|\\s+[-–—]\\s+|$)", marker, boundary];
        trailing = [NSRegularExpression regularExpressionWithPattern:suffix options:0 error:nil];
    });
    NSMutableString *clean = [title mutableCopy];
    for (NSTextCheckingResult *credit in [credits matchesInString:title options:0 range:NSMakeRange(0, title.length)].reverseObjectEnumerator) {
        NSRange content = NSMakeRange(credit.range.location, credit.range.length - 1);
        NSTextCheckingResult *tail = [versionTail firstMatchInString:title options:0 range:content];
        NSString *version = tail ? [title substringWithRange:[tail rangeAtIndex:1]] : nil;
        NSString *replacement = version && SGLyricsRecordingTag(SGLyricsFoldedText(version))
            ? [NSString stringWithFormat:@" (%@)", version] : @"";
        [clean replaceCharactersInRange:credit.range withString:replacement];
    }
    title = [trailing stringByReplacingMatchesInString:clean options:0 range:NSMakeRange(0, clean.length) withTemplate:@""];
    return [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

NSString *SGLyricsLeadArtist(NSString *artist) {
    return SGLyricsWithoutGuests(artist);
}

NSString *SGLyricsFoldedText(NSString *text) {
    if (!text.length) return @"";
    CFCharacterSetRef kept = CFCharacterSetGetPredefined(kCFCharacterSetAlphaNumeric);
    NSString *plain = [text stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                                locale:nil];
    NSUInteger length = plain.length, end = 0;
    NSMutableData *written = [NSMutableData dataWithLength:2 * length * sizeof(unichar)];
    unichar *of = written.mutableBytes, *out = of + length;
    [plain getCharacters:of range:NSMakeRange(0, length)];
    BOOL space = NO;
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = of[i];
        if (c == '\'' || c == 0x2019 || c == 0x2018 || c == '`') continue;
        if (CFCharacterSetIsCharacterMember(kept, c)) {
            if (space && end) out[end++] = ' ';
            space = NO;
            out[end++] = c;
        } else {
            space = YES;
        }
    }
    return [NSString stringWithCharacters:out length:end];
}

NSString *SGLyricsBareTitle(NSString *title) {
    return SGLyricsBareTitleWithOptions(title, NO);
}

NSString *SGLyricsBareTitleWithOptions(NSString *title, BOOL soundtrackOnly) {
    NSString *bare = soundtrackOnly ? title ?: @"" : SGLyricsWithoutGuests(title);
    if (soundtrackOnly) {
        static NSRegularExpression *soundtrack;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSString *quoted = @"(?:\"[^\"]+\"|“[^”]+”|'[^']+'|‘[^’]+’)";
            NSString *tail = @"(?:(?!\\s[-–—]\\s)[^)\\]）】])*";
            NSString *annotation = [NSString stringWithFormat:@"(?:from\\s+(?:%@|the\\s+(?:motion\\s+picture|film|movie|series)\\b%@)|(?:original\\s+)?(?:motion\\s+picture\\s+)?soundtrack\\b%@|ost\\b%@)", quoted, tail, tail, tail];
            NSString *pattern = [NSString stringWithFormat:@"(?i)\\s*(?:[(\\[（【]\\s*%@\\s*[)\\]）】]|\\s[-–—]\\s*%@(?=\\s[-–—]\\s|$)|\\s+from\\s+%@(?=\\s[-–—]\\s|$)|\\s+OST$)", annotation, annotation, quoted];
            soundtrack = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
        });
        if (![soundtrack numberOfMatchesInString:bare options:0 range:NSMakeRange(0, bare.length)]) return title;
        bare = [soundtrack stringByReplacingMatchesInString:bare options:0 range:NSMakeRange(0, bare.length) withTemplate:@""];
        bare = [bare stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        return bare.length ? bare : title;
    }
    NSRange dash = [bare rangeOfString:@"\\s+[-–—]\\s+" options:NSRegularExpressionSearch];
    if (dash.location != NSNotFound) bare = [bare substringToIndex:dash.location];
    static NSRegularExpression *brackets;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ brackets = [NSRegularExpression regularExpressionWithPattern:@"\\s*[(\\[（【][^)\\]）】]*[)\\]）】]" options:0 error:nil]; });
    bare = [brackets stringByReplacingMatchesInString:bare options:0 range:NSMakeRange(0, bare.length) withTemplate:@""];
    return [bare stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

BOOL SGLyricsRecordingTag(NSString *folded) {
    static NSRegularExpression *recording;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        recording = [NSRegularExpression regularExpressionWithPattern:
            @"(?<![a-z])(?:live|remix|mix|acoustic|inst|instrumental|karaoke|sped|slowed|ver|version|edit|demo|cover|piano|acapella|mr|unplugged)(?![a-z])|^(?:english|japanese|korean)$|라이브|리믹스|어쿠스틱|버전|반주|伴奏|现场|現場|ライブ|カラオケ"
            options:0 error:nil];
    });
    return [recording firstMatchInString:folded options:0 range:NSMakeRange(0, folded.length)] != nil;
}

// What `make` gives for the text, kept: a search's records are each compared with the one track.
static id keptFor(NSCache *kept, NSString *text, id (NS_NOESCAPE ^make)(void)) {
    if (!text) return make();
    id had = [kept objectForKey:text];
    if (!had) [kept setObject:had = make() forKey:text];
    return had;
}

static NSCache *cacheOf(NSUInteger most) {
    NSCache *cache = [NSCache new];
    cache.countLimit = most;
    return cache;
}

@interface SGParsedTitle : NSObject
@property (nonatomic, copy) NSSet<NSString *> *names;
@property (nonatomic, copy) NSSet<NSString *> *version;
@end
@implementation SGParsedTitle
@end

// Read the annotations themselves: "Live Forever (Live)" still has a version.
static SGParsedTitle *readTitleParts(NSString *title) {
    static NSRegularExpression *annotations, *packaging;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        annotations = [NSRegularExpression regularExpressionWithPattern:@"[(\\[（【]([^)\\]）】]+)[)\\]）】]|\\s+[-–—]\\s+((?:(?!\\s+[-–—]\\s+)[^(\\[（【])+)" options:0 error:nil];
        packaging = [NSRegularExpression regularExpressionWithPattern:@"\\b(?:remaster(?:ed)?|ost|soundtrack|drama)\\b|리마스터|드라마|^from " options:0 error:nil];
    });
    title = SGLyricsWithoutGuests(title);
    NSMutableSet *names = [NSMutableSet set];
    NSString *base = SGLyricsMatchKey(SGLyricsFoldedText(SGLyricsBareTitle(title)));
    if (base.length) [names addObject:base];
    NSMutableSet *version = [NSMutableSet set];
    for (NSTextCheckingResult *match in [annotations matchesInString:title options:0 range:NSMakeRange(0, title.length)]) {
        NSRange body = [match rangeAtIndex:1];
        if (body.location == NSNotFound) body = [match rangeAtIndex:2];
        NSString *part = SGLyricsFoldedText([title substringWithRange:body]);
        NSRange range = NSMakeRange(0, part.length);
        if (!SGLyricsRecordingTag(part)) {
            if ([packaging firstMatchInString:part options:0 range:range]) continue;
            if (base.length && part.length && [part rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].length &&
                ([base rangeOfString:@"\\p{Latin}" options:NSRegularExpressionSearch].length !=
                 [part rangeOfString:@"\\p{Latin}" options:NSRegularExpressionSearch].length)) {
                [names addObject:SGLyricsMatchKey(part)];
                continue;
            }
        }
        if (part.length) [version addObjectsFromArray:[part componentsSeparatedByString:@" "]];
    }
    SGParsedTitle *parsed = [SGParsedTitle new];
    parsed.names = names;
    parsed.version = version;
    return parsed;
}

static SGParsedTitle *parsedTitleOf(NSString *title) {
    static NSCache<NSString *, SGParsedTitle *> *kept;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ kept = cacheOf(16); });
    return keptFor(kept, title, ^{ return readTitleParts(title); });
}

NSSet<NSString *> *SGLyricsTitleVersion(NSString *title) {
    return parsedTitleOf(title).version;
}

BOOL SGLyricsSameTitle(NSString *first, NSString *second) {
    if (![first isKindOfClass:NSString.class] || ![second isKindOfClass:NSString.class]) return NO;
    SGParsedTitle *left = parsedTitleOf(first), *right = parsedTitleOf(second);
    return [left.version isEqualToSet:right.version] && [left.names intersectsSet:right.names];
}

// Spotify joins a track's artists with ", ", which a name can hold too ("Tyler, The Creator"), so the
// lead artist is any run of the first names; a local file's tag may name the lead before " feat." instead.
static void addNames(NSMutableSet *names, NSString *artist) {
    static NSCharacterSet *brackets;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ brackets = [NSCharacterSet characterSetWithCharactersInString:@"()[]（）【】"]; });
    for (NSString *part in [[artist componentsSeparatedByCharactersInSet:brackets] arrayByAddingObject:artist]) {
        NSString *name = SGLyricsFoldedText(part);
        if (name.length) [names addObject:name];
    }
}

static NSSet<NSString *> *leadNames(NSString *artist) {
    static NSCache<NSString *, NSSet<NSString *> *> *kept;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ kept = cacheOf(16); });
    return keptFor(kept, artist, ^{
        NSMutableSet *names = [NSMutableSet set];
        NSString *run = @"";
        for (NSString *part in [SGLyricsLeadArtist(artist) componentsSeparatedByString:@", "]) {
            run = run.length ? [run stringByAppendingFormat:@" %@", part] : part;
            addNames(names, run);
        }
        return [names copy];
    });
}

// A catalog writes several artists as one name, joined by punctuation ("A & B", "A/B", "A; B", "A, B") or a
// word ("A and B", "A x B"), in either order; LRCLIB has every one of these. Lowercase " x " only: " X " ends
// Lil Nas X.
static NSArray<NSString *> *namesJoinedIn(NSString *name) {
    NSMutableString *split = [name mutableCopy];
    for (NSString *joiner in @[@"&", @"/", @";", @"+", @"•", @"、", @",", @" and ", @" with ", @" vs ", @" vs. "]) {
        [split replaceOccurrencesOfString:joiner withString:@"\n" options:NSCaseInsensitiveSearch range:NSMakeRange(0, split.length)];
    }
    [split replaceOccurrencesOfString:@" x " withString:@"\n" options:0 range:NSMakeRange(0, split.length)];
    return [split componentsSeparatedByString:@"\n"];
}

// Whether one of the song's own artists is the track's lead, by either name of one written twice over
// ("BTS (방탄소년단)", "Дора (Dora)"), by the name before its " feat.", or by one of the names joined in it;
// a featured singer or a translation page's "Genius English Translations" never is.
static BOOL byLead(NSArray<NSString *> *songArtists, NSSet<NSString *> *leads) {
    for (NSString *name in songArtists) {
        if (![name isKindOfClass:NSString.class]) continue;
        NSString *lead = SGLyricsLeadArtist(name);
        NSMutableSet *parts = [NSMutableSet set];
        for (NSString *part in [namesJoinedIn(lead) arrayByAddingObject:lead]) addNames(parts, part);
        if ([leads intersectsSet:parts]) return YES;
    }
    return NO;
}

NSInteger SGLyricsSongRank(NSString *title, NSString *artist, NSString *songTitle, NSArray<NSString *> *songArtists) {
    if (!title.length || !artist.length || ![songTitle isKindOfClass:NSString.class]) return 0;
    if (!SGLyricsSameTitle(title, songTitle)) return 0;
    if (!byLead(songArtists, leadNames(artist))) return 0;
    return 3;
}

// The provider matcher allows catalog aliases and joined credits, unlike the stricter song rank above.
// Short names may touch either edge, but never match only inside an unrelated name.
BOOL SGLyricsSameArtist(NSString *credited, NSString *artist) {
    credited = SGLyricsLeadArtist(credited);
    NSString *name = SGLyricsMatchKey(credited), *lead = SGLyricsMatchKey(SGLyricsLeadArtist(artist));
    if (!name.length || !lead.length) return NO;
    if (byLead(@[credited], leadNames(artist))) return YES;
    NSString *shorter = name.length < lead.length ? name : lead;
    NSString *longer = name.length < lead.length ? lead : name;
    if (shorter.length >= 4) return [longer containsString:shorter];
    if ([longer hasPrefix:shorter] || [longer hasSuffix:shorter]) return YES;
    // A middle credit or parenthesized alias is explicit, not an interior substring.
    NSString *credit = name.length < lead.length ? SGLyricsLeadArtist(artist) : credited;
    for (NSString *component in namesJoinedIn(credit)) {
        NSArray *parts = [component componentsSeparatedByCharactersInSet:
            [NSCharacterSet characterSetWithCharactersInString:@"()（）、"]];
        for (NSString *part in parts)
            if ([SGLyricsMatchKey(part) isEqualToString:shorter]) return YES;
    }
    return NO;
}

#pragma mark - one song under two ways of writing its title

static NSRegularExpression *pattern(NSString *text) {
    return [NSRegularExpression regularExpressionWithPattern:text options:NSRegularExpressionCaseInsensitive error:nil];
}

static NSString *without(NSRegularExpression *what, NSString *text, NSString *with) {
    return [what stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:with];
}

// A title taken apart: `name` without guests, brackets, " - ..." and the part it is of; `others` the names written beside it, in
// brackets, after a slash or in another script; `part` its number, "" for none. Tags ("Live", "2011 Remaster") are no names.
@interface SGTitle : NSObject
@property (nonatomic, copy) NSString *whole, *name, *part;
@property (nonatomic, strong) NSMutableArray<NSString *> *others;
@end
@implementation SGTitle
@end

static BOOL isAscii(NSString *text) { return [text canBeConvertedToEncoding:NSASCIIStringEncoding]; }

static BOOL hasLatin(NSString *text) {
    return [text rangeOfString:@"[a-z]" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}

// In no Latin letters: accents are folded first, so é is Latin.
static BOOL isForeign(NSString *text) {
    NSString *folded = SGLyricsFoldedText(text);
    return !isAscii(folded) && !hasLatin(folded);
}

static SGTitle *titleOf(NSString *title) {
    static NSRegularExpression *guests, *part, *tag, *bracket, *language;
    static NSArray<NSString *> *numbers, *romans;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        guests = pattern(@"\\s(feat\\.?|ft\\.?|featuring)\\s.*$");
        part = pattern(@"[,:]?\\s*[\\(\\[]?\\b(?:part|pt)\\b\\.?\\s*(\\d+|one|two|three|four|five|vi{0,3}|i{1,3}|iv)\\b[\\)\\]]?");
        tag = pattern(@"\\b(remix|mix|remaster(ed)?|version|ver|live|edit|acoustic|instrumental|inst|karaoke|cover|demo|bonus|mono|stereo|deluxe|sped|slowed|"
                      @"nightcore|extended|original|radio|session|interlude|intro|outro|reprise|explicit|clean)\\b|^(from|with|feat|ft|prod|theme|ost)\\b|版|バージョン|ライブ|リミックス");
        language = pattern(@"\\b(japanese|korean|english|chinese|mandarin|spanish)\\s+ver(\\.|sion)?\\b");
        bracket = pattern(@"[\\(\\[]([^\\)\\]]*)[\\)\\]]");
        numbers = @[@"", @"one", @"two", @"three", @"four", @"five"];
        romans = @[@"", @"i", @"ii", @"iii", @"iv", @"v", @"vi", @"vii", @"viii"];
    });
    NSMutableString *even = [[title stringByFoldingWithOptions:NSWidthInsensitiveSearch locale:nil] mutableCopy];
    for (NSArray<NSString *> *pair in @[@[@"\u3010", @"["], @[@"\u3011", @"]"], @[@"\u300C", @"["], @[@"\u300D", @"]"], @[@" & ", @" and "], @[@"\u301C", @"~"]]) {
        [even replaceOccurrencesOfString:pair[0] withString:pair[1] options:0 range:NSMakeRange(0, even.length)];
    }
    SGTitle *read = [SGTitle new];
    read.others = [NSMutableArray array];
    read.part = @"";
    NSString *plain = without(guests, SGLyricsWithoutGuests(even), @"");
    NSTextCheckingResult *numbered = [part firstMatchInString:plain options:0 range:NSMakeRange(0, plain.length)];
    if (numbered && [plain stringByReplacingCharactersInRange:numbered.range withString:@""].length) {
        NSString *number = [plain substringWithRange:[numbered rangeAtIndex:1]].lowercaseString;
        NSUInteger at = [numbers containsObject:number] ? [numbers indexOfObject:number] : [romans indexOfObject:number];
        read.part = at == NSNotFound ? @(number.integerValue).stringValue : @(at).stringValue;
        plain = [plain stringByReplacingCharactersInRange:numbered.range withString:@" "];
    }
    // A version in another language has other words, as another part does.
    NSTextCheckingResult *sung = [language firstMatchInString:plain options:0 range:NSMakeRange(0, plain.length)];
    if (sung) read.part = [read.part stringByAppendingString:[plain substringWithRange:[sung rangeAtIndex:1]].lowercaseString];
    read.whole = plain;
    NSMutableArray<NSString *> *beside = [NSMutableArray array];
    for (NSTextCheckingResult *each in [bracket matchesInString:plain options:0 range:NSMakeRange(0, plain.length)]) [beside addObject:[plain substringWithRange:[each rangeAtIndex:1]]];
    NSArray<NSString *> *names = [SGLyricsBareTitle(plain) componentsSeparatedByString:@" / "];
    read.name = names[0];
    if (names.count > 1) [beside addObjectsFromArray:[names subarrayWithRange:NSMakeRange(1, names.count - 1)]];
    // "夜曲 Nocturne": the words of one script, then those of the other.
    NSArray<NSString *> *words = [read.name componentsSeparatedByString:@" "];
    for (NSUInteger i = 1; i < words.count; i++) {
        NSString *before = [[words subarrayWithRange:NSMakeRange(0, i)] componentsJoinedByString:@" "];
        NSString *after = [[words subarrayWithRange:NSMakeRange(i, words.count - i)] componentsJoinedByString:@" "];
        if ((isForeign(before) && isAscii(SGLyricsFoldedText(after)) && hasLatin(after)) || (isForeign(after) && isAscii(SGLyricsFoldedText(before)) && hasLatin(before))) {
            [beside addObjectsFromArray:@[before, after]];
            break;
        }
    }
    for (NSString *each in beside) {
        if (![tag firstMatchInString:each options:0 range:NSMakeRange(0, each.length)]) [read.others addObject:each];
    }
    return read;
}

// The letters and digits alone, simplified, without accents, a censored letter as *.
static NSString *titleKey(NSString *title) {
    NSMutableArray<NSString *> *pieces = [NSMutableArray array];
    for (NSString *piece in [title componentsSeparatedByString:@"*"]) [pieces addObject:SGLyricsChineseTitleKey(SGLyricsFoldedText(piece))];
    return [pieces componentsJoinedByString:@"*"];
}

static BOOL sameKey(NSString *a, NSString *b) {
    if ([a isEqualToString:b]) return a.length > 0;
    if (a.length != b.length || !([a containsString:@"*"] || [b containsString:@"*"])) return NO;
    NSUInteger shown = 0;
    for (NSUInteger i = 0; i < a.length; i++) {
        unichar x = [a characterAtIndex:i], y = [b characterAtIndex:i];
        if (x == '*' || y == '*') continue;
        if (x != y) return NO;
        shown++;
    }
    return shown > 0;
}

// Words in Latin letters as any of the usual systems would write them: Japanese long vowels, tu for tsu, wo for o. The Korean
// systems differ in the consonants too (Bom/Pom), which would make Bride of Pride, so those count only beside a vowel that
// Korean alone is written with.
static NSString *looseKey(NSString *text, BOOL korean) {
    static NSArray<NSArray<NSString *> *> *letters, *vowels, *consonants;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        letters = @[@[@"ø", @"o"], @[@"đ", @"d"], @[@"ł", @"l"], @[@"ı", @"i"], @[@"ŏ", @"eo"], @[@"ŭ", @"eu"], @[@"lü", @"lv"]];
        vowels = @[@[@"(?<= )wo(?= )", @"o"], @[@"ou", @"o"], @[@"tu", @"tsu"], @[@"si", @"shi"], @[@"ti", @"chi"], @[@"hu", @"fu"], @[@"(.)\\1+", @"$1"]];
        consonants = @[@[@"eo|eu", @"u"], @[@"ch", @"j"], @[@"k", @"g"], @[@"p", @"b"], @[@"t", @"d"], @[@"(.)\\1+", @"$1"]];
    });
    NSString *key = [text.lowercaseString stringByFoldingWithOptions:NSWidthInsensitiveSearch locale:nil].precomposedStringWithCanonicalMapping;
    for (NSArray<NSString *> *pair in letters) key = [key stringByReplacingOccurrencesOfString:pair[0] withString:pair[1]];
    key = [NSString stringWithFormat:@" %@ ", SGLyricsFoldedText(key)];
    for (NSArray<NSString *> *pair in korean ? [vowels arrayByAddingObjectsFromArray:consonants] : vowels) {
        key = [key stringByReplacingOccurrencesOfString:pair[0] withString:pair[1] options:NSRegularExpressionSearch range:NSMakeRange(0, key.length)];
    }
    return [key stringByReplacingOccurrencesOfString:@" " withString:@""];
}

static BOOL soundAlike(NSString *a, NSString *b) {
    BOOL korean = NO;
    for (NSString *text in @[a, b]) korean |= [text rangeOfString:@"eo|eu|ŏ|ŭ" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
    NSString *key = looseKey(a, korean);
    return key.length > 3 && isAscii(key) && hasLatin(key) && [key isEqualToString:looseKey(b, korean)];
}

// How the text is read, in Latin letters: Han the Japanese way and the Chinese.
static NSArray<NSString *> *readingsOf(NSString *text) {
    NSMutableArray<NSString *> *readings = [NSMutableArray array];
    for (NSNumber *japanese in @[@YES, @NO]) {
        NSString *reading = SGLyricsRomanisedLatin(text, japanese.boolValue);
        if (reading) [readings addObject:reading];
    }
    return readings;
}

static BOOL readAlike(NSString *a, NSString *b) {
    if (isAscii(SGLyricsFoldedText(a)) == isAscii(SGLyricsFoldedText(b))) return NO;
    for (NSString *x in [readingsOf(a) arrayByAddingObject:a]) {
        for (NSString *y in [readingsOf(b) arrayByAddingObject:b]) if (soundAlike(x, y)) return YES;
    }
    return NO;
}

SGLyricsFit SGLyricsTitleFit(NSString *found, NSString *title) {
    if (![found isKindOfClass:NSString.class] || !found.length || !title.length) return SGLyricsFitNone;
    SGTitle *a = titleOf(found), *b = titleOf(title);
    if (![a.part isEqualToString:b.part]) return SGLyricsFitNone;
    // Of symbols alone ("$$$"), which leave no key.
    if ([found caseInsensitiveCompare:title] == NSOrderedSame) return SGLyricsFitSame;
    if (sameKey(titleKey(a.whole), titleKey(b.whole))) return SGLyricsFitSame;
    // A name beside the title counts against the other's own name, never against another beside it: two songs "(From ...)" one film.
    NSMutableArray<NSArray<NSString *> *> *pairs = [NSMutableArray arrayWithObject:@[a.name, b.name]];
    for (NSString *other in a.others) [pairs addObject:@[other, b.name]];
    for (NSString *other in b.others) [pairs addObject:@[a.name, other]];
    BOOL script = NO;
    for (NSArray<NSString *> *pair in pairs) if (sameKey(titleKey(pair[0]), titleKey(pair[1]))) return SGLyricsFitName;
    for (NSArray<NSString *> *pair in pairs) if (soundAlike(pair[0], pair[1])) return SGLyricsFitName;
    for (NSArray<NSString *> *pair in pairs) {
        if (readAlike(pair[0], pair[1])) return SGLyricsFitRead;
        script |= (isForeign(pair[0]) && isAscii(SGLyricsFoldedText(pair[1]))) || (isForeign(pair[1]) && isAscii(SGLyricsFoldedText(pair[0])));
    }
    return script ? SGLyricsFitUnread : SGLyricsFitNone;
}

// A Latin name's words in any order: "Hikaru Utada", "Utada Hikaru".
static NSString *inOrder(NSString *name) {
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (NSString *word in [SGLyricsFoldedText(name) componentsSeparatedByString:@" "]) if (![word isEqualToString:@"the"]) [words addObject:looseKey(word, NO)];
    return [[words sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "];
}

// The names' words, without "the".
static NSArray<NSString *> *wordsOf(NSString *name) {
    return [[SGLyricsFoldedText(name) componentsSeparatedByString:@" "] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0 AND SELF != 'the'"]];
}

// "Bob Marley & The Wailers" and "Bob Marley", "Ms. Lauryn Hill" and "Lauryn Hill": one of several joined names, or two words or
// more of a longer name. One word of a name is anybody's: "b key" is not b.
static BOOL nameWithin(NSString *a, NSString *b) {
    for (NSString *x in namesJoinedIn(a)) for (NSString *y in namesJoinedIn(b)) if (inOrder(x).length && [inOrder(x) isEqualToString:inOrder(y)]) return YES;
    NSArray<NSString *> *one = wordsOf(a), *other = wordsOf(b);
    if (one.count > other.count) {
        NSArray<NSString *> *longer = one;
        one = other;
        other = longer;
    }
    for (NSUInteger i = 0; one.count > 1 && i + one.count <= other.count; i++) if ([[other subarrayWithRange:NSMakeRange(i, one.count)] isEqualToArray:one]) return YES;
    return NO;
}

// "晴天 (Jay Chou Cover)", "原唱：周杰伦": somebody else sings it, whoever is named.
static BOOL isCover(NSArray<NSString *> *names) {
    static NSRegularExpression *cover;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cover = pattern(@"\\bcover\\b|originally performed|\\bkaraoke\\b|\\btribute\\b|カラオケ|翻自|翻唱|原唱"); });
    NSString *all = [names componentsJoinedByString:@"\n"];
    return [cover firstMatchInString:all options:0 range:NSMakeRange(0, all.length)] != nil;
}

SGLyricsFit SGLyricsRecordFit(NSArray<NSString *> *titles, NSArray<NSString *> *artists, NSString *title, NSString *artist) {
    // The artist's own record of somebody's song is no cover of it by somebody else.
    BOOL own = NO;
    for (NSString *name in artists) {
        if (!artist.length || ![name isKindOfClass:NSString.class]) continue;
        // In any case: NetEase.m asks with the artist in small letters.
        own |= [name caseInsensitiveCompare:artist] == NSOrderedSame || [name caseInsensitiveCompare:SGLyricsLeadArtist(artist)] == NSOrderedSame;
    }
    if (!own && title.length && artist.length && isCover([titles arrayByAddingObjectsFromArray:artists]) && !isCover(@[title, artist])) return SGLyricsFitNone;
    SGLyricsFit best = titles.count && title.length ? SGLyricsFitNone : SGLyricsFitUnread;
    for (NSString *each in title.length ? titles : @[]) best = MAX(best, SGLyricsTitleFit(each, title));
    if (!best || !artists.count || !artist.length) return best;
    NSString *lead = SGLyricsLeadArtist(artist);
    BOOL unread = NO, readable = NO;
    for (NSString *name in artists) {
        if (![name isKindOfClass:NSString.class]) continue;
        if (SGLyricsOtherScript(name, lead) || SGLyricsOtherScript(lead, name)) unread = YES;
        else {
            readable = YES;
            // "G.E.M.邓紫棋" is G.E.M.; "b key" is not b.
            if (!(isAscii(SGLyricsFoldedText(name)) && isAscii(SGLyricsFoldedText(lead))) && SGLyricsSameArtist(name, lead)) return best;
            if (SGLyricsChineseTitleKey(name).length && [SGLyricsChineseTitleKey(SGLyricsFoldedText(name)) isEqualToString:SGLyricsChineseTitleKey(SGLyricsFoldedText(lead))]) return best;
        }
        // Spotify joins a track's artists with ", ": the first is who the record has to be by.
        if (nameWithin(name, [lead componentsSeparatedByString:@", "].firstObject)) return best;
        if (readAlike(name, lead)) return best;
    }
    if (byLead(artists, leadNames(artist))) return best;
    // Names in two scripts say nothing ("JJ Lin", 林俊杰), so the title has to be the track's (issue #264), and a record that
    // names the artist as the track does goes before it.
    return unread && !readable && best > SGLyricsFitUnread ? SGLyricsFitRead : SGLyricsFitNone;
}

NSArray<NSDictionary *> *SGLyricsBestFirst(NSArray<NSDictionary *> *records, SGLyricsFit least, SGLyricsFit (^fit)(NSDictionary *record), NSInteger (^off)(NSDictionary *record)) {
    NSMutableArray<NSDictionary *> *kept = [NSMutableArray array];
    NSMapTable<NSDictionary *, NSNumber *> *fits = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:0];
    SGLyricsFit best = SGLyricsFitNone;
    for (NSDictionary *record in records) {
        SGLyricsFit each = fit(record);
        if (each < least || each == SGLyricsFitNone) continue;
        best = MAX(best, each);
        [fits setObject:@(each) forKey:record];
        [kept addObject:record];
    }
    // Titles that cannot be compared are taken only when none can.
    if (best > SGLyricsFitUnread) [kept filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *record, id bindings) { return [fits objectForKey:record].integerValue > SGLyricsFitUnread; }]];
    [kept sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSNumber *x = [fits objectForKey:a], *y = [fits objectForKey:b];
        if (![x isEqual:y]) return [y compare:x];
        // By length only where the title is known to be the track's: else the artist's other song could be the nearest.
        return x.integerValue > SGLyricsFitRead && off ? [@(off(a)) compare:@(off(b))] : NSOrderedSame;
    }];
    return kept;
}

static NSString *stringIn(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

NSDictionary<NSString *, NSString *> *SGGeniusSearchQuery(NSString *title, NSString *artist) {
    return @{@"q": [NSString stringWithFormat:@"%@ %@", SGLyricsBareTitle(title), artist], @"per_page": @"10"};
}

NSNumber *SGGeniusSongIn(NSDictionary *response, NSString *title, NSString *artist) {
    if (![response isKindOfClass:NSDictionary.class] || !title.length || !artist.length) return nil;
    // Genius files a song's words under the song; a track with none sung would get them anyway.
    NSSet<NSString *> *version = SGLyricsTitleVersion(title);
    if ([version containsObject:@"instrumental"] || [version containsObject:@"karaoke"]) return nil;
    NSNumber *fallback = nil;
    id sections = response[@"sections"];
    for (NSDictionary *section in [sections isKindOfClass:NSArray.class] ? sections : @[]) {
        id hits = [section isKindOfClass:NSDictionary.class] ? section[@"hits"] : nil;
        for (NSDictionary *hit in [hits isKindOfClass:NSArray.class] ? hits : @[]) {
            NSDictionary *song = [hit isKindOfClass:NSDictionary.class] ? hit[@"result"] : nil;
            if (![song isKindOfClass:NSDictionary.class] || ![song[@"id"] isKindOfClass:NSNumber.class]) continue;
            if ([song[@"instrumental"] isEqual:@YES]) continue;
            NSMutableArray<NSString *> *names = [NSMutableArray array];
            id primaries = song[@"primary_artists"];
            for (NSDictionary *primary in [primaries isKindOfClass:NSArray.class] ? primaries : @[]) {
                NSString *name = [primary isKindOfClass:NSDictionary.class] ? stringIn(primary[@"name"]) : nil;
                if (name) [names addObject:name];
            }
            NSString *candidate = stringIn(song[@"title"]);
            if (!SGLyricsSongRank(title, artist, candidate, names)) continue;
            if ([candidate isEqual:SGLyricsWithoutGuests(candidate)] || [candidate isEqual:title]) return song[@"id"];
            if (!fallback) fallback = song[@"id"];
        }
    }
    return fallback;
}
