#import "SGUpdaterFlow.h"
#import "SGUpdaterCertificate.h"
#import "SGUpdaterKit.h"
#import "SGUpdaterOTA.h"
#import "Signer/SGUpdaterSigner.h"
#import "../About.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static BOOL removeWork(NSURL *url) {
    NSError *error = nil;
    return [NSFileManager.defaultManager removeItemAtURL:url error:&error] ||
        ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileNoSuchFileError);
}

static dispatch_queue_t updateQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("Retrine.updater", DISPATCH_QUEUE_SERIAL);
        dispatch_async(queue, ^{ removeWork(SGUpdaterWorkRoot()); });
    });
    return queue;
}

// File providers may move or hydrate the selected file. Keep access open only for the coordinated read.
static BOOL readDocument(NSURL *url, BOOL (^read)(NSURL *)) {
    if (![url startAccessingSecurityScopedResource]) return NO;
    __block BOOL success = NO;
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:url options:0 error:nil byAccessor:^(NSURL *local) {
        success = read(local);
    }];
    [url stopAccessingSecurityScopedResource];
    return success;
}

static NSData *readCredential(NSURL *url) {
    __block NSData *data;
    readDocument(url, ^BOOL(NSURL *local) {
        data = [NSData dataWithContentsOfURL:local];
        return data != nil;
    });
    return data;
}

static NSString *certificateDetails(SGUpdaterCertificate *certificate) {
    NSDictionary *types = @{
        @"development": SGL(@"updater.development", @"Development"),
        @"adhoc": SGL(@"updater.adhoc", @"Ad Hoc"),
        @"enterprise": SGL(@"updater.enterprise", @"Enterprise"),
        @"store": SGL(@"updater.store", @"App Store")
    };
    NSString *date = [NSDateFormatter localizedStringFromDate:certificate.expiration
        dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle];
    return [NSString stringWithFormat:SGL(@"updater.details", @"%@ · Expires %@\nBundle IDs: %@"),
        types[certificate.kind], date, certificate.pattern];
}

static UILabel *caption(void) {
    UILabel *label = [UILabel new];
    label.font = SGSubtitleFont();
    label.textColor = SGGrey();
    label.numberOfLines = 0;
    return label;
}

static UIButton *choice(NSString *title, NSString *symbol) {
    UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
    config.title = title;
    config.image = SGTileImage(symbol);
    config.imagePadding = 14;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentLeading;
    config.titleLineBreakMode = NSLineBreakByWordWrapping;
    config.subtitleLineBreakMode = NSLineBreakByWordWrapping;
    config.contentInsets = NSDirectionalEdgeInsetsMake(4, 0, 4, 0);
    config.baseForegroundColor = SGPagePrimary();
    config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        return @{NSFontAttributeName: SGTitleFont()};
    };
    config.subtitleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        return @{NSFontAttributeName: SGSubtitleFont(), NSForegroundColorAttributeName: SGGrey()};
    };
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    button.showsMenuAsPrimaryAction = YES;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    return button;
}

static void subtitle(UIButton *button, NSString *text) {
    UIButtonConfiguration *config = button.configuration;
    config.subtitle = text;
    button.configuration = config;
}

static void glass(UIView *host) {
    UIVisualEffectView *pane = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
    pane.userInteractionEnabled = NO;
    pane.frame = host.bounds;
    pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [host insertSubview:pane atIndex:0];
}

@interface SGUpdaterFlow () <UIDocumentPickerDelegate, UITextFieldDelegate>
@end

@implementation SGUpdaterFlow {
    __weak UITableViewController<SGUpdaterNotes> *_page;
    UIButton *_release, *_notes, *_spotify, *_certificate, *_add, *_cancel, *_proceed;
    UITextField *_bundle;
    UILabel *_hint, *_slideText, *_status;
    UISlider *_slide;
    UIProgressView *_bar;
    NSArray<SGUpdateRelease *> *_releases;
    NSString *_version;
    NSArray<SGUpdaterCertificate *> *_certificates;
    SGUpdaterCertificate *_selected;
    NSURL *_ipa;
    NSString *_spotifyVersion;
    void (^_picked)(NSURL *);
    NSProgress *_progress;
    BOOL _delivering;
    void (^_pending)(SGUpdaterFlow *, BOOL);
    BOOL _resizePending;
}

+ (void)load {
    dispatch_async(dispatch_get_main_queue(), ^{ updateQueue(); });
}

- (instancetype)initWithPage:(UITableViewController<SGUpdaterNotes> *)page {
    if (!(self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil])) return nil;
    _page = page;
    self.backgroundColor = SGCardBackground();
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _release = choice(SGL(@"updater.release", @"Retrine version"), @"shippingbox");
    _notes = [UIButton buttonWithType:UIButtonTypeSystem];
    _notes.tintColor = SGAccentMark();
    [_notes addTarget:self action:@selector(showNotes) forControlEvents:UIControlEventTouchUpInside];
    _spotify = choice(SGL(@"updater.spotify", @"Spotify version"), @"music.note");
    _certificate = choice(SGL(@"updater.certificate", @"Signing certificate"), @"checkmark.seal");
    _add = [UIButton buttonWithType:UIButtonTypeSystem];
    [_add setTitle:SGL(@"updater.add", @"Add certificate") forState:UIControlStateNormal];
    _add.tintColor = SGAccentMark();
    [_add addTarget:self action:@selector(addCertificate) forControlEvents:UIControlEventTouchUpInside];
    [_add.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    glass(_add);
    UILabel *name = caption();
    name.text = SGL(@"updater.bundle", @"Bundle ID");
    _bundle = [UITextField new];
    _bundle.accessibilityLabel = name.text;
    _bundle.text = NSBundle.mainBundle.bundleIdentifier;
    _bundle.font = SGTitleFont();
    _bundle.textColor = SGPagePrimary();
    _bundle.clearButtonMode = UITextFieldViewModeWhileEditing;
    _bundle.keyboardType = UIKeyboardTypeASCIICapable;
    _bundle.autocorrectionType = UITextAutocorrectionTypeNo;
    _bundle.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _bundle.smartDashesType = UITextSmartDashesTypeNo;
    _bundle.returnKeyType = UIReturnKeyDone;
    _bundle.delegate = self;
    [_bundle.heightAnchor constraintGreaterThanOrEqualToConstant:40].active = YES;
    [_bundle addTarget:self action:@selector(validate) forControlEvents:UIControlEventEditingChanged];
    _hint = caption();
    UIView *track = [UIView new];
    glass(track);
    _slideText = caption();
    _slideText.font = SGTitleFont();
    _slideText.textAlignment = NSTextAlignmentCenter;
    _slide = [UISlider new];
    _slide.minimumTrackTintColor = _slide.maximumTrackTintColor = UIColor.clearColor;
    [_slide addTarget:self action:@selector(slid) forControlEvents:UIControlEventTouchUpInside];
    [_slide addTarget:self action:@selector(resetSlide) forControlEvents:UIControlEventTouchCancel | UIControlEventTouchUpOutside];
    [track addSubview:_slideText];
    [track addSubview:_slide];
    _slide.translatesAutoresizingMaskIntoConstraints = _slideText.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [track.heightAnchor constraintGreaterThanOrEqualToConstant:48],
        [_slideText.centerXAnchor constraintEqualToAnchor:track.centerXAnchor],
        [_slideText.widthAnchor constraintEqualToAnchor:track.widthAnchor constant:-88],
        [_slideText.topAnchor constraintEqualToAnchor:track.topAnchor constant:8],
        [_slideText.bottomAnchor constraintEqualToAnchor:track.bottomAnchor constant:-8],
        [_slide.leadingAnchor constraintEqualToAnchor:track.leadingAnchor constant:8],
        [_slide.trailingAnchor constraintEqualToAnchor:track.trailingAnchor constant:-8],
        [_slide.topAnchor constraintEqualToAnchor:track.topAnchor],
        [_slide.bottomAnchor constraintEqualToAnchor:track.bottomAnchor]
    ]];
    _status = caption();
    _bar = [UIProgressView new];
    _bar.progressTintColor = SGGreen();
    _cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    [_cancel setTitle:SGL(@"common.cancel", @"Cancel") forState:UIControlStateNormal];
    [_cancel addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
    _proceed = [UIButton buttonWithType:UIButtonTypeSystem];
    [_proceed setTitle:SGL(@"updater.continue", @"Continue without these features") forState:UIControlStateNormal];
    _proceed.titleLabel.numberOfLines = 0;
    _proceed.tintColor = SGAccentMark();
    [_proceed addTarget:self action:@selector(proceed) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        _release, _notes, _spotify, _certificate, _add, name, _bundle, _hint, track, _status, _bar, _cancel, _proceed
    ]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 6;
    [stack setCustomSpacing:16 afterView:_add];
    [stack setCustomSpacing:12 afterView:_hint];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:stack];
    UILayoutGuide *guide = self.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:guide.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor]
    ]];
    [self updateSpotify];
    [self updateCertificates];
    dispatch_async(updateQueue(), ^{
        NSArray *available = SGUpdaterCertificate.all;
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_certificates = available;
            self->_selected = available.firstObject;
            [self updateCertificates];
        });
    });
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    for (UIView *host in @[_add, _slide.superview]) {
        UIView *pane = host.subviews.firstObject;
        SGShapeGlass(pane, CGRectGetHeight(host.bounds) / 2, YES);
    }
}

- (void)resize {
    if (!self.window || _resizePending) return;
    _resizePending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_resizePending = NO;
        UITableView *table = self->_page.tableView;
        if ([table indexPathForCell:self]) [UIView performWithoutAnimation:^{
            [table performBatchUpdates:nil completion:nil];
        }];
    });
}

- (void)showNotes {
    for (SGUpdateRelease *release in _releases) {
        if ([_version isEqual:release.version]) {
            [_page showNotesForRelease:release];
            break;
        }
    }
}

- (void)setReleases:(NSArray<SGUpdateRelease *> *)releases {
    _releases = releases;
    if (![[_releases valueForKey:@"version"] containsObject:_version]) _version = releases.firstObject.version;
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (SGUpdateRelease *release in releases) {
        UIAction *pick = [UIAction actionWithTitle:release.version image:nil identifier:nil handler:^(UIAction *action) {
            typeof(self) owner = weakSelf;
            if (!owner) return;
            owner->_version = release.version;
            [owner setReleases:owner->_releases];
        }];
        pick.subtitle = release.prerelease ? SGL(@"updater.beta", @"Beta") : SGL(@"updater.stable", @"Stable");
        if ([_version isEqual:release.version]) {
            pick.state = UIMenuElementStateOn;
            subtitle(_release, [NSString stringWithFormat:@"%@ · %@ ⌄", release.version, pick.subtitle]);
        }
        [actions addObject:pick];
    }
    if (!_version) subtitle(_release, SGL(@"updater.no_release", @"Check for releases first"));
    _release.menu = [UIMenu menuWithChildren:actions];
    _notes.hidden = !_version;
    if (_version) [_notes setTitle:[NSString stringWithFormat:@"%@ · %@", SGL(@"settings.mod.whats_new.title", @"What's New"), _version]
                         forState:UIControlStateNormal];
    [self validate];
    [self resize];
}

- (void)updateSpotify {
    NSString *current = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    subtitle(_spotify, [(_spotifyVersion ?: current) stringByAppendingString:@" ⌄"]);
    __weak typeof(self) weakSelf = self;
    UIAction *installed = [UIAction actionWithTitle:[NSString stringWithFormat:SGL(@"updater.installed", @"Installed (%@)"), current]
        image:nil identifier:nil handler:^(UIAction *action) {
            typeof(self) owner = weakSelf;
            if (!owner) return;
            owner->_ipa = nil;
            owner->_spotifyVersion = nil;
            [owner updateSpotify];
        }];
    installed.state = _ipa ? UIMenuElementStateOff : UIMenuElementStateOn;
    UIAction *local = [UIAction actionWithTitle:SGL(@"updater.pick_ipa", @"Choose a decrypted Spotify .ipa")
        image:nil identifier:nil handler:^(UIAction *action) {
            [weakSelf pick:@"ipa" completion:^(NSURL *url) { [weakSelf inspectIPA:url]; }];
        }];
    local.state = _ipa ? UIMenuElementStateOn : UIMenuElementStateOff;
    _spotify.menu = [UIMenu menuWithChildren:@[installed, local]];
    [self validate];
}

- (void)updateCertificates {
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (SGUpdaterCertificate *certificate in _certificates) {
        UIAction *pick = [UIAction actionWithTitle:certificate.name image:nil identifier:nil handler:^(UIAction *action) {
            typeof(self) owner = weakSelf;
            if (!owner) return;
            owner->_selected = certificate;
            [owner updateCertificates];
        }];
        pick.subtitle = certificateDetails(certificate);
        if (certificate == _selected) pick.state = UIMenuElementStateOn;
        [actions addObject:pick];
    }
    subtitle(_certificate, _selected ?
        [NSString stringWithFormat:@"%@ ⌄\n%@", _selected.name, certificateDetails(_selected)] :
        SGL(@"updater.files", @"Choose a .p12 and its .mobileprovision file"));
    if (_selected) {
        UIAction *remove = [UIAction actionWithTitle:SGL(@"updater.remove", @"Remove selected certificate")
            image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *action) { [weakSelf confirmRemoval]; }];
        remove.attributes = UIMenuElementAttributesDestructive;
        [actions addObject:remove];
    }
    _certificate.menu = [UIMenu menuWithChildren:actions];
    [self validate];
    [self resize];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    return [field resignFirstResponder];
}

- (void)validate {
    NSString *bundle = _bundle.text;
    NSString *error = nil;
    if ([bundle rangeOfString:@"\\A[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)+\\z" options:NSRegularExpressionSearch].location == NSNotFound)
        error = SGL(@"updater.invalid", @"Use a dotted ID such as com.example.app. Only letters, numbers and hyphens are allowed in each part.");
    else if (_selected && ![_selected allowsBundleID:bundle])
        error = SGL(@"updater.mismatch", @"This bundle ID does not match the profile above.");
    else if ([_selected.kind isEqual:@"store"])
        error = SGL(@"updater.store_error", @"App Store profiles cannot install directly.");
    else if (_selected && _selected.expiration.timeIntervalSinceNow <= 0)
        error = SGL(@"updater.expired", @"The signing certificate or profile has expired.");
    BOOL same = [bundle isEqual:NSBundle.mainBundle.bundleIdentifier];
    NSString *copyHint = SGL(@"updater.copy", @"Changing the bundle ID installs a second copy.");
    NSString *hint = error ? [error stringByAppendingFormat:@"\n%@", copyHint] : copyHint;
    if (_selected && !_selected.canKeepExtensions)
        hint = [hint stringByAppendingFormat:@"\n%@", SGL(@"updater.widgets", @"This profile installs Retrine without widgets.")];
    else if (_ipa || (_selected && !_selected.canKeepWidgets))
        hint = [hint stringByAppendingFormat:@"\n%@", SGL(@"updater.no_spotify_widget", @"This installation will not include the Spotify widget.")];
    BOOL changed = ![_hint.text isEqual:hint];
    _hint.text = hint;
    _hint.textColor = error ? UIColor.systemRedColor : SGGrey();
    _bundle.textColor = error ? UIColor.systemRedColor : SGPagePrimary();
    _slideText.text = same && [_version isEqual:@(SG_VERSION)] ?
        SGL(@"updater.reinstall", @"Slide to reinstall") : SGL(@"updater.install", @"Slide to install");
    _slide.accessibilityLabel = _slideText.text;
    BOOL idle = !_progress;
    _slide.enabled = idle && !error && _selected && _version.length;
    _slide.thumbTintColor = _slide.enabled ? SGGreen() : SGGrey();
    _slideText.textColor = _slide.enabled ? SGPagePrimary() : SGGrey();
    _notes.enabled = _release.enabled = idle && _version.length;
    _spotify.enabled = _bundle.enabled = _add.enabled = idle;
    _certificate.enabled = idle && _selected;
    _status.hidden = !_status.text.length;
    _cancel.hidden = idle || _delivering;
    _cancel.enabled = !_progress.cancelled;
    _proceed.hidden = !_pending;
    _bar.hidden = idle || _delivering || _pending || _progress.totalUnitCount <= 0;
    if (changed) [self resize];
}

- (void)resetSlide {
    [_slide setValue:0 animated:YES];
}

- (void)cancel {
    if (!_progress || _delivering) return;
    [_progress cancel];
    _cancel.enabled = NO;
    _status.text = SGL(@"updater.cancelling", @"Cancelling…");
    if (_pending) [self decide:NO];
}

- (void)refreshProgress {
    if (!_progress) {
        if (_slide.enabled && _selected.expiration.timeIntervalSinceNow <= 0) [self validate];
        return;
    }
    if (_delivering || _pending || _progress.cancelled) return;
    BOOL hidden = _progress.totalUnitCount <= 0;
    _bar.progress = _progress.fractionCompleted;
    if (_bar.hidden != hidden) {
        _bar.hidden = hidden;
        [self resize];
    }
}

- (void)showStatus:(NSString *)text {
    _status.text = text;
    _status.textColor = _progress ? SGPagePrimary() : UIColor.systemRedColor;
    [self validate];
    [self resize];
}

- (NSProgress *)start:(NSString *)message {
    [self endEditing:YES];
    _progress = [NSProgress progressWithTotalUnitCount:0];
    [self showStatus:message];
    return _progress;
}

- (void)finish:(NSString *)error {
    _delivering = NO;
    _progress = nil;
    [self showStatus:error];
}

- (void)confirmRemoval {
    SGUpdaterCertificate *certificate = _selected;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"updater.remove", @"Remove selected certificate")
        message:certificate.name preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [self start:SGL(@"updater.removing", @"Removing certificate…")];
        self->_cancel.hidden = YES;
        dispatch_async(updateQueue(), ^{
            BOOL removed = [certificate remove];
            NSArray *remaining = SGUpdaterCertificate.all;
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_certificates = remaining;
                self->_selected = remaining.firstObject;
                [self updateCertificates];
                [self finish:removed ? nil : SGL(@"updater.remove_error", @"Could not remove the certificate.")];
            });
        });
    }]];
    SGPresentDark(alert);
    [_page presentViewController:alert animated:YES completion:nil];
}

- (void)pick:(NSString *)extension completion:(void (^)(NSURL *))completion {
    [self endEditing:YES];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[[UTType typeWithFilenameExtension:extension]] asCopy:NO];
    picker.delegate = self;
    picker.title = [@"." stringByAppendingString:extension];
    _picked = [completion copy];
    SGPresentDark(picker);
    [_page presentViewController:picker animated:YES completion:nil];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    _picked = nil;
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    void (^picked)(NSURL *) = _picked;
    _picked = nil;
    if (!picked || !urls.count) return;
    void (^next)(void) = ^{ picked(urls.firstObject); };
    if (controller.transitionCoordinator && [controller.transitionCoordinator animateAlongsideTransition:nil
        completion:^(id<UIViewControllerTransitionCoordinatorContext> context) { next(); }]) return;
    if (controller.presentingViewController) [controller dismissViewControllerAnimated:YES completion:next];
    else next();
}

- (void)addCertificate {
    __weak typeof(self) weakSelf = self;
    [self pick:@"p12" completion:^(NSURL *p12) {
        [weakSelf pick:@"mobileprovision" completion:^(NSURL *profile) {
            [weakSelf prompt:p12 profile:profile];
        }];
    }];
}

- (void)prompt:(NSURL *)p12 profile:(NSURL *)profile {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"updater.password", @"Certificate password")
        message:p12.lastPathComponent preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.secureTextEntry = YES; }];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak UITextField *input = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.add", @"Add") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *password = input.text ?: @"";
        input.text = nil;
        NSProgress *progress = [self start:SGL(@"updater.importing", @"Checking certificate…")];
        progress.localizedAdditionalDescription = @"";
        dispatch_async(updateQueue(), ^{
            NSData *identity = readCredential(p12);
            NSData *provision = identity && !progress.cancelled ? readCredential(profile) : nil;
            SGUpdaterCertificate *added = identity && provision && !progress.cancelled ?
                [SGUpdaterCertificate importP12:identity password:password profile:provision progress:progress] : nil;
            // Keep subsequent Keychain reads behind the main-thread decision and any rollback.
            __block BOOL rollback = NO;
            dispatch_sync(dispatch_get_main_queue(), ^{
                if (added && progress.cancelled) {
                    rollback = YES;
                    return;
                }
                if (added) {
                    self->_certificates = [(self->_certificates ?: @[]) arrayByAddingObject:added];
                    self->_selected = added;
                    [self updateCertificates];
                }
                NSString *error = nil;
                if (progress.cancelled && progress.localizedAdditionalDescription.length)
                    error = SGL(@"updater.remove_error", @"Could not remove the certificate.");
                else if (!added && !progress.cancelled)
                    error = SGL(@"updater.import_error", @"Check the .p12 password and choose a matching, valid profile.");
                [self finish:error];
            });
            if (rollback) {
                BOOL removed = [added remove];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self finish:removed ? nil : SGL(@"updater.remove_error", @"Could not remove the certificate.")];
                });
            }
        });
    }]];
    SGPresentDark(alert);
    [_page presentViewController:alert animated:YES completion:nil];
}

- (void)inspectIPA:(NSURL *)url {
    NSProgress *progress = [self start:SGL(@"updater.inspect", @"Checking Spotify…")];
    dispatch_async(updateQueue(), ^{
        __block NSString *version;
        readDocument(url, ^BOOL(NSURL *local) {
            version = SGUpdaterIPAVersion(local);
            return version.length > 0;
        });
        dispatch_async(dispatch_get_main_queue(), ^{
            if (version.length && !progress.cancelled) {
                self->_ipa = url;
                self->_spotifyVersion = version;
                [self updateSpotify];
            }
            [self finish:version.length || progress.cancelled ? nil : SGL(@"updater.ipa_error", @"Choose a readable, decrypted Spotify .ipa.")];
        });
    });
}

- (void)cleanup:(NSURL *)work error:(NSString *)error {
    dispatch_async(updateQueue(), ^{
        BOOL removed = removeWork(work);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finish:removed ? error : SGL(@"updater.cleanup_error", @"Could not clear temporary files. Restart Retrine to try again.")];
        });
    });
}

- (void)phase:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_progress.cancelled) [self showStatus:message];
    });
}

- (void)proceed {
    if (_pending) [self decide:YES];
}

- (void)decide:(BOOL)proceed {
    void (^decision)(SGUpdaterFlow *, BOOL) = _pending;
    _pending = nil;
    _proceed.hidden = YES;
    decision(self, proceed);
}

- (void)offerPackage:(NSURL *)package app:(NSURL *)app work:(NSURL *)work {
    NSMutableArray<NSString *> *warnings = [NSMutableArray array];
    if (![_progress.userInfo[SGUpdaterSpotifyWidgetKey] boolValue])
        [warnings addObject:SGL(@"updater.no_spotify_widget", @"This installation will not include the Spotify widget.")];
    NSMutableArray *omitted = [NSMutableArray array];
    for (NSString *plugin in _progress.userInfo[SGUpdaterOmittedPluginsKey]) {
        if ([plugin isEqual:@"WidgetExtension.appex"]) continue;
        [omitted addObject:[plugin.stringByDeletingPathExtension stringByReplacingOccurrencesOfString:@"SpotifyGlass" withString:@"Retrine"]];
    }
    if (omitted.count) [warnings addObject:[NSString stringWithFormat:SGL(@"updater.omitted", @"Extensions not included: %@"),
        [omitted componentsJoinedByString:@", "]]];
    _pending = ^(SGUpdaterFlow *owner, BOOL proceed) {
        UITableViewController *page = owner->_page;
        if (!proceed || !page.viewIfLoaded.window || owner->_progress.cancelled) {
            [owner cleanup:work error:nil];
        } else if (!package || page.presentedViewController) {
            [owner cleanup:work error:SGL(@"updater.package_error", @"Could not open the signed IPA. Check free space and try again.")];
        } else {
            owner->_delivering = YES;
            [owner showStatus:SGL(@"updater.ready", @"Signed IPA ready")];
            SGUpdaterDeliver(page, package, app, ^{ [owner cleanup:work error:nil]; });
        }
    };
    if (!warnings.count || !package || !_page.viewIfLoaded.window || _progress.cancelled) {
        [self decide:YES];
        return;
    }
    [self showStatus:[warnings componentsJoinedByString:@"\n"]];
    _status.textColor = UIColor.systemOrangeColor;
}

- (void)slid {
    BOOL confirmed = _slide.value == _slide.maximumValue;
    [self resetSlide];
    [self validate];
    if (!confirmed || !_slide.enabled) return;
    SGUpdaterCertificate *certificate = _selected;
    NSString *bundle = _bundle.text;
    NSString *version = _version;
    NSURL *ipa = _ipa;
    NSString *spotifyVersion = _spotifyVersion;
    BOOL extensions = certificate.canKeepExtensions;
    BOOL widgets = !ipa && certificate.canKeepWidgets;
    NSProgress *progress = [self start:SGL(@"updater.preparing", @"Preparing Retrine…")];
    dispatch_async(updateQueue(), ^{
        NSURL *work = [SGUpdaterWorkRoot() URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        if (![NSFileManager.defaultManager createDirectoryAtURL:work withIntermediateDirectories:YES
            attributes:@{NSFilePosixPermissions:@0700} error:nil] ||
            ![work setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil]) {
            [self cleanup:work error:SGL(@"updater.space", @"Could not prepare temporary storage. Check free space.")];
            return;
        }
        __block NSURL *app;
        BOOL readable = YES;
        if (ipa) {
            readable = readDocument(ipa, ^BOOL(NSURL *local) {
                if (![spotifyVersion isEqual:SGUpdaterIPAVersion(local)]) return NO;
                if (!progress.cancelled) app = SGUpdaterStage(version, local, bundle, extensions, widgets, work, progress);
                return YES;
            });
        } else if (!progress.cancelled) app = SGUpdaterStage(version, nil, bundle, extensions, widgets, work, progress);
        if (!app || progress.cancelled) {
            [self cleanup:work error:progress.cancelled ? nil : readable ?
                SGL(@"updater.stage_error", @"Could not prepare this release. Check the connection and free space, or try another version.") :
                SGL(@"updater.ipa_error", @"Choose a readable, decrypted Spotify .ipa.")];
            return;
        }
        [self phase:SGL(@"updater.signing", @"Signing Retrine…")];
        BOOL signedApp = [certificate withCredentials:^BOOL(NSData *p12, NSString *password, NSData *profile) {
            return !progress.cancelled && SGUpdaterSign(app, p12, password, profile, bundle, extensions);
        }];
        if (!signedApp || progress.cancelled) {
            [self cleanup:work error:progress.cancelled ? nil : SGL(@"updater.sign_error", @"Signing failed. Check the certificate, profile and bundle ID.")];
            return;
        }
        [self phase:SGL(@"updater.packaging", @"Packaging Retrine…")];
        NSURL *package = SGUpdaterPackage(app, work, progress);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self offerPackage:package app:app work:work];
        });
    });
}

@end
