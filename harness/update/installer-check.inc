#import "App/About/Updater/SGUpdaterCertificate.h"
#import "App/About/Updater/SGUpdaterKit.h"
#import "App/About/Updater/SGUpdaterOTA.h"
#import "App/About/Updater/Signer/SGUpdaterSigner.h"
#import "Core/SGViewTree.h"

typedef NS_ENUM(NSInteger, ImportCase) { InvalidPair, CancelAfterInsert, ImportWildcard };
static ImportCase importCase;
static SGUpdaterCertificate *stored;
static dispatch_block_t cancelImport;

@implementation SGUpdaterCertificate {
    NSString *_testKind;
    BOOL _expired;
}
+ (NSArray *)all {
    if (![NSProcessInfo.processInfo.arguments containsObject:@"installer"]) return @[];
    SGUpdaterCertificate *valid = [self new], *expired = [self new], *store = [self new];
    expired->_expired = YES;
    store->_testKind = @"store";
    SGUpdaterCertificate *eligible = [self new];
    eligible->_testKind = @"adhoc";
    NSArray *initial = @[valid, expired, store, eligible];
    return stored ? [initial arrayByAddingObject:stored] : initial;
}
- (NSString *)name { return self == stored ? @"Wildcard Team" : self.canKeepWidgets ? @"Widget Team" : _expired ? @"Expired Team" : _testKind ? @"Store Team" : @"Test Team"; }
- (BOOL)canKeepExtensions { return self == stored || self.canKeepWidgets; }
- (BOOL)canKeepWidgets { return [_testKind isEqual:@"adhoc"]; }
- (NSString *)pattern { return @"com.vojta.*"; }
- (NSString *)kind { return _testKind ?: @"development"; }
- (NSDate *)expiration { return _expired ? NSDate.distantPast : NSDate.distantFuture; }
- (BOOL)allowsBundleID:(NSString *)bundleID { return [bundleID hasPrefix:@"com.vojta."]; }
- (BOOL)withCredentials:(BOOL (^)(NSData *, NSString *, NSData *))use {
    return use(NSData.data, @"", NSData.data);
}
+ (instancetype)importP12:(NSData *)p12 password:(NSString *)password profile:(NSData *)profile progress:(NSProgress *)progress {
    HARNESS_CHECK(progress && !progress.cancelled && p12.length && profile.length && !NSThread.isMainThread);
    if (importCase == InvalidPair) return nil;
    stored = [self new];
    if (importCase == CancelAfterInsert) dispatch_async(dispatch_get_main_queue(), cancelImport);
    return stored;
}
- (BOOL)remove {
    HARNESS_CHECK(self == stored && !NSThread.isMainThread);
    stored = nil;
    return YES;
}
@end

typedef NS_ENUM(NSInteger, InstallCase) { FailStage, CancelStage, DeclineLoss, AcceptLoss, Deliver };
static InstallCase installCase;
static NSURL *staged;
static dispatch_block_t completeDelivery;

NSURL *SGUpdaterStage(NSString *version, NSURL *ipa, NSString *bundle, BOOL extensions, BOOL widgets, NSURL *work, NSProgress *progress) {
    HARNESS_CHECK(!NSThread.isMainThread && !ipa && extensions && widgets == (installCase >= AcceptLoss));
    HARNESS_CHECK([version isEqual:@"1.0.0-beta.35"] && [bundle isEqual:@"com.vojta.updateharness"]);
    HARNESS_CHECK([NSFileManager.defaultManager fileExistsAtPath:work.path]);
    dispatch_async(dispatch_get_main_queue(), ^{ staged = work; });
    if (installCase == FailStage) return nil;
    if (installCase == CancelStage) {
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        progress.cancellationHandler = ^{ dispatch_semaphore_signal(done); };
        if (!progress.cancelled)
            HARNESS_CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC)));
        HARNESS_CHECK(progress.cancelled);
    }
    [progress setUserInfoObject:@(widgets) forKey:SGUpdaterSpotifyWidgetKey];
    [progress setUserInfoObject:installCase == AcceptLoss ? @[@"Share.appex"] : @[] forKey:SGUpdaterOmittedPluginsKey];
    return [work URLByAppendingPathComponent:@"Payload/Test.app"];
}

NSString *SGUpdaterIPAVersion(NSURL *ipa) { return nil; }

BOOL SGUpdaterSign(NSURL *app, NSData *p12, NSString *password, NSData *profile, NSString *bundle, BOOL extensions) {
    HARNESS_CHECK(installCase >= DeclineLoss && !NSThread.isMainThread && extensions);
    return YES;
}

NSURL *SGUpdaterPackage(NSURL *app, NSURL *work, NSProgress *progress) {
    return [work URLByAppendingPathComponent:@"Test.ipa"];
}

void SGUpdaterDeliver(UIViewController *presenter, NSURL *ipa, NSURL *app, void (^finished)(void)) {
    HARNESS_CHECK(NSThread.isMainThread && presenter.view.window && [ipa.lastPathComponent isEqual:@"Test.ipa"]);
    completeDelivery = finished;
}

static UIButton *control(UIView *view, NSString *name) {
    return (UIButton *)SGFirstView(view, ^BOOL(UIView *v) {
        if (![v isKindOfClass:UIButton.class]) return NO;
        UIButton *button = (UIButton *)v;
        return [button.currentTitle isEqual:name] || [button.configuration.title isEqual:name];
    });
}

static UILabel *visibleNote(UIView *view, NSString *text) {
    return (UILabel *)SGFirstView(view, ^BOOL(UIView *v) {
        return !v.hidden && [v isKindOfClass:UILabel.class] && [((UILabel *)v).text containsString:text];
    });
}

static void slideTo(UISlider *slider, float value) {
    slider.value = value;
    [slider sendActionsForControlEvents:UIControlEventTouchUpInside];
}

static void exerciseInstall(UITableViewCell *cell, UISlider *slider, InstallCase scenario) {
    staged = nil;
    installCase = scenario;
    slideTo(slider, 1);
    HARNESS_CHECK(!slider.enabled);
    HarnessWhen(@"installation reached staging", ^BOOL { return staged != nil; }, ^{
        if (scenario == CancelStage) {
            UIButton *cancel = control(cell, @"Cancel");
            HARNESS_CHECK(cancel.enabled && !cancel.hidden);
            [cancel sendActionsForControlEvents:UIControlEventTouchUpInside];
        } else if (scenario == DeclineLoss || scenario == AcceptLoss) {
            UIButton *proceed = control(cell, @"Continue without these features");
            HarnessWhen(@"review actual omitted features", ^BOOL { return proceed && !proceed.hidden; }, ^{
                HARNESS_CHECK(!completeDelivery && !slider.enabled && [NSFileManager.defaultManager fileExistsAtPath:staged.path]);
                HARNESS_CHECK(visibleNote(cell, scenario == DeclineLoss ? @"Spotify widget" : @"Extensions not included: Share"));
                UIButton *decision = scenario == DeclineLoss ? control(cell, @"Cancel") : proceed;
                HARNESS_CHECK(!decision.hidden && decision.enabled);
                [decision sendActionsForControlEvents:UIControlEventTouchUpInside];
            });
        }
        if (scenario == AcceptLoss || scenario == Deliver) {
            HarnessWhen(@"delivery holds staging", ^BOOL { return completeDelivery != nil; }, ^{
                HARNESS_CHECK(!slider.enabled && [NSFileManager.defaultManager fileExistsAtPath:staged.path]);
                completeDelivery();
                completeDelivery = nil;
            });
        }
        HarnessWhen(@"installer ready again", ^BOOL { return slider.enabled; }, ^{
            HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:staged.path]);
            if (scenario == FailStage) {
                HARNESS_CHECK(visibleNote(cell, @"Could not prepare this release"));
                exerciseInstall(cell, slider, CancelStage);
            } else if (scenario == CancelStage) {
                HARNESS_CHECK(!visibleNote(cell, @"Could not prepare this release"));
                exerciseInstall(cell, slider, DeclineLoss);
            } else if (scenario == DeclineLoss) {
                HARNESS_CHECK(!completeDelivery);
                UIButton *certificate = control(cell, @"Signing certificate");
                [certificate sendAction:(UIAction *)certificate.menu.children[3]];
                exerciseInstall(cell, slider, AcceptLoss);
            } else if (scenario == AcceptLoss) {
                exerciseInstall(cell, slider, Deliver);
            } else {
                fputs("PASS installer controls and lifecycle\n", stderr);
                exit(0);
            }
        });
    });
}

static void pickCredential(UIViewController *stack, NSURL *url, dispatch_block_t next) {
    HarnessWhen(@"credential document picker", ^BOOL {
        UIViewController *picker = stack.presentedViewController;
        return [picker isKindOfClass:UIDocumentPickerViewController.class] && picker.viewIfLoaded.window && !picker.transitionCoordinator;
    }, ^{
        UIDocumentPickerViewController *picker = (id)stack.presentedViewController;
        HARNESS_CHECK(picker.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        [picker.delegate documentPicker:picker didPickDocumentsAtURLs:@[url]];
        HarnessWhen(@"next import step", ^BOOL {
            return stack.presentedViewController && stack.presentedViewController != picker && !stack.presentedViewController.transitionCoordinator;
        }, next);
    });
}

static void exerciseImport(UITableViewCell *cell, UISlider *slider, ImportCase scenario) {
    importCase = scenario;
    UIViewController *stack = cell.window.rootViewController;
    UIButton *certificate = control(cell, @"Signing certificate");
    cancelImport = ^{
        UIButton *cancel = control(cell, @"Cancel");
        HARNESS_CHECK(cancel.enabled && !cancel.hidden);
        [cancel sendActionsForControlEvents:UIControlEventTouchUpInside];
    };
    NSURL *fixture = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Info.plist"];
    [control(cell, @"Add certificate") sendActionsForControlEvents:UIControlEventTouchUpInside];
    pickCredential(stack, fixture, ^{
        pickCredential(stack, fixture, ^{
            UIAlertController *alert = (id)stack.presentedViewController;
            HARNESS_CHECK([alert isKindOfClass:UIAlertController.class] && alert.textFields.firstObject.secureTextEntry);
            UIAlertAction *add = alert.actions.lastObject;
            void (^confirm)(UIAlertAction *) = [add valueForKey:@"handler"];
            HARNESS_CHECK(confirm);
            Method start = class_getInstanceMethod(fixture.class, @selector(startAccessingSecurityScopedResource));
            Method stop = class_getInstanceMethod(fixture.class, @selector(stopAccessingSecurityScopedResource));
            IMP originalStart = method_getImplementation(start), originalStop = method_getImplementation(stop);
            IMP allow = imp_implementationWithBlock(^BOOL(NSURL *url) {
                return url == fixture || ((BOOL (*)(id, SEL))originalStart)(url, @selector(startAccessingSecurityScopedResource));
            });
            IMP release = imp_implementationWithBlock(^(NSURL *url) {
                if (url != fixture) ((void (*)(id, SEL))originalStop)(url, @selector(stopAccessingSecurityScopedResource));
            });
            method_setImplementation(start, allow);
            method_setImplementation(stop, release);
            confirm(add);
            HARNESS_CHECK(!slider.enabled);
            [stack dismissViewControllerAnimated:NO completion:nil];
            HarnessWhen(@"credential transaction finished", ^BOOL { return slider.enabled && !stack.presentedViewController; }, ^{
                method_setImplementation(start, originalStart);
                method_setImplementation(stop, originalStop);
                imp_removeBlock(allow);
                imp_removeBlock(release);
                cancelImport = nil;
                if (scenario == ImportWildcard) {
                    HARNESS_CHECK(stored && [certificate.configuration.subtitle containsString:@"Wildcard Team"]);
                    HARNESS_CHECK(visibleNote(cell, @"Spotify widget"));
                    exerciseInstall(cell, slider, FailStage);
                } else {
                    HARNESS_CHECK(!stored && [certificate.configuration.subtitle containsString:@"Widget Team"]);
                    HARNESS_CHECK((visibleNote(cell, @"Check the .p12 password") != nil) == (scenario == InvalidPair));
                    exerciseImport(cell, slider, scenario == InvalidPair ? CancelAfterInsert : ImportWildcard);
                }
            });
        });
    });
}

static void checkInstaller(UITableView *table) {
    HarnessWhen(@"visible Updates page", ^BOOL {
        return table.window.windowScene && table.window.windowScene.activationState == UISceneActivationStateForegroundActive;
    }, ^{
        NSIndexPath *path = [NSIndexPath indexPathForRow:0 inSection:1];
        [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
        [table layoutIfNeeded];
        UITableViewCell *cell = [table cellForRowAtIndexPath:path];
        HARNESS_CHECK(cell.window && cell.traitCollection.displayScale == 2);
        UISlider *slider = (UISlider *)SGFirstView(cell, ^BOOL(UIView *v) { return [v isKindOfClass:UISlider.class]; });
        UITextField *bundle = (UITextField *)SGFirstView(cell, ^BOOL(UIView *v) { return [v isKindOfClass:UITextField.class]; });
        HarnessWhen(@"valid certificate loaded", ^BOOL { return slider.enabled; }, ^{
            HARNESS_CHECK(control(cell, @"Add certificate").enabled);
            HARNESS_CHECK(control(cell, @"Spotify version").menu.children.count == 2);
            UIButton *certificate = control(cell, @"Signing certificate");
            HARNESS_CHECK([certificate.configuration.subtitle containsString:@"com.vojta.*"]);
            HARNESS_CHECK(visibleNote(cell, @"without widgets"));
            [certificate sendAction:(UIAction *)certificate.menu.children[1]];
            HARNESS_CHECK(!slider.enabled && visibleNote(cell, @"has expired"));
            [certificate sendAction:(UIAction *)certificate.menu.children[2]];
            HARNESS_CHECK(!slider.enabled && visibleNote(cell, @"App Store profiles cannot install"));
            [certificate sendAction:(UIAction *)certificate.menu.children[3]];
            HARNESS_CHECK(slider.enabled);
            UIButton *versions = control(cell, @"Retrine version");
            HARNESS_CHECK([versions.configuration.subtitle containsString:@"Stable"]);
            [versions sendAction:(UIAction *)versions.menu.children.lastObject];
            HARNESS_CHECK([versions.configuration.subtitle containsString:@"Beta"]);
            HARNESS_CHECK([slider.accessibilityLabel isEqual:@"Slide to reinstall"]);
            HARNESS_CHECK([bundle.text isEqual:@"com.vojta.updateharness"]);
            for (NSString *invalid in @[@"com.vojta.bad_id", @"com.other.app"]) {
                bundle.text = invalid;
                [bundle sendActionsForControlEvents:UIControlEventEditingChanged];
                HARNESS_CHECK(!slider.enabled && [bundle.textColor isEqual:UIColor.systemRedColor]);
                HARNESS_CHECK([visibleNote(cell, @"second copy").textColor isEqual:UIColor.systemRedColor]);
                slideTo(slider, 1);
                HARNESS_CHECK(bundle.enabled);
            }
            bundle.text = @"com.vojta.other";
            [bundle sendActionsForControlEvents:UIControlEventEditingChanged];
            HARNESS_CHECK(slider.enabled && visibleNote(cell, @"second copy"));
            HARNESS_CHECK([slider.accessibilityLabel isEqual:@"Slide to install"]);
            bundle.text = @"com.vojta.updateharness";
            [bundle sendActionsForControlEvents:UIControlEventEditingChanged];
            slideTo(slider, 0.5);
            HARNESS_CHECK(slider.enabled && slider.value == 0);
            UIButton *notes = control(cell, @"What's New · 1.0.0-beta.35");
            HARNESS_CHECK(notes.enabled && !notes.hidden);
            [notes sendActionsForControlEvents:UIControlEventTouchUpInside];
            UIViewController *stack = table.window.rootViewController;
            HarnessWhen(@"selected release notes", ^BOOL {
                UIViewController *sheet = stack.presentedViewController;
                return sheet.viewIfLoaded.window && !sheet.transitionCoordinator && visibleNote(sheet.view, @"Beta fix");
            }, ^{
                HARNESS_CHECK(!visibleNote(stack.presentedViewController.view, @"Stable fix"));
                [stack dismissViewControllerAnimated:NO completion:^{ exerciseImport(cell, slider, InvalidPair); }];
            });
        });
    });
}
