#import <Foundation/Foundation.h>
#import "OfflineLibraryExport.h"
#import "OfflineLibraryPackage.h"
#import "M4AConversionQueue.h"
#import "TrackExport.h"
#import <assert.h>

static NSString *format = @"m4a";
static NSMutableArray *calls;
static NSString *scenario;
static NSMutableArray<NSDictionary *> *events;
static NSMutableArray<NSURL *> *retainedRoots;
static NSArray<NSString *> *expectedPackagedURIs;
static BOOL expectPackageZip = YES;
static NSUInteger active, maximum, cancelled, packaged, conversionCalls;
static void (^held)(NSArray *,NSString *);
static void (^heldConversion)(SAPM4AExportStatus);
static NSProgress *heldConversionProgress;
static NSProgress *operation;
static NSURL *input,*oggInput;
NSString *SAPAudioExportFormat(void) { return format; }
void SAPCancelAudioExport(void) { cancelled++; active = 0; }
void SAPExportAudioURI(NSString *uri,void (^progress)(NSString *),void (^completion)(NSArray *,NSString *)) {
    [calls addObject:uri];
    if ([scenario isEqual:@"busy"]) { completion(nil,SAPAudioExportBusyIdentifier); return; }
    if ([scenario isEqual:@"mid_busy"] && [uri hasSuffix:@"b"]) { completion(nil,SAPAudioExportBusyIdentifier); return; }
    if ([scenario isEqual:@"mid_busy_all_rest"] && ![uri hasSuffix:@"a"]) { completion(nil,SAPAudioExportBusyIdentifier); return; }
    if (([scenario isEqual:@"mid_busy_convert"] || [scenario isEqual:@"mid_busy_cancel"]) && [uri hasSuffix:@"b"]) { completion(nil,SAPAudioExportBusyIdentifier); return; }
    if ([scenario isEqual:@"mid_busy_append"] && [uri hasSuffix:@"b"]) { completion(nil,SAPAudioExportBusyIdentifier); return; }
    active++; maximum=MAX(maximum,active);
    if ([scenario isEqual:@"cancel"]) { held=[completion copy]; return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        active--;
        if ([scenario isEqual:@"format"]) format=@"ogg";
        if (([scenario isEqual:@"mid_busy_convert"] || [scenario isEqual:@"mid_busy_cancel"]) && [uri hasSuffix:@"a"]) {
            completion(@[oggInput],nil); return;
        }
        completion([uri hasSuffix:@"bad"]?nil:@[input],[uri hasSuffix:@"bad"]?@"No readable native audio":nil);
    });
}

dispatch_block_t SAPExportAudioURIForBatch(NSString *uri,NSString *format,void (^progress)(NSString *),void (^completion)(NSArray *,NSString *)){SAPExportAudioURI(uri,progress,completion);return nil;}
NSDictionary *SAPAttachedExportArtwork(NSURL *file){return @{};}
void SAPAttachExportArtwork(NSURL *file,NSDictionary *artwork){}
void SAPRetainTemporaryAudioFiles(NSArray *files,NSURL *root){if(root)[retainedRoots addObject:root];}
NSProgress *SAPQueueM4AConversion(NSURL *inputURL,NSURL *output,NSDictionary *track,NSDictionary *art,BOOL (^cancelledBlock)(void),void (^completion)(SAPM4AExportStatus)){
    assert([scenario isEqual:@"mid_busy_convert"] || [scenario isEqual:@"mid_busy_cancel"]);
    conversionCalls++;
    NSProgress *p=[NSProgress progressWithTotalUnitCount:1];p.cancellable=YES;
    heldConversion=[completion copy];heldConversionProgress=p;
    return p;
}
NSProgress *SAPPrepareOfflineLibraryPackage(NSArray *tracks,BOOL zip,void (^progress)(double),void (^completion)(NSURL *,NSError *)) {
    packaged++;
    assert(zip == expectPackageZip);
    assert(tracks.count == expectedPackagedURIs.count);
    for (NSUInteger i=0;i<tracks.count;i++) {
        assert([tracks[i][@"uri"] isEqual:expectedPackagedURIs[i]]);
        assert(tracks[i][@"file"] != nil);
    }
    if ([scenario isEqual:@"partial"]) assert([tracks[0][@"file"] isEqual:input]);
    NSProgress *p=[NSProgress progressWithTotalUnitCount:1];
    dispatch_async(dispatch_get_main_queue(), ^{if(progress)progress(.25);if(progress)progress(.75);p.completedUnitCount=1;completion([NSURL fileURLWithPath:@"/tmp/offline-test.zip"],nil);});
    return p;
}
void SAPReleaseOfflineLibraryPackage(NSURL *url) {}
static NSDictionary *row(NSString *identity) { return @{@"uri":[@"spotify:track:" stringByAppendingString:identity],@"name":identity,@"artist_name":@"Artist",@"album_name":@"Album"}; }
static void cleanupRoots(void) { for (NSURL *r in retainedRoots)[NSFileManager.defaultManager removeItemAtURL:r error:nil]; [retainedRoots removeAllObjects]; }
static void reset(NSString *name) {
    cleanupRoots();
    scenario=name; calls=NSMutableArray.array; events=NSMutableArray.array;
    active=maximum=cancelled=packaged=conversionCalls=0; format=@"m4a";
    held=nil; heldConversion=nil; heldConversionProgress=nil;
    expectedPackagedURIs=@[@"spotify:track:a",@"spotify:track:b"]; expectPackageZip=YES;
}
static void testMidBusyCancel(void) {
    reset(@"mid_busy_cancel");
    operation=SAPExportOfflineLibrarySelectionWithEvents(@[row(@"a"),row(@"b")],YES,^(NSDictionary *event){
        [events addObject:event];
        if ([event[@"phase"] isEqual:@"prepared"] && [event[@"uri"] hasSuffix:@"b"]) {
            // b hit busy while a is still converting; cancelling must not cancel another job.
            assert(conversionCalls==1 && packaged==0 && cancelled==0);
            [operation cancel];
        }
    },^(NSURL *url,NSArray *failures,NSString *error){
        assert(!url && error.length && cancelled==0 && packaged==0);
        assert(heldConversionProgress.cancelled);
        assert(failures.count==1 && [failures[0][@"uri"] hasSuffix:@"b"]);
        void (^late)(SAPM4AExportStatus)=heldConversion; heldConversion=nil;
        if (late) late(SAPM4AExportOK);
        dispatch_async(dispatch_get_main_queue(), ^{
            assert(packaged==0 && cancelled==0);
            cleanupRoots();
            puts("offline_library_export PASS");
            exit(0);
        });
    });
}
static void testMidBusyConvert(void) {
    reset(@"mid_busy_convert");
    expectedPackagedURIs=@[@"spotify:track:a"]; expectPackageZip=NO;
    operation=SAPExportOfflineLibrarySelectionWithEvents(@[row(@"a"),row(@"b")],YES,^(NSDictionary *event){
        [events addObject:event];
        if ([event[@"phase"] isEqual:@"prepared"] && [event[@"uri"] hasSuffix:@"b"]) {
            // Must NOT package before outstanding conversion settles.
            assert(conversionCalls==1 && packaged==0 && cancelled==0);
            dispatch_async(dispatch_get_main_queue(), ^{
                assert(packaged==0);
                void (^finishConv)(SAPM4AExportStatus)=heldConversion; heldConversion=nil;
                finishConv(SAPM4AExportOK);
            });
        }
    },^(NSURL *url,NSArray *failures,NSString *error){
        assert(url && !error && packaged==1 && cancelled==0 && conversionCalls==1);
        assert(failures.count==1 && [failures[0][@"uri"] hasSuffix:@"b"]);
        assert([failures[0][@"error"] containsString:@"already running"]);
        testMidBusyCancel();
    });
}
static void testMidBusyAppend(void) {
    reset(@"mid_busy_append");
    expectedPackagedURIs=@[@"spotify:track:a",@"spotify:track:c"]; expectPackageZip=YES;
    __block BOOL appended=NO;
    operation=SAPExportOfflineLibrarySelectionWithEvents(@[row(@"a"),row(@"b")],YES,^(NSDictionary *event){
        [events addObject:event];
        if (!appended && [event[@"phase"] isEqual:@"prepared"] && [event[@"uri"] hasSuffix:@"b"]) {
            appended=YES;
            // Duplicate a and b must be rejected; only c is added.
            assert(SAPAppendOfflineLibrarySelection(operation,@[row(@"a"),row(@"b"),row(@"c"),row(@"c")])==1);
        }
    },^(NSURL *url,NSArray *failures,NSString *error){
        assert(appended && url && !error && packaged==1 && cancelled==0);
        assert(([calls isEqual:@[@"spotify:track:a",@"spotify:track:b",@"spotify:track:c"]]));
        assert(failures.count==1 && [failures[0][@"uri"] hasSuffix:@"b"]);
        assert([failures[0][@"error"] containsString:@"already running"]);
        testMidBusyConvert();
    });
}
static void testMidBusyAllRest(void) {
    reset(@"mid_busy_all_rest");
    expectedPackagedURIs=@[@"spotify:track:a"]; expectPackageZip=NO;
    operation=SAPExportOfflineLibrarySelectionWithEvents(@[row(@"a"),row(@"b"),row(@"c")],YES,^(NSDictionary *event){[events addObject:event];},^(NSURL *url,NSArray *failures,NSString *error){
        assert(url && !error && packaged==1 && cancelled==0);
        assert(([calls isEqual:@[@"spotify:track:a",@"spotify:track:b",@"spotify:track:c"]]));
        assert(failures.count==2 && [failures[0][@"uri"] hasSuffix:@"b"] && [failures[1][@"uri"] hasSuffix:@"c"]);
        assert([failures[0][@"error"] containsString:@"already running"] && [failures[1][@"error"] containsString:@"already running"]);
        assert([events.lastObject[@"phase"] isEqual:@"ready"]);
        testMidBusyAppend();
    });
}
static void testMidBusy(void) {
    reset(@"mid_busy");
    expectedPackagedURIs=@[@"spotify:track:a",@"spotify:track:c"]; expectPackageZip=YES;
    operation=SAPExportOfflineLibrarySelectionWithEvents(@[row(@"a"),row(@"b"),row(@"c")],YES,^(NSDictionary *event){[events addObject:event];},^(NSURL *url,NSArray *failures,NSString *error){
        assert(url && !error && packaged==1 && cancelled==0);
        assert(([calls isEqual:@[@"spotify:track:a",@"spotify:track:b",@"spotify:track:c"]]));
        assert(failures.count==1 && [failures[0][@"uri"] hasSuffix:@"b"]);
        assert([failures[0][@"error"] containsString:@"already running"]);
        assert([events.lastObject[@"phase"] isEqual:@"ready"]);
        testMidBusyAllRest();
    });
}
static void testCancel(void) {
    reset(@"cancel");
    operation=SAPExportOfflineLibrarySelection(@[row(@"a"),row(@"b")],YES,nil,^(NSURL *url,NSArray *failures,NSString *error){
        assert(!url && error.length); assert(cancelled==1); assert(calls.count==1); assert(!packaged);
        held(@[input],nil); held=nil;
        dispatch_async(dispatch_get_main_queue(), ^{assert(calls.count==1 && !packaged); testMidBusy();});
    });
    dispatch_async(dispatch_get_main_queue(), ^{[operation cancel];});
}
static void testFormat(void) {
    reset(@"format");
    operation=SAPExportOfflineLibrarySelection(@[row(@"a"),row(@"b")],YES,nil,^(NSURL *url,NSArray *failures,NSString *error){
        assert(!url && error.length); assert(calls.count==1 && !packaged && !cancelled); testCancel();
    });
}
static void testBusy(void);
static void testSingleFailureError(void) {
    reset(@"single_bad");
    operation=SAPExportOfflineLibrarySelection(@[row(@"bad")],YES,nil,^(NSURL *url,NSArray *failures,NSString *error){
        assert(!url && !packaged && failures.count==1);
        assert([failures[0][@"error"] containsString:@"No readable"]);
        assert([error isEqualToString:failures[0][@"error"]]);
        testBusy();
    });
}
static void testBusy(void) {
    reset(@"busy");
    operation=SAPExportOfflineLibrarySelection(@[row(@"a"),row(@"b")],YES,nil,^(NSURL *url,NSArray *failures,NSString *error){
        assert(!url && [error containsString:@"already running"]); assert(calls.count==1 && !cancelled && !packaged); testFormat();
    });
}
int main(void) { @autoreleasepool {
    retainedRoots=NSMutableArray.array;
    input=[NSURL fileURLWithPath:@"/tmp/offline-input.m4a"];
    oggInput=[NSURL fileURLWithPath:@"/tmp/offline-input.ogg"];
    reset(@"partial");
    operation=SAPExportOfflineLibrarySelectionWithEvents(@[row(@"a"),row(@"bad"),row(@"b"),row(@"a")],YES,^(NSDictionary *event){[events addObject:event];},^(NSURL *url,NSArray *failures,NSString *error){
        assert(url && !error); assert(failures.count==1 && [failures[0][@"uri"] hasSuffix:@"bad"]);
        assert([failures[0][@"error"] containsString:@"No readable"]); assert(calls.count==3 && maximum==1 && packaged==1);
        NSArray *prepared=[events filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"phase == 'prepared'"]];
        assert(prepared.count==3 && [prepared[0][@"uri"]hasSuffix:@"a"] && ![prepared[1][@"success"]boolValue]);
        assert([events.lastObject[@"phase"]isEqual:@"ready"]);
        NSArray *packing=[events filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"phase == 'packaging'"]];
        assert(packing.count>=3 && [packing.lastObject[@"fraction"]doubleValue]==.75);testSingleFailureError();
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(),^{fputs("fixture timeout\n",stderr);exit(2);});
    dispatch_main();
} }
