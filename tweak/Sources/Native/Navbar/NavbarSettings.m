#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Navbar.h"
#import "Settings/SGSettingsIndex.h"
#import "Shared/Gestures/TapActions.h"
#import "Shared/Navigation/AddTabSheet.h"
#import "Shared/Navigation/TabIcons.h"
#import "Shared/MusicRecognition/MusicRecognition.h"
#import "Shared/Navigation/BarTabs.h"
#import "Shared/Navigation/StartPage.h"
#import "Shared/Navigation/StockNavbar.h"
#import "Native/NowPlayingBar/NowPlayingBar.h"

static NSArray<NSDictionary *> *tabPresets(void) {
    return @[
        @{SGTabTitle: SGL(@"settings.tabbar.preset.home", @"Home"), SGTabURI: @"spotify:home", SGTabIcon: @"home"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.search", @"Search"), SGTabURI: @"spotify:search", SGTabIcon: @"search"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.your_library", @"Your Library"), SGTabURI: @"spotify:collection", SGTabIcon: @"collection"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.liked_songs", @"Liked Songs"), SGTabURI: @"spotify:collection:tracks", SGTabIcon: @"heart"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.playlists", @"Playlists"), SGTabURI: @"spotify:playlists", SGTabIcon: @"playlist"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.albums", @"Albums"), SGTabURI: @"spotify:collection:albums", SGTabIcon: @"album"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.artists", @"Artists"), SGTabURI: @"spotify:collection:artists", SGTabIcon: @"artist"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.podcasts", @"Podcasts"), SGTabURI: @"spotify:collection:podcasts", SGTabIcon: @"podcasts"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.audiobooks", @"Audiobooks"), SGTabURI: @"spotify:collection:audiobooks", SGTabIcon: @"audiobook"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.downloads", @"Downloads"), SGTabURI: @"spotify:collection:downloads", SGTabIcon: @"downloaded"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.your_episodes", @"Your Episodes"), SGTabURI: @"spotify:collection:your-episodes", SGTabIcon: @"bookmark"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.browse", @"Browse"), SGTabURI: @"spotify:browse", SGTabIcon: @"browse"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.new_releases", @"New Releases"), SGTabURI: @"spotify:new-releases", SGTabIcon: @"star"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.made_for_you", @"Made For You"), SGTabURI: @"spotify:made-for-you", SGTabIcon: @"user"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.concerts", @"Concerts"), SGTabURI: @"spotify:concerts", SGTabIcon: @"events"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.queue", @"Queue"), SGTabURI: @"spotify:now-playing:queue", SGTabIcon: @"queue"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.create", @"Create"), SGTabURI: @"spotify:create-menu", SGTabIcon: @"plus"},
        @{SGTabTitle: SGL(@"settings.tabbar.preset.music_recognition", @"Music Recognition"), SGTabURI: SGMusicURI,
          SGTabIcon: @"waveform.circle.fill", SGTabIconSet: SGTabIconSetSymbols},
    ];
}

// A tab of the mod's own carries an identity of its own, so the same page can sit on the bar twice
// and renaming one does not shuffle the order.
static void appendTab(NSDictionary *tab) {
    NSMutableDictionary *entry = [@{SGNavbarID: NSUUID.UUID.UUIDString, SGNavbarTitle: tab[SGTabTitle],
                                    SGNavbarURI: tab[SGTabURI], SGNavbarIcon: tab[SGTabIcon]} mutableCopy];
    entry[SGNavbarIconSet] = tab[SGTabIconSet];
    NSMutableArray *split;
    NSMutableArray *entries = SGNavbarEditorEntries(&split);
    [entries addObject:entry];
    SGSaveNavbarEditor(entries, split);
}

// With Custom navbar off, or every tab hidden, the bar shows Spotify's.
NSArray<NSDictionary *> *SGNavbarShownTabs(void) {
    NSMutableArray<NSDictionary *> *tabs = [NSMutableArray array], *stock = [NSMutableArray array];
    NSMutableArray *split;
    for (NSDictionary *entry in SGNavbarEditorEntries(&split)) {
        NSString *ident = entry[SGNavbarID], *uri = entry[SGNavbarURI];
        NSMutableDictionary *tab = [@{SGBarTabKeyID: uri ? ident : SGBarStockTabID(ident, SGStockNavbarPage(ident)),
                                      SGBarTabKeyTitle: entry[SGNavbarTitle] ?: ident} mutableCopy];
        tab[SGBarTabKeyURI] = uri;
        if (!uri) [stock addObject:tab];
        if (![entry[SGNavbarHidden] boolValue]) [tabs addObject:tab];
    }
    return SGEnabled(SGKeyNavbar) && tabs.count ? tabs : stock;
}

// Split tabs: a switch per tab of the bar, on to set it apart at the trailing end.
@interface SGSplitTabsPage : SGPage
@property(nonatomic, strong) NSArray<NSDictionary *> *entries;
@property(nonatomic, strong) NSMutableArray<NSString *> *split;
@end

@implementation SGSplitTabsPage {
    UIView *_intro;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.tabbar.split_row.title", @"Split tabs");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _intro = SGNote(SGL(@"settings.tabbar.split.intro", @"Tabs switched on here sit apart from the others at the right end of the bar, the way the Music "
                    "app sets Search apart. Hidden tabs stay hidden."));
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

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_entries.count;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    return SGSectionHeader(table, SGL(@"settings.tabbar.tabs.header", @"Tabs"));
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return SGSectionHeaderHeight();
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return CGFLOAT_MIN;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"split");
    NSDictionary *entry = _entries[(NSUInteger)path.row];
    BOOL apart = [_split containsObject:entry[SGNavbarID]];
    NSString *where = [entry[SGNavbarHidden] boolValue] ? SGL(@"settings.tabbar.split.status.hidden", @"Hidden") : apart ? SGL(@"settings.tabbar.split.status.right", @"Apart, on the right") : SGL(@"settings.tabbar.split.status.default", @"With the others");
    SGFillCell(cell, entry[SGNavbarTitle], where, nil, nil);
    UISwitch *toggle = [UISwitch new];
    toggle.onTintColor = SGAccentFill();
    toggle.on = apart;
    toggle.tag = path.row;
    [toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = toggle;
    return cell;
}

- (void)toggled:(UISwitch *)toggle {
    NSString *ident = _entries[(NSUInteger)toggle.tag][SGNavbarID];
    if (toggle.on) [_split addObject:ident];
    else [_split removeObject:ident];
    SGSaveNavbarEditor(_entries, _split);
    [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:toggle.tag inSection:0]] withRowAnimation:UITableViewRowAnimationNone];
}

@end

typedef NS_ENUM(NSInteger, SGNavbarSection) {
    SGNavbarSectionSwitch,
    SGNavbarSectionTabs,
    SGNavbarSectionAdd,
    SGNavbarSectionSplit,   // Split tabs, Start page, Double tap and hold
    SGNavbarSectionReset,
    SGNavbarSectionMiniPlayer,
    SGNavbarSectionCount,
};

// The tabs, in the order the bar shows them: drag to reorder, tap to show or hide, swipe a tab of
// your own away. Spotify's own tabs can only be hidden, never removed. Mod Settings and the welcome
// tour show the same editor.
@interface SGNavbarPage : SGPage <SGSettingsSearchPages>
@end

@implementation SGNavbarPage {
    NSMutableArray<NSMutableDictionary *> *_entries;
    NSMutableArray *_split;
    SGModRow *_mini;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.tabbar.combined", @"Tab bar & mini player");
    _mini = SGSearchIdentified(SGPageRow(SGL(@"settings.player.mini_player.header", @"Mini player"),
        ^UIViewController *{ return SGNowPlayingBarSettingsPage(); }), @"page.player.nowplayingbar");
    _mini.searchKeywords = SGL(@"settings.tabbar.old_mini", @"Now playing bar");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.allowsSelectionDuringEditing = YES;
    self.tableView.editing = YES;
    [self reload];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (NSArray<SGModRow *> *)sg_searchPageRows {
    return @[SGStartPageRow(SGNavbarShownTabs()), _mini];
}

- (void)reload {
    NSMutableArray *split;
    _entries = SGNavbarEditorEntries(&split);
    _split = split;
    [self.tableView reloadData];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)save {
    SGSaveNavbarEditor(_entries, _split);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return SGNavbarSectionCount;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (section == SGNavbarSectionSplit) return 3;
    return section == SGNavbarSectionTabs ? (NSInteger)_entries.count : 1;
}

- (NSString *)headerFor:(NSInteger)section {
    return section == SGNavbarSectionTabs ? SGL(@"settings.tabbar.tabs.header", @"Tabs") : nil;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    NSString *title = [self headerFor:section];
    return title ? SGSectionHeader(table, title) : nil;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    if ([self headerFor:section]) return SGSectionHeaderHeight();
    return [self tableView:table numberOfRowsInSection:section] ? SGSectionGap : CGFLOAT_MIN;
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return section == SGNavbarSectionTabs ? SGSectionFooterHeight(table, SGL(@"settings.tabbar.intro", @"Drag to reorder, tap to show or hide.")) : CGFLOAT_MIN;
}

- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    return section == SGNavbarSectionTabs ? SGSectionFooter(table, SGL(@"settings.tabbar.intro", @"Drag to reorder, tap to show or hide.")) : nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"navbar");
    switch (path.section) {
        case SGNavbarSectionMiniPlayer:
            SGFillCell(cell, _mini.title, nil, nil, nil);
            cell.accessoryView = SGChevronView();
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessibilityTraits = UIAccessibilityTraitButton;
            break;
        case SGNavbarSectionSwitch: {
            SGFillCell(cell, SGL(@"settings.tabbar.custom_bar.title", @"Custom tab bar"), nil, nil, nil);
            UISwitch *toggle = [UISwitch new];
            toggle.onTintColor = SGAccentFill();
            toggle.on = SGEnabled(SGKeyNavbar);
            [toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
            break;
        }
        case SGNavbarSectionTabs: {
            NSDictionary *entry = _entries[(NSUInteger)path.row];
            BOOL hidden = [entry[SGNavbarHidden] boolValue];
            NSString *uri = entry[SGNavbarURI];
            SGFillCell(cell, entry[SGNavbarTitle], hidden ? SGL(@"settings.tabbar.status.hidden", @"Hidden") : (uri ?: SGL(@"settings.tabbar.status.stock_tab", @"Spotify's own tab")),
                     hidden ? SGGrey() : nil, hidden ? @"eye.slash" : @"eye");
            break;
        }
        case SGNavbarSectionAdd:
            SGFillCell(cell, SGL(@"settings.tabbar.add_tab.title", @"Add a tab"), nil, SGAccentMark(), @"plus");
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            break;
        case SGNavbarSectionSplit:
            if (path.row == 1) {
                SGFillStartPageCell(cell, SGNavbarShownTabs);
                break;
            }
            else if (path.row == 2) SGFillCell(cell, SGL(@"settings.taps.title", @"Double tap and hold"), SGL(@"settings.taps.subtitle", @"On the tabs and the mini player"), nil, @"hand.tap");
            else SGFillCell(cell, SGL(@"settings.tabbar.split_row.title", @"Split tabs"), SGL(@"settings.tabbar.split_row.subtitle", @"Place chosen tabs apart on the right"), nil, @"rectangle.split.2x1");
            cell.accessoryView = SGChevronView();
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            break;
        default:
            SGFillCell(cell, SGL(@"settings.tabbar.use_spotify_tabs.title", @"Use Spotify's tabs"), nil, SGRed(), @"arrow.uturn.backward");
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            break;
    }
    return cell;
}

- (BOOL)tableView:(UITableView *)table canMoveRowAtIndexPath:(NSIndexPath *)path {
    return path.section == SGNavbarSectionTabs;
}

- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path {
    return path.section == SGNavbarSectionTabs;
}

- (BOOL)tableView:(UITableView *)table shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)path {
    return [self tableView:table editingStyleForRowAtIndexPath:path] == UITableViewCellEditingStyleDelete;
}

// Spotify's own tabs stay on the list to be switched back on; only the mod's own can go.
- (UITableViewCellEditingStyle)tableView:(UITableView *)table editingStyleForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section != SGNavbarSectionTabs) return UITableViewCellEditingStyleNone;
    return _entries[(NSUInteger)path.row][SGNavbarURI] ? UITableViewCellEditingStyleDelete : UITableViewCellEditingStyleNone;
}

- (NSIndexPath *)tableView:(UITableView *)table targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to {
    return to.section == SGNavbarSectionTabs ? to : from;
}

- (void)tableView:(UITableView *)table moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSMutableDictionary *entry = _entries[(NSUInteger)from.row];
    [_entries removeObjectAtIndex:(NSUInteger)from.row];
    [_entries insertObject:entry atIndex:(NSUInteger)to.row];
    [self save];
}

- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete) return;
    NSString *removed = _entries[(NSUInteger)path.row][SGNavbarID];
    [_split removeObject:removed];
    [_entries removeObjectAtIndex:(NSUInteger)path.row];
    [self save];
    [table deleteRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationAutomatic];
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section == SGNavbarSectionTabs) {
        NSMutableDictionary *entry = _entries[(NSUInteger)path.row];
        entry[SGNavbarHidden] = [entry[SGNavbarHidden] boolValue] ? nil : @YES;
        [self save];
        [table reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
    } else if (path.section == SGNavbarSectionAdd) {
        __weak typeof(self) weakSelf = self;
        SGPresentAddTabSheet(self, tabPresets(), ^(NSDictionary *tab) {
            appendTab(tab);
            [weakSelf reload];
        });
    } else if (path.section == SGNavbarSectionMiniPlayer) {
        [self.navigationController pushViewController:_mini.page() animated:YES];
    } else if (path.section == SGNavbarSectionSplit && path.row) {
        if (path.row == 2) [self.navigationController pushViewController:SGTapActionsSettingsPage(SGNavbarShownTabs(), ^{ SGRefreshTabBar(); }) animated:YES];
    } else if (path.section == SGNavbarSectionSplit) {
        SGSplitTabsPage *page = [SGSplitTabsPage new];
        page.entries = _entries;
        page.split = _split;
        [self.navigationController pushViewController:page animated:YES];
    } else if (path.section == SGNavbarSectionReset) {
        [self reset];
    }
}

- (void)toggled:(UISwitch *)toggle {
    SGSetEnabled(SGKeyNavbar, toggle.on);
    SGRefreshTabBar();
}

- (void)reset {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.tabbar.reset.alert.title", @"Use Spotify's Tabs")
                                                                  message:SGL(@"settings.tabbar.reset.alert.message", @"Every tab of Spotify's comes back where Spotify put it, the tabs you added go, and no tab is split apart.")
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.reset", @"Reset") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        SGSaveNavbarEditor(@[], @[]);
        [self reload];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

@end

UIViewController *SGNavbarSettingsPage(void) {
    return [SGNavbarPage new];
}
