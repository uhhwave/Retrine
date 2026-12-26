#import "Shared/Lyrics/PixieLyricsQueue.h"
extern void fixtureCompanion(NSURL *);
extern void fixtureProjection(NSString *,NSString *);
@interface SGPixieLyricsBridge : NSObject
+ (NSDictionary *)settingsSnapshot;
+ (void)setDownloadsEnabled:(BOOL)enabled;
+ (void)downloadMissing;
+ (void)cancelDownloads;
+ (void)deleteSavedLyricsWithCompletion:(void (^)(NSString *))done;
@end
extern void (^fixtureLibrary(void))(NSArray *,NSString *);
extern void (^fixtureTakeLibrary(void))(NSArray *,NSString *);
extern void fixtureAnswerLibrary(NSArray *,NSString *);
extern void fixtureStorage(NSURL *);
extern NSUInteger fixtureMetadataReads(void);
extern void fixturePins(dispatch_block_t);
extern void fixtureBlockPolicy(BOOL), fixtureAllowPolicy(void);
extern void fixtureResumePathAndDrain(dispatch_block_t);
extern NSUInteger fixtureAdvanceBlocked(void);
extern NSUInteger fixturePlaybackChecks(void);
extern void fixtureLedgerValidation(void (^)(NSString *));
static void knownFile(NSString *track,BOOL expected) {
    __block BOOL finished=NO;
    SGLyricsStoreLoad(track,^(NSArray *lines,NSString *credit,SGLyricsResult *metadata){CHECK((lines.count>0)==expected);finished=YES;});
    pumpUntil(^BOOL{return finished;});
}
static void checkColdQueue(NSString *mode) {
    NSString *a=@"aaaaaaaaaaaaaaaaaaaaaa",*b=@"bbbbbbbbbbbbbbbbbbbbbb";
    NSString *ua=[@"spotify:track:" stringByAppendingString:a],*ub=[@"spotify:track:" stringByAppendingString:b];
    NSURL *base=[NSURL fileURLWithPath:sg_testStore], *dir=[base URLByAppendingPathComponent:@"PixieLyrics"];
    NSURL *file=[dir URLByAppendingPathComponent:@"queue.plist"];
    CHECK([NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil]);
    SGLyricsStoreConfigureForTests([base URLByAppendingPathComponent:@"Lyrics"],1000,30*1024*1024);
    fixtureStorage(base);
    if ([mode isEqual:@"reset"]) {
        CHECK([@"corrupt" writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        CHECK(!SGPixieLyricsAvailable());
        __block BOOL deleted=NO;SGPixieLyricsDeleteSaved(^(unsigned long long bytes){deleted=!bytes;});
        pumpUntil(^BOOL{return deleted && [[NSDictionary dictionaryWithContentsOfURL:file error:nil][@"version"] isEqual:@1];});
        return;
    }
    fixtureCompanion(base);
    if ([mode isEqual:@"enableDuringDelete"]) {
        __block BOOL cleared=NO;
        SGPixieLyricsDeleteSaved(^(unsigned long long bytes){CHECK(!bytes); cleared=YES;});
        pumpUntil(^BOOL{return fixtureLibrary()!=nil;});
        void (^atDelete)(NSArray *,NSString *)=fixtureTakeLibrary();
        SGLyricsSetOrder(@[@"musixmatch"]);SGSetEnabled(SGKeyLyricsOffline,YES);SGSetEnabled(SGKeyPixieLyrics,YES);SGPrefsChanged();
        SGLyricsProviderFor(@"musixmatch").ask=^(SGLyricsQuery *q,void (^answer)(SGLyricsResult *)){
            CHECK([q.trackID isEqual:b]); // a was downloaded before Delete but was not in the ledger
            answer(madeUpLyrics(@"Later download",SGKaraokeTimingWords));
        };
        SGPixieLyricsSettingsChanged(); SGPixieLyricsDownloadMissing();
        atDelete(@[ua],nil);
        pumpUntil(^BOOL{return fixtureLibrary()!=nil;}); fixtureAnswerLibrary(@[ua,ub],nil);
        pumpUntil(^BOOL{return cleared && [SGPixieLyricsCounts()[@"saved"] integerValue]==1 &&
            [SGPixieLyricsCounts()[@"deferred"] integerValue]==1;});
        knownFile(a,NO); knownFile(b,YES); return;
    }
    if ([mode isEqual:@"byteBudget"]) {
        SGLyricsResult *sheet=madeUpLyrics(@"Earlier playback",SGKaraokeTimingWords);
        SGLyricsStoreSave(a,sheet.karaokeLines,sheet.provider);
        __block unsigned long long used=0;
        SGLyricsStoreSize(^(unsigned long long bytes){used=bytes;});pumpUntil(^BOOL{return used!=0;});
        SGLyricsStoreConfigureForTests([base URLByAppendingPathComponent:@"Lyrics"],10,used+1);
        SGLyricsSetOrder(@[@"musixmatch"]);SGSetEnabled(SGKeyLyricsOffline,YES);SGSetEnabled(SGKeyPixieLyrics,YES);SGPrefsChanged();
        SGLyricsProviderFor(@"musixmatch").ask=^(SGLyricsQuery *q,void (^answer)(SGLyricsResult *)){answer(sheet);};
        SGPixieLyricsSettingsChanged();pumpUntil(^BOOL{return fixtureLibrary()!=nil;});fixtureAnswerLibrary(@[ua,ub],nil);
        pumpUntil(^BOOL{return [SGPixieLyricsCounts()[@"capacity"] integerValue]==1;});
        CHECK(fixtureMetadataReads()==0);return;
    }
    if ([mode isEqual:@"largeLedger"]) {
        NSMutableArray *ids=NSMutableArray.array;
        for (unsigned i=0;i<10000;i++) [ids addObject:[NSString stringWithFormat:@"%022u",i]];
        NSString *c=@"cccccccccccccccccccccc";
        CHECK(([@{@"version":@1,@"members":[ids arrayByAddingObject:a],@"suppressed":[ids arrayByAddingObject:b],
            @"capacity":[ids arrayByAddingObject:c],@"providerUntil":@{},@"marks":@{},@"options":@[]}
            writeToURL:file error:nil]));
        NSMutableSet *serviced=NSMutableSet.set;
        fixtureLedgerValidation(^(NSString *track){
            if (![track isEqual:a] && ![track isEqual:b] && ![track isEqual:c]) return;
            dispatch_semaphore_t signal=dispatch_semaphore_create(0);
            dispatch_async(dispatch_get_main_queue(),^{[serviced addObject:track];dispatch_semaphore_signal(signal);});
            CHECK(dispatch_semaphore_wait(signal,dispatch_time(DISPATCH_TIME_NOW,60*NSEC_PER_SEC))==0);
        });
        SGLyricsSetOrder(@[@"musixmatch"]);SGSetEnabled(SGKeyLyricsOffline,YES);SGSetEnabled(SGKeyPixieLyrics,YES);SGPrefsChanged();
        SGPixieLyricsSettingsChanged();pumpUntil(^BOOL{return fixtureLibrary()!=nil;});
        CHECK(([serviced isEqual:[NSSet setWithArray:@[a,b,c]]]));
        fixtureLedgerValidation(nil);
        NSMutableArray *uris=NSMutableArray.array;
        for (unsigned i=10000;i<20000;i++) [uris addObject:[NSString stringWithFormat:@"spotify:track:%022u",i]];
        NSMutableSet *prepared=NSMutableSet.set;
        for (unsigned i=10000;i<20000;i++) [prepared addObject:[NSString stringWithFormat:@"%022u",i]];
        NSDictionary *download=@{@"tracks":uris.copy,@"trackIDs":prepared.copy};
        uint64_t (^request)(void)=^{
            uint64_t start=clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
            [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineLyricsRequested" object:nil userInfo:download];
            return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)-start;
        };
        uint64_t on=request();
        pumpUntil(^BOOL{return [[NSDictionary dictionaryWithContentsOfURL:file error:nil][@"members"] count]==20001;});
        [SGPixieLyricsBridge setDownloadsEnabled:NO];
        uint64_t off=request();
        __block uint64_t removed=0;
        uint64_t start=clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
        [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineLyricsRemoved" object:nil userInfo:download];
        dispatch_async(dispatch_get_main_queue(),^{ removed=clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)-start; });
        pumpUntil(^BOOL{return removed>0;});
        printf("10000 tracks: lyrics request main CPU on %.3f ms, off %.3f ms, removal %.3f ms\n",on/1e6,off/1e6,removed/1e6);
        pumpUntil(^BOOL{return [[NSDictionary dictionaryWithContentsOfURL:file error:nil][@"members"] count]==10001;});
        CHECK(on<NSEC_PER_SEC/120 && off<NSEC_PER_SEC/120 && removed<NSEC_PER_SEC/60);
        return;
    }
    if ([mode isEqual:@"responsive"]) {
        NSMutableArray *uris=NSMutableArray.array;
        for (NSUInteger i=0;i<1024;i++) [uris addObject:[NSString stringWithFormat:@"spotify:track:%022lu",(unsigned long)i]];
        __block NSUInteger checked=0,atMainEvent=0;
        fixturePins(^{ if (!checked++) dispatch_async(dispatch_get_main_queue(),^{atMainEvent=checked;}); });
        SGLyricsSetOrder(@[@"musixmatch"]);SGSetEnabled(SGKeyLyricsOffline,YES);SGSetEnabled(SGKeyPixieLyrics,YES);SGPrefsChanged();
        SGPixieLyricsSettingsChanged();pumpUntil(^BOOL{return fixtureLibrary()!=nil;});fixtureAnswerLibrary(uris,nil);
        pumpUntil(^BOOL{return atMainEvent!=0;});CHECK(atMainEvent<uris.count);return;
    }
    CHECK(([@{@"version":@1,@"members":@[a],@"suppressed":@[a],@"providerUntil":@{},@"marks":@{},@"options":@[]}
        writeToURL:file error:nil]));
    __block BOOL ready=NO;dispatch_async(dispatch_get_main_queue(),^{ready=YES;});pumpUntil(^BOOL{return ready;});
    BOOL removal=[mode isEqual:@"coldRemoval"];
    if (removal) {
        [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineTracksRemoved" object:@[ua]];
        pumpUntil(^BOOL{return [[NSDictionary dictionaryWithContentsOfURL:file error:nil][@"suppressed"] count]==0;});
    } else {
        __block BOOL cleared=NO;SGPixieLyricsDeleteSaved(^(unsigned long long bytes){cleared=!bytes;});
        pumpUntil(^BOOL{return fixtureLibrary()!=nil;});fixtureAnswerLibrary(@[ua],nil);
        pumpUntil(^BOOL{return cleared && [SGPixieLyricsCounts()[@"deferred"] integerValue]==1;});
    }
    SGLyricsSetOrder(@[@"musixmatch"]);SGSetEnabled(SGKeyLyricsOffline,YES);SGSetEnabled(SGKeyPixieLyrics,YES);SGPrefsChanged();
    __block NSString *asked;
    SGLyricsProviderFor(@"musixmatch").ask=^(SGLyricsQuery *q,void (^answer)(SGLyricsResult *)){asked=q.trackID;};
    SGPixieLyricsSettingsChanged();pumpUntil(^BOOL{return fixtureLibrary()!=nil;});fixtureAnswerLibrary(removal?@[ua]:@[ua,ub],nil);
    pumpUntil(^BOOL{return asked!=nil;});CHECK([asked isEqual:removal?a:b]);
}
static void checkPixieQueue(void) {
    NSString *a=@"aaaaaaaaaaaaaaaaaaaaaa", *b=@"bbbbbbbbbbbbbbbbbbbbbb", *c=@"cccccccccccccccccccccc";
    NSString *(^uri)(NSString *)=^(NSString *t){return [@"spotify:track:" stringByAppendingString:t];};
    CHECK(!SGPixieLyricsAvailable());
    SGPixieLyricsSettingsChanged(); CHECK(!fixtureLibrary());
    NSURL *base=[NSURL fileURLWithPath:sg_testStore];
    SGLyricsStoreConfigureForTests([base URLByAppendingPathComponent:@"Lyrics"],1000,30*1024*1024);
    fixtureCompanion(base); CHECK(SGPixieLyricsAvailable());
    SGLyricsSetOrder(@[@"musixmatch"]);
    SGSetEnabled(SGKeyLyricsOffline,YES);SGSetEnabled(SGKeyPixieLyrics,YES);SGPrefsChanged();
    __block void (^held)(SGLyricsResult *);
    NSString *playing = @"dddddddddddddddddddddd";
    __block void (^playbackMiss)(SGLyricsResult *);
    SGLyricsProvider *provider=SGLyricsProviderFor(@"musixmatch");
    __block NSInteger misses=0,temporary=0;
    provider.ask=^(SGLyricsQuery *q,void (^reply)(SGLyricsResult *)) {
        if ([q.trackID isEqual:playing]) {
            q.requestContext.definiteMiss = YES;
            playbackMiss = reply;
            return;
        }
        CHECK([q.title isEqual:@"Named song"] && [q.artist isEqual:@"Artist"]);
        if ([q.trackID isEqual:b]) { misses++; q.requestContext.definiteMiss=YES;reply(nil); }
        else if ([q.trackID isEqual:c]) { temporary++; [q.requestContext noteFailure:YES];reply(nil); }
        else held=reply;
    };
    SGPixieLyricsSettingsChanged();pumpUntil(^BOOL{return fixtureLibrary()!=nil;});
    void (^staleScan)(NSArray *,NSString *) = fixtureTakeLibrary();
    SGSetEnabled(SGKeyLyricsOffline,NO);SGPrefsChanged();SGPixieLyricsSettingsChanged();
    CHECK(![[SGPixieLyricsBridge settingsSnapshot][@"scan_active"] boolValue]);
    [SGPixieLyricsBridge setDownloadsEnabled:YES];
    pumpUntil(^BOOL{return fixtureLibrary()!=nil;});
    staleScan(nil,@"cancelled");
    CHECK(![SGPixieLyricsCounts()[@"failed"] boolValue]);
    fixtureAnswerLibrary(@[],nil);
    pumpUntil(^BOOL{return [[SGPixieLyricsBridge settingsSnapshot][@"library_known"] boolValue];});
    [SGPixieLyricsBridge setDownloadsEnabled:NO];
    NSDictionary *empty = [SGPixieLyricsBridge settingsSnapshot];
    CHECK(![empty[@"enabled"] boolValue] && [empty[@"tracks"] isEqual:@0] && [empty[@"batch"][@"total"] isEqual:@0]);
    [SGPixieLyricsBridge setDownloadsEnabled:YES];
    pumpUntil(^BOOL{return fixtureLibrary()!=nil;});
    fixtureBlockPolicy(YES);
    [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineTrackDownloaded" object:uri(a)];
    pumpUntil(^BOOL{return [SGPixieLyricsCounts()[@"missing"] integerValue]==1;});
    NSUInteger checks = fixtureAdvanceBlocked();
    CHECK(checks && fixtureAdvanceBlocked()==checks && !held);
    __block BOOL playbackEnded = NO;
    SGLyricsFetch(playing, ^(SGLyricsResult *answer) { CHECK(!answer); playbackEnded = YES; });
    pumpUntil(^BOOL { return playbackMiss != nil; });
    NSUInteger beforePlayback = fixturePlaybackChecks();
    fixtureAllowPolicy();
    pumpUntil(^BOOL { return fixturePlaybackChecks() > beforePlayback; });
    NSUInteger yielding = fixturePlaybackChecks();
    for (unsigned i=0; i<8; i++) {
        __block BOOL serviced = NO;
        [NSRunLoop.mainRunLoop performBlock:^{ serviced = YES; }];
        pumpUntil(^BOOL { return serviced; });
    }
    CHECK(fixturePlaybackChecks() == yielding && !held);
    __block NSUInteger idleNotes = 0;
    id idle = [NSNotificationCenter.defaultCenter addObserverForName:SGLyricsPlaybackRequestsDidIdleNotification object:nil queue:nil
        usingBlock:^(NSNotification *n) { CHECK(NSThread.isMainThread && !SGLyricsPlaybackRequestsActive()); idleNotes++; }];
    playbackMiss(nil);
    pumpUntil(^BOOL{return held!=nil;});
    CHECK(playbackEnded && idleNotes == 1);
    [NSNotificationCenter.defaultCenter removeObserver:idle];
    held(nil); held=nil;
    setFixturePathStatus(nw_path_status_unsatisfied);
    pumpUntil(^BOOL{return [[SGPixieLyricsBridge settingsSnapshot][@"batch"][@"waiting"] length] != 0;});
    setFixturePathStatus(nw_path_status_satisfied);
    pumpUntil(^BOOL{return held!=nil;});
    fixtureAnswerLibrary(@[uri(b),uri(c)],nil); // older scan didn't include the completed song
    held(madeUpLyrics(@"Saved by Pixie",SGKaraokeTimingWords));held=nil;
    pumpUntil(^BOOL{return [SGPixieLyricsCounts()[@"saved"] integerValue]==1 && [SGPixieLyricsCounts()[@"deferred"] integerValue]==2;});
    CHECK(misses==1 && temporary==1 && !SGLyricsKeptAnswer(a));
    NSDictionary *outcomes = [SGPixieLyricsBridge settingsSnapshot][@"batch"];
    CHECK([outcomes[@"not_found"] isEqual:@1] && [outcomes[@"failed"] isEqual:@1]);
    SGSetEnabled(SGKeyPixieLyrics,NO);SGPrefsChanged();SGPixieLyricsSettingsChanged();
    SGSetEnabled(SGKeyPixieLyrics,YES);SGPrefsChanged();SGPixieLyricsSettingsChanged();
    pumpUntil(^BOOL{return fixtureLibrary()!=nil;});fixtureAnswerLibrary(@[uri(a),uri(b),uri(c)],nil);
    pumpUntil(^BOOL{return [SGPixieLyricsCounts()[@"saved"] integerValue]==1;});CHECK(misses==1 && temporary==1);
    // A failed scan must not remove a saved track or manufacture a verified empty library.
    SGPixieLyricsDownloadMissing();fixtureAnswerLibrary(nil,@"unavailable");
    CHECK([SGPixieLyricsCounts()[@"failed"] boolValue] && [SGPixieLyricsCounts()[@"saved"] integerValue]==1);
    SGLyricsRestoreSourceChoice(playing, @"musixmatch");
    SGLyricsKeepChosen(playing, madeUpLyrics(@"Picked", SGKaraokeTimingWords));
    CHECK(SGLyricsChosenSource(playing) && SGLyricsKeptAnswer(playing));
    __block BOOL deleted=NO; SGPixieLyricsDeleteSaved(^(unsigned long long size){CHECK(!size);deleted=YES;});
    fixtureAnswerLibrary(@[uri(a),uri(b),uri(c)],nil);
    pumpUntil(^BOOL{return deleted && [SGPixieLyricsCounts()[@"deferred"] integerValue]==3;});
    CHECK(!SGLyricsChosenSource(playing) && !SGLyricsKeptAnswer(playing) && SGLyricsMayHave(playing));
    CHECK(!held);
    [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineTracksRemoved" object:@[uri(a),uri(b)]];
    [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineTrackDownloaded" object:uri(a)];
    pumpUntil(^BOOL{return held!=nil;});
    void (^stale)(SGLyricsResult *)=held;held=nil;
    [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineTracksRemoved" object:@[uri(a)]];
    pumpUntil(^BOOL{return [SGPixieLyricsCounts()[@"missing"] integerValue]==1;});
    stale(madeUpLyrics(@"Removed",SGKaraokeTimingWords));
    [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineTrackDownloaded" object:uri(a)];
    pumpUntil(^BOOL{return held!=nil;});held(madeUpLyrics(@"Downloaded again",SGKaraokeTimingWords));held=nil;
    pumpUntil(^BOOL{return [SGPixieLyricsCounts()[@"saved"] integerValue]==1;});
    // State 3 can disappear temporarily. Neither its payload nor its miss history is deleted.
    SGPixieLyricsDownloadMissing();fixtureAnswerLibrary(@[],nil);
    pumpUntil(^BOOL{return [SGPixieLyricsCounts()[@"saved"] integerValue]==0;});knownFile(a,YES);
    SGLyricsStoreConfigureForTests([base URLByAppendingPathComponent:@"Lyrics"],1,30*1024*1024);
    NSUInteger reads=fixtureMetadataReads();
    SGPixieLyricsDownloadMissing();fixtureAnswerLibrary(@[uri(a),uri(b)],nil);
    NSURL *ledger=[base URLByAppendingPathComponent:@"PixieLyrics/queue.plist"];
    pumpUntil(^BOOL{return [SGPixieLyricsCounts()[@"capacity"] integerValue]==1 &&
        [[NSDictionary dictionaryWithContentsOfURL:ledger error:nil][@"writableBytes"] isEqual:@0];});
    CHECK(fixtureMetadataReads()==reads);
    SGSetEnabled(SGKeyPixieLyricsPaused,YES);SGPrefsChanged();SGPixieLyricsSettingsChanged();
    SGLyricsStoreDelete(a);
    pumpUntil(^BOOL{return ![SGPixieLyricsCounts()[@"saved"] integerValue] && ![SGPixieLyricsCounts()[@"capacity"] integerValue];});
    // A deferred request gets its retry even if the final pending entry is already on disk.
    SGLyricsStoreConfigureForTests([base URLByAppendingPathComponent:@"Lyrics"],10,30*1024*1024);
    SGLyricsResult *saved=madeUpLyrics(@"Earlier playback",SGKaraokeTimingWords);
    SGLyricsStoreSave(b,saved.karaokeLines,saved.provider);
    pumpUntil(^BOOL{return [SGPixieLyricsCounts()[@"saved"] integerValue]==1;});
    __block NSUInteger attempts=0;
    __block NSTimeInterval earliestSecondAsk=0;
    provider.ask=^(SGLyricsQuery *q,void (^reply)(SGLyricsResult *)){
        CHECK([q.trackID isEqual:a]);attempts++;
        if (attempts==1) {
            earliestSecondAsk=NSDate.date.timeIntervalSince1970+1;
            [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineTrackDownloaded" object:uri(b)];
            [q.requestContext noteResponse:[[NSHTTPURLResponse alloc]initWithURL:[NSURL URLWithString:@"https://fixture.invalid"] statusCode:429 HTTPVersion:nil headerFields:@{@"Retry-After":@"1"}] error:nil]; reply(nil);
        } else { CHECK(NSDate.date.timeIntervalSince1970 >= earliestSecondAsk); reply(saved); }
    };
    SGSetEnabled(SGKeyPixieLyricsPaused,NO);SGPrefsChanged();SGPixieLyricsSettingsChanged();
    pumpUntil(^BOOL{return [SGPixieLyricsCounts()[@"saved"] integerValue]==2;});CHECK(attempts==2);
    NSString *payload = [[SGDataSHA256([a dataUsingEncoding:NSUTF8StringEncoding]) stringByAppendingPathExtension:@"plist"] copy];
    CHECK([NSFileManager.defaultManager removeItemAtURL:[[base URLByAppendingPathComponent:@"Lyrics"] URLByAppendingPathComponent:payload] error:nil]);
    pumpUntil(^BOOL{return attempts==3 && [SGPixieLyricsCounts()[@"saved"] integerValue]==2;});
    [SGPixieLyricsBridge setDownloadsEnabled:NO];
    fixtureProjection(a,@"Earlier projection");
    fixtureProjection(b,@"Other song");
    [SGPixieLyricsBridge setDownloadsEnabled:YES];
    [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineLyricsScanProgress" object:nil
        userInfo:@{@"completed":@128,@"total":@179}];
    NSDictionary *scan=[SGPixieLyricsBridge settingsSnapshot];
    CHECK([scan[@"scan_completed"] isEqual:@128] && [scan[@"scan_total"] isEqual:@179]);
    fixtureAnswerLibrary(@[uri(a),uri(b)],nil);
    pumpUntil(^BOOL{return [[SGPixieLyricsBridge settingsSnapshot][@"all_saved"] boolValue];});
    SGLyricsResult *manual=madeUpLyrics(@"Hand picked",SGKaraokeTimingWords);
    manual.sourceChoice=@"musixmatch";
    SGLyricsStoreSaveAnswer(b,manual.karaokeLines,manual.provider,manual,SGLyricsLease.new,nil,nil);
    provider.ask=^(SGLyricsQuery *q,void (^reply)(SGLyricsResult *)){held=reply;};
    SGSetEnabled(SGKeyLyricsPreferWordTiming,!SGFlag(SGKeyLyricsPreferWordTiming,NO));
    pumpUntil(^BOOL{return held!=nil;});
    [SGPixieLyricsBridge cancelDownloads];
    held(madeUpLyrics(@"Cancelled",SGKaraokeTimingWords)); held=nil;
    CHECK(![[SGPixieLyricsBridge settingsSnapshot][@"batch"][@"active"] boolValue]);
    SGLyricsProviderFor(@"netease").ask=^(SGLyricsQuery *q,void (^reply)(SGLyricsResult *)){
        reply(madeUpLyrics(@"a gr**n lamp",SGKaraokeTimingWords));
    };
    SGLyricsProviderFor(@"amll").ask=^(SGLyricsQuery *q,void (^reply)(SGLyricsResult *)){
        CHECK([q.trackID isEqual:a]);
        reply(madeUpLyrics(@"a green lamp",SGKaraokeTimingWords));
    };
    SGLyricsSetOrder(@[@"netease", @"amll"]);
    pumpUntil(^BOOL{return [[SGPixieLyricsBridge settingsSnapshot][@"batch"][@"saved"] integerValue]==2;});
    __block BOOL diskUpdated=NO, manualKept=NO;
    __block NSUInteger projections=0;
    SGLyricsStoreLoad(b,^(NSArray *lines,NSString *credit,SGLyricsResult *origin){
        CHECK([SGKaraokeLineText(lines.firstObject) isEqual:@"Hand picked"] && [origin.sourceChoice isEqual:@"musixmatch"]);
        manualKept=YES;
    });
    SGLyricsStoreLoad(a,^(NSArray *lines,NSString *credit,SGLyricsResult *origin){
        CHECK([SGKaraokeLineText(lines.firstObject) isEqual:@"a gr**n lamp"]);
        CHECK([SGKaraokeLineText(SGLyricsSelectWords(lines, YES).firstObject) isEqual:@"a green lamp"]);diskUpdated=YES;
    });
    pumpUntil(^BOOL{return diskUpdated && manualKept;});
    for (NSString *track in @[a,b]) SGPixieSavedLines(track,^(NSArray *lines,NSString *credit){
        CHECK([SGKaraokeSourceText(lines.firstObject) isEqual:@"a gr**n lamp"]);
        projections++;
    });
    pumpUntil(^BOOL{return projections==2;});
    SGLyricsResult *choice=madeUpLyrics(@"My selection",SGKaraokeTimingWords);
    choice.sourceChoice=@"musixmatch";
    SGLyricsStoreSaveAnswer(a,choice.karaokeLines,choice.provider,choice,SGLyricsLease.new,nil,nil);
    SGLyricsUseOfflineAnswer(a,choice);
    __block BOOL missed=NO;
    provider.ask=^(SGLyricsQuery *q,void (^reply)(SGLyricsResult *)){
        if ([q.trackID isEqual:a]) { missed=YES; q.requestContext.definiteMiss=YES; reply(nil); }
        else held=reply;
    };
    SGLyricsSetOrder(@[@"musixmatch"]);
    pumpUntil(^BOOL{return held || missed;});
    if (held) { held(nil); held=nil; }
    pumpUntil(^BOOL{return missed;});
    __block BOOL preserved=NO;
    SGLyricsStoreLoad(a,^(NSArray *lines,NSString *credit,SGLyricsResult *origin){
        CHECK([origin.sourceChoice isEqual:@"musixmatch"] && [SGKaraokeLineText(lines.firstObject) isEqual:@"My selection"]);
        preserved=YES;
    });
    pumpUntil(^BOOL{return preserved;});
    CHECK(SGLyricsKeptAnswer(a)==choice);
    provider.ask=^(SGLyricsQuery *q,void (^reply)(SGLyricsResult *)){ held=reply; };
    SGSetEnabled(SGKeyLyricsPreferWordTiming,!SGFlag(SGKeyLyricsPreferWordTiming,NO));
    pumpUntil(^BOOL{return held!=nil;});
    stale=held;held=nil;
    deleted=NO;
    [SGPixieLyricsBridge deleteSavedLyricsWithCompletion:^(NSString *error){CHECK(!error);deleted=YES;}];
    fixtureAnswerLibrary(@[uri(a),uri(b)],nil);
    stale(saved);
    pumpUntil(^BOOL{return deleted && ![[SGPixieLyricsBridge settingsSnapshot][@"scan_active"] boolValue] &&
        [SGPixieLyricsCounts()[@"deferred"] integerValue]==2;});
    CHECK(!held && ![SGPixieLyricsCounts()[@"saved"] integerValue]);
    knownFile(a,NO);
    [SGPixieLyricsBridge downloadMissing];
    pumpUntil(^BOOL{return fixtureLibrary()!=nil;});
    fixtureAnswerLibrary(@[uri(a)],nil);
    pumpUntil(^BOOL{return held!=nil;});
    [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineLyricsRemoved" object:nil userInfo:@{@"tracks":@[uri(a)]}];
    pumpUntil(^BOOL{return ![[SGPixieLyricsBridge settingsSnapshot][@"batch"][@"active"] boolValue];});
    CHECK(![SGPixieLyricsCounts()[@"missing"] integerValue]);
    [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineLyricsRequested" object:nil userInfo:@{@"tracks":@[uri(c)]}];
    CHECK(![[SGPixieLyricsBridge settingsSnapshot][@"all_saved"] boolValue]);
    provider.ask=^(SGLyricsQuery *q,void (^reply)(SGLyricsResult *)){
        reply(madeUpLyrics(@"Source A",SGKaraokeTimingWords));
    };
    [SGPixieLyricsBridge downloadMissing];
    fixtureAnswerLibrary(@[uri(c)],nil);
    pumpUntil(^BOOL{return [[SGPixieLyricsBridge settingsSnapshot][@"batch"][@"saved"] integerValue]==1;});
    NSString *padding=[@"x" stringByPaddingToLength:8192 withString:@"x" startingAtIndex:0];
    SGLyricsStoreSave(b,SGKaraokeStaticLines(@[padding]),@"Foreground");
    __block unsigned long long used=0;
    SGLyricsStoreSize(^(unsigned long long bytes){used=bytes;});
    pumpUntil(^BOOL{return used!=0;});
    CHECK(used>8192);
    SGLyricsStoreConfigureForTests([base URLByAppendingPathComponent:@"Lyrics"],10,used+1024);
    __block BOOL fetched=NO;
    SGLyricsProviderFor(@"netease").ask=^(SGLyricsQuery *q,void (^reply)(SGLyricsResult *)){
        CHECK([q.trackID isEqual:c]); fetched=YES;
        reply(SGLyricsResultWithLines(SGKaraokeStaticLines(@[[padding substringToIndex:4096]]),@"Source B"));
    };
    SGLyricsSetOrder(@[@"netease"]);
    pumpUntil(^BOOL{return fetched && [SGPixieLyricsCounts()[@"capacity"] integerValue]==1;});
    CHECK([[SGPixieLyricsBridge settingsSnapshot][@"batch"][@"failed"] integerValue]==1);
    __block BOOL diskRetained=NO, projectionRetained=NO;
    SGLyricsStoreLoad(c,^(NSArray *lines,NSString *credit,SGLyricsResult *origin){
        CHECK([SGKaraokeLineText(lines.firstObject) isEqual:@"Source A"]);diskRetained=YES;
    });
    SGPixieSavedLines(c,^(NSArray *lines,NSString *credit){
        CHECK([SGKaraokeLineText(lines.firstObject) isEqual:@"Source A"]);projectionRetained=YES;
    });
    pumpUntil(^BOOL{return diskRetained && projectionRetained;});
    puts("PASS: fetched Source B exceeded remaining disk budget; disk and projected lyrics retained Source A");
    puts("PASS: absent/late companion, cold metadata, verified scan vs. completion, misses/backoff, stale delivery, bulk removal, explicit delete and re-download");
    [SGPixieLyricsBridge setDownloadsEnabled:NO];
    SGLyricsStoreConfigureForTests([base URLByAppendingPathComponent:@"Playlist"],1000,30*1024*1024);
    SGLyricsSetOrder(@[SGImportedLRCKey]);
    CHECK(![[SGPixieLyricsBridge settingsSnapshot][@"available"] boolValue]);
    SGLyricsSetOrder(@[SGImportedLRCKey,@"musixmatch"]);
    fixtureBlockPolicy(NO);
    NSMutableArray *playlist = NSMutableArray.array;
    for (unsigned i=0;i<15;i++) [playlist addObject:[NSString stringWithFormat:@"spotify:track:%022u",i]];
    NSString *freshTrack=@"eeeeeeeeeeeeeeeeeeeeee";
    __block void (^freshReply)(SGLyricsResult *);
    __block BOOL retrying=NO;
    provider.ask=^(SGLyricsQuery *q,void (^reply)(SGLyricsResult *)){
        if (!retrying) {
            CHECK([q.trackID isEqual:freshTrack]);
            freshReply=reply;
            return;
        }
        CHECK([playlist containsObject:uri(q.trackID)]);
        reply(madeUpLyrics(@"Playlist",SGKaraokeTimingWords));
    };
    [SGPixieLyricsBridge setDownloadsEnabled:YES];
    pumpUntil(^BOOL{return fixtureLibrary()!=nil;});
    fixtureAnswerLibrary(playlist,nil);
    pumpUntil(^BOOL{return [[SGPixieLyricsBridge settingsSnapshot][@"batch"][@"can_start"] boolValue];});
    NSDictionary *snapshot=[SGPixieLyricsBridge settingsSnapshot];
    CHECK([snapshot[@"source"] isEqual:@"Musixmatch"]);
    CHECK([snapshot[@"batch"][@"total"] integerValue]==15 && [snapshot[@"batch"][@"completed"] integerValue]==0);
    [SGPixieLyricsBridge downloadMissing];
    pumpUntil(^BOOL{return ![[SGPixieLyricsBridge settingsSnapshot][@"statistics_loading"] boolValue];});
    fixtureAnswerLibrary(nil,@"unavailable");
    NSDictionary *failure=[SGPixieLyricsBridge settingsSnapshot];
    CHECK([failure[@"unavailable_reason"] isEqual:@"Could not verify downloaded songs"]);
    CHECK(![failure[@"scan_active"] boolValue] && ![failure[@"batch"][@"active"] boolValue]);
    CHECK([failure[@"available"] boolValue] && [failure[@"batch"][@"can_start"] boolValue]);
    NSUInteger beforeResume=fixtureMetadataReads();
    __block BOOL resumed=NO;
    fixtureResumePathAndDrain(^{resumed=YES;});
    pumpUntil(^BOOL{return resumed;});
    CHECK(fixtureMetadataReads()==beforeResume);
    [NSNotificationCenter.defaultCenter postNotificationName:@"SAPOfflineTrackDownloaded" object:uri(freshTrack)];
    pumpUntil(^BOOL{return freshReply!=nil;});
    NSDictionary *fresh=[SGPixieLyricsBridge settingsSnapshot];
    CHECK([fresh[@"batch"][@"active"] boolValue] && [fresh[@"batch"][@"total"] integerValue]==1);
    CHECK([fresh[@"batch"][@"kind"] isEqual:@"download"] && [fresh[@"batch"][@"can_start"] boolValue]);
    CHECK([fresh[@"unavailable_reason"] isEqual:@"Could not verify downloaded songs"]);
    freshReply(madeUpLyrics(@"Fresh download",SGKaraokeTimingWords)); freshReply=nil;
    pumpUntil(^BOOL{return [[SGPixieLyricsBridge settingsSnapshot][@"batch"][@"saved"] integerValue]==1;});
    knownFile(freshTrack,YES);
    CHECK(![[SGPixieLyricsBridge settingsSnapshot][@"batch"][@"active"] boolValue]);
    fixtureBlockPolicy(NO);
    retrying=YES;
    [SGPixieLyricsBridge downloadMissing];
    fixtureAnswerLibrary(playlist,nil);
    pumpUntil(^BOOL{
        NSDictionary *batch=[SGPixieLyricsBridge settingsSnapshot][@"batch"];
        if ([batch[@"completed"] integerValue]) CHECK([batch[@"total"] integerValue]==15);
        return [batch[@"saved"] integerValue]==15;
    });
    fixtureAllowPolicy();
    puts("PASS: failed scan leaves 15 deferred tracks idle, new completion saves automatically, retry saves all 15");
}
