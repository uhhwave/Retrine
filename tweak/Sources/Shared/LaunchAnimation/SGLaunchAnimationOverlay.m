#import "SGLaunchAnimation.h"
#import "Core/SGCore.h"
#import "Core/SGAccentWash.h"
#import "Core/SGTopController.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static const SGLaunchAnimationStyle kSGAnimatedStyles[] = {
    SGLaunchAnimationStyleGlass,
    SGLaunchAnimationStyleSpotifyDefault,
    SGLaunchAnimationStyleLastPlayed,
    SGLaunchAnimationStyleVinyl,
    SGLaunchAnimationStyleWaves,
    SGLaunchAnimationStyleDrops,
};
static const uint32_t kSGAnimatedStyleCount = (uint32_t)(sizeof(kSGAnimatedStyles) / sizeof(kSGAnimatedStyles[0]));

static const CGFloat kSGDropAngles[6] = { 0.0, 0.35, 1.55, 2.72, 3.88, 5.15 };
static const CGFloat kSGDropDistances[6] = { 0.0, 88.0, 76.0, 96.0, 82.0, 92.0 };

static const NSTimeInterval kSGReduceMotionPreviewDuration = 0.46;
static const NSTimeInterval kSGSafetyCleanupMargin = 0.35;
// SpringBoard dissolves the green LaunchScreen over the first ~0.3 s of app frames.
static const NSTimeInterval kSGLaunchScreenDissolve = 0.3;

#pragma mark - Preferences & Metadata

SGLaunchAnimationStyle SGLaunchAnimationSanitizeStyle(NSInteger rawValue) {
    if (rawValue >= SGLaunchAnimationStyleNone && rawValue < SGLaunchAnimationStyleCount) {
        return (SGLaunchAnimationStyle)rawValue;
    }
    return SGLaunchAnimationStyleNone;
}

SGLaunchAnimationStyle SGLaunchAnimationCurrentStyle(void) {
    return SGLaunchAnimationSanitizeStyle(SGInt(SGKeyLaunchAnimationStyle, SGLaunchAnimationStyleNone));
}

void SGSetLaunchAnimationStyle(SGLaunchAnimationStyle style) {
    style = SGLaunchAnimationSanitizeStyle(style);
    SGSetInt(SGKeyLaunchAnimationStyle, style);
    SGLaunchArtworkPrepareForStyle(style);
}

SGLaunchAnimationStyle SGLaunchAnimationResolveStyle(SGLaunchAnimationStyle style,
                                                     uint32_t (^randomIndex)(uint32_t upperBound)) {
    SGLaunchAnimationStyle sanitized = SGLaunchAnimationSanitizeStyle(style);
    if (sanitized != SGLaunchAnimationStyleShuffle) return sanitized;
    uint32_t pick = randomIndex ? (randomIndex(kSGAnimatedStyleCount) % kSGAnimatedStyleCount)
                                : arc4random_uniform(kSGAnimatedStyleCount);
    return kSGAnimatedStyles[pick];
}

NSArray<NSNumber *> *SGLaunchAnimationAllStyles(void) {
    return @[
        @(SGLaunchAnimationStyleGlass),
        @(SGLaunchAnimationStyleSpotifyDefault),
        @(SGLaunchAnimationStyleLastPlayed),
        @(SGLaunchAnimationStyleVinyl),
        @(SGLaunchAnimationStyleWaves),
        @(SGLaunchAnimationStyleDrops),
        @(SGLaunchAnimationStyleShuffle),
        @(SGLaunchAnimationStyleNone),
    ];
}

NSString *SGLaunchAnimationStyleName(SGLaunchAnimationStyle style) {
    switch (SGLaunchAnimationSanitizeStyle(style)) {
        case SGLaunchAnimationStyleGlass:
            return SGL(@"settings.launch_animation.style.glass", @"Glass");
        case SGLaunchAnimationStyleSpotifyDefault:
            return SGL(@"settings.launch_animation.style.spotify_default", @"Spotify default");
        case SGLaunchAnimationStyleLastPlayed:
            return SGL(@"settings.launch_animation.style.last_played", @"Last played");
        case SGLaunchAnimationStyleVinyl:
            return SGL(@"settings.launch_animation.style.vinyl", @"Vinyl");
        case SGLaunchAnimationStyleWaves:
            return SGL(@"settings.launch_animation.style.waves", @"Waves");
        case SGLaunchAnimationStyleDrops:
            return SGL(@"settings.launch_animation.style.drops", @"Drops");
        case SGLaunchAnimationStyleShuffle:
            return SGL(@"settings.launch_animation.style.shuffle", @"Shuffle");
        case SGLaunchAnimationStyleNone:
        default:
            return SGL(@"settings.launch_animation.style.none", @"None");
    }
}

NSString *SGLaunchAnimationStyleDetail(SGLaunchAnimationStyle style) {
    switch (SGLaunchAnimationSanitizeStyle(style)) {
        case SGLaunchAnimationStyleGlass:
            return SGL(@"settings.launch_animation.detail.glass", @"Frosted liquid-glass lens with a specular bloom");
        case SGLaunchAnimationStyleSpotifyDefault:
            return SGL(@"settings.launch_animation.detail.spotify_default", @"Classic Spotify green emblem pulse and fade");
        case SGLaunchAnimationStyleLastPlayed:
            return SGL(@"settings.launch_animation.detail.last_played", @"Blurred last-played album artwork dissolve");
        case SGLaunchAnimationStyleVinyl:
            return SGL(@"settings.launch_animation.detail.vinyl", @"Spinning vinyl record with your last-played cover");
        case SGLaunchAnimationStyleWaves:
            return SGL(@"settings.launch_animation.detail.waves", @"Concentric translucent accent waves");
        case SGLaunchAnimationStyleDrops:
            return SGL(@"settings.launch_animation.detail.drops", @"Liquid droplets and ripples radiating outward");
        case SGLaunchAnimationStyleShuffle:
            return SGL(@"settings.launch_animation.detail.shuffle", @"Picks a different animated style on each launch");
        case SGLaunchAnimationStyleNone:
        default:
            return SGL(@"settings.launch_animation.detail.none", @"Skip the launch animation for instant entry");
    }
}

NSString *SGLaunchAnimationStyleSymbol(SGLaunchAnimationStyle style) {
    switch (SGLaunchAnimationSanitizeStyle(style)) {
        case SGLaunchAnimationStyleGlass:
            return @"sparkles";
        case SGLaunchAnimationStyleSpotifyDefault:
            return @"dot.radiowaves.left.and.right";
        case SGLaunchAnimationStyleLastPlayed:
            return @"music.note.square.stack";
        case SGLaunchAnimationStyleVinyl:
            return @"opticaldisc";
        case SGLaunchAnimationStyleWaves:
            return @"water.waves";
        case SGLaunchAnimationStyleDrops:
            return @"drop.fill";
        case SGLaunchAnimationStyleShuffle:
            return @"shuffle";
        case SGLaunchAnimationStyleNone:
        default:
            return @"nosign";
    }
}

BOOL SGLaunchAnimationShouldPlayForLaunch(SGLaunchAnimationStyle style, BOOL reduceMotion, BOOL stockMode) {
    if (stockMode || reduceMotion) return NO;
    return SGLaunchAnimationSanitizeStyle(style) != SGLaunchAnimationStyleNone;
}

#pragma mark - Color & Fallback Drawing Helpers

static UIColor *srgbColor(NSInteger rgb, CGFloat alpha) {
    CGColorRef cg = CGColorCreateSRGB(((rgb >> 16) & 0xFF) / 255.0,
                                      ((rgb >> 8) & 0xFF) / 255.0,
                                      (rgb & 0xFF) / 255.0,
                                      alpha);
    UIColor *color = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    return color;
}

static UIColor *activeAccentColor(CGFloat alpha) {
    return srgbColor(SGAccentWashRGB(SGRedesignedUI()), alpha);
}

static UIImage *fallbackArtworkImage(UIColor *accent) {
    const CGFloat side = 240.0;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1.0;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGFloat h = 0, s = 0, b = 0, a = 0;
        [accent getHue:&h saturation:&s brightness:&b alpha:&a];
        UIColor *top = [UIColor colorWithHue:h saturation:MIN(1.0, s * 0.65) brightness:MAX(0.28, b * 0.55) alpha:1.0];
        UIColor *bottom = [UIColor colorWithHue:fmod(h + 0.08, 1.0) saturation:MIN(1.0, s * 0.55) brightness:0.10 alpha:1.0];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[(id)top.CGColor, (id)bottom.CGColor], NULL);
        CGContextDrawLinearGradient(context.CGContext, gradient, CGPointZero, CGPointMake(side, side), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);

        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:side * 0.34 weight:UIImageSymbolWeightMedium];
        UIImage *note = [[UIImage systemImageNamed:@"music.note" withConfiguration:cfg]
            imageWithTintColor:[UIColor colorWithWhite:1.0 alpha:0.62]
                 renderingMode:UIImageRenderingModeAlwaysOriginal];
        if (note) {
            [note drawAtPoint:CGPointMake((side - note.size.width) * 0.5, (side - note.size.height) * 0.5)];
        }
    }];
}

static UIView *centeredContainer(UIView *host, CGSize size) {
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
    view.center = CGPointMake(CGRectGetMidX(host.bounds), CGRectGetMidY(host.bounds));
    view.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                            UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    return view;
}

#pragma mark - Overlay View

@interface SGLaunchAnimationOverlayView : UIView
@property (nonatomic, readonly) SGLaunchAnimationStyle resolvedStyle;
@property (nonatomic, copy) dispatch_block_t onFinish;
@property (nonatomic, strong) NSTimer *safetyTimer;
@property (nonatomic) BOOL finished;
- (instancetype)initWithFrame:(CGRect)frame
                        style:(SGLaunchAnimationStyle)resolvedStyle
              artworkOverride:(UIImage *)artworkOverride
                 reduceMotion:(BOOL)reduceMotion;
- (NSTimeInterval)startAnimation;
- (void)finishAndCleanup;
@end

static __weak SGLaunchAnimationOverlayView *sg_activeOverlay;

@implementation SGLaunchAnimationOverlayView {
    CFRunLoopObserverRef _launchObserver;
    BOOL _reduceMotion;
    BOOL _reduceTransparency;
    UIImage *_artwork;
    UIColor *_accent;
    UIView *_backdropView;
    UIView *_heroView;
    UIView *_secondaryView;
    CAGradientLayer *_sheenLayer;
    NSArray<CAShapeLayer *> *_waveLayers;
    NSArray<UIView *> *_dropletViews;
}

- (instancetype)initWithFrame:(CGRect)frame
                        style:(SGLaunchAnimationStyle)resolvedStyle
              artworkOverride:(UIImage *)artworkOverride
                 reduceMotion:(BOOL)reduceMotion {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _resolvedStyle = resolvedStyle;
    _reduceMotion = reduceMotion;
    _reduceTransparency = UIAccessibilityIsReduceTransparencyEnabled();
    _artwork = artworkOverride;
    _accent = activeAccentColor(1.0);
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.clipsToBounds = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.backgroundColor = UIColor.clearColor;
    [self buildStyleHierarchy];
    return self;
}

- (void)dealloc {
    [self stopWatchingLaunch];
    [_safetyTimer invalidate];
}

- (void)buildStyleHierarchy {
    switch (_resolvedStyle) {
        case SGLaunchAnimationStyleGlass:
            [self buildGlassStyle];
            break;
        case SGLaunchAnimationStyleSpotifyDefault:
            [self buildSpotifyDefaultStyle];
            break;
        case SGLaunchAnimationStyleLastPlayed:
            [self buildLastPlayedStyle];
            break;
        case SGLaunchAnimationStyleVinyl:
            [self buildVinylStyle];
            break;
        case SGLaunchAnimationStyleWaves:
            [self buildWavesStyle];
            break;
        case SGLaunchAnimationStyleDrops:
            [self buildDropsStyle];
            break;
        case SGLaunchAnimationStyleNone:
        default:
            [self buildNonePreviewStyle];
            break;
    }
}

#pragma mark - Style 1: Glass

- (void)buildGlassStyle {
    if (_reduceTransparency) {
        _backdropView = [[UIView alloc] initWithFrame:self.bounds];
        _backdropView.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.96];
    } else {
        _backdropView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
        _backdropView.frame = self.bounds;
    }
    _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_backdropView];

    UIView *bloom = centeredContainer(self, CGSizeMake(210, 210));
    bloom.layer.cornerRadius = 105;
    bloom.backgroundColor = [_accent colorWithAlphaComponent:0.22];
    bloom.alpha = 0.65;
    [self addSubview:bloom];
    _secondaryView = bloom;

    UIView *lens = centeredContainer(self, CGSizeMake(112, 112));
    lens.layer.cornerRadius = 32;
    lens.clipsToBounds = YES;
    lens.layer.borderWidth = 1.0;
    lens.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.34].CGColor;
    if (_reduceTransparency) {
        lens.backgroundColor = [UIColor colorWithWhite:0.18 alpha:0.94];
    } else {
        UIVisualEffect *effect = SGGlassEffect() ?: [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark];
        UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:effect];
        glass.frame = lens.bounds;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [lens addSubview:glass];
        lens.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    }

    CAGradientLayer *sheen = [CAGradientLayer layer];
    sheen.frame = CGRectMake(-112, -24, 160, 160);
    sheen.colors = @[
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.42].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
    ];
    sheen.startPoint = CGPointMake(0.0, 0.2);
    sheen.endPoint = CGPointMake(1.0, 0.8);
    [lens.layer addSublayer:sheen];
    _sheenLayer = sheen;

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:40 weight:UIImageSymbolWeightMedium];
    UIImageView *glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"waveform" withConfiguration:cfg]];
    glyph.tintColor = [UIColor colorWithWhite:1.0 alpha:0.92];
    glyph.contentMode = UIViewContentModeCenter;
    glyph.frame = lens.bounds;
    [lens addSubview:glyph];

    [self addSubview:lens];
    _heroView = lens;
}

#pragma mark - Style 2: Spotify Default

- (void)buildSpotifyDefaultStyle {
    UIColor *charcoal = srgbColor(0x121212, 1.0);
    UIColor *spotifyGreen = srgbColor(SGSpotifyGreen, 1.0);

    _backdropView = [[UIView alloc] initWithFrame:self.bounds];
    _backdropView.backgroundColor = charcoal;
    _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_backdropView];

    UIView *halo = centeredContainer(self, CGSizeMake(96, 96));
    halo.layer.cornerRadius = 48;
    halo.layer.borderWidth = 2.5;
    halo.layer.borderColor = [spotifyGreen colorWithAlphaComponent:0.55].CGColor;
    [self addSubview:halo];
    _secondaryView = halo;

    UIView *disc = centeredContainer(self, CGSizeMake(96, 96));
    disc.layer.cornerRadius = 48;
    disc.backgroundColor = spotifyGreen;

    CAShapeLayer *waves = [CAShapeLayer layer];
    waves.frame = disc.bounds;
    waves.fillColor = UIColor.clearColor.CGColor;
    waves.strokeColor = charcoal.CGColor;
    waves.lineCap = kCALineCapRound;
    waves.lineWidth = 6.2;

    UIBezierPath *arc1 = [UIBezierPath bezierPath];
    [arc1 moveToPoint:CGPointMake(22, 36)];
    [arc1 addQuadCurveToPoint:CGPointMake(76, 40) controlPoint:CGPointMake(50, 27)];

    UIBezierPath *arc2 = [UIBezierPath bezierPath];
    [arc2 moveToPoint:CGPointMake(26, 51)];
    [arc2 addQuadCurveToPoint:CGPointMake(71, 54) controlPoint:CGPointMake(49, 44)];

    UIBezierPath *arc3 = [UIBezierPath bezierPath];
    [arc3 moveToPoint:CGPointMake(31, 65)];
    [arc3 addQuadCurveToPoint:CGPointMake(65, 67) controlPoint:CGPointMake(48, 60)];

    [arc1 appendPath:arc2];
    [arc1 appendPath:arc3];
    waves.path = arc1.CGPath;
    [disc.layer addSublayer:waves];

    [self addSubview:disc];
    _heroView = disc;
}

#pragma mark - Style 3: Last Played

- (void)buildLastPlayedStyle {
    UIImage *cover = _artwork ?: SGLaunchArtworkMemoryImage() ?: fallbackArtworkImage(_accent);

    UIView *ambient = [[UIView alloc] initWithFrame:self.bounds];
    ambient.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    ambient.backgroundColor = srgbColor(0x0E0E10, 1.0);

    UIImageView *bgArt = [[UIImageView alloc] initWithFrame:ambient.bounds];
    bgArt.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    bgArt.contentMode = UIViewContentModeScaleAspectFill;
    bgArt.image = cover;
    bgArt.alpha = _reduceTransparency ? 0.25 : 0.72;
    [ambient addSubview:bgArt];

    if (!_reduceTransparency) {
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
        blur.frame = ambient.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [ambient addSubview:blur];
    }
    UIView *scrim = [[UIView alloc] initWithFrame:ambient.bounds];
    scrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scrim.backgroundColor = [UIColor colorWithWhite:0.0 alpha:_reduceTransparency ? 0.55 : 0.34];
    [ambient addSubview:scrim];
    [self addSubview:ambient];
    _backdropView = ambient;

    UIView *cardWrapper = centeredContainer(self, CGSizeMake(156, 156));
    cardWrapper.layer.shadowColor = UIColor.blackColor.CGColor;
    cardWrapper.layer.shadowOpacity = 0.45;
    cardWrapper.layer.shadowRadius = 22;
    cardWrapper.layer.shadowOffset = CGSizeMake(0, 10);

    UIImageView *card = [[UIImageView alloc] initWithFrame:cardWrapper.bounds];
    card.contentMode = UIViewContentModeScaleAspectFill;
    card.image = cover;
    card.clipsToBounds = YES;
    card.layer.cornerRadius = 24;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.24].CGColor;
    [cardWrapper addSubview:card];

    [self addSubview:cardWrapper];
    _heroView = cardWrapper;
}

#pragma mark - Style 4: Vinyl

- (void)buildVinylStyle {
    _backdropView = [[UIView alloc] initWithFrame:self.bounds];
    _backdropView.backgroundColor = srgbColor(0x0D0D0F, 1.0);
    _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_backdropView];

    UIView *glow = centeredContainer(self, CGSizeMake(248, 248));
    glow.layer.cornerRadius = 124;
    glow.backgroundColor = [_accent colorWithAlphaComponent:0.14];
    [self addSubview:glow];
    _secondaryView = glow;

    const CGFloat diameter = 208.0;
    UIView *record = centeredContainer(self, CGSizeMake(diameter, diameter));
    record.layer.cornerRadius = diameter * 0.5;
    record.clipsToBounds = YES;
    record.backgroundColor = srgbColor(0x111114, 1.0);
    record.layer.borderWidth = 1.0;
    record.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;

    // Procedural concentric micro-grooves.
    CGPoint center = CGPointMake(diameter * 0.5, diameter * 0.5);
    for (CGFloat radius = 46.0; radius <= 98.0; radius += 5.0) {
        CAShapeLayer *groove = [CAShapeLayer layer];
        groove.frame = record.bounds;
        groove.fillColor = UIColor.clearColor.CGColor;
        groove.strokeColor = [UIColor colorWithWhite:1.0 alpha:((NSInteger)radius % 10 == 0) ? 0.10 : 0.055].CGColor;
        groove.lineWidth = 0.75;
        groove.path = [UIBezierPath bezierPathWithArcCenter:center radius:radius startAngle:0 endAngle:(CGFloat)(M_PI * 2.0) clockwise:YES].CGPath;
        [record.layer addSublayer:groove];
    }

    // Diagonal metallic specular reflection across the grooves.
    CAGradientLayer *sheen = [CAGradientLayer layer];
    sheen.frame = record.bounds;
    sheen.colors = @[
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.15].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.11].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
    ];
    sheen.locations = @[@0.0, @0.24, @0.5, @0.76, @1.0];
    sheen.startPoint = CGPointMake(0.0, 0.0);
    sheen.endPoint = CGPointMake(1.0, 1.0);
    [record.layer addSublayer:sheen];

    // Center label with cached artwork or Retrine accent emblem.
    const CGFloat labelSize = 80.0;
    UIImage *cover = _artwork ?: SGLaunchArtworkMemoryImage();
    UIView *label = [[UIView alloc] initWithFrame:CGRectMake((diameter - labelSize) * 0.5, (diameter - labelSize) * 0.5, labelSize, labelSize)];
    label.layer.cornerRadius = labelSize * 0.5;
    label.clipsToBounds = YES;
    label.layer.borderWidth = 1.0;
    label.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
    if (cover) {
        UIImageView *art = [[UIImageView alloc] initWithFrame:label.bounds];
        art.contentMode = UIViewContentModeScaleAspectFill;
        art.image = cover;
        [label addSubview:art];
    } else {
        label.backgroundColor = [_accent colorWithAlphaComponent:0.85];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold];
        UIImageView *note = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note" withConfiguration:cfg]];
        note.tintColor = [UIColor colorWithWhite:0.08 alpha:0.82];
        note.contentMode = UIViewContentModeCenter;
        note.frame = label.bounds;
        [label addSubview:note];
    }
    [record addSubview:label];

    UIView *spindle = [[UIView alloc] initWithFrame:CGRectMake((diameter - 10) * 0.5, (diameter - 10) * 0.5, 10, 10)];
    spindle.layer.cornerRadius = 5;
    spindle.backgroundColor = srgbColor(0x0D0D0F, 1.0);
    spindle.layer.borderWidth = 1.0;
    spindle.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
    [record addSubview:spindle];

    [self addSubview:record];
    _heroView = record;
}

#pragma mark - Style 5: Waves

- (void)buildWavesStyle {
    _backdropView = [[UIView alloc] initWithFrame:self.bounds];
    _backdropView.backgroundColor = srgbColor(0x0B0C0F, _reduceTransparency ? 1.0 : 0.94);
    _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_backdropView];

    UIView *stage = centeredContainer(self, CGSizeMake(120, 120));
    NSMutableArray<CAShapeLayer *> *rings = [NSMutableArray arrayWithCapacity:4];
    const CGFloat widths[4] = { 3.0, 2.4, 2.0, 1.6 };
    const CGFloat alphas[4] = { 0.85, 0.68, 0.52, 0.38 };
    for (NSInteger i = 0; i < 4; i++) {
        CAShapeLayer *ring = [CAShapeLayer layer];
        ring.bounds = CGRectMake(0, 0, 96, 96);
        ring.position = CGPointMake(60, 60);
        ring.fillColor = UIColor.clearColor.CGColor;
        ring.strokeColor = [_accent colorWithAlphaComponent:alphas[i]].CGColor;
        ring.lineWidth = widths[i];
        ring.path = [UIBezierPath bezierPathWithOvalInRect:ring.bounds].CGPath;
        if (_reduceMotion) {
            CGFloat scale = 0.55 + i * 0.42;
            ring.transform = CATransform3DMakeScale(scale, scale, 1.0);
        } else {
            ring.opacity = 0.0;
        }
        [stage.layer addSublayer:ring];
        [rings addObject:ring];
    }
    _waveLayers = rings;

    UIView *core = [[UIView alloc] initWithFrame:CGRectMake(50, 50, 20, 20)];
    core.layer.cornerRadius = 10;
    core.backgroundColor = _accent;
    [stage addSubview:core];
    _secondaryView = core;

    [self addSubview:stage];
    _heroView = stage;
}

#pragma mark - Style 6: Drops

- (void)buildDropsStyle {
    _backdropView = [[UIView alloc] initWithFrame:self.bounds];
    _backdropView.backgroundColor = srgbColor(0x0A0D12, _reduceTransparency ? 1.0 : 0.94);
    _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_backdropView];

    UIView *stage = centeredContainer(self, CGSizeMake(240, 240));
    NSMutableArray<CAShapeLayer *> *ripples = [NSMutableArray arrayWithCapacity:2];
    for (NSInteger i = 0; i < 2; i++) {
        CAShapeLayer *ripple = [CAShapeLayer layer];
        ripple.bounds = CGRectMake(0, 0, 96, 96);
        ripple.position = CGPointMake(120, 120);
        ripple.fillColor = UIColor.clearColor.CGColor;
        ripple.strokeColor = [_accent colorWithAlphaComponent:0.55 - i * 0.18].CGColor;
        ripple.lineWidth = 2.0;
        ripple.path = [UIBezierPath bezierPathWithOvalInRect:ripple.bounds].CGPath;
        if (_reduceMotion) {
            CGFloat s = 1.0 + i * 0.55;
            ripple.transform = CATransform3DMakeScale(s, s, 1.0);
        } else {
            ripple.opacity = 0.0;
        }
        [stage.layer addSublayer:ripple];
        [ripples addObject:ripple];
    }
    _waveLayers = ripples;

    static const CGFloat sizes[6] = { 46, 30, 26, 32, 24, 28 };
    static const CGFloat staticRadii[6] = { 0.0, 52.0, 48.0, 56.0, 46.0, 50.0 };
    NSMutableArray<UIView *> *drops = [NSMutableArray arrayWithCapacity:6];
    for (NSInteger i = 0; i < 6; i++) {
        CGFloat d = sizes[i];
        UIView *drop = [[UIView alloc] initWithFrame:CGRectMake(0, 0, d, d)];
        CGFloat r = _reduceMotion ? staticRadii[i] : 0.0;
        drop.center = CGPointMake(120 + cos(kSGDropAngles[i]) * r, 120 + sin(kSGDropAngles[i]) * r);
        drop.layer.cornerRadius = d * 0.5;
        drop.backgroundColor = [_accent colorWithAlphaComponent:(i == 0) ? 0.52 : 0.38];
        drop.layer.borderWidth = 1.0;
        drop.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.42].CGColor;

        UIView *glint = [[UIView alloc] initWithFrame:CGRectMake(d * 0.24, d * 0.20, d * 0.22, d * 0.22)];
        glint.layer.cornerRadius = d * 0.11;
        glint.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.65];
        [drop addSubview:glint];

        [stage addSubview:drop];
        [drops addObject:drop];
    }
    _dropletViews = drops;
    [self addSubview:stage];
    _heroView = stage;
}

#pragma mark - Style 0: None (Preview Indicator Only)

- (void)buildNonePreviewStyle {
    UIView *pill = centeredContainer(self, CGSizeMake(228, 46));
    pill.layer.cornerRadius = 23;
    pill.clipsToBounds = YES;
    pill.layer.borderWidth = 0.75;
    pill.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    if (_reduceTransparency) {
        pill.backgroundColor = [UIColor colorWithWhite:0.14 alpha:0.95];
    } else {
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
        blur.frame = pill.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [pill addSubview:blur];
    }

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectInset(pill.bounds, 16, 0)];
    label.text = SGL(@"settings.launch_animation.preview_none", @"No launch animation");
    label.textColor = [UIColor colorWithWhite:1.0 alpha:0.90];
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    label.textAlignment = NSTextAlignmentCenter;
    [pill addSubview:label];

    [self addSubview:pill];
    _heroView = pill;
}

#pragma mark - Animation Playback

- (NSTimeInterval)startAnimation {
    __weak typeof(self) weakSelf = self;
    NSTimeInterval duration = 0.0;

    if (_reduceMotion || _resolvedStyle == SGLaunchAnimationStyleNone) {
        duration = kSGReduceMotionPreviewDuration;
        self.alpha = 0.0;
        [UIView animateWithDuration:duration * 0.35 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.alpha = 1.0;
        } completion:^(BOOL finished) {
            [UIView animateWithDuration:duration * 0.45 delay:duration * 0.20 options:UIViewAnimationOptionCurveEaseIn animations:^{
                self.alpha = 0.0;
            } completion:^(BOOL done) {
                [weakSelf finishAndCleanup];
            }];
        }];
    } else {
        switch (_resolvedStyle) {
            case SGLaunchAnimationStyleGlass:
                duration = [self runGlassAnimation];
                break;
            case SGLaunchAnimationStyleSpotifyDefault:
                duration = [self runSpotifyDefaultAnimation];
                break;
            case SGLaunchAnimationStyleLastPlayed:
                duration = [self runLastPlayedAnimation];
                break;
            case SGLaunchAnimationStyleVinyl:
                duration = [self runVinylAnimation];
                break;
            case SGLaunchAnimationStyleWaves:
                duration = [self runWavesAnimation];
                break;
            case SGLaunchAnimationStyleDrops:
                duration = [self runDropsAnimation];
                break;
            default:
                duration = kSGReduceMotionPreviewDuration;
                [self finishAndCleanup];
                break;
        }
    }

    [self armCleanupAfter:duration];
    return duration;
}

- (void)armCleanupAfter:(NSTimeInterval)duration {
    [self.safetyTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.safetyTimer = [NSTimer timerWithTimeInterval:(duration + kSGSafetyCleanupMargin) repeats:NO block:^(NSTimer *timer) {
        [weakSelf finishAndCleanup];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.safetyTimer forMode:NSRunLoopCommonModes];
}

- (NSTimeInterval)runGlassAnimation {
    __weak typeof(self) weakSelf = self;
    _heroView.transform = CGAffineTransformMakeScale(0.84, 0.84);
    _secondaryView.transform = CGAffineTransformMakeScale(0.75, 0.75);

    CABasicAnimation *sweep = [CABasicAnimation animationWithKeyPath:@"position.x"];
    sweep.fromValue = @(-50.0);
    sweep.toValue = @(190.0);
    sweep.duration = 0.56;
    sweep.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [_sheenLayer addAnimation:sweep forKey:@"sg.glass.sheen"];

    [UIView animateWithDuration:0.30 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self->_heroView.transform = CGAffineTransformMakeScale(1.04, 1.04);
        self->_secondaryView.transform = CGAffineTransformMakeScale(1.18, 1.18);
        self->_secondaryView.alpha = 0.85;
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.42 delay:0.03 options:UIViewAnimationOptionCurveEaseInOut animations:^{
            self->_heroView.transform = CGAffineTransformMakeScale(1.30, 1.30);
            self->_secondaryView.transform = CGAffineTransformMakeScale(1.65, 1.65);
            self.alpha = 0.0;
        } completion:^(BOOL done) {
            [weakSelf finishAndCleanup];
        }];
    }];
    return 0.75;
}

- (NSTimeInterval)runSpotifyDefaultAnimation {
    __weak typeof(self) weakSelf = self;
    _heroView.transform = CGAffineTransformMakeScale(0.86, 0.86);
    [UIView animateWithDuration:0.26 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self->_heroView.transform = CGAffineTransformMakeScale(1.06, 1.06);
        self->_secondaryView.transform = CGAffineTransformMakeScale(1.68, 1.68);
        self->_secondaryView.alpha = 0.0;
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.36 delay:0.04 options:UIViewAnimationOptionCurveEaseInOut animations:^{
            self->_heroView.transform = CGAffineTransformMakeScale(1.24, 1.24);
            self.alpha = 0.0;
        } completion:^(BOOL done) {
            [weakSelf finishAndCleanup];
        }];
    }];
    return 0.66;
}

- (NSTimeInterval)runLastPlayedAnimation {
    __weak typeof(self) weakSelf = self;
    _heroView.transform = CGAffineTransformMakeScale(0.90, 0.90);
    [UIView animateWithDuration:0.32 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self->_heroView.transform = CGAffineTransformMakeScale(1.02, 1.02);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.44 delay:0.04 options:UIViewAnimationOptionCurveEaseInOut animations:^{
            self->_heroView.transform = CGAffineTransformMakeScale(1.18, 1.18);
            self.alpha = 0.0;
        } completion:^(BOOL done) {
            [weakSelf finishAndCleanup];
        }];
    }];
    return 0.80;
}

- (NSTimeInterval)runVinylAnimation {
    __weak typeof(self) weakSelf = self;
    _heroView.transform = CGAffineTransformMakeScale(0.92, 0.92);

    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = @(0.0);
    spin.toValue = @(M_PI * 2.5);
    spin.duration = 0.82;
    spin.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    spin.fillMode = kCAFillModeForwards;
    spin.removedOnCompletion = NO;
    [_heroView.layer addAnimation:spin forKey:@"sg.vinyl.spin"];

    [UIView animateWithDuration:0.34 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self->_heroView.transform = CGAffineTransformMakeScale(1.02, 1.02);
        self->_secondaryView.transform = CGAffineTransformMakeScale(1.12, 1.12);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.46 delay:0.02 options:UIViewAnimationOptionCurveEaseInOut animations:^{
            self->_heroView.center = CGPointMake(self->_heroView.center.x, self->_heroView.center.y - 28.0);
            self->_heroView.transform = CGAffineTransformMakeScale(1.10, 1.10);
            self.alpha = 0.0;
        } completion:^(BOOL done) {
            [weakSelf finishAndCleanup];
        }];
    }];
    return 0.82;
}

- (NSTimeInterval)runWavesAnimation {
    __weak typeof(self) weakSelf = self;
    CFTimeInterval now = CACurrentMediaTime();
    [_waveLayers enumerateObjectsUsingBlock:^(CAShapeLayer *ring, NSUInteger idx, BOOL *stop) {
        CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        scale.fromValue = @(0.35);
        scale.toValue = @(3.1);

        CAKeyframeAnimation *opacity = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        opacity.values = @[@0.0, @0.80, @0.0];
        opacity.keyTimes = @[@0.0, @0.22, @1.0];

        CAAnimationGroup *group = [CAAnimationGroup animation];
        group.animations = @[scale, opacity];
        group.beginTime = now + idx * 0.09;
        group.duration = 0.56;
        group.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        group.fillMode = kCAFillModeBoth;
        group.removedOnCompletion = NO;
        [ring addAnimation:group forKey:@"sg.waves.ring"];
    }];

    [UIView animateWithDuration:0.34 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self->_secondaryView.transform = CGAffineTransformMakeScale(1.45, 1.45);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.46 delay:0.02 options:UIViewAnimationOptionCurveEaseInOut animations:^{
            self->_secondaryView.transform = CGAffineTransformMakeScale(0.2, 0.2);
            self.alpha = 0.0;
        } completion:^(BOOL done) {
            [weakSelf finishAndCleanup];
        }];
    }];
    return 0.82;
}

- (NSTimeInterval)runDropsAnimation {
    __weak typeof(self) weakSelf = self;
    CFTimeInterval now = CACurrentMediaTime();
    [_waveLayers enumerateObjectsUsingBlock:^(CAShapeLayer *ripple, NSUInteger idx, BOOL *stop) {
        CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        scale.fromValue = @(0.42);
        scale.toValue = @(2.55);

        CAKeyframeAnimation *opacity = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        opacity.values = @[@0.0, @0.65, @0.0];
        opacity.keyTimes = @[@0.0, @0.25, @1.0];

        CAAnimationGroup *group = [CAAnimationGroup animation];
        group.animations = @[scale, opacity];
        group.beginTime = now + idx * 0.14;
        group.duration = 0.62;
        group.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        group.fillMode = kCAFillModeBoth;
        group.removedOnCompletion = NO;
        [ripple addAnimation:group forKey:@"sg.drops.ripple"];
    }];

    [UIView animateWithDuration:0.42 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        [self->_dropletViews enumerateObjectsUsingBlock:^(UIView *drop, NSUInteger idx, BOOL *stop) {
            if (idx == 0) {
                drop.transform = CGAffineTransformMakeScale(0.76, 0.76);
            } else {
                drop.center = CGPointMake(120 + cos(kSGDropAngles[idx]) * kSGDropDistances[idx],
                                          120 + sin(kSGDropAngles[idx]) * kSGDropDistances[idx]);
                drop.transform = CGAffineTransformMakeScale(1.18, 1.18);
            }
        }];
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.38 delay:0.02 options:UIViewAnimationOptionCurveEaseInOut animations:^{
            [self->_dropletViews enumerateObjectsUsingBlock:^(UIView *drop, NSUInteger idx, BOOL *stop) {
                if (idx == 0) {
                    drop.transform = CGAffineTransformMakeScale(1.42, 1.42);
                } else {
                    drop.center = CGPointMake(120 + cos(kSGDropAngles[idx]) * (kSGDropDistances[idx] + 24.0),
                                              120 + sin(kSGDropAngles[idx]) * (kSGDropDistances[idx] + 24.0));
                    drop.transform = CGAffineTransformMakeScale(1.45, 1.45);
                }
            }];
            self.alpha = 0.0;
        } completion:^(BOOL done) {
            [weakSelf finishAndCleanup];
        }];
    }];
    return 0.82;
}

- (void)hideLaunchLogo {
    Class launch = NSClassFromString(@"ContainerUI_RootUIInternalImpl.LaunchViewController");
    for (UIViewController *child in self.window.rootViewController.childViewControllers) {
        if (![child isKindOfClass:launch]) continue;
        for (UIView *view in child.viewIfLoaded.subviews) {
            if ([view isKindOfClass:UIImageView.class] && !view.hidden) view.hidden = YES;
        }
    }
}

- (void)watchLaunch {
    // Spotify can attach the root, child or bitmap on separate turns. Check before
    // Core Animation commits each turn, including while the overlay fades out.
    __weak typeof(self) weakSelf = self;
    _launchObserver = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeWaiting | kCFRunLoopExit,
        true, 0, ^(CFRunLoopObserverRef observer, CFRunLoopActivity activity) {
            [weakSelf hideLaunchLogo];
        });
    CFRunLoopAddObserver(CFRunLoopGetMain(), _launchObserver, kCFRunLoopCommonModes);
    [self hideLaunchLogo];
}

- (void)stopWatchingLaunch {
    if (!_launchObserver) return;
    CFRunLoopObserverInvalidate(_launchObserver);
    CFRelease(_launchObserver);
    _launchObserver = NULL;
}

- (void)finishAndCleanup {
    if (self.finished) return;
    self.finished = YES;
    if (_launchObserver) {
        [self stopWatchingLaunch];
        [self hideLaunchLogo];
    }
    [self.safetyTimer invalidate];
    self.safetyTimer = nil;
    [self.layer removeAllAnimations];
    for (CALayer *layer in _waveLayers) [layer removeAllAnimations];
    [_sheenLayer removeAllAnimations];
    [_heroView.layer removeAllAnimations];
    if (sg_activeOverlay == self) sg_activeOverlay = nil;
    [self removeFromSuperview];
    dispatch_block_t callback = self.onFinish;
    self.onFinish = nil;
    if (callback) callback();
}

@end

#pragma mark - Presentation & Cold-Launch Lifecycle

void SGLaunchAnimationDismissActive(void) {
    SGLaunchAnimationOverlayView *current = sg_activeOverlay;
    if (current) [current finishAndCleanup];
}

static void startColdLaunch(SGLaunchAnimationOverlayView *overlay) {
    [overlay watchLaunch];

    UIView *handoff = [[UIView alloc] initWithFrame:overlay.bounds];
    handoff.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    handoff.backgroundColor = srgbColor(0x121212, 1.0);
    [overlay addSubview:handoff];
    [overlay armCleanupAfter:kSGLaunchScreenDissolve];
    [UIView animateWithDuration:kSGLaunchScreenDissolve animations:^{
        handoff.backgroundColor = UIColor.blackColor;
    } completion:^(BOOL finished) {
        [handoff removeFromSuperview];
        if (!overlay.finished) [overlay startAnimation];
    }];
}

UIView *SGLaunchAnimationPresentOnWindow(UIWindow *window,
                                         SGLaunchAnimationStyle style,
                                         BOOL isPreview,
                                         UIImage *artworkOverride,
                                         dispatch_block_t completion) {
    if (!window) {
        if (completion) completion();
        return nil;
    }
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    if (!isPreview && !SGLaunchAnimationShouldPlayForLaunch(style, reduceMotion, SGHidden(SGKeyStock))) {
        if (completion) completion();
        return nil;
    }

    SGLaunchAnimationDismissActive();
    SGLaunchAnimationStyle resolved = SGLaunchAnimationResolveStyle(style, nil);
    SGLaunchAnimationOverlayView *overlay = [[SGLaunchAnimationOverlayView alloc] initWithFrame:window.bounds
                                                                                          style:resolved
                                                                                artworkOverride:artworkOverride
                                                                                   reduceMotion:reduceMotion];
    overlay.onFinish = completion;
    sg_activeOverlay = overlay;
    [window addSubview:overlay];
    [window bringSubviewToFront:overlay];
    if (isPreview) [overlay startAnimation];
    else startColdLaunch(overlay);
    return overlay;
}

static BOOL sg_coldLaunchConsumed;
static NSMutableArray<id> *sg_coldLaunchTokens;

static void stopColdLaunchObservers(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (id token in sg_coldLaunchTokens) {
        [center removeObserver:token];
    }
    sg_coldLaunchTokens = nil;
}

BOOL SGLaunchAnimationTriggerColdLaunchIfNeeded(UIWindow *window) {
    if (sg_coldLaunchConsumed) return NO;
    if (!window) return NO;
    Class mainWindow = NSClassFromString(@"ContainerUI_RootUIInternalImpl.MainWindow");
    if (mainWindow && ![window isKindOfClass:mainWindow]) return NO;
    sg_coldLaunchConsumed = YES;
    stopColdLaunchObservers();
    SGLaunchAnimationStyle style = SGLaunchAnimationCurrentStyle();
    UIView *overlay = SGLaunchAnimationPresentOnWindow(window, style, NO, nil, nil);
    return overlay != nil;
}

__attribute__((constructor)) static void sg_installLaunchAnimationObserver(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    sg_coldLaunchTokens = [NSMutableArray arrayWithCapacity:3];
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification,
                                      UISceneDidActivateNotification,
                                      UIWindowDidBecomeKeyNotification]) {
        id token = [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (sg_coldLaunchConsumed) return;
            void (^attempt)(void) = ^{
                if (sg_coldLaunchConsumed) return;
                UIWindow *target = [note.object isKindOfClass:UIWindow.class] ? (UIWindow *)note.object : SGAppWindow();
                if (!target) target = SGAppWindow();
                if (target && !target.hidden && target.windowLevel == UIWindowLevelNormal) {
                    SGLaunchAnimationTriggerColdLaunchIfNeeded(target);
                }
            };
            if (NSThread.isMainThread) attempt();
            else dispatch_async(dispatch_get_main_queue(), attempt);
        }];
        [sg_coldLaunchTokens addObject:token];
    }
}
