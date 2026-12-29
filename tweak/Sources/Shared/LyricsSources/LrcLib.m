// LRCLIB, the floor of the order. It is an open library with no key and no catalog to license, so
// it holds what the rest cannot: the tracks Apple's word by word program never reached, and the
// ones Musixmatch may show nobody. It mostly times lines and not words, which is the whole point of
// putting it last — the estimate inside a line is still a sweep, where Spotify's own lyrics only
// scroll. A record someone has timed by the word carries a Lyricsfile too (Lyricsfile.m), read first.
//
// Its /api/get wants the length to agree almost exactly and answers 404 otherwise, so a miss falls
// back to /api/search, which answers with whole recordings to pick the closest of. LRCLIB asks that
// clients say who they are, and the mod does.
#import "Core/SGCore.h"
#import "LyricsSources.h"
#import "LyricsWordMatch.h"

static NSString *const kGet = @"https://lrclib.net/api/get";
static NSString *const kSearch = @"https://lrclib.net/api/search";
// Line timing is only worth taking from a recording of about the same length as the one playing.
static const NSInteger kLengthSlack = 4;
static const NSTimeInterval kLookupHeadStart = 2;
static const NSUInteger kMostTimedRows = 4000;

static NSDictionary<NSString *, NSString *> *headers(void) {
    return @{@"User-Agent": @"Retrine " @SG_VERSION};
}

// Bound transport before JSON allocation, and each sheet before ranking or LRC conversion.
static void getJSON(SGLyricsRequestContext *context, NSURL *url, BOOL allowNotFound, id (^transform)(id), void (^done)(id)) {
    SGLyricsSourceRequestIn(context, url, headers(), nil, ^(NSData *data, NSInteger status) {
        if (context.cancelled) return;
        SGLyricsTransform(^id {
            if (context.cancelled) return nil;
            if (status == 404 && !allowNotFound) [context noteFailure:YES];
            id reply = status == 200 && data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if (status == 200 && !reply) [context noteFailure:YES];
            return transform(reply);
        }, ^(id value) { if (!context.cancelled) done(value); });
    });
}

static BOOL boundedSheet(id text) {
    if (![text isKindOfClass:NSString.class]) return YES;
    if ([text length] > 256 * 1024 || [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 256 * 1024) return NO;
    __block NSUInteger lines = 0;
    [text enumerateSubstringsInRange:NSMakeRange(0, [text length])
                            options:NSStringEnumerationByLines | NSStringEnumerationSubstringNotRequired
                         usingBlock:^(NSString *line, NSRange range, NSRange enclosing, BOOL *stop) {
        if (++lines > kMostTimedRows) *stop = YES;
    }];
    return lines <= kMostTimedRows;
}

static BOOL boundedRecord(id record) {
    return [record isKindOfClass:NSDictionary.class] &&
        boundedSheet(record[@"syncedLyrics"]) && boundedSheet(record[@"plainLyrics"]);
}

// A record's length in seconds, or 0 for none: the bounds above say nothing about it, and a record
// whose duration is null spells that length as NSNull.
static NSInteger secondsIn(id record) {
    double seconds;
    return [record isKindOfClass:NSDictionary.class] && SGLyricsNumber(record[@"duration"], &seconds)
        ? (NSInteger)seconds : 0;
}

// [00:34.30] Look — the timestamp in minutes, seconds and hundredths, or thousandths where a line
// carries three digits (SGLyricsLRCStamp in LyricsSources.h). A line may be stamped more than once when
// it is sung more than once, and the tags LRC opens with ([ar:…], [length:…]) are not timestamps, so
// they fall out on their own.
static NSArray<SGKaraokeLine *> *linesFromLRC(NSString *lrc, BOOL strict) {
    if (!boundedSheet(lrc)) return nil;
    NSRegularExpression *stamp = SGLyricsLRCStamp();
    NSMutableArray<NSDictionary *> *stamped = [NSMutableArray array];
    BOOL hasText = NO;
    NSArray<NSString *> *rows = [lrc componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    NSInteger offsetMs = SGLyricsLRCOffsetMs(rows);
    for (NSString *raw in rows) {
        NSString *row = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSArray<NSTextCheckingResult *> *found = [stamp matchesInString:row options:0 range:NSMakeRange(0, row.length)];
        // Only the stamps a line opens with are its own; one further in is part of the words.
        NSUInteger end = 0;
        NSMutableArray<NSNumber *> *at = [NSMutableArray array];
        for (NSTextCheckingResult *match in found) {
            if (!SGLyricsLRCContinuesPrefix(row, end, match)) break;
            if (strict && [[row substringWithRange:[match rangeAtIndex:2]] integerValue] >= 60) return nil;
            end = NSMaxRange(match.range);
            if (stamped.count + at.count >= kMostTimedRows) return nil;
            [at addObject:@(SGLyricsLRCStampMs(row, match))];
        }
        if (!at.count) {
            if (strict && row.length && [row rangeOfString:@"^\\[[a-zA-Z]+:[^\\]]*\\]$" options:NSRegularExpressionSearch].location == NSNotFound)
                return nil;
            continue;
        }
        NSString *text = [row substringFromIndex:end];
        if (strict && [text containsString:@"<"]) {
            text = [text stringByReplacingOccurrencesOfString:@"<[0-9]{1,3}:[0-5][0-9](?:[.:][0-9]{1,3})?>" withString:@""
                options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)];
            if ([text rangeOfString:@"<(?:[0-9]+:|/?[a-zA-Z]+[ >])" options:NSRegularExpressionSearch].location != NSNotFound) return nil;
        }
        text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (text.length) hasText = YES;
        for (NSNumber *ms in at) [stamped addObject:@{@"ms": ms, @"text": text}];
    }
    if (!stamped.count || (strict && !hasText)) return nil;
    [stamped sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"ms"] compare:b[@"ms"]];
    }];
    // The empty rows stay in: they are the breaks, and each one is the end of the line before it.
    NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (NSDictionary *row in stamped) {
        NSInteger start = MAX(0, [row[@"ms"] integerValue] - offsetMs);
        if (start > SGKaraokeMaxTimeMs) return nil;
        [starts addObject:@(start)];
        [texts addObject:row[@"text"]];
    }
    return SGKaraokeEstimatedLines(starts, texts);
}

// Without word sync a record's Lyricsfile only repeats its LRC's line times, so it is not read.
// Whether a record has words to read: it says it times them, and it is not an instrumental.
static BOOL timesWords(NSDictionary *record) {
    return [record isKindOfClass:NSDictionary.class] && [record[@"hasWordSync"] isEqual:@YES] &&
        !([record[@"instrumental"] isKindOfClass:NSNumber.class] && [record[@"instrumental"] boolValue]);
}

SGLyricsResult *SGLyricsLRCResult(NSString *lrc) {
    return SGLyricsResultWithLines([lrc isKindOfClass:NSString.class] ? linesFromLRC(lrc, NO) : nil, nil);
}

SGLyricsResult *SGLyricsStrictLRCResult(NSString *lrc) {
    return SGLyricsResultWithLines(linesFromLRC(lrc, YES), nil);
}

SGLyricsResult *SGLyricsPlainResult(NSArray<NSString *> *rows) {
    NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (NSString *row in rows) {
        [starts addObject:@0];
        [texts addObject:row.length ? row : @"♪"];
    }
    SGLyricsResult *result = [SGLyricsResult new];
    result.starts = starts;
    result.texts = texts;
    result.karaokeLines = SGKaraokeStaticLines(texts);
    return result;
}

// wordLines: the record's Lyricsfile as lines, nil when it has none that reads.
static SGLyricsResult *resultFrom(NSDictionary *record, NSArray<SGKaraokeLine *> *wordLines) {
    if (!boundedRecord(record)) return nil;
    SGLyricsResult *result;
    if ([record[@"instrumental"] isKindOfClass:NSNumber.class] && [record[@"instrumental"] boolValue]) {
        result = [SGLyricsResult new];
        result.instrumental = YES;
    } else {
        result = SGLyricsResultWithLines(wordLines, nil);
        if (!result) {
            result = SGLyricsLRCResult(record[@"syncedLyrics"]);
        }
        if (!result.karaokeLines.count) result = SGLyricsPlainTextResult(record[@"plainLyrics"], @"LRCLIB");
        if (!result.karaokeLines.count) return nil;
    }
    result.provider = @"LRCLIB";
    result.pageProvider = @"LRCLIB";
    return result;
}

SGLyricsResult *SGLrcLibRecordResult(NSDictionary *record) {
    return resultFrom(record, timesWords(record) ? SGLyricsfileLines(record[@"lyricsfile"]) : nil);
}

static BOOL isLrcLibNotFound(id reply) {
    if (![reply isKindOfClass:NSDictionary.class]) return NO;
    id name = reply[@"name"];
    if (![name isKindOfClass:NSString.class] || ![name isEqualToString:@"TrackNotFound"]) return NO;
    id code = reply[@"statusCode"] ?: reply[@"code"];
    return !code || ([code isKindOfClass:NSNumber.class] && [code integerValue] == 404);
}

static BOOL emptyLyricField(id value) {
    if (!value || value == NSNull.null) return YES;
    return [value isKindOfClass:NSString.class] &&
        ![(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length;
}

static BOOL confirmedEmptyRecord(NSDictionary *record, NSString *identifier) {
    if (!boundedRecord(record) || ![SGLyricsDecimalID(record[@"id"]) isEqualToString:identifier]) return NO;
    return record[@"syncedLyrics"] != nil && record[@"plainLyrics"] != nil &&
        emptyLyricField(record[@"syncedLyrics"]) && emptyLyricField(record[@"plainLyrics"]) &&
        emptyLyricField(record[@"lyricsfile"]);
}

void SGLrcLibGetID(NSNumber *recordID, void (^done)(SGLyricsResult *result)) {
    SGLrcLibGetIDIn(nil, recordID, done);
}
void SGLrcLibGetIDIn(SGLyricsRequestContext *context, NSNumber *recordID, void (^done)(SGLyricsResult *result)) {
    NSString *identifier = SGLyricsDecimalID(recordID);
    if (!identifier.length) { done(nil); return; }
    NSURL *url = [NSURL URLWithString:[kGet stringByAppendingFormat:@"/%@", identifier]];
    SGLyricsSourceRequestIn(context, url, headers(), nil, ^(NSData *data, NSInteger status) {
        if (context.cancelled) return;
        SGLyricsTransform(^id {
            if (context.cancelled) return nil;
            id reply = (status == 200 || status == 404) && data.length
                ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if (status == 404) {
                if (isLrcLibNotFound(reply)) context.definiteMiss = YES;
                else [context noteFailure:YES];
                return nil;
            }
            if (status != 200 || ![reply isKindOfClass:NSDictionary.class]) {
                [context noteFailure:YES];
                return nil;
            }
            SGLyricsResult *result = SGLrcLibRecordResult(reply);
            if (!result) {
                if (confirmedEmptyRecord(reply, identifier)) context.definiteMiss = YES;
                else [context noteFailure:YES];
            }
            return result;
        }, ^(id value) { if (!context.cancelled) done(value); });
    });
}

// Search is for a person choosing a recording: keep different lengths, and show the closest first
// within each timing kind. A malformed record has nothing useful to choose and is left out.
static NSArray<NSDictionary *> *searchRecords(id reply, NSInteger seconds) {
    NSMutableArray<NSDictionary *> *records = [NSMutableArray array];
    NSUInteger read = 0;
    for (id raw in [reply isKindOfClass:NSArray.class] ? reply : @[]) {
        if (read++ >= 100) break;
        if (!boundedRecord(raw)) continue;
        id identifier = raw[@"id"];
        if (![identifier isKindOfClass:NSNumber.class] || !SGLyricsDecimalID(identifier).length || [identifier longLongValue] <= 0) continue;
        double duration = 0;
        if (!SGLyricsNumber(raw[@"duration"], &duration)) duration = 0;
        if (!isfinite(duration) || duration < 0 || duration > 86400) duration = 0;
        BOOL synced = [raw[@"syncedLyrics"] isKindOfClass:NSString.class] && [raw[@"syncedLyrics"] length];
        BOOL instrumental = [raw[@"instrumental"] isKindOfClass:NSNumber.class] && [raw[@"instrumental"] boolValue];
        [records addObject:@{@"id": identifier, @"title": SGLyricsString(raw[@"trackName"], 4096) ?: @"",
                             @"artist": SGLyricsString(raw[@"artistName"], 4096) ?: @"",
                             @"album": SGLyricsString(raw[@"albumName"], 4096) ?: @"", @"seconds": @(duration),
                             @"synced": @(synced), @"instrumental": @(instrumental), @"record": raw}];
    }
    [records sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        if ([a[@"synced"] boolValue] != [b[@"synced"] boolValue]) return [a[@"synced"] boolValue] ? NSOrderedAscending : NSOrderedDescending;
        if (seconds <= 0) return NSOrderedSame;
        double off = fabs([a[@"seconds"] doubleValue] - seconds), wasOff = fabs([b[@"seconds"] doubleValue] - seconds);
        return off < wasOff ? NSOrderedAscending : off > wasOff ? NSOrderedDescending : NSOrderedSame;
    }];
    return records.count > 20 ? [records subarrayWithRange:NSMakeRange(0, 20)] : [records copy];
}

void SGLrcLibSearch(NSString *title, NSString *artist, NSInteger seconds, void (^done)(NSArray<NSDictionary *> *records)) {
    void (^search)(void) = ^{
        if (!title.length && !artist.length) { done(@[]); return; }
        NSMutableDictionary *query = [NSMutableDictionary dictionary];
        if (title.length) query[@"track_name"] = title;
        if (artist.length) query[@"artist_name"] = artist;
        SGLyricsRequestContext *context = [SGLyricsRequestContext new];
        context.userInitiated = YES;
        getJSON(context, SGLyricsURL(kSearch, query), NO, ^id(id reply) { return searchRecords(reply, seconds); }, done);
    };
    if (NSThread.isMainThread) search();
    else dispatch_async(dispatch_get_main_queue(), search);
}

static NSString *stringIn(NSDictionary *record, NSString *key) {
    id value = record[key];
    return [value isKindOfClass:NSString.class] ? value : @"";
}

// A record's words with no times.
static NSString *wordsOf(NSDictionary *record) {
    NSString *plain = stringIn(record, @"plainLyrics");
    if (plain.length) return plain;
    NSString *synced = stringIn(record, @"syncedLyrics");
    return [synced stringByReplacingOccurrencesOfString:@"\\[[0-9:.]+\\]" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, synced.length)];
}

static NSArray<NSString *> *rowsOf(NSString *text) {
    return [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
}

// One copy of the track, and what it is weighed by.
@interface SGLrcLibCopy : NSObject
@property (nonatomic, strong) NSDictionary *record;
@property (nonatomic, copy) NSString *words;     // letters and digits alone, to count the copies that say the same
@property (nonatomic) BOOL worded, synced, masked;
@property (nonatomic) NSInteger off;             // seconds from the track's length
@property (nonatomic) NSUInteger agreeing;       // copies with these words, itself included
@property (nonatomic) NSUInteger length;
@end
@implementation SGLrcLibCopy
@end

static NSArray<SGLrcLibCopy *> *copiesOf(NSArray<NSDictionary *> *records, NSInteger seconds) {
    NSMutableArray<SGLrcLibCopy *> *copies = [NSMutableArray array];
    NSCountedSet<NSString *> *said = [NSCountedSet set];
    NSCharacterSet *others = NSCharacterSet.alphanumericCharacterSet.invertedSet;
    for (NSDictionary *record in records) {
        SGLrcLibCopy *copy = [SGLrcLibCopy new];
        NSString *words = wordsOf(record);
        copy.record = record;
        copy.words = [[words.lowercaseString componentsSeparatedByCharactersInSet:others] componentsJoinedByString:@""];
        copy.worded = timesWords(record);
        copy.synced = stringIn(record, @"syncedLyrics").length > 0;
        copy.masked = SGLyricsMaskedWords(rowsOf(words)) > 0;
        // A record without a length is the farthest off: nothing says it is not a stub.
        NSInteger length = secondsIn(record);
        copy.off = seconds <= 0 ? 0 : length > 0 ? labs(length - seconds) : NSIntegerMax;
        copy.length = copy.synced ? stringIn(record, @"syncedLyrics").length : words.length;
        if (copy.words.length) [said addObject:copy.words];
        [copies addObject:copy];
    }
    for (SGLrcLibCopy *copy in copies) copy.agreeing = [said countForObject:copy.words];
    return copies;
}

// How good a copy is for the track: words timed beat lines timed, which beat untimed. Then one with no word starred out, the
// closest length and the text most copies share. The longest text comes last: with no length to go on, the search will happily
// rank a seventeen second stub of a song above the song.
static BOOL better(SGLrcLibCopy *copy, SGLrcLibCopy *best) {
    if (!best) return YES;
    if (copy.worded != best.worded) return copy.worded;
    if (copy.synced != best.synced) return copy.synced;
    if (copy.masked != best.masked) return best.masked;
    if (copy.off != best.off) return copy.off < best.off;
    if (copy.agreeing != best.agreeing) return copy.agreeing > best.agreeing;
    return copy.length > best.length;
}

// The search ranks by its own lights, and its first hit is often another song of the artist's or the
// song by someone else, so a record has to be the track (SongMatch.m) before its timing counts. The
// artists are written as one name, joined however the uploader's tags had them.
static NSArray<NSDictionary *> *matching(id found, NSString *title, NSString *artist, NSInteger seconds) {
    NSMutableArray<NSDictionary *> *records = [NSMutableArray array];
    NSUInteger read = 0;
    for (NSDictionary *record in [found isKindOfClass:NSArray.class] ? found : @[]) {
        if (read++ >= 100) break;
        if (!boundedRecord(record)) continue;
        NSInteger length = secondsIn(record);
        if (seconds > 0 && length > 0 && labs(length - seconds) > kLengthSlack) continue;
        NSString *artists = [record[@"artistName"] isKindOfClass:NSString.class] ? record[@"artistName"] : @"";
        if (![record[@"trackName"] isKindOfClass:NSString.class] || !artists.length ||
            ![SGLyricsTitleVersion(record[@"trackName"]) isEqualToSet:SGLyricsTitleVersion(title)] ||
            SGLyricsRecordFit(@[record[@"trackName"]], @[artists], title, artist) < SGLyricsFitRead) continue;
        [records addObject:record];
    }
    return records;
}

static SGLrcLibCopy *bestOf(NSArray<SGLrcLibCopy *> *copies) {
    SGLrcLibCopy *best = nil;
    for (SGLrcLibCopy *copy in copies) if (better(copy, best)) best = copy;
    return best;
}

static NSArray<NSString *> *foldedWords(NSArray<NSString *> *rows) {
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (NSString *row in rows) {
        NSString *folded = SGLyricsFoldedText(row);
        if (!folded.length) continue;
        for (NSString *word in [folded componentsSeparatedByString:@" "]) {
            if (word.length) [words addObject:word];
        }
    }
    return words;
}

static BOOL areOtherSongs(NSArray<NSString *> *aRows, NSArray<NSString *> *bRows) {
    NSArray<NSString *> *aWords = foldedWords(aRows), *bWords = foldedWords(bRows);
    if (aWords.count >= 14 && bWords.count >= 14) {
        NSMutableSet<NSString *> *aRuns = [NSMutableSet set], *bRuns = [NSMutableSet set];
        for (NSUInteger i = 0; i + 2 < aWords.count; i++)
            [aRuns addObject:[NSString stringWithFormat:@"%@ %@ %@", aWords[i], aWords[i + 1], aWords[i + 2]]];
        for (NSUInteger i = 0; i + 2 < bWords.count; i++)
            [bRuns addObject:[NSString stringWithFormat:@"%@ %@ %@", bWords[i], bWords[i + 1], bWords[i + 2]]];
        NSUInteger smaller = MIN(aRuns.count, bRuns.count);
        if (smaller >= 12) {
            NSUInteger shared = 0;
            for (NSString *run in aRuns) if ([bRuns containsObject:run]) shared++;
            return shared * 10 < smaller;
        }
    }
    NSSet<NSString *> *a = [NSSet setWithArray:aWords], *b = [NSSet setWithArray:bWords];
    NSUInteger smaller = MIN(a.count, b.count);
    if (smaller < 12) return NO;
    NSUInteger shared = 0;
    for (NSString *word in a) if ([b containsObject:word]) shared++;
    return shared * 4 < smaller;
}

// Whether the copy has another song's words: two or more copies share a text, more than share this one's, and it is not even
// near theirs. A copy with a few words or lines of its own is no such one, and its timing is worth having.
static BOOL isOtherSong(SGLrcLibCopy *copy, NSArray<SGLrcLibCopy *> *copies) {
    SGLrcLibCopy *most = nil;
    for (SGLrcLibCopy *each in copies) if (each.agreeing > most.agreeing) most = each;
    if (most.agreeing < 2 || most.agreeing <= copy.agreeing) return NO;
    return areOtherSongs(rowsOf(wordsOf(copy.record)), rowsOf(wordsOf(most.record)));
}

// The best of the records as a result, on the transport worker. A record's words count only once
// its Lyricsfile reads, so the best that says it times words is read first, and one whose file cannot be read is
// weighed again on its LRC alone, until the best is one with words read or one without.
static SGLyricsResult *resultOf(NSArray<NSDictionary *> *records, NSInteger seconds) {
    NSMutableArray<SGLrcLibCopy *> *left = [copiesOf(records, seconds) mutableCopy];
    NSArray<SGLrcLibCopy *> *all = [left copy];
    NSArray<SGKaraokeLine *> *worded = nil;
    SGLrcLibCopy *top;
    while ((top = bestOf(left))) {
        if (isOtherSong(top, all)) {
            SGLog(@"lrclib: record %@ has other words than most copies of the song", top.record[@"id"]);
            [left removeObject:top];
            continue;
        }
        if (!top.worded || (worded = SGLyricsfileLines(top.record[@"lyricsfile"]))) break;
        SGLog(@"lrclib: unreadable timed Lyricsfile");
        top.worded = NO;
    }
    return resultFrom(top.record, worded);
}

// Which of two answers to hand on: the finer timed, `first` when they are timed alike or the other has another song's words.
static SGLyricsResult *finer(SGLyricsResult *first, SGLyricsResult *second) {
    if (!first || !second) return first ?: second;
    if (first.texts.count && second.texts.count && areOtherSongs(first.texts, second.texts)) return first;
    if (second.wordTimed != first.wordTimed) return second.wordTimed ? second : first;
    return second.synced && !first.synced ? second : first;
}

static NSString *kindOf(SGLyricsResult *result) {
    return !result ? @"nothing" : result.instrumental ? @"an instrumental"
         : result.synced ? [NSString stringWithFormat:@"%lu %@ lines", (unsigned long)result.karaokeLines.count, result.wordTimed ? @"word timed" : @"timed"]
         : [NSString stringWithFormat:@"%lu untimed lines", (unsigned long)result.texts.count];
}

SGLyricsAsk SGLrcLibCopiesAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    NSString *title = query.title, *artist = query.artist;
    NSInteger seconds = query.seconds;
    if (!title.length || !artist.length) { done(nil); return; }
    NSURL *url = SGLyricsURL(kSearch, @{@"track_name":title, @"artist_name":artist});
    getJSON(query.requestContext, url, NO, ^id(id found) {
        if (![found isKindOfClass:NSArray.class]) [query.requestContext noteFailure:YES];
        NSMutableArray *whole = [NSMutableArray array];
        for (NSDictionary *record in matching(found, title, artist, seconds)) {
            NSString *plain = record[@"plainLyrics"];
            if (![plain isKindOfClass:NSString.class] || !plain.length ||
                SGLyricsMaskedWords(rowsOf(plain))) continue;
            [whole addObject:record];
        }
        return resultOf(whole, seconds);
    }, done);
};

// The exact lookup gives one copy, which can be timed by line alone while others of the same recording are timed by word. With
// Prefer word-by-word timing they are searched for then: first by every name at once, which finds copies filed under the album
// and more, then without the album, which holds back those filed under another one.
SGLyricsAsk SGLrcLibAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ SGLrcLibAsk(query, done); }); return; }
    if (!query.title.length || !query.artist.length) {
        SGLog(@"lrclib: no names to search");
        done(nil);
        return;
    }
    BOOL words = query.preferWords || SGFlag(SGKeyLyricsPreferWordTiming, NO);
    void (^soFar)(SGLyricsResult *) = query.soFar;
    NSString *title = query.title, *artist = query.artist, *album = query.album;
    NSInteger seconds = query.seconds;
    SGLyricsRequestContext *parent = query.requestContext;
    NSDictionary<NSString *, NSString *> *names = @{@"track_name": title, @"artist_name": artist};
    NSMutableDictionary<NSString *, NSString *> *filed = [names mutableCopy];
    if (album.length) filed[@"album_name"] = album;
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *searches = [NSMutableArray arrayWithObject:filed];
    if (words && album.length) {
        [searches setArray:@[@{@"q": [@[title, artist, album] componentsJoinedByString:@" "]}, names]];
    }

    // Main queue only. `best`: the finest answer so far. `out`: requests on their way.
    __block SGLyricsResult *best = nil;
    __block NSUInteger out = 0;
    __block BOOL over = NO, searching = NO, hadEmptySearch = NO, hadNonEmptySearch = NO, searchFailed = NO;
    __block void (^searchNext)(void) = nil;
    __block dispatch_source_t headStart = nil;
    void (^stop)(void) = ^{
        over = YES;
        searchNext = nil;
        if (headStart) {
            dispatch_source_cancel(headStart);
            headStart = nil;
        }
    };
    if (parent) [parent onCancel:^{
        if (NSThread.isMainThread) stop();
        else dispatch_async(dispatch_get_main_queue(), stop);
    }];
    if (over || parent.cancelled) return;
    void (^answer)(void) = ^{
        stop();
        if (!best && !parent.failed) {
            if (searchFailed) [parent noteFailure:YES];
            else if (hadNonEmptySearch) parent.definiteMiss = YES;
            else if (hadEmptySearch) parent.emptyNameSearch = SGLrcLibAsk;
        }
        done(best);
    };
    void (^search)(void) = ^{
        searching = YES;
        out++;
        NSDictionary<NSString *, NSString *> *by = searches.firstObject;
        [searches removeObjectAtIndex:0];
        SGLyricsRequestContext *sub = parent ? [SGLyricsRequestContext childOf:parent] : nil;
        if (sub) [parent onCancel:^{ [sub cancelRequests]; }];
        __block BOOL replyEmpty = NO, replyNonEmpty = NO;
        getJSON(sub, SGLyricsURL(kSearch, by), NO, ^id(id found) {
            if (![found isKindOfClass:NSArray.class]) [sub noteFailure:YES];
            else if (![found count]) replyEmpty = YES;
            else replyNonEmpty = YES;
            return resultOf(matching(found, title, artist, seconds), seconds);
        }, ^(SGLyricsResult *result) {
            [sub finishRequests];
            out--;
            SGLog(@"lrclib: search gave %@", kindOf(result));
            if (over || parent.cancelled) return;
            if (sub.failed) searchFailed = YES;
            if (sub.rateLimitUntil > parent.rateLimitUntil) parent.rateLimitUntil = sub.rateLimitUntil;
            if (replyEmpty) hadEmptySearch = YES;
            if (replyNonEmpty) hadNonEmptySearch = YES;
            best = finer(best, result);
            if (searches.count && !best.wordTimed && !best.instrumental) searchNext();
            else if (!out || best) answer();
        });
    };
    searchNext = search;
    void (^begin)(void) = ^{
        if (!searching && !over && !parent.cancelled && searchNext) searchNext();
    };
    // With no length to match on, the exact lookup would be a guess; the search ranks by itself.
    if (seconds <= 0) {
        begin();
        return;
    }
    NSMutableDictionary<NSString *, NSString *> *exact = [filed mutableCopy];
    exact[@"duration"] = @(seconds).stringValue;
    out++;
    SGLyricsRequestContext *exactCtx = parent ? [SGLyricsRequestContext childOf:parent] : nil;
    if (exactCtx) [parent onCancel:^{ [exactCtx cancelRequests]; }];
    getJSON(exactCtx, SGLyricsURL(kGet, exact), YES, ^id(id record) {
        if (![record isKindOfClass:NSDictionary.class]) return nil;
        NSInteger duration = secondsIn(record);
        if ((duration > 0 && labs(duration - seconds) > kLengthSlack) ||
            (record[@"trackName"] && !SGLyricsSameTitle(title, record[@"trackName"]))) return nil;
        return resultOf(@[record], seconds);
    }, ^(SGLyricsResult *result) {
        [exactCtx finishRequests];
        out--;
        if (over || parent.cancelled) return;
        if (exactCtx.failed) {
            [parent noteFailure:YES];
            if (exactCtx.rateLimitUntil > parent.rateLimitUntil) parent.rateLimitUntil = exactCtx.rateLimitUntil;
            if (!best && !searching) { answer(); return; }
        }
        if (result) SGLog(@"lrclib: exact match, %@", kindOf(result));
        best = finer(result, best);
        if (result.instrumental || best.wordTimed || (result && !words)) {
            answer();
            return;
        }
        if (result.synced && soFar) soFar(result);
        if (!searching) begin();
        else if (!out) answer();
    });
    // A lookup that hangs holds the search back for as long as the walk waits for a source, and no longer.
    headStart = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(headStart, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kLookupHeadStart * NSEC_PER_SEC)),
                              DISPATCH_TIME_FOREVER, (uint64_t)(0.05 * NSEC_PER_SEC));
    dispatch_source_set_event_handler(headStart, ^{
        if (headStart) {
            dispatch_source_cancel(headStart);
            headStart = nil;
        }
        begin();
    });
    dispatch_resume(headStart);
};
