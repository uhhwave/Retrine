#import "Shared/ShaderPort/SGPortCards.h"
#import "Shared/Player/SpeedPitch.h"

extern BOOL harnessPlaying;
extern double harnessRate;
extern int64_t cardDeadline;
extern __weak dispatch_source_t cardTimer;
extern void (^cardSnapshot)(UIImage *, NSError *);
extern NSString *cardText, *cardCSS;
extern NSBundle *cardBundle;
extern UIImage *overBudget;

static void deliverCard(UIImage *picture) {
    HARNESS_AWAIT(cardSnapshot != nil);
    void (^reply)(UIImage *, NSError *) = cardSnapshot;
    cardSnapshot = nil;
    reply(picture, picture ? nil : [NSError errorWithDomain:@"fixture" code:1 userInfo:nil]);
}

static SGShaderPortFeed *liveFeed, *encoding;
static NSURL *cachedPrism;
static void (^finishMovie)(NSURL *);
void checkSurfaces(void);
void SGShaderPortCancelLockClip(void) { finishMovie = nil; }
void SGShaderPortLockClip(SGPortShader *shader, SGShaderPortFeed *feed, BOOL allowRender, void (^done)(NSURL *)) {
    if (!allowRender) {
        HARNESS_CHECK(shader.builtInPrism);
        done(cachedPrism);
        return;
    }
    encoding = feed;
    finishMovie = done;
}
BOOL SGKaraokeLooking(NSString *trackID) { return NO; }
static UIImage *preview(id art);
static NSURL *video(id art);
BOOL SGLyricsClipWriteWithLayout(NSURL *file, CGImageRef backdrop, CGImageRef cover, NSString *previous, NSString *line,
                                 NSString *translation, NSString *next, CGSize size, SGLyricsClipStyle style,
                                 SGLyricsClipLayout layout, BOOL (^current)(void)) {
    HARNESS_CHECK(style == SGLyricsClipStill && CGSizeEqualToSize(size, CGSizeMake(480, 640)));
    return recordClip(file, @"card", nil, current) && writeFrame(file, backdrop);
}

static void publishMovie(NSString *file) {
    HARNESS_CHECK(finishMovie);
    void (^done)(NSURL *) = finishMovie;
    finishMovie = nil;
    done([cacheRoot URLByAppendingPathComponent:file]);
    finishPoster();
    drainMain();
}

static void palette(NSString *uri) {
    liveFeed.trackURI = uri;
    liveFeed.artwork = blue;
    liveFeed.color0 = UIColor.blueColor;
    [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortPaletteReadyNotification object:uri];
    drainMain();
}

static void checkLockedPrism(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    harnessPlaying = YES;
    report();
    HARNESS_CHECK(!finishMovie && !artwork());
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    drainMain();
    publishMovie(@"prism.mp4");
    id previous = artwork();
    cachedPrism = video(previous);
    HARNESS_CHECK([cachedPrism.lastPathComponent isEqual:@"prism.mp4"]);
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    state = harnessState(@"locked-next", @"Locked song");
    report();
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = @{MPMediaItemPropertyTitle:@"Locked song", MPMediaItemPropertyArtist:@"Artist"};
    HARNESS_CHECK(!finishMovie && !SGShaderPortNeedsLockLyrics());
    finishPoster();
    drainMain();
    id current = artwork();
    HARNESS_CHECK(current && current != previous && !video(previous));
    HARNESS_CHECK([video(current) isEqual:cachedPrism] && preview(current) && !finishMovie);
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    drainMain();
    cachedPrism = nil;
    NSLog(@"Cached Prism reused across a locked track change without rendering");
}

static void checkLockedLyrics(void) {
    extern void (^harnessLyricsRequested)(NSString *);
    __block NSString *requested;
    harnessLyricsRequested = ^(NSString *trackID) { requested = trackID; };
    harnessLines(nil);
    state = harnessState(@"locked-lyrics", @"Song");
    report();
    id title = artwork();
    HARNESS_CHECK(title && SGShaderPortNeedsLockLyrics());
    HARNESS_AWAIT([requested isEqual:@"locked-lyrics"]);
    harnessLyricsRequested = nil;
    harnessLines(@[lineOf(@"First", 0, 10000), lineOf(@"Second", 10000, 20000)]);
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:requested];
    HARNESS_AWAIT(artwork() && artwork() != title);
    id first = artwork();
    HARNESS_CHECK(cardTimer && cardDeadline > 0 && preview(first));
    position = 10000;
    reportOnly();
    HARNESS_CHECK(artwork() && artwork() != first && preview(artwork()));
    position = 0;
    reportOnly();
    NSLog(@"Uncached background card acquired timed lyrics and changed cues");
}

void cloverChecks(void) {
    supported = @[MPNowPlayingInfoProperty3x4AnimatedArtwork];
    blue = image(UIColor.blueColor);
    liveFeed = SGShaderPortCurrentFeed();
    liveFeed.trackURI = @"prior";
    liveFeed.labels = @[@"Wrong", @"Old Artist"];
    liveFeed.artwork = image(UIColor.redColor);
    track(@"current", SGLockArtworkOff, nil, @[lineOf(@"Hello", 0, 4000)]);
    nativeInfo(nil);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setBool:YES forKey:SGKeyShaderPort];
    checkSurfaces();
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, @"builtin:prism");
    drainMain();
    HARNESS_CHECK(!finishMovie);
    harnessPlaying = YES;
    report();
    HARNESS_CHECK(finishMovie);
    harnessPlaying = NO;
    report();
    HARNESS_CHECK(!finishMovie);
    checkLockedPrism();
    // Model an imported shader that consumes track-specific feed inputs.
    SGShaderPortLockPick().builtInPrism = NO;
    state = harnessState(@"current", @"Song");
    nativeInfo(nil);
    report();
    HARNESS_CHECK([encoding.labels.firstObject isEqual:@"Song"] && [encoding.labels[1] isEqual:@"Artist"]);
    HARNESS_CHECK(!encoding.artwork && finishMovie);
    void (^stale)(NSURL *) = finishMovie;
    palette(@"current");
    HARNESS_CHECK(encoding.artwork == blue && encoding.color0);
    stale([cacheRoot URLByAppendingPathComponent:@"stale.mp4"]);
    publishMovie(@"current.mp4");
    HARNESS_CHECK(artwork() && [harnessSystem()[MPMediaItemPropertyArtist] isEqual:@"Artist"]);
    state = harnessState(@"intermediate", @"Song");
    report();
    HARNESS_CHECK(!artwork() && SGShaderPortLockOverride() && finishMovie);
    finishMovie(nil);
    HARNESS_CHECK(!SGShaderPortLockOverride());
    state = harnessState(@"current", @"Song");
    report();
    publishMovie(@"again.mp4");

    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    center.nowPlayingInfo = @{MPMediaItemPropertyTitle:@"Next", MPMediaItemPropertyArtist:@"Artist",
        MPNowPlayingInfoPropertyElapsedPlaybackTime:@0, MPNowPlayingInfoPropertyPlaybackRate:@0};
    [defaults setBool:NO forKey:SGKeyShaderPort];
    SGShaderPortChanged();
    HARNESS_CHECK([harnessSystem()[MPMediaItemPropertyArtist] isEqual:@"Artist"] && !artwork());
    state = harnessState(@"next", @"Next");
    report();
    HARNESS_CHECK([harnessSystem()[MPMediaItemPropertyArtist] isEqual:@"Hello"]);

    [defaults setBool:YES forKey:SGKeyShaderPort];
    SGShaderPortChanged();
    drainMain();
    HARNESS_CHECK([encoding.labels.firstObject isEqual:@"Next"] && !encoding.artwork);
    publishMovie(@"empty.mp4");
    id initial = artwork();
    HARNESS_CHECK(initial);
    palette(@"next");
    HARNESS_CHECK(encoding.artwork == blue);
    publishMovie(@"with-cover.mp4");
    HARNESS_CHECK(artwork() && artwork() != initial);
    palette(@"next");
    HARNESS_CHECK(!finishMovie);
    NSURL *bundle = [cacheRoot URLByAppendingPathComponent:@"Fonts.bundle"];
    NSURL *fonts = [bundle URLByAppendingPathComponent:@"CloverShaders/Fonts"];
    HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:fonts withIntermediateDirectories:YES attributes:nil error:nil]);
    cardBundle = [NSBundle bundleWithURL:bundle];
    for (NSString *file in @[@"spacemono-regular.ttf", @"spacemono-bold.ttf", @"spacemono-italic.ttf"])
        HARNESS_CHECK([file writeToURL:[fonts URLByAppendingPathComponent:file] atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    SGPortShader *imported = SGShaderPortLockPick();
    imported.lockStyle = @{@"css":@"body{color:white;}", @"fonts":@[@"Space Mono"]};
    imported.webLayoutPreference = @"fixture.web";
    [defaults setBool:YES forKey:imported.webLayoutPreference];
    track(@"card", SGLockArtworkOff, nil, @[lineOf(@"First", 0, 10000), lineOf(@"Second", 10000, 20000)]);
    nativeInfo(nil);
    HARNESS_AWAIT(cardSnapshot != nil);
    HARNESS_CHECK([cardCSS containsString:@"font-family:'Space Mono';font-weight:400;font-style:normal"]);
    HARNESS_CHECK([cardCSS containsString:@"font-family:'Space Mono';font-weight:700;font-style:normal"]);
    HARNESS_CHECK([cardCSS containsString:@"font-family:'Space Mono';font-weight:100 900;font-style:italic"]);
    HARNESS_CHECK(SGShaderPortLockOverride());
    int64_t normal = cardDeadline;
    harnessRate = 2;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerSpeedDidChangeNotification object:nil];
    drainMain();
    HARNESS_CHECK(normal > 0 && cardDeadline == normal/2);
    deliverCard(blue);
    HARNESS_AWAIT(artwork());
    position = 10000;
    report();
    deliverCard(nil);
    HARNESS_CHECK(!artwork() && !SGShaderPortLockOverride() && !SGPortHasCachedCards());
    report();
    deliverCard(blue);
    HARNESS_AWAIT(artwork());
    id first = artwork();
    position = 0;
    report();
    HARNESS_AWAIT(cardSnapshot != nil);
    if (!cardText.length) deliverCard(blue);
    HARNESS_AWAIT(cardSnapshot != nil);
    HARNESS_CHECK([cardText isEqual:@"First"]);
    overBudget = image(UIColor.greenColor);
    deliverCard(overBudget);
    HARNESS_AWAIT(!artwork() && !SGShaderPortLockOverride());
    HARNESS_CHECK(!preview(first) && !video(first));
    position = 10000;
    report();
    HARNESS_AWAIT(artwork() && SGShaderPortLockOverride());
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    HARNESS_CHECK(SGPortHasCachedCards() && preview(artwork()) && !SGShaderPortNeedsLockLyrics());
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    [defaults setBool:NO forKey:imported.webLayoutPreference];
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, imported.identifier);
    drainMain();
    HARNESS_CHECK(artwork() && !SGPortHasCachedCards() && !cardSnapshot && preview(artwork()));
    NSUInteger writes = makeFileCalls;
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, @"builtin:lyrics");
    drainMain();
    id second = artwork();
    HARNESS_CHECK(second && !cardSnapshot && SGShaderPortLockOverride());
    UIImage *still = preview(second);
    HARNESS_CHECK(still && preview(second) == still && makeFileCalls == writes);
    heldClip = @"card";
    clipEntered = dispatch_semaphore_create(0);
    clipRelease = dispatch_semaphore_create(0);
    Video request = objc_getAssociatedObject(second, &videoKey);
    __block BOOL cancelled = NO;
    request(CGSizeMake(24, 32), ^(NSURL *url) {
        HARNESS_CHECK(!url);
        dispatch_async(dispatch_get_main_queue(), ^{ cancelled = YES; });
    });
    HARNESS_AWAIT(!dispatch_semaphore_wait(clipEntered, DISPATCH_TIME_NOW));
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    position = 0;
    reportOnly();
    dispatch_semaphore_signal(clipRelease);
    HARNESS_AWAIT(cancelled);
    HARNESS_CHECK([stoppedLines containsObject:@"card"] && !clipGateTimedOut);
    HARNESS_CHECK(artwork() && artwork() != second && !preview(second) && video(artwork()));
    checkLockedLyrics();
    harnessPlaying = NO;
    harnessRate = 1;
    report();
    HARNESS_CHECK(!cardTimer || dispatch_source_testcancel(cardTimer));
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    [defaults setBool:NO forKey:SGKeyShaderPort];
    SGShaderPortChanged();
    HARNESS_CHECK(!SGShaderPortNeedsLockLyrics() && !artwork() && [harnessSystem()[MPMediaItemPropertyArtist] isEqual:@"First"]);
    [NSFileManager.defaultManager removeItemAtURL:cacheRoot error:nil];
    NSLog(@"Delayed artwork during and after encoding, same-artist handoff and native lyric restoration passed");
}
