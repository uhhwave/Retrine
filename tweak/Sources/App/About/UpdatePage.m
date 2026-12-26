// What the Updates row opens: where this build stands against GitHub's releases, and the changelog of
// every release newer than it -- a section per release and heading, a row per line, each opening the
// commit it came from. Everything here is read out of what the last check stored (Update.m), so the
// page draws whatever is known the moment it opens, even while a fresh check is in flight.
// A check that lands rebuilds it where it stands, which is what makes Check now worth having: the
// changelog of a release nobody had heard of a second ago fills the page in without leaving it.
#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGModPage.h"
#import "Settings/SGSettingsIndex.h"
#import "About.h"
#import "Updater/SGUpdaterFlow.h"

// "2026-09-18T17:25:02Z" written out, and the empty string for a release GitHub never dated. Every
// word of the mod's is English, so the month is too, whatever the phone is set to.
static NSString *dateInWords(NSString *published, NSString *format) {
    static NSISO8601DateFormatter *reader;
    static NSDateFormatter *writer;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        reader = [NSISO8601DateFormatter new];
        writer = [NSDateFormatter new];
        writer.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    });
    NSDate *date = published.length ? [reader dateFromString:published] : nil;
    if (!date) return @"";
    writer.dateFormat = format;
    return [writer stringFromDate:date];
}

static NSString *shortDate(NSString *published) {   // 18 Sep 2026
    return dateInWords(published, @"d MMM yyyy");
}

static NSString *longDate(NSString *published) {    // 18 September 2026
    return dateInWords(published, @"d MMMM yyyy");
}

static NSString *plainChange(NSString *text) {
    static NSRegularExpression *part, *number;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        part = [NSRegularExpression regularExpressionWithPattern:@"^[a-z][a-z0-9 ,_/-]{0,30}: +" options:0 error:nil];
        number = [NSRegularExpression regularExpressionWithPattern:@"\\s*\\(#\\d+\\)" options:0 error:nil];
    });
    NSString *plain = [number stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@""];
    plain = [part stringByReplacingMatchesInString:plain options:0 range:NSMakeRange(0, plain.length) withTemplate:@""];
    if (!plain.length) return text;
    NSRange first = [plain rangeOfComposedCharacterSequenceAtIndex:0];
    return [plain stringByReplacingCharactersInRange:first withString:[plain substringWithRange:first].uppercaseString];
}

#pragma mark - the app source

// The source the delivery keeps current, by its unversioned raw address so it always reads the newest.
static NSString *const kAppSourceURL = @"https://gist.githubusercontent.com/oneulddu/ba49f9ee3fd9e041051636d8bbc52736/raw/app-repo.json";

static NSString *sourceQueryLink(NSString *scheme) {
    NSURLComponents *link = [NSURLComponents new];
    link.scheme = scheme;
    link.host = @"source";
    link.queryItems = @[[NSURLQueryItem queryItemWithName:@"url" value:kAppSourceURL]];
    return link.string;
}

static void copySource(void) {
    UIPasteboard.generalPasteboard.string = kAppSourceURL;
}

// An app that is not installed leaves the link unopened: the address goes to the pasteboard instead.
static void openSourceIn(NSString *app, NSString *link) {
    NSURL *url = [NSURL URLWithString:link];
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL opened) {
        if (opened) return;
        copySource();
        UIViewController *top = SGTopController();
        if (!top) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.update.app_source.not_opened.alert.title", @"Address copied")
            message:[NSString stringWithFormat:SGL(@"settings.mod.update.app_source.not_opened.alert.message", @"%@ did not open. Add the copied address as a source in the app you sign with."), app]
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
        SGPresentDark(alert);
        [top presentViewController:alert animated:YES completion:nil];
    }];
}

static void showAppSource(void) {
    UIViewController *top = SGTopController();
    if (!top) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.update.app_source.title", @"Add the app source")
        message:SGL(@"settings.mod.update.app_source.sheet.message", @"New builds then show up as updates in the app you sign with.")
        preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSArray<NSString *> *> *apps = @[
        @[@"SideStore", sourceQueryLink(@"sidestore")],
        @[@"AltStore", sourceQueryLink(@"altstore")],
        // RyukSign is a Feather fork that kept its scheme, so this one link opens either.
        @[@"Feather · RyukSign", [@"feather://source/" stringByAppendingString:kAppSourceURL]],
    ];
    for (NSArray<NSString *> *app in apps) {
        [sheet addAction:[UIAlertAction actionWithTitle:app[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            openSourceIn(app[0], app[1]);
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mod.update.app_source.copy", @"Copy the address") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        copySource();
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = top.view;
    SGPresentDark(sheet);
    [top presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - the page

@interface SGUpdatePageController : SGPage <SGSettingsSearchPages, SGUpdaterNotes>
@end

@implementation SGUpdatePageController {
    NSArray<SGModSection *> *_groups;
    UIView *_intro;
    SGUpdaterFlow *_installer;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.mod.updates.title", @"Updates");
    _groups = [self build];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(checkLanded)
                                               name:SGUpdateCheckedNotification object:nil];
    return self;
}

- (void)dealloc {
    [_installer cancel];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

// The releases whose changelog this page shows: everything newer than the build, newest first.
// With nothing newer, show the build's own notes only if the stored version matches it.
static NSArray<SGUpdateRelease *> *releasesToShow(void) {
    NSArray<SGUpdateRelease *> *releases = SGUpdateReleases();
    NSMutableArray<SGUpdateRelease *> *shown = [NSMutableArray array];
    for (SGUpdateRelease *release in releases) {
        if (!SGUpdateIsNewer(release.version)) {
            if (!shown.count && !SGVersionIsNewer(@(SG_VERSION), release.version)) [shown addObject:release];
            break;
        }
        [shown addObject:release];
    }
    return shown;
}

- (NSString *)introText {
    SGUpdateRelease *newest = releasesToShow().firstObject;
    if (!newest) return SGUpdateChecked()
        ? [NSString stringWithFormat:SGL(@"settings.mod.update.intro.up_to_date", @"This build is %s. The last check found no newer release."), SG_VERSION]
        : [NSString stringWithFormat:SGL(@"settings.mod.update.intro.not_checked", @"This build is %s. Nothing has been asked of GitHub yet."), SG_VERSION];
    NSString *date = longDate(newest.date);
    NSString *when = date.length ? [SGL(@"settings.mod.update.came_out_on", @" came out on ") stringByAppendingString:date] : SGL(@"settings.mod.update.status.is_out", @" is out");
    if (SGUpdateIsNewer(newest.version))
        return [NSString stringWithFormat:SGL(@"settings.mod.update.intro.newer_available", @"%@%@, and this build is %s. Everything in between is below."),
                newest.version, when, SG_VERSION];
    return [NSString stringWithFormat:SGL(@"settings.mod.update.intro.is_newest", @"This build, %s, is GitHub's newest release; it%@. What went into it is below."),
            SG_VERSION, when];
}

// The rows at the top, then a section per release and heading: "0.19.0 · Features".
- (NSArray<SGModSection *> *)build {
    NSMutableArray<SGModSection *> *groups = [NSMutableArray array];
    SGModRow *check = [SGModRow new];
    check.title = SGL(@"settings.mod.update.check_now.title", @"Check now");
    check.value = ^NSString *{ return SGUpdateStatus(); };
    check.action = ^{ SGCheckForUpdate(YES); };
    NSMutableArray<SGModRow *> *top = [NSMutableArray arrayWithObject:check];
    SGUpdateRelease *newest = SGUpdateNewestRelease();
    if (SGUpdateVersion() && newest.url.length)
        [top addObject:SGLinkRow([SGL(@"settings.mod.update.get_version.title_prefix", @"Release notes for ") stringByAppendingString:newest.version],
                                 newest.prerelease ? SGL(@"settings.mod.update.beta.subtitle", @"A beta, on GitHub") : SGL(@"settings.mod.update.release.subtitle", @"On GitHub"),
                                 newest.url)];
    if (SGRepoURL) [top addObject:SGLinkRow(SGL(@"settings.mod.update.all_releases.title", @"All releases"), SGL(@"settings.mod.update.all_releases.subtitle", @"Every version, this one and the ones before it"),
                                            [SGRepoURL stringByAppendingString:@"/releases"])];
    [top addObject:SGActionRow(SGL(@"settings.mod.update.app_source.title", @"Add the app source"),
                               SGL(@"settings.mod.update.app_source.subtitle", @"Updates in SideStore, AltStore, Feather or RyukSign"),
                               ^{ showAppSource(); })];
    [groups addObject:SGSection(nil, top)];

    [groups addObject:SGSection(nil, self.sg_searchPageRows)];

    // Over the changelog, which can run to several releases.
    [groups addObject:SGSection(SGL(@"settings.community.header", @"Community"), @[
        SGWithSymbol(SGLinkRow(@"Discord", SGL(@"settings.community.beta_help", @"Questions, setup help, and beta news"), SGDiscordURL), @"bubble.left.and.bubble.right"),
        SGWithSymbol(SGLinkRow(@"Telegram", SGL(@"settings.community.release_help", @"Questions, setup help, and release news"), SGTelegramURL), @"paperplane"),
    ])];

    [self appendChanges:releasesToShow() to:groups];
    return groups;
}

- (void)showNotesForRelease:(SGUpdateRelease *)release {
    NSMutableArray<SGModSection *> *groups = [NSMutableArray array];
    [self appendChanges:@[release] to:groups];
    if (release.url.length && release.changes.count) {
        NSString *title = [SGL(@"settings.mod.update.get_version.title_prefix", @"Release notes for ") stringByAppendingString:release.version];
        [groups addObject:SGSection(nil, @[SGLinkRow(title, SGL(@"settings.mod.update.release.subtitle", @"On GitHub"), release.url)])];
    }
    SGShowPage(self, [[SGModPage alloc] initWithTitle:SGL(@"settings.mod.whats_new.title", @"What's New")
        intro:nil sections:groups footer:nil]);
}

- (void)appendChanges:(NSArray<SGUpdateRelease *> *)releases to:(NSMutableArray<SGModSection *> *)groups {
    for (SGUpdateRelease *release in releases) {
        NSMutableArray<NSString *> *kinds = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSMutableArray<SGModRow *> *> *byKind = [NSMutableDictionary dictionary];
        for (SGUpdateChange *change in release.changes) {
            NSMutableArray<SGModRow *> *rows = byKind[change.kind];
            if (!rows) {
                rows = [NSMutableArray array];
                byKind[change.kind] = rows;
                [kinds addObject:change.kind];
            }
            SGModRow *row = [SGModRow new];
            row.title = plainChange(change.text);
            row.actionStyle = SGActionStylePlain;
            if (change.url.length) row.action = ^{ SGOpenURL(change.url); };
            [rows addObject:row];
        }
        NSString *date = shortDate(release.date);
        if (!kinds.count) {
            SGModRow *empty = [SGModRow new];
            empty.title = SGL(@"settings.mod.update.empty.title", @"Nothing written down");
            empty.subtitle = release.url.length ? SGL(@"settings.mod.update.empty.subtitle", @"Tap to read the release on GitHub") : nil;
            if (release.url.length) {
                empty.actionStyle = SGActionStyleLeave;
                empty.action = ^{ SGOpenURL(release.url); };
            }
            [groups addObject:SGSection([NSString stringWithFormat:@"%@%@", release.version,
                                         date.length ? [@" · " stringByAppendingString:date] : @""], @[empty])];
            continue;
        }
        [kinds enumerateObjectsUsingBlock:^(NSString *kind, NSUInteger i, BOOL *stop) {
            // The date goes on the first heading of a release, so several releases read as dated blocks.
            NSString *title = [NSString stringWithFormat:@"%@ · %@%@", release.version, kind,
                               i == 0 && date.length ? [@" · " stringByAppendingString:date] : @""];
            [groups addObject:SGSection(title, byKind[kind])];
        }];
    }
}

- (NSArray<SGModRow *> *)sg_searchPageRows {
    SGModRow *notice = SGSwitchRow(SGL(@"settings.mod.update.auto_check.title", @"Check automatically"), nil, SGKeyUpdateNotice);
    SGModRow *betas = SGSwitchRow(SGL(@"settings.mod.update.show_betas", @"Show betas"), SGL(@"settings.mod.include_betas.subtitle", @"Offer test builds ahead of each release"), SGKeyUpdateBetas);
    betas.defaultOn = SGBuildIsBeta();
    __weak typeof(self) weakSelf = self;
    betas.changed = ^(BOOL on) {
        [weakSelf refreshInstaller];
        SGCheckForUpdate(YES);
    };
    return @[notice, betas];
}

- (void)refreshInstaller {
    [_installer setReleases:SGUpdateReleases()];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _installer = [[SGUpdaterFlow alloc] initWithPage:self];
    [self refreshInstaller];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _intro = SGNote([self introText]);
    self.tableView.tableHeaderView = _intro;
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    SGFitNote(self.tableView, _intro, 24, 0);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
    // Only the status moves on its own while the page is open;
    // it is written into the cell so that a reload never lands under a tap.
    self.refreshSelector = @selector(readStatus);
}

- (void)readStatus {
    [_installer refreshProgress];
    for (UITableViewCell *cell in self.tableView.visibleCells) {
        SGModRow *row = [self rowAt:[self.tableView indexPathForCell:cell]];
        if (!row.value) continue;
        NSString *next = row.value();
        UILabel *label = (UILabel *)cell.accessoryView;
        if (![label isKindOfClass:UILabel.class]) {
            UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
            if ([content.secondaryText isEqual:next]) continue;
            content.secondaryText = next;
            cell.contentConfiguration = content;
            continue;
        }
        if ([label.text isEqual:next]) continue;
        label.text = next;
        [label sizeToFit];
        [cell setNeedsLayout];
    }
}

// A check that lands may have brought a release nobody had heard of: the whole page is built again,
// intro and all, and faded in where it stands.
- (void)checkLanded {
    _groups = [self build];
    [self refreshInstaller];
    UILabel *note = (UILabel *)_intro.subviews.firstObject;
    note.text = [self introText];
    [self.view setNeedsLayout];
    [UIView transitionWithView:self.tableView duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{ [self.tableView reloadData]; } completion:nil];
}

- (SGModRow *)rowAt:(NSIndexPath *)path {
    if (!path) return nil;
    NSInteger row = path.row - (path.section == 1);
    return row < 0 ? nil : _groups[(NSUInteger)path.section].rows[(NSUInteger)row];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return (NSInteger)_groups.count;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_groups[(NSUInteger)section].rows.count + (section == 1);
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    NSString *title = _groups[(NSUInteger)section].title;
    return title ? SGSectionHeader(table, title) : nil;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return _groups[(NSUInteger)section].title ? SGSectionHeaderHeight() : SGSectionGap;
}

- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    return nil;
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return CGFLOAT_MIN;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    SGModRow *row = [self rowAt:path];
    if (!row) return _installer;
    UITableViewCell *cell = SGDequeueCell(table, row.symbol ? @"tiled" : @"line");
    BOOL under = row.value && SGAccessibilityTextSize();
    BOOL reads = row.actionStyle == SGActionStylePlain;
    SGFillCell(cell, row.title, under ? row.value() : row.subtitle, row.action && !reads ? SGAccentMark() : nil, nil);
    if (row.symbol) {
        UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
        content.image = SGTileImage(row.symbol);
        content.imageToTextPadding = 14;
        cell.contentConfiguration = content;
    }
    if (row.symbol) SGSeparatorFrom(cell, SGTileRowInset);
    if (row.key) {
        UISwitch *toggle = [UISwitch new];
        toggle.onTintColor = SGAccentFill();
        toggle.on = SGFlag(row.key, row.defaultOn);
        toggle.accessibilityLabel = row.title;
        [toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    } else if (row.value && !under) {
        UILabel *label = [UILabel new];
        label.font = SGTitleFont();
        label.textColor = SGGrey();
        label.text = row.value();
        [label sizeToFit];
        cell.accessoryView = label;
    } else {
        cell.accessoryView = row.action && (reads || row.actionStyle == SGActionStyleLeave) ? SGOutsideArrow() : nil;
    }
    cell.selectionStyle = row.action ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.accessibilityTraits = row.action ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    return cell;
}

// The switch is read by the cell it sits in, since a rebuilt page moves the rows under it.
- (void)toggled:(UISwitch *)toggle {
    UIView *view = toggle;
    while (view && ![view isKindOfClass:UITableViewCell.class]) view = view.superview;
    SGModRow *row = [self rowAt:[self.tableView indexPathForCell:(UITableViewCell *)view]];
    if (row.key) {
        SGSetEnabled(row.key, toggle.on);
        if (row.changed) row.changed(toggle.on);
    }
}

- (BOOL)tableView:(UITableView *)table shouldHighlightRowAtIndexPath:(NSIndexPath *)path {
    return [self rowAt:path].action != nil;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    SGModRow *row = [self rowAt:path];
    if (row.action) row.action();
    // Check now goes gray to "checking…" the moment it is tapped rather than on the next tick.
    if (row.value) [self readStatus];
}

@end

UIViewController *SGUpdatePage(void) {
    // Opening the page respects this build's cached check; Check now bypasses it.
    SGCheckForUpdate(NO);
    return [SGUpdatePageController new];
}
