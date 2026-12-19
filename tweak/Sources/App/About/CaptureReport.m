#import <sys/utsname.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "App/Onboarding/Onboarding.h"
#import "About.h"
#import "SGDiagnosticRedaction.h"

static NSString *captureSummary(BOOL recording) {
    struct utsname system;
    NSString *model = uname(&system) == 0 ? @(system.machine) : @"—";
    NSString *spotify = SGSpotifyVersion();
    if (![spotify isKindOfClass:NSString.class] ||
        [spotify rangeOfString:@"^[0-9]+(\\.[0-9]+)*\\z" options:NSRegularExpressionSearch].location == NSNotFound) spotify = @"—";
    NSString *text = [NSString stringWithFormat:@"Retrine %s\nSpotify %@\niOS %@\n%@\n%@\n%@", SG_VERSION,
        spotify, UIDevice.currentDevice.systemVersion, model, SGRedesignedUI() ? @"redesign" : @"native",
        recording ? SGL(@"settings.mod.capture.recording", @"Screen recording") : SGL(@"settings.mod.capture.screenshot", @"Screenshot")];
    return SGRedactDiagnostics(text, NSUserDefaults.standardUserDefaults.dictionaryRepresentation);
}

@interface SGCapturePreview : UIViewController
@property (nonatomic, copy) NSString *summary;
@end

@implementation SGCapturePreview
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.title = SGL(@"settings.mod.capture.preview", @"Bug report preview");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        target:self action:@selector(close)];
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    UILabel *text = [UILabel new];
    text.numberOfLines = 0;
    text.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    text.adjustsFontForContentSizeCategory = YES;
    text.text = self.summary;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[text]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:20],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-20],
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40]
    ]];
    void (^addButton)(NSString *, NSString *, SEL) = ^(NSString *title, NSString *symbol, SEL action) {
        UIButtonConfiguration *config = UIButtonConfiguration.tintedButtonConfiguration;
        config.title = title;
        config.image = [UIImage systemImageNamed:symbol];
        config.imagePadding = 8;
        config.buttonSize = UIButtonConfigurationSizeLarge;
        UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
        [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
        [stack addArrangedSubview:button];
    };
    addButton(SGL(@"settings.mod.capture.copy", @"Copy summary"), @"doc.on.doc", @selector(copySummary:));
    addButton(SGL(@"settings.mod.capture.share", @"Share"), @"square.and.arrow.up", @selector(share:));
    if (SGRepoURL.length) addButton(SGL(@"settings.mod.capture.issue", @"Open GitHub issue"), @"arrow.up.right.square", @selector(issue));
}
- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)copySummary:(UIButton *)sender {
    UIPasteboard.generalPasteboard.string = self.summary;
    UIButtonConfiguration *original = sender.configuration;
    UIButtonConfiguration *copied = [original copy];
    copied.image = [UIImage systemImageNamed:@"checkmark"];
    sender.configuration = copied;
    sender.userInteractionEnabled = NO;
    const NSTimeInterval confirmationDuration = 1.5;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(confirmationDuration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        sender.configuration = original;
        sender.userInteractionEnabled = YES;
    });
}
- (void)share:(UIButton *)sender {
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[self.summary] applicationActivities:nil];
    share.popoverPresentationController.sourceView = sender;
    share.popoverPresentationController.sourceRect = sender.bounds;
    SGPresentDark(share);
    [self presentViewController:share animated:YES completion:nil];
}
- (void)issue {
    SGOpenURL([SGRepoURL stringByAppendingString:@"/issues/new"]);
}
@end

static UIViewController *capturePresenter(void) {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        SGOnboardingShowing() || SGReportRecordingActive()) return nil;
    UIViewController *top = SGTopController();
    UIWindow *window = top.viewIfLoaded.window;
    if (!window.isKeyWindow || window.windowScene.activationState != UISceneActivationStateForegroundActive ||
        !window.userInteractionEnabled || !top.view.userInteractionEnabled || top.presentingViewController ||
        [top isKindOfClass:UIAlertController.class] || !SGDiagnosticsCanPresentFrom(top)) return nil;
    return top;
}

@interface SGCapturePrompt : NSObject
@property (nonatomic) BOOL captured;
@property (nonatomic) NSTimeInterval nextOffer;
@property (nonatomic, weak) UIView *banner;
@end

@implementation SGCapturePrompt
- (instancetype)init {
    if ((self = [super init])) {
        _captured = UIScreen.mainScreen.isCaptured && !SGReportRecordingActive();
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserver:self selector:@selector(screenshot:) name:UIApplicationUserDidTakeScreenshotNotification object:nil];
        [center addObserver:self selector:@selector(captureChanged:) name:UIScreenCapturedDidChangeNotification object:UIScreen.mainScreen];
        [center addObserver:self selector:@selector(resign:) name:UIApplicationWillResignActiveNotification object:nil];
    }
    return self;
}
- (void)stop {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self.banner removeFromSuperview];
}
- (void)resign:(NSNotification *)note {
    [self.banner removeFromSuperview];
    self.banner = nil;
}
- (void)screenshot:(NSNotification *)note {
    [self offer:NO];
}
- (void)captureChanged:(NSNotification *)note {
    BOOL wasCaptured = self.captured;
    BOOL captured = UIScreen.mainScreen.isCaptured;
    self.captured = captured && !SGReportRecordingActive();
    if (wasCaptured && !captured) [self offer:YES];
}
- (void)offer:(BOOL)recording {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (self.banner.superview || now < self.nextOffer) return;
    UIViewController *top = capturePresenter();
    if (!top) return;
    const NSTimeInterval offerInterval = 10, bannerDuration = 7;
    self.nextOffer = now + offerInterval;
    UIVisualEffectView *banner = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterial]];
    banner.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    banner.layer.cornerRadius = 18;
    banner.clipsToBounds = YES;
    banner.translatesAutoresizingMaskIntoConstraints = NO;
    self.banner = banner;
    [top.view addSubview:banner];
    __weak UIView *weakBanner = banner;
    void (^dismiss)(void) = ^{ [weakBanner removeFromSuperview]; };
    UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
    config.title = SGL(@"settings.mod.capture.review", @"Review bug report");
    config.baseForegroundColor = UIColor.whiteColor;
    config.image = [UIImage systemImageNamed:@"exclamationmark.bubble"];
    config.imagePadding = 8;
    UIButton *review = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [review addAction:[UIAction actionWithHandler:^(UIAction *action) {
        UIViewController *presenter = capturePresenter();
        dismiss();
        if (!presenter) return;
        SGCapturePreview *preview = [SGCapturePreview new];
        preview.summary = captureSummary(recording);
        UINavigationController *sheet = [[UINavigationController alloc] initWithRootViewController:preview];
        sheet.modalPresentationStyle = UIModalPresentationPageSheet;
        SGPresentDark(sheet);
        [presenter presentViewController:sheet animated:YES completion:nil];
    }] forControlEvents:UIControlEventTouchUpInside];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeClose primaryAction:[UIAction actionWithHandler:^(UIAction *action) {
        dismiss();
    }]];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[review, close]];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [banner.contentView addSubview:row];
    UILayoutGuide *safe = top.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [banner.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [banner.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [banner.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-24],
        [row.topAnchor constraintEqualToAnchor:banner.contentView.topAnchor constant:4],
        [row.bottomAnchor constraintEqualToAnchor:banner.contentView.bottomAnchor constant:-4],
        [row.leadingAnchor constraintEqualToAnchor:banner.contentView.leadingAnchor constant:4],
        [row.trailingAnchor constraintEqualToAnchor:banner.contentView.trailingAnchor constant:-4],
        [close.widthAnchor constraintEqualToConstant:44],
        [close.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(bannerDuration * NSEC_PER_SEC)), dispatch_get_main_queue(), dismiss);
}
@end

void SGRefreshCaptureReport(void) {
    static SGCapturePrompt *prompt;
    if (SGHidden(SGKeyCaptureReport) && !SGHidden(SGKeyStock)) {
        if (!prompt) prompt = [SGCapturePrompt new];
    } else {
        [prompt stop];
        prompt = nil;
    }
}

__attribute__((constructor)) static void startCaptureReports(void) {
#if SG_DRIVER
    [NSNotificationCenter.defaultCenter addObserverForName:@"SGLiveActivityAction" object:nil queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            if ([note.object isEqual:@"capture.screenshot"])
                [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationUserDidTakeScreenshotNotification object:UIApplication.sharedApplication];
        }];
#endif
    if ([NSUserDefaults.standardUserDefaults boolForKey:SGKeyCaptureReport]) dispatch_async(dispatch_get_main_queue(), ^{
        SGRefreshCaptureReport();
    });
}
