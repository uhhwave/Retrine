#import "CustomVideo.h"
#import "CustomVideoPlayback.h"
#import "Core/SGLocalize.h"
#import "Core/SGGlass.h"
#import "Core/SGTopController.h"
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
- (void)progress:(double)position duration:(double)duration playing:(BOOL)playing;
@end

@interface SGCustomVideo ()
@property (nonatomic, weak) SGCustomVideoPlayerController *viewer;
- (BOOL)attached:(NSString *)key;
@end

@implementation SGCustomVideo {
    SGCustomVideoStore *_store;
    SGCustomVideoPlayback *_playback;
    SGCustomVideoSurface *_surface;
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
    __weak typeof(self) weak = self;
    _playback.visible = ^BOOL(NSString *key) { return [weak target:key] != nil; };
    _playback.display = ^(AVPlayer *player, BOOL failed) {
        [weak display:player failed:failed];
    };
    _playback.progress = ^(double position, double duration, BOOL playing) {
        [weak.viewer progress:position duration:duration playing:playing];
    };
    return self;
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

- (void)place {
    UIView *target = _surface ? [self target:currentKey()] : nil;
    if (target) {
        if (_surface.superview != target) [target addSubview:_surface];
        _surface.frame = target.bounds;
        ((AVPlayerLayer *)_surface.layer).videoGravity = _viewer.fill ? AVLayerVideoGravityResizeAspectFill : AVLayerVideoGravityResizeAspect;
    }
}

- (void)display:(AVPlayer *)player failed:(BOOL)failed {
    [_viewer failed:failed];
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
        ((AVPlayerLayer *)_surface.layer).player = player;
    }
    [self place];
    if (_motionChanged) _motionChanged(_surface);
}

- (void)refresh {
    _playback.fullscreen = _viewer.visible;
    [_playback refresh];
    [self place];
}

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
                    SGCustomVideoPlayerController *viewer = [SGCustomVideoPlayerController new];
                    viewer.key = key;
                    viewer.modalPresentationStyle = UIModalPresentationFullScreen;
                    viewer.transitioningDelegate = viewer;
                    SGPresentDark(viewer);
                    [host presentViewController:viewer animated:YES completion:nil];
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

@implementation SGCustomVideoPlayerController {
    UIView *_canvas, *_chrome;
    UIButton *_play, *_resize, *_close;
    SGVideoMenuButton *_more;
    UILabel *_error, *_track, *_artist, *_elapsed, *_duration;
    UISlider *_progress;
    NSTimer *_hide;
    UIDeviceOrientation _direction;
    BOOL _watchRotation, _scrubbing, _playing, _menuOpen;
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
    _play = [self button:@"play.fill" label:nil action:@selector(togglePlay)];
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
        _direction = UIDevice.currentDevice.orientation;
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
    _direction = direction;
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
    BOOL sideways = bounds.size.height > bounds.size.width && UIDeviceOrientationIsLandscape(_direction);
    CGAffineTransform transform = sideways ? CGAffineTransformMakeRotation(_direction == UIDeviceOrientationLandscapeLeft ? M_PI_2 : -M_PI_2)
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
    _resize.frame = CGRectMake(right - side, bottom, side, side);
    _play.frame = CGRectMake(CGRectGetMidX(safe) - play / 2, CGRectGetMidY(safe) - play / 2, play, play);
    _play.hidden = !_error.hidden;
    for (UIButton *button in @[_close, _more, _resize, _play]) button.layer.cornerRadius = button.bounds.size.height / 2;
    CGFloat textWidth = safe.size.width - 2 * (side + gap);
    _track.frame = CGRectMake(x + side + gap, y, textWidth, 24);
    _artist.frame = CGRectMake(x + side + gap, y + 24, textWidth, 18);
    _elapsed.frame = CGRectMake(x, bottom, stamp, side);
    _duration.frame = CGRectMake(right - side - gap - stamp, bottom, stamp, side);
    _progress.frame = CGRectMake(x + stamp, bottom, safe.size.width - 2 * stamp - side - gap, side);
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
    _play.hidden = failed;
    if (failed) [self setChromeHidden:NO];
}

- (void)progress:(double)position duration:(double)duration playing:(BOOL)playing {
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
    if (!_scrubbing) [(id<SPTPlayer>)SGPlayerInstance() seekTo:_progress.value];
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

- (void)togglePlay {
    id<SPTPlayer> player = SGPlayerInstance();
    if (SGPlayerState().isPaused) [player resume:nil];
    else [player pause:nil];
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
