#import "Shared/CustomVideo/CustomVideoPlayback.h"
#import "Shared/CustomVideo/CustomVideo.h"
#import "Shared/CustomVideo/CustomVideoPiP.h"
#import "Shared/LyricsPiP/LyricsPiP.h"
#import "Shared/Player/PlayerSettings.h"
#import <AVKit/AVKit.h>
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
@property (nonatomic) NSInteger queueIndex;
@end
@implementation Song
- (id)track { return self; }
- (id)pause:(id)options { self.isPaused = YES; return nil; }
- (id)resume:(id)options { self.isPaused = NO; return nil; }
- (void)seekTo:(double)seconds { self.position = self.positionAsOfTimestamp = seconds; }
- (id)skipToPreviousTrackWithOptions:(id)options { check(!options, @"default previous options"); self.queueIndex--; return nil; }
- (id)skipToNextTrackWithOptions:(id)options { check(!options, @"default next options"); self.queueIndex++; return nil; }
@end

static Song *song;
static BOOL lyricsActive, lyricsStarting, supported;
NSNotificationName const SGLyricsPiPDidChangeNotification = @"lyricsPiPChanged";
BOOL SGLyricsPiPActive(void) { return lyricsActive; }
BOOL SGLyricsPiPStarting(void) { return lyricsStarting; }

@interface SPTVideoSurfaceImpl : UIView
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) BOOL allowsPictureInPicture;
@end
@implementation SPTVideoSurfaceImpl @end

static SPTVideoSurfaceImpl *surface;
static void checkSpotifyPiP(void) {
    surface = [SPTVideoSurfaceImpl new];
    surface.identifier = @"now-playing-view";
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults removeObjectForKey:SGKeyPictureInPicture];
    SGSetEnabled(SGKeyStock, YES);
    surface.allowsPictureInPicture = NO;
    check(!surface.allowsPictureInPicture, @"reset retains Spotify's no");
    surface.allowsPictureInPicture = YES;
    check(surface.allowsPictureInPicture, @"reset retains Spotify's yes");
    SGSetEnabled(SGKeyPictureInPicture, NO);
    surface.allowsPictureInPicture = YES;
    check(!surface.allowsPictureInPicture, @"off disables Spotify PiP");
    [defaults removeObjectForKey:SGKeyPictureInPicture];
    [defaults removeObjectForKey:SGKeyStock];
    SGPrefsChanged();
    surface.identifier = @"now-playing-bar";
    surface.allowsPictureInPicture = NO;
    check(!surface.allowsPictureInPicture, @"bar not armed");
    surface.identifier = @"now-playing-view";
    surface.allowsPictureInPicture = NO;
    check(surface.allowsPictureInPicture, @"player armed by default");
}

@interface SGCustomVideo (Driver)
- (void)driverPiP:(NSDictionary *)params completion:(void (^)(NSDictionary *))completion;
@end

static NSDictionary *driver(NSDictionary *params) {
    __block NSDictionary *answer;
    [SGCustomVideos() driverPiP:params completion:^(NSDictionary *result) { answer = result; }];
    waitFor(^BOOL { return answer != nil; }, @"MV PiP driver command completed");
    check(!answer[@"error"] && [NSJSONSerialization isValidJSONObject:answer], @"valid MV PiP driver answer");
    return answer;
}

@interface FloatingWindow : NSObject
@property (nonatomic, strong) AVPictureInPictureControllerContentSource *contentSource;
@property (nonatomic, weak) id<AVPictureInPictureControllerDelegate> delegate;
@property (nonatomic) BOOL canStartPictureInPictureAutomaticallyFromInline, active, reject;
@property (nonatomic) BOOL ignoreStop, stallAfterWillStop, omitDidStop;
@property (nonatomic, getter=isPictureInPicturePossible) BOOL pictureInPicturePossible;
@end

static __weak FloatingWindow *floating;
@implementation FloatingWindow
+ (BOOL)isPictureInPictureSupported { return supported; }
- (instancetype)initWithContentSource:(AVPictureInPictureControllerContentSource *)source {
    self = [super init];
    self.contentSource = source;
    self.pictureInPicturePossible = YES;
    floating = self;
    return self;
}
- (BOOL)isPictureInPictureActive { return self.active; }
- (void)invalidatePlaybackState {}
- (void)startPictureInPicture {
    [self.delegate pictureInPictureControllerWillStartPictureInPicture:(id)self];
    if (self.reject) {
        [self.delegate pictureInPictureController:(id)self failedToStartPictureInPictureWithError:
            [NSError errorWithDomain:AVKitErrorDomain code:AVKitErrorPictureInPictureStartFailed userInfo:nil]];
        return;
    }
    self.active = YES;
    [self.delegate pictureInPictureControllerDidStartPictureInPicture:(id)self];
}
- (void)stopPictureInPicture {
    if (self.ignoreStop) return;
    [self.delegate pictureInPictureControllerWillStopPictureInPicture:(id)self];
    [self.contentSource.sampleBufferPlaybackDelegate pictureInPictureController:(id)self setPlaying:NO];
    if (self.stallAfterWillStop) return;
    self.active = NO;
    if (self.omitDidStop) return;
    [self.delegate pictureInPictureControllerDidStopPictureInPicture:(id)self];
}
- (void)restore {
    __block NSNumber *result;
    [self.delegate pictureInPictureController:(id)self restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:^(BOOL restored) {
        check(!result, @"one restore completion");
        result = @(restored);
    }];
    waitFor(^BOOL { return result != nil; }, @"restore completed");
    check(result.boolValue, @"restore succeeded");
    [self stopPictureInPicture];
}
@end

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

static BOOL importMovie(SGCustomVideoStore *store, NSString *uri, NSURL *picked) {
    __block NSNumber *result;
    SGCustomVideoImport deliver = [store beginImportForTrack:uri completion:^(SGCustomVideoImportResult status) { result = @(status); }];
    deliver(picked);
    waitFor(^BOOL { return result != nil; }, @"import completion");
    check(![NSFileManager.defaultManager fileExistsAtPath:picked.path], @"picker copy consumed");
    return result.integerValue == SGCustomVideoImportSaved;
}

static BOOL attach(SGCustomVideoStore *store, NSString *uri, NSString *name, BOOL corrupt) {
    return importMovie(store, uri, pickerCopy(name, corrupt));
}

static void addPortraitMovie(SGCustomVideoStore *store, NSString *uri, BOOL clockwise) {
    NSURL *url = [root URLByAppendingPathComponent:clockwise ? @"right.mp4" : @"left.mp4"];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeMPEG4 error:nil];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey:AVVideoCodecTypeH264, AVVideoWidthKey:@160, AVVideoHeightKey:@90}];
    input.transform = clockwise ? CGAffineTransformMake(0, 1, -1, 0, 90, 0) : CGAffineTransformMake(0, -1, 1, 0, 0, 160);
    AVAssetWriterInputPixelBufferAdaptor *frames = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey:@160, (id)kCVPixelBufferHeightKey:@90}];
    [writer addInput:input];
    check([writer startWriting], @"portrait writer started");
    [writer startSessionAtSourceTime:kCMTimeZero];
    for (int i = 0; i < 2; i++) {
        CVPixelBufferRef pixel = NULL;
        check(!CVPixelBufferPoolCreatePixelBuffer(NULL, frames.pixelBufferPool, &pixel), @"portrait pixel buffer");
        CVPixelBufferLockBaseAddress(pixel, 0);
        for (int y = 0; y < 90; y++) {
            uint32_t *row = CVPixelBufferGetBaseAddress(pixel) + y * CVPixelBufferGetBytesPerRow(pixel);
            for (int x = 0; x < 160; x++) row[x] = (x < 80) == (i == 0) ? 0xffffffff : 0xff000000;
        }
        CVPixelBufferUnlockBaseAddress(pixel, 0);
        waitFor(^BOOL { return input.readyForMoreMediaData; }, @"writer accepts portrait frames");
        check([frames appendPixelBuffer:pixel withPresentationTime:CMTimeMake(i * 3, 1)], @"portrait frame encoded");
        CVPixelBufferRelease(pixel);
    }
    [input markAsFinished];
    __block BOOL finished = NO;
    [writer finishWritingWithCompletionHandler:^{ dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; }); }];
    waitFor(^BOOL { return finished; }, @"portrait movie finished");
    check(writer.status == AVAssetWriterStatusCompleted && importMovie(store, uri, url), @"import portrait movie");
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

static void checkChrome(UIViewController *viewer, NSString *rotation) {
    UIView *chrome = find(viewer.view, UIButton.class, rotation).superview;
    check(chrome && !chrome.hidden && chrome.subviews.count == 13, @"all video controls including PiP present");
    for (UIView *item in chrome.subviews) {
        check(!item.hidden && !CGRectIsEmpty(item.frame) && CGRectContainsRect(chrome.bounds, item.frame), @"visible control inside canvas");
        if ([item isKindOfClass:UIButton.class])
            check(item.bounds.size.width >= 44 && item.bounds.size.height >= 44 && item.accessibilityLabel.length &&
                  [(UIButton *)item currentImage], @"labeled transport and chrome buttons with usable targets");
        for (UIView *other in chrome.subviews)
            if (item != other) check(!CGRectIntersectsRect(item.frame, other.frame), @"no overlapping video controls");
    }
}

static void enterPiP(UIViewController *viewer) {
    UIButton *button = (id)find(viewer.view, UIButton.class, @"Picture in Picture");
    waitFor(^BOOL { return button.enabled && !button.hidden; }, @"PiP button available after priming");
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(floating.active && [button.accessibilityLabel isEqual:@"Close Picture in Picture"], @"PiP button starts floating playback");
}

static void checkPiPControls(UIViewController *viewer, AVPlayer *first, NSString *track) {
    FloatingWindow *window = floating;
    AVSampleBufferDisplayLayer *layer = window.contentSource.sampleBufferDisplayLayer;
    waitFor(^BOOL { return layer.sampleBufferRenderer.status == AVQueuedSampleBufferRenderingStatusRendering; }, @"real decoder supplied PiP samples");
    check(window.canStartPictureInPictureAutomaticallyFromInline, @"automatic PiP armed in fullscreen");
    check(!surface.allowsPictureInPicture, @"custom automatic entry disarms the existing Spotify surface");
    surface.allowsPictureInPicture = YES;
    check(!surface.allowsPictureInPicture, @"Spotify cannot rearm during custom playback");
    UIButton *button = (id)find(viewer.view, UIButton.class, @"Picture in Picture");
    window.pictureInPicturePossible = NO;
    __block BOOL observed = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        check(!button.enabled, @"PiP availability disables button by next main turn");
        window.pictureInPicturePossible = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            check(button.enabled, @"PiP availability restores button by next main turn");
            observed = YES;
        });
    });
    waitFor(^BOOL { return observed; }, @"eligibility change delivered");
    window.reject = YES;
    [(UIButton *)find(viewer.view, UIButton.class, @"Picture in Picture") sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(!window.active && movie(viewer.view).player == first && first.rate == 1, @"failed PiP start leaves viewer intact");
    window.reject = NO;
    enterPiP(viewer);
    id<AVPictureInPictureSampleBufferPlaybackDelegate> controls = window.contentSource.sampleBufferPlaybackDelegate;
    check(![controls pictureInPictureControllerShouldProhibitBackgroundAudioPlayback:(id)window], @"Spotify audio permitted");
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    AVPlayerLayer *surface = movie(viewer.view);
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    check(surface && !surface.player, @"floating decoder leaves AVPlayerLayer on resign");
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    check(movie(viewer.view) == surface && !surface.player && first.rate == 1 && !first.preventsDisplaySleepDuringVideoPlayback,
          @"manual PiP preserves decoder while inactive without holding display awake");
    driver(@{@"arg": @"pause"});
    selectSong(track);
    check(song.isPaused && first.rate == 0 && [controls pictureInPictureControllerIsPlaybackPaused:(id)window], @"PiP pause follows Spotify");
    CMTimeRange range = [controls pictureInPictureControllerTimeRangeForPlayback:(id)window];
    check(CMTimeGetSeconds(range.duration) == 180, @"PiP skip range uses song duration");
    __block BOOL completed = NO;
    [controls pictureInPictureController:(id)window skipByInterval:CMTimeMake(1, 1) completionHandler:^{ completed = YES; }];
    report();
    waitFor(^BOOL { return completed && CMTimeGetSeconds(first.currentTime) == 2; }, @"paused PiP seek settles on Spotify and video clocks");
    check(song.position == 2 && song.isPaused && CMTimeGetSeconds(CMTimebaseGetTime(layer.controlTimebase)) == 2,
          @"skip acknowledges with paused song clock, never resumes");
    driver(@{@"arg": @"play"});
    selectSong(track);
    completed = NO;
    [controls pictureInPictureController:(id)window skipByInterval:CMTimeMake(-1, 1) completionHandler:^{ completed = YES; }];
    report();
    waitFor(^BOOL { return completed && first.rate == 1 && fabs(CMTimeGetSeconds(first.currentTime) - 1) < 0.25; },
            @"PiP resume and rewind synchronize with playing Spotify");
    check([driver(@{@"arg": @"restore"})[@"restored"] boolValue], @"driver receives successful restore callback");
    check(!song.isPaused && song.position == 1 && movie(viewer.view) == surface && surface.player == first &&
          surface.readyForDisplay && SGCustomVideos().fullscreen,
          @"restore before activation preserves the original viewer and live position");
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    check(movie(viewer.view).player == first && !viewer.prefersHomeIndicatorAutoHidden, @"restore reveals controls on existing surface");
    NSLog(@"PASS: manual PiP, decoded samples, Spotify play/pause/seek, retained fullscreen restore");
}

static void checkStopRecovery(UIViewController *viewer) {
    SGCustomVideo *videos = SGCustomVideos();
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    FloatingWindow *window = floating;
    enterPiP(viewer);
    UIButton *button = (id)find(viewer.view, UIButton.class, @"Close Picture in Picture");
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    window.ignoreStop = YES;
    __block NSDictionary *answer;
    [videos driverPiP:@{@"arg": @"close"} completion:^(NSDictionary *result) { answer = result; }];
    check(!answer && button.enabled && window.active, @"ignored close is not confirmed and keeps controls live");
    window.ignoreStop = NO;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    waitFor(^BOOL { return answer != nil; }, @"activation resolves a pending close");
    check([answer[@"closed"] boolValue] && !window.active && ![driver(@{})[@"floating"] boolValue] &&
          !song.isPaused, @"activation retries stop without interrupting Spotify");

    enterPiP(viewer);
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    window.ignoreStop = YES;
    answer = nil;
    [videos driverPiP:@{@"arg": @"close"} completion:^(NSDictionary *result) { answer = result; }];
    waitFor(^BOOL { return answer != nil; }, @"background close reports its unconfirmed result");
    check(answer[@"error"] && [driver(@{})[@"stopDeferred"] boolValue] && window.active && button.enabled,
          @"eligible playback remains controllable while explicit close awaits foreground");
    window.ignoreStop = NO;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    waitFor(^BOOL { return !window.active && ![driver(@{})[@"stopPending"] boolValue]; },
            @"explicit close survives a background deadline");

    enterPiP(viewer);
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    window.ignoreStop = YES;
    answer = nil;
    [videos driverPiP:@{@"arg": @"close"} completion:^(NSDictionary *result) { answer = result; }];
    driver(@{@"arg": @"pause"});
    check(song.isPaused && !answer, @"unacknowledged close leaves pause available");
    driver(@{@"arg": @"play"});
    waitFor(^BOOL { return answer != nil; }, @"ignored foreground stop returns a bounded result");
    check(answer[@"error"] && ![answer[@"closed"] boolValue] && !song.isPaused && window.active && button.enabled &&
          [button.accessibilityLabel isEqual:@"Close Picture in Picture"], @"persistent refusal leaves an actionable PiP toggle");
    window.ignoreStop = NO;
    window.stallAfterWillStop = YES;
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(!button.enabled && !song.isPaused, @"confirmed stop ignores AVKit's closing pause");
    waitFor(^BOOL { return button.enabled && [button.accessibilityLabel isEqual:@"Close Picture in Picture"]; },
            @"missing didStop while active restores the toggle");
    window.stallAfterWillStop = NO;
    window.omitDidStop = YES;
    NSDictionary *restored = driver(@{@"arg": @"restore"});
    check([restored[@"restored"] boolValue] && [restored[@"closed"] boolValue] && !window.active &&
          ![driver(@{})[@"floating"] boolValue] && !song.isPaused, @"restore confirms an inactive controller even without didStop");
    window.omitDidStop = NO;
    enterPiP(viewer);
    check([driver(@{@"arg": @"close"})[@"closed"] boolValue] && !window.active && !song.isPaused,
          @"subsequent PiP session closes normally");
    NSLog(@"PASS: ignored foreground/background stop, activation retry, lost didStop, restore and subsequent close");
}

static void checkFloating(UIViewController *host, NSString *track, NSString *local) {
    SGCustomVideo *videos = SGCustomVideos();
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    supported = YES;
    song.position = song.positionAsOfTimestamp = 1;
    UIButton *cover = [[UIButton alloc] initWithFrame:CGRectMake(0, 0, 200, 200)];
    [host.view addSubview:cover];
    selectSong(track);
    [cover sendAction:option(videos, cover, @"Album Cover")];
    selectSong(local);
    [videos useCover:^UIView *{ return cover; } motionChanged:nil];
    UIViewController *viewer = watch(host, cover);
    FloatingWindow *window = floating;
    AVPlayer *first = movie(viewer.view).player;
    waitFor(^BOOL { return window.canStartPictureInPictureAutomaticallyFromInline; }, @"fullscreen ready for automatic entry");
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    check(movie(viewer.view).player == first && !first.rate, @"late AVKit start retains the source without idle decoding");
    [window startPictureInPicture];
    waitFor(^BOOL { return first.rate == 1 && window.active; }, @"automatic PiP resumes after background transition");
    check(!movie(viewer.view).player, @"late automatic start detaches the inline layer");
    selectSong(track);
    waitFor(^BOOL {
        NSDictionary *state = driver(@{});
        return [state[@"currentKey"] isEqual:track] && [state[@"playerRate"] doubleValue] == 1 &&
            [state[@"lastFrameWidth"] integerValue] > 0 && [state[@"pipActive"] boolValue];
    }, @"replacement decoder feeds PiP while backgrounded");
    check(movie(viewer.view) && !movie(viewer.view).player, @"new background surface never binds a player");
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    waitFor(^BOOL { return movie(viewer.view).readyForDisplay; }, @"foreground reattaches drawable layer");
    AVPlayer *second = movie(viewer.view).player;
    check(first != second && !first.rate && window == floating && window.active && second.muted, @"MV switch keeps the same PiP window");
    [(UIButton *)find(viewer.view, UIButton.class, @"Close") sendActionsForControlEvents:UIControlEventTouchUpInside];
    waitFor(^BOOL { return !videos.fullscreen && host.view.window; }, @"fullscreen dismissed under PiP");
    check(window.active && movie(cover).player == second && !movie(viewer.view), @"one movie surface returned to cover");
    [videos useCover:nil motionChanged:nil];
    check(!movie(cover) && second.rate == 1, @"PiP survives losing inline target");
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    [window restore];
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    viewer = host.presentedViewController;
    check(videos.fullscreen && movie(viewer.view).player == second && song.position == 1 && !song.isPaused &&
          [(UISlider *)find(viewer.view, UISlider.class, nil) value] == 1, @"restore re-presents a live viewer at Spotify position");
    viewer.view.bounds = CGRectMake(0, 0, 375, 667);
    [viewer orient:UIDeviceOrientationPortrait];
    [viewer.view layoutIfNeeded];
    checkChrome(viewer, @"Rotate to landscape");
    enterPiP(viewer);
    lyricsStarting = YES;
    [center postNotificationName:SGLyricsPiPDidChangeNotification object:nil];
    check(!window.active && !song.isPaused && movie(viewer.view).player == second, @"lyrics PiP takes precedence without stopping audio");
    check(!surface.allowsPictureInPicture, @"Spotify waits while lyrics PiP starts");
    lyricsStarting = NO;
    lyricsActive = YES;
    [center postNotificationName:SGLyricsPiPDidChangeNotification object:nil];
    check(find(viewer.view, UIButton.class, @"Picture in Picture").hidden, @"movie PiP unavailable under lyrics PiP");
    check(!surface.allowsPictureInPicture, @"Spotify waits while lyrics PiP is active");
    lyricsActive = NO;
    [center postNotificationName:SGLyricsPiPDidChangeNotification object:nil];
    enterPiP(viewer);
    window = floating;
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    driver(@{@"arg": @"close"});
    check(!song.isPaused && !movie(viewer.view) && !second.rate, @"closing background PiP tears down video only");
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    waitFor(^BOOL { return movie(viewer.view).player.rate == 1; }, @"foreground restores ordinary viewer");
    enterPiP(viewer);
    window = floating;
    selectSong(@"spotify:track:unbound");
    waitFor(^BOOL { return !videos.fullscreen && !window.active && !host.presentedViewController; }, @"non-MV ends PiP and viewer");
    check(!song.isPaused && !movie(viewer.view), @"unbound song keeps playing without orphan layer");
    check(surface.allowsPictureInPicture, @"Spotify PiP available again after custom viewer closes");
    selectSong(track);
    viewer = watch(host, cover);
    enterPiP(viewer);
    window = floating;
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    window.ignoreStop = YES;
    selectSong(@"spotify:track:unbound");
    waitFor(^BOOL {
        NSDictionary *state = driver(@{});
        check(![state[@"acceptingCommands"] boolValue], @"ineligible PiP cannot regain transport during background stop");
        return [state[@"stopDeferred"] boolValue] && !videos.fullscreen;
    }, @"background stop deadline expires before activation");
    check(window.active && !movie(viewer.view) && !song.isPaused, @"refused background stop left only the stale window");
    window.ignoreStop = NO;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    waitFor(^BOOL {
        NSDictionary *state = driver(@{});
        check(![state[@"acceptingCommands"] boolValue], @"foreground retry never enables stale transport");
        return !window.active && ![state[@"floating"] boolValue] && ![state[@"stopPending"] boolValue];
    }, @"activation closes stale PiP without another decoder callback");
    check(!song.isPaused && !host.presentedViewController, @"expired background stop preserves Spotify audio and dismissed viewer");
    NSLog(@"PASS: ignored background MV-to-non-MV stop survives expiry, no stale transport, activation closes PiP");
    selectSong(track);
    viewer = watch(host, cover);
    enterPiP(viewer);
    window = floating;
    UIButton *more = (id)find(viewer.view, UIButton.class, @"More");
    [more sendAction:option(videos, more, @"Hide Music Video")];
    waitFor(^BOOL { return !window.active && !videos.fullscreen && host.view.window; }, @"hiding video closes PiP");
    check(!song.isPaused && !movie(viewer.view), @"hide keeps Spotify audio");
    [cover sendAction:option(videos, cover, @"Album Cover")];
    [cover removeFromSuperview];
    NSLog(@"PASS: automatic PiP, MV handoff, detached restoration, lyrics coexistence, close, hide and unbound song");
}

static BOOL portraitPixels(CVPixelBufferRef pixel, BOOL whiteTop) {
    if (!pixel) return NO;
    check(CVPixelBufferGetWidth(pixel) == 90 && CVPixelBufferGetHeight(pixel) == 160, @"PiP frame is portrait, not raw landscape");
    CVPixelBufferLockBaseAddress(pixel, kCVPixelBufferLock_ReadOnly);
    BOOL planar = CVPixelBufferIsPlanar(pixel);
    uint8_t *base = planar ? CVPixelBufferGetBaseAddressOfPlane(pixel, 0) : CVPixelBufferGetBaseAddress(pixel);
    size_t stride = planar ? CVPixelBufferGetBytesPerRowOfPlane(pixel, 0) : CVPixelBufferGetBytesPerRow(pixel);
    int top = base[40 * stride + (planar ? 45 : 45 * 4)];
    int bottom = base[120 * stride + (planar ? 45 : 45 * 4)];
    CVPixelBufferUnlockBaseAddress(pixel, kCVPixelBufferLock_ReadOnly);
    return whiteTop ? top > 200 && bottom < 50 : top < 50 && bottom > 200;
}

static BOOL portraitFrame(SGCustomVideoPiP *source, BOOL whiteTop) {
    // Catalyst can return NULL from copyDisplayedPixelBuffer even for a ready,
    // paused renderer. Inspect the image of the actual enqueued CMSampleBuffer.
    AVSampleBufferDisplayLayer *layer = (id)source.layer;
    if (@available(macCatalyst 17.4, *)) {
        return layer.readyForDisplay && layer.sampleBufferRenderer.status == AVQueuedSampleBufferRenderingStatusRendering &&
            CMTimebaseGetRate(layer.controlTimebase) == 0 &&
            CMTimeGetSeconds(CMTimebaseGetTime(layer.controlTimebase)) == source.lastFramePTS &&
            portraitPixels(source.lastFrame, whiteTop);
    }
    check(NO, @"PiP frame verification requires Catalyst 17.4");
    return NO;
}

static void checkHandoffRestore(UIViewController *host) {
    SGCustomVideo *videos = SGCustomVideos();
    SGCustomVideoStore *store = [videos valueForKey:@"store"];
    NSString *right = @"spotify:track:clockwise", *left = @"spotify:track:counterclockwise";
    addPortraitMovie(store, right, YES);
    addPortraitMovie(store, left, NO);
    UIButton *cover = [[UIButton alloc] initWithFrame:CGRectMake(0, 0, 200, 200)];
    [host.view addSubview:cover];
    song.isPaused = YES;
    song.positionAsOfTimestamp = 1;
    selectSong(right);
    [videos useCover:^UIView *{ return cover; } motionChanged:nil];
    waitFor(^BOOL { return movie(cover).readyForDisplay; }, @"inline portrait frame ready");
    check(CGSizeEqualToSize(movie(cover).player.currentItem.presentationSize, CGSizeMake(90, 160)), @"upright inline movie");
    UIViewController *viewer = watch(host, cover);
    __block FloatingWindow *window = floating;
    SGCustomVideoPiP *source = (id)window.contentSource.sampleBufferPlaybackDelegate;
    check(source.layer == window.contentSource.sampleBufferDisplayLayer, @"observed decoder is AVKit's source");
    waitFor(^BOOL { return portraitFrame(source, YES); }, @"90 degree sample enqueued upright and ready for display before start");
    enterPiP(viewer);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    NSDictionary *before = driver(@{@"arg": @"state"});
    check([before[@"surfaceAttached"] boolValue] && ![before[@"surfaceHasPlayer"] boolValue] &&
          [before[@"lastFrameWidth"] intValue] == 90 && [before[@"lastFrameHeight"] intValue] == 160 &&
          [before[@"lastFrameLuma"] doubleValue] > 50, @"driver sees detached portrait with non-black content");
    __block BOOL acknowledged = NO;
    [videos driverPiP:@{@"arg": @"skip", @"by": @"3"} completion:^(NSDictionary *answer) {
        acknowledged = [answer[@"skipAcknowledged"] boolValue];
    }];
    report();
    waitFor(^BOOL { return acknowledged && portraitFrame(source, NO); }, @"driver acknowledged skip and detached decoder updated PiP pixels");
    NSDictionary *after = driver(@{});
    check(!movie(viewer.view).player && [after[@"enqueuedFrames"] integerValue] > [before[@"enqueuedFrames"] integerValue] &&
          [after[@"lastFramePTS"] doubleValue] == 4, @"frames and PTS advance without an attached AVPlayerLayer");
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    song.position = song.positionAsOfTimestamp = 1;
    report();
    waitFor(^BOOL { return movie(viewer.view).readyForDisplay && portraitFrame(source, YES); }, @"foreground and PiP show the same upright frame");
    NSLog(@"PASS: primed upright sample, inactive detach, background PiP pixel and PTS change, foreground reattachment");
    __block NSNumber *result;
    void (^restore)(void) = ^{
        [window.delegate pictureInPictureController:(id)window restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:^(BOOL restored) {
            check(!result, @"handoff restore completes once");
            if (restored) {
                AVPlayerLayer *surface = movie(viewer.view);
                check(surface.readyForDisplay && surface.player && CMTimeGetSeconds(surface.player.currentTime) == 1,
                      @"restore only succeeds on the drawable new surface at Spotify position");
            }
            result = @(restored);
        }];
    };
    // Hold the main queue in this turn: async preparation cannot install the next player until we yield.
    selectSong(left);
    restore();
    check(!movie(viewer.view) && !result, @"restore waits through the gap between players");
    waitFor(^BOOL { return result != nil; }, @"handoff restore completed");
    check(result.boolValue && window == floating, @"new movie restores inside the same PiP session");
    waitFor(^BOOL { return portraitFrame(source, NO); }, @"270 degree replacement PiP frame has white bottom");
    [window stopPictureInPicture];
    check(CGSizeEqualToSize(movie(viewer.view).player.currentItem.presentationSize, CGSizeMake(90, 160)) &&
          movie(viewer.view).readyForDisplay && portraitFrame(source, NO), @"restored surface and PiP source remain upright");
    enterPiP(viewer);
    result = nil;
    song.positionAsOfTimestamp = NAN;
    restore();
    check(!result, @"unknown Spotify clock cannot approve a frame");
    waitFor(^BOOL { return result != nil; }, @"bounded restore when clock never settles");
    check(!result.boolValue, @"timeout reports unsuccessful restore");
    song.positionAsOfTimestamp = 1;
    report();
    [window stopPictureInPicture];
    enterPiP(viewer);
    check([@"broken" writeToURL:[store fileForTrack:right] atomically:YES encoding:NSUTF8StringEncoding error:nil],
          @"damage replacement movie after import");
    result = nil;
    selectSong(right);
    restore();
    check(!result, @"pending restore while damaged movie is preparing");
    waitFor(^BOOL { return result != nil && !window.active; }, @"failed preparation ends pending restore");
    check(!result.boolValue, @"damaged replacement cannot restore");
    selectSong(left);
    waitFor(^BOOL { return movie(viewer.view).readyForDisplay; }, @"playable movie after failure");
    enterPiP(viewer);
    window = floating;
    result = nil;
    selectSong(right);
    restore();
    check(!result, @"pending restore before track cancellation");
    selectSong(@"spotify:track:unbound");
    waitFor(^BOOL { return result != nil && !videos.fullscreen; }, @"unbound song cancels pending restore");
    check(!result.boolValue, @"unbound song never acknowledges a blank surface");
    [videos useCover:nil motionChanged:nil];
    [cover removeFromSuperview];
    check([store removeForTrack:right] && [store removeForTrack:left], @"remove portrait fixtures");
    song.isPaused = NO;
    NSLog(@"PASS: upright 90/270-degree PiP samples, drawable handoff restore, timeout, failure and cancellation");
}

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
    viewer.traitOverrides.displayScale = 2;
    check(viewer.modalPresentationStyle == UIModalPresentationFullScreen && viewer.prefersStatusBarHidden,
          @"full-screen presentation owns and hides the status bar");
    check(movie(viewer.view).player == first, @"opening viewer reuses player");
    checkPiPControls(viewer, first, track);
    checkStopRecovery(viewer);
    [(UIButton *)find(viewer.view, UIButton.class, @"Fill Screen") sendActionsForControlEvents:UIControlEventTouchUpInside];
    check([movie(viewer.view).videoGravity isEqual:AVLayerVideoGravityResizeAspectFill], @"fill");
    [(UIButton *)find(viewer.view, UIButton.class, @"Fit to Screen") sendActionsForControlEvents:UIControlEventTouchUpInside];
    check([movie(viewer.view).videoGravity isEqual:AVLayerVideoGravityResizeAspect], @"fit");
    UISlider *slider = (id)find(viewer.view, UISlider.class, nil);
    check(slider.maximumValue == 180 && slider.value == 1 && find(viewer.view, UILabel.class, @"3:00"), @"song clock, not clip length");
    UIButton *back = (id)find(viewer.view, UIButton.class, @"Previous track");
    UIButton *forward = (id)find(viewer.view, UIButton.class, @"Next track");
    song.position = 3.1;
    [back sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(song.position == 0 && song.queueIndex == 0, @"playing clock past three seconds restarts");
    song.position = 3.1;
    [back sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(song.queueIndex == -1 && song.position == 3.1, @"rapid previous skips despite stale playing clock");
    [forward sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(song.queueIndex == 0, @"next advances queue");
    song.position = song.positionAsOfTimestamp = 1;
    [(UIButton *)find(viewer.view, UIButton.class, @"Pause") sendActionsForControlEvents:UIControlEventTouchUpInside];
    selectSong(track);
    check(song.isPaused && !first.rate, @"Spotify and video paused");
    song.position = 30;
    song.positionAsOfTimestamp = 3;
    [back sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(song.queueIndex == -1 && song.positionAsOfTimestamp == 3, @"paused at threshold skips using frozen position");
    song.positionAsOfTimestamp = 4;
    [back sendActionsForControlEvents:UIControlEventTouchUpInside];
    report();
    waitFor(^BOOL { return song.isPaused && song.positionAsOfTimestamp == 0 && slider.value == 0 &&
        CMTimeGetSeconds(first.currentTime) == 0; }, @"paused restart rewinds both clocks without resuming");
    song.position = song.positionAsOfTimestamp = 1;
    report();
    [slider sendActionsForControlEvents:UIControlEventTouchDown];
    slider.value = 2;
    [slider sendActionsForControlEvents:UIControlEventValueChanged];
    [back sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(song.queueIndex == -1, @"previous ignored during scrub");
    [forward sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(song.queueIndex == -1, @"next ignored during scrub");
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
    viewer.view.bounds = CGRectMake(0, 0, 375, 667);
    [viewer.view layoutIfNeeded];
    checkChrome(viewer, @"Rotate to landscape");
    UIButton *rotate = (id)find(viewer.view, UIButton.class, @"Rotate to landscape");
    [rotate sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(movie(viewer.view).bounds.size.width == 667, @"stationary portrait turns to landscape");
    [rotate sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(movie(viewer.view).bounds.size.width == 375, @"stationary portrait restored");
    [viewer orient:UIDeviceOrientationLandscapeRight];
    check(movie(viewer.view).bounds.size.width == 667, @"first physical turn after stationary portrait round trip");
    [rotate sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(movie(viewer.view).bounds.size.width == 375, @"stationary landscape right turns to portrait");
    [rotate sendActionsForControlEvents:UIControlEventTouchUpInside];
    UIView *chrome = rotate.superview;
    CGPoint left = [chrome convertPoint:CGPointZero toView:viewer.view];
    CGPoint right = [chrome convertPoint:CGPointMake(667, 0) toView:viewer.view];
    check(movie(viewer.view).bounds.size.width == 667 && right.y < left.y, @"stationary landscape right restored upright");
    [viewer orient:UIDeviceOrientationPortrait];
    check(movie(viewer.view).bounds.size.width == 375, @"first physical turn after stationary landscape round trip");
    [rotate sendActionsForControlEvents:UIControlEventTouchUpInside];
    [viewer orient:UIDeviceOrientationPortrait];
    [viewer orient:UIDeviceOrientationFaceUp];
    check(movie(viewer.view).bounds.size.width == 667, @"manual landscape survives upright and flat notifications");
    checkChrome(viewer, @"Rotate to portrait");
    [viewer orient:UIDeviceOrientationLandscapeRight];
    [rotate sendActionsForControlEvents:UIControlEventTouchUpInside];
    [viewer orient:UIDeviceOrientationLandscapeRight];
    check(movie(viewer.view).bounds.size.width == 375, @"manual portrait survives stale landscape");
    checkChrome(viewer, @"Rotate to landscape");
    [viewer orient:UIDeviceOrientationPortrait];
    [viewer orient:UIDeviceOrientationLandscapeLeft];
    check(movie(viewer.view).bounds.size.width == 667, @"rotation follows phone after alignment");
    [viewer orient:UIDeviceOrientationPortrait];
    [rotate sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(videos.fullscreen && movie(viewer.view).bounds.size.width == 667, @"manual landscape before swipe");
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
    supported = NO;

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
    check(find(viewer.view, UIButton.class, @"Picture in Picture").hidden, @"unsupported devices hide PiP");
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
    self.window.traitOverrides.displayScale = 2;
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [self performSelector:@selector(run) withObject:nil afterDelay:0];
}
- (void)run {
    @autoreleasepool {
        observers = [NSHashTable weakObjectsHashTable];
        checkSpotifyPiP();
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
        [SGCustomVideos() setValue:FloatingWindow.class forKey:@"pipClass"];
        supported = YES;
        checkViewer(self.window.rootViewController, track, local);
        checkFloating(self.window.rootViewController, track, local);
        checkHandoffRestore(self.window.rootViewController);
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
