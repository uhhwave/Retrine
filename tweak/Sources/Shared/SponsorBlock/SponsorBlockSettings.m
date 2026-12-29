#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "SponsorBlock.h"
#import "SGSponsorBlockContribute.h"

static NSString *categoriesTitle(void) {
    return SGL(@"settings.sponsorblock.categories", @"Categories & behavior");
}

NSArray<NSString *> *SGSponsorBlockCategoryTitles(void) {
    return @[
        SGL(@"settings.sponsorblock.sponsor", @"Sponsors"),
        SGL(@"settings.sponsorblock.selfpromo", @"Self-promotion"),
        SGL(@"settings.sponsorblock.interaction", @"Interaction reminders"),
        SGL(@"settings.sponsorblock.intro", @"Intros"),
        SGL(@"settings.sponsorblock.outro", @"Outros"),
        SGL(@"settings.sponsorblock.preview", @"Previews and recaps"),
        SGL(@"settings.sponsorblock.hook", @"Hooks"),
        SGL(@"settings.sponsorblock.filler", @"Filler"),
        SGL(@"settings.sponsorblock.exclusive_access", @"Exclusive-access promotions"),
    ];
}

static UIViewController *categoriesPage(void) {
    NSArray *titles = SGSponsorBlockCategoryTitles();
    NSArray *choices = @[SGL(@"settings.sponsorblock.auto", @"Auto-skip"), SGL(@"settings.sponsorblock.ask", @"Ask"),
                         SGL(@"settings.sponsorblock.show_only", @"Show only"), SGL(@"common.off", @"Off")];
    NSMutableArray *rows = [NSMutableArray array];
    NSArray *categories = SGSponsorBlockCategories();
    for (NSUInteger i = 0; i < categories.count; i++) {
        NSString *category = categories[i];
        NSString *key = SGSponsorBlockBehaviorKey(category);
        [rows addObject:SGSearchIdentified(SGMenuRow(titles[i], choices, ^NSString *{
            return choices[SGSponsorBlockReadBehavior(NSUserDefaults.standardUserDefaults, category)];
        }, ^(NSInteger index) { SGSetInt(key, index); }), key)];
    }
    return [[SGModPage alloc] initWithTitle:categoriesTitle() intro:SGRestartNote sections:@[SGSection(nil, rows)]
        footer:SGL(@"settings.sponsorblock.categories_help", @"Auto-skip jumps to the end of the segment. Ask offers a Skip button. Show only marks the segment on the progress bar. Off leaves the category out of the request.")];
}

static NSString *privacyText(void) {
    NSString *lookup = [NSString stringWithFormat:SGL(@"settings.sponsorblock.footer", @"Requests to %@ include the first five hex digits of the episode ID’s SHA-256 hash, selected categories, service (Spotify) and the Retrine client name. The server sees your IP address, not your full episode ID or Spotify account."), SGSponsorBlockServer()];
    return [NSString stringWithFormat:SGL(@"sponsorblock.privacy", @"Segment lookups: %@\n\nSubmissions include the full episode ID. Submissions and votes include your private SponsorBlock ID, not your Spotify account."), lookup];
}

static void editServer(SGModSection *section) {
    UIViewController *owner = SGTopController();
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.sponsorblock.server", @"SponsorBlock server")
        message:SGL(@"settings.sponsorblock.server_note", @"Enter an HTTPS server address without credentials, a query or a fragment. Leave it blank to use sponsor.ajay.app.")
        preferredStyle:UIAlertControllerStyleAlert];
    SGPresentDark(alert);
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.placeholder = @"https://sponsor.ajay.app";
        field.text = SGSponsorBlockValidServer([NSUserDefaults.standardUserDefaults objectForKey:SGKeySponsorBlockServer]);
    }];
    UITextField *field = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) {
            NSString *valid = SGSponsorBlockValidServer(field.text);
            NSString *before = SGSponsorBlockServer();
            if (!field.text.length) [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeySponsorBlockServer];
            else if (valid) [NSUserDefaults.standardUserDefaults setObject:valid forKey:SGKeySponsorBlockServer];
            if (![before isEqual:SGSponsorBlockServer()])
                [NSNotificationCenter.defaultCenter postNotificationName:SGSponsorBlockServerDidChangeNotification object:nil];
            section.footer = privacyText();
            if ([owner isKindOfClass:SGModPage.class]) [((SGModPage *)owner).tableView reloadData];
        }];
    [alert addAction:save];
    __weak UIAlertAction *weakSave = save;
    [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
        NSString *input = ((UITextField *)action.sender).text;
        weakSave.enabled = !input.length || SGSponsorBlockValidServer(input) != nil;
    }] forControlEvents:UIControlEventEditingChanged];
    [owner presentViewController:alert animated:YES completion:nil];
}

static void presentDarkAlert(UIAlertController *alert) {
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static SGModSection *contributeSection(void (^reload)(void)) {
    SGModRow *contribute = SGWithSymbol(SGOptionRow(SGL(@"sponsorblock.enable", @"Submit and vote"), nil, SGKeySponsorBlockContribute), @"square.and.pencil");
    contribute.appliesAtOnce = YES;
    SGModRow *identity = SGWithSymbol(SGStatRow(SGL(@"sponsorblock.identity", @"Private user ID"), ^NSString *{
        NSString *server = SGSponsorBlockServer();
        if (SGSponsorBlockUserID(server)) return SGL(@"sponsorblock.saved", @"Saved");
        NSString *other = SGSponsorBlockOtherUserIDServer(server);
        return other ? [NSString stringWithFormat:SGL(@"sponsorblock.saved_for", @"Saved for %@"), other] : SGL(@"sponsorblock.first_use", @"Made at first use");
    }), @"person.badge.key");

    NSString *pasteTitle = SGL(@"sponsorblock.paste", @"Use an existing ID");
    SGModRow *paste = SGWithSymbol(SGWithStyle(SGActionRow(pasteTitle, nil, ^{
        NSString *server = SGSponsorBlockServer();
        NSString *message = [NSString stringWithFormat:SGL(@"sponsorblock.paste_note", @"Paste your private SponsorBlock user ID. Keep it secret.\nServer: %@"),
                             SGSponsorBlockServerName(server)];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"sponsorblock.paste.alert_title", @"Use an Existing ID") message:message preferredStyle:UIAlertControllerStyleAlert];
        __weak UIAlertController *weakAlert = alert;
        UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            if (!SGSponsorBlockSetUserID(weakAlert.textFields.firstObject.text, server))
                SGPresentInformation(SGTopController(), pasteTitle, SGL(@"sponsorblock.id_error", @"The Keychain could not update your private ID."));
            reload();
        }];
        save.enabled = NO;
        __weak UIAlertAction *weakSave = save;
        [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
            textField.secureTextEntry = YES;
            textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
            textField.autocorrectionType = UITextAutocorrectionTypeNo;
            [textField addAction:[UIAction actionWithHandler:^(UIAction *action) {
                NSString *text = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                weakSave.enabled = SGSponsorBlockUserIDIsValid(text);
            }] forControlEvents:UIControlEventEditingChanged];
        }];
        [alert addAction:save];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        presentDarkAlert(alert);
    }), SGActionStyleEdit), @"key");

    NSString *resetTitle = SGL(@"sponsorblock.reset", @"Reset ID");
    SGModRow *reset = SGWithSymbol(SGEraseRow(resetTitle, nil, ^{
        NSString *server = SGSponsorBlockServer();
        NSString *message = [NSString stringWithFormat:SGL(@"sponsorblock.reset_note", @"A new ID is made at your next submission or vote. The old one cannot be recovered, so your past submissions stop being yours.\n\nServer: %@"),
                             SGSponsorBlockServerName(server)];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"sponsorblock.reset_confirm", @"Reset ID?")
                                                                        message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:resetTitle style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            if (!SGSponsorBlockResetUserID(server))
                SGPresentInformation(SGTopController(), resetTitle, SGL(@"sponsorblock.id_error", @"The Keychain could not update your private ID."));
            reload();
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        presentDarkAlert(alert);
    }), @"arrow.counterclockwise");

    return SGNotedSection(SGL(@"sponsorblock.contribute", @"Contribute"), @[contribute,
        SGSearchIdentified(identity, @"sponsorblock.identity"), SGSearchIdentified(paste, @"sponsorblock.paste"),
        SGSearchIdentified(reset, @"sponsorblock.reset_id")],
        SGL(@"sponsorblock.contribute_note", @"Adds SponsorBlock to the player’s ⋯ menu for episodes and a vote button to the skip banner. What you send is public."));
}

static NSString *secondsText(double seconds) {
    return [NSString localizedStringWithFormat:SGL(@"settings.sponsorblock.seconds", @"%.0f s"), seconds];
}

static UIViewController *settingsPage(void) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    SGModRow *enabled = SGOptionRow(SGL(@"settings.sponsorblock.enabled", @"Skip podcast segments"),
        SGL(@"settings.sponsorblock.subtitle", @"Community-marked segments from SponsorBlock. Music is unchanged."), SGKeySponsorBlock);
    SGModRow *categories = SGSearchIdentified(SGPageRow(categoriesTitle(), ^{ return categoriesPage(); }), @"page.sponsorblock.categories");
    categories.searchKeywords = [SGSponsorBlockCategoryTitles() componentsJoinedByString:@"\n"];
    SGModRow *duration = SGSliderRow(SGL(@"settings.sponsorblock.shortest", @"Shortest segment to skip"), nil,
        0, SGSponsorBlockMaxMinimum, 1, ^{ return SGSponsorBlockMinimum(); },
        ^(double seconds) { [store setDouble:seconds forKey:SGKeySponsorBlockMinimum]; },
        ^NSString *(double seconds) { return secondsText(seconds); });
    SGFormerly(duration, SGL(@"settings.sponsorblock.minimum", @"Minimum segment duration"));
    SGModRow *manual = SGSwitchRow(SGL(@"settings.sponsorblock.ask_after_seek", @"Ask after seeking or resuming"),
        SGL(@"settings.sponsorblock.respect_note", @"Ask before skipping when you seek or resume inside a segment."), SGKeySponsorBlockRespectManual);
    SGFormerly(manual, SGL(@"settings.sponsorblock.respect", @"Respect manual seeks"));
    SGModSection *rules = SGSection(SGL(@"settings.sponsorblock.rules", @"Playback rules"), @[
        manual,
        SGSearchIdentified(duration, SGKeySponsorBlockMinimum),
        SGSwitchRow(SGL(@"settings.sponsorblock.haptic", @"Vibrate on skip"),
                    SGL(@"settings.sponsorblock.haptic_note", @"Uses Vibrations > Controls."), SGKeySponsorBlockHaptics),
        SGSwitchRow(SGL(@"settings.sponsorblock.markers", @"Show segments on the progress bar"), nil, SGKeySponsorBlockOverlay)
    ]);
    SGModSection *stats = SGSection(SGL(@"settings.sponsorblock.stats", @"Statistics"), @[
        SGSearchIdentified(SGStatRow(SGL(@"settings.sponsorblock.count", @"Segments skipped"),
            ^{ return @([store integerForKey:SGKeySponsorBlockCount]).stringValue; }), SGKeySponsorBlockCount),
        SGSearchIdentified(SGStatRow(SGL(@"settings.sponsorblock.saved", @"Time saved"),
            ^{ return SGLTimeSaved([store doubleForKey:SGKeySponsorBlockSaved]); }), SGKeySponsorBlockSaved),
        SGSearchIdentified(SGEraseRow(SGL(@"settings.sponsorblock.reset", @"Reset statistics"), nil,
            ^{ SGSponsorBlockResetStats(store); }), @"sponsorblock.reset")
    ]);
    SGModSection *privacy = SGNotedSection(nil, @[], privacyText());
    __weak SGModSection *weakPrivacy = privacy;
    privacy.rows = @[SGSearchIdentified(SGWithStyle(SGActionRow(SGL(@"settings.sponsorblock.server", @"SponsorBlock server"), nil,
        ^{ editServer(weakPrivacy); }), SGActionStyleEdit), SGKeySponsorBlockServer)];
    __block __weak SGModPage *weakPage = nil;
    SGModSection *contribute = contributeSection(^{ [weakPage.tableView reloadData]; });
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"settings.sponsorblock.title", @"SponsorBlock") intro:SGRestartNote
        sections:@[SGSection(nil, @[enabled, categories]), rules, contribute, stats, privacy] footer:nil];
    weakPage = page;
    return page;
}

SGModSection *SGSponsorBlockSettingsSection(void) {
    SGModRow *row = SGSearchIdentified(SGPageRow(SGL(@"settings.sponsorblock.title", @"SponsorBlock"),
        ^{ return settingsPage(); }), @"page.sponsorblock");
    row.value = ^NSString *{ return SGHidden(SGKeySponsorBlock) ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off"); };
    return SGSection(nil, @[row]);
}
