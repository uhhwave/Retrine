#import "SGPortBenchmark.h"
#import "SGPortRenderPolicy.h"
#import "Core/SGCore.h"
#import <QuartzCore/QuartzCore.h>

typedef struct { float time; } BenchUniforms;
_Static_assert(sizeof(BenchUniforms) == 4 && offsetof(BenchUniforms, time) == 0, "Metal benchmark uniform layout");

static NSString *const kSGPortBenchmarkShaderSource =
    @"#include <metal_stdlib>\n"
     "using namespace metal;\n"
     "struct BenchUniforms { float time; };\n"
     "static_assert(sizeof(BenchUniforms) == 4 && __builtin_offsetof(BenchUniforms, time) == 0, \"Benchmark uniform layout\");\n"
     "struct BenchOut { float4 position [[position]]; float2 uv; };\n"
     "vertex BenchOut bench_vertex(uint vid [[vertex_id]]) {\n"
     "    float2 p = float2((vid << 1) & 2u, vid & 2u);\n"
     "    return { float4(p * 2.0 - 1.0, 0.0, 1.0), p };\n"
     "}\n"
     "fragment float4 bench_fragment(BenchOut in [[stage_in]], constant BenchUniforms &u [[buffer(0)]]) {\n"
     "    float2 p = (in.uv - 0.5) * 2.0;\n"
     "    float3 acc = float3(0.0);\n"
     "    float t = u.time;\n"
     "    for (int i = 0; i < 16; i++) {\n"
     "        float fi = float(i) + 1.0;\n"
     "        float2 q = p * (1.2 + 0.15 * fi);\n"
     "        q += float2(sin(q.y * 2.3 + t * 0.7 * fi), cos(q.x * 2.1 - t * 0.6 * fi)) * 0.25;\n"
     "        float d = length(q - float2(sin(t + fi), cos(t * 0.8 + fi * 1.3)) * 0.45);\n"
     "        float glow = exp(-4.5 * d);\n"
     "        acc += float3(0.35 + 0.35 * sin(fi + t), 0.45 + 0.35 * cos(fi * 0.7 - t), 0.7) * glow;\n"
     "    }\n"
     "    return float4(acc / 6.0, 1.0);\n"
     "}\n";

SGPerformanceMode SGPortBenchmarkRecommendation(double averageMs, double p95Ms) {
    if (p95Ms <= 12.0 && averageMs <= 8.0) return SGQuality;
    if (p95Ms <= 24.0 && averageMs <= 18.0) return SGBalanced;
    return SGBatterySaver;
}

NSString *SGPortPerformanceModeName(SGPerformanceMode mode) {
    switch (mode) {
        case SGAutomatic: return SGL(@"clover.performance.auto", @"Automatic");
        case SGBatterySaver: return SGL(@"clover.performance.saver", @"Battery Saver");
        case SGBalanced: return SGL(@"clover.performance.balanced", @"Balanced");
        case SGQuality: return SGL(@"clover.performance.quality", @"Quality");
    }
    return SGL(@"clover.performance.balanced", @"Balanced");
}

@implementation SGPortBenchmarkResult

- (instancetype)initWithAverageMs:(double)averageMs
                            p95Ms:(double)p95Ms
                     sustainedFPS:(double)sustainedFPS
                  recommendedMode:(SGPerformanceMode)recommendedMode
                      sampleCount:(NSUInteger)sampleCount
                       deviceName:(NSString *)deviceName
                        timestamp:(NSTimeInterval)timestamp {
    if (!(self = [super init])) return nil;
    _averageMs = averageMs;
    _p95Ms = p95Ms;
    _sustainedFPS = sustainedFPS;
    _recommendedMode = recommendedMode;
    _sampleCount = sampleCount;
    _deviceName = [deviceName copy] ?: @"";
    _timestamp = timestamp;
    return self;
}

- (NSDictionary *)dictionaryRepresentation {
    return @{
        @"averageMs": @(self.averageMs),
        @"p95Ms": @(self.p95Ms),
        @"sustainedFPS": @(self.sustainedFPS),
        @"recommendedMode": @(self.recommendedMode),
        @"sampleCount": @(self.sampleCount),
        @"deviceName": self.deviceName ?: @"",
        @"timestamp": @(self.timestamp),
    };
}

+ (instancetype)resultFromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    NSNumber *avg = dict[@"averageMs"];
    NSNumber *p95 = dict[@"p95Ms"];
    NSNumber *fps = dict[@"sustainedFPS"];
    NSNumber *mode = dict[@"recommendedMode"];
    if (![avg isKindOfClass:NSNumber.class] || ![p95 isKindOfClass:NSNumber.class] ||
        ![fps isKindOfClass:NSNumber.class] || ![mode isKindOfClass:NSNumber.class]) return nil;
    NSInteger m = mode.integerValue;
    if (m < SGBatterySaver || m > SGQuality) m = SGBalanced;
    return [[self alloc] initWithAverageMs:avg.doubleValue
                                     p95Ms:p95.doubleValue
                              sustainedFPS:fps.doubleValue
                           recommendedMode:(SGPerformanceMode)m
                               sampleCount:[dict[@"sampleCount"] unsignedIntegerValue]
                                deviceName:[dict[@"deviceName"] isKindOfClass:NSString.class] ? dict[@"deviceName"] : @""
                                 timestamp:[dict[@"timestamp"] doubleValue]];
}

+ (instancetype)lastSavedResult {
    NSDictionary *dict = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyShaderPortBenchmarkResult];
    return [self resultFromDictionary:dict];
}

- (void)save {
    [NSUserDefaults.standardUserDefaults setObject:[self dictionaryRepresentation] forKey:SGKeyShaderPortBenchmarkResult];
    SGPrefsChanged();
}

@end

@interface SGPortBenchmarkRun : NSObject
@property (nonatomic, strong) NSProgress *job;
- (instancetype)initWithView:(UIView *)view;
@end

@implementation SGPortBenchmarkRun {
    SGPortRenderState _state;
    __weak UIView *_view;
    BOOL _requiresView;
}

- (instancetype)initWithView:(UIView *)view {
    if (!(self = [super init])) return nil;
    _view = view;
    _requiresView = view != nil;
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (BOOL)eligible {
    UIView *view = _view;
    UIWindow *window = view.window;
    if ((_requiresView && (!window || !SGPortVisible(view))) || !SGPortRenderAllowed(_state, window))
        [_job cancel];
    return !_job.cancelled;
}

- (void)stateChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self stateChanged:note]; });
        return;
    }
    if (SGPortUpdateRenderState(&_state, _view.window, note)) [self eligible];
}
@end

static NSProgress *runBenchmark(UIView *view, NSUInteger frameCount,
                               void (^progress)(float fraction),
                               void (^completion)(SGPortBenchmarkResult *result, NSString *error)) {
    NSUInteger measuredFrames = MAX((NSUInteger)4, MIN(frameCount ?: 36, (NSUInteger)120));
    NSProgress *job = [NSProgress discreteProgressWithTotalUnitCount:(int64_t)measuredFrames];
    SGPortBenchmarkRun *run = [[SGPortBenchmarkRun alloc] initWithView:view];
    run.job = job;
    SGPortObserveRenderState(run, @selector(stateChanged:));
    BOOL (^eligible)(void) = ^{ return [run eligible]; };
    void (^finish)(SGPortBenchmarkResult *, NSString *) = ^(SGPortBenchmarkResult *result, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!eligible()) return;
            [result save];
            if (completion) completion(result, error);
        });
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            if (!SGPortRenderCheck(job, eligible, nil)) return;
            id<MTLDevice> device = MTLCreateSystemDefaultDevice();
            if (!device) {
                finish(nil, SGL(@"clover.benchmark.no_metal", @"Metal is unavailable on this device."));
                return;
            }
            NSError *err = nil;
            id<MTLLibrary> library = [device newLibraryWithSource:kSGPortBenchmarkShaderSource options:nil error:&err];
            if (job.cancelled) return;
            id<MTLFunction> vfn = [library newFunctionWithName:@"bench_vertex"];
            id<MTLFunction> ffn = [library newFunctionWithName:@"bench_fragment"];
            if (!library || !vfn || !ffn) {
                NSString *msg = err.localizedDescription ?: SGL(@"clover.benchmark.compile_failed", @"Failed to compile benchmark shader.");
                finish(nil, msg);
                return;
            }
            MTLRenderPipelineDescriptor *pipeDesc = [MTLRenderPipelineDescriptor new];
            pipeDesc.vertexFunction = vfn;
            pipeDesc.fragmentFunction = ffn;
            pipeDesc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
            id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithDescriptor:pipeDesc error:&err];
            if (job.cancelled) return;
            if (!pipeline) {
                NSString *msg = err.localizedDescription ?: SGL(@"clover.benchmark.compile_failed", @"Failed to compile benchmark shader.");
                finish(nil, msg);
                return;
            }
            id<MTLCommandQueue> queue = [device newCommandQueue];
            MTLTextureDescriptor *texDesc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                               width:512
                                                                                              height:512
                                                                                           mipmapped:NO];
            texDesc.usage = MTLTextureUsageRenderTarget;
            texDesc.storageMode = MTLStorageModePrivate;
            id<MTLTexture> target = [device newTextureWithDescriptor:texDesc];
            if (!target) {
                texDesc.storageMode = MTLStorageModeShared;
                target = [device newTextureWithDescriptor:texDesc];
            }
            if (!queue || !target) {
                finish(nil, SGL(@"clover.benchmark.no_target", @"Could not allocate offscreen Metal render target."));
                return;
            }

            const NSUInteger warmup = 3;
            NSMutableArray<NSNumber *> *samples = [NSMutableArray arrayWithCapacity:measuredFrames];
            BenchUniforms uniforms;

            for (NSUInteger i = 0; i < warmup + measuredFrames; i++) {
                if (job.cancelled) return;
                uniforms.time = (float)i * (1.f / 60.f);
                MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
                pass.colorAttachments[0].texture = target;
                pass.colorAttachments[0].loadAction = MTLLoadActionClear;
                pass.colorAttachments[0].storeAction = MTLStoreActionStore;
                pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1);

                id<MTLCommandBuffer> cmd = [queue commandBuffer];
                id<MTLRenderCommandEncoder> enc = [cmd renderCommandEncoderWithDescriptor:pass];
                [enc setRenderPipelineState:pipeline];
                [enc setFragmentBytes:&uniforms length:sizeof(uniforms) atIndex:0];
                [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
                [enc endEncoding];

                CFTimeInterval start = CACurrentMediaTime();
                if (!SGPortRenderCheck(job, eligible, cmd)) return;
                [cmd waitUntilCompleted];
                CFTimeInterval wall = MAX(0.0, CACurrentMediaTime() - start);

                if (cmd.status != MTLCommandBufferStatusCompleted) {
                    NSString *msg = cmd.error.localizedDescription ?: SGL(@"clover.benchmark.gpu_error", @"Metal command buffer failed during benchmark.");
                    finish(nil, msg);
                    return;
                }
                if (i >= warmup) {
                    double gpu = cmd.GPUEndTime - cmd.GPUStartTime;
                    double ms = (gpu > 0.0 ? gpu : wall) * 1000.0;
                    [samples addObject:@(MAX(0.01, ms))];
                    NSUInteger done = i - warmup + 1;
                    job.completedUnitCount = (int64_t)done;
                    if (progress) {
                        float frac = (float)done / (float)measuredFrames;
                        dispatch_async(dispatch_get_main_queue(), ^{ if (eligible()) progress(frac); });
                    }
                }
            }

            if (job.cancelled || !samples.count) return;
            NSArray<NSNumber *> *sorted = [samples sortedArrayUsingSelector:@selector(compare:)];
            double total = 0.0;
            for (NSNumber *n in sorted) total += n.doubleValue;
            double avgMs = total / (double)sorted.count;
            NSUInteger p95Index = (NSUInteger)MIN((NSInteger)sorted.count - 1, (NSInteger)ceil((double)sorted.count * 0.95) - 1);
            double p95Ms = sorted[p95Index].doubleValue;
            double fps = MIN(120.0, 1000.0 / MAX(0.1, avgMs));
            SGPerformanceMode recommended = SGPortBenchmarkRecommendation(avgMs, p95Ms);
            SGPortBenchmarkResult *result = [[SGPortBenchmarkResult alloc] initWithAverageMs:avgMs
                                                                                       p95Ms:p95Ms
                                                                                sustainedFPS:fps
                                                                             recommendedMode:recommended
                                                                                 sampleCount:sorted.count
                                                                                  deviceName:device.name
                                                                                   timestamp:NSDate.date.timeIntervalSince1970];
            finish(result, nil);
        }
    });
    return job;
}

NSProgress *SGPortRunBenchmark(NSUInteger frameCount, void (^progress)(float),
                               void (^completion)(SGPortBenchmarkResult *, NSString *)) {
    return runBenchmark(nil, frameCount, progress, completion);
}

@implementation SGPortBenchmarkController {
    NSProgress *_job;
    SGPortBenchmarkResult *_result;
    UILabel *_subtitleLabel;
    UILabel *_avgValue;
    UILabel *_p95Value;
    UILabel *_fpsValue;
    UILabel *_recValue;
    UILabel *_statusLabel;
    UIProgressView *_progress;
    UIButton *_runButton;
    UIButton *_applyButton;
}

- (instancetype)init {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.title = SGL(@"clover.benchmark.title", @"Shader benchmark");
    return self;
}

- (UIView *)metricCardWithTitle:(NSString *)title valueLabel:(UILabel *__strong *)outValue {
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    card.layer.cornerRadius = 14;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.10].CGColor;

    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    label.textColor = UIColor.secondaryLabelColor;
    label.text = title;

    UILabel *value = [UILabel new];
    value.translatesAutoresizingMaskIntoConstraints = NO;
    value.font = [UIFont monospacedDigitSystemFontOfSize:20 weight:UIFontWeightSemibold];
    value.textColor = UIColor.labelColor;
    value.text = @"—";
    value.adjustsFontSizeToFitWidth = YES;
    value.minimumScaleFactor = 0.75;
    *outValue = value;

    [card addSubview:label];
    [card addSubview:value];
    [NSLayoutConstraint activateConstraints:@[
        [label.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [label.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [label.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [value.topAnchor constraintEqualToAnchor:label.bottomAnchor constant:6],
        [value.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [value.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [value.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
    ]];
    return card;
}

- (UIButton *)actionButtonWithTitle:(NSString *)title primary:(BOOL)primary action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    button.layer.cornerRadius = 14;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    button.backgroundColor = primary ? UIColor.systemGreenColor : [UIColor colorWithWhite:1.0 alpha:0.10];
    [button setTitleColor:primary ? UIColor.blackColor : UIColor.labelColor forState:UIControlStateNormal];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintEqualToConstant:48].active = YES;
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1.0];

    _subtitleLabel = [UILabel new];
    _subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _subtitleLabel.numberOfLines = 0;
    _subtitleLabel.font = [UIFont systemFontOfSize:14];
    _subtitleLabel.textColor = UIColor.secondaryLabelColor;
    _subtitleLabel.text = SGL(@"clover.benchmark.intro", @"Runs a local Metal fragment workload offscreen to measure GPU frame times and recommend a performance preset.");

    UIView *c1 = [self metricCardWithTitle:SGL(@"clover.benchmark.avg", @"Average frame") valueLabel:&_avgValue];
    UIView *c2 = [self metricCardWithTitle:SGL(@"clover.benchmark.p95", @"95th percentile") valueLabel:&_p95Value];
    UIView *c3 = [self metricCardWithTitle:SGL(@"clover.benchmark.fps", @"Sustained FPS") valueLabel:&_fpsValue];
    UIView *c4 = [self metricCardWithTitle:SGL(@"clover.benchmark.recommended", @"Recommended") valueLabel:&_recValue];

    UIStackView *row1 = [[UIStackView alloc] initWithArrangedSubviews:@[c1, c2]];
    row1.axis = UILayoutConstraintAxisHorizontal;
    row1.spacing = 12;
    row1.distribution = UIStackViewDistributionFillEqually;

    UIStackView *row2 = [[UIStackView alloc] initWithArrangedSubviews:@[c3, c4]];
    row2.axis = UILayoutConstraintAxisHorizontal;
    row2.spacing = 12;
    row2.distribution = UIStackViewDistributionFillEqually;

    _progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _progress.translatesAutoresizingMaskIntoConstraints = NO;
    _progress.progressTintColor = UIColor.systemGreenColor;
    _progress.trackTintColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    _progress.hidden = YES;

    _statusLabel = [UILabel new];
    _statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _statusLabel.numberOfLines = 0;
    _statusLabel.font = [UIFont systemFontOfSize:13];
    _statusLabel.textColor = UIColor.secondaryLabelColor;

    _runButton = [self actionButtonWithTitle:SGL(@"clover.benchmark.run", @"Run benchmark") primary:YES action:@selector(runTapped)];
    _applyButton = [self actionButtonWithTitle:SGL(@"clover.benchmark.apply", @"Apply recommendation") primary:NO action:@selector(applyTapped)];
    _applyButton.enabled = NO;
    _applyButton.alpha = 0.45;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        _subtitleLabel, row1, row2, _progress, _statusLabel, _runButton, _applyButton
    ]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    [self.view addSubview:stack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:20],
        [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
    ]];

    SGPortBenchmarkResult *saved = [SGPortBenchmarkResult lastSavedResult];
    if (saved) [self showResult:saved];
}

- (void)showResult:(SGPortBenchmarkResult *)result {
    _result = result;
    _avgValue.text = [NSString stringWithFormat:@"%.2f ms", result.averageMs];
    _p95Value.text = [NSString stringWithFormat:@"%.2f ms", result.p95Ms];
    _fpsValue.text = [NSString stringWithFormat:@"%.0f FPS", result.sustainedFPS];
    _recValue.text = SGPortPerformanceModeName(result.recommendedMode);
    _recValue.textColor = UIColor.systemGreenColor;
    [_runButton setTitle:SGL(@"clover.benchmark.rerun", @"Re-run benchmark") forState:UIControlStateNormal];
    _applyButton.enabled = YES;
    _applyButton.alpha = 1.0;
    _statusLabel.text = result.deviceName.length
        ? [NSString stringWithFormat:SGL(@"clover.benchmark.device", @"Measured on %@ (%lu frames)"), result.deviceName, (unsigned long)result.sampleCount]
        : @"";
}

- (void)runTapped {
    [_job cancel];
    _runButton.enabled = NO;
    _runButton.alpha = 0.55;
    _applyButton.enabled = NO;
    _applyButton.alpha = 0.45;
    _progress.hidden = NO;
    _progress.progress = 0.0;
    _statusLabel.text = SGL(@"clover.benchmark.running", @"Running Metal benchmark…");

    __weak typeof(self) weak = self;
    _job = runBenchmark(self.view, 36, ^(float fraction) {
        SGPortBenchmarkController *strong = weak;
        if (!strong) return;
        [strong->_progress setProgress:fraction animated:YES];
    }, ^(SGPortBenchmarkResult *result, NSString *error) {
        SGPortBenchmarkController *strong = weak;
        if (!strong) return;
        strong->_job = nil;
        strong->_runButton.enabled = YES;
        strong->_runButton.alpha = 1.0;
        strong->_progress.hidden = YES;
        if (result) {
            [strong showResult:result];
        } else {
            strong->_statusLabel.text = error ?: SGL(@"clover.benchmark.failed", @"Benchmark failed.");
        }
    });
    __weak NSProgress *current = _job;
    _job.cancellationHandler = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            SGPortBenchmarkController *strong = weak;
            if (!strong || !strong->_job || strong->_job != current) return;
            strong->_job = nil;
            strong->_runButton.enabled = YES;
            strong->_runButton.alpha = 1;
            strong->_progress.hidden = YES;
            strong->_statusLabel.text = @"";
            if (strong->_result) [strong showResult:strong->_result];
        });
    };
}

- (void)applyTapped {
    if (!_result) return;
    SGSetInt(SGPerformanceKey, _result.recommendedMode);
    [NSNotificationCenter.defaultCenter postNotificationName:SGPerformanceChanged object:nil];
    _statusLabel.text = [NSString stringWithFormat:SGL(@"clover.benchmark.applied", @"Applied %@ mode."), SGPortPerformanceModeName(_result.recommendedMode)];
    if (self.onApply) self.onApply(_result.recommendedMode);
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_job cancel];
}

- (void)dealloc {
    [_job cancel];
}

@end
