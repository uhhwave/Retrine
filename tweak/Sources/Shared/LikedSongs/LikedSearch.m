#import "LikedSearch.h"
#import "LikedMarks.h"
#import "ArtistList.h"
#import "Core/SGCore.h"
#import "Shared/Navigation/Links.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

@interface SGLikedTracks : NSObject
+ (NSDictionary<NSString *, NSArray<NSString *> *> *)searchMetadataIn:(id)page source:(id)source;
@end

static BOOL focusNative(UIViewController *page) {
    UISearchController *search = page.navigationItem.searchController;
    if (search && !page.presentedViewController) {
        search.active = YES;
        [search.searchBar.searchTextField becomeFirstResponder];
        return YES;
    }
    UIView *root = page.view;
    UIView *field = SGFirstView(root, ^BOOL(UIView *view) {
        return ([view.accessibilityIdentifier isEqual:@"PL.SearchViewController.SearchBar"] ||
                [view.accessibilityIdentifier isEqual:@"Components.Header.UI.Toolbar.SearchField"]) &&
               SGShownUnder(view, root) && view.userInteractionEnabled && view.alpha > 0 &&
               CGRectIntersectsRect(root.bounds, [view convertRect:view.bounds toView:root]);
    });
    if (!field) return NO;
    UITextField *input = (id)SGFirstView(field, ^BOOL(UIView *view) {
        return [view isKindOfClass:UITextField.class] && [(UITextField *)view isEnabled] && SGShownUnder(view, field);
    });
    if ([input becomeFirstResponder]) return YES;
    if (input) return NO;
    UIControl *button = (id)SGFirstView(field, ^BOOL(UIView *view) {
        if (![view isKindOfClass:UIControl.class] || [view isKindOfClass:UITextField.class]) return NO;
        UIControl *control = (id)view;
        return control.enabled && SGShownUnder(control, field) &&
            (control.allControlEvents & (UIControlEventTouchUpInside | UIControlEventPrimaryActionTriggered));
    });
    if (!button) return [field accessibilityActivate];
    [button sendActionsForControlEvents:(button.allControlEvents & UIControlEventTouchUpInside)
        ? UIControlEventTouchUpInside : UIControlEventPrimaryActionTriggered];
    return YES;
}

@interface SGTrackSearchResults () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, strong) UISearchTextField *field;
@property (nonatomic, strong) UIButton *close;
@property (nonatomic, weak) UIScrollView *overlay, *list;
@property (nonatomic, strong) UITableView *results;
@property (nonatomic, strong) NSLayoutConstraint *collapsed, *expanded, *fieldTop;
@property (nonatomic, copy) NSArray<NSString *> *uris, *matches;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray<NSString *> *> *metadata;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *index;
@property (nonatomic, copy) NSArray<NSString *> *missing;
@property (nonatomic, copy) NSString *query;
@property (nonatomic, copy) SGAlbumTrackPlayback playAlbumTrack;
@property (nonatomic) BOOL partial;
@end

static char albumOffsetContext;
static const CGFloat fieldPadding = 8;
static const CGFloat minimumFieldHeight = 36;

@implementation SGTrackSearchResults
- (void)followAlbumOverlay:(UIScrollView *)overlay list:(UIScrollView *)list {
    self.overlay = overlay;
    self.list = list;
    [overlay addObserver:self forKeyPath:@"contentOffset" options:0 context:&albumOffsetContext];
    [list addObserver:self forKeyPath:@"contentOffset" options:0 context:&albumOffsetContext];
}

- (void)stopFollowingAlbum {
    [_overlay removeObserver:self forKeyPath:@"contentOffset" context:&albumOffsetContext];
    [_list removeObserver:self forKeyPath:@"contentOffset" context:&albumOffsetContext];
    _overlay = _list = nil;
}

- (void)willMoveToSuperview:(UIView *)newSuperview {
    if (!newSuperview) [self stopFollowingAlbum];
    [super willMoveToSuperview:newSuperview];
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &albumOffsetContext) {
        [super observeValueForKeyPath:path ofObject:object change:change context:context];
        return;
    }
    if (!self.collapsed.active) return;
    // PCFF can mirror the list offset in the overlay. Never count the same scroll twice.
    CGFloat distance = MAX(0, MAX(SGSearchScrollDistance(self.overlay), SGSearchScrollDistance(self.list)));
    if (distance >= MAX(minimumFieldHeight, self.field.bounds.size.height) + 2 * fieldPadding) {
        self.hidden = YES;
        [self dismiss];
        return;
    }
    // Keep the clip edge fixed below navigation; the collapsed bottom follows the field.
    self.fieldTop.constant = fieldPadding - distance;
}

- (void)dealloc {
    [self stopFollowingAlbum];
    if (_cancelRequest) _cancelRequest();
}

- (void)dismiss {
    if (!self.userInteractionEnabled) return;
    [self stopFollowingAlbum];
    if (self.cancelRequest) self.cancelRequest();
    self.cancelRequest = nil;
    self.userInteractionEnabled = NO;
    [self.field resignFirstResponder];
    [UIView animateWithDuration:0.18 animations:^{ self.alpha = 0; }
                     completion:^(BOOL finished) { [self removeFromSuperview]; }];
}

- (void)showOn:(UIView *)root playAlbumTrack:(SGAlbumTrackPlayback)play {
    self.playAlbumTrack = play;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
    glass.frame = self.bounds;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    glass.userInteractionEnabled = NO;
    [self addSubview:glass];
    self.accessibilityViewIsModal = YES;
    self.field = [UISearchTextField new];
    self.field.backgroundColor = UIColor.clearColor;
    // Spotify's global green tint reaches subviews that have no tint of their own.
    self.field.textColor = self.field.tintColor = UIColor.labelColor;
    self.field.keyboardAppearance = UIKeyboardAppearanceDark;
    self.field.placeholder = play ? SGL(@"album.search", @"Track title or artist")
                                       : SGL(@"liked.search", @"Title, artist or album");
    self.field.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.field.adjustsFontForContentSizeCategory = YES;
    self.field.delegate = self;
    self.field.autocorrectionType = UITextAutocorrectionTypeNo;
    self.field.clearButtonMode = UITextFieldViewModeAlways;
    [self.field addTarget:self action:@selector(edit) forControlEvents:UIControlEventEditingChanged];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    self.close = close;
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    close.tintColor = UIColor.secondaryLabelColor;
    close.accessibilityLabel = SGL(@"common.cancel", @"Cancel");
    [close addTarget:self action:@selector(dismiss) forControlEvents:UIControlEventTouchUpInside];
    self.results = [UITableView new];
    self.results.backgroundColor = UIColor.clearColor;
    self.results.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.results.dataSource = self;
    self.results.delegate = self;
    self.results.hidden = YES;
    for (UIView *child in @[self.results, self.field, close]) {
        child.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:child];
    }
    self.translatesAutoresizingMaskIntoConstraints = NO;
    // Spotify raises floating controls inside the album template. Keep the panel outside that ordering.
    UIView *host = play ? root.superview : root;
    [host addSubview:self];
    UILayoutGuide *safe = root.safeAreaLayoutGuide;
    self.fieldTop = [self.field.topAnchor constraintEqualToAnchor:self.topAnchor constant:fieldPadding];
    [NSLayoutConstraint activateConstraints:@[
        [self.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:8],
        [self.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8],
        [self.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [self.field.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:12],
        [self.field.trailingAnchor constraintEqualToAnchor:close.leadingAnchor],
        self.fieldTop,
        [self.field.heightAnchor constraintGreaterThanOrEqualToConstant:minimumFieldHeight],
        [close.centerYAnchor constraintEqualToAnchor:self.field.centerYAnchor],
        [close.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [close.widthAnchor constraintEqualToConstant:44],
        [close.heightAnchor constraintEqualToConstant:44],
        [self.results.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [self.results.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [self.results.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
    ]];
    self.collapsed = [self.bottomAnchor constraintEqualToAnchor:self.field.bottomAnchor constant:fieldPadding];
    if (self.overlay || self.list) {
        self.results.tableHeaderView = [UIView new];
        [self.results.topAnchor constraintEqualToAnchor:self.topAnchor].active = YES;
    } else {
        [self.results.topAnchor constraintEqualToAnchor:self.field.bottomAnchor constant:fieldPadding].active = YES;
    }
    self.expanded = [self.bottomAnchor constraintEqualToAnchor:root.keyboardLayoutGuide.topAnchor];
    self.collapsed.active = YES;
    self.alpha = 0;
    [self.field becomeFirstResponder];
    [UIView animateWithDuration:0.2 animations:^{ self.alpha = 1; }];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    UIView *header = self.results.tableHeaderView;
    CGFloat height = self.field.bounds.size.height + 2 * fieldPadding;
    if (header && header.bounds.size.height != height) {
        header.frame = CGRectMake(0, 0, self.bounds.size.width, height);
        self.results.tableHeaderView = header;
    }
    if (header) [self scrollViewDidScroll:self.results];
    self.layer.cornerRadius = self.results.hidden ? self.bounds.size.height / 2 : 16;
}

- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (!self.results.tableHeaderView) return;
    self.field.transform = self.close.transform = CGAffineTransformMakeTranslation(0, -SGSearchScrollDistance(scroll));
}

- (void)setTracks:(NSArray<NSString *> *)uris metadata:(NSDictionary<NSString *, NSArray<NSString *> *> *)metadata {
    self.uris = uris;
    self.metadata = [metadata mutableCopy];
    self.index = [NSMutableDictionary dictionary];
    NSMutableOrderedSet *missing = [NSMutableOrderedSet orderedSet];
    for (NSString *uri in self.uris) {
        NSArray *parts = self.metadata[uri];
        if (parts) self.index[uri] = SGLikedNormalized([parts componentsJoinedByString:@"\n"]);
        if (!parts || [parts containsObject:@""]) [missing addObject:uri];
    }
    self.missing = missing.array;
    if (self.query.length) [self search];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [field resignFirstResponder];
    return YES;
}

- (void)edit {
    if (self.field.markedTextRange || !self.userInteractionEnabled) return;
    self.query = SGLikedNormalized(self.field.text);
    if (!self.query.length) {
        if (!self.playAlbumTrack) { [self dismiss]; return; }
        self.results.hidden = YES;
        self.matches = nil;
        [self.results reloadData];
        self.expanded.active = NO;
        self.collapsed.active = YES;
        [self.field becomeFirstResponder];
    } else {
        self.fieldTop.constant = fieldPadding;
        self.collapsed.active = NO;
        self.expanded.active = YES;
        self.results.hidden = NO;
        [self search];
    }
    if (self.results.tableHeaderView) {
        self.results.contentOffset = CGPointMake(0, -self.results.adjustedContentInset.top);
        [self scrollViewDidScroll:self.results];
    }
}

- (void)search {
    if (self.missing.count && !self.cancelRequest) [self loadFrom:0];
    [self filter];
}

- (void)filter {
    NSMutableArray *matches = [NSMutableArray array];
    for (NSString *uri in self.uris)
        if ([self.index[uri] containsString:self.query]) [matches addObject:uri];
    self.matches = matches;
    [self.results reloadData];
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (self.cancelRequest) return SGL(@"liked.search.loading", @"Searching…");
    if (self.playAlbumTrack && !self.uris) return SGL(@"album.queue.load_failed", @"Spotify could not load the album. Try again.");
    if (self.partial || (!self.playAlbumTrack && (!self.uris.count || self.index.count < self.uris.count)))
        return SGL(@"liked.search.partial", @"Some songs couldn’t be searched.");
    return self.matches.count ? nil : SGL(@"settings.player.queue.no_matches", @"No matching tracks.");
}

- (void)loadFrom:(NSUInteger)start {
    static const NSUInteger tracksPerRequest = 100;
    NSRange range = NSMakeRange(start, MIN(tracksPerRequest, self.missing.count - start));
    NSArray *batch = [self.missing subarrayWithRange:range];
    NSData *body = SGSpotifyExtensionRequest(batch, @[@(SGSpotifyTrackV4)]);
    BOOL includesAlbum = !self.playAlbumTrack;
    __weak typeof(self) weak = self;
    self.cancelRequest = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableDictionary *loaded = [NSMutableDictionary dictionary];
        if (!error && status == 200) SGSpotifyVisitTracks(data, [NSSet setWithArray:batch], ^BOOL(NSString *uri, NSArray *track) {
            enum { name = 2, album = 3, artist = 4 };
            NSString *title = SGPBText(SGPBFirst(track, name));
            if (!title.length) return NO;
            NSMutableArray *artists = [NSMutableArray array];
            for (SGPBField *field in SGTrackFields(track, artist, 2)) {
                NSString *credit = SGPBText(SGPBFirst(SGPBParse(field.payload), name));
                if (credit.length) [artists addObject:credit];
            }
            NSString *credits = [artists componentsJoinedByString:@", "];
            loaded[uri] = includesAlbum ? @[title, credits, SGPBText(SGPBFirst(SGTrackMessage(track, album), name)) ?: @""]
                                        : @[title, credits];
            return NO;
        });
        dispatch_async(dispatch_get_main_queue(), ^{
            SGTrackSearchResults *live = weak;
            if (!live.cancelRequest) return;
            live.cancelRequest = nil;
            if (loaded.count < batch.count) live.partial = YES;
            for (NSString *uri in loaded) {
                live.metadata[uri] = loaded[uri];
                if (!includesAlbum && ![loaded[uri][1] length]) live.partial = YES;
                live.index[uri] = SGLikedNormalized([loaded[uri] componentsJoinedByString:@"\n"]);
            }
            if (!error && status == 200 && NSMaxRange(range) < live.missing.count) [live loadFrom:NSMaxRange(range)];
            else live.missing = nil;
            [live filter];
        });
    });
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.matches.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"song"] ?:
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"song"];
    NSString *uri = self.matches[path.row];
    NSArray *parts = self.metadata[uri];
    if (self.albumMenu) {
        __weak typeof(self) weak = self;
        UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
        [more setImage:[UIImage systemImageNamed:@"ellipsis"] forState:UIControlStateNormal];
        more.showsMenuAsPrimaryAction = YES;
        more.menu = [UIMenu menuWithChildren:@[[UIDeferredMenuElement elementWithUncachedProvider:^(void (^complete)(NSArray<UIMenuElement *> *)) {
            SGTrackSearchResults *panel = weak;
            [panel.field resignFirstResponder];
            complete(panel.userInteractionEnabled ? panel.albumMenu(uri) : @[]);
        }]]];
        more.frame = CGRectMake(0, 0, 44, 44);
        more.tintColor = UIColor.labelColor;
        more.accessibilityLabel = SGL(@"settings.album.hide.more.title", @"More options");
        cell.accessoryView = more;
    }
    cell.backgroundColor = UIColor.clearColor;
    cell.textLabel.adjustsFontForContentSizeCategory = cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.numberOfLines = cell.detailTextLabel.numberOfLines = 0;
    cell.textLabel.text = parts[0];
    cell.detailTextLabel.text = !self.playAlbumTrack && [parts[2] length] ? [NSString stringWithFormat:@"%@ · %@", parts[1], parts[2]] : parts[1];
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSURL *selected = [NSURL URLWithString:self.matches[path.row]];
    if (self.playAlbumTrack ? self.playAlbumTrack(self.uris, selected) : SGOpenSpotifyURI(selected)) [self dismiss];
}
@end

@implementation SGLikedSearch {
    __weak UIViewController *_page;
    __weak UICollectionView *_list;
    __weak SGTrackSearchResults *_panel;
}
- (instancetype)initWithPage:(UIViewController *)page list:(UICollectionView *)list {
    if (!(self = [super init])) return nil;
    _page = page;
    _list = list;
    [list.panGestureRecognizer addTarget:self action:@selector(pan:)];
    return self;
}
- (void)pan:(UIPanGestureRecognizer *)pan {
    UICollectionView *list = _list;
    UIViewController *page = _page;
    if (pan.state != UIGestureRecognizerStateEnded || _panel.superview || !page.viewIfLoaded.window ||
        -list.contentOffset.y - list.adjustedContentInset.top < SGTrackSearchPullDistance ||
        !SGEnabled(SGKeyLikedPullSearch) || focusNative(page)) return;
    SGTrackSearchResults *panel = [SGTrackSearchResults new];
    _panel = panel;
    [panel showOn:page.view playAlbumTrack:nil];
    [panel setTracks:SGLikedPlaylistURIs(list, page, @[]) metadata:[SGLikedTracks searchMetadataIn:page source:list.dataSource]];
}
- (void)detach {
    [_list.panGestureRecognizer removeTarget:self action:@selector(pan:)];
    [_panel dismiss];
}
@end
