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
+ (instancetype)importP12:(NSData *)p12 password:(NSString *)password profile:(NSData *)profile
                 progress:(NSProgress *)progress error:(SGUpdaterImportError *)error {
    HARNESS_CHECK(progress && !progress.cancelled && p12.length && profile.length && !NSThread.isMainThread);
    if (importCase == InvalidPair) {
        *error = SGUpdaterImportP12;
        return nil;
    }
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

static BOOL expectTask;
static dispatch_block_t expiration;
static const UIBackgroundTaskIdentifier testTask = 730021;

@interface UpdateApplication : UIApplication
@end
@implementation UpdateApplication
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithExpirationHandler:(void (^)(void))handler {
    if (!expectTask) return [super beginBackgroundTaskWithExpirationHandler:handler];
    HARNESS_CHECK(NSThread.isMainThread && handler && !expiration);
    expectTask = NO;
    expiration = [handler copy];
    return testTask;
}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)identifier {
    if (identifier != testTask) {
        [super endBackgroundTask:identifier];
        return;
    }
    HARNESS_CHECK(NSThread.isMainThread && expiration);
    expiration = nil;
}
@end

typedef NS_ENUM(NSInteger, InstallCase) { FailStage, SpecificStage, StillMismatched, CancelStage, ExpireStage, DeclineLoss, AcceptLoss, Deliver };
static InstallCase installCase;
static NSURL *staged;
static dispatch_block_t completeDelivery;
static NSUInteger metadataChecks;

NSURL *SGUpdaterStage(NSString *version, NSURL *ipa, NSString *expectedSpotifyVersion, NSString *bundle, BOOL extensions,
                      BOOL widgets, NSURL *work, NSProgress *progress) {
    HARNESS_CHECK(!NSThread.isMainThread && !ipa && extensions && widgets == (installCase >= AcceptLoss));
    HARNESS_CHECK([version isEqual:@"1.0.0-beta.35"] && [bundle isEqual:@"com.vojta.updateharness"]);
    SGUpdateRelease *release = SGUpdateNewestRelease();
    HARNESS_CHECK([release.version isEqual:version] && release.kitDigests.count == 2);
    HARNESS_CHECK([NSFileManager.defaultManager fileExistsAtPath:work.path]);
    BOOL updated = [release.kitDigests[SGUpdateKitArchive] isEqual:fixtureDigest()];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (staged) {
            HARNESS_CHECK((installCase == StillMismatched || installCase == Deliver) && updated);
            HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:staged.path]);
        } else if (installCase == StillMismatched || installCase == Deliver) {
            HARNESS_CHECK(!updated);
        }
        staged = work;
    });
    if (installCase == FailStage) return nil;
    if (installCase == SpecificStage || installCase == StillMismatched || !updated) {
        [progress setUserInfoObject:release.kitDigests forKey:SGUpdaterRejectedDigestsKey];
        progress.localizedAdditionalDescription = @"Invalid release checksum.";
        return nil;
    }
    if (installCase == CancelStage || installCase == ExpireStage) {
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

NSString *SGUpdaterIPAVersion(NSURL *ipa, NSProgress *progress) { return nil; }

BOOL SGUpdaterSign(NSURL *app, NSData *p12, NSString *password, NSData *profile, NSString *bundle, BOOL extensions, NSProgress *progress) {
    HARNESS_CHECK(installCase >= DeclineLoss && !NSThread.isMainThread && extensions && progress && !progress.cancelled);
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
        return [button.currentTitle isEqual:name] || [button.configuration.title isEqual:name] || [button.accessibilityLabel isEqual:name];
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
    metadataChecks = 0;
    if (scenario == StillMismatched || scenario == Deliver) {
        NSMutableDictionary *stale = [entry(@(SG_VERSION), @"Old assets") mutableCopy];
        NSString *oldDigest = [@"b" stringByPaddingToLength:64 withString:@"b" startingAtIndex:0];
        stale[@"kitDigests"] = @{SGUpdateKitArchive:oldDigest, SGUpdateKitChecksum:oldDigest};
        [NSUserDefaults.standardUserDefaults setObject:@[stale] forKey:@"spotifyglass.update.releases"];
    }
    expectTask = YES;
    if (scenario == Deliver) HARNESS_CHECK([slider accessibilityActivate]);
    else slideTo(slider, 1);
    HARNESS_CHECK(!slider.enabled && expiration);
    HarnessWhen(@"installation reached staging", ^BOOL { return staged != nil; }, ^{
        if (scenario == ExpireStage) {
            dispatch_block_t expire = expiration;
            HARNESS_CHECK(expire);
            expire();
            HARNESS_CHECK(!expiration);
        } else if (scenario == CancelStage) {
            UIButton *cancel = control(cell, @"Cancel");
            HARNESS_CHECK(cancel.enabled && !cancel.hidden);
            [cancel sendActionsForControlEvents:UIControlEventTouchUpInside];
        } else if (scenario == DeclineLoss || scenario == AcceptLoss) {
            UIButton *proceed = control(cell, @"Continue without these features");
            HarnessWhen(@"review actual omitted features", ^BOOL { return proceed && !proceed.hidden; }, ^{
                HARNESS_CHECK(!expiration && !completeDelivery && !slider.enabled && [NSFileManager.defaultManager fileExistsAtPath:staged.path]);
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
            HARNESS_CHECK(!expiration && ![NSFileManager.defaultManager fileExistsAtPath:staged.path]);
            if (scenario == SpecificStage || scenario == StillMismatched || scenario == Deliver) {
                HARNESS_CHECK(metadataChecks == 1 && [SGUpdateNewestRelease().kitDigests[SGUpdateKitArchive] isEqual:fixtureDigest()]);
            }
            if (scenario == FailStage) {
                HARNESS_CHECK(visibleNote(cell, @"Could not prepare this release"));
                exerciseInstall(cell, slider, SpecificStage);
            } else if (scenario == SpecificStage) {
                HARNESS_CHECK(visibleNote(cell, @"Invalid release checksum."));
                exerciseInstall(cell, slider, StillMismatched);
            } else if (scenario == StillMismatched) {
                HARNESS_CHECK(visibleNote(cell, @"Invalid release checksum.") && !completeDelivery);
                exerciseInstall(cell, slider, CancelStage);
            } else if (scenario == CancelStage) {
                exerciseInstall(cell, slider, ExpireStage);
            } else if (scenario == ExpireStage) {
                HARNESS_CHECK(!visibleNote(cell, @"Could not prepare this release"));
                exerciseInstall(cell, slider, DeclineLoss);
            } else if (scenario == DeclineLoss) {
                HARNESS_CHECK(!completeDelivery);
                UIButton *certificate = control(cell, @"Certificate");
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
        if (!next) return;
        HarnessWhen(@"next import step", ^BOOL {
            return stack.presentedViewController && stack.presentedViewController != picker && !stack.presentedViewController.transitionCoordinator;
        }, next);
    });
}

static void exerciseImport(UITableViewCell *cell, UISlider *slider, ImportCase scenario) {
    importCase = scenario;
    UIViewController *stack = cell.window.rootViewController;
    UIButton *certificate = control(cell, @"Certificate");
    cancelImport = ^{
        UIButton *cancel = control(cell, @"Cancel");
        HARNESS_CHECK(cancel.enabled && !cancel.hidden);
        [cancel sendActionsForControlEvents:UIControlEventTouchUpInside];
    };
    NSURL *fixture = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Info.plist"];
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *first = [files.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    HARNESS_CHECK([files copyItemAtURL:fixture toURL:first error:nil]);
    [control(cell, @"Add certificate") sendActionsForControlEvents:UIControlEventTouchUpInside];
    pickCredential(stack, first, ^{
        HARNESS_CHECK([files removeItemAtURL:first error:nil]);
        pickCredential(stack, fixture, ^{
            UIAlertController *alert = (id)stack.presentedViewController;
            HARNESS_CHECK([alert isKindOfClass:UIAlertController.class] && alert.textFields.firstObject.secureTextEntry);
            UIAlertAction *add = alert.actions.lastObject;
            void (^confirm)(UIAlertAction *) = [add valueForKey:@"handler"];
            HARNESS_CHECK(confirm);
            confirm(add);
            HARNESS_CHECK(!slider.enabled);
            [stack dismissViewControllerAnimated:NO completion:nil];
            HarnessWhen(@"credential transaction finished", ^BOOL { return slider.enabled && !stack.presentedViewController; }, ^{
                cancelImport = nil;
                if (scenario == ImportWildcard) {
                    HARNESS_CHECK(stored && [certificate.accessibilityValue containsString:@"Wildcard Team"]);
                    HARNESS_CHECK(visibleNote(cell, @"Spotify widget"));
                    exerciseInstall(cell, slider, FailStage);
                } else {
                    HARNESS_CHECK(!stored && [certificate.accessibilityValue containsString:@"Widget Team"]);
                    HARNESS_CHECK((visibleNote(cell, @"Check the .p12 password") != nil) == (scenario == InvalidPair));
                    exerciseImport(cell, slider, scenario == InvalidPair ? CancelAfterInsert : ImportWildcard);
                }
            });
        });
    });
}

static void checkNotes(UIViewController *stack, UITableViewCell *cell, UISlider *slider) {
    slideTo(slider, 0.5);
    HARNESS_CHECK(slider.enabled && slider.value == 0);
    UIButton *notes = control(cell, @"1.0.0-beta.35 What’s New");
    HARNESS_CHECK(notes.enabled && !notes.hidden);
    [notes sendActionsForControlEvents:UIControlEventTouchUpInside];
    HarnessWhen(@"selected release notes", ^BOOL {
        UIViewController *sheet = stack.presentedViewController;
        return sheet.viewIfLoaded.window && !sheet.transitionCoordinator && visibleNote(sheet.view, @"Beta fix");
    }, ^{
        HARNESS_CHECK(!visibleNote(stack.presentedViewController.view, @"Stable fix"));
        [stack dismissViewControllerAnimated:NO completion:^{
            NSURL *missing = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
            [control(cell, @"Add certificate") sendActionsForControlEvents:UIControlEventTouchUpInside];
            pickCredential(stack, missing, nil);
            HarnessWhen(@"unreadable credential", ^BOOL {
                return slider.enabled && !stack.presentedViewController && visibleNote(cell, @"Could not read the file");
            }, ^{ exerciseImport(cell, slider, InvalidPair); });
        }];
    });
}

static void relayoutSettingsCard(UITableView *table, UITableViewCell *cell, CGFloat width) {
    UIWindow *window = table.window;
    window.frame = CGRectMake(0, 0, width, 844);
    [window setNeedsLayout];
    [window layoutIfNeeded];
    [UIView performWithoutAnimation:^{
        [table performBatchUpdates:nil completion:nil];
    }];
    [table layoutIfNeeded];
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
}

static NSArray<NSString *> *wrappedLines(UILabel *label) {
    if (!label.text.length || CGRectGetWidth(label.bounds) <= 0) return @[];
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = label.lineBreakMode;
    style.lineBreakStrategy = label.lineBreakStrategy;
    NSTextStorage *storage = [[NSTextStorage alloc] initWithString:label.text attributes:@{
        NSFontAttributeName: label.font,
        NSParagraphStyleAttributeName: style,
    }];
    NSLayoutManager *manager = [NSLayoutManager new];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(CGRectGetWidth(label.bounds), CGFLOAT_MAX)];
    container.lineFragmentPadding = 0;
    container.maximumNumberOfLines = (NSUInteger)label.numberOfLines;
    [manager addTextContainer:container];
    [storage addLayoutManager:manager];
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    NSUInteger index = 0, count = manager.numberOfGlyphs;
    while (index < count) {
        NSRange glyphRange = NSMakeRange(0, 0);
        [manager lineFragmentUsedRectForGlyphAtIndex:index effectiveRange:&glyphRange];
        NSRange charRange = [manager characterRangeForGlyphRange:glyphRange actualGlyphRange:NULL];
        [lines addObject:[label.text substringWithRange:charRange]];
        index = NSMaxRange(glyphRange);
    }
    return lines;
}

static UIStackView *choiceRowStack(UIButton *button) {
    UIStackView *row = (UIStackView *)SGFirstView(button, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIStackView.class] && ((UIStackView *)v).arrangedSubviews.count == 3;
    });
    HARNESS_CHECK(row && row.arrangedSubviews.count == 3);
    return row;
}

static void checkChoiceRow(UIButton *button, CGFloat minValueShare, NSUInteger maxLines, NSString *intactToken, BOOL expectWarning) {
    UIStackView *row = choiceRowStack(button);
    UIImageView *icon = (UIImageView *)row.arrangedSubviews[0];
    UIView *pair = row.arrangedSubviews[1];
    UIImageView *end = (UIImageView *)row.arrangedSubviews[2];
    HARNESS_CHECK([icon isKindOfClass:UIImageView.class] && pair && [end isKindOfClass:UIImageView.class]);
    HARNESS_CHECK(pair.subviews.count == 2);
    UIStackView *labels = (UIStackView *)pair.subviews[0];
    UILabel *value = (UILabel *)pair.subviews[1];
    HARNESS_CHECK([labels isKindOfClass:UIStackView.class] && [value isKindOfClass:UILabel.class]);
    UILabel *name = (UILabel *)labels.arrangedSubviews.firstObject;
    UILabel *warning = labels.arrangedSubviews.count > 1 ? (UILabel *)labels.arrangedSubviews[1] : nil;
    HARNESS_CHECK([name isKindOfClass:UILabel.class]);

    // Chevron keeps its compact intrinsic bounds and aspect ratio without stretching.
    HARNESS_CHECK(end.image != nil && end.contentMode == UIViewContentModeScaleAspectFit);
    CGSize imgSize = end.image.size;
    CGSize endSize = end.bounds.size;
    HARNESS_CHECK(imgSize.width > 0 && imgSize.height > 0 && endSize.width > 0 && endSize.height > 0);
    HARNESS_CHECK(fabs(endSize.width - imgSize.width) <= 1.5 && fabs(endSize.height - imgSize.height) <= 1.5);
    HARNESS_CHECK(endSize.width <= 16 && endSize.height <= 20);
    CGFloat imgAspect = imgSize.width / imgSize.height;
    CGFloat viewAspect = endSize.width / endSize.height;
    HARNESS_CHECK(fabs(viewAspect - imgAspect) / imgAspect <= 0.12);

    CGRect rowRect = row.bounds;
    CGRect iconRect = [icon convertRect:icon.bounds toView:row];
    CGRect labelsRect = [labels convertRect:labels.bounds toView:row];
    CGRect valueRect = [value convertRect:value.bounds toView:row];
    CGRect endRect = [end convertRect:end.bounds toView:row];
    HARNESS_CHECK(CGRectGetWidth(rowRect) > 0 && CGRectGetHeight(rowRect) >= 51.5);
    HARNESS_CHECK(fabs(CGRectGetWidth(iconRect) - 20) <= 0.5);
    HARNESS_CHECK(CGRectGetMinX(iconRect) >= -0.5 && CGRectGetMaxX(endRect) <= CGRectGetWidth(rowRect) + 0.5);
    HARNESS_CHECK(CGRectGetMinY(labelsRect) >= -0.5 && CGRectGetMaxY(labelsRect) <= CGRectGetHeight(rowRect) + 0.5);
    HARNESS_CHECK(CGRectGetMinY(valueRect) >= -0.5 && CGRectGetMaxY(valueRect) <= CGRectGetHeight(rowRect) + 0.5);
    HARNESS_CHECK(CGRectGetMaxX(iconRect) <= CGRectGetMinX(labelsRect) + 0.5);
    HARNESS_CHECK(CGRectGetMaxX(labelsRect) <= CGRectGetMinX(valueRect) + 0.5);
    HARNESS_CHECK(CGRectGetMaxX(valueRect) <= CGRectGetMinX(endRect) + 0.5);

    // Title hugs tightly when no warning is shown, and stays capped at 48% of pair width.
    HARNESS_CHECK(CGRectGetWidth(labelsRect) <= CGRectGetWidth(pair.bounds) * 0.48 + 1.0);
    if (!expectWarning) {
        CGFloat naturalNameWidth = ceil([name sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].width);
        if (CGRectGetWidth(labelsRect) > naturalNameWidth + 4.0)
            HARNESS_FAIL(@"labelsW=%.1f > naturalNameW+4=%.1f (rowW=%.1f pairW=%.1f valueW=%.1f endW=%.1f) on %@",
                         CGRectGetWidth(labelsRect), naturalNameWidth + 4.0, CGRectGetWidth(rowRect),
                         CGRectGetWidth(pair.bounds), CGRectGetWidth(valueRect), CGRectGetWidth(endRect),
                         button.accessibilityLabel);
    } else {
        HARNESS_CHECK(warning && !warning.hidden && warning.text.length > 0);
        CGRect warnRect = [warning convertRect:warning.bounds toView:row];
        CGSize warnNeeded = [warning sizeThatFits:CGSizeMake(CGRectGetWidth(warnRect), CGFLOAT_MAX)];
        HARNESS_CHECK(CGRectGetHeight(warnRect) + 1.0 >= warnNeeded.height);
        HARNESS_CHECK(CGRectGetMaxX(warnRect) <= CGRectGetMinX(valueRect) + 0.5);
    }

    // Value expands into available width, renders unclipped, and avoids excessive wrapping.
    if (CGRectGetWidth(valueRect) < CGRectGetWidth(rowRect) * minValueShare)
        HARNESS_FAIL(@"valueW=%.1f < %.2f*rowW=%.1f (labelsW=%.1f endW=%.1f) on %@",
                     CGRectGetWidth(valueRect), minValueShare, CGRectGetWidth(rowRect) * minValueShare,
                     CGRectGetWidth(labelsRect), CGRectGetWidth(endRect), button.accessibilityLabel);
    CGSize valueNeeded = [value sizeThatFits:CGSizeMake(CGRectGetWidth(valueRect), CGFLOAT_MAX)];
    HARNESS_CHECK(CGRectGetHeight(valueRect) + 1.0 >= valueNeeded.height);
    NSArray<NSString *> *lines = wrappedLines(value);
    if (lines.count < 1 || lines.count > maxLines)
        HARNESS_FAIL(@"lines=%lu > maxLines=%lu (valueW=%.1f text='%@') on %@",
                     (unsigned long)lines.count, (unsigned long)maxLines, CGRectGetWidth(valueRect),
                     value.text, button.accessibilityLabel);
    if (intactToken.length) {
        BOOL foundIntact = NO;
        for (NSString *line in lines) {
            if ([line containsString:intactToken]) { foundIntact = YES; break; }
        }
        if (!foundIntact)
            HARNESS_FAIL(@"token '%@' split across lines %@ (valueW=%.1f) on %@",
                         intactToken, lines, CGRectGetWidth(valueRect), button.accessibilityLabel);
    }
}

static void checkSettingsCardLayout(UITableView *table) {
    BOOL korean = [NSUserDefaults.standardUserDefaults integerForKey:SGKeyLanguage] == 2;
    HarnessWhen(@"visible Updates page for layout check", ^BOOL {
        return table.window.windowScene && table.window.windowScene.activationState == UISceneActivationStateForegroundActive;
    }, ^{
        NSIndexPath *path = [NSIndexPath indexPathForRow:0 inSection:0];
        [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionTop animated:NO];
        [table layoutIfNeeded];
        UITableViewCell *cell = [table cellForRowAtIndexPath:path];
        HARNESS_CHECK(cell.window && cell.traitCollection.displayScale == 2);
        UIButton *certificate = control(cell, korean ? @"인증서" : @"Certificate");
        UIButton *spotify = control(cell, @"Spotify");
        UIButton *bundle = control(cell, korean ? @"번들 ID" : @"Bundle ID");
        HARNESS_CHECK(certificate && spotify && bundle);

        UIStackView *certRow = choiceRowStack(certificate);
        UIView *certPair = certRow.arrangedSubviews[1];
        UIStackView *certLabels = (UIStackView *)certPair.subviews[0];
        HARNESS_CHECK(certLabels.arrangedSubviews.count == 2);
        UILabel *certValue = (UILabel *)certPair.subviews[1];
        UILabel *certWarning = (UILabel *)certLabels.arrangedSubviews[1];
        UILabel *bundleValue = (UILabel *)choiceRowStack(bundle).arrangedSubviews[1].subviews[1];
        UILabel *spotifyValue = (UILabel *)choiceRowStack(spotify).arrangedSubviews[1].subviews[1];

        NSString *guidance = korean ? @".p12 및 해당 .mobileprovision 파일을 선택하세요"
                                    : @"Choose a .p12 and its .mobileprovision file";
        HARNESS_CHECK([certValue.text isEqualToString:guidance]);
        bundleValue.text = @"net.dusk122.hercules29";
        spotifyValue.text = @"9.0.48";

        const CGFloat widths[] = {375, 390, 430};
        for (size_t i = 0; i < sizeof(widths) / sizeof(widths[0]); i++) {
            CGFloat width = widths[i];
            relayoutSettingsCard(table, cell, width);
            checkChoiceRow(certificate, korean ? 0.60 : 0.52, width <= 375 ? 3 : 2, @".mobileprovision", NO);
            checkChoiceRow(spotify, 0.55, 1, @"9.0.48", NO);
            checkChoiceRow(bundle, korean ? 0.58 : 0.53, 1, @"net.dusk122.hercules29", NO);

            if (width == 390) {
                const char *shot = getenv("UPDATE_LAYOUT_SHOT");
                if (shot && *shot) {
                    NSString *dest = [NSString stringWithUTF8String:shot];
                    if (![dest.lowercaseString hasSuffix:@".png"])
                        dest = [dest stringByAppendingFormat:@"-%@.png", korean ? @"ko" : @"en"];
                    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
                    format.scale = 2;
                    format.opaque = YES;
                    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:cell.bounds.size format:format];
                    NSData *png = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx) {
                        [cell drawViewHierarchyInRect:cell.bounds afterScreenUpdates:YES];
                    }];
                    HARNESS_CHECK([png writeToFile:dest atomically:YES]);
                }
            }
        }

        // With _warning visible (both compact and long warning strings), labels stay bounded and never crush value.
        certValue.text = @"Test Team · 2026. 12. 31.";
        certWarning.hidden = NO;
        NSArray<NSString *> *warnings = korean
            ? @[@"위젯이 유지되지 않습니다", @"이번 설치에는 Spotify 위젯이 포함되지 않습니다."]
            : @[@"Widgets will not be preserved", @"This installation will not include the Spotify widget."];
        for (NSString *warningText in warnings) {
            certWarning.text = warningText;
            for (size_t i = 0; i < sizeof(widths) / sizeof(widths[0]); i++) {
                relayoutSettingsCard(table, cell, widths[i]);
                checkChoiceRow(certificate, 0.38, 2, nil, YES);
            }
        }

        fputs("PASS installer settings card layout\n", stderr);
        exit(0);
    });
}

static void checkInstaller(UITableView *table) {
    [NSNotificationCenter.defaultCenter addObserverForName:SGUpdateCheckedNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) { metadataChecks++; }];
    HarnessWhen(@"visible Updates page", ^BOOL {
        return table.window.windowScene && table.window.windowScene.activationState == UISceneActivationStateForegroundActive;
    }, ^{
        NSIndexPath *path = [NSIndexPath indexPathForRow:0 inSection:0];
        [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
        [table layoutIfNeeded];
        UITableViewCell *cell = [table cellForRowAtIndexPath:path];
        HARNESS_CHECK(cell.window && cell.traitCollection.displayScale == 2);
        UISlider *slider = (UISlider *)SGFirstView(cell, ^BOOL(UIView *v) { return [v isKindOfClass:UISlider.class]; });
        UIButton *bundle = control(cell, @"Bundle ID");
        UIViewController *stack = table.window.rootViewController;
        HarnessWhen(@"valid certificate loaded", ^BOOL { return slider.enabled; }, ^{
            HARNESS_CHECK(control(cell, @"Add certificate").enabled);
            HARNESS_CHECK(control(cell, @"Spotify").menu.children.count == 2);
            UIButton *certificate = control(cell, @"Certificate");
            HARNESS_CHECK([certificate.accessibilityValue containsString:@"Test Team · "]);
            HARNESS_CHECK(visibleNote(cell, @"Widgets will not be preserved"));
            [certificate sendAction:(UIAction *)certificate.menu.children[1]];
            HARNESS_CHECK(!slider.enabled && visibleNote(cell, @"has expired"));
            [certificate sendAction:(UIAction *)certificate.menu.children[2]];
            HARNESS_CHECK(!slider.enabled && visibleNote(cell, @"App Store profiles cannot install"));
            [certificate sendAction:(UIAction *)certificate.menu.children[3]];
            HARNESS_CHECK(slider.enabled);
            UIButton *versions = control(cell, @"Retrine version");
            HARNESS_CHECK(versions.menu.children.count == 4 && !versions.hidden);
            UIView *timeline = SGFirstView(cell, ^BOOL(UIView *v) {
                return (v.accessibilityTraits & UIAccessibilityTraitAdjustable) && [v.accessibilityLabel isEqual:@"Retrine version"];
            });
            [timeline accessibilityDecrement];
            HARNESS_CHECK([timeline.accessibilityValue isEqual:@"1.0.0-beta.35"]);
            [timeline accessibilityIncrement];
            HARNESS_CHECK([timeline.accessibilityValue isEqual:@"99.0.0"]);
            [versions sendAction:(UIAction *)versions.menu.children[1]];
            HARNESS_CHECK(visibleNote(cell, @"Installed · Running on Spotify 1.0"));
            HARNESS_CHECK([slider.accessibilityLabel isEqual:@"Slide to reinstall"]);
            HARNESS_CHECK([bundle.accessibilityValue isEqual:@"com.vojta.updateharness"]);
            [bundle sendAction:(UIAction *)bundle.menu.children[1]];
            HARNESS_CHECK([bundle.accessibilityValue isEqual:@"com.vojta.retrine"]);
            HARNESS_CHECK(slider.enabled && visibleNote(cell, @"second copy"));
            HARNESS_CHECK([slider.accessibilityLabel isEqual:@"Slide to install"]);
            [bundle sendAction:(UIAction *)bundle.menu.children.lastObject];
            HarnessWhen(@"custom bundle editor", ^BOOL {
                return stack.presentedViewController.viewIfLoaded.window && !stack.presentedViewController.transitionCoordinator;
            }, ^{
                UIAlertController *alert = (id)stack.presentedViewController;
                HARNESS_CHECK([alert isKindOfClass:UIAlertController.class] && alert.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
                UITextField *field = alert.textFields.firstObject;
                UIAlertAction *save = alert.actions.lastObject;
                field.text = @"com.vojta.bad_id";
                [field sendActionsForControlEvents:UIControlEventEditingChanged];
                HARNESS_CHECK(!save.enabled);
                field.text = @"com.other.app";
                [field sendActionsForControlEvents:UIControlEventEditingChanged];
                HARNESS_CHECK(save.enabled);
                void (^confirm)(UIAlertAction *) = [save valueForKey:@"handler"];
                HARNESS_CHECK(confirm);
                confirm(save);
                UILabel *error = visibleNote(cell, @"can’t sign com.other.app");
                HARNESS_CHECK(!slider.enabled && error && opaqueRGB(error.textColor, error) == opaqueRGB(UIColor.systemRedColor, error));
                slideTo(slider, 1);
                HARNESS_CHECK(bundle.enabled);
                [stack dismissViewControllerAnimated:NO completion:^{
                    [bundle sendAction:(UIAction *)bundle.menu.children.firstObject];
                    checkNotes(stack, cell, slider);
                }];
            });
        });
    });
}
