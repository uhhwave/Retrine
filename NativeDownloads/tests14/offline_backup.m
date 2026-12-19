#import "OfflineBackup.h"
#import "SpotifyTransport.h"
#import "TrackJournal.h"
#include <assert.h>

NSString *const SAPOfflineService = @"spotify.offline_esperanto.proto.Offline";
NSString *const SAPOfflineBackupService = @"spotify.offline_playable_cache_esperanto.proto.OfflinePlayableCache";
BOOL SAPOfflineBackupPatched(void) { return YES; }
bool SAPDiagnosticsEnabled(void) { return false; }
void SAPJournalNoteAction(NSString *name, NSDictionary *facts) {}
void SAPCallOfflineCommandOnce(NSString *method, NSData *payload, void (^done)(NSData *, NSString *)) { abort(); }
void SAPAddOfflineBackupToLibraryOnce(void (^done)(NSData *, NSString *)) { abort(); }
dispatch_block_t SAPSubscribeReadOnlyService(NSString *service, NSString *method, NSData *payload,
                                            void (^reply)(NSData *, NSString *)) { return ^{}; }
static void (^respond)(NSData *, NSString *);
void SAPCallReadOnlyService(NSString *service, NSString *method, NSData *payload, void (^done)(NSData *, NSString *)) {
    assert([service isEqual:SAPOfflineBackupService] && [method isEqual:@"GetTracks"]);
    respond = done;
}

@interface _TtC25Offline_PlayableCacheImpl47PlayableCacheAvailabilityProviderImplementation : NSObject
@end
@implementation _TtC25Offline_PlayableCacheImpl47PlayableCacheAvailabilityProviderImplementation
- (BOOL)isAvailable { return NO; }
- (BOOL)isAvailableAndWithEnoughContent { return NO; }
@end
@interface _TtC25Offline_PlayableCacheImpl42PlayableCacheCurationHandlerImplementation : NSObject
@property(nonatomic) BOOL isCurated;
@end
@implementation _TtC25Offline_PlayableCacheImpl42PlayableCacheCurationHandlerImplementation
@end

static void checkEntry(void) {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"PixieOfflineAccess": @2}];
    SAPInstallOfflineBackup();
    dispatch_async(dispatch_get_main_queue(), ^{
        id provider = [_TtC25Offline_PlayableCacheImpl47PlayableCacheAvailabilityProviderImplementation new];
        assert([provider isAvailable] && ![provider isAvailableAndWithEnoughContent]);
        id handler = [_TtC25Offline_PlayableCacheImpl42PlayableCacheCurationHandlerImplementation new];
        [handler setIsCurated:YES];
        assert([handler isCurated]);
        [handler setIsCurated:NO];
        assert(![handler isCurated]);
        exit(0);
    });
    dispatch_main();
}

#define BYTES(...) [NSData dataWithBytes:(uint8_t[]){__VA_ARGS__} length:sizeof((uint8_t[]){__VA_ARGS__})]
int main(void) { @autoreleasepool {
    NSData *twelve = BYTES(0x0a,3,8,0xc8,1, 0x12,4,0x0a,0,0x10,12);
    assert(SAPOfflineBackupTrackCount(twelve) == 12);
    assert(SAPOfflineBackupTrackCount(BYTES(0x12,2,0x10,0)) == 0);
    assert(SAPOfflineBackupTrackCount(BYTES(0x12,2,0x0a,0)) == -1);
    assert(SAPOfflineBackupTrackCount(BYTES(0x12,4,0x10,12,0x38,1)) == -1);
    assert(SAPOfflineBackupTrackCount(BYTES(0x0a,3,8,0x93,3,0x12,2,0x10,12)) == -1);
    SAPOfflineBackupRefreshCount(nil);
    void (^older)(NSData *, NSString *) = respond;
    SAPOfflineBackupRefreshCount(nil);
    respond(BYTES(0x12,2,0x10,2),nil);
    older(twelve,nil);
    assert(SAPOfflineBackupLastCount() == 2);
    SAPOfflineBackupRefreshCount(nil);
    respond(nil,@"unavailable");
    assert(SAPOfflineBackupLastCount() == -1);
    checkEntry();
} }
