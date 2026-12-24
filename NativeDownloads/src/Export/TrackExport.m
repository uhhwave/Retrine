#import "TrackExport.h"
#import "Localization.h"
#import "TrackDownload.h"
#import "ExportNativeAdapters.h"
#import "NativeOffline.h"
#import "ExportAlbumMetadata.h"
#import "WireProto.h"
#import "ExportArtwork.h"
#import "ExportLibrary.h"
#import "ExportRefreshPolicy.h"
#import "ExportShareFolder.h"
#import "M4AConversionQueue.h"
#import "TemporaryOfflineExport.h"
#import "ExportKeyVault.h"
#import "ExportKeyStore.h"
#import "TrackCacheExport.h"
#import "ExportCacheIndex.h"
#import "M4AExport.h"
#import <AVFoundation/AVFoundation.h>
#import "ExportLayout.h"
#import "CacheStorageKey.h"
#import "ExportObservation.h"
#import "ExportMediaUnsealPatch.h"
#import "NativeCacheMap.h"
#import "DiagnosticTrace.h"
#import "Deadline.h"
#ifdef SAP_EXPORT_TESTING
extern NSString *SAPExportTestHome;
#define NSHomeDirectory() SAPExportTestHome
#endif
#include <stdatomic.h>

@class SAPExportJob;
static SAPExportJob *activeJob;
static atomic_bool exporting;
NSString *const SAPAudioExportBusyIdentifier=@"pixie.export.busy";
NSString *const SAPAudioExportCancelledIdentifier=@"pixie.export.cancelled";
BOOL SAPAudioExportIsBusy(NSString *error) {
    return [error isEqual:SAPAudioExportBusyIdentifier];
}
NSString *SAPAudioExportErrorText(NSString *error) {
    if(SAPAudioExportIsBusy(error))return SAPL(@"settings.pixie.export.busy",@"Another export is already running.");
    if([error isEqual:SAPAudioExportCancelledIdentifier])return SAPL(@"settings.pixie.export.audio_cancelled",@"Audio export cancelled.");
    return error;
}
static void SAPStartAudioExportURI(NSString *,NSString *,BOOL,void (^)(NSString *),void (^)(NSUInteger,void (^)(BOOL)),void (^)(NSArray<NSURL *> *,NSString *));
static dispatch_queue_t exportWorkQueue(void){static dispatch_queue_t queue;static dispatch_once_t once;dispatch_once(&once,^{queue=dispatch_queue_create("com.pixie.export-work",DISPATCH_QUEUE_SERIAL);});return queue;}
static NSURL *exportLibraryRoot(void){return [NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/Pixie Exports"] isDirectory:YES];}
NSString *SAPAudioExportFormat(void){return [[NSUserDefaults.standardUserDefaults stringForKey:@"PixieExportFormat"] isEqual:@"ogg"]?@"ogg":@"m4a";}

static NSArray *fileIDs(NSArray *fields){NSMutableArray *ids=[NSMutableArray array];for(NSDictionary *f in fields)if([f[@"number"]unsignedIntValue]==12&&[f[@"wire"]unsignedIntValue]==2){NSData *d=SAPProtoData(SAPProtoFields(f[@"value"]),1);if(d.length==20&&![ids containsObject:d])[ids addObject:d];}
    // A relinked track (seen on Spotify 9.2.0) has no files of its own; they sit on its alternatives (field 13).
    if(!ids.count)for(NSDictionary *f in fields)if([f[@"number"]unsignedIntValue]==13&&[f[@"wire"]unsignedIntValue]==2)for(NSData *d in fileIDs(SAPProtoFields(f[@"value"])))if(![ids containsObject:d])[ids addObject:d];
    return ids;}
static NSDictionary *trackMetadata(NSData *data,NSString *uri) {
    NSArray *envelope=SAPProtoFields(data),*item=SAPProtoFields(SAPProtoData(envelope,1));
    if(SAPProtoNumber(item,1,0))return nil;NSArray *track=SAPProtoFields(SAPProtoData(item,4));NSString *name=SAPProtoString(track,2);int64_t duration=SAPProtoSInt(track,7,0);NSArray *ids=fileIDs(track);
    if(!name.length||!ids.count||duration<=0||duration>86400000)return nil;
    NSArray *album=SAPProtoFields(SAPProtoData(track,3));
    return @{@"uri":uri,@"name":name,@"duration_ms":@(duration),@"files":ids,
        @"cover_image_uri":SAPExportAlbumCoverURI(album)?:@"",@"album_uri":SAPExportAlbumURI(album)?:@"",
        @"artist_name":SAPExportArtistName(track,4)?:SAPExportArtistName(album,3)?:@"Unknown artist",
        @"album_name":SAPProtoString(album,2)?:name,@"year":@(SAPProtoSInt(SAPProtoFields(SAPProtoData(album,6)),1,0)),@"number":@(MAX(1,SAPProtoSInt(track,5,1))),@"disc":@(MAX(1,SAPProtoSInt(track,6,1)))};
}

static void runOnMain(dispatch_block_t block){if(NSThread.isMainThread)block();else dispatch_async(dispatch_get_main_queue(),block);}
static NSNumber *refreshProtoNumber(NSArray *fields,unsigned field,uint64_t fallback) {
    NSNumber *result=nil;NSUInteger count=0;
    if(!fields)return nil;
    for(NSDictionary *f in fields)if([f[@"number"]unsignedIntValue]==field) {
        if(++count>1||[f[@"wire"]unsignedIntValue]!=0)return nil;
        result=f[@"value"];
    }
    return result?:@(fallback);
}
static NSString *refreshProtoString(NSArray *fields,unsigned field) {
    NSString *result=nil;NSUInteger count=0;
    if(!fields)return nil;
    for(NSDictionary *f in fields)if([f[@"number"]unsignedIntValue]==field) {
        if(++count>1||[f[@"wire"]unsignedIntValue]!=2)return nil;
        result=[[NSString alloc]initWithData:f[@"value"] encoding:NSUTF8StringEncoding];
    }
    return result;
}
static NSDictionary<NSString *,NSNumber *> *parseRefreshTrackStates(NSData *data,NSArray<NSString *> *uris) {
    if(!data||!uris.count)return nil;
    NSArray *fields=SAPProtoFields(data);
    NSNumber *err=refreshProtoNumber(fields,2,0);
    if(!err||err.unsignedLongLongValue!=0)return nil;
    NSSet<NSString *> *wanted=[NSSet setWithArray:uris];
    NSMutableDictionary<NSString *,NSNumber *> *states=[NSMutableDictionary dictionaryWithCapacity:wanted.count];
    for(NSDictionary *field in fields) {
        if([field[@"number"]unsignedIntValue]!=1||[field[@"wire"]unsignedIntValue]!=2)continue;
        NSArray *item=SAPProtoFields(field[@"value"]);
        NSString *uri=refreshProtoString(item,1);
        if(!uri||![wanted containsObject:uri])continue;
        if(states[uri])return nil;
        NSNumber *state=refreshProtoNumber(item,2,0);
        if(!state||state.unsignedLongLongValue>7)return nil;
        states[uri]=state;
    }
    return states.count==wanted.count?states:nil;
}
// Every downloaded entity Spotify reports, with its state and member URIs; nil when the reply is not whole.
static NSDictionary<NSString *,NSDictionary *> *parseRefreshContexts(NSData *data) {
    NSArray *fields=data?SAPProtoFields(data):nil;
    NSNumber *err=refreshProtoNumber(fields,2,0);
    if(!err||err.unsignedLongLongValue!=0)return nil;
    NSMutableDictionary<NSString *,NSDictionary *> *contexts=[NSMutableDictionary dictionary];
    for(NSDictionary *field in fields) {
        if([field[@"number"]unsignedIntValue]!=1||[field[@"wire"]unsignedIntValue]!=2)continue;
        NSArray *info=SAPProtoFields(field[@"value"]),*context=SAPProtoFields(SAPProtoData(info,1));
        NSString *uri=refreshProtoString(context,1);NSNumber *state=refreshProtoNumber(context,2,0);
        if(!uri.length||!state||contexts[uri])return nil;
        NSMutableArray<NSString *> *members=[NSMutableArray array];
        for(NSDictionary *entry in info) {
            if([entry[@"number"]unsignedIntValue]!=2||[entry[@"wire"]unsignedIntValue]!=2)continue;
            NSString *member=refreshProtoString(SAPProtoFields(entry[@"value"]),1);
            if(!member.length)return nil;
            [members addObject:member];
        }
        contexts[uri]=@{@"state":state,@"members":members};
    }
    return contexts;
}
static BOOL isRefreshActiveOrCompleteState(uint64_t state){return state==3||state==4||state==5||state==6;}

@interface SAPRefreshLedgerEntry:NSObject
@property(nonatomic,copy) NSString *uri;
@property(nonatomic) BOOL baselineVerified,preExistingDownload,heldByAlbumOnly;
@property(nonatomic) uint64_t baselineState;
@property(nonatomic) BOOL nativeResetAttempted;
@property(nonatomic) BOOL removeInFlight,removeInvoked,removeAcked,removeRejected,removeOutcomeUnknown;
@property(nonatomic) BOOL addInFlight,addInvoked,addAcked,addRejected,addOutcomeUnknown;
@property(nonatomic) BOOL redownloadObserved,redownloadErrorObserved;
@property(nonatomic) BOOL restoreAttempted,restoreInFlight,restoreInvoked,restoreAcked,restoreRejected,restoreOutcomeUnknown;
@property(nonatomic) uint64_t restoreRejectCode;
@property(nonatomic) BOOL restoreConfirmed,restoreUnresolved;
@end
@implementation SAPRefreshLedgerEntry @end

@interface SAPExportJob:NSObject { atomic_bool ended; }
@property(nonatomic,strong) NSArray<NSDictionary *> *tracks;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *resolved;
@property(nonatomic,copy) void (^completion)(NSArray *,NSString *);
@property(nonatomic,copy) NSString *name;
@property(nonatomic,copy) NSString *format;
@property(nonatomic,copy) NSString *targetURI;
@property(nonatomic,copy) void (^progress)(NSString *);
@property(nonatomic,strong) dispatch_source_t poll;
@property(nonatomic) BOOL preparationStarted,commandRequested,observingExisting,startObserved;
@property(nonatomic) NSUInteger completeSamples;
@property(nonatomic) NSTimeInterval downloadStarted;
@property(nonatomic,strong) dispatch_source_t deadline;
@property(nonatomic) BOOL finished;
@property(nonatomic) BOOL deferM4AConversion;
@property(nonatomic) BOOL shareOnly,temporaryCaptured,temporaryAddAccepted,nativeAddInFlight,temporaryOutcomeUnknown,temporaryCleanupStarted;
@property(nonatomic,strong) NSDictionary *temporaryToken;
@property(nonatomic,strong) NSArray *finishingFiles;
@property(nonatomic,copy) NSString *finishingError;
@property(nonatomic,strong) dispatch_source_t cleanupWait;
@property(nonatomic) NSUInteger artworkIndex;
@property(nonatomic,strong) NSMutableDictionary *artworkCache;
@property(nonatomic,copy) dispatch_block_t cancelArtwork;
@property(nonatomic,copy) void (^confirmRefresh)(NSUInteger,void (^)(BOOL));
@property(nonatomic) BOOL refreshAttempted,automaticKeyRefresh;
@property(nonatomic,strong) NSSet<NSString *> *confirmedDownloadedURIs;
@property(nonatomic,strong) NSArray<NSString *> *refreshURIs;
@property(nonatomic,strong) NSMutableDictionary<NSString *,SAPRefreshLedgerEntry *> *refreshLedger;
@property(nonatomic) NSTimeInterval refreshStarted,refreshCleanupTimeout,refreshVerifyDelay;
@property(nonatomic,strong) dispatch_source_t refreshTimer,refreshCleanupWait;
@property(nonatomic) BOOL refreshFinalizing,refreshRestorationStarted,refreshFinalized;
@property(nonatomic) NSUInteger refreshGeneration;
@property(nonatomic) NSUInteger removalPolls;
@property(nonatomic) BOOL holdersChecked;
@property(nonatomic,strong) NSDictionary<NSString *,NSDictionary *> *baselineContexts;
@property(nonatomic,strong) NSDictionary<NSString *,NSArray<NSString *> *> *releasedAlbums;
- (void)beginWrite;
- (void)requestKeyRefresh;
- (void)resolveNext;
- (void)prepareNativeDownload;
- (void)prepareNextArtwork;
- (void)reuseExportsOrPrepareDownload;
- (void)pollNativeDownload;
- (void)pollNativeAlbumContext;
- (void)writeFiles;
- (BOOL)needsRefreshFinalization;
- (void)beginRefreshFinalization;
- (void)continueRefreshFinalization;
- (void)finishTemporaryOrDeliver;
- (NSString *)restoreReleasedAlbums;
- (void)completeTemporaryFinish;
- (void)deliverFiles:(NSArray *)files error:(NSString *)error;
@end
@implementation SAPExportJob
- (void)finish:(NSArray *)files error:(NSString *)error {
    if(!NSThread.isMainThread){dispatch_async(dispatch_get_main_queue(),^{[self finish:files error:error];});return;}
    if(self.finished)return;self.finished=YES;atomic_store(&ended,true);
    if(self.cancelArtwork){self.cancelArtwork();self.cancelArtwork=nil;}self.artworkCache=nil;
    if(self.poll){dispatch_source_cancel(self.poll);self.poll=nil;}self.progress=nil;
    if(self.refreshTimer){dispatch_source_cancel(self.refreshTimer);self.refreshTimer=nil;}
    if(self.deadline){dispatch_source_cancel(self.deadline);self.deadline=nil;}
    NSString *albumError=[self restoreReleasedAlbums];
    if(albumError.length){NSString *base=SAPAudioExportErrorText(error);error=base.length?[base stringByAppendingFormat:@"\n%@",albumError]:albumError;}
    self.finishingFiles=files;self.finishingError=error;
    if([self needsRefreshFinalization]){[self beginRefreshFinalization];return;}
    [self finishTemporaryOrDeliver];
}
- (void)finishTemporaryOrDeliver {
    if(self.shareOnly&&self.temporaryToken&&(self.temporaryAddAccepted||self.nativeAddInFlight)){
        if(self.nativeAddInFlight){
            __weak SAPExportJob *weak=self;self.cleanupWait=SAPScheduleDeadline(dispatch_get_main_queue(),15,^{SAPExportJob *job=weak;if(!job)return;job.nativeAddInFlight=NO;job.temporaryOutcomeUnknown=YES;[job completeTemporaryFinish];});
        }else [self completeTemporaryFinish];
        return;
    }
    [self deliverFiles:self.finishingFiles error:self.finishingError];
}
- (void)completeTemporaryFinish {
    if(!self.shareOnly||!self.temporaryToken||!self.completion||self.nativeAddInFlight||self.temporaryCleanupStarted)return;self.temporaryCleanupStarted=YES;
    if(self.cleanupWait){dispatch_source_cancel(self.cleanupWait);self.cleanupWait=nil;}
    if(self.temporaryOutcomeUnknown){[self deliverFiles:self.finishingFiles error:SAPL(@"settings.pixie.export.temporary_unknown",@"Spotify's temporary download result is unknown. No automatic removal was attempted.")];return;}
    SAPCleanupTemporaryOfflineExport(self.temporaryToken,self.temporaryAddAccepted,^(NSString *cleanupError){
        NSString *error=self.finishingError;
        if(cleanupError.length){NSString *base=SAPAudioExportErrorText(self.finishingError);error=base.length?[base stringByAppendingFormat:@"\n%@",cleanupError]:cleanupError;}
        SAP_TRACE("export","temporary_spotify_restore",0,@{@"error":cleanupError?:NSNull.null,@"verified":@(!cleanupError.length)});
        [self deliverFiles:self.finishingFiles error:error];
    });
}
- (void)deliverFiles:(NSArray *)files error:(NSString *)error {
    if(!self.completion)return;
    self.refreshFinalized=YES;self.refreshFinalizing=NO;self.refreshGeneration++;
    if(self.refreshCleanupWait){dispatch_source_cancel(self.refreshCleanupWait);self.refreshCleanupWait=nil;}
    if(self.refreshTimer){dispatch_source_cancel(self.refreshTimer);self.refreshTimer=nil;}
    self.finishingFiles=nil;self.finishingError=nil;
    atomic_store(&exporting,false);if(activeJob==self)activeJob=nil;void (^reply)(NSArray *,NSString *)=self.completion;self.completion=nil;
    SAP_TRACE("export","audio_export_completed",0,@{@"share_only":@(self.shareOnly),@"format":self.format?:@"ogg",@"conversion_deferred":@(self.deferM4AConversion),@"file_formats":[files valueForKey:@"pathExtension"]?:@[],@"file_count":@(files.count),@"error":error?:NSNull.null,@"exporter_wrote_source_cache":@NO,@"native_download_requested":@(self.commandRequested)});
    dispatch_async(dispatch_get_main_queue(),^{if(reply)reply(files,error);});
}
- (void)resolveNext {
    if(self.finished)return;
    while(self.resolved.count<self.tracks.count&&[self.tracks[self.resolved.count][@"audio_files"] count]&&[self.tracks[self.resolved.count][@"metadata_complete"]boolValue]){NSMutableDictionary *track=[self.tracks[self.resolved.count]mutableCopy];track[@"files"]=track[@"audio_files"];[self.resolved addObject:track];}
    if(self.resolved.count==self.tracks.count){[self prepareNextArtwork];return;}
    NSString *uri=self.tracks[self.resolved.count][@"uri"];
    SAPCallReadOnlyService(@"spotify.metadata_esperanto.proto.ClassicMetadataService",@"GetEntity",SAPProtoBytes(1,[uri dataUsingEncoding:NSUTF8StringEncoding]),^(NSData *response,NSString *error){
        if(self.finished)return;
        NSDictionary *track=response?trackMetadata(response,uri):nil;if(!track){[self finish:nil error:error?:SAPL(@"settings.pixie.export.metadata_unavailable",@"Track metadata is unavailable; nothing was exported.")];return;}
        NSMutableDictionary *merged=[self.tracks[self.resolved.count]mutableCopy];
        [track enumerateKeysAndObjectsUsingBlock:^(id key,id value,BOOL *stop){
            BOOL albumIdentity=[self.targetURI hasPrefix:@"spotify:album:"]&&[@[@"album_name",@"album_uri",@"artist_name",@"year"]containsObject:key]&&merged[key]!=nil;
            if(!albumIdentity&&(![value isKindOfClass:NSString.class]||[value length]))merged[key]=value;
        }];
        [self.resolved addObject:merged];[self resolveNext];
    });
}
- (void)status:(NSString *)message {
    if(self.progress && !self.finished){
        NSString *name=self.resolved.firstObject[@"name"];
        if([self.targetURI hasPrefix:@"spotify:album:"])name=self.name;
        self.progress(self.shareOnly&&name.length?[NSString stringWithFormat:@"%@ · %@",name,message]:message);
    }
}
- (void)prepareNextArtwork {
    if(self.finished)return;
    if(!self.artworkCache)self.artworkCache=[NSMutableDictionary dictionary];
    while(self.artworkIndex<self.resolved.count) {
        NSMutableDictionary *track=[self.resolved[self.artworkIndex]mutableCopy];
        NSString *uri=track[@"cover_image_uri"],*album=track[@"album_uri"];
        if(!uri.length && album.length && !self.artworkCache[album]) {
            self.artworkCache[album]=NSNull.null;
            SAPFetchExportAlbumMetadata(album,^(NSDictionary *metadata,NSString *error){
                if(self.finished)return;NSString *cover=metadata[@"cover_image_uri"];
                self.artworkCache[album]=cover.length?cover:(id)NSNull.null;[self prepareNextArtwork];
            });return;
        }
        if(!uri.length && [self.artworkCache[album?:@""]isKindOfClass:NSString.class])uri=self.artworkCache[album];
        id cached=uri.length?self.artworkCache[uri]:NSNull.null;
        if(!cached) {
            if(!self.shareOnly || self.deferM4AConversion)[self status:SAPL(@"settings.pixie.export.artwork",@"Preparing cover artwork…")];
            self.cancelArtwork=SAPLoadExportArtwork(uri,^(NSDictionary *art){
                if(self.finished)return;self.cancelArtwork=nil;self.artworkCache[uri]=art?:(id)NSNull.null;
                SAP_TRACE("export","cover_artwork_resolved",0,@{@"image_uri":uri,@"received":@(art!=nil),@"jpeg_bytes":@([art[@"jpeg"]length])});
                [self prepareNextArtwork];
            });return;
        }
        if([cached isKindOfClass:NSDictionary.class])track[@"export_artwork"]=cached;
        self.resolved[self.artworkIndex++]=track;
    }
    [self reuseExportsOrPrepareDownload];
}
- (void)reuseExportsOrPrepareDownload {
    dispatch_async(exportWorkQueue(),^{@autoreleasepool {
        NSURL *root=[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/Pixie Exports"] isDirectory:YES];
        NSMutableArray *existing=[NSMutableArray array];
        for(NSDictionary *track in self.resolved) {
            if(atomic_load(&self->ended))return;
            NSURL *file=SAPExportLibraryExisting(root,track,self.format?:@"ogg");if(!file)break;
            if(!SAPExportValidExistingAudio(file,track,self.format?:@"ogg",^BOOL{return atomic_load(&self->ended);}))break;
            SAPAttachExportArtwork(file,SAPExportShareMetadata(track,file));
            [existing addObject:file];
        }
        dispatch_async(dispatch_get_main_queue(),^{
            if(self.finished)return;
            if(existing.count==self.resolved.count){
                SAP_TRACE("export","validated_export_reused",0,@{@"file_count":@(existing.count),@"download_requested":@NO});
                [self finish:existing error:nil];
            }else if(self.shareOnly)[self writeFiles];else [self prepareNativeDownload];
        });
    }});
}
- (void)prepareNativeDownload {
    if(self.finished || self.preparationStarted)return;
    self.preparationStarted=YES;self.downloadStarted=NSDate.timeIntervalSinceReferenceDate;
    if(self.deadline){dispatch_source_cancel(self.deadline);self.deadline=nil;}
    __weak SAPExportJob *weak=self;
    self.deadline=SAPScheduleDeadline(dispatch_get_main_queue(),1800,^{
        [weak finish:nil error:SAPL(@"settings.pixie.export.preparation_timeout",@"Spotify did not finish preparing the audio within 30 minutes. Export monitoring stopped; no files were shared.")];
    });
    [self status:SAPL(@"settings.pixie.export.check_downloads",@"Checking Spotify downloads before exporting…")];
    [self pollNativeDownload];
}
- (void)schedulePoll {
    if(self.finished)return;
    if(self.poll)dispatch_source_cancel(self.poll);
    __weak SAPExportJob *weak=self;
    self.poll=SAPScheduleDeadline(dispatch_get_main_queue(),1.5,^{[weak pollNativeDownload];});
}
- (void)requestNativeDownload {
    if(self.shareOnly&&!self.temporaryCaptured){
        [self status:SAPL(@"settings.pixie.export.check_original",@"Checking the original Spotify state before temporary preparation…")];
        SAPCaptureTemporaryOfflineExport(self.targetURI,self.resolved,^(NSDictionary *token,NSString *error){
            if(self.finished)return;if(!token){[self finish:nil error:error?:SAPL(@"settings.pixie.export.original_unverified",@"Could not verify the original Spotify state.")];return;}
            self.temporaryCaptured=YES;self.temporaryToken=token;[self requestNativeDownload];
        });return;
    }
    __weak SAPExportJob *weak=self;
    [self status:SAPL(@"settings.pixie.export.prepare_downloader",@"Preparing the standard Spotify downloader…")];
    SAPPrepareNativeOffline(^BOOL{
        SAPExportJob *job=weak;return job && !atomic_load(&job->ended);
    },^(BOOL ready,NSString *reason){
        if(self.finished)return;
        if(!ready){[self finish:nil error:reason?:SAPL(@"settings.pixie.export.download_preparation_failed",@"Spotify download preparation failed.")];return;}
        // The preceding GetItems reply established this exact transport. Mutations
        // use a single endpoint and are never replayed after an ambiguous result.
        self.commandRequested=YES;self.nativeAddInFlight=self.shareOnly;
        if([self.targetURI hasPrefix:@"spotify:album:"]) {
            // Offline.AddDownload's wire message (DownloadRequest: uri +
            // music_video_uris) has no context field — it only actually queues
            // individual items. Sending it an album/context URI is acknowledged
            // (SUCCESS) but the context never leaves state 0: confirmed on-device
            // in the 2026-10-30 export7 log (native_download_context_state stayed
            // context_state=0 for the full 30s after a code:0 reply). Spotify's own
            // playlist/album "Download" row instead calls
            // -[SPTOfflineManagerImplementation makeEntityAvailableOfflineWithURL:trackURLs:]
            // with the context URL and every track URL — call that directly.
            NSMutableArray<NSString *> *trackURIs=[NSMutableArray arrayWithCapacity:self.resolved.count];
            for(NSDictionary *track in self.resolved) if([track[@"uri"] isKindOfClass:NSString.class])[trackURIs addObject:track[@"uri"]];
            SAP_TRACE("export","native_download_requested",0,@{@"uri":self.targetURI,@"automatic_replay":@NO,@"source":@"native_entity_make_available_offline",@"track_count":@(trackURIs.count)});
            SAPMakeEntityAvailableOffline(self.targetURI,trackURIs,^(BOOL attempted,NSString *reason){
                self.nativeAddInFlight=NO;if(attempted)self.temporaryAddAccepted=YES;
                if(self.finished){[self completeTemporaryFinish];return;}
                SAP_TRACE("export","native_download_reply",0,@{@"uri":self.targetURI,@"code":@(attempted?0:1),@"download_completion_verified":@NO,@"method":@"makeEntityAvailableOfflineWithURL:trackURLs:"});
                if(!attempted){[self finish:nil error:reason?:SAPL(@"settings.pixie.export.album_rejected",@"Spotify did not accept the album download request.")];return;}
                [self status:SAPL(@"settings.pixie.export.downloading",@"Spotify is downloading the audio for export…")];
                [self schedulePoll];
            });
            return;
        }
        SAP_TRACE("export","native_download_requested",0,@{@"uri":self.targetURI,@"automatic_replay":@NO,@"source":@"ordinary_spotify_offline_AddDownload"});
        SAPCallOfflineCommandOnce(@"AddDownload",SAPProtoBytes(2,[self.targetURI dataUsingEncoding:NSUTF8StringEncoding]),^(NSData *data,NSString *error){
            NSArray *fields=data?SAPProtoFields(data):nil;
            self.nativeAddInFlight=NO;self.temporaryOutcomeUnknown=fields==nil;
            if(fields&&SAPProtoNumber(fields,1,0)==0)self.temporaryAddAccepted=YES;
            if(self.finished){[self completeTemporaryFinish];return;}
            if(!fields){[self finish:nil error:error?:SAPL(@"settings.pixie.export.download_unconfirmed",@"Spotify did not confirm the download request. It was not sent again.")];return;}
            uint64_t code=SAPProtoNumber(fields,1,0);
            SAP_TRACE("export","native_download_reply",0,@{@"uri":self.targetURI,@"code":@(code),@"download_completion_verified":@NO});
            if(code){[self finish:nil error:[NSString stringWithFormat:SAPL(@"settings.pixie.export.download_rejected",@"Spotify rejected the download request (code %llu). No audio was exported."),code]];return;}
            [self status:SAPL(@"settings.pixie.export.downloading",@"Spotify is downloading the audio for export…")];
            [self schedulePoll];
        });
    });
}
- (void)pollNativeDownload {
    if(self.finished)return;
    if(self.poll){dispatch_source_cancel(self.poll);self.poll=nil;}
    if([self.targetURI hasPrefix:@"spotify:album:"]){[self pollNativeAlbumContext];return;}
    NSMutableData *request=[NSMutableData data];NSMutableDictionary *wanted=[NSMutableDictionary dictionary];
    for(NSDictionary *track in self.resolved) {
        NSString *uri=track[@"uri"];if(![uri isKindOfClass:NSString.class])continue;
        if(!wanted[uri]){wanted[uri]=track;[request appendData:SAPProtoBytes(1,[uri dataUsingEncoding:NSUTF8StringEncoding])];}
    }
    if(!wanted.count){[self finish:nil error:SAPL(@"settings.pixie.export.no_valid_tracks",@"No valid tracks were resolved for export.")];return;}
    SAPCallReadOnlyService(@"spotify.offline_esperanto.proto.Offline",@"GetItems",request,^(NSData *data,NSString *error){
        if(self.finished)return;
        NSArray *fields=data?SAPProtoFields(data):nil;
        if(!fields){[self finish:nil error:error?:SAPL(@"settings.pixie.export.state_missing",@"Spotify did not return the download state.")];return;}
        NSMutableSet *seen=[NSMutableSet set];NSUInteger complete=0,active=0;
        NSString *failure=nil;
        for(NSDictionary *field in fields) {
            if([field[@"number"]unsignedIntValue]!=1 || [field[@"wire"]unsignedIntValue]!=2)continue;
            NSArray *item=SAPProtoFields(field[@"value"]);NSString *uri=SAPProtoString(item,1);
            if(!wanted[uri] || [seen containsObject:uri])continue;
            [seen addObject:uri];uint64_t state=SAPProtoNumber(item,2,0);
            if(state==3){complete++;self.startObserved=YES;}
            if(state==4 || state==5 || state==6){active++;self.startObserved=YES;}
            if(state==7 || (state==1 && (self.commandRequested || self.observingExisting) && NSDate.timeIntervalSinceReferenceDate-self.downloadStarted>30))
                failure=[NSString stringWithFormat:SAPL(@"settings.pixie.export.track_state",@"Spotify reported download state %llu for %@. No audio was exported."),state,wanted[uri][@"name"]?:uri];
        }
        SAP_TRACE("export","native_download_state",0,@{@"uri":self.targetURI,@"complete_tracks":@(complete),@"total_tracks":@(wanted.count),@"in_progress_tracks":@(active),@"observed_tracks":@(seen.count),@"download_command_requested":@(self.commandRequested)});
        if(failure){[self finish:nil error:failure];return;}
        if(complete==wanted.count) {
            if(++self.completeSamples>=2){self.confirmedDownloadedURIs=[NSSet setWithArray:wanted.allKeys];[self status:SAPL(@"settings.pixie.export.tracks_ready",@"Spotify reports all tracks downloaded. Exporting audio…")];[self beginWrite];return;}
            [self schedulePoll];return;
        }
        self.completeSamples=0;
        if(self.commandRequested && !self.startObserved && NSDate.timeIntervalSinceReferenceDate-self.downloadStarted>30) {
            [self finish:nil error:SAPL(@"settings.pixie.export.track_not_queued",@"Spotify accepted the download command, but the track did not enter its download queue within 30 seconds. Export monitoring stopped; try the normal Spotify download button first.")];
            return;
        }
        if(!self.commandRequested && !self.observingExisting) {
            // Respect a download already started by Spotify or another Pixie action.
            if(active && active+complete==wanted.count){self.observingExisting=YES;[self status:SAPL(@"settings.pixie.export.wait_existing",@"Waiting for the existing Spotify download…")];[self schedulePoll];}
            else [self requestNativeDownload];
            return;
        }
        [self status:[NSString stringWithFormat:SAPL(@"settings.pixie.export.ready_count",@"Spotify downloads: %lu / %lu tracks ready for export"),(unsigned long)complete,(unsigned long)wanted.count]];
        [self schedulePoll];
    });
}
- (void)pollNativeAlbumContext {
    NSMutableData *request=[SAPProtoBytes(1,SAPProtoInteger(1,1))mutableCopy];
    [request appendData:SAPProtoBytes(3,[self.targetURI dataUsingEncoding:NSUTF8StringEncoding])];
    SAPCallReadOnlyService(@"spotify.offline_esperanto.proto.Offline",@"GetContexts",request,^(NSData *data,NSString *error){
        if(self.finished)return;
        NSArray *fields=data?SAPProtoFields(data):nil;
        if(!fields){[self finish:nil error:error?:SAPL(@"settings.pixie.export.album_state_missing",@"Spotify did not return the album download state.")];return;}
        BOOL found=NO;uint64_t state=0;
        for(NSDictionary *field in fields) {
            if([field[@"number"]unsignedIntValue]!=1 || [field[@"wire"]unsignedIntValue]!=2)continue;
            NSArray *info=SAPProtoFields(field[@"value"]),*context=SAPProtoFields(SAPProtoData(info,1));
            if(![SAPProtoString(context,1)isEqualToString:self.targetURI])continue;
            found=YES;state=SAPProtoNumber(context,2,0);break;
        }
        BOOL complete=found&&state==3,active=found&&(state==2||state==4||state==5);
        if(complete||active)self.startObserved=YES;
        SAP_TRACE("export","native_download_context_state",0,@{@"uri":self.targetURI,@"context_found":@(found),@"context_state":@(state),@"complete":@(complete),@"in_progress":@(active),@"download_command_requested":@(self.commandRequested)});
        if(found&&(state==1||state==7)) {
            [self finish:nil error:[NSString stringWithFormat:SAPL(@"settings.pixie.export.album_state",@"Spotify reported album download state %llu. No audio was exported."),state]];return;
        }
        if(complete) {
            if(++self.completeSamples>=2){[self status:SAPL(@"settings.pixie.export.album_ready",@"Spotify reports the album downloaded. Exporting audio…")];[self beginWrite];return;}
            [self schedulePoll];return;
        }
        self.completeSamples=0;
        if(!self.commandRequested&&!self.observingExisting) {
            if(active){self.observingExisting=YES;[self status:SAPL(@"settings.pixie.export.wait_existing_album",@"Waiting for the existing Spotify album download…")];[self schedulePoll];}
            else [self requestNativeDownload];
            return;
        }
        if(self.commandRequested&&!self.startObserved&&NSDate.timeIntervalSinceReferenceDate-self.downloadStarted>30) {
            [self finish:nil error:SAPL(@"settings.pixie.export.album_not_queued",@"Spotify accepted the album download command, but the album did not enter its download queue within 30 seconds. Export monitoring stopped; try the normal Spotify album download button first.")];
            return;
        }
        [self status:active?SAPL(@"settings.pixie.export.downloading_album",@"Spotify is downloading the album for export…"):SAPL(@"settings.pixie.export.wait_album",@"Waiting for Spotify to start the album download…")];
        [self schedulePoll];
    });
}
- (NSArray<NSDictionary *> *)tracksMissingKeys {
    NSMutableArray *missing=[NSMutableArray array];
    for(NSDictionary *track in self.resolved) {
        BOOL have=NO;uint8_t key[16];
        for(NSData *identifier in track[@"files"])if(SAPExportKeyStoreCopyKey(identifier,key)){have=YES;break;}
        memset_s(key,sizeof(key),0,sizeof(key));
        if(!have)[missing addObject:track];
    }
    return missing;
}
// A validated plain payload needs no observed media key. Try the actual cache
// first; offer a one-shot native refresh only after that attempt fails.
- (void)beginWrite {
    if(self.finished)return;
    if(self.poll){dispatch_source_cancel(self.poll);self.poll=nil;}
    [self writeFiles];
}
- (void)requestKeyRefresh {
    if(self.finished)return;
    NSArray<NSDictionary *> *missing=self.refreshAttempted?@[]:[self tracksMissingKeys];
    if(!self.confirmRefresh||self.refreshAttempted){[self finish:nil error:SAPL(@"settings.pixie.export.cache_invalid",@"The cached audio could not be validated. No files were shared.")];return;}
    // A present but wrong/media-mismatched key is indistinguishable from a
    // missing one at the UI level. Offer the one-shot refresh in both cases;
    // the user still has to approve the removal.
    NSArray<NSDictionary *> *targets=missing.count?missing:self.resolved;
    self.refreshAttempted=YES;
    if(self.poll){dispatch_source_cancel(self.poll);self.poll=nil;}
    SAP_TRACE("export","key_refresh_needed",0,@{@"tracks_without_key":@(missing.count),@"total_tracks":@(self.resolved.count),@"refresh_targets":@(targets.count)});
    __weak SAPExportJob *weak=self;
    self.confirmRefresh(targets.count,^(BOOL approved){
        dispatch_async(dispatch_get_main_queue(),^{
            SAPExportJob *job=weak;if(!job||job.finished)return;
            SAP_TRACE("export","key_refresh_decision",0,@{@"approved":@(approved)});
            if(!approved){[job finish:nil error:SAPL(@"settings.pixie.export.refresh_declined",@"Export stopped. Cache refresh was declined; no files were shared.")];return;}
            [job refreshKeysForTracks:targets];
        });
    });
}
- (BOOL)needsRefreshFinalization {
    if(!self.refreshLedger.count)return NO;
    for(SAPRefreshLedgerEntry *entry in self.refreshLedger.allValues)
        if(entry.removeInFlight||entry.addInFlight)return YES;
    if(self.finishingFiles.count&&!self.finishingError.length)return NO;
    for(SAPRefreshLedgerEntry *entry in self.refreshLedger.allValues) {
        if(!entry.preExistingDownload)continue;
        BOOL touched=entry.nativeResetAttempted||(entry.removeInvoked&&(entry.removeAcked||entry.removeOutcomeUnknown));
        if(!touched)continue;
        return YES;
    }
    return NO;
}
- (NSString *)unresolvedRefreshRestorationError {
    for(NSString *uri in self.refreshURIs) {
        SAPRefreshLedgerEntry *entry=self.refreshLedger[uri];
        if(entry.restoreUnresolved&&entry.restoreRejected)
            return [NSString stringWithFormat:SAPL(@"settings.pixie.export.redownload_rejected",@"Spotify did not accept the repeated download of a track (code %llu). No files were shared."),entry.restoreRejectCode];
    }
    return SAPL(@"settings.pixie.export.download_unconfirmed",@"Spotify did not confirm the download request. It was not sent again.");
}
- (BOOL)hasUnresolvedRefreshRestoration {
    for(SAPRefreshLedgerEntry *entry in self.refreshLedger.allValues)if(entry.restoreUnresolved)return YES;
    return NO;
}
- (void)finishRefreshFinalizationWithError:(NSString *)restorationError {
    if(self.refreshFinalized)return;
    self.refreshFinalized=YES;self.refreshFinalizing=NO;self.refreshGeneration++;
    if(self.refreshCleanupWait){dispatch_source_cancel(self.refreshCleanupWait);self.refreshCleanupWait=nil;}
    if(self.refreshTimer){dispatch_source_cancel(self.refreshTimer);self.refreshTimer=nil;}
    NSString *error=self.finishingError;
    if(restorationError.length) {
        NSString *base=SAPAudioExportErrorText(self.finishingError);
        if([base isEqualToString:restorationError])error=base;
        else error=base.length?[base stringByAppendingFormat:@"\n%@",restorationError]:restorationError;
    }
    SAP_TRACE("export","key_refresh_restore_finished",0,@{@"error":restorationError?:NSNull.null,@"verified":@(!restorationError.length)});
    self.finishingError=error;
    [self finishTemporaryOrDeliver];
}
- (void)beginRefreshFinalization {
    if(self.refreshFinalizing||self.refreshFinalized)return;
    self.refreshFinalizing=YES;
    NSTimeInterval timeout=self.refreshCleanupTimeout>0?self.refreshCleanupTimeout:15;
    __weak SAPExportJob *weak=self;
    self.refreshCleanupWait=SAPScheduleDeadline(dispatch_get_main_queue(),timeout,^{
        SAPExportJob *job=weak;if(!job||job.refreshFinalized)return;
        for(SAPRefreshLedgerEntry *entry in job.refreshLedger.allValues) {
            BOOL pending=entry.removeInFlight||entry.addInFlight||entry.restoreInFlight;
            BOOL touched=entry.nativeResetAttempted||(entry.removeInvoked&&(entry.removeAcked||entry.removeOutcomeUnknown));
            entry.removeInFlight=NO;entry.addInFlight=NO;entry.restoreInFlight=NO;
            if(pending||(entry.preExistingDownload&&touched&&!entry.restoreConfirmed))
                entry.restoreUnresolved=YES;
        }
        [job finishRefreshFinalizationWithError:[job unresolvedRefreshRestorationError]];
    });
    [self continueRefreshFinalization];
}
- (void)continueRefreshFinalization {
    if(!self.refreshFinalizing||self.refreshFinalized)return;
    for(SAPRefreshLedgerEntry *entry in self.refreshLedger.allValues)if(entry.removeInFlight||entry.addInFlight)return;
    if(self.refreshRestorationStarted)return;
    self.refreshRestorationStarted=YES;
    NSMutableArray<SAPRefreshLedgerEntry *> *needsCheck=[NSMutableArray array];
    for(NSString *uri in self.refreshURIs) {
        SAPRefreshLedgerEntry *entry=self.refreshLedger[uri];
        if(!entry||!entry.preExistingDownload)continue;
        BOOL touched=entry.nativeResetAttempted||(entry.removeInvoked&&(entry.removeAcked||entry.removeOutcomeUnknown));
        if(!touched)continue;
        [needsCheck addObject:entry];
    }
    if(!needsCheck.count){[self finishRefreshFinalizationWithError:nil];return;}
    NSMutableArray<NSString *> *checkURIs=[NSMutableArray arrayWithCapacity:needsCheck.count];
    NSMutableData *request=[NSMutableData data];
    for(SAPRefreshLedgerEntry *entry in needsCheck){[checkURIs addObject:entry.uri];[request appendData:SAPProtoBytes(1,[entry.uri dataUsingEncoding:NSUTF8StringEncoding])];}
    NSUInteger gen=self.refreshGeneration;__block BOOL handled=NO;
    SAPCallReadOnlyService(@"spotify.offline_esperanto.proto.Offline",@"GetItems",request,^(NSData *data,NSString *error){
        runOnMain(^{
            if(handled||self.refreshFinalized||gen!=self.refreshGeneration)return;handled=YES;
            NSDictionary<NSString *,NSNumber *> *states=error.length?nil:parseRefreshTrackStates(data,checkURIs);
            if(!states) {
                for(SAPRefreshLedgerEntry *entry in needsCheck)entry.restoreUnresolved=YES;
                [self finishRefreshFinalizationWithError:SAPL(@"settings.pixie.export.refreshed_state_missing",@"Spotify did not return the refreshed download state.")];
                return;
            }
            NSMutableArray<SAPRefreshLedgerEntry *> *toRestore=[NSMutableArray array];
            NSMutableArray<SAPRefreshLedgerEntry *> *verifyOnly=[NSMutableArray array];
            NSMutableArray<SAPRefreshLedgerEntry *> *confirmRetained=[NSMutableArray array];
            for(SAPRefreshLedgerEntry *entry in needsCheck) {
                uint64_t current=states[entry.uri].unsignedLongLongValue;
                if(entry.removeOutcomeUnknown){entry.restoreUnresolved=YES;continue;}
                if(isRefreshActiveOrCompleteState(current)){
                    if(!entry.addInvoked&&!entry.restoreInvoked&&(entry.removeAcked||entry.nativeResetAttempted))
                        [confirmRetained addObject:entry];
                    else
                        entry.restoreConfirmed=YES;
                    continue;
                }
                if(current==0) {
                    if(!entry.addInvoked&&!entry.restoreAttempted&&(entry.removeAcked||entry.nativeResetAttempted))[toRestore addObject:entry];
                    else if(entry.addAcked&&entry.redownloadObserved&&!entry.redownloadErrorObserved)entry.restoreConfirmed=YES;
                    else if((entry.addAcked||entry.addOutcomeUnknown)&&!entry.addRejected)[verifyOnly addObject:entry];
                    else entry.restoreUnresolved=YES;
                }else entry.restoreUnresolved=YES;
            }
            if(confirmRetained.count)[self confirmRetainedEntries:confirmRetained toRestore:toRestore verifyOnly:verifyOnly attempt:1];
            else if(toRestore.count)[self restoreNext:0 entries:toRestore verifyOnly:verifyOnly];
            else if(verifyOnly.count)[self verifyRestoredEntries:verifyOnly attempt:1];
            else [self finishRefreshFinalizationWithError:[self hasUnresolvedRefreshRestoration]?[self unresolvedRefreshRestorationError]:nil];
        });
    });
}
- (void)confirmRetainedEntries:(NSArray<SAPRefreshLedgerEntry *> *)entries toRestore:(NSMutableArray<SAPRefreshLedgerEntry *> *)toRestore verifyOnly:(NSArray<SAPRefreshLedgerEntry *> *)verifyOnly attempt:(NSUInteger)attempt {
    if(self.refreshFinalized)return;
    NSUInteger gen=self.refreshGeneration;
    NSTimeInterval delay=self.refreshVerifyDelay>0?self.refreshVerifyDelay:0.2;
    if(self.refreshTimer){dispatch_source_cancel(self.refreshTimer);self.refreshTimer=nil;}
    __weak SAPExportJob *weak=self;
    self.refreshTimer=SAPScheduleDeadline(dispatch_get_main_queue(),delay,^{
        SAPExportJob *job=weak;if(!job||job.refreshFinalized||gen!=job.refreshGeneration)return;
        NSMutableArray<NSString *> *uris=[NSMutableArray arrayWithCapacity:entries.count];
        NSMutableData *request=[NSMutableData data];
        for(SAPRefreshLedgerEntry *entry in entries){[uris addObject:entry.uri];[request appendData:SAPProtoBytes(1,[entry.uri dataUsingEncoding:NSUTF8StringEncoding])];}
        __block BOOL handled=NO;
        SAPCallReadOnlyService(@"spotify.offline_esperanto.proto.Offline",@"GetItems",request,^(NSData *data,NSString *error){
            runOnMain(^{
                if(handled||job.refreshFinalized||gen!=job.refreshGeneration)return;handled=YES;
                NSDictionary<NSString *,NSNumber *> *states=error.length?nil:parseRefreshTrackStates(data,uris);
                if(!states) {
                    for(SAPRefreshLedgerEntry *entry in entries)entry.restoreUnresolved=YES;
                    if(toRestore.count)[job restoreNext:0 entries:toRestore verifyOnly:verifyOnly];
                    else if(verifyOnly.count)[job verifyRestoredEntries:verifyOnly attempt:1];
                    else [job finishRefreshFinalizationWithError:SAPL(@"settings.pixie.export.refreshed_state_missing",@"Spotify did not return the refreshed download state.")];
                    return;
                }
                NSMutableArray<SAPRefreshLedgerEntry *> *stillRetained=[NSMutableArray array];
                for(SAPRefreshLedgerEntry *entry in entries) {
                    uint64_t current=states[entry.uri].unsignedLongLongValue;
                    if(current==0) {
                        if(!entry.addInvoked&&!entry.restoreAttempted&&(entry.removeAcked||entry.nativeResetAttempted))[toRestore addObject:entry];
                        else entry.restoreUnresolved=YES;
                    }else if(isRefreshActiveOrCompleteState(current))[stillRetained addObject:entry];
                    else entry.restoreUnresolved=YES;
                }
                if(stillRetained.count&&attempt+1<3) {
                    [job confirmRetainedEntries:stillRetained toRestore:toRestore verifyOnly:verifyOnly attempt:attempt+1];
                    return;
                }
                for(SAPRefreshLedgerEntry *entry in stillRetained)entry.restoreConfirmed=YES;
                if(toRestore.count)[job restoreNext:0 entries:toRestore verifyOnly:verifyOnly];
                else if(verifyOnly.count)[job verifyRestoredEntries:verifyOnly attempt:1];
                else [job finishRefreshFinalizationWithError:[job hasUnresolvedRefreshRestoration]?[job unresolvedRefreshRestorationError]:nil];
            });
        });
    });
}
- (void)restoreNext:(NSUInteger)index entries:(NSArray<SAPRefreshLedgerEntry *> *)entries verifyOnly:(NSArray<SAPRefreshLedgerEntry *> *)verifyOnly {
    if(self.refreshFinalized)return;
    if(index>=entries.count) {
        NSMutableArray<SAPRefreshLedgerEntry *> *pending=[NSMutableArray array];
        for(SAPRefreshLedgerEntry *entry in entries)if(entry.restoreAcked||entry.restoreOutcomeUnknown)[pending addObject:entry];
        [pending addObjectsFromArray:verifyOnly];
        if(pending.count)[self verifyRestoredEntries:pending attempt:0];
        else [self finishRefreshFinalizationWithError:[self hasUnresolvedRefreshRestoration]?[self unresolvedRefreshRestorationError]:nil];
        return;
    }
    SAPRefreshLedgerEntry *entry=entries[index];
    entry.restoreAttempted=YES;entry.restoreInFlight=YES;
    NSUInteger gen=self.refreshGeneration;__block BOOL handled=NO;
    SAPCallOfflineCommandOnceWithDisposition(@"AddDownload",SAPProtoBytes(2,[entry.uri dataUsingEncoding:NSUTF8StringEncoding]),^(NSData *data,NSString *error,SAPCommandInvocationDisposition disposition){
        runOnMain(^{
            if(handled||self.refreshFinalized||gen!=self.refreshGeneration)return;handled=YES;
            entry.restoreInFlight=NO;
            NSArray *fields=data?SAPProtoFields(data):nil;
            NSNumber *codeValue=fields?refreshProtoNumber(fields,1,0):nil;
            if(disposition==SAPCommandNotInvoked){entry.restoreInvoked=NO;entry.restoreUnresolved=YES;}
            else {
                entry.restoreInvoked=YES;
                if(codeValue&&codeValue.unsignedLongLongValue==0)entry.restoreAcked=YES;
                else if(codeValue){entry.restoreRejected=YES;entry.restoreRejectCode=codeValue.unsignedLongLongValue;entry.restoreUnresolved=YES;}
                else entry.restoreOutcomeUnknown=YES;
            }
            SAP_TRACE("export","key_refresh_restore_add",0,@{@"uri":entry.uri,@"invoked":@(disposition==SAPCommandInvoked),@"reply_received":@(codeValue!=nil),@"code":codeValue?:NSNull.null,@"error":error?:NSNull.null});
            [self restoreNext:index+1 entries:entries verifyOnly:verifyOnly];
        });
    });
}
- (void)verifyRestoredEntries:(NSArray<SAPRefreshLedgerEntry *> *)entries attempt:(NSUInteger)attempt {
    if(self.refreshFinalized)return;
    if(!entries.count){[self finishRefreshFinalizationWithError:[self hasUnresolvedRefreshRestoration]?[self unresolvedRefreshRestorationError]:nil];return;}
    NSMutableArray<NSString *> *uris=[NSMutableArray arrayWithCapacity:entries.count];
    NSMutableData *request=[NSMutableData data];
    for(SAPRefreshLedgerEntry *entry in entries){[uris addObject:entry.uri];[request appendData:SAPProtoBytes(1,[entry.uri dataUsingEncoding:NSUTF8StringEncoding])];}
    NSUInteger gen=self.refreshGeneration;__block BOOL handled=NO;
    SAPCallReadOnlyService(@"spotify.offline_esperanto.proto.Offline",@"GetItems",request,^(NSData *data,NSString *error){
        runOnMain(^{
            if(handled||self.refreshFinalized||gen!=self.refreshGeneration)return;handled=YES;
            NSDictionary<NSString *,NSNumber *> *states=error.length?nil:parseRefreshTrackStates(data,uris);
            NSMutableArray<SAPRefreshLedgerEntry *> *remaining=[NSMutableArray array];
            for(SAPRefreshLedgerEntry *entry in entries) {
                NSNumber *state=states[entry.uri];
                if(state&&isRefreshActiveOrCompleteState(state.unsignedLongLongValue))entry.restoreConfirmed=YES;
                else [remaining addObject:entry];
            }
            if(!remaining.count){[self finishRefreshFinalizationWithError:[self hasUnresolvedRefreshRestoration]?[self unresolvedRefreshRestorationError]:nil];return;}
            if(attempt+1>=3) {
                for(SAPRefreshLedgerEntry *entry in remaining)entry.restoreUnresolved=YES;
                NSString *err=!states?SAPL(@"settings.pixie.export.refreshed_state_missing",@"Spotify did not return the refreshed download state."):[self unresolvedRefreshRestorationError];
                [self finishRefreshFinalizationWithError:err];return;
            }
            NSTimeInterval delay=self.refreshVerifyDelay>0?self.refreshVerifyDelay:0.2;
            if(self.refreshTimer){dispatch_source_cancel(self.refreshTimer);self.refreshTimer=nil;}
            __weak SAPExportJob *weak=self;
            self.refreshTimer=SAPScheduleDeadline(dispatch_get_main_queue(),delay,^{
                SAPExportJob *job=weak;if(!job||job.refreshFinalized||gen!=job.refreshGeneration)return;
                [job verifyRestoredEntries:remaining attempt:attempt+1];
            });
        });
    });
}
- (void)refreshKeysForTracks:(NSArray<NSDictionary *> *)tracks {
    NSMutableOrderedSet<NSString *> *unique=[NSMutableOrderedSet orderedSet];
    for(NSDictionary *track in tracks){NSString *uri=track[@"uri"];if([uri isKindOfClass:NSString.class]&&uri.length)[unique addObject:uri];}
    NSArray<NSString *> *uris=unique.array;
    if(!uris.count){[self finish:nil error:SAPL(@"settings.pixie.export.no_valid_tracks",@"No valid tracks were resolved for export.")];return;}
    if(self.automaticKeyRefresh&&(self.temporaryCaptured||self.temporaryToken)){[self finish:nil error:SAPL(@"settings.pixie.export.original_unverified",@"Could not verify the original Spotify state.")];return;}
    self.refreshURIs=uris;self.refreshLedger=[NSMutableDictionary dictionaryWithCapacity:uris.count];self.refreshStarted=NSDate.timeIntervalSinceReferenceDate;
    [self status:SAPL(@"settings.pixie.export.check_original",@"Checking the original Spotify state before temporary preparation…")];
    NSMutableData *request=[NSMutableData data];
    for(NSString *uri in uris)[request appendData:SAPProtoBytes(1,[uri dataUsingEncoding:NSUTF8StringEncoding])];
    __block BOOL baselineHandled=NO;
    SAPCallReadOnlyService(@"spotify.offline_esperanto.proto.Offline",@"GetItems",request,^(NSData *data,NSString *error){
        runOnMain(^{
            if(baselineHandled||self.finished)return;baselineHandled=YES;
            NSDictionary<NSString *,NSNumber *> *states=error.length?nil:parseRefreshTrackStates(data,uris);
            if(!states){[self finish:nil error:error?:SAPL(@"settings.pixie.export.original_unverified",@"Could not verify the original Spotify state.")];return;}
            for(NSString *uri in uris) {
                SAPRefreshLedgerEntry *entry=[SAPRefreshLedgerEntry new];
                entry.uri=uri;entry.baselineVerified=YES;entry.baselineState=states[uri].unsignedLongLongValue;
                entry.preExistingDownload=(entry.baselineState==3&&!self.temporaryCaptured&&!self.temporaryToken);
                self.refreshLedger[uri]=entry;
                if(self.automaticKeyRefresh&&!entry.preExistingDownload){[self finish:nil error:SAPL(@"settings.pixie.export.original_unverified",@"Could not verify the original Spotify state.")];return;}
            }
            [self readBaselineContexts];
        });
    });
}
- (void)readBaselineContexts {
    __block BOOL handled=NO;
    SAPCallReadOnlyService(@"spotify.offline_esperanto.proto.Offline",@"GetContexts",SAPProtoBytes(1,SAPProtoInteger(1,1)),^(NSData *data,NSString *error){
        runOnMain(^{
            if(handled||self.finished)return;handled=YES;
            self.baselineContexts=error.length?nil:parseRefreshContexts(data);
            [self prepareRemoval];
        });
    });
}
- (void)prepareRemoval {
    [self status:SAPL(@"settings.pixie.export.remove_old",@"Requesting removal of the old offline copies…")];
    __weak SAPExportJob *weak=self;__block BOOL prepHandled=NO;
    SAPPrepareNativeOffline(^BOOL{SAPExportJob *job=weak;return job&&!atomic_load(&job->ended);},^(BOOL ready,NSString *reason){
        runOnMain(^{
            if(prepHandled||self.finished)return;prepHandled=YES;
            if(!ready){[self finish:nil error:reason?:SAPL(@"settings.pixie.export.download_preparation_failed",@"Spotify download preparation failed.")];return;}
            [self removeNext:0];
        });
    });
}
- (void)removeNext:(NSUInteger)index {
    if(self.finished)return;
    if(index>=self.refreshURIs.count){[self waitRemoved];return;}
    NSString *uri=self.refreshURIs[index];
    SAPRefreshLedgerEntry *entry=self.refreshLedger[uri];
    NSUInteger gen=self.refreshGeneration;
    dispatch_block_t sendRemove=^{
        if(self.finished){[self continueRefreshFinalization];return;}
        if(entry)entry.removeInFlight=YES;
        __block BOOL handled=NO;
        SAPCallOfflineCommandOnceWithDisposition(@"RemoveDownload",SAPProtoBytes(2,[uri dataUsingEncoding:NSUTF8StringEncoding]),^(NSData *data,NSString *error,SAPCommandInvocationDisposition disposition){
            runOnMain(^{
                if(handled||self.refreshFinalized||gen!=self.refreshGeneration)return;handled=YES;
                NSArray *fields=data?SAPProtoFields(data):nil;
                NSNumber *codeValue=fields?refreshProtoNumber(fields,1,0):nil;
                if(entry) {
                    entry.removeInFlight=NO;
                    if(disposition==SAPCommandNotInvoked)entry.removeInvoked=NO;
                    else {
                        entry.removeInvoked=YES;
                        if(codeValue&&codeValue.unsignedLongLongValue==0)entry.removeAcked=YES;
                        else if(codeValue)entry.removeRejected=YES;
                        else entry.removeOutcomeUnknown=YES;
                    }
                }
                SAP_TRACE("export","key_refresh_rpc_remove",0,@{@"uri":uri,@"invoked":@(disposition==SAPCommandInvoked),@"reply_received":@(codeValue!=nil),@"code":codeValue?:NSNull.null,@"error":error?:NSNull.null});
                if(self.finished){[self continueRefreshFinalization];return;}
                if(disposition!=SAPCommandInvoked||!codeValue||codeValue.unsignedLongLongValue!=0){[self finish:nil error:error?:SAPL(@"settings.pixie.export.removal_unconfirmed",@"Spotify did not confirm removal of the offline copy. Nothing was downloaded again.")];return;}
                [self removeNext:index+1];
            });
        });
    };
    if(!self.automaticKeyRefresh&&entry) {
        entry.removeInFlight=YES;__block BOOL resetHandled=NO;
        SAPResetEntityOffline(uri,^(BOOL attempted,NSString *why){
            runOnMain(^{
                if(resetHandled||self.refreshFinalized||gen!=self.refreshGeneration)return;resetHandled=YES;
                entry.removeInFlight=NO;
                if(attempted)entry.nativeResetAttempted=YES;
                SAP_TRACE("export","key_refresh_native_remove",0,@{@"uri":uri,@"attempted":@(attempted),@"reason":why?:NSNull.null});
                if(self.finished){[self continueRefreshFinalization];return;}
                sendRemove();
            });
        });
    }else sendRemove();
}
- (void)scheduleRefreshStep:(NSTimeInterval)delay block:(void (^)(void))block {
    if(self.finished)return;
    if(self.refreshTimer)dispatch_source_cancel(self.refreshTimer);
    self.refreshTimer=SAPScheduleDeadline(dispatch_get_main_queue(),delay,block);
}
- (void)waitRemoved {
    if(self.finished)return;
    NSMutableData *request=[NSMutableData data];
    for(NSString *uri in self.refreshURIs)[request appendData:SAPProtoBytes(1,[uri dataUsingEncoding:NSUTF8StringEncoding])];
    __weak SAPExportJob *weak=self;__block BOOL handled=NO;
    SAPCallReadOnlyService(@"spotify.offline_esperanto.proto.Offline",@"GetItems",request,^(NSData *data,NSString *error){
        runOnMain(^{
            if(handled||self.finished)return;handled=YES;
            NSArray *fields=data?SAPProtoFields(data):nil;NSMutableSet *held=[NSMutableSet set],*seen=[NSMutableSet set];
            if(!fields){[self finish:nil error:error?:SAPL(@"settings.pixie.export.removal_state_missing",@"Spotify did not return the removal state. Nothing was downloaded again.")];return;}
            for(NSDictionary *field in fields) {
                if([field[@"number"]unsignedIntValue]!=1||[field[@"wire"]unsignedIntValue]!=2)continue;
                NSArray *item=SAPProtoFields(field[@"value"]);
                NSString *uri=SAPProtoString(item,1);
                if(![self.refreshURIs containsObject:uri]||[seen containsObject:uri])continue;
                [seen addObject:uri];
                uint64_t state=SAPProtoNumber(item,2,0);
                if(isRefreshActiveOrCompleteState(state))[held addObject:uri];
            }
            BOOL timedOut=NSDate.timeIntervalSinceReferenceDate-self.refreshStarted>25;
            SAP_TRACE("export","key_refresh_removal_state",0,@{@"still_complete":@(held.count),@"requested":@(self.refreshURIs.count),@"timed_out":@(timedOut)});
            if(seen.count!=self.refreshURIs.count){
                if(timedOut){[self finish:nil error:SAPL(@"settings.pixie.export.removal_incomplete",@"Spotify did not report every requested removal. Nothing was downloaded again.")];return;}
                [self scheduleRefreshStep:1.5 block:^{[weak waitRemoved];}];return;
            }
            if(held.count&&timedOut){[self finish:nil error:SAPL(@"settings.pixie.export.copies_retained",@"Spotify kept the downloaded copies (another downloaded playlist or album may still hold them), so no new key could be issued. No files were shared.")];return;}
            if(held.count){
                if(!self.holdersChecked&&self.removalPolls++){[self releaseAlbumsHolding:held];return;}
                [self scheduleRefreshStep:1.5 block:^{[weak waitRemoved];}];return;
            }
            NSArray<NSString *> *albums=self.releasedAlbums.allKeys;NSString *albumError=[self restoreReleasedAlbums];
            if(albumError.length){[self finish:nil error:albumError];return;}
            self.refreshStarted=NSDate.timeIntervalSinceReferenceDate;
            [self confirmAlbumsRestored:albums];
        });
    });
}
// Spotify keeps a removed track downloaded while a downloaded album still lists it, and unseals the
// track's key only once nothing holds it. Such albums are released here and given back in full by
// restoreReleasedAlbums. Playlists are not: giving a long one back is not certain enough to do unasked.
- (void)releaseAlbumsHolding:(NSSet<NSString *> *)tracks {
    self.holdersChecked=YES;
    __weak SAPExportJob *weak=self;__block BOOL handled=NO;
    SAPCallReadOnlyService(@"spotify.offline_esperanto.proto.Offline",@"GetContexts",SAPProtoBytes(1,SAPProtoInteger(1,1)),^(NSData *data,NSString *error){
        runOnMain(^{
            if(handled||self.finished)return;handled=YES;
            NSDictionary<NSString *,NSDictionary *> *contexts=error.length?nil:parseRefreshContexts(data);
            NSMutableDictionary<NSString *,NSArray<NSString *> *> *albums=[NSMutableDictionary dictionary];
            BOOL releasable=contexts!=nil;
            for(NSString *uri in contexts) {
                NSArray<NSString *> *members=contexts[uri][@"members"];
                if([tracks containsObject:uri]||![tracks intersectsSet:[NSSet setWithArray:members]])continue;
                releasable=releasable&&[uri hasPrefix:@"spotify:album:"]&&uri.length==36&&[contexts[uri][@"state"]unsignedLongLongValue]==3;
                for(NSString *member in members)releasable=releasable&&[member hasPrefix:@"spotify:track:"]&&member.length==36;
                albums[uri]=members;
            }
            SAP_TRACE("export","key_refresh_holders",0,@{@"holders":albums.allKeys,@"releasable":@(releasable),@"error":error?:NSNull.null});
            if(!releasable){[self finish:nil error:SAPL(@"settings.pixie.export.copies_retained",@"Spotify kept the downloaded copies (another downloaded playlist or album may still hold them), so no new key could be issued. No files were shared.")];return;}
            // Adding such a track by itself would leave the user a separate download, and a like, they never made.
            for(NSArray<NSString *> *members in albums.allValues)for(NSString *uri in members) {
                SAPRefreshLedgerEntry *entry=self.refreshLedger[uri];
                if(self.baselineContexts&&!self.baselineContexts[uri]){entry.heldByAlbumOnly=YES;entry.preExistingDownload=NO;}
            }
            self.releasedAlbums=albums;
            for(NSString *uri in albums)SAPResetEntityOffline(uri,^(BOOL attempted,NSString *why){
                SAP_TRACE("export","key_refresh_album_released",0,@{@"uri":uri,@"attempted":@(attempted),@"reason":why?:NSNull.null});
            });
            if(albums.count)[self waitRemoved];else [self scheduleRefreshStep:1.5 block:^{[weak waitRemoved];}];
        });
    });
}
- (NSString *)restoreReleasedAlbums {
    NSDictionary<NSString *,NSArray<NSString *> *> *albums=self.releasedAlbums;self.releasedAlbums=nil;
    __block NSString *failure=nil;
    for(NSString *uri in albums)SAPMakeEntityAvailableOffline(uri,albums[uri],^(BOOL attempted,NSString *why){
        SAP_TRACE("export","key_refresh_album_restored",0,@{@"uri":uri,@"attempted":@(attempted),@"track_count":@(albums[uri].count),@"reason":why?:NSNull.null});
        if(!attempted)failure=why?:SAPL(@"settings.pixie.export.download_unconfirmed",@"Spotify did not confirm the download request. It was not sent again.");
    });
    return failure;
}
- (void)confirmAlbumsRestored:(NSArray<NSString *> *)albums {
    if(self.finished)return;
    if(!albums.count){[self addNext:0];return;}
    __weak SAPExportJob *weak=self;__block BOOL handled=NO;
    SAPCallReadOnlyService(@"spotify.offline_esperanto.proto.Offline",@"GetContexts",SAPProtoBytes(1,SAPProtoInteger(1,1)),^(NSData *data,NSString *error){
        runOnMain(^{
            if(handled||self.finished)return;handled=YES;
            NSDictionary<NSString *,NSDictionary *> *contexts=error.length?nil:parseRefreshContexts(data);
            BOOL restored=contexts!=nil;for(NSString *uri in albums)restored=restored&&contexts[uri]!=nil;
            if(restored){[self addNext:0];return;}
            if(NSDate.timeIntervalSinceReferenceDate-self.refreshStarted>25){[self finish:nil error:SAPL(@"settings.pixie.export.download_unconfirmed",@"Spotify did not confirm the download request. It was not sent again.")];return;}
            [self scheduleRefreshStep:1.5 block:^{[weak confirmAlbumsRestored:albums];}];
        });
    });
}
- (void)addNext:(NSUInteger)index {
    if(self.finished)return;
    if(index>=self.refreshURIs.count){self.commandRequested=YES;self.refreshStarted=NSDate.timeIntervalSinceReferenceDate;self.completeSamples=0;[self status:SAPL(@"settings.pixie.export.wait_requested",@"Waiting for Spotify to finish the requested downloads…")];[self waitKeys];return;}
    NSString *uri=self.refreshURIs[index];
    SAPRefreshLedgerEntry *entry=self.refreshLedger[uri];
    if(entry.heldByAlbumOnly){[self addNext:index+1];return;}
    NSUInteger gen=self.refreshGeneration;
    if(entry)entry.addInFlight=YES;
    __block BOOL handled=NO;
    SAPCallOfflineCommandOnceWithDisposition(@"AddDownload",SAPProtoBytes(2,[uri dataUsingEncoding:NSUTF8StringEncoding]),^(NSData *data,NSString *error,SAPCommandInvocationDisposition disposition){
        runOnMain(^{
            if(handled||self.refreshFinalized||gen!=self.refreshGeneration)return;handled=YES;
            NSArray *fields=data?SAPProtoFields(data):nil;
            NSNumber *codeValue=fields?refreshProtoNumber(fields,1,0):nil;
            uint64_t code=codeValue?codeValue.unsignedLongLongValue:1000;
            if(entry) {
                entry.addInFlight=NO;
                if(disposition==SAPCommandNotInvoked){entry.addInvoked=NO;}
                else {
                    entry.addInvoked=YES;
                    if(codeValue&&code==0)entry.addAcked=YES;
                    else if(codeValue)entry.addRejected=YES;
                    else entry.addOutcomeUnknown=YES;
                }
            }
            SAP_TRACE("export","key_refresh_rpc_add",0,@{@"uri":uri,@"invoked":@(disposition==SAPCommandInvoked),@"reply_received":@(codeValue!=nil),@"code":@(code),@"error":error?:NSNull.null});
            if(self.finished){[self continueRefreshFinalization];return;}
            if(disposition!=SAPCommandInvoked||!codeValue||code!=0) {
                NSString *msg=codeValue?[NSString stringWithFormat:SAPL(@"settings.pixie.export.redownload_rejected",@"Spotify did not accept the repeated download of a track (code %llu). No files were shared."),code]:(error?:SAPL(@"settings.pixie.export.download_unconfirmed",@"Spotify did not confirm the download request. It was not sent again."));
                [self finish:nil error:msg];return;
            }
            [self addNext:index+1];
        });
    });
}
- (void)waitKeys {
    if(self.finished)return;
    NSUInteger remaining=[self tracksMissingKeys].count;
    NSTimeInterval elapsed=NSDate.timeIntervalSinceReferenceDate-self.refreshStarted;
    SAP_TRACE("export","key_refresh_wait",0,@{@"tracks_without_key":@(remaining),@"elapsed_seconds":@(elapsed)});
    __weak SAPExportJob *weak=self;
    if(elapsed>240){[self finish:nil error:SAPL(@"settings.pixie.export.audio_timeout",@"Spotify did not provide complete readable audio within 4 minutes. Export stopped; no files were shared.")];return;}
    NSMutableData *request=[NSMutableData data];
    for(NSString *uri in self.refreshURIs)[request appendData:SAPProtoBytes(1,[uri dataUsingEncoding:NSUTF8StringEncoding])];
    __block BOOL handled=NO;
    SAPCallReadOnlyService(@"spotify.offline_esperanto.proto.Offline",@"GetItems",request,^(NSData *data,NSString *error){
        runOnMain(^{
            if(handled||self.finished)return;handled=YES;
            NSArray *fields=data?SAPProtoFields(data):nil;
            if(!fields){[self finish:nil error:error?:SAPL(@"settings.pixie.export.refreshed_state_missing",@"Spotify did not return the refreshed download state.")];return;}
            NSMutableSet *complete=[NSMutableSet set];
            for(NSDictionary *field in fields){
                if([field[@"number"]unsignedIntValue]!=1||[field[@"wire"]unsignedIntValue]!=2)continue;
                NSArray *item=SAPProtoFields(field[@"value"]);NSString *uri=SAPProtoString(item,1);
                if(![self.refreshURIs containsObject:uri])continue;
                uint64_t state=SAPProtoNumber(item,2,0);
                if(isRefreshActiveOrCompleteState(state))self.refreshLedger[uri].redownloadObserved=YES;
                if(state==1||state==7){self.refreshLedger[uri].redownloadErrorObserved=YES;self.refreshLedger[uri].redownloadObserved=NO;[self finish:nil error:SAPL(@"settings.pixie.export.refresh_download_error",@"Spotify reported an error downloading the refreshed track. No files were shared.")];return;}
                if(state==3)[complete addObject:uri];
            }
            // A callback or a fixed delay is not proof that the cache file is complete.
            if(complete.count==self.refreshURIs.count){
                if(++self.completeSamples>=2){[self status:SAPL(@"settings.pixie.export.check_audio",@"Checking the downloaded audio…")];[self writeFiles];return;}
            }else self.completeSamples=0;
            SAP_TRACE("export","key_refresh_download_state",0,@{@"complete_tracks":@(complete.count),@"requested_tracks":@(self.refreshURIs.count),@"tracks_without_observed_key":@(remaining),@"elapsed_seconds":@(elapsed)});
            [self status:[NSString stringWithFormat:SAPL(@"settings.pixie.export.complete_count",@"Spotify downloads: %lu / %lu complete"),(unsigned long)complete.count,(unsigned long)self.refreshURIs.count]];
            [self scheduleRefreshStep:1.5 block:^{[weak waitKeys];}];
        });
    });
}
- (BOOL)recoverMissingCachedKey:(NSDictionary *)track evidence:(NSDictionary *)evidence {
    if(self.finished||self.commandRequested||self.observingExisting||self.temporaryCaptured||self.temporaryToken||!SAPShouldRefreshCachedTrack(self.shareOnly,self.refreshAttempted,[self.confirmedDownloadedURIs containsObject:track[@"uri"]],evidence))return NO;
    self.refreshAttempted=YES;self.automaticKeyRefresh=YES;
    SAP_TRACE("export","confirmed_missing_key_refresh",0,@{@"uri":track[@"uri"],@"reason":evidence,@"downloaded_confirmed_twice":@YES,@"maximum_attempts":@1,@"source":@"user-authorized recovery for unreadable previously downloaded audio"});
    [self status:SAPL(@"settings.pixie.export.missing_key",@"The downloaded track has no usable export key. Downloading this track again…")];
    [self refreshKeysForTracks:@[track]];return YES;
}
- (void)writeFiles {
    if(self.deadline){dispatch_source_cancel(self.deadline);self.deadline=nil;}
    dispatch_async(exportWorkQueue(),^{@autoreleasepool {
        NSFileManager *fm=NSFileManager.defaultManager;NSURL *root=[[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"] isDirectory:YES] URLByAppendingPathComponent:@"Pixie Exports" isDirectory:YES];
        NSURL *folder=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[@"PixieExport-" stringByAppendingString:NSUUID.UUID.UUIDString]] isDirectory:YES];NSError *error=nil;
        if(![fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication} error:&error]){[self finish:nil error:error.localizedDescription];return;}
        NSMutableArray *files=[NSMutableArray array];NSMutableIndexSet *reused=[NSMutableIndexSet indexSet];NSString *failure=nil;NSUInteger number=0;BOOL cacheFailed=NO;NSDictionary *cacheEvidence=nil,*failedTrack=nil;
        dispatch_group_t conversions=dispatch_group_create();dispatch_semaphore_t window=dispatch_semaphore_create(SAPM4AConversionParallelLimit);
        NSProgress *conversionCancel=[NSProgress progressWithTotalUnitCount:1];__block NSString *conversionError=nil;
        for(NSDictionary *track in self.resolved){if(atomic_load(&self->ended)){failure=SAPAudioExportCancelledIdentifier;break;}++number;
            NSURL *existing=SAPExportLibraryExisting(root,track,self.format?:@"ogg");
            if(existing&&SAPExportValidExistingAudio(existing,track,self.format?:@"ogg",^BOOL{return atomic_load(&self->ended);})) {
                SAPAttachExportArtwork(existing,SAPExportShareMetadata(track,existing));
                [reused addIndex:files.count];[files addObject:existing];continue;
            }
            NSURL *trackFolder=[folder URLByAppendingPathComponent:[NSString stringWithFormat:@".track-%lu",(unsigned long)number] isDirectory:YES];
            if(![fm createDirectoryAtURL:trackFolder withIntermediateDirectories:YES attributes:nil error:nil]){failure=SAPL(@"settings.pixie.export.storage_failed",@"Could not create temporary audio storage.");break;}
            NSURL *url=nil;if(!SAPExportTrackFromCache(track,trackFolder,number,&url,&failure,&cacheEvidence,^BOOL{return atomic_load(&self->ended);})){cacheFailed=!atomic_load(&self->ended);failedTrack=track;failure=[NSString stringWithFormat:SAPL(@"settings.pixie.export.track_failed",@"%@\n%@\nExport stopped; no files will be shared."),track[@"name"],SAPAudioExportErrorText(failure)];break;}BOOL m4a=[self.format isEqual:@"m4a"]&&!self.deferM4AConversion;BOOL embedded=!m4a&&SAPExportEmbedArtwork(url,track,self.format,self.deferM4AConversion,^BOOL{return atomic_load(&self->ended);});
            if(embedded)SAPAttachExportArtwork(url,track[@"export_artwork"]);
            if(!m4a)SAP_TRACE("export","file_artwork_written",0,@{@"track_uri":track[@"uri"]?:@"",@"embedded":@(embedded),@"audio_reencoded":@NO});
            if(m4a) {
                NSURL *output=[[url URLByDeletingPathExtension]URLByAppendingPathExtension:@"m4a"];
                // Producer continues reading the next Ogg while this file encodes.
                // Bound queued/running conversions and temporary inputs as well.
                dispatch_semaphore_wait(window,DISPATCH_TIME_FOREVER);
                if(atomic_load(&self->ended)||conversionCancel.cancelled){dispatch_semaphore_signal(window);failure=SAPL(@"settings.pixie.export.conversion_cancelled",@"Audio conversion cancelled.");break;}
                dispatch_group_enter(conversions);
                NSUInteger itemNumber=number;
                dispatch_async(dispatch_get_main_queue(),^{[self status:[NSString stringWithFormat:SAPL(@"settings.pixie.export.converting_count",@"Converting to M4A: %lu / %lu"),(unsigned long)itemNumber,(unsigned long)self.resolved.count]];});
                SAPQueueM4AConversion(url,output,track,track[@"export_artwork"],^BOOL{return atomic_load(&self->ended)||conversionCancel.cancelled;},^(SAPM4AExportStatus code){
                    SAP_TRACE("export","m4a_conversion_finished",0,(@{@"track_uri":track[@"uri"]?:@"",@"status":@(code),@"target_bitrate_kbps":@320,@"encoder_limits_respected":@YES,@"audio_reencoded":@YES,@"parallel_limit":@(SAPM4AConversionParallelLimit)}));
                    if(code!=SAPM4AExportOK){@synchronized(conversionCancel){if(!conversionError)conversionError=code==SAPM4AExportCancelled?SAPAudioExportCancelledIdentifier:[NSString stringWithFormat:SAPL(@"settings.pixie.export.m4a_failed",@"M4A conversion failed (code %u). No files were shared."),(unsigned)code];}[conversionCancel cancel];}
                    dispatch_semaphore_signal(window);dispatch_group_leave(conversions);
                });
                url=output;
            }
            [files addObject:url];}
        if(failure)[conversionCancel cancel];
        dispatch_group_wait(conversions,DISPATCH_TIME_FOREVER);
        if(!failure)failure=conversionError;
        if(atomic_load(&self->ended))failure=SAPAudioExportCancelledIdentifier;
        BOOL audioFailed=cacheFailed&&!SAPExportEvidenceIsIOFailure(cacheEvidence);
        if(!failure&&!self.shareOnly) {
            NSMutableArray *published=[NSMutableArray array];
            for(NSUInteger i=0;i<files.count;i++) {
                if(atomic_load(&self->ended)){failure=SAPAudioExportCancelledIdentifier;break;}
                NSURL *file=[reused containsIndex:i]?files[i]:SAPExportLibraryPublish(files[i],root,self.resolved[i],&failure);
                if(!file)break;
                SAPAttachExportArtwork(file,SAPExportShareMetadata(self.resolved[i],file));
                [published addObject:file];
            }
            if(!failure)files=published;
        }
        if(failure){NSError *cleanup=nil;if(![fm removeItemAtURL:folder error:&cleanup])failure=[SAPAudioExportErrorText(failure) stringByAppendingFormat:SAPL(@"settings.pixie.export.cleanup_failed",@"\nCleanup failed: %@"),cleanup.localizedDescription];dispatch_async(dispatch_get_main_queue(),^{
            if(self.finished)return;
            if(self.shareOnly&&audioFailed&&!self.preparationStarted){
                [self prepareNativeDownload];
            }else if(audioFailed&&[self recoverMissingCachedKey:failedTrack evidence:cacheEvidence]){
                // The recovery callback owns the remaining export workflow.
            }else if(audioFailed && !self.refreshAttempted && self.confirmRefresh){
                SAP_TRACE("export","cache_attempt_before_refresh",0,@{@"validated":@NO,@"error":failure?:NSNull.null});
                [self requestKeyRefresh];
            }else [self finish:nil error:failure];
        });}else {
            if(self.shareOnly){for(NSUInteger i=0;i<files.count;i++)SAPAttachExportArtwork(files[i],SAPExportShareMetadata(self.resolved[i],files[i]));SAPRetainTemporaryAudioFiles(files,folder);}
            else [fm removeItemAtURL:folder error:nil];
            [self finish:files error:nil];
        }
    }});
}
@end
void SAPExportCurrentAudio(BOOL album,void (^completion)(NSArray<NSURL *> *,NSString *)) {
    SAPExportCurrentAudioWithProgress(album,nil,completion);
}
void SAPExportCurrentAudioWithProgress(BOOL album,void (^progress)(NSString *),void (^completion)(NSArray<NSURL *> *,NSString *)) {
    SAPExportCurrentAudioWithKeyRefresh(album,progress,nil,completion);
}
void SAPExportCurrentAudioWithKeyRefresh(BOOL album,void (^progress)(NSString *),void (^confirmRefresh)(NSUInteger,void (^)(BOOL)),void (^completion)(NSArray<NSURL *> *,NSString *)) {
    NSDictionary *current=SAPCurrentExportTrack();NSString *uri=current[album?@"album_uri":@"uri"];
    SAPStartAudioExportURI(uri,current[@"name"],NO,progress,confirmRefresh,completion);
}
@interface SAPPendingExportAttempt:NSObject
@property(nonatomic,copy) NSString *uri,*name,*format;
@property(nonatomic) BOOL shareOnly,deferConversion,globalCancel,cancelled,finished;
@property(nonatomic) NSUInteger waits;
@property(nonatomic,copy) void (^progress)(NSString *);
@property(nonatomic,copy) void (^confirmRefresh)(NSUInteger,void (^)(BOOL));
@property(nonatomic,copy) void (^completion)(NSArray<NSURL *> *,NSString *);
@property(nonatomic,strong) dispatch_source_t retryTimer;
@property(nonatomic,weak) SAPExportJob *ownedJob;
- (void)tryAdmit;
- (void)cancel;
@end
static NSMutableArray<SAPPendingExportAttempt *> *pendingExportAttempts;
static NSTimeInterval exportCleanupRetryInterval=0.3;
@implementation SAPPendingExportAttempt
- (void)cancel {
    runOnMain(^{
        if(self.cancelled)return;
        self.cancelled=YES;
        if(self.retryTimer){dispatch_source_cancel(self.retryTimer);self.retryTimer=nil;}
        [pendingExportAttempts removeObject:self];
        SAPExportJob *owned=self.ownedJob;
        if(owned) {
            if(!owned.finished)[owned finish:nil error:SAPAudioExportCancelledIdentifier];
            return;
        }
        if(!self.finished) {
            self.finished=YES;
            void (^reply)(NSArray<NSURL *> *,NSString *)=self.completion;
            self.completion=nil;self.progress=nil;self.confirmRefresh=nil;
            if(reply)dispatch_async(dispatch_get_main_queue(),^{reply(nil,SAPAudioExportCancelledIdentifier);});
        }
    });
}
- (void)tryAdmit {
    if(self.cancelled||self.finished)return;
    if(atomic_load(&exporting)&&activeJob.finished&&self.waits<100) {
        // A cancelled job gives Spotify's downloads back before it releases the exporter; wait for that.
        self.waits++;
        if(!pendingExportAttempts)pendingExportAttempts=[NSMutableArray array];
        if(![pendingExportAttempts containsObject:self])[pendingExportAttempts addObject:self];
        if(self.retryTimer){dispatch_source_cancel(self.retryTimer);self.retryTimer=nil;}
        NSTimeInterval delay=exportCleanupRetryInterval>0?exportCleanupRetryInterval:0.3;
        self.retryTimer=SAPScheduleDeadline(dispatch_get_main_queue(),delay,^{
            self.retryTimer=nil;
            [self tryAdmit];
        });
        return;
    }
    [pendingExportAttempts removeObject:self];
    void (^reply)(NSArray<NSURL *> *,NSString *)=self.completion;
    void (^progress)(NSString *)=self.progress;
    void (^confirmRefresh)(NSUInteger,void (^)(BOOL))=self.confirmRefresh;
    self.completion=nil;self.progress=nil;self.confirmRefresh=nil;self.finished=YES;
    if(atomic_exchange(&exporting,true)){if(reply)reply(nil,SAPAudioExportBusyIdentifier);return;}
    BOOL album=[self.uri hasPrefix:@"spotify:album:"];
    SAP_TRACE("export","audio_export_requested",0,@{@"album":@(album),@"native_download_preparation":@YES,@"direct_cache_write_requested":@NO});
    SAPExportJob *job=[SAPExportJob new];activeJob=job;self.ownedJob=job;
    job.completion=reply;job.progress=progress;job.confirmRefresh=confirmRefresh;job.targetURI=self.uri;job.resolved=[NSMutableArray array];job.name=self.name?:@"Track";job.format=self.format?:SAPAudioExportFormat();job.deferM4AConversion=self.deferConversion;job.shareOnly=self.shareOnly;
    if(!self.uri){[job finish:nil error:SAPL(@"settings.pixie.export.play_first",@"Start a music track on this iPhone first.")];return;}
    __weak SAPExportJob *weak=job;job.deadline=SAPScheduleDeadline(dispatch_get_main_queue(),120,^{[weak finish:nil error:SAPL(@"settings.pixie.export.metadata_timeout",@"Metadata timed out. Nothing was exported; you can retry.")];});
    if(album)SAPFetchExportAlbumMetadata(self.uri,^(NSDictionary *metadata,NSString *error){if(job.finished)return;if(!metadata){[job finish:nil error:error];return;}job.tracks=metadata[@"tracks"];job.name=metadata[@"name"];[job resolveNext];});
    else {job.tracks=@[@{@"uri":self.uri}];[job resolveNext];}
}
@end
static dispatch_block_t SAPStartAudioExportWithOptions(NSString *uri,NSString *name,BOOL shareOnly,NSString *format,BOOL deferConversion,BOOL globalCancel,void (^progress)(NSString *),void (^confirmRefresh)(NSUInteger,void (^)(BOOL)),void (^completion)(NSArray<NSURL *> *,NSString *)) {
    NSCAssert(NSThread.isMainThread,@"Export must be requested from the main thread");
    SAPPendingExportAttempt *attempt=[SAPPendingExportAttempt new];
    attempt.uri=uri;attempt.name=name;attempt.shareOnly=shareOnly;attempt.format=format;
    attempt.deferConversion=deferConversion;attempt.globalCancel=globalCancel;
    attempt.progress=progress;attempt.confirmRefresh=confirmRefresh;attempt.completion=completion;
    [attempt tryAdmit];
    return ^{[attempt cancel];};
}
static void SAPStartAudioExportURI(NSString *uri,NSString *name,BOOL shareOnly,void (^progress)(NSString *),void (^confirmRefresh)(NSUInteger,void (^)(BOOL)),void (^completion)(NSArray<NSURL *> *,NSString *)) {
    SAPStartAudioExportWithOptions(uri,name,shareOnly,nil,NO,YES,progress,confirmRefresh,completion);
}
dispatch_block_t SAPExportAudioURIForBatch(NSString *uri,NSString *format,void (^progress)(NSString *),void (^completion)(NSArray<NSURL *> *,NSString *)) {
    BOOL valid=[uri isKindOfClass:NSString.class]&&[uri hasPrefix:@"spotify:track:"]&&uri.length==36&&[@[@"m4a",@"ogg"]containsObject:format];
    if(!valid){if(completion)completion(nil,SAPL(@"settings.pixie.export.invalid_format",@"Invalid track or export format."));return nil;}
    return SAPStartAudioExportWithOptions(uri,nil,YES,format,YES,NO,progress,nil,completion);
}
void SAPExportAudioURI(NSString *uri,void (^progress)(NSString *),void (^completion)(NSArray<NSURL *> *,NSString *)) {
    BOOL valid=[uri isKindOfClass:NSString.class]&&([uri hasPrefix:@"spotify:track:"]||[uri hasPrefix:@"spotify:album:"])&&uri.length==36;
    if(!valid){if(completion)completion(nil,SAPL(@"settings.pixie.export.unsupported_entity",@"Only Spotify tracks and albums can be exported as files."));return;}
    SAPStartAudioExportURI(uri,nil,YES,progress,nil,completion);
}
void SAPClearAudioExports(void (^completion)(BOOL,NSString *)) {
    SAPCancelAudioExport();
    dispatch_async(exportWorkQueue(),^{@autoreleasepool{NSString *error=nil;BOOL ok=SAPExportLibraryClear(exportLibraryRoot(),&error);dispatch_async(dispatch_get_main_queue(),^{if(completion)completion(ok,error);});}});
}
void SAPCancelAudioExport(void) {
    void (^cancel)(void)=^{
        for(SAPPendingExportAttempt *attempt in [pendingExportAttempts copy])
            if(attempt.globalCancel)[attempt cancel];
        SAPExportJob *job=activeJob;if(job&&!job.finished)[job finish:nil error:SAPAudioExportCancelledIdentifier];
    };
    if(NSThread.isMainThread)cancel();else dispatch_async(dispatch_get_main_queue(),cancel);
}
NSDictionary *SAPTrackExportReport(void){NSMutableDictionary *report=[SAPExportKeyStoreReport() mutableCopy];[report addEntriesFromDictionary:@{@"native_cache_mapping":SAPNativeCacheMapReport(),@"cache_storage_contexts":SAPCacheStorageKeyReport(),@"cache_container_reader":@"validated native header and complete block table before audio validation",@"native_boundaries":SAPExportObservationReport(),@"active":@(atomic_load(&exporting)),@"download_monitor":@"album contexts or individual track items; two complete samples required",@"no_start_timeout_seconds":@30,@"artwork":@"embedded JPEG front cover: M4A iTunes metadata or Ogg METADATA_BLOCK_PICTURE; up to 640 pixels",@"supported_audio":@"complete Ogg Vorbis; optional M4A conversion",@"export_format":SAPAudioExportFormat(),@"cache_index":SAPExportCacheIndexReport(),@"key_vault":SAPExportKeyVaultReport(),@"key_storage":@"bounded process cache and device-only Keychain, scoped to installation and native storage namespace; never logged or shared",@"media_decode":@"bounded candidate list (key/IV/counter/skip); full Ogg validation decides",@"export_directory":@"Documents/Pixie Exports",@"process_id":@(NSProcessInfo.processInfo.processIdentifier),@"cipher_caller_diagnostics":@"bounded scalar caller/length observations while Diagnostics is enabled; no media key is read by this diagnostic",@"runtime_verified":@NO}];return report;}
