// The one thing the mod says for itself, unasked: a release newer than this build is out. Nobody
// opens Retrine Settings to look, so the check runs on its own a few seconds after Spotify comes up and
// a release nobody has been told about brings a sheet -- once per release, and never over the
// welcome tour, the signing fix or anything else holding the screen, which it waits out.
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "About.h"
#import "Updater/SGUpdaterViews.h"
#import "App/Onboarding/Onboarding.h"

static NSString *const kTold = @"spotifyglass.update.told";
static const NSTimeInterval kSettle = 6;   // after the app comes up, for its own screens to land
static const NSTimeInterval kRetry = 4;
static const NSInteger kTries = 15;        // a minute of waiting for the screen, then not this run

static BOOL sg_offered;   // once a run, whatever else happens

// Everything that has changed since this build, newest release first, which is what the sheet counts
// and reads the first lines of.
static NSArray<SGUpdateChange *> *changesSinceThisBuild(void) {
    NSMutableArray<SGUpdateChange *> *changes = [NSMutableArray array];
    for (SGUpdateRelease *release in SGUpdateReleases()) {
        if (!SGUpdateIsNewer(release.version)) break;
        [changes addObjectsFromArray:release.changes];
    }
    return changes;
}

static UIColor *accent(void) {
    return [UIColor colorWithRed:30/255.0 green:215/255.0 blue:96/255.0 alpha:1];
}

static UIStackView *chip(NSString *text, BOOL beta) {
    UIColor *color = beta ? UIColor.systemOrangeColor : accent();
    UILabel *label = SGUpdateLabel(text, beta ? 11 : 12, UIFontWeightSemibold, color);
    label.font = SGMonospacedDigitsFont(label.font);
    label.textAlignment = NSTextAlignmentCenter;
    UIStackView *stack = SGUpdateStack(@[label], 0);
    stack.layoutMargins = UIEdgeInsetsMake(4, 9, 4, 9);
    stack.layoutMarginsRelativeArrangement = YES;
    stack.backgroundColor = [color colorWithAlphaComponent:beta ? 0.18 : 0.14];
    stack.layer.cornerRadius = 12;
    stack.layer.borderWidth = beta ? 0 : 0.75;
    stack.layer.borderColor = [color colorWithAlphaComponent:0.26].CGColor;
    return stack;
}

static UIView *changeCard(void) {
    NSArray<SGUpdateChange *> *changes = changesSinceThisBuild();
    UIStackView *card = SGUpdateStack(@[], 9);
    NSUInteger shown = MIN(changes.count, 3u);
    for (NSUInteger i = 0; i < shown; ++i) {
        UILabel *text = SGUpdateLabel(changes[i].highlight, 13, UIFontWeightRegular, [UIColor colorWithWhite:1 alpha:0.9]);
        UIView *dot = [UIView new];
        dot.backgroundColor = accent();
        dot.layer.cornerRadius = 3;
        [dot.heightAnchor constraintEqualToConstant:6].active = YES;
        [dot.widthAnchor constraintEqualToConstant:6].active = YES;
        UIStackView *bullet = SGUpdateStack(@[dot], 0);
        bullet.layoutMarginsRelativeArrangement = YES;
        bullet.layoutMargins = UIEdgeInsetsMake(5, 0, 0, 0);
        UIStackView *row = SGUpdateStack(@[bullet, text], 9);
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentTop;
        [card addArrangedSubview:row];
    }
    if (shown) [card addArrangedSubview:SGUpdateRule()];
    UIColor *secondary = [UIColor colorWithWhite:1 alpha:0.72];
    NSUInteger count = changes.count - shown;
    NSString *more = count ? [NSString stringWithFormat:SGL(@"settings.mod.update.notice.more_changes", @"and %lu more improvements"), (unsigned long)count] : nil;
    UILabel *spotify = SGUpdateLabel([@"Spotify " stringByAppendingString:SGSpotifyVersion()], 12, UIFontWeightRegular, secondary);
    spotify.textAlignment = NSTextAlignmentRight;
    UIStackView *footer = SGUpdateStack(@[SGUpdateLabel(more, 12, UIFontWeightRegular, secondary), spotify], 6);
    footer.axis = SGAccessibilityTextSize() ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    footer.alignment = SGAccessibilityTextSize() ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    [spotify setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
    [card addArrangedSubview:footer];
    card.layoutMargins = UIEdgeInsetsMake(12, 14, 12, 14);
    card.layoutMarginsRelativeArrangement = YES;
    card.backgroundColor = [UIColor colorWithWhite:1 alpha:0.05];
    card.layer.cornerRadius = 18;
    card.layer.borderWidth = 0.75;
    card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.08].CGColor;
    return card;
}

@interface SGUpdateNoticeController : UIViewController <UIGestureRecognizerDelegate>
@property (nonatomic, strong) SGUpdateRelease *announcement;
@end

@implementation SGUpdateNoticeController {
    UIView *_sheet;
    UIScrollView *_scroll;
    CAGradientLayer *_light;
}

- (UIButton *)action:(NSString *)title primary:(BOOL)primary {
    UIButtonConfiguration *config = UIButtonConfiguration.filledButtonConfiguration;
    config.title = title;
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.titleLineBreakMode = NSLineBreakByWordWrapping;
    config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        UIFont *base = [UIFont systemFontOfSize:primary ? 15 : 14 weight:primary ? UIFontWeightBold : UIFontWeightSemibold];
        return @{NSFontAttributeName:[UIFontMetrics.defaultMetrics scaledFontForFont:base maximumPointSize:24]};
    };
    config.baseBackgroundColor = primary ? accent() : [UIColor colorWithWhite:1 alpha:0.06];
    config.baseForegroundColor = primary ? [UIColor colorWithRed:0.03 green:0.16 blue:0.08 alpha:1] : UIColor.whiteColor;
    config.background.strokeColor = [UIColor colorWithWhite:1 alpha:primary ? 0.22 : 0.1];
    config.background.strokeWidth = 1;
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:primary ? 48 : 44].active = YES;
    [button addTarget:self action:primary ? @selector(update) : @selector(close) forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIControl *scrim = [[UIControl alloc] initWithFrame:self.view.bounds];
    scrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scrim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.56];
    [scrim addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:scrim];
    _sheet = [UIView new];
    SGUpdateGlass(_sheet, 34);
    _sheet.backgroundColor = [UIColor colorWithRed:0.102 green:0.11 blue:0.125 alpha:0.88];
    _sheet.clipsToBounds = YES;
    [self.view addSubview:_sheet];
    _light = [CAGradientLayer layer];
    _light.colors = @[(id)[accent() colorWithAlphaComponent:0.2].CGColor, (id)UIColor.clearColor.CGColor];
    _light.type = kCAGradientLayerRadial;
    _light.startPoint = CGPointMake(0.5, -0.15);
    _light.endPoint = CGPointMake(1.2, 0.55);
    [_sheet.layer addSublayer:_light];
    UIView *grabber = [UIView new];
    grabber.layer.cornerRadius = 2;
    grabber.backgroundColor = [UIColor colorWithWhite:1 alpha:0.26];
    [_sheet addSubview:grabber];
    UIScrollView *scroll = _scroll = [UIScrollView new];
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [_sheet addSubview:scroll];
    UIButton *close = SGUpdateClose(self, @selector(close));
    [_sheet addSubview:close];
    UIStackView *chips = SGUpdateStack(@[chip([NSString stringWithFormat:@"%s → %@", SG_VERSION, _announcement.version], NO)], 8);
    if (_announcement.prerelease) [chips addArrangedSubview:chip(SGL(@"updater.beta", @"Beta"), YES)];
    chips.axis = SGAccessibilityTextSize() ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    chips.alignment = UIStackViewAlignmentCenter;
    UIView *versions = [UIView new];
    [versions addSubview:chips];
    UILabel *title = SGUpdateLabel(SGL(@"settings.mod.update.notice.alert.title", @"Retrine update available"), 22, UIFontWeightBold, UIColor.whiteColor);
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    UILabel *subtitle = SGUpdateLabel(SGL(@"settings.mod.update.notice.subtitle", @"Sign and install directly inside the app."),
                                     13, UIFontWeightRegular, [UIColor colorWithWhite:1 alpha:0.72]);
    UIStackView *content = SGUpdateStack(@[versions, title, subtitle, changeCard()], 8);
    [content setCustomSpacing:5 afterView:title];
    [content setCustomSpacing:14 afterView:subtitle];
    [scroll addSubview:content];
    UIStackView *actions = SGUpdateStack(@[
        [self action:SGL(@"settings.mod.update.notice.action.update", @"Update") primary:YES],
        [self action:SGL(@"settings.mod.update.notice.action.not_now", @"Not now") primary:NO]
    ], 8);
    [_sheet addSubview:actions];
    for (UIView *view in @[_sheet, grabber, close, scroll, chips, content, actions]) view.translatesAutoresizingMaskIntoConstraints = NO;
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    NSLayoutConstraint *width = [_sheet.widthAnchor constraintEqualToAnchor:safe.widthAnchor constant:-20];
    width.priority = UILayoutPriorityDefaultHigh;
    NSLayoutConstraint *fit = [scroll.heightAnchor constraintEqualToAnchor:content.heightAnchor];
    fit.priority = UILayoutPriorityDefaultHigh - 1;
    [NSLayoutConstraint activateConstraints:@[
        width, fit,
        [_sheet.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-20],
        [_sheet.widthAnchor constraintLessThanOrEqualToConstant:540],
        [_sheet.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_sheet.topAnchor constraintGreaterThanOrEqualToAnchor:safe.topAnchor constant:12],
        [_sheet.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-14],
        [grabber.widthAnchor constraintEqualToConstant:38], [grabber.heightAnchor constraintEqualToConstant:4],
        [grabber.centerXAnchor constraintEqualToAnchor:_sheet.centerXAnchor],
        [grabber.topAnchor constraintEqualToAnchor:_sheet.topAnchor constant:10],
        [close.trailingAnchor constraintEqualToAnchor:_sheet.trailingAnchor constant:-11],
        [close.topAnchor constraintEqualToAnchor:_sheet.topAnchor constant:11],
        [close.widthAnchor constraintEqualToConstant:44], [close.heightAnchor constraintEqualToConstant:44],
        [scroll.topAnchor constraintEqualToAnchor:grabber.bottomAnchor constant:14],
        [scroll.leadingAnchor constraintEqualToAnchor:_sheet.leadingAnchor constant:20],
        [scroll.trailingAnchor constraintEqualToAnchor:_sheet.trailingAnchor constant:-20],
        [chips.leadingAnchor constraintEqualToAnchor:versions.leadingAnchor],
        [chips.trailingAnchor constraintLessThanOrEqualToAnchor:versions.trailingAnchor constant:-42],
        [chips.topAnchor constraintEqualToAnchor:versions.topAnchor],
        [chips.bottomAnchor constraintEqualToAnchor:versions.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [content.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [actions.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:16],
        [actions.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor],
        [actions.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor],
        [actions.bottomAnchor constraintEqualToAnchor:_sheet.bottomAnchor constant:-20]
    ]];
    UISwipeGestureRecognizer *down = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(close)];
    down.direction = UISwipeGestureRecognizerDirectionDown;
    down.delegate = self;
    [_sheet addGestureRecognizer:down];
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    return _scroll.contentOffset.y <= 0 || !CGRectContainsPoint(_scroll.frame, [gesture locationInView:_sheet]);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return other == _scroll.panGestureRecognizer;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _light.frame = _sheet.bounds;
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (BOOL)accessibilityPerformEscape { [self close]; return YES; }

- (void)update {
    [self dismissViewControllerAnimated:YES completion:^{
        UIViewController *top = SGTopController();
        if (top.viewIfLoaded.window && !top.presentedViewController) SGShowPage(top, SGUpdatePage());
    }];
}
@end

static void offerWhenClear(NSInteger tries) {
    if (sg_offered) return;
    NSString *version = SGUpdateVersion();
    if (!version || !SGEnabled(SGKeyUpdateNotice)) return;
    if ([[NSUserDefaults.standardUserDefaults stringForKey:kTold] isEqualToString:version]) return;
    UIViewController *top = SGTopController();
    // The tour, the signing sheet and Spotify's own alerts own the screen first; a sheet presented
    // from one of them lands nowhere, so this one waits its turn and gives up rather than nagging.
    if (!top.viewIfLoaded.window || SGOnboardingShowing() || [top isKindOfClass:UIAlertController.class] ||
        top.presentingViewController || top.presentedViewController || top.transitionCoordinator ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        if (tries <= 0) {
            SGLog(@"update notice: the screen stayed busy, %@ waits for Retrine Settings", version);
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRetry * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            offerWhenClear(tries - 1);
        });
        return;
    }

    sg_offered = YES;
    // Told before it is read, not after: a sheet dismissed by a tap outside it, or by Spotify going
    // away under it, is still a sheet this release has had.
    [NSUserDefaults.standardUserDefaults setObject:version forKey:kTold];
    SGUpdateNoticeController *sheet = [SGUpdateNoticeController new];
    sheet.announcement = SGUpdateNewestRelease();
    sheet.modalPresentationStyle = UIModalPresentationOverFullScreen;
    sheet.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    SGPresentDark(sheet);
    [top presentViewController:sheet animated:YES completion:nil];
    SGLog(@"update notice: offered %@ over %@", version, NSStringFromClass(top.class));
}

void SGWatchForUpdates(void) {
    // Once per launch, a few seconds after Spotify first comes to the front.
    __block __weak id active;
    active = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
        [NSNotificationCenter.defaultCenter removeObserver:active];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSettle * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!SGEnabled(SGKeyUpdateNotice)) return;
            BOOL checking = SGCheckForUpdate(NO);
            if (SGUpdateVersion()) {   // the last check knows one already
                offerWhenClear(kTries);
            }
            // A cached release told on a previous launch does not consume this
            // launch's offer. The check may find one the user has not seen.
            if (checking && !sg_offered) {
                __block __weak id landed;
                landed = [NSNotificationCenter.defaultCenter addObserverForName:SGUpdateCheckedNotification
                                                                                    object:nil
                                                                                     queue:NSOperationQueue.mainQueue
                                                                                usingBlock:^(NSNotification *n) {
                    [NSNotificationCenter.defaultCenter removeObserver:landed];
                    offerWhenClear(kTries);
                }];
            }
        });
    }];
}
