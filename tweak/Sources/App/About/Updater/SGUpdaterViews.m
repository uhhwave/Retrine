#import "SGUpdaterViews.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"

UILabel *SGUpdateLabel(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:size weight:weight]];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.numberOfLines = 0;
    return label;
}

UIStackView *SGUpdateStack(NSArray<UIView *> *views, CGFloat spacing) {
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:views];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = spacing;
    return stack;
}

UIView *SGUpdateRule(void) {
    UIView *line = [UIView new];
    line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    [line.heightAnchor constraintEqualToConstant:0.5].active = YES;
    return line;
}

void SGUpdateGlass(UIView *host, CGFloat radius) {
    UIView *pane = SGGlassAt(host, 0);
    pane.frame = host.bounds;
    pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    SGShapeGlass(pane, radius, NO);
    host.layer.cornerRadius = radius;
    host.layer.cornerCurve = kCACornerCurveContinuous;
    host.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
    host.layer.borderWidth = 0.75;
    host.backgroundColor = [UIColor colorWithWhite:1 alpha:0.075];
}

UIButton *SGUpdateClose(id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(0, 0, 44, 44);
    [button setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor;
    button.accessibilityLabel = SGL(@"common.close", @"Close");
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    UIView *circle = [[UIView alloc] initWithFrame:CGRectInset(button.bounds, 5, 5)];
    circle.userInteractionEnabled = NO;
    SGUpdateGlass(circle, 17);
    [button insertSubview:circle atIndex:0];
    return button;
}

static CAGradientLayer *spectrum(NSArray *colors) {
    CAGradientLayer *layer = [CAGradientLayer layer];
    layer.colors = colors;
    layer.startPoint = CGPointMake(0, 0.5);
    layer.endPoint = CGPointMake(1, 0.5);
    return layer;
}

@implementation SGVersionTimeline {
    NSArray<NSString *> *_versions;
    UIStackView *_ticks;
    UIView *_thumb;
    CAGradientLayer *_track, *_glow;
    NSUInteger _first;
    UIPanGestureRecognizer *_pan;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = SGL(@"updater.release", @"Retrine version");
    NSArray *colors = @[(id)UIColor.systemOrangeColor.CGColor, (id)UIColor.systemMintColor.CGColor,
                        (id)UIColor.systemBlueColor.CGColor];
    _glow = spectrum(colors);
    _glow.opacity = 0.24;
    CAGradientLayer *fade = [CAGradientLayer layer];
    fade.type = kCAGradientLayerRadial;
    fade.startPoint = CGPointMake(0.5, 0.5);
    fade.endPoint = CGPointMake(1, 1);
    fade.colors = @[(id)UIColor.whiteColor.CGColor, (id)UIColor.clearColor.CGColor];
    _glow.mask = fade;
    [self.layer addSublayer:_glow];
    _track = spectrum(colors);
    _track.cornerRadius = 7;
    _track.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
    _track.borderWidth = 1;
    [self.layer addSublayer:_track];
    _ticks = [UIStackView new];
    _ticks.alignment = UIStackViewAlignmentTop;
    _ticks.distribution = UIStackViewDistributionFillEqually;
    _ticks.userInteractionEnabled = NO;
    _ticks.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_ticks];
    [NSLayoutConstraint activateConstraints:@[
        [_ticks.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_ticks.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_ticks.topAnchor constraintEqualToAnchor:self.topAnchor constant:19],
        [_ticks.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10]
    ]];
    _thumb = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 52, 34)];
    _thumb.userInteractionEnabled = NO;
    SGUpdateGlass(_thumb, 17);
    _thumb.backgroundColor = [UIColor.systemMintColor colorWithAlphaComponent:0.55];
    _thumb.layer.borderColor = [UIColor colorWithRed:0.65 green:1 blue:0.9 alpha:0.9].CGColor;
    [self addSubview:_thumb];
    _pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(move:)];
    [self addGestureRecognizer:_pan];
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(move:)]];
    return self;
}

- (void)setVersions:(NSArray<NSString *> *)versions selection:(NSUInteger)index {
    _versions = versions;
    _selection = index;
    NSUInteger shown = MIN(versions.count, 3u);
    _first = MIN(index ? index - 1 : 0, versions.count - shown);
    self.accessibilityValue = versions.count ? versions[index] : nil;
    self.accessibilityTraits = versions.count > 1 ? UIAccessibilityTraitAdjustable : UIAccessibilityTraitStaticText;
    for (UIView *tick in _ticks.arrangedSubviews) [tick removeFromSuperview];
    for (NSUInteger i = _first; i < _first + shown; ++i) {
        UIView *dot = [UIView new];
        dot.layer.cornerRadius = 3;
        dot.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
        [dot.widthAnchor constraintEqualToConstant:6].active = YES;
        [dot.heightAnchor constraintEqualToConstant:6].active = YES;
        UILabel *text = SGUpdateLabel(versions[i], 11, i == index ? UIFontWeightBold : UIFontWeightRegular,
                                      i == index ? UIColor.whiteColor : UIColor.secondaryLabelColor);
        text.textAlignment = NSTextAlignmentCenter;
        UIStackView *tick = SGUpdateStack(@[dot, text], 24);
        tick.alignment = UIStackViewAlignmentCenter;
        [_ticks addArrangedSubview:tick];
        [text.widthAnchor constraintEqualToAnchor:tick.widthAnchor constant:-4].active = YES;
    }
    [self setNeedsLayout];
}

- (CGPoint)pointAt:(NSUInteger)column {
    UIStackView *tick = (UIStackView *)_ticks.arrangedSubviews[column];
    return [tick.arrangedSubviews.firstObject convertPoint:CGPointMake(3, 3) toView:self];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_versions.count) return;
    [_ticks layoutIfNeeded];
    CGRect bounds = self.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _glow.frame = CGRectInset(bounds, -14, -14);
    _glow.mask.frame = _glow.bounds;
    _track.frame = CGRectMake(12, 15, MAX(0, CGRectGetWidth(bounds) - 24), 14);
    [CATransaction commit];
    if (_pan.state != UIGestureRecognizerStateChanged) _thumb.center = [self pointAt:_selection - _first];
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (!self.enabled || _versions.count < 2) return NO;
    if (gesture != _pan) return YES;
    CGPoint velocity = [_pan velocityInView:self];
    return fabs(velocity.x) > fabs(velocity.y);
}

- (void)move:(UIGestureRecognizer *)gesture {
    if (_ticks.arrangedSubviews.count < 2) return;
    CGFloat x = [gesture locationInView:self].x;
    NSUInteger last = _ticks.arrangedSubviews.count - 1;
    CGFloat start = [self pointAt:0].x, end = [self pointAt:last].x;
    if (end == start) return;
    CGFloat t = MIN(1, MAX(0, (x - start) / (end - start)));
    if (gesture.state == UIGestureRecognizerStateEnded) {
        [self snapTo:_first + (NSUInteger)round(t * last)];
    } else if (gesture.state == UIGestureRecognizerStateCancelled) {
        [self snapTo:_selection];
    } else {
        _thumb.center = CGPointMake(start + t * (end - start), _thumb.center.y);
    }
}

- (void)snapTo:(NSUInteger)index {
    if (!self.enabled || index >= _versions.count) return;
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : 0.22 animations:^{
        self->_selection = index;
        [self sendActionsForControlEvents:UIControlEventValueChanged];
        [self layoutIfNeeded];
    }];
}

- (void)accessibilityIncrement { [self snapTo:_selection + 1]; }
- (void)accessibilityDecrement { if (_selection) [self snapTo:_selection - 1]; }
@end

@implementation SGInstallSlider {
    CAGradientLayer *_gradient;
    UILabel *_caption;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.minimumTrackTintColor = self.maximumTrackTintColor = UIColor.clearColor;
    _gradient = spectrum(@[(id)UIColor.systemPinkColor.CGColor, (id)UIColor.systemOrangeColor.CGColor]);
    _gradient.opacity = 0.78;
    [self.layer insertSublayer:_gradient atIndex:0];
    _caption = SGUpdateLabel(nil, 15, UIFontWeightSemibold, UIColor.whiteColor);
    _caption.textAlignment = NSTextAlignmentCenter;
    _caption.translatesAutoresizingMaskIntoConstraints = NO;
    [self insertSubview:_caption atIndex:0];
    [NSLayoutConstraint activateConstraints:@[
        [self.heightAnchor constraintGreaterThanOrEqualToConstant:56],
        [_caption.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_caption.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [_caption.widthAnchor constraintEqualToAnchor:self.widthAnchor constant:-116],
        [_caption.topAnchor constraintGreaterThanOrEqualToAnchor:self.topAnchor constant:8]
    ]];
    [self addTarget:self action:@selector(fadeTitle) forControlEvents:UIControlEventValueChanged];
    return self;
}

- (void)setTitle:(NSString *)title {
    _title = title.copy;
    _caption.text = title;
    self.accessibilityLabel = title;
}

- (void)fadeTitle { _caption.alpha = 1 - self.value; }

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    self.alpha = enabled ? 1 : 0.48;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat radius = CGRectGetHeight(self.bounds) / 2;
    SGUpdateGlass(self, radius);
    _gradient.frame = self.bounds;
    _gradient.cornerRadius = radius;
    _gradient.zPosition = -0.5;
    _caption.layer.zPosition = -0.25;
    [self fadeTitle];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton | (self.enabled ? 0 : UIAccessibilityTraitNotEnabled);
}

- (BOOL)accessibilityActivate {
    if (!self.enabled) return NO;
    self.value = self.maximumValue;
    [self sendActionsForControlEvents:UIControlEventTouchUpInside];
    return YES;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) return;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(50, 50)];
    UIImage *knob = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        UIBezierPath *circle = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 48, 48)];
        [[UIColor colorWithWhite:1 alpha:0.24] setFill];
        [circle fill];
        [[UIColor colorWithWhite:1 alpha:0.55] setStroke];
        [circle stroke];
        BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        UIImage *arrow = [UIImage systemImageNamed:rtl ? @"arrow.left" : @"arrow.right" withConfiguration:
            [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightBold]];
        [[arrow imageWithTintColor:UIColor.whiteColor] drawAtPoint:CGPointMake(25 - arrow.size.width / 2, 25 - arrow.size.height / 2)];
    }];
    [self setThumbImage:knob forState:UIControlStateNormal];
    [self setThumbImage:knob forState:UIControlStateHighlighted];
    [self setThumbImage:knob forState:UIControlStateDisabled];
}
@end
