// A source picked for one track (issue #67). The walk stops at the first source with timed lyrics, so a source
// lower in the order that has the song better timed is never asked; the redesigned player's ⋯ asks them all for
// the track playing, lists the ones with lines, and keeps the one picked as the track's lyrics.
//
// A pick keeps the source's answer as the track's, marked picked, and records what the track showed before it.
// A later walk asks the pick first: lines keep it, nothing drops it, a failed request leaves it and keeps the
// walk's answer unmarked. A pick made while a walk runs stands, and the walk's answer is recorded as the
// order's only when the walk ran the order as it is. Automatic puts the record back, or with the record gone
// has the lyrics asked for again as on a first play.
#import "Core/SGCore.h"
#import "LyricsSources.h"
#import "LyricsSourceState.h"
#import "LyricsCache.h"
#import "LyricsWords.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Lyrics/LyricsStore.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/LocalFiles/LocalLyrics.h"

NSNotificationName const SGLyricsSourceChosenNotification = @"spotifyglass.lyricsSourceChosen";
NSNotificationName const SGLyricsOffersDidChangeNotification = @"spotifyglass.lyricsOffersDidChange";

// Each track's asks are kept for the menu opened on it again; the picks are kept for the replays, and what
// Automatic puts back, which holds lines, for as many tracks as the walk keeps.
static SGLyricsRecency sg_askOrder = {.limit = 10}, sg_choiceOrder = {.limit = 200}, sg_automaticOrder = {.limit = 40};

// Every source asked for one track.
@interface SGLyricsOfferAsk : NSObject
@property (nonatomic, copy) NSString *trackID;
// A result with lines, else NSNull. A source unasked for want of a name, or whose request may have failed, has
// none, and is asked again the next time the menu opens, as is one switched on since.
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *answers;
@property (nonatomic, strong) NSMutableDictionary<NSString *, SGLyricsQuery *> *asking;
@property (nonatomic, strong) NSMutableSet<NSString *> *unanswered;   // could not say when last asked
@end

@implementation SGLyricsOfferAsk
@end

// What a track showed before its first pick, the order's choice, for Automatic to put back.
@interface SGLyricsAutomatic : NSObject
@property (nonatomic, strong) id kept;   // the walk's kept answer, as SGLyricsKeptAnswer reads it
@property (nonatomic, copy) NSString *credit;
@property (nonatomic, copy) NSArray<SGKaraokeLine *> *lines;
@end

@implementation SGLyricsAutomatic
@end

static NSMutableDictionary<NSString *, SGLyricsOfferAsk *> *sg_asks;
static NSMutableDictionary<NSString *, NSString *> *sg_chosen;
static NSMutableDictionary<NSString *, SGLyricsAutomatic *> *sg_automatic;

NSString *SGLyricsChosenSource(NSString *trackID) {
    return trackID ? SGLyricsCacheGet(sg_chosen, &sg_choiceOrder, trackID) : nil;
}

void SGLyricsRestoreSourceChoice(NSString *trackID, NSString *key) {
    if (!sg_chosen) sg_chosen = [NSMutableDictionary dictionary];
    NSString *evicted = SGLyricsCachePut(sg_chosen, &sg_choiceOrder, trackID, key);
    if (evicted) SGLyricsForgetAutomaticFallback(evicted);
}

static NSDictionary<NSString *, SGLyricsResult *> *offersIn(SGLyricsOfferAsk *ask) {
    NSMutableDictionary<NSString *, SGLyricsResult *> *offers = [NSMutableDictionary dictionary];
    [ask.answers enumerateKeysAndObjectsUsingBlock:^(NSString *key, id answer, BOOL *stop) {
        if (answer != NSNull.null) offers[key] = answer;
    }];
    return offers;
}

static void offersChanged(NSString *trackID) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsOffersDidChangeNotification object:trackID];
    });
}

static void askMissing(SGLyricsOfferAsk *ask, NSArray<NSString *> *sources) {
    NSString *trackID = ask.trackID;
    NSMutableDictionary<NSString *, SGLyricsQuery *> *queries = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (NSString *key in sources) {
        if (ask.answers[key] || ask.asking[key]) continue;
        // A query each, so what one source learns does not change what the next is asked.
        SGLyricsQuery *query = SGLyricsQueryFor(trackID);
        query.userInitiated = YES;
        if (![key isEqual:SGImportedLRCKey] && SGLyricsProviderFor(key).needsName && !(query.title.length && query.artist.length)) continue;
        queries[key] = query;
        [keys addObject:key];
    }
    if (!keys.count) return;
    SGLog(@"lyrics: asking %@ at once for %@, for the player's ⋯", [keys componentsJoinedByString:@", "], trackID);
    [ask.asking addEntriesFromDictionary:queries];
    for (NSString *key in keys) {
        SGLyricsProvider *provider = SGLyricsProviderFor(key);
        SGLyricsQuery *query = queries[key];
        SGLyricsInvoke(provider, query, ^BOOL { return sg_asks[trackID] == ask; }, ^(SGLyricsResult *result, BOOL failed) {
            if (ask.asking[key] != query) return;
            if (result.karaokeLines.count && !result.provider) result.provider = provider.name;
            // Nothing, while a request failed or was refused, is not "no lyrics".
            SGLog(@"lyrics: %@ offers %lu lines for %@%@", key, (unsigned long)result.karaokeLines.count, trackID,
                  failed ? @", a request failed or was refused; not kept" : @"");
            if (failed && !result.karaokeLines.count) [ask.unanswered addObject:key];
            else {
                [ask.unanswered removeObject:key];
                ask.answers[key] = result.karaokeLines.count ? result : NSNull.null;
            }
            [ask.asking removeObjectForKey:key];
            if (sg_asks[trackID] == ask) SGLyricsWordReply(trackID, key, result, failed);
            SGLyricsPrepareWords(trackID, result, ^{ offersChanged(trackID); });
        });
    }
}

static void refreshImportedOffers(NSArray<NSString *> *uris) {
    BOOL enabled = [SGLyricsOrder() containsObject:SGImportedLRCKey];
    for (SGLyricsOfferAsk *ask in sg_asks.allValues) {
        NSString *track = ask.trackID;
        // Local keys (including edited ones) can match by name even when no URI was linked.
        if (!SGLocalFileIs(track) && ![uris containsObject:[@"spotify:track:" stringByAppendingString:track]]) continue;
        [ask.answers removeObjectForKey:SGImportedLRCKey];
        [ask.asking removeObjectForKey:SGImportedLRCKey];
        if (enabled) askMissing(ask, @[SGImportedLRCKey]);
        if (!enabled || ask.asking[SGImportedLRCKey]) offersChanged(track);
    }
}

// The track's ask, made if new, with every source missing an answer asked.
void SGLyricsAskOffers(NSString *trackID) {
    if (!sg_asks) {
        sg_asks = [NSMutableDictionary dictionary];
        [NSNotificationCenter.defaultCenter addObserverForName:SGImportedLRCDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            refreshImportedOffers(note.object);
        }];
    }
    SGLyricsOfferAsk *ask = SGLyricsCacheGet(sg_asks, &sg_askOrder, trackID);
    if (!ask) {
        ask = [SGLyricsOfferAsk new];
        SGLyricsCachePut(sg_asks, &sg_askOrder, trackID, ask);
        ask.trackID = trackID;
        ask.answers = [NSMutableDictionary dictionary];
        ask.asking = [NSMutableDictionary dictionary];
        ask.unanswered = [NSMutableSet set];
    }
    askMissing(ask, SGLyricsOrder());
}

NSDictionary<NSString *, SGLyricsResult *> *SGLyricsOffersSoFar(NSString *trackID, NSArray<NSString *> **asking) {
    SGLyricsOfferAsk *ask = trackID ? SGLyricsCacheGet(sg_asks, &sg_askOrder, trackID) : nil;
    if (asking) *asking = ask.asking.allKeys ?: @[];
    return ask ? offersIn(ask) : @{};
}

NSDictionary<NSString *, NSString *> *SGLyricsOffersUnanswered(NSString *trackID) {
    NSMutableDictionary<NSString *, NSString *> *reasons = [NSMutableDictionary dictionary];
    for (NSString *key in trackID ? sg_asks[trackID].unanswered : nil) {
        NSString *status = [key isEqualToString:SGSpicyLyricsKey] ? SGSpicyLyricsStatus() : nil;
        reasons[key] = status ?: SGL(@"settings.lyricssources.offers.unanswered", @"Not answering right now");
    }
    return reasons;
}

id SGLyricsWordOffer(NSString *track, NSString *key, BOOL *pending) {
    SGLyricsOfferAsk *ask = sg_asks[track];
    *pending = ask.asking[key] != nil;
    return ask.answers[key];
}

// The track's lines and credit everywhere they show, at once.
static void show(NSString *trackID, NSString *credit, NSArray<SGKaraokeLine *> *lines) {
    // The credit before the lines, which the lyrics page asks for once it has them.
    id answer = SGLyricsKeptAnswer(trackID);
    if ([answer isKindOfClass:SGLyricsResult.class] && [credit isEqual:[answer provider]]) {
        SGKaraokeKeepSourceLines(trackID, SGLyricsSelectWords(lines, SGFlag(SGKeyLyricsFillWords, YES)), answer);
    } else if ([credit isEqualToString:@"Spotify"]) {
        SGKaraokeKeepSpotifyLines(trackID, lines);
    } else {
        SGLyricsSetCredit(trackID, credit);
        SGKaraokeKeepLines(trackID, lines);
    }
    // Queued behind the keep above, so a page that drops its lines on this finds the new ones kept.
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsSourceChosenNotification object:trackID];
    });
}

void SGLyricsChooseSource(NSString *trackID, NSString *key) {
    SGLyricsOfferAsk *ask = SGLyricsCacheGet(sg_asks, &sg_askOrder, trackID);
    id result = ask.answers[key];
    if (![result isKindOfClass:SGLyricsResult.class]) return;
    SGLyricsResult *lyrics = result;
    if (!sg_automatic) sg_automatic = [NSMutableDictionary dictionary];
    if (!sg_chosen[trackID]) {
        SGLyricsAutomatic *automatic = [SGLyricsAutomatic new];
        automatic.kept = SGLyricsKeptAnswer(trackID);
        automatic.credit = SGLyricsRawCreditFor(trackID);
        automatic.lines = SGKaraokeInstalledLines(trackID);
        SGLyricsCachePut(sg_automatic, &sg_automaticOrder, trackID, automatic);
    } else if (sg_automatic[trackID]) SGLyricsCacheTouch(&sg_automaticOrder, trackID);
    SGLyricsRestoreSourceChoice(trackID, key);
    SGLyricsInvalidateDelivery(trackID);
    SGLog(@"lyrics: %@ picked for %@, %lu lines", key, trackID, (unsigned long)lyrics.karaokeLines.count);
    SGLyricsKeepChosen(trackID, lyrics);
    SGLyricsStoreDropMiss(trackID);
    show(trackID, lyrics.provider, lyrics.karaokeLines);
}

void SGLyricsNoteOrderChoice(NSString *trackID, SGLyricsResult *lyrics) {
    SGLyricsAutomatic *automatic = SGLyricsCacheGet(sg_automatic, &sg_automaticOrder, trackID);
    if (!automatic || automatic.kept) return;
    automatic.kept = SGLyricsSnapshot(lyrics);
    automatic.credit = lyrics.provider;
    automatic.lines = lyrics.karaokeLines;
}

void SGLyricsForgetAutomaticFallback(NSString *trackID) {
    SGLyricsCacheRemove(sg_automatic, &sg_automaticOrder, trackID);
}

void SGLyricsForgetOffers(NSString *track) {
    if (!track) {
        SGLyricsCacheClear(sg_asks, &sg_askOrder);
        SGLyricsCacheClear(sg_automatic, &sg_automaticOrder);
        return;
    }
    SGLyricsCacheRemove(sg_asks, &sg_askOrder, track);
    SGLyricsForgetAutomaticFallback(track);
}

NSArray<NSString *> *SGLyricsClearChoices(void) {
    NSArray *tracks = sg_chosen.allKeys;
    SGLyricsForgetOffers(nil);
    SGLyricsCacheClear(sg_chosen, &sg_choiceOrder);
    return tracks ?: @[];
}

void SGLyricsDropChoice(NSString *trackID, NSString *key) {
    if (!trackID || ![sg_chosen[trackID] isEqualToString:key]) return;
    SGLog(@"lyrics: %@ gave %@ nothing or is off, back to Automatic", key, trackID);
    SGLyricsCacheRemove(sg_chosen, &sg_choiceOrder, trackID);
    SGLyricsForgetAutomaticFallback(trackID);
}

void SGLyricsChooseAutomatic(NSString *trackID) {
    if (!trackID) return;
    if (!sg_chosen[trackID]) {
        SGLyricsStoreDropPick(trackID);
        return;
    }
    SGLyricsAutomatic *automatic = sg_automatic[trackID];
    SGLyricsCacheRemove(sg_chosen, &sg_choiceOrder, trackID);
    SGLyricsForgetAutomaticFallback(trackID);
    // The order's answer when it was learned, else nothing, so the next request walks the order again.
    SGLyricsInvalidateDelivery(trackID);
    // A pick is saved offline too. Cancel pending writes/reads and delete its disk entry before
    // restoring or asking again, so an evicted Automatic snapshot cannot resurrect the pick.
    SGLyricsRestoreKept(trackID, automatic.kept);
    if (!automatic.lines) {
        // What the track showed is gone with its record, or was nothing while its walk ran: the lyrics are
        // asked for as on a first play, the order's answer weighed against Spotify's own where that is done.
        SGLog(@"lyrics: pick dropped for %@, asking again", trackID);
        SGKaraokeAskAgain(trackID);
        // The lyrics page drops the pick's lines on this and takes the answer as it comes.
        [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsSourceChosenNotification object:trackID];
        return;
    }
    SGLog(@"lyrics: pick dropped for %@, back to %@, %lu lines", trackID, automatic.credit, (unsigned long)automatic.lines.count);
    show(trackID, automatic.credit, automatic.lines);
    SGLyricsNoteSpotifyLines(trackID, nil, nil);   // Spotify's words may have come in while the pick stood
}
