// Keep edition words, punctuation-only names and word boundaries; search keys discard all three.
static NSString *coverKey(id name) {
    if (![name isKindOfClass:NSString.class]) return @"";
    NSString *text = [name lowercaseString];
    return [[whitespaceRegex() stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@" "]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

// A release's name as both catalogs agree on it: Apple Music names an EP "X - EP" and a single "X - Single"
// where Spotify names either "X". These are the only release-type words Apple adds to a name.
static NSString *releaseKey(id name) {
    NSString *key = coverKey(name);
    for (NSString *suffix in @[@" - ep", @" - single"])
        if ([key hasSuffix:suffix]) return [key substringToIndex:key.length - suffix.length];
    return key;
}

// A name's words in order, every run of punctuation one gap: Spotify's "Moana (Original Motion Picture
// Soundtrack/Deluxe Edition)" and Apple Music's "Moana (Original Motion Picture Soundtrack) [Deluxe Edition]" are the
// same words, set apart by a slash on one side and brackets on the other.
static NSString *wordsKey(NSString *name) {
    if (![name isKindOfClass:NSString.class]) return @"";
    static NSRegularExpression *apostrophe, *nonWord;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        apostrophe = [NSRegularExpression regularExpressionWithPattern:@"['’]" options:0 error:nil];
        nonWord = [NSRegularExpression regularExpressionWithPattern:@"[^\\p{L}\\p{N}]+" options:0 error:nil];
    });
    NSString *key = [name stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                              locale:nil].lowercaseString;
    // An apostrophe joins its word ("n'" and "n’" both "n"), every other mark parts words.
    key = [apostrophe stringByReplacingMatchesInString:key options:0 range:NSMakeRange(0, key.length) withTemplate:@""];
    key = [nonWord stringByReplacingMatchesInString:key options:0 range:NSMakeRange(0, key.length) withTemplate:@" "];
    return [key stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

// `album` is Spotify's whole name: one that already reads "X - Single" stays apart from Apple's album "X". The same
// words with other punctuation are the same release; a " - Single" or " - EP" still has to be there to count.
static BOOL sameRelease(id record, NSString *album) {
    NSString *name = coverKey(dig(record, @"attributes/name"));
    if ([name isEqual:album] || [releaseKey(name) isEqual:album]) return YES;
    NSString *words = wordsKey(album);
    return words.length && ([wordsKey(name) isEqual:words] || [wordsKey(releaseKey(name)) isEqual:words]);
}

typedef NS_ENUM(NSInteger, SGReleaseKind) {
    SGReleaseUnknown, SGReleaseSingle, SGReleaseEP, SGReleaseAlbum
};

static SGReleaseKind appleKind(id record) {
    NSString *name = coverKey(dig(record, @"attributes/name"));
    if ([name hasSuffix:@" - ep"]) return SGReleaseEP;
    id single = dig(record, @"attributes/isSingle");
    if ([single isEqual:@YES] || [name hasSuffix:@" - single"]) return SGReleaseSingle;
    return [single isEqual:@NO] ? SGReleaseAlbum : SGReleaseUnknown;
}

static BOOL isShortKind(SGReleaseKind kind) {
    return kind == SGReleaseSingle || kind == SGReleaseEP;
}

static BOOL eligibleKind(SGReleaseKind wanted, SGReleaseKind candidate, NSNumber *tracks) {
    if (wanted == SGReleaseSingle) return candidate == SGReleaseSingle;
    if (candidate == SGReleaseSingle) return wanted == SGReleaseUnknown && tracks.integerValue <= 1;
    return wanted != SGReleaseAlbum || candidate != SGReleaseEP;
}

static NSArray *eligibleRecords(NSArray *records, SGReleaseKind kind, NSNumber *tracks) {
    NSMutableArray *eligible = [NSMutableArray array];
    for (id record in records) if (eligibleKind(kind, appleKind(record), tracks)) [eligible addObject:record];
    return eligible;
}

static NSString *joinedCredit(NSString *key) {
    return [key stringByReplacingOccurrencesOfString:@" & " withString:@", "];
}

// Whole-credit normalization for artist display names: folds diacritics, case, width,
// invisible format chars, punctuation and equivalent "&" / "," joiners without splitting
// a multi-artist credit down to its first artist.
static NSString *foldedArtistCredit(id name) {
    if (![name isKindOfClass:NSString.class]) return @"";
    static NSRegularExpression *joiner;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        joiner = [NSRegularExpression regularExpressionWithPattern:@"\\s*(?:&|,)\\s*" options:0 error:nil];
    });
    NSString *text = artistFold(name);
    NSString *separated = [joiner stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@"\n"];
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *part in [separated componentsSeparatedByString:@"\n"]) {
        NSString *clean = plain(part);
        if (clean.length) [parts addObject:clean];
    }
    return [parts componentsJoinedByString:@", "];
}

// Only the feature explicitly named in the song title can be added to or omitted from the credit.
static NSArray<NSString *> *featureAlternates(NSString *credit, NSString *song) {
    if (![song hasSuffix:@")"]) return @[];
    NSRange mark = [song rangeOfString:@"(feat. " options:NSBackwardsSearch];
    if (mark.location == NSNotFound || NSMaxRange(mark) >= song.length - 1) return @[];
    NSString *guest = [song substringWithRange:NSMakeRange(NSMaxRange(mark), song.length - 1 - NSMaxRange(mark))];
    NSString *tail = [@", " stringByAppendingString:guest];
    NSString *with = [credit stringByAppendingString:tail];
    return [credit hasSuffix:tail] ? @[with, [credit substringToIndex:credit.length - tail.length]] : @[with];
}

static BOOL containsSong(id record, NSString *song, NSString *artist) {
    id tracks = dig(record, @"relationships/tracks/data");
    if (![tracks isKindOfClass:NSArray.class]) return NO;
    NSString *title = SGLyricsSimplifiedTitle(song);
    NSString *foldedArtist = foldedArtistCredit(artist);
    for (id track in tracks) {
        NSString *appleTitle = coverKey(dig(track, @"attributes/name"));
        if (!title.length || ![SGLyricsSimplifiedTitle(appleTitle) isEqual:title]) continue;
        NSString *a = joinedCredit(artist), *b = joinedCredit(coverKey(dig(track, @"attributes/artistName")));
        if (b.length && ([a isEqual:b] || [featureAlternates(a, song) containsObject:b] ||
                         [featureAlternates(b, appleTitle) containsObject:a])) return YES;
        if (foldedArtist.length && [foldedArtistCredit(dig(track, @"attributes/artistName")) isEqual:foldedArtist]) return YES;
    }
    return NO;
}

static const NSInteger kYearSlack = 1;

static NSInteger positiveIntegerCount(id value) {
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID() ||
        !isfinite([value doubleValue]) || [value compare:@(NSIntegerMax)] == NSOrderedDescending) return 0;
    NSInteger n = [value integerValue];
    return n > 0 && [value isEqualToNumber:@(n)] ? n : 0;
}

static BOOL hasCompleteTrackList(id record) {
    id tracks = dig(record, @"relationships/tracks/data");
    if (![tracks isKindOfClass:NSArray.class] || ![tracks count]) return NO;
    id next = dig(record, @"relationships/tracks/next");
    if (next && next != NSNull.null && (![next isKindOfClass:NSString.class] || [next length])) return NO;
    NSInteger expected = positiveIntegerCount(dig(record, @"attributes/trackCount"));
    if (expected > 0 && (NSInteger)[tracks count] < expected) return NO;
    return YES;
}

static id explicitCleanPair(NSArray *records, NSNumber *explicit, BOOL *displayOnly) {
    if (displayOnly) *displayOnly = NO;
    if (records.count != 2) return nil;
    id a = records[0], b = records[1];
    id ra = dig(a, @"attributes/contentRating"), rb = dig(b, @"attributes/contentRating");
    if (ra == NSNull.null || rb == NSNull.null) return nil;
    BOOL ratedPair = ([ra isEqual:@"explicit"] && [rb isEqual:@"clean"]) || ([rb isEqual:@"explicit"] && [ra isEqual:@"clean"]);
    BOOL validOrAbsentA = !ra || [ra isEqual:@"explicit"] || [ra isEqual:@"clean"];
    BOOL validOrAbsentB = !rb || [rb isEqual:@"explicit"] || [rb isEqual:@"clean"];
    BOOL absentPair = !ratedPair && (!ra || !rb) && validOrAbsentA && validOrAbsentB;
    if (!ratedPair && !absentPair) return nil;
    NSString *artist = coverKey(dig(a, @"attributes/artistName")), *name = releaseKey(dig(a, @"attributes/name"));
    if (!artist.length || ![artist isEqual:coverKey(dig(b, @"attributes/artistName"))] ||
        !name.length || ![name isEqual:releaseKey(dig(b, @"attributes/name"))]) return nil;
    NSInteger count = positiveIntegerCount(dig(a, @"attributes/trackCount"));
    if (!count || count != positiveIntegerCount(dig(b, @"attributes/trackCount"))) return nil;
    NSInteger ya = releaseDateYear(dig(a, @"attributes/releaseDate")).integerValue;
    NSInteger yb = releaseDateYear(dig(b, @"attributes/releaseDate")).integerValue;
    if (!ya || !yb || labs(ya - yb) > kYearSlack) return nil;
    NSString *va = videoOf(dig(a, @"attributes/editorialVideo")), *vb = videoOf(dig(b, @"attributes/editorialVideo"));
    if (absentPair) {
        if (!va.length || !vb.length || ![va isEqual:vb]) return nil;
        if (displayOnly) *displayOnly = YES;
        return a;
    }
    if (va.length && vb.length && ![va isEqual:vb]) {
        if (ya != yb || ![coverKey(dig(a, @"attributes/name")) isEqual:coverKey(dig(b, @"attributes/name"))]) return nil;
        if (displayOnly) *displayOnly = YES;
        return [ra isEqual:[explicit isEqual:@NO] ? @"clean" : @"explicit"] ? a : b;
    }
    return !va.length && vb.length ? b : a;
}

static NSArray *editionsWithCount(NSArray *records, NSNumber *tracks) {
    NSMutableArray *counted = [NSMutableArray array];
    for (id record in records) if (positiveIntegerCount(dig(record, @"attributes/trackCount")) == tracks.integerValue) [counted addObject:record];
    return counted;
}

// Only strip complete studio edition labels, never arbitrary bracketed words as in a search key.
static NSString *studioBase(NSString *title) {
    static NSRegularExpression *suffix, *excluded;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *label = @"(?:(?:[0-9]{4} )?remaster(?:ed)?|(?:super )?deluxe(?: edition)?|"
                           "[0-9]+(?:st|nd|rd|th) anniversary(?: (?:edition|remaster(?:ed)?|(?:super )?deluxe(?: edition)?))?)";
        suffix = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:
            @"(?: (?:\\(%@\\)|\\[%@\\]|- %@))+$", label, label, label] options:0 error:nil];
        excluded = [NSRegularExpression regularExpressionWithPattern:
            @"\\b(?:live|remix(?:es|ed)?|acoustic|tribute|karaoke|instrumentals?|commentary|soundtracks?|motion picture|single|ep)\\b"
            options:0 error:nil];
    });
    NSString *words = wordsKey(title);
    if ([excluded firstMatchInString:words options:0 range:NSMakeRange(0, words.length)]) return nil;
    NSString *base = [suffix stringByReplacingMatchesInString:title options:0 range:NSMakeRange(0, title.length) withTemplate:@""];
    if ([base containsString:@"("] || [base containsString:@"["] || [base containsString:@" - "]) return nil;
    return wordsKey(base);
}

// An ISRC already identifies the mastering; Apple can omit its year on the same anniversary set.
static NSString *recordingEdition(NSString *name) {
    NSString *words = wordsKey(name);
    return [words stringByReplacingOccurrencesOfString:@" (?:[0-9]{4} )?remaster(?:ed)?$" withString:@" remaster"
                                              options:NSRegularExpressionSearch range:NSMakeRange(0, words.length)];
}

static BOOL hasShortRelease(NSArray *records, NSString *album) {
    for (id record in records)
        if (isShortKind(appleKind(record)) && sameRelease(record, album)) return YES;
    return NO;
}

// Check the unfiltered set: a disallowed single can still make a bare title ambiguous.
static BOOL permitsStudioCover(SGReleaseKind kind, NSString *album, NSArray *records) {
    if (isShortKind(kind)) return NO;
    if (kind == SGReleaseAlbum) return YES;
    NSString *base = studioBase(album);
    if (!base.length) return NO;
    if (![base isEqual:wordsKey(album)]) return YES;
    return !hasShortRelease(records, album);
}

// Apple can date a reissue to the original studio release. Only the exact, still
// reissue can establish that earlier year; a sibling's date alone never can.
static NSNumber *originalStudioYear(NSArray *records, NSString *album, NSString *artist, NSNumber *tracks, NSNumber *year) {
    if (!year.integerValue || !artist.length) return nil;
    NSString *base = studioBase(album);
    if (!base.length || [base isEqual:wordsKey(album)]) return nil;
    NSNumber *original = nil;
    for (id record in records) {
        if (appleKind(record) != SGReleaseAlbum || !sameRelease(record, album) ||
            ![coverKey(dig(record, @"attributes/artistName")) isEqual:artist]) continue;
        NSString *name = coverKey(dig(record, @"attributes/name"));
        if (![studioBase(name) isEqual:base] || videoOf(dig(record, @"attributes/editorialVideo"))) return nil;
        NSInteger count = positiveIntegerCount(dig(record, @"attributes/trackCount"));
        if (tracks.integerValue && count != tracks.integerValue) return nil;
        NSNumber *date = releaseDateYear(dig(record, @"attributes/releaseDate"));
        if (!date.integerValue || date.integerValue >= year.integerValue || (original && ![original isEqual:date])) return nil;
        original = date;
    }
    return original;
}

// Borrow only the picture. A plain studio release outranks expanded sets; competing
// copies of the same title still have to resolve without using motion as evidence.
static id studioCover(NSArray *records, NSString *album, NSString *artist, NSNumber *year,
                      NSString *song, BOOL recording, NSNumber *explicit) {
    NSString *base = studioBase(album);
    if (!base.length || !artist.length || [artist isEqual:@"various artists"]) return nil;
    NSMutableDictionary<NSString *, NSMutableArray *> *groups = [NSMutableDictionary dictionary];
    for (id record in records) {
        NSString *name = coverKey(dig(record, @"attributes/name"));
        if (appleKind(record) != SGReleaseAlbum ||
            ![coverKey(dig(record, @"attributes/artistName")) isEqual:artist]) continue;
        if (![studioBase(name) isEqual:base]) continue;
        id rawDate = dig(record, @"attributes/releaseDate");
        NSNumber *date = releaseDateYear(rawDate);
        if (rawDate && !date.integerValue) continue;
        if (year.integerValue && date && ![year isEqual:date]) continue;
        if (sameRelease(record, album)) continue;
        if ((!year.integerValue || !date) && !recording && !(song.length && containsSong(record, song, artist))) continue;
        NSString *key = wordsKey(name);
        if (!groups[key]) groups[key] = [NSMutableArray array];
        [groups[key] addObject:record];
    }
    id chosen = nil, plainRelease = nil;
    for (NSString *key in groups) {
        NSArray *group = groups[key];
        id candidate = group.count == 1 ? group.firstObject : explicitCleanPair(group, explicit, NULL);
        if (!candidate) {
            if ([key isEqual:base]) return nil;
            chosen = NSNull.null;
            continue;
        }
        if (!videoOf(dig(candidate, @"attributes/editorialVideo"))) continue;
        if ([key isEqual:base]) plainRelease = candidate;
        else chosen = chosen ? NSNull.null : candidate;
    }
    return plainRelease ?: (chosen == NSNull.null ? nil : chosen);
}

// `withSingles` is the last resort, once neither the album nor the song found a release in a final result. `tracks` is
// Spotify's track count for the album, nil when unknown. `several` (when given) is set when more than one release had
// the title: the answer then belongs to Spotify's edition, not to the title.
static NSString *coverVideo(NSArray *records, NSString *album, NSString *artist, NSString *song, BOOL withSingles, NSNumber *tracks, NSNumber *explicit,
                            NSUInteger *matches, BOOL *several, NSArray **ambiguous) {
    if (ambiguous) *ambiguous = nil;
    NSString *singleVideo = nil, *foldedSingleVideo = nil;
    NSMutableArray *found = [NSMutableArray array], *foldedFound = [NSMutableArray array];
    NSUInteger singles = 0, foldedSingles = 0;
    NSString *foldedArtist = song.length ? @"" : foldedArtistCredit(artist);
    for (id record in records) {
        if (!sameRelease(record, album)) continue;
        SGReleaseKind kind = appleKind(record);
        id recordArtist = dig(record, @"attributes/artistName");
        BOOL exact = song.length ? containsSong(record, song, artist)
                                 : [coverKey(recordArtist) isEqual:artist];
        BOOL folded = !exact && !song.length && foldedArtist.length && [foldedArtistCredit(recordArtist) isEqual:foldedArtist];
        if (![album hasSuffix:@" - single"] && (kind == SGReleaseSingle || (song.length && kind == SGReleaseUnknown))) {
            if (withSingles && kind == SGReleaseSingle && [coverKey(dig(record, @"attributes/name")) hasSuffix:@" - single"]) {
                if (exact) { singles++; singleVideo = videoOf(dig(record, @"attributes/editorialVideo")); }
                else if (folded) { foldedSingles++; foldedSingleVideo = videoOf(dig(record, @"attributes/editorialVideo")); }
            }
            continue;
        }
        if (exact) [found addObject:record];
        else if (folded) [foldedFound addObject:record];
    }
    if (!found.count && foldedFound.count) [found setArray:foldedFound];
    // Neither a shared recording nor a shared name makes one moving release the right one. Spotify's track count can:
    // Apple has Bruno Mars' "Doo-Wops & Hooligans" with Spotify's ten tracks (moving) and with two bonus tracks (still).
    if (found.count > 1 && several) *several = YES;
    if (found.count > 1) {
        NSArray *eligible = tracks.integerValue > 0 ? editionsWithCount(found, tracks) : found;
        id winner = eligible.count == 1 ? eligible.firstObject : explicitCleanPair(eligible, explicit, NULL);
        if (winner) [found setArray:@[winner]];
        else if (ambiguous && eligible.count > 1) *ambiguous = eligible;
    }
    *matches = found.count;
    if (found.count > 1) return nil;
    if (found.count) return videoOf(dig(found.firstObject, @"attributes/editorialVideo"));
    // Only a moving single counts: a still one could be a lead single that hides the album's identifier lookup.
    if (singles == 1 && singleVideo) { *matches = 1; return singleVideo; }
    if (!singles && foldedSingles == 1 && foldedSingleVideo) { *matches = 1; return foldedSingleVideo; }
    return nil;
}
