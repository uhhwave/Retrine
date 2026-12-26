#import "ArtistArtworkLoader.h"
#import "AudioProbeUI.h"
#import "Diagnostics.h"
#import "DiagnosticTrace.h"
#import "DownloadCompatibility.h"
#import "OfflineDevices.h"
#import "NativeDownloadQuality.h"
#import "OfflineBackup.h"
#import "OfflineLibraryPackage.h"
#import "SpotifyCacheClear.h"
#import "OfflineLibraryCatalog.h"
#import "OfflineLibraryDelete.h"
#import "OfflineLibraryExport.h"
#import "TrackDownload.h"
#import "TrackExport.h"
#import "TrackJournal.h"

@implementation SAPSettingsActions
+ (NSDictionary *)snapshot { return @{@"download_active": @NO, @"report": @{}, @"key_request_mode": @{@"configured_mode": @0}}; }
+ (NSDictionary *)snapshotForDetails:(BOOL)journal { return self.snapshot; }
+ (void)loadDetails:(BOOL)journal completion:(void (^)(NSDictionary *))completion { completion(self.snapshot); }
+ (void)perform:(SAPSettingsAction)action {}
+ (void)setKeyRequestMode:(NSInteger)mode completion:(void (^)(BOOL,NSString *))completion { completion(NO, @"fixture"); }
+ (void)refreshDownloadCompatibility:(void (^)(NSDictionary *))completion { completion(@{@"status": @"complete"}); }
+ (void)previewOfflineDeviceSlots:(void (^)(NSDictionary *,NSString *))completion { SAPPreviewOfflineDeviceSlots(completion); }
+ (void)releaseOfflineDeviceSlots:(NSString *)planID cacheIDs:(NSArray *)cacheIDs completion:(void (^)(NSDictionary *,NSString *))completion { completion(nil, @"fixture"); }
+ (void)enableOfflineOnCurrentDevice:(void (^)(NSDictionary *,NSString *))completion { completion(nil, @"fixture"); }
@end

void SAPPreviewOfflineDeviceSlots(void (^completion)(NSDictionary *, NSString *)) {
    NSDictionary *phone = @{@"name": @"iPhone", @"is_current_device": @YES, @"offline_enabled": @YES,
                            @"device_id": @"11111111", @"cache_id": @"aaaaaaaa"};
    completion(@{@"devices": @[phone], @"free_licenses": @3, @"max_licenses": @5}, nil);
}
void SAPDisableOfflineDevice(NSString *plan, NSString *token, void (^completion)(NSDictionary *, NSString *)) { completion(nil, @"fixture"); }
void SAPEnableOfflineOnCurrentDevice(void (^completion)(NSDictionary *, NSString *)) { completion(nil, @"fixture"); }
NSString *SAPDownloadCompatibilityText(NSDictionary *report) { return @"3 / 5"; }

@interface SGPixieLyricsBridge : NSObject @end
@implementation SGPixieLyricsBridge
+ (NSDictionary *)settingsSnapshot {
    return @{@"available": @YES, @"enabled": @YES, @"tracks": @412, @"bytes": @3400000,
             @"batch": @{@"active": @YES, @"completed": @48, @"total": @130, @"saved": @40, @"skipped": @5, @"failed": @1, @"not_found": @2}};
}
@end

NSString *const SAPOfflineAccessDidChangeNotification = @"SAPOfflineAccessDidChange";
NSString *const SAPNativeDownloadQualityOfferDidChangeNotification = @"SAPNativeDownloadQualityOfferDidChange";
BOOL SAPOfflineBackupPatched(void) { return YES; }
BOOL SAPOfflineBackupHidden(void) { return NO; }
void SAPSetOfflineBackupHidden(BOOL hidden,void (^completion)(BOOL)) { completion(NO); }
NSInteger SAPOfflineAccessLastState(void) { return 1; }
NSInteger SAPOfflineBackupLastCount(void) { return 118; }
void SAPOfflineBackupRefreshCount(void (^completion)(NSInteger)) { completion(SAPOfflineBackupLastCount()); }
void SAPOfflineAccessSet(BOOL enabled, void (^completion)(BOOL, NSString *)) { completion(NO, @"fixture"); }
BOOL SAPShouldOfferNativeDownloadQuality(void) { return YES; }
BOOL SAPDismissNativeDownloadQualityOfferAndOpenSettings(void) { return NO; }
BOOL SAPAutoLikeDownloadsEnabled(void) { return NO; }
void SAPSetAutoLikeDownloadsEnabled(BOOL enabled) {}
void SAPJournalNoteAction(NSString *name, NSDictionary *facts) {}

NSArray<NSDictionary *> *SAPOfflineLibraryCachedTracks(void) {
    return @[@{@"uri": @"spotify:track:1", @"name": @"Song", @"artist_name": @"First artist",
               @"artist_uri": @"spotify:artist:1", @"album_name": @"Album", @"album_uri": @"spotify:album:1",
               @"category": @"Albums", @"year": @2024, @"metadata_complete": @YES}];
}
void SAPLoadOfflineLibrarySnapshot(void (^ready)(NSArray<NSDictionary *> *)) { ready(SAPOfflineLibraryCachedTracks()); }
dispatch_block_t SAPFetchOfflineLibrary(void (^progress)(NSUInteger, NSUInteger), void (^completion)(NSArray<NSDictionary *> *, NSString *)) {
    dispatch_async(dispatch_get_main_queue(), ^{ completion(SAPOfflineLibraryCachedTracks(), nil); });
    return ^{};
}
void SAPUpdateOfflineLibraryCachedTracks(NSArray<NSDictionary *> *tracks) {}
BOOL SAPOfflineLibraryDeleteIsBusy(NSString *error) { return NO; }
NSString *SAPOfflineLibraryRemovalSummary(NSArray<NSDictionary *> *results, NSUInteger selected, NSString *error, NSUInteger *removed) { return error; }
NSProgress *SAPDeleteOfflineLibrarySelection(NSArray<NSDictionary *> *rows, void (^event)(NSDictionary *), void (^completion)(NSArray<NSDictionary *> *, NSString *)) { return nil; }
NSProgress *SAPExportOfflineLibrarySelectionWithEvents(NSArray<NSDictionary *> *tracks, BOOL zip, void (^event)(NSDictionary *),
                                                       void (^completion)(NSURL *, NSArray<NSDictionary *> *, NSString *)) { return nil; }
NSUInteger SAPAppendOfflineLibrarySelection(NSProgress *operation, NSArray<NSDictionary *> *tracks) { return 0; }
void SAPReleaseOfflineLibraryPackage(NSURL *package) {}
void SAPClearSpotifyCache(void (^completion)(NSDictionary *, NSString *)) {}
NSString *SAPAudioExportFormat(void) { return @"m4a"; }

char SAPArtistArtworkURLKey;
@implementation SAPArtistArtworkLoader
+ (instancetype)shared { return nil; }
- (dispatch_block_t)loadURL:(NSString *)value completion:(void (^)(UIImage *))completion { return nil; }
- (dispatch_block_t)loadPlaylistURI:(NSString *)uri completion:(void (^)(UIImage *))completion { return nil; }
- (dispatch_block_t)loadImageURI:(NSString *)uri maximumPixels:(NSUInteger)pixels completion:(void (^)(UIImage *))completion { return nil; }
- (UIImage *)thumbnailForData:(NSData *)data { return nil; }
@end

bool SAPTraceIsActive(void) { return false; }
void SAPTraceEvent(const char *category, const char *stage, SAPTraceID operation, NSDictionary *facts) {}
bool SAPDiagnosticsEnabled(void) { return false; }
void SAPDiagnosticsSetEnabled(bool enabled) {}
