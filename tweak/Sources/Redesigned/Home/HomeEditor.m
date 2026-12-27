#import "Core/SGCore.h"
#import "Core/SGTopController.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Home.h"
#import "HomeEditor.h"
#import "HomeShortcuts.h"

#pragma mark - persistence & visibility sync

NSArray<NSString *> *SGRHomeStoredSectionOrder(void) {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyHomeSectionOrder];
    return SGRHomeSectionOrderValid(stored) ? stored : @[];
}

void SGRHomeSaveSectionOrder(NSArray<NSString *> *order) {
    if (order.count && SGRHomeSectionOrderValid(order)) {
        [NSUserDefaults.standardUserDefaults setObject:[order copy] forKey:SGRKeyHomeSectionOrder];
    } else {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyHomeSectionOrder];
    }
    [NSNotificationCenter.defaultCenter postNotificationName:SGRHomeShelvesChanged object:nil];
}

BOOL SGRHomeSectionIsShown(NSString *sectionID) {
    if (!sectionID.length) return YES;
    if ([sectionID isEqualToString:SGRHomeSectionIDCustomShortcuts]) return !SGHidden(SGRKeyHomeHideCustomShortcuts);
    if ([sectionID isEqualToString:SGRHomeSectionIDShortcuts]) return !SGHidden(SGRKeyHomeHideShortcuts);
    if ([sectionID isEqualToString:SGRHomeSectionIDDJ]) return !SGHidden(SGRKeyHomeHideDJ);
    return !SGRHomeShelfHidden(sectionID);
}

void SGRHomeSetSectionShown(NSString *sectionID, BOOL shown) {
    if (!sectionID.length) return;
    if ([sectionID isEqualToString:SGRHomeSectionIDCustomShortcuts]) {
        SGSetEnabled(SGRKeyHomeHideCustomShortcuts, !shown);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRHomeCustomShortcutsChanged object:nil];
        [NSNotificationCenter.defaultCenter postNotificationName:SGRHomeShelvesChanged object:nil];
        return;
    }
    if ([sectionID isEqualToString:SGRHomeSectionIDShortcuts]) {
        SGSetEnabled(SGRKeyHomeHideShortcuts, !shown);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRHomeShelvesChanged object:nil];
        return;
    }
    if ([sectionID isEqualToString:SGRHomeSectionIDDJ]) {
        SGSetEnabled(SGRKeyHomeHideDJ, !shown);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRHomeShelvesChanged object:nil];
        return;
    }
    SGRHomeSetShelfShown(sectionID, shown);
}

void SGRHomeResetSections(void) {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyHomeSectionOrder];
    SGSetEnabled(SGRKeyHomeHideCustomShortcuts, NO);
    SGSetEnabled(SGRKeyHomeHideShortcuts, NO);
    SGSetEnabled(SGRKeyHomeHideDJ, NO);
    SGRHomeSetShelfShown(nil, YES);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRHomeCustomShortcutsChanged object:nil];
}

NSArray<NSString *> *SGRHomeEditorSectionIDs(void) {
    NSMutableArray<NSString *> *defaults = [NSMutableArray arrayWithObjects:
        SGRHomeSectionIDCustomShortcuts, SGRHomeSectionIDShortcuts, SGRHomeSectionIDDJ, nil];
    for (NSString *shelf in SGRHomeShelvesSeen()) {
        if (shelf.length && ![defaults containsObject:shelf]) [defaults addObject:shelf];
    }
    return SGRHomeApplySectionOrder(defaults, SGRHomeStoredSectionOrder());
}

static NSString *sectionTitle(NSString *sectionID) {
    if ([sectionID isEqualToString:SGRHomeSectionIDCustomShortcuts])
        return SGL(@"settings.home.section.custom_shortcuts", @"Your custom shortcuts");
    if ([sectionID isEqualToString:SGRHomeSectionIDShortcuts])
        return SGL(@"settings.home.section.spotify_shortcuts", @"Spotify’s shortcuts");
    if ([sectionID isEqualToString:SGRHomeSectionIDDJ])
        return SGL(@"settings.home.dj.title", @"DJ");
    return sectionID;
}

static NSString *sectionSymbol(NSString *sectionID) {
    if ([sectionID isEqualToString:SGRHomeSectionIDCustomShortcuts]) return @"square.grid.2x2";
    if ([sectionID isEqualToString:SGRHomeSectionIDShortcuts]) return @"rectangle.grid.2x2";
    if ([sectionID isEqualToString:SGRHomeSectionIDDJ]) return @"waveform";
    return @"rectangle.stack";
}

#pragma mark - Add Shortcuts picker

@interface SGRHomeAddShortcutController : SGPage
@end

@implementation SGRHomeAddShortcutController {
    NSArray<NSDictionary<NSString *, NSString *> *> *_catalog;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.home.custom_shortcuts.add", @"Add Shortcuts");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _catalog = SGRHomeBuiltInShortcutCatalog();
    SGDressTable(self.tableView);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _catalog = SGRHomeBuiltInShortcutCatalog();
    [self.tableView reloadData];
}

- (BOOL)isShortcutAdded:(NSString *)identifier {
    for (NSDictionary *item in SGRHomeCustomShortcuts()) {
        if ([item[SGRHomeShortcutKeyID] isEqualToString:identifier]) return YES;
    }
    return NO;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (NSInteger)_catalog.count : 1;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    NSString *heading = section == 0
        ? SGL(@"settings.home.custom_shortcuts.builtin.header", @"Retrine & Spotify")
        : SGL(@"settings.home.custom_shortcuts.link.header", @"Custom link");
    return SGSectionHeader(tableView, heading);
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return SGSectionHeaderHeight();
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = SGDequeueCell(tableView, @"addShortcut");
    if (indexPath.section == 0) {
        NSDictionary<NSString *, NSString *> *entry = _catalog[(NSUInteger)indexPath.row];
        NSString *title = entry[SGRHomeShortcutKeyTitle];
        NSString *subtitle = SGRHomeShortcutDisplaySubtitle(entry);
        NSString *symbol = entry[SGRHomeShortcutKeySymbol];
        SGFillCell(cell, title, subtitle, nil, symbol);
        BOOL added = [self isShortcutAdded:entry[SGRHomeShortcutKeyID]];
        if (added) {
            UIImageView *check = SGSymbolView(@"checkmark", 15, UIImageSymbolWeightSemibold, 24);
            check.tintColor = SGAccentMark();
            cell.accessoryView = check;
            cell.accessibilityTraits |= UIAccessibilityTraitSelected;
        } else {
            UIImageView *plus = SGSymbolView(@"plus", 15, UIImageSymbolWeightMedium, 24);
            plus.tintColor = SGGrey();
            cell.accessoryView = plus;
            cell.accessibilityTraits &= ~UIAccessibilityTraitSelected;
        }
        return cell;
    }
    SGFillCell(cell,
               SGL(@"settings.home.custom_shortcuts.custom_link", @"Custom Spotify link"),
               SGL(@"settings.home.custom_shortcuts.custom_link.subtitle", @"Add any spotify: URI or open.spotify.com URL"),
               nil, @"link");
    cell.accessoryView = SGChevronView();
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        NSDictionary<NSString *, NSString *> *entry = _catalog[(NSUInteger)indexPath.row];
        NSString *identifier = entry[SGRHomeShortcutKeyID];
        if ([self isShortcutAdded:identifier]) {
            SGRHomeRemoveCustomShortcutWithID(identifier);
        } else {
            if (!SGRHomeAddCustomShortcut(entry) && SGRHomeCustomShortcuts().count >= SGRHomeMaxCustomShortcuts) {
                SGPresentInformation(self,
                                     SGL(@"settings.home.custom_shortcuts.limit.title", @"Shortcut limit reached"),
                                     SGL(@"settings.home.custom_shortcuts.limit.message", @"Remove an existing shortcut before adding another."));
                return;
            }
        }
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        return;
    }
    [self promptCustomLink];
}

- (void)promptCustomLink {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:SGL(@"settings.home.custom_shortcuts.custom_link", @"Custom Spotify link")
                         message:SGL(@"settings.home.custom_shortcuts.custom_link.prompt", @"Enter a label and a valid spotify: URI or https://open.spotify.com/ URL.")
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = SGL(@"settings.home.custom_shortcuts.label_placeholder", @"Shortcut label");
        field.autocapitalizationType = UITextAutocapitalizationTypeWords;
        field.keyboardAppearance = SGPageKeyboard();
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = SGL(@"settings.home.custom_shortcuts.url_placeholder", @"spotify:... or https://open.spotify.com/...");
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.keyboardType = UIKeyboardTypeURL;
        field.keyboardAppearance = SGPageKeyboard();
    }];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.home.custom_shortcuts.add_button", @"Add") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        SGRHomeAddShortcutController *strongSelf = weakSelf;
        UIAlertController *strongAlert = weakAlert;
        if (!strongSelf || !strongAlert) return;
        NSString *rawTitle = [strongAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *rawURL = strongAlert.textFields.count > 1 ? strongAlert.textFields[1].text : @"";
        NSString *normalized = SGRHomeNormalizeShortcutTarget(rawURL);
        if (!rawTitle.length || !normalized.length) {
            SGPresentInformation(strongSelf,
                                 SGL(@"settings.home.custom_shortcuts.invalid.title", @"Invalid Spotify link"),
                                 SGL(@"settings.home.custom_shortcuts.invalid.message", @"Enter a label and a valid spotify: URI or https://open.spotify.com/ URL."));
            return;
        }
        if (rawTitle.length > 120) rawTitle = [rawTitle substringToIndex:120];
        NSDictionary<NSString *, NSString *> *shortcut = @{
            SGRHomeShortcutKeyID: [@"custom-" stringByAppendingString:NSUUID.UUID.UUIDString.lowercaseString],
            SGRHomeShortcutKeyTitle: rawTitle,
            SGRHomeShortcutKeyTarget: normalized,
            SGRHomeShortcutKeySymbol: SGRHomeSymbolForTarget(normalized),
        };
        if (!SGRHomeAddCustomShortcut(shortcut)) {
            SGPresentInformation(strongSelf,
                                 SGL(@"settings.home.custom_shortcuts.limit.title", @"Shortcut limit reached"),
                                 SGL(@"settings.home.custom_shortcuts.limit.message", @"Remove an existing shortcut before adding another."));
            return;
        }
        [strongSelf.navigationController popViewControllerAnimated:!SGRReduceMotion()];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:!SGRReduceMotion() completion:nil];
}

@end

#pragma mark - Edit Home sheet

@interface SGRHomeEditorController : SGPage
@end

@implementation SGRHomeEditorController {
    NSMutableArray<NSString *> *_sections;
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *_shortcuts;
    NSMutableArray<id> *_observers;
    BOOL _mutating;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.home.edit.title", @"Edit Home");
    _observers = [NSMutableArray array];
    return self;
}

- (void)dealloc {
    for (id observer in _observers) [NSNotificationCenter.defaultCenter removeObserver:observer];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    SGDressTable(self.tableView);
    self.tableView.editing = YES;
    self.tableView.allowsSelectionDuringEditing = YES;

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:SGL(@"settings.home.edit.reset", @"Reset")
                style:UIBarButtonItemStylePlain
               target:self
               action:@selector(confirmReset)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                             target:self
                             action:@selector(closeSheet)];

    [self reloadModel];

    __weak typeof(self) weakSelf = self;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[SGRHomeShelvesChanged, SGRHomeCustomShortcutsChanged]) {
        [_observers addObject:[center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_block_t work = ^{
                SGRHomeEditorController *strongSelf = weakSelf;
                if (!strongSelf || strongSelf->_mutating) return;
                [strongSelf reloadModel];
                [strongSelf.tableView reloadData];
            };
            if (NSThread.isMainThread) work(); else dispatch_async(dispatch_get_main_queue(), work);
        }]];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadModel];
    [self.tableView reloadData];
}

- (void)reloadModel {
    _sections = [SGRHomeEditorSectionIDs() mutableCopy];
    _shortcuts = [SGRHomeCustomShortcuts() mutableCopy];
}

- (void)closeSheet {
    [self dismissViewControllerAnimated:!SGRReduceMotion() completion:nil];
}

- (void)confirmReset {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:SGL(@"settings.home.edit.reset.title", @"Reset sections?")
                         message:SGL(@"settings.home.edit.reset.message", @"Restores the default section order and shows all hidden sections.")
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.home.edit.reset", @"Reset") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        SGRHomeEditorController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf->_mutating = YES;
        SGRHomeResetSections();
        strongSelf->_mutating = NO;
        [strongSelf reloadModel];
        [strongSelf.tableView reloadData];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:!SGRReduceMotion() completion:nil];
}

- (void)sectionSwitchChanged:(UISwitch *)sender {
    NSInteger row = sender.tag;
    if (row < 0 || row >= (NSInteger)_sections.count) return;
    _mutating = YES;
    SGRHomeSetSectionShown(_sections[(NSUInteger)row], sender.on);
    _mutating = NO;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return (NSInteger)_sections.count;
    return (NSInteger)_shortcuts.count + 1;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    NSString *heading = section == 0
        ? SGL(@"settings.home.edit.sections.header", @"Sections")
        : SGL(@"settings.home.custom_shortcuts.header", @"Custom shortcuts");
    return SGSectionHeader(tableView, heading);
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return SGSectionHeaderHeight();
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    NSString *note = section == 0
        ? SGL(@"settings.home.edit.sections.footer", @"Drag to reorder Home sections, or switch sections off to hide them.")
        : SGL(@"settings.home.custom_shortcuts.footer", @"Pin Retrine pages or Spotify links directly to Home.");
    return SGSectionFooter(tableView, note);
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    NSString *note = section == 0
        ? SGL(@"settings.home.edit.sections.footer", @"Drag to reorder Home sections, or switch sections off to hide them.")
        : SGL(@"settings.home.custom_shortcuts.footer", @"Pin Retrine pages or Spotify links directly to Home.");
    return SGSectionFooterHeight(tableView, note);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        UITableViewCell *cell = SGDequeueCell(tableView, @"homeSection");
        NSString *sectionID = _sections[(NSUInteger)indexPath.row];
        NSString *subtitle = nil;
        if ([sectionID isEqualToString:SGRHomeSectionIDCustomShortcuts] && !_shortcuts.count) {
            subtitle = SGL(@"settings.home.section.custom_shortcuts.empty", @"Add shortcuts below to show this section");
        }
        SGFillCell(cell, sectionTitle(sectionID), subtitle, nil, sectionSymbol(sectionID));
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UISwitch *toggle = [cell.editingAccessoryView isKindOfClass:UISwitch.class]
            ? (UISwitch *)cell.editingAccessoryView
            : [UISwitch new];
        toggle.onTintColor = SGAccentFill();
        toggle.tag = indexPath.row;
        toggle.on = SGRHomeSectionIsShown(sectionID);
        toggle.accessibilityLabel = sectionTitle(sectionID);
        [toggle removeTarget:self action:NULL forControlEvents:UIControlEventValueChanged];
        [toggle addTarget:self action:@selector(sectionSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.editingAccessoryView = toggle;
        return cell;
    }
    if ((NSUInteger)indexPath.row < _shortcuts.count) {
        UITableViewCell *cell = SGDequeueCell(tableView, @"customShortcut");
        NSDictionary<NSString *, NSString *> *entry = _shortcuts[(NSUInteger)indexPath.row];
        SGFillCell(cell,
                   entry[SGRHomeShortcutKeyTitle],
                   SGRHomeShortcutDisplaySubtitle(entry),
                   nil,
                   entry[SGRHomeShortcutKeySymbol]);
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.editingAccessoryView = nil;
        return cell;
    }
    UITableViewCell *cell = SGDequeueCell(tableView, @"addShortcutsRow");
    SGFillCell(cell, SGL(@"settings.home.custom_shortcuts.add", @"Add Shortcuts"), nil, SGAccentMark(), @"plus.circle.fill");
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.editingAccessoryView = SGChevronView();
    return cell;
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 1 && (NSUInteger)indexPath.row < _shortcuts.count) {
        return UITableViewCellEditingStyleDelete;
    }
    return UITableViewCellEditingStyleNone;
}

- (BOOL)tableView:(UITableView *)tableView shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == 1 && (NSUInteger)indexPath.row < _shortcuts.count;
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) return YES;
    return (NSUInteger)indexPath.row < _shortcuts.count;
}

- (NSIndexPath *)tableView:(UITableView *)tableView
targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)sourceIndexPath
       toProposedIndexPath:(NSIndexPath *)proposedDestinationIndexPath {
    if (sourceIndexPath.section != proposedDestinationIndexPath.section) {
        NSInteger lastRow = sourceIndexPath.section == 0
            ? MAX(0, (NSInteger)_sections.count - 1)
            : MAX(0, (NSInteger)_shortcuts.count - 1);
        NSInteger clampedRow = proposedDestinationIndexPath.section < sourceIndexPath.section ? 0 : lastRow;
        return [NSIndexPath indexPathForRow:clampedRow inSection:sourceIndexPath.section];
    }
    if (sourceIndexPath.section == 1 && (NSUInteger)proposedDestinationIndexPath.row >= _shortcuts.count) {
        return [NSIndexPath indexPathForRow:MAX(0, (NSInteger)_shortcuts.count - 1) inSection:1];
    }
    return proposedDestinationIndexPath;
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)sourceIndexPath toIndexPath:(NSIndexPath *)destinationIndexPath {
    if ([sourceIndexPath isEqual:destinationIndexPath]) return;
    _mutating = YES;
    if (sourceIndexPath.section == 0) {
        NSString *moved = _sections[(NSUInteger)sourceIndexPath.row];
        [_sections removeObjectAtIndex:(NSUInteger)sourceIndexPath.row];
        [_sections insertObject:moved atIndex:(NSUInteger)destinationIndexPath.row];
        SGRHomeSaveSectionOrder(_sections);
        for (UITableViewCell *cell in tableView.visibleCells) {
            NSIndexPath *path = [tableView indexPathForCell:cell];
            if (path && path.section == 0 && [cell.editingAccessoryView isKindOfClass:UISwitch.class]) {
                cell.editingAccessoryView.tag = path.row;
            }
        }
    } else if (sourceIndexPath.section == 1 &&
               (NSUInteger)sourceIndexPath.row < _shortcuts.count &&
               (NSUInteger)destinationIndexPath.row < _shortcuts.count) {
        NSDictionary *moved = _shortcuts[(NSUInteger)sourceIndexPath.row];
        [_shortcuts removeObjectAtIndex:(NSUInteger)sourceIndexPath.row];
        [_shortcuts insertObject:moved atIndex:(NSUInteger)destinationIndexPath.row];
        SGRHomeSaveCustomShortcuts(_shortcuts);
    }
    _mutating = NO;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete || indexPath.section != 1 ||
        (NSUInteger)indexPath.row >= _shortcuts.count) return;
    _mutating = YES;
    [_shortcuts removeObjectAtIndex:(NSUInteger)indexPath.row];
    SGRHomeSaveCustomShortcuts(_shortcuts);
    _mutating = NO;
    [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
    NSUInteger customIndex = [_sections indexOfObject:SGRHomeSectionIDCustomShortcuts];
    if (customIndex != NSNotFound) {
        [tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:(NSInteger)customIndex inSection:0]]
                         withRowAnimation:UITableViewRowAnimationNone];
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 1 && (NSUInteger)indexPath.row == _shortcuts.count) {
        SGRHomeAddShortcutController *picker = [SGRHomeAddShortcutController new];
        [self.navigationController pushViewController:picker animated:!SGRReduceMotion()];
    }
}

@end

#pragma mark - presentation & runtime bridge

static UINavigationController *makeEditorSheet(void) {
    SGRHomeEditorController *editor = [SGRHomeEditorController new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:editor];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    SGGlassSheet(nav);
    return nav;
}

void SGRHomePresentEditorFromView(UIView *sourceView) {
    if (!NSThread.isMainThread) return;
    UINavigationController *sheet = makeEditorSheet();
    SGPresentAfterMenu(sheet);
}

void SGRHomePresentEditorFromController(UIViewController *owner) {
    if (!NSThread.isMainThread) return;
    UINavigationController *sheet = makeEditorSheet();
    if (!owner || owner.presentedViewController) {
        SGPresentAfterMenu(sheet);
        return;
    }
    SGPresentDark(sheet);
    [owner presentViewController:sheet animated:!SGRReduceMotion() completion:nil];
}

@implementation SGRHomeEditor
+ (void)presentFromView:(UIView *)sourceView {
    SGRHomePresentEditorFromView(sourceView);
}
+ (void)presentFromController:(UIViewController *)owner {
    SGRHomePresentEditorFromController(owner);
}
+ (NSArray<NSNumber *> *)orderedSectionIndicesForIdentities:(NSArray *)identities savedOrder:(NSArray<NSString *> *)savedOrder {
    return SGRHomeOrderedSectionIndices(identities, savedOrder);
}
+ (NSUInteger)customShortcutsSlotIndexForIdentities:(NSArray *)identities savedOrder:(NSArray<NSString *> *)savedOrder {
    return SGRHomeCustomShortcutsSlotIndex(identities, savedOrder);
}
+ (NSArray<NSString *> *)storedSectionOrder {
    return SGRHomeStoredSectionOrder();
}
@end
