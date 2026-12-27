// Subtle ambient Liquid Glass glow behind the Search header/search bar.
// Respects SGRKeySearchGlow, Reduce Motion, Low Power Mode, and Dark/Light themes without timers.
#import "SearchGlowView.h"
#import "Search.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Theme/SGRTheme.h"

@implementation SGRSearchGlowView {
    CAGradientLayer *_radial;
    UIColor *_paintedColor;
    BOOL _paintedLight;
    BOOL _paintedEnabled;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.backgroundColor = UIColor.clearColor;
    _radial = [CAGradientLayer layer];
    _radial.type = kCAGradientLayerRadial;
    _radial.startPoint = CGPointMake(0.5, 0.0);
    _radial.endPoint = CGPointMake(1.15, 1.0);
    _radial.locations = @[@0.0, @0.45, @1.0];
    [self.layer addSublayer:_radial];
    return self;
}

- (void)setGlowColor:(UIColor *)glowColor {
    if (_glowColor == glowColor || [_glowColor isEqual:glowColor]) return;
    _glowColor = glowColor;
    [self refreshAppearance];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous.userInterfaceStyle != self.traitCollection.userInterfaceStyle) [self refreshAppearance];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _radial.frame = self.bounds;
    [CATransaction commit];
    [self refreshAppearance];
}

- (void)refreshAppearance {
    BOOL enabled = SGEnabled(SGRKeySearchGlow);
    if (!enabled) {
        self.hidden = YES;
        _paintedEnabled = NO;
        return;
    }
    self.hidden = NO;
    SGRThemePalette *palette = SGRThemeForView ? SGRThemeForView(self) : nil;
    BOOL light = palette ? palette.style == UIUserInterfaceStyleLight : self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight;
    UIColor *base = self.glowColor ?: SGRAccent();
    if (_paintedEnabled && _paintedLight == light && [_paintedColor isEqual:base]) return;

    CGFloat peak = light ? 0.14 : 0.24;
    CGFloat mid = light ? 0.05 : 0.09;
    NSArray *colors = @[
        (id)[base colorWithAlphaComponent:peak].CGColor,
        (id)[base colorWithAlphaComponent:mid].CGColor,
        (id)[base colorWithAlphaComponent:0.0].CGColor,
    ];
    BOOL animate = _paintedEnabled && self.window && !SGRReduceMotion() && !NSProcessInfo.processInfo.lowPowerModeEnabled;
    if (animate) {
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"colors"];
        fade.fromValue = ((CAGradientLayer *)_radial.presentationLayer).colors ?: _radial.colors;
        fade.duration = SGRCrossfade;
        fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [_radial addAnimation:fade forKey:@"colors"];
    } else {
        [_radial removeAnimationForKey:@"colors"];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _radial.colors = colors;
    [CATransaction commit];
    _paintedColor = base;
    _paintedLight = light;
    _paintedEnabled = YES;
}

@end
