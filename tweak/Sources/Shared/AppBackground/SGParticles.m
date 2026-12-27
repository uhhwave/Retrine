#import "SGParticles.h"
#import "Core/SGPowerMode.h"
#import "Core/SGTopController.h"
#import "Settings/SGModPage.h"

typedef struct {
    NSInteger rgb;
    CGFloat diameter, births, verticalVelocity, spread, spin;
} ParticleStyle;

static const ParticleStyle styles[SGParticleCount] = {
    [SGParticleSakura] = {0xFFACC9, 15,  5,   63, .52, 1.8},
    [SGParticleSnow]   = {0xEBF6FF, 10,  9,   47, .32,  .6},
    [SGParticleGalaxy] = {0xCAD0FF, 11, 14,   -6,  M_PI, .3},
    [SGParticleNature] = {0x81DC82, 18,  4,   39, .85, 1.2},
    [SGParticleMagic]  = {0xC07AFF, 24, 10,  -28, .88,  .4},
    [SGParticleFire]   = {0xFF812D, 14, 16, -105, .42,  .9},
    [SGParticleRain]   = {0x85C6FF, 25, 36,  440, .03,   0},
    [SGParticleAurora] = {0x51FFCF, 76,  5,  -16, 1.4, .28},
};

NSInteger SGParticleValue(SGParticleRange range) {
    NSInteger value = SGInt(range.key, range.initial);
    return MIN(range.maximum, MAX(range.minimum, value));
}

SGParticlePreset SGParticleSelection(void) {
    NSInteger preset = SGInt(SGKeyParticlePreset, SGParticleSakura);
    return preset >= 0 && preset < SGParticleCount ? preset : SGParticleSakura;
}

NSInteger SGParticleColor(void) {
    NSInteger rgb = styles[SGParticleSelection()].rgb;
    if (SGHidden(SGKeyParticleCustom)) rgb = SGInt(SGKeyParticleRGB, rgb);
    return MIN(0xFFFFFF, MAX(0, rgb));
}

CGFloat SGParticleMotionPolicy(BOOL reduce, BOOL lowPower, NSProcessInfoThermalState thermal, BOOL optimized) {
    if (reduce || lowPower || optimized || thermal >= NSProcessInfoThermalStateSerious) return 0;
    return thermal == NSProcessInfoThermalStateFair ? .5 : 1;
}

static CGImageRef sprite(SGParticlePreset preset) {
    static UIImage *cache[SGParticleCount];
    if (cache[preset]) return cache[preset].CGImage;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64, 64) format:format];
    cache[preset] = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef c = context.CGContext;
        CGContextTranslateCTM(c, 32, 32);
        CGContextSetGrayFillColor(c, 1, 1);
        CGContextSetGrayStrokeColor(c, 1, .85);
        CGContextSetLineCap(c, kCGLineCapRound);
        if (preset == SGParticleSakura || preset == SGParticleNature) {
            CGContextMoveToPoint(c, 0, 29);
            CGContextAddCurveToPoint(c, -26, 7, -28, -28, -7, -29);
            CGContextAddLineToPoint(c, 0, preset == SGParticleSakura ? -20 : -31);
            CGContextAddLineToPoint(c, 7, -29);
            CGContextAddCurveToPoint(c, 28, -28, 26, 7, 0, 29);
            CGContextFillPath(c);
            CGContextSetBlendMode(c, kCGBlendModeDestinationOut);
            CGContextSetGrayStrokeColor(c, 1, .4);
            CGContextSetLineWidth(c, 3);
            CGContextMoveToPoint(c, 0, 28);
            CGContextAddQuadCurveToPoint(c, -5, 12, 0, -10);
            CGContextStrokePath(c);
        } else if (preset == SGParticleSnow) {
            CGContextSetLineWidth(c, 5);
            for (int i = 0; i < 6; i++) {
                CGContextMoveToPoint(c, 0, 0);
                CGContextAddLineToPoint(c, 0, 28);
                CGContextMoveToPoint(c, -7, 22);
                CGContextAddLineToPoint(c, 0, 15);
                CGContextAddLineToPoint(c, 7, 22);
                CGContextStrokePath(c);
                CGContextRotateCTM(c, M_PI / 3);
            }
        } else if (preset == SGParticleRain) {
            CGContextSetLineWidth(c, 3);
            CGContextMoveToPoint(c, 5, -30);
            CGContextAddLineToPoint(c, -5, 30);
            CGContextStrokePath(c);
        } else {
            if (preset == SGParticleAurora) CGContextScaleCTM(c, .36, 1);
            if (preset == SGParticleFire) CGContextScaleCTM(c, .58, 1);
            CGColorSpaceRef space = CGColorSpaceCreateDeviceGray();
            CGFloat stops[] = {1, 1, 1, .32, 1, 0};
            CGGradientRef glow = CGGradientCreateWithColorComponents(space, stops, NULL, 3);
            CGContextDrawRadialGradient(c, glow, CGPointZero, 0, CGPointZero, 32, 0);
            CGGradientRelease(glow);
            CGColorSpaceRelease(space);
            if (preset == SGParticleGalaxy) {
                for (int i = 0; i < 4; i++) {
                    CGContextMoveToPoint(c, -5, 0);
                    CGContextAddLineToPoint(c, 0, 31);
                    CGContextAddLineToPoint(c, 5, 0);
                    CGContextFillPath(c);
                    CGContextRotateCTM(c, M_PI_2);
                }
            } else if (preset != SGParticleAurora) {
                CGContextFillEllipseInRect(c, CGRectMake(-6, -6, 12, 12));
            }
        }
    }];
    return cache[preset].CGImage;
}

CAEmitterLayer *SGParticleEmitter(CGSize size, CGFloat policy) {
    SGParticlePreset preset = SGParticleSelection();
    ParticleStyle style = styles[preset];
    CGFloat speed = SGParticleValue(SGParticleSpeed) / 100.;
    BOOL field = preset == SGParticleGalaxy || preset == SGParticleAurora || preset == SGParticleMagic;
    BOOL rain = preset == SGParticleRain;
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    CGImageRef image = sprite(preset);
    cell.contents = (__bridge id)image;
    cell.color = SGColorRGB(SGParticleColor()).CGColor;
    cell.scale = style.diameter / CGImageGetWidth(image) * SGParticleValue(SGParticleSize) / 100.;
    cell.scaleRange = cell.scale * (preset == SGParticleGalaxy ? .85 : .45);
    cell.velocity = fabs(style.verticalVelocity);
    cell.velocityRange = cell.velocity * .2;
    cell.emissionLongitude = copysign(M_PI_2, style.verticalVelocity) + (rain ? .165 : 0);
    cell.emissionRange = style.spread;
    cell.spinRange = style.spin;
    cell.lifetime = field ? 4 : MIN(24, size.height * 1.25 / cell.velocity);
    cell.birthRate = MIN(60, style.births * SGParticleValue(SGParticleDensity) / 100.) * policy;
    if (field || preset == SGParticleFire) cell.alphaSpeed = -1 / cell.lifetime;
    CAEmitterLayer *layer = [CAEmitterLayer layer];
    layer.frame = (CGRect){CGPointZero, size};
    // Backdating a fresh layer doesn't guarantee that iOS simulates a full page of prior travel.
    layer.emitterShape = kCAEmitterLayerRectangle;
    layer.emitterMode = kCAEmitterLayerVolume;
    layer.emitterSize = CGSizeMake(size.width * (rain ? 1.4 : 1.1), size.height);
    layer.emitterPosition = CGPointMake(size.width / 2, size.height / 2);
    layer.opacity = SGParticleValue(SGParticleOpacity) / 100.;
    layer.speed = speed;
    layer.beginTime = CACurrentMediaTime();
    layer.timeOffset = cell.lifetime;
    NSMutableArray *cells = [NSMutableArray arrayWithObject:cell];
    if (preset == SGParticleAurora && !SGHidden(SGKeyParticleCustom)) {
        cell.birthRate /= 3;
        for (NSNumber *rgb in @[@0x90A2FF, @0xF078FF]) {
            CAEmitterCell *band = [cell copy];
            band.color = SGColorRGB(rgb.integerValue).CGColor;
            [cells addObject:band];
        }
    }
    layer.emitterCells = cells;
    if (preset == SGParticleSakura || preset == SGParticleGalaxy) {
        BOOL sway = preset == SGParticleSakura;
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:sway ? @"transform.translation.x" : @"opacity"];
        pulse.fromValue = sway ? @(-9) : @(layer.opacity * .45);
        pulse.toValue = sway ? @9 : @(layer.opacity);
        pulse.duration = sway ? 2.4 : 1.3;
        pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF;
        [layer addAnimation:pulse forKey:@"pulse"];
    }
    return layer;
}

static NSString *const particlesChanged = @"SGParticlesChanged";
static NSMapTable<UIView *, SGParticleOverlayView *> *overlays;
static void scanPages(UIView *view);

@implementation SGParticleOverlayView {
    CAEmitterLayer *_emitter;
    BOOL _appActive, _sceneActive;
}

+ (void)scanWindow:(NSNotification *)note {
    UIWindow *window = SGAppWindow();
    if (window) scanPages(window);
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.clipsToBounds = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    }
    return self;
}

- (void)refresh {
    [_emitter removeFromSuperlayer];
    _emitter = nil;
    if (!self.window || !_appActive || !_sceneActive || CGRectIsEmpty(self.bounds) || !SGHidden(SGKeyParticles)) return;
    NSProcessInfo *process = NSProcessInfo.processInfo;
    CGFloat policy = SGParticleMotionPolicy(UIAccessibilityIsReduceMotionEnabled(), process.lowPowerModeEnabled,
                                            process.thermalState, SGOptimizedModeActive());
    if (!policy) return;
    _emitter = SGParticleEmitter(self.bounds.size, policy);
    [self.layer addSublayer:_emitter];
}

- (void)changed:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self changed:note]; });
        return;
    }
    NSString *name = note.name;
    if ([name isEqual:UIApplicationDidBecomeActiveNotification]) _appActive = YES;
    if ([name isEqual:UIApplicationWillResignActiveNotification] || [name isEqual:UIApplicationDidEnterBackgroundNotification]) _appActive = NO;
    if ([name isEqual:UISceneDidActivateNotification]) _sceneActive = YES;
    if ([name isEqual:UISceneWillDeactivateNotification] || [name isEqual:UISceneDidEnterBackgroundNotification]) _sceneActive = NO;
    [self refresh];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self];
    if (self.window) {
        if ([overlays objectForKey:self.superview] == self && !SGParticlePageRoot(self.superview)) {
            [overlays removeObjectForKey:self.superview];
            [self removeFromSuperview];
            return;
        }
        UIWindowScene *scene = self.window.windowScene;
        _appActive = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
        _sceneActive = !scene || scene.activationState == UISceneActivationStateForegroundActive;
        for (NSString *name in @[particlesChanged, SGOptimizedModeDidChange, NSProcessInfoPowerStateDidChangeNotification,
            NSProcessInfoThermalStateDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification,
            UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification])
            [center addObserver:self selector:@selector(changed:) name:name object:nil];
        if (scene) for (NSString *name in @[UISceneDidActivateNotification, UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification])
            [center addObserver:self selector:@selector(changed:) name:name object:scene];
    }
    [self refresh];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!CGSizeEqualToSize(_emitter.bounds.size, self.bounds.size)) [self refresh];
}
@end

static void mount(UIView *root) {
    if ([overlays objectForKey:root].superview == root) return;
    SGParticleOverlayView *overlay = [[SGParticleOverlayView alloc] initWithFrame:root.bounds];
    // Page content (including pinned collection headers) can be inserted after attachment.
    overlay.layer.zPosition = SHRT_MAX;
    overlay.translatesAutoresizingMaskIntoConstraints = NO;
    [overlays setObject:overlay forKey:root];
    [root addSubview:overlay];
    id edges = [root isKindOfClass:UIScrollView.class] ? (id)((UIScrollView *)root).frameLayoutGuide : root;
    [NSLayoutConstraint activateConstraints:@[
        [overlay.topAnchor constraintEqualToAnchor:[edges topAnchor]],
        [overlay.bottomAnchor constraintEqualToAnchor:[edges bottomAnchor]],
        [overlay.leadingAnchor constraintEqualToAnchor:[edges leadingAnchor]],
        [overlay.trailingAnchor constraintEqualToAnchor:[edges trailingAnchor]]]];
}

void SGReconcileParticlePage(UIView *root) {
    if (!overlays || !root.window) return;
    if (SGHidden(SGKeyParticles) && SGParticlePageRoot(root)) {
        mount(root);
    } else {
        [[overlays objectForKey:root] removeFromSuperview];
        [overlays removeObjectForKey:root];
    }
}

static void scanPages(UIView *view) {
    if (SGParticlePageRoot(view)) {
        mount(view);
        return;
    }
    for (UIView *child in view.subviews) scanPages(child);
}

static void reloadParticles(void) {
    if (!overlays && ![NSUserDefaults.standardUserDefaults boolForKey:SGKeyParticles]) return;
    SGPrefsChanged();
    static NSArray *last;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if (!SGHidden(SGKeyParticles)) {
        if (!overlays) return;
        SGBackgroundObserveParticlePages(NULL);
        [center removeObserver:SGParticleOverlayView.class];
        for (UIView *overlay in overlays.objectEnumerator.allObjects) [overlay removeFromSuperview];
        overlays = nil;
        last = nil;
    } else {
        NSArray *settings = @[@(SGParticleSelection()), @(SGParticleValue(SGParticleSpeed)), @(SGParticleValue(SGParticleDensity)),
            @(SGParticleValue(SGParticleSize)), @(SGParticleValue(SGParticleOpacity)), @(SGParticleColor()), @(SGHidden(SGKeyParticleCustom))];
        if ([settings isEqual:last]) return;
        last = settings;
        if (!overlays) {
            overlays = [NSMapTable weakToWeakObjectsMapTable];
            SGBackgroundObserveParticlePages(mount);
            for (NSString *name in @[UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeKeyNotification,
                                     UIApplicationDidBecomeActiveNotification, UISceneDidActivateNotification])
                [center addObserver:SGParticleOverlayView.class selector:@selector(scanWindow:) name:name object:nil];
            [SGParticleOverlayView scanWindow:nil];
        }
    }
    [center postNotificationName:particlesChanged object:nil];
}

__attribute__((constructor)) static void observeParticles(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification
            object:NSUserDefaults.standardUserDefaults queue:nil usingBlock:^(NSNotification *note) {
                if (NSThread.isMainThread) reloadParticles();
                else dispatch_async(dispatch_get_main_queue(), ^{ reloadParticles(); });
            }];
        reloadParticles();
    });
}
