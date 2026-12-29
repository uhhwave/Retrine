#import "SGUpdaterFlow.h"
#import "SGUpdaterViews.h"
#import "SGUpdaterCertificate.h"
#import "SGUpdaterKit.h"
#import "SGUpdaterOTA.h"
#import "Signer/SGUpdaterSigner.h"
#import "../About.h"
#import "Core/SGCore.h"
#import "App/Onboarding/Onboarding.h"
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
    BOOL scoped = [url startAccessingSecurityScopedResource];
    __block BOOL success = NO;
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:url options:0 error:nil byAccessor:^(NSURL *local) {
        success = read(local);
    }];
    if (scoped) [url stopAccessingSecurityScopedResource];
    return success;
}

static NSString *importMessage(SGUpdaterImportError error) {
    switch (error) {
        case SGUpdaterImportNone: return nil;
        case SGUpdaterImportP12:
            return SGL(@"updater.import_p12", @"Check the .p12 password or export the signing identity again with its private key.");
        case SGUpdaterImportProfile:
            return SGL(@"updater.import_profile", @"Choose a valid, unexpired iOS provisioning profile signed by Apple.");
        case SGUpdaterImportCertificate:
            return SGL(@"updater.import_certificate", @"Choose a .p12 with one valid signing certificate that matches this profile.");
        case SGUpdaterImportTrust:
            return SGL(@"updater.import_trust", @"Could not verify the certificate chain. Connect to the internet or include the Apple WWDR intermediate in the .p12.");
        case SGUpdaterImportAccess:
            return SGL(@"updater.import_access", @"This app cannot access its private Keychain group. Check the app’s signing entitlements.");
        case SGUpdaterImportKeychain:
            return SGL(@"updater.import_keychain", @"Could not save to Keychain. Set a device passcode, unlock the device and try again.");
    }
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

static UIButton *actionButton(NSString *title, NSString *symbol, id target, SEL action) {
    UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
    config.title = title;
    if (symbol) config.image = [UIImage systemImageNamed:symbol];
    config.imagePadding = 6;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    config.titleLineBreakMode = NSLineBreakByWordWrapping;
    config.contentInsets = NSDirectionalEdgeInsetsMake(4, 6, 4, 6);
    config.baseForegroundColor = UIColor.systemBlueColor;
    config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        return @{NSFontAttributeName:SGPageFont(13, YES)};
    };
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    NSLayoutConstraint *height = [button.heightAnchor constraintGreaterThanOrEqualToConstant:44];
    height.priority = UILayoutPriorityRequired - 1;
    height.active = YES;
    return button;
}

static UIStackView *across(NSArray *views, CGFloat spacing) {
    UIStackView *row = SGUpdateStack(views, spacing);
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    return row;
}

static UIStackView *card(NSArray *views) {
    UIStackView *stack = SGUpdateStack(views, 0);
    stack.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(4, 16, 4, 16);
    stack.layoutMarginsRelativeArrangement = YES;
    SGUpdateGlass(stack, SGCardRadius);
    stack.backgroundColor = [UIColor colorWithWhite:0.11 alpha:1];
    return stack;
}

static UILabel *detail(void) {
    UILabel *label = SGUpdateLabel(nil, 15, UIFontWeightRegular, UIColor.secondaryLabelColor);
    BOOL rtl = UIApplication.sharedApplication.userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    label.textAlignment = SGAccessibilityTextSize() ? NSTextAlignmentNatural : (rtl ? NSTextAlignmentLeft : NSTextAlignmentRight);
    label.lineBreakMode = NSLineBreakByWordWrapping;
    [label setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh - 1 forAxis:UILayoutConstraintAxisHorizontal];
    return label;
}

static UIStackView *settingsRow(NSString *title, NSString *symbol, UIView *accessory, UILabel *warning) {
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.tintColor = UIColor.secondaryLabelColor;
    [icon.widthAnchor constraintEqualToConstant:20].active = YES;
    UILabel *name = SGUpdateLabel(title, 15, UIFontWeightRegular, UIColor.whiteColor);
    UIStackView *labels = SGUpdateStack(warning ? @[name, warning] : @[name], 2);
    UIView *pair;
    if ([accessory isKindOfClass:UILabel.class] && !SGAccessibilityTextSize()) {
        // A horizontal UIStackView injects UISV-text-width-disambiguation (951) capping a multi-line value label at 50%.
        pair = [UIView new];
        labels.translatesAutoresizingMaskIntoConstraints = NO;
        accessory.translatesAutoresizingMaskIntoConstraints = NO;
        [pair addSubview:labels];
        [pair addSubview:accessory];
        [labels setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
        [name setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
        [name setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
        [warning setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
        [warning setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1 forAxis:UILayoutConstraintAxisHorizontal];
        [accessory setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
        NSLayoutConstraint *hugHeight = [pair.heightAnchor constraintEqualToConstant:0];
        hugHeight.priority = UILayoutPriorityFittingSizeLevel;
        [NSLayoutConstraint activateConstraints:@[
            hugHeight,
            [labels.leadingAnchor constraintEqualToAnchor:pair.leadingAnchor],
            [labels.topAnchor constraintGreaterThanOrEqualToAnchor:pair.topAnchor],
            [labels.bottomAnchor constraintLessThanOrEqualToAnchor:pair.bottomAnchor],
            [labels.centerYAnchor constraintEqualToAnchor:pair.centerYAnchor],
            [labels.widthAnchor constraintLessThanOrEqualToAnchor:pair.widthAnchor multiplier:0.48],
            [accessory.leadingAnchor constraintEqualToAnchor:labels.trailingAnchor constant:10],
            [accessory.trailingAnchor constraintEqualToAnchor:pair.trailingAnchor],
            [accessory.topAnchor constraintGreaterThanOrEqualToAnchor:pair.topAnchor],
            [accessory.bottomAnchor constraintLessThanOrEqualToAnchor:pair.bottomAnchor],
            [accessory.centerYAnchor constraintEqualToAnchor:pair.centerYAnchor],
        ]];
    } else {
        UIStackView *stack = across(@[labels, accessory], 10);
        if ([accessory isKindOfClass:UILabel.class]) {
            stack.axis = UILayoutConstraintAxisVertical;
            stack.spacing = 3;
            stack.alignment = UIStackViewAlignmentFill;
        }
        pair = stack;
    }
    [pair setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = across(@[icon, pair], 12);
    row.layoutMarginsRelativeArrangement = YES;
    row.layoutMargins = UIEdgeInsetsMake(10, 0, 10, 0);
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:52].active = YES;
    return row;
}

static UIButton *choice(NSString *title, NSString *symbol, UILabel *value, UILabel *warning, BOOL picker) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.accessibilityLabel = title;
    button.showsMenuAsPrimaryAction = YES;
    UIStackView *row = settingsRow(title, symbol, value, warning);
    UIImageView *end = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:picker ? @"chevron.up.chevron.down" : @"chevron.forward"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold]]];
    end.contentMode = UIViewContentModeScaleAspectFit;
    end.tintColor = UIColor.tertiaryLabelColor;
    [end setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [end setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [end setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    [end setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    [row addArrangedSubview:end];
    row.userInteractionEnabled = NO;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [button addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:button.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:button.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:button.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:button.bottomAnchor]
    ]];
    return button;
}

static BOOL validBundle(NSString *bundle) {
    return bundle.length && bundle.length <= 255 &&
        [bundle rangeOfString:@"\\A[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)+\\z" options:NSRegularExpressionSearch].location == 0;
}

@interface SGUpdaterFlow () <UIDocumentPickerDelegate>
@end

@implementation SGUpdaterFlow {
    __weak UITableViewController<SGUpdaterNotes> *_page;
    UIButton *_release, *_notes, *_external, *_spotify, *_certificate, *_bundleChoice, *_add, *_cancel, *_proceed;
    UILabel *_hint, *_status, *_hero, *_summary, *_bundle, *_identity, *_music, *_warning;
    UIImageView *_badge;
    UIStackView *_timelineCard, *_settings;
    SGVersionTimeline *_timeline;
    SGInstallSlider *_slide;
    UIProgressView *_bar;
    NSArray<SGUpdateRelease *> *_releases;
    NSString *_version;
    NSArray<SGUpdaterCertificate *> *_certificates;
    SGUpdaterCertificate *_selected;
    NSURL *_ipa;
    NSString *_spotifyVersion;
    void (^_picked)(NSURL *);
    NSProgress *_progress;
    UIBackgroundTaskIdentifier _background;
    NSString *_waitingVersion;
    BOOL _delivering;
    void (^_pending)(SGUpdaterFlow *, BOOL);
    BOOL _resizePending;
}

+ (void)load {
    dispatch_async(dispatch_get_main_queue(), ^{ updateQueue(); });
}

- (instancetype)initWithPage:(UITableViewController<SGUpdaterNotes> *)page switches:(NSArray<SGModRow *> *)switches {
    if (!(self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil])) return nil;
    _page = page;
    _background = UIBackgroundTaskInvalid;
    self.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.isAccessibilityElement = NO;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _hero = SGUpdateLabel(nil, 30, UIFontWeightBold, SGPagePrimary());
    _hero.textAlignment = NSTextAlignmentCenter;
    _hero.accessibilityTraits = UIAccessibilityTraitHeader;
    _badge = [UIImageView new];
    _badge.contentMode = UIViewContentModeScaleAspectFit;
    [_badge.widthAnchor constraintEqualToConstant:18].active = YES;
    _summary = SGUpdateLabel(nil, 13, UIFontWeightMedium, SGAccentMark());
    _summary.textAlignment = NSTextAlignmentCenter;
    UIStackView *header = SGUpdateStack(@[_hero, across(@[_badge, _summary], 6)], 7);
    header.alignment = UIStackViewAlignmentCenter;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateSummary)
                                               name:SGPageThemeDidChange object:nil];

    _timeline = [SGVersionTimeline new];
    [_timeline addTarget:self action:@selector(selectedTick) forControlEvents:UIControlEventValueChanged];
    _release = [UIButton buttonWithType:UIButtonTypeSystem];
    _release.accessibilityLabel = _timeline.accessibilityLabel;
    [_release setImage:[UIImage systemImageNamed:@"ellipsis.circle"] forState:UIControlStateNormal];
    _release.tintColor = UIColor.secondaryLabelColor;
    _release.showsMenuAsPrimaryAction = YES;
    NSLayoutConstraint *width = [_release.widthAnchor constraintEqualToConstant:44];
    width.priority = UILayoutPriorityRequired - 1;
    width.active = YES;
    [_release.heightAnchor constraintEqualToConstant:44].active = YES;
    _notes = actionButton(nil, @"chevron.forward", self, @selector(showNotes));
    _external = actionButton(SGL(@"updater.notes", @"Release Notes"), nil, self, @selector(openRelease));
    UIStackView *links = across(@[_notes, _external], 4);
    if (SGAccessibilityTextSize()) {
        links.axis = UILayoutConstraintAxisVertical;
        links.alignment = UIStackViewAlignmentFill;
    } else {
        _notes.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        _external.contentHorizontalAlignment = UIControlContentHorizontalAlignmentTrailing;
        [links setDistribution:UIStackViewDistributionFillEqually];
    }
    _timelineCard = card(@[across(@[_timeline, _release], 0), SGUpdateRule(), links]);
    _timelineCard.clipsToBounds = YES;
    _identity = detail();
    _music = detail();
    _warning = SGUpdateLabel(nil, 11, UIFontWeightRegular, UIColor.systemOrangeColor);
    _certificate = choice(SGL(@"updater.certificate", @"Certificate"), @"checkmark.seal", _identity, _warning, NO);
    _spotify = choice(@"Spotify", @"music.note", _music, nil, NO);
    _bundle = detail();
    _bundle.text = NSBundle.mainBundle.bundleIdentifier;
    _bundleChoice = choice(SGL(@"updater.bundle", @"Bundle ID"), @"tag", _bundle, nil, YES);
    _settings = card(@[_certificate, SGUpdateRule(), _spotify]);
    for (SGModRow *row in switches) {
        UISwitch *toggle = [UISwitch new];
        toggle.accessibilityLabel = row.title;
        toggle.on = SGFlag(row.key, row.defaultOn);
        [toggle addAction:[UIAction actionWithHandler:^(UIAction *action) {
            BOOL on = [(UISwitch *)action.sender isOn];
            SGSetEnabled(row.key, on);
            if (row.changed) row.changed(on);
        }] forControlEvents:UIControlEventValueChanged];
        [_settings addArrangedSubview:SGUpdateRule()];
        NSString *symbol = [row.key isEqual:SGKeyUpdateBetas] ? @"testtube.2" : @"bell";
        [_settings addArrangedSubview:settingsRow(row.title, symbol, toggle, nil)];
    }
    [_settings addArrangedSubview:SGUpdateRule()];
    [_settings addArrangedSubview:_bundleChoice];

    _hint = SGUpdateLabel(nil, 12, UIFontWeightRegular, UIColor.systemOrangeColor);
    _hint.textAlignment = NSTextAlignmentCenter;
    _add = actionButton(SGL(@"updater.add", @"Add certificate"), @"checkmark.seal", self, @selector(addCertificate));
    SGUpdateGlass(_add, 22);
    UIStackView *add = SGUpdateStack(@[_add], 0);
    add.alignment = UIStackViewAlignmentCenter;
    _slide = [SGInstallSlider new];
    [_slide addTarget:self action:@selector(slid) forControlEvents:UIControlEventTouchUpInside];
    [_slide addTarget:self action:@selector(resetSlide) forControlEvents:UIControlEventTouchCancel | UIControlEventTouchUpOutside];
    _status = SGUpdateLabel(nil, 14, UIFontWeightSemibold, UIColor.whiteColor);
    _status.textAlignment = NSTextAlignmentCenter;
    _bar = [UIProgressView new];
    _bar.progressTintColor = SGGreen();
    _cancel = actionButton(SGL(@"common.cancel", @"Cancel"), nil, self, @selector(cancel));
    _proceed = actionButton(SGL(@"updater.continue", @"Continue without these features"), nil, self, @selector(proceed));
    UIStackView *stack = SGUpdateStack(@[header, _timelineCard, _settings, _hint, _status, _bar, _proceed, _cancel, add, _slide], 10);
    [stack setCustomSpacing:20 afterView:header];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:stack];
    UIView *guide = self.contentView;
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

- (SGUpdateRelease *)currentRelease {
    for (SGUpdateRelease *release in _releases) {
        if ([_version isEqual:release.version]) return release;
    }
    return nil;
}

- (void)showNotes { [_page showNotesForRelease:self.currentRelease]; }
- (void)openRelease { SGOpenURL(self.currentRelease.url); }

- (void)selectedTick {
    [self selectRelease:_releases[_releases.count - 1 - _timeline.selection]];
}

- (void)setReleases:(NSArray<SGUpdateRelease *> *)releases {
    BOOL latest = [_version isEqual:_releases.firstObject.version];
    _releases = releases;
    [self selectRelease:latest && !_progress ? releases.firstObject : self.currentRelease ?: releases.firstObject];
}

- (void)selectRelease:(SGUpdateRelease *)selected {
    _version = selected.version;
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (SGUpdateRelease *release in _releases) {
        UIAction *pick = [UIAction actionWithTitle:release.version image:nil identifier:nil handler:^(UIAction *action) {
            typeof(self) owner = weakSelf;
            if (owner && [owner->_releases containsObject:release]) [owner selectRelease:release];
        }];
        pick.subtitle = release.prerelease ? SGL(@"updater.beta", @"Beta") : SGL(@"updater.stable", @"Stable");
        if (release == selected) pick.state = UIMenuElementStateOn;
        [actions addObject:pick];
    }
    _release.menu = [UIMenu menuWithChildren:actions];
    _release.hidden = _releases.count <= 3;
    if (!selected) [_timelineCard removeFromSuperview];
    if (selected) {
        if (!_timelineCard.superview) [(UIStackView *)_settings.superview insertArrangedSubview:_timelineCard atIndex:1];
        NSArray *ordered = _releases.reverseObjectEnumerator.allObjects;
        [_timeline setVersions:[ordered valueForKey:@"version"] selection:[ordered indexOfObjectIdenticalTo:selected]];
        UIButtonConfiguration *config = _notes.configuration;
        config.title = [NSString stringWithFormat:SGL(@"updater.whats_new", @"%@ What’s New"), _version];
        config.imagePlacement = NSDirectionalRectEdgeTrailing;
        config.baseForegroundColor = UIColor.whiteColor;
        _notes.configuration = config;
        _external.hidden = !selected.url.length;
    }
    _hero.text = [@"Retrine " stringByAppendingString:_version ?: @(SG_VERSION)];
    [self updateSummary];
    [self validate];
    [self resize];
}

- (void)updateSummary {
    NSString *issue = SGUpdateCheckIssue();
    NSString *format = SGUpdateIsNewer(_version) ? SGL(@"updater.newer", @"Update available · Spotify %@") :
        _version && SGVersionIsNewer(@(SG_VERSION), _version) ? SGL(@"updater.older", @"Older version · Spotify %@") :
        SGL(@"updater.running", @"Installed · Running on Spotify %@");
    NSString *text = issue ?: (_version ? [NSString stringWithFormat:format, SGSpotifyVersion()] :
                                         SGL(@"updater.no_release", @"Check for releases first"));
    _hero.textColor = SGPagePrimary();
    _summary.textColor = _badge.tintColor = issue ? SGRed() : SGAccentMark();
    if ([_summary.text isEqual:text]) return;
    _summary.text = text;
    _badge.image = [UIImage systemImageNamed:issue || !_version ? @"arrow.clockwise" : @"checkmark.seal.fill"];
    [self resize];
}

- (void)updateSpotify {
    NSString *current = SGSpotifyVersion();
    _music.text = _spotify.accessibilityValue = _spotifyVersion ?: current;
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
    _identity.text = _selected ? [NSString stringWithFormat:@"%@ · %@", _selected.name,
        [NSDateFormatter localizedStringFromDate:_selected.expiration dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterNoStyle]] :
        SGL(@"updater.files", @"Choose a .p12 and its .mobileprovision file");
    if (_selected) {
        UIAction *remove = [UIAction actionWithTitle:SGL(@"updater.remove", @"Remove selected certificate")
            image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *action) { [weakSelf confirmRemoval]; }];
        remove.attributes = UIMenuElementAttributesDestructive;
        [actions addObject:remove];
    }
    [actions addObject:[UIAction actionWithTitle:SGL(@"updater.add", @"Add certificate") image:[UIImage systemImageNamed:@"plus"]
                                     identifier:nil handler:^(UIAction *action) { [weakSelf addCertificate]; }]];
    _certificate.menu = [UIMenu menuWithChildren:actions];
    [self chooseBundle:_bundle.text];
    [self resize];
}

- (void)chooseBundle:(NSString *)bundle {
    _bundle.text = _bundleChoice.accessibilityValue = bundle;
    NSMutableOrderedSet *ids = [NSMutableOrderedSet orderedSetWithObject:NSBundle.mainBundle.bundleIdentifier];
    NSString *pattern = _selected.pattern;
    if ([pattern hasSuffix:@".*"]) pattern = [[pattern substringToIndex:pattern.length - 1] stringByAppendingString:@"retrine"];
    if (validBundle(pattern)) [ids addObject:pattern];
    [ids addObject:bundle];
    __weak typeof(self) weakSelf = self;
    NSMutableArray *actions = [NSMutableArray array];
    for (NSString *identifier in ids) {
        UIAction *pick = [UIAction actionWithTitle:identifier image:nil identifier:nil handler:^(UIAction *action) {
            [weakSelf chooseBundle:identifier];
        }];
        if ([identifier isEqual:bundle]) pick.state = UIMenuElementStateOn;
        [actions addObject:pick];
    }
    [actions addObject:[UIAction actionWithTitle:SGL(@"updater.custom", @"Custom Bundle ID…") image:nil identifier:nil
        handler:^(UIAction *action) { [weakSelf customBundle]; }]];
    _bundleChoice.menu = [UIMenu menuWithChildren:actions];
    [self validate];
    [self resize];
}

- (void)customBundle {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"updater.bundle", @"Bundle ID")
        message:SGL(@"updater.invalid", @"Use a dotted ID such as com.example.app. Only letters, numbers and hyphens are allowed in each part.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = self->_bundle.text;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.keyboardType = UIKeyboardTypeASCIICapable;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.smartDashesType = UITextSmartDashesTypeNo;
    }];
    UITextField *field = alert.textFields.firstObject;
    __weak UITextField *input = field;
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) { if (validBundle(input.text)) [self chooseBundle:input.text]; }];
    save.enabled = validBundle(field.text);
    [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
        save.enabled = validBundle(input.text);
    }] forControlEvents:UIControlEventEditingChanged];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:save];
    SGPresentDark(alert);
    [_page presentViewController:alert animated:YES completion:nil];
}

- (void)validate {
    NSString *bundle = _bundle.text;
    NSString *error = nil;
    if (!validBundle(bundle))
        error = SGL(@"updater.invalid", @"Use a dotted ID such as com.example.app. Only letters, numbers and hyphens are allowed in each part.");
    else if (_selected && ![_selected allowsBundleID:bundle])
        error = [NSString stringWithFormat:SGL(@"updater.mismatch", @"This certificate can’t sign %@. Choose another Bundle ID or certificate."), bundle];
    else if ([_selected.kind isEqual:@"store"])
        error = SGL(@"updater.store_error", @"App Store profiles cannot install directly.");
    else if (_selected && _selected.expiration.timeIntervalSinceNow <= 0)
        error = SGL(@"updater.expired", @"The signing certificate or profile has expired.");
    BOOL same = [bundle isEqual:NSBundle.mainBundle.bundleIdentifier];
    NSString *hint = error ?: (same ? nil : SGL(@"updater.copy", @"Changing the bundle ID installs a second copy."));
    NSString *warning = nil;
    if (_selected && !_selected.canKeepExtensions)
        warning = SGL(@"updater.widgets", @"Widgets will not be preserved");
    else if (_ipa || (_selected && !_selected.canKeepWidgets))
        warning = SGL(@"updater.no_spotify_widget", @"This installation will not include the Spotify widget.");
    _warning.text = warning;
    _warning.hidden = !warning;
    _certificate.accessibilityValue = warning ? [_identity.text stringByAppendingFormat:@". %@", warning] : _identity.text;
    _hint.text = hint;
    _hint.hidden = !hint;
    _hint.textColor = error ? UIColor.systemRedColor : UIColor.systemOrangeColor;
    _bundle.textColor = error ? UIColor.systemRedColor : UIColor.secondaryLabelColor;
    _slide.title = same && _version && !SGUpdateIsNewer(_version) && !SGVersionIsNewer(@(SG_VERSION), _version) ?
        SGL(@"updater.reinstall", @"Slide to reinstall") : SGL(@"updater.install", @"Slide to install");
    BOOL idle = !_progress;
    _slide.enabled = idle && !error && _selected && _version.length;
    _notes.enabled = _external.enabled = _release.enabled = _timeline.enabled = idle && _version.length;
    _certificate.enabled = _spotify.enabled = _bundleChoice.enabled = _add.enabled = idle;
    _settings.userInteractionEnabled = idle;
    _status.hidden = !_status.text.length;
    _cancel.hidden = idle || _delivering;
    _cancel.enabled = !_progress.cancelled;
    _proceed.hidden = !_pending;
    _bar.hidden = idle || _delivering || _pending || _progress.totalUnitCount <= 0;
    [self resize];
}

- (void)resetSlide {
    [_slide setValue:0 animated:!UIAccessibilityIsReduceMotionEnabled()];
    [_slide setNeedsLayout];
}

- (void)endBackground {
    if (_background == UIBackgroundTaskInvalid) return;
    UIBackgroundTaskIdentifier task = _background;
    _background = UIBackgroundTaskInvalid;
    [UIApplication.sharedApplication endBackgroundTask:task];
}

- (void)dealloc {
    [_progress cancel];
    [self endBackground];
}

- (void)cancel {
    if (!_progress || _delivering) return;
    [_progress cancel];
    [self endBackground];
    if (_waitingVersion) {
        [self metadataReady];
        return;
    }
    _cancel.enabled = NO;
    _status.text = SGL(@"updater.cancelling", @"Cancelling…");
    if (_pending) [self decide:NO];
}

- (void)refreshProgress {
    [self updateSummary];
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
    [self endBackground];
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

- (void)pickCredential:(NSString *)extension completion:(void (^)(NSData *))completion {
    __weak typeof(self) weakSelf = self;
    [self pick:extension completion:^(NSURL *url) {
        NSProgress *progress = [weakSelf start:SGL(@"updater.importing", @"Checking certificate…")];
        dispatch_async(updateQueue(), ^{
            __block NSData *data;
            readDocument(url, ^BOOL(NSURL *local) {
                data = [NSData dataWithContentsOfURL:local];
                return data != nil;
            });
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf finish:data || progress.cancelled ? nil :
                    SGL(@"updater.import_file", @"Could not read the file. Download it in Files and select it again.")];
                if (data && !progress.cancelled) completion(data);
            });
        });
    }];
}

- (void)addCertificate {
    __weak typeof(self) weakSelf = self;
    [self pickCredential:@"p12" completion:^(NSData *p12) {
        [weakSelf pickCredential:@"mobileprovision" completion:^(NSData *profile) {
            [weakSelf prompt:p12 profile:profile];
        }];
    }];
}

- (void)prompt:(NSData *)p12 profile:(NSData *)profile {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"updater.password", @"Certificate password")
        message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.secureTextEntry = YES; }];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak UITextField *input = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.add", @"Add") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *password = input.text ?: @"";
        input.text = nil;
        NSProgress *progress = [self start:SGL(@"updater.importing", @"Checking certificate…")];
        dispatch_async(updateQueue(), ^{
            SGUpdaterImportError failure = SGUpdaterImportNone;
            SGUpdaterCertificate *added = [SGUpdaterCertificate importP12:p12 password:password profile:profile
                                                                 progress:progress error:&failure];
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
                [self finish:progress.cancelled ? nil : importMessage(failure)];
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
            version = SGUpdaterIPAVersion(local, progress);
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
    [self endBackground];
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
            NSString *reason = owner->_progress.localizedAdditionalDescription;
            [owner cleanup:work error:!package && reason.length ? reason :
                SGL(@"updater.package_error", @"Could not open the signed IPA. Check free space and try again.")];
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
    NSProgress *progress = [self start:SGL(@"updater.preparing", @"Preparing Retrine…")];
    __weak typeof(self) weakSelf = self;
    _background = [UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:^{
        typeof(self) owner = weakSelf;
        if (owner && owner->_progress == progress && owner->_background != UIBackgroundTaskInvalid) [owner cancel];
    }];
    if (SGCheckForUpdate(![self digestsForVersion:_version])) {
        [self awaitMetadata:_version];
    } else {
        [self prepareVersion:_version mayRefresh:YES];
    }
}

- (NSDictionary *)digestsForVersion:(NSString *)version {
    for (SGUpdateRelease *release in SGUpdateReleases()) {
        if ([release.version isEqual:version]) return release.kitDigests;
    }
    return nil;
}

- (void)awaitMetadata:(NSString *)version {
    _waitingVersion = version;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(metadataReady)
                                               name:SGUpdateCheckedNotification object:nil];
}

- (void)metadataReady {
    [NSNotificationCenter.defaultCenter removeObserver:self name:SGUpdateCheckedNotification object:nil];
    NSString *version = _waitingVersion;
    _waitingVersion = nil;
    if (_progress.cancelled) {
        [self finish:nil];
        return;
    }
    NSDictionary *rejected = _progress.userInfo[SGUpdaterRejectedDigestsKey];
    if (rejected) {
        NSDictionary *updated = [self digestsForVersion:version];
        if (SGUpdateCheckIssue() || !updated || [rejected isEqual:updated]) {
            [self finish:_progress.localizedAdditionalDescription];
            return;
        }
    }
    [self prepareVersion:version mayRefresh:NO];
}

- (void)prepareVersion:(NSString *)version mayRefresh:(BOOL)mayRefresh {
    SGUpdaterCertificate *certificate = _selected;
    NSString *bundle = _bundle.text;
    NSURL *ipa = _ipa;
    NSString *spotifyVersion = _spotifyVersion;
    BOOL extensions = certificate.canKeepExtensions;
    BOOL widgets = !ipa && certificate.canKeepWidgets;
    NSProgress *progress = _progress;
    progress.localizedAdditionalDescription = @"";
    dispatch_async(updateQueue(), ^{
        NSURL *work = [SGUpdaterWorkRoot() URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        if (![NSFileManager.defaultManager createDirectoryAtURL:work withIntermediateDirectories:YES
            attributes:@{NSFilePosixPermissions:@0700} error:nil] ||
            ![work setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil]) {
            [self cleanup:work error:SGL(@"updater.space", @"Could not prepare temporary storage. Check free space.")];
            return;
        }
        __block NSURL *app;
        BOOL (^stage)(NSURL *) = ^BOOL(NSURL *local) {
            app = SGUpdaterStage(version, local, spotifyVersion, bundle, extensions, widgets, work, progress);
            return YES;
        };
        BOOL readable = ipa ? readDocument(ipa, stage) : stage(nil);
        if (!app || progress.cancelled) {
            if (mayRefresh && !progress.cancelled && progress.userInfo[SGUpdaterRejectedDigestsKey]) {
                BOOL removed = removeWork(work);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!removed) [self finish:SGL(@"updater.cleanup_error", @"Could not clear temporary files. Restart Retrine to try again.")];
                    else if (progress.cancelled) [self finish:nil];
                    else if (SGCheckForUpdate(YES)) [self awaitMetadata:version];
                    else [self finish:progress.localizedAdditionalDescription];
                });
                return;
            }
            NSString *reason = progress.localizedAdditionalDescription;
            if (!readable) reason = SGL(@"updater.ipa_error", @"Choose a readable, decrypted Spotify .ipa.");
            if (!reason.length) reason = SGL(@"updater.stage_error", @"Could not prepare this release. Check the connection and free space, or try another version.");
            [self cleanup:work error:progress.cancelled ? nil : reason];
            return;
        }
        [self phase:SGL(@"updater.signing", @"Signing Retrine…")];
        BOOL signedApp = [certificate withCredentials:^BOOL(NSData *p12, NSString *password, NSData *profile) {
            return SGUpdaterSign(app, p12, password, profile, bundle, extensions, progress);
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
