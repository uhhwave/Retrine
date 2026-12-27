#import "PixieLyricsQueue.h"
#import "LyricsStore.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/LyricsSources/LyricsWordMatch.h"
#import "Shared/LocalFiles/LocalLyrics.h"
#import "Core/SGDataRoot.h"
#import "Core/SGOptionalWork.h"
#import "Core/SGPrefs.h"
#import "Core/SGLocalize.h"
#import "Core/SGLog.h"
#import "Shared/Pixie/OfflineLyricsStore.h"
#import <dlfcn.h>

NSNotificationName const SGPixieLyricsProgress = @"spotifyglass.lyrics.pixie.progress";
static const NSTimeInterval day = 86400;
static void (*observe)(BOOL);
static dispatch_block_t (*scan)(void (^)(NSArray *, NSString *));
static dispatch_block_t (*metadata)(NSString *, void (^)(NSDictionary *));

BOOL SGPixieLyricsAvailable(void) {
    if (!observe) observe = dlsym(RTLD_DEFAULT,"SAPNativeDownloadCompletionSetActive");
    if (!scan) scan = dlsym(RTLD_DEFAULT,"SAPFetchDownloadedTrackURIs");
    if (!metadata) metadata = dlsym(RTLD_DEFAULT,"SAPFetchDownloadedTrackMetadata");
    return observe && scan && metadata;
}

static NSString *trackID(id uri) {
    if (![uri isKindOfClass:NSString.class] || ![uri hasPrefix:@"spotify:track:"]) return nil;
    NSString *key = [uri substringFromIndex:14];
    return SGLyricsIsSpotifyTrackID(key) ? key : nil;
}
static NSSet *eventTrackIDs(NSNotification *note) {
    NSSet *prepared = note.userInfo[@"trackIDs"];
    if (prepared) return prepared;
    NSMutableSet *ids = NSMutableSet.set;
    for (id uri in note.userInfo[@"tracks"] ?: note.object) {
        NSString *t = trackID(uri);
        if (t) [ids addObject:t];
    }
    return ids;
}
static NSString *downloadSource(void) {
    if (SGLyricsEnabled()) for (NSString *key in SGLyricsOrder())
        if (![key isEqual:SGImportedLRCKey]) return key;
    return nil;
}
static BOOL enabled(void) {
    return SGFlag(SGKeyPixieLyrics,NO) && SGFlag(SGKeyLyricsOffline,YES) && downloadSource() != nil;
}

// Main-queue state. Persist only immutable values: the utility writer owns its snapshot.
// Presence is rebuilt from the actual payload directory, membership from a verified scan.
// A persisted member is never permission to request that song after a relaunch.
static NSMutableSet<NSString *> *members, *verified, *suppressed, *present, *capacity;
static NSMutableSet<NSString *> *projected, *refresh;
static int64_t projectedBytes;
static BOOL statisticsLoading, statisticsAgain, statisticsFailed, catalogKnown, sizeChanged, refreshAfterRead;
static NSUInteger completed, saved, failed, notFound;
static NSUInteger scanCompleted, scanTotal;
static NSMutableDictionary<NSString *,NSDictionary *> *marks;
static NSMutableDictionary<NSString *,NSNumber *> *providerUntil;
static NSMutableOrderedSet<NSString *> *pending;
static NSMutableSet<NSString *> *sleeping;
static NSTimeInterval earliestRetry = DBL_MAX;
static NSMutableDictionary<NSString *,NSNumber *> *scanEvents;
static BOOL loaded, loading, active, storageFailed, scanFailed, dirty;
static BOOL takingDeletionSnapshot, rescanAfterDelete;
static NSArray *options;
static NSString *working;
static SGLyricsLease *lease;
static SGLyricsRequestContext *request;
static dispatch_block_t cancelMetadata, cancelScan, wake;
static NSUInteger scanEpoch, jobEpoch;
static NSTimeInterval wakeAt;
typedef NS_ENUM(NSUInteger, PixieWait) { Ready, AutomaticDeferred, WaitingForNetwork, WaitingForPlayback };
static PixieWait waitReason;
static BOOL requestedBatch;
static unsigned long long writableBytes = ULLONG_MAX;
static NSMutableArray<dispatch_block_t> *afterLoad;

static NSURL *ledgerURL(void) {
    NSURL *dir = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"PixieLyrics" isDirectory:YES];
    return [dir URLByAppendingPathComponent:@"queue.plist"];
}
static dispatch_queue_t io(void) {
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("app.retrine.pixie-lyrics",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0)); });
    return q;
}
static void notify(void) {
    static BOOL scheduled;
    if (scheduled) return;
    scheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        scheduled = NO;
        [NSNotificationCenter.defaultCenter postNotificationName:SGPixieLyricsProgress object:nil];
        [NSNotificationCenter.defaultCenter postNotificationName:@"EeveeOfflineLyricsSettingsChanged" object:nil];
    });
}
static void persist(void) {
    notify();
    if (dirty || !loaded || storageFailed) return;
    dirty = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        dirty = NO;
        NSDictionary *state = @{@"version":@1, @"members":members.allObjects, @"suppressed":suppressed.allObjects,
            @"marks":marks.copy, @"providerUntil":providerUntil.copy, @"options":options ?: @[],
            @"writableBytes":@(writableBytes), @"capacity":capacity.allObjects, @"refresh":refresh.allObjects,
            @"refreshAfterRead":@(refreshAfterRead)};
        dispatch_async(io(), ^{
            NSURL *url = ledgerURL(), *dir = url.URLByDeletingLastPathComponent;
            NSError *error = nil;
            if (!url || ![NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:&error] ||
                ![dir setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:&error] || ![state writeToURL:url error:&error]) {
                dispatch_async(dispatch_get_main_queue(), ^{ storageFailed = YES; SGPixieLyricsSettingsChanged(); notify(); });
            }
        });
    });
}
static NSMutableSet *idSet(id list) {
    NSMutableSet *set = NSMutableSet.set;
    if ([list isKindOfClass:NSArray.class]) for (id item in list) if (SGLyricsIsSpotifyTrackID(item)) [set addObject:item];
    return set;
}
static BOOL validState(NSDictionary *s) {
    if (![s[@"version"] isEqual:@1] || ![s[@"members"] isKindOfClass:NSArray.class] ||
        ![s[@"suppressed"] isKindOfClass:NSArray.class] || ![s[@"marks"] isKindOfClass:NSDictionary.class] ||
        ![s[@"providerUntil"] isKindOfClass:NSDictionary.class] || ![s[@"options"] isKindOfClass:NSArray.class]) return NO;
    for (id track in s[@"marks"]) {
        NSDictionary *row = s[@"marks"][track];
        if (!SGLyricsIsSpotifyTrackID(track) || ![row isKindOfClass:NSDictionary.class]) return NO;
        for (id key in row) if (![row[key] isKindOfClass:NSNumber.class]) return NO;
    }
    for (id key in s[@"providerUntil"]) if (![s[@"providerUntil"][key] isKindOfClass:NSNumber.class]) return NO;
    return YES;
}
static void load(void (^then)(void)) {
    if (loaded) { then(); return; }
    if (!afterLoad) afterLoad = NSMutableArray.array;
    [afterLoad addObject:[then copy]];
    if (loading) return;
    loading = YES;
    dispatch_async(io(), ^{
        NSURL *url = ledgerURL();
        NSError *error = nil;
        NSDictionary *state = url ? [NSDictionary dictionaryWithContentsOfURL:url error:&error] : nil;
        BOOL missing = [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError;
        BOOL bad = !url || (!state && !missing) || (state && !validState(state));
        NSDictionary *s = bad ? nil : state;
        NSMutableSet *restoredMembers = idSet(s[@"members"]), *restoredSuppressed = idSet(s[@"suppressed"]);
        NSMutableSet *restoredCapacity = idSet(s[@"capacity"]);
        NSMutableSet *restoredRefresh = idSet(s[@"refresh"]);
        NSMutableDictionary *restoredMarks = [s[@"marks"] mutableCopy] ?: NSMutableDictionary.dictionary;
        NSMutableDictionary *restoredDeadlines = [s[@"providerUntil"] mutableCopy] ?: NSMutableDictionary.dictionary;
        NSArray *restoredOptions = s[@"options"];
        unsigned long long restoredBytes = [s[@"writableBytes"] isKindOfClass:NSNumber.class] ? [s[@"writableBytes"] unsignedLongLongValue] : ULLONG_MAX;
        dispatch_async(dispatch_get_main_queue(), ^{
            storageFailed = bad;
            members = restoredMembers; suppressed = restoredSuppressed; capacity = restoredCapacity;
            refresh = restoredRefresh;
            refreshAfterRead = [s[@"refreshAfterRead"] isEqual:@YES];
            marks = restoredMarks; providerUntil = restoredDeadlines; options = restoredOptions;
            verified = NSMutableSet.set; present = NSMutableSet.set;
            writableBytes = restoredBytes;
            pending = NSMutableOrderedSet.orderedSet;
            sleeping = NSMutableSet.set;
            loaded = YES; loading = NO;
            NSArray *waiting = afterLoad.copy; afterLoad = nil;
            for (dispatch_block_t block in waiting) block();
        });
    });
}

static NSArray *lookupOptions(void) {
    NSMutableArray *result = NSMutableArray.array;
    for (NSString *key in SGLyricsOrder()) [result addObject:@[key,@(SGLyricsSourceTypes(key))]];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    for (NSString *key in @[SGKeyLyricsAskMode, SGKeyLyricsPreferWordTiming, SGKeyLyricsJoinPair, SGKeyLyricsTranslationLanguage,
            @"spotifyglass.lyrics.pixie.spicyRevision", @"spotifyglass.lyrics.pixie.deezerRevision"])
        [result addObject:[d objectForKey:key] ?: @""];
    return result;
}
static void retireJob(void) {
    ++jobEpoch;
    if (working && [verified containsObject:working]) [pending addObject:working];
    working = nil; [lease invalidate]; lease = nil;
    [request cancelRequests]; request = nil;
    if (cancelMetadata) cancelMetadata();
    cancelMetadata = nil;
}
static void stopScan(void) {
    ++scanEpoch;
    if (cancelScan) cancelScan();
    cancelScan = nil; scanEvents = nil;
    waitReason = Ready;
    requestedBatch = NO;
    takingDeletionSnapshot = rescanAfterDelete = NO;
}
static void pump(void);
static void schedule(NSTimeInterval delay) {
    if (!active) return;
    NSTimeInterval at = NSDate.date.timeIntervalSince1970 + delay;
    if (wake && wakeAt <= at) return;
    if (wake) dispatch_block_cancel(wake);
    wakeAt = at;
    wake = dispatch_block_create(0, ^{ wake = nil; pump(); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(MIN(delay,day)*NSEC_PER_SEC)),dispatch_get_main_queue(),wake);
}
static void statistics(void) {
    if (!SGPixieLyricsPatched()) return;
    if (statisticsLoading) { statisticsAgain = YES; return; }
    statisticsLoading = YES;
    sizeChanged = NO;
    [SGOfflineLyricsStore statistics:^(NSArray *ids, int64_t bytes) {
        dispatch_async(dispatch_get_main_queue(), ^{
            statisticsLoading = NO;
            statisticsFailed = !ids;
            if (ids) {
                projected = [NSMutableSet setWithArray:ids];
                if (refreshAfterRead) {
                    [suppressed minusSet:projected];
                    [refresh unionSet:projected];
                    refreshAfterRead = NO;
                    persist();
                }
                projectedBytes = bytes;
                notify(); if (pending.count) schedule(0);
            } else {
                SGLog(@"offline lyrics: what is saved could not be read");
            }
            if (statisticsAgain) { statisticsAgain = NO; statistics(); }
        });
    }];
}
static void removeProjection(NSArray *ids, void (^done)(NSString *)) {
    if (!SGPixieLyricsPatched()) { if (done) done(nil); return; }
    [SGOfflineLyricsStore remove:ids done:^(NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) SGLog(@"offline lyrics: removal failed");
            statistics();
            if (done) done(error);
        });
    }];
}
static void removeTracks(NSSet *ids, BOOL all) {
    if (!ids.count && !all) return;
    if ([ids containsObject:working ?: @""]) retireJob();
    [verified minusSet:ids]; [members minusSet:ids]; [suppressed minusSet:ids];
    [present minusSet:ids]; [capacity minusSet:ids];
    [refresh minusSet:ids]; [sleeping minusSet:ids]; [projected minusSet:ids];
    NSArray *tracks = ids.allObjects;
    [pending removeObjectsInArray:tracks]; [marks removeObjectsForKeys:tracks];
    SGLyricsStoreRemoveAutomatic(tracks);
    removeProjection(all ? nil : tracks,nil);
}
static void budget(unsigned long long room) {
    if (room > writableBytes) {
        [pending addObjectsFromArray:verified.allObjects];
        [capacity removeAllObjects];
    }
    writableBytes = room;
}
static void refreshStore(NSString *track) {
    if (!active) return;
    static BOOL reading, again;
    if (reading) { again = YES; return; }
    reading = YES;
    NSSet *checked = track ? ([verified containsObject:track] ? [NSSet setWithObject:track] : NSSet.set) : verified.copy;
    NSUInteger epoch = scanEpoch;
    SGLyricsStoreInventory(checked.allObjects, ^(NSSet *files,unsigned long long room) {
        reading = NO;
        if (files && active && scanEpoch == epoch) {
            budget(room);
            NSMutableSet *lost = checked.mutableCopy;
            [lost intersectSet:present]; [lost minusSet:files];
            [pending addObjectsFromArray:lost.allObjects];
            [present minusSet:checked];
            for (NSString *found in files) if ([verified containsObject:found]) [present addObject:found];
            if (!room && working) retireJob();
            persist(); schedule(0);
        }
        if (again) { again = NO; refreshStore(nil); }
    });
}
static void failScan(void) {
    // Only completion events during the failed scan independently prove eligibility.
    [verified intersectSet:[NSSet setWithArray:scanEvents.allKeys]];
    [pending intersectSet:verified];
    [sleeping intersectSet:verified];
    if (!sleeping.count) earliestRetry = DBL_MAX;
    if (working && ![verified containsObject:working]) retireJob();
    stopScan();
    scanFailed = YES;
    notify(); schedule(0);
}
static void reconcile(BOOL deletionSnapshot, BOOL requested) {
    if (!deletionSnapshot && takingDeletionSnapshot) { rescanAfterDelete = YES; return; }
    stopScan();
    takingDeletionSnapshot = deletionSnapshot;
    NSUInteger epoch = scanEpoch;
    scanEvents = NSMutableDictionary.dictionary;
    scanCompleted = scanTotal = 0;
    scanFailed = NO;
    catalogKnown = NO;
    completed = saved = failed = notFound = 0;
    statistics();
    notify();
    cancelScan = scan(^(NSArray *uris, NSString *error) {
        if (epoch != scanEpoch) return;
        cancelScan = nil;
        if (!uris || error) { failScan(); return; }
        dispatch_async(io(), ^{
        NSMutableSet *live = NSMutableSet.set;
        for (NSString *uri in uris) { NSString *t = trackID(uri); if (t) [live addObject:t]; }
        SGLyricsStoreInventory(live.allObjects, ^(NSSet *onDisk,unsigned long long room) {
            if (epoch != scanEpoch) return;
            // Events between the native read and the asynchronous file inventory win.
            for (NSString *t in scanEvents) {
                if ([scanEvents[t] boolValue]) [live addObject:t]; else [live removeObject:t];
            }
            if (deletionSnapshot) {
                for (NSString *t in live) if (![scanEvents[t] boolValue]) [suppressed addObject:t];
                takingDeletionSnapshot = NO;
                persist();
            }
            if (!onDisk) { failScan(); return; }
            budget(room);
            // State 3 is eligibility, not history: an omitted track may be waiting or expired.
            if (working && ![live containsObject:working]) retireJob();
            [members unionSet:live]; [verified setSet:live];
            NSMutableSet *recent = present.mutableCopy;
            [recent intersectSet:[NSSet setWithArray:scanEvents.allKeys]];
            [present setSet:onDisk]; [present unionSet:recent]; [present intersectSet:live];
            [pending addObjectsFromArray:live.allObjects];
            if (working) [pending removeObject:working];
            requestedBatch = requested;
            scanEvents = nil; catalogKnown = YES; persist(); schedule(0);
            if (rescanAfterDelete && active) reconcile(NO,NO);
        });
        });
    });
}
// Negative: definitive miss; positive: retry date; a separate Boolean records a consumed 429 retry.
static void mark(NSString *t, NSString *key, NSNumber *value) {
    NSMutableDictionary *m = [marks[t] mutableCopy] ?: NSMutableDictionary.dictionary;
    m[key] = value; marks[t] = m.copy;
}
static BOOL deferTrack(NSString *t, NSArray *order, NSTimeInterval now);
static void finishJob(void) {
    completed++;
    [pending removeObject:working];
    if (!deferTrack(working,SGLyricsOrder(),NSDate.date.timeIntervalSince1970)) [pending addObject:working];
    if (!pending.count) requestedBatch = NO;
    working = nil; request = nil; cancelMetadata = nil; lease = nil; persist(); schedule(0.25);
}
static BOOL canWork(void) {
    if (!enabled() || SGFlag(SGKeyPixieLyricsPaused,NO) ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    // Only automatic batches are advance work. An explicit download still yields to playback.
    PixieWait reason = SGLyricsRemotePathBlocked() ? WaitingForNetwork :
        !requestedBatch && !SGOptionalWorkMayRun(NO) ? AutomaticDeferred :
        SGLyricsPlaybackRequestsActive() ? WaitingForPlayback : Ready;
    if (waitReason != reason) { waitReason = reason; notify(); }
    return reason == Ready;
}

static void writeFailed(NSString *t, SGBulkWrite outcome) {
    failed++;
    if (outcome == SGBulkCapacity) [capacity addObject:t];
    else mark(t,@"write",@(NSDate.date.timeIntervalSince1970 + day));
    finishJob();
}
static void project(NSString *t, NSUInteger epoch, SGLyricsResult *sheet) {
    BOOL refreshing = [refresh containsObject:t];
    NSArray *starts, *texts;
    SGLyricsPageLines(SGLyricsSelectWords(sheet.karaokeLines, NO),&starts,&texts);
    [SGOfflineLyricsStore save:t texts:texts starts:starts synced:SGKaraokeLinesTiming(sheet.karaokeLines)!=SGKaraokeTimingNone
                      provider:sheet.provider ?: @"Retrine" done:^(NSString *error, SGProjectionRollback rollback) {
        dispatch_async(dispatch_get_main_queue(), ^{
            void (^undo)(SGBulkWrite) = ^(SGBulkWrite outcome) {
                rollback(^(NSString *failure) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (failure) SGLog(@"offline lyrics: restoring prior projection failed");
                        statistics();
                        if (epoch == jobEpoch) writeFailed(t,outcome);
                    });
                });
            };
            if (epoch != jobEpoch) {
                if (refreshing && !error) undo(SGBulkFailed);
                else statistics();
                return;
            }
            if (error) {
                SGLog(@"offline lyrics: save failed");
                writeFailed(t,SGBulkFailed);
                return;
            }
            [projected addObject:t]; sizeChanged = YES;
            if (!refreshing) { saved++; finishJob(); return; }
            // Only a committed projection can supersede a player's automatic copy.
            SGLyricsStoreSaveAutomatic(t,sheet,lease,YES,^(SGBulkWrite outcome) {
                if (outcome != SGBulkWritten && outcome != SGBulkAlreadyPresent) { undo(outcome); return; }
                if (epoch != jobEpoch) return;
                [present addObject:t]; [refresh removeObject:t]; saved++; finishJob();
            });
        });
    }];
}

static void askNext(NSString *t, NSUInteger epoch, SGLyricsQuery *query, BOOL namedResponse, NSArray *order,
                    NSUInteger index, SGLyricsResult *best, BOOL filling) {
    if (epoch != jobEpoch) return;
    if (!canWork()) { retireJob(); return; }
    if (filling && (!SGEnabled(SGKeyLyricsFillWords) || !SGLyricsStarred(best.karaokeLines, nil))) index = order.count;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    for (; index < order.count; index++) {
        NSString *key = order[index];
        if ([key isEqual:SGImportedLRCKey]) continue;
        NSTimeInterval date = [marks[t][key] doubleValue], gate = [providerUntil[key] doubleValue];
        if (date < 0 || date > now || gate > now) continue;
        if (SGLyricsProviderFor(key).needsName && !(query.title.length && query.artist.length)) {
            mark(t,key,namedResponse ? @(-1) : @(now + day)); continue;
        }
        NSUInteger next = index + 1;
        request = SGLyricsAskBatch(SGLyricsBatchPixie,key,query,^(SGBulkReply reply, SGLyricsResult *result, NSTimeInterval retryAt) {
            // Even an in-memory provider answer is delivered on the next turn so cancellation is installed first.
            dispatch_async(dispatch_get_main_queue(), ^{
                if (epoch != jobEpoch) return;
                if (!enabled()) { SGPixieLyricsSettingsChanged(); return; }
                if (reply == SGBulkTemporary && SGLyricsRemotePathBlocked()) { retireJob(); schedule(0); return; }
                NSTimeInterval at = NSDate.date.timeIntervalSince1970;
                NSString *retryKey = [@"429:" stringByAppendingString:key];
                SGLyricsResult *winner = best;
                if (retryAt > at) providerUntil[key] = @(MAX(retryAt,[providerUntil[key] doubleValue]));
                if (reply == SGBulkFound && filling) {
                    SGLyricsMatchWords(best.karaokeLines, result.karaokeLines, nil, nil, ^(NSArray *filled, NSArray *page) {
                        if (epoch != jobEpoch) return;
                        if (SGEnabled(SGKeyLyricsFillWords)) best.karaokeLines = filled;
                        askNext(t,epoch,query,namedResponse,order,next,best,YES);
                    });
                    return;
                } else if (reply == SGBulkFound) {
                    if (!winner || SGKaraokeLinesTiming(result.karaokeLines) < SGKaraokeLinesTiming(winner.karaokeLines)) winner = result;
                } else if (reply == SGBulkMiss || reply == SGBulkFiltered) mark(t,key,reply == SGBulkMiss ? @(-1) : @(-2));
                else if (reply == SGBulkCredentialRejected) providerUntil[key] = @(at + day);
                else if (reply == SGBulkRateLimited) {
                    providerUntil[key] = @(retryAt);
                    BOOL second = [marks[t][retryKey] boolValue];
                    mark(t,key,@(second ? MAX(at + day,retryAt) : retryAt));
                    mark(t,retryKey,@(!second));
                } else mark(t,key,@(at + day));
                BOOL preferWords = SGInt(SGKeyLyricsAskMode,1) != 0 || SGFlag(SGKeyLyricsPreferWordTiming,NO);
                BOOL enough = winner && (winner.wordTimed || (!preferWords && winner.synced) || [key isEqual:SGLyricsChosenSource(t)]);
                if (!filling && enough && next < order.count && [refresh containsObject:t] && [present containsObject:t] &&
                    SGEnabled(SGKeyLyricsFillWords) && SGLyricsStarred(winner.karaokeLines, nil)) {
                    // A foreground record cannot be replaced, and the projection always uses source words.
                    SGLyricsStoreMayRefreshAutomatic(t, ^(BOOL automatic) {
                        askNext(t,epoch,query,namedResponse,order,automatic ? next : order.count,winner,YES);
                    });
                    return;
                }
                askNext(t,epoch,query,namedResponse,order,next,winner,filling || enough);
            });
        });
        return;
    }
    if (!best) {
        BOOL definitive = YES;
        for (NSString *key in order) {
            if (![key isEqual:SGImportedLRCKey] && [marks[t][key] doubleValue] >= 0) { definitive = NO; break; }
        }
        if (definitive) notFound++;
        else failed++;
        finishJob();
        return;
    }
    best.askedAs = SGLyricsAskedNames(query);
    best.selection = SGLyricsSelection();
    best.fetchedAt = NSDate.date;
    if ([refresh containsObject:t] && SGPixieLyricsPatched()) { project(t,epoch,best); return; }
    SGLyricsStoreSaveAutomatic(t,best,lease,NO,^(SGBulkWrite outcome) {
        if (epoch != jobEpoch) return;
        if (outcome == SGBulkWritten || outcome == SGBulkAlreadyPresent) {
            [present addObject:t];
            if (SGPixieLyricsPatched()) {
                project(t,epoch,best);
                return;
            }
            saved++;
        } else { writeFailed(t,outcome); return; }
        finishJob();
    });
}
// Earliest eligible provider for a track. Zero is immediately runnable. DBL_MAX means
// the user or a library change is required; don't fetch metadata just to discover that.
static BOOL needsProjection(NSString *t) {
    return projected && (![projected containsObject:t] || [refresh containsObject:t]);
}
static NSTimeInterval dueFor(NSString *t, NSArray *order) {
    if (!writableBytes || ([present containsObject:t] && !needsProjection(t)) || [suppressed containsObject:t] || [capacity containsObject:t] ||
        SGLyricsPinnedID(t) || SGImportedLRCLinkedTo(t)) return DBL_MAX;
    NSTimeInterval first = DBL_MAX;
    for (NSString *key in order) {
        if ([key isEqual:SGImportedLRCKey]) continue;
        NSTimeInterval track = [marks[t][key] doubleValue];
        if (track < 0) continue;
        first = MIN(first,MAX(track,[providerUntil[key] doubleValue]));
    }
    return MAX(first,[marks[t][@"write"] doubleValue]);
}
static BOOL deferTrack(NSString *t, NSArray *order, NSTimeInterval now) {
    NSTimeInterval due = dueFor(t,order);
    if (due <= now) return NO;
    if (due < DBL_MAX) { earliestRetry = MIN(earliestRetry,due); [sleeping addObject:t]; }
    return YES;
}
static void pump(void) {
    if (!active || takingDeletionSnapshot || statisticsLoading || working || storageFailed || !enabled()) return;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSArray *keys = SGLyricsOrder();
    // Restore deferred jobs when their persisted deadlines expire, without a per-track timer.
    if (earliestRetry <= now) {
        [pending addObjectsFromArray:sleeping.allObjects];
        [sleeping removeAllObjects]; earliestRetry = DBL_MAX;
    }
    for (NSUInteger examined=0; pending.count && examined<32; ++examined) {
        NSString *t = pending.firstObject; [pending removeObjectAtIndex:0];
        if (![verified containsObject:t]) continue;
        if (deferTrack(t,keys,now)) continue;
        if (!canWork()) { [pending insertObject:t atIndex:0]; return; }
        working = t; NSUInteger epoch = ++jobEpoch; lease = SGLyricsLease.new;
        SGLyricsStoreInventory(@[t],^(NSSet *files,unsigned long long room) {
            if (epoch != jobEpoch) return;
            if (!files) { mark(t,@"write",@(now+day)); finishJob(); return; }
            budget(room);
            if ([files containsObject:t]) {
                [present addObject:t];
                if (!needsProjection(t)) { finishJob(); return; }
            }
            if (!room) { finishJob(); return; }
            NSMutableArray *order = SGLyricsOrder().mutableCopy;
            NSString *chosen = SGLyricsChosenSource(t);
            if (chosen && [order containsObject:chosen]) { [order removeObject:chosen]; [order insertObject:chosen atIndex:0]; }
            NSString *uri = [@"spotify:track:" stringByAppendingString:t];
            cancelMetadata = metadata(uri,^(NSDictionary *row) {
                if (epoch != jobEpoch) return;
                cancelMetadata = nil;
                if (!row && SGLyricsRemotePathBlocked()) { retireJob(); schedule(0); return; }
                if (!row) { mark(t,@"write",@(NSDate.date.timeIntervalSince1970+day)); finishJob(); return; }
                if ([row[@"removed"] boolValue]) { removeTracks([NSSet setWithObject:t],NO); persist(); schedule(0); return; }
                if ([files containsObject:t] && ![refresh containsObject:t]) {
                    SGLyricsStoreLoad(t,^(NSArray *lines,NSString *credit,SGLyricsResult *origin) {
                        if (epoch != jobEpoch) return;
                        if (!lines.count) { mark(t,@"write",@(NSDate.date.timeIntervalSince1970+day)); finishJob(); return; }
                        origin.karaokeLines = lines;
                        project(t,epoch,origin);
                    });
                    return;
                }
                SGLyricsQuery *q = SGLyricsQuery.new; q.trackID = t;
                BOOL valid = [row[@"uri"] isEqual:uri] && ![row[@"unavailable"] boolValue];
                if (valid) { q.title = row[@"name"]; q.artist = row[@"artist_name"]; q.album = row[@"album_name"]; q.seconds = [row[@"duration_ms"] integerValue]/1000; }
                askNext(t,epoch,q,valid,order,0,nil,NO);
            });
        });
        return;
    }
    if (pending.count) schedule(0);
    else {
        if (!scanEvents) requestedBatch = NO;
        waitReason = Ready;
        if (earliestRetry != DBL_MAX) schedule(MAX(0,earliestRetry-now));
        if (sizeChanged) statistics();
        notify();
    }
}

static void update(void) {
    NSArray *selected = lookupOptions();
    if (enabled() && ![selected isEqual:options]) {
        retireJob(); [marks removeAllObjects]; [providerUntil removeAllObjects]; [pending addObjectsFromArray:verified.allObjects];
        if (SGPixieLyricsPatched()) {
            refreshAfterRead = YES;
            if (active && !catalogKnown && !scanEvents) reconcile(NO,NO);
            else if (active && !statisticsFailed) statistics();
        }
        options = selected; persist();
    }
    BOOL want = enabled() && !storageFailed;
    if (!want || SGFlag(SGKeyPixieLyricsPaused,NO)) { waitReason = Ready; requestedBatch = NO; }
    if (active != want) {
        active = want; observe(active); retireJob(); [verified removeAllObjects]; [pending removeAllObjects]; [present removeAllObjects];
        catalogKnown = NO;
        if (active) reconcile(NO,NO); else if (!takingDeletionSnapshot) stopScan();
    } else if (SGFlag(SGKeyPixieLyricsPaused,NO)) retireJob();
    schedule(0); notify();
}
void SGPixieLyricsSettingsChanged(void) {
    if (!SGPixieLyricsAvailable() || (!loaded && !loading && !enabled())) return;
    load(^{ update(); });
}
void SGPixieLyricsDownloadMissing(void) {
    if (!active) return;
    retireJob(); [marks removeAllObjects]; [capacity removeAllObjects];
    if (!takingDeletionSnapshot) [suppressed removeAllObjects];
    // Keep server-provided deadlines even on an explicit retry.
    persist(); reconcile(NO,YES);
}
static void deleteSaved(void (^done)(unsigned long long,NSString *)) {
    BOOL companion = SGPixieLyricsAvailable();
    load(^{
        retireJob(); stopScan(); [marks removeAllObjects]; [providerUntil removeAllObjects]; [pending removeAllObjects];
        [present removeAllObjects]; [capacity removeAllObjects]; [suppressed unionSet:members];
        refreshAfterRead = NO;
        [sleeping removeAllObjects]; [refresh removeAllObjects]; [projected removeAllObjects];
        projectedBytes = 0;
        storageFailed = NO;
        persist();
        dispatch_group_t group = dispatch_group_create();
        __block unsigned long long remaining;
        __block NSString *failure;
        SGLyricsDeleteSavedState();
        dispatch_group_enter(group);
        SGLyricsStoreDeleteAll(^(unsigned long long bytes){ remaining = bytes; dispatch_group_leave(group); });
        dispatch_group_enter(group);
        removeProjection(nil,^(NSString *error){ failure = error; dispatch_group_leave(group); });
        dispatch_group_notify(group,dispatch_get_main_queue(),^{ if (done) done(remaining,failure); });
        if (companion) reconcile(YES,NO);
    });
}
void SGPixieLyricsDeleteSaved(void (^done)(unsigned long long)) {
    deleteSaved(^(unsigned long long bytes,NSString *error){ if (done) done(bytes); });
}
NSDictionary *SGPixieLyricsCounts(void) {
    NSUInteger deferred = 0, missing = 0;
    for (NSString *t in verified) if (![(projected ?: present) containsObject:t]) {
        missing++;
        if (!writableBytes || marks[t].count || [suppressed containsObject:t] || [capacity containsObject:t]) deferred++;
    }
    return @{@"saved":@((projected ?: present).count),@"missing":@(missing),
        @"deferred":@(deferred),@"capacity":@(!writableBytes ? missing : capacity.count),@"failed":@(storageFailed || scanFailed)};
}

@interface SGPixieLyricsBridge : NSObject
@end
@implementation SGPixieLyricsBridge
+ (NSDictionary *)settingsSnapshot {
    NSDictionary *counts = SGPixieLyricsCounts();
    NSString *key = downloadSource();
    BOOL paused = SGFlag(SGKeyPixieLyricsPaused,NO);
    BOOL on = SGFlag(SGKeyPixieLyrics,NO) && SGFlag(SGKeyLyricsOffline,YES);
    NSString *reason = !SGPixieLyricsAvailable() ? SGL(@"settings.pixie.lyrics.unpatched", @"This Spotify version cannot show saved lyrics offline yet")
        : !key ? SGL(@"settings.pixie.lyrics.no_source", @"Turn on an online lyrics source in Retrine's Lyrics settings first")
        : paused ? SGL(@"settings.karaoke.model.status.paused", @"Paused")
        : [counts[@"failed"] boolValue] ? SGL(@"settings.pixie.lyrics.scan_failed", @"Could not verify downloaded songs") : nil;
    NSUInteger left = pending.count + (working != nil);
    NSString *waitTitle = waitReason == WaitingForNetwork ? SGL(@"settings.karaoke.model.status.waitingfornetwork", @"Waiting for the network") :
        waitReason == WaitingForPlayback ? SGL(@"settings.pixie.ui.waiting", @"Waiting") :
        waitReason == AutomaticDeferred ? SGL(@"settings.pixie.lyrics.auto_wait", @"Automatic downloads paused") : nil;
    return @{@"enabled":@(on), @"available":@(SGPixieLyricsAvailable() && key && !paused),
        @"unavailable_reason":reason ?: @"", @"source":key ? SGLyricsProviderFor(key).name ?: key : @"—",
        @"tracks":counts[@"saved"], @"bytes":@(projectedBytes), @"statistics_loading":@(statisticsLoading),
        @"library_known":@(catalogKnown && !statisticsFailed && !reason), @"library_total":@(verified.count), @"library_missing":counts[@"missing"],
        @"all_saved":@(catalogKnown && !statisticsFailed && !reason && ![counts[@"missing"] boolValue]), @"scan_active":@(scanEvents != nil && !takingDeletionSnapshot),
        @"scan_completed":@(scanCompleted), @"scan_total":@(scanTotal),
        @"batch":@{@"active":@(active && !paused && left > 0), @"kind":[refresh intersectsSet:verified] ? @"refresh" : @"download",
                   @"waiting":waitTitle ?: @"", @"can_start":@(scanFailed || waitReason == AutomaticDeferred),
                   @"total":@(completed + left), @"completed":@(completed), @"saved":@(saved),
                   @"failed":@(failed), @"not_found":@(notFound)}};
}
+ (void)refreshStatistics { statistics(); SGPixieLyricsSettingsChanged(); }
+ (void)setDownloadsEnabled:(BOOL)on {
    if (on) SGSetEnabled(SGKeyLyricsOffline,YES);
    SGSetEnabled(SGKeyPixieLyrics,on);
    SGPixieLyricsSettingsChanged();
}
+ (void)downloadMissing { SGPixieLyricsDownloadMissing(); }
+ (void)cancelDownloads {
    if (takingDeletionSnapshot) return;
    stopScan(); retireJob();
    refreshAfterRead = NO;
    [suppressed unionSet:members];
    [refresh removeAllObjects]; [pending removeAllObjects]; [sleeping removeAllObjects];
    persist();
}
+ (void)deleteSavedLyricsWithCompletion:(void (^)(NSString *))done {
    deleteSaved(^(unsigned long long bytes,NSString *error){ done(error); });
}
@end

static void downloaded(NSString *uri) {
    NSString *t = trackID(uri);
    if (!active || !t) return;
    scanEvents[t] = @YES;
    [members addObject:t]; [verified addObject:t]; [pending addObject:t]; persist(); schedule(0);
}
__attribute__((constructor)) static void install(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:@"SAPOfflineLyricsScanProgress" object:nil queue:nil usingBlock:^(NSNotification *n) {
            if (!cancelScan) return;
            scanCompleted = [n.userInfo[@"completed"] unsignedIntegerValue];
            scanTotal = [n.userInfo[@"total"] unsignedIntegerValue];
            notify();
        }];
        [nc addObserverForName:SGLyricsPlaybackRequestsDidIdleNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            if (waitReason == WaitingForPlayback) schedule(0);
        }];
        [nc addObserverForName:SGLyricsStoreChanged object:nil queue:nil usingBlock:^(NSNotification *n) { refreshStore(n.object); }];
        [nc addObserverForName:SGLyricsRenamedNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            NSString *track = n.object;
            if (!active || ![projected containsObject:track] || ![verified containsObject:track]) return;
            if ([working isEqual:track]) retireJob();
            [marks removeObjectForKey:track];
            [refresh removeObject:track];
            [projected removeObject:track];
            [pending addObject:track];
            persist();
            schedule(0);
        }];
        for (NSString *name in @[SGOptionalWorkPathChanged, NSProcessInfoPowerStateDidChangeNotification,
            NSProcessInfoThermalStateDidChangeNotification, UIApplicationDidBecomeActiveNotification, UIApplicationDidEnterBackgroundNotification]) {
            [nc addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!active) return;
                    if (working && !canWork()) retireJob();
                    schedule(0);
                });
            }];
        }
        [nc addObserverForName:@"SAPOfflineTrackDownloaded" object:nil queue:nil usingBlock:^(NSNotification *n) {
            dispatch_async(dispatch_get_main_queue(),^{ downloaded(n.object); });
        }];
        [nc addObserverForName:@"SAPOfflineLyricsRequested" object:nil queue:nil usingBlock:^(NSNotification *n) {
            catalogKnown = NO;
            if (enabled()) load(^{
                [members unionSet:eventTrackIDs(n)];
                persist();
            });
            notify();
        }];
        for (NSString *event in @[@"SAPOfflineTracksRemoved",@"SAPOfflineLyricsRemoved"])
        [nc addObserverForName:event object:nil queue:nil usingBlock:^(NSNotification *n) {
            dispatch_async(dispatch_get_main_queue(),^{
                load(^{
                BOOL all = [n.userInfo[@"all"] boolValue];
                NSSet *ids = all ? [members setByAddingObjectsFromSet:eventTrackIDs(n)] : eventTrackIDs(n);
                if (all) { stopScan(); catalogKnown = NO; }
                if (scanEvents) for (NSString *t in ids) scanEvents[t] = @NO;
                removeTracks(ids,all); persist(); schedule(0);
                });
            });
        }];
        [nc addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            dispatch_async(dispatch_get_main_queue(), ^{ SGPrefsChanged(); SGPixieLyricsSettingsChanged(); });
        }];
        for (NSString *name in @[SGLyricsPinDidChangeNotification,SGLyricsSourceChosenNotification,SGLyricsDidReloadNotification]) {
            [nc addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) {
                if ([working isEqual:n.object]) { retireJob(); schedule(0); }
            }];
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(), ^{ SGPixieLyricsSettingsChanged(); });
    });
}
