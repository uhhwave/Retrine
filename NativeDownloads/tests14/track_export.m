#import <Foundation/Foundation.h>
#import "../src/Generated/CacheStorageLayout.h"
NSString *SAPExportTestHome;
#define SAP_EXPORT_TESTING 1
#import "../src/Export/TrackExport.m"
#import "../src/Export/ExportKeyStore.m"
#import "../src/Export/TrackCacheExport.m"
NSDictionary *SAPExportObservationReport(void){return @{@"test_fixture":@YES};}
static BOOL traceActive;
static NSMutableArray *traceEvents;
BOOL SAPTraceIsActive(void){return traceActive;}
SAPTraceID SAPTraceCurrentOperation(void){return 0;}
static uint64_t testGeneration=1;
uint64_t SAPTraceGeneration(void){return testGeneration;}
void SAPTraceEvent(const char *category,const char *stage,SAPTraceID op,NSDictionary *facts){NSCAssert(traceActive,@"diagnostics emitted while disabled");[traceEvents addObject:@{@"category":@(category),@"stage":@(stage),@"facts":facts}];}
void SAPTraceEventAtGeneration(const char *category,const char *stage,SAPTraceID op,NSDictionary *facts,uint64_t generation){if(traceActive&&generation==SAPTraceGeneration())SAPTraceEvent(category,stage,op,facts);}
dispatch_block_t SAPLoadExportArtwork(NSString *uri,void (^completion)(NSDictionary *)){dispatch_async(dispatch_get_main_queue(),^{completion(nil);});return ^{};}
NSDictionary *SAPCurrentExportTrack(void){return @{};}
void SAPFetchExportAlbumMetadata(NSString *uri,void (^completion)(NSDictionary *,NSString *)){completion(nil,@"fixture");}
void SAPInvokeServiceOnce(NSString *service,NSString *method,NSData *payload,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){reply(nil,@"fixture",SAPCommandNotInvoked);}
#ifndef SAP_EXPORT_WORKFLOW_TEST
static NSUInteger testOfflineCommands,testPrepareCalls;
void SAPCallReadOnlyService(NSString *service,NSString *method,NSData *payload,void (^completion)(NSData *,NSString *)){completion(nil,@"fixture");}
void SAPCallOfflineCommandOnce(NSString *method,NSData *payload,void (^completion)(NSData *,NSString *)){testOfflineCommands++;completion(nil,@"fixture");}
void SAPCallOfflineCommandOnceWithDisposition(NSString *method,NSData *payload,void (^completion)(NSData *,NSString *,SAPCommandInvocationDisposition)){testOfflineCommands++;completion(nil,@"fixture",SAPCommandNotInvoked);}
void SAPPrepareNativeOffline(BOOL (^requested)(void),void (^completion)(BOOL,NSString *)){testPrepareCalls++;completion(NO,@"fixture");}
void SAPResetEntityOffline(NSString *uri,void (^reply)(BOOL,NSString *)){reply(YES,nil);}
#endif
void SAPMakeEntityAvailableOffline(NSString *uri,NSArray<NSString *> *tracks,void (^reply)(BOOL,NSString *)) {
    SAPCallOfflineCommandOnce(@"AddDownload",SAPProtoBytes(2,[uri dataUsingEncoding:NSUTF8StringEncoding]),^(NSData *data,NSString *error){
        reply(data && SAPProtoNumber(SAPProtoFields(data),1,0)==0,error);
    });
}
static int keepTwoBlocks(void *value){NSUInteger *polls=value;return (*polls)++<2;}
static NSData *fixture(void){return [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:getenv("SAP_OGG_FIXTURE")]];}
static NSString *cachePath(NSData *id,NSString *root){NSString *s=hex(id);return [[SAPExportTestHome stringByAppendingPathComponent:root] stringByAppendingPathComponent:[NSString stringWithFormat:@"%@/%@.file",[s substringToIndex:2],s]];}
static void store(NSString *path,NSData *data){[NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];NSCAssert([data writeToFile:path atomically:YES],@"fixture write");}
#ifndef SAP_EXPORT_WORKFLOW_TEST
static NSUInteger testFstatCallCount,testFstatFailOnCall;
static int testFstatHook(int fd,struct stat *st) {
    if(testFstatFailOnCall&&++testFstatCallCount==testFstatFailOnCall){errno=EIO;return -1;}
    return fstat(fd,st);
}
int main(void){@autoreleasepool {
    SAPExportTestHome=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSMutableDictionary *protectedDisk=[NSMutableDictionary dictionary];
    SAPVaultSetBackendForTesting(^BOOL(NSString *name,NSData *value){protectedDisk[name]=value;return YES;},^NSData *(NSString *name){return protectedDisk[name];});

    NSURL *folder=[NSURL fileURLWithPath:[SAPExportTestHome stringByAppendingPathComponent:@"out"]];[NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    uint8_t file[20]={1},key[16]={2};NSData *identifier=[NSData dataWithBytes:file length:20];
    uint8_t descriptor[24]={0},owner[0xd0]={0};memcpy(descriptor+4,file,20);uintptr_t p=(uintptr_t)descriptor;memcpy(owner+0xc8,&p,8);
    uintptr_t wrapper[2]={0,(uintptr_t)owner},functor[1]={(uintptr_t)wrapper},storage=(uintptr_t)functor;uint64_t r[20]={0};r[0]=(uintptr_t)&storage;r[1]=(uintptr_t)key;
    SAPExportObserveOfflineSuccess(r,0);
    uint8_t streamCapture[28]={0};memcpy(streamCapture+8,file,20);uintptr_t streamStorage=(uintptr_t)streamCapture;r[0]=(uintptr_t)&streamStorage;
    SAPExportObserveStreamSuccess(r,0);NSCAssert([SAPTrackExportReport()[@"stream_key_callbacks_stored"]unsignedLongLongValue]==1,@"stream success not captured");
    uint8_t copied[16];NSCAssert(SAPExportKeyStoreCopyKey(identifier,copied)&&!memcmp(copied,key,16),@"native success association");
    uint8_t blob[28];for(unsigned i=0;i<sizeof(blob);i++)blob[i]=(uint8_t)(0x60+i);
    uint64_t blobFrame[20]={1,(uintptr_t)file,(uintptr_t)blob};SAPExportObserveMediaKeyBlob(blobFrame,0x100000000);
    uint8_t copiedBlob[28];NSCAssert(SAPExportKeyStoreCopyBlob(identifier,copiedBlob)&&!memcmp(copiedBlob,blob,28),@"media key blob association");
    NSCAssert([SAPTrackExportReport()[@"media_key_blobs_stored"]unsignedLongLongValue]==1,@"blob counter");
    // The protected 28-byte value and later success callbacks must not replace
    // the actual native unsealing result for this file identifier.
    SAPExportRegisterFrame unsealFrame={0};
    uintptr_t nativeSavedFrame[4]={(uintptr_t)file,0,0,0x100000000ULL+0x20fd5d8};
    unsealFrame.x[29]=(uintptr_t)&nativeSavedFrame[2];
    memcpy(unsealFrame.q[0],key,16);
    uint8_t protectedCandidate[16];memset(protectedCandidate,0xa7,16);
    storeKey(file,protectedCandidate);
    SAPExportObserveUnsealedMediaKey(&unsealFrame,0x100000000);
    NSCAssert(SAPExportKeyStoreCopyKey(identifier,copied)&&!memcmp(copied,key,16),@"unsealed key/file association failed");
    storeKey(file,protectedCandidate);
    NSCAssert(SAPExportKeyStoreCopyKey(identifier,copied)&&!memcmp(copied,key,16),@"protected callback overwrote unsealed key");
    memcpy(unsealFrame.q[0],protectedCandidate,16);nativeSavedFrame[3]++;
    SAPExportObserveUnsealedMediaKey(&unsealFrame,0x100000000);
    unsealFrame.x[29]=1;SAPExportObserveUnsealedMediaKey(&unsealFrame,0x100000000);
    NSCAssert(SAPExportKeyStoreCopyKey(identifier,copied)&&!memcmp(copied,key,16),@"invalid caller/frame replaced key");
    NSCAssert([SAPTrackExportReport()[@"native_unsealed_keys_observed"]unsignedIntValue]==1,@"unseal count");
    NSCAssert([SAPTrackExportReport()[@"native_unsealed_scope_rejections"]unsignedIntValue]==2,@"scope rejection count");
    // Discovery observes scalar shapes even with an unreadable key pointer.
    // It emits once per caller, is bounded, resets with diagnostics, and is off
    // entirely while Diagnostics is disabled.
    uint8_t key24[24];for(unsigned i=0;i<sizeof(key24);i++)key24[i]=(uint8_t)(0x30+i);
    uint64_t key24Frame[31]={0};key24Frame[1]=(uintptr_t)key24;key24Frame[2]=24;key24Frame[30]=0x100000000ULL+0x7970fe8;
    SAPObserveCacheStorageKey(key24Frame,0x100000000);
    uint8_t recentKey[24],recentContext[64],recentLength[1];NSCAssert(SAPCopyRecentMediaKeys24(recentKey,recentContext,recentLength,1)==1&&!memcmp(recentKey,key24,24),@"24-byte media key capture");
    uint64_t cipherFrame[31]={0};cipherFrame[1]=1;cipherFrame[2]=16;cipherFrame[30]=0x2000;
    traceEvents=[NSMutableArray array];traceActive=NO;
    SAPObserveCacheStorageKey(cipherFrame,0x1000);NSCAssert(!traceEvents.count,@"cipher diagnostics ran while disabled");
    traceActive=YES;SAPObserveCacheStorageKey(cipherFrame,0x1000);SAPObserveCacheStorageKey(cipherFrame,0x1000);
    NSCAssert(traceEvents.count==1,@"cipher caller was not deduplicated");
    NSDictionary *cipherFacts=traceEvents[0][@"facts"];
    NSCAssert(![cipherFacts[@"key_bytes_read"]boolValue]&&![cipherFacts[@"track_association_proven"]boolValue],@"cipher observation overstated evidence");
    for(unsigned i=0;i<40;i++){cipherFrame[30]=0x3000+i*4;SAPObserveCacheStorageKey(cipherFrame,0x1000);}
    NSCAssert(traceEvents.count==32,@"cipher caller observations were not bounded");
    testGeneration++;cipherFrame[30]=0x2000;SAPObserveCacheStorageKey(cipherFrame,0x1000);
    NSCAssert(traceEvents.count==33,@"new diagnostic generation did not refresh coverage");
    traceActive=NO;traceEvents=nil;
    NSData *plain=fixture();NSCAssert(plain.length>0,@"fixture missing");
    uint8_t cacheOwner[0x244]={0},cacheDescriptor[24]={0};memcpy(cacheDescriptor,file,20);cacheDescriptor[20]=7;cacheDescriptor[22]=0x34;cacheDescriptor[23]=0x12;
    uint8_t *image=calloc(1,0x1daf100);const uint8_t mapGuard[]={0x00,0x8c,0xc0,0x3d,0xe0,0x03,0x80,0x3d,0x08,0x40,0x42,0xb9,0xe8,0x13,0x00,0xb9,0x20,0x00,0xc0,0x3d};memcpy(image+0x1daf0e0,mapGuard,sizeof(mapGuard));
    uint64_t cacheFrame[2]={(uintptr_t)cacheOwner,(uintptr_t)cacheDescriptor};SAPNativeCacheObserve(cacheFrame,(uintptr_t)image);free(image);
    // The vault has dropped this file's namespace; a key unsealed now is still saved under it.
    NSString *space=SAPNativeCacheNamespace(identifier),*savedName=[NSString stringWithFormat:@"media/%@/%@",space,hex(identifier)];
    NSCAssert([space isEqual:SAPNativeCacheCandidates(identifier)[0][@"namespace_id_hex"]]&&!SAPNativeCacheNamespace([NSMutableData dataWithLength:20]),@"memory namespace lookup");
    SAPVaultResetMemoryForTesting();storeKeyWithOrigin(file,protectedCandidate,YES);SAPVaultDrainForTesting();
    NSCAssert([protectedDisk[savedName]isEqual:[NSData dataWithBytes:protectedCandidate length:16]],@"unsealed key lost with its dropped namespace");
    storeKeyWithOrigin(file,key,YES);SAPVaultDrainForTesting();
    NSString *digest=SAPNativeCacheCandidates(identifier)[0][@"cache_id_hex"];
    NSString *path=[[SAPExportTestHome stringByAppendingPathComponent:@"Library/Caches/VolatileCache"]stringByAppendingPathComponent:[NSString stringWithFormat:@"%@/%@.file",[digest substringToIndex:2],digest]];NSString *source=[SAPExportTestHome stringByAppendingPathComponent:@"plain"],*encrypted=[SAPExportTestHome stringByAppendingPathComponent:@"cipher"];store(source,plain);
    FILE *in=fopen(source.fileSystemRepresentation,"rb"),*out=fopen(encrypted.fileSystemRepresentation,"wb");NSCAssert(transform(in,out,key),@"encrypt");fclose(in);fclose(out);NSData *cipher=[NSData dataWithContentsOfFile:encrypted];store(path,cipher);
    NSDictionary *track=@{@"uri":@"spotify:track:0123456789012345678901",@"files":@[identifier],@"duration_ms":@10000,@"name":@"Test / track"};NSURL *result=nil;NSString *error=nil;
    // Review regression: cancelled workers stop within bounded I/O chunks.
    FILE *large=tmpfile(),*partial=tmpfile();NSMutableData *largeBytes=[NSMutableData dataWithLength:1024*1024];
    NSCAssert(large && partial,@"tmpfile");fwrite(largeBytes.bytes,1,largeBytes.length,large);rewind(large);
    __block NSUInteger copyChecks=0;
    NSCAssert(!transformCancellable(large,partial,NULL,^BOOL{return copyChecks++>=2;}),@"copy ignored cancellation");
    NSCAssert(ftello(partial)<(off_t)largeBytes.length,@"cancelled copy processed entire input");
    rewind(large);fclose(partial);partial=tmpfile();NSCAssert(partial,@"tmpfile");SAPMediaVariant cancelVariant={.keyLength=16};NSUInteger decryptChecks=0;
    NSCAssert(!SAPMediaDecryptFileCancellable(large,partial,&cancelVariant,keepTwoBlocks,&decryptChecks),@"decrypt ignored cancellation");
    NSCAssert(ftello(partial)<(off_t)largeBytes.length,@"cancelled decrypt processed entire input");fclose(large);fclose(partial);
    __block NSUInteger workerChecks=0;NSURL *cancelledResult=nil;NSString *cancelledError=nil;
    NSCAssert(!SAPExportTrackFromCache(track,folder,99,&cancelledResult,&cancelledError,NULL,^BOOL{return workerChecks++>=2;}),@"worker ignored cancellation");
    NSCAssert(!cancelledResult && [cancelledError containsString:@"cancelled"],@"cancelled worker reported cache/key failure");
    __block BOOL midWorkerCancelled=NO;NSString *midWorkerError=nil;NSDictionary *midWorkerEvidence=nil;
    NSURL *midWorkerResult=nil;NSString *workingPath=[folder URLByAppendingPathComponent:@".working"].path;
    NSCAssert(!SAPExportTrackFromCache(track,folder,100,&midWorkerResult,&midWorkerError,&midWorkerEvidence,^BOOL{
        midWorkerCancelled=midWorkerCancelled || [[NSFileManager.defaultManager attributesOfItemAtPath:workingPath error:nil][NSFileSize]unsignedLongLongValue]>0;
        return midWorkerCancelled;
    }),@"mid-candidate cancellation was ignored");
    NSCAssert(midWorkerCancelled && !midWorkerResult && !midWorkerEvidence && [midWorkerError containsString:@"cancelled"],@"mid-candidate cancel became missing key/cache failure");
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:workingPath],@"mid-candidate cancel left working scratch");
    NSCAssert([[NSData dataWithContentsOfFile:path]isEqual:cipher],@"cancel changed Spotify cache");
    NSCAssert(exportTrack(track,folder,1,&result,&error,NULL),@"encrypted volatile export: %@",error);
    NSCAssert([[NSData dataWithContentsOfURL:result]isEqual:[plain subdataWithRange:NSMakeRange(167,plain.length-167)]],@"payload changed");NSCAssert([[NSData dataWithContentsOfFile:path]isEqual:cipher],@"cache changed");
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:cachePath(identifier,@"Library/Caches/VolatileCache")],@"hashed path test accidentally used raw ID");
    NSData *originalExport=[NSData dataWithContentsOfURL:result];
    NSCAssert(!embedExportArtwork(result,track),@"missing artwork should keep valid audio");
    NSCAssert([[NSData dataWithContentsOfURL:result]isEqual:originalExport],@"missing art changed audio");
    const uint8_t jpegBytes[]={0xff,0xd8,0xff,0xd9};
    NSMutableDictionary *withArt=[track mutableCopy];withArt[@"export_artwork"]=@{@"jpeg":[NSData dataWithBytes:jpegBytes length:4],@"width":@640,@"height":@640};
    NSCAssert(!SAPExportEmbedArtwork(result,withArt,@"m4a",YES,nil),@"intermediate Ogg must not embed JPEG before M4A");
    NSCAssert([[NSData dataWithContentsOfURL:result]isEqual:originalExport],@"deferred M4A unnecessarily rewrote Ogg");
    FILE *validation=fopen(result.path.fileSystemRepresentation,"rb");NSUInteger validationChecks=0;uint64_t validationOffset=0,validationLength=0;SAPOggExportDiagnostics cancelledValidation={0};
    NSCAssert(!SAPValidateOggExportDetailedCancellable(validation,10000,&validationOffset,&validationLength,&cancelledValidation,keepTwoBlocks,&validationChecks),@"validator ignored cancellation");
    NSCAssert(cancelledValidation.status==SAPOggExportInspectionCancelled,@"validator hid cancellation");fclose(validation);
    NSCAssert(embedExportArtwork(result,withArt),@"production artwork replacement failed");
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:[result.path stringByAppendingString:@".artwork-tmp"]],@"artwork scratch file leaked");
    FILE *tagged=fopen(result.path.fileSystemRepresentation,"rb");uint64_t taggedAt=0,taggedLength=0;
    NSCAssert(SAPValidateOggExport(tagged,10000,&taggedAt,&taggedLength)&&taggedAt==0,@"tagged output invalid");fclose(tagged);
    NSData *taggedAudio=[NSData dataWithContentsOfURL:result];withArt[@"export_artwork"]=@{@"jpeg":[NSData dataWithBytes:"bad" length:3],@"width":@640,@"height":@640};
    NSCAssert(!embedExportArtwork(result,withArt),@"invalid art accepted");
    NSCAssert([[NSData dataWithContentsOfURL:result]isEqual:taggedAudio],@"invalid art destroyed export");

    [NSFileManager.defaultManager removeItemAtPath:path error:nil];NSString *persistent=cachePath(identifier,@"Library/Application Support/PersistentCache/Storage");store(persistent,plain);
    __block BOOL snapshotReady=NO;
    NSCAssert(SAPExportTrackFromCache(track,folder,2,&result,&error,NULL,^BOOL{
        if(!snapshotReady&&[[NSFileManager.defaultManager attributesOfItemAtPath:workingPath error:nil][NSFileSize]unsignedLongLongValue]==plain.length) {
            snapshotReady=YES;
            NSCAssert(truncate(persistent.fileSystemRepresentation,0)==0,@"could not simulate cache eviction");
        }
        return NO;
    }),@"plaintext persistent export");
    NSCAssert(snapshotReady&&[[NSData dataWithContentsOfURL:result]isEqual:[plain subdataWithRange:NSMakeRange(167,plain.length-167)]],@"live cache was not snapshotted");
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:workingPath],@"physical snapshot retained");
    store(persistent,plain);
    traceActive=YES;traceEvents=[NSMutableArray array];
    NSCAssert(exportTrack(track,folder,4,&result,&error,NULL),@"export with diagnostic details");
    BOOL sawDetails=NO;
    for(NSDictionary *event in traceEvents)if([event[@"stage"]isEqual:@"cache_candidate_validated"]&&[event[@"facts"][@"complete_ogg_validated"]boolValue]){
        NSDictionary *facts=event[@"facts"];sawDetails=YES;
        NSCAssert([facts[@"validation_status"]isEqual:@"ok"]&&[facts[@"pages_validated"]unsignedLongLongValue]>0,@"missing validation evidence");
        NSCAssert([facts[@"stream_offset"]unsignedLongLongValue]==167&&[facts[@"input_bytes"]unsignedLongLongValue]==plain.length,@"incorrect validation size/offset");
        NSCAssert(![facts[@"key_in_log"]boolValue]&&!facts[@"key_bytes"],@"key material in validation report");
    }
    NSCAssert(sawDetails,@"no successful detailed validation event");[traceEvents removeAllObjects];
    NSMutableData *aligned=[plain mutableCopy];NSUInteger padding=(4-plain.length%4)%4;
    NSCAssert(padding>0,@"fixture must exercise nonempty alignment");[aligned increaseLengthBy:padding];store(persistent,aligned);
    NSCAssert(exportTrack(track,folder,5,&result,&error,NULL),@"zero-aligned payload rejected: %@",error);
    NSCAssert([[NSData dataWithContentsOfURL:result]isEqual:[plain subdataWithRange:NSMakeRange(167,plain.length-167)]],@"alignment leaked into exported audio");
    NSCAssert([[NSData dataWithContentsOfFile:persistent]isEqual:aligned],@"aligned source cache was changed");[traceEvents removeAllObjects];
    store(persistent,[plain subdataWithRange:NSMakeRange(0,plain.length-1)]);NSCAssert(!exportTrack(track,folder,3,&result,&error,NULL),@"truncated accepted");
    BOOL sawRejection=NO;for(NSDictionary *event in traceEvents)if([event[@"stage"]isEqual:@"cache_candidate_validated"]&&[event[@"facts"][@"validation_status"]isEqual:@"truncated_page_body"])sawRejection=YES;
    NSCAssert(sawRejection,@"truncated export reason missing");traceActive=NO;traceEvents=nil;
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:[[folder URLByAppendingPathComponent:@"003 - Test _ track.ogg"]path]],@"partial output retained");
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:[[folder URLByAppendingPathComponent:@".working"]path]],@"scratch retained");
    NSCAssert([safeName([@"😀" stringByPaddingToLength:500 withString:@"😀" startingAtIndex:0]) lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=180,@"filename too long");
    // A complete plaintext payload must export without prompting for a key refresh.
    store(persistent,plain);memset(keys,0,sizeof(keys));
    __block BOOL replied=NO,askedForRefresh=NO;
    SAPExportJob *job=[SAPExportJob new];job.name=@"Plain fixture";job.resolved=[@[track] mutableCopy];
    job.confirmRefresh=^(NSUInteger count,void (^decide)(BOOL)){askedForRefresh=YES;decide(NO);};
    job.completion=^(NSArray *files,NSString *error){NSCAssert(files.count==1&&!error,@"plain cache job rejected: %@",error);replied=YES;};
    [job beginWrite];
    NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:3];
    while(!replied && limit.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    NSCAssert(replied&&!askedForRefresh,@"plaintext export unnecessarily requested a new key");
    replied=NO;SAPExportJob *m4aJob=[SAPExportJob new];m4aJob.name=@"M4A fixture";m4aJob.format=@"m4a";m4aJob.resolved=[@[track]mutableCopy];
    m4aJob.completion=^(NSArray *files,NSString *error){NSCAssert(files.count==1&&!error,@"M4A job failed: %@",error);NSCAssert([files[0]pathExtension]&&[[files[0]pathExtension]isEqual:@"m4a"],@"wrong format");NSCAssert(SAPExportValidExistingAudio(files[0],track,@"m4a",nil),@"M4A reuse validation failed");replied=YES;};
    [m4aJob beginWrite];limit=[NSDate dateWithTimeIntervalSinceNow:5];
    while(!replied&&limit.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    NSCAssert(replied,@"M4A job timed out");

    // Sharing uses validated cached audio without publication or native requests.
    __block NSArray *shared=nil;__block BOOL sharedDone=NO;
    NSMutableDictionary *shareTrack=[track mutableCopy];shareTrack[@"uri"]=@"spotify:track:0123456789012345678909";
    SAPExportJob *shareJob=[SAPExportJob new];shareJob.shareOnly=YES;shareJob.format=@"m4a";shareJob.resolved=[@[shareTrack]mutableCopy];
    shareJob.completion=^(NSArray *files,NSString *error){NSCAssert(files.count==1&&!error,@"temporary share failed: %@",error);shared=files;sharedDone=YES;};
    [shareJob beginWrite];limit=[NSDate dateWithTimeIntervalSinceNow:5];
    while(!sharedDone&&limit.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    NSCAssert(sharedDone&&!shareJob.commandRequested,@"cache-only sharing requested a download");
    NSCAssert(!SAPExportLibraryExisting(exportLibraryRoot(),shareTrack,@"m4a"),@"sharing permanently published a file");
    NSCAssert([NSFileManager.defaultManager fileExistsAtPath:[shared[0]path]],@"temporary audio removed before consumption");
    shared=nil;

    storeKey(file,key);
    // Match an independently generated two-layer encrypted native cache fixture.
    const uint8_t namespaceBytes[]={0xed,0x2a,0x9b,0x1f,0x0c,0x6d,0xc8,0xd0,0x91,0x4d,0x7e,0x23,0xb0,0x6b,0x92,0x33,0x59,0xa4,0x47,0x4a};
    memcpy(cacheOwner+0x230,namespaceBytes,20);cacheDescriptor[20]=0;
    image=calloc(1,0x99bd800);NSCAssert(image,@"test image allocation");
    memcpy(image+0x1daf0e0,mapGuard,sizeof(mapGuard));
    memcpy(image+SAPCacheStorageOwnerOffset,SAPCacheStorageOwnerCode,sizeof(SAPCacheStorageOwnerCode));
    uint8_t storageSource[20];for(unsigned i=0;i<20;i++)storageSource[i]=(uint8_t)(i+1);
    uint64_t storageFrame[31]={0};storageFrame[1]=(uintptr_t)storageSource;storageFrame[2]=16;
    storageFrame[30]=(uintptr_t)image+0x99bd68c;SAPObserveCacheStorageKey(storageFrame,(uintptr_t)image);
    SAPNativeCacheObserve(cacheFrame,(uintptr_t)image);free(image);
    NSDictionary *wrappedCandidate=[SAPNativeCacheCandidates(identifier)lastObject];
    NSString *wrappedDigest=wrappedCandidate[@"cache_id_hex"];
    NSString *wrappedPath=[[SAPExportTestHome stringByAppendingPathComponent:@"Library/Caches/VolatileCache"]stringByAppendingPathComponent:[NSString stringWithFormat:@"%@/%@.file",[wrappedDigest substringToIndex:2],wrappedDigest]];
    NSData *wrapped=[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:getenv("SAP_NATIVE_CACHE_FIXTURE")]];
    [NSFileManager.defaultManager removeItemAtPath:persistent error:nil];[NSFileManager.defaultManager removeItemAtPath:path error:nil];
    NSCAssert(wrapped.length>0,@"native cache fixture missing");store(wrappedPath,wrapped);
    FILE *envelopeInput=fopen(wrappedPath.fileSystemRepresentation,"rb"),*envelopeOutput=tmpfile();NSUInteger envelopeChecks=0;SAPCacheEnvelopeDetails cancelledEnvelope={0};
    NSCAssert(!SAPExtractCacheEnvelopeCancellable(envelopeInput,envelopeOutput,storageSource,cacheDescriptor,&cancelledEnvelope,keepTwoBlocks,&envelopeChecks),@"cache envelope ignored cancellation");
    NSCAssert(cancelledEnvelope.status && !strcmp(cancelledEnvelope.status,"cancelled"),@"cache cancellation misreported as corrupt data");fclose(envelopeInput);fclose(envelopeOutput);
    NSCAssert(exportTrack(track,folder,5,&result,&error,NULL),@"native cache envelope export failed: %@",error);
    NSCAssert([[NSData dataWithContentsOfURL:result]isEqual:[plain subdataWithRange:NSMakeRange(167,plain.length-167)]],@"decoded audio changed");
    NSCAssert([[NSData dataWithContentsOfFile:wrappedPath]isEqual:wrapped],@"native cache was changed");
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:[[folder URLByAppendingPathComponent:@".cache-payload"]path]],@"container scratch retained");
    SAPVaultDrainForTesting();
    memset(keys,0,sizeof(keys));memset(keyBlobs,0,sizeof(keyBlobs));SAPNativeCacheMapResetForTesting();SAPCacheStorageResetForTesting();SAPVaultResetMemoryForTesting();
    NSCAssert(exportTrack(track,folder,6,&result,&error,NULL),@"cold cache/key restore failed: %@",error);
    NSCAssert([SAPExportKeyVaultReport()[@"read_hits"]unsignedLongLongValue]>=2,@"cold fixture did not restore media and storage keys");
    NSCAssert([[NSData dataWithContentsOfURL:result]isEqual:[plain subdataWithRange:NSMakeRange(167,plain.length-167)]],@"cold restored audio changed");

    // Regression (#2): distinct local I/O failure classification across candidate,
    // chunk assembly, and all refresh/prepare consumers, independent of Diagnostics.
    [NSFileManager.defaultManager removeItemAtPath:wrappedPath error:nil];
    SAPNativeCacheMapResetForTesting();SAPCacheStorageResetForTesting();SAPVaultResetMemoryForTesting();
    memset(keys,0,sizeof(keys));memset(keyBlobs,0,sizeof(keyBlobs));
    // Absent candidate lookup must stay no_cache_file (not io_failed).
    NSDictionary *absentEvidence=nil;NSString *absentError=nil;NSURL *absentResult=nil;
    NSCAssert(!SAPExportTrackFromCache(track,folder,10,&absentResult,&absentError,&absentEvidence,nil),@"absent cache unexpectedly succeeded");
    NSCAssert([absentEvidence[@"stage"]isEqual:@"no_cache_file"]&&![absentEvidence[@"io_failed"]boolValue],@"absent lookup misclassified as io_failed: %@",absentEvidence);

    // Valid plaintext cache with read-only output folder -> io_failed (Diagnostics off and on).
    store(persistent,plain);
    for(NSNumber *diag in @[@NO,@YES]) {
        traceActive=diag.boolValue;traceEvents=traceActive?[NSMutableArray array]:nil;
        NSURL *roFolder=[NSURL fileURLWithPath:[SAPExportTestHome stringByAppendingPathComponent:diag.boolValue?@"ro-diag-on":@"ro-diag-off"]];
        [NSFileManager.defaultManager createDirectoryAtURL:roFolder withIntermediateDirectories:YES attributes:nil error:nil];
        NSCAssert(chmod(roFolder.path.fileSystemRepresentation,0555)==0,@"chmod ro folder");
        NSURL *ioRes=nil;NSString *ioErr=nil;NSDictionary *ioEv=nil;
        NSCAssert(!SAPExportTrackFromCache(track,roFolder,11,&ioRes,&ioErr,&ioEv,nil),@"read-only folder unexpectedly succeeded");
        NSCAssert(!ioRes&&ioErr.length&&[ioEv[@"stage"]isEqual:@"io_failed"]&&[ioEv[@"io_failed"]boolValue],@"read-only output not classified as io_failed (diag=%@): %@",diag,ioEv);
        NSCAssert([[NSData dataWithContentsOfFile:persistent]isEqual:plain],@"io failure modified source cache");
        chmod(roFolder.path.fileSystemRepresentation,0755);
        NSCAssert([NSFileManager.defaultManager contentsOfDirectoryAtPath:roFolder.path error:nil].count==0,@"read-only output left partial files");

        // Destination collision after full Ogg validation (no media key!) must be io_failed, NEVER no_media_key.
        NSURL *destDirFolder=[NSURL fileURLWithPath:[SAPExportTestHome stringByAppendingPathComponent:diag.boolValue?@"dest-diag-on":@"dest-diag-off"]];
        NSURL *blockingDest=[destDirFolder URLByAppendingPathComponent:@"Test _ track.ogg"];
        [NSFileManager.defaultManager createDirectoryAtURL:blockingDest withIntermediateDirectories:YES attributes:nil error:nil];
        ioRes=nil;ioErr=nil;ioEv=nil;
        NSCAssert(!SAPExportTrackFromCache(track,destDirFolder,12,&ioRes,&ioErr,&ioEv,nil),@"blocked destination unexpectedly succeeded");
        NSCAssert(!ioRes&&[ioEv[@"stage"]isEqual:@"io_failed"]&&[ioEv[@"io_failed"]boolValue],@"writeExportFile failure fell through (diag=%@): %@",diag,ioEv);
        NSCAssert(!SAPShouldRefreshCachedTrack(YES,NO,YES,ioEv),@"io_failed authorized refresh");
        BOOL isDir=NO;NSCAssert([NSFileManager.defaultManager fileExistsAtPath:blockingDest.path isDirectory:&isDir]&&isDir,@"existing destination was not preserved");
        NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:[blockingDest.path stringByAppendingString:@".export-tmp"]],@"staged export tmp leaked");
        NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:[destDirFolder URLByAppendingPathComponent:@".working"].path],@"working scratch leaked");
        NSCAssert([[NSData dataWithContentsOfFile:persistent]isEqual:plain],@"dest collision modified source cache");
    }
    traceActive=NO;traceEvents=nil;

    // Direct writeExportFile failure preserves pre-existing destination file and leaves no partial output.
    NSURL *preserveFolder=[NSURL fileURLWithPath:[SAPExportTestHome stringByAppendingPathComponent:@"preserve-dest"]];
    [NSFileManager.defaultManager createDirectoryAtURL:preserveFolder withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *existingDest=[preserveFolder URLByAppendingPathComponent:@"Test _ track.ogg"];
    NSData *sentinel=[@"existing-valid-export" dataUsingEncoding:NSUTF8StringEncoding];
    NSCAssert([sentinel writeToURL:existingDest atomically:YES],@"write sentinel");
    FILE *shortTemp=tmpfile();NSCAssert(shortTemp,@"tmpfile");
    fwrite("abc",1,3,shortTemp);fflush(shortTemp);
    NSURL *preserveResult=nil;BOOL preserveIO=NO;
    NSCAssert(!writeExportFile(shortTemp,preserveFolder,1,@"Test / track",0,1024,&preserveResult,nil,&preserveIO),@"short temp write succeeded");
    fclose(shortTemp);
    NSCAssert(preserveIO&&!preserveResult,@"short write did not report ioFailed");
    NSCAssert([[NSData dataWithContentsOfURL:existingDest]isEqual:sentinel],@"failed write destroyed existing file");
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:[existingDest.path stringByAppendingString:@".export-tmp"]],@"export-tmp leaked");

    // Chunk assembly local I/O failure propagates io_failed and cleans up all chunk/assembled scratch.
    const uint8_t *oggBytes=(const uint8_t *)plain.bytes+167;size_t oggLen=plain.length-167;
    size_t splitAt=0;
    for(size_t pos=27;pos+4<=oggLen;pos++)if(!memcmp(oggBytes+pos,"OggS",4)){splitAt=pos;break;}
    NSCAssert(splitAt>0&&splitAt<oggLen,@"could not locate second Ogg page for chunk test");
    NSData *(^makePlainEnvelope)(NSData *,uint8_t)=^NSData *(NSData *chunkPayload,uint8_t kind){
        uint32_t len=(uint32_t)chunkPayload.length;
        uint32_t blocks=(len+16383)/16384;
        NSMutableData *buf=[chunkPayload mutableCopy];
        [buf increaseLengthBy:blocks*4];
        uint8_t head[64]={0};
        uint32_t magic=0x617233ab;memcpy(head+4,&magic,4);memcpy(head+8,&len,4);head[32]=kind;
        uint32_t a=1,b=0;for(size_t k=4;k<64;k++){a=(a+head[k])%65521;b=(b+a)%65521;}
        uint32_t sum=(b<<16)|a;memcpy(head,&sum,4);
        [buf appendBytes:head length:sizeof(head)];
        return buf;
    };
    uint8_t chunkFile[20]={9,8,7,6,5,4,3,2,1,0,9,8,7,6,5,4,3,2,1,0};
    NSData *chunkID=[NSData dataWithBytes:chunkFile length:20];
    uint8_t *chunkImg=calloc(1,0x1daf100);memcpy(chunkImg+0x1daf0e0,mapGuard,sizeof(mapGuard));
    uint8_t chunkOwner[0x244]={0},chunkDesc[24]={0};memcpy(chunkDesc,chunkFile,20);chunkDesc[20]=7;
    uint64_t chunkFrame[2]={(uintptr_t)chunkOwner,(uintptr_t)chunkDesc};
    chunkDesc[22]=0;SAPNativeCacheObserve(chunkFrame,(uintptr_t)chunkImg);
    chunkDesc[22]=1;SAPNativeCacheObserve(chunkFrame,(uintptr_t)chunkImg);
    free(chunkImg);
    NSArray *chunkCands=SAPNativeCacheCandidates(chunkID);NSCAssert(chunkCands.count==2,@"expected 2 chunk candidates");
    NSData *part0=[plain subdataWithRange:NSMakeRange(0,167+splitAt)];
    NSData *part1=[plain subdataWithRange:NSMakeRange(167+splitAt,oggLen-splitAt)];
    for(NSDictionary *cand in chunkCands) {
        NSString *cid=cand[@"cache_id_hex"];
        NSString *cpath=[[SAPExportTestHome stringByAppendingPathComponent:@"Library/Caches/VolatileCache"] stringByAppendingPathComponent:[NSString stringWithFormat:@"%@/%@.file",[cid substringToIndex:2],cid]];
        store(cpath,makePlainEnvelope([cand[@"index"]unsignedIntValue]==0?part0:part1,7));
    }
    NSDictionary *chunkTrack=@{@"uri":@"spotify:track:0123456789012345678908",@"files":@[chunkID],@"duration_ms":@10000,@"name":@"Chunk / track"};
    NSURL *chunkOkFolder=[NSURL fileURLWithPath:[SAPExportTestHome stringByAppendingPathComponent:@"chunk-ok"]];
    [NSFileManager.defaultManager createDirectoryAtURL:chunkOkFolder withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *chunkRes=nil;NSString *chunkErr=nil;NSDictionary *chunkEv=nil;
    NSCAssert(SAPExportTrackFromCache(chunkTrack,chunkOkFolder,13,&chunkRes,&chunkErr,&chunkEv,nil),@"valid chunk assembly failed: %@",chunkErr);
    NSCAssert([[NSData dataWithContentsOfURL:chunkRes]isEqual:[plain subdataWithRange:NSMakeRange(167,oggLen)]],@"assembled audio mismatch");
    NSURL *chunkFailFolder=[NSURL fileURLWithPath:[SAPExportTestHome stringByAppendingPathComponent:@"chunk-io-fail"]];
    [NSFileManager.defaultManager createDirectoryAtURL:[chunkFailFolder URLByAppendingPathComponent:@"Chunk _ track.ogg"] withIntermediateDirectories:YES attributes:nil error:nil];
    chunkRes=nil;chunkErr=nil;chunkEv=nil;
    NSCAssert(!SAPExportTrackFromCache(chunkTrack,chunkFailFolder,14,&chunkRes,&chunkErr,&chunkEv,nil),@"chunk io failure unexpectedly succeeded");
    NSCAssert(!chunkRes&&[chunkEv[@"stage"]isEqual:@"io_failed"]&&[chunkEv[@"io_failed"]boolValue],@"chunk assembly io failure misclassified: %@",chunkEv);
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:[chunkFailFolder URLByAppendingPathComponent:@".assembled"].path],@"assembled scratch leaked");
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:[chunkFailFolder URLByAppendingPathComponent:@".chunk-0"].path],@"chunk scratch leaked");

    // Unreadable cache file (EACCES) -> io_failed, and NEVER triggers share preparation,
    // automatic refresh, or manual confirmRefresh in SAPExportJob (Diagnostics off and on).
    NSCAssert(chmod(persistent.fileSystemRepresentation,0000)==0,@"chmod cache unreadable");
    for(NSNumber *diag in @[@NO,@YES]) {
        traceActive=diag.boolValue;traceEvents=traceActive?[NSMutableArray array]:nil;
        NSURL *eaRes=nil;NSString *eaErr=nil;NSDictionary *eaEv=nil;
        NSCAssert(!SAPExportTrackFromCache(track,folder,15,&eaRes,&eaErr,&eaEv,nil),@"unreadable cache succeeded");
        NSCAssert([eaEv[@"stage"]isEqual:@"io_failed"]&&[eaEv[@"io_failed"]boolValue],@"EACCES cache open not classified as io_failed: %@",eaEv);

        testOfflineCommands=0;testPrepareCalls=0;
        NSMutableDictionary *ioTrack=[track mutableCopy];ioTrack[@"uri"]=@"spotify:track:0123456789012345678907";
        __block BOOL ioJobDone=NO,ioRefreshAsked=NO;__block NSString *ioJobError=nil;
        SAPExportJob *ioShareJob=[SAPExportJob new];
        ioShareJob.shareOnly=YES;ioShareJob.format=@"ogg";ioShareJob.targetURI=ioTrack[@"uri"];
        ioShareJob.confirmedDownloadedURIs=[NSSet setWithObject:ioTrack[@"uri"]];
        ioShareJob.resolved=[@[ioTrack] mutableCopy];
        ioShareJob.confirmRefresh=^(NSUInteger count,void (^decide)(BOOL)){ioRefreshAsked=YES;decide(YES);};
        ioShareJob.completion=^(NSArray *files,NSString *err){NSCAssert(!files.count&&err.length,@"io job should fail");ioJobError=err;ioJobDone=YES;};
        [ioShareJob beginWrite];
        limit=[NSDate dateWithTimeIntervalSinceNow:3];
        while(!ioJobDone&&limit.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
        NSCAssert(ioJobDone&&!ioShareJob.preparationStarted&&!ioShareJob.refreshAttempted&&!ioRefreshAsked&&testOfflineCommands==0&&testPrepareCalls==0,@"io_failed triggered share prep/refresh (diag=%@)",diag);

        ioJobDone=NO;ioRefreshAsked=NO;
        SAPExportJob *ioManualJob=[SAPExportJob new];
        ioManualJob.shareOnly=NO;ioManualJob.format=@"ogg";ioManualJob.targetURI=ioTrack[@"uri"];
        ioManualJob.resolved=[@[ioTrack] mutableCopy];
        ioManualJob.confirmRefresh=^(NSUInteger count,void (^decide)(BOOL)){ioRefreshAsked=YES;decide(YES);};
        ioManualJob.completion=^(NSArray *files,NSString *err){NSCAssert(!files.count&&err.length,@"manual io job should fail");ioJobDone=YES;};
        [ioManualJob beginWrite];
        limit=[NSDate dateWithTimeIntervalSinceNow:3];
        while(!ioJobDone&&limit.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
        NSCAssert(ioJobDone&&!ioManualJob.refreshAttempted&&!ioRefreshAsked&&testOfflineCommands==0,@"io_failed triggered manual confirmRefresh (diag=%@)",diag);
    }
    chmod(persistent.fileSystemRepresentation,0644);
    traceActive=NO;traceEvents=nil;

    // Blocker 4 (#2): Post-decode fstat I/O failure must be classified as io_failed (not no_media_key)
    // across both diagnostics off and on, and must never trigger refresh or removal.
    uint8_t fstatFile[20]={5,5,5,5,5,5,5,5,5,5,5,5,5,5,5,5,5,5,5,5};
    NSData *fstatID=[NSData dataWithBytes:fstatFile length:20];
    uint8_t *fstatImg=calloc(1,0x1daf100);memcpy(fstatImg+0x1daf0e0,mapGuard,sizeof(mapGuard));
    uint8_t fstatOwner[0x244]={0},fstatDesc[24]={0};memcpy(fstatDesc,fstatFile,20);fstatDesc[20]=1;
    uint64_t fstatFrame[2]={(uintptr_t)fstatOwner,(uintptr_t)fstatDesc};
    SAPNativeCacheObserve(fstatFrame,(uintptr_t)fstatImg);free(fstatImg);
    NSString *fstatCID=SAPNativeCacheCandidates(fstatID)[0][@"cache_id_hex"];
    NSString *fstatCachePath=[[SAPExportTestHome stringByAppendingPathComponent:@"Library/Application Support/PersistentCache/Storage"] stringByAppendingPathComponent:[NSString stringWithFormat:@"%@/%@.file",[fstatCID substringToIndex:2],fstatCID]];
    store(fstatCachePath,makePlainEnvelope(plain,1));
    NSDictionary *fstatTrack=@{@"uri":@"spotify:track:0123456789012345678908",@"files":@[fstatID],@"duration_ms":@10000,@"name":@"Fstat / track"};
    for(NSNumber *diag in @[@NO,@YES]) {
        traceActive=diag.boolValue;traceEvents=[NSMutableArray array];
        NSURL *fstatFolder=[NSURL fileURLWithPath:[SAPExportTestHome stringByAppendingPathComponent:[NSString stringWithFormat:@"fstat-out-%@",diag]]];
        [NSFileManager.defaultManager createDirectoryAtURL:fstatFolder withIntermediateDirectories:YES attributes:nil error:nil];
        // Fail the 2nd fstat (post-decode stability check) after pre-decode fstat + envelope decode succeed.
        testFstatCallCount=0;testFstatFailOnCall=2;SAPExportTestFstatHook=testFstatHook;
        NSURL *fRes=nil;NSString *fErr=nil;NSDictionary *fEv=nil;
        NSCAssert(!SAPExportTrackFromCache(fstatTrack,fstatFolder,1,&fRes,&fErr,&fEv,nil),@"post-decode fstat failure unexpectedly succeeded");
        SAPExportTestFstatHook=NULL;
        NSCAssert(testFstatCallCount>=2,@"fstat hook did not reach post-decode check");
        NSCAssert(!fRes&&[fEv[@"stage"]isEqual:@"io_failed"]&&[fEv[@"io_failed"]boolValue],@"post-decode fstat fell through to %@ (diag=%@): %@",fEv[@"stage"],diag,fEv);
        NSCAssert([fEv[@"storage_decoded"]unsignedIntegerValue]==1&&![fEv[@"media_key_available"]boolValue],@"expected decoded payload without key: %@",fEv);
        NSCAssert(!SAPShouldRefreshCachedTrack(YES,NO,YES,fEv),@"post-decode fstat io_failed authorized refresh");

        // End-to-end SAPExportJob: neither automatic refresh nor manual confirmRefresh may fire.
        testOfflineCommands=0;testPrepareCalls=0;
        testFstatCallCount=0;testFstatFailOnCall=2;SAPExportTestFstatHook=testFstatHook;
        __block BOOL fJobDone=NO,fRefreshAsked=NO;
        SAPExportJob *fShareJob=[SAPExportJob new];
        fShareJob.shareOnly=YES;fShareJob.format=@"ogg";fShareJob.targetURI=fstatTrack[@"uri"];
        fShareJob.confirmedDownloadedURIs=[NSSet setWithObject:fstatTrack[@"uri"]];
        fShareJob.resolved=[@[fstatTrack] mutableCopy];
        fShareJob.confirmRefresh=^(NSUInteger count,void (^decide)(BOOL)){fRefreshAsked=YES;decide(YES);};
        fShareJob.completion=^(NSArray *files,NSString *err){NSCAssert(!files.count&&err.length,@"fstat job should fail");fJobDone=YES;};
        [fShareJob beginWrite];
        NSDate *fLimit=[NSDate dateWithTimeIntervalSinceNow:3];
        while(!fJobDone&&fLimit.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
        SAPExportTestFstatHook=NULL;
        NSCAssert(fJobDone&&!fShareJob.preparationStarted&&!fShareJob.refreshAttempted&&!fRefreshAsked&&testOfflineCommands==0&&testPrepareCalls==0,@"post-decode fstat triggered refresh/removal (diag=%@)",diag);

        // Also verify pre-decode fstat failure (1st call) is classified as io_failed.
        testFstatCallCount=0;testFstatFailOnCall=1;SAPExportTestFstatHook=testFstatHook;
        fRes=nil;fErr=nil;fEv=nil;
        NSCAssert(!SAPExportTrackFromCache(fstatTrack,fstatFolder,2,&fRes,&fErr,&fEv,nil),@"pre-decode fstat failure unexpectedly succeeded");
        SAPExportTestFstatHook=NULL;
        NSCAssert(!fRes&&[fEv[@"stage"]isEqual:@"io_failed"]&&[fEv[@"io_failed"]boolValue],@"pre-decode fstat fell through (diag=%@): %@",diag,fEv);
    }
    traceActive=NO;traceEvents=nil;

    NSURL *payloadFolder=[NSURL fileURLWithPath:[SAPExportTestHome stringByAppendingPathComponent:@"plain-envelope"]];
    NSURL *blockedScratch=[payloadFolder URLByAppendingPathComponent:@".working"];
    NSString *payloadPath=[payloadFolder URLByAppendingPathComponent:@".cache-payload"].path;
    NSCAssert([NSFileManager.defaultManager createDirectoryAtURL:blockedScratch withIntermediateDirectories:YES attributes:nil error:nil],@"block redundant snapshot");
    NSURL *payloadResult=nil;NSString *payloadError=nil;NSDictionary *payloadEvidence=nil;
    traceActive=YES;traceEvents=[NSMutableArray array];
    NSCAssert(exportTrack(fstatTrack,payloadFolder,1,&payloadResult,&payloadError,NULL),@"private payload required .working: %@",payloadError);
    NSCAssert([[NSData dataWithContentsOfURL:payloadResult]isEqual:[plain subdataWithRange:NSMakeRange(167,oggLen)]],@"private payload exported incorrect stream");
    BOOL sawPayloadOffset=NO;
    for(NSDictionary *event in traceEvents)if([event[@"stage"]isEqual:@"cache_candidate_validated"]&&[event[@"facts"][@"complete_ogg_validated"]boolValue])
        sawPayloadOffset=[event[@"facts"][@"stream_offset"]unsignedLongLongValue]==167;
    NSCAssert(sawPayloadOffset&&![NSFileManager.defaultManager fileExistsAtPath:payloadPath],@"missing payload offset or leaked payload");
    traceActive=NO;traceEvents=nil;
    NSCAssert([NSFileManager.defaultManager removeItemAtURL:payloadResult error:nil],@"remove successful export");
    payloadResult=nil;
    __block BOOL cancelPayload=NO;
    NSCAssert(!SAPExportTrackFromCache(fstatTrack,payloadFolder,1,&payloadResult,&payloadError,&payloadEvidence,^BOOL{
        cancelPayload=cancelPayload||[[NSFileManager.defaultManager attributesOfItemAtPath:payloadPath error:nil][NSFileSize]unsignedLongLongValue]==plain.length;
        return cancelPayload;
    }),@"decoded payload ignored cancellation");
    NSCAssert(cancelPayload&&!payloadResult&&!payloadEvidence&&[payloadError containsString:@"cancelled"],@"payload cancellation misclassified");
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:payloadPath],@"cancelled payload retained");

    NSURL *blockedOutput=[payloadFolder URLByAppendingPathComponent:@"Fstat _ track.ogg"];
    NSCAssert([NSFileManager.defaultManager createDirectoryAtURL:blockedOutput withIntermediateDirectories:NO attributes:nil error:nil],@"block payload output");
    NSCAssert(!exportTrack(fstatTrack,payloadFolder,1,&payloadResult,&payloadError,&payloadEvidence),@"blocked payload output succeeded");
    NSCAssert(!payloadResult&&[payloadEvidence[@"stage"]isEqual:@"io_failed"]&&[payloadEvidence[@"io_failed"]boolValue],@"payload write failure misclassified: %@",payloadEvidence);
    NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:payloadPath]&&![NSFileManager.defaultManager fileExistsAtPath:[blockedOutput.path stringByAppendingString:@".export-tmp"]],@"failed payload output leaked files");
    NSCAssert([NSFileManager.defaultManager removeItemAtURL:blockedOutput error:nil],@"blocked destination removed");

    store(fstatCachePath,makePlainEnvelope([plain subdataWithRange:NSMakeRange(0,plain.length-1)],1));
    payloadEvidence=nil;
    NSCAssert(!exportTrack(fstatTrack,payloadFolder,1,&payloadResult,&payloadError,&payloadEvidence),@"truncated private payload accepted");
    NSCAssert(!payloadResult&&[payloadEvidence[@"storage_decoded"]unsignedIntegerValue]==1&&[payloadEvidence[@"stage"]isEqual:@"no_media_key"],@"validation rejection misclassified: %@",payloadEvidence);
    NSCAssert(([[NSFileManager.defaultManager contentsOfDirectoryAtPath:payloadFolder.path error:nil]isEqual:@[@".working"]]),@"payload rejection left files or removed unrelated scratch");
    [NSFileManager.defaultManager removeItemAtPath:SAPExportTestHome error:nil];puts("PASS encrypted/plaintext exports; original cache unchanged; truncation rejected; scratch cleanup; filename bounds; io_failed isolation; diagnostics off/on with exact reasons");
}return 0;}

#endif
