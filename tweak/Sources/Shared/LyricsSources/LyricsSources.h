// Where lyrics come from. Every source answers the same question — what are this track's lines, and
// how finely are they timed — and the chain asks them in order or all at once,
// keeping the best answer rather than the first: a source with only plain text does not shut out a
// later one that times every word.
//
// SGTTML.m reads the TTML that Apple Music's own lyrics are written in, which is what BiniLyrics,
// AMLL and Unison serve. It carries a second voice and the (oh, aye) sung under a line, as LyricsPlus can too.
#import <Foundation/Foundation.h>
#import <math.h>
#import "Shared/Lyrics/Lyrics.h"

@class UIView, UIViewController;

// The sources in priority order, as their keys. Unset uses the current default order;
// saved orders are explicit, including an empty order. New sources are opt-in for saved orders.
#define SGKeyLyricsProviders @"spotifyglass.lyricsProviders"
#define SGKeyLyricsKnownProviders @"spotifyglass.lyrics.knownProviders"
// Offers the lyrics card on tracks Spotify itself has no lyrics for.
#define SGKeyLyricsAllTracks @"spotifyglass.lyricsAllTracks"
// The walk goes on past a line-timed answer to the first source with words timed; read by every walk.
#define SGKeyLyricsPreferWordTiming @"spotifyglass.lyricsPreferWordTiming"
// Musixmatch's words on NetEase's word timing, at the place of whichever of the two is first in the order. Off by default.
#define SGKeyLyricsJoinPair @"spotifyglass.lyricsMusixmatchOnNetEase"
// Names the source the shown lines came from, on the full screen page.
#define SGKeyLyricsCredit @"spotifyglass.lyricsCredit"
#define SGKeyLyricsFillWords @"spotifyglass.lyricsFillWords"
void SGLyricsFillWordsChanged(void);
void SGLyricsWordTimingChanged(void);
// The language a line's translation is asked for in, as an index into SGLyricsTranslationLanguages;
// unset or 0 takes whatever translation the source has.
#define SGKeyLyricsTranslationLanguage @"spotifyglass.lyricsTranslationLanguage"

// Each source may answer with any lyrics, timed lines or only timed words. Imported files are
// always accepted. Word timing first keeps asking past line timing until a source times the words.
#define SGKeyLyricsSourceTypes @"spotifyglass.lyrics.sourceTypes"
typedef NS_ENUM(NSInteger, SGLyricsTypes) { SGLyricsTypesAny = 0, SGLyricsTypesSynced, SGLyricsTypesWords };
SGLyricsTypes SGLyricsSourceTypes(NSString *key);
void SGLyricsSetSourceTypes(NSString *key, SGLyricsTypes types);
#define SGKeyLyricsTypeFirst @"spotifyglass.lyrics.typeFirst"
// 0: in order; 1 (default): word timing first; 2: all at once, first word timing wins.
#define SGKeyLyricsAskMode @"spotifyglass.lyrics.askMode"
UIViewController *SGLyricsTypesPage(void);
SGModRow *SGLyricsTypesRow(void);

@class SGLyricsResult, SGLyricsQuery;
@interface SGLyricsInterest : NSObject
@property (nonatomic, copy) NSString *track;
@property (nonatomic, strong) id owner;
@property (nonatomic, copy) BOOL (^valid)(void);
@property (nonatomic, copy) void (^completion)(SGLyricsResult *, BOOL retired);
@property (nonatomic) BOOL advance, upNext, retired, userInitiated;
@end
void SGKaraokeRequestExplicitly(NSString *trackID);
// Main queue: background consumers that need timed lines now, not a hidden lyric view.
BOOL SGLyricsBackgroundNeeded(void);
BOOL SGLyricsRecoveryPowerLimited(void);
void SGLyricsCancelPrefetch(NSString *trackID);
void SGLyricsResumeDeferred(void);
// Calls back on the main queue, nil when the source has nothing for the track.
typedef void (^SGLyricsAsk)(SGLyricsQuery *query, void (^done)(SGLyricsResult *result));
typedef NS_ENUM(NSInteger, SGLyricsBatch) { SGLyricsBatchNone, SGLyricsBatchPixie, SGLyricsBatchTranslation };
// One invocation, never a provider-wide or track-wide counter. Subrequests OR their outcomes.
@interface SGLyricsRequestContext : NSObject
@property (atomic, readonly) BOOL failed;
@property (atomic, readonly) BOOL cancelled;
@property (atomic) BOOL definiteMiss, credentialRejected, timedOut;
// A refusal is not a catalog miss, but retrying it cannot improve a fallback sheet.
@property (nonatomic) BOOL recoveryUnavailable;
@property (nonatomic) SGLyricsBatch batch;
@property (nonatomic) BOOL userInitiated;
+ (SGLyricsRequestContext *)childOf:(SGLyricsRequestContext *)parent;
@property (atomic) NSTimeInterval rateLimitUntil;
@property (atomic) BOOL originUnavailable;
@property (nonatomic, copy) NSString *recordingISRC;
@property (nonatomic) BOOL generatingWordSync;
// Set only for a successful, genuinely empty name search, before matching or fetching lyrics.
// The continuation must search by name only, never repeat an ID or ISRC lookup.
@property (atomic, copy) SGLyricsAsk emptyNameSearch;
- (void)noteFailure:(BOOL)failed;
- (void)noteResponse:(NSURLResponse *)response error:(NSError *)error;
- (void)noteResponse:(NSURLResponse *)response error:(NSError *)error URL:(NSURL *)url elapsed:(NSTimeInterval)seconds;
- (BOOL)trackTask:(NSURLSessionTask *)task;
- (void)cancelRequests;
- (void)onCancel:(dispatch_block_t)action;
- (void)finishRequests;
@end

// Safe from any queue. Only user requests and separately paced Pixie bulk bypass playback cooldown.
typedef NS_ENUM(NSInteger, SGLyricsHostState) {
    SGLyricsHostHealthy, SGLyricsHostDegraded, SGLyricsHostCooling, SGLyricsHostDisabled
};
SGLyricsHostState SGLyricsHostHealth(NSString *host);
NSTimeInterval SGLyricsHostRateLimitUntil(NSString *host);
BOOL SGLyricsHostCooldownActive(NSString *host, BOOL exempt);
BOOL SGLyricsSkipRateLimitedHost(SGLyricsRequestContext *context, NSURL *url);
NSTimeInterval SGLyricsPauseHost(NSString *host, NSTimeInterval basePause, NSTimeInterval maxPause);
void SGLyricsResetHostRateLimits(void);
BOOL SGLyricsRemotePathBlocked(void);

// A manual LRCLIB choice, kept by track id across launches. Shared 500-pin cap with ALSong pins.
#define SGKeyLyricsPins @"spotifyglass.lyrics.pins"
// A manual ALSong choice, kept by track id across launches as a track-to-id dictionary.
#define SGKeyLyricsAlsongPins @"spotifyglass.lyrics.alsongPins"
// Main queue, object the track id, after the pinned lines are kept or the pin is removed.
extern NSNotificationName const SGLyricsPinDidChangeNotification;
// Each record has id (NSNumber), title, artist, album (NSString, maybe empty), seconds (NSNumber),
// synced and instrumental (NSNumber BOOL), and record (the raw LRCLIB dictionary). At most 20,
// synced first then closest length when seconds > 0. Main queue; an empty array on failure, never nil.
void SGLrcLibSearch(NSString *title, NSString *artist, NSInteger seconds, void (^done)(NSArray<NSDictionary *> *records));
NSNumber *SGLyricsPinnedID(NSString *trackID);
// Safe from any thread. Keep the stamp with the request until delivery; compare by value.
typedef NSArray<NSString *> SGLyricsPinStamp;
SGLyricsPinStamp *SGLyricsPinGeneration(NSString *trackID);
// Main queue: a menu source pick or Automatic also invalidates in-flight hook deliveries.
void SGLyricsInvalidateDelivery(NSString *trackID);
// Prepare off main, then keep on main only while this selection and the track's pin generation
// remain current. A newer pick supersedes this one. done(NO) also covers an unusable/cancelled pick.
// current and done run on main; current may be nil for a choice without a presenting controller.
void SGLyricsPickRecord(NSString *trackID, NSDictionary *record, BOOL (^current)(void), void (^done)(BOOL pinned));
// The same for an ALSong result (its decimal id): the sheet is fetched, then pinned like an LRCLIB
// record, so the track plays it again on later launches. done(NO) when it has no lines. Main queue.
void SGLyricsPickAlsong(NSString *trackID, NSString *identifier, BOOL (^current)(void), void (^done)(BOOL pinned));
// Whether the track's pin (SGLyricsPinnedID) names an ALSong sheet rather than an LRCLIB record.
BOOL SGLyricsPinIsAlsong(NSString *trackID);
// Drops the pin, the walk's answer and missing mark, and KaraokeSource's lines, requests and losses;
// announces it and asks for the track again. Main queue.
void SGLyricsUnpin(NSString *trackID);
// LrcLib.m: the same conversion for a search choice and a pin read back by its id.
SGLyricsResult *SGLrcLibRecordResult(NSDictionary *record);
void SGLrcLibGetID(NSNumber *recordID, void (^done)(SGLyricsResult *result));
void SGLrcLibGetIDIn(SGLyricsRequestContext *context, NSNumber *recordID, void (^done)(SGLyricsResult *result));

// A page a credit names someone on: "Uploader: name" and the address it opens.
@interface SGLyricsLink : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSURL *url;
@end

// What a source answers with, and what the chain merges several of into one.
@class SGLyricsDiskRecord, SGLyricsLease, SGLyricsWordSets;
@interface SGLyricsResult : NSObject
@property (nonatomic, copy) NSArray *selection;
@property (nonatomic, copy) NSDate *fetchedAt;
@property (nonatomic, copy) NSString *cachePolicy;
@property (nonatomic, copy) NSString *sourceChoice;
@property (nonatomic, copy) NSNumber *recordID;
@property (nonatomic, strong) SGLyricsDiskRecord *destination;
@property (nonatomic) BOOL offlineCopy;
@property (nonatomic, copy) NSDate *communityAt;
@property (nonatomic) BOOL legacyAutomatic;
@property (nonatomic, strong) SGLyricsLease *walkLease;
// What the credit names: the source's name, unless it gave a fuller credit of its own.
@property (nonatomic, copy) NSString *provider;
// Who made the lines, linked from the credit; and whether the source's terms ask for the credit to
// show wherever its lines do, Show source or not.
@property (nonatomic, copy) NSArray<SGLyricsLink *> *creditLinks;
@property (nonatomic) BOOL creditRequired;
// The source of the text Spotify's own page shows, when it is not the one the lines came from.
@property (nonatomic, copy) NSString *pageProvider;
@property (nonatomic) BOOL synced;                // the lines have starts of their own
@property (nonatomic) BOOL wordTimed;             // the words inside them are timed, not estimated
// Every line as Spotify's lyrics page takes it: ♪ over a break and an empty last line where the
// singing ends. Starts are in milliseconds, all 0 when not synced. nil when a source times words
// but has no text for Spotify's own page.
@property (nonatomic, copy) NSArray<NSNumber *> *starts;
@property (nonatomic, copy) NSArray<NSString *> *texts;
@property (nonatomic, copy) NSArray<SGKaraokeLine *> *karaokeLines;
@property (nonatomic, copy) NSArray<NSString *> *sourceTexts, *filledTexts;
@property (nonatomic, copy) NSDate *starsAskAgain;
@property (nonatomic, copy) NSArray *askedAs;
@property (nonatomic, copy) NSDate *pickMissedAt;
@property (nonatomic) BOOL catalogMiss;
@property (nonatomic, copy) NSString *lineSource, *pageSource;
// What the source learned about the track on the way, for the sources asked after it: one that
// matched the track by Spotify's id knows the title and artist the ones searching by name need.
@property (nonatomic, copy) NSString *title, *artist, *album;
@property (nonatomic) NSInteger seconds;
@property (nonatomic) BOOL instrumental;
// The source picked for the track from the player's ⋯ answered with this (SGLyricsKeepChosen), so it stands
// over Spotify's own lines however either is timed. The walk's own answer never is, a pick standing or not.
@property (nonatomic) BOOL picked;
@property (nonatomic) BOOL provisional;
// The source's nearest match rather than surely the track's: the sources after it are asked too, and
// the walk shows it only when none of them, nor Spotify, has lyrics.
@property (nonatomic) BOOL doubtful;
// The words as they are compared (SGLyricsPrepareWords), Spotify's that they were last held against, and what came of it.
@property (nonatomic, strong) SGLyricsWordSets *wordSets, *comparedWith;
// When saved lyrics are due to be asked for again, however they are timed; nil for the usual time.
@property (nonatomic, strong) NSDate *askAgain;
@property (nonatomic) BOOL anotherSong;
// For a track that is not explicit, once laid against Spotify's words `cleanedBy`: the lines, page text and word sets with Spotify's
// words for the strong ones, nil when there is nothing to swap; or `explicitVersion`, when that cannot be done and these do not count.
@property (nonatomic, strong) SGLyricsResult *clean;
@property (nonatomic) BOOL explicitVersion;
@property (nonatomic, strong) SGLyricsWordSets *cleanedBy;
// Another source agrees with these where Spotify's own differ, so Spotify's are the wrong ones. Saved with the lines.
@property (nonatomic) BOOL agreed;
// NetEase's lines saved before their lost spaces were put back (SGKaraokeSpacedLines), until Spotify's words had their say; and
// Spotify's words that last had it.
@property (nonatomic) BOOL unspaced;
@property (nonatomic, strong) SGLyricsWordSets *spacedBy;
@end

SGLyricsResult *SGLyricsSnapshot(SGLyricsResult *result);

// What is known about the track when a source is asked. Only trackID is always there; the rest is
// filled in by the player, and by whichever source answered before.
@interface SGLyricsQuery : NSObject
@property (nonatomic) BOOL userInitiated;
@property (nonatomic) BOOL preferWords;
// Relax the search filter only. Local recording checks still use seconds.
@property (nonatomic) BOOL omitDuration;
@property (nonatomic) BOOL video;
@property (nonatomic) BOOL clean;   // the player has the track's metadata, and it does not mark the track explicit
@property (nonatomic, copy) NSString *mark;   // what it says of that, for the log; nil without metadata
@property (nonatomic, copy) NSString *trackID;   // Spotify's base62 id
@property (nonatomic, copy) NSString *title, *artist, *album;
@property (nonatomic) NSInteger seconds;
// Set only on the private query copy made by SGLyricsInvoke, never on the walk's shared query.
@property (nonatomic, strong) SGLyricsRequestContext *requestContext;
// Takes a timed answer a source has while it asks on for a finer one. Main queue.
@property (nonatomic, copy) void (^soFar)(SGLyricsResult *result);
@end

// The lines as Spotify's own page takes them, ♪ over a break and an empty line at the end.
void SGLyricsPageLines(NSArray<SGKaraokeLine *> *lines, NSArray<NSNumber *> **starts, NSArray<NSString *> **texts);

@interface SGLyricsProvider : NSObject
@property (nonatomic, copy) NSString *key;      // stored in the order, never shown
@property (nonatomic, copy) NSString *name;     // "BiniLyrics", what the credit reads
@property (nonatomic, copy) NSString *detail;   // one line under the name on the Lyrics page
// Searches by title and artist, so it has nothing to ask with until someone has named the track.
// Musixmatch matches by Spotify's id and can go without.
@property (nonatomic) BOOL needsName;
// Has only untimed lines, which never replace lines already found, so it is asked only while there are none
// and Spotify has none of its own.
@property (nonatomic) BOOL untimed;
@property (nonatomic) BOOL lineTimingOnly;
@property (nonatomic) BOOL parallelWords;
@property (nonatomic, copy) SGLyricsAsk ask;
@end

SGLyricsRequestContext *SGLyricsInvoke(SGLyricsProvider *provider, SGLyricsQuery *query,
                    BOOL (^current)(void),
                    void (^done)(SGLyricsResult *result, BOOL failed));

typedef NS_ENUM(NSInteger, SGBulkReply) {
    SGBulkFound, SGBulkMiss, SGBulkTemporary, SGBulkRateLimited, SGBulkCredentialRejected, SGBulkFiltered
};
SGLyricsRequestContext *SGLyricsAskBatch(SGLyricsBatch batch, NSString *key, SGLyricsQuery *query,
    void (^done)(SGBulkReply, SGLyricsResult *, NSTimeInterval retryAt));
BOOL SGLyricsPlaybackRequestsActive(void);
BOOL SGLyricsFetching(NSString *trackID);
extern NSNotificationName const SGLyricsPlaybackRequestsDidIdleNotification;

// Shared backoff for empty-source retries and provisional-answer recovery.
static const NSTimeInterval SGLyricsHedgeDelaySeconds = 2;
static const NSTimeInterval SGLyricsRequestTimeoutSeconds = 5;
static const NSTimeInterval SGLyricsWalkBudgetSeconds = 8;
static const NSTimeInterval SGLyricsCredentialPauseSeconds = 600;
static const NSTimeInterval SGLyricsRetryPause = 10, SGLyricsRetryPauseMost = 60;
static const NSUInteger SGLyricsRecoveryTries = 4;
// Invalidation synchronizes on the lease, as does the store's final rename.
@interface SGLyricsLease : NSObject
- (BOOL)isCurrent;
- (void)invalidate;
@end
void SGLyricsStoreSaveWithLease(NSString *track, NSArray<SGKaraokeLine *> *lines, NSString *credit, SGLyricsLease *lease);
// A keeper retains this authority with its sheet, even after the selection cache is evicted.
// NSNull means a walk is outstanding but has not published a sheet yet.
id SGLyricsPersistenceAuthority(NSString *track);
BOOL SGLyricsMayPersist(NSString *track, id authority);
BOOL SGLyricsSameSheet(SGLyricsResult *a, SGLyricsResult *b);
BOOL SGLyricsUseSpotify(NSArray<SGKaraokeLine *> *source, NSArray<SGKaraokeLine *> *spotify, BOOL protected);
BOOL SGKaraokeKeepSourceLines(NSString *track, NSArray<SGKaraokeLine *> *lines, SGLyricsResult *answer);
void SGKaraokeKeepSpotifyLines(NSString *track, NSArray<SGKaraokeLine *> *lines);
NSArray *SGLyricsWalkSelection(NSString *track);
SGLyricsResult *SGLyricsAcceptSpotify(NSString *track, NSArray<SGKaraokeLine *> *lines, id previousAuthority, NSArray *selection);
NSArray<SGKaraokeLine *> *SGKaraokeSpotifyLines(NSString *track);
void SGKaraokeDeferPersistence(NSString *track);
BOOL SGLyricsRecovering(NSString *track);
BOOL SGLyricsRecoveryActive(NSString *track);
extern NSNotificationName const SGLyricsRecoveryDidChange;
void SGLyricsRetire(NSString *track);
void SGLyricsForgetAnswer(NSString *track);
// Import edits retire the old walk and complete its consumers with nil. Disk is untouched.
void SGLyricsForgetAnswerForImportChange(NSString *track);
// Main queue, only authoritative player reports, not state getters or seeks.
void SGLyricsPlaybackChanged(NSString *track);
void SGKaraokeCancelStoreWrite(NSString *track);

// Every available source, including those not enabled by default.
NSArray<SGLyricsProvider *> *SGLyricsAllProviders(void);
SGLyricsProvider *SGLyricsProviderFor(NSString *key);
// The keys in the user's order, the ones switched off left out. An empty list means the mod leaves
// Spotify's own lyrics alone.
NSArray<NSString *> *SGLyricsOrder(void);
void SGLyricsSetOrder(NSArray<NSString *> *keys);   // main thread
BOOL SGLyricsEnabled(void);   // any source at all is on

// Asks the sources in order and merges what they give, on the main queue. nil when none had lyrics.
void SGLyricsFetch(NSString *trackID, void (^done)(SGLyricsResult *result));
// Same as SGLyricsFetch, also reporting whether the request was retired (for example while inactive)
// rather than settled as a miss.
void SGLyricsFetchWithStatus(NSString *trackID, void (^done)(SGLyricsResult *result, BOOL retired));
BOOL SGLyricsMayStartRequest(void);
NSArray *SGLyricsSelection(void);
BOOL SGKaraokeReadBeforeWalk(NSString *track, dispatch_block_t miss);
BOOL SGKaraokeReadingOffline(NSString *track);
void SGLyricsRevokeChangedRefreshes(void);
void SGLyricsDeleteSavedState(void);
void SGLyricsCheckPlayingNames(NSString *track);
BOOL SGLyricsRestoreMiss(NSString *track, SGLyricsResult *metadata);
BOOL SGKaraokeVideoSong(NSString *track, NSString *playing);
void SGKaraokeResetSources(BOOL deleting);
void SGLyricsForgetOffers(NSString *track);
NSArray<NSString *> *SGLyricsClearChoices(void);
NSArray *SGLyricsAskedNames(SGLyricsQuery *query);
extern NSNotificationName const SGLyricsRenamedNotification;
void SGMusixmatchForget(NSString *track);
void SGLyricsCacheReadTranslations(NSString *track, NSString *language, void (^done)(NSDictionary<NSString *, NSString *> *, NSDate *fetchedAt, BOOL expired));
void SGLyricsCacheSaveTranslations(NSString *track, NSString *language, NSDictionary<NSString *, NSString *> *byLine, NSDate *fetchedAt);
#define SGLyricsCredentialDidChange @"spotifyglass.lyrics.credentialDidChange"
BOOL SGKaraokeCancelOfflineRead(NSString *track, BOOL advanceOnly);
void SGLyricsUseOfflineAnswer(NSString *track, SGLyricsResult *answer);
void SGLyricsCheckOfflineFreshness(NSString *track, SGLyricsResult *answer, NSDate *now);
// A Spotify page may join ongoing work, respecting the keeper’s backoff before starting more.
void SGLyricsFetchForSpotify(NSString *trackID, void (^done)(SGLyricsResult *result));
// Main queue. A failed lookup is not a catalog miss; good kept lines always take precedence.
BOOL SGLyricsLoadFailed(NSString *trackID);
// Main queue. The keeper owns the retry clock, including the exhausted request mark.
BOOL SGKaraokeSourceRetryPaused(NSString *trackID);
void SGLyricsNoteLoadFailure(NSString *trackID, BOOL failed);
void SGLyricsNoteSpotifyLoadFailure(NSString *trackID, BOOL failed);
void SGLyricsRetry(NSString *trackID);
// NO once every source has said it has nothing for the track; safe from any thread.
BOOL SGLyricsMayHave(NSString *trackID);
// Starts the walk for a track before anyone has asked, so the answer is in when Spotify's request
// comes; a walk already run or running is left alone. Safe from any thread.
void SGLyricsPrefetch(NSString *trackID);
// What Spotify's own metadata says of a track: 1 has lyrics, 0 has none, -1 not seen yet. The
// player-track hook notes it, and the walk when it names a track; the request hook reads it to send a
// track Spotify has none for to the donor, and the walk to pass Genius over. Safe from any thread.
NSInteger SGLyricsSpotifyHas(NSString *trackID);
void SGLyricsNoteSpotifyHas(NSString *trackID, BOOL has);
// The remote-config values the lyrics feature forces while a source is on, nil for any other flag:
// the player gives its cards this long to load before it shows the list without the slow ones, and
// a source of the mod's can take longer than Spotify's default to answer.
id SGLyricsForcedFlag(NSString *key);
// Set on the requests the mod sends to spclient itself, so the request hook leaves them alone.
extern NSString *const SGLyricsOwnRequestKey;
// On main, credits the song supplying a video's lines. Off main, only the track's own credit is available.
NSString *SGLyricsCreditFor(NSString *trackID);
void SGLyricsSetCredit(NSString *trackID, NSString *name);
// What the walk learned of a credit, by its text: whether it must show, and the links it carries.
// SGLyricsCreditLinks takes the credit or any text holding it, as Spotify's "Lyrics provided by ..."
// does. Main queue.
BOOL SGLyricsCreditRequired(NSString *credit);
NSArray<SGLyricsLink *> *SGLyricsCreditLinks(NSString *text);
// Register provider or restored offline credit metadata without selecting or keeping lyrics. Main queue.
void SGLyricsNoteCredit(SGLyricsResult *result);
// Opens one link at once; two or more as an action sheet held to `from`.
void SGLyricsOpenCreditLinks(NSArray<SGLyricsLink *> *links, UIView *from);
// Turns an install's old Musixmatch switches into an order. Called once, before anything reads one.
void SGLyricsMigrateLegacyKeys(void);

// The requests the sources share; each calls back on the main queue, with nil when it failed.
NSURL *SGLyricsURL(NSString *base, NSDictionary<NSString *, NSString *> *query);
void SGLyricsGetJSON(NSURL *url, NSDictionary<NSString *, NSString *> *headers, void (^done)(id root));
// The same with the reply's status and headers, and the body read whatever the status: an error's
// body says why. response is nil when the request never got an answer.
void SGLyricsGetJSONReply(NSURL *url, NSDictionary<NSString *, NSString *> *headers, void (^done)(id root, NSHTTPURLResponse *response));
void SGLyricsGetText(NSURL *url, void (^done)(NSString *text));
// For the one source that is asked a question rather than sent to an address. body is anything
// NSJSONSerialization writes; nothing is sent at all when it is not.
void SGLyricsPostJSON(NSURL *url, NSDictionary<NSString *, NSString *> *headers, id body, void (^done)(id root));
// Pure transforms run with JSON decoding on the transport worker, before delivery on main.
// Capture immutable inputs only; query/cache state remains owned by the main queue.
void SGLyricsGetJSONTransform(NSURL *url, NSDictionary<NSString *, NSString *> *headers,
                              id (^transform)(id root), void (^done)(id result));
void SGLyricsPostJSONTransform(NSURL *url, NSDictionary<NSString *, NSString *> *headers, id body,
                               id (^transform)(id root), void (^done)(id result));
// One worker/main boundary for pure provider work, including preparation of a manual choice.
// Transport workers may execute immediately; callers on main always enqueue the work.
static inline void SGLyricsTransform(id (^work)(void), void (^done)(id)) {
    dispatch_block_t run = ^{
        id result = work();
        dispatch_async(dispatch_get_main_queue(), ^{ done(result); });
    };
    if (NSThread.isMainThread) dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), run);
    else run();
}
void SGLyricsGetTextTransform(NSURL *url, id (^transform)(NSString *), void (^done)(id));
void SGLyricsGetJSONIn(SGLyricsRequestContext *context, NSURL *url, NSDictionary *headers, void (^done)(id));
void SGLyricsGetJSONTransformIn(SGLyricsRequestContext *context, NSURL *url, NSDictionary *headers, id (^transform)(id), void (^done)(id));
void SGLyricsGetJSONReplyIn(SGLyricsRequestContext *context, NSURL *url, NSDictionary *headers, void (^done)(id, NSHTTPURLResponse *));
void SGLyricsGetTextIn(SGLyricsRequestContext *context, NSURL *url, void (^done)(NSString *));
void SGLyricsGetTextTransformIn(SGLyricsRequestContext *context, NSURL *url, id (^transform)(NSString *), void (^done)(id));
void SGLyricsPostJSONTransformIn(SGLyricsRequestContext *context, NSURL *url, NSDictionary *headers, id body, id (^transform)(id), void (^done)(id));
void SGLyricsSourceRequestIn(SGLyricsRequestContext *context, NSURL *url, NSDictionary *headers, NSData *body, void (^done)(NSData *, NSInteger));
// QQ's crypt=0 lyric field: hex-encrypted zlib or base64 UTF-8/zlib, carrying QRC or LRC.
SGLyricsResult *SGQQMusicResult(id payload);
// Aggregate diagnostic count only; transports also record the outcome on their invocation context.
void SGLyricsNoteReply(NSURLResponse *response, NSError *error);
// A network error or non-success HTTP status, except a catalog's explicit 404 miss.
BOOL SGLyricsReplyFailed(NSURLResponse *response, NSError *error);

// SGTTML.m. Apple Music's TTML as timed lines, the voices already turned into alignments and each
// line's translation and pronunciation added where the head has them; nil when the document holds no
// line the page could show.
NSArray<SGKaraokeLine *> *SGTTMLLines(NSString *xml);
// For a file the listener chose: with "Any" on the Lyrics page and no translation in one of the iPhone's languages,
// its first one is taken, where SGTTMLLines takes none.
NSArray<SGKaraokeLine *> *SGTTMLLinesForImport(NSString *xml);
// LyricsCredits.m. The rows of a song that are sung: without the credits it opens with ("Title - Artist", "作词：…", a rights notice)
// and the roles it ends with. Only an unbroken run at either end goes, and a line with a colon that names no known role is sung.
NSRange SGLyricsSungRange(NSArray<NSString *> *texts, NSString *title, NSString *artist);
// The answer without them, nil when nothing else is left. The first line keeps its time. `kept`, when not NULL, is the lines left.
SGLyricsResult *SGLyricsWithoutCredits(SGLyricsResult *result, NSString *title, NSString *artist, NSRange *kept);
void SGLyricsApplyAgents(NSArray<SGKaraokeLine *> *lines, id agents);
// Provider timing metadata is kept verbatim; page lines retain the parser's order.
SGLyricsResult *SGTTMLResult(NSString *xml, BOOL wordTimed);
// SGLyricsBareText and SGLyricsShownTranslation are declared in Lyrics.h, beside the lines they read.
// Timed `words` take precedence; plain readings follow the source beats or the estimated line.
SGKaraokeLine *SGLyricsPronunciation(NSArray<SGKaraokeWord *> *words, NSString *plain, SGKaraokeLine *of);
NSArray<SGKaraokeLine *> *SGLyricsMergeTiming(NSArray<SGKaraokeLine *> *shown, NSArray<SGKaraokeLine *> *fresh);

// The languages a translation can be asked for in, as language tags ("en", "es"), the first one ""
// for whatever the source has; SGKeyLyricsTranslationLanguage indexes it, so it only ever grows at
// the end. Their names, in English, for the Lyrics page.
NSArray<NSString *> *SGLyricsTranslationLanguages(void);
NSArray<NSString *> *SGLyricsTranslationLanguageNames(void);
// The tag of the language asked for, nil for whatever the source has.
NSString *SGLyricsTranslationLanguage(void);


// The sources themselves, each in its own file.
extern SGLyricsAsk SGBiniLyricsAsk;
extern SGLyricsAsk SGAMLLAsk;
void SGAMLLForget(NSString *trackID);
// Main queue. Returns NO without a callback for duplicate submissions or cooldown.
BOOL SGBiniRequestSync(NSString *track, NSString *isrc, void (^done)(SGLyricsResult *));
extern SGLyricsAsk SGMusixmatchAsk;
// Whether Musixmatch is left alone for a while, as it said that it is asked too often. Main queue.
BOOL SGMusixmatchQuiet(void);
// Musixmatch's community translations of a track into `language`, by SGMusixmatchLineKey of each original
// line, or nil when there are none. A cached answer keeps its original date even on a failed refresh.
void SGMusixmatchTranslations(NSString *trackID, NSString *language, void (^done)(NSDictionary<NSString *, NSString *> *byLine));
typedef void (^SGCommunityReply)(NSDictionary<NSString *, NSString *> *byLine, NSDate *fetchedAt);
SGLyricsRequestContext *SGMusixmatchTranslationsIn(SGLyricsRequestContext *context, NSString *trackID, NSString *language, SGCommunityReply done);
NSString *SGMusixmatchLineKey(NSString *text);
// Copies of the lines with the translations matched in, in a new array; nil when none matched.
NSArray<SGKaraokeLine *> *SGMusixmatchTranslatedLines(NSArray<SGKaraokeLine *> *lines, NSDictionary<NSString *, NSString *> *byLine);
// A richsync body, the JSON array its richsync_body holds, as word timed lines; nil when it has none.
SGLyricsResult *SGMusixmatchRichsyncResult(id body);
extern SGLyricsAsk SGUnisonAsk;
extern SGLyricsAsk SGNetEaseAsk;
extern SGLyricsAsk SGLrcLibAsk;
extern SGLyricsAsk SGLrcLibCopiesAsk;
extern SGLyricsAsk SGSpicyLyricsAsk;
extern SGLyricsAsk SGQQMusicAsk;
extern SGLyricsAsk SGKuGouAsk;
extern SGLyricsAsk SGBugsAsk;
extern SGLyricsAsk SGGenieAsk;
// Alsong.m. ALSong's catalog, over plain HTTP. Its LRC stacks the original, a pronunciation and a
// Korean translation on a stamp; the sheet's lines carry the other two. nil when nothing is sung.
extern SGLyricsAsk SGAlsongAsk;
SGLyricsResult *SGAlsongResult(NSString *lrc);
// The manual search: matches as records best first, each id, title, artist, album (NSString, maybe
// empty); at most 30, title alone when title and artist find none. Main queue; empty on failure.
// Cancel the returned context to abort an in-flight search.
SGLyricsRequestContext *SGAlsongSearch(NSString *title, NSString *artist, NSInteger seconds, void (^done)(NSArray<NSDictionary *> *records));
// A track title as ALSong is asked it, and the search field starts from: guests ("(feat. X)", "feat.X",
// full-width brackets) and a Latin gloss after an original-script title (" - Mikansei Time") left off.
NSString *SGAlsongSearchTitle(NSString *title);
// One sheet by its ALSong id (decimal string), nil when it holds no timed line. Main queue.
void SGAlsongGetID(NSString *identifier, void (^done)(SGLyricsResult *result));
void SGAlsongSheetIn(SGLyricsRequestContext *context, NSString *identifier, void (^done)(SGLyricsResult *result));
extern SGLyricsAsk SGPetitLyricsAsk;
extern SGLyricsAsk SGOpenLyricsAsk;
extern SGLyricsAsk SGLyricsPlusAsk;
extern SGLyricsAsk SGDeezerAsk;

// The newer endpoints return untrusted text as well as JSON. Requests stop at 2 MiB, never follow
// redirects with credentials, and answer once on main. A nil body is GET; any data body is POST.
void SGLyricsSourceRequest(NSURL *url, NSDictionary<NSString *, NSString *> *headers, NSData *body,
                           void (^done)(NSData *data, NSInteger status));

// Small checks shared by these parsers. A time must be finite and within a day; accepting a numeric
// prefix of an error message would silently put the wrong words at the start of a song.
static inline id SGLyricsField(id object, NSString *key) {
    return [object isKindOfClass:NSDictionary.class] ? object[key] : nil;
}
static inline NSString *SGLyricsString(id value, NSUInteger limit) {
    return [value isKindOfClass:NSString.class] && [value length] <= limit ? value : nil;
}
static inline BOOL SGLyricsNumber(id value, double *number) {
    if ([value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()) {
        *number = [value doubleValue];
    } else if ([value isKindOfClass:NSString.class] && [value length] && [value length] <= 32) {
        NSScanner *scanner = [NSScanner scannerWithString:value];
        scanner.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        scanner.charactersToBeSkipped = nil;
        if (![scanner scanDouble:number] || !scanner.isAtEnd) return NO;
    } else return NO;
    return isfinite(*number) && *number >= 0 && *number <= SGKaraokeMaxTimeMs;
}
static inline NSInteger SGLyricsSecondsToMs(id value) {
    double seconds;
    return SGLyricsNumber(value, &seconds) && seconds <= SGKaraokeMaxTimeMs / 1000.0 ? llround(seconds * 1000) : -1;
}
static inline NSString *SGLyricsDecimalID(id value) {
    NSString *text = [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()
        ? [value stringValue] : SGLyricsString(value, 20);
    return text.length && text.length <= 20 &&
        [text rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location == NSNotFound ? text : nil;
}
static inline SGLyricsResult *SGLyricsResultWithLines(NSArray<SGKaraokeLine *> *lines, NSString *provider) {
    if (!lines.count) return nil;
    SGLyricsResult *result = [SGLyricsResult new];
    result.provider = provider;
    result.karaokeLines = SGKaraokeInTimeOrder(lines);
    result.synced = SGKaraokeLinesTiming(lines) != SGKaraokeTimingNone;
    result.wordTimed = SGKaraokeLinesTiming(lines) == SGKaraokeTimingWords;
    NSArray *starts, *texts;
    SGLyricsPageLines(result.karaokeLines, &starts, &texts);
    result.starts = starts;
    result.texts = texts;
    return result;
}
static inline SGLyricsResult *SGLyricsPlainTextResult(id text, NSString *provider) {
    NSString *plain = SGLyricsString(text, 262144);
    if (!plain.length) return nil;
    NSArray *rows = [plain componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    if (rows.count > 4000) return nil;
    NSMutableArray *texts = [NSMutableArray array], *starts = [NSMutableArray array];
    for (NSString *row in rows) {
        NSString *line = [row stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (line.length > 4096) return nil;
        if (line.length) { [texts addObject:line]; [starts addObject:@0]; }
    }
    SGLyricsResult *result = SGLyricsResultWithLines(SGKaraokeStaticLines(texts), provider);
    result.starts = starts;
    result.texts = texts;
    return result;
}

// The one LRC timestamp, read by LrcLib.m's records and LocalFiles/LocalLyrics.m's imported files:
// [mm:ss] with a fraction of tenths, hundredths or thousandths, minutes of one to three digits and a
// ":" before the fraction as some editors write it. A line carries a stamp per time it is sung.
static inline NSRegularExpression *SGLyricsLRCStamp(void) {
    static NSRegularExpression *stamp;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        stamp = [NSRegularExpression regularExpressionWithPattern:@"\\[(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]" options:0 error:nil];
    });
    return stamp;
}
// The milliseconds a stamp of `row` names: its minutes and seconds in ms, plus its fraction as
// thousandths, a one or two digit fraction counting tenths or hundredths.
static inline NSInteger SGLyricsLRCStampMs(NSString *row, NSTextCheckingResult *match) {
    NSInteger minutes = [[row substringWithRange:[match rangeAtIndex:1]] integerValue];
    NSInteger seconds = [[row substringWithRange:[match rangeAtIndex:2]] integerValue];
    NSInteger fraction = 0;
    NSRange part = [match rangeAtIndex:3];
    if (part.location != NSNotFound) {
        NSString *digits = [row substringWithRange:part];
        fraction = digits.integerValue * (digits.length == 1 ? 100 : digits.length == 2 ? 10 : 1);
    }
    return (minutes * 60 + seconds) * 1000 + fraction;
}

static inline BOOL SGLyricsLRCContinuesPrefix(NSString *row, NSUInteger end, NSTextCheckingResult *stamp) {
    while (end < stamp.range.location && [NSCharacterSet.whitespaceCharacterSet characterIsMember:[row characterAtIndex:end]]) end++;
    return end == stamp.range.location;
}

// A positive LRC offset advances the whole sheet, including breaks.
static inline NSInteger SGLyricsLRCOffsetMs(NSArray<NSString *> *rows) {
    static NSRegularExpression *tag;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tag = [NSRegularExpression regularExpressionWithPattern:@"^\\s*\\[offset:\\s*([+-]?[0-9]+)\\s*\\]\\s*$"
            options:NSRegularExpressionCaseInsensitive error:nil];
    });
    for (NSString *row in rows.reverseObjectEnumerator) {
        NSTextCheckingResult *match = [tag firstMatchInString:row options:0 range:NSMakeRange(0, row.length)];
        if (!match) continue;
        NSInteger ms = [row substringWithRange:[match rangeAtIndex:1]].integerValue;
        if (ms >= -SGKaraokeMaxTimeMs && ms <= SGKaraokeMaxTimeMs) return ms;
    }
    return 0;
}

// Every color-lyrics request carries this before the track it asks for.
#define SGLyricsColorLyricsPath @"/color-lyrics/v2/track/"
// The track a color-lyrics URL asks for, out of its path alone: the segment after the first
// SGLyricsColorLyricsPath, nil when the path has none or that segment is empty.
static inline NSString *SGLyricsTrackInURL(NSURL *url) {
    NSString *path = url.path;
    NSRange marker = [path rangeOfString:SGLyricsColorLyricsPath];
    if (marker.location == NSNotFound) return nil;
    NSString *track = [[path substringFromIndex:NSMaxRange(marker)] componentsSeparatedByString:@"/"].firstObject;
    return track.length ? track : nil;
}

SGLyricsResult *SGBugsResult(id root, BOOL timed);
SGLyricsResult *SGGenieResult(NSString *jsonp);
SGLyricsResult *SGLyricsPlusResult(id root);
SGLyricsResult *SGDeezerResult(id root);
@class SGModRow;
SGModRow *SGDeezerARLRow(void);
BOOL SGDeezerARLSet(void);
// Removes the ARL from the Keychain and the login it signed in with (Mod > Clear Keychain); the order stays.
// NO when the Keychain refused the delete, so the ARL is still stored.
BOOL SGDeezerForgetKey(void);
extern SGLyricsAsk SGGeniusAsk;
// Genius.m. The rows of the lyrics in Genius's embed script, "" between stanzas and the [Chorus]
// headings left out; nil when the script is not the shape it reads or holds no line.
NSArray<NSString *> *SGGeniusEmbedRows(NSString *js);

// LrcLib.m. Timed LRC as a synced result, nil when no line in it is timed.
SGLyricsResult *SGLyricsLRCResult(NSString *lrc);
SGLyricsResult *SGLyricsStrictLRCResult(NSString *lrc);
// Lyricsfile.m. LRCLIB's Lyricsfile YAML as word timed lines; nil when it times no word, or is not
// a Lyricsfile 1.0 this reads.
NSArray<SGKaraokeLine *> *SGLyricsfileLines(NSString *yaml);
// Untimed rows as a result: every start 0, a ♪ for each empty row.
SGLyricsResult *SGLyricsPlainResult(NSArray<NSString *> *rows);
// NetEase.m. Word timed lines from NetEase's yrc, or with krc from KuGou's KRC text; nil for none.
NSArray<SGKaraokeLine *> *SGLyricsPieceLines(NSString *body, BOOL krc);
// NetEase's two texts of one reply: the yrc's lines, which can lack the space between two words, with those the lrc has.
NSArray<SGKaraokeLine *> *SGNetEaseLines(NSString *yrc, NSString *lrc);
// SongMatch.m, for QQ Music and KuGou. A title as the two are matched by: lowercased, without spaces,
// punctuation or symbols, ideographic and full width ones included. The artist without whoever is
// featured ("A feat. B" is A). Whether a credited name and the track's artist name the same one: the
// key of either holds the other's, the featured artists left out.
NSString *SGLyricsMatchKey(NSString *text);
NSString *SGLyricsHansTitle(NSString *title);
NSString *SGLyricsChineseTitleKey(NSString *title);
NSString *SGLyricsChineseTitleKeyWithoutGuest(NSString *title);
BOOL SGLyricsOtherScriptCredit(NSString *credit, NSString *lead);
BOOL SGLyricsOtherScript(NSString *credited, NSString *artist);
NSString *SGLyricsLeadArtist(NSString *artist);
BOOL SGLyricsSameArtist(NSString *credited, NSString *artist);
BOOL SGLyricsSameTitle(NSString *first, NSString *second);
BOOL SGLyricsRecordingTag(NSString *folded);
NSString *SGLyricsWithoutGuests(NSString *title);
// What the two catalogs are asked as: a browser.
#define SGLyricsBrowserAgent @"Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
// KuGou.m. A download's base64 content as lines, nil when it is not KRC or holds no timed line.
NSArray<SGKaraokeLine *> *SGKuGouLines(NSString *content);

// SongMatch.m, for the searches that answer with whole songs (Genius, LRCLIB). Text as the two are
// matched by: letters and digits only, lowercase, accents gone and apostrophes closed up, so "Don’t"
// and "dont" read alike across sources. A title with a version in brackets or after " - " set aside
// ("Song (feat. X) - Remastered 2011" is "Song"), and the version words of the track's title, its
// guests left out ("Old Town Road (feat. Billy Ray Cyrus) - Remix" is {remix}). How closely a song
// a catalog names by title and artists is the track: 0 when it is not (another title, or none of its
// artists is the track's lead, or a different version), 3 for a matching recording.
NSString *SGLyricsFoldedText(NSString *text);
NSString *SGLyricsBareTitle(NSString *title);
NSString *SGLyricsBareTitleWithOptions(NSString *title, BOOL soundtrackOnly);
NSSet<NSString *> *SGLyricsTitleVersion(NSString *title);
NSInteger SGLyricsSongRank(NSString *title, NSString *artist, NSString *songTitle, NSArray<NSString *> *songArtists);
// A song's words as two songs are compared by (LyricsWordMatch.m). Made once for each answer, off the main queue: it takes a
// few milliseconds, the comparing next to nothing. nil for no texts.
@interface SGLyricsWordSets : NSObject
+ (instancetype)setsOf:(NSArray<NSString *> *)texts;
@property (nonatomic, readonly) NSArray<NSString *> *texts;
@property (nonatomic, readonly) BOOL strong;   // has a strong word (isStrong), or a censored one
@property (nonatomic, copy) NSArray<NSNumber *> *starts;   // the texts', in ms, where the lines are timed; set for Spotify's
@end
// How many strong words are written out in the texts. Any thread.
NSUInteger SGLyricsStrongWords(NSArray<NSString *> *texts);
// The lines, or a page's texts, with Spotify's words where they have a strong one and Spotify another between the same words. `of` are
// their sets. Timing, number of lines and every other word stay. nil when nothing is swapped. `unfit`: they are the explicit version and
// it cannot be done (swapsFor). For Spotify's words without a strong one. Any queue.
NSArray<SGKaraokeLine *> *SGLyricsCleanLines(NSArray<SGKaraokeLine *> *lines, SGLyricsWordSets *of, SGLyricsWordSets *spotify, BOOL *unfit);
NSArray<NSString *> *SGLyricsCleanTexts(NSArray<NSString *> *texts, SGLyricsWordSets *of, SGLyricsWordSets *spotify, BOOL *unfit);
// Whether two are other songs: both long enough, in one script and one language, and next to nothing of the shorter is in the
// longer. NO whenever that cannot be told: a translation, words romanised another way, a short or wordless song.
BOOL SGLyricsAreOtherSongs(SGLyricsWordSets *a, SGLyricsWordSets *b);
// Whether they are surely one song.
BOOL SGLyricsAreOneSong(SGLyricsWordSets *a, SGLyricsWordSets *b);
// The lines of `timed` with the words `words` has in their places (LyricsWordMatch.m). A run of up to three words that differ,
// as many in both, between two that are the same, takes the other's; no line, time or number of words changes, and a run with
// a starred word stays. nil when `timed` has no word timing or the two have too little in common. Any queue.
// A strong word of `timed` stays when the other has a tame one for it, which is a clean version's or misheard, but for a `clean` track.
NSArray<SGKaraokeLine *> *SGLyricsJoinedLines(NSArray<SGKaraokeLine *> *timed, NSArray<SGKaraokeLine *> *words, BOOL clean);
// Whether SGKeyLyricsJoinPair is on and so are both sources. Lyrics saved without it do not count with it, and the other way.
BOOL SGLyricsJoinsPair(void);
// Whether a source's answer for the track is another song's by Spotify's own words for it, or the explicit version's with no way to
// swap its words (explicitVersion). Main queue.
BOOL SGLyricsIsAnotherSong(NSString *trackID, SGLyricsResult *result);
// Reads the answer's words for the comparing and lays them against Spotify's for the track (`clean`), off the main queue, then runs
// `then` on it; at once when there is nothing to do.
void SGLyricsPrepareWords(NSString *trackID, SGLyricsResult *result, void (^then)(void));
// The lines' texts, one a line, without backing vocals.
NSArray<NSString *> *SGLyricsTextsOf(NSArray<SGKaraokeLine *> *lines);
// Spotify's own words for a track that is not explicit, when they are known and none is strong or censored: untimed texts, else nil.
SGLyricsResult *SGLyricsSpotifyCleanWords(NSString *trackID);
// LyricsWords.m. The clean words of `result`, the track's kept answer, in place of its own: in the result, the lines shown and the
// saved file. Words filled in before go when one is strong. YES when anything changed. Main queue.
BOOL SGLyricsTakeClean(NSString *trackID, SGLyricsResult *result);
// Spotify's own lines for the track, as they come in. Lyrics kept for it that turn out to be another song's are let go, and the
// sources asked again. nil lines look at what is kept again, with the words known already. `then` runs once that is looked at.
// Main queue.
void SGLyricsNoteSpotifyLines(NSString *trackID, NSArray<SGKaraokeLine *> *lines, void (^then)(void));
BOOL SGLyricsHasSpotifyWords(NSString *trackID);
// How a catalog's record fits the track, by every way a title is written: guests, versions ("- Remastered 2011", "(Live)"),
// accents, punctuation and censored letters aside, a second name in brackets, after a slash or in another script counted, and
// romanised words as any system writes them; "Pt. 2" is not "Pt. 1". An English title and a romanised one cannot be told to be
// one song: only a name the catalog lists can say it.
typedef NS_ENUM(NSInteger, SGLyricsFit) {
    SGLyricsFitNone,     // another song or artist
    SGLyricsFitUnread,   // in another script, and not read as the track's; also when the record names nothing
    SGLyricsFitRead,     // in another script, read as the track's
    SGLyricsFitName,     // the track's name, the version aside
    SGLyricsFitSame,
};
SGLyricsFit SGLyricsTitleFit(NSString *found, NSString *title);
// With the artist: a name in another script counts when the title is known to be the track's. `titles` are all the names the
// catalog has for the song. An empty list says nothing.
SGLyricsFit SGLyricsRecordFit(NSArray<NSString *> *titles, NSArray<NSString *> *artists, NSString *title, NSString *artist);
// The records that fit by `least` or better, the best first, then the nearest in length (`off`), then as the search has them.
NSArray<NSDictionary *> *SGLyricsBestFirst(NSArray<NSDictionary *> *records, SGLyricsFit least, SGLyricsFit (^fit)(NSDictionary *record), NSInteger (^off)(NSDictionary *record));
// Genius's search, which the lyrics source (Genius.m) and the line meanings (LyricsMeanings/Meanings.m)
// both ask: its address, what it is asked for a track, and the song in its reply that is the track, as
// SGLyricsSongRank tells. nil when none is, or
// the track is an instrumental or karaoke version, since Genius files the words under the song.
#define SGGeniusSearchURL @"https://genius.com/api/search/song"
NSDictionary<NSString *, NSString *> *SGGeniusSearchQuery(NSString *title, NSString *artist);
NSNumber *SGGeniusSongIn(NSDictionary *response, NSString *title, NSString *artist);

// SpicyLyrics.m. Its key in the order; whether the user's own API key is in the Keychain; what keeps
// it from answering, for its row on the sources page ("Needs a key", why the key was refused), nil
// while nothing does; the Lyrics page's row that sets or removes the key; and an API response as
// lines, nil when it has none.
extern NSString *const SGSpicyLyricsKey;
BOOL SGSpicyLyricsKeySet(void);
void SGSpicyLyricsResetCooldown(void);
void SGSpicyLyricsForget(NSString *trackID);
BOOL SGSpicyLyricsRefused(void);
// Removes the key from the Keychain and forgets a refusal (Mod > Clear Keychain); the order stays.
// NO when the Keychain refused the delete, so the key is still stored.
BOOL SGSpicyLyricsForgetKey(void);
NSString *SGSpicyLyricsStatus(void);
@class SGModRow;
SGModRow *SGSpicyLyricsKeyRow(void);
SGLyricsResult *SGSpicyLyricsResult(id root);

UIViewController *SGLyricsSourcesPage(void);   // the ordered list on the Lyrics page

// LyricsPick.m. The source picked for a track from the redesigned player's ⋯, which may be lower in the order
// than the one that answered (issue #67). Saved sheets restore the choice on subsequent launches;
// local files keep it only in memory. A walk asks the picked source first. Main queue.
NSString *SGLyricsChosenSource(NSString *trackID);
void SGLyricsRestoreSourceChoice(NSString *trackID, NSString *key);
// Every source in the order is asked for the track at once, with no answer awaited, and the answers are
// kept for the last few tracks; SGLyricsOffersDidChangeNotification is posted as each one answers.
void SGLyricsAskOffers(NSString *trackID);
// What they have answered, asking nothing: the sources with lines so far, and in `asking` the keys still out.
NSDictionary<NSString *, SGLyricsResult *> *SGLyricsOffersSoFar(NSString *trackID, NSArray<NSString *> **asking);
// The sources that could not say when they were last asked for the track, by key, with a short reason to show. They
// have neither lines nor "no lyrics", and SGLyricsAskOffers asks them again.
NSDictionary<NSString *, NSString *> *SGLyricsOffersUnanswered(NSString *trackID);
// Posted on the main queue (object the track's id) each time one of those sources answers.
extern NSNotificationName const SGLyricsOffersDidChangeNotification;
// Makes the offer of `key` the track's lyrics now, everywhere they show, and posts
// SGLyricsSourceChosenNotification (object the track's id) once its lines are kept.
void SGLyricsChooseSource(NSString *trackID, NSString *key);
// Drops the track's pick and puts back what the order had chosen, shown before the first pick, the same way.
void SGLyricsChooseAutomatic(NSString *trackID);
// A walk under way at the track's first pick has ended with `lyrics`: that is what Automatic puts back.
void SGLyricsNoteOrderChoice(NSString *trackID, SGLyricsResult *lyrics);
// The next switch to Automatic must resolve again, without changing the current pick.
void SGLyricsForgetAutomaticFallback(NSString *trackID);
// A walk found the track's pick `key` answering no lines, or switched off: the pick goes, so the menu shows
// Automatic over the order's answer the walk goes on to. Nothing when the track's pick is another by now.
void SGLyricsDropChoice(NSString *trackID, NSString *key);
extern NSNotificationName const SGLyricsSourceChosenNotification;
// LyricsSources.m, for LyricsPick.m: the query a walk would start with, and a picked answer kept as the walk's.
SGLyricsQuery *SGLyricsQueryFor(NSString *trackID);
// Names a track the player has not named, for a walk asked for a track that is not playing (Pixie's offline lyrics).
// Main queue, before SGLyricsFetch.
void SGLyricsNoteTrackNames(NSString *trackID, NSString *title, NSString *artist);
// How many source requests have failed since launch; any thread.
NSUInteger SGLyricsFailures(void);
void SGLyricsKeepChosen(NSString *trackID, SGLyricsResult *result);
// The walk's kept answer: a result (possibly provisional), NSNull for none, nil when not kept.
id SGLyricsKeptAnswer(NSString *trackID);
// Automatic: retires the picked sheet and disk entry, preserving waiters for the configured order.
void SGLyricsRestoreKept(NSString *trackID, id kept);
#import "SGBoundedRequest.h"

static inline BOOL SGLyricsIsSpotifyTrackID(NSString *trackID) {
    if (![trackID isKindOfClass:NSString.class] || trackID.length != 22) return NO;
    NSCharacterSet *base62 = [NSCharacterSet characterSetWithCharactersInString:
        @"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"];
    return [trackID rangeOfCharacterFromSet:base62.invertedSet].location == NSNotFound;
}
