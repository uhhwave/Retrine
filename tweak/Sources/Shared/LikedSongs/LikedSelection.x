#import "Core/SGCore.h"
#import "TrackActions.inc"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Player/SongMenu.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/AlbumSearch/AlbumSearch.h"
#import "Shared/SongStats/SongPage.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumTracks.h"
#import "Shared/SpotifyMetadata/SGSpotifyCounts.h"
#import "LikedSelection.h"
#import "LikedMarks.h"
#import "Settings/SGLikedColor.h"
#import "LikedSearch.h"
#import "ArtistControls.h"

@interface SGLikedTracks : NSObject
+ (id)playlistModel:(id)controller;
+ (UITextField *)searchFieldIn:(id)controller;
+ (BOOL)isSupplementary:(NSIndexPath *)path inList:(UICollectionView *)list;
+ (id)renderedTrackIn:(UIView *)content disabled:(BOOL *)disabled;
+ (id)legacyTrackIn:(UIView *)view disabled:(BOOL *)disabled;
+ (NSURL *)artistTrackIn:(id)binder row:(NSInteger)row disabled:(BOOL *)disabled;
+ (NSArray *)artistRowsIn:(id)binder;
@end

@protocol SGLikedPlaylistModel <NSObject>
- (NSURL *)playlistURL;
- (NSString *)formatListType;
@end
@interface SPTLikedSongsPlaylistValidator : NSObject
+ (BOOL)isLikedSongsPlaylistWithUrl:(NSURL *)url formatListType:(NSString *)type;
@end

BOOL SGLikedPlaylist(UIViewController *controller) {
    id<SGLikedPlaylistModel> model = [SGLikedTracks playlistModel:controller];
    if (![model respondsToSelector:@selector(playlistURL)] || ![model respondsToSelector:@selector(formatListType)]) return NO;
    NSURL *url = model.playlistURL;
    Class validator = NSClassFromString(@"SPTLikedSongsPlaylistValidator");
    return url && [validator respondsToSelector:@selector(isLikedSongsPlaylistWithUrl:formatListType:)] &&
        [validator isLikedSongsPlaylistWithUrl:url formatListType:model.formatListType];
}

NSString *SGListRowURI(UIScrollView *list, UIView *cell, BOOL *disabled) {
    if (disabled) *disabled = NO;
    NSString *uri;
    if ([list isKindOfClass:UITableView.class]) {
        UITableView *table = (id)list;
        NSIndexPath *path = [table indexPathForCell:(id)cell];
        // CollectionArtistTableViewBinder renders model.tracks in section zero, then albums.
        if (!path || path.section != 0) return nil;
        uri = [SGLikedTracks artistTrackIn:table.dataSource row:path.row disabled:disabled].absoluteString;
    } else {
        if (![cell.accessibilityIdentifier isEqualToString:@"Playlist.ItemCell"]) return nil;
        UICollectionView *collection = (id)list;
        NSIndexPath *path = [collection indexPathForCell:(id)cell];
        if (path && [SGLikedTracks isSupplementary:path inList:collection]) return nil;
        static char selectableKey, menuKey;
        id track = [SGLikedTracks renderedTrackIn:((UICollectionViewCell *)cell).contentView disabled:disabled];
        if (!track) {
            UIView *content = SGFindRemembered(cell, &selectableKey, ^BOOL(UIView *view) {
                return SGClassEndsWith(view.class, @"SelectableContentView");
            });
            if (content) track = [SGLikedTracks legacyTrackIn:content disabled:disabled];
        }
        if (track == NSNull.null) return nil;
        if (track) uri = [track absoluteString];
        else {
            UIView *menu = SGFindIdentifier(cell, SGAlbumQueueButtonPrefix, &menuKey);
            NSString *identifier = [menu.accessibilityIdentifier substringFromIndex:SGAlbumQueueButtonPrefix.length];
            if (identifier.length) uri = [@"spotify:track:" stringByAppendingString:identifier];
        }
    }
    return SGSongMenuCanonicalURI(uri);
}

NSString *SGLikedTrackURI(UIScrollView *list, UIView *cell) {
    NSString *uri = SGListRowURI(list, cell, NULL);
    return SGSpotifyValidURI(uri, @"track") ? uri : nil;
}

static char pageKey, selectionKey, markKey, titleKey, listKey;

@interface SGLikedSelection () <SGEffectiveAccentConsumer>
@property (nonatomic) SGAccentReader accentReader;
@property (nonatomic, weak) UIViewController *page;
@property (nonatomic, weak) UIScrollView *list;
@property (nonatomic, weak) UINavigationItem *navigation;
@property (nonatomic, weak) UINavigationController *artistNavigation;
@property (nonatomic, weak) UIViewController *artistEntry;
@property (nonatomic, strong) SGArtistControls *controls;
@property (nonatomic, strong) SGLikedSearch *search;
@property (nonatomic, weak) UITextField *nativeField;
@property (nonatomic, strong) UIView *originalLeft;
@property (nonatomic) UITextFieldViewMode originalMode;
@property (nonatomic, strong) UIButton *nativeSelect;
@property (nonatomic) BOOL liked;
@property (nonatomic, copy) NSString *album;
@property (nonatomic, copy) NSArray *albumTracks;
@property (nonatomic, copy) dispatch_block_t cancelAlbumLoad;
@property (nonatomic) BOOL artistBindingPending;
@property (nonatomic, strong) UIBarButtonItem *selectButton, *cancelButton, *actions;
@property (nonatomic) BOOL supplementsBack;
@property (nonatomic, strong) SGLikedMarks *choices;
@property (nonatomic, readonly) NSMutableOrderedSet<NSString *> *selected;
@property (nonatomic, strong) NSHashTable<SGLikedMark *> *marks;
- (void)install;
@end

@implementation SGLikedSelection
- (NSMutableOrderedSet<NSString *> *)selected { return self.choices.selected; }
- (BOOL)selecting { return self.choices != nil; }

- (void)installAlbum:(NSString *)uri list:(UICollectionView *)list page:(UIViewController *)page {
    if (self.album && (![self.album isEqual:uri] || self.list != list || self.page != page)) {
        [self.panel dismiss];
        [self uninstall];
        self.selectButton = nil;
        self.albumTracks = nil;
    }
    self.page = page;
    self.list = list;
    self.album = uri;
    self.navigation = page.navigationItem;
    [self install];
}

- (NSString *)uriForCell:(UIView *)cell {
    if (self.panel) {
        NSIndexPath *path = [self.panel.results indexPathForCell:(id)cell];
        NSArray *matches = self.panel.matches;
        return path && path.row < matches.count ? matches[path.row] : nil;
    }
    if (self.album) {
        static char key;
        UIView *row = SGAlbumStreamRow((id)cell, NULL);
        return SGSpotifyTrackFromMenu(SGFindIdentifier(row, SGAlbumQueueButtonPrefix, &key).accessibilityIdentifier);
    }
    return SGLikedTrackURI(self.list, cell);
}

- (void)bindArtistControls {
    UITableView *table = (id)self.list;
    SGArtistControls *controls = table ? SGArtistSearch(table, self.controls) : nil;
    if (controls == self.controls) {
        [controls position];
        return;
    }
    [self.controls detach];
    self.controls = controls;
    [self.controls installOnTable:table page:self.page.viewIfLoaded];
}

- (void)layoutArtistControls {
    if (!self.controls) return;
    [self.controls position];
    if (self.artistBindingPending || SGArtistSearchBound((UITableView *)self.list, self.controls)) return;
    // Replacing tableHeaderView during table layout can reenter layoutSubviews.
    self.artistBindingPending = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGLikedSelection *selection = weakSelf;
        if (!selection.artistBindingPending) return;
        selection.artistBindingPending = NO;
        if (objc_getAssociatedObject(selection.list, &pageKey) == selection &&
            objc_getAssociatedObject(selection.page, &pageKey) == selection)
            [selection bindArtistControls];
    });
}

- (SGLikedRows *)rows {
    NSMutableDictionary *rows = [NSMutableDictionary dictionary];
    if (self.panel) {
        [self.panel.matches enumerateObjectsUsingBlock:^(NSString *uri, NSUInteger index, BOOL *stop) {
            rows[[NSIndexPath indexPathForRow:index inSection:0]] = uri;
        }];
        return rows;
    }
    NSArray *urls;
    if ([self.list isKindOfClass:UITableView.class]) {
        UITableView *table = (id)self.list;
        urls = [SGLikedTracks artistRowsIn:table.dataSource];
    } else {
        UICollectionView *list = (id)self.list;
        for (UICollectionViewCell *cell in list.visibleCells) {
            NSIndexPath *path = [list indexPathForCell:cell];
            NSString *uri = [self uriForCell:cell];
            if (!path || !uri) continue;
            rows[path] = uri;
        }
        return rows;
    }
    [urls enumerateObjectsUsingBlock:^(id url, NSUInteger index, BOOL *stop) {
        if (![url isKindOfClass:NSURL.class]) return;
        NSString *uri = SGLikedValidTrack([url absoluteString]);
        if (uri) rows[[NSIndexPath indexPathForItem:index inSection:0]] = uri;
    }];
    return rows;
}
- (void)showButtons:(NSArray<UIBarButtonItem *> *)buttons {
    UINavigationItem *item = self.navigation;
    NSMutableArray *left = [NSMutableArray array];
    for (UIBarButtonItem *existing in item.leftBarButtonItems) {
        if (existing != self.selectButton && existing != self.cancelButton && existing != self.actions && existing != self.searchButton)
            [left addObject:existing];
    }
    BOOL supplement = self.supplementsBack || (buttons.count && (!left.count || !self.liked));
    if (item.leftItemsSupplementBackButton != supplement) item.leftItemsSupplementBackButton = supplement;
    [left addObjectsFromArray:buttons];
    if (![left isEqualToArray:item.leftBarButtonItems]) item.leftBarButtonItems = left.count ? left : nil;
}

- (void)queryChanged {
    if (self.selecting) [self cancel];
    self.nativeSelect.enabled = self.nativeField.text.length > 0;
}

- (void)installNativeSearch {
    UITextField *field = self.nativeField;
    if (!self.nativeSelect) {
        self.originalLeft = field.leftView;
        self.originalMode = field.leftViewMode;
        UIButton *button = self.nativeSelect = [UIButton buttonWithType:UIButtonTypeSystem];
        button.accessibilityIdentifier = @"Retrine.Tracks.Select";
        button.tintColor = field.textColor;
        [button addTarget:self action:@selector(begin) forControlEvents:UIControlEventTouchUpInside];
        [field addTarget:self action:@selector(queryChanged) forControlEvents:UIControlEventEditingChanged];
    }
    UIButton *button = self.nativeSelect;
    button.enabled = field.text.length > 0;
    button.menu = self.selecting ? self.actions.menu : nil;
    button.showsMenuAsPrimaryAction = self.selecting;
    if (!self.selecting) {
        [button setTitle:nil forState:UIControlStateNormal];
        [button setImage:[UIImage systemImageNamed:@"checkmark.circle"] forState:UIControlStateNormal];
        button.accessibilityLabel = SGL(@"settings.pixie.library.select", @"Select");
        button.frame = CGRectMake(0, 0, 44, 36);
    }
    field.leftView = button;
    field.leftViewMode = UITextFieldViewModeAlways;
}

- (void)install {
    if (self.nativeField) {
        [self installNativeSearch];
        return;
    }
    if (self.liked && !self.choices && !self.search && [self.list isKindOfClass:UICollectionView.class])
        self.search = [[SGLikedSearch alloc] initWithPage:self.page list:(id)self.list selection:self];
    if (!self.selectButton) {
        self.supplementsBack = self.navigation.leftItemsSupplementBackButton;
        self.selectButton = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle"]
                                                             style:UIBarButtonItemStylePlain target:self action:@selector(begin)];
        self.selectButton.accessibilityLabel = SGL(@"settings.pixie.library.select", @"Select");
        self.selectButton.accessibilityIdentifier = @"Retrine.Tracks.Select";
    }
    if (self.selecting) [self showButtons:@[self.cancelButton, self.actions]];
    else if (self.searchButton && SGFlag(SGKeyAlbumSearchButton, NO)) [self showButtons:@[self.searchButton, self.selectButton]];
    else [self showButtons:@[self.selectButton]];
}

- (void)updateCount {
    self.actions.title = [NSString stringWithFormat:@"%lu ▾", (unsigned long)self.selected.count];
    self.actions.accessibilityLabel = [NSString stringWithFormat:SGL(@"liked.selected", @"Selected: %lu"), (unsigned long)self.selected.count];
    if (self.nativeSelect) {
        [self.nativeSelect setImage:nil forState:UIControlStateNormal];
        [self.nativeSelect setTitle:self.actions.title forState:UIControlStateNormal];
        self.nativeSelect.accessibilityLabel = self.actions.accessibilityLabel;
        self.nativeSelect.frame = CGRectMake(0, 0, MAX(44, self.nativeSelect.intrinsicContentSize.width + 12), 36);
        [self.nativeField setNeedsLayout];
    }
}

- (void)observeAccent:(SGAccentReader)reader notification:(NSNotificationName)notification {
    self.accentReader = reader;
}
- (void)begin {
    if (self.selecting) return;
    if (self.panel.results.hidden) [self.panel dismiss];
    else if (self.panel && !self.panel.matches.count) return;
    [NSNotificationCenter.defaultCenter postNotificationName:SGEffectiveAccentRequested object:self];
    if (!self.panel) {
        [self.search detach];
        self.search = nil;
    }
    UIScrollView *list = self.panel.results ?: self.list;
    self.choices = [[SGLikedMarks alloc] initWithList:list];
    self.marks = [NSHashTable weakObjectsHashTable];
    self.cancelButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(cancel)];
    self.cancelButton.accessibilityIdentifier = @"Retrine.Tracks.Cancel";
    __weak typeof(self) weakSelf = self;
    self.choices.rows = ^{ return [weakSelf rows]; };
    self.choices.changed = ^{
        [weakSelf updateCount];
        [weakSelf refresh];
    };
    self.actions = [[UIBarButtonItem alloc] initWithTitle:nil menu:[UIMenu menuWithChildren:@[
        [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
            completion([weakSelf menuActions] ?: @[]);
        }]
    ]]];
    self.actions.accessibilityIdentifier = @"Retrine.Tracks.Actions";
    [self updateCount];
    objc_setAssociatedObject(list, &selectionKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self.panel showSelectionMenu:self.actions.menu];
    [self install];
    [self refresh];
}

- (NSArray *)bulkTracks:(BOOL *)complete {
    *complete = YES;
    if (self.panel) return self.panel.matches;
    if (self.album) return self.albumTracks;
    SGLikedRows *rows = self.rows;
    NSArray *paths = [rows.allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray *uris = [NSMutableArray arrayWithCapacity:paths.count];
    for (NSIndexPath *path in paths) [uris addObject:rows[path]];
    if ([self.list isKindOfClass:UITableView.class]) return uris;
    NSArray *playlist = SGLikedPlaylistURIs((id)self.list, self.page, uris);
    *complete = playlist != nil;
    return playlist ?: uris;
}

- (void)selectAlbum {
    NSString *path = SGSpotifyAlbumMetadataPath(self.album);
    if (!path) { [self failed]; return; }
    __weak typeof(self) weak = self;
    SGLikedMarks *choices = self.choices;
    self.cancelAlbumLoad = SGSpotifyLoadAlbumTracks(path, ^(NSArray *tracks, NSDictionary *metadata) {
        SGLikedSelection *live = weak;
        if (live.choices != choices) return;
        live.cancelAlbumLoad = nil;
        if (!tracks.count) { [live failed]; return; }
        live.albumTracks = tracks;
        [choices selectAll:tracks];
    });
}

- (NSArray *)menuActions {
    if (!self.selecting || self.cancelAlbumLoad) return @[];
    BOOL complete;
    NSArray *uris = [self bulkTracks:&complete];
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    if (self.nativeField) {
        [actions addObject:[UIAction actionWithTitle:SGL(@"common.cancel", @"Cancel") image:[UIImage systemImageNamed:@"xmark"]
            identifier:nil handler:^(UIAction *action) { [weakSelf cancel]; }]];
    }
    if ((!uris && self.album) || (uris.count && ![self.choices allSelected:uris])) {
        NSString *title = complete ? SGL(@"liked.all", @"Select All") : SGL(@"liked.visible", @"Select Visible Songs");
        [actions addObject:[UIAction actionWithTitle:title image:[UIImage systemImageNamed:@"checkmark.circle"]
            identifier:nil handler:^(UIAction *action) {
                BOOL currentComplete = NO;
                NSArray *current = [weakSelf bulkTracks:&currentComplete];
                if (!current && weakSelf.album) [weakSelf selectAlbum];
                else if (currentComplete == complete) [weakSelf.choices selectAll:current];
            }]];
    }
    if (!self.selected.count) return actions;
    [actions addObject:[UIAction actionWithTitle:SGL(@"liked.none", @"Deselect All") image:[UIImage systemImageNamed:@"circle"]
        identifier:nil handler:^(UIAction *action) { [weakSelf.choices deselectAll]; }]];
    UIAction *playlist = [UIAction actionWithTitle:SGL(@"settings.context_menu.quick.add_to_playlist", @"Add to Playlist")
        image:[UIImage systemImageNamed:@"text.badge.plus"] identifier:nil handler:^(UIAction *action) { [weakSelf addToPlaylist]; }];
    UIAction *queue = [UIAction actionWithTitle:SGL(@"settings.album.queue.add", @"Add to Queue")
        image:[UIImage systemImageNamed:@"text.line.last.and.arrowtriangle.forward"] identifier:nil handler:^(UIAction *action) { [weakSelf addToQueue]; }];
    [actions addObjectsFromArray:@[playlist, queue]];
    if (self.liked) {
        UIAction *remove = [UIAction actionWithTitle:SGL(@"liked.remove", @"Remove from Liked Songs")
            image:[UIImage systemImageNamed:@"heart.slash"] identifier:nil handler:^(UIAction *action) { [weakSelf confirmRemoval]; }];
        remove.attributes = UIMenuElementAttributesDestructive;
        [actions addObject:remove];
    } else {
        [actions addObject:[UIAction actionWithTitle:SGL(@"album.search.like", @"Add to Liked Songs")
            image:[UIImage systemImageNamed:@"heart"] identifier:nil handler:^(UIAction *action) { [weakSelf addToLiked]; }]];
    }
    return actions;
}

- (void)end {
    if (self.cancelAlbumLoad) self.cancelAlbumLoad();
    self.cancelAlbumLoad = nil;
    objc_setAssociatedObject(self.panel.results ?: self.list, &selectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (SGLikedMark *mark in self.marks.allObjects) {
        objc_setAssociatedObject(mark.superview, &markKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [mark removeFromSuperview];
    }
    self.marks = nil;
    [self.choices detach];
    self.choices = nil;
    [self.panel showSelectionMenu:nil];
}
- (void)cancel {
    [self end];
    [self install];
}
- (void)uninstall {
    [self end];
    [self.search detach];
    self.search = nil;
    if (self.nativeSelect) {
        [self.nativeField removeTarget:self action:@selector(queryChanged) forControlEvents:UIControlEventEditingChanged];
        if (self.nativeField.leftView == self.nativeSelect) {
            self.nativeField.leftView = self.originalLeft;
            self.nativeField.leftViewMode = self.originalMode;
        }
        self.nativeSelect = nil;
        self.originalLeft = nil;
    }
    [self showButtons:@[]];
}

- (void)matchesChanged {
    if (self.selecting) [self.choices restrictTo:[NSSet setWithArray:self.panel.matches]];
}

- (void)refresh {
    UIScrollView *list = self.panel.results ?: self.list;
    NSArray *cells;
    if ([list isKindOfClass:UITableView.class]) cells = [(UITableView *)list visibleCells];
    else cells = [(UICollectionView *)list visibleCells];
    for (UIView *cell in cells) [self markCell:cell uri:[self uriForCell:cell]];
}

- (void)markCell:(UIView *)cell uri:(NSString *)uri {
    SGLikedMark *mark = objc_getAssociatedObject(cell, &markKey);
    if (!uri) {
        if (mark && (mark.uri || !mark.hidden || mark.selected)) [mark bind:nil selected:NO];
        return;
    }
    if (!mark) {
        mark = [[SGLikedMark alloc] initWithFrame:cell.bounds];
        [mark addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventTouchUpInside];
        [self.marks addObject:mark];
        objc_setAssociatedObject(cell, &markKey, mark, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [cell addSubview:mark];
    }
    BOOL selected = [self.selected containsObject:uri];
    if (![mark.uri isEqualToString:uri]) {
        UIView *title = SGFindIdentifier(cell, @"Track.Row.Content.Title", &titleKey);
        mark.accessibilityLabel = title.accessibilityLabel ?: cell.accessibilityLabel ?: self.selectButton.accessibilityLabel;
    } else if (!mark.hidden && mark.selected == selected &&
               (!selected || [mark.indicator.tintColor isEqual:SGLikedColor(self.accentReader)])) return;
    [mark bind:uri selected:selected];
}

- (void)toggle:(SGLikedMark *)mark {
    if (![mark.uri isEqualToString:[self uriForCell:mark.superview]]) { [self refresh]; return; }
    if (mark.selected) [self.selected removeObject:mark.uri];
    else [self.selected addObject:mark.uri];
    [self refresh];
    [self updateCount];
}

- (void)failed {
    [SGGlassNotice showIn:self.page.viewIfLoaded.window title:SGL(@"liked.failed", @"Couldn’t update the selected songs.")
                       detail:nil symbol:@"exclamationmark.circle"];
}

- (void)addToPlaylist {
    if (SGAddTracksToPlaylist(self.selected.array)) [self cancel];
    else [self failed];
}

- (void)addToQueue {
    UIWindow *window = self.page.viewIfLoaded.window;
    SGLikedMarks *choices = self.choices;
    SGQueueTracksWithConfirmation(self.selected.array, window, ^{
        if (self.choices == choices) [self cancel];
    });
}

- (NSArray *)selectedURLs {
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *uri in self.selected) [urls addObject:[NSURL URLWithString:uri]];
    return urls;
}

- (void)addToLiked {
    SGLikedMarks *choices = self.choices;
    if (!SGAddLikedTracks(self.selectedURLs, ^(BOOL added) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.choices != choices) return;
            if (!added) { [self failed]; return; }
            [self cancel];
            [SGGlassNotice showIn:self.page.viewIfLoaded.window title:SGL(@"liked.added", @"Added to Liked Songs")
                            detail:nil symbol:@"heart.fill"];
        });
    })) [self failed];
}

- (void)confirmRemoval {
    NSString *title = [NSString stringWithFormat:SGL(@"liked.confirm", @"Remove from Liked Songs? (%lu)"), (unsigned long)self.selected.count];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    NSArray *urls = self.selectedURLs;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        if (SGRemoveLikedTracks(urls, ^(BOOL removed) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (removed) [self.panel removeTracks:[urls valueForKey:@"absoluteString"]];
                else [self failed];
            });
        })) [self cancel];
        else [self failed];
    }]];
    SGPresentDark(alert);
    [self.page presentViewController:alert animated:YES completion:nil];
}
@end

static void detach(UIViewController *page) {
    SGLikedSelection *selection = objc_getAssociatedObject(page, &pageKey);
    selection.artistBindingPending = NO;
    if (selection.list) objc_setAssociatedObject(selection.list, &pageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [selection.controls detach];
    [selection uninstall];
    objc_setAssociatedObject(page, &pageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static SGLikedSelection *prepareSelection(UIViewController *page, BOOL artist) {
    SGLikedSelection *selection = objc_getAssociatedObject(page, &pageKey);
    UIScrollView *list = (id)SGFindIdentifier(page.viewIfLoaded, artist ? @"CollectionArtistView.tableView" : @"SPTFreeTierPlaylistTableView", &listKey);
    UITextField *field = nil;
    if (!artist && !list) {
        list = (id)SGFindIdentifier(page.viewIfLoaded, SGLikedSearchListID, &listKey);
        field = [SGLikedTracks searchFieldIn:page];
        if (!field) return nil;
    }
    if (![list isKindOfClass:artist ? UITableView.class : UICollectionView.class]) return nil;
    SGArtistControls *previous = nil;
    if (selection && (selection.list != list || selection.nativeField != field)) {
        previous = selection.controls;
        detach(page);
        selection = nil;
    }
    if (!selection) {
        selection = [SGLikedSelection new];
        selection.page = page;
        selection.list = list;
        selection.nativeField = field;
        selection.controls = previous;
        objc_setAssociatedObject(page, &pageKey, selection, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (artist) {
        UINavigationController *nav = page.navigationController;
        UIViewController *entry = page;
        while (entry.parentViewController && entry.parentViewController != nav) entry = entry.parentViewController;
        selection.artistNavigation = nav;
        selection.artistEntry = entry;
        objc_setAssociatedObject(selection.list, &pageKey, selection, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [selection bindArtistControls];
    }
    return selection;
}

static void attach(UIViewController *page, BOOL artist) {
    UINavigationItem *item = page.navigationController.navigationBar.topItem;
    BOOL liked = artist || SGLikedPlaylist(page);
    if (!liked) {
        id model = [SGLikedTracks playlistModel:page];
        NSString *uri = SGSongMenuCanonicalURI(SGRPageURI(model, @"playlistURL") ?: SGRPageURI(page, @"playlistURL")
            ?: SGRPageURI(page, @"playlistURI") ?: SGRPageURI(page, @"spt_pageURI") ?: SGRPageURI(page, @"URI"));
        if (!SGSpotifyValidURI(uri, @"playlist")) {
            detach(page);
            return;
        }
    }
    SGLikedSelection *selection = prepareSelection(page, artist);
    if ((selection.navigation || selection.nativeSelect) && selection.liked != liked) [selection uninstall];
    selection.liked = liked;
    if (selection.nativeField) {
        [selection install];
        return;
    }
    if (!item) return;
    if (selection.navigation != item) {
        if (selection.navigation) [selection showButtons:@[]];
        selection.selectButton = nil;
        selection.navigation = item;
    }
    [selection install];
}

static BOOL coveredBySheet(UIViewController *page) {
    return page.presentedViewController && !page.isMovingFromParentViewController &&
        !page.isBeingDismissed && !page.navigationController.isBeingDismissed;
}

static void artistDidDisappear(UIViewController *page) {
    SGLikedSelection *selection = objc_getAssociatedObject(page, &pageKey);
    if (!selection || coveredBySheet(page)) return;
    // Spotify removes the whole navigation controller on tab changes. A pop removes its hosted entry.
    UINavigationController *nav = selection.artistNavigation;
    UIViewController *entry = selection.artistEntry;
    if (!entry || ![nav.viewControllers containsObject:entry] || nav.isBeingDismissed || entry.isBeingDismissed || page.isBeingDismissed) {
        detach(page);
        return;
    }
    [selection.controls.field resignFirstResponder];
    if (selection.controls && ![selection.controls matchesTable:(UITableView *)selection.list])
        [selection bindArtistControls];
    if (selection.navigation == entry.navigationItem || selection.navigation == page.navigationItem) {
        if (selection.choices) [selection cancel];
    } else {
        [selection uninstall];
        selection.navigation = nil;
    }
}

SGLikedMarks *SGArtistSelection(UITableView *table) {
    SGLikedSelection *selection = objc_getAssociatedObject(table, &selectionKey);
    return selection.choices;
}

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    attach((id)self, NO);
}
- (void)viewDidDisappear:(BOOL)animated {
    if (!coveredBySheet((id)self)) detach((id)self);
    %orig;
}
%end

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl23FTPSearchViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    attach((id)self, NO);
}
- (void)viewDidDisappear:(BOOL)animated {
    if (!coveredBySheet((id)self)) detach((id)self);
    %orig;
}
%end

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl25FTPCollectionViewDelegate
- (void)collectionView:(UICollectionView *)list willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path {
    %orig;
    SGLikedSelection *selection = objc_getAssociatedObject(list, &selectionKey);
    if (selection.nativeField) [selection markCell:cell uri:[selection uriForCell:cell]];
}
%end

%hook _TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    // The incoming table can draw before the navigation bar belongs to this page.
    prepareSelection((id)self, YES);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    attach((id)self, YES);
}
- (void)viewDidDisappear:(BOOL)animated {
    artistDidDisappear((id)self);
    %orig;
}
%end

%group LikedPlaylist
%hook SGLikedPlaylistList
- (void)layoutSubviews {
    %orig;
    [(SGLikedSelection *)objc_getAssociatedObject(self, &selectionKey) refresh];
}
%end
%end

%group LikedLegacyPlaylist
%hook SGLikedLegacyPlaylistList
- (void)layoutSubviews {
    %orig;
    [(SGLikedSelection *)objc_getAssociatedObject(self, &selectionKey) refresh];
}
%end
%end

%hook SPTTableView
- (void)layoutSubviews {
    %orig;
    [(SGLikedSelection *)objc_getAssociatedObject(self, &pageKey) layoutArtistControls];
    [(SGLikedSelection *)objc_getAssociatedObject(self, &selectionKey) refresh];
}
%end

%ctor {
    Class list = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25FTPPlaylistCollectionView");
    Class legacy = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl32FTPTouchCancellingCollectionView");
    if (list) {
        %init(LikedPlaylist, SGLikedPlaylistList = list);
    }
    if (legacy && legacy != list) {
        %init(LikedLegacyPlaylist, SGLikedLegacyPlaylistList = legacy);
    }
    if (!list && !legacy) SGLog(@"liked songs: no compatible playlist collection view");
    %init;
    SGRequireClasses(@[@"_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController",
                       @"_TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController",
                       @"SPTLikedSongsPlaylistValidator", @"SPTTableView"]);
}
