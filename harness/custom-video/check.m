#import "Shared/CustomVideo/CustomVideoPlayback.h"
#import "Shared/CustomVideo/CustomVideo.h"
#import "Shared/AnimatedArtwork/SGCoverMedia.h"
#import "Core/SGDataRoot.h"
#import "Native/Player/VideoCover.inc"
#import <ImageIO/ImageIO.h>

static void check(BOOL passed, NSString *message) {
    if (!passed) {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

static void waitFor(BOOL (^ready)(void), NSString *message) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!ready() && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
    check(ready(), message);
}

static NSURL *root, *fixture;
NSURL *SGDataRoot(NSSearchPathDirectory directory) {
    return directory == NSApplicationSupportDirectory ? root : nil;
}

@interface Song : NSObject
@property (nonatomic, copy) NSString *URI;
@property (nonatomic, copy) NSString *trackTitle, *artistName;
@property (nonatomic) double duration;
@property (nonatomic) BOOL isPaused, isPlaying, isLoading;
@property (nonatomic) double position, positionAsOfTimestamp, playbackSpeed;
@end
@implementation Song
- (id)track { return self; }
- (id)pause:(id)options { self.isPaused = YES; return nil; }
- (id)resume:(id)options { self.isPaused = NO; return nil; }
- (void)seekTo:(double)seconds { self.position = self.positionAsOfTimestamp = seconds; }
@end

static Song *song;
static BOOL projectPosition;
static NSHashTable<id<SGPlayerStateObserver>> *observers;
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> value) { [observers addObject:value]; }
SPTPlayerState *SGPlayerState(void) {
    if (projectPosition) {
        song.position += 0.5;
        CFRunLoopStop(CFRunLoopGetCurrent());
    }
    return (id)song;
}
NSString *SGURIString(id uri) { return uri; }
id SGPlayerInstance(void) { return song; }
void SGPresentDark(UIViewController *controller) {}
UIViewController *SGTopControllerInWindow(UIWindow *window, NSMutableArray *path, NSMutableArray *presented) {
    return window.rootViewController.presentedViewController ?: window.rootViewController;
}

static void checkMenus(void) {
    SGCustomVideo *videos = SGCustomVideos();
    song.URI = @"spotify:episode:123";
    check(![videos menuFrom:nil sheet:nil], @"non-song has no video menu");
    song.URI = @"spotify:track:other";
    UIMenu *add = (id)[videos menuFrom:nil sheet:nil].children.firstObject;
    check([[add.children valueForKey:@"title"] isEqual:@[@"Choose from Files", @"Choose from Photos"]], @"both video sources on unbound song");
    song.URI = @"spotify:local:Artist::One%23Two:180#21";
    UIMenu *menu = [videos menuFrom:nil sheet:nil];
    check([[menu.children valueForKey:@"title"] isEqual:@[@"Watch Full Screen", @"Album Cover", @"Hide Music Video", @"Replace", @"Remove"]], @"bound local song menu without a visible cover");
    song.URI = @"spotify:track:abc123";
}

@interface MovieClock : NSObject
@property (nonatomic) float volume, rate;
@property (nonatomic) BOOL muted, allowsExternalPlayback, preventsDisplaySleepDuringVideoPlayback;
@property (nonatomic) CMTime currentTime;
@property (nonatomic, strong) AVPlayerItem *currentItem;
@property (nonatomic) BOOL deferred;
@property (nonatomic, copy) void (^pending)(BOOL);
@end
@implementation MovieClock
- (AVPlayerStatus)status { return AVPlayerStatusReadyToPlay; }
- (void)pause { self.rate = 0; }
- (void)seekToTime:(CMTime)time toleranceBefore:(CMTime)left toleranceAfter:(CMTime)right completionHandler:(void (^)(BOOL))done {
    self.currentTime = time;
    if (self.deferred) {
        check(!self.pending, @"one outstanding seek");
        self.pending = done;
    } else done(YES);
}
@end

@interface Playback : SGCustomVideoPlayback
@property (nonatomic) double seekClock;
@end
@implementation Playback
- (AVPlayer *)newPlayerWithItem:(AVPlayerItem *)item {
    MovieClock *clock = [MovieClock new];
    clock.currentTime = kCMTimeZero;
    clock.currentItem = item;
    clock.volume = 1;
    return (id)clock;
}
@end

static void makeMovie(void) {
    NSURL *still = [root URLByAppendingPathComponent:@"still.png"];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 64, 64, 8, 0, space, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGImageDestinationRef destination = CGImageDestinationCreateWithURL((__bridge CFURLRef)still, CFSTR("public.png"), 1, NULL);
    CGImageDestinationAddImage(destination, image, NULL);
    check(CGImageDestinationFinalize(destination), @"fixture image");
    CFRelease(destination);
    CGImageRelease(image);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    fixture = [root URLByAppendingPathComponent:@"movie.mp4"];
    check(SGCoverEncode(still, UTTypePNG, fixture, 64, [NSProgress progressWithTotalUnitCount:100], nil), @"three-second H.264 fixture");
}

static NSURL *pickerCopy(NSString *name, BOOL corrupt) {
    NSURL *picked = [root URLByAppendingPathComponent:name];
    if (corrupt) check([@"not video" writeToURL:picked atomically:YES encoding:NSUTF8StringEncoding error:nil], @"corrupt fixture");
    else check([NSFileManager.defaultManager copyItemAtURL:fixture toURL:picked error:nil], @"picker fixture");
    return picked;
}

static BOOL attach(SGCustomVideoStore *store, NSString *uri, NSString *name, BOOL corrupt) {
    NSURL *picked = pickerCopy(name, corrupt);
    __block NSNumber *result;
    SGCustomVideoImport deliver = [store beginImportForTrack:uri completion:^(SGCustomVideoImportResult status) { result = @(status); }];
    deliver(picked);
    waitFor(^BOOL { return result != nil; }, @"import completion");
    check(![NSFileManager.defaultManager fileExistsAtPath:picked.path], @"picker copy consumed");
    return result.integerValue == SGCustomVideoImportSaved;
}

static dispatch_block_t delayedSelection(SGCustomVideoStore *store, NSString *uri) {
    __block NSNumber *result;
    SGCustomVideoImport deliver = [store beginImportForTrack:uri completion:^(SGCustomVideoImportResult status) { result = @(status); }];
    return ^{
        NSURL *picked = pickerCopy(@"delayed.mov", NO);
        deliver(picked);
        waitFor(^BOOL { return result != nil; }, @"delayed selection completed");
        check(result.integerValue == SGCustomVideoImportSuperseded && ![NSFileManager.defaultManager fileExistsAtPath:picked.path],
              @"superseded selection discards its temporary copy");
    };
}

static void checkBackupExclusion(NSURL *folder) {
    NSNumber *excluded;
    [folder removeCachedResourceValueForKey:NSURLIsExcludedFromBackupKey];
    check([folder getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil] && excluded.boolValue,
          @"video folder excluded from device backup");
}

static void onlyFiles(NSURL *folder, NSArray<NSURL *> *files) {
    NSMutableSet *expected = [NSMutableSet setWithObject:@"manifest.json"];
    for (NSURL *url in files) [expected addObject:url.lastPathComponent];
    NSArray *actual = [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder.path error:nil];
    check([[NSSet setWithArray:actual] isEqualToSet:expected], @"only the manifest and currently bound files remain");
}

static void report(void) {
    for (id<SGPlayerStateObserver> observer in observers.allObjects)
        if ([observer respondsToSelector:@selector(playerStateDidReport:)]) [observer playerStateDidReport:SGPlayerState()];
}

static void selectSong(NSString *uri) {
    song.URI = uri;
    report();
    for (id<SGPlayerStateObserver> observer in observers.allObjects) [observer playerStateDidChange:SGPlayerState()];
}

@interface UIViewController (VideoControls)
- (void)toggleChrome;
- (void)orient:(UIDeviceOrientation)direction;
- (void)pan:(UIPanGestureRecognizer *)gesture;
@end

@interface Swipe : UIPanGestureRecognizer
@property (nonatomic) UIGestureRecognizerState phase;
@property (nonatomic) CGFloat distance;
@end
@implementation Swipe
- (UIGestureRecognizerState)state { return self.phase; }
- (CGPoint)translationInView:(UIView *)view { return CGPointMake(0, self.distance); }
- (CGPoint)velocityInView:(UIView *)view { return CGPointZero; }
@end

static UIView *find(UIView *view, Class type, NSString *label) {
    if ([view isKindOfClass:type]) {
        NSString *value = type == UILabel.class ? ((UILabel *)view).text : view.accessibilityLabel;
        if (!label || [value isEqual:label]) return view;
    }
    for (UIView *child in view.subviews) {
        UIView *match = find(child, type, label);
        if (match) return match;
    }
    return nil;
}

static AVPlayerLayer *movie(UIView *view) {
    if ([view.layer isKindOfClass:AVPlayerLayer.class]) return (id)view.layer;
    for (UIView *child in view.subviews) {
        AVPlayerLayer *layer = movie(child);
        if (layer) return layer;
    }
    return nil;
}

static UIAction *option(SGCustomVideo *videos, UIView *anchor, NSString *title) {
    for (UIAction *item in [videos menuFrom:anchor sheet:nil].children)
        if ([item.title isEqual:title]) return item;
    check(NO, title);
    return nil;
}

static UIViewController *watch(UIViewController *host, UIButton *cover) {
    [cover sendAction:option(SGCustomVideos(), cover, @"Watch Full Screen")];
    waitFor(^BOOL {
        UIViewController *viewer = host.presentedViewController;
        return !viewer.isBeingPresented && movie(viewer.view).player != nil;
    }, @"full screen presented and playing");
    check(!movie(cover), @"surface moved off cover");
    check(!host.view.window, @"opaque viewer removes the player from the rendering window");
    return host.presentedViewController;
}

@interface _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView : UIButton
@end
@implementation _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView
@end
BOOL SGInPlayerCover(UIView *view) { return [view.superview isKindOfClass:UICollectionViewCell.class]; }

static void checkViewer(UIViewController *host, NSString *track, NSString *local) {
    SGCustomVideo *videos = SGCustomVideos();
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, 320, 400)];
    list.contentSize = CGSizeMake(640, 400);
    [host.view addSubview:list];
    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:list.bounds];
    [list addSubview:cell];
    UIButton *cover = [[_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView alloc] initWithFrame:CGRectMake(10, 40, 300, 300)];
    [cell addSubview:cover];
    song.position = song.positionAsOfTimestamp = 1;
    song.duration = 180;
    song.trackTitle = @"First";
    song.artistName = @"Artist";
    selectSong(track);
    placeNativeVideo(list, 12);
    waitFor(^BOOL { return movie(cover).player.rate == 1; }, @"native cover plays by default");
    UIView *clip = cover.subviews.lastObject;
    check(!clip.userInteractionEnabled && clip.clipsToBounds && clip.layer.cornerRadius == 12 && CGRectEqualToRect(clip.frame, cover.bounds),
          @"native video matches cover corners and leaves gestures to tilt view");
    list.contentOffset = CGPointMake(160, 0);
    check(!movie(cover), @"horizontal scroll detaches video");
    list.contentOffset = CGPointZero;
    waitFor(^BOOL { return movie(cover).player.rate == 1; }, @"centering cover restores video");
    cell.hidden = YES;
    check(!movie(cover), @"hidden native cover detaches video");
    cell.hidden = NO;
    waitFor(^BOOL { return movie(cover).player.rate == 1; }, @"visible native cover restores video");
    [list removeFromSuperview];
    waitFor(^BOOL { return !movie(cover); }, @"native player dismissed");
    [host.view addSubview:list];
    waitFor(^BOOL { return movie(cover).player.rate == 1; }, @"native player reopened");
    check(option(videos, cover, @"Album Cover").state == UIMenuElementStateOn, @"cover checked");
    AVPlayer *first = movie(cover).player;
    UIViewController *viewer = watch(host, cover);
    check(viewer.modalPresentationStyle == UIModalPresentationFullScreen && viewer.prefersStatusBarHidden,
          @"full-screen presentation owns and hides the status bar");
    check(movie(viewer.view).player == first, @"opening viewer reuses player");
    [(UIButton *)find(viewer.view, UIButton.class, @"Fill Screen") sendActionsForControlEvents:UIControlEventTouchUpInside];
    check([movie(viewer.view).videoGravity isEqual:AVLayerVideoGravityResizeAspectFill], @"fill");
    [(UIButton *)find(viewer.view, UIButton.class, @"Fit to Screen") sendActionsForControlEvents:UIControlEventTouchUpInside];
    check([movie(viewer.view).videoGravity isEqual:AVLayerVideoGravityResizeAspect], @"fit");
    UISlider *slider = (id)find(viewer.view, UISlider.class, nil);
    check(slider.maximumValue == 180 && slider.value == 1 && find(viewer.view, UILabel.class, @"3:00"), @"song clock, not clip length");
    [(UIButton *)find(viewer.view, UIButton.class, @"Pause") sendActionsForControlEvents:UIControlEventTouchUpInside];
    selectSong(track);
    check(song.isPaused && !first.rate, @"Spotify and video paused");
    [slider sendActionsForControlEvents:UIControlEventTouchDown];
    slider.value = 2;
    [slider sendActionsForControlEvents:UIControlEventValueChanged];
    report();
    check(song.position == 1 && slider.value == 2 && find(viewer.view, UILabel.class, @"0:02"), @"preview survives reports");
    [slider sendActionsForControlEvents:UIControlEventTouchUpInside];
    report();
    check(song.position == 2, @"seek Spotify on release");
    [(UIButton *)find(viewer.view, UIButton.class, @"Play") sendActionsForControlEvents:UIControlEventTouchUpInside];
    selectSong(track);
    waitFor(^BOOL { return !song.isPaused && first.rate == 1; }, @"resume");
    [viewer toggleChrome];
    check(viewer.prefersHomeIndicatorAutoHidden, @"tap hides");
    [viewer toggleChrome];
    check(!viewer.prefersHomeIndicatorAutoHidden, @"tap shows");
    waitFor(^BOOL { return viewer.prefersHomeIndicatorAutoHidden; }, @"auto hide");
    [viewer toggleChrome];
    viewer.view.bounds = CGRectMake(0, 0, 390, 844);
    [viewer orient:UIDeviceOrientationLandscapeLeft];
    [viewer orient:UIDeviceOrientationFaceUp];
    [viewer orient:UIDeviceOrientationUnknown];
    check(movie(viewer.view).bounds.size.width == 844 && viewer.prefersStatusBarHidden, @"flat retains landscape without status bar");
    [viewer orient:UIDeviceOrientationLandscapeRight];
    [viewer orient:UIDeviceOrientationFaceDown];
    check(movie(viewer.view).bounds.size.width == 844, @"flat retains opposite landscape");
    [viewer orient:UIDeviceOrientationPortrait];
    check(movie(viewer.view).bounds.size.width == 390, @"portrait restored");
    Swipe *swipe = [Swipe new];
    swipe.phase = UIGestureRecognizerStateBegan;
    [viewer pan:swipe];
    waitFor(^BOOL { return viewer.transitionCoordinator.isInteractive && host.view.window; }, @"swipe reveals player interactively");
    swipe.phase = UIGestureRecognizerStateChanged;
    swipe.distance = 300;
    [viewer pan:swipe];
    swipe.phase = UIGestureRecognizerStateCancelled;
    [viewer pan:swipe];
    waitFor(^BOOL { return !viewer.transitionCoordinator && !host.view.window; }, @"cancelled swipe suppresses player rendering again");
    check(movie(viewer.view).player == first, @"cancel swipe never detaches");
    UIViewController *picker = [UIViewController new];
    picker.modalPresentationStyle = UIModalPresentationFullScreen;
    [viewer presentViewController:picker animated:NO completion:nil];
    waitFor(^BOOL { return viewer.presentedViewController == picker && !movie(viewer.view); }, @"covered by picker");
    check(videos.fullscreen && !movie(cover), @"picker reserves viewer");
    [picker dismissViewControllerAnimated:NO completion:nil];
    waitFor(^BOOL { return movie(viewer.view).player.rate == 1; }, @"picker return");
    swipe.phase = UIGestureRecognizerStateBegan;
    [viewer pan:swipe];
    waitFor(^BOOL { return viewer.transitionCoordinator.isInteractive && host.view.window; }, @"second swipe reveals the player");
    swipe.phase = UIGestureRecognizerStateChanged;
    swipe.distance = viewer.view.bounds.size.height * 0.6;
    [viewer pan:swipe];
    swipe.phase = UIGestureRecognizerStateEnded;
    [viewer pan:swipe];
    waitFor(^BOOL { return !videos.fullscreen && host.view.window; }, @"completed swipe restores player visibility");
    waitFor(^BOOL { return movie(cover).player.rate == 1; }, @"swipe returns to cover");
    check(!movie(viewer.view) && [movie(cover).videoGravity isEqual:AVLayerVideoGravityResizeAspect], @"cover fit restored without duplicate");

    [videos useCover:nil motionChanged:nil];
    __block UIView *motion;
    [videos useCover:^UIView *{ return cover; } motionChanged:^(UIView *video) { motion = video; }];
    waitFor(^BOOL { return motion && movie(cover).player.rate == 1; }, @"redesigned surface");
    AVPlayer *inlinePlayer = movie(cover).player;
    [cover sendAction:option(videos, cover, @"Hide Music Video")];
    check(!motion && !movie(cover) && !inlinePlayer.rate, @"hide releases decoder and restores motion");
    check(option([SGCustomVideo new], cover, @"Hide Music Video").state == UIMenuElementStateOn, @"hidden persists after reload");
    viewer = watch(host, cover);
    [(UIButton *)find(viewer.view, UIButton.class, @"Close") sendActionsForControlEvents:UIControlEventTouchUpInside];
    waitFor(^BOOL { return !videos.fullscreen && !host.presentedViewController; }, @"close from hidden");
    check(!movie(cover) && !movie(viewer.view), @"dismiss stays hidden");
    [cover sendAction:option(videos, cover, @"Album Cover")];
    waitFor(^BOOL { return motion && movie(cover).player.rate == 1 && CMTimeGetSeconds(movie(cover).player.currentTime) >= 2; }, @"cover re-enabled at Spotify position");
    UIView *suppression = motion;
    viewer = watch(host, cover);
    check(motion == suppression, @"moving video into viewer keeps animated artwork suppressed");
    UIButton *more = (id)find(viewer.view, UIButton.class, @"More");
    AVPlayer *playing = movie(viewer.view).player;
    waitFor(^BOOL { return playing.preventsDisplaySleepDuringVideoPlayback; }, @"viewer holds display awake");
    [more sendAction:option(videos, more, @"Hide Music Video")];
    check(!playing.rate && !playing.preventsDisplaySleepDuringVideoPlayback && !movie(viewer.view), @"viewer Hide immediately stops playback and releases display");
    waitFor(^BOOL { return !host.presentedViewController && !videos.fullscreen && host.view.window; }, @"viewer Hide dismisses and restores player visibility");
    check(!motion && !movie(cover) && option([SGCustomVideo new], cover, @"Hide Music Video").state == UIMenuElementStateOn,
          @"viewer Hide persists, restores artwork and preserves binding");
    viewer = watch(host, cover);
    AVPlayer *previous = movie(viewer.view).player;
    song.trackTitle = @"Second";
    song.artistName = @"Another";
    song.duration = 200;
    selectSong(local);
    waitFor(^BOOL { return movie(viewer.view).player.rate == 1; }, @"next linked track");
    check(movie(viewer.view).player != previous && find(viewer.view, UILabel.class, @"Second") && find(viewer.view, UILabel.class, @"Another")
        && [(UISlider *)find(viewer.view, UISlider.class, nil) maximumValue] == 200, @"viewer switches movie, metadata and clock");
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    check(!movie(viewer.view), @"background detaches viewer");
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    waitFor(^BOOL { return movie(viewer.view).player.rate == 1; }, @"foreground restores viewer");
    viewer.view.bounds = CGRectMake(0, 0, 428, 926);
    [viewer orient:UIDeviceOrientationLandscapeLeft];
    selectSong(@"spotify:track:unbound");
    check(!viewer.transitionCoordinator.isAnimated && !movie(viewer.view), @"no animated exit with an empty sideways viewer");
    waitFor(^BOOL { return !host.presentedViewController && !videos.fullscreen; }, @"unlinked closes");
    check(!viewer.view.window && host.view.window && !movie(cover), @"unlinked track reveals player without the sideways viewer");
    selectSong(track);
    watch(host, cover);
    selectSong(@"spotify:episode:123");
    waitFor(^BOOL { return !host.presentedViewController && !videos.fullscreen; }, @"episode closes");
    [videos useCover:nil motionChanged:nil];
    NSLog(@"PASS: cover/hidden, full screen, controls, gestures, rotation, picker, lifecycle and track handoff");
}

static void checkSleepPolicy(SGCustomVideoStore *store) {
    SGCustomVideoPlayback *playback = [[SGCustomVideoPlayback alloc] initWithStore:store];
    __block BOOL visible = YES;
    playback.visible = ^BOOL(NSString *key) { return visible; };
    playback.display = ^(AVPlayer *player, BOOL failed) { check(!failed, @"real player loaded"); };
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    waitFor(^BOOL { return playback.player.timeControlStatus == AVPlayerTimeControlStatusPlaying; }, @"real inline player running");
    AVPlayer *player = playback.player;
    check(player.muted && player.volume == 0 && !player.preventsDisplaySleepDuringVideoPlayback, @"silent inline playback permits auto-lock");
    playback.fullscreen = YES;
    [playback refresh];
    check(player.preventsDisplaySleepDuringVideoPlayback, @"playing fullscreen keeps display awake");
    playback.fullscreen = NO;
    [playback refresh];
    check(!player.preventsDisplaySleepDuringVideoPlayback, @"return to cover restores auto-lock");
    playback.fullscreen = YES;
    [playback refresh];
    song.isPaused = YES;
    report();
    check(!player.preventsDisplaySleepDuringVideoPlayback && player.rate == 0, @"paused fullscreen permits auto-lock");
    visible = NO;
    [playback refresh];
    song.isPaused = NO;
    NSLog(@"PASS: real AVPlayer muted, inline/fullscreen display sleep policy");
}

static void drainSeekCompletion(void) {
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    waitFor(^BOOL { return drained; }, @"seek reconciliation");
}

static void finishSeek(MovieClock *clock, BOOL success) {
    void (^done)(BOOL) = clock.pending;
    check(done != nil, @"expected deferred seek");
    clock.pending = nil;
    done(success);
    drainSeekCompletion();
}

static void slowSeeks(Playback *playback, MovieClock *clock) {
    clock.deferred = YES;
    for (NSNumber *speed in @[@1, @1.5]) {
        song.playbackSpeed = speed.doubleValue;
        song.position = 0.375;
        report();
        playback.seekClock += 0.5;
        song.position += 0.5 * song.playbackSpeed;
        finishSeek(clock, YES);
        check(CMTimeGetSeconds(clock.currentTime) == (speed.doubleValue == 1 ? 1.375 : 1.875),
              [NSString stringWithFormat:@"speed-scaled latency correction at %@x: %f", speed, CMTimeGetSeconds(clock.currentTime)]);
        clock.rate = 0;
        playback.seekClock += 0.875;
        song.position += 0.875 * song.playbackSpeed;
        finishSeek(clock, YES);
        check(!clock.pending && clock.rate == song.playbackSpeed, @"slow correction resumes without chaining");
    }
    song.position = 0;
    report();
    playback.seekClock += 0.5;
    song.position = 2.9;
    report();
    finishSeek(clock, YES);
    check(CMTimeCompare(clock.currentTime, clock.currentItem.asset.duration) == 0, @"changed target clamped at clip end");
    song.isPaused = YES;
    song.positionAsOfTimestamp = 2.9;
    report();
    finishSeek(clock, YES);
    check(clock.rate == 0 && CMTimeGetSeconds(clock.currentTime) == 2.9, @"paused scrub exact during seek");
    song.positionAsOfTimestamp = 1;
    finishSeek(clock, NO);
    check(!clock.pending, @"cancelled seek never retries");
    song.isPaused = NO;
    song.position = 0.5;
    report();
}

static void checkStationary(MovieClock *clock, double position, NSString *message) {
    song.position = position;
    projectPosition = YES;
    waitFor(^BOOL { return song.position >= position + 1.5; }, @"timer sampled projected position");
    projectPosition = NO;
    check(clock.rate == 0 && CMTimeGetSeconds(clock.currentTime) == position, message);
}

@interface VideoScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation VideoScene
- (void)sceneDidBecomeActive:(UIWindowScene *)scene {
    if (self.window) return;
    self.window = [[UIWindow alloc] initWithWindowScene:scene];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [self performSelector:@selector(run) withObject:nil afterDelay:0];
}
- (void)run {
    @autoreleasepool {
        observers = [NSHashTable weakObjectsHashTable];
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyHiddenVideos];
        makeMovie();
        NSString *track = @"spotify:track:abc123", *local = @"spotify:local:Artist::One%23Two:180";
        NSString *edited = @"spotify:local:Artist::One%23Two:180#19";
        check([SGCustomVideoKey(edited) isEqual:local], @"lyrics revision is not part of the song");
        check(!SGCustomVideoKey(@"spotify:episode:abc"), @"episodes excluded");
        SGCustomVideoStore *store = [SGCustomVideoStore new];
        check(store && attach(store, track, @"one.mp4", NO), @"streaming import");
        NSURL *old = [store fileForTrack:track];
        NSURL *folder = old.URLByDeletingLastPathComponent;
        checkBackupExclusion(folder);
        check(attach(store, edited, @"two.mov", NO), @"local import");
        NSURL *second = [store fileForTrack:local];
        onlyFiles(folder, @[old, second]);
        check(!attach(store, track, @"broken.mp4", YES) && [[store fileForTrack:track] isEqual:old], @"bad replacement preserves old binding");
        onlyFiles(folder, @[old, second]);
        dispatch_block_t late = delayedSelection(store, track);
        check(attach(store, track, @"three.m4v", NO), @"valid replacement");
        NSURL *first = [store fileForTrack:track];
        late();
        onlyFiles(folder, @[first, second]);
        check([folder setResourceValue:@NO forKey:NSURLIsExcludedFromBackupKey error:nil], @"simulate pre-exclusion folder");
        store = [SGCustomVideoStore new];
        checkBackupExclusion(folder);
        check(![first isEqual:old] && [[store fileForTrack:track] isEqual:first] && [[store fileForTrack:edited] isEqual:second],
              @"newer replacement survives delayed import and reload");
        late = delayedSelection(store, edited);
        check([store removeForTrack:local], @"remove by canonical key");
        late();
        onlyFiles(folder, @[first]);
        store = [SGCustomVideoStore new];
        check(![store fileForTrack:edited], @"newer removal survives delayed local import and reload");
        check(attach(store, local, @"restored.mov", NO), @"local attachment after removal");
        second = [store fileForTrack:local];
        onlyFiles(folder, @[first, second]);
        NSLog(@"PASS: streaming/local import ordering, backup exclusion on create/reopen, manifest and cleanup");

        song = [Song new];
        checkMenus();
        song.playbackSpeed = 1;
        song.isPlaying = YES;
        checkSleepPolicy(store);
        checkViewer(self.window.rootViewController, track, local);
        song.position = 1;
        __block BOOL visible = YES, failed = NO;
        Playback *playback = [[Playback alloc] initWithStore:store];
        playback.visible = ^BOOL(NSString *key) { return visible; };
        playback.display = ^(AVPlayer *player, BOOL error) { failed = error; };
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        selectSong(@"spotify:track:empty");
        check(!playback.player, @"idle track has no player");
        selectSong(track);
        waitFor(^BOOL { return playback.player != nil; }, @"visible track starts");
        MovieClock *clock = (id)playback.player;
        check(clock.muted && clock.volume == 0 && ![clock.currentItem.asset tracksWithMediaType:AVMediaTypeAudio].count, @"silent output");
        check(clock.rate == 1 && CMTimeGetSeconds(clock.currentTime) == 1, @"starts at song position");
        song.position = 1.03;
        report();
        check(CMTimeGetSeconds(clock.currentTime) == 1, @"small drift does not seek");
        song.isPaused = YES;
        song.positionAsOfTimestamp = 1;
        report();
        check(clock.rate == 0, @"pause is immediate");
        checkStationary(clock, 1, @"paused projection cannot advance video");
        song.positionAsOfTimestamp = 2;
        report();
        waitFor(^BOOL { return CMTimeGetSeconds(clock.currentTime) == 2; }, @"paused scrub");
        song.isPaused = NO;
        song.isLoading = YES;
        checkStationary(clock, 2, @"loading projection cannot advance video");
        song.isLoading = NO;
        song.playbackSpeed = 0;
        song.positionAsOfTimestamp = 1;
        report();
        waitFor(^BOOL { return CMTimeGetSeconds(clock.currentTime) == 1; }, @"zero rate uses timestamp");
        song.position = 2;
        song.playbackSpeed = 1.5;
        report();
        waitFor(^BOOL { return clock.rate == 1.5 && CMTimeGetSeconds(clock.currentTime) == 2; }, @"resume at live position and Spotify speed");
        song.position = 8;
        report();
        check(clock.rate == 0, @"short video does not loop");
        song.position = 0.5;
        report();
        waitFor(^BOOL { return clock.rate == 1.5 && CMTimeGetSeconds(clock.currentTime) == 0.5; }, @"seek back into short clip");
        drainSeekCompletion();
        clock.currentTime = kCMTimeZero;
        slowSeeks(playback, clock);
        [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
        check(!playback.player && clock.rate == 0, @"background releases player");
        [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        waitFor(^BOOL { return playback.player.rate == 1.5; }, @"foreground recreates visible playback");
        drainSeekCompletion();
        song.position = 2;
        finishSeek(clock, YES);
        check(CMTimeGetSeconds(playback.player.currentTime) == 0.5, @"old seek cannot affect replacement player");
        visible = NO;
        [playback refresh];
        check(!playback.player, @"dismissal stops player");
        visible = YES;
        selectSong(edited);
        waitFor(^BOOL { return playback.player != nil; }, @"local track plays video");
        selectSong(@"spotify:track:unbound");
        check(!playback.player, @"switch to unbound track tears down");
        NSLog(@"PASS: muted playback, seek tolerance, pause/scrub, speed, end, background, dismissal, switch");

        check([NSFileManager.defaultManager removeItemAtURL:second error:nil], @"simulate missing movie");
        selectSong(local);
        waitFor(^BOOL { return failed; }, @"missing file fallback");
        check(!playback.player && [store removeForTrack:edited], @"missing binding removable");
        check([@"broken" writeToURL:first atomically:YES encoding:NSUTF8StringEncoding error:nil], @"simulate damaged file");
        failed = NO;
        selectSong(track);
        waitFor(^BOOL { return failed; }, @"damaged file fallback");
        failed = NO;
        [playback refresh];
        check(failed, @"opening another surface reports the existing failure");
        check(!playback.player && attach(store, track, @"repair.mp4", NO), @"damaged file replaceable");
        [playback refresh];
        waitFor(^BOOL { return playback.player != nil; }, @"play repaired video");
        check([store removeForTrack:track], @"remove");
        [playback refresh];
        check(!playback.player && ![[SGCustomVideoStore new] fileForTrack:track], @"removal tears down and persists");
        onlyFiles(folder, @[]);
        NSLog(@"PASS: missing/corrupt fallback, repair, removal and zero orphans");
    }
    puts("PASS custom video");
    exit(0);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        root = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        return UIApplicationMain(argc, argv, nil, nil);
    }
}
