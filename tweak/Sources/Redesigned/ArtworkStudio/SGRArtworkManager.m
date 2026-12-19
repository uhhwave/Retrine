#import "SGRArtworkStudio.h"
#import "Shared/ArtworkManager/SGArtworkItems.h"
#import "Shared/ArtworkManager/SGFolderCovers.h"
#import "Shared/AnimatedArtwork/SGArtistLogos.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGPage.h"
#import "Redesigned/Kit/SGRTokens.h"

static NSArray *filters(void) {
    return @[SGL(@"studio.all", @"All"), SGL(@"settings.mod.storage.covers", @"Custom album covers"),
        SGL(@"studio.album_logos", @"Custom album logos"), SGL(@"settings.mod.storage.logos", @"Custom artist logos"),
        SGL(@"studio.folder_covers", @"Custom folder covers")];
}
@interface SGRArtworkList : SGPage <UISearchBarDelegate>
@property (nonatomic) SGArtworkKind filter;
@end
@implementation SGRArtworkList {
    NSArray<SGArtworkItem *> *_items, *_visible;
    SGArtworkKind _filter;
    UISearchBar *_search;
    BOOL _reloadQueued;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"studio.title", @"Cover & Logo Studio");
    _search = [UISearchBar new];
    _search.delegate = self;
    _search.placeholder = SGL(@"studio.search", @"Title, artist, URI or effect");
    _search.searchBarStyle = UISearchBarStyleMinimal;
    _search.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [_search sizeToFit];
    self.tableView.tableHeaderView = _search;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.allowsMultipleSelectionDuringEditing = YES;
    for (NSString *name in @[SGAlbumCoverChanged, SGArtistLogosDidChangeNotification, SGArtworkStudioChanged, SGFolderCoverChanged])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:name object:nil];
    [self reload];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}
- (void)changed:(NSNotification *)note {
    if (_reloadQueued) return;
    _reloadQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_reloadQueued = NO;
        [self reload];
    });
}
- (void)reload {
    NSError *error = nil;
    _items = SGArtworkItems(&error);
    if (error) {
        _visible = @[];
        [self.tableView reloadData];
        [self empty:error.localizedDescription];
    } else [self filterItems];
}
- (void)empty:(NSString *)message {
    UILabel *label = [UILabel new];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = UIColor.secondaryLabelColor;
    label.text = message;
    self.tableView.backgroundView = label;
}
- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText { [self filterItems]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; }
- (void)filterItems {
    if (!_items) return;
    NSString *query = [_search.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *matches = [NSMutableArray array];
    for (SGArtworkItem *item in _items) if ([item matches:query filter:_filter]) [matches addObject:item];
    _visible = matches;
    if (self.editing) [self setEditing:NO animated:NO];
    [self.tableView reloadData];
    if (_visible.count) self.tableView.backgroundView = nil;
    else [self empty:_items.count ? SGL(@"studio.no_matches", @"No matching artwork") :
        SGL(@"studio.empty", @"Hold an album cover or artist name to add artwork.")];
    [self buttons];
}
- (void)buttons {
    if (self.editing) {
        UIBarButtonItem *trash = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemTrash
            target:self action:@selector(deleteSelected)];
        trash.enabled = self.tableView.indexPathsForSelectedRows.count > 0;
        self.navigationItem.rightBarButtonItems = @[self.editButtonItem, trash];
        return;
    }
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weak = self;
    [filters() enumerateObjectsUsingBlock:^(NSString *title, NSUInteger index, BOOL *stop) {
        UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *sender) {
            SGRArtworkList *list = weak;
            if (!list) return;
            list->_filter = index;
            [list filterItems];
        }];
        if (index == self->_filter) action.state = UIMenuElementStateOn;
        [actions addObject:action];
    }];
    UIImage *icon = [UIImage systemImageNamed:_filter ? @"line.3.horizontal.decrease.circle.fill" : @"line.3.horizontal.decrease.circle"];
    UIBarButtonItem *filter = [[UIBarButtonItem alloc] initWithImage:icon menu:[UIMenu menuWithChildren:actions]];
    filter.accessibilityLabel = filters()[_filter];
    self.editButtonItem.enabled = _visible.count > 0;
    self.navigationItem.rightBarButtonItems = @[self.editButtonItem, filter];
}
- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    [super setEditing:editing animated:animated];
    [self buttons];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _visible.count; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return _visible.count ? [NSString stringWithFormat:@"%@ · %lu", filters()[_filter], (unsigned long)_visible.count] : nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"artwork"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"artwork"];
    SGArtworkItem *item = _visible[path.row];
    UIListContentConfiguration *content = cell.defaultContentConfiguration;
    content.text = item.title;
    content.textProperties.numberOfLines = 1;
    NSString *artist = item.artist.length && ![item.artist isEqual:item.title] ? [item.artist stringByAppendingString:@"\n"] : @"";
    BOOL folder = item.kind == SGArtworkFolder;
    content.secondaryText = folder ? filters()[item.kind] :
        [NSString stringWithFormat:@"%@%@ · %@", artist, filters()[item.kind], SGArtworkEffectName(item.design.effect)];
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.image = [UIImage systemImageNamed:folder ? @"folder" : item.kind == SGArtworkCover ? @"opticaldisc" : @"signature"];
    content.imageProperties.reservedLayoutSize = CGSizeMake(56,56);
    content.imageProperties.maximumSize = CGSizeMake(56,56);
    content.imageProperties.cornerRadius = 8;
    cell.contentConfiguration = content;
    cell.accessoryType = folder ? UITableViewCellAccessoryNone : UITableViewCellAccessoryDisclosureIndicator;
    __weak typeof(self) weak = self;
    __weak UITableViewCell *target = cell;
    [item thumbnailWithAccent:SGRAccent() done:^(UIImage *image) {
        SGRArtworkList *list = weak;
        if (!image || !target || !list || path.row >= list->_visible.count || list->_visible[path.row] != item ||
            ![[list.tableView indexPathForCell:target] isEqual:path]) return;
        content.image = image;
        target.contentConfiguration = content;
    }];
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    if (self.editing) { [self buttons]; return; }
    [table deselectRowAtIndexPath:path animated:YES];
    SGArtworkItem *item = _visible[path.row];
    [_search resignFirstResponder];
    if (item.kind == SGArtworkFolder) return;
    if (item.kind == SGArtworkArtistLogo) SGREditSavedArtistLogo(self, item.uri, item.title);
    else SGROpenAlbumStudio(self, item.uri, item.title, item.artist, item.kind);
}
- (void)tableView:(UITableView *)table didDeselectRowAtIndexPath:(NSIndexPath *)path {
    if (self.editing) [self buttons];
}
- (void)deleteSelected {
    NSMutableArray *selected = [NSMutableArray array];
    for (NSIndexPath *path in self.tableView.indexPathsForSelectedRows) [selected addObject:_visible[path.row]];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:
        [NSString stringWithFormat:SGL(@"studio.confirm", @"Delete selected artwork (%lu)?"), (unsigned long)selected.count]
        message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.delete", @"Delete") style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) { [self deleteItems:selected]; }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)deleteItems:(NSArray *)items {
    NSError *error = nil;
    if (!SGArtworkDelete(items, &error)) SGPresentInformation(self, self.title, error.localizedDescription);
    [self changed:nil];
}
- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style == UITableViewCellEditingStyleDelete) [self deleteItems:@[_visible[path.row]]];
}
@end
UIViewController *SGRArtworkManager(void) {
    return [[SGRArtworkList alloc] initWithStyle:UITableViewStyleInsetGrouped];
}
UIViewController *SGRFolderCoverManager(void) {
    SGRArtworkList *list = (id)SGRArtworkManager();
    list.filter = SGArtworkFolder;
    return list;
}
