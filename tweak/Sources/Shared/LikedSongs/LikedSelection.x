#import "Core/SGCore.h"
#import "TrackActions.inc"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Player/SongMenu.h"
#import "LikedMarks.h"
#import "Settings/SGLikedColor.h"
#import "LikedSearch.h"
#import "ArtistControls.h"

@interface SGLikedTracks : NSObject
+ (id)playlistModel:(id)controller;
+ (id)renderedTrackIn:(UIView *)content;
+ (id)legacyTrackIn:(UIView *)view;
+ (NSURL *)artistTrackIn:(id)binder row:(NSInteger)row;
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

NSString *SGLikedTrackURI(UIScrollView *list, UIView *cell) {
    NSString *uri;
    if ([list isKindOfClass:UITableView.class]) {
        UITableView *table = (id)list;
        NSIndexPath *path = [table indexPathForCell:(id)cell];
        // CollectionArtistTableViewBinder renders model.tracks in section zero, then albums.
        if (!path || path.section != 0) return nil;
        uri = [SGLikedTracks artistTrackIn:table.dataSource row:path.row].absoluteString;
    } else {
        if (![cell.accessibilityIdentifier isEqualToString:@"Playlist.ItemCell"]) return nil;
        static char selectableKey, menuKey;
        id track = [SGLikedTracks renderedTrackIn:((UICollectionViewCell *)cell).contentView];
        if (!track) {
            UIView *content = SGFindRemembered(cell, &selectableKey, ^BOOL(UIView *view) {
                return SGClassEndsWith(view.class, @"SelectableContentView");
            });
            if (content) track = [SGLikedTracks legacyTrackIn:content];
        }
        if (track == NSNull.null) return nil;
        if (track) uri = [track absoluteString];
        else {
            UIView *menu = SGFindIdentifier(cell, SGAlbumQueueButtonPrefix, &menuKey);
            NSString *identifier = [menu.accessibilityIdentifier substringFromIndex:SGAlbumQueueButtonPrefix.length];
            if (identifier.length) uri = [@"spotify:track:" stringByAppendingString:identifier];
        }
    }
    return SGLikedValidTrack(uri);
}

static char pageKey, selectionKey, markKey, titleKey, listKey;

@interface SGLikedSelection : NSObject <SGEffectiveAccentConsumer>
@property (nonatomic) SGAccentReader accentReader;
@property (nonatomic, weak) UIViewController *page;
@property (nonatomic, weak) UIScrollView *list;
@property (nonatomic, weak) UINavigationItem *navigation;
@property (nonatomic, weak) UINavigationController *artistNavigation;
@property (nonatomic, weak) UIViewController *artistEntry;
@property (nonatomic, strong) SGArtistControls *controls;
@property (nonatomic, strong) SGLikedSearch *search;
@property (nonatomic) BOOL artistBindingPending;
@property (nonatomic, strong) UIBarButtonItem *selectButton, *cancelButton, *actions;
@property (nonatomic) BOOL supplementsBack;
@property (nonatomic, strong) SGLikedMarks *choices;
@property (nonatomic, readonly) NSMutableOrderedSet<NSString *> *selected;
@property (nonatomic, strong) NSHashTable<SGLikedMark *> *marks;
- (void)refresh;
- (void)install;
- (void)uninstall;
@end

@implementation SGLikedSelection
- (NSMutableOrderedSet<NSString *> *)selected { return self.choices.selected; }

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
    [self.controls position];
    if (SGArtistSearchBound((UITableView *)self.list, self.controls)) return;
    // Replacing tableHeaderView during table layout can reenter layoutSubviews.
    if (self.artistBindingPending) return;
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
    NSArray *urls;
    if ([self.list isKindOfClass:UITableView.class]) {
        UITableView *table = (id)self.list;
        urls = [SGLikedTracks artistRowsIn:table.dataSource];
    } else {
        UICollectionView *list = (id)self.list;
        for (UICollectionViewCell *cell in list.visibleCells) {
            NSIndexPath *path = [list indexPathForCell:cell];
            NSString *uri = SGLikedTrackURI(list, cell);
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
        if (existing != self.selectButton && existing != self.cancelButton && existing != self.actions)
            [left addObject:existing];
    }
    BOOL supplement = self.supplementsBack || (buttons.count && !left.count);
    if (item.leftItemsSupplementBackButton != supplement) item.leftItemsSupplementBackButton = supplement;
    [left addObjectsFromArray:buttons];
    if (![left isEqualToArray:item.leftBarButtonItems]) item.leftBarButtonItems = left.count ? left : nil;
}

- (void)install {
    if (!self.choices && !self.search && [self.list isKindOfClass:UICollectionView.class])
        self.search = [[SGLikedSearch alloc] initWithPage:self.page list:(id)self.list];
    if (!self.selectButton) {
        self.supplementsBack = self.navigation.leftItemsSupplementBackButton;
        self.selectButton = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle"]
                                                             style:UIBarButtonItemStylePlain target:self action:@selector(begin)];
        self.selectButton.accessibilityLabel = SGL(@"settings.pixie.library.select", @"Select");
    }
    [self showButtons:self.selected ? @[self.cancelButton, self.actions] : @[self.selectButton]];
}

- (void)updateCount {
    self.actions.title = [NSString stringWithFormat:@"%lu ▾", (unsigned long)self.selected.count];
    self.actions.accessibilityLabel = [NSString stringWithFormat:SGL(@"liked.selected", @"Selected: %lu"), (unsigned long)self.selected.count];
}

- (void)observeAccent:(SGAccentReader)reader notification:(NSNotificationName)notification {
    self.accentReader = reader;
}
- (void)begin {
    [NSNotificationCenter.defaultCenter postNotificationName:SGEffectiveAccentRequested object:self];
    [self.search detach];
    self.search = nil;
    self.choices = [[SGLikedMarks alloc] initWithList:self.list];
    self.marks = [NSHashTable weakObjectsHashTable];
    self.cancelButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(cancel)];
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
    [self updateCount];
    objc_setAssociatedObject(self.list, &selectionKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self install];
    [self refresh];
}

- (NSArray *)bulkTracks:(BOOL *)complete {
    SGLikedRows *rows = self.rows;
    NSArray *paths = [rows.allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray *uris = [NSMutableArray arrayWithCapacity:paths.count];
    for (NSIndexPath *path in paths) [uris addObject:rows[path]];
    *complete = YES;
    if ([self.list isKindOfClass:UITableView.class]) return uris;
    NSArray *playlist = SGLikedPlaylistURIs((id)self.list, self.page, uris);
    *complete = playlist != nil;
    return playlist ?: uris;
}

- (NSArray *)menuActions {
    BOOL complete;
    NSArray *uris = [self bulkTracks:&complete];
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    if (uris.count && ![self.choices allSelected:uris]) {
        NSString *title = complete ? SGL(@"liked.all", @"Select All") : SGL(@"liked.visible", @"Select Visible Songs");
        [actions addObject:[UIAction actionWithTitle:title image:[UIImage systemImageNamed:@"checkmark.circle"]
            identifier:nil handler:^(UIAction *action) {
                BOOL currentComplete = NO;
                NSArray *current = [weakSelf bulkTracks:&currentComplete];
                if (currentComplete == complete) [weakSelf.choices selectAll:current];
            }]];
    }
    if (!self.selected.count) return actions;
    [actions addObject:[UIAction actionWithTitle:SGL(@"liked.none", @"Deselect All") image:[UIImage systemImageNamed:@"circle"]
        identifier:nil handler:^(UIAction *action) { [weakSelf.choices deselectAll]; }]];
    UIAction *playlist = [UIAction actionWithTitle:SGL(@"settings.context_menu.quick.add_to_playlist", @"Add to Playlist")
        image:[UIImage systemImageNamed:@"text.badge.plus"] identifier:nil handler:^(UIAction *action) { [weakSelf addToPlaylist]; }];
    UIAction *queue = [UIAction actionWithTitle:SGL(@"settings.album.queue.add", @"Add to Queue")
        image:[UIImage systemImageNamed:@"text.line.last.and.arrowtriangle.forward"] identifier:nil handler:^(UIAction *action) { [weakSelf addToQueue]; }];
    UIAction *remove = [UIAction actionWithTitle:SGL(@"liked.remove", @"Remove from Liked Songs")
        image:[UIImage systemImageNamed:@"heart.slash"] identifier:nil handler:^(UIAction *action) { [weakSelf confirmRemoval]; }];
    remove.attributes = UIMenuElementAttributesDestructive;
    [actions addObjectsFromArray:@[playlist, queue, remove]];
    return actions;
}

- (void)end {
    objc_setAssociatedObject(self.list, &selectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (SGLikedMark *mark in self.marks.allObjects) {
        objc_setAssociatedObject(mark.superview, &markKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [mark removeFromSuperview];
    }
    self.marks = nil;
    [self.choices detach];
    self.choices = nil;
}
- (void)cancel {
    [self end];
    [self install];
}
- (void)uninstall {
    [self.search detach];
    self.search = nil;
    [self end];
    [self showButtons:@[]];
}

- (void)refresh {
    UIScrollView *list = self.list;
    NSArray *cells;
    if ([list isKindOfClass:UITableView.class]) cells = [(UITableView *)list visibleCells];
    else cells = [(UICollectionView *)list visibleCells];
    UIColor *selectionColor = nil;
    for (UIView *cell in cells) {
        SGLikedMark *mark = objc_getAssociatedObject(cell, &markKey);
        NSString *uri = SGLikedTrackURI(list, cell);
        if (!uri) {
            if (mark && (mark.uri || !mark.hidden || mark.selected)) [mark bind:nil selected:NO];
            continue;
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
        } else if (!mark.hidden && mark.selected == selected) {
            if (!selected) continue;
            if (!selectionColor) selectionColor = SGLikedColor(self.accentReader);
            if ([mark.indicator.tintColor isEqual:selectionColor]) continue;
        }
        [mark bind:uri selected:selected];
    }
}

- (void)toggle:(SGLikedMark *)mark {
    if (![mark.uri isEqualToString:SGLikedTrackURI(self.list, mark.superview)]) { [self refresh]; return; }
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
    NSArray *tracks = self.selected.array;
    [self cancel];
    SGQueueTracksWithConfirmation(tracks, window);
}

- (void)confirmRemoval {
    NSString *title = [NSString stringWithFormat:SGL(@"liked.confirm", @"Remove from Liked Songs? (%lu)"), (unsigned long)self.selected.count];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *uri in self.selected) [urls addObject:[NSURL URLWithString:uri]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        if (SGRemoveLikedTracks(urls, ^(BOOL removed) {
            if (!removed) dispatch_async(dispatch_get_main_queue(), ^{ [self failed]; });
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
    if (![list isKindOfClass:artist ? UITableView.class : UICollectionView.class]) return nil;
    SGArtistControls *previous = nil;
    if (selection && selection.list != list) {
        previous = selection.controls;
        detach(page);
        selection = nil;
    }
    if (!selection) {
        selection = [SGLikedSelection new];
        selection.page = page;
        selection.list = list;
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
    if (!item || (!artist && !SGLikedPlaylist(page))) return;
    SGLikedSelection *selection = prepareSelection(page, artist);
    if (selection.navigation != item) {
        if (selection.navigation) [selection showButtons:@[]];
        selection.selectButton = nil;
        selection.navigation = item;
    }
    [selection install];
}

static void artistDidDisappear(UIViewController *page) {
    SGLikedSelection *selection = objc_getAssociatedObject(page, &pageKey);
    if (!selection) return;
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

void SGArtistSelectionChanged(UITableView *table, NSArray<id<SGArtistTrack>> *tracks) {
    SGLikedSelection *selection = objc_getAssociatedObject(table, &selectionKey);
    if (!selection) return;
    NSMutableSet *available = [NSMutableSet set];
    for (id<SGArtistTrack> track in tracks) {
        NSString *uri = SGLikedValidTrack(track.URL.absoluteString);
        if (uri) [available addObject:uri];
    }
    [selection.choices restrictTo:available];
}

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    attach((id)self, NO);
}
- (void)viewDidDisappear:(BOOL)animated {
    detach((id)self);
    %orig;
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
