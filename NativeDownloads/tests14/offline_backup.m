#import "OfflineBackup.h"
#import "SpotifyTransport.h"
#import "TrackJournal.h"
#include <assert.h>

NSString *const SAPOfflineService = @"spotify.offline_esperanto.proto.Offline";
#define BYTES(...) [NSData dataWithBytes:(uint8_t[]){__VA_ARGS__} length:sizeof((uint8_t[]){__VA_ARGS__})]
BOOL SAPOfflineBackupPatched(void) { return YES; }
bool SAPDiagnosticsEnabled(void) { return false; }
void SAPJournalNoteAction(NSString *name, NSDictionary *facts) {}
dispatch_queue_t SAPTransportWorker(void) { abort(); }
dispatch_block_t SAPCallReadOnlyServiceCancellable(NSString *service, NSString *method, NSData *payload,
                                                  void (^done)(NSData *, NSString *)) { abort(); }
static void (^libraryReply)(NSData *, NSString *, SAPCommandInvocationDisposition);
static NSData *expected;
void SAPInvokeServiceOnce(NSString *service, NSString *method, NSData *payload,
                          void (^done)(NSData *, NSString *, SAPCommandInvocationDisposition)) {
    assert([service isEqual:@"spotify.offline_playable_cache_esperanto.proto.OfflinePlayableCache"]);
    assert([method isEqual:@"SetAddedToYourLibrary"] && [payload isEqual:expected]);
    expected = nil;
    libraryReply = done;
}
static void (^accessReply)(NSData *, NSString *);
extern dispatch_source_t (^SAPBackupRetryForTesting)(double,dispatch_block_t);
static NSUInteger subscriptions;
static BOOL reject;
static dispatch_block_t retry;
static double delay;
static dispatch_source_t timer;
dispatch_block_t SAPSubscribeReadOnlyService(NSString *service, NSString *method, NSData *payload,
                                            void (^reply)(NSData *, NSString *)) {
    subscriptions++;accessReply=reply;
    if(reject)reply(nil,@"unsupported");
    return ^{};
}
static void fireRetry(void){
    dispatch_block_t fire=retry;retry=nil;dispatch_source_cancel(timer);fire();
}
static void checkRetries(void){
    assert(subscriptions==1);
    void (^oldReply)(NSData *,NSString *)=accessReply;
    accessReply(nil,@"ended");oldReply(nil,@"duplicate");
    reject=YES;
    for(NSNumber *seconds in @[@10,@20,@40,@80,@160,@300,@300]){
        assert(retry&&delay==seconds.doubleValue);
        if(subscriptions==7)reject=NO;
        fireRetry();
    }
    assert(subscriptions==8&&!retry);
    oldReply(BYTES(16,0),nil);assert(SAPOfflineAccessLastState()==1);
    accessReply(BYTES(16,1),nil);accessReply(nil,@"ended");assert(delay==10);
    fireRetry();accessReply(nil,@"ended");assert(delay==20);
    dispatch_block_t stale=retry;retry=nil;
    NSString *foreground=@"UIApplicationWillEnterForegroundNotification";
    [NSNotificationCenter.defaultCenter postNotificationName:foreground object:nil];
    assert(dispatch_source_testcancel(timer)&&subscriptions==10);
    [NSNotificationCenter.defaultCenter postNotificationName:foreground object:nil];
    accessReply(nil,@"ended");assert(delay==10&&subscriptions==10);
    stale();assert(subscriptions==10);
    fireRetry();assert(subscriptions==11&&!retry);
    puts("PASS: capped stream retries, synchronous rejection, foreground and status resets, stale callbacks ignored");
}
static void (^respond)(NSData *, NSString *);
void SAPCallReadOnlyService(NSString *service, NSString *method, NSData *payload, void (^done)(NSData *, NSString *)) {
    assert([service isEqual:SAPOfflineBackupService] && [method isEqual:@"GetTracks"]);
    respond = done;
}

@interface _TtC25Offline_PlayableCacheImpl47PlayableCacheAvailabilityProviderImplementation : NSObject
@property(nonatomic) BOOL enough;
@end
@implementation _TtC25Offline_PlayableCacheImpl47PlayableCacheAvailabilityProviderImplementation
- (BOOL)isAvailable { return NO; }
- (BOOL)isAvailableAndWithEnoughContent { return self.enough; }
- (void)addObserver:(id)observer {}
- (void)removeObserver:(id)observer {}
@end
@interface Entry : NSObject
@property(nonatomic) BOOL visible, enough;
@end
@implementation Entry
- (void)playableCacheAvailabilityDidChange:(BOOL)value { self.visible=value; }
- (void)playableCacheAvailabilityAndEnoughContentDidChange:(BOOL)value { self.enough=value; }
@end
@interface _TtC25Offline_PlayableCacheImpl42PlayableCacheCurationHandlerImplementation : NSObject
@property(nonatomic) BOOL isCurated;
@end
@implementation _TtC25Offline_PlayableCacheImpl42PlayableCacheCurationHandlerImplementation
@end

static void checkEntry(BOOL hidden) {
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    [defaults removeObjectForKey:@"PixieOfflineBackupAddedToLibrary"];
    [defaults setBool:hidden forKey:@"PixieHideOfflineBackup"];
    [defaults registerDefaults:@{@"PixieOfflineAccess": @2}];
    SAPBackupRetryForTesting=^dispatch_source_t(double seconds,dispatch_block_t callback){
        assert(!retry);retry=callback;delay=seconds;
        timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
        dispatch_resume(timer);return timer;
    };
    SAPInstallOfflineBackup();
    dispatch_async(dispatch_get_main_queue(), ^{
        _TtC25Offline_PlayableCacheImpl47PlayableCacheAvailabilityProviderImplementation *provider =
            [_TtC25Offline_PlayableCacheImpl47PlayableCacheAvailabilityProviderImplementation new];
        if (hidden) {
            accessReply(BYTES(16,1),nil);
            assert(![provider isAvailable] && SAPOfflineAccessLastState()==1);
            checkRetries();
            [defaults removeObjectForKey:@"PixieHideOfflineBackup"];
            [defaults removeObjectForKey:@"PixieOfflineAccess"];
            exit(0);
        }
        assert([provider isAvailable] && ![provider isAvailableAndWithEnoughContent]);
        id handler = [_TtC25Offline_PlayableCacheImpl42PlayableCacheCurationHandlerImplementation new];
        [handler setIsCurated:YES];
        assert([handler isCurated]);
        [handler setIsCurated:NO];
        assert(![handler isCurated]);
        provider.enough=YES;
        Entry *entry=[Entry new];
        entry.visible=entry.enough=YES;
        [provider addObserver:entry];
        expected=BYTES(8,0);
        __block NSInteger result=-1;
        SAPSetOfflineBackupHidden(YES, ^(BOOL accepted){ result=accepted; });
        assert(result==-1 && [provider isAvailable]);
        libraryReply(BYTES(10,3,8,147,3),nil,SAPCommandInvoked);
        assert(result==0 && !SAPOfflineBackupHidden() && entry.visible);
        expected=BYTES(8,0);
        SAPSetOfflineBackupHidden(YES, ^(BOOL accepted){ result=accepted; });
        libraryReply(NSData.data,nil,SAPCommandInvoked);
        assert(result==1 && [defaults boolForKey:@"PixieHideOfflineBackup"]);
        assert(!entry.visible && !entry.enough && !provider.isAvailable && !provider.isAvailableAndWithEnoughContent);
        accessReply(BYTES(16,1),nil);
        assert(SAPOfflineAccessLastState()==1);
        expected=BYTES(8,1);
        SAPSetOfflineBackupHidden(NO, ^(BOOL accepted){ result=accepted; });
        libraryReply(NSData.data,nil,SAPCommandInvoked);
        assert(result==1 && !SAPOfflineBackupHidden() && entry.visible && entry.enough);
        accessReply(BYTES(16,1),nil);
        [provider removeObserver:entry];
        [defaults removeObjectForKey:@"PixieHideOfflineBackup"];
        [defaults removeObjectForKey:@"PixieOfflineBackupAddedToLibrary"];
        exit(0);
    });
    [NSRunLoop.currentRunLoop run];
    abort();
}

int main(int argc, char **argv) { @autoreleasepool {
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
    checkEntry(argc>1);
} }
