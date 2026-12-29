// The chain: sources asked in order or all at once, with timed lyrics answering promptly.
//
// Stopping at the first answer is what makes the lyrics card under the player appear at all. For a
// track Spotify has no lyrics of its own for, the card is only offered when the answer to Spotify's
// lyrics request arrives within about a second of the player building its list of cards; a walk that
// went on through every source for word timing took three seconds and more, and the card never came.
// Word timing first (the default) answers just as soon, then keeps looking for finer timing,
// keeping source priority for ties. All at once keeps the first word-timed answer to arrive.
#import "Core/SGCore.h"
#import "Core/SGOptionalWork.h"
#import "LyricsInvocation.h"
#import "LyricsSourceState.h"
#import "LyricsWalk.h"
#import "LyricsWords.h"
#import "Shared/LyricsSources/LyricsCache.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Lyrics/LyricsStore.h"
#import "Shared/Lyrics/KaraokeTiming.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/LocalFiles/LocalLyrics.h"

static const NSUInteger kKeptTracks = 40;

BOOL SGLyricsMayStartRequest(void) {
    return UIApplication.sharedApplication.applicationState == UIApplicationStateActive || SGLyricsBackgroundNeeded();
}

#pragma mark - the walk

// Main queue only, except sg_missing.
@implementation SGLyricsInterest
@end

extern id SGLyricsResolveAnswer(NSString *track, NSArray **display, BOOL *protectedAnswer);
extern void SGKaraokeReconcile(NSString *track, SGLyricsInterest *interest);
extern SGLyricsInterest *SGKaraokeAssignedInterest(NSString *track);
extern void SGKaraokeLeavePlayback(NSString *track);
extern void SGKaraokePruneRequests(void);
void SGLyricsRequestOwned(SGLyricsInterest *interest, BOOL disk, void (^done)(SGLyricsResult *, BOOL));

SGLyricsInterest *SGLyricsNewInterest(NSString *track, id owner, BOOL (^valid)(void)) {
    SGLyricsInterest *interest = [SGLyricsInterest new];
    interest.track = track;
    interest.owner = owner ?: [NSObject new];
    interest.valid = valid;
    return interest;
}

BOOL SGLyricsInterestCurrent(SGLyricsInterest *interest) {
    return interest && !interest.retired && (!interest.valid || interest.valid());
}

BOOL SGLyricsInterestForTrack(SGLyricsInterest *interest, NSString *track) {
    return [interest.track isEqual:track];
}

BOOL SGLyricsMayStart(SGLyricsInterest *interest) {
    return SGLyricsInterestCurrent(interest) && SGLyricsMayStartRequest();
}

static void settle(NSArray<SGLyricsInterest *> *interests, SGLyricsResult *answer, BOOL retired) {
    NSMutableArray<dispatch_block_t> *deliveries = nil;
    for (SGLyricsInterest *interest in interests) {
        void (^done)(SGLyricsResult *, BOOL) = interest.completion;
        if (!done) continue;
        interest.completion = nil;
        if (!deliveries) deliveries = [NSMutableArray array];
        [deliveries addObject:^{
            BOOL skipped = retired || !SGLyricsInterestCurrent(interest);
            interest.retired = YES;
            done(skipped ? nil : answer, skipped);
        }];
    }
    for (dispatch_block_t deliver in deliveries) deliver();
}

static NSMutableDictionary<NSString *, id> *sg_kept;
static SGLyricsRecency sg_keptOrder = {.limit = kKeptTracks};
static NSCache<NSArray *, NSDictionary *> *sg_partialMisses;
static NSMutableDictionary<NSString *, NSMutableArray *> *sg_waiting;
NSNotificationName const SGLyricsPlaybackRequestsDidIdleNotification = @"spotifyglass.lyrics.playbackRequestsDidIdle";
static void playbackRequestEnded(void) {
    static BOOL queued;
    if (queued) return;
    queued = YES;
    // A retiring walk can synchronously restart or deliver into another fetch.
    dispatch_async(dispatch_get_main_queue(), ^{
        queued = NO;
        if (!SGLyricsPlaybackRequestsActive())
            [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsPlaybackRequestsDidIdleNotification object:nil];
    });
}

static NSMutableArray *takeWaiters(NSString *track) {
    NSMutableArray *waiting = sg_waiting[track];
    if (waiting) {
        [sg_waiting removeObjectForKey:track];
        playbackRequestEnded();
    }
    return waiting;
}

static NSMutableArray *takePendingRecipients(NSString *track) {
    NSMutableArray *pending = nil;
    for (SGLyricsInterest *interest in takeWaiters(track)) {
        if (!interest.completion) continue;
        if (!pending) pending = [NSMutableArray array];
        [pending addObject:interest];
    }
    return pending;
}
static NSMutableDictionary<NSString *, SGLyricsWalk *> *sg_walks;
static NSString *sg_playing;
static NSObject *sg_visit;
static NSUInteger sg_renames;
static NSString *sg_settlingTrack;
static dispatch_source_t sg_nameTimer;
static NSMutableArray<SGLyricsInterest *> *sg_settlingPages;
static void admitLyrics(SGLyricsInterest *interest, BOOL disk);
static void keepWalkAnswer(NSString *track, id answer);
// A definite miss carries its originating selection to a later Spotify timing request.
static NSMutableDictionary<NSString *, id> *sg_missing;
static NSMutableDictionary<NSString *, SGLyricsWordSets *> *sg_spotifyWords;
static SGLyricsRecency sg_spotifyWordsOrder = {.limit = 20};
static NSMutableSet<NSString *> *sg_failed;
static NSMutableSet<NSString *> *sg_spotifyFailed;
NSNotificationName const SGLyricsDidReloadNotification = @"spotifyglass.lyrics.didReload";
static const NSUInteger kMissingTracks = 200;

// Main queue; missing marks outlive the answer cache, but not an unlimited number of completed tracks.
static void pruneMissing(NSString *newest) {
    NSString *playing = SGKaraokePlayingTrack();
    @synchronized (sg_missing) {
        if (sg_missing.count <= kMissingTracks) return;
        NSMutableSet<NSString *> *completed = [NSMutableSet setWithArray:sg_missing.allKeys];
        [completed minusSet:[NSSet setWithArray:sg_waiting.allKeys]];
        NSUInteger count = completed.count;
        for (NSString *track in completed) {
            if (count <= kMissingTracks) break;
            if ([track isEqualToString:playing] || [track isEqualToString:newest]) continue;
            [sg_missing removeObjectForKey:track];
            if (sg_kept[track] == NSNull.null) SGLyricsCacheRemove(sg_kept, &sg_keptOrder, track);
            count--;
        }
    }
}

void SGLyricsSourcesSetUp(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_kept = [NSMutableDictionary dictionary];
        sg_partialMisses = [NSCache new];
        sg_partialMisses.countLimit = kKeptTracks;
        sg_waiting = [NSMutableDictionary dictionary];
        sg_walks = [NSMutableDictionary dictionary];
        [NSNotificationCenter.defaultCenter addObserverForName:SGLyricsCredentialDidChange object:nil queue:nil
            usingBlock:^(NSNotification *note) { SGLyricsRevokeChangedRefreshes(); }];
        sg_missing = [NSMutableDictionary dictionary];
        sg_spotifyWords = [NSMutableDictionary dictionary];
        sg_failed = [NSMutableSet set];
        sg_spotifyFailed = [NSMutableSet set];
        SGLyricsInitializeMetadata(kKeptTracks);
        SGLyricsInitializePins();
    });
}

static void whenNamed(NSString *trackID, NSTimeInterval waited, NSMutableArray *waiting);

void SGLyricsInstallPinnedAnswer(NSString *trackID, NSNumber *identifier, SGLyricsResult *result) {
    NSArray *waiting = takeWaiters(trackID);
    SGKaraokeForgetLyrics(trackID);
    result.recordID = identifier;
    keepWalkAnswer(trackID, result);
    @synchronized (sg_missing) { [sg_missing removeObjectForKey:trackID]; }
    SGKaraokeKeepSourceLines(trackID, result.karaokeLines ?: @[], result);
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsPinDidChangeNotification object:trackID];
    settle(waiting, result, NO);
}

static void reloadTrack(NSString *trackID, BOOL unpin) {
    if (!trackID.length) return;
    SGLyricsSourcesSetUp();
    SGLyricsRetire(trackID);
    if (unpin) SGLyricsRemovePin(trackID);
    SGLyricsDropChoice(trackID, SGLyricsChosenSource(trackID));
    SGLyricsForgetOffers(trackID);
    SGMusixmatchForget(trackID);
    SGSpicyLyricsForget(trackID);
    SGLyricsCacheRemove(sg_kept, &sg_keptOrder, trackID);
    @synchronized (sg_missing) { [sg_missing removeObjectForKey:trackID]; }
    SGLyricsForgetCredit(trackID);
    // A new waiter array retires the old walk while keeping everyone who still needs its answer.
    NSMutableArray *waiting = takePendingRecipients(trackID);
    SGKaraokeForgetLyrics(trackID);
    [NSNotificationCenter.defaultCenter postNotificationName:unpin ? SGLyricsPinDidChangeNotification : SGLyricsDidReloadNotification object:trackID];
    if (waiting) {
        for (SGLyricsInterest *interest in waiting) interest.userInitiated = YES;
        sg_waiting[trackID] = waiting;
        whenNamed(trackID, 0, waiting);
    }
    SGKaraokeRequestExplicitly(trackID);
}

void SGLyricsUnpin(NSString *trackID) { reloadTrack(trackID, YES); }
void SGLyricsReload(NSString *trackID) { reloadTrack(trackID, NO); }

// How long a lyrics request waits for the player to name its track before the walk starts without a
// name. The request routinely lands a few hundred milliseconds before the player reports the track
// it belongs to, and a walk started in that gap passes over every source that searches by name.
static const NSTimeInterval kNameWait = 1.5, kNamePoll = 0.1;

static BOOL named(SGLyricsQuery *query) {
    return query.title.length && query.artist.length;
}

NSNotificationName const SGLyricsRenamedNotification = @"spotifyglass.lyrics.renamed";

NSArray *SGLyricsAskedNames(SGLyricsQuery *query) {
    return named(query) ? @[query.title, query.artist, @(query.seconds)] : nil;
}

static BOOL differentNames(NSArray *asked, SGLyricsQuery *query) {
    if (!asked || !named(query)) return NO;
    NSString *artist = asked[1];
    NSInteger seconds = [asked[2] integerValue];
    if (seconds > 0 && query.seconds > 0 && labs(seconds - query.seconds) > 1) return YES;
    return ![asked[0] isEqual:query.title] || !([artist isEqual:query.artist] ||
        [artist hasPrefix:[query.artist stringByAppendingString:@", "]] ||
        [query.artist hasPrefix:[artist stringByAppendingString:@", "]]);
}

@implementation SGLyricsWalk
@end

static void cancelTimer(dispatch_source_t timer) {
    if (!timer) return;
    dispatch_source_cancel(timer);
    dispatch_source_set_event_handler(timer, nil);
}

static dispatch_source_t afterSeconds(NSTimeInterval seconds, dispatch_block_t block) {
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                              DISPATCH_TIME_FOREVER, 0);
    dispatch_source_set_event_handler(timer, ^{
        cancelTimer(timer);
        block();
    });
    dispatch_resume(timer);
    return timer;
}

static void finishNameReport(BOOL retired) {
    NSArray *pages = sg_settlingPages;
    sg_settlingPages = nil;
    sg_settlingTrack = nil;
    cancelTimer(sg_nameTimer);
    sg_nameTimer = nil;
    if (retired) settle(pages, nil, YES);
    else for (SGLyricsInterest *page in pages) admitLyrics(page, YES);
}

void SGLyricsPlayingReport(NSString *track) {
    static const NSTimeInterval settleNamesSeconds = 0.5;
    if (sg_settlingTrack && ![track isEqual:sg_settlingTrack]) finishNameReport(YES);
    cancelTimer(sg_nameTimer);
    sg_settlingTrack = track;
    sg_nameTimer = afterSeconds(settleNamesSeconds, ^{
        sg_nameTimer = nil;
        SGLyricsCheckPlayingNames(track);
        if ([track isEqual:sg_settlingTrack]) finishNameReport(NO);
    });
}

static BOOL ownsWalk(SGLyricsWalk *walk) {
    return sg_walks[walk.query.trackID] == walk && [walk.generation isEqual:SGLyricsPinGeneration(walk.query.trackID)];
}

void SGLyricsRevokeChangedRefreshes(void) {
    NSArray *selection = nil;
    for (SGLyricsWalk *walk in sg_walks.allValues) {
        if (!walk.offline || sg_kept[walk.query.trackID] != walk.offline) continue;
        if (!selection) selection = SGLyricsSelection();
        if (![walk.selection isEqual:selection]) SGLyricsRetire(walk.query.trackID);
    }
}

NSNotificationName const SGLyricsRecoveryDidChange = @"spotifyglass.lyrics.recoveryDidChange";

BOOL SGLyricsRecoveryActive(NSString *track) {
    SGLyricsWalk *walk = sg_walks[track];
    return walk.retryScheduled || walk.recoveryInFlight;
}

static void recoveryChanged(SGLyricsWalk *walk) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsRecoveryDidChange object:walk.query.trackID];
}

void SGLyricsCancelInvocations(SGLyricsWalk *walk) {
    // Cancellation can complete an invocation inline; detach it before it can record a failure.
    if (walk.inFlight.count) {
        [walk.inFlight removeAllObjects];
        playbackRequestEnded();
    }
    NSSet *requests = [walk.invocations copy];
    [walk.invocations removeAllObjects];
    for (SGLyricsRequestContext *context in requests) [context cancelRequests];
}

static void retireWalk(NSString *track, id kept) {
    SGLyricsCancelWords(track);
    SGLyricsWalk *walk = sg_walks[track];
    if (walk.emptyReplies.count && !kept)
        [sg_partialMisses setObject:@{@"replies":walk.emptyReplies.copy, @"at":NSDate.date} forKey:walk.missKey];
    cancelTimer(walk.hedgeTimer);
    cancelTimer(walk.budgetTimer);
    cancelTimer(walk.pickTimer);
    [walk.lease invalidate];
    if (walk && sg_waiting[track] == walk.waiting) {
        if (walk.offline) {
            for (SGLyricsInterest *interest in [walk.waiting copy])
                if (!interest.completion) [walk.waiting removeObject:interest];
        }
        if (!walk.waiting.count) takeWaiters(track);
    }
    BOOL recovering = SGLyricsRecoveryActive(track);
    [sg_walks removeObjectForKey:track];
    if (recovering) recoveryChanged(walk);
    SGLyricsCancelInvocations(walk);
    SGKaraokeCancelStoreWrite(track);
}

static void retireAnswer(NSString *track, id kept) {
    if (!sg_walks[track].finished && [kept isKindOfClass:SGLyricsResult.class] && [kept provisional])
        [kept setResumed:NO];
    retireWalk(track, kept);
}

void SGLyricsRetire(NSString *track) {
    if (track.length) retireAnswer(track, sg_kept[track]);
}

static NSMutableSet *knownTracks(void) {
    NSMutableSet *tracks = [NSMutableSet setWithArray:sg_kept.allKeys];
    [tracks addObjectsFromArray:sg_walks.allKeys];
    [tracks addObjectsFromArray:sg_waiting.allKeys];
    @synchronized (sg_missing) { [tracks addObjectsFromArray:sg_missing.allKeys]; }
    return tracks;
}

void SGLyricsSourcesChanged(NSArray *selection) {
    SGLyricsSourcesSetUp();
    NSMutableSet *tracks = knownTracks();
    NSString *playing = SGKaraokePlayingTrack();
    if (playing && SGKaraokeInstalledLines(playing)) [tracks addObject:playing];
    for (NSString *track in tracks) {
        SGLyricsForgetAutomaticFallback(track);
        NSString *chosen = SGLyricsChosenSource(track);
        if (chosen && ![selection[0] containsObject:chosen]) SGLyricsDropChoice(track, chosen);
    }
    SGKaraokeResetSources(NO);
    [sg_partialMisses removeAllObjects];
    for (NSString *track in tracks) {
        if (SGLyricsPinnedID(track) || SGLyricsChosenSource(track) || SGLocalFileIs(track) || SGImportedLRCLinkedTo(track)) continue;
        NSMutableArray *waiting = takePendingRecipients(track);
        SGLyricsRetire(track);
        SGLyricsCacheRemove(sg_kept, &sg_keptOrder, track);
        @synchronized (sg_missing) { [sg_missing removeObjectForKey:track]; }
        if (waiting) {
            sg_waiting[track] = waiting;
            whenNamed(track, 0, waiting);
        }
    }
    if (playing && [tracks containsObject:playing] && !SGLyricsChosenSource(playing) && !SGLyricsPinnedID(playing)) {
        SGKaraokeRequestLyrics(playing);
        [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDidReloadNotification object:playing];
    }
}

void SGLyricsWordTimingChanged(void) {
    SGLyricsSourcesChanged(SGLyricsSelection());
}

void SGLyricsDeleteSavedState(void) {
    SGLyricsSourcesSetUp();
    finishNameReport(YES);
    SGMusixmatchForget(nil);
    SGSpicyLyricsForget(nil);
    NSMutableSet *tracks = knownTracks();
    [tracks addObjectsFromArray:SGLyricsClearChoices()];
    SGKaraokeResetSources(YES);
    for (NSString *track in tracks) {
        SGLyricsForgetAnswer(track);
        SGLyricsForgetCredit(track);
    }
    @synchronized (sg_missing) { [sg_missing removeAllObjects]; }
    [sg_partialMisses removeAllObjects];
}

static SGLyricsInterest *pruneInterests(NSMutableArray<SGLyricsInterest *> *interests) {
    NSMutableArray *invalid = nil;
    for (SGLyricsInterest *interest in interests) {
        if (SGLyricsInterestCurrent(interest)) continue;
        if (!invalid) invalid = [NSMutableArray array];
        [invalid addObject:interest];
    }
    if (invalid) {
        [interests removeObjectsInArray:invalid];
        settle(invalid, nil, YES);
    }
    return interests.firstObject;
}

static void retireUnowned(NSString *trackID);
static BOOL pruneWalk(SGLyricsWalk *walk) {
    if (!ownsWalk(walk)) return NO;
    if (pruneInterests(walk.waiting)) return ownsWalk(walk);
    if (ownsWalk(walk)) {
        retireUnowned(walk.query.trackID);
    }
    return NO;
}

void SGLyricsForgetAnswer(NSString *track) {
    if (!track.length) return;
    if ([track isEqual:sg_settlingTrack]) finishNameReport(YES);
    SGAMLLForget(track);
    SGLyricsInvalidateDelivery(track);
    SGLyricsCacheRemove(sg_kept, &sg_keptOrder, track);
    NSArray *pending = takeWaiters(track);
    [sg_failed removeObject:track];
    [sg_spotifyFailed removeObject:track];
    @synchronized (sg_missing) { [sg_missing removeObjectForKey:track]; }
    settle(pending, nil, YES);
}

void SGLyricsForgetAnswerForImportChange(NSString *track) {
    // Detach the old consumers before retiring the walk. Their held responses see the
    // invalidated generation; a reentrant fetch belongs to the new one.
    NSMutableArray *pending = sg_waiting[track];
    NSArray *waiting = [pending copy];
    [pending removeAllObjects];
    SGLyricsForgetAnswer(track);
    settle(waiting, nil, YES);
}

static BOOL onlyUpNext(NSArray<SGLyricsInterest *> *owners) {
    for (SGLyricsInterest *owner in owners) if (!owner.upNext) return NO;
    return owners.count != 0;
}

static void keepWalkAnswer(NSString *track, id answer) {
    sg_kept[track] = answer;
    if ([answer isKindOfClass:SGLyricsResult.class]) {
        SGLyricsUseWords(track, answer);
        if (!onlyUpNext(sg_waiting[track] ?: sg_walks[track].waiting)) SGLyricsFillWords(track, answer, sg_walks[track]);
    }
    NSString *oldest = SGLyricsCacheAdmit(&sg_keptOrder, track);
    if (!oldest) return;
    // Retirement can synchronously start another fetch. Detach only the old
    // answer before notifying observers, retaining its provisional state.
    id kept = sg_kept[oldest];
    [sg_kept removeObjectForKey:oldest];
    if (kept) retireAnswer(oldest, kept);
}

void SGLyricsFillWordsChanged(void) {
    NSString *playing = SGKaraokePlayingTrack() ?: sg_playing;
    for (NSString *track in sg_kept.allKeys) {
        id result = sg_kept[track];
        if (![result isKindOfClass:SGLyricsResult.class]) continue;
        SGLyricsUseWords(track, result);
        if (!SGFlag(SGKeyLyricsFillWords, YES)) SGLyricsCancelWords(track);
        if ([track isEqual:playing]) SGLyricsFillWords(track, result, sg_walks[track]);
    }
}

id SGLyricsPersistenceAuthority(NSString *track) {
    id kept = sg_kept[track];
    if ([kept isKindOfClass:SGLyricsResult.class]) return kept;
    return sg_walks[track] ? NSNull.null : nil;
}

BOOL SGLyricsMayPersist(NSString *track, id authority) {
    SGLyricsWalk *walk = sg_walks[track];
    id current = SGLyricsPersistenceAuthority(track);
    if (!current) return !authority;
    if ([authority isKindOfClass:SGLyricsResult.class] && ([authority doubtful] ||
        ([authority offlineCopy] && ![authority selection] && ![authority sourceChoice]))) return NO;
    return [authority isKindOfClass:SGLyricsResult.class] && [current isKindOfClass:SGLyricsResult.class]
        && SGLyricsSameSheet(authority, current) && ![current provisional]
        && (!walk || (walk.settled && !walk.pending && (!walk.offline || walk.offline != authority)));
}

BOOL SGLyricsRecovering(NSString *track) {
    SGLyricsWalk *walk = sg_walks[track];
    return walk && !walk.offline && !walk.settled && (walk.merged.karaokeLines.count || walk.merged.texts.count);
}

NSArray *SGLyricsWalkSelection(NSString *track) {
    SGLyricsWalk *walk = sg_walks[track];
    if (walk) return walk.pin || walk.picked ? nil : walk.selection;
    id kept = sg_kept[track];
    if ([kept isKindOfClass:SGLyricsResult.class]) return [kept selection];
    @synchronized (sg_missing) {
        id miss = kept == NSNull.null ? sg_missing[track] : nil;
        id selection = [miss isKindOfClass:NSDictionary.class] ? miss[@"selection"] : nil;
        return [selection isKindOfClass:NSArray.class] ? selection : nil;
    }
}

static BOOL acceptsSpotifyLines(NSArray *incumbent, NSString *provider, BOOL doubtful, NSArray *candidate) {
    if (!candidate.count) return NO;
    if (doubtful) return YES;
    NSComparisonResult comparison = SGLyricsCompareLines(candidate, incumbent);
    return comparison == NSOrderedDescending || (comparison == NSOrderedSame && [provider isEqual:@"Spotify"]);
}

SGLyricsResult *SGLyricsAcceptSpotify(NSString *track, NSArray<SGKaraokeLine *> *lines, id previousAuthority, NSArray *selection) {
    SGLyricsSourcesSetUp();
    NSArray *display = nil;
    BOOL protectedAnswer = NO;
    id resolved = SGLyricsResolveAnswer(track, &display, &protectedAnswer);
    SGLyricsResult *accepted = [resolved isKindOfClass:SGLyricsResult.class] ? resolved : nil;
    if (protectedAnswer || !acceptsSpotifyLines(display, accepted.provider, accepted.doubtful, lines)) return nil;
    NSArray *installed = SGKaraokeInstalledLines(track);
    SGLyricsResult *owner = [previousAuthority isKindOfClass:SGLyricsResult.class] ? previousAuthority :
        installed == accepted.karaokeLines ? accepted : nil;
    if (installed && !acceptsSpotifyLines(installed, SGLyricsRawCreditFor(track), owner.doubtful, lines)) return nil;
    SGLyricsWalk *walk = sg_walks[track];
    SGLyricsResult *answer = SGLyricsResultWithLines(lines, @"Spotify");
    if (walk && accepted.walkLease != walk.lease) accepted = nil;
    answer.selection = selection ?: SGLyricsWalkSelection(track) ?: accepted.selection;
    answer.destination = walk.destination ?: accepted.destination;
    answer.askedAs = walk.askedAs ?: accepted.askedAs;
    answer.walkLease = walk.lease ?: accepted.walkLease;
    answer.fetchedAt = !selection && accepted.selection ? accepted.fetchedAt : NSDate.date;
    if (walk.pending && SGLyricsUseSpotify(walk.pending.doubtful ? nil : walk.pending.karaokeLines, lines,
        walk.pinnedAnswered || walk.pending.picked || walk.pending.instrumental)) walk.pending = nil;
    answer.provisional = walk ? !walk.settled || walk.pending != nil
        : previousAuthority && !SGLyricsMayPersist(track, previousAuthority);
    keepWalkAnswer(track, answer);
    @synchronized (sg_missing) { [sg_missing removeObjectForKey:track]; }
    return answer;
}

static SGLyricsResult *playbackAnswer(SGLyricsWalk *walk, SGLyricsResult *source) {
    NSArray *spotify = SGKaraokeSpotifyLines(walk.query.trackID);
    BOOL protected = walk.offline || walk.renamed || walk.pinnedAnswered || source.picked || source.instrumental;
    SGLyricsResult *answer;
    if (SGLyricsUseSpotify(source.doubtful ? nil : source.karaokeLines, spotify, protected)) {
        answer = SGLyricsResultWithLines(spotify, @"Spotify");
        id current = sg_kept[walk.query.trackID];
        if ([current isKindOfClass:SGLyricsResult.class]) answer.fetchedAt = [current fetchedAt];
    } else answer = SGLyricsSnapshot(source);
    answer.selection = !walk.picked && !walk.pin ? walk.selection : nil;
    answer.recordID = walk.pinnedAnswered ? walk.pin : nil;
    answer.sourceChoice = walk.pickedAnswered ? walk.picked : nil;
    answer.askedAs = walk.askedAs;
    answer.destination = walk.destination;
    answer.offlineCopy = walk.offline != nil;
    answer.walkLease = walk.lease;
    static const NSTimeInterval retryAfterFailureSeconds = 24 * 3600;
    answer.askAgain = (walk.partnerOut || walk.partnerFailed || walk.failures.count) ?
        [NSDate.date dateByAddingTimeInterval:retryAfterFailureSeconds] : nil;
    return answer;
}

static BOOL maySaveFallback(SGLyricsWalk *walk) {
    if (!walk.finished || walk.budgetReached || walk.query.unanswered || walk.inFlight.count ||
        walk.recoveryInFlight || walk.passedOver.count || !walk.failures.count || walk.pin || walk.picked ||
        walk.renamed || walk.merged.doubtful || !walk.merged.karaokeLines.count ||
        SGKaraokeLinesTiming(walk.merged.karaokeLines) == SGKaraokeTimingNone ||
        ([walk.failures containsObject:SGSpicyLyricsKey] && SGSpicyLyricsRefused())) return NO;
    return [walk.selection isEqual:SGLyricsSelection()] && !SGLocalFileIs(walk.query.trackID) && SGFlag(SGKeyLyricsOffline, YES);
}

static void saveWalkAnswer(SGLyricsWalk *walk, SGLyricsResult *answer, SGLyricsResult *projection,
                           BOOL (^current)(void), void (^published)(BOOL)) {
    SGLyricsResult *saved = projection ?: answer;
    answer.submittedLines = saved.karaokeLines;
    answer.submittedCommunityAt = saved.communityAt;
    SGLyricsStoreSaveAnswer(walk.query.trackID, saved.karaokeLines, saved.provider, saved, walk.lease, current, published);
}

typedef NS_ENUM(NSInteger, SGLyricsPublication) {
    SGLyricsInterim, SGLyricsRoundComplete, SGLyricsSettled
};

static void publishAnswer(SGLyricsWalk *walk, SGLyricsPublication publication) {
    if (!ownsWalk(walk)) return;
    NSString *track = walk.query.trackID;
    BOOL settled = publication == SGLyricsSettled;
    BOOL fallback = publication == SGLyricsRoundComplete && maySaveFallback(walk);
    if (walk.offline && ((!settled && !fallback) || walk.settled || ![walk.selection isEqual:SGLyricsSelection()])) return;
    SGLyricsResult *answer = playbackAnswer(walk, walk.merged);
    if (!answer.karaokeLines.count && !answer.texts.count && !answer.instrumental) return;
    answer.provisional = !settled;
    SGLyricsResult *displayed = [sg_kept[track] isKindOfClass:SGLyricsResult.class] ? sg_kept[track] : nil;
    NSArray *keeperLines = SGKaraokeInstalledLines(track);
    NSArray *shown = keeperLines ?: displayed.karaokeLines;
    BOOL playing = [track isEqualToString:sg_playing ?: SGKaraokePlayingTrack()];
    SGKaraokeTiming answerTiming = SGKaraokeLinesTiming(answer.karaokeLines);
    SGKaraokeTiming shownTiming = SGKaraokeLinesTiming(shown);
    NSComparisonResult comparison = SGLyricsCompareLines(answer.karaokeLines, shown);
    BOOL upgrade = answer.karaokeLines.count && (!shown.count ||
        comparison == NSOrderedDescending || (displayed.doubtful && !answer.doubtful));
    BOOL same = SGLyricsSameSheet(displayed, answer) && (!keeperLines.count
        || (shownTiming == answerTiming && [SGLyricsRawCreditFor(track) isEqual:answer.provider]));
    // Hedged answers are provisional: priority can still change during the initial walk.
    // Recovery after a finished walk retains the existing next-playback replacement rule.
    // While replaying cached providers, retain the displayed timing until selection catches up.
    BOOL selecting = !walk.concurrent && !walk.finished &&
        (!walk.query.prefetchReplies || (answer.karaokeLines.count && answerTiming <= shownTiming));
    BOOL provisionalView = !displayed && (walk.previewing || [SGLyricsRawCreditFor(track) isEqualToString:@"Spotify"]);
    BOOL defer = playing && shown.count && !provisionalView && !upgrade && !same && !selecting && !walk.renamed;
    if (fallback && walk.offline) {
        if (!walk.offline.askAgain || ![walk.offline.selection isEqual:walk.selection]) return;
        if (comparison != NSOrderedDescending) {
            SGLyricsResult *retained = SGLyricsSnapshot(walk.offline);
            retained.askAgain = answer.askAgain;
            retained.walkLease = walk.lease;
            retained.provisional = YES;
            answer = retained;
        }
    }
    if (settled || fallback) {
        if (walk.offline) {
            BOOL reordered = walk.offline.legacyAutomatic ||
                (walk.offline.selection && ![walk.offline.selection.firstObject isEqual:walk.selection.firstObject]);
            BOOL disabled = walk.offline.lineSource && ![walk.selection.firstObject containsObject:walk.offline.lineSource];
            if (!SGFlag(SGKeyLyricsOffline, YES) || !answer.karaokeLines.count ||
                (!fallback && comparison == NSOrderedAscending && !walk.renamed && !answer.picked && !reordered && !disabled)) {
                walk.settled = YES;
                return;
            }
            SGLyricsInterest *owner = pruneInterests(walk.waiting);
            if (!owner) { retireUnowned(track); return; }
            if (walk.renamed) {
                walk.publishing = YES;
                sg_waiting[track] = walk.waiting;
            } else walk.waiting = [NSMutableArray arrayWithObject:owner];
            BOOL (^current)(void) = ^BOOL {
                return ownsWalk(walk) && SGLyricsInterestCurrent(owner) && [walk.selection isEqual:SGLyricsSelection()];
            };
            saveWalkAnswer(walk, answer, nil, current, ^(BOOL written) {
                NSArray *pages = walk.publishing && sg_waiting[track] == walk.waiting ? takeWaiters(track) : nil;
                walk.publishing = NO;
                walk.settled = YES;
                if (!written || !current()) {
                    settle(pages, walk.offline, !current());
                    return;
                }
                keepWalkAnswer(track, answer);
                SGLyricsNoteCredit(answer);
                SGKaraokeKeepSourceLines(track, answer.karaokeLines, answer);
                settle(pages, answer, !current());
                if (current()) {
                    SGKaraokeReconcile(track, owner);
                    if (walk.renamed) [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsRenamedNotification object:track];
                }
            });
            return;
        }
        walk.settled = settled;
        if (settled) walk.pending = defer ? answer : nil;
        SGKaraokeCancelStoreWrite(track);
        if (!answer.doubtful && !SGLocalFileIs(track) && SGFlag(SGKeyLyricsOffline, YES)) {
            SGLyricsNoteCredit(answer);
            void (^published)(BOOL) = nil;
            if (walk.renamed) published = ^(BOOL written) {
                if (written && ownsWalk(walk))
                    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsRenamedNotification object:track];
            };
            saveWalkAnswer(walk, answer, SGKaraokeCommunityProjection(track, answer), nil, published);
        }
    }
    if (defer) return;
    // Before settlement, even changes to the page projection alone must not mutate a delivered sheet.
    if (!settled && displayed && shown.count && !upgrade && !selecting && !walk.renamed) return;
    keepWalkAnswer(track, answer);
    @synchronized (sg_missing) { [sg_missing removeObjectForKey:track]; }
    if (walk.answered && (!same || upgrade || !shown)) {
        SGKaraokeKeepSourceLines(track, answer.karaokeLines ?: @[], answer);
        SGKaraokeReconcile(track, pruneInterests(walk.waiting));
    }
}

void SGLyricsPlaybackChanged(NSString *track) {
    if (sg_playing == track || [sg_playing isEqualToString:track]) return;
    if (sg_settlingTrack && ![track isEqual:sg_settlingTrack]) finishNameReport(YES);
    NSString *left = sg_playing;
    sg_playing = [track copy];
    sg_renames = 0;
    sg_visit = [NSObject new];
    if (left) SGLyricsCancelWords(left);
    if (left) SGKaraokeLeavePlayback(left);
    SGLyricsWalk *walk = left ? sg_walks[left] : nil;
    if (left && !walk.settled && (sg_waiting[left] || walk) &&
        !pruneInterests(sg_waiting[left] ?: walk.waiting)) retireUnowned(left);
    if (left && !sg_waiting[left].count &&
        (SGKaraokeCancelOfflineRead(left, NO) || walk.offline)) {
        takeWaiters(left);
        SGLyricsRetire(left);
    }
    if (!walk.pending || !ownsWalk(walk)) return;
    SGLyricsResult *answer = playbackAnswer(walk, walk.pending);
    if (SGLyricsSameSheet(answer, walk.pending)) {
        answer.submittedLines = walk.pending.submittedLines;
        answer.submittedCommunityAt = walk.pending.submittedCommunityAt;
    } else if (!SGLocalFileIs(left) && SGFlag(SGKeyLyricsOffline, YES)) {
        saveWalkAnswer(walk, answer, nil, nil, nil);
    }
    walk.pending = nil;
    keepWalkAnswer(left, answer);
    SGKaraokeKeepSourceLines(left, answer.karaokeLines ?: @[], answer);
}

static void recoverLater(SGLyricsWalk *walk);

static BOOL syncEligible(SGLyricsWalk *walk) {
    NSString *track = walk.query.trackID;
    if (!walk.query.recordingISRC || walk.offline || walk.picked || walk.pin || walk.terminal ||
        walk.merged.instrumental || walk.budgetReached || walk.passedOver.count || walk.inFlight.count ||
        walk.deferred || walk.recoveryInFlight || walk.started.count != walk.originalOrder.count ||
        ![walk.originalOrder containsObject:@"binilyrics"] || !ownsWalk(walk) ||
        ![track isEqual:SGKaraokePlayingTrack() ?: sg_playing] || ![walk.selection isEqual:SGLyricsSelection()] ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        SGLyricsRemotePathBlocked() || SGLyricsRecoveryPowerLimited()) return NO;
    BOOL protectedAnswer = NO;
    SGLyricsResolveAnswer(track, NULL, &protectedAnswer);
    if (protectedAnswer) return NO;
    for (NSString *key in walk.originalOrder) {
        SGLyricsResult *answer = walk.answers[key] ?: walk.doubtfulReplies[key];
        if (answer.wordTimed || SGKaraokeLinesTiming(answer.karaokeLines) == SGKaraokeTimingWords) return NO;
    }
    return SGKaraokeLinesTiming(SGKaraokeSpotifyLines(track)) != SGKaraokeTimingWords &&
        SGKaraokeLinesTiming(SGKaraokeInstalledLines(track)) != SGKaraokeTimingWords;
}

static NSArray<NSString *> *sungTexts(NSArray<NSString *> *texts) {
    NSMutableArray *sung = [NSMutableArray array];
    for (NSString *text in texts) if (text.length && ![text isEqual:@"♪"]) [sung addObject:SGKaraokeOrdinaryKanji(text)];
    return sung;
}

static BOOL syncPreservesLyrics(NSString *track, SGLyricsResult *result) {
    NSArray *display;
    id resolved = SGLyricsResolveAnswer(track, &display, NULL);
    SGLyricsResult *original = [resolved isKindOfClass:SGLyricsResult.class] ? resolved : nil;
    NSArray *generated = sungTexts(result.texts);
    if (generated.count != result.karaokeLines.count || (original.texts.count && ![generated isEqual:sungTexts(original.texts)])) return NO;
    if (display.count) {
        NSArray *starts, *texts;
        SGLyricsPageLines(display, &starts, &texts);
        if (![generated isEqual:sungTexts(texts)]) return NO;
    }
    return YES;
}

static BOOL requestWordSync(SGLyricsWalk *walk) {
    if (!syncEligible(walk)) return NO;
    NSString *track = walk.query.trackID;
    NSString *isrc = walk.query.recordingISRC;
    id visit = sg_visit, original = sg_kept[track];
    return SGBiniRequestSync(track, isrc, ^(SGLyricsResult *result) {
        if (!ownsWalk(walk)) return;
        NSArray *waiting = walk.answered ? nil : [takeWaiters(track) copy];
        result = SGLyricsWithinRecording(result, walk.query.seconds);
        if (result && visit == sg_visit && original == sg_kept[track] && [isrc isEqual:walk.query.recordingISRC] &&
            syncEligible(walk) && syncPreservesLyrics(track, result)) {
            walk.merged = SGLyricsFetchedSnapshot(result);
            walk.merged.provider = SGLyricsProviderFor(@"binilyrics").name;
            walk.answered = YES;
            publishAnswer(walk, SGLyricsSettled);
            settle(waiting, sg_kept[track], !ownsWalk(walk));
        } else if (!walk.answered) {
            SGLyricsRetire(track);
            settle(waiting, nil, NO);
        }
    });
}

// Musixmatch's community translations are not waited for here: the lines take them as they are kept
// for the lyrics view (Shared/Lyrics/KaraokeSource.x), whichever source won, Spotify included.
static void finish(SGLyricsWalk *walk) {
    if (walk.finished || !pruneWalk(walk)) return;
    if (walk.inFlight.count && (onlyUpNext(walk.waiting) || !SGLyricsNeedsWords(walk.merged))) {
        SGLyricsCancelInvocations(walk);
        if (!SGLyricsCurrentWalk(walk)) return;
    }
    cancelTimer(walk.hedgeTimer);
    cancelTimer(walk.budgetTimer);
    cancelTimer(walk.pickTimer);
    walk.finished = YES;
    walk.query.userInitiated = NO;
    walk.deferred = NO;
    NSString *trackID = walk.query.trackID;
    SGLyricsFallBackOnDoubtful(walk);
    BOOL hasAnswer = walk.merged.karaokeLines.count || walk.merged.texts.count || walk.merged.instrumental;
    SGLyricsNoteLoadFailure(trackID, !hasAnswer && (walk.failures.count || walk.passedOver.count));
    if (!ownsWalk(walk)) return;
    NSArray *waiting = [walk.waiting copy];
    takeWaiters(trackID);
    BOOL saveMiss = !walk.pin && !walk.picked && !walk.offline && !walk.renamed && !walk.failures.count &&
        !walk.query.unavailable.count && !walk.passedOver.count && !walk.budgetReached && !walk.turnedDown &&
        SGFlag(SGKeyLyricsOffline, YES) && [walk.selection isEqual:SGLyricsSelection()];
    if (hasAnswer) {
        publishAnswer(walk, SGLyricsBlockers(walk).count ? SGLyricsRoundComplete : SGLyricsSettled);
        if (!ownsWalk(walk)) { settle(waiting, nil, YES); return; }
        if (walk.publishing) return;
        if (walk.merged.instrumental && !walk.inFlight.count && saveMiss)
            SGLyricsStoreSaveMiss(trackID, walk.selection, walk.askedAs, YES);
    } else if (!walk.passedOver.count && !walk.failures.count && !walk.unconfirmedPinMiss && !walk.turnedDown && walk.originalOrder.count) {
        BOOL allConfirmed = YES;
        for (NSString *key in walk.originalOrder) {
            if (![walk.confirmedMisses containsObject:key]) { allConfirmed = NO; break; }
        }
        if (allConfirmed) {
            if (![sg_kept[trackID] isKindOfClass:SGLyricsResult.class]) {
                keepWalkAnswer(trackID, NSNull.null);
                @synchronized (sg_missing) {
                    sg_missing[trackID] = @{@"selection":SGLyricsWalkSelection(trackID) ?: NSNull.null,
                        @"at":NSDate.date, @"askedAs":walk.askedAs ?: @[]};
                }
                if (saveMiss && !walk.answers.count) SGLyricsStoreSaveMiss(trackID, walk.selection, walk.askedAs, NO);
            }
        }
    }
    pruneMissing(trackID);
    id answer = SGLyricsResolveAnswer(trackID, NULL, NULL);
    settle(waiting, answer == NSNull.null ? nil : answer, NO);
    walk.answered = hasAnswer;
    if (!ownsWalk(walk)) return;
    SGLyricsInterest *owner = pruneInterests(walk.waiting) ?: SGKaraokeAssignedInterest(trackID);
    if (hasAnswer && owner && !walk.offline) SGKaraokeReconcile(trackID, owner);
    if (walk.offline) return;
    if (hasAnswer && !walk.settled) recoverLater(walk);
    else if (!requestWordSync(walk) && !hasAnswer) SGLyricsRetire(trackID);
}

// Both schedulers share delivery, filtering, ranking and upgrade publication.
BOOL SGLyricsCurrentWalk(SGLyricsWalk *walk) {
    return ownsWalk(walk) && (!walk.finished || walk.replaying);
}

static BOOL releaseAnswer(SGLyricsWalk *walk) {
    SGLyricsQuery *query = walk.query;
    SGLyricsResult *merged = walk.merged;
    BOOL ready = merged.synced && merged.texts.count && merged.karaokeLines.count;
    BOOL hedged = !walk.concurrent && walk.inFlight.count && merged.karaokeLines.count;
    if (!walk.offline && !walk.pickTimer && !walk.answered && ((walk.typeFirst && ready) || hedged)) {
        query.userInitiated = NO;
        publishAnswer(walk, SGLyricsInterim);
        walk.answered = YES;
        settle([walk.waiting copy], sg_kept[query.trackID], NO);
        // A waiter may itself have pinned or reloaded the track.
        if (!SGLyricsCurrentWalk(walk)) return NO;
        SGKaraokeReconcile(query.trackID, SGKaraokeAssignedInterest(query.trackID));
    }
    return SGLyricsCurrentWalk(walk) && pruneWalk(walk);
}

static void recordOutcome(SGLyricsWalk *walk, NSString *key, SGLyricsResult *fresh, BOOL failed, BOOL confirmed) {
    if (failed) [walk.failures addObject:key];
    else if (confirmed) {
        // A filtered sheet exhausts this selection, but never represents an empty provider.
        [walk.confirmedMisses addObject:key];
        if (!fresh && walk.missKey && ![key isEqual:SGImportedLRCKey] &&
            ![key isEqual:SGSpicyLyricsKey] && ![key isEqual:@"deezer"]) {
            if (!walk.emptyReplies) walk.emptyReplies = [NSMutableDictionary dictionary];
            walk.emptyReplies[key] = NSNull.null;
        }
    }
}

static BOOL finishInvocation(SGLyricsWalk *walk, NSString *key, SGLyricsResult *fresh, BOOL failed, BOOL confirmed) {
    if (!ownsWalk(walk) || ![walk.inFlight containsObject:key]) return NO;
    [walk.inFlight removeObject:key];
    if ([key isEqual:walk.picked]) {
        cancelTimer(walk.pickTimer);
        walk.pickTimer = nil;
    }
    if (!walk.inFlight.count) playbackRequestEnded();
    if (walk.finished) {
        id kept = sg_kept[walk.query.trackID];
        if ([kept isKindOfClass:SGLyricsResult.class] && SGLyricsNeedsWords(kept)) {
            SGLyricsKeepReply(walk, key, fresh);
            recordOutcome(walk, key, fresh, failed, confirmed);
            SGLyricsWordReply(walk.query.trackID, key, fresh, failed);
        }
        return NO;
    }
    recordOutcome(walk, key, fresh, failed, confirmed);
    return YES;
}

static BOOL acceptReply(SGLyricsWalk *walk, SGLyricsProvider *provider, SGLyricsResult *fresh) {
    if (!SGLyricsCurrentWalk(walk) || !pruneWalk(walk)) return NO;
    if (walk.concurrent || ![walk.sequence containsObject:provider.key]) [walk.sequence addObject:provider.key];
    SGLyricsKeepReply(walk, provider.key, fresh);
    SGLyricsReselect(walk);
    if (walk.terminal && (walk.concurrent || !walk.inFlight.count)) {
        if (!walk.concurrent && walk.answered) publishAnswer(walk, SGLyricsInterim);
        finish(walk);
        return NO;
    }
    if (walk.answered) publishAnswer(walk, SGLyricsInterim);
    return SGLyricsCurrentWalk(walk);
}

static void (^progressReply(SGLyricsWalk *walk, SGLyricsProvider *provider))(SGLyricsResult *) {
    if (walk.picked || walk.pin || walk.offline) return nil;
    __weak SGLyricsWalk *weakWalk = walk;
    return ^(SGLyricsResult *fresh) {
        SGLyricsWalk *active = weakWalk;
        if (!active || !SGLyricsCurrentWalk(active) || ![active.inFlight containsObject:provider.key]) return;
        SGLyricsResult *preview = SGLyricsSnapshot(SGLyricsWithinRecording(fresh, active.query.seconds));
        if (!preview) return;
        SGLyricsPrepareWords(active.query.trackID, preview, ^{
            SGLyricsWalk *current = weakWalk;
            if (![current.inFlight containsObject:provider.key] || !SGLyricsCurrentWalk(current) || !pruneWalk(current)) return;
            NSString *track = current.query.trackID;
            if (current.previewing || current.answered || onlyUpNext(current.waiting) ||
                ([track isEqual:sg_settlingTrack] && differentNames(current.askedAs, SGLyricsQueryFor(track))) ||
                SGKaraokeLinesTiming(SGKaraokeInstalledLines(track)) != SGKaraokeTimingNone ||
                SGLyricsWalkIsAnotherSong(current, provider.key, preview)) return;
            NSArray *lines = preview.clean.karaokeLines ?: preview.karaokeLines;
            SGKaraokeTiming timing = SGLyricsSheetTiming(lines);
            if (timing == SGKaraokeTimingNone || !SGLyricsTimingAllowed(provider.key, timing)) return;
            current.previewing = YES;
            SGLyricsSetCredit(track, preview.provider ?: provider.name);
            SGKaraokeKeepLines(track, lines);
        });
    };
}

static void scheduleWalk(SGLyricsWalk *walk);

static void recovered(SGLyricsWalk *walk, BOOL roundFinished) {
    if (!ownsWalk(walk)) return;
    if (!walk.pinnedAnswered) SGLyricsReselect(walk);
    SGLyricsFallBackOnDoubtful(walk);
    BOOL deferred = !walk.pinnedAnswered && !walk.pickedAnswered && named(walk.query) && walk.passedOver.count;
    BOOL settled = SGLyricsBlockers(walk).count == 0 && !deferred;
    if (settled) {
        walk.deferred = NO;
        walk.remainingRecoveryRequests = nil;
    }
    publishAnswer(walk, settled ? SGLyricsSettled : roundFinished ? SGLyricsRoundComplete : SGLyricsInterim);
    if (!ownsWalk(walk)) return;
    if (settled && walk.recoveryInFlight && !walk.inFlight.count) {
        // The remaining retries cannot change the winner. Detach before cancellation calls done inline.
        walk.recoveryInFlight = 0;
        SGLyricsCancelInvocations(walk);
        if (!ownsWalk(walk)) return;
        recoveryChanged(walk);
    }
    if (settled && roundFinished) requestWordSync(walk);
    if (deferred && roundFinished) {
        walk.order = [walk.passedOver copy];
        [walk.passedOver removeAllObjects];
        walk.index = 0;
        walk.finished = NO;
        scheduleWalk(walk);
        return;
    }
    if (ownsWalk(walk) && !settled && roundFinished) recoverLater(walk);
}

static BOOL refinementMayWait(SGLyricsWalk *walk) {
    SGLyricsResult *kept = sg_kept[walk.query.trackID];
    if (!walk.query.userInitiated && SGLyricsRecoveryPowerLimited() &&
        (walk.offline || [kept isKindOfClass:SGLyricsResult.class] || SGKaraokeInstalledLines(walk.query.trackID).count)) return YES;
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive || !walk.typeFirst || !walk.answered)
        return NO;
    if ([kept isKindOfClass:SGLyricsResult.class] && kept.provisional && kept.synced && kept.karaokeLines.count) return YES;
    SGLyricsResult *answer = playbackAnswer(walk, walk.merged);
    return answer.synced && answer.karaokeLines.count;
}

static void parkWalk(SGLyricsWalk *walk) {
    walk.deferred = YES;
    if (walk.answered) return;
    id retained = SGLyricsResolveAnswer(walk.query.trackID, NULL, NULL);
    walk.answered = [retained isKindOfClass:SGLyricsResult.class];
    settle([walk.waiting copy], retained == NSNull.null ? nil : retained, !retained);
    pruneWalk(walk);
}

static BOOL deferWalk(SGLyricsWalk *walk, BOOL workPending) {
    BOOL blocked = !SGLyricsMayStartRequest() || SGLyricsRemotePathBlocked();
    if (!blocked && !(workPending && refinementMayWait(walk))) return NO;
    parkWalk(walk);
    return YES;
}

BOOL SGLyricsRecoveryPowerLimited(void) {
    NSProcessInfo *process = NSProcessInfo.processInfo;
    return SGOptionalWorkPowerReason(process.lowPowerModeEnabled, process.thermalState) != SGOptionalWorkAllowed;
}

static BOOL deferRecoveryForPower(SGLyricsWalk *walk) {
    if (!SGLyricsRecoveryPowerLimited()) return NO;
    walk.deferred = YES;
    return YES;
}

static void retryKeys(SGLyricsWalk *walk, NSArray<NSString *> *keys, NSUInteger start, BOOL (^lastReply)(void)) {
    for (NSUInteger i = start; i < keys.count; i++) {
        if (deferWalk(walk, YES) || deferRecoveryForPower(walk)) {
            // A partial round still owes its unstarted requests, even on the last retry.
            if (i) walk.remainingRecoveryRequests = ^(SGLyricsWalk *current) { retryKeys(current, keys, i, lastReply); };
            return;
        }
        if (!i) walk.retries++;
        NSString *key = keys[i];
        walk.recoveryInFlight++;
        void (^done)(SGLyricsResult *, BOOL) = ^(SGLyricsResult *fresh, BOOL failed) {
            if (!walk.recoveryInFlight || !ownsWalk(walk)) return;
            walk.recoveryInFlight--;
            if (!walk.recoveryInFlight) recoveryChanged(walk);
            if (walk.settled || !pruneWalk(walk)) return;
            [walk.failures removeObject:key];
            if (failed) [walk.failures addObject:key];
            if ([key isEqualToString:@"@pin"]) {
                if (fresh.karaokeLines.count || fresh.instrumental) {
                    walk.pinnedAnswered = YES;
                    walk.merged = SGLyricsSnapshot(fresh);
                }
            } else {
                if (fresh.karaokeLines.count && !fresh.provider) fresh.provider = SGLyricsProviderFor(key).name;
                SGLyricsPrepareWords(walk.query.trackID, fresh, ^{
                    if (!ownsWalk(walk) || walk.settled || !pruneWalk(walk)) return;
                    SGLyricsKeepReply(walk, key, fresh);
                    // A concurrent recovery enters the arrival race now, not in its original failure slot.
                    if (walk.concurrent && fresh) {
                        [walk.sequence removeObject:key];
                        [walk.sequence addObject:key];
                    }
                    recovered(walk, lastReply());
                });
                return;
            }
            recovered(walk, lastReply());
        };
        if ([key isEqualToString:@"@pin"]) {
            [walk.invocations addObject:SGLyricsInvokePin(walk.pin, walk.pinAlsong, walk.query, ^BOOL { return ownsWalk(walk) && !walk.settled; }, ^(SGLyricsResult *fresh, BOOL failed, BOOL confirmedMiss) { done(fresh, failed); })];
        } else [walk.invocations addObject:SGLyricsInvoke(SGLyricsProviderFor(key), walk.query, ^BOOL { return ownsWalk(walk) && !walk.settled; }, done)];
        if (!ownsWalk(walk) || walk.settled) return;
    }
}

static void recoverLater(SGLyricsWalk *walk) {
    if (!ownsWalk(walk) || walk.settled || walk.retryScheduled) return;
    void (^resume)(SGLyricsWalk *) = walk.remainingRecoveryRequests;
    if (resume) {
        walk.remainingRecoveryRequests = nil;
        resume(walk);
        if (walk.recoveryInFlight) recoveryChanged(walk);
        return;
    }
    if (walk.retries >= SGLyricsRecoveryTries) return;
    NSArray *keys = SGLyricsBlockers(walk);
    if (!keys.count) { recovered(walk, YES); return; }
    // One provider pair per backoff interval. Failures rotate behind still-untried sources.
    static const NSUInteger providersPerRound = 2;
    if (keys.count > providersPerRound) keys = [keys subarrayWithRange:NSMakeRange(0, providersPerRound)];
    if (deferRecoveryForPower(walk) || (SGLyricsRemotePathBlocked() && deferWalk(walk, YES))) return;
    NSTimeInterval pause = MIN(SGLyricsRetryPause * pow(2, walk.retries), SGLyricsRetryPauseMost);
    walk.retryScheduled = YES;
    recoveryChanged(walk);
    __weak SGLyricsWalk *weakWalk = walk;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(pause * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGLyricsWalk *active = weakWalk;
        if (!active || !pruneWalk(active)) return;
        active.retryScheduled = NO;
        __block NSUInteger remaining = keys.count;
        retryKeys(active, keys, 0, ^BOOL { return --remaining == 0; });
        if (active.deferred && !active.recoveryInFlight) recoveryChanged(active);
    });
}

#pragma mark - another song's words & joining

NSArray<NSString *> *SGLyricsTextsOf(NSArray<SGKaraokeLine *> *lines) {
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) [texts addObject:SGKaraokeLineText(line)];
    return texts;
}

static NSArray<NSString *> *textsOf(SGLyricsResult *result) {
    return result.karaokeLines.count ? SGLyricsTextsOf(result.karaokeLines) : result.texts;
}

static SGLyricsWordSets *cleanWordsOf(NSString *trackID) {
    SGLyricsWordSets *spotify = trackID ? SGLyricsCacheGet(sg_spotifyWords, &sg_spotifyWordsOrder, trackID) : nil;
    return spotify && !spotify.strong && SGLyricsQueryFor(trackID).clean ? spotify : nil;
}

SGLyricsResult *SGLyricsSpotifyCleanWords(NSString *trackID) {
    NSArray<NSString *> *texts = cleanWordsOf(trackID).texts;
    if (!texts) return nil;
    SGLyricsResult *spotify = [SGLyricsResult new];
    spotify.texts = texts;
    return spotify;
}

static SGLyricsResult *cleaned(NSArray<SGKaraokeLine *> *lines, NSArray<NSNumber *> *starts, NSArray<NSString *> *texts, SGLyricsWordSets *of,
                               SGLyricsWordSets *spotify, BOOL *unfit) {
    NSArray<SGKaraokeLine *> *cleanLines = SGLyricsCleanLines(lines, of, spotify, unfit);
    if (*unfit) return nil;
    BOOL textsUnfit = NO;
    NSArray<NSString *> *cleanTexts = SGLyricsCleanTexts(texts, of, spotify, &textsUnfit);
    if (textsUnfit && !lines.count) *unfit = YES;
    if (*unfit || !(cleanLines || cleanTexts || textsUnfit)) return nil;
    SGLyricsResult *clean = [SGLyricsResult new];
    clean.karaokeLines = cleanLines ?: lines;
    clean.starts = starts;
    clean.texts = cleanTexts ?: texts;
    if (textsUnfit) {
        SGLyricsPageLines(clean.karaokeLines, &starts, &texts);
        clean.starts = starts;
        clean.texts = texts;
    }
    clean.wordSets = [SGLyricsWordSets setsOf:textsOf(clean)];
    return clean;
}

static NSArray<SGKaraokeLine *> *backingOf(NSArray<SGKaraokeLine *> *lines) {
    NSMutableArray<SGKaraokeLine *> *backing = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) if (line.backing) [backing addObject:line.backing];
    return backing;
}

static void mendSpaces(NSString *trackID, SGLyricsResult *result) {
    SGLyricsWordSets *spotify = trackID ? SGLyricsCacheGet(sg_spotifyWords, &sg_spotifyWordsOrder, trackID) : nil;
    if (![result.provider hasSuffix:@"NetEase"] || (spotify ? result.spacedBy == spotify : !result.unspaced)) return;
    NSArray<SGKaraokeLine *> *shown = result.karaokeLines;
    NSArray<SGKaraokeLine *> *given = SGLyricsSelectWords(shown, NO);
    NSArray<SGKaraokeLine *> *filled = SGLyricsSelectWords(shown, YES);
    BOOL hasFilled = filled != given;
    BOOL whole = result.unspaced;
    NSArray<SGKaraokeLine *> *lines = given, *full = hasFilled ? filled : nil;
    for (NSArray<NSString *> *texts in @[whole ? (result.sourceTexts ?: result.texts) ?: @[] : @[], spotify.texts ?: @[]]) {
        if (!texts.count) continue;
        lines = SGKaraokeSpacedLines(lines, texts, whole) ?: lines;
        if (full) full = SGKaraokeSpacedLines(full, texts, whole) ?: full;
    }
    result.spacedBy = spotify;
    if (spotify) result.unspaced = NO;
    if (lines == given && (!hasFilled || full == filled)) return;
    NSMutableDictionary<NSString *, NSString *> *spaced = [NSMutableDictionary dictionary];
    void (^note)(NSArray<SGKaraokeLine *> *, NSArray<SGKaraokeLine *> *) = ^(NSArray<SGKaraokeLine *> *was, NSArray<SGKaraokeLine *> *is) {
        for (NSUInteger i = 0; i < was.count && i < is.count; i++)
            if (was[i] != is[i]) spaced[SGKaraokeLineText(was[i])] = SGKaraokeLineText(is[i]);
    };
    note(given, lines);
    if (hasFilled) note(filled, full);
    NSArray<NSString *> *(^page)(NSArray<NSString *> *) = ^NSArray<NSString *> *(NSArray<NSString *> *texts) {
        if (!texts) return nil;
        NSMutableArray<NSString *> *all = [NSMutableArray arrayWithCapacity:texts.count];
        for (NSString *text in texts) [all addObject:spaced[text] ?: text];
        return all;
    };
    if (hasFilled) {
        BOOL useFilled = SGFlag(SGKeyLyricsFillWords, YES);
        NSMutableArray<SGKaraokeLine *> *merged = [NSMutableArray arrayWithCapacity:lines.count];
        for (NSUInteger i = 0; i < lines.count; i++) {
            SGKaraokeLine *line = [lines[i] copy];
            SGKaraokeLine *f = i < full.count ? full[i] : nil;
            if (f && f.words != line.words) {
                line.sourceWords = line.words;
                line.filledWords = f.words;
                line.words = useFilled ? f.words : line.words;
            }
            if (line.backing && f.backing && f.backing.words != line.backing.words) {
                line.backing = [line.backing copy];
                line.backing.sourceWords = line.backing.words;
                line.backing.filledWords = f.backing.words;
                line.backing.words = useFilled ? f.backing.words : line.backing.words;
            }
            [merged addObject:line];
        }
        result.karaokeLines = merged;
    } else {
        result.karaokeLines = lines;
    }
    result.texts = page(result.texts);
    result.sourceTexts = page(result.sourceTexts);
    result.filledTexts = page(result.filledTexts);
    result.wordSets = result.cleanedBy = result.comparedWith = nil;
    result.clean = nil;
    result.explicitVersion = result.anotherSong = NO;
    SGLog(@"lyrics: put back the spaces %@ lost in %@", result.provider, trackID);
    if (result.karaokeLines != shown) {
        SGKaraokeTakeWords(trackID, shown, result, NO);
        SGKaraokeTakeWords(trackID, result.karaokeLines, result, YES);
    }
}

void SGLyricsPrepareWords(NSString *trackID, SGLyricsResult *result, void (^then)(void)) {
    SGLyricsSourcesSetUp();
    mendSpaces(trackID, result);
    SGLyricsWordSets *sets = result.wordSets;
    SGLyricsWordSets *spotify = trackID ? SGLyricsCacheGet(sg_spotifyWords, &sg_spotifyWordsOrder, trackID) : nil;
    BOOL users = result.karaokeLines.firstObject.fileOwned || [result.lineSource isEqualToString:SGImportedLRCKey];
    NSArray<NSString *> *said = sets || users ? nil : textsOf(result);
    if (users || !(sets || said.count)) {
        then();
        return;
    }
    NSArray<SGKaraokeLine *> *lines = SGLyricsSelectWords(result.karaokeLines, NO);
    BOOL compares = spotify && result.cleanedBy != spotify;
    SGLyricsQuery *query = compares && !spotify.strong ? SGLyricsQueryFor(trackID) : nil;
    if (query && !(query.mark && query.seconds)) compares = NO;
    if (compares && (!cleanWordsOf(trackID) || (sets && !sets.strong && !backingOf(lines).count))) {
        result.cleanedBy = spotify;
        result.clean = nil;
        result.explicitVersion = compares = NO;
    }
    if (sets && !compares) {
        then();
        return;
    }
    if (!compares && said.count <= 4) {
        result.wordSets = [SGLyricsWordSets setsOf:said];
        then();
        return;
    }
    NSArray<NSString *> *texts = result.sourceTexts ?: result.texts;
    NSArray<NSNumber *> *starts = result.starts;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SGLyricsWordSets *of = sets ?: [SGLyricsWordSets setsOf:said];
        BOOL unfit = NO;
        SGLyricsResult *clean = compares && (of.strong || [SGLyricsWordSets setsOf:SGLyricsTextsOf(backingOf(lines))].strong)
            ? cleaned(lines, starts, texts, of, spotify, &unfit) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            result.wordSets = of;
            if (compares) {
                result.cleanedBy = spotify;
                result.clean = clean;
                result.explicitVersion = unfit;
                if (clean) SGLog(@"lyrics: %@ can have Spotify's words for the strong ones of %@", trackID, result.provider ?: @"a source");
            }
            if (of) SGLyricsPrepareWords(trackID, result, then);
            else then();
        });
    });
}

BOOL SGLyricsIsAnotherSong(NSString *trackID, SGLyricsResult *result) {
    SGLyricsSourcesSetUp();
    SGLyricsWordSets *spotify = trackID ? SGLyricsCacheGet(sg_spotifyWords, &sg_spotifyWordsOrder, trackID) : nil;
    SGLyricsResult *kept = trackID && [sg_kept[trackID] isKindOfClass:SGLyricsResult.class] ? sg_kept[trackID] : nil;
    if (!spotify || !result.wordSets || result.agreed || kept.agreed) return NO;
    if (result.explicitVersion && result.cleanedBy == spotify) return YES;
    if (result.comparedWith != spotify) {
        result.comparedWith = spotify;
        result.anotherSong = SGLyricsAreOtherSongs(result.wordSets, spotify);
    }
    return result.anotherSong;
}

BOOL SGLyricsWalkIsAnotherSong(SGLyricsWalk *walk, NSString *key, SGLyricsResult *result) {
    NSString *trackID = walk.query.trackID;
    if (!result.wordSets || ([key isEqualToString:walk.picked] && [key isEqualToString:SGLyricsChosenSource(trackID)])) return NO;
    SGLyricsWordSets *spotify = trackID ? SGLyricsCacheGet(sg_spotifyWords, &sg_spotifyWordsOrder, trackID) : nil;
    if (spotify && !SGLyricsIsAnotherSong(trackID, result)) return NO;
    if (spotify && result.explicitVersion) return YES;
    NSMutableArray<SGLyricsWordSets *> *others = [NSMutableArray array];
    for (NSString *otherKey in walk.answers) {
        if ([otherKey isEqualToString:key]) continue;
        SGLyricsResult *other = walk.answers[otherKey];
        if (other.wordSets && !(spotify && [otherKey isEqualToString:@"musixmatch"])) [others addObject:other.wordSets];
    }
    if (spotify) {
        if (![key isEqualToString:@"musixmatch"]) {
            for (SGLyricsWordSets *each in others) {
                if (!SGLyricsAreOneSong(result.wordSets, each)) continue;
                result.agreed = YES;
                return NO;
            }
        }
        return YES;
    }
    BOOL another = NO;
    for (SGLyricsWordSets *each in others) {
        if (!SGLyricsAreOtherSongs(result.wordSets, each)) return NO;
        for (SGLyricsWordSets *third in others) another |= third != each && SGLyricsAreOneSong(each, third);
    }
    return another;
}

static NSString *const kWordsKey = @"musixmatch", *const kTimesKey = @"netease";

BOOL SGLyricsJoinsPair(void) {
    if (!SGFlag(SGKeyLyricsJoinPair, NO)) return NO;
    NSArray<NSString *> *order = SGLyricsOrder();
    return [order containsObject:kWordsKey] && [order containsObject:kTimesKey];
}

static NSString *partnerOf(NSString *key) {
    return [key isEqualToString:kWordsKey] ? kTimesKey : [key isEqualToString:kTimesKey] ? kWordsKey : nil;
}

static BOOL holdForPlayback(SGLyricsWalk *walk, NSString *key) {
    if (![key isEqual:kWordsKey] && !(walk.joins && partnerOf(key))) return NO;
    if (!onlyUpNext(walk.waiting) || SGMusixmatchQuiet()) return NO;
    if (!walk.inFlight.count) {
        cancelTimer(walk.budgetTimer);
        walk.budgetTimer = nil;
        walk.deferred = YES;
        playbackRequestEnded();
    }
    return YES;
}

static NSArray<SGKaraokeLine *> *linesToJoin(SGLyricsWalk *walk, NSString *key) {
    SGLyricsResult *said = walk.answers[key];
    if (!said || said.instrumental || SGLyricsWalkIsAnotherSong(walk, key, said)) return nil;
    NSArray<SGKaraokeLine *> *lines = SGLyricsSelectWords(said.karaokeLines, NO);
    if ([key isEqualToString:kTimesKey] && SGKaraokeLinesTiming(lines) != SGKaraokeTimingWords) return nil;
    return lines.count ? lines : nil;
}

BOOL SGLyricsWalkCanJoin(SGLyricsWalk *walk, NSString *key) {
    return linesToJoin(walk, key) != nil;
}

static BOOL joinPair(SGLyricsWalk *walk) {
    if (!walk.joins || walk.joined || walk.joining) return NO;
    NSArray<SGKaraokeLine *> *timed = linesToJoin(walk, kTimesKey), *words = linesToJoin(walk, kWordsKey);
    if (!timed || !words) return NO;
    walk.joining = YES;
    NSString *trackID = walk.query.trackID;
    NSString *provider = [NSString stringWithFormat:@"%@ + %@", SGLyricsProviderFor(kWordsKey).name, SGLyricsProviderFor(kTimesKey).name];
    timed = [[NSArray alloc] initWithArray:timed copyItems:YES];
    words = [[NSArray alloc] initWithArray:words copyItems:YES];
    BOOL clean = SGLyricsQueryFor(trackID).clean;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SGLyricsResult *result = [SGLyricsResult new];
        result.karaokeLines = SGLyricsJoinedLines(timed, words, clean);
        result.provider = provider;
        result.lineSource = kTimesKey;
        result.wordTimed = YES;
        if (result.karaokeLines.count) {
            NSArray *starts, *texts;
            SGLyricsPageLines(result.karaokeLines, &starts, &texts);
            result.starts = starts;
            result.texts = texts;
            result.synced = SGKaraokeLinesTiming(result.karaokeLines) != SGKaraokeTimingNone;
        }
        BOOL hasLines = result.karaokeLines.count > 0;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLyricsPrepareWords(trackID, hasLines ? result : nil, ^{
                if (!ownsWalk(walk)) return;
                walk.joining = NO;
                if (hasLines) walk.joined = SGLyricsFetchedSnapshot(result);
                SGLog(@"lyrics: %@ %@", trackID, hasLines ? @"has Musixmatch's words on NetEase's timing" : @"is not joined, Musixmatch and NetEase have too little in common");
                SGLyricsReselect(walk);
                if (!walk.finished) {
                    if (walk.answered) publishAnswer(walk, SGLyricsInterim);
                    scheduleWalk(walk);
                } else {
                    BOOL settled = SGLyricsBlockers(walk).count == 0;
                    publishAnswer(walk, settled ? SGLyricsSettled : SGLyricsRoundComplete);
                }
            });
        });
    });
    return YES;
}

static void askPartner(SGLyricsWalk *walk, NSString *key) {
    NSString *partner = walk.joins ? partnerOf(key) : nil;
    if (!partner || [walk.started containsObject:partner]) return;
    BOOL ahead = walk.index < walk.order.count &&
        [walk.order indexOfObject:partner inRange:NSMakeRange(walk.index, walk.order.count - walk.index)] != NSNotFound;
    if (!ahead && ![walk.passedOver containsObject:partner]) return;
    SGLyricsProvider *provider = SGLyricsProviderFor(partner);
    if ((provider.needsName && !named(walk.query)) || ([partner isEqualToString:kTimesKey] && walk.query.seconds <= 0)) return;
    [walk.started addObject:partner];
    [walk.inFlight addObject:partner];
    SGLyricsRequestContext *context = SGLyricsInvokeWalk(provider, walk.query, ^BOOL { return SGLyricsCurrentWalk(walk) && !walk.budgetReached; }, ^(SGLyricsResult *fresh, BOOL failed, BOOL confirmedMiss) {
        if (fresh && !fresh.fetchedAt) fresh.fetchedAt = NSDate.date;
        if (fresh.karaokeLines.count && !fresh.provider) fresh.provider = provider.name;
        SGLyricsPrepareWords(walk.query.trackID, fresh, ^{
            if (!finishInvocation(walk, partner, fresh, failed, confirmedMiss)) return;
            SGLyricsKeepReply(walk, partner, fresh);
            if (joinPair(walk)) return;
            SGLyricsReselect(walk);
            if (walk.answered) publishAnswer(walk, SGLyricsInterim);
            scheduleWalk(walk);
        });
    });
    if (![walk.inFlight containsObject:partner]) return;
    if (!SGLyricsCurrentWalk(walk)) { [context cancelRequests]; return; }
    [walk.invocations addObject:context];
}

static void lookAtKept(NSString *trackID, NSArray<SGKaraokeLine *> *lines) {
    SGLyricsResult *kept = [sg_kept[trackID] isKindOfClass:SGLyricsResult.class] ? sg_kept[trackID] : nil;
    if (!kept) {
        SGLyricsWalk *walk = sg_walks[trackID];
        if (walk && !walk.finished && !walk.awaitingName) {
            SGLyricsReselect(walk);
            scheduleWalk(walk);
        }
        return;
    }
    if (kept.picked) return;
    if (!SGLyricsIsAnotherSong(trackID, kept)) {
        if (SGLyricsTakeClean(trackID, kept)) SGLyricsFillWords(trackID, kept, sg_walks[trackID]);
        return;
    }
    SGLog(@"lyrics: %@ shows %@ words from %@, asking again", trackID, kept.explicitVersion ? @"the explicit version's" : @"another song's", kept.provider);
    SGLyricsRetire(trackID);
    SGLyricsCacheRemove(sg_kept, &sg_keptOrder, trackID);
    @synchronized (sg_missing) { [sg_missing removeObjectForKey:trackID]; }
    if (lines.count && [SGLyricsRawCreditFor(trackID) isEqualToString:kept.provider]) {
        SGKaraokeKeepLines(trackID, lines);
        SGLyricsSetCredit(trackID, @"Spotify");
    }
    SGLyricsInterest *owner = SGLyricsPlaybackInterest(trackID) ?: SGKaraokeAssignedInterest(trackID);
    if (owner) SGLyricsRequestOwned(owner, NO, ^(SGLyricsResult *next, BOOL retired) {
        if (retired || !next.karaokeLines.count) return;
        if (!next.picked && lines.count && SGLyricsCompareLines(lines, next.karaokeLines) == NSOrderedDescending) return;
        SGKaraokeKeepSourceLines(trackID, next.karaokeLines, next);
    });
}

static void layAndLook(NSString *trackID, NSArray<SGKaraokeLine *> *lines, void (^then)(void)) {
    SGLyricsWordSets *spotify = SGLyricsCacheGet(sg_spotifyWords, &sg_spotifyWordsOrder, trackID);
    NSMutableArray<SGLyricsResult *> *answers = [NSMutableArray array];
    SGLyricsResult *kept = [sg_kept[trackID] isKindOfClass:SGLyricsResult.class] ? sg_kept[trackID] : nil;
    if (kept.picked) mendSpaces(trackID, kept);
    else if (kept) [answers addObject:kept];
    SGLyricsWalk *walk = sg_walks[trackID];
    for (SGLyricsResult *reply in walk.answers.allValues) [answers addObject:reply];
    for (SGLyricsResult *reply in walk.doubtfulReplies.allValues) [answers addObject:reply];
    if (walk.offline && !walk.offline.picked) [answers addObject:walk.offline];
    if (walk.joined) [answers addObject:walk.joined];
    dispatch_group_t laying = dispatch_group_create();
    BOOL any = NO;
    for (SGLyricsResult *each in answers) {
        BOOL users = each.karaokeLines.firstObject.fileOwned || [each.lineSource isEqualToString:SGImportedLRCKey];
        if (!spotify || !each.wordSets || users || each.cleanedBy == spotify) continue;
        any = YES;
        dispatch_group_enter(laying);
        SGLyricsPrepareWords(trackID, each, ^{ dispatch_group_leave(laying); });
    }
    if (any && dispatch_group_wait(laying, DISPATCH_TIME_NOW)) {
        dispatch_group_notify(laying, dispatch_get_main_queue(), ^{ layAndLook(trackID, lines, then); });
        return;
    }
    lookAtKept(trackID, lines);
    then();
}

BOOL SGLyricsHasSpotifyWords(NSString *trackID) {
    SGLyricsSourcesSetUp();
    return trackID.length && sg_spotifyWords[trackID] != nil;
}

void SGLyricsNoteSpotifyLines(NSString *trackID, NSArray<SGKaraokeLine *> *lines, void (^then)(void)) {
    SGLyricsSourcesSetUp();
    SGLyricsResult *spotify = [SGLyricsResult new];
    if (trackID.length && !SGLyricsCacheGet(sg_spotifyWords, &sg_spotifyWordsOrder, trackID)) spotify.karaokeLines = lines;
    SGLyricsPrepareWords(nil, spotify, ^{
        if (SGKaraokeLinesTiming(lines) != SGKaraokeTimingNone) spotify.wordSets.starts = [lines valueForKey:@"start"];
        if (spotify.wordSets && trackID.length) SGLyricsCachePut(sg_spotifyWords, &sg_spotifyWordsOrder, trackID, spotify.wordSets);
        if (trackID.length) layAndLook(trackID, lines, then ?: ^{});
        else if (then) then();
    });
}

static const NSUInteger kWordWindowSize = 3;

static BOOL windowSource(SGLyricsWalk *walk, SGLyricsProvider *provider) {
    return walk.wordWindow && provider.parallelWords && ![provider.key isEqual:walk.picked];
}

static BOOL mayOverlap(SGLyricsWalk *walk) {
    if (walk.index >= walk.order.count || walk.inFlight.count >= kWordWindowSize || walk.waitingForPriority) return NO;
    NSUInteger words = 0;
    for (NSString *key in walk.inFlight) if (windowSource(walk, SGLyricsProviderFor(key))) words++;
    // A sequential phase advances on its most recent reply or hedge. No timer crosses a word window.
    if (!words) return !walk.hedgeTimer || ![walk.inFlight containsObject:walk.sequence.lastObject];
    return words == walk.inFlight.count && SGLyricsProviderFor(walk.order[walk.index]).parallelWords &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive && !SGLyricsRecoveryPowerLimited();
}

static void invokeProvider(SGLyricsWalk *walk, SGLyricsProvider *provider) {
    SGLyricsQuery *query = walk.query;
    NSString *key = provider.key;
    query.soFar = progressReply(walk, provider);
    SGLyricsRequestContext *context = SGLyricsInvokeWalk(provider, query, ^BOOL {
        return SGLyricsCurrentWalk(walk) && !walk.budgetReached && [walk.inFlight containsObject:key];
    }, ^(SGLyricsResult *fresh, BOOL failed, BOOL confirmedMiss) {
        dispatch_block_t receive = ^{
            if (![walk.inFlight containsObject:key]) return;
            if (fresh && !fresh.fetchedAt) fresh.fetchedAt = NSDate.date;
            if (fresh.karaokeLines.count && !fresh.provider) fresh.provider = provider.name;
            SGLyricsPrepareWords(query.trackID, fresh, ^{
                if (!finishInvocation(walk, key, fresh, failed, confirmedMiss)) return;
                SGLyricsResult *reply = fresh;
                if ([key isEqualToString:walk.picked] && !reply.karaokeLines.count && !failed &&
                    (!walk.offline.sourceChoice || confirmedMiss)) {
                    SGLyricsDropChoice(query.trackID, walk.picked);
                    if (walk.offline.sourceChoice) {
                        SGLyricsStorePickMissed(query.trackID, walk.picked);
                        walk.offline = nil;
                        walk.answered = YES;
                        SGLyricsCacheRemove(sg_kept, &sg_keptOrder, query.trackID);
                        SGKaraokeForgetMissedPick(query.trackID);
                    }
                    if (reply.instrumental) reply = nil;
                }
                if (!acceptReply(walk, provider, reply)) return;
                if (walk.joins && partnerOf(key)) {
                    if (!walk.concurrent && SGLyricsWalkCanJoin(walk, key)) {
                        askPartner(walk, key);
                        SGLyricsReselect(walk);
                    }
                    if (joinPair(walk)) return;
                }
                scheduleWalk(walk);
            });
        };
        // Even synchronous hits must let the entire concurrent wave start before merging.
        if (walk.concurrent) dispatch_async(dispatch_get_main_queue(), receive);
        else receive();
    });
    query.soFar = nil;
    if (![walk.inFlight containsObject:key]) return;
    if (!SGLyricsCurrentWalk(walk)) { [context cancelRequests]; return; }
    [walk.invocations addObject:context];
}

static void step(SGLyricsWalk *walk) {
    if (!SGLyricsCurrentWalk(walk) || !pruneWalk(walk) || walk.joining) return;
    SGLyricsQuery *query = walk.query;
    SGLyricsResult *merged = walk.merged;
    // A source that learned the name lets earlier sources search before type first settles a tie.
    if (walk.typeFirst && walk.passedOver.count && named(query)) {
        walk.order = [walk.passedOver arrayByAddingObjectsFromArray:
            [walk.order subarrayWithRange:NSMakeRange(walk.index, walk.order.count - walk.index)]];
        walk.index = 0;
        walk.passedOver = [NSMutableArray array];
    }
    BOOL earlierPending = walk.index < walk.order.count &&
        [walk.originalOrder indexOfObject:walk.order[walk.index]] < walk.lineRank;
    if (walk.picked && [walk.inFlight containsObject:walk.picked] && merged.karaokeLines.count &&
        (walk.terminal || merged.wordTimed)) {
        releaseAnswer(walk);
        return;
    }
    if (walk.wordWindow && walk.lineRank != NSNotFound &&
        (walk.terminal || (merged.wordTimed && !earlierPending))) {
        for (NSString *key in walk.inFlight)
            if ([walk.originalOrder indexOfObject:key] < walk.lineRank) return;
    }
    if (walk.terminal || (!walk.partnerOut && (!walk.typeFirst || (merged.wordTimed && !earlierPending)) && SGLyricsCompleteSync(merged))) {
        if (walk.inFlight.count && !walk.wordWindow) releaseAnswer(walk);
        else finish(walk);
        return;
    }
    if (!releaseAnswer(walk)) return;
    if (walk.budgetReached) {
        if (!walk.inFlight.count) finish(walk);
        return;
    }
    if (deferWalk(walk, walk.index < walk.order.count || walk.inFlight.count)) return;
    if (walk.index >= walk.order.count) {
        // A source that matches by id named the track partway down: the ones passed over ask now,
        // in the order they came in. Once, since they cannot be passed over again with a name.
        if (walk.passedOver.count && named(query)) {
            SGLog(@"lyrics: %@ named partway as \"%@\" by \"%@\", asking %@ after all", query.trackID,
                  SGLogName(query.trackID, query.title), SGLogName(query.trackID, query.artist), [walk.passedOver componentsJoinedByString:@", "]);
            walk.order = walk.passedOver;
            walk.index = 0;
            walk.passedOver = [NSMutableArray array];
            step(walk);
            return;
        }
        if (!walk.inFlight.count) finish(walk);
        return;
    }
    if (walk.wordWindow && walk.inFlight.count && !mayOverlap(walk)) return;
    if (holdForPlayback(walk, walk.order[walk.index])) return;
    SGLyricsProvider *provider = SGLyricsProviderFor(walk.order[walk.index++]);
    if ([walk.started containsObject:provider.key]) {
        if (![walk.sequence containsObject:provider.key]) [walk.sequence addObject:provider.key];
        SGLyricsReselect(walk);
        step(walk);
        return;
    }
    if (SGLyricsOutrankedLineSource(walk, provider)) {
        [walk.started addObject:provider.key];
        step(walk);
        return;
    }
    // Not yet known asks: wrongly passing Genius over would keep "no lyrics" for a track Spotify has none for.
    // The source picked for the track is asked whatever Spotify has: the pick stands timed or not.
    if (provider.untimed && ![provider.key isEqualToString:walk.picked]
        && (merged.karaokeLines.count || merged.texts.count || SGKaraokeSpotifyLines(query.trackID).count)) {
        [walk.started addObject:provider.key];
        step(walk);
        return;
    }
    if (provider.needsName && !named(query)) {
        [walk.passedOver addObject:provider.key];
        step(walk);
        return;
    }
    [walk.started addObject:provider.key];
    [walk.inFlight addObject:provider.key];
    [walk.sequence addObject:provider.key];
    if (walk.joins && partnerOf(provider.key)) askPartner(walk, provider.key);
    cancelTimer(walk.hedgeTimer);
    walk.hedgeTimer = nil;
    if (!windowSource(walk, provider)) {
        __weak SGLyricsWalk *weakWalk = walk;
        NSUInteger nextIndex = walk.index;
        walk.hedgeTimer = afterSeconds(SGLyricsHedgeDelaySeconds, ^{
            SGLyricsWalk *active = weakWalk;
            if (active && SGLyricsCurrentWalk(active) && active.index == nextIndex &&
                [active.inFlight containsObject:provider.key]) {
                active.hedgeTimer = nil;
                step(active);
            }
        });
    }
    invokeProvider(walk, provider);
    if ([walk.inFlight containsObject:provider.key] && windowSource(walk, provider) && mayOverlap(walk)) step(walk);
}

static void askAll(SGLyricsWalk *walk) {
    if (!SGLyricsCurrentWalk(walk) || !pruneWalk(walk) || walk.joining) return;
    if (!releaseAnswer(walk)) return;
    SGLyricsResult *merged = walk.merged;
    if (!walk.partnerOut && merged.wordTimed && SGLyricsCompleteSync(merged)) {
        finish(walk);
        return;
    }
    if (walk.budgetReached) {
        if (!walk.inFlight.count) finish(walk);
        return;
    }
    for (NSString *key in walk.originalOrder) {
        if (!pruneWalk(walk)) return;
        if ([walk.started containsObject:key]) continue;
        if (holdForPlayback(walk, key)) return;
        SGLyricsProvider *provider = SGLyricsProviderFor(key);
        if (provider.needsName && !named(walk.query)) continue;
        // Genius is a fallback even in concurrent mode, not another speculative request.
        if (provider.untimed && ![key isEqualToString:walk.picked]) {
            if (walk.merged.karaokeLines.count || walk.merged.texts.count || SGKaraokeSpotifyLines(walk.query.trackID).count) {
                [walk.started addObject:key];
                continue;
            }
            BOOL pending = walk.inFlight.count != 0;
            for (NSString *other in walk.originalOrder) {
                SGLyricsProvider *candidate = SGLyricsProviderFor(other);
                if (!candidate.untimed && ![walk.started containsObject:other] &&
                    (!candidate.needsName || named(walk.query))) pending = YES;
            }
            if (pending) continue;
        }
        if (deferWalk(walk, YES)) return;
        [walk.started addObject:key];
        [walk.inFlight addObject:key];
        invokeProvider(walk, provider);
        if (!SGLyricsCurrentWalk(walk)) return;
    }
    if (!releaseAnswer(walk)) return;
    if (deferWalk(walk, walk.inFlight.count != 0) || walk.inFlight.count || walk.joining) return;
    // All eligible sources have started. Still-unnamed sources are not a cached miss.
    for (NSString *key in walk.originalOrder) {
        if (![walk.started containsObject:key]) [walk.passedOver addObject:key];
    }
    if (!merged.karaokeLines.count && !merged.texts.count) merged.instrumental = walk.instrumental;
    finish(walk);
}

static void scheduleWalk(SGLyricsWalk *walk) {
    if (walk.concurrent) askAll(walk);
    else step(walk);
}

static SGLyricsWalk *reserveWalk(NSString *trackID, SGLyricsQuery *query, NSArray *selection, SGLyricsResult *offline) {
    SGLyricsWalk *walk = [SGLyricsWalk new];
    walk.selection = selection;
    walk.offline = offline;
    walk.destination = offline.destination ?: SGLyricsStoreNewDestination();
    walk.awaitingName = YES;
    walk.query = query;
    walk.waiting = sg_waiting[trackID];
    walk.generation = SGLyricsPinGeneration(trackID);
    walk.lease = [SGLyricsLease new];
    retireWalk(trackID, sg_kept[trackID]);
    sg_walks[trackID] = walk;
    return walk;
}

static void armWalkBudget(SGLyricsWalk *walk) {
    NSString *trackID = walk.query.trackID;
    __weak SGLyricsWalk *weakWalk = walk;
    walk.budgetTimer = afterSeconds(SGLyricsWalkBudgetSeconds, ^{
        SGLyricsWalk *active = weakWalk;
        if (!active || !SGLyricsCurrentWalk(active) || !pruneWalk(active)) return;
        if (!SGLyricsMayStartRequest() || SGLyricsRemotePathBlocked()) {
            NSArray *waiting = [active.waiting copy];
            retireUnowned(trackID);
            id retained = SGLyricsResolveAnswer(trackID, NULL, NULL);
            settle(waiting, retained == NSNull.null ? nil : retained, !retained);
            return;
        }
        if (refinementMayWait(active)) {
            active.budgetTimer = nil;
            parkWalk(active);
            return;
        }
        active.budgetReached = YES;
        cancelTimer(active.hedgeTimer);
        for (NSString *key in active.originalOrder) {
            if ([active.started containsObject:key]) continue;
            [active.failures addObject:key];
            // Recovery replays sequential answers in this order, including asks the budget cut off.
            if (!active.concurrent) [active.sequence addObject:key];
        }
        if (!active.inFlight.count) { finish(active); return; }
        publishAnswer(active, SGLyricsInterim);
        if (!SGLyricsCurrentWalk(active)) return;
        BOOL usable = [sg_kept[trackID] isKindOfClass:SGLyricsResult.class];
        SGLyricsNoteLoadFailure(trackID, !usable);
        NSArray *waiting = [active.waiting copy];
        takeWaiters(trackID);
        active.answered = YES;
        settle(waiting, usable ? sg_kept[trackID] : nil, NO);
    });
}

static void launchWalk(SGLyricsWalk *walk, SGLyricsQuery *query) {
    NSString *trackID = query.trackID;
    NSArray *selection = walk.selection;
    walk.awaitingName = NO;
    walk.query = query;
    walk.askedAs = SGLyricsAskedNames(query);
    NSMutableArray<NSString *> *order = [selection[0] mutableCopy];
    query.unavailable = [NSMutableSet set];
    NSString *chosen = SGLyricsChosenSource(trackID);
    if (chosen && [order containsObject:chosen]) {
        [order removeObject:chosen];
        [order insertObject:chosen atIndex:0];
    } else if (chosen) {
        SGLyricsDropChoice(trackID, chosen);
        chosen = nil;
    }
    SGLog(@"lyrics: asking %@ for %@ as \"%@\" by \"%@\", album \"%@\", %lds (is_explicit %@)",
          [order componentsJoinedByString:@", "], trackID, SGLogName(trackID, query.title), SGLogName(trackID, query.artist),
          SGLogName(trackID, query.album), (long)query.seconds, query.mark ?: @"not known");
    walk.order = order;
    NSInteger mode = SGInt(SGKeyLyricsAskMode, 1);
    walk.typeFirst = [selection[1] boolValue];
    query.preferWords = walk.typeFirst;
    walk.concurrent = mode == 2 && !chosen && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    walk.wordWindow = mode == 1 && walk.typeFirst && !walk.concurrent;
    walk.started = [NSMutableSet set];
    walk.inFlight = [NSMutableSet set];
    walk.invocations = [NSMutableSet set];
    walk.originalOrder = walk.order;
    walk.lineRank = walk.pageRank = NSNotFound;
    walk.pageTiming = SGKaraokeTimingNone;
    walk.picked = chosen;
    walk.joins = SGLyricsJoinsPair() && !partnerOf(chosen);
    walk.merged = [SGLyricsResult new];
    walk.passedOver = [NSMutableArray array];
    walk.failures = [NSMutableOrderedSet orderedSet];
    walk.confirmedMisses = [NSMutableSet set];
    walk.answers = [NSMutableDictionary dictionary];
    walk.doubtfulReplies = [NSMutableDictionary dictionary];
    walk.sequence = [NSMutableArray array];
    SGLyricsResult *kept = [sg_kept[trackID] isKindOfClass:SGLyricsResult.class] ? sg_kept[trackID] : nil;
    if (kept.provisional && !chosen && !SGLyricsPinnedID(trackID) && differentNames(kept.askedAs, query))
        walk.renamed = YES;
    query.prefetchReplies = walk.offline || walk.renamed ? nil : kept.prefetchReplies;
    BOOL pinAlsong = NO;
    NSNumber *pin = chosen ? nil : SGLyricsPinForTrack(trackID, &pinAlsong);
    if (!walk.offline && !kept && !chosen && !query.userInitiated && named(query) && !pin) {
        walk.missKey = @[walk.generation, selection, query.title, query.artist, query.album ?: @"", @(query.seconds)];
        NSDictionary *partial = [sg_partialMisses objectForKey:walk.missKey];
        if (partial && [NSDate.date timeIntervalSinceDate:partial[@"at"]] < SGLyricsMemoSeconds)
            query.prefetchReplies = partial[@"replies"];
    }
    walk.answered = kept.provisional || (walk.renamed && kept != nil);
    if (!walk.offline) SGKaraokeDeferPersistence(trackID);
    armWalkBudget(walk);
    if (chosen && !walk.offline) {
        static const NSTimeInterval pickedHeadStartSeconds = 4;
        __weak SGLyricsWalk *weakWalk = walk;
        walk.pickTimer = afterSeconds(pickedHeadStartSeconds, ^{
            SGLyricsWalk *current = weakWalk;
            if (!current || !SGLyricsCurrentWalk(current) || !pruneWalk(current)) return;
            current.pickTimer = nil;
            SGLyricsReselect(current);
            releaseAnswer(current);
        });
    }
    walk.pin = pin;
    walk.pinAlsong = pinAlsong;
    if (pin) {
        [walk.invocations addObject:SGLyricsInvokePin(pin, pinAlsong, query, ^BOOL { return SGLyricsCurrentWalk(walk); }, ^(SGLyricsResult *result, BOOL failed, BOOL confirmedMiss) {
            if (!SGLyricsCurrentWalk(walk) || !pruneWalk(walk)) return;
            if (result.karaokeLines.count || result.instrumental) {
                walk.merged = SGLyricsSnapshot(result);
                walk.pinnedAnswered = YES;
                finish(walk);
            } else {
                if (failed) [walk.failures addObject:@"@pin"];
                else if (!confirmedMiss) walk.unconfirmedPinMiss = YES;
                scheduleWalk(walk);
            }
        })];
    } else scheduleWalk(walk);
}

void SGLyricsCheckPlayingNames(NSString *track) {
    if (!track || SGLocalFileIs(track) || SGLyricsChosenSource(track) || SGLyricsPinnedID(track) ||
        SGImportedLRCLinkedTo(track) || ![track isEqual:SGKaraokePlayingTrack()]) return;
    SGLyricsWalk *walk = sg_walks[track];
    id resolved = SGLyricsResolveAnswer(track, NULL, NULL);
    SGLyricsResult *kept = [resolved isKindOfClass:SGLyricsResult.class] ? resolved : nil;
    NSArray *asked = walk.askedAs ?: kept.askedAs;
    if (!asked && resolved == NSNull.null) {
        @synchronized (sg_missing) { asked = SGLyricsField(sg_missing[track], @"askedAs"); }
    }
    SGLyricsQuery *query = SGLyricsQueryFor(track);
    if (!asked.count || !differentNames(asked, query)) return;
    static const NSUInteger maxRenames = 3;
    SGLyricsInterest *owner = SGLyricsPlaybackInterest(track);
    if (sg_renames >= maxRenames || !SGLyricsMayStart(owner) || SGLyricsRemotePathBlocked()) return;
    sg_renames++;
    NSMutableArray *waiting = takePendingRecipients(track) ?: NSMutableArray.array;
    [waiting insertObject:owner atIndex:0];
    SGLyricsRetire(track);
    SGLyricsForgetOffers(track);
    SGMusixmatchForget(track);
    SGSpicyLyricsForget(track);
    SGAMLLForget(track);
    if (!kept) SGLyricsCacheRemove(sg_kept, &sg_keptOrder, track);
    @synchronized (sg_missing) { [sg_missing removeObjectForKey:track]; }
    sg_waiting[track] = waiting;
    SGLyricsWalk *replacement = reserveWalk(track, query, SGLyricsSelection(), kept.offlineCopy ? kept : nil);
    replacement.renamed = YES;
    launchWalk(replacement, query);
}

BOOL SGLyricsRestoreMiss(NSString *track, SGLyricsResult *metadata) {
    if (!metadata.catalogMiss || ![metadata.selection isEqual:SGLyricsSelection()]) return NO;
    SGLyricsQuery *query = SGLyricsQueryFor(track);
    if (!named(query) || differentNames(metadata.askedAs, query)) return NO;
    SGLyricsSourcesSetUp();
    if (metadata.instrumental) {
        metadata.karaokeLines = @[];
        keepWalkAnswer(track, metadata);
    } else {
        keepWalkAnswer(track, NSNull.null);
        @synchronized (sg_missing) {
            sg_missing[track] = @{@"selection":metadata.selection, @"at":NSDate.date, @"askedAs":metadata.askedAs};
        }
        pruneMissing(track);
    }
    return YES;
}

// A Spotify page can request a track the player will never name.
static void whenNamed(NSString *trackID, NSTimeInterval waited, NSMutableArray *waiting) {
    SGLyricsWalk *walk = sg_walks[trackID];
    if (sg_waiting[trackID] != waiting || (walk && !walk.awaitingName) || SGKaraokeReadingOffline(trackID)) return;
    SGLyricsInterest *owner = pruneInterests(waiting);
    if (sg_waiting[trackID] != waiting || sg_walks[trackID] != walk) return;
    if (!SGLyricsMayStart(owner) || SGLyricsRemotePathBlocked()) {
        NSArray *callbacks = [takeWaiters(trackID) copy];
        SGLyricsRetire(trackID);
        settle(callbacks, nil, YES);
        return;
    }
    SGLyricsQuery *query = SGLyricsQueryFor(trackID);
    if (named(query) || waited >= kNameWait) {
        for (SGLyricsInterest *interest in waiting) {
            if (interest.userInitiated) query.userInitiated = YES;
        }
        if (!named(query)) SGLog(@"lyrics: the player never named %@ in %.1fs", trackID, waited);
        launchWalk(walk ?: reserveWalk(trackID, query, SGLyricsSelection(), nil), query);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kNamePoll * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        whenNamed(trackID, waited + kNamePoll, waiting);
    });
}

SGLyricsInterest *SGLyricsDeliverOfflineAnswer(NSString *track, SGLyricsResult *answer) {
    SGLyricsSourcesSetUp();
    NSMutableArray *waiting = takeWaiters(track);
    retireWalk(track, sg_kept[track]);
    if (waiting) sg_waiting[track] = waiting;
    keepWalkAnswer(track, answer);
    @synchronized (sg_missing) { [sg_missing removeObjectForKey:track]; }
    if (answer.offlineCopy && answer.askedAs && !answer.picked) {
        SGLyricsCheckPlayingNames(track);
        if (sg_walks[track].renamed) return pruneInterests(sg_walks[track].waiting);
    }
    if (waiting && sg_waiting[track] == waiting) takeWaiters(track);
    settle(waiting, answer, NO);
    return pruneInterests(waiting);
}

void SGLyricsUseOfflineAnswer(NSString *track, SGLyricsResult *answer) {
    SGLyricsDeliverOfflineAnswer(track, answer);
}

SGLyricsInterest *SGLyricsPlaybackInterest(NSString *track) {
    id visit = sg_visit;
    NSString *playing = SGKaraokePlayingTrack() ?: sg_playing;
    if (![track isEqual:playing] && !SGKaraokeVideoSong(track, playing)) return nil;
    return SGLyricsNewInterest(track, visit, ^BOOL {
        NSString *current = SGKaraokePlayingTrack() ?: sg_playing;
        return visit == sg_visit && ([track isEqual:current] || SGKaraokeVideoSong(track, current)) &&
            (UIApplication.sharedApplication.applicationState != UIApplicationStateBackground || SGLyricsBackgroundNeeded());
    });
}

SGLyricsInterest *SGLyricsDiskInterest(NSString *track) {
    return pruneInterests(sg_waiting[track]);
}

static void checkFreshness(NSString *track, SGLyricsResult *answer, NSDate *now, SGLyricsInterest *interest) {
    BOOL pick = answer.sourceChoice && [answer.sourceChoice isEqual:SGLyricsChosenSource(track)];
    if ((!answer.selection && !pick && !answer.lineSource && !answer.legacyAutomatic) || !answer.destination || answer.karaokeLines.firstObject.fileOwned ||
        SGLyricsResolveAnswer(track, NULL, NULL) != answer ||
        !SGLyricsMayStart(interest) || SGLyricsRemotePathBlocked() || SGLyricsPinnedID(track) || (!pick && SGLyricsChosenSource(track))) return;
    NSArray *selection = SGLyricsSelection();
    if (!answer.selection && !pick && !answer.legacyAutomatic && [selection.firstObject containsObject:answer.lineSource]) return;
    SGLyricsWalk *walk = sg_walks[track];
    if (walk.offline == answer && [walk.selection isEqual:selection]) return;
    if (walk.offline && ![walk.selection isEqual:selection]) SGLyricsRetire(track);
    NSTimeInterval ttl = SGLyricsSheetTiming(answer.karaokeLines) == SGKaraokeTimingWords ?
        SGLyricsWordRefreshSeconds : SGLyricsRefreshSeconds;
    BOOL fresh = answer.askAgain ? [now compare:answer.askAgain] == NSOrderedAscending :
        answer.fetchedAt && [now timeIntervalSinceDate:answer.fetchedAt] < ttl;
    if (pick) {
        if (!now || !answer.fetchedAt || (!answer.pickMissedAt && [now timeIntervalSinceDate:answer.fetchedAt] < ttl)) return;
    } else if ((!answer.lineSource || [selection.firstObject containsObject:answer.lineSource]) &&
        (!answer.cachePolicy || [answer.cachePolicy isEqual:SGLyricsCachePolicy]) &&
        [answer.selection isEqual:selection] && (!now || fresh)) return;
    sg_waiting[track] = [NSMutableArray arrayWithObject:interest];
    SGLyricsQuery *query = [SGLyricsQuery new];
    query.trackID = track;
    reserveWalk(track, query, selection, answer);
    whenNamed(track, 0, sg_waiting[track]);
}

void SGLyricsCheckOfflineFreshness(NSString *track, SGLyricsResult *answer, NSDate *now) {
    checkFreshness(track, answer, now, SGLyricsPlaybackInterest(track));
}

void SGLyricsImprove(NSString *track, SGLyricsResult *answer, SGLyricsInterest *interest) {
    if (!SGLyricsMayStart(interest) || SGLyricsRemotePathBlocked() || SGLyricsResolveAnswer(track, NULL, NULL) != answer) return;
    SGLyricsWalk *active = sg_walks[track];
    if (active && !active.settled && !(active.offline && active.finished)) {
        BOOL found = NO;
        for (SGLyricsInterest *existing in active.waiting)
            if (existing == interest || (interest.owner && existing.owner == interest.owner)) { found = YES; break; }
        if (!found) [active.waiting addObject:interest];
    }
    if (answer.offlineCopy && SGFlag(SGKeyLyricsOffline, YES)) checkFreshness(track, answer, NSDate.date, interest);
    if (!interest.upNext && answer == sg_kept[track] && (!active || active.settled))
        SGLyricsFillWords(track, answer, active);
    if (!answer.offlineCopy && !answer.provisional && answer.selection && answer.fetchedAt &&
        (!active || (active.settled && !active.pending)) && !answer.karaokeLines.firstObject.fileOwned && !answer.picked &&
        !SGLyricsPinnedID(track) && !SGLyricsChosenSource(track) &&
        [NSDate.date timeIntervalSinceDate:answer.fetchedAt] >=
            (answer.wordTimed ? SGLyricsWordRefreshSeconds : SGLyricsRefreshSeconds)) {
        sg_waiting[track] = [NSMutableArray arrayWithObject:interest];
        SGLyricsQuery *query = SGLyricsQuery.new;
        query.trackID = track;
        reserveWalk(track, query, SGLyricsSelection(), nil);
        whenNamed(track, 0, sg_waiting[track]);
    }
    if (!interest.advance && answer == sg_kept[track] && answer.provisional && !answer.resumed && !sg_walks[track] && !sg_waiting[track]) {
        answer.resumed = YES;
        sg_waiting[track] = [NSMutableArray arrayWithObject:interest];
        whenNamed(track, 0, sg_waiting[track]);
    }
}

static void resumeDeferredWalk(SGLyricsWalk *walk) {
    if (!walk.deferred || !pruneWalk(walk) || onlyUpNext(walk.waiting) || deferWalk(walk, YES)) return;
    walk.deferred = NO;
    if (walk.finished) recoverLater(walk);
    else {
        if (!walk.budgetTimer && !walk.budgetReached) armWalkBudget(walk);
        scheduleWalk(walk);
    }
}

static void admitLyrics(SGLyricsInterest *interest, BOOL disk) {
    NSString *trackID = interest.track;
    SGLyricsSourcesSetUp();
    if (!trackID.length || !SGLyricsMayStart(interest)) {
        id kept = SGLyricsResolveAnswer(trackID, NULL, NULL);
        settle(@[interest], kept == NSNull.null ? nil : kept, !kept || !trackID.length);
        return;
    }
    if (disk && interest.completion && [trackID isEqual:sg_settlingTrack] &&
        !SGLyricsPinnedID(trackID) && !SGLyricsChosenSource(trackID) && !SGImportedLRCLinkedTo(trackID)) {
        if (!sg_settlingPages) sg_settlingPages = NSMutableArray.array;
        [sg_settlingPages addObject:interest];
        return;
    }
    SGLyricsWalk *walk = sg_walks[trackID];
    if (walk && !walk.settled && (!(walk.offline && walk.finished) || walk.publishing) && ![walk.waiting containsObject:interest])
        [walk.waiting addObject:interest];
    resumeDeferredWalk(walk);
    if (interest.retired) return;
    if (walk.previewing && !walk.answered && !walk.finished && !walk.budgetReached) return;
    id kept = SGLyricsResolveAnswer(trackID, NULL, NULL);
    if (disk && walk.renamed && (walk.publishing || (!walk.finished && !walk.budgetReached))) return;
    if (kept || (walk.budgetReached && walk.answered && SGLyricsCurrentWalk(walk))) {
        settle(@[interest], kept == NSNull.null ? nil : kept, NO);
        if ([kept isKindOfClass:SGLyricsResult.class])
            SGKaraokeReconcile(trackID, SGLyricsInterestCurrent(interest) ? interest : SGKaraokeAssignedInterest(trackID));
        return;
    }
    NSMutableArray *waiting = sg_waiting[trackID];
    if (walk.finished && !walk.answered && !walk.offline && !walk.settled) {
        // A post-walk sync is the only pending answer. Join it rather than starting a second read.
        sg_waiting[trackID] = walk.waiting;
        return;
    }
    if (!waiting && disk && !walk && SGKaraokeSourceRetryPaused(trackID)) {
        settle(@[interest], nil, YES);
        return;
    }
    BOOL reading = SGKaraokeReadingOffline(trackID);
    if (waiting) {
        if (![waiting containsObject:interest]) [waiting addObject:interest];
        if (!reading) return;
    } else waiting = sg_waiting[trackID] = [NSMutableArray arrayWithObject:interest];
    if ((disk || reading) && SGKaraokeReadBeforeWalk(trackID, ^{
        if (sg_waiting[trackID] != waiting) return;
        id current = SGLyricsResolveAnswer(trackID, NULL, NULL);
        if (current) {
            settle(takeWaiters(trackID), current == NSNull.null ? nil : current, NO);
        } else whenNamed(trackID, 0, waiting);
    })) return;
    whenNamed(trackID, 0, waiting);
}

void SGLyricsRequestOwned(SGLyricsInterest *interest, BOOL disk, void (^done)(SGLyricsResult *, BOOL)) {
    interest.completion = done;
    dispatch_async(dispatch_get_main_queue(), ^{ admitLyrics(interest, disk); });
}

void SGLyricsFetchWithStatus(NSString *trackID, void (^done)(SGLyricsResult *result, BOOL retired)) {
    SGLyricsRequestOwned(SGLyricsNewInterest(trackID, nil, nil), NO, ^(SGLyricsResult *answer, BOOL retired) {
        NSArray *display = nil;
        if (answer && SGLyricsResolveAnswer(trackID, &display, NULL) == answer && display && display != answer.karaokeLines) {
            answer = SGLyricsSnapshot(answer);
            answer.karaokeLines = display;
        }
        done(answer, retired);
    });
}

void SGLyricsFetch(NSString *trackID, void (^done)(SGLyricsResult *result)) {
    SGLyricsFetchWithStatus(trackID, ^(SGLyricsResult *answer, BOOL retired) { done(answer); });
}

void SGLyricsFetchForSpotify(NSString *trackID, void (^done)(SGLyricsResult *result)) {
    SGLyricsRequestOwned(SGLyricsNewInterest(trackID, nil, nil), YES, ^(SGLyricsResult *answer, BOOL retired) { done(answer); });
}

BOOL SGLyricsPlaybackRequestsActive(void) {
    for (NSString *track in sg_waiting)
        if (!sg_walks[track].deferred || !onlyUpNext(sg_waiting[track])) return YES;
    for (NSString *track in sg_walks) if (sg_walks[track].inFlight.count) return YES;
    return NO;
}

BOOL SGLyricsFetching(NSString *trackID) {
    if (!trackID.length) return NO;
    if (sg_waiting[trackID]) return YES;
    SGLyricsWalk *walk = sg_walks[trackID];
    return walk && (!walk.finished || walk.inFlight.count || walk.recoveryInFlight || walk.retryScheduled);
}

BOOL SGLyricsLoadFailed(NSString *trackID) {
    SGLyricsSourcesSetUp();
    if (!trackID.length || SGKaraokeInstalledLines(trackID).count) return NO;
    SGLyricsResult *kept = [sg_kept[trackID] isKindOfClass:SGLyricsResult.class] ? sg_kept[trackID] : nil;
    return !kept.karaokeLines.count && !kept.texts.count && !kept.instrumental &&
        ([sg_failed containsObject:trackID] || [sg_spotifyFailed containsObject:trackID]);
}

static void noteLoadFailure(NSString *trackID, BOOL failed, NSMutableSet *source) {
    if (!trackID.length) return;
    BOOL previous = [sg_failed containsObject:trackID] || [sg_spotifyFailed containsObject:trackID];
    if (failed) {
        if (source.count >= kMissingTracks && ![source containsObject:trackID])
            [source removeObject:source.anyObject];
        [source addObject:trackID];
    } else [source removeObject:trackID];
    BOOL changed = previous != ([sg_failed containsObject:trackID] || [sg_spotifyFailed containsObject:trackID]);
    if (changed) [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:trackID];
}

void SGLyricsNoteLoadFailure(NSString *trackID, BOOL failed) {
    SGLyricsSourcesSetUp();
    noteLoadFailure(trackID, failed, sg_failed);
}

void SGLyricsNoteSpotifyLoadFailure(NSString *trackID, BOOL failed) {
    SGLyricsSourcesSetUp();
    noteLoadFailure(trackID, failed, sg_spotifyFailed);
}

void SGLyricsRetry(NSString *trackID) {
    if (!trackID.length) return;
    if (SGKaraokeInstalledLines(trackID).count) return;
    if ([SGLyricsKeptAnswer(trackID) isKindOfClass:SGLyricsResult.class]) {
        SGKaraokeAskAgain(trackID);
        return;
    }
    SGLyricsReload(trackID);
}

static void resumeTrack(NSString *track) {
    if (!track) return;
    resumeDeferredWalk(sg_walks[track]);
    if (sg_waiting[track]) whenNamed(track, 0, sg_waiting[track]);
}

static void retireUnowned(NSString *trackID) {
    SGLyricsWalk *walk = sg_walks[trackID];
    SGKaraokeCancelOfflineRead(trackID, YES);
    if (walk && !walk.offline && ownsWalk(walk) && !walk.settled && walk.merged.synced &&
        walk.merged.texts.count && walk.merged.karaokeLines.count) {
        SGLyricsResult *answer = playbackAnswer(walk, walk.merged);
        answer.provisional = YES;
        NSMutableDictionary *replies = [NSMutableDictionary dictionary];
        for (NSString *key in walk.sequence) {
            if ([walk.started containsObject:key] && ![walk.inFlight containsObject:key] &&
                ![walk.failures containsObject:key]) {
                SGLyricsResult *kept = walk.answers[key] ?: walk.doubtfulReplies[key];
                if (kept) replies[key] = kept;
                else if ([walk.confirmedMisses containsObject:key]) replies[key] = NSNull.null;
            }
        }
        answer.prefetchReplies = replies;
        keepWalkAnswer(trackID, answer);
        @synchronized (sg_missing) { [sg_missing removeObjectForKey:trackID]; }
    }
    SGLyricsRetire(trackID);
    takeWaiters(trackID);
}

static void reconcileInterests(BOOL resume) {
    pruneInterests(sg_settlingPages);
    NSMutableSet *tracks = [NSMutableSet setWithArray:sg_waiting.allKeys ?: @[]];
    for (SGLyricsWalk *walk in sg_walks.allValues)
        if (!walk.settled) [tracks addObject:walk.query.trackID];
    for (NSString *track in tracks) {
        NSMutableArray *owners = sg_waiting[track] ?: sg_walks[track].waiting;
        SGLyricsInterest *owner = pruneInterests(owners);
        if (owners != (sg_waiting[track] ?: sg_walks[track].waiting)) continue;
        if (!owner) retireUnowned(track);
        else if (resume) resumeTrack(track);
    }
    SGKaraokePruneRequests();
}

void SGLyricsOwnersChanged(void) { reconcileInterests(NO); }
void SGLyricsResumeDeferred(void) { reconcileInterests(YES); }

void SGLyricsCancelPrefetch(NSString *trackID) {
    if (!trackID.length) return;
    dispatch_block_t cancel = ^{
        SGLyricsWalk *walk = sg_walks[trackID];
        NSMutableArray *owners = sg_waiting[trackID] ?: walk.waiting;
        if (!owners.count) return;
        for (SGLyricsInterest *interest in owners) if (interest.advance) interest.retired = YES;
        if (!pruneInterests(owners) && !walk.settled) retireUnowned(trackID);
    };
    if (NSThread.isMainThread) cancel();
    else dispatch_async(dispatch_get_main_queue(), cancel);
}

BOOL SGLyricsMayHave(NSString *trackID) {
    SGLyricsSourcesSetUp();
    @synchronized (sg_missing) {
        id miss = sg_missing[trackID];
        if ([miss isKindOfClass:NSDictionary.class] && [NSDate.date timeIntervalSinceDate:miss[@"at"]] >= SGLyricsMemoSeconds)
            [sg_missing removeObjectForKey:trackID];
        return !sg_missing[trackID];
    }
}

void SGLyricsPrefetchReportedTrack(SGLyricsInterest *interest) {
    if (!interest) return;
    interest.advance = YES;
    admitLyrics(interest, YES);
}

NSString *const SGLyricsOwnRequestKey = @"spotifyglass.ownRequest";

// The cards under the player load together, and the list is shown without any card still loading
// once this many milliseconds have passed (NowPlaying_ScrollImpl's scrollCardsAsyncLoadingTimeoutMs,
// 2 s unless the server says otherwise, 1 s at the least). The lyrics card is one of them and waits
// for the color-lyrics reply, which with a source of the mod's on comes after the chain has answered;
// so the wait is set to the most the flag allows.
id SGLyricsForcedFlag(NSString *key) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGLyricsEnabled(); });
    if (!on) return nil;
    if ([key isEqualToString:@"ios-nowplaying-scroll-impl.scroll_cards_async_loading_timeout_ms"]) return @5000;
    return nil;
}

// After an override; no row shows the timeout, so nothing is locked.
__attribute__((constructor)) static void registerForcer(void) {
    SGRegisterFlagForcer(NO, ^id(NSString *key) { return SGLyricsForcedFlag(key); }, nil);
}

#pragma mark - a source picked for a track (LyricsPick.m)

// The picked answer stands in for the walk's, so a later request for the track, Spotify's own page's included,
// gets the same lines. A source that times words but has no page text gets the page lines made from its own.
void SGLyricsKeepChosen(NSString *trackID, SGLyricsResult *result) {
    SGLyricsSourcesSetUp();
    SGLyricsRetire(trackID);
    result = SGLyricsPickedSnapshot(result);
    result.sourceChoice = SGLyricsChosenSource(trackID);
    result.askedAs = SGLyricsAskedNames(SGLyricsQueryFor(trackID));
    SGLyricsNoteCredit(result);
    keepWalkAnswer(trackID, result);
    @synchronized (sg_missing) { [sg_missing removeObjectForKey:trackID]; }
    NSArray *waiting = [takeWaiters(trackID) copy];
    settle(waiting, result, NO);
}

id SGLyricsKeptAnswer(NSString *trackID) {
    SGLyricsSourcesSetUp();
    if (sg_kept[trackID] == NSNull.null && SGLyricsMayHave(trackID))
        SGLyricsCacheRemove(sg_kept, &sg_keptOrder, trackID);
    return SGLyricsCacheGet(sg_kept, &sg_keptOrder, trackID);
}

void SGLyricsRestoreKept(NSString *trackID, id kept) {
    SGLyricsSourcesSetUp();
    SGLyricsRetire(trackID);
    // Automatic changes the order, even when a saved answer can be shown immediately.
    // Retire the promoted-source walk, preserving its consumers for a fresh configured-order walk.
    NSMutableArray *waiting = takePendingRecipients(trackID);
    // Preserve the old consumers before the keeper retires the picked sheet and its disk entry.
    SGKaraokeForgetLyrics(trackID);
    if ([kept isKindOfClass:SGLyricsResult.class]) {
        kept = SGLyricsSnapshot(kept);
        // Automatic is an explicit restoration here; the picked file has just been deleted.
        [(SGLyricsResult *)kept setDestination:nil];
        [(SGLyricsResult *)kept setWalkLease:nil];
        [(SGLyricsResult *)kept setOfflineCopy:NO];
    }
    if (kept) keepWalkAnswer(trackID, kept);
    else SGLyricsCacheRemove(sg_kept, &sg_keptOrder, trackID);
    @synchronized (sg_missing) {
        if (kept == NSNull.null) sg_missing[trackID] = @{@"at":NSDate.date};
        else [sg_missing removeObjectForKey:trackID];
    }
    BOOL provisional = [kept isKindOfClass:SGLyricsResult.class] && [kept provisional];
    if (waiting || (provisional && SGLyricsMayStartRequest())) {
        SGLyricsInterest *owner = SGKaraokeAssignedInterest(trackID);
        if (!waiting && !owner) { pruneMissing(trackID); return; }
        if (!waiting) waiting = [NSMutableArray arrayWithObject:owner];
        sg_waiting[trackID] = waiting;
        whenNamed(trackID, 0, waiting);
    }
    pruneMissing(trackID);
}
