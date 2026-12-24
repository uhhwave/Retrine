// Reading Spotify's add-to button and drawing the download glyph.
#import "Core/SGCore.h"
#import "SGRDownload.h"
#import "SGRRestyle.h"
#import "SGRTokens.h"

BOOL SGRReadAddTo(UIView *source, BOOL *added) {
    UIView *button = SGRFindByIdentifier(source, @"Components.UI.AddToButton*", NULL);
    if (!button) return NO;
    // A Swift enum without payloads, one byte: notAdded, added.
    const uint8_t *status = SGControlPropertyBytes(SGControlOwner(button, @"AddToButton"), "currentStatus", 1);
    int raw = status ? *status : -1;
    static int logged = -2;
    if (raw != logged) {
        logged = raw;
        SGLog(@"redesign kit: add-to state %d, label \"%@\"", raw, button.accessibilityLabel);
    }
    if (!status || *status > 1) return NO;
    if (added) *added = *status == 1;
    return YES;
}

#pragma mark - the glyph

// The ring inside the 24pt canvas, the width of the circle of a filled SF symbol at kSymbolSize.
static const CGFloat kCanvas = 24, kRingRadius = 9.75, kRingWidth = 2, kStopSide = 7, kSymbolSize = 17;
// How long the ring takes to catch up with a new reading: the time between two reads, so it never stops.
static const NSTimeInterval kProgressEase = 0.5;
// The ring closing before the downloaded glyph takes its place.
static const NSTimeInterval kRingCloses = 0.22;

static BOOL isRing(SGRDownloadState state) {
    return state == SGRDownloadWaiting || state == SGRDownloadDownloading;
}

static UIImage *symbolFor(SGRDownloadState state) {
    NSString *name = state == SGRDownloadDownloaded ? @"arrow.down.circle.fill"
                   : state == SGRDownloadError ? @"exclamationmark.circle" : @"arrow.down";
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:kSymbolSize
                                                                                         weight:UIImageSymbolWeightSemibold];
    return [[UIImage systemImageNamed:name withConfiguration:config] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

// Downloaded is the one state that is "on", so it takes the accent color, as shuffle does while it is on.
static UIColor *tintFor(SGRDownloadState state) {
    return state == SGRDownloadDownloaded ? SGRAccent() : SGRPrimary();
}

@class SGRDownloadGlyph;
static BOOL sg_downloadInactive;
static NSHashTable<SGRDownloadGlyph *> *sg_downloadGlyphs;
static NSHashTable *sg_downloadBackgroundedScenes;

static id downloadWindowScene(UIWindow *window) {
    return [window respondsToSelector:@selector(windowScene)] ? window.windowScene : nil;
}

static BOOL downloadViewIsActive(UIView *view) {
    UIApplication *app = UIApplication.sharedApplication;
    if (sg_downloadInactive || (app && app.applicationState != UIApplicationStateActive)) return NO;
    id scene = downloadWindowScene(view.window);
    if (!scene) return YES;
    if ([sg_downloadBackgroundedScenes containsObject:scene]) return NO;
    return !([scene respondsToSelector:@selector(activationState)] &&
             [(UIWindowScene *)scene activationState] == UISceneActivationStateBackground);
}

@implementation SGRDownloadGlyph {
    UIImageView *_symbol;
    UIView *_ring;
    CAShapeLayer *_track, *_arc, *_stop;
    CGFloat _progress;
    BOOL _pendingSwap;
    BOOL _paused;
    BOOL _snapNextShow;
    // Bumped on every change of state, so a swap still waiting for the ring to close knows it is stale.
    NSUInteger _generation;
}

static void ensureDownloadActivityObserver(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_downloadBackgroundedScenes = [NSHashTable weakObjectsHashTable];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification, UIApplicationDidBecomeActiveNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                BOOL active = [note.name isEqualToString:UIApplicationDidBecomeActiveNotification];
                dispatch_block_t apply = ^{
                    sg_downloadInactive = !active;
                    for (SGRDownloadGlyph *glyph in [sg_downloadGlyphs allObjects]) {
                        if (active) [glyph sgr_resumeActivity];
                        else [glyph sgr_pauseActivity];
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
                    if (backgrounded) [sg_downloadBackgroundedScenes addObject:scene];
                    else [sg_downloadBackgroundedScenes removeObject:scene];
                    for (SGRDownloadGlyph *glyph in [sg_downloadGlyphs allObjects]) {
                        if (downloadWindowScene(glyph.window) != scene) continue;
                        if (backgrounded) [glyph sgr_pauseActivity];
                        else [glyph sgr_resumeActivity];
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
    ensureDownloadActivityObserver();
    if (!sg_downloadGlyphs) sg_downloadGlyphs = [NSHashTable weakObjectsHashTable];
    [sg_downloadGlyphs addObject:self];
    _progress = -1;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = NO;

    _symbol = [UIImageView new];
    _symbol.contentMode = UIViewContentModeCenter;
    [self addSubview:_symbol];

    _ring = [UIView new];
    _ring.hidden = YES;
    [self addSubview:_ring];
    _track = [CAShapeLayer layer];
    _arc = [CAShapeLayer layer];
    for (CAShapeLayer *layer in @[_track, _arc]) {
        layer.fillColor = UIColor.clearColor.CGColor;
        layer.lineWidth = kRingWidth;
        layer.lineCap = kCALineCapRound;
        [_ring.layer addSublayer:layer];
    }
    _stop = [CAShapeLayer layer];
    [_ring.layer addSublayer:_stop];
    [self sgr_paint];
    return self;
}

- (void)sgr_paint {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _track.strokeColor = [SGRPrimary() colorWithAlphaComponent:0.25].CGColor;
    _arc.strokeColor = SGRAccent().CGColor;
    _stop.fillColor = SGRAccent().CGColor;
    [CATransaction commit];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    _symbol.frame = bounds;
    _ring.bounds = CGRectMake(0, 0, kCanvas, kCanvas);
    _ring.center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    CGRect canvas = CGRectMake(0, 0, kCanvas, kCanvas);
    CGPoint middle = CGPointMake(kCanvas / 2, kCanvas / 2);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (CAShapeLayer *layer in @[_track, _arc, _stop]) layer.frame = canvas;
    // From twelve o'clock, clockwise, the way a download fills.
    UIBezierPath *circle = [UIBezierPath bezierPathWithArcCenter:middle radius:kRingRadius startAngle:-M_PI_2
                                                        endAngle:3 * M_PI_2 clockwise:YES];
    _track.path = circle.CGPath;
    _arc.path = circle.CGPath;
    CGRect stop = CGRectMake(middle.x - kStopSide / 2, middle.y - kStopSide / 2, kStopSide, kStopSide);
    _stop.path = [UIBezierPath bezierPathWithRoundedRect:stop cornerRadius:1.5].CGPath;
    [CATransaction commit];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self sgr_paint];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    // Core Animation drops a repeating animation when the layer leaves the window; the turning ring is put
    // back on the way in when the app and owning scene are active.
    if (!self.window) {
        _paused = YES;
        [_arc removeAnimationForKey:@"sgr.spin"];
    } else if (downloadViewIsActive(self)) {
        [self sgr_resumeActivity];
    } else {
        [self sgr_pauseActivity];
    }
}

- (void)sgr_pauseActivity {
    _paused = YES;
    [_arc removeAnimationForKey:@"sgr.spin"];
    [_arc removeAnimationForKey:@"sgr.close"];
    if (!_pendingSwap) return;
    _pendingSwap = NO;
    ++_generation;
    [_ring.layer removeAllAnimations];
    [_symbol.layer removeAllAnimations];
    BOOL ring = isRing(_state);
    _ring.hidden = !ring;
    _symbol.hidden = ring;
    _ring.alpha = _symbol.alpha = 1;
    _ring.transform = _symbol.transform = CGAffineTransformIdentity;
    if (ring) {
        [self sgr_setProgress:_state == SGRDownloadDownloading ? _progress : -1 animated:NO];
    } else {
        [_arc removeAllAnimations];
        _symbol.image = symbolFor(_state);
        _symbol.tintColor = tintFor(_state);
    }
}

- (void)sgr_resumeActivity {
    if (!downloadViewIsActive(self) || !self.window) return;
    if (_paused && _beforeReveal) {
        _snapNextShow = YES;
        BOOL confirmed = _beforeReveal();
        _snapNextShow = NO;
        if (!confirmed) return;
    }
    _paused = NO;
    if (!_showsState) return;
    if (_state == SGRDownloadWaiting) [self sgr_setProgress:-1 animated:NO];
}

// The ring: a known fraction fills it from the top; none turns a short arc round and round.
- (void)sgr_setProgress:(CGFloat)progress animated:(BOOL)animated {
    _progress = progress;
    BOOL turning = progress < 0;
    BOOL active = downloadViewIsActive(self);
    [CATransaction begin];
    if (turning) {
        [CATransaction setDisableActions:YES];
        _arc.strokeEnd = 0.28;
        if (active && self.window) {
            if (![_arc animationForKey:@"sgr.spin"]) {
                CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
                spin.fromValue = @0;
                spin.toValue = @(2 * M_PI);
                spin.duration = 1;
                spin.repeatCount = HUGE_VALF;
                // A waiting download can turn for minutes: a small arc needs no 120 Hz to look smooth.
                spin.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
                [_arc addAnimation:spin forKey:@"sgr.spin"];
            }
        } else {
            [_arc removeAnimationForKey:@"sgr.spin"];
        }
    } else {
        BOOL wasTurning = [_arc animationForKey:@"sgr.spin"] != nil;
        [_arc removeAnimationForKey:@"sgr.spin"];
        if (animated && active && !wasTurning) {
            [CATransaction setAnimationDuration:kProgressEase];
            [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear]];
        } else {
            [CATransaction setDisableActions:YES];
        }
        _arc.strokeEnd = MAX(0, MIN(1, progress));
    }
    [CATransaction commit];
}

- (void)showState:(SGRDownloadState)state progress:(CGFloat)progress animated:(BOOL)animated {
    BOOL had = _showsState;
    SGRDownloadState old = _state;
    BOOL ring = isRing(state), wasRing = had && isRing(old);
    BOOL active = downloadViewIsActive(self);
    BOOL snap = _snapNextShow || (active && _paused);
    if (active) _paused = NO;
    animated = animated && !snap && had && self.window != nil && active;

    if (had && state == old) {
        if (ring) [self sgr_setProgress:state == SGRDownloadDownloading ? progress : -1 animated:animated];
        return;
    }
    _state = state;
    _showsState = YES;
    _pendingSwap = NO;
    NSUInteger generation = ++_generation;
    [_arc removeAnimationForKey:@"sgr.close"];

    // A same-kind state can supersede a ring/symbol swap that has not finished (or even started).
    // Its logical predecessor does not tell us which shape is visible yet.
    if (!animated || ring == wasRing) {
        [_ring.layer removeAllAnimations];
        [_symbol.layer removeAllAnimations];
        _ring.hidden = !ring;
        _symbol.hidden = ring;
        _ring.alpha = _symbol.alpha = 1;
        _ring.transform = _symbol.transform = CGAffineTransformIdentity;
        if (ring) [self sgr_setProgress:state == SGRDownloadDownloading ? progress : -1 animated:animated];
        else {
            [_arc removeAllAnimations];
            UIImage *image = symbolFor(state);
            if (@available(iOS 17.0, *)) {
                if (animated && !SGRReduceMotion()) [_symbol setSymbolImage:image withContentTransition:[NSSymbolReplaceContentTransition replaceDownUpTransition]];
                else _symbol.image = image;
            } else {
                _symbol.image = image;
            }
            if (animated) SGRAnimate(SGRMotionFade, ^{ self->_symbol.tintColor = tintFor(state); }, nil);
            else _symbol.tintColor = tintFor(state);
        }
        return;
    }

    // One shape for the other: the old one shrinks away as the new one grows in with a little bounce. A
    // download that ends closes its ring first, so the last moment of it is seen before the arrow lands.
    UIView *outgoing = wasRing ? _ring : _symbol, *incoming = ring ? _ring : _symbol;
    BOOL closeRing = wasRing && state == SGRDownloadDownloaded;
    if (closeRing) [self sgr_closeRing];
    _pendingSwap = closeRing;
    __weak SGRDownloadGlyph *weakSelf = self;
    void (^swap)(void) = ^{
        SGRDownloadGlyph *glyph = weakSelf;
        if (!glyph || glyph->_generation != generation) return;
        glyph->_pendingSwap = NO;
        SGRMotionMode mode = SGRCurrentMotion();
        BOOL still = mode == SGRMotionReduced;
        CGAffineTransform small = still ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.55, 0.55);
        if (ring) [glyph sgr_setProgress:state == SGRDownloadDownloading ? progress : -1 animated:NO];
        else {
            glyph->_symbol.image = symbolFor(state);
            glyph->_symbol.tintColor = tintFor(state);
        }
        incoming.hidden = NO;
        incoming.alpha = 0;
        incoming.transform = small;
        NSTimeInterval outgoingDuration = SGRTimingFor(mode, 0.16, 0).duration;
        [UIView animateWithDuration:outgoingDuration delay:0 options:UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            outgoing.alpha = 0;
            outgoing.transform = small;
        } completion:^(BOOL finished) {
            if (glyph->_generation != generation) return;
            outgoing.hidden = YES;
            outgoing.alpha = 1;
            outgoing.transform = CGAffineTransformIdentity;
        }];
        if (still) {
            SGRAnimate(SGRMotionFade, ^{ incoming.alpha = 1; }, nil);
        } else {
            SGRMotionTiming spring = SGRTimingFor(mode, 0.5, 0.58);
            [UIView animateWithDuration:spring.duration delay:outgoingDuration / 2 usingSpringWithDamping:spring.damping initialSpringVelocity:0
                                options:UIViewAnimationOptionAllowUserInteraction animations:^{
                incoming.alpha = 1;
                incoming.transform = CGAffineTransformIdentity;
            } completion:nil];
        }
    };
    if (closeRing) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRingCloses * NSEC_PER_SEC)), dispatch_get_main_queue(), swap);
    } else {
        swap();
    }
}

// The arc runs round to the top from wherever the last reading left it.
- (void)sgr_closeRing {
    CGFloat from = [(CAShapeLayer *)(_arc.presentationLayer ?: _arc) strokeEnd];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [_arc removeAnimationForKey:@"sgr.spin"];
    _arc.strokeEnd = 1;
    [CATransaction commit];
    CABasicAnimation *close = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
    close.fromValue = @(from);
    close.toValue = @1;
    close.duration = kRingCloses;
    close.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [_arc addAnimation:close forKey:@"sgr.close"];
}

@end
