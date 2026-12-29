#import "LyricsModels.h"

// One walk down the order for one track. Main queue only.
@interface SGLyricsWalk : NSObject
@property (nonatomic, copy) NSArray<NSString *> *order;
@property (nonatomic) NSUInteger index;
@property (nonatomic) BOOL typeFirst;
@property (nonatomic) BOOL wordWindow, waitingForPriority;
@property (nonatomic) BOOL concurrent, finished, instrumental;
@property (nonatomic) BOOL budgetReached;
@property (nonatomic) BOOL previewing;
@property (nonatomic) BOOL deferred;
@property (nonatomic, strong) NSMutableSet<NSString *> *started, *inFlight;
@property (nonatomic, strong) dispatch_source_t hedgeTimer, budgetTimer, pickTimer;
@property (nonatomic, strong) NSMutableSet<SGLyricsRequestContext *> *invocations;
@property (nonatomic) BOOL answered;
@property (nonatomic, copy) NSArray<NSString *> *originalOrder;
@property (nonatomic) NSUInteger lineRank, pageRank;
@property (nonatomic) SGKaraokeTiming pageTiming;
@property (nonatomic, strong) SGLyricsQuery *query;
@property (nonatomic, copy) NSArray *askedAs;
@property (nonatomic) BOOL renamed, publishing;
@property (nonatomic, strong) SGLyricsResult *merged;
// Released once; sg_walks and the delivery generation remain the identity after they are drained.
@property (nonatomic, strong) NSMutableArray *waiting;
// Sources that needed a name the query did not have when their turn came.
@property (nonatomic, strong) NSMutableArray<NSString *> *passedOver;
@property (nonatomic, strong) SGLyricsPinStamp *generation;
@property (nonatomic) NSUInteger retries, recoveryInFlight;
@property (nonatomic, copy) void (^remainingRecoveryRequests)(SGLyricsWalk *);
@property (nonatomic, strong) SGLyricsLease *lease;
@property (nonatomic, copy) NSArray *selection;
@property (nonatomic, strong) SGLyricsResult *offline;
@property (nonatomic, strong) SGLyricsDiskRecord *destination;
@property (nonatomic) BOOL awaitingName;
@property (nonatomic, strong) NSMutableOrderedSet<NSString *> *failures;
@property (nonatomic, strong) NSMutableSet<NSString *> *confirmedMisses;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNull *> *emptyReplies;
@property (nonatomic, copy) NSArray *missKey;
@property (nonatomic, strong) NSMutableDictionary<NSString *, SGLyricsResult *> *answers;
@property (nonatomic, strong) NSMutableArray<NSString *> *sequence;
@property (nonatomic, strong) SGLyricsResult *pending;
@property (nonatomic, strong) NSNumber *pin;
@property (nonatomic) BOOL pinAlsong, pinnedAnswered, unconfirmedPinMiss, replaying, terminal, settled, retryScheduled;
// The source picked for the track when the walk started, asked first.
@property (nonatomic, copy) NSString *picked;
// The picked source answered with lines, which are the walk's answer however they are timed.
@property (nonatomic) BOOL pickedAnswered;
// Doubtful answers by source, out of the ranking until the walk ends with nothing else.
@property (nonatomic, strong) NSMutableDictionary<NSString *, SGLyricsResult *> *doubtfulReplies;
// Any answer was turned down as another song's words or unusable explicit version, so an empty walk is no "no lyrics" to save.
@property (nonatomic) BOOL turnedDown;
// SGLyricsJoinsPair() as the walk began, and neither of the two is the pick. `partnerOut` and `partnerFailed`: of the two, the
// first has lines to join and the other is still out or failed. `joined`: the two as one answer once worked out.
@property (nonatomic) BOOL joins, joining, partnerOut, partnerFailed;
@property (nonatomic, strong) SGLyricsResult *joined;
@end

BOOL SGLyricsWalkIsAnotherSong(SGLyricsWalk *walk, NSString *key, SGLyricsResult *result);
BOOL SGLyricsWalkCanJoin(SGLyricsWalk *walk, NSString *key);

BOOL SGLyricsCurrentWalk(SGLyricsWalk *walk);
void SGLyricsCancelInvocations(SGLyricsWalk *walk);
SGLyricsResult *SGLyricsFetchedSnapshot(SGLyricsResult *fresh);
BOOL SGLyricsCompleteSync(SGLyricsResult *answer);
SGKaraokeTiming SGLyricsSheetTiming(NSArray<SGKaraokeLine *> *lines);
BOOL SGLyricsTimingAllowed(NSString *key, SGKaraokeTiming timing);
NSComparisonResult SGLyricsCompareLines(NSArray<SGKaraokeLine *> *candidate, NSArray<SGKaraokeLine *> *incumbent);
BOOL SGLyricsOutrankedLineSource(SGLyricsWalk *walk, SGLyricsProvider *provider);
NSArray<NSString *> *SGLyricsBlockers(SGLyricsWalk *walk);
void SGLyricsReselect(SGLyricsWalk *walk);
void SGLyricsKeepReply(SGLyricsWalk *walk, NSString *key, SGLyricsResult *fresh);
void SGLyricsFallBackOnDoubtful(SGLyricsWalk *walk);
