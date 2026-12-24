#define SAP_EXPORT_WORKFLOW_TEST 1
#import "track_export.m"
#import "../src/Library/OfflineLibraryPackage.h"
NSProgress *SAPPrepareOfflineLibraryPackage(NSArray<NSDictionary *> *tracks,BOOL zip,void (^progress)(double),void (^completion)(NSURL *,NSError *)) {
    NSProgress *p=[NSProgress progressWithTotalUnitCount:1];
    dispatch_async(dispatch_get_main_queue(),^{if(completion)completion([NSURL fileURLWithPath:@"/tmp/workflow-batch.zip"],nil);});
    return p;
}
void SAPReleaseOfflineLibraryPackage(NSURL *url) {}
#import "../src/Library/OfflineLibraryExport.m"
#include <assert.h>

static NSUInteger state=0,secondState=0,contextState=0,readCount,commands,preparations,writes,completions,nativeResets,metadataStarts;
static BOOL prepareOK=YES,holdRead,invalidReply,nativeResetAttempted=YES;
static uint64_t resultCode;
static void (^lateRead)(NSData *,NSString *);
static void (^customCommandHandler)(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition));
static void (^customReadHandler)(NSString *method,NSData *request,void (^reply)(NSData *,NSString *));
static NSMutableArray<NSDictionary *> *commandLog;
static NSString *lastError;
static void (^resetHandler)(NSString *uri);
static NSString *const trackURI=@"spotify:track:0123456789012345678901";
static NSString *const secondURI=@"spotify:track:0123456789012345678902";

static NSData *item(NSString *uri,NSUInteger code) {
    NSMutableData *fields=[SAPProtoBytes(1,[uri dataUsingEncoding:NSUTF8StringEncoding])mutableCopy];
    [fields appendData:SAPProtoInteger(2,code)];return SAPProtoBytes(1,fields);
}
static NSData *itemsForRequest(NSData *request) {
    NSMutableData *response=[NSMutableData data];
    for(NSDictionary *field in SAPProtoFields(request)) {
        if([field[@"number"]unsignedIntValue]!=1||[field[@"wire"]unsignedIntValue]!=2)continue;
        NSString *uri=[[NSString alloc]initWithData:field[@"value"] encoding:NSUTF8StringEncoding];
        if([uri isEqual:trackURI])[response appendData:item(trackURI,state)];
        else if([uri isEqual:secondURI])[response appendData:item(secondURI,secondState)];
    }
    return response;
}
void SAPCallReadOnlyService(NSString *service,NSString *method,NSData *request,void (^reply)(NSData *,NSString *)) {
    if([service isEqual:@"spotify.metadata_esperanto.proto.ClassicMetadataService"]) {
        metadataStarts++;
        reply(nil,@"synthetic metadata stop");
        return;
    }
    assert([service isEqual:@"spotify.offline_esperanto.proto.Offline"]);
    readCount++;
    if(customReadHandler){customReadHandler(method,request,reply);return;}
    if(holdRead){lateRead=[reply copy];return;}
    if(invalidReply){reply(nil,@"synthetic read failure");return;}
    if([method isEqual:@"GetContexts"]) {
        NSMutableData *context=[SAPProtoBytes(1,[@"spotify:album:0123456789012345678901" dataUsingEncoding:NSUTF8StringEncoding])mutableCopy];
        [context appendData:SAPProtoInteger(2,contextState)];
        reply(SAPProtoBytes(1,SAPProtoBytes(1,context)),nil);return;
    }
    assert([method isEqual:@"GetItems"]);
    NSMutableData *response=[item(trackURI,state)mutableCopy];
    for(NSDictionary *field in SAPProtoFields(request))
        if([field[@"value"]isEqual:[secondURI dataUsingEncoding:NSUTF8StringEncoding]])[response appendData:item(secondURI,secondState)];
    reply(response,nil);
}
void SAPPrepareNativeOffline(BOOL (^requested)(void),void (^reply)(BOOL,NSString *)) {
    preparations++;assert(requested());reply(prepareOK,@"synthetic preparation failure");
}
void SAPResetEntityOffline(NSString *uri,void (^reply)(BOOL,NSString *)) {
    nativeResets++;if(resetHandler)resetHandler(uri);reply(nativeResetAttempted,nil);
}
void SAPCallOfflineCommandOnceWithDisposition(NSString *method,NSData *payload,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)) {
    assert([method isEqual:@"AddDownload"] || [method isEqual:@"RemoveDownload"]);
    NSString *uri=SAPProtoString(SAPProtoFields(payload),2);
    assert([uri isEqual:trackURI] || [uri isEqual:secondURI] || [uri isEqual:@"spotify:album:0123456789012345678901"]);
    commands++;
    [commandLog addObject:@{@"method":method,@"uri":uri}];
    if(customCommandHandler){customCommandHandler(method,uri,reply);return;}
    reply(SAPProtoInteger(1,resultCode),nil,SAPCommandInvoked);
}
void SAPCallOfflineCommandOnce(NSString *method,NSData *payload,void (^reply)(NSData *,NSString *)) {
    SAPCallOfflineCommandOnceWithDisposition(method,payload,^(NSData *data,NSString *error,__unused SAPCommandInvocationDisposition disposition){reply(data,error);});
}

@interface SAPExportWorkflowFixture : SAPExportJob @end
@implementation SAPExportWorkflowFixture
- (void)writeFiles {
    writes++;
    if(self.deadline){dispatch_source_cancel(self.deadline);self.deadline=nil;}
    [self finish:@[[NSURL fileURLWithPath:@"/synthetic.ogg"]] error:nil];
}
@end
static NSUInteger recoveryCalls;
static NSArray *recoveryTargets;
@interface SAPExportRecoveryFixture:SAPExportWorkflowFixture @end
@implementation SAPExportRecoveryFixture
- (void)refreshKeysForTracks:(NSArray *)tracks {recoveryCalls++;recoveryTargets=tracks;}
@end
static SAPExportJob *job(BOOL album) {
    state=secondState=contextState=readCount=commands=preparations=writes=completions=nativeResets=resultCode=0;
    prepareOK=YES;holdRead=invalidReply=NO;nativeResetAttempted=YES;lateRead=nil;lastError=nil;
    customCommandHandler=nil;customReadHandler=nil;resetHandler=nil;commandLog=[NSMutableArray array];
    SAPExportWorkflowFixture *j=[SAPExportWorkflowFixture new];
    j.refreshVerifyDelay=0.01;j.refreshCleanupTimeout=0.5;
    j.targetURI=album?@"spotify:album:0123456789012345678901":trackURI;
    j.resolved=[@[@{@"uri":trackURI,@"name":@"First"}]mutableCopy];
    if(album)[j.resolved addObject:@{@"uri":secondURI,@"name":@"Second"}];
    j.completion=^(NSArray *files,NSString *error){completions++;lastError=error;};
    activeJob=j;atomic_store(&exporting,true);return j;
}
static NSData *context(NSString *uri,NSUInteger code,NSArray<NSString *> *members) {
    NSMutableData *head=[SAPProtoBytes(1,[uri dataUsingEncoding:NSUTF8StringEncoding])mutableCopy];[head appendData:SAPProtoInteger(2,code)];
    NSMutableData *info=[SAPProtoBytes(1,head)mutableCopy];
    for(NSString *member in members) {
        NSMutableData *entry=[SAPProtoBytes(1,[member dataUsingEncoding:NSUTF8StringEncoding])mutableCopy];[entry appendData:SAPProtoInteger(2,3)];
        [info appendData:SAPProtoBytes(2,entry)];
    }
    return SAPProtoBytes(1,info);
}
static NSUInteger countCommands(NSString *method,NSString *uri) {
    NSUInteger n=0;
    for(NSDictionary *entry in commandLog)
        if((!method||[entry[@"method"]isEqual:method])&&(!uri||[entry[@"uri"]isEqual:uri]))n++;
    return n;
}
static void runLoopFor(NSTimeInterval seconds) {
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:seconds];
    while(end.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.003]];
}
static void drain(void) {
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:1];
    while(!completions && end.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.003]];
    assert(completions==1);
}
static NSData *fileField(uint8_t seed){uint8_t bytes[20];memset(bytes,seed,20);return SAPProtoBytes(12,SAPProtoBytes(1,[NSData dataWithBytes:bytes length:20]));}
static NSData *entityResponse(NSData *ownFiles,NSData *alternative){
    NSMutableData *track=[SAPProtoBytes(2,[@"Bubble" dataUsingEncoding:NSUTF8StringEncoding])mutableCopy];
    [track appendData:SAPProtoInteger(7,150259*2)];[track appendData:ownFiles]; // duration is a zigzag sint
    if(alternative)[track appendData:SAPProtoBytes(13,alternative)];
    return SAPProtoBytes(1,SAPProtoBytes(4,track));
}
int main(void){@autoreleasepool {
    // A relinked track carries its playable files only on the alternative (field 13).
    NSMutableData *alternative=[SAPProtoBytes(1,[NSMutableData dataWithLength:16])mutableCopy];
    [alternative appendData:fileField(0xa1)];[alternative appendData:fileField(0xa2)];
    NSDictionary *relinked=trackMetadata(entityResponse(NSData.data,alternative),trackURI);
    assert(relinked && [relinked[@"files"]count]==2 && ((const uint8_t *)((NSData *)relinked[@"files"][0]).bytes)[0]==0xa1);
    NSDictionary *own=trackMetadata(entityResponse(fileField(0x01),alternative),trackURI);
    assert(own && [own[@"files"]count]==1 && ((const uint8_t *)((NSData *)own[@"files"][0]).bytes)[0]==0x01);
    assert(!trackMetadata(entityResponse(NSData.data,nil),trackURI));

    SAPExportJob *old=job(NO);[old finish:nil error:@"cancelled"];drain();
    SAPExportJob *next=job(NO);[old completeTemporaryFinish];
    assert(atomic_load(&exporting) && activeJob==next);
    [old deliverFiles:nil error:@"late"];assert(atomic_load(&exporting) && activeJob==next);
    [next finish:nil error:@"fixture done"];drain();
    SAPExportJob *j=job(NO);[j prepareNativeDownload];
    assert(commands==1 && preparations==1 && !writes);
    [j pollNativeDownload];assert(commands==1 && !writes);
    state=3;[j pollNativeDownload];assert(!writes);
    [j pollNativeDownload];drain();assert(writes==1 && !lastError && !j.poll && !j.deadline);
    NSUInteger reads=readCount;[j pollNativeDownload];assert(readCount==reads);

    j=job(NO);state=3;[j prepareNativeDownload];[j pollNativeDownload];drain();
    assert(commands==0 && preparations==0 && writes==1);

    j=job(NO);state=5;[j prepareNativeDownload];assert(commands==0 && j.observingExisting);
    state=3;[j pollNativeDownload];[j pollNativeDownload];drain();assert(writes==1 && commands==0);

    j=job(YES);[j prepareNativeDownload];assert(commands==1);
    contextState=3;[j pollNativeDownload];[j pollNativeDownload];drain();assert(writes==1);

    j=job(NO);resultCode=19;[j prepareNativeDownload];drain();
    assert(commands==1 && writes==0 && [lastError containsString:@"19"] && !j.poll && !j.deadline);

    j=job(NO);prepareOK=NO;[j prepareNativeDownload];drain();assert(commands==0 && writes==0 && lastError);

    j=job(NO);holdRead=YES;[j prepareNativeDownload];[j finish:nil error:@"synthetic cancellation"];
    lateRead(item(trackURI,3),nil);drain();assert(commands==0 && writes==0 && !j.poll && !j.deadline);

    j=job(NO);invalidReply=YES;[j prepareNativeDownload];drain();assert(commands==0 && writes==0 && lastError);

    j=job(NO);[j prepareNativeDownload];state=1;j.downloadStarted-=31;
    [j pollNativeDownload];drain();assert(commands==1 && writes==0 && [lastError containsString:@"state 1"]);

    j=job(YES);[j prepareNativeDownload];j.downloadStarted-=31;
    [j pollNativeDownload];drain();assert(commands==1 && writes==0 && [lastError containsString:@"did not enter"]);

    j=job(NO);holdRead=YES;[j prepareNativeDownload];SAPCancelAudioExport();drain();
    assert(commands==0 && writes==0 && [lastError containsString:@"cancelled"] && !atomic_load(&exporting));
    // Refreshed files can be plaintext: keys are not a completion prerequisite.
    j=job(NO);j.refreshAttempted=YES;j.refreshURIs=@[trackURI];j.refreshStarted=NSDate.timeIntervalSinceReferenceDate;state=3;
    [j waitKeys];assert(!writes);[j waitKeys];drain();assert(writes==1&&!lastError&&!j.refreshTimer);

    j=job(NO);j.refreshURIs=@[trackURI];invalidReply=YES;[j waitRemoved];drain();
    assert(commands==0 && writes==0 && lastError);

    j=job(NO);j.refreshURIs=@[trackURI];resultCode=19;[j removeNext:0];drain();
    assert(commands==1 && writes==0 && lastError);

    SAPExportRecoveryFixture *recovery=[SAPExportRecoveryFixture new];recovery.shareOnly=YES;
    NSDictionary *failed=@{@"uri":trackURI},*proof=@{@"stage":@"no_media_key",@"cache_seen":@YES,@"storage_decoded":@1,@"media_key_available":@NO};
    assert(![recovery recoverMissingCachedKey:failed evidence:proof]&&recoveryCalls==0);
    recovery.confirmedDownloadedURIs=[NSSet setWithObject:trackURI];
    recovery.commandRequested=YES;assert(![recovery recoverMissingCachedKey:failed evidence:proof]&&recoveryCalls==0);
    recovery.commandRequested=NO;recovery.observingExisting=YES;assert(![recovery recoverMissingCachedKey:failed evidence:proof]&&recoveryCalls==0);
    recovery.observingExisting=NO;
    assert([recovery recoverMissingCachedKey:failed evidence:proof]&&recoveryCalls==1&&recoveryTargets.count==1&&[recoveryTargets[0][@"uri"]isEqual:trackURI]);
    assert(recovery.refreshAttempted&&recovery.automaticKeyRefresh);
    assert(![recovery recoverMissingCachedKey:failed evidence:proof]&&recoveryCalls==1);
    // Temporary preparation must never initiate destructive automatic refresh.
    SAPExportRecoveryFixture *tempRecovery=[SAPExportRecoveryFixture new];tempRecovery.shareOnly=YES;
    tempRecovery.confirmedDownloadedURIs=[NSSet setWithObject:trackURI];tempRecovery.temporaryCaptured=YES;
    assert(![tempRecovery recoverMissingCachedKey:failed evidence:proof]&&recoveryCalls==1);

    // --- Item #4: Safe Refresh Restoration Ledger ---

    // 1. Automatic refresh refuses destructive removal if baseline cannot prove pre-existing download (state 0 or read error).
    j=job(NO);j.automaticKeyRefresh=YES;state=0;
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(commands==0&&nativeResets==0&&lastError.length);

    j=job(NO);j.automaticKeyRefresh=YES;invalidReply=YES;
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(commands==0&&nativeResets==0&&lastError.length);

    // 2. Cancel BEFORE Remove is sent (held baseline readback) -> 0 commands, clean silent cancel.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;holdRead=YES;
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];
    SAPCancelAudioExport();
    if(lateRead)lateRead(item(trackURI,3),nil);
    drain();
    assert(commands==0&&[lastError isEqualToString:SAPAudioExportCancelledIdentifier]&&!atomic_load(&exporting));

    // 3. Cancel AFTER Remove ACK (state 3 -> 0) -> fresh readback, ONE compensating Add, post-restore verification -> clean cancel.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;
    __block BOOL cancelledAfterRemove=NO;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"]){state=0;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
        else if([method isEqual:@"AddDownload"]){state=4;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
    };
    customReadHandler=^(NSString *method,NSData *request,void (^reply)(NSData *,NSString *)){
        if(!cancelledAfterRemove&&countCommands(@"RemoveDownload",trackURI)==1){
            cancelledAfterRemove=YES;SAPCancelAudioExport();return;
        }
        reply(itemsForRequest(request),nil);
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI},@{@"uri":trackURI}]]; // deduplicated!
    drain();
    assert(countCommands(@"RemoveDownload",trackURI)==1&&countCommands(@"AddDownload",trackURI)==1);
    assert([lastError isEqualToString:SAPAudioExportCancelledIdentifier]&&!atomic_load(&exporting));

    // 4. Cancel AFTER Remove ACK when fresh readback shows track is STILL downloaded (3) -> ZERO compensating Adds.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;cancelledAfterRemove=NO;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"])reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);
        else assert(!"Unexpected AddDownload when track remained downloaded");
    };
    customReadHandler=^(NSString *method,NSData *request,void (^reply)(NSData *,NSString *)){
        if(!cancelledAfterRemove&&countCommands(@"RemoveDownload",trackURI)==1){
            cancelledAfterRemove=YES;SAPCancelAudioExport();return;
        }
        reply(itemsForRequest(request),nil);
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(countCommands(@"RemoveDownload",trackURI)==1&&countCommands(@"AddDownload",trackURI)==0);
    assert([lastError isEqualToString:SAPAudioExportCancelledIdentifier]&&!atomic_load(&exporting));

    // 5. Compensating Add ACK does NOT prove effect: if readback stays 0, do NOT replay Add and report non-cancellation error!
    j=job(NO);j.automaticKeyRefresh=YES;state=3;cancelledAfterRemove=NO;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"]){state=0;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
        else if([method isEqual:@"AddDownload"]){reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);} // ACK without state change!
    };
    customReadHandler=^(NSString *method,NSData *request,void (^reply)(NSData *,NSString *)){
        if(!cancelledAfterRemove&&countCommands(@"RemoveDownload",trackURI)==1){
            cancelledAfterRemove=YES;SAPCancelAudioExport();return;
        }
        reply(itemsForRequest(request),nil);
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(countCommands(@"AddDownload",trackURI)==1);
    assert(lastError.length&&![lastError isEqualToString:SAPAudioExportCancelledIdentifier]&&!atomic_load(&exporting));

    // 6. Pending Remove callback when cancelled: exporter stays held until late Remove arrives, then restores.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;
    __block void (^pendingRemove)(NSData *,NSString *,SAPCommandInvocationDisposition)=nil;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"])pendingRemove=[reply copy];
        else if([method isEqual:@"AddDownload"]){state=3;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];
    assert(pendingRemove!=nil);
    SAPCancelAudioExport();runLoopFor(0.03);
    assert(completions==0&&atomic_load(&exporting)&&activeJob==j);
    state=0;pendingRemove(SAPProtoInteger(1,0),nil,SAPCommandInvoked);
    pendingRemove(SAPProtoInteger(1,0),nil,SAPCommandInvoked); // duplicate Remove callback ignored!
    drain();
    assert(countCommands(@"RemoveDownload",trackURI)==1&&countCommands(@"AddDownload",trackURI)==1);
    assert(completions==1&&[lastError isEqualToString:SAPAudioExportCancelledIdentifier]&&!atomic_load(&exporting));

    // 6b. Pending Remove returning SAPCommandNotInvoked -> no compensating Add, clean cancel.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;pendingRemove=nil;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"])pendingRemove=[reply copy];
        else assert(!"Unexpected AddDownload after NotInvoked Remove");
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];SAPCancelAudioExport();
    state=0; // even if external state changed, we never invoked Remove!
    pendingRemove(nil,@"not invoked",SAPCommandNotInvoked);drain();
    assert(countCommands(@"AddDownload",trackURI)==0&&[lastError isEqualToString:SAPAudioExportCancelledIdentifier]);

    // 6c. Pending Remove returning ambiguous nil with SAPCommandInvoked -> no compensating Add, honest non-cancellation error.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;pendingRemove=nil;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"])pendingRemove=[reply copy];
        else assert(!"Unexpected AddDownload after ambiguous Remove");
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];SAPCancelAudioExport();
    state=0;pendingRemove(nil,@"timeout",SAPCommandInvoked);drain();
    assert(countCommands(@"AddDownload",trackURI)==0);
    assert(lastError.length&&![lastError isEqualToString:SAPAudioExportCancelledIdentifier]);

    // 7. Partial multi-target removal: A removed (0), B rejected (stays 3) -> restore ONLY A, never B.
    j=job(YES);j.automaticKeyRefresh=YES;state=3;secondState=3;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"]) {
            if([uri isEqual:trackURI]){state=0;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
            else reply(SAPProtoInteger(1,19),nil,SAPCommandInvoked);
        }else if([method isEqual:@"AddDownload"]) {
            assert([uri isEqual:trackURI]);
            state=3;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);
        }
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI},@{@"uri":secondURI}]];drain();
    assert(countCommands(@"RemoveDownload",trackURI)==1&&countCommands(@"RemoveDownload",secondURI)==1);
    assert(countCommands(@"AddDownload",trackURI)==1&&countCommands(@"AddDownload",secondURI)==0);
    assert(lastError.length&&!atomic_load(&exporting));

    // 8. Readback failure during restoration -> ZERO compensating Adds, non-cancellation error.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;cancelledAfterRemove=NO;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"]){state=0;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
        else assert(!"Must not send AddDownload when readback failed");
    };
    customReadHandler=^(NSString *method,NSData *request,void (^reply)(NSData *,NSString *)){
        if(countCommands(@"RemoveDownload",trackURI)==0){reply(itemsForRequest(request),nil);return;}
        if(!cancelledAfterRemove){cancelledAfterRemove=YES;SAPCancelAudioExport();return;}
        reply(nil,@"synthetic readback failure");
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(countCommands(@"AddDownload",trackURI)==0);
    assert(lastError.length&&![lastError isEqualToString:SAPAudioExportCancelledIdentifier]);

    // 9a. Rejected Add in multi-target refresh: A rejected (code 19), B never attempted -> do NOT replay A, DO compensate B once, report unresolved error.
    j=job(YES);j.automaticKeyRefresh=YES;state=3;secondState=3;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"]) {
            if([uri isEqual:trackURI])state=0; else secondState=0;
            reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);
        }else if([method isEqual:@"AddDownload"]) {
            if([uri isEqual:trackURI])reply(SAPProtoInteger(1,19),nil,SAPCommandInvoked);
            else {secondState=4;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
        }
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI},@{@"uri":secondURI}]];drain();
    assert(countCommands(@"AddDownload",trackURI)==1&&countCommands(@"AddDownload",secondURI)==1);
    assert(lastError.length&&[lastError containsString:@"19"]);

    // 9b. Ambiguous Add (nil + SAPCommandInvoked): state stays 0 -> ZERO replays, honest non-cancellation error.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"]){state=0;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
        else if([method isEqual:@"AddDownload"])reply(nil,@"synthetic add timeout",SAPCommandInvoked);
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(countCommands(@"AddDownload",trackURI)==1);
    assert(lastError.length&&![lastError isEqualToString:SAPAudioExportCancelledIdentifier]);

    // 9c. Ambiguous Add where Spotify actually started downloading (state 4) -> ZERO replays, readback confirms restoration.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"]){state=0;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
        else if([method isEqual:@"AddDownload"]){state=4;reply(nil,@"synthetic add timeout",SAPCommandInvoked);}
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(countCommands(@"AddDownload",trackURI)==1&&lastError.length);
    assert(j.refreshLedger[trackURI].restoreConfirmed&&!j.refreshLedger[trackURI].restoreUnresolved);

    // 10. Bounded timeout when pending Remove never returns + stale callback & next-job isolation.
    j=job(NO);j.automaticKeyRefresh=YES;j.refreshCleanupTimeout=0.05;state=3;pendingRemove=nil;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"])pendingRemove=[reply copy];
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];
    SAPCancelAudioExport();
    drain();
    assert(completions==1&&lastError.length&&![lastError isEqualToString:SAPAudioExportCancelledIdentifier]&&!atomic_load(&exporting));
    SAPExportJob *isolatedNext=job(NO);
    // Firing stale callback from timed-out job must NOT mutate next job or issue commands.
    pendingRemove(SAPProtoInteger(1,0),nil,SAPCommandInvoked);
    runLoopFor(0.03);
    assert(atomic_load(&exporting)&&activeJob==isolatedNext&&commands==0&&completions==0);
    [isolatedNext finish:nil error:@"done"];drain();

    // 11. Later external state change (explicit subsequent user removal after redownload observed) -> respect removal, ZERO extra Adds.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;
    __block BOOL sawRedownload=NO;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"]){state=0;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
        else if([method isEqual:@"AddDownload"]){state=5;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
    };
    customReadHandler=^(NSString *method,NSData *request,void (^reply)(NSData *,NSString *)){
        if(countCommands(@"AddDownload",trackURI)==1&&!sawRedownload){
            sawRedownload=YES;
            reply(itemsForRequest(request),nil); // waitKeys observes state 5 -> redownloadObserved = YES
            state=0; // user explicitly removes download in Spotify!
            SAPCancelAudioExport();
            return;
        }
        reply(itemsForRequest(request),nil);
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(sawRedownload&&countCommands(@"AddDownload",trackURI)==1);
    assert([lastError isEqualToString:SAPAudioExportCancelledIdentifier]&&!atomic_load(&exporting));

    // 12. Duplicate callbacks on restoration readback and compensating Add -> single compensating Add, single completion.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;cancelledAfterRemove=NO;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"]){state=0;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
        else if([method isEqual:@"AddDownload"]){
            state=3;
            reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);
            reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked); // duplicate Add callback!
        }
    };
    customReadHandler=^(NSString *method,NSData *request,void (^reply)(NSData *,NSString *)){
        if(!cancelledAfterRemove&&countCommands(@"RemoveDownload",trackURI)==1){
            cancelledAfterRemove=YES;SAPCancelAudioExport();return;
        }
        NSData *resp=itemsForRequest(request);
        reply(resp,nil);
        reply(resp,nil); // duplicate GetItems callback!
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    runLoopFor(0.03);
    assert(countCommands(@"AddDownload",trackURI)==1&&completions==1&&[lastError isEqualToString:SAPAudioExportCancelledIdentifier]);

    // 13. Blocker 1 (#4): Remove ACK -> zero -> AddDownload SAPCommandNotInvoked -> fresh zero -> ONE compensating restore Add.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;
    __block NSUInteger addCalls=0;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"]){state=0;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
        else if([method isEqual:@"AddDownload"]){
            addCalls++;
            if(addCalls==1)reply(nil,@"endpoint missing",SAPCommandNotInvoked);
            else {state=4;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
        }
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(addCalls==2&&countCommands(@"AddDownload",trackURI)==2);
    assert(j.refreshLedger[trackURI].restoreConfirmed&&!j.refreshLedger[trackURI].restoreUnresolved);
    assert(lastError.length&&!atomic_load(&exporting));

    // 14a. Blocker 2a (#4): Delayed 3 -> 0 after Remove ACK + cancel -> bounded confirmation catches 0 and restores once.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;cancelledAfterRemove=NO;
    __block NSUInteger postCancelReads=0;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"])reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);
        else if([method isEqual:@"AddDownload"]){state=3;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
    };
    customReadHandler=^(NSString *method,NSData *request,void (^reply)(NSData *,NSString *)){
        if(!cancelledAfterRemove&&countCommands(@"RemoveDownload",trackURI)==1){
            cancelledAfterRemove=YES;SAPCancelAudioExport();return;
        }
        if(cancelledAfterRemove&&countCommands(@"AddDownload",trackURI)==0){
            postCancelReads++;
            if(postCancelReads==2)state=0; // delayed removal becomes visible on 2nd read!
        }
        reply(itemsForRequest(request),nil);
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(postCancelReads>=2&&countCommands(@"AddDownload",trackURI)==1);
    assert(j.refreshLedger[trackURI].restoreConfirmed&&!j.refreshLedger[trackURI].restoreUnresolved);
    assert([lastError isEqualToString:SAPAudioExportCancelledIdentifier]&&!atomic_load(&exporting));

    // 14b. Blocker 2a (#4): Delayed 3 -> 0 after Remove ACK + cancel where compensating Add stays 0 -> unresolved error (NOT silent cancel).
    j=job(NO);j.automaticKeyRefresh=YES;state=3;cancelledAfterRemove=NO;postCancelReads=0;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"])reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);
        else if([method isEqual:@"AddDownload"])reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked); // stays 0
    };
    customReadHandler=^(NSString *method,NSData *request,void (^reply)(NSData *,NSString *)){
        if(!cancelledAfterRemove&&countCommands(@"RemoveDownload",trackURI)==1){
            cancelledAfterRemove=YES;SAPCancelAudioExport();return;
        }
        if(cancelledAfterRemove&&countCommands(@"AddDownload",trackURI)==0){
            postCancelReads++;
            if(postCancelReads==2)state=0;
        }
        reply(itemsForRequest(request),nil);
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(postCancelReads>=2&&countCommands(@"AddDownload",trackURI)==1);
    assert(j.refreshLedger[trackURI].restoreUnresolved);
    assert(lastError.length&&![lastError isEqualToString:SAPAudioExportCancelledIdentifier]&&!atomic_load(&exporting));

    // 15. Blocker 2b (#4): Acknowledged Add transitions 5 -> 1 (error) before cancel -> NOT settled, NOT hidden behind cancel identifier.
    j=job(NO);j.automaticKeyRefresh=YES;state=3;sawRedownload=NO;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"]){state=0;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
        else if([method isEqual:@"AddDownload"]){state=5;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
    };
    customReadHandler=^(NSString *method,NSData *request,void (^reply)(NSData *,NSString *)){
        if(countCommands(@"AddDownload",trackURI)==1&&!sawRedownload){
            sawRedownload=YES;
            reply(itemsForRequest(request),nil); // waitKeys observes state 5 -> redownloadObserved = YES
            state=1; // transitions to error state 1 before cancel!
            SAPCancelAudioExport();
            return;
        }
        reply(itemsForRequest(request),nil);
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drain();
    assert(sawRedownload&&countCommands(@"AddDownload",trackURI)==1);
    assert(j.refreshLedger[trackURI].restoreUnresolved);
    assert(lastError.length&&![lastError isEqualToString:SAPAudioExportCancelledIdentifier]&&!atomic_load(&exporting));

    // 16. Blocker 3 (#8): Real deferred batch admission during held refresh finalization -> cancel before cleanup finishes
    // must NOT start any subsequent export and must NOT cancel a foreign active job.
    exportCleanupRetryInterval=0.01;
    metadataStarts=0;
    j=job(NO);j.automaticKeyRefresh=YES;state=3;pendingRemove=nil;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([method isEqual:@"RemoveDownload"])pendingRemove=[reply copy];
        else if([method isEqual:@"AddDownload"]){state=3;reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);}
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];
    assert(pendingRemove!=nil);
    SAPCancelAudioExport(); // j is now finished == YES while exporting == true (held cleanup).
    assert(j.finished&&atomic_load(&exporting)&&activeJob==j);
    __block BOOL batchDone=NO;__block NSString *batchError=nil;
    NSProgress *batch=SAPExportOfflineLibrarySelection(@[@{@"uri":trackURI,@"name":@"Track 1"}],NO,nil,^(NSURL *pkg,NSArray *fails,NSString *err){
        batchDone=YES;batchError=err;
    });
    runLoopFor(0.035); // pump runs and defers admission while j holds cleanup
    assert(!batchDone&&metadataStarts==0&&activeJob==j&&atomic_load(&exporting));
    [batch cancel];
    runLoopFor(0.02);
    assert(batchDone&&batchError.length&&metadataStarts==0);
    // Finish j's cleanup so exporter is released, then immediately occupy exporter with a foreign job.
    state=0;pendingRemove(SAPProtoInteger(1,0),nil,SAPCommandInvoked);
    drain();
    assert(!atomic_load(&exporting)&&metadataStarts==0);
    SAPExportJob *foreign=job(NO);
    runLoopFor(0.05);
    assert(metadataStarts==0&&!foreign.finished&&activeJob==foreign&&atomic_load(&exporting));
    [foreign finish:nil error:@"done"];drain();
    exportCleanupRetryInterval=0.3;

    // 17-20. A downloaded album or playlist still holds the removed track.
    NSString *const albumURI=@"spotify:album:0123456789012345678901",*const playlistURI=@"spotify:playlist:0123456789012345678901";
    __block BOOL held=YES,busyAlbum=NO,playlistHolds=NO,ownDownload=NO;
    void (^holdTrack)(void)=^{
        held=YES;busyAlbum=playlistHolds=ownDownload=NO;state=3;
        resetHandler=^(NSString *uri){assert([uri isEqual:albumURI]);held=NO;state=0;};
        customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
            if([uri isEqual:trackURI])ownDownload=[method isEqual:@"AddDownload"];
            if([method isEqual:@"AddDownload"]){state=3;if([uri isEqual:albumURI])held=YES;}
            reply(SAPProtoInteger(1,0),nil,SAPCommandInvoked);
        };
        customReadHandler=^(NSString *method,NSData *request,void (^reply)(NSData *,NSString *)){
            if(![method isEqual:@"GetContexts"]){reply(itemsForRequest(request),nil);return;}
            NSMutableData *all=[context(@"spotify:album:9999999999999999999999",3,@[secondURI])mutableCopy];
            if(held)[all appendData:context(albumURI,busyAlbum?4:3,@[trackURI,secondURI])];
            if(ownDownload)[all appendData:context(trackURI,3,@[trackURI])];
            if(playlistHolds)[all appendData:context(playlistURI,3,@[trackURI])];
            reply(all,nil);
        };
    };
    void (^drainSlow)(void)=^{
        NSDate *end=[NSDate dateWithTimeIntervalSinceNow:12];
        while(!completions&&end.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        assert(completions==1);
    };
    // 17. The holding album is released once, given back, and the file is written. The track is added again
    // by itself only when it was a download of its own.
    for(NSUInteger own=0;own<2;own++) {
        j=job(NO);j.automaticKeyRefresh=YES;holdTrack();ownDownload=own;
        [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drainSlow();
        assert(!lastError.length&&writes==1&&nativeResets==1&&held&&ownDownload==own);
        assert(countCommands(@"AddDownload",albumURI)==1&&countCommands(@"AddDownload",trackURI)==own);
        assert([commandLog[1][@"uri"]isEqual:albumURI]);
    }
    // 18. Cancelled with the album released: it is still given back, exactly once.
    j=job(NO);j.automaticKeyRefresh=YES;holdTrack();
    resetHandler=^(NSString *uri){held=NO;state=0;SAPCancelAudioExport();};
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drainSlow();
    assert(held&&nativeResets==1&&writes==0&&countCommands(@"AddDownload",albumURI)==1&&!ownDownload&&[lastError isEqual:SAPAudioExportCancelledIdentifier]);
    // 19. A playlist, or an album still downloading, holds it: nothing is released and the reason is reported.
    for(NSUInteger kind=0;kind<2;kind++) {
        j=job(NO);j.automaticKeyRefresh=YES;holdTrack();playlistHolds=kind==0;busyAlbum=kind==1;
        [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drainSlow();
        assert(held&&nativeResets==0&&writes==0&&countCommands(@"AddDownload",nil)==0&&[lastError hasPrefix:@"Spotify kept"]);
    }
    // 20. The native handler refuses to take the album back: the export reports it instead of passing.
    j=job(NO);j.automaticKeyRefresh=YES;holdTrack();ownDownload=YES;
    void (^accept)(NSString *,NSString *,void (^)(NSData *,NSString *,SAPCommandInvocationDisposition))=customCommandHandler;
    customCommandHandler=^(NSString *method,NSString *uri,void (^reply)(NSData *,NSString *,SAPCommandInvocationDisposition)){
        if([uri isEqual:albumURI]){reply(SAPProtoInteger(1,9),@"album refused",SAPCommandInvoked);return;}
        accept(method,uri,reply);
    };
    [j refreshKeysForTracks:@[@{@"uri":trackURI}]];drainSlow();
    assert(writes==0&&[lastError isEqual:@"album refused"]&&countCommands(@"AddDownload",albumURI)==1&&state==3);

    puts("PASS 38 native export workflows, safe refresh restoration ledger, and cancellable deferred batch admission scenarios; Diagnostics off");
}}
