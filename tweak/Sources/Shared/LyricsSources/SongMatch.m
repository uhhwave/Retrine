// Whether a song a catalog offers is the track playing, for the searches that answer with whole songs
// and no id to match on: Genius's (Genius.m, LyricsMeanings/Meanings.m) and LRCLIB's (LrcLib.m). Genius's
// search is here too, since both of its askers share it.
#import "Core/SGCore.h"
#import "LyricsSources.h"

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
    static NSCharacterSet *kept;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ kept = NSCharacterSet.alphanumericCharacterSet; });
    NSString *plain = [text stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                                locale:nil];
    NSMutableString *out = [NSMutableString stringWithCapacity:plain.length];
    BOOL space = NO;
    for (NSUInteger i = 0; i < plain.length; i++) {
        unichar c = [plain characterAtIndex:i];
        if (c == '\'' || c == 0x2019 || c == 0x2018 || c == '`') continue;
        if ([kept characterIsMember:c]) {
            if (space && out.length) [out appendString:@" "];
            space = NO;
            [out appendFormat:@"%C", c];
        } else {
            space = YES;
        }
    }
    return out;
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

// Read the annotations themselves: "Live Forever (Live)" still has a version.
static NSSet *titleParts(NSString *title, NSMutableSet *names) {
    static NSRegularExpression *annotations, *packaging;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        annotations = [NSRegularExpression regularExpressionWithPattern:@"[(\\[（【]([^)\\]）】]+)[)\\]）】]|\\s+[-–—]\\s+((?:(?!\\s+[-–—]\\s+)[^(\\[（【])+)" options:0 error:nil];
        packaging = [NSRegularExpression regularExpressionWithPattern:@"\\b(?:remaster(?:ed)?|ost|soundtrack|drama)\\b|리마스터|드라마|^from " options:0 error:nil];
    });
    title = SGLyricsWithoutGuests(title);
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
    return version;
}

NSSet<NSString *> *SGLyricsTitleVersion(NSString *title) {
    return titleParts(title, nil);
}

BOOL SGLyricsSameTitle(NSString *first, NSString *second) {
    if (![first isKindOfClass:NSString.class] || ![second isKindOfClass:NSString.class]) return NO;
    NSMutableSet *left = [NSMutableSet set], *right = [NSMutableSet set];
    NSSet *version = titleParts(first, left);
    return [version isEqualToSet:titleParts(second, right)] && [left intersectsSet:right];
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
    NSMutableSet *names = [NSMutableSet set];
    NSString *run = @"";
    for (NSString *part in [SGLyricsLeadArtist(artist) componentsSeparatedByString:@", "]) {
        run = run.length ? [run stringByAppendingFormat:@" %@", part] : part;
        addNames(names, run);
    }
    return names;
}

// A catalog writes several artists as one name, joined by punctuation ("A & B", "A/B", "A; B", "A, B") or a
// word ("A and B", "A x B"), in either order; LRCLIB has every one of these. Lowercase " x " only: " X " ends
// Lil Nas X.
static NSArray<NSString *> *namesJoinedIn(NSString *name) {
    NSMutableString *split = [name mutableCopy];
    for (NSString *joiner in @[@"&", @"/", @";", @"+", @"•", @",", @" and ", @" with ", @" vs ", @" vs. "]) {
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
