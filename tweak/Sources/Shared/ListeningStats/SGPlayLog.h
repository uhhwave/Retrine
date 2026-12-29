// The plays Listening stats counts, kept on the phone: recorded as they happen, merged in from Spotify's own
// data export, and added up into tops, chart bars and streaks for a calendar period. The Mac harness
// (harness/listening-stats) builds the same persistence code; iOS also holds a background-task assertion.
//
// The log is a text file of one play per line, appended to as plays end, so recording costs one write:
//     end <tab> ms <tab> uri <tab> title <tab> artist <tab> album
// `end` is when the play stopped, in Unix seconds, which is what both of Spotify's export shapes record.
//
// Entry points and snapshots belong to main. Loading/imports run on a serial IO queue.
// Recorder writes append and sync in order on a separate queue, never waiting for imports or blocking main.
// The parsers are pure and run on any thread. One live writer owns a given path.
#import <Foundation/Foundation.h>

@interface SGPlay : NSObject
@property (nonatomic) int64_t end;   // Unix seconds, when the play stopped
@property (nonatomic) int64_t ms;    // how long it was listened to
@property (nonatomic, copy) NSString *uri, *title, *artist, *album;   // uri and album may be empty, never nil
// The first two flags and per-file occurrence are parser-only. A seventh "spotify"
// field distinguishes an imported timestamp from a recorder journal identifier.
@property (nonatomic) BOOL exactImport;
@property (nonatomic) BOOL extendedImport;
@property (nonatomic) NSUInteger occurrence;
@property (nonatomic) BOOL fromSpotify;
@end

FOUNDATION_EXPORT NSNotificationName const SGPlayLogDidChangeNotification;
// Synchronous on main, once per erase, before any new recorder interval can publish.
FOUNDATION_EXPORT NSNotificationName const SGPlayLogDidEraseNotification;

// A play counts once it has run 30 s, or half of a track shorter than a minute.
enum { SGPlayMinimumMs = 30000 };
BOOL SGPlayCounts(double listenedSeconds, double durationSeconds);

// One play's continuous-clock listening intervals; Unix time is only its calendar end date.
// A pause preserves the last listened instant. Elapsed time must include device sleep.
@interface SGPlayClock : NSObject
@property (nonatomic, readonly) NSTimeInterval listenedSeconds, endedAt;
@property (nonatomic) NSTimeInterval secondsPerPlay;
- (void)setPlaying:(BOOL)playing elapsed:(NSTimeInterval)elapsedSeconds at:(NSTimeInterval)unixSeconds;
@end

// Retrine's versioned history object, or either Spotify shape: StreamingHistory_music_*.json (endTime,
// artistName, trackName, msPlayed) or the extended Streaming_History_Audio_*.json (ts, ms_played,
// master_metadata_*, spotify_track_uri). For Spotify only, podcasts and plays under SGPlayMinimumMs
// are left out. Nil when unsupported, malformed or over the file/row limits below.
NSArray<SGPlay *> *SGPlaysFromExport(NSData *json);
// Retrine's version 1 history envelope (not a Spotify export). All six SGPlay fields are retained,
// including counted short tracks. Unknown versions or malformed local rows reject the whole file.
NSData *SGHistoryJSON(NSArray<SGPlay *> *plays, NSError **error);
// Writes a new temporary file; never replaces an existing destination.
BOOL SGWriteHistoryJSON(NSArray<SGPlay *> *plays, NSURL *url, NSError **error);
// The .json files inside a zip, such as the export as Spotify mails it. Empty when it is not a zip.
NSArray<NSData *> *SGJSONFilesInZip(NSData *zip);

@interface SGHistoryImport : NSObject
@property (nonatomic, copy) NSArray<SGPlay *> *plays;
@property (nonatomic) NSUInteger files, skipped;
@end
// File IO/parsing: call off main. Selected files or folders only; no symlinks, hidden files or packages.
// Security-scoped access and coordinated reads are balanced here. Limits: 8 levels, 10k visited
// entries, 1000 files, 64 MiB per JSON, 256 MiB total input/expanded data and one million plays.
SGHistoryImport *SGReadHistoryURLs(NSArray<NSURL *> *urls);

@interface SGPlayLog : NSObject
- (instancetype)initWithPath:(NSString *)path;
// Last published immutable snapshot/error; neither getter performs IO or waits for the IO queue.
// Before initial loading completes the snapshot contains only newly recorded plays.
@property (nonatomic, readonly) NSArray<SGPlay *> *plays;
@property (nonatomic, readonly) NSError *loadError;
// Main-thread cursor for incremental readers. Changes when history is replaced (load/fold/import/erase),
// never on recorder appends. An index from another generation must be discarded.
@property (nonatomic, readonly) NSUInteger playsGeneration;
// Immutable suffix only; index must be within the current generation's published play count.
- (NSArray<SGPlay *> *)playsFromIndex:(NSUInteger)index;
// Startup recovers the recorder journal and removes abandoned staging files off main.
- (void)loadWithCompletion:(void (^)(void))completion;
- (void)record:(SGPlay *)play;
// Main-queue acknowledgement of all earlier recorder writes/erases, independent of imports.
// Snapshots publish only durable plays. Loading/folding also wait off main for earlier writes.
- (void)finishPendingWritesWithCompletion:(void (^)(NSError *error))completion;
// UIApplicationWillTerminate and the mod's own restart (SGWillRestartNotification) only: waits at most one second for the recorder, never bulk work/main callbacks.
- (BOOL)drainForTermination;
// Retrine rows match all six fields. Spotify exports pair one-to-one across sources
// within 90 s. Same-source timestamps keep repeats; overlapping files count once.
- (void)merge:(NSArray<SGPlay *> *)plays completion:(void (^)(NSUInteger added, NSError *error))completion;
// Clears the snapshot immediately; disk deletion follows earlier recorder writes on their queue.
- (void)erase;
@end

NSArray<SGPlay *> *SGStatsSnapshot(NSArray<SGPlay *> *local, NSArray<SGPlay *> *other);

// One line of a top list: a track (detail is its artist), an artist (no detail) or an album (its artist).
@interface SGStatEntry : NSObject
@property (nonatomic, copy) NSString *name, *detail;
@property (nonatomic) NSUInteger plays;
@property (nonatomic) int64_t ms;
@property (nonatomic, copy) NSArray<NSNumber *> *places, *valuesThen;
@end

@interface SGStats : NSObject
@property (nonatomic) NSUInteger plays;
@property (nonatomic) int64_t ms;
// Most played first, then most listened to; at most `top` of each.
@property (nonatomic, copy) NSArray<SGStatEntry *> *tracks, *artists, *albums;
@property (nonatomic, copy) NSArray<NSNumber *> *days;
@property (nonatomic) int64_t daysFrom;
@end

// A track's identity in every top list and in import deduplication: its title and artist, case-insensitively.
NSString *SGTrackKey(SGPlay *play);
// The order of every top list: most plays, then most listening time, then name.
NSComparisonResult SGTopOrder(SGStatEntry *a, SGStatEntry *b);

// The plays that ended at or after `since` (Unix seconds; 0 for all of them), added up.
SGStats *SGStatsSince(NSArray<SGPlay *> *plays, int64_t since, NSUInteger top);
// The plays that ended in [start, end) (Unix seconds; INT64_MAX for no end), added up the same way.
SGStats *SGStatsBetween(NSArray<SGPlay *> *plays, int64_t start, int64_t end, NSUInteger top);
typedef struct { int64_t from, to; } SGSpan;
SGStats *SGStatsOver(NSArray<SGPlay *> *plays, NSInteger days, SGSpan span, int64_t now, NSUInteger top, BOOL byTime);

@interface SGListeningStreaks : NSObject
@property (nonatomic) NSUInteger current, best;
// The first and last local day (each its start) of the current streak and of the best one, the latest
// best on a tie; nil while the streak is 0.
@property (nonatomic, strong) NSDate *currentStart, *currentEnd, *bestStart, *bestEnd;
@end
// Inputs are already-counted log records (do not apply the Spotify import threshold again).
// Each play belongs to its ending local day/hour. Streaks ignore future days; current may end yesterday.
SGListeningStreaks *SGStreaks(NSArray<SGPlay *> *plays, NSDate *now, NSCalendar *calendar);
// Always 24 entries indexed 0…23, including empty hours; repeated DST hours share a bucket.
NSArray<SGStatEntry *> *SGHourlyStats(NSArray<SGPlay *> *plays, int64_t since, NSCalendar *calendar);
// The same for the plays that ended in [start, end) (INT64_MAX for no end).
NSArray<SGStatEntry *> *SGHourlyStatsBetween(NSArray<SGPlay *> *plays, int64_t start, int64_t end, NSCalendar *calendar);

// The calendar periods the page steps through, in the supplied calendar and its time zone. A week starts on
// the calendar's firstWeekday; every period starts at the start of its first day, which is 01:00 on a day a
// time zone skips midnight, so DST weeks and days are an hour short or long.
typedef NS_ENUM(NSInteger, SGStatsPeriod) { SGStatsPeriodWeek, SGStatsPeriodMonth, SGStatsPeriodYear };
// The period holding `date`, as [its start, the next one's start). Nil outside what NSCalendar can represent.
NSDateInterval *SGPeriodInterval(SGStatsPeriod period, NSDate *date, NSCalendar *calendar);
// The period `steps` whole periods after (negative: before) the one holding `date`.
NSDateInterval *SGPeriodStep(SGStatsPeriod period, NSDate *date, NSInteger steps, NSCalendar *calendar);

// One bar of a period's chart: a local day of a week or month, or a month of a year.
@interface SGStatBucket : NSObject
@property (nonatomic) int64_t start, end;   // Unix seconds, [start, end)
@property (nonatomic) NSUInteger plays;
@property (nonatomic) int64_t ms;
@end
// The days (week, month) or months (year) of the period holding `date`, in order and empty ones included,
// each with the plays that ended in it. Empty when the period cannot be represented.
NSArray<SGStatBucket *> *SGPeriodBuckets(NSArray<SGPlay *> *plays, SGStatsPeriod period, NSDate *date, NSCalendar *calendar);
