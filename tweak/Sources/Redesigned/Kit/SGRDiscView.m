#import "SGRDiscView.h"
#import "SGRTokens.h"
#import "Core/SGLocalize.h"

// Shares of the disc's diameter: 120 mm across, a 15 mm hole, printed from about 40 mm out.
static const CGFloat kHole = 0.125, kStackRing = 0.21, kSilver = 0.28, kPrint = 0.34, kRim = 0.975;
static const CGFloat kTilt = 0.72;
static const CGFloat kRecordHole = 0.04, kLabel = 0.36;
static const CGFloat kTurn = 0.012, kTurnStep = M_PI / 360;

static UIBezierPath *circle(CGRect bounds, CGFloat share) {
    CGFloat inset = bounds.size.width * (1 - share) / 2;
    return [UIBezierPath bezierPathWithOvalInRect:CGRectInset(bounds, inset, inset)];
}

static UIBezierPath *ring(CGRect bounds, CGFloat outer, CGFloat inner) {
    UIBezierPath *path = circle(bounds, outer);
    [path appendPath:circle(bounds, inner)];
    path.usesEvenOddFillRule = YES;
    return path;
}

static void fill(CGRect bounds, CGFloat outer, CGFloat inner, CGFloat white, CGFloat alpha) {
    [[UIColor colorWithWhite:white alpha:alpha] setFill];
    [ring(bounds, outer, inner) fill];
}

static void line(CGRect bounds, CGFloat share, CGFloat alpha) {
    [[UIColor colorWithWhite:1 alpha:alpha] setStroke];
    UIBezierPath *path = circle(CGRectInset(bounds, 0.5, 0.5), share);
    path.lineWidth = 1;
    [path stroke];
}

static UIImage *face(CGRect bounds, UIImage *artwork, SGRDiscPrint print, UIColor *colour) {
    return [[[UIGraphicsImageRenderer alloc] initWithBounds:bounds] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        BOOL vinyl = print == SGRDiscVinyl;
        if (vinyl) {
            fill(bounds, 1, kLabel, 0.07, 1);
            for (CGFloat share = kLabel + 0.05; share < 0.96; share += 0.028) line(bounds, share, 0.09);
        } else {
            fill(bounds, kSilver, kHole, 0.8, 0.3);
            fill(bounds, kPrint, kSilver, 0.78, 0.9);
            fill(bounds, 1, kRim, 0.85, 0.85);
        }
        CGContextSaveGState(context.CGContext);
        [ring(bounds, vinyl ? kLabel : kRim, vinyl ? kRecordHole : kPrint) addClip];
        if (print == SGRDiscArtwork || vinyl) {
            CGSize size = artwork.size;
            CGFloat scale = MAX(bounds.size.width / size.width, bounds.size.height / size.height) * (vinyl ? kLabel : 1);
            CGSize filled = CGSizeMake(size.width * scale, size.height * scale);
            [artwork drawInRect:CGRectMake((bounds.size.width - filled.width) / 2, (bounds.size.height - filled.height) / 2,
                                           filled.width, filled.height)];
        } else if (print == SGRDiscColour) {
            [colour setFill];
            UIRectFill(bounds);
        } else {
            CGFloat metal[] = {0.55,0.58,0.62,1, 0.92,0.94,0.96,1, 0.68,0.72,0.76,1, 0.94,0.95,0.98,1};
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGGradientRef gradient = CGGradientCreateWithColorComponents(space, metal, NULL, 4);
            CGContextDrawLinearGradient(context.CGContext, gradient, CGPointZero, CGPointMake(CGRectGetMaxX(bounds), CGRectGetMaxY(bounds)), 0);
            CGGradientRelease(gradient);
            CGColorSpaceRelease(space);
        }
        CGContextRestoreGState(context.CGContext);
        if (vinyl) {
            line(bounds, kLabel, 0.25);
            line(bounds, 1, 0.3);
            return;
        }
        line(bounds, kHole, 0.55);
        line(bounds, kStackRing, 0.35);
        line(bounds, kPrint, 0.5);
        line(bounds, 1, 0.5);
    }];
}

static CAShapeLayer *annulus(void) {
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.fillRule = kCAFillRuleEvenOdd;
    return mask;
}

@implementation SGRDiscView {
    UIImageView *_face;
    UIView *_shine;
    UIMotionEffectGroup *_tilt;
    CGSize _drawn;
    CAGradientLayer *_spectrum;
    NSArray *_cdColors;
    BOOL _slid, _away;
    CGFloat _turn;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.hidden = YES;
    _face = [UIImageView new];
    _printLayer = [CALayer layer];
    _printLayer.mask = annulus();
    [_face.layer addSublayer:_printLayer];
    _shine = [UIView new];
    _shine.layer.mask = annulus();
    CAGradientLayer *spectrum = [CAGradientLayer layer];
    _spectrum = spectrum;
    spectrum.type = kCAGradientLayerConic;
    spectrum.startPoint = CGPointMake(0.5, 0.5);
    spectrum.endPoint = CGPointMake(0.85, 0.15);
    UIColor *clear = UIColor.clearColor;
    UIColor *blue = [UIColor colorWithRed:0.25 green:0.8 blue:1 alpha:0.22];
    UIColor *rose = [UIColor colorWithRed:1 green:0.5 blue:0.84 alpha:0.19];
    UIColor *gold = [UIColor colorWithRed:1 green:0.94 blue:0.47 alpha:0.15];
    UIColor *glint = [UIColor colorWithWhite:1 alpha:0.53];
    spectrum.colors = @[(id)clear.CGColor, (id)rose.CGColor, (id)blue.CGColor, (id)glint.CGColor,
        (id)gold.CGColor, (id)clear.CGColor, (id)rose.CGColor, (id)blue.CGColor,
        (id)glint.CGColor, (id)gold.CGColor, (id)clear.CGColor];
    spectrum.locations = @[@0, @0.13, @0.215, @0.25, @0.285, @0.5, @0.63, @0.715, @0.75, @0.785, @1];
    _cdColors = spectrum.colors;
    [_shine.layer addSublayer:spectrum];
    CAGradientLayer *band = [CAGradientLayer layer];
    band.startPoint = CGPointMake(0, 0.2);
    band.endPoint = CGPointMake(1, 0.8);
    band.colors = @[(id)clear.CGColor, (id)[UIColor colorWithWhite:1 alpha:0.24].CGColor, (id)clear.CGColor];
    band.locations = @[@0.4, @0.62, @0.84];
    [_shine.layer addSublayer:band];
    [self addSubview:_face];
    [self addSubview:_shine];
    NSMutableArray<UIMotionEffect *> *effects = [NSMutableArray array];
    for (NSNumber *type in @[@(UIInterpolatingMotionEffectTypeTiltAlongHorizontalAxis),
                             @(UIInterpolatingMotionEffectTypeTiltAlongVerticalAxis)]) {
        UIInterpolatingMotionEffect *effect = [[UIInterpolatingMotionEffect alloc] initWithKeyPath:@"layer.transform.rotation.z"
                                                                                             type:type.integerValue];
        effect.minimumRelativeValue = @(-kTilt);
        effect.maximumRelativeValue = @(kTilt);
        [effects addObject:effect];
    }
    _tilt = [UIMotionEffectGroup new];
    _tilt.motionEffects = effects;
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = 0.35;
    self.layer.shadowRadius = 10;
    self.layer.shadowOffset = CGSizeMake(0, 6);
    self.accessibilityLabel = SGL(@"settings.album.disc.label", @"Album disc");
    self.accessibilityTraits = UIAccessibilityTraitImage | UIAccessibilityTraitButton;
    return self;
}

- (CGRect)accessibilityFrame {
    return _open ? UIAccessibilityConvertFrameToScreenCoordinates(_exposedFrame, self.superview) : [super accessibilityFrame];
}

- (BOOL)accessibilityActivate {
    if (!_open) return NO;
    _open();
    return YES;
}

- (void)setAlbumColour:(UIColor *)colour {
    if ([_albumColour isEqual:colour]) return;
    _albumColour = colour;
    if (_print == SGRDiscColour) {
        _drawn = CGSizeZero;
        [self setNeedsLayout];
    }
}

- (void)setPrint:(SGRDiscPrint)print {
    if (_print == print) return;
    _print = print;
    if (print == SGRDiscVinyl) {
        id clear = (id)UIColor.clearColor.CGColor, light = (id)[UIColor colorWithWhite:1 alpha:0.32].CGColor;
        _spectrum.colors = @[clear, clear, clear, light, clear, clear, clear, clear, light, clear, clear];
        _face.transform = _spectrum.affineTransform;
    } else {
        _spectrum.colors = _cdColors;
        _face.transform = CGAffineTransformIdentity;
    }
    _drawn = CGSizeZero;
    [self setNeedsLayout];
}

- (void)setTilt:(BOOL)tilt {
    if (_tiltEnabled == tilt) return;
    _tiltEnabled = tilt;
    [self update];
}

@synthesize tilt = _tiltEnabled;

- (void)setArtwork:(UIImage *)artwork {
    if (_artwork == artwork) return;
    _artwork = artwork;
    [self update];
    _drawn = CGSizeZero;
    [self setNeedsLayout];
}

- (void)setCovered:(BOOL)covered {
    if (_covered == covered) return;
    _covered = covered;
    [self update];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    _away = NO;
    [self update];
}

- (void)turnForScroll:(CGFloat)scrolled {
    if (self.hidden || !self.window) return;
    CGRect shown = [self convertRect:self.bounds toView:nil];
    BOOL away = CGRectGetMaxY(shown) <= 0 || CGRectGetMinY(shown) >= self.window.bounds.size.height;
    if (away != _away) {
        _away = away;
        [self update];
    }
    if (away || SGRReduceMotion()) return;
    CGFloat turn = round(scrolled * kTurn / kTurnStep) * kTurnStep;
    if (turn == _turn) return;
    _turn = turn;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _spectrum.affineTransform = CGAffineTransformMakeRotation(turn);
    if (_print == SGRDiscVinyl) _face.transform = _spectrum.affineTransform;
    [CATransaction commit];
}

- (void)slideOutFrom:(CGFloat)x {
    if (_slid || self.hidden || !self.window || self.bounds.size.width < 1) return;
    _slid = YES;
    SGRMotionTiming timing = SGRTimingFor(SGRCurrentMotion(), 0.78, 1);
    if (!timing.duration) return;
    CGFloat delta = x - self.center.x;
    CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"transform"];
    CATransform3D tucked = CATransform3DMakeTranslation(delta, 0, 0);
    slide.fromValue = [NSValue valueWithCATransform3D:CATransform3DRotate(tucked, delta / self.bounds.size.width, 0, 0, 1)];
    slide.toValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
    slide.duration = timing.duration;
    slide.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.21 :0.78 :0.25 :1];
    [self.layer addAnimation:slide forKey:@"slide"];
}

- (void)update {
    self.hidden = !_artwork || _covered;
    BOOL on = self.window && !self.hidden && !_away && _tiltEnabled;
    if (on != (_shine.motionEffects.count > 0)) _shine.motionEffects = on ? @[_tilt] : @[];
    if (!self.window || self.hidden) {
        [self.layer removeAnimationForKey:@"slide"];
        [_face.layer removeAnimationForKey:@"coast"];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    if (!_artwork || bounds.size.width < 1 || CGSizeEqualToSize(bounds.size, _drawn)) return;
    _drawn = bounds.size;
    _face.bounds = _shine.bounds = bounds;
    _face.center = _shine.center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    _face.image = face(bounds, _artwork, _print, _albumColour);
    for (CALayer *light in _shine.layer.sublayers) {
        light.bounds = bounds;
        light.position = _shine.center;
    }
    _printLayer.frame = _printLayer.mask.frame = _shine.layer.mask.frame = bounds;
    BOOL vinyl = _print == SGRDiscVinyl;
    ((CAShapeLayer *)_shine.layer.mask).path = ring(bounds, 1, vinyl ? kLabel : kHole).CGPath;
    ((CAShapeLayer *)_printLayer.mask).path = ring(bounds, vinyl ? kLabel : kRim, vinyl ? kRecordHole : kPrint).CGPath;
    self.layer.shadowPath = circle(bounds, 1).CGPath;
}
@end

static const CGFloat kZoom = 2.5, kDismissDistance = 120, kDismissSpeed = 900;
static const NSTimeInterval kCoast = 1.2;

@implementation SGRDiscViewer {
    __weak SGRDiscView *_source;
    dispatch_block_t _refresh;
    UIScrollView *_scroll;
    UIButton *_close;
    CGPoint _last;
    BOOL _draggingDown, _closing, _active;
}

- (instancetype)initWithSource:(SGRDiscView *)source refresh:(dispatch_block_t)refresh {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _source = source;
    _refresh = [refresh copy];
    _disc = [SGRDiscView new];
    _disc.artwork = source.artwork;
    _disc.print = source.print;
    _disc.albumColour = source.albumColour;
    _disc.isAccessibilityElement = YES;
    _disc.accessibilityTraits = UIAccessibilityTraitImage;
    self.modalPresentationStyle = UIModalPresentationOverFullScreen;
    self.modalPresentationCapturesStatusBarAppearance = YES;
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.delegate = self;
    _scroll.minimumZoomScale = 1;
    _scroll.maximumZoomScale = 4;
    _scroll.showsHorizontalScrollIndicator = _scroll.showsVerticalScrollIndicator = NO;
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:_scroll];
    [_scroll addSubview:_disc];
    UITapGestureRecognizer *zoom = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(zoom:)];
    zoom.numberOfTapsRequired = 2;
    [_scroll addGestureRecognizer:zoom];
    UIPanGestureRecognizer *drag = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
    drag.maximumNumberOfTouches = 1;
    drag.delegate = self;
    [_scroll addGestureRecognizer:drag];
    [_scroll.panGestureRecognizer requireGestureRecognizerToFail:drag];
    _close = [UIButton buttonWithType:UIButtonTypeSystem];
    [_close setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    [_close setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:28] forImageInState:UIControlStateNormal];
    _close.tintColor = UIColor.whiteColor;
    _close.accessibilityLabel = SGL(@"settings.cover_viewer.close", @"Close");
    [_close addTarget:self action:@selector(close) forControlEvents:UIControlEventPrimaryActionTriggered];
    [self.view addSubview:_close];
    _close.alpha = _scroll.alpha = 0;
    self.view.accessibilityElements = @[_close, _disc];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect safe = self.view.safeAreaLayoutGuide.layoutFrame;
    BOOL rtl = self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat button = SGRGlassCircleSize;
    _close.frame = CGRectMake(rtl ? CGRectGetMaxX(safe) - button - SGRSideMargin : safe.origin.x + SGRSideMargin,
        safe.origin.y + SGRGrid, button, button);
    CGSize size = self.view.bounds.size;
    if (!CGSizeEqualToSize(_scroll.bounds.size, size)) {
        _scroll.zoomScale = 1;
        _scroll.bounds = (CGRect){CGPointZero, size};
        _scroll.center = CGPointMake(size.width / 2, size.height / 2);
    }
    CGFloat side = floor(MIN(safe.size.width, safe.size.height) - 2 * SGRSideMargin);
    if (_scroll.zoomScale == 1 && side > 0 && _disc.bounds.size.width != side) {
        _disc.frame = CGRectMake(0, 0, side, side);
        _scroll.contentSize = _disc.bounds.size;
        [self scrollViewDidZoom:_scroll];
        _scroll.contentOffset = CGPointMake(-_scroll.contentInset.left, -_scroll.contentInset.top);
        [_disc layoutIfNeeded];
        _refresh();
    }
}

- (CGAffineTransform)sourceTransform {
    if (!_source.window || SGRReduceMotion()) return CGAffineTransformIdentity;
    CGRect target = [_source convertRect:_source.bounds toView:self.view];
    CGRect current = [_disc convertRect:_disc.bounds toView:_scroll];
    CGFloat scale = target.size.width / current.size.width;
    CGFloat x = CGRectGetMidX(target) - _scroll.center.x - scale * (CGRectGetMidX(current) - CGRectGetMidX(_scroll.bounds));
    CGFloat y = CGRectGetMidY(target) - _scroll.center.y - scale * (CGRectGetMidY(current) - CGRectGetMidY(_scroll.bounds));
    return CGAffineTransformScale(CGAffineTransformMakeTranslation(x, y), scale, scale);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_closing) return;
    _visible = YES;
    _source.alpha = 0;
    _scroll.alpha = 1;
    _refresh();
    _scroll.transform = [self sourceTransform];
    SGRAnimate(SGRMotionLayout, ^{
        self.view.backgroundColor = UIColor.blackColor;
        self->_scroll.transform = CGAffineTransformIdentity;
        self->_close.alpha = 1;
    }, nil);
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    _source.alpha = 1;
    [self setMotionActive:NO];
    _refresh();
}

- (void)close {
    if (_closing) return;
    _closing = YES;
    self.view.userInteractionEnabled = NO;
    _scroll.clipsToBounds = NO;
    [self stopSpin];
    SGRAnimate(SGRMotionLayout, ^{
        self.view.backgroundColor = UIColor.clearColor;
        self->_scroll.transform = [self sourceTransform];
        self->_close.alpha = 0;
    }, ^(BOOL finished) {
        [self dismissViewControllerAnimated:NO completion:nil];
    });
}

- (BOOL)accessibilityPerformEscape { [self close]; return YES; }
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scroll { return _disc; }
- (void)scrollViewDidZoom:(UIScrollView *)scroll {
    CGFloat x = MAX(0, (scroll.bounds.size.width - scroll.contentSize.width) / 2);
    CGFloat y = MAX(0, (scroll.bounds.size.height - scroll.contentSize.height) / 2);
    scroll.contentInset = UIEdgeInsetsMake(y, x, y, x);
}

- (void)zoom:(UITapGestureRecognizer *)tap {
    [self stopSpin];
    if (_scroll.zoomScale > 1) [_scroll setZoomScale:1 animated:_active];
    else {
        CGPoint p = [tap locationInView:_disc];
        CGFloat w = _scroll.bounds.size.width / kZoom, h = _scroll.bounds.size.height / kZoom;
        [_scroll zoomToRect:CGRectMake(p.x - w / 2, p.y - h / 2, w, h) animated:_active];
    }
}

- (void)setMotionActive:(BOOL)active {
    _active = active;
    if (!active) {
        _disc.tilt = NO;
        [self stopSpin];
    }
}

- (void)stopSpin {
    CALayer *face = _disc.printLayer.superlayer;
    if (![face animationForKey:@"coast"]) return;
    if (face.presentationLayer) face.transform = face.presentationLayer.transform;
    [face removeAnimationForKey:@"coast"];
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    return !_scroll.zooming && _scroll.zoomScale == 1;
}

- (void)drag:(UIPanGestureRecognizer *)pan {
    CGPoint point = [pan locationInView:_disc];
    CGFloat radius = _disc.bounds.size.width / 2;
    CGPoint offset = CGPointMake(point.x - radius, point.y - radius);
    CGPoint velocity = [pan velocityInView:self.view];
    if (pan.state == UIGestureRecognizerStateBegan) {
        [self stopSpin];
        _last = offset;
        _draggingDown = velocity.y > fabs(velocity.x) && (fabs(offset.x) < radius / 2 || hypot(offset.x, offset.y) > radius);
    }
    if (_draggingDown) {
        CGFloat y = MAX(0, [pan translationInView:self.view].y);
        if (pan.state == UIGestureRecognizerStateChanged) {
            _scroll.transform = CGAffineTransformMakeTranslation(0, y);
            self.view.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:1 - MIN(1, y / kDismissDistance)];
        } else if (pan.state == UIGestureRecognizerStateEnded && (y > kDismissDistance || velocity.y > kDismissSpeed)) {
            [self close];
        } else if (pan.state != UIGestureRecognizerStateBegan) {
            SGRAnimate(SGRMotionLayout, ^{
                self->_scroll.transform = CGAffineTransformIdentity;
                self.view.backgroundColor = UIColor.blackColor;
            }, nil);
        }
        return;
    }
    CALayer *face = _disc.printLayer.superlayer;
    if (pan.state == UIGestureRecognizerStateChanged) {
        face.transform = CATransform3DRotate(face.transform, SGRDiscTurn(_last, offset), 0, 0, 1);
        _last = offset;
    } else if (pan.state == UIGestureRecognizerStateEnded && _active) {
        CGFloat speed = SGRDiscAngularVelocity(offset, velocity, radius);
        if (!speed) return;
        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.duration = SGRTimingFor(SGRCurrentMotion(), kCoast, 1).duration;
        CGFloat start = atan2(face.transform.m12, face.transform.m11);
        // A cubic ease-out integrates a quadratically decaying angular velocity.
        CGFloat end = start + speed * spin.duration / 3;
        spin.fromValue = @(start);
        spin.toValue = @(end);
        spin.timingFunction = [CAMediaTimingFunction functionWithControlPoints:1.0/3 :1 :2.0/3 :1];
        face.transform = CATransform3DMakeRotation(end, 0, 0, 1);
        [face addAnimation:spin forKey:@"coast"];
    }
}
@end
