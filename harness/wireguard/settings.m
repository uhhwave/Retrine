// UIKit integration fixture. Real settings controller/localization, stubbed tunnel service.
#import <Security/Security.h>
#import <stdatomic.h>
#import "Shared/WireGuard/SGWGSettingsController.h"
#import "Shared/WireGuard/SGWGCore.h"
#import "Shared/WireGuard/SGWGSettingsState.h"
#import "Core/SGLocalize.h"
#import "Core/SGPrefs.h"

@interface SGWGSettingsController (WGSettingsHarness)
- (void)importText:(NSString *)text fromPasteboard:(UIPasteboard *)pasteboard;
- (void)saveConnection;
- (void)reloadState;
@end
#import "../shared/standalone-page-style.inc"
#import "Core/SGGlass.h"
#import "../harness-fail.h"
#import "../timer-lifecycle.h"

// Settings/SGPageStyle.m pulls in the whole prefs layer, so the fixture carries the few functions the page draws with.
UIColor *SGGrey(void) { return [UIColor colorWithRed:0xEB / 255.0 green:0xEB / 255.0 blue:0xF5 / 255.0 alpha:0.6]; }
UIColor *SGGreen(void) { return [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1]; }
UIColor *SGOnAccent(void) { return UIColor.blackColor; }
UIColor *SGRed(void) { return [UIColor colorWithRed:0xFF / 255.0 green:0x45 / 255.0 blue:0x3A / 255.0 alpha:1]; }
UIColor *SGCardBackground(void) { return [UIColor colorWithRed:0x1C / 255.0 green:0x1C / 255.0 blue:0x1E / 255.0 alpha:1]; }
UIFont *SGTitleFont(void) { return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[UIFont systemFontOfSize:13]]; }
UIFont *SGSubtitleFont(void) { return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleFootnote] scaledFontForFont:[UIFont systemFontOfSize:11]]; }
UIFont *SGCappedFont(UIFont *font, CGFloat largest) { return font.pointSize > largest ? [font fontWithSize:largest] : font; }
CGFloat SGSectionHeaderHeight(void) { return MAX(38, ceil(SGSubtitleFont().lineHeight) + 14); }
const CGFloat SGSectionGap = 20;
void SGFillCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbolName) {
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = title;
    content.secondaryText = subtitle;
    content.textProperties.font = SGTitleFont();
    content.textProperties.color = color ?: UIColor.whiteColor;
    content.secondaryTextProperties.font = SGSubtitleFont();
    content.secondaryTextProperties.color = SGGrey();
    content.textToSecondaryTextVerticalPadding = 2;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(11, 16, 11, 16);
    cell.contentConfiguration = content;
    cell.backgroundColor = SGCardBackground();
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
}
static CGFloat NoteHeight(UITableView *table, NSString *text) {
    return ceil([text boundingRectWithSize:CGSizeMake(table.bounds.size.width - 32, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName: SGSubtitleFont()} context:nil].size.height);
}
UIView *SGSectionHeader(UITableView *table, NSString *title) {
    UILabel *label = [UILabel new];
    label.text = title.uppercaseString;
    label.font = SGSubtitleFont();
    label.textColor = SGGrey();
    CGFloat height = ceil(label.font.lineHeight);
    label.frame = CGRectMake(16, SGSectionHeaderHeight() - 7 - height, table.bounds.size.width - 32, height);
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, SGSectionHeaderHeight())];
    [header addSubview:label];
    return header;
}
CGFloat SGSectionFooterHeight(UITableView *table, NSString *text) { return 8 + NoteHeight(table, text) + 12; }
UIView *SGSectionFooter(UITableView *table, NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = SGSubtitleFont();
    label.textColor = SGGrey();
    label.numberOfLines = 0;
    label.frame = CGRectMake(16, 8, table.bounds.size.width - 32, NoteHeight(table, text));
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, SGSectionFooterHeight(table, text))];
    [footer addSubview:label];
    return footer;
}
void SGInsetForBars(UITableView *table) {}
void SGPresentDark(UIViewController *page) { page.overrideUserInterfaceStyle = UIUserInterfaceStyleDark; }
NSString *const SGWGKindWireGuard = @"wireguard", *const SGWGKindHTTP = @"http", *const SGWGKindHTTPS = @"https", *const SGWGKindSOCKS5 = @"socks5";
static BOOL enabled;
static BOOL activeTunnel, alternateProfile;
static BOOL recoveryFixture, readyFixture;
static SGWGState currentStateFixture = SGWGStateOff;
static NSString *savedKindFixture = @"wireguard";
static BOOL supportedOSFixture = YES;
static atomic_bool hasProfileFixture;
static dispatch_block_t duringSnapshot;
static dispatch_block_t duringImport;
static BOOL importSucceedsFixture;
static SGWGFailureReason currentFailureFixture = SGWGFailureNone;
static SGWGFailureReason preflightFailureFixture = SGWGFailureNone;
static OSStatus preflightCredStatusFixture = errSecSuccess;
static OSStatus failedCredStatusFixture = errSecSuccess;
BOOL SGWGSettingEnabled(void) { return enabled; }
void SGWGSetSettingEnabled(BOOL value) { enabled = value; }
static SGWGLyricsRoute lyricsRoute;
SGWGLyricsRoute SGWGSettingLyricsRoute(void) { return lyricsRoute; }
void SGWGSetSettingLyricsRoute(SGWGLyricsRoute value) { lyricsRoute = value; }
NSString *SGWGSettingKind(void) { return savedKindFixture; }
NSData *SGWGConnectionIdentity(void) {
    NSString *name = [savedKindFixture isEqual:SGWGKindWireGuard] && alternateProfile ? @"alternate" : savedKindFixture;
    return [name dataUsingEncoding:NSUTF8StringEncoding];
}
NSDictionary *SGWGSettingExternalProxy(void) { return @{}; }
BOOL SGWGSaveConnection(NSString *k, NSString *h, NSString *p, NSString *u, NSString *pw, NSString **reason) { savedKindFixture = k; return YES; }
NSString *SGWGActiveKind(void) { return @""; }
BOOL SGWGActiveThisLaunch(void) { return recoveryFixture || activeTunnel; }
BOOL SGWGIsSupportedOS(void) { return supportedOSFixture; }
BOOL SGWGIsSupportedVersion(void) { return YES; }
SGWGAdmissionStatus SGWGInspectAdmission(void) { return SGWGAdmissionOK; }
SGWGEngineLoadStatus SGWGPreflightEngineLoad(void) { return SGWGEngineLoadOK; }
SGWGFailureReason SGWGCurrentFailureReason(void) { return currentFailureFixture; }
SGWGFailureReason SGWGPreflightFailureReason(NSString *kind, OSStatus *outCredentialStatus) {
    HARNESS_CHECK(NSThread.isMainThread);
    if (outCredentialStatus) *outCredentialStatus = preflightCredStatusFixture;
    return preflightFailureFixture;
}
OSStatus SGWGFailedCredentialStatus(void) { return failedCredStatusFixture; }
BOOL SGWGReady(void) { return readyFixture; }
BOOL SGWGExternalRoutePending(NSString *kind) { return recoveryFixture && [kind isEqual:SGWGKindSOCKS5]; }
dispatch_block_t SGWGRecoveryPresentationCompletion(BOOL *restartRequired) {
    static BOOL presented, restarted;
    *restartRequired = readyFixture;
    if (readyFixture) {
        if (restarted) return nil;
        return ^{ restarted = YES; };
    }
    if (presented) return nil;
    return ^{ presented = YES; };
}
BOOL SGWGGuardsInstalled(void) { return NO; }
SGWGState SGWGCurrentState(void) { return currentStateFixture; }
NSDictionary *SGWGStoredProfileSummary(void) {
    if (!hasProfileFixture) return nil;
    return @{@"addresses": @[@"10.2.0.2/32"], @"dns": @[@"10.2.0.1"], @"endpoint": @"1.2.3.4:51820", @"mtu": @1280, @"keepalive": @25, @"presharedKey": @NO};
}
SGWGFailureReason SGWGReadSettingsSnapshot(NSString *kind, OSStatus *status, BOOL *present, NSDictionary **summary) {
    HARNESS_CHECK(!NSThread.isMainThread);
    BOOL tunnel = [kind isEqual:SGWGKindWireGuard];
    *summary = tunnel ? SGWGStoredProfileSummary() : nil;
    *present = tunnel ? *summary != nil : [kind isEqual:SGWGKindHTTPS];
    *status = *present ? errSecSuccess : errSecItemNotFound;
    SGWGFailureReason reason = *present ? SGWGFailureNone :
        (tunnel ? SGWGFailureProfileMissing : SGWGFailureProxyPasswordMissing);
    dispatch_block_t step = duringSnapshot;
    duringSnapshot = nil;
    if (step) dispatch_sync(dispatch_get_main_queue(), step);
    return reason;
}
BOOL SGWGImportProfile(NSString *text, NSString **reason) {
    if (duringImport) duringImport();
    if (!importSucceedsFixture) return NO;
    hasProfileFixture = YES;
    alternateProfile = [text isEqual:@"alternate"];
    return YES;
}
BOOL SGWGDeleteProfile(NSString **reason) { hasProfileFixture = NO; return YES; }
NSDictionary *SGWGEngineStatus(void) { HARNESS_CHECK(!recoveryFixture); return @{}; }
void SGWGLookupInTunnel(NSString *host, void (^completion)(NSDictionary *)) { completion(@{@"ok":@NO}); }
NSURLSession *SGWGTunnelSession(id<NSURLSessionDelegate> delegate) { return nil; }
NSString *SGWGDiagnosticsReport(NSDictionary *checks) { return @"fixture"; }
NSString *SGWGRedactText(NSString *text) { return text; }
NSArray *SGWGScanTransportClasses(void) { return @[]; }

@interface FixturePasteboard : NSObject
@property(nonatomic, copy) NSArray *items;
@property(nonatomic) NSInteger changeCount;
@end

@implementation FixturePasteboard
- (void)setItems:(NSArray *)items {
    _items = [items copy];
    _changeCount++;
}
- (NSInteger)numberOfItems { return self.items.count; }
- (NSString *)string { return self.items.firstObject[@"public.utf8-plain-text"]; }
@end

static void checkClipboardImport(SGWGSettingsController *page) {
    FixturePasteboard *board = [FixturePasteboard new];
    void (^paste)(void) = ^{ [page importText:nil fromPasteboard:(id)board]; };
    NSDictionary *image = @{@"public.png": [NSData data]};
    NSDictionary *profile = @{@"public.utf8-plain-text": @"original"};
    NSDictionary *invalid = @{@"public.utf8-plain-text": @"unrelated"};
    NSDictionary *oversized = @{@"public.utf8-plain-text":
        [@"" stringByPaddingToLength:65537 withString:@"x" startingAtIndex:0]};
    importSucceedsFixture = YES;
    for (NSArray *items in @[@[image], @[oversized], @[profile, image]]) {
        board.items = items;
        paste();
        HARNESS_CHECK([board.items isEqual:items]);
    }
    importSucceedsFixture = NO;
    for (NSDictionary *item in @[invalid, profile]) {
        board.items = @[item];
        paste();
        HARNESS_CHECK([board.items isEqual:@[item]]);
    }
    importSucceedsFixture = YES;
    for (NSDictionary *replacement in @[invalid, profile]) {
        board.items = @[profile];
        duringImport = ^{ board.items = @[replacement]; };
        paste();
        duringImport = nil;
        HARNESS_CHECK([board.items isEqual:@[replacement]]);
    }
    board.items = @[profile];
    paste();
    HARNESS_CHECK(board.items.count == 0);
}

static void checkPendingRecovery(void) {
    SGHarnessBeginTimerCapture();
    recoveryFixture = YES;
    currentFailureFixture = SGWGFailureImageUUIDMismatch;
    sg_testAppState = UIApplicationStateBackground;
    __block NSUInteger alerts = 0;
    __block NSString *lastMessage = nil;
    Method present = class_getInstanceMethod(UIViewController.class, @selector(presentViewController:animated:completion:));
    IMP original = method_getImplementation(present);
    IMP capture = imp_implementationWithBlock(^(id owner, UIViewController *page, BOOL animated, void (^done)(void)) {
        HARNESS_CHECK([page isKindOfClass:UIAlertController.class]);
        lastMessage = ((UIAlertController *)page).message;
        alerts++;
        if (done) done();
    });
    method_setImplementation(present, capture);
    SGWGNotifyRecovery();
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(alerts == 0);
        sg_testAppState = UIApplicationStateActive;
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(alerts == 1);
            HARNESS_CHECK([lastMessage containsString:@"binary"] || [lastMessage containsString:@"binaries"] || [lastMessage containsString:@"바이너리"]);
            SGWGNotifyRecovery();
            [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(alerts == 1);
                readyFixture = YES;
                SGWGNotifyRecovery();
                dispatch_async(dispatch_get_main_queue(), ^{
                    HARNESS_CHECK(alerts == 2);
                    HARNESS_CHECK([lastMessage isEqual:SGL(@"settings.wireguard.restart_message", @"Fully close and reopen Spotify to apply this setting.")]);
                    method_setImplementation(present, original);
                    imp_removeBlock(capture);
                    SGHarnessEndTimerCapture();
                    puts("PASS foreground outage and recovered restart notices are presented separately");
                    exit(0);
                });
            });
        });
    });
}

static void afterSnapshots(SGWGSettingsController *page, dispatch_block_t check) {
    dispatch_queue_t queue = [page valueForKey:@"statusQueue"];
    dispatch_async(queue, ^{ dispatch_async(dispatch_get_main_queue(), check); });
}

static void checkDismissal(dispatch_block_t done) {
    __block SGWGSettingsController *page = [SGWGSettingsController new];
    __weak SGWGSettingsController *weakPage = page;
    duringSnapshot = ^{
        [page viewDidDisappear:NO];
        page = nil;
        HARNESS_CHECK(!weakPage);
    };
    @autoreleasepool {
        [page loadViewIfNeeded];
        afterSnapshots(page, done);
    }
}

static void checkSnapshotRaces(SGWGSettingsController *page, dispatch_block_t done) {
    UISegmentedControl *kind = [page valueForKey:@"kindControl"];
    UITextField *password = [page valueForKey:@"passField"];
    UITextField *host = [page valueForKey:@"hostField"];
    savedKindFixture = SGWGKindWireGuard;
    importSucceedsFixture = YES;
    hasProfileFixture = NO;
    duringSnapshot = ^{
        HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:2] == 1);
        savedKindFixture = SGWGKindSOCKS5;
        duringSnapshot = ^{
            // The pre-import result has reached the main queue, but must not replace the loading row.
            HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:2] == 1);
        };
        [page importText:@"[Interface]\n" fromPasteboard:nil];
        afterSnapshots(page, ^{
            HARNESS_CHECK(kind.selectedSegmentIndex == 0);
            HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:2] == 7);
            duringSnapshot = ^{
                duringSnapshot = ^{
                    HARNESS_CHECK(!password.placeholder.length && kind.selectedSegmentIndex == 2);
                };
                kind.selectedSegmentIndex = 2;
                [kind sendActionsForControlEvents:UIControlEventValueChanged];
                host.text = @"edited.example";
                password.text = NSUUID.UUID.UUIDString;
                NSString *edited = password.text;
                afterSnapshots(page, ^{
                    HARNESS_CHECK([password.placeholder isEqual:SGL(@"settings.wireguard.password_saved", @"saved (leave empty to keep)")]);
                    HARNESS_CHECK([password.text isEqual:edited] && [host.text isEqual:@"edited.example"]);
                    host.text = password.text = nil;
                    checkDismissal(done);
                });
            };
            kind.selectedSegmentIndex = 1;
            [kind sendActionsForControlEvents:UIControlEventValueChanged];
        });
    };
    [page reloadState];
}

@interface WGSettingsApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation WGSettingsApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    SGWGSettingsController *page = [SGWGSettingsController new];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"background-check"]) {
        SGHarnessCheckPageBackground(page);
        puts("PASS WireGuard status refresh stops in background and resumes only when visible");
        exit(0);
    }
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.traitOverrides.displayScale = 2;
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:page];
    [self.window makeKeyAndVisible];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"recovery-check"]) {
        __block BOOL started = NO;
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (started) return;
            started = YES;
            dispatch_async(dispatch_get_main_queue(), ^{ checkPendingRecovery(); });
        }];
        return YES;
    }
    [page loadViewIfNeeded];
    afterSnapshots(page, ^{
        HARNESS_CHECK([page numberOfSectionsInTableView:page.tableView] == 6);
        HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:3] == 3);
        [page tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:3]];
        HARNESS_CHECK(lyricsRoute == SGWGLyricsBlockedDirect);
        HARNESS_CHECK([page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:3]].accessoryType == UITableViewCellAccessoryCheckmark);
        HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:2] == 2);
        HARNESS_CHECK(((UITextField *)[page valueForKey:@"passField"]).secureTextEntry);
        HARNESS_CHECK(page.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
        // Change modes repeatedly: no constraints left attached to old cells, no hidden profile rows.
        UISegmentedControl *kind = [page valueForKey:@"kindControl"];
        for (NSInteger i=0; i<8; i++) {
            kind.selectedSegmentIndex = i%4;
            [kind sendActionsForControlEvents:UIControlEventValueChanged];
            [page.tableView layoutIfNeeded];
            HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:2] == (i%4 ? 0 : 2));
        }
        if (![NSProcessInfo.processInfo.arguments containsObject:@"proxy"]) {
            kind.selectedSegmentIndex = 0;
            [kind sendActionsForControlEvents:UIControlEventValueChanged];
        }
        HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:1] == (kind.selectedSegmentIndex ? 5 : 0));

        // Verify toggle guards, preflight failure guidance, and non-snap-back profile import.
        __block NSString *alertTitle = nil, *alertMessage = nil;
        Method present = class_getInstanceMethod(UIViewController.class, @selector(presentViewController:animated:completion:));
        IMP original = method_getImplementation(present);
        IMP capture = imp_implementationWithBlock(^(id owner, UIViewController *presented, BOOL animated, void (^done)(void)) {
            if ([presented isKindOfClass:UIAlertController.class]) {
                alertTitle = ((UIAlertController *)presented).title;
                alertMessage = ((UIAlertController *)presented).message;
            }
            if (done) done();
        });
        method_setImplementation(present, capture);

        UISwitch *toggle = [page valueForKey:@"enabledSwitch"];
        enabled = activeTunnel = hasProfileFixture = importSucceedsFixture = YES;
        [page reloadState];
        [page saveConnection];
        HARNESS_CHECK(SGRestartCount() == 0);
        kind.selectedSegmentIndex = 3;
        [kind sendActionsForControlEvents:UIControlEventValueChanged];
        [page saveConnection];
        HARNESS_CHECK(SGRestartCount() == 1);
        kind.selectedSegmentIndex = 0;
        [kind sendActionsForControlEvents:UIControlEventValueChanged];
        [page saveConnection];
        HARNESS_CHECK(SGRestartCount() == 0);
        toggle.on = NO;
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        HARNESS_CHECK(!enabled && SGRestartCount() == 1);
        [page importText:@"alternate" fromPasteboard:nil];
        toggle.on = YES;
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        HARNESS_CHECK(enabled && SGRestartCount() == 1);
        [page importText:@"original" fromPasteboard:nil];
        HARNESS_CHECK(SGRestartCount() == 0);
        checkClipboardImport(page);
        if ([NSProcessInfo.processInfo.arguments containsObject:@"restart-check"]) {
            puts("PASS WireGuard restart count");
            exit(0);
        }
        enabled = activeTunnel = hasProfileFixture = importSucceedsFixture = NO;
        alertTitle = alertMessage = nil;
        [page reloadState];
        // 1. Unsaved kind mismatch prevents silent activation of previous kind.
        savedKindFixture = SGWGKindWireGuard;
        kind.selectedSegmentIndex = 3; // SOCKS5
        [kind sendActionsForControlEvents:UIControlEventValueChanged];
        toggle.on = YES;
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        HARNESS_CHECK(!toggle.on && !enabled && alertTitle.length > 0 && alertMessage.length > 0);

        // 2. Preflight Keychain entitlement failure blocks enable with explicit -34018 message.
        alertTitle = alertMessage = nil;
        kind.selectedSegmentIndex = 0;
        [kind sendActionsForControlEvents:UIControlEventValueChanged];
        preflightFailureFixture = SGWGFailureKeychainMissingEntitlement;
        preflightCredStatusFixture = -34018;
        toggle.on = YES;
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        HARNESS_CHECK(!toggle.on && !enabled && [alertMessage containsString:@"-34018"]);

        // 3. Importing a WireGuard profile while saved kind is SOCKS5 keeps WireGuard tab selected.
        alertTitle = alertMessage = nil;
        savedKindFixture = SGWGKindSOCKS5;
        preflightFailureFixture = SGWGFailureNone;
        importSucceedsFixture = YES;
        kind.selectedSegmentIndex = 0;
        [kind sendActionsForControlEvents:UIControlEventValueChanged];
        [page importText:@"[Interface]\n" fromPasteboard:nil];
        HARNESS_CHECK(kind.selectedSegmentIndex == 0 && hasProfileFixture && alertMessage.length > 0);

        // 4. Switching from an enabled external proxy to WireGuard is blocked on engine-missing preflight without overwriting saved kind.
        alertTitle = alertMessage = nil;
        enabled = YES;
        savedKindFixture = SGWGKindSOCKS5;
        hasProfileFixture = YES;
        preflightFailureFixture = SGWGFailureEngineMissing;
        kind.selectedSegmentIndex = 0;
        [kind sendActionsForControlEvents:UIControlEventValueChanged];
        [page saveConnection];
        HARNESS_CHECK([savedKindFixture isEqualToString:SGWGKindSOCKS5] && [alertMessage containsString:@"libsgwg.dylib"]);
        enabled = NO;
        preflightFailureFixture = SGWGFailureNone;
        [page saveConnection];
        HARNESS_CHECK([savedKindFixture isEqual:SGWGKindWireGuard]);
        toggle.on = YES;
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        HARNESS_CHECK(enabled && toggle.on);
        alertTitle = alertMessage = nil;
        recoveryFixture = YES;
        kind.selectedSegmentIndex = 3;
        [kind sendActionsForControlEvents:UIControlEventValueChanged];
        [page saveConnection];
        HARNESS_CHECK([savedKindFixture isEqual:SGWGKindSOCKS5] && !alertTitle);
        recoveryFixture = NO;
        enabled = NO;

        // 5. Unsupported OS keeps switch interactive so alert explains why, and restore fixture state.
        alertTitle = alertMessage = nil;
        supportedOSFixture = NO;
        [page.tableView reloadData];
        UITableViewCell *enableCell = [page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        HARNESS_CHECK(enableCell.accessoryView == toggle && toggle.enabled);
        toggle.on = YES;
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        HARNESS_CHECK(!toggle.on && [alertMessage containsString:@"17"]);

        // 6. Paused offline state shows paused status without polling Go and blocks manual connection checks with an offline alert.
        supportedOSFixture = YES;
        alertTitle = alertMessage = nil;
        recoveryFixture = YES;
        currentStateFixture = SGWGStatePaused;
        [page reloadState];
        UITableViewCell *statusCell = [page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]];
        NSString *statusLine = ((UIListContentConfiguration *)statusCell.contentConfiguration).secondaryText;
        HARNESS_CHECK([statusLine containsString:@"Paused"] || [statusLine containsString:@"일시 중지"]);
        [page tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:4]];
        HARNESS_CHECK(alertTitle.length > 0 && alertMessage.length > 0);
        HARNESS_CHECK([alertTitle containsString:@"paused"] || [alertTitle containsString:@"일시 중지"]);
        recoveryFixture = NO;
        currentStateFixture = SGWGStateOff;

        // Restore clean fixture state before screenshot/exit.
        supportedOSFixture = YES;
        savedKindFixture = SGWGKindWireGuard;
        hasProfileFixture = NO;
        importSucceedsFixture = NO;
        preflightFailureFixture = SGWGFailureNone;
        preflightCredStatusFixture = errSecSuccess;
        [page reloadState];
        afterSnapshots(page, ^{
            checkSnapshotRaces(page, ^{
                method_setImplementation(present, original);
                imp_removeBlock(capture);
                hasProfileFixture = NO;
                importSucceedsFixture = NO;
                savedKindFixture = [NSProcessInfo.processInfo.arguments containsObject:@"proxy"] ? SGWGKindSOCKS5 : SGWGKindWireGuard;
                [page reloadState];
                afterSnapshots(page, ^{
                    printf("PASS WireGuard settings: mode changes, secure password, dark style, localized rows, asynchronous snapshots\n");
                    fflush(stdout);
                });
            });
        });
    });
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(WGSettingsApp.class)); }
}
