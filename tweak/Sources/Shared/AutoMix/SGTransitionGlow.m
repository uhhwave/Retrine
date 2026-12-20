#import "SGTransitionGlow.h"
#import "SGTransitionActivity.h"
#import "AutoMixPreview.h"
#import "Core/SGPrefs.h"
#import "Core/SGViewTree.h"
#import <objc/runtime.h>

static char kGlow;
static NSString *const kSweep = @"transition.sweep";

@interface SGTransitionGlow : UIView
@property (nonatomic, weak) UISlider *slider;
@property (nonatomic, weak) UIView *track;
@property (nonatomic, strong) UIColor *ink;
@property (nonatomic) BOOL scrubbing;
- (void)refresh;
@end

@implementation SGTransitionGlow {
    CAGradientLayer *_sweep;
    NSHashTable<UIView *> *_watched;
    BOOL _active, _rtl, _still, _contrast;
    UIColor *_paintedInk;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.hidden = YES;
        self.layer.shadowOffset = CGSizeZero;
        self.layer.shadowRadius = 5;
        _sweep = [CAGradientLayer layer];
        [self.layer addSublayer:_sweep];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *name in @[SGAutoMixActivityDidChangeNotification, SGAutoMixPlayerOptionsDidChangeNotification,
                                  SGSceneActivityDidChangeNotification,
                                  UIAccessibilityReduceMotionStatusDidChangeNotification,
                                  UIAccessibilityDarkerSystemColorsStatusDidChangeNotification])
            [center addObserver:self selector:@selector(activityChanged:) name:name object:nil];
    }
    return self;
}

- (void)stopWatching {
    for (UIView *v in _watched) {
        [v removeObserver:self forKeyPath:@"hidden" context:&kGlow];
        [v removeObserver:self forKeyPath:@"alpha" context:&kGlow];
        if ([v isKindOfClass:UIScrollView.class])
            [v removeObserver:self forKeyPath:@"contentOffset" context:&kGlow];
    }
    _watched = nil;
}

- (void)dealloc {
    [self stopWatching];
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kGlow) [self refresh];
    else [super observeValueForKeyPath:key ofObject:object change:change context:context];
}

- (void)activityChanged:(NSNotification *)note {
    if ([note.name isEqual:SGAutoMixPlayerOptionsDidChangeNotification] && !SGFlag(SGKeyAutoMixShowProgress, NO)) {
        SGTransitionGlowRemove(_slider);
        return;
    }
    _active = SGAutoMixCurrentActivity().phase != SGTransitionIdle;
    [self stopWatching];
    if (_active && self.window && SGViewForegroundActive(_slider)) {
        _watched = [NSHashTable weakObjectsHashTable];
        for (UIView *v = _track; v; v = v.superview) {
            [_watched addObject:v];
            [v addObserver:self forKeyPath:@"hidden" options:0 context:&kGlow];
            [v addObserver:self forKeyPath:@"alpha" options:0 context:&kGlow];
            if ([v isKindOfClass:UIScrollView.class])
                [v addObserver:self forKeyPath:@"contentOffset" options:0 context:&kGlow];
        }
    }
    [self refresh];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self activityChanged:nil];
}

- (BOOL)visible:(CGRect)rect {
    if (!_watched || !_track || !_slider || _scrubbing || _slider.isTracking || _track.superview != self.superview ||
        !self.window || self.window != _slider.window || CGRectIsEmpty(rect)) return NO;
    for (UIView *v in _watched) {
        if (v.hidden || v.alpha <= 0.01) return NO;
        if ((v.clipsToBounds || v == self.window) &&
            !CGRectIntersectsRect(v.bounds, [self.superview convertRect:rect toView:v])) return NO;
    }
    return YES;
}

- (void)refresh {
    if (!_active && self.hidden) return;
    CGRect track = _active ? [_slider trackRectForBounds:_slider.bounds] : CGRectZero;
    CGRect rect = _slider == self.superview ? track : [_slider convertRect:track toView:self.superview];
    if (![self visible:rect]) {
        [_sweep removeAnimationForKey:kSweep];
        self.hidden = YES;
        return;
    }
    BOOL contrast = _slider.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    BOOL rtl = _slider.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL still = UIAccessibilityIsReduceMotionEnabled();
    UIColor *ink = [_ink resolvedColorWithTraitCollection:_slider.traitCollection];
    if (!self.hidden && _rtl == rtl && _still == still && _contrast == contrast &&
        [_paintedInk isEqual:ink] && CGRectEqualToRect(rect, self.frame)) return;
    _paintedInk = ink;
    _still = still;
    _contrast = contrast;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.hidden = NO;
    self.frame = rect;
    CGFloat radius = CGRectGetHeight(rect) / 2;
    self.layer.cornerRadius = radius;
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:radius].CGPath;
    self.layer.shadowColor = [ink colorWithAlphaComponent:1].CGColor;
    self.layer.shadowOpacity = contrast ? 1 : 0.8;
    self.layer.backgroundColor = [ink colorWithAlphaComponent:contrast ? 0.34 : 0.2].CGColor;
    _sweep.frame = self.bounds;
    _sweep.cornerRadius = radius;
    _sweep.masksToBounds = YES;
    _sweep.startPoint = CGPointMake(still ? 0 : -1, 0.5);
    _sweep.endPoint = CGPointMake(still ? 1 : 2, 0.5);
    id clear = (id)[ink colorWithAlphaComponent:0].CGColor;
    _sweep.colors = @[clear, (id)[ink colorWithAlphaComponent:still ? 0.35 : 0.85].CGColor, clear];
    if (still || _rtl != rtl) [_sweep removeAnimationForKey:kSweep];
    _rtl = rtl;
    if (!still && ![_sweep animationForKey:kSweep]) {
        NSArray *left = @[@0.13, @0.23, @0.33], *right = @[@0.67, @0.77, @0.87];
        CABasicAnimation *sweep = [CABasicAnimation animationWithKeyPath:@"locations"];
        sweep.fromValue = rtl ? right : left;
        sweep.toValue = rtl ? left : right;
        sweep.duration = 1.65;
        sweep.repeatCount = HUGE_VALF;
        sweep.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [_sweep addAnimation:sweep forKey:kSweep];
    }
    [CATransaction commit];
}
@end

void SGTransitionGlowSetScrubbing(UISlider *slider, BOOL scrubbing) {
    SGTransitionGlow *glow = objc_getAssociatedObject(slider, &kGlow);
    if (!glow) return;
    glow.scrubbing = scrubbing;
    // UIControl can clear isTracking after returning from endTrackingWithTouch:.
    if (!scrubbing && slider.isTracking) dispatch_async(dispatch_get_main_queue(), ^{ [glow refresh]; });
    else [glow refresh];
}

void SGTransitionGlowRemove(UISlider *slider) {
    SGTransitionGlow *glow = objc_getAssociatedObject(slider, &kGlow);
    if (!glow) return;
    [glow removeFromSuperview];
    objc_setAssociatedObject(slider, &kGlow, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SGTransitionGlowPlace(UISlider *slider, UIView *rail, UIColor *ink) {
    if (!SGFlag(SGKeyAutoMixShowProgress, NO)) {
        SGTransitionGlowRemove(slider);
        return;
    }
    UIView *track = rail ?: slider;
    if (!track.superview) return;
    SGTransitionGlow *glow = objc_getAssociatedObject(slider, &kGlow);
    if (!glow || glow.track != track || glow.superview != track.superview) {
        SGTransitionGlowRemove(slider);
        glow = [SGTransitionGlow new];
        glow.slider = slider;
        glow.track = track;
        glow.ink = ink;
        objc_setAssociatedObject(slider, &kGlow, glow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [track.superview insertSubview:glow aboveSubview:track];
    } else {
        glow.ink = ink;
        [glow refresh];
    }
}
