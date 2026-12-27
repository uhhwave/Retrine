#import "SGPortDebugHUD.h"
#import "Core/SGCore.h"
#import <objc/runtime.h>

static char kSGPortDebugHUDKey;
static const CFTimeInterval kSGPortDebugHUDUpdateInterval = 0.20;

@implementation SGPortDebugHUDView {
    UILabel *_titleLabel;
    UILabel *_metricsLabel;
    UILabel *_statusLabel;
    CFTimeInterval _lastLayoutUpdate;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.78];
    self.layer.cornerRadius = 10;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 0.5;
    self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    self.layer.zPosition = 999;

    UIFont *titleFont = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightSemibold];
    UIFont *bodyFont = [UIFont monospacedDigitSystemFontOfSize:10.0 weight:UIFontWeightRegular];

    _titleLabel = [UILabel new];
    _titleLabel.font = titleFont;
    _titleLabel.textColor = [UIColor colorWithWhite:0.98 alpha:0.96];
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    _metricsLabel = [UILabel new];
    _metricsLabel.font = bodyFont;
    _metricsLabel.textColor = [UIColor colorWithRed:0.46 green:0.94 blue:0.68 alpha:1.0];
    _metricsLabel.numberOfLines = 1;

    _statusLabel = [UILabel new];
    _statusLabel.font = bodyFont;
    _statusLabel.textColor = [UIColor colorWithWhite:0.82 alpha:0.9];
    _statusLabel.numberOfLines = 2;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _metricsLabel, _statusLabel]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 2;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:6],
        [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-6],
        [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:8],
        [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-8],
        [self.widthAnchor constraintLessThanOrEqualToConstant:260],
    ]];
    return self;
}

+ (NSString *)spotName:(SGShaderPortSpot)spot {
    switch (spot) {
        case SGShaderPortSpotPlayer: return SGL(@"clover.hud.spot.player", @"Player");
        case SGShaderPortSpotTabBar: return SGL(@"clover.hud.spot.tabbar", @"Tab Bar");
        case SGShaderPortSpotLyrics: return SGL(@"clover.hud.spot.lyrics", @"Lyrics");
        case SGShaderPortSpotLockScreen: return SGL(@"clover.hud.spot.lock", @"Lock");
    }
}

+ (NSString *)thermalName:(NSProcessInfoThermalState)state {
    switch (state) {
        case NSProcessInfoThermalStateNominal: return SGL(@"clover.hud.thermal.nominal", @"Nominal");
        case NSProcessInfoThermalStateFair: return SGL(@"clover.hud.thermal.fair", @"Fair");
        case NSProcessInfoThermalStateSerious: return SGL(@"clover.hud.thermal.serious", @"Serious");
        case NSProcessInfoThermalStateCritical: return SGL(@"clover.hud.thermal.critical", @"Critical");
    }
    return SGL(@"clover.hud.thermal.nominal", @"Nominal");
}

+ (NSString *)reasonSummary:(SGPortSlowdownReason)reasons {
    if (reasons == SGPortSlowdownNone) return SGL(@"clover.hud.reason.none", @"Full speed");
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (reasons & SGPortSlowdownGPULoad) [parts addObject:SGL(@"clover.hud.reason.gpu", @"GPU load")];
    if (reasons & SGPortSlowdownThermal) [parts addObject:SGL(@"clover.hud.reason.thermal", @"Thermal")];
    if (reasons & SGPortSlowdownLowPower) [parts addObject:SGL(@"clover.hud.reason.lowpower", @"Low Power")];
    if (reasons & SGPortSlowdownReduceMotion) [parts addObject:SGL(@"clover.hud.reason.motion", @"Reduce Motion")];
    if (reasons & SGPortSlowdownOptimizeShaders) [parts addObject:SGL(@"clover.hud.reason.optimize", @"Optimize")];
    if (reasons & SGPortSlowdownIdleRail) [parts addObject:SGL(@"clover.hud.reason.idle", @"Idle")];
    return [parts componentsJoinedByString:@" · "];
}

- (void)updateWithShaderName:(NSString *)name health:(SGPortShaderHealth)health {
    BOOL stateChanged = _health.reasons != health.reasons ||
        _health.slowdownLevel != health.slowdownLevel ||
        _health.thermalState != health.thermalState ||
        _health.touchCount != health.touchCount ||
        _health.elementCount != health.elementCount ||
        ![_shaderName isEqualToString:name ?: @""];
    _shaderName = [name copy] ?: @"";
    _health = health;

    CFTimeInterval now = CACurrentMediaTime();
    if (!stateChanged && _lastLayoutUpdate > 0 && now - _lastLayoutUpdate < kSGPortDebugHUDUpdateInterval) return;
    _lastLayoutUpdate = now;

    _titleLabel.text = [NSString stringWithFormat:@"%@ · %@", _shaderName.length ? _shaderName : @"Shader", [self.class spotName:health.spot]];
    _metricsLabel.text = [NSString stringWithFormat:@"GPU %.2fms · %.0f/%.0f FPS · %ld%%",
                          health.gpuMilliseconds, health.effectiveFPS, health.targetFPS, lround(health.renderScale * 100.0)];
    if (health.slowdownLevel > 0 || (health.reasons & (SGPortSlowdownThermal | SGPortSlowdownLowPower))) {
        _metricsLabel.textColor = [UIColor colorWithRed:1.0 green:0.78 blue:0.35 alpha:1.0];
    } else {
        _metricsLabel.textColor = [UIColor colorWithRed:0.46 green:0.94 blue:0.68 alpha:1.0];
    }
    _statusLabel.text = [NSString stringWithFormat:@"%@ · %@ · T:%d E:%d",
                         [self.class reasonSummary:health.reasons],
                         [self.class thermalName:health.thermalState],
                         health.touchCount, health.elementCount];
}

@end

void SGPortDebugHUDRemove(UIView *hostView) {
    if (!hostView) return;
    SGPortDebugHUDView *hud = objc_getAssociatedObject(hostView, &kSGPortDebugHUDKey);
    if (!hud) return;
    [hud removeFromSuperview];
    objc_setAssociatedObject(hostView, &kSGPortDebugHUDKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

SGPortDebugHUDView *SGPortDebugHUDViewForHost(UIView *hostView) {
    if (!hostView) return nil;
    return objc_getAssociatedObject(hostView, &kSGPortDebugHUDKey);
}

void SGPortDebugHUDUpdate(UIView *hostView, NSString *shaderName, SGPortShaderHealth health) {
    if (!hostView) return;
    if (!SGShaderDebugHUDEnabled()) {
        SGPortDebugHUDRemove(hostView);
        return;
    }
    SGPortDebugHUDView *hud = objc_getAssociatedObject(hostView, &kSGPortDebugHUDKey);
    if (!hud) {
        hud = [[SGPortDebugHUDView alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(hostView, &kSGPortDebugHUDKey, hud, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *container = hostView.superview ?: hostView;
    if (hud.superview != container) {
        [hud removeFromSuperview];
        [container addSubview:hud];
        [NSLayoutConstraint activateConstraints:@[
            [hud.topAnchor constraintEqualToAnchor:container.safeAreaLayoutGuide.topAnchor constant:8],
            [hud.trailingAnchor constraintEqualToAnchor:container.safeAreaLayoutGuide.trailingAnchor constant:-10],
        ]];
    }
    [hud updateWithShaderName:shaderName health:health];
}
