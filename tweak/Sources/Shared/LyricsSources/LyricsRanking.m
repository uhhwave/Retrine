#import "Core/SGLog.h"
#import "LyricsWalk.h"
#import "Shared/Lyrics/LyricsStore.h"
#import "Shared/LocalFiles/LocalLyrics.h"

typedef struct {
    NSUInteger sung, distinct, words;
    SGKaraokeTiming timing;
} SGSheetQuality;

static BOOL sungLine(NSString *text) {
    static NSRegularExpression *credit;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        credit = [NSRegularExpression regularExpressionWithPattern:
            @"^\\s*\\[?\\s*(?:(?:composer|lyricist|producer|lyrics|music|arrang(?:er|ed)|written|composed|produced|vocals?|artist|album|title|作曲|作词|作詞|编曲|編曲|작곡|작사|편곡|ar|ti|al|by)\\s*(?:[:：]|\\s+by\\b)|(?:intro|verse|chorus|bridge|outro)\\s*\\d*\\])"
            options:NSRegularExpressionCaseInsensitive error:nil];
    });
    return [text rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet].length &&
        ![credit firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
}

static SGSheetQuality quality(NSArray<SGKaraokeLine *> *lines) {
    SGSheetQuality sheet = {.timing = SGKaraokeTimingNone};
    if (!lines.count) return sheet;
    NSMutableSet *starts = [NSMutableSet set];
    for (SGKaraokeLine *line in lines) {
        if (!sungLine(SGKaraokeLineText(line))) continue;
        sheet.sung++;
        if (line.timing == SGKaraokeTimingNone || line.start < 0 || line.end <= line.start ||
            line.end > SGKaraokeMaxTimeMs || [starts containsObject:@(line.start)]) continue;
        [starts addObject:@(line.start)];
        if (line.timing != SGKaraokeTimingWords) continue;
        NSInteger cursor = line.start;
        for (SGKaraokeWord *word in line.words) {
            if (word.start < cursor || word.end <= word.start || word.end > line.end) { cursor = -1; break; }
            cursor = word.end;
        }
        if (cursor > line.start) sheet.words++;
    }
    sheet.distinct = starts.count;
    if (sheet.words * 2 > sheet.sung) sheet.timing = SGKaraokeTimingWords;
    else if (sheet.distinct * 2 > sheet.sung) sheet.timing = SGKaraokeTimingLine;
    return sheet;
}

SGKaraokeTiming SGLyricsSheetTiming(NSArray<SGKaraokeLine *> *lines) {
    return quality(lines).timing;
}

BOOL SGLyricsTimingAllowed(NSString *key, SGKaraokeTiming timing) {
    if ([key isEqualToString:SGImportedLRCKey]) return YES;
    SGLyricsTypes allowed = SGLyricsSourceTypes(key);
    if (allowed == SGLyricsTypesWords) return timing == SGKaraokeTimingWords;
    return allowed != SGLyricsTypesSynced || timing != SGKaraokeTimingNone;
}

// Within a timing class, leave priority intact when at least three quarters of the sung lines have usable clocks.
static BOOL healthyCoverage(SGSheetQuality sheet) {
    NSUInteger usable = sheet.timing == SGKaraokeTimingWords ? sheet.words : sheet.distinct;
    return sheet.sung && usable * 4 >= sheet.sung * 3;
}

BOOL SGLyricsCompleteSync(SGLyricsResult *answer) {
    return answer.synced && answer.texts.count && healthyCoverage(quality(answer.karaokeLines));
}

// Compare coverage before precision: a fragment cannot displace a full synced sheet.
static NSComparisonResult compareSheets(SGSheetQuality a, SGSheetQuality b) {
    static const NSUInteger fragmentFactor = 3;
    if (!a.sung || !b.sung) return a.sung ? NSOrderedDescending : b.sung ? NSOrderedAscending : NSOrderedSame;
    if (a.distinct * 2 > a.sung && a.sung >= b.sung * fragmentFactor) return NSOrderedDescending;
    if (b.distinct * 2 > b.sung && b.sung >= a.sung * fragmentFactor) return NSOrderedAscending;
    if (a.timing != b.timing) return a.timing < b.timing ? NSOrderedDescending : NSOrderedAscending;
    BOOL healthyA = healthyCoverage(a), healthyB = healthyCoverage(b);
    if (healthyA != healthyB) return healthyA ? NSOrderedDescending : NSOrderedAscending;
    return NSOrderedSame;
}

NSComparisonResult SGLyricsCompareLines(NSArray<SGKaraokeLine *> *candidate, NSArray<SGKaraokeLine *> *incumbent) {
    if (candidate == incumbent) return NSOrderedSame;
    return compareSheets(quality(candidate), quality(incumbent));
}

BOOL SGLyricsUseSpotify(NSArray<SGKaraokeLine *> *source, NSArray<SGKaraokeLine *> *spotify, BOOL protected) {
    return !protected && spotify.count && SGLyricsCompareLines(spotify, source) == NSOrderedDescending;
}

// The same for the text Spotify's own page shows: any text beats none, timed beats untimed.
static BOOL betterTexts(SGLyricsResult *merged, SGLyricsResult *fresh) {
    if (!fresh.texts.count) return NO;
    return !merged.texts.count || (fresh.synced && !merged.synced);
}

BOOL SGLyricsOutrankedLineSource(SGLyricsWalk *walk, SGLyricsProvider *provider) {
    if (!walk.typeFirst || !provider.lineTimingOnly || [provider.key isEqual:walk.picked]) return NO;
    SGLyricsResult *answer = walk.merged;
    if (answer.doubtful || !SGLyricsCompleteSync(answer)) return NO;
    NSUInteger rank = [walk.originalOrder indexOfObject:provider.key];
    return rank > walk.lineRank && rank > walk.pageRank;
}

// Only sources that were actually eligible and asked can be blockers. Keep the separate page
// requirement: a word-only answer can still need a timed page from a later provider.
static BOOL failureMatters(SGLyricsWalk *walk, NSString *key) {
    if (walk.pickedAnswered || walk.pinnedAnswered) return NO;
    if ([key isEqual:SGSpicyLyricsKey] && SGSpicyLyricsRefused()) return YES;
    if (![key isEqual:walk.picked] && [walk.query.unavailable containsObject:key]) return NO;
    SGLyricsResult *answer = walk.merged;
    if (answer.doubtful) return YES;
    SGKaraokeTiming timing = SGKaraokeLinesTiming(answer.karaokeLines);
    if ([key isEqualToString:@"@pin"]) return YES;
    if ([key isEqualToString:walk.picked] && [walk.picked isEqualToString:SGLyricsChosenSource(walk.query.trackID)]) return YES;
    if (walk.concurrent && answer.karaokeLines.count && timing == SGKaraokeTimingWords) return NO;
    SGLyricsProvider *provider = SGLyricsProviderFor(key);
    NSUInteger rank = [walk.originalOrder indexOfObject:key];
    if (SGLyricsOutrankedLineSource(walk, provider)) return NO;
    BOOL earlier = rank <= walk.lineRank;
    if (provider.untimed) {
        if (SGLyricsSourceTypes(key) != SGLyricsTypesAny) return NO;
        BOOL page = !answer.texts.count;
        if (!page && walk.typeFirst) page = walk.pageTiming == SGKaraokeTimingNone && rank < walk.pageRank;
        if (!page && !walk.typeFirst && !answer.synced && walk.pageRank != NSNotFound)
            page = [walk.sequence indexOfObject:key] < [walk.sequence indexOfObject:walk.originalOrder[walk.pageRank]];
        BOOL lines = !answer.karaokeLines.count || (timing == SGKaraokeTimingNone &&
            (walk.typeFirst ? earlier :
             [walk.sequence indexOfObject:key] < [walk.sequence indexOfObject:walk.originalOrder[walk.lineRank]]));
        return page || lines;
    }
    // A timed imported file ends a sequential walk even when it has only line timing.
    if (!walk.concurrent && walk.terminal && walk.lineRank != NSNotFound
        && [walk.originalOrder[walk.lineRank] isEqualToString:SGImportedLRCKey]
        && timing != SGKaraokeTimingWords) return YES;
    if (!answer.karaokeLines.count || timing == SGKaraokeTimingNone) return YES;
    if (walk.typeFirst) {
        if (timing != SGKaraokeTimingWords || earlier) return YES;
        return !answer.texts.count || !answer.synced || rank <= walk.pageRank;
    }
    // In-order stops at the first complete timed answer, including a deferred-by-name source.
    if (!answer.synced || !answer.texts.count) return YES;
    NSString *winner = walk.lineRank == NSNotFound ? nil : walk.originalOrder[walk.lineRank];
    NSString *page = walk.pageRank == NSNotFound ? nil : walk.originalOrder[walk.pageRank];
    NSUInteger stop = MAX(winner ? [walk.sequence indexOfObject:winner] : 0,
                          page ? [walk.sequence indexOfObject:page] : 0);
    return [walk.sequence indexOfObject:key] <= stop;
}

NSArray<NSString *> *SGLyricsBlockers(SGLyricsWalk *walk) {
    if (!walk.failures.count) return @[];
    NSMutableArray *keys = [NSMutableArray array];
    for (NSString *key in walk.failures) if (failureMatters(walk, key)) [keys addObject:key];
    return keys;
}

static void learnFrom(SGLyricsQuery *query, SGLyricsResult *result) {
    if (!query.title.length && result.title.length) query.title = result.title;
    if (!query.artist.length && result.artist.length) query.artist = result.artist;
    if (!query.album.length && result.album.length) query.album = result.album;
    if (query.seconds <= 0 && result.seconds > 0) query.seconds = result.seconds;
}

static NSArray<SGKaraokeLine *> *linesOf(SGLyricsResult *result) {
    return result.clean ? result.clean.karaokeLines : result.karaokeLines;
}

static NSArray<NSString *> *pageOf(SGLyricsResult *result) {
    return result.clean ? result.clean.texts : result.texts;
}

static BOOL mergeReply(SGLyricsWalk *walk, SGLyricsProvider *provider, SGLyricsResult *fresh, NSUInteger forcedRank) {
    if (!SGLyricsCurrentWalk(walk)) return NO;
    SGLyricsQuery *query = walk.query;
    SGLyricsResult *merged = walk.merged;
    // Even a filtered reply can name the track for a deferred source.
    learnFrom(query, fresh);
    BOOL pick = [provider.key isEqualToString:walk.picked]
        && [walk.picked isEqualToString:SGLyricsChosenSource(query.trackID)];
    // Sequential walks prefer words from providers, not over the user's own timed file.
    // An equally timed source already above the file still wins; All at once keeps its race.
    BOOL imported = !walk.concurrent && fresh.synced && [provider.key isEqualToString:SGImportedLRCKey]
        && fresh.karaokeLines.count && (!merged.karaokeLines.count ||
            SGLyricsCompareLines(fresh.karaokeLines, merged.karaokeLines) == NSOrderedDescending);
    if (fresh.karaokeLines.count && (pick || imported)) {
        fresh = pick ? SGLyricsPickedSnapshot(fresh) : SGLyricsSnapshot(fresh);
        if (!fresh.provider) fresh.provider = provider.name;
        if (!walk.offline) SGLyricsNoteCredit(fresh);
        walk.merged = fresh;
        fresh.lineSource = fresh.pageSource = provider.key;
        walk.pickedAnswered = pick;
        walk.merged.picked = pick;
        walk.lineRank = walk.pageRank = [walk.originalOrder indexOfObject:provider.key];
        walk.terminal = YES;
        return NO;
    }
    NSArray<SGKaraokeLine *> *incomingLines = linesOf(fresh);
    NSArray<NSString *> *incomingTexts = pageOf(fresh);
    NSArray<NSNumber *> *incomingStarts = fresh.clean.starts ?: fresh.starts;
    SGSheetQuality candidate = quality(incomingLines);
    if (incomingLines.count && !candidate.sung && ![provider.key isEqual:SGImportedLRCKey]) return YES;
    SGKaraokeTiming timing = incomingLines.count ? candidate.timing
        : fresh.synced ? SGKaraokeTimingLine : SGKaraokeTimingNone;
    if (!SGLyricsTimingAllowed(provider.key, timing)) return YES;
    if (!walk.offline) SGLyricsNoteCredit(fresh);
    if (fresh.instrumental) {
        if (walk.concurrent) {
            walk.instrumental = YES;
            return YES;
        }
        if (walk.typeFirst && (merged.karaokeLines.count || merged.texts.count)) return YES;
        SGLog(@"lyrics: %@ is instrumental, by %@", query.trackID, provider.key);
        merged.instrumental = YES;
        walk.terminal = YES;
        return NO;
    }
    NSUInteger rank = forcedRank != NSNotFound ? forcedRank : [walk.originalOrder indexOfObject:provider.key];
    NSComparisonResult comparison = compareSheets(candidate, quality(merged.karaokeLines));
    BOOL finer = comparison == NSOrderedDescending || (comparison == NSOrderedSame &&
        walk.typeFirst && incomingLines.count && rank < walk.lineRank &&
        !(walk.concurrent && timing == SGKaraokeTimingWords));
    // Decide both replacements against the old merged answer, not the newly selected lines.
    BOOL replaceText = walk.typeFirst ? incomingTexts.count && (!merged.texts.count || timing < walk.pageTiming ||
        (timing == walk.pageTiming && rank < walk.pageRank)) : betterTexts(merged, fresh);
    if (incomingTexts.count && merged.texts.count && incomingLines.count &&
        walk.lineRank == walk.pageRank && comparison != NSOrderedSame && (walk.typeFirst || timing == walk.pageTiming))
        replaceText = finer;
    if (finer) {
        walk.lineRank = rank;
        merged.lineSource = fresh.lineSource ?: provider.key;
        merged.seconds = fresh.seconds;
        merged.karaokeLines = SGLyricsMergeTiming(merged.karaokeLines, incomingLines);
        merged.wordSets = fresh.clean.wordSets ?: fresh.wordSets;
        merged.cleanedBy = fresh.cleanedBy;
        merged.agreed = fresh.agreed;
        merged.unspaced = fresh.unspaced;
        merged.spacedBy = fresh.spacedBy;
        merged.doubtful = fresh.doubtful;
        merged.wordTimed = timing == SGKaraokeTimingWords;
        merged.provider = fresh.provider ?: provider.name;
        merged.creditLinks = fresh.creditLinks;
        merged.creditRequired = fresh.creditRequired;
        merged.fetchedAt = fresh.fetchedAt;
        merged.cachePolicy = fresh.cachePolicy;
    }
    if (replaceText) {
        walk.pageRank = rank;
        merged.pageSource = provider.key;
        walk.pageTiming = timing;
        merged.starts = incomingStarts;
        merged.texts = incomingTexts;
        merged.synced = fresh.synced && timing != SGKaraokeTimingNone;
        if (!merged.provider) merged.provider = fresh.provider ?: provider.name;
        if (!merged.wordSets) {
            merged.wordSets = fresh.clean.wordSets ?: fresh.wordSets;
            merged.cleanedBy = fresh.cleanedBy;
        }
        merged.pageProvider = fresh.provider ?: provider.name;
    }
    return SGLyricsCurrentWalk(walk);
}

static NSString *pairPartner(NSString *key) {
    return [key isEqualToString:@"musixmatch"] ? @"netease" : [key isEqualToString:@"netease"] ? @"musixmatch" : nil;
}

void SGLyricsReselect(SGLyricsWalk *walk) {
    walk.replaying = YES;
    walk.merged = [SGLyricsResult new];
    walk.lineRank = walk.pageRank = NSNotFound;
    walk.pageTiming = SGKaraokeTimingNone;
    walk.terminal = walk.instrumental = walk.pickedAnswered = NO;
    walk.turnedDown = walk.partnerOut = walk.partnerFailed = NO;
    walk.waitingForPriority = NO;
    BOOL outstanding = NO, joins = walk.joins;
    for (NSString *key in walk.sequence) {
        NSString *partner = joins ? pairPartner(key) : nil;
        if (partner) joins = NO;   // at the place of the first of the two
        SGLyricsResult *reply = walk.answers[key];
        if (walk.wordWindow && [walk.inFlight containsObject:key] && (![key isEqual:walk.picked] || walk.pickTimer)) outstanding = YES;
        if (reply && SGLyricsWalkIsAnotherSong(walk, key, reply)) {
            walk.turnedDown = YES;
            continue;
        }
        if (partner && SGLyricsWalkCanJoin(walk, key)) {
            walk.partnerOut = [walk.inFlight containsObject:partner] || ![walk.started containsObject:partner] || walk.joining;
            walk.partnerFailed = [walk.failures containsObject:partner];
            SGLyricsResult *both = walk.joined;
            BOOL counts = both && !(both.explicitVersion && SGLyricsIsAnotherSong(walk.query.trackID, both));
            if (counts && SGLyricsWalkCanJoin(walk, partner)) {
                if (outstanding) {
                    walk.waitingForPriority = YES;
                    continue;
                }
                NSUInteger rank = [walk.originalOrder indexOfObject:key];
                if (!mergeReply(walk, SGLyricsProviderFor(@"netease"), both, rank)) break;
                if (!walk.typeFirst && SGLyricsCompleteSync(walk.merged)) break;
                continue;
            }
        }
        if (outstanding && (reply.instrumental || (linesOf(reply).count &&
            quality(linesOf(reply)).timing == SGKaraokeTimingWords))) {
            // Lower-priority lines may be shown immediately, but not a speculative winner.
            walk.waitingForPriority = YES;
            continue;
        }
        if (!mergeReply(walk, SGLyricsProviderFor(key), reply, NSNotFound)) break;
        if (!walk.typeFirst && SGLyricsCompleteSync(walk.merged)) break;
    }
    if (walk.concurrent && !walk.merged.karaokeLines.count && !walk.merged.texts.count)
        walk.merged.instrumental = walk.instrumental;
    walk.replaying = NO;
}

SGLyricsResult *SGLyricsFetchedSnapshot(SGLyricsResult *fresh) {
    SGLyricsResult *answer = SGLyricsSnapshot(fresh);
    answer.fetchedAt = fresh.fetchedAt ?: NSDate.date;
    answer.cachePolicy = SGLyricsCachePolicy;
    return answer;
}

// A source picked for the track answers for it however sure it is.
void SGLyricsKeepReply(SGLyricsWalk *walk, NSString *key, SGLyricsResult *fresh) {
    if (!fresh) return;
    BOOL doubtful = fresh.doubtful && ![key isEqualToString:walk.picked];
    if (!doubtful) {
        [walk.doubtfulReplies removeObjectForKey:key];
        walk.answers[key] = SGLyricsFetchedSnapshot(fresh);
    } else if (!walk.answers[key]) walk.doubtfulReplies[key] = SGLyricsFetchedSnapshot(fresh);
}

// The walk is over: with no lyrics from any source or Spotify, the nearest match is better than none.
void SGLyricsFallBackOnDoubtful(SGLyricsWalk *walk) {
    if (walk.merged.karaokeLines.count || walk.merged.texts.count || walk.merged.instrumental) return;
    if (!walk.doubtfulReplies.count || walk.offline || walk.pinnedAnswered || SGKaraokeSpotifyLines(walk.query.trackID).count) return;
    walk.replaying = YES;
    for (NSString *key in walk.sequence) {
        SGLyricsResult *reply = walk.doubtfulReplies[key];
        if (!reply || SGLyricsWalkIsAnotherSong(walk, key, reply)) continue;
        if (!mergeReply(walk, SGLyricsProviderFor(key), reply, NSNotFound)) break;
    }
    walk.replaying = NO;
}
