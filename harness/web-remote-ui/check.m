#import "settings-filter.inc"
#import "Shared/WebRemote/WebRemote.h"
#import "Core/SGKeychain.h"

static NSUInteger failures;
static void check(BOOL ok, const char *message) {
    if (!ok) { fprintf(stderr, "Web remote settings: %s\n", message); failures++; }
}

int SGRemoteSettingsCheck(UINavigationController *nav) {
    if (![nav.topViewController isKindOfClass:SGModPage.class]) {
        fprintf(stderr, "Web remote settings: expected Mod Settings on stack, got %s\n",
                NSStringFromClass(nav.topViewController.class).UTF8String ?: "(none)");
        return 1;
    }
    SGModPage *root = (SGModPage *)nav.topViewController;
    [root loadViewIfNeeded];
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:root];
    while (index.running) [index step];
    check([[[index hitsForQuery:@"LAN"] valueForKey:@"place"] containsObject:@[@"page.webRemote"]], "missing LAN keyword");
    check([[[index hitsForQuery:@"Require passcode"] valueForKey:@"place"] containsObject:@[@"page.webRemote", SGKeyWebRemoteOpen]],
          "passcode not searchable");
    SGModRow *entry = nil;
    for (SGModSection *section in root.sections) {
        if (![section.title isEqual:@"Outside Spotify & devices"]) continue;
        for (SGModRow *row in section.rows) if ([row.title isEqual:@"Web remote"]) entry = row;
    }
    if (!entry.page || !entry.value) { check(NO, "missing entry"); return 1; }
    check([entry.value() isEqual:@"Off"], "default should be off");
    SGModPage *page = (SGModPage *)entry.page();
    if (![page isKindOfClass:SGModPage.class]) { check(NO, "expected a Web remote settings page"); return 1; }
    [nav pushViewController:page animated:NO];
    [page.view layoutIfNeeded];
    if (page.sections.count != 3 || page.tableView.numberOfSections != 3) { check(NO, "missing sections"); return 1; }
    if ([page.tableView numberOfRowsInSection:0] != 2 || [page.tableView numberOfRowsInSection:1] != 4) {
        check(NO, "missing general or security actions");
        return 1;
    }
    SGModSection *general = page.sections[0], *network = page.sections[2];
    SGModRow *port = network.rows.firstObject, *address = general.rows.lastObject;
    if (!port.value || !address.value) { check(NO, "missing port or address value"); return 1; }
    check([port.value() isEqual:@"8492"] && [address.value() isEqual:@"Off"], "initial address and port");
    for (NSInteger section = 0; section < 2; section++) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:0 inSection:section];
        [page.tableView scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
        [page.tableView layoutIfNeeded];
        UITableViewCell *cell = [page.tableView cellForRowAtIndexPath:path];
        UISwitch *toggle = (UISwitch *)cell.accessoryView;
        if (![toggle isKindOfClass:UISwitch.class]) { check(NO, "missing switch"); continue; }
        check(toggle.on == (section == 1), "default switch state");
        toggle.on = !toggle.on;
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        check(section ? SGHidden(SGKeyWebRemoteOpen) : [entry.value() isEqual:@"On"], "live toggle");
    }
    check(!isSetting(SGKeyWebRemote) && !isSetting(SGKeyWebRemoteOpen) && !isSetting(SGKeyWebRemotePort) &&
          !isSetting(@"spotifyglass.webRemote.passcode"), "backup filter");
    NSString *generated = SGWebRemotePasscode();
    check(generated.length >= 16 && [generated isEqual:SGKeychainRead(@"app.retrine.webremote", @"passcode")], "keychain generation");
    check(!SGWebRemoteSave([generated substringToIndex:MIN(3, generated.length)]), "short code");
    NSString *replacement = [NSUUID.UUID UUIDString];
    check(SGWebRemoteSave(replacement) && [SGWebRemotePasscode() isEqual:replacement], "custom code");
    check(![NSUserDefaults.standardUserDefaults.dictionaryRepresentation.allValues containsObject:replacement], "key in defaults");
    NSString *text = [NSString stringWithFormat:@"passcode: %@\nretrine_remote_session=%@\nBearer %@", replacement, generated, replacement];
    check([SGRedactDiagnostics(text, @{}) isEqual:@"[redacted]\n[redacted]\n[redacted]"], "diagnostics");
    check(SGWebRemoteForget() && !SGKeychainRead(@"app.retrine.webremote", @"passcode") && [entry.value() isEqual:@"Off"] &&
          !SGHidden(SGKeyWebRemoteOpen), "delete keys and disable");
    if (!failures) puts("Web remote settings: ok");
    return failures ? 1 : 0;
}
