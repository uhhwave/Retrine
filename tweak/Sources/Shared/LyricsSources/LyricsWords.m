#import "Core/SGCore.h"
#import "LyricsWords.h"
#import "LyricsWalk.h"
#import "Shared/Lyrics/LyricsStore.h"
#import "Shared/LocalFiles/LocalLyrics.h"

// The walk owns the winning sheet. A fill may only replace words in that exact answer.
@interface SGWordFill : NSObject
@property (nonatomic, copy) NSString *track, *pending;
@property (nonatomic, strong) SGLyricsResult *result;
@property (nonatomic, strong) SGLyricsQuery *query;
@property (nonatomic, strong) SGLyricsWalk *walk;
@property (nonatomic, strong) SGLyricsPinStamp *generation;
@property (nonatomic, strong) SGLyricsRequestContext *request;
@property (nonatomic, copy) NSArray<NSString *> *order;
@property (nonatomic) NSUInteger index;
@property (nonatomic) BOOL unsure;
@property (nonatomic) BOOL clean;   // from Spotify's words alone (SGLyricsSpotifyCleanWords)
@property (nonatomic, strong) NSMutableArray<dispatch_block_t> *waiting;
@end

@implementation SGWordFill
@end

static NSMutableDictionary<NSString *, SGWordFill *> *sg_fills;

void SGLyricsUseWords(NSString *track, SGLyricsResult *result) {
    BOOL on = SGFlag(SGKeyLyricsFillWords, YES);
    NSArray *before = result.karaokeLines;
    NSArray *lines = SGLyricsSelectWords(before, on);
    if (lines != before) {
        result.karaokeLines = lines;
        // Disk records store a single sheet; its page is always derived from those lines.
        if (!result.sourceTexts && result.texts.count && ![result.pageSource isEqual:SGImportedLRCKey]) {
            NSArray *starts, *texts;
            SGLyricsPageLines(lines, &starts, &texts);
            result.sourceTexts = on ? result.texts : texts;
            result.filledTexts = on ? texts : result.texts;
        }
    }
    if (result.sourceTexts) result.texts = on ? result.filledTexts : result.sourceTexts;
    if (before != lines) SGKaraokeTakeWords(track, before, result, NO);
}

static void endFill(SGWordFill *fill) {
    if (sg_fills[fill.track] != fill) return;
    [sg_fills removeObjectForKey:fill.track];
    [fill.request cancelRequests];
    SGLyricsWalk *walk = fill.walk;
    if (walk.finished && walk.settled && walk.inFlight.count && !walk.recoveryInFlight)
        SGLyricsCancelInvocations(walk);
    // A pin change retires the walk before advancing its delivery generation.
    for (dispatch_block_t done in fill.waiting) dispatch_async(dispatch_get_main_queue(), done);
    [fill.waiting removeAllObjects];
}

void SGLyricsCancelWords(NSString *track) {
    SGWordFill *fill = sg_fills[track];
    if (fill) endFill(fill);
}

static BOOL wanted(SGWordFill *fill) {
    return sg_fills[fill.track] == fill && SGLyricsKeptAnswer(fill.track) == fill.result &&
        [fill.generation isEqual:SGLyricsPinGeneration(fill.track)] && SGFlag(SGKeyLyricsFillWords, YES) &&
        SGLyricsEnabled() && [fill.order isEqual:SGLyricsOrder()] && !SGLyricsRemotePathBlocked() && SGLyricsMayStartRequest();
}

static void finishFill(SGWordFill *fill) {
    static const NSTimeInterval retrySeconds = 24 * 60 * 60;
    fill.result.starsAskAgain = [NSDate dateWithTimeIntervalSinceNow:fill.unsure ? retrySeconds : SGLyricsRefreshSeconds];
    SGKaraokeTakeWords(fill.track, fill.result.karaokeLines, fill.result, YES);
    endFill(fill);
}

static void nextSource(SGWordFill *fill);

static void takeReply(SGWordFill *fill, SGLyricsResult *reply, BOOL failed) {
    if (!wanted(fill)) { endFill(fill); return; }
    fill.unsure |= failed;
    NSArray *from = reply.karaokeLines;
    if (!from.count && reply.texts.count)
        from = reply.synced ? SGKaraokeEstimatedLines(reply.starts, reply.texts) : SGKaraokeStaticLines(reply.texts);
    if (!from.count || reply.doubtful) { nextSource(fill); return; }
    SGLyricsResult *result = fill.result;
    NSArray *lines = result.karaokeLines, *texts = result.texts, *starts = result.starts;
    BOOL ownPage = [result.pageSource isEqual:SGImportedLRCKey];
    SGLyricsMatchWords(lines, from, ownPage ? nil : texts, starts, ^(NSArray *full, NSArray *page) {
        if (!wanted(fill)) { endFill(fill); return; }
        // Their lost spaces were put back meanwhile.
        if (result.karaokeLines != lines) { takeReply(fill, reply, failed); return; }
        if (!ownPage && (page != texts || (full != lines && texts))) {
            if (!result.sourceTexts) result.sourceTexts = texts;
            result.texts = result.filledTexts = page;
        }
        if (full != lines) {
            result.karaokeLines = full;
            SGKaraokeTakeWords(fill.track, lines, result, NO);
            if (!wanted(fill)) { endFill(fill); return; }
        }
        if (SGLyricsStarred(full, page)) nextSource(fill);
        else finishFill(fill);
    });
}

void SGLyricsWordReply(NSString *track, NSString *key, SGLyricsResult *reply, BOOL failed) {
    SGWordFill *fill = sg_fills[track];
    if (![fill.pending isEqual:key]) return;
    fill.pending = nil;
    takeReply(fill, reply, failed);
}

static void nextSource(SGWordFill *fill) {
    if (!wanted(fill)) { endFill(fill); return; }
    SGLyricsWalk *walk = fill.walk;
    while (fill.index < fill.order.count) {
        NSString *key = fill.order[fill.index++];
        SGLyricsProvider *provider = SGLyricsProviderFor(key);
        if ([key isEqual:SGImportedLRCKey]) continue;
        BOOL own = [key isEqual:fill.result.lineSource] || [key isEqual:fill.result.sourceChoice] ||
            [provider.name isEqual:fill.result.provider] ||
            [fill.result.provider hasSuffix:[@" + " stringByAppendingString:provider.name ?: @""]];
        if (own) {
            if (![key isEqual:@"lrclib"]) continue;
            provider = SGLyricsProvider.new;
            provider.key = key;
            provider.needsName = YES;
            provider.ask = SGLrcLibCopiesAsk;
        }
        BOOL pending = NO;
        id known = own ? nil : walk.answers[key] ?: SGLyricsWordOffer(fill.track, key, &pending);
        if (known) {
            if (known == NSNull.null) continue;
            takeReply(fill, known, NO);
            return;
        }
        if (!own && (pending || [walk.inFlight containsObject:key])) {
            fill.pending = key;
            return;
        }
        if (!own && ([walk.confirmedMisses containsObject:key] || walk.doubtfulReplies[key])) continue;
        if ([walk.failures containsObject:key] || (provider.needsName && !(fill.query.title.length && fill.query.artist.length))) {
            fill.unsure = YES;
            continue;
        }
        // A cached adapter may answer inline, advancing the fill before invoke returns.
        __block BOOL completed = NO;
        SGLyricsRequestContext *request = SGLyricsInvoke(provider, fill.query, ^BOOL { return wanted(fill); },
            ^(SGLyricsResult *answer, BOOL failed) {
                completed = YES;
                fill.request = nil;
                takeReply(fill, answer, failed);
            });
        if (!completed) fill.request = request;
        return;
    }
    finishFill(fill);
}

BOOL SGLyricsNeedsWords(SGLyricsResult *result) {
    return result && !result.instrumental && !result.karaokeLines.firstObject.fileOwned &&
        ![result.lineSource isEqual:SGImportedLRCKey] && ![result.sourceChoice isEqual:SGImportedLRCKey] &&
        result.starsAskAgain.timeIntervalSinceNow <= 0 && SGFlag(SGKeyLyricsFillWords, YES) &&
        SGLyricsStarred(result.karaokeLines, [result.pageSource isEqual:SGImportedLRCKey] ? nil : result.texts);
}

void SGLyricsFillWords(NSString *track, SGLyricsResult *result, SGLyricsWalk *walk) {
    if ((result.provisional && !walk.finished) || sg_fills[track].result == result || !SGLyricsNeedsWords(result) ||
        !SGLyricsEnabled() || !SGLyricsMayStartRequest() || SGLyricsRemotePathBlocked()) return;
    SGLyricsCancelWords(track);
    SGWordFill *fill = SGWordFill.new;
    fill.track = track;
    fill.result = result;
    fill.walk = walk;
    fill.query = SGLyricsQueryFor(track);
    if (!fill.query.title.length) fill.query.title = walk.query.title;
    if (!fill.query.artist.length) fill.query.artist = walk.query.artist;
    if (!fill.query.album.length) fill.query.album = walk.query.album;
    if (!fill.query.seconds) fill.query.seconds = walk.query.seconds;
    fill.order = SGLyricsOrder();
    fill.generation = SGLyricsPinGeneration(track);
    fill.waiting = [NSMutableArray array];
    if (!sg_fills) sg_fills = [NSMutableDictionary dictionary];
    sg_fills[track] = fill;
    SGLyricsResult *spotify = SGLyricsSpotifyCleanWords(track);
    if (spotify) {
        fill.order = @[];
        fill.clean = YES;
        dispatch_async(dispatch_get_main_queue(), ^{ takeReply(fill, spotify, NO); });
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{ nextSource(fill); });
}

BOOL SGLyricsTakeClean(NSString *trackID, SGLyricsResult *result) {
    SGLyricsResult *clean = result.clean;
    NSArray<SGKaraokeLine *> *shown = result.karaokeLines;
    NSArray<SGKaraokeLine *> *given = SGLyricsSelectWords(shown, NO);
    NSArray<SGKaraokeLine *> *filled = SGLyricsSelectWords(shown, YES);
    NSArray<NSString *> *texts = result.sourceTexts ?: result.texts;
    SGWordFill *fill = sg_fills[trackID];
    BOOL filling = fill.result == result && !fill.clean;   // from the other sources, which can have the strong word
    BOOL hasFilled = filled != given || result.filledTexts != nil;
    BOOL refill = !clean && (filling || hasFilled) && SGLyricsSpotifyCleanWords(trackID)
        && (filling || SGLyricsStrongWords(SGLyricsTextsOf(filled)) > SGLyricsStrongWords(SGLyricsTextsOf(given))
            || SGLyricsStrongWords(result.filledTexts) > SGLyricsStrongWords(texts));
    if (!clean && !refill) return NO;
    result.karaokeLines = clean ? clean.karaokeLines : given;
    result.texts = clean ? clean.texts : texts;
    if (clean) {
        result.starts = clean.starts;
        result.wordSets = clean.wordSets;
    }
    result.clean = nil;
    result.sourceTexts = result.filledTexts = nil;
    result.starsAskAgain = nil;
    if (result.karaokeLines != shown) SGKaraokeTakeWords(trackID, shown, result, NO);
    SGKaraokeTakeWords(trackID, result.karaokeLines, result, YES);
    if (fill.result == result) endFill(fill);
    return YES;
}

void SGLyricsWaitForWords(NSString *track, SGLyricsResult *result, NSTimeInterval seconds, dispatch_block_t done) {
    SGWordFill *fill = sg_fills[track];
    if (!result || fill.result != result || result.offlineCopy || seconds <= 0 ||
        !SGLyricsMaskedWords(result.texts) || !wanted(fill)) {
        done();
        return;
    }
    __block dispatch_block_t waiting = done;
    dispatch_block_t once = ^{
        dispatch_block_t deliver = waiting;
        waiting = nil;
        if (deliver) deliver();
    };
    [fill.waiting addObject:once];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), once);
}
