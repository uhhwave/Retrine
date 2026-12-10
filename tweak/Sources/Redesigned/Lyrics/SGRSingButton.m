#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Sing/Sing.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "SGRSingButton.h"

static const CGFloat kGlyph = 17, kRingWidth = 2.5, kRingInset = 1.5;
// The slider's capsule over the button, and the gap between them: wider than the 16pt merging distance, so the
// two glass shapes stay apart rather than sampling each other.
static const CGFloat kPanelHeight = 168, kPanelGap = 24, kLevelWidth = 120, kLevelHeight = 20;
// The capsule opens from just under full size at the mic, the way a popover grows out of what opened it.
static const CGFloat kPanelEnterScale = 0.95;
static const NSTimeInterval kPanelStays = 2.5;
static const float kLevelStep = 0.05f;
// As sung (1) holds the thumb this close either side, 4% of the slider's travel: a detent caught with a tick, as the
// Sing page's tall slider ticks there.
static const float kAsSungCatch = 0.08f;
static const CGFloat kMarkWidth = 14;
static char kButtonGlassKey, kPanelGlassKey;

static BOOL sg_singInactive;
static NSHashTable<SGRSingButton *> *sg_singButtons;
static NSHashTable *sg_singBackgroundedScenes;

static id singWindowScene(UIWindow *window) {
    return [window respondsToSelector:@selector(windowScene)] ? window.windowScene : nil;
}

static BOOL singViewIsActive(UIView *view) {
    UIApplication *app = UIApplication.sharedApplication;
    if (sg_singInactive || (app && app.applicationState != UIApplicationStateActive)) return NO;
    id scene = singWindowScene(view.window);
    if (!scene) return YES;
    if ([sg_singBackgroundedScenes containsObject:scene]) return NO;
    return !([scene respondsToSelector:@selector(activationState)] &&
             [(UIWindowScene *)scene activationState] == UISceneActivationStateBackground);
}

@implementation SGRSingButton {
    UIButton *_button;   // holds no glass, so its alpha is free to fade
    CAShapeLayer *_ring;
    BOOL _ringShown;
    BOOL _turning;
    BOOL _paused;
    NSString *_glyph;
    UIView *_panel;
    UISlider *_slider;
    UIView *_mark;       // across the track at As sung
    UISelectionFeedbackGenerator *_feedback;
    BOOL _caught;        // the thumb is held at As sung
    UILabel *_level;
    NSTimer *_hide;
    BOOL _panelShown;
}

static void ensureSingActivityObserver(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_singBackgroundedScenes = [NSHashTable weakObjectsHashTable];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification, UIApplicationDidBecomeActiveNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                BOOL active = [note.name isEqualToString:UIApplicationDidBecomeActiveNotification];
                dispatch_block_t apply = ^{
                    sg_singInactive = !active;
                    for (SGRSingButton *button in [sg_singButtons allObjects]) {
                        if (active) [button resumeActivity];
                        else [button pauseActivity];
                    }
                };
                if (NSThread.isMainThread) apply();
                else dispatch_async(dispatch_get_main_queue(), apply);
            }];
        }
        for (NSString *name in @[UISceneDidEnterBackgroundNotification, UISceneWillEnterForegroundNotification, UISceneDidActivateNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                id scene = note.object;
                if (!scene) return;
                BOOL backgrounded = [note.name isEqualToString:UISceneDidEnterBackgroundNotification];
                dispatch_block_t apply = ^{
                    if (backgrounded) [sg_singBackgroundedScenes addObject:scene];
                    else [sg_singBackgroundedScenes removeObject:scene];
                    for (SGRSingButton *button in [sg_singButtons allObjects]) {
                        if (singWindowScene(button.window) != scene) continue;
                        if (backgrounded) [button pauseActivity];
                        else [button resumeActivity];
                    }
                };
                if (NSThread.isMainThread) apply();
                else dispatch_async(dispatch_get_main_queue(), apply);
            }];
        }
    });
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    ensureSingActivityObserver();
    if (!sg_singButtons) sg_singButtons = [NSHashTable weakObjectsHashTable];
    [sg_singButtons addObject:self];
    // The Kit's glass behind a plain button (layoutSubviews), the same material as the pronunciation and
    // translation button across from it, so the glass can be faded by its effect when the controls go.
    UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
    config.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:kGlyph weight:UIImageSymbolWeightSemibold];
    _button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    _button.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _button.tintColor = UIColor.whiteColor;
    _button.isAccessibilityElement = NO;
    [_button addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    [_button addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]];
    [self addSubview:_button];

    // VoiceOver has the mic itself as one adjustable button: the slider shows only for a held finger and
    // goes again on a timer, which a swipe up or down never holds open.
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = SGL(@"settings.karaoke.title", @"Karaoke");
    self.accessibilityHint = SGL(@"settings.sing.button.hint", @"Turns the vocals down");
    self.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitAdjustable;

    _ring = [CAShapeLayer layer];
    _ring.fillColor = UIColor.clearColor.CGColor;
    _ring.strokeColor = UIColor.whiteColor.CGColor;
    _ring.lineWidth = kRingWidth;
    _ring.lineCap = kCALineCapRound;
    _ring.opacity = 0;
    [self.layer addSublayer:_ring];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:SGSingChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    [self refresh];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_hide invalidate];
}

- (void)updateButtonGlass {
    UIView *shape = SGRGlassInside(self, &kButtonGlassKey, MIN(self.bounds.size.width, self.bounds.size.height));
    SGRGlassBacks(shape, _button);
    SGRShowGlass(shape, !_tucked);
}

- (void)refreshGlass {
    if (_tucked) return;
    SGRRefreshGlass(objc_getAssociatedObject(self, &kButtonGlassKey));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    _button.frame = bounds;
    [self updateButtonGlass];
    _ring.frame = bounds;
    // Starting at the top and running clockwise, as a download ring does.
    CGFloat radius = MIN(bounds.size.width, bounds.size.height) / 2 - kRingInset - kRingWidth / 2;
    _ring.path = [UIBezierPath bezierPathWithArcCenter:CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds)) radius:radius
                                            startAngle:-M_PI_2 endAngle:3 * M_PI_2 clockwise:YES].CGPath;
    if (_panel) SGRShowGlass([self placePanel], _panelShown);
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) [_ring removeAnimationForKey:@"turn"];
    else if (singViewIsActive(self)) [self refreshAnimated:NO];
    else [self pauseActivity];
}

- (void)pauseActivity {
    _paused = YES;
    [_ring removeAnimationForKey:@"turn"];
    if (_hide || _panelShown) [self panelGone];
}

- (void)resumeActivity {
    if (!singViewIsActive(self)) return;
    [self refreshAnimated:NO];
}

- (void)installTurn {
    if ([_ring animationForKey:@"turn"]) return;
    CABasicAnimation *turn = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    turn.fromValue = @0;
    turn.toValue = @(2 * M_PI);
    turn.duration = 1;
    turn.repeatCount = HUGE_VALF;
    turn.removedOnCompletion = NO;
    [_ring addAnimation:turn forKey:@"turn"];
}

// Goes with the host's controls, in the host's animation: the glass dematerializes, the glyph and the ring
// fade, and an open slider goes with them.
- (void)setTucked:(BOOL)tucked {
    _tucked = tucked;
    [self updateButtonGlass];
    _button.alpha = tucked ? 0 : 1;
    if (!tucked && _turning && _ringShown && self.window && singViewIsActive(self)) [self installTurn];
    [self showRingAnimated:singViewIsActive(self)];
    self.userInteractionEnabled = !tucked;
    if (tucked && _panelShown) [self panelGone];
}

#pragma mark - what Sing is doing

- (void)refresh {
    [self refreshAnimated:!_paused];
}

- (void)refreshAnimated:(BOOL)animated {
    if (!singViewIsActive(self)) {
        [self pauseActivity];
        return;
    }
    BOOL animate = animated && !_paused && self.window != nil;
    _paused = NO;
    SGSingState state = SGSingCurrentState();
    NSString *glyph = @"mic.fill";
    UIColor *tint = UIColor.whiteColor;
    CGFloat alpha = 1;
    double progress = -1;   // a ring at a fraction; 2 for a turning one, -1 for none
    switch (state) {
        case SGSingStateUnavailable: glyph = @"mic.slash"; alpha = 0.5; break;
        case SGSingStateNoModel: glyph = @"mic"; alpha = 0.7; break;
        case SGSingStateDownloading:
            // Offline, the ring stays where the download stopped and the glyph says why, dimmed like the other
            // states that wait.
            if (SGSingModelWaitingForNetwork()) {
                glyph = @"wifi.slash";
                alpha = 0.7;
            } else {
                glyph = @"arrow.down";
            }
            progress = SGSingModelProgress();
            break;
        case SGSingStateOff: glyph = @"mic"; break;
        case SGSingStatePreparing:
        case SGSingStateBuffering: progress = 2; break;
        case SGSingStateWaiting: alpha = 0.7; break;
        case SGSingStateSinging: tint = SGRAccentColor() ?: UIColor.systemGreenColor; break;
        case SGSingStateBehind: glyph = @"tortoise.fill"; break;
        case SGSingStateHot: glyph = @"thermometer.high"; tint = UIColor.systemOrangeColor; break;
        case SGSingStateFailed: glyph = @"exclamationmark.triangle.fill"; tint = UIColor.systemYellowColor; break;
    }
    // One glyph replaces the other in place, as the Kit's download glyph does (none under Reduce Motion),
    // and the color crossfades. Set only on a change: the download's progress refreshes many times a second.
    if (![glyph isEqualToString:_glyph]) {
        _glyph = glyph;
        UIButtonConfiguration *config = _button.configuration;
        if (@available(iOS 26.0, *)) {
            config.symbolContentTransition = SGRReduceMotion() || !animate ? nil
                : [UISymbolContentTransition transitionWithContentTransition:[NSSymbolReplaceContentTransition replaceDownUpTransition]];
        }
        config.image = [UIImage systemImageNamed:glyph];
        _button.configuration = config;
    }
    UIColor *color = [tint colorWithAlphaComponent:alpha];
    if (![color isEqual:_button.tintColor]) {
        if (animate) SGRAnimate(SGRMotionFade, ^{ self->_button.tintColor = color; }, nil);
        else _button.tintColor = color;
    }

    // A turning ring under Reduce Motion is a quarter of one standing still: repetitive motion is what it asks
    // to be left out.
    _ringShown = progress >= 0;
    BOOL turns = progress > 1 && !SGRReduceMotion();
    _turning = turns;
    if (progress > 1) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _ring.strokeEnd = 0.25;
        [CATransaction commit];
    } else if (progress >= 0) {
        [CATransaction begin];
        if (!animate) [CATransaction setDisableActions:YES];
        _ring.strokeEnd = progress;
        [CATransaction commit];
    }
    if (turns && !_tucked && self.window) {
        [self installTurn];
    } else if (!animate || (!turns && progress >= 0) || _tucked || !self.window) {
        [_ring removeAnimationForKey:@"turn"];
    }
    [self showRingAnimated:animate];
}

// The ring fades rather than popping in and out; a turning one keeps turning until it is gone.
- (void)showRingAnimated:(BOOL)animated {
    float opacity = _ringShown && !_tucked ? 1 : 0;
    if (_ring.opacity == opacity) {
        if (opacity == 0) [_ring removeAnimationForKey:@"turn"];
        return;
    }
    [CATransaction begin];
    if (!animated || !singViewIsActive(self)) {
        [CATransaction setDisableActions:YES];
        [_ring removeAnimationForKey:@"opacity"];
    } else {
        [CATransaction setAnimationDuration:SGRCrossfade];
    }
    [CATransaction setCompletionBlock:^{
        if (self->_ring.opacity == 0) [self->_ring removeAnimationForKey:@"turn"];
    }];
    _ring.opacity = opacity;
    [CATransaction commit];
}

#pragma mark - VoiceOver

- (NSString *)accessibilityValue {
    return [NSString stringWithFormat:@"%@. Vocals level: %@", SGSingStatusText(), SGSingLevelText(SGSingLevel())];
}

- (BOOL)accessibilityActivate {
    [self tapped];
    return YES;
}

// Two of the slider's steps at a time, so the whole range is twenty swipes.
- (void)accessibilityIncrement {
    [self stepLevel:1];
}

- (void)accessibilityDecrement {
    [self stepLevel:-1];
}

- (void)stepLevel:(int)direction {
    SGSetSingLevel(roundf((SGSingLevel() + direction * 2 * kLevelStep) / kLevelStep) * kLevelStep);
    if (_panel) {
        _slider.value = SGSingLevel();
        [self showLevel];
    }
}

#pragma mark - the tap

static void tell(NSString *message, NSString *action, void (^then)(void)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.karaoke.title", @"Karaoke") message:message preferredStyle:UIAlertControllerStyleAlert];
    SGPresentDark(alert);
    if (action) [alert addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { then(); }]];
    [alert addAction:[UIAlertAction actionWithTitle:action ? SGL(@"common.cancel", @"Cancel") : SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

- (void)tapped {
    switch (SGSingCurrentState()) {
        case SGSingStateUnavailable:
            tell(SGSingMissing(), nil, nil);
            return;
        case SGSingStateNoModel:
            tell([NSString stringWithFormat:SGL(@"settings.sing.button.nomodel_format", @"Karaoke turns the vocals down with a voice model that runs on this iPhone. Download it now (%@)? It is best over Wi-Fi.%@"),
                  SGSingModelSizeText(), SGSingModelError() ? [NSString stringWithFormat:SGL(@"settings.sing.button.lasterror_format", @"\n\nThe last try failed: %@"), SGSingModelError()] : @""],
                 SGL(@"settings.karaoke.model.action.download", @"Download"), ^{
                     SGSingDownloadModel();
                     // Downloaded for the mic, so the mic is on once it is in.
                     SGSetSingOn(YES);
                 });
            return;
        case SGSingStateDownloading:
            tell(SGSingStatusDetail(), SGL(@"settings.sing.button.stop_download", @"Stop the download"), ^{ SGSingCancelModelDownload(); });
            return;
        case SGSingStateFailed:
            tell(SGSingStatusDetail(), SGL(@"settings.sing.button.turn_off", @"Turn Karaoke off"), ^{ SGSetSingOn(NO); });
            return;
        default:
            SGSetSingOn(!SGSingOn());
    }
}

#pragma mark - the slider

- (void)held:(UILongPressGestureRecognizer *)hold {
    if (hold.state != UIGestureRecognizerStateBegan) return;
    [self showPanel];
}

- (void)showPanel {
    if (!_panel) {
        _panel = [UIView new];
        _panel.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        _panel.layer.anchorPoint = CGPointMake(0.5, 1);   // its bottom edge, over the mic
        _slider = [UISlider new];
        _slider.minimumValue = 0;
        _slider.maximumValue = 2;
        _slider.transform = CGAffineTransformMakeRotation(-M_PI_2);
        // Turned upright it has no reading direction: right to left it would start at the top.
        _slider.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
        _slider.accessibilityLabel = SGL(@"settings.karaoke.card.vocals.a11y", @"Vocals");
        [_slider addTarget:self action:@selector(slid) forControlEvents:UIControlEventValueChanged];
        [_slider addTarget:self action:@selector(holdPanel) forControlEvents:UIControlEventTouchDown];
        [_slider addTarget:self action:@selector(letPanelGo) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [_panel addSubview:_slider];
        _mark = [UIView new];
        _mark.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35];
        _mark.userInteractionEnabled = NO;
        [_panel insertSubview:_mark belowSubview:_slider];
        _feedback = [UISelectionFeedbackGenerator new];
        _level = [UILabel new];
        _level.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        _level.textColor = [UIColor colorWithWhite:1 alpha:0.8];
        _level.textAlignment = NSTextAlignmentRight;
        _level.isAccessibilityElement = NO;
        [self addSubview:_panel];
        [self addSubview:_level];
        _slider.alpha = _mark.alpha = _level.alpha = 0;
        SGRShowGlass([self placePanel], NO);
        if (!SGRReduceMotion()) _panel.transform = CGAffineTransformMakeScale(kPanelEnterScale, kPanelEnterScale);
    }
    _slider.minimumTrackTintColor = SGRAccentColor() ?: UIColor.systemGreenColor;
    _slider.value = SGSingLevel();
    [self showLevel];
    UIView *glass = [self placePanel];
    _panelShown = YES;
    // The fade answers the hold at once; the growth is motion, which Reduce Motion leaves out.
    SGRAnimate(SGRMotionRespond, ^{
        SGRShowGlass(glass, YES);
        self->_slider.alpha = self->_mark.alpha = self->_level.alpha = 1;
    }, nil);
    SGRAnimateLayout(self, ^{ self->_panel.transform = CGAffineTransformIdentity; }, nil);
    [self letPanelGo];
}

// Bounds and a center rather than a frame, since the capsule can be under its entering scale.
- (UIView *)placePanel {
    CGFloat width = self.bounds.size.width, top = -kPanelGap - kPanelHeight;
    _panel.bounds = CGRectMake(0, 0, width, kPanelHeight);
    _panel.center = CGPointMake(width / 2, -kPanelGap);
    UIView *glass = SGRGlassCapsuleInside(_panel, &kPanelGlassKey, _panel.bounds.size, NO);
    _slider.bounds = CGRectMake(0, 0, kPanelHeight - 24, 31);
    _slider.center = CGPointMake(width / 2, kPanelHeight / 2);
    // The slider is centered, so As sung, the middle of its range, is the capsule's middle.
    _mark.frame = CGRectMake((width - kMarkWidth) / 2, kPanelHeight / 2 - 0.5, kMarkWidth, 1);
    _level.frame = CGRectMake(width - kLevelWidth, top - kLevelHeight - 4, kLevelWidth, kLevelHeight);
    return glass;
}

- (void)showLevel {
    _level.text = SGSingLevelText(_slider.value);
    _slider.accessibilityValue = _level.text;
}

// Near As sung the thumb holds there, with a tick as it catches; the finger drags it on out of the band.
- (void)slid {
    BOOL caught = fabsf(_slider.value - 1) <= kAsSungCatch;
    if (caught) _slider.value = 1;
    if (caught && !_caught) [_feedback selectionChanged];
    _caught = caught;
    SGSetSingLevel(roundf(_slider.value / kLevelStep) * kLevelStep);
    [self showLevel];
}

- (void)holdPanel {
    [_hide invalidate];
    _hide = nil;
    _caught = fabsf(_slider.value - 1) <= kAsSungCatch;
    [_feedback prepare];
}

- (void)letPanelGo {
    [_hide invalidate];
    _hide = nil;
    if (!_panelShown || !singViewIsActive(self)) return;
    __weak SGRSingButton *weakSelf = self;
    _hide = [NSTimer scheduledTimerWithTimeInterval:kPanelStays repeats:NO block:^(NSTimer *timer) { [weakSelf hidePanel]; }];
}

// Out faster than it came, and without shrinking: nothing is watched on its way out.
- (void)hidePanel {
    if (!_panelShown) return;
    SGRAnimate(SGRMotionRespond, ^{ [self panelGone]; }, ^(BOOL finished) {
        if (!self->_panelShown && !SGRReduceMotion()) self->_panel.transform = CGAffineTransformMakeScale(kPanelEnterScale, kPanelEnterScale);
    });
}

// The capsule's glass and the slider gone, in whatever animation the caller has open.
- (void)panelGone {
    _panelShown = NO;
    [_hide invalidate];
    _hide = nil;
    SGRShowGlass(SGRGlassCapsuleInside(_panel, &kPanelGlassKey, _panel.bounds.size, NO), NO);
    _slider.alpha = _mark.alpha = _level.alpha = 0;
}

// The slider sits outside the button's bounds, above it, and takes touches while it shows.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (_panelShown && CGRectContainsPoint(_panel.frame, point)) return YES;
    return [super pointInside:point withEvent:event];
}

@end
