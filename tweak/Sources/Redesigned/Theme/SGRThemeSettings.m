#import "SGRTheme.h"
#import "Core/SGLocalize.h"
#import "Core/SGVisualMode.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Navbar/BarTint.h"

static NSString *presetTitle(NSDictionary *preset) {
    if (preset[@"name"]) return preset[@"name"];
    if ([preset[@"id"] isEqual:SGRThemeLight]) return SGL(@"settings.theme.light", @"Light");
    if ([preset[@"id"] isEqual:SGRThemeArtwork]) return SGL(@"settings.theme.artwork", @"Artwork tint");
    return SGL(@"settings.theme.dark", @"Default dark");
}

static NSArray *roleTitles(void) {
    return @[SGL(@"settings.theme.canvas", @"Background"), SGL(@"settings.theme.card", @"Card"),
        SGL(@"settings.theme.primary", @"Primary text"), SGL(@"settings.theme.secondary", @"Secondary text"),
        SGL(@"settings.appearance.accent.header", @"Accent"), SGL(@"settings.appearance.glass_tint.title", @"Glass tint")];
}

static NSArray *pageTitles(void) {
    return @[SGL(@"settings.theme.base", @"All pages"), SGL(@"settings.home.title", @"Home"),
        SGL(@"settings.library.title", @"Library"), SGL(@"settings.theme.detail", @"Detail pages"),
        SGL(@"settings.player.title", @"Player")];
}

typedef NS_ENUM(NSInteger, ThemeSection) { Automatic, Presets, Manage, Colors, Reset, SectionCount };

static NSString *appearanceTitle(NSInteger row) {
    return row == 1 ? SGL(@"settings.theme.when_light", @"When light") : SGL(@"settings.theme.when_dark", @"When dark");
}

static NSString *appearanceKey(NSInteger row) { return row == 1 ? SGRThemeLight : SGRThemeDark; }

@interface SGRThemeSettings : SGPage
@end

@implementation SGRThemeSettings {
    NSArray<NSDictionary *> *_presets;
    NSDictionary *_active, *_pair;
    NSInteger _pageIndex;
    SGRThemePalette *_preview;
    UIView *_banner, *_card;
    UILabel *_name;
    UIButton *_scope;
    UIImageView *_symbol;
}

- (NSString *)pageKey { return _pageIndex ? SGRThemePages[_pageIndex - 1] : nil; }

- (void)viewDidLoad {
    [super viewDidLoad];
    _banner = [UIView new];
    _card = [UIView new];
    _card.layer.cornerRadius = 16;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _name = [UILabel new];
    _name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    _name.adjustsFontForContentSizeCategory = YES;
    _scope = [UIButton buttonWithType:UIButtonTypeSystem];
    _scope.showsMenuAsPrimaryAction = YES;
    _scope.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    _scope.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    _scope.titleLabel.adjustsFontForContentSizeCategory = YES;
    _symbol = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note"]];
    _symbol.contentMode = UIViewContentModeCenter;
    _symbol.layer.cornerRadius = 12;
    [_card addSubview:_symbol];
    [_card addSubview:_name];
    [_card addSubview:_scope];
    [_banner addSubview:_card];
    [self.tableView addSubview:_banner];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGRThemeStored object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGPageThemeDidChange object:nil];
    [self refresh:nil];
}

- (void)refresh:(NSNotification *)note {
    NSDictionary *document = SGRThemeDocument();
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *key in SGRThemeTemplates) [items addObject:SGRThemePreset(key)];
    [items addObjectsFromArray:document[@"custom"]];
    _presets = items;
    _pair = [document[@"active"] isEqual:SGRThemeAutomatic] ? document[@"pair"] : nil;
    NSString *selection = SGRThemeSelection(document);
    if (![_active[@"id"] isEqual:selection]) _pageIndex = 0;
    _active = SGRThemePreset(selection);
    _preview = SGRThemePreview(self.pageKey);
    _banner.backgroundColor = _preview.canvas;
    _card.backgroundColor = _preview.card;
    _symbol.backgroundColor = _preview.glass;
    _symbol.tintColor = _preview.accent;
    _name.textColor = _preview.primary;
    _name.text = presetTitle(_active);
    _scope.tintColor = _preview.secondary;
    [_scope setTitle:pageTitles()[_pageIndex] forState:UIControlStateNormal];
    _scope.enabled = _active[@"name"] != nil;
    [_scope setImage:_scope.enabled ? [UIImage systemImageNamed:@"chevron.down"] : nil forState:UIControlStateNormal];
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weak = self;
    for (NSString *title in pageTitles()) {
        NSInteger index = actions.count;
        UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *choice) {
            SGRThemeSettings *page = weak;
            if (!page) return;
            page->_pageIndex = index;
            [page refresh:nil];
        }];
        action.state = index == _pageIndex ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:action];
    }
    _scope.menu = [UIMenu menuWithChildren:actions];
    [self.tableView reloadData];
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UITableView *table = self.tableView;
    CGFloat title = ceil(_name.font.lineHeight), scope = MAX(44, ceil(_scope.titleLabel.font.lineHeight));
    CGFloat height = title + scope + 16;
    _card.frame = CGRectMake(table.layoutMargins.left, 8, table.layoutMarginsGuide.layoutFrame.size.width, height);
    _symbol.frame = CGRectMake(12, (height - 44) / 2, 44, 44);
    CGFloat width = MAX(0, _card.bounds.size.width - 80);
    _name.frame = CGRectMake(68, 12, width, title);
    _scope.frame = CGRectMake(68, 12 + title, width, scope);
    SGPositionPinnedPreview(table, _banner, height + 16);
    SGInsetForBars(table);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return SectionCount; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case Automatic: return _pair ? 3 : 1;
        case Presets: return _presets.count;
        case Manage: return _active[@"name"] ? 3 : 1;
        case Colors: return _active[@"name"] ? SGRThemeRoles.count : 0;
        case Reset: return _active[@"name"] ? 2 : 1;
        default: return 0;
    }
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    SGVisualMode mode = SGCurrentVisualMode();
    if (section == Presets && mode != SGModeNormal) {
        NSString *title = SGModeFilmStyle(mode) ? SGModeCinema(mode)->film : SGClassicModeTitles()[mode];
        return [NSString stringWithFormat:SGL(@"settings.theme.mode_active", @"%@ is active. Switch to Normal and restart Spotify to use your saved theme."), title];
    }
    if (section == Manage && _presets.count == SGRThemeLimit + SGRThemeTemplates.count)
        return SGL(@"settings.theme.limit", @"Delete a custom theme before creating another.");
    if (section == Colors && _active[@"name"])
        return SGL(@"settings.theme.hint", @"Choose a page in the preview. Swipe a color to inherit it. Colors adjust for contrast.");
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"theme");
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.userInteractionEnabled = YES;
    if (path.section == Automatic) {
        if (path.row) {
            SGFillCell(cell, appearanceTitle(path.row), presetTitle(SGRThemePreset(_pair[appearanceKey(path.row)])),
                       nil, path.row == 1 ? @"sun.max" : @"moon");
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            SGFillCell(cell, SGL(@"settings.theme.automatic", @"Automatic"), nil, nil, @"circle.lefthalf.filled");
            if (_pair) {
                cell.accessoryType = UITableViewCellAccessoryCheckmark;
                cell.tintColor = SGAccentMark();
            }
        }
    } else if (path.section == Presets) {
        NSDictionary *preset = _presets[path.row];
        SGFillCell(cell, presetTitle(preset), nil, nil, nil);
        if (!_pair && [preset[@"id"] isEqual:_active[@"id"]]) {
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
            cell.tintColor = SGAccentMark();
        }
    } else if (path.section == Manage) {
        NSArray *titles = @[SGL(@"settings.theme.duplicate", @"Duplicate theme"), SGL(@"settings.theme.rename", @"Rename theme"),
            SGL(@"settings.theme.delete", @"Delete theme")];
        BOOL full = path.row == 0 && _presets.count == SGRThemeLimit + SGRThemeTemplates.count;
        cell.userInteractionEnabled = !full;
        SGFillCell(cell, titles[path.row], nil, full ? SGGrey() : path.row == 2 ? SGRed() : nil,
                   (@[@"plus.square.on.square", @"pencil", @"trash"])[path.row]);
    } else if (path.section == Colors) {
        NSString *role = SGRThemeRoles[path.row];
        NSInteger rgb = _preview.requested[role].integerValue;
        BOOL inherited = _pageIndex && !_active[@"pages"][self.pageKey][role];
        SGFillCell(cell, roleTitles()[path.row], inherited ? SGL(@"settings.theme.inherit", @"Inherit") :
            [NSString stringWithFormat:@"#%06lX", (long)rgb], nil, nil);
        cell.accessoryView = SGRBarTintSwatch(rgb);
    } else {
        NSString *reset = _pageIndex ? SGL(@"settings.theme.reset_page", @"Reset page colors") :
            SGL(@"settings.theme.reset_template", @"Restore original theme colors");
        SGFillCell(cell, path.row || !_active[@"name"] ? SGL(@"settings.theme.reset_dark", @"Return to default dark") : reset,
                   nil, nil, @"arrow.counterclockwise");
    }
    return cell;
}

- (void)manage:(NSInteger)row {
    NSString *identifier = _active[@"id"];
    BOOL deleting = row == 2;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:deleting ?
        SGL(@"settings.theme.confirm", @"Delete this theme?") : SGL(@"settings.theme.name", @"Theme name")
        message:deleting ? presetTitle(_active) : nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    if (deleting) {
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.delete", @"Delete") style:UIAlertActionStyleDestructive
            handler:^(UIAlertAction *action) { SGRThemeDelete(identifier); }]];
    } else {
        __weak UIAlertController *weakAlert = alert;
        UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *action) {
                NSString *name = weakAlert.textFields.firstObject.text;
                if (row) SGRThemeRename(identifier, name);
                else SGRThemeDuplicate(identifier, name);
            }];
        save.enabled = row != 0;
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
            if (row) field.text = self->_active[@"name"];
            else field.placeholder = presetTitle(self->_active);
            [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
                save.enabled = SGRThemeValidName(weakAlert.textFields.firstObject.text);
            }] forControlEvents:UIControlEventEditingChanged];
        }];
        [alert addAction:save];
    }
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)chooseAppearance:(NSIndexPath *)path {
    NSString *key = appearanceKey(path.row);
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:appearanceTitle(path.row)
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *preset in _presets) {
        NSString *identifier = preset[@"id"];
        UIAlertAction *action = [UIAlertAction actionWithTitle:presetTitle(preset) style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *choice) { SGRThemeSetChoice(key, identifier); }];
        [sheet addAction:action];
        if ([_pair[key] isEqual:identifier]) sheet.preferredAction = action;
    }
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.tableView;
    sheet.popoverPresentationController.sourceRect = [self.tableView rectForRowAtIndexPath:path];
    SGPresentDark(sheet);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSString *identifier = _active[@"id"], *page = self.pageKey;
    if (path.section == Automatic) {
        if (path.row) [self chooseAppearance:path];
        else SGRThemeSelect(_pair ? identifier : SGRThemeAutomatic);
    } else if (path.section == Presets) SGRThemeSelect(_presets[path.row][@"id"]);
    else if (path.section == Manage) [self manage:path.row];
    else if (path.section == Colors) {
        NSString *role = SGRThemeRoles[path.row];
        SGPickColor(roleTitles()[path.row], _preview.requested[role].integerValue, ^(NSInteger rgb) {
            SGRThemeSetColor(identifier, page, role, @(rgb));
        });
    } else if (path.row || !_active[@"name"]) SGRThemeSelect(SGRThemeDark);
    else SGRThemeReset(identifier, page);
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section != Colors) return nil;
    NSString *identifier = _active[@"id"], *page = self.pageKey, *role = SGRThemeRoles[path.row];
    if (!(page ? _active[@"pages"][page] : _active[@"roles"])[role]) return nil;
    UIContextualAction *inherit = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
        title:SGL(@"settings.theme.inherit", @"Inherit") handler:^(UIContextualAction *action, UIView *source, void (^finish)(BOOL)) {
            finish(SGRThemeSetColor(identifier, page, role, nil));
        }];
    return [UISwipeActionsConfiguration configurationWithActions:@[inherit]];
}
@end

UIViewController *SGRThemeSettingsPage(void) {
    SGRThemeSettings *settings = [[SGRThemeSettings alloc] initWithStyle:UITableViewStyleInsetGrouped];
    settings.title = SGL(@"settings.theme.title", @"Theme");
    return settings;
}
