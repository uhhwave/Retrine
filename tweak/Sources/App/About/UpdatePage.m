#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGModPage.h"
#import "Settings/SGSettingsIndex.h"
#import "About.h"
#import "Updater/SGUpdaterFlow.h"
#import "Updater/SGUpdaterViews.h"

static NSString *shortDate(NSString *published) {
    static NSISO8601DateFormatter *reader;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        reader = [NSISO8601DateFormatter new];
    });
    NSDate *date = published.length ? [reader dateFromString:published] : nil;
    return date ? [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle] : @"";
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
    SGUpdaterFlow *_installer;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.mod.update.title", @"Updates");
    return self;
}

- (void)dealloc {
    [_installer cancel];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (NSArray<SGModSection *> *)build {
    __weak typeof(self) weakSelf = self;
    SGModRow *check = SGActionRow(SGL(@"settings.mod.update.check_now.title", @"Check now"), nil, ^{ [weakSelf checkNow]; });
    NSMutableArray<SGModRow *> *top = [NSMutableArray arrayWithObject:check];
    if (SGRepoURL) [top addObject:SGLinkRow(SGL(@"settings.mod.update.all_releases.title", @"All releases"), SGL(@"settings.mod.update.all_releases.subtitle", @"Every version, this one and the ones before it"),
                                            [SGRepoURL stringByAppendingString:@"/releases"])];
    [top addObject:SGActionRow(SGL(@"settings.mod.update.app_source.title", @"Add the app source"),
                               SGL(@"settings.mod.update.app_source.subtitle", @"Updates in SideStore, AltStore, Feather or RyukSign"),
                               ^{ showAppSource(); })];
    return @[SGSection(nil, @[]), SGSection(nil, top), SGSection(SGL(@"settings.community.header", @"Community"), @[
        SGWithSymbol(SGLinkRow(@"Discord", SGL(@"settings.community.beta_help", @"Questions, setup help, and beta news"), SGDiscordURL), @"bubble.left.and.bubble.right"),
        SGWithSymbol(SGLinkRow(@"Telegram", SGL(@"settings.community.release_help", @"Questions, setup help, and release news"), SGTelegramURL), @"paperplane"),
    ])];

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
            row.title = change.highlight;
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
        SGCheckForUpdate(YES);
        [weakSelf refreshInstaller];
    };
    return @[betas, notice];
}

- (void)refreshInstaller {
    [_installer setReleases:SGUpdateReleases()];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _groups = [self build];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(checkLanded)
                                               name:SGUpdateCheckedNotification object:nil];
    // Search constructs the controller without opening it. Only a real visit spends the bypass.
    static NSString *retriedVersion;
    SGUpdateRelease *newest = SGUpdateNewestRelease();
    BOOL force = newest && !newest.kitDigests && ![retriedVersion isEqual:newest.version];
    if (force) retriedVersion = newest.version;
    SGCheckForUpdate(force);
    _installer = [[SGUpdaterFlow alloc] initWithPage:self switches:self.sg_searchPageRows];
    [self refreshInstaller];
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(checkNow) forControlEvents:UIControlEventValueChanged];
}

- (void)checkNow {
    if (!SGCheckForUpdate(YES)) [self.refreshControl endRefreshing];
    [self readStatus];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.navigationController.viewControllers.firstObject == self && self.navigationController.presentingViewController) {
        self.navigationItem.title = @"";
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:SGUpdateClose(self, @selector(close))];
    }
    self.refreshSelector = @selector(readStatus);
    [self readStatus];
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)readStatus {
    [_installer refreshProgress];
}

- (void)checkLanded {
    [self.refreshControl endRefreshing];
    [self refreshInstaller];
}

- (SGModRow *)rowAt:(NSIndexPath *)path {
    return path.section ? _groups[(NSUInteger)path.section].rows[(NSUInteger)path.row] : nil;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return (NSInteger)_groups.count;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return section ? (NSInteger)_groups[(NSUInteger)section].rows.count : 1;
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
    SGFillCell(cell, row.title, row.subtitle, SGAccentMark(), nil);
    if (row.symbol) {
        UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
        content.image = SGTileImage(row.symbol);
        content.imageToTextPadding = 14;
        cell.contentConfiguration = content;
    }
    if (row.symbol) SGSeparatorFrom(cell, SGTileRowInset);
    cell.accessoryView = row.actionStyle == SGActionStyleLeave ? SGOutsideArrow() : nil;
    cell.selectionStyle = row.action ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.accessibilityTraits = row.action ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    return cell;
}

- (BOOL)tableView:(UITableView *)table shouldHighlightRowAtIndexPath:(NSIndexPath *)path {
    return [self rowAt:path].action != nil;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    SGModRow *row = [self rowAt:path];
    if (row.action) row.action();
}

@end

UIViewController *SGUpdatePage(void) {
    return [SGUpdatePageController new];
}
