#import "PlayerCoverCD.h"
#import "Core/SGPowerMode.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"

// Zero lets Core Animation choose the commit time, even on a frozen rotor.
static const CFTimeInterval kSpinOrigin = 1e-6;
static const CFTimeInterval kSpinDuration = 12;
// How far, in radians, the disc's light turns each way as the phone tilts.
static const CGFloat kGlintTilt = 0.4;

static CGPoint midpoint(CGRect rect) {
    return CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
}

SGRPlayerCoverCDGeometry SGRPlayerCoverCDInSlot(CGRect slot, UIUserInterfaceLayoutDirection direction) {
    CGFloat s = round(slot.size.width * 0.65), d = round(s * 0.90);
    // At compact, interpolated sizes, rounding both circles can use the last fraction of a point.
    CGFloat peek = MIN(round(d * 0.58), slot.size.width - s);
    CGPoint center = midpoint(slot);
    CGFloat left = center.x - (s + peek) / 2;
    BOOL rtl = direction == UIUserInterfaceLayoutDirectionRightToLeft;
    return (SGRPlayerCoverCDGeometry){
        CGRectMake(left + (rtl ? peek : 0), center.y - s / 2, s, s),
        CGRectMake(left + (rtl ? 0 : s + peek - d), center.y - d / 2, d, d), center
    };
}

@implementation SGRPlayerCoverCDView {
    UIView *_discRotor;
    UIImageView *_print;
    CAShapeLayer *_ring, *_rim, *_groove, *_hub;
    CALayer *_shadowField, *_shadow;
    CAShapeLayer *_exterior;
    // The light on the disc's face stays where the room's light is while the disc turns under it.
    UIView *_glint;
    CAGradientLayer *_spectrum;
    CAShapeLayer *_glintFace;
    UIMotionEffectGroup *_glintTilt;
    NSArray *_observers;
    BOOL _resigning;
}

static CAShapeLayer *sheen(CALayer *parent, CGFloat white, CGFloat alpha) {
    CAShapeLayer *layer = [CAShapeLayer layer];
    layer.fillColor = nil;
    layer.strokeColor = [UIColor colorWithWhite:white alpha:alpha].CGColor;
    [parent addSublayer:layer];
    return layer;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = NO;
    self.accessibilityElementsHidden = YES;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _shadowField = [CALayer layer];
    [self.layer addSublayer:_shadowField];
    _shadow = [CALayer layer];
    _shadow.shadowOpacity = 0.26;
    _shadow.shadowRadius = 3;
    _shadow.shadowOffset = CGSizeMake(0, 2);
    [_shadowField addSublayer:_shadow];
    _exterior = [CAShapeLayer layer];
    _exterior.fillRule = kCAFillRuleEvenOdd;
    _shadowField.mask = _exterior;
    _discRotor = [UIView new];
    [self addSubview:_discRotor];
    _ring = [CAShapeLayer layer];
    _ring.fillRule = kCAFillRuleEvenOdd;
    _discRotor.layer.mask = _ring;
    _discRotor.backgroundColor = [UIColor colorWithWhite:0.27 alpha:1];
    _print = [UIImageView new];
    SGAlbumCoverMarkOwnedImageView(_print);
    _print.contentMode = UIViewContentModeScaleAspectFill;
    [_discRotor addSubview:_print];
    _rim = sheen(_discRotor.layer, 1, 0.53);
    _groove = sheen(_discRotor.layer, 0, 0.24);
    _hub = sheen(_discRotor.layer, 1, 0.42);
    _discRotor.layer.speed = 0;
    _discRotor.layer.timeOffset = kSpinOrigin;
    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = @0;
    spin.toValue = @(2 * M_PI);
    spin.beginTime = kSpinOrigin;
    spin.duration = kSpinDuration;
    spin.repeatCount = HUGE_VALF;
    spin.removedOnCompletion = NO;
    [_discRotor.layer addAnimation:spin forKey:@"rotation"];
    _glint = [UIView new];
    _glintFace = [CAShapeLayer layer];
    _glintFace.fillRule = kCAFillRuleEvenOdd;
    _glint.layer.mask = _glintFace;
    _spectrum = [CAGradientLayer layer];
    _spectrum.type = kCAGradientLayerConic;
    _spectrum.startPoint = CGPointMake(0.5, 0.5);
    _spectrum.endPoint = CGPointMake(0.5, 0);
    // Two faint rainbows facing each other across the hub, each with a white core, as an optical disc throws them.
    id clear = (id)[UIColor colorWithWhite:1 alpha:0].CGColor;
    id cyan = (id)[UIColor colorWithRed:0.45 green:0.85 blue:1 alpha:0.16].CGColor;
    id white = (id)[UIColor colorWithWhite:1 alpha:0.24].CGColor;
    id violet = (id)[UIColor colorWithRed:0.85 green:0.55 blue:1 alpha:0.14].CGColor;
    id gold = (id)[UIColor colorWithRed:1 green:0.88 blue:0.55 alpha:0.12].CGColor;
    _spectrum.colors = @[clear, cyan, white, violet, clear, clear, gold, white, cyan, clear, clear];
    _spectrum.locations = @[@0, @0.06, @0.10, @0.15, @0.22, @0.50, @0.56, @0.60, @0.65, @0.72, @1];
    [_glint.layer addSublayer:_spectrum];
    [self addSubview:_glint];
    NSMutableArray<UIMotionEffect *> *tilts = [NSMutableArray array];
    for (NSNumber *type in @[@(UIInterpolatingMotionEffectTypeTiltAlongHorizontalAxis), @(UIInterpolatingMotionEffectTypeTiltAlongVerticalAxis)]) {
        UIInterpolatingMotionEffect *tilt = [[UIInterpolatingMotionEffect alloc] initWithKeyPath:@"layer.transform.rotation.z" type:type.integerValue];
        tilt.minimumRelativeValue = @(-kGlintTilt);
        tilt.maximumRelativeValue = @(kGlintTilt);
        [tilts addObject:tilt];
    }
    _glintTilt = [UIMotionEffectGroup new];
    _glintTilt.motionEffects = tilts;
    NSMutableArray *tokens = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (NSNotificationName name in @[UIAccessibilityReduceMotionStatusDidChangeNotification, SGOptimizedModeDidChange, UIApplicationWillResignActiveNotification,
                                      UIApplicationDidEnterBackgroundNotification, UIApplicationDidBecomeActiveNotification]) {
        [tokens addObject:[NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf environmentChanged:note.name]; });
        }]];
    }
    _observers = tokens;
    return self;
}

- (void)dealloc {
    for (id token in _observers) [NSNotificationCenter.defaultCenter removeObserver:token];
}

- (UIImage *)artwork { return _print.image; }
- (void)setArtwork:(UIImage *)image { if (image != _print.image) _print.image = image; }

- (void)placeBehindSleeve:(UIView *)sleeve inSlot:(CGRect)slot {
    SGRPlayerCoverCDGeometry g = SGRPlayerCoverCDInSlot(slot, sleeve.effectiveUserInterfaceLayoutDirection);
    _groupCenter = g.groupCenter;
    if (!CGSizeEqualToSize(self.bounds.size, g.disc.size)) self.bounds = (CGRect){CGPointZero, g.disc.size};
    if (!CGPointEqualToPoint(self.center, midpoint(g.disc))) self.center = midpoint(g.disc);
    if (!CGSizeEqualToSize(sleeve.bounds.size, g.sleeve.size)) sleeve.bounds = (CGRect){sleeve.bounds.origin, g.sleeve.size};
    if (!CGPointEqualToPoint(sleeve.center, midpoint(g.sleeve))) sleeve.center = midpoint(g.sleeve);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGFloat d = b.size.width;
    _discRotor.bounds = b;
    _discRotor.center = midpoint(b);
    _print.frame = b;
    UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:b];
    CGFloat padding = ceil(3 * _shadow.shadowRadius + MAX(fabs(_shadow.shadowOffset.width), fabs(_shadow.shadowOffset.height)));
    _shadowField.frame = CGRectInset(b, -padding, -padding);
    _shadow.frame = CGRectInset(_shadowField.bounds, padding, padding);
    _shadow.shadowPath = ring.CGPath;
    _exterior.frame = _shadowField.bounds;
    UIBezierPath *outside = [UIBezierPath bezierPathWithRect:_exterior.bounds];
    [outside appendPath:[UIBezierPath bezierPathWithOvalInRect:_shadow.frame]];
    _exterior.path = outside.CGPath;
    [ring appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectInset(b, d * 0.435, d * 0.435)]];
    _ring.frame = b;
    _ring.path = ring.CGPath;
    _glint.bounds = b;
    _glint.center = midpoint(b);
    _spectrum.frame = b;
    _glintFace.frame = b;
    _glintFace.path = ring.CGPath;
    _rim.lineWidth = d * 0.018;
    _rim.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(b, _rim.lineWidth/2, _rim.lineWidth/2)].CGPath;
    _groove.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(b, d * 0.025, d * 0.025)].CGPath;
    _hub.lineWidth = d * 0.056;
    _hub.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(b, d * 0.407, d * 0.407)].CGPath;
}

- (void)didMoveToWindow { [super didMoveToWindow]; [self updateRotation]; }
- (void)environmentChanged:(NSNotificationName)name {
    if ([name isEqual:UIApplicationDidBecomeActiveNotification]) _resigning = NO;
    else if ([name isEqual:UIApplicationWillResignActiveNotification] || [name isEqual:UIApplicationDidEnterBackgroundNotification]) _resigning = YES;
    [self updateRotation];
}
- (void)setPlaybackVisible:(BOOL)value { _playbackVisible = value; [self updateRotation]; }
- (CFTimeInterval)rotationPhase {
    CALayer *layer = _discRotor.layer;
    CFTimeInterval raw = layer.speed == 0 ? layer.timeOffset : [layer convertTime:CACurrentMediaTime() fromLayer:nil];
    return fmod(MAX(0, raw - kSpinOrigin), kSpinDuration);
}
- (void)setRotationPhase:(CFTimeInterval)phase {
    CALayer *layer = _discRotor.layer;
    CFTimeInterval wrapped = fmod(phase, kSpinDuration);
    CFTimeInterval target = kSpinOrigin + (wrapped < 0 ? wrapped + kSpinDuration : wrapped);
    if (layer.speed == 0) layer.timeOffset = target;
    else layer.beginTime = [layer.superlayer convertTime:CACurrentMediaTime() fromLayer:nil] - target;
}
- (void)updateRotation {
    BOOL live = self.window && !_resigning && !UIAccessibilityIsReduceMotionEnabled() && !SGOptimizedModeActive() &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (live != (_glint.motionEffects.count > 0)) _glint.motionEffects = live ? @[_glintTilt] : @[];
    BOOL run = _playbackVisible && live;
    CALayer *layer = _discRotor.layer;
    if (run == (layer.speed != 0)) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (!run) {
        CFTimeInterval phase = [layer convertTime:now fromLayer:nil];
        layer.speed = 0;
        layer.timeOffset = phase;
    } else {
        layer.beginTime = [layer.superlayer convertTime:now fromLayer:nil] - layer.timeOffset;
        layer.timeOffset = 0;
        layer.speed = 1;
    }
}
@end
