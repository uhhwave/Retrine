#import "OtherDevices.h"
#import "ListeningStats.h"
#import "SGOtherPlays.h"
#import "Core/SGPrefs.h"
#import "Core/SGDataRoot.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"
#import "Shared/Account/SGAccountScope.h"

NSNotificationName const SGOtherPlaysChanged = @"Retrine.OtherPlaysChanged";
static NSString *const kAsked = @"spotifyglass.stats.others.asked";
static const NSTimeInterval kAskIntervalSeconds = 3600;
static const NSUInteger kMetadataBatch = 48;
static NSUInteger revision, epoch;

static void changed(void) {
    revision++;
    [NSNotificationCenter.defaultCenter postNotificationName:SGOtherPlaysChanged object:nil];
}

static void useStore(void (^work)(SGOtherPlays *)) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("Retrine.OtherPlays", DISPATCH_QUEUE_SERIAL);
        [NSNotificationCenter.defaultCenter addObserverForName:SGAccountDidChange object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) { epoch++; changed(); }];
    });
    dispatch_async(queue, ^{
        static SGOtherPlays *store;
        if (!store) {
            NSURL *file = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"OtherDevices.plist"];
            if (file) store = [[SGOtherPlays alloc] initWithURL:file];
        }
        work(store);
    });
}

NSUInteger SGOtherRevision(void) {
    return SGHidden(SGKeyOtherPlays) ? revision + 1 : 0;
}

void SGOtherDeviceLeft(int64_t now) {
    useStore(^(SGOtherPlays *store) { [store leftAt:now]; });
}

void SGOtherDeviceRecording(BOOL recording, int64_t now) {
    epoch++;
    useStore(^(SGOtherPlays *store) { [store recording:recording at:now]; });
}

void SGOtherDeviceErase(int64_t now) {
    epoch++;
    revision++;
    useStore(^(SGOtherPlays *store) { [store eraseAt:now]; });
}

void SGListeningRead(void (^done)(NSArray<SGPlay *> *)) {
    SGPlayLog *log = SGListeningLog();
    if (!log) { done(nil); return; }
    [log loadWithCompletion:^{
        NSArray *local = log.loadError ? nil : log.plays;
        SGAccountScope *account = SGHidden(SGKeyOtherPlays) ? SGAccountScope.current : nil;
        if (!account || !local) { done(local); return; }
        NSUInteger version = log.playsGeneration;
        useStore(^(SGOtherPlays *store) {
            NSArray *plays = SGStatsSnapshot(local, [store playsBeside:local account:account.key]);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (log.loadError) done(nil);
                else if (version != log.playsGeneration || account != SGAccountScope.current || !SGHidden(SGKeyOtherPlays)) done(log.plays);
                else done(plays);
            });
        });
    }];
}

static BOOL active(SGAccountScope *account, NSUInteger version) {
    return version == epoch && account == SGAccountScope.current && SGEnabled(SGKeyListeningStats) && SGHidden(SGKeyOtherPlays);
}

static void nameSongs(NSArray<NSString *> *uris, NSUInteger start, SGAccountScope *account, NSUInteger version) {
    if (start >= uris.count || !active(account, version)) return;
    NSArray *batch = [uris subarrayWithRange:NSMakeRange(start, MIN(kMetadataBatch, uris.count - start))];
    SGSpotifyDJMetadata(SGSpotifyExtensionRequest(batch, @[@(SGSpotifyTrackV4)]), ^(NSData *data, NSInteger status, NSError *error) {
        SGRecentSongs *songs = status == 200 && !error ? SGSongNamesIn(data, batch) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!active(account, version) || !songs) return;
            useStore(^(SGOtherPlays *store) {
                BOOL added = [store name:songs account:account.key];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (added && active(account, version)) changed();
                    nameSongs(uris, start + batch.count, account, version);
                });
            });
        });
    });
}

void SGListeningAskOthers(void) {
    NSUInteger version = epoch;
    SGAccountScope *account = SGAccountScope.current;
    if (!account || !active(account, version)) return;
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSMutableDictionary *asked = [[prefs dictionaryForKey:kAsked] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSTimeInterval previous = [asked[account.key] doubleValue];
    if (now >= previous && now - previous < kAskIntervalSeconds) return;
    asked[account.key] = @(now);
    [prefs setObject:asked forKey:kAsked];
    SGSpotifyRecentPlays(^(NSData *data, NSInteger status, NSError *error) {
        SGRecentTimes *items = status == 200 && !error ? SGListedPlaysIn(data, (int64_t)now) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!active(account, version)) return;
            if (!status) {
                [asked removeObjectForKey:account.key];
                [prefs setObject:asked forKey:kAsked];
            }
            if (!items.count) return;
            useStore(^(SGOtherPlays *store) {
                BOOL added = [store take:items account:account.key];
                NSArray *missing = [store unnamed:account.key];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (added && active(account, version)) changed();
                    nameSongs(missing, 0, account, version);
                });
            });
        });
    });
}
