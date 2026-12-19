#import "App/About/SGDiagnosticRedaction.m"

static UIApplicationState appState;
static BOOL captured, recordingReport, onboarding;
static NSTimeInterval uptime;
static NSString *version;
NSString *SGSpotifyVersion(void) { return version; }
BOOL SGReportRecordingActive(void) { return recordingReport; }
BOOL SGOnboardingShowing(void) { return onboarding; }
NSString *const SGRepoURL = @"https://example.invalid";
void SGOpenURL(NSString *url) { HARNESS_FAIL(@"unexpected external navigation"); }

@interface CaptureCenter : NSNotificationCenter
@property (nonatomic, strong) NSMutableSet *names;
@end
@implementation CaptureCenter
- (void)addObserver:(id)observer selector:(SEL)selector name:(NSString *)name object:(id)object {
    [self.names addObject:name];
    [super addObserver:observer selector:selector name:name object:object];
}
- (void)removeObserver:(id)observer {
    [super removeObserver:observer];
    [self.names removeAllObjects];
}
@end
static CaptureCenter *events;
@implementation NSNotificationCenter (CaptureFixture)
+ (NSNotificationCenter *)captureEvents { return events; }
@end
@implementation UIApplication (CaptureFixture)
- (UIApplicationState)captureAppState { return appState; }
@end
@implementation UIScreen (CaptureFixture)
- (BOOL)fixtureCaptured { return captured; }
@end
@implementation UIScene (CaptureFixture)
- (UISceneActivationState)captureSceneState { return UISceneActivationStateForegroundActive; }
@end
@implementation NSProcessInfo (CaptureFixture)
- (NSTimeInterval)captureTime { return uptime; }
@end
@implementation UIPasteboard (CaptureFixture)
+ (UIPasteboard *)capturePasteboard { HARNESS_FAIL(@"unexpected pasteboard access"); }
@end

#define defaultCenter captureEvents
#define applicationState captureAppState
#define activationState captureSceneState
#define isCaptured fixtureCaptured
#define systemUptime captureTime
#define generalPasteboard capturePasteboard
#import "App/About/CaptureReport.m"
#undef generalPasteboard
#undef systemUptime
#undef isCaptured
#undef activationState
#undef applicationState
#undef defaultCenter

static void screenshot(void) {
    [events postNotificationName:UIApplicationUserDidTakeScreenshotNotification object:UIApplication.sharedApplication];
}
static void setCaptured(BOOL on) {
    captured = on;
    [events postNotificationName:UIScreenCapturedDidChangeNotification object:UIScreen.mainScreen];
}
static NSArray *descendants(UIView *view, Class type) {
    NSMutableArray *found = [NSMutableArray array];
    for (UIView *child in view.subviews) {
        if ([child isKindOfClass:type]) [found addObject:child];
        else [found addObjectsFromArray:descendants(child, type)];
    }
    return found;
}
static NSString *review(void) {
    NSArray *buttons = descendants(owner.view, UIButton.class);
    HARNESS_CHECK(buttons.count == 2 && !owner.last);
    [buttons.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK([owner.last isKindOfClass:UINavigationController.class]);
    UIViewController *preview = [(UINavigationController *)owner.last topViewController];
    HARNESS_CHECK(descendants(preview.view, UIButton.class).count == 3 && !preview.presentedViewController);
    return [descendants(preview.view, UILabel.class).firstObject text];
}
static void checkCaptureReports(UIWindowScene *scene) {
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    owner = [ExportPresenter new];
    window.rootViewController = owner;
    [window makeKeyAndVisible];
    events = [CaptureCenter new];
    events.names = [NSMutableSet set];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults removeObjectForKey:SGKeyCaptureReport];
    SGSetEnabled(SGKeyStock, NO);
    SGRefreshCaptureReport();
    screenshot();
    setCaptured(YES);
    setCaptured(NO);
    HARNESS_CHECK(!events.names.count && !descendants(owner.view, UIButton.class).count);
    SGSetEnabled(SGKeyCaptureReport, YES);
    SGSetEnabled(SGKeyStock, YES);
    SGRefreshCaptureReport();
    HARNESS_CHECK(!events.names.count);
    SGSetEnabled(SGKeyStock, NO);
    SGRefreshCaptureReport();
    HARNESS_CHECK([events.names containsObject:UIApplicationUserDidTakeScreenshotNotification] &&
                  [events.names containsObject:UIScreenCapturedDidChangeNotification]);
    setCaptured(NO);
    setCaptured(YES);
    appState = UIApplicationStateBackground;
    setCaptured(NO);
    screenshot();
    appState = UIApplicationStateInactive;
    screenshot();
    appState = UIApplicationStateActive;
    setCaptured(NO);
    onboarding = YES;
    screenshot();
    onboarding = NO;
    recordingReport = YES;
    setCaptured(YES);
    screenshot();
    recordingReport = NO;
    setCaptured(NO);
    owner.view.userInteractionEnabled = NO;
    screenshot();
    owner.view.userInteractionEnabled = YES;
    HARNESS_CHECK(!descendants(owner.view, UIButton.class).count && !owner.last);
    [defaults setObject:@"private.example" forKey:SGKeySponsorBlockServer];
    [defaults setObject:@"Private song" forKey:@"spotifyglass.history"];
    version = @"9.1.90";
    screenshot();
    screenshot();
    uptime += 60;
    screenshot();
    struct utsname system;
    HARNESS_CHECK(uname(&system) == 0);
    NSString *expected = [NSString stringWithFormat:@"Retrine test\nSpotify 9.1.90\niOS %@\n%s\nnative\nScreenshot",
                          UIDevice.currentDevice.systemVersion, system.machine];
    HARNESS_CHECK([review() isEqual:expected]);
    UIViewController *sheet = owner.last;
    screenshot();
    HARNESS_CHECK(owner.last == sheet && !descendants(owner.view, UIButton.class).count);
    owner.last = nil;
    setCaptured(YES);
    HARNESS_CHECK(!descendants(owner.view, UIButton.class).count);
    setCaptured(NO);
    version = @"9.1.90\nperson@example.invalid\nBearer fixture";
    NSString *summary = review();
    HARNESS_CHECK([summary hasSuffix:@"Screen recording"] && ![summary containsString:@"@"] && ![summary containsString:@"fixture"]);
    owner.last = nil;
    [events postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    screenshot();
    HARNESS_CHECK(!descendants(owner.view, UIButton.class).count);
    uptime += 60;
    setCaptured(NO);
    HARNESS_CHECK(!descendants(owner.view, UIButton.class).count);
    screenshot();
    HARNESS_CHECK(descendants(owner.view, UIButton.class).count == 2);
    SGSetEnabled(SGKeyCaptureReport, NO);
    SGRefreshCaptureReport();
    uptime += 60;
    screenshot();
    setCaptured(YES);
    setCaptured(NO);
    HARNESS_CHECK(!events.names.count && !owner.last && !descendants(owner.view, UIButton.class).count);
    window.hidden = YES;
    owner = nil;
    puts("capture reports: opt-in, stock, transitions, foreground, debounce, manual preview and private metadata ok");
}
