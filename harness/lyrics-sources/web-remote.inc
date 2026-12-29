#import "remote-feed.inc"

NSNotificationName const SGRAutoTranslationDidChangeNotification = @"fixture.autoTranslation";
NSNotificationName const SGLyricsTranslationsDidChangeNotification = @"fixture.translationsChanged";
NSNotificationName const SGLyricsWordTimingDidChangeNotification = @"fixture.wordTiming";

static NSHashTable<id<SGPlayerStateObserver>> *remoteObservers;
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    [remoteObservers addObject:observer];
}
NSArray *SGPlayerUpcomingTracks(SPTPlayerState *state, NSUInteger limit) { return @[]; }
NSURL *SGTrackPicture(NSDictionary *metadata, BOOL small) { return nil; }
NSString *SGLyricsGeminiLanguage(void) { return @"ko"; }
NSURL *SGLyricsTestCacheRoot(void) {
    NSURL *root = [NSURL fileURLWithPath:sg_testStore isDirectory:YES];
    return [root URLByAppendingPathComponent:@"remote-translations" isDirectory:YES];
}

@interface RemotePlayerState : HarnessLyricsState
@property (nonatomic) double duration, playbackSpeed;
@property (nonatomic) BOOL isPlaying, isLoading;
@property (nonatomic) SPTPlayerOptions *options;
@end
@implementation RemotePlayerState
@end

@interface RemoteSubscriber : NSObject
@property (nonatomic) SGWebRemoteFeed *feed;
@property (nonatomic) NSDictionary *lyrics;
@end
@implementation RemoteSubscriber
- (void)stateChanged { self.lyrics = self.feed.snapshot[@"lyrics"]; }
@end

static RemoteSubscriber *subscribeRemote(void) {
    RemoteSubscriber *subscriber = [RemoteSubscriber new];
    subscriber.feed = [SGWebRemoteFeed new];
    subscriber.feed.server = (id)subscriber;
    [subscriber stateChanged];
    return subscriber;
}

static void checkPausedRemote(NSString *key) {
    id reader = SGKaraokeAcquireReader();
    CHECK(!SGKaraokeRuns() && SGKaraokeTrackFor(key) == sg_fixtureState.track);
    NSUInteger baseline = SGRestartCount();
    SGKaraokeReaderWillChange();
    SGSetInt(SGKeySingPart, 1);
    CHECK(SGRestartCount() == baseline + 1);
    SGSetInt(SGKeySingPart, 0);
    CHECK(SGRestartCount() == baseline);
    RemoteSubscriber *subscriber = subscribeRemote();
    pumpUntil(^BOOL { return sg_importedReplies[key] != nil; });
    sg_importedReplies[key](madeUpLyrics(@"Imported line", SGKaraokeTimingLine));
    pumpUntil(^BOOL { return [subscriber.lyrics[@"lines"] count] > 0; });
    CHECK([subscriber.lyrics[@"lines"][0][@"text"] isEqual:@"Imported line"]);
    CHECK([subscriber.lyrics[@"delayMs"] isEqual:@375]);
    CHECK([subscriber.lyrics[@"timing"] isEqual:@"line"]);
    SGKaraokeLine *translated = [SGKaraokeLinesForTrack(key).firstObject copy];
    translated.translation = @"번역";
    translated.translationMade = YES;
    __block BOOL saved = NO, removed = NO;
    SGLyricsSaveTranslationWithCompletion(key, @"ko", @[translated], ^(BOOL durable, NSError *error) {
        if (!durable || error) HARNESS_FAIL(@"Translation save failed: %@", error);
        saved = YES;
    });
    pumpUntil(^BOOL { return saved && [subscriber.lyrics[@"lines"][0][@"translation"] isEqual:@"번역"]; });
    SGLyricsDeleteTranslationWithCompletion(key, @"ko", ^(NSError *error) {
        CHECK(!error);
        removed = YES;
    });
    pumpUntil(^BOOL { return removed && [subscriber.lyrics[@"lines"][0][@"translation"] isEqual:@""]; });
    CHECK(reader && !SGKaraokeRuns());
}

static void checkRemoteReader(void) {
    // The store fsyncs its parent with O_NOFOLLOW. Keep that parent inside the fixture, not /tmp.
    CHECK([NSFileManager.defaultManager createDirectoryAtURL:SGLyricsTestCacheRoot() withIntermediateDirectories:NO attributes:nil error:nil]);
    SGSetEnabled(SGKeyStock, YES);
    SGLyricsSetOrder(@[]);
    remoteObservers = NSHashTable.weakObjectsHashTable;
    RemotePlayerState *state = [RemotePlayerState new];
    state.isPaused = YES;
    state.track = [HarnessLyricsTrack new];
    NSString *key = state.track.URI = @"spotify:local:Artist:Album:Song:120";
    sg_fixtureState = (id)state;
    sg_linkedSong = key;
    sg_importedReplies = [NSMutableDictionary dictionary];
    SGSetInt(SGKeyLyricsDelay, 0);
    SGLyricsSetTrackOffsetMs(key, 375);
    @autoreleasepool { checkPausedRemote(key); }
    CHECK(!remoteObservers.allObjects.count);
    sg_importedReplies[key] = nil;
    sg_linkedSong = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGImportedLRCDidChangeNotification object:@[key]];
    id reader = SGKaraokeAcquireReader();
    RemoteSubscriber *subscriber = subscribeRemote();
    CHECK(![subscriber.lyrics[@"lines"] count]);
    pumpUntil(^BOOL { return sg_importedReplies[key] != nil; });
    SGLyricsProviderFor(@"lrclib").ask = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
        done(SGLrcLibRecordResult(@{@"instrumental": @YES}));
    };
    sg_importedReplies[key](nil);
    pumpUntil(^BOOL { return !SGKaraokeLooking(key); });
    CHECK(![subscriber.lyrics[@"lines"] count] && !SGKaraokeLinesForTrack(key).count);
    state.track = [HarnessLyricsTrack new];
    state.track.URI = @"spotify:track:next";
    for (id<SGPlayerStateObserver> observer in remoteObservers.allObjects) [observer playerStateDidChange:(id)state];
    pumpUntil(^BOOL { return [subscriber.lyrics[@"delayMs"] isEqual:@0]; });
    CHECK(reader && SGKaraokeTrackFor(@"next") == (id)state.track);
    sg_launchReader = SGKaraokeAcquireReader();
    reader = nil;
    CHECK(SGKaraokeRuns() && SGKaraokeTrackFor(@"next") == (id)state.track);
    puts("Web remote: missed import deletion, paused single-song translation removal and permanent reader restart eligibility passed");
}
