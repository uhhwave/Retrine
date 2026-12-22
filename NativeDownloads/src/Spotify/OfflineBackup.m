#import "OfflineBackup.h"
#import "TrackDownload.h"
#import "SpotifyTransport.h"
#import "TrackJournal.h"
#import "WireProto.h"
#import "Deadline.h"
#import <objc/runtime.h>

// Offline access, Spotify's switch for Offline Backup: 1 on, 0 off, -1 not reported yet.
static NSInteger lastAccess = -1;

// Pixie 1.5's Offline Backup page: the switch's state, its changes, the backup's track count and the switch itself.
NSString *const SAPOfflineAccessDidChangeNotification = @"SAPOfflineAccessDidChangeNotification";
static NSInteger lastCount = -1;
static NSUInteger countGeneration;
// The last state seen, saved as state + 1 so that a missing value reads as unknown (as Pixie 1.5 does): until
// Spotify's stream answers, a few seconds into a launch, the last launch's state is shown, not "did not answer".
static NSString *const savedAccessKey = @"PixieOfflineAccess";
NSInteger SAPOfflineAccessLastState(void) { return lastAccess; }
NSInteger SAPOfflineBackupLastCount(void) { return lastCount; }
static void invalidateCount(void) {
    lastCount = -1;
    ++countGeneration;
}
static void noteAccess(NSInteger state) {
    if (state < 0 || state == lastAccess) return;
    invalidateCount();
    lastAccess = state;
    [NSUserDefaults.standardUserDefaults setInteger:state + 1 forKey:savedAccessKey];
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SAPOfflineAccessDidChangeNotification object:nil];
    });
}
static NSData *joined(NSArray<NSData *> *parts) {
    NSMutableData *data = [NSMutableData data];
    for (NSData *part in parts) [data appendData:part];
    return data;
}
// GetTracksRequest { query { sort_by = ADD_TIME_DESC, range { length } }, policy { track, add_time, artist } }.
NSData *SAPOfflineBackupTracksRequest(NSUInteger length) {
    NSData *query = joined(@[SAPProtoInteger(2, 14), SAPProtoBytes(3, SAPProtoInteger(2, length))]);
    NSData *track = joined(@[SAPProtoInteger(2, 1), SAPProtoInteger(3, 1), SAPProtoInteger(4, 1)]);
    NSData *policy = joined(@[SAPProtoBytes(1, track), SAPProtoInteger(3, 1), SAPProtoBytes(14, SAPProtoInteger(2, 1))]);
    return joined(@[SAPProtoBytes(1, query), SAPProtoBytes(2, policy)]);
}
static BOOL acceptedStatus(NSArray *fields) {
    if (!fields) return NO;
    NSData *status = SAPProtoData(fields, 1);
    NSArray *parts = status ? SAPProtoFields(status) : @[];
    if (!parts) return NO;
    uint64_t code = SAPProtoNumber(parts, 1, 0);
    return code == 0 || (code >= 200 && code < 300);
}
// A one-item page cannot supply a total when the optional unfiltered_length is absent.
NSInteger SAPOfflineBackupTrackCount(NSData *reply) {
    NSArray *fields = SAPProtoFields(reply);
    if (!acceptedStatus(fields)) return -1;
    NSArray *data = SAPProtoFields(SAPProtoData(fields, 2));
    if (SAPProtoNumber(data, 7, 0)) return -1;
    uint64_t total = SAPProtoNumber(data, 2, UINT64_MAX);
    return total <= UINT32_MAX ? (NSInteger)total : -1;
}
void SAPOfflineBackupRefreshCount(void (^completion)(NSInteger)) {
    invalidateCount();
    NSUInteger generation = countGeneration;
    SAPCallReadOnlyService(SAPOfflineBackupService, @"GetTracks", SAPOfflineBackupTracksRequest(1), ^(NSData *reply, NSString *error) {
        BOOL current = generation == countGeneration;
        if (current && !error) lastCount = SAPOfflineBackupTrackCount(reply);
        if (completion) completion(current ? lastCount : -1);
    });
}
// SetOfflinePlaybackAllowedRequest { allowed = 1 } → SetOfflinePlaybackAllowedResponse { success = 1 }. Some builds
// answer with an empty acknowledgement and report the result only through the status stream: wait for it briefly.
void SAPOfflineAccessSet(BOOL enabled, void (^completion)(BOOL, NSString *)) {
    NSInteger previous = lastAccess;
    SAPCallOfflineCommandOnce(@"SetOfflinePlaybackAllowed", SAPProtoInteger(1, enabled ? 1 : 0), ^(NSData *reply, NSString *error) {
        BOOL accepted = SAPProtoNumber(SAPProtoFields(reply), 1, 0) != 0;
        if (accepted || error) {
            if (accepted) noteAccess(enabled);
            SAP_JOURNAL_ACTION(@"offline_access_set", @{@"enabled": @(enabled), @"accepted": @(accepted), @"error": error ?: @""});
            if (completion) completion(accepted, accepted ? nil : error);
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSInteger expected = enabled ? 1 : 0;
            BOOL confirmed = lastAccess == expected && previous != expected;
            SAP_JOURNAL_ACTION(@"offline_access_set", @{@"enabled": @(enabled), @"accepted": @(confirmed), @"error": @""});
            if (completion) completion(confirmed, nil);
        });
    });
}

// Spotify 9.2.4 and later show the Offline Backup row in Your Library only after the core's playable cache was told it
// was added there, as the "+" on the backup page does; that state moved into the core from an app setting Pixie never
// set, so the row is missing. While Offline access is on, Pixie adds it once per Spotify version: it counts as done once
// the core accepts, and a refusal waits for the next launch. Within a version the row is the user's: removing it is not
// undone. The command saves the row to the account, so it shows on the user's other devices too.
static NSString *const libraryAddedKey = @"PixieOfflineBackupAddedToLibrary";
static NSString *const hiddenKey = @"PixieHideOfflineBackup";
static BOOL updatingLibrary;
static BOOL attempted;

BOOL SAPOfflineBackupHidden(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:hiddenKey];
}

// SetAddedToYourLibraryResponse { status { code = 1 } }: 200, or no code, is success.
BOOL SAPOfflineBackupLibraryAccepted(NSData *reply) {
    return acceptedStatus(SAPProtoFields(reply));
}
BOOL SAPOfflineBackupLibraryInCore(NSString *version) {
    return [version isKindOfClass:NSString.class] && version.length && [version compare:@"9.2.4" options:NSNumericSearch] != NSOrderedAscending;
}
static void refreshEntryPoints(void);

static void updateLibrary(BOOL added, void (^completion)(BOOL)) {
    NSString *version = NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"];
    if (!SAPOfflineBackupLibraryInCore(version)) { completion(YES); return; }
    updatingLibrary = YES;
    SAPSetOfflineBackupInLibraryOnce(added, ^(NSData *reply, NSString *error) {
        updatingLibrary = NO;
        BOOL accepted = !error && SAPOfflineBackupLibraryAccepted(reply);
        if (accepted && added) [NSUserDefaults.standardUserDefaults setObject:version forKey:libraryAddedKey];
        SAP_JOURNAL_ACTION(@"offline_backup_library", @{@"added": @(added), @"accepted": @(accepted), @"spotify_version": version, @"error": error ?: @""});
        completion(accepted);
    });
}
void SAPSetOfflineBackupHidden(BOOL hidden, void (^completion)(BOOL)) {
    if (updatingLibrary) { completion(NO); return; }
    if (hidden == SAPOfflineBackupHidden()) { completion(YES); return; }
    updateLibrary(!hidden, ^(BOOL accepted) {
        if (accepted) {
            [NSUserDefaults.standardUserDefaults setBool:hidden forKey:hiddenKey];
            refreshEntryPoints();
        }
        completion(accepted);
    });
}
static void addToLibrary(void) {
    NSString *version = NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"];
    if (lastAccess != 1 || attempted || updatingLibrary || SAPOfflineBackupHidden() ||
        !SAPOfflineBackupLibraryInCore(version) || [[NSUserDefaults.standardUserDefaults stringForKey:libraryAddedKey] isEqual:version]) return;
    attempted = YES;
    updateLibrary(YES, ^(BOOL accepted) {});
}

// OfflinePlaybackStatus { 2: allowed }. Spotify answers at once and again whenever the switch changes. A stream that
// ends or fails is opened again after a pause.
enum { initialRetrySeconds=10, maximumRetrySeconds=300 };
static NSUInteger retrySeconds=initialRetrySeconds, accessEpoch;
static dispatch_block_t cancelAccess;
static dispatch_source_t accessRetry;
#ifdef SAP_TESTING
dispatch_source_t (^SAPBackupRetryForTesting)(double,dispatch_block_t);
#endif
static void observeAccess(void) {
    if (cancelAccess || accessRetry) return;
    NSUInteger epoch=++accessEpoch;
    dispatch_block_t cancel=SAPSubscribeReadOnlyService(SAPOfflineService, @"SubscribeOfflinePlaybackStatus", NSData.data, ^(NSData *status, NSString *error) {
        if(epoch!=accessEpoch)return;
        NSArray *fields = status ? SAPProtoFields(status) : nil;
        if (fields) { retrySeconds=initialRetrySeconds; noteAccess(SAPProtoNumber(fields, 2, 0) != 0); addToLibrary(); return; }
        if (!error) return;
        cancelAccess=nil;
        NSUInteger retryEpoch=++accessEpoch;
        dispatch_block_t retry=^{
            if(retryEpoch!=accessEpoch)return;
            accessRetry=nil;observeAccess();
        };
#ifdef SAP_TESTING
        if(SAPBackupRetryForTesting)accessRetry=SAPBackupRetryForTesting(retrySeconds,retry);
        else
#endif
        accessRetry=SAPScheduleDeadline(dispatch_get_main_queue(),retrySeconds,retry);
        retrySeconds=MIN(retrySeconds*2,maximumRetrySeconds);
    });
    if(epoch==accessEpoch)cancelAccess=cancel;
}

@protocol SAPBackupProvider
- (BOOL)isAvailable;
- (BOOL)isAvailableAndWithEnoughContent;
@end
@protocol SAPBackupObserver <NSObject>
- (void)playableCacheAvailabilityDidChange:(BOOL)available;
- (void)playableCacheAvailabilityAndEnoughContentDidChange:(BOOL)available;
@end

// Home caches its promo until notified; the offline error page observes the content-qualified signal.
static NSMapTable *entryObservers;
static void refreshEntryPoints(void) {
    NSArray *snapshot;
    @synchronized (entryObservers) { snapshot = entryObservers.keyEnumerator.allObjects; }
    for (id<SAPBackupObserver> observer in snapshot) {
        id<SAPBackupProvider> provider;
        @synchronized (entryObservers) { provider = [entryObservers objectForKey:observer]; }
        if (!provider) continue;
        if ([observer respondsToSelector:@selector(playableCacheAvailabilityDidChange:)])
            [observer playableCacheAvailabilityDidChange:provider.isAvailable];
        if ([observer respondsToSelector:@selector(playableCacheAvailabilityAndEnoughContentDidChange:)])
            [observer playableCacheAvailabilityAndEnoughContentDidChange:provider.isAvailableAndWithEnoughContent];
    }
}
static void hookAvailability(Class cls, SEL sel, BOOL allowWithAccess) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != 2) return;
    char type[8];
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'B' && type[0] != 'c') return;
    BOOL (*original)(id, SEL) = (void *)method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^BOOL(id self) {
        return !SAPOfflineBackupHidden() && (original(self, sel) || (allowWithAccess && lastAccess == 1));
    }));
}
static void hookObservation(Class cls, SEL sel, BOOL adding) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != 3) return;
    char type[8];
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'v') return;
    method_getArgumentType(method, 2, type, sizeof(type));
    if (type[0] != '@') return;
    void (*original)(id, SEL, id) = (void *)method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^(id self, id observer) {
        @synchronized (entryObservers) {
            if (adding) [entryObservers setObject:self forKey:observer];
            else [entryObservers removeObjectForKey:observer];
        }
        original(self, sel, observer);
    }));
}
static BOOL hookEntry(void) {
    Class cls = NSClassFromString(@"_TtC25Offline_PlayableCacheImpl47PlayableCacheAvailabilityProviderImplementation");
    if (!cls) return NO;
    entryObservers = NSMapTable.weakToWeakObjectsMapTable;
    hookAvailability(cls, @selector(isAvailable), YES);
    hookAvailability(cls, @selector(isAvailableAndWithEnoughContent), NO);
    hookObservation(cls, NSSelectorFromString(@"addObserver:"), YES);
    hookObservation(cls, NSSelectorFromString(@"removeObserver:"), NO);
    return YES;
}

void SAPInstallOfflineBackup(void) {
    if (!SAPOfflineBackupPatched()) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Until the stream answers, the state from the last launch decides the page and the entry points.
        NSInteger saved = [NSUserDefaults.standardUserDefaults integerForKey:savedAccessKey];
        if (saved > 0) lastAccess = saved - 1;
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter addObserverForName:@"UIApplicationWillEnterForegroundNotification"
                object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){
                retrySeconds=initialRetrySeconds;
                if(accessRetry){++accessEpoch;dispatch_source_cancel(accessRetry);accessRetry=nil;}
                observeAccess();
            }];
            observeAccess();
        });
        // The Swift classes register during launch: retry for half a minute.
        __block NSUInteger tries = 0;
        __block void (^hook)(void);
        hook = ^{ if (!hookEntry() && ++tries < 30) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)NSEC_PER_SEC), dispatch_get_main_queue(), hook); };
        hook();
    });
}
