#import "CustomVideo.h"
#import "CustomVideoPlayback.h"
#import "CustomVideoPiP.h"
#import "Shared/LyricsPiP/LyricsPiP.h"
#import "Core/SGLocalize.h"
#import "Core/SGGlass.h"
#import "Core/SGTopController.h"
#if SG_DRIVER
#import "Core/SGLog.h"
#endif
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>

static NSString *currentKey(void) {
    return SGCustomVideoKey(SGURIString(SGPlayerState().track.URI));
}

static NSString *videoTitle(void) {
    return SGL(@"player.video.title", @"Music Video");
}

static NSString *videoError(void) {
    return SGL(@"player.video.error", @"Couldn’t open the video. Choose a playable MP4, MOV, or M4V file.");
}

static void showError(UIViewController *host, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:videoTitle() message:message preferredStyle:UIAlertControllerStyleAlert];
    SGPresentDark(alert);
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleDefault handler:nil]];
    [host presentViewController:alert animated:YES completion:nil];
}

@interface SGCustomVideoPicker : NSObject <UIDocumentPickerDelegate, PHPickerViewControllerDelegate>
@property (nonatomic, copy) SGCustomVideoImport (^selected)(void);
@end

@implementation SGCustomVideoPicker
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    SGCustomVideoImport deliver = self.selected();
    deliver(urls.firstObject);
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (!provider) {
        [picker dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    SGCustomVideoImport deliver = self.selected();
    [picker dismissViewControllerAnimated:YES completion:^{
        [provider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
            // The provider removes its temporary representation as soon as this callback returns.
            NSURL *copy = nil;
            if (url) {
                NSURL *tmp = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
                tmp = [tmp URLByAppendingPathExtension:url.pathExtension];
                NSFileManager *fm = NSFileManager.defaultManager;
                if ([fm moveItemAtURL:url toURL:tmp error:nil] || [fm copyItemAtURL:url toURL:tmp error:nil]) copy = tmp;
            }
            dispatch_async(dispatch_get_main_queue(), ^{ deliver(copy); });
        }];
    }];
}

- (void)presentIn:(UIViewController *)host photos:(BOOL)photos {
    UIViewController *picker;
    if (photos) {
        PHPickerConfiguration *configuration = [PHPickerConfiguration new];
        configuration.filter = PHPickerFilter.videosFilter;
        configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
        PHPickerViewController *library = [[PHPickerViewController alloc] initWithConfiguration:configuration];
        library.delegate = self;
        picker = library;
    } else {
        NSMutableArray *types = [NSMutableArray array];
        for (NSString *ext in SGCustomVideoExtensions()) [types addObject:[UTType typeWithFilenameExtension:ext]];
        UIDocumentPickerViewController *files = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
        files.delegate = self;
        picker = files;
    }
    static char delegateKey;
    objc_setAssociatedObject(picker, &delegateKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [host presentViewController:picker animated:YES completion:nil];
}
@end

@interface SGCustomVideoSurface : UIView
@end
@implementation SGCustomVideoSurface
+ (Class)layerClass { return AVPlayerLayer.class; }
@end

@interface SGCustomVideoPlayerController : UIViewController <SGPlayerStateObserver, UIGestureRecognizerDelegate,
                                                            UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning>
@property (nonatomic, copy) NSString *key;
@property (nonatomic, strong) UIView *stage;
@property (nonatomic) BOOL visible, fill;
- (void)close;
- (void)failed:(BOOL)failed;
- (void)showPiP:(BOOL)show enabled:(BOOL)enabled active:(BOOL)active;
- (void)progress:(double)position duration:(double)duration playing:(BOOL)playing;
@end

@interface SGCustomVideo () <AVPictureInPictureControllerDelegate>
@property (nonatomic, weak) SGCustomVideoPlayerController *viewer;
- (BOOL)attached:(NSString *)key;
@end

static const NSTimeInterval kRestoreDeadlineSeconds = 5;
static const NSTimeInterval kStopResponseSeconds = 1;

@implementation SGCustomVideo {
    SGCustomVideoStore *_store;
    SGCustomVideoPlayback *_playback;
    SGCustomVideoSurface *_surface;
    SGCustomVideoPiP *_pip;
    Class _pipClass;
    __weak UIWindow *_sourceWindow;
    __weak SGCustomVideoPlayerController *_restoreViewer;
    void (^_restoreCompletion)(BOOL);
    NSTimer *_stopCheck;
#if SG_DRIVER
    void (^_closeReply)(NSDictionary *);
#endif
    BOOL _stopping, _stopOnActivation;
    UIView *(^_cover)(void);
    void (^_motionChanged)(UIView *);
    NSMutableSet<NSString *> *_hidden;
}

+ (instancetype)shared {
    static SGCustomVideo *videos;
    if (!videos) videos = [self new];
    return videos;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _store = [SGCustomVideoStore new];
    _hidden = [NSMutableSet setWithArray:[NSUserDefaults.standardUserDefaults stringArrayForKey:SGKeyHiddenVideos] ?: @[]];
    _playback = [[SGCustomVideoPlayback alloc] initWithStore:_store];
    _pipClass = AVPictureInPictureController.class;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(lyricsPiPChanged:)
        name:SGLyricsPiPDidChangeNotification object:nil];
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, UISceneDidActivateNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(activated:) name:name object:nil];
    __weak typeof(self) weak = self;
    _playback.visible = ^BOOL(NSString *key) { return [weak visible:key]; };
    _playback.display = ^(AVPlayer *player, BOOL failed) {
        [weak display:player failed:failed];
    };
    _playback.progress = ^(double position, double duration, double rate) {
        typeof(self) owner = weak;
        if (!owner) return;
        [owner bindSurface];
        [owner.viewer progress:position duration:duration playing:rate > 0];
        [owner->_pip updatePosition:position duration:duration rate:rate];
        [owner updatePiPButton];
        if (owner->_restoreViewer) [owner checkRestoreAtPosition:position];
    };
    return self;
}

- (BOOL)visible:(NSString *)key {
    return (_playback.floating && ![_hidden containsObject:key]) || [self target:key] != nil;
}

- (UIView *)target:(NSString *)key {
    if (_viewer) return _viewer.visible && [_viewer.key isEqual:key] ? _viewer.stage : nil;
    return _cover && ![_hidden containsObject:key] ? _cover() : nil;
}

- (BOOL)fullscreen { return _viewer != nil; }

- (BOOL)attached:(NSString *)key { return key && [_store fileForTrack:key] != nil; }

- (void)setHidden:(BOOL)hidden forTrack:(NSString *)key {
    if (hidden) [_hidden addObject:key];
    else [_hidden removeObject:key];
    [NSUserDefaults.standardUserDefaults setObject:_hidden.allObjects forKey:SGKeyHiddenVideos];
    SGCustomVideoPlayerController *viewer = hidden && [_viewer.key isEqual:key] ? _viewer : nil;
    viewer.visible = NO;
    [self refresh];
    [viewer close];
}

- (void)useCover:(UIView *(^)(void))cover motionChanged:(void (^)(UIView *))changed {
    _cover = [cover copy];
    _motionChanged = [changed copy];
    [self refresh];
}

- (void)bindSurface {
    // Only the sample-buffer layer belongs to PiP. An attached inline player layer
    // lets iOS pause this decoder on background entry.
    BOOL detach = _playback.floating && _playback.inactive && !_restoreCompletion && !_playback.restoring;
    AVPlayerLayer *layer = (id)_surface.layer;
    AVPlayer *player = detach ? nil : _playback.player;
    if (layer.player != player) layer.player = player;
}

- (void)place {
    [self bindSurface];
    UIView *target = _surface ? [self target:currentKey()] : nil;
    if (target) {
        if (_surface.superview != target) [target addSubview:_surface];
        _surface.frame = target.bounds;
        ((AVPlayerLayer *)_surface.layer).videoGravity = _viewer.fill ? AVLayerVideoGravityResizeAspectFill : AVLayerVideoGravityResizeAspect;
    } else [_surface removeFromSuperview];
    if (!_pip) return;
    UIView *stage = _viewer.visible ? _viewer.stage : nil;
    if (stage) {
        if (_pip.superview != stage) [stage insertSubview:_pip atIndex:0];
        _pip.frame = stage.bounds;
        _pip.alpha = 1;
    } else if (_pip.superview != _sourceWindow) {
        _pip.alpha = 0;
        [_sourceWindow addSubview:_pip];
    }
}

- (void)display:(AVPlayer *)player failed:(BOOL)failed {
    [_viewer failed:failed];
    [self configurePiP:player failed:failed];
    if (_surface) {
        ((AVPlayerLayer *)_surface.layer).player = nil;
        [_surface removeFromSuperview];
        _surface = nil;
    } else if (!player) return;
    if (player) {
        _surface = [SGCustomVideoSurface new];
        _surface.userInteractionEnabled = NO;
        _surface.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _surface.clipsToBounds = YES;
        _surface.backgroundColor = UIColor.blackColor;
    }
    [self place];
    if (_motionChanged) _motionChanged(_surface.superview ? _surface : nil);
}

- (void)refresh {
    [self resumeDeferredStop];
    if (_restoreViewer && (_restoreViewer != _viewer || !_viewer.visible || _viewer.isBeingDismissed)) [self cancelRestore];
    _playback.fullscreen = _viewer.visible;
    [self configurePiP:_playback.player failed:NO];
    [_playback refresh];
    BOOL attached = _surface.superview != nil;
    [self place];
    if (_motionChanged && attached != (_surface.superview != nil)) _motionChanged(attached ? nil : _surface);
}

- (void)lyricsPiPChanged:(NSNotification *)note {
    [self refresh];
}

- (BOOL)allowsPiP {
    NSString *key = currentKey();
    return !SGLyricsPiPActive() && !SGLyricsPiPStarting() && [self attached:key] && ![_hidden containsObject:key];
}

- (void)configurePiP:(AVPlayer *)player failed:(BOOL)failed {
    if (!_pip && (!_viewer.visible || !player || ![_pipClass isPictureInPictureSupported])) {
        [self updatePiPButton];
        return;
    }
    BOOL eligible = !failed && [self allowsPiP];
    if (!eligible) {
        [self cancelRestore];
        if (_pip.acceptingCommands) _pip.acceptingCommands = NO;
        if (_playback.floating && !_stopOnActivation) [self stopPiP];
    }
    if (!_playback.floating && (!eligible || !_viewer.visible || !player)) {
        _pip.controller.delegate = nil;
        _pip.availabilityChanged = nil;
        _pip.player = nil;
        [_pip removeFromSuperview];
        _pip = nil;
        [NSNotificationCenter.defaultCenter postNotificationName:SGCustomVideoPiPChangedNotification object:@NO];
    } else if (!_pip) {
        _pip = [[SGCustomVideoPiP alloc] initWithControllerClass:_pipClass];
        _pip.controller.delegate = self;
        __weak typeof(self) weak = self;
        _pip.availabilityChanged = ^{ [weak updatePiPButton]; };
        [NSNotificationCenter.defaultCenter postNotificationName:SGCustomVideoPiPChangedNotification object:@YES];
    }
    _pip.player = player;
    player.audiovisualBackgroundPlaybackPolicy = _playback.floating
        ? AVPlayerAudiovisualBackgroundPlaybackPolicyContinuesIfPossible : AVPlayerAudiovisualBackgroundPlaybackPolicyAutomatic;
    [self updatePiPButton];
}

- (void)updatePiPButton {
    BOOL automatic = _pip.primed && _viewer.visible && !_viewer.isBeingDismissed && !_playback.floating;
    if (_pip.controller.canStartPictureInPictureAutomaticallyFromInline != automatic)
        _pip.controller.canStartPictureInPictureAutomaticallyFromInline = automatic;
    _playback.automatic = automatic && ![_pip pictureInPictureControllerIsPlaybackPaused:_pip.controller];
    [_viewer showPiP:_pip != nil enabled:!_stopping && (_playback.floating ? _pip.acceptingCommands : _pip.primed && _pip.controller.isPictureInPicturePossible)
              active:_pip.acceptingCommands];
}

- (void)togglePiP {
    if (_playback.floating) {
        if (_pip.acceptingCommands) [self stopPiP];
    } else if (_pip.primed && _pip.controller.isPictureInPicturePossible && [self allowsPiP]) {
        [self beginPiP];
        [_pip.controller startPictureInPicture];
    }
}

- (void)beginPiP {
    _sourceWindow = _viewer.view.window;
    _playback.floating = YES;
    [self refresh];
}

- (void)stopPiP {
    if (_stopCheck || _stopping) return;
    [self cancelRestore];
    // AVKit can ignore a stop across foreground activation. A request isn't
    // acknowledgement: keep rendering and accepting transport until willStop.
    [self watchStopAllowingRetry:YES];
    [_pip.controller stopPictureInPicture];
}

- (void)watchStopAllowingRetry:(BOOL)retry {
    _stopOnActivation = NO;
    [_stopCheck invalidate];
    _stopCheck = [NSTimer timerWithTimeInterval:kStopResponseSeconds target:self selector:@selector(checkStop:)
        userInfo:@(retry) repeats:NO];
    [NSRunLoop.mainRunLoop addTimer:_stopCheck forMode:NSRunLoopCommonModes];
}

- (void)activated:(NSNotification *)note {
    if ([note.name isEqual:UISceneDidActivateNotification] && (note.object != _sourceWindow.windowScene || _playback.inactive)) return;
    if (_stopOnActivation) {
        // Let playback process the activation notification before consulting its activity state.
        dispatch_async(dispatch_get_main_queue(), ^{ [self resumeDeferredStop]; });
    } else if ([_stopCheck.userInfo boolValue]) _stopCheck.fireDate = NSDate.date;
}

- (void)resumeDeferredStop {
    if (!_stopOnActivation || _playback.inactive) return;
    if (_pip.controller.isPictureInPictureActive) [self stopPiP];
    else [self endPiP];
}

- (void)checkStop:(NSTimer *)check {
    if (check != _stopCheck) return;
    if (_restoreCompletion) return;
    _stopCheck = nil;
    if (!_pip.controller.isPictureInPictureActive) {
        [self endPiP];
        return;
    }
    if ([check.userInfo boolValue] && !_playback.inactive) {
        [self watchStopAllowingRetry:NO];
        [_pip.controller stopPictureInPicture];
        return;
    }
    // A background refusal outlives its timer, even when there is no longer a
    // decoder to deliver a display callback on foreground entry.
    _stopOnActivation = _playback.inactive;
    _stopping = NO;
    _playback.restoring = NO;
    _pip.acceptingCommands = _pip.player && [self allowsPiP];
    [self bindSurface];
    [self updatePiPButton];
#if SG_DRIVER
    SGLog(@"music video PiP: stop unconfirmed, still active");
    [self replyToClose:NO];
#endif
}

- (void)pictureInPictureControllerWillStartPictureInPicture:(AVPictureInPictureController *)controller {
    if (controller == _pip.controller && !_playback.floating) [self beginPiP];
}

- (void)pictureInPictureControllerDidStartPictureInPicture:(AVPictureInPictureController *)controller {
    if (controller != _pip.controller || _stopCheck || _stopping || _stopOnActivation) {
        [controller stopPictureInPicture];
        return;
    }
    if (![self allowsPiP]) {
        [self stopPiP];
        return;
    }
    _pip.acceptingCommands = YES;
#if SG_DRIVER
    SGLog(@"music video PiP: started");
#endif
    [self refresh];
}

- (void)pictureInPictureControllerWillStopPictureInPicture:(AVPictureInPictureController *)controller {
    if (controller != _pip.controller) return;
    _stopping = YES;
    _pip.acceptingCommands = NO;
    [self watchStopAllowingRetry:NO];
    [self updatePiPButton];
}

- (void)pictureInPictureControllerDidStopPictureInPicture:(AVPictureInPictureController *)controller {
    if (controller != _pip.controller) return;
#if SG_DRIVER
    SGLog(@"music video PiP: stopped");
#endif
    [self endPiP];
}

- (void)endPiP {
    [self cancelRestore];
    [_stopCheck invalidate];
    _stopCheck = nil;
    _stopOnActivation = NO;
    _stopping = NO;
    _pip.acceptingCommands = NO;
    _playback.floating = NO;
    _sourceWindow = nil;
    [self refresh];
#if SG_DRIVER
    [self replyToClose:YES];
#endif
}

- (void)pictureInPictureController:(AVPictureInPictureController *)controller failedToStartPictureInPictureWithError:(NSError *)error {
    if (controller != _pip.controller) return;
#if SG_DRIVER
    SGLog(@"music video PiP: start failed (%@ %ld)", error.domain, (long)error.code);
#endif
    [self endPiP];
}

- (void)presentViewer:(NSString *)key in:(UIViewController *)host completion:(void (^)(void))completion {
    SGCustomVideoPlayerController *viewer = [SGCustomVideoPlayerController new];
    viewer.key = key;
    viewer.modalPresentationStyle = UIModalPresentationFullScreen;
    viewer.transitioningDelegate = viewer;
    SGPresentDark(viewer);
    [host presentViewController:viewer animated:completion == nil completion:completion];
}

- (void)pictureInPictureController:(AVPictureInPictureController *)controller
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:(void (^)(BOOL))completion {
    if (controller != _pip.controller || !_playback.floating || ![self allowsPiP]) {
        completion(NO);
        return;
    }
    [self cancelRestore];
    _restoreCompletion = [completion copy];
    // Bound both UIKit presentation and local movie preparation, even if neither calls back.
    [self performSelector:@selector(cancelRestore) withObject:nil afterDelay:kRestoreDeadlineSeconds inModes:@[NSRunLoopCommonModes]];
    [self restoreViewerForRequest:_restoreCompletion];
}

- (void)finishRestore:(BOOL)restored {
    if (!_restoreCompletion) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(cancelRestore) object:nil];
    void (^completion)(BOOL) = _restoreCompletion;
    _restoreCompletion = nil;
    _restoreViewer = nil;
    _playback.restoring = restored;
    if (_stopCheck) [self watchStopAllowingRetry:!_stopping && [_stopCheck.userInfo boolValue]];
    [self bindSurface];
#if SG_DRIVER
    SGLog(@"music video PiP: restore %@", restored ? @"ready" : @"cancelled");
#endif
    completion(restored);
}

- (void)cancelRestore {
    [self finishRestore:NO];
}

- (void)checkRestoreAtPosition:(double)position {
    if (_restoreViewer != _viewer || !_viewer.visible || _viewer.isBeingDismissed || ![self allowsPiP]) {
        [self cancelRestore];
        return;
    }
    AVPlayerLayer *layer = (id)_surface.layer;
    if (![_viewer.key isEqual:currentKey()] || _surface.superview != _viewer.stage || !_surface.window ||
        layer.player != _playback.player || !layer.readyForDisplay || ![_playback readyAtPosition:position]) return;
    [_viewer.view layoutIfNeeded];
    [self finishRestore:YES];
}

- (void)restoreViewerForRequest:(void (^)(BOOL))request {
    if (_restoreCompletion != request) return;
    if (_viewer.isBeingDismissed && [_viewer.transitionCoordinator animateAlongsideTransition:nil
        completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            [self restoreViewerForRequest:request];
        }]) return;
    void (^finish)(void) = ^{
        if (self->_restoreCompletion != request) return;
        if (!self.viewer.visible || self.viewer.isBeingDismissed || ![self allowsPiP]) {
            [self cancelRestore];
            return;
        }
        self->_restoreViewer = self.viewer;
        [self.viewer playerStateDidChange:SGPlayerState()];
    };
    if (_viewer) {
        finish();
        return;
    }
    UIViewController *host = SGTopControllerInWindow(_sourceWindow, nil, nil);
    if (!host.viewIfLoaded.window || host.isBeingDismissed || host.presentedViewController) {
        [self cancelRestore];
        return;
    }
    [self presentViewer:currentKey() in:host completion:finish];
}

#if SG_DRIVER
- (NSDictionary *)driverPiPState {
    AVPlayerLayer *surface = (id)_surface.layer;
    AVPlayer *player = _playback.player;
    AVPictureInPictureController *controller = _pip.controller;
    CVPixelBufferRef frame = _pip.lastFrame;
    double time = player ? CMTimeGetSeconds(player.currentTime) : NAN;
    return @{
        @"pipSupported": @([_pipClass isPictureInPictureSupported]),
        @"pipPossible": @(controller.isPictureInPicturePossible), @"pipActive": @(controller.isPictureInPictureActive),
        @"canStartAutomatically": @(controller.canStartPictureInPictureAutomaticallyFromInline),
        @"floating": @(_playback.floating), @"viewerVisible": @(_viewer.visible),
        @"surfaceAttached": @(_surface.superview != nil), @"surfaceHasPlayer": @(surface.player != nil),
        @"surfaceReadyForDisplay": @(surface.readyForDisplay), @"playerRate": @(player.rate),
        @"playerTimeControlStatus": @(player.timeControlStatus), @"playerTime": isfinite(time) ? @(time) : NSNull.null,
        @"enqueuedFrames": @(_pip.enqueuedFrames), @"lastFrameWidth": @(frame ? CVPixelBufferGetWidth(frame) : 0),
        @"lastFrameHeight": @(frame ? CVPixelBufferGetHeight(frame) : 0),
        @"lastFramePTS": frame && isfinite(_pip.lastFramePTS) ? @(_pip.lastFramePTS) : NSNull.null,
        @"lastFrameLuma": [_pip lastFrameLuma] ?: NSNull.null,
        @"sampleLayerStatus": @(_pip.sampleLayerStatus),
        @"currentKey": currentKey() ?: NSNull.null, @"restorePending": @(_restoreCompletion != nil),
        @"stopPending": @(_stopCheck != nil || _stopOnActivation), @"stopDeferred": @(_stopOnActivation),
        @"stopping": @(_stopping), @"acceptingCommands": @(_pip.acceptingCommands)
    };
}

- (void)replyToClose:(BOOL)closed {
    void (^reply)(NSDictionary *) = _closeReply;
    _closeReply = nil;
    if (reply) reply(closed ? @{@"closed": @YES} : @{@"closed": @NO, @"error": @"AVKit left music video PiP active"});
}

- (void)driverPiP:(NSDictionary *)params completion:(void (^)(NSDictionary *))completion {
    NSString *action = params[@"arg"] ?: @"state";
    AVPictureInPictureController *controller = _pip.controller;
    if ([action isEqual:@"state"]) {
        completion([self driverPiPState]);
    } else if (!controller.isPictureInPictureActive) {
        completion(@{@"error": @"music video PiP is not active"});
    } else if (!_pip.acceptingCommands || (_closeReply && ([action isEqual:@"close"] || [action isEqual:@"restore"]))) {
        completion(@{@"error": @"music video PiP is transitioning"});
    } else if ([action isEqual:@"close"]) {
        _closeReply = [completion copy];
        [self stopPiP];
    } else if ([action isEqual:@"restore"]) {
        [self pictureInPictureController:controller restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:^(BOOL restored) {
            if (!restored) {
                completion(@{@"restored": @NO});
                return;
            }
            self->_closeReply = ^(NSDictionary *result) {
                NSMutableDictionary *answer = [result mutableCopy];
                answer[@"restored"] = @YES;
                completion(answer);
            };
            [self stopPiP];
        }];
    } else if (!_pip.player) {
        completion(@{@"error": @"video is preparing"});
    } else if ([action isEqual:@"play"] || [action isEqual:@"pause"]) {
        [_pip pictureInPictureController:controller setPlaying:[action isEqual:@"play"]];
        completion(@{});
    } else if ([action isEqual:@"skip"]) {
        double seconds = [params[@"by"] doubleValue];
        if (!isfinite(seconds) || seconds == 0) {
            completion(@{@"error": @"mv.pip skip takes --by seconds"});
            return;
        }
        [_pip pictureInPictureController:controller skipByInterval:CMTimeMakeWithSeconds(seconds, 1000)
            completionHandler:^{ completion(@{@"skipAcknowledged": @YES}); }];
    } else completion(@{@"error": @"mv.pip takes state, play, pause, skip, restore or close"});
}
#endif

- (void)pick:(BOOL)photos in:(UIViewController *)host key:(NSString *)key {
    if (!_store) {
        showError(host, videoError());
        return;
    }
    SGCustomVideoPicker *picker = [SGCustomVideoPicker new];
    __weak UIViewController *presenter = host;
    picker.selected = ^SGCustomVideoImport {
        return [self->_store beginImportForTrack:key completion:^(SGCustomVideoImportResult result) {
            if (result == SGCustomVideoImportSaved) [self refresh];
            else if (result == SGCustomVideoImportFailed) showError(presenter, videoError());
        }];
    };
    [picker presentIn:host photos:photos];
}

- (void)remove:(NSString *)key in:(UIViewController *)host {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"player.video.confirm", @"Remove this music video?")
        message:nil preferredStyle:UIAlertControllerStyleAlert];
    SGPresentDark(alert);
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        if (![self->_store removeForTrack:key]) {
            showError(host, SGL(@"player.video.remove_error", @"Couldn’t remove the music video."));
            return;
        }
        [self setHidden:NO forTrack:key];
        if ([self.viewer.key isEqual:key]) [self.viewer close];
    }]];
    [host presentViewController:alert animated:YES completion:nil];
}

- (UIMenu *)menuFrom:(__weak UIView *)anchor sheet:(__weak UIViewController *)sheet {
    NSString *key = currentKey();
    if (!key) return nil;
    BOOL attached = [self attached:key];
    BOOL watching = _viewer != nil;
    void (^present)(void (^)(UIViewController *)) = ^(void (^operation)(UIViewController *)) {
        if (!anchor.window || ![key isEqual:currentKey()]) return;
        UIViewController *host = sheet.presentingViewController;
        if (host) {
            [sheet dismissViewControllerAnimated:YES completion:^{
                if ([key isEqual:currentKey()]) operation(host);
            }];
        } else operation(SGTopControllerInWindow(anchor.window, nil, nil));
    };
    NSMutableArray *items = [NSMutableArray array];
    if (attached && !watching) {
        [items addObject:[UIAction actionWithTitle:SGL(@"player.video.watch", @"Watch Full Screen") image:[UIImage systemImageNamed:@"play.rectangle"]
            identifier:nil handler:^(UIAction *action) {
                present(^(UIViewController *host) {
                    [self presentViewer:key in:host completion:nil];
                });
            }]];
    }
    if (attached) {
        for (NSNumber *mode in @[@NO, @YES]) {
            BOOL hidden = mode.boolValue;
            NSString *label = hidden ? SGL(@"player.video.hide", @"Hide Music Video") : SGL(@"player.video.inline", @"Album Cover");
            UIAction *toggle = [UIAction actionWithTitle:label image:[UIImage systemImageNamed:hidden ? @"eye.slash" : @"square"]
                identifier:nil handler:^(UIAction *action) {
                    if ([key isEqual:currentKey()] && [self attached:key]) [self setHidden:hidden forTrack:key];
                }];
            toggle.state = [_hidden containsObject:key] == hidden ? UIMenuElementStateOn : UIMenuElementStateOff;
            [items addObject:toggle];
        }
    }
    UIAction *files = [UIAction actionWithTitle:SGL(@"settings.artist.logo.files", @"Choose from Files") image:[UIImage systemImageNamed:@"folder"]
        identifier:nil handler:^(UIAction *action) { present(^(UIViewController *host) { [self pick:NO in:host key:key]; }); }];
    UIAction *photos = [UIAction actionWithTitle:SGL(@"settings.artist.logo.photos", @"Choose from Photos") image:[UIImage systemImageNamed:@"photo"]
        identifier:nil handler:^(UIAction *action) { present(^(UIViewController *host) { [self pick:YES in:host key:key]; }); }];
    NSString *title = attached ? SGL(@"settings.audioeffects.presets.action.replace", @"Replace") : SGL(@"player.video.add", @"Add Video");
    [items addObject:[UIMenu menuWithTitle:title image:[UIImage systemImageNamed:attached ? @"arrow.triangle.2.circlepath" : @"plus"]
        identifier:nil options:0 children:@[files, photos]]];
    if (attached) {
        UIAction *remove = [UIAction actionWithTitle:SGL(@"common.remove", @"Remove") image:[UIImage systemImageNamed:@"trash"]
            identifier:nil handler:^(UIAction *action) { present(^(UIViewController *host) { [self remove:key in:host]; }); }];
        remove.attributes = UIMenuElementAttributesDestructive;
        [items addObject:remove];
    }
    return [UIMenu menuWithTitle:videoTitle() image:[UIImage systemImageNamed:@"film"] identifier:@"customVideo" options:0 children:items];
}
@end

@interface SGVideoMenuButton : UIButton
@property (nonatomic, copy) void (^menuChanged)(BOOL open);
@end

@implementation SGVideoMenuButton
- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction willDisplayMenuForConfiguration:(UIContextMenuConfiguration *)configuration
                      animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willDisplayMenuForConfiguration:configuration animator:animator];
    self.menuChanged(YES);
}
- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction willEndForConfiguration:(UIContextMenuConfiguration *)configuration
                      animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willEndForConfiguration:configuration animator:animator];
    self.menuChanged(NO);
}
@end

static NSString *videoTime(double seconds) {
    NSInteger time = seconds;
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(time / 60), (long)(time % 60)];
}

static const NSTimeInterval restartThresholdSeconds = 3;

@implementation SGCustomVideoPlayerController {
    UIView *_canvas, *_chrome;
    UIButton *_previous, *_play, *_next, *_rotate, *_resize, *_close, *_pip;
    SGVideoMenuButton *_more;
    UILabel *_error, *_track, *_artist, *_elapsed, *_duration;
    UISlider *_progress;
    NSTimer *_hide;
    UIDeviceOrientation _direction, _physicalDirection;
    BOOL _watchRotation, _manualRotation, _scrubbing, _playing, _menuOpen;
    CFTimeInterval _restartPendingUntil;
    UIPercentDrivenInteractiveTransition *_swipe;
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return _chrome.hidden; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    // On phones only the canvas turns; dismissal must use the presenting player's portrait coordinates.
    return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone
        ? UIInterfaceOrientationMaskPortrait : UIInterfaceOrientationMaskAllButUpsideDown;
}

- (UIButton *)button:(NSString *)symbol label:(NSString *)label action:(SEL)action {
    UIButton *button = action ? [UIButton buttonWithType:UIButtonTypeSystem] : [SGVideoMenuButton new];
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    button.accessibilityLabel = label;
    button.tintColor = UIColor.whiteColor;
    button.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    [_chrome addSubview:button];
    if (action) [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (UILabel *)label:(UIFont *)font {
    UILabel *label = [UILabel new];
    label.font = font;
    label.textColor = UIColor.whiteColor;
    [_chrome addSubview:label];
    return label;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    _canvas = [UIView new];
    _canvas.backgroundColor = UIColor.blackColor;
    [self.view addSubview:_canvas];
    _stage = [UIView new];
    [_canvas addSubview:_stage];
    for (UIGestureRecognizer *gesture in @[[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleChrome)],
                                           [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]]) {
        gesture.delegate = self;
        [_canvas addGestureRecognizer:gesture];
    }
    _error = [UILabel new];
    _error.text = videoError();
    _error.numberOfLines = 0;
    _error.textAlignment = NSTextAlignmentCenter;
    _error.textColor = UIColor.whiteColor;
    _error.hidden = YES;
    [_canvas addSubview:_error];
    _chrome = [UIView new];
    _chrome.backgroundColor = [UIColor colorWithWhite:0 alpha:0.32];
    [_canvas addSubview:_chrome];
    _close = [self button:@"xmark" label:SGL(@"settings.cover_viewer.close", @"Close") action:@selector(close)];
    _pip = [self button:@"pip.enter" label:SGL(@"settings.main.pip.title", @"Picture in Picture") action:@selector(togglePiP)];
    [_pip setImage:[UIImage systemImageNamed:@"pip.exit"] forState:UIControlStateSelected];
    _pip.hidden = YES;
    _previous = [self button:@"backward.fill" label:SGL(@"settings.gestures.action.previous", @"Previous track") action:@selector(previous)];
    _play = [self button:@"play.fill" label:nil action:@selector(togglePlay)];
    _next = [self button:@"forward.fill" label:SGL(@"settings.gestures.action.next", @"Next track") action:@selector(next)];
    _rotate = [self button:@"rotate.right" label:nil action:@selector(toggleRotation)];
    _resize = [self button:@"arrow.up.left.and.arrow.down.right" label:SGL(@"player.video.fill", @"Fill Screen") action:@selector(resize)];
    _more = (id)[self button:@"ellipsis" label:SGL(@"menu.more", @"More") action:NULL];
    _more.showsMenuAsPrimaryAction = YES;
    __weak typeof(self) weak = self;
    _more.menuChanged = ^(BOOL open) {
        typeof(self) owner = weak;
        if (!owner) return;
        owner->_menuOpen = open;
        [owner scheduleHide];
    };
    _track = [self label:[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]];
    _artist = [self label:[UIFont systemFontOfSize:13]];
    _artist.alpha = 0.8;
    UIFont *time = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    _elapsed = [self label:time];
    _duration = [self label:time];
    _duration.textAlignment = NSTextAlignmentRight;
    _progress = [UISlider new];
    _progress.tintColor = UIColor.whiteColor;
    _progress.accessibilityLabel = SGL(@"settings.player.landscape.progress", @"Playback progress");
    [_progress addTarget:self action:@selector(beginSeek) forControlEvents:UIControlEventTouchDown];
    [_progress addTarget:self action:@selector(previewSeek) forControlEvents:UIControlEventValueChanged];
    [_progress addTarget:self action:@selector(commitSeek) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [_progress addTarget:self action:@selector(cancelSeek) forControlEvents:UIControlEventTouchCancel];
    [_chrome addSubview:_progress];
    SGAddPlayerStateObserver(self);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accessibilityChanged:) name:UIAccessibilityVoiceOverStatusDidChangeNotification object:nil];
    _watchRotation = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone;
    if (_watchRotation) {
        [UIDevice.currentDevice beginGeneratingDeviceOrientationNotifications];
        _direction = _physicalDirection = UIDevice.currentDevice.orientation;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(rotate:) name:UIDeviceOrientationDidChangeNotification object:nil];
    }
}

- (void)dealloc {
    [_hide invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_watchRotation) [UIDevice.currentDevice endGeneratingDeviceOrientationNotifications];
}

- (void)rotate:(NSNotification *)note {
    [self orient:UIDevice.currentDevice.orientation];
}

- (void)orient:(UIDeviceOrientation)direction {
    if (direction != UIDeviceOrientationPortrait && !UIDeviceOrientationIsLandscape(direction)) return;
    _physicalDirection = direction;
    // Resume sensor control only once the phone catches up with the chosen orientation.
    if (_manualRotation && UIDeviceOrientationIsLandscape(direction) != UIDeviceOrientationIsLandscape(_direction)) return;
    _manualRotation = NO;
    _direction = direction;
    [self turnCanvas];
}

- (void)toggleRotation {
    if (_canvas.bounds.size.width > _canvas.bounds.size.height) _direction = UIDeviceOrientationPortrait;
    else _direction = UIDeviceOrientationIsLandscape(_physicalDirection) ? _physicalDirection : UIDeviceOrientationLandscapeLeft;
    _manualRotation = _direction != _physicalDirection;
    [self turnCanvas];
    [self scheduleHide];
}

- (void)turnCanvas {
    [UIView animateWithDuration:0.25 animations:^{
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
    }];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // Spotify's iPhone window can be locked to portrait. Rotate just this surface and its controls.
    if (_swipe) return;
    CGRect bounds = self.view.bounds;
    BOOL wide = bounds.size.width > bounds.size.height;
    BOOL landscape = _direction == UIDeviceOrientationUnknown ? wide : UIDeviceOrientationIsLandscape(_direction);
    BOOL sideways = wide != landscape;
    if (!_watchRotation && !sideways) _direction = UIDeviceOrientationUnknown;
    CGAffineTransform transform = sideways ? CGAffineTransformMakeRotation(_direction == UIDeviceOrientationLandscapeRight || wide ? -M_PI_2 : M_PI_2)
                                          : CGAffineTransformIdentity;
    _canvas.bounds = (CGRect){CGPointZero, CGRectApplyAffineTransform(bounds, transform).size};
    _canvas.center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    _canvas.transform = transform;
    _stage.frame = _chrome.frame = _canvas.bounds;
    CGRect safe = CGRectInset([_canvas convertRect:self.view.safeAreaLayoutGuide.layoutFrame fromView:self.view], 12, 8);
    const CGFloat side = 44, play = 64, gap = 10, stamp = 52;
    CGFloat x = CGRectGetMinX(safe), y = CGRectGetMinY(safe), right = CGRectGetMaxX(safe), bottom = CGRectGetMaxY(safe) - side;
    _error.frame = CGRectInset(safe, 0, side);
    _close.frame = CGRectMake(x, y, side, side);
    _more.frame = CGRectMake(right - side, y, side, side);
    _pip.frame = CGRectMake(CGRectGetMinX(_more.frame) - gap - side, y, side, side);
    _resize.frame = CGRectMake(right - side, bottom, side, side);
    _rotate.frame = CGRectMake(CGRectGetMinX(_resize.frame) - gap - side, bottom, side, side);
    [_rotate setImage:[UIImage systemImageNamed:landscape ? @"rotate.left" : @"rotate.right"] forState:UIControlStateNormal];
    _rotate.accessibilityLabel = landscape ? SGL(@"player.video.rotate_portrait", @"Rotate to portrait")
                                           : SGL(@"player.video.rotate_landscape", @"Rotate to landscape");
    _play.frame = CGRectMake(CGRectGetMidX(safe) - play / 2, CGRectGetMidY(safe) - play / 2, play, play);
    _previous.frame = CGRectMake(CGRectGetMinX(_play.frame) - 2 * gap - side, _play.center.y - side / 2, side, side);
    _next.frame = CGRectMake(CGRectGetMaxX(_play.frame) + 2 * gap, _play.center.y - side / 2, side, side);
    for (UIButton *button in @[_close, _more, _pip, _rotate, _resize, _previous, _play, _next]) button.layer.cornerRadius = button.bounds.size.height / 2;
    CGFloat textWidth = safe.size.width - (_pip.hidden ? 2 : 3) * (side + gap);
    _track.frame = CGRectMake(x + side + gap, y, textWidth, 24);
    _artist.frame = CGRectMake(x + side + gap, y + 24, textWidth, 18);
    _elapsed.frame = CGRectMake(x, bottom, stamp, side);
    _duration.frame = CGRectMake(CGRectGetMinX(_rotate.frame) - gap - stamp, bottom, stamp, side);
    _progress.frame = CGRectMake(x + stamp, bottom, CGRectGetMinX(_duration.frame) - x - stamp, side);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    SGCustomVideo *videos = SGCustomVideos();
    videos.viewer = self;
    _visible = YES;
    [self playerStateDidChange:SGPlayerState()];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_hide invalidate];
    if (!self.isBeingDismissed) {
        _visible = NO;
        [SGCustomVideos() refresh];
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    SGCustomVideo *videos = SGCustomVideos();
    if (videos.viewer == self && (!self.presentedViewController || self.isBeingDismissed)) {
        _visible = NO;
        videos.viewer = nil;
        [videos refresh];
        [NSNotificationCenter.defaultCenter postNotificationName:SGCustomVideoClosedNotification object:nil];
    }
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!_visible || self.isBeingDismissed) return;
    SGCustomVideo *videos = SGCustomVideos();
    NSString *key = currentKey();
    if (![videos attached:key]) {
        // There is no frame to animate out once playback has detached the old track.
        [self.presentingViewController dismissViewControllerAnimated:NO completion:nil];
        return;
    }
    if (![_key isEqual:key]) {
        if (_menuOpen) [_more.contextMenuInteraction dismissMenu];
        [_progress cancelTrackingWithEvent:nil];
        _scrubbing = NO;
        _restartPendingUntil = 0;
        _key = key;
    }
    _track.text = state.track.trackTitle;
    _artist.text = state.track.artistName;
    __weak UIButton *anchor = _more;
    if (!_more.menu) {
        _more.menu = [UIMenu menuWithChildren:@[[UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
            completion([videos menuFrom:anchor sheet:nil].children ?: @[]);
        }]]];
    }
    [_play setImage:[UIImage systemImageNamed:state.isPaused ? @"play.fill" : @"pause.fill"] forState:UIControlStateNormal];
    _play.accessibilityLabel = state.isPaused ? SGL(@"settings.player.landscape.play", @"Play") : SGL(@"settings.player.landscape.pause", @"Pause");
    [videos refresh];
    [self setChromeHidden:NO];
}

- (void)failed:(BOOL)failed {
    _error.hidden = !failed;
    _previous.hidden = _play.hidden = _next.hidden = failed;
    if (failed) [self setChromeHidden:NO];
}

- (void)progress:(double)position duration:(double)duration playing:(BOOL)playing {
    if (position <= restartThresholdSeconds) _restartPendingUntil = 0;
    if (_playing != playing) {
        _playing = playing;
        [self scheduleHide];
    }
    if (_scrubbing) return;
    _progress.enabled = isfinite(duration) && duration > 0;
    _progress.maximumValue = _progress.enabled ? duration : 0;
    _progress.value = isfinite(position) ? position : 0;
    _elapsed.text = videoTime(_progress.value);
    _progress.accessibilityValue = _elapsed.text;
    _duration.text = videoTime(_progress.maximumValue);
}

- (void)beginSeek {
    _scrubbing = YES;
    [self scheduleHide];
}

- (void)previewSeek {
    _elapsed.text = videoTime(_progress.value);
    _progress.accessibilityValue = _elapsed.text;
    if (!_scrubbing) {
        _restartPendingUntil = 0;
        [(id<SPTPlayer>)SGPlayerInstance() seekTo:_progress.value];
    }
}

- (void)commitSeek {
    if (!_scrubbing) return;
    _scrubbing = NO;
    [self previewSeek];
    [self scheduleHide];
}

- (void)cancelSeek {
    _scrubbing = NO;
    [SGCustomVideos() refresh];
    [self scheduleHide];
}

- (void)previous {
    if (_scrubbing) return;
    [self scheduleHide];
    id<SPTPlayer> player = SGPlayerInstance();
    SPTPlayerState *state = SGPlayerState();
    if (!state) return;
    double position = state.isPlaying && !state.isPaused ? state.position : state.positionAsOfTimestamp;
    CFTimeInterval now = CACurrentMediaTime();
    if (position > restartThresholdSeconds && now >= _restartPendingUntil) {
        if (![player respondsToSelector:@selector(seekTo:)]) return;
        // A second tap can arrive before Spotify reports the seek.
        _restartPendingUntil = now + restartThresholdSeconds;
        [player seekTo:0];
    } else if ([player respondsToSelector:@selector(skipToPreviousTrackWithOptions:)]) {
        [player skipToPreviousTrackWithOptions:nil];
    }
}

- (void)next {
    if (_scrubbing) return;
    [self scheduleHide];
    id<SPTPlayer> player = SGPlayerInstance();
    if ([player respondsToSelector:@selector(skipToNextTrackWithOptions:)]) [player skipToNextTrackWithOptions:nil];
}

- (void)togglePlay {
    [self scheduleHide];
    id<SPTPlayer> player = SGPlayerInstance();
    if (SGPlayerState().isPaused) [player resume:nil];
    else [player pause:nil];
}

- (void)showPiP:(BOOL)show enabled:(BOOL)enabled active:(BOOL)active {
    if (_pip.hidden == show) [self.view setNeedsLayout];
    _pip.hidden = !show;
    _pip.enabled = enabled;
    if (_pip.selected == active) return;
    _pip.selected = active;
    _pip.accessibilityLabel = active ? SGL(@"settings.lyrics.pip.close", @"Close Picture in Picture")
                                     : SGL(@"settings.main.pip.title", @"Picture in Picture");
}

- (void)togglePiP {
    [self scheduleHide];
    [SGCustomVideos() togglePiP];
}

- (void)toggleChrome {
    [self setChromeHidden:!_chrome.hidden];
}

- (void)accessibilityChanged:(NSNotification *)note {
    [self setChromeHidden:NO];
}

- (void)setChromeHidden:(BOOL)hidden {
    _chrome.hidden = hidden && !UIAccessibilityIsVoiceOverRunning();
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    [self scheduleHide];
}

- (void)scheduleHide {
    [_hide invalidate];
    _hide = nil;
    if (!_visible || !_playing || _scrubbing || _menuOpen || _swipe || _chrome.hidden || !_error.hidden || UIAccessibilityIsVoiceOverRunning()) return;
    __weak typeof(self) weak = self;
    _hide = [NSTimer scheduledTimerWithTimeInterval:3 repeats:NO block:^(NSTimer *timer) { [weak setChromeHidden:YES]; }];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    for (UIView *view = touch.view; view; view = view.superview) if ([view isKindOfClass:UIControl.class]) return NO;
    return YES;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (![gesture isKindOfClass:UIPanGestureRecognizer.class]) return YES;
    CGPoint speed = [(UIPanGestureRecognizer *)gesture velocityInView:_canvas];
    return speed.y > fabs(speed.x);
}

- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)dismissed {
    return _swipe ? self : nil;
}

- (id<UIViewControllerInteractiveTransitioning>)interactionControllerForDismissal:(id<UIViewControllerAnimatedTransitioning>)animator {
    return _swipe;
}

- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context { return 0.22; }

- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    UIView *player = [context viewForKey:UITransitionContextToViewKey];
    player.frame = [context finalFrameForViewController:[context viewControllerForKey:UITransitionContextToViewControllerKey]];
    [context.containerView insertSubview:player belowSubview:self.view];
    CGPoint delta = CGPointApplyAffineTransform(CGPointMake(0, _canvas.bounds.size.height), _canvas.transform);
    [UIView animateWithDuration:[self transitionDuration:context] animations:^{
        self.view.transform = CGAffineTransformMakeTranslation(delta.x, delta.y);
    } completion:^(BOOL completed) {
        BOOL cancelled = context.transitionWasCancelled;
        self->_swipe = nil;
        if (cancelled) {
            self.view.transform = CGAffineTransformIdentity;
            [player removeFromSuperview];
        }
        [context completeTransition:!cancelled];
        if (cancelled) {
            [self.view setNeedsLayout];
            [self scheduleHide];
        }
    }];
}

- (void)pan:(UIPanGestureRecognizer *)gesture {
    CGFloat fraction = [gesture translationInView:_canvas].y / _canvas.bounds.size.height;
    if (gesture.state == UIGestureRecognizerStateBegan) {
        _swipe = [UIPercentDrivenInteractiveTransition new];
        [self close];
    } else if (gesture.state == UIGestureRecognizerStateChanged) {
        [_swipe updateInteractiveTransition:MIN(1, MAX(0, fraction))];
    } else if (gesture.state == UIGestureRecognizerStateEnded &&
               (fraction > 0.25 || [gesture velocityInView:_canvas].y > 900)) {
        [_swipe finishInteractiveTransition];
    } else [_swipe cancelInteractiveTransition];
}

- (void)resize {
    [self scheduleHide];
    _fill = !_fill;
    [_resize setImage:[UIImage systemImageNamed:_fill ? @"arrow.down.right.and.arrow.up.left" : @"arrow.up.left.and.arrow.down.right"]
             forState:UIControlStateNormal];
    _resize.accessibilityLabel = _fill ? SGL(@"player.video.fit", @"Fit to Screen") : SGL(@"player.video.fill", @"Fill Screen");
    [SGCustomVideos() refresh];
}

- (void)close {
    [self.presentingViewController dismissViewControllerAnimated:YES completion:nil];
}
@end
