#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Navigation/Links.h"
#import "Shared/LikedSongs/TrackActions.inc"
#import "Shared/LocalFiles/LocalMusicPages.h"
#import "Shared/LocalFiles/LocalMusicStore.h"
#import "Shared/SpotifyMetadata/SGSpotifyReleases.h"
#import "Shared/SpotifyMetadata/SGSpotifyDiscography.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Artist.h"
#import "ArtistArtwork.h"
#import "ArtistDiscography.h"
#import "ArtistHiddenReleases.h"
#import "ArtistReleaseOverrides.h"
#import "ReleaseCard.h"

static const NSUInteger searchTrackLimit = 240, trackBatchSize = 30, searchRequestLimit = 24;
typedef NS_ENUM(NSUInteger, ReleaseKind) { Latest = SGAlbums - 1, Albums = SGAlbums, Singles = SGSingles, Compilations = SGCompilations, Mixtapes };

@interface SGRDiscRecord : SGSpotifyRelease
@property (nonatomic, strong) SGLocalMusicGroup *local;
@property (nonatomic, copy) NSString *year, *searchText;
@property (nonatomic) ReleaseKind shelf;
- (BOOL)hiddenBy:(NSSet *)hidden;
@end
@implementation SGRDiscRecord
- (BOOL)hiddenBy:(NSSet *)hidden {
    return [hidden containsObject:self.uri] || (self.featured && [hidden intersectsSet:self.editions]);
}
@end

static NSString *localTitle(NSString *name) {
    return name.length ? name : SGL(@"settings.pixie.album.unknown", @"Unknown album");
}

@interface SGRLocalAlbumPicker : UITableViewController
@property (nonatomic, copy) NSString *artist;
@end

@implementation SGRLocalAlbumPicker {
    NSArray<NSString *> *_ids;
    NSDictionary<NSString *, SGLocalMusicGroup *> *_groups;
    NSSet *_linked;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"settings.artist.disc.link", @"Link local albums");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(close)];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(rebuild)
        name:SGLocalMusicIndexDidChangeNotification object:SGLocalMusicStore.sharedStore];
    [self rebuild];
    [SGLocalMusicStore.sharedStore reload];
}
- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)rebuild {
    SGLocalMusicIndex *index = SGLocalMusicStore.sharedStore.index;
    NSMutableDictionary *groups = [NSMutableDictionary dictionary];
    NSMutableOrderedSet *ids = [NSMutableOrderedSet orderedSet];
    for (SGLocalMusicGroup *group in index.albums) {
        NSString *uri = SGRLocalAlbumID(group.key);
        if (!uri) continue;
        groups[uri] = group;
        [ids addObject:uri];
    }
    NSArray *links = SGRArtistReleaseOverrides(_artist)[@"local"] ?: @[];
    _linked = [NSSet setWithArray:links];
    [ids addObjectsFromArray:links];
    _ids = ids.array;
    _groups = groups;
    [self.tableView reloadData];
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (_ids.count) return nil;
    return SGLocalMusicStore.sharedStore.index ? SGL(@"settings.localmusic.empty", @"No imported files")
        : SGL(@"settings.localmusic.loading", @"Loading local files…");
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _ids.count;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"album"] ?:
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"album"];
    NSString *uri = _ids[path.row];
    SGLocalMusicGroup *group = _groups[uri];
    NSArray *key = group.key ?: SGRLocalAlbumKey(uri);
    cell.textLabel.text = localTitle(group.name ?: key.firstObject);
    cell.detailTextLabel.text = group ? group.artist : [NSString stringWithFormat:@"%@ · %@", key.lastObject,
        SGL(@"settings.artist.disc.missing", @"Files unavailable")];
    cell.accessoryType = [_linked containsObject:uri] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    NSString *uri = _ids[path.row];
    SGRArtistSetLocalAlbums(_artist, @[uri], ![_linked containsObject:uri]);
    [self rebuild];
}
@end

@interface SGRLocalSongCredit : SGSpotifyCredit
@property (nonatomic, copy) NSArray<NSString *> *albumKey;
@end
@implementation SGRLocalSongCredit
@end

static void openAlbum(NSArray<NSString *> *key) {
    SGShowPage(SGTopController(), [[SGLocalMusicPage alloc] initWithIndex:nil kind:@"album" key:key]);
}

@interface SGRArtistDiscography () <UICollectionViewDataSource, UICollectionViewDelegate, UITableViewDataSource, UITableViewDelegate, SGRArtistReleaseTitles>
@property (nonatomic, strong) NSMutableSet<NSString *> *selection;
- (void)selectHeld:(NSString *)uri;
- (void)editRelease:(NSString *)uri inShelf:(NSInteger)tag;
@end

static CGFloat songLineHeight(UIFont *font) {
    return ceil(font.lineHeight) + SGRGrid / 2;
}

@interface SGRDiscSongCell : UITableViewCell
@property (nonatomic, readonly) UILabel *songTitle, *credits;
- (void)setTrackMenuForURI:(NSString *)uri;
@end

@implementation SGRDiscSongCell {
    UIImageView *_note;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier])) return nil;
    self.backgroundColor = UIColor.clearColor;
    _note = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note"]];
    _note.tintColor = SGRSecondary();
    _note.contentMode = UIViewContentModeScaleAspectFit;
    _songTitle = [UILabel new];
    _songTitle.textColor = SGRPrimary();
    _credits = [UILabel new];
    _credits.textColor = SGRSecondary();
    for (UIView *part in @[_note, _songTitle, _credits]) [self.contentView addSubview:part];
    return self;
}
- (void)setTrackMenuForURI:(NSString *)uri {
    if (!uri) {
        self.accessoryView = nil;
        return;
    }
    UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
    more.frame = CGRectMake(0, 0, SGRGlassCircleSize, SGRGlassCircleSize);
    more.tintColor = SGRSecondary();
    [more setImage:[UIImage systemImageNamed:@"ellipsis"] forState:UIControlStateNormal];
    more.accessibilityLabel = SGL(@"settings.album.hide.more.title", @"More options");
    more.accessibilityValue = _songTitle.text;
    more.showsMenuAsPrimaryAction = YES;
    __weak UIButton *anchor = more;
    more.menu = [UIMenu menuWithChildren:@[
        [UIAction actionWithTitle:SGL(@"settings.context_menu.quick.add_to_playlist", @"Add to Playlist")
            image:[UIImage systemImageNamed:@"text.badge.plus"] identifier:nil handler:^(UIAction *action) {
                if (!SGAddTracksToPlaylist(@[uri]))
                    [SGGlassNotice showIn:anchor.window title:SGL(@"liked.failed", @"Couldn’t update the selected songs.")
                                   detail:nil symbol:@"exclamationmark.circle"];
            }],
        [UIAction actionWithTitle:SGL(@"settings.album.queue.add", @"Add to Queue")
            image:[UIImage systemImageNamed:@"text.line.first.and.arrowtriangle.forward"] identifier:nil handler:^(UIAction *action) {
                SGQueueTracksWithConfirmation(@[uri], anchor.window, nil);
            }]
    ]];
    self.accessoryView = more;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.contentView.bounds;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat side = 2 * SGRGrid;
    _note.frame = CGRectMake(rtl ? bounds.size.width - SGRSideMargin - side : SGRSideMargin,
                             (bounds.size.height - side) / 2, side, side);
    CGFloat indent = side + SGRGrid;
    CGFloat x = SGRSideMargin + (rtl ? 0 : indent);
    CGFloat width = MAX(0, bounds.size.width - 2 * SGRSideMargin - indent);
    _songTitle.frame = CGRectMake(x, SGRGrid, width, songLineHeight(_songTitle.font));
    _credits.frame = CGRectMake(x, CGRectGetMaxY(_songTitle.frame), width, songLineHeight(_credits.font));
}
@end

@interface SGRDiscCard : SGRReleaseCard
- (void)show:(SGRDiscRecord *)record owner:(SGRArtistDiscography *)owner;
- (void)updateCheck;
@end

@implementation SGRDiscCard {
    SGRDiscRecord *_record;
    __weak SGRArtistDiscography *_owner;
    UIImageView *_check;
    NSOperation *_artRequest;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _check = [[UIImageView alloc] initWithFrame:CGRectMake(SGRGrid, SGRGrid, 26, 26)];
    _check.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.75];
    _check.layer.cornerRadius = 13;
    [self.contentView addSubview:_check];
    return self;
}
- (void)bindShelf:(NSInteger)tag owner:(SGRArtistDiscography *)owner {
    _owner = owner;
    __weak SGRArtistDiscography *weakOwner = owner;
    SGRArtistAddReleaseHold(self, ^NSString *(UICollectionViewCell *cell, NSString **artist, NSString **title, NSString **name) {
        SGRDiscCard *card = (id)cell;
        SGRArtistDiscography *owner = card->_owner;
        if (owner.selection || ![owner.artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(card), name)]) return nil;
        *artist = owner.artist;
        if (title) *title = card->_record.title;
        return card->_record.uri;
    }, ^(NSString *album) {
        [weakOwner selectHeld:album];
    }, ^(NSString *artist, NSString *album) {
        SGRArtistDiscography *disc = weakOwner;
        if ([disc.artist isEqual:artist]) [disc editRelease:album inShelf:tag];
    });
}
- (void)dealloc {
    [_artRequest cancel];
}
- (void)prepareForReuse {
    [super prepareForReuse];
    [_artRequest cancel];
    _artRequest = nil;
    _record = nil;
}
- (void)updateCheck {
    NSSet *selection = _owner.selection;
    BOOL selected = [selection containsObject:_record.uri];
    _check.hidden = !selection;
    _check.image = [UIImage systemImageNamed:selected ? @"checkmark.circle.fill" : @"circle"];
    _check.tintColor = selected ? SGRAccent() : SGRPrimary();
    _check.frame = CGRectMake(self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft ?
        SGRReleaseCoverSide - SGRGrid - _check.bounds.size.width : SGRGrid, SGRGrid, _check.bounds.size.width, _check.bounds.size.height);
    self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
}
- (void)show:(SGRDiscRecord *)item owner:(SGRArtistDiscography *)owner {
    // Each shelf has its own reuse pool; only the record changes on reuse.
    if (!_owner) [self bindShelf:self.tag owner:owner];
    _record = item;
    [_artRequest cancel];
    _artRequest = nil;
    [self display:item detail:item.year];
    if (!item.local.artwork) return;
    __weak SGRDiscCard *weakSelf = self;
    _artRequest = [SGLocalMusicArtworkCache.sharedCache load:item.local.artwork
        pixelSize:(NSUInteger)ceil(SGRReleaseCoverSide * self.traitCollection.displayScale) completion:^(UIImage *image) {
            SGRDiscCard *card = weakSelf;
            if (card && card->_record == item) card.art.image = image;
        }];
}
@end

static NSString *fold(NSString *text) {
    return [text stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
}

static BOOL containsTokens(NSString *text, NSArray *tokens) {
    for (NSString *token in tokens) if (![text containsString:token]) return NO;
    return YES;
}

static UIButton *discButton(id owner, SEL action, UIColor *color) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitleColor:color forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    [button addTarget:owner action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

static NSDictionary *typeLabels(void) {
    return @{@"album":SGL(@"settings.pixie.category.album", @"Album"),
             @"single":SGL(@"settings.pixie.category.single", @"Single"),
             @"ep":SGL(@"settings.artist.disc.ep", @"EP"),
             @"compilation":SGL(@"settings.pixie.category.compilation", @"Compilation"),
             @"mixtape":SGL(@"settings.artist.disc.mixtape", @"Mixtape")};
}

static void presentEditor(UIAlertController *sheet, UIView *anchor) {
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = anchor;
    sheet.popoverPresentationController.sourceRect = anchor.bounds;
    SGPresentDark(sheet);
    [SGTopController() presentViewController:sheet animated:YES completion:nil];
}

@implementation SGRArtistDiscography {
    SGSpotifyReleaseLoad *_load;
    dispatch_block_t _cancel;
    NSArray<SGSpotifyRelease *> *_records;
    NSArray<SGRDiscRecord *> *_display;
    NSDictionary *_titles;
    NSDictionary *_hidden;
    NSMutableDictionary<NSNumber *, NSArray<SGRDiscRecord *> *> *_sections;
    UISearchTextField *_search;
    UIStackView *_bar, *_actions;
    UILabel *_empty, *_count;
    UIButton *_mode, *_all, *_hide;
    NSArray<NSString *> *_tokens;
    NSMutableDictionary<NSNumber *, NSValue *> *_offsets;
    NSSet<NSString *> *_matches;
    NSMutableArray<NSArray *> *_pending;
    NSMutableDictionary<NSString *, SGSpotifyCredit *> *_tracks;
    BOOL _partial, _invalidated;
    NSUInteger _requests;
    UITableView *_songs;
    UIFont *_songTitleFont, *_songCreditsFont;
    NSArray<SGSpotifyCredit *> *_results;
    NSDictionary<NSString *, NSString *> *_contexts;
    CGFloat _messageHeight;
}
- (instancetype)initWithArtist:(NSString *)artist rows:(NSArray<NSString *> *)rows finished:(dispatch_block_t)finished {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _artist = [artist copy];
    _required = [NSSet setWithArray:rows];
    _includesFeatured = SGFlag(SGRKeyFeaturedReleases, NO);
    _load = [SGSpotifyReleaseLoad new];
    __weak SGRArtistDiscography *weakSelf = self;
    [_load profile:artist rows:rows includeFeatured:_includesFeatured finished:^(NSArray *records) {
        SGRArtistDiscography *view = weakSelf;
        if (!view || view->_invalidated) return;
        view->_albums = view->_load.albums;
        view->_partial = view->_load.limited;
        view->_load = nil;
        view->_records = records;
        SGLog(@"artist disc: result=%@ required=%lu available=%lu", records ? @"ready" : @"native",
              (unsigned long)rows.count, (unsigned long)view->_albums.count);
        finished();
    }];
    return self;
}
- (void)invalidate {
    _invalidated = YES;
    _load = nil;
    if (_cancel) _cancel();
    _cancel = nil;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self invalidate];
}
- (void)showAll {
    if (![_artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(self), NULL)]) return;
    if (_activateNative && _activateNative()) return;
    SGOpenSpotifyURI([NSURL URLWithString:[_artist stringByAppendingString:@":releases"]]);
}
- (void)overridesChanged:(NSNotification *)note {
    if ([note.name isEqual:SGLocalMusicIndexDidChangeNotification]) {
        if (!SGRArtistReleaseOverrides(_artist)[@"local"]) return;
    } else if (![note.object isEqual:_artist]) return;
    [self projectReleases];
    [self refresh];
}
- (void)linkAlbums {
    if (![_artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(self), NULL)]) return;
    SGRLocalAlbumPicker *picker = [[SGRLocalAlbumPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    picker.artist = _artist;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    SGPresentDark(nav);
    [SGTopController() presentViewController:nav animated:YES completion:nil];
}
- (void)projectReleases {
    NSDictionary *page = SGRArtistReleaseOverrides(_artist);
    NSDictionary *labels = typeLabels();
    NSDictionary *kinds = @{@"album":@(Albums), @"single":@(Singles), @"ep":@(Singles),
                            @"compilation":@(Compilations), @"mixtape":@(Mixtapes)};
    NSDictionary *natural = @{@(Albums):@"album", @(Singles):@"single", @(Compilations):@"compilation"};
    NSMutableDictionary *items = [NSMutableDictionary dictionary];
    NSMutableArray *projected = [NSMutableArray array];
    NSMutableArray *undated = [NSMutableArray array];
    NSMutableArray *sources = [_records mutableCopy];
    if (page[@"local"]) {
        NSMutableDictionary *groups = [NSMutableDictionary dictionary];
        for (SGLocalMusicGroup *group in SGLocalMusicStore.sharedStore.index.albums) groups[group.key] = group;
        for (NSString *uri in page[@"local"]) {
            SGLocalMusicGroup *group = groups[SGRLocalAlbumKey(uri)];
            if (!group) continue;
            SGRDiscRecord *source = [SGRDiscRecord new];
            source.local = group;
            source.uri = uri;
            source.title = localTitle(group.name);
            source.artists = group.artist;
            source.kind = SGAlbums;
            [sources addObject:source];
        }
    }
    for (SGSpotifyRelease *source in sources) {
        // Guest appearances outside the shelves are unbounded and only used by search.
        if (!_pending && source.featured && ![_albums containsObject:source.uri]) continue;
        if (!source.title.length) continue;
        NSDictionary *edit = page[@"releases"][source.uri];
        NSString *type = edit[@"type"];
        NSString *date = edit[@"date"] ?: source.date;
        SGRDiscRecord *item = [source isKindOfClass:SGRDiscRecord.class] ? (SGRDiscRecord *)source : [SGRDiscRecord new];
        item.uri = source.uri;
        item.title = source.title;
        item.image = source.image;
        item.tracks = source.tracks;
        item.date = date;
        item.featured = source.featured;
        item.editions = source.editions;
        SGReleaseKind kind = source.kind ?: SGAlbums;
        item.shelf = type ? [kinds[type] unsignedIntegerValue] : (ReleaseKind)kind;
        if (!_includesFeatured && !edit[@"date"] && date.length > 4) date = [date substringToIndex:4];
        item.year = !type ? date : date.length ? [NSString stringWithFormat:@"%@ · %@", date, labels[type]] : labels[type];
        if (item.local) {
            NSString *local = SGL(@"settings.localfiles.title", @"Local files");
            item.year = item.year.length ? [NSString stringWithFormat:@"%@ · %@", item.year, local] : local;
        }
        if (item.featured && _includesFeatured) {
            NSString *appearance = SGL(@"settings.artist.hide.appears_on.title", @"Appears on");
            item.year = item.year.length ? [NSString stringWithFormat:@"%@ · %@", item.year, appearance] : appearance;
        }
        NSString *term = type ?: natural[@(kind)];
        NSString *category = _titles[@(item.shelf)];
        if ([type isEqual:@"single"]) category = SGL(@"settings.pixie.category.singles", @"Singles");
        else if ([type isEqual:@"ep"]) category = SGL(@"settings.pixie.category.eps", @"EPs");
        item.searchText = fold([NSString stringWithFormat:@"%@ %@ %@ %@ %@s%@ %@", item.title, date ?: @"", category,
            labels[term], term, !type && item.shelf == Singles ? @" eps" : @"", source.artists ?: @""]);
        items[item.uri] = item;
        if (_includesFeatured && item.local && !date.length) [undated addObject:item];
        else [projected addObject:item];
    }
    [_selection intersectSet:[NSSet setWithArray:items.allKeys]];
    NSMutableArray *display = [NSMutableArray array];
    for (NSString *uri in page[@"order"]) {
        if (items[uri]) [display addObject:items[uri]];
        [items removeObjectForKey:uri];
    }
    for (SGRDiscRecord *item in _includesFeatured ? SGSpotifyLatestReleases(projected) : projected)
        if (items[item.uri]) [display addObject:item];
    for (SGRDiscRecord *item in undated) if (items[item.uri]) [display addObject:item];
    _display = display;
}
- (void)sizeSongRows {
    _songTitleFont = [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:self.traitCollection];
    _songCreditsFont = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline compatibleWithTraitCollection:self.traitCollection];
    _songs.rowHeight = 2 * SGRGrid + songLineHeight(_songTitleFont) + songLineHeight(_songCreditsFont);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (!_songs || [previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory]) return;
    CGFloat before = self.height;
    [self sizeSongRows];
    [_songs reloadData];
    [self setNeedsLayout];
    if (before != self.height && _heightChanged) _heightChanged();
}
- (void)buildShelves {
    _titles = @{@(Latest):SGL(@"settings.artist.releases.latest", @"Latest releases"),
                             @(Albums):SGL(@"settings.pixie.category.albums", @"Albums"),
                             @(Singles):SGL(@"settings.pixie.category.singles_eps", @"Singles & EPs"),
                             @(Compilations):SGL(@"settings.pixie.category.compilations", @"Compilations"),
                             @(Mixtapes):SGL(@"settings.artist.disc.mixtapes", @"Mixtapes")};
    [self projectReleases];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overridesChanged:)
        name:SGRArtistReleaseOverridesDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overridesChanged:)
        name:SGLocalMusicIndexDidChangeNotification object:SGLocalMusicStore.sharedStore];
    if (SGRArtistReleaseOverrides(_artist)[@"local"]) [SGLocalMusicStore.sharedStore reload];
    for (ReleaseKind kind = _includesFeatured ? Latest : Albums; kind <= Mixtapes; kind++) {
        UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
        config.baseForegroundColor = SGRPrimary();
        if (kind != Latest) config.image = [UIImage systemImageNamed:@"chevron.forward"];
        config.imagePlacement = NSDirectionalRectEdgeTrailing;
        config.imagePadding = SGRGrid / 2;
        config.contentInsets = NSDirectionalEdgeInsetsMake(0, SGRSideMargin, 0, SGRSideMargin);
        config.attributedTitle = [[NSAttributedString alloc] initWithString:_titles[@(kind)]
            attributes:@{NSFontAttributeName:[UIFont boldSystemFontOfSize:20]}];
        UIButton *heading = [UIButton buttonWithConfiguration:config primaryAction:nil];
        heading.tag = kind;
        heading.isAccessibilityElement = YES;
        heading.accessibilityLabel = _titles[@(kind)];
        heading.accessibilityTraits = kind == Latest ? UIAccessibilityTraitHeader : UIAccessibilityTraitButton | UIAccessibilityTraitHeader;
        heading.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        if (kind == Latest) heading.userInteractionEnabled = NO;
        else [heading addTarget:self action:@selector(showAll) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:heading];
        SGRDiscFlow *flow = [SGRDiscFlow new];
        UICollectionView *shelf = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:flow];
        shelf.tag = kind;
        shelf.backgroundColor = UIColor.clearColor;
        shelf.showsHorizontalScrollIndicator = NO;
        shelf.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        [shelf registerClass:SGRDiscCard.class forCellWithReuseIdentifier:@"release"];
        shelf.dataSource = self;
        shelf.delegate = self;
        [self addSubview:shelf];
    }
    _search = [UISearchTextField new];
    _search.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _search.textColor = SGRPrimary();
    _search.tintColor = SGRAccent();
    _search.accessibilityLabel = _search.placeholder = SGL(@"settings.artist.hidden_releases.search", @"Release, song, artist, year or type");
    _search.clearButtonMode = UITextFieldViewModeWhileEditing;
    _search.returnKeyType = UIReturnKeySearch;
    [_search addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged | UIControlEventEditingDidEnd];
    [_search addTarget:_search action:@selector(resignFirstResponder) forControlEvents:UIControlEventEditingDidEndOnExit];
    _mode = discButton(self, @selector(toggleMode), SGRPrimary());
    [_mode setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIButton *link = discButton(self, @selector(linkAlbums), SGRPrimary());
    link.accessibilityLabel = SGL(@"settings.artist.disc.link", @"Link local albums");
    [link setImage:[UIImage systemImageNamed:@"plus.circle"] forState:UIControlStateNormal];
    link.tintColor = SGRPrimary();
    [link.widthAnchor constraintEqualToConstant:SGRReleaseHeadingHeight].active = YES;
    _bar = [[UIStackView alloc] initWithArrangedSubviews:@[_search, link, _mode]];
    _all = discButton(self, @selector(toggleAll), SGRPrimary());
    _count = [UILabel new];
    _count.textColor = SGRSecondary();
    _count.font = [UIFont systemFontOfSize:14];
    _count.adjustsFontSizeToFitWidth = YES;
    _count.textAlignment = NSTextAlignmentCenter;
    _hide = discButton(self, @selector(confirmHide), UIColor.systemRedColor);
    [_hide setTitle:SGL(@"settings.artist.hidden_releases.hide.selected", @"Hide selected") forState:UIControlStateNormal];
    _actions = [[UIStackView alloc] initWithArrangedSubviews:@[_all, _count, _hide]];
    _actions.distribution = UIStackViewDistributionFillProportionally;
    _actions.hidden = YES;
    _bar.spacing = _actions.spacing = SGRGrid;
    _empty = [UILabel new];
    _empty.numberOfLines = 0;
    _empty.lineBreakMode = NSLineBreakByWordWrapping;
    _empty.textAlignment = NSTextAlignmentCenter;
    _empty.textColor = SGRSecondary();
    _empty.font = [UIFont systemFontOfSize:15];
    _songs = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _songs.backgroundColor = UIColor.clearColor;
    _songs.separatorStyle = UITableViewCellSeparatorStyleNone;
    _songs.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self sizeSongRows];
    _songs.dataSource = self;
    _songs.delegate = self;
    [_songs registerClass:SGRDiscSongCell.class forCellReuseIdentifier:@"song"];
    for (UIView *part in @[_bar, _actions, _empty, _songs]) [self addSubview:part];
}
- (void)filterHidden:(NSDictionary *)hidden {
    if (!_records || (!_invalidated && [_hidden isEqual:hidden])) return;
    if (!_search) [self buildShelves];
    _hidden = [hidden copy];
    [_selection minusSet:[NSSet setWithArray:hidden.allKeys]];
    if (_invalidated) {
        _invalidated = NO;
        [self loadSearch];
    }
    [self refresh];
}
- (void)queueTracks {
    _tracks = [NSMutableDictionary dictionary];
    NSMutableOrderedSet *uris = [NSMutableOrderedSet orderedSet];
    NSUInteger longest = 0;
    for (SGSpotifyRelease *item in _records) {
        if (!item.tracks.count || !item.title.length) _partial = YES;
        longest = MAX(longest, item.tracks.count);
    }
    // Give every release a turn before a large box set can consume the budget.
    for (NSUInteger i = 0; i < longest && uris.count <= searchTrackLimit; i++) {
        for (SGSpotifyRelease *item in _records)
            if (i < item.tracks.count) [uris addObject:item.tracks[i]];
    }
    if (uris.count > searchTrackLimit) _partial = YES;
    _pending = SGSpotifyReleaseBatches([uris.array subarrayWithRange:NSMakeRange(0, MIN(uris.count, searchTrackLimit))], trackBatchSize);
    [self projectReleases];
}
- (void)loadSearch {
    if (_invalidated || !_tokens.count || _cancel) return;
    if (!_pending) {
        NSMutableArray *missing = [NSMutableArray array];
        for (SGSpotifyRelease *item in _records) {
            if (item.hydrated || (item.tracks.count && item.title.length && (!item.featured || item.date.length))) continue;
            if (missing.count == 4 * SGReleaseShelfLimit) { _partial = YES; break; }
            [missing addObject:item.uri];
        }
        _pending = SGSpotifyReleaseBatches(missing, SGSpotifyAlbumBatchSize);
        if (_pending.count) [self projectReleases];
    }
    if (!_pending.count && !_tracks) [self queueTracks];
    NSArray *batch = _pending.firstObject;
    if (!batch) return;
    if (_requests == searchRequestLimit) {
        _partial = YES;
        [_pending removeAllObjects];
        return;
    }
    NSUInteger request = ++_requests;
    BOOL songs = _tracks != nil;
    NSData *ask = SGSpotifyExtensionRequest(batch, @[@(songs ? SGSpotifyTrackV4 : SGSpotifyAlbumV4)]);
    __weak SGRArtistDiscography *weakSelf = self;
    _cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, ask, ^(NSData *data, NSInteger status, NSError *error) {
        NSSet *wanted = [NSSet setWithArray:batch];
        NSMutableDictionary *loaded = [NSMutableDictionary dictionary];
        if (!error && status == 200) {
            if (songs) {
                SGSpotifyVisitTracks(data, wanted, ^BOOL(NSString *uri, NSArray *fields) {
                    NSString *title = SGPBText(SGPBFirst(fields, 2));
                    if (!title.length || ![SGSpotifyEntityURI(fields, @"track") isEqual:uri]) return NO;
                    SGSpotifyCredit *track = [SGSpotifyCredit new];
                    track.uri = uri;
                    track.title = title;
                    [track readArtists:[SGTrackFields(fields, 4, 2) arrayByAddingObjectsFromArray:SGTrackFields(fields, 32, 2)]];
                    loaded[uri] = track;
                    return NO;
                });
            } else [loaded addEntriesFromDictionary:SGSpotifyReleaseAlbums(data, wanted, YES)];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRArtistDiscography *owner = weakSelf;
            if (!owner || owner->_invalidated || request != owner->_requests || !owner->_cancel) return;
            owner->_cancel = nil;
            [owner->_pending removeObjectAtIndex:0];
            if (!SGSpotifySplitReleaseBatch(owner->_pending, batch, error)) {
                if (loaded.count < batch.count) owner->_partial = YES;
                if (songs) [owner->_tracks addEntriesFromDictionary:loaded];
                else for (SGSpotifyRelease *item in owner->_records) {
                    SGSpotifyRelease *detail = loaded[item.uri];
                    if (!detail) continue;
                    [item mergeAlbum:detail creditsOnly:[owner->_albums containsObject:item.uri]];
                }
            }
            if (!owner->_tokens.count) return;
            [owner loadSearch];
            [owner refresh];
        });
    });
}
- (void)searchChanged {
    if (_search.markedTextRange) return;
    NSMutableArray *tokens = [NSMutableArray array];
    for (NSString *part in [fold(_search.text) componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet])
        if (part.length) [tokens addObject:part];
    if ([_tokens isEqualToArray:tokens] || (!_tokens.count && !tokens.count)) return;
    if (!_tokens.count && tokens.count) {
        _offsets = [NSMutableDictionary dictionary];
        for (UICollectionView *rail in self.subviews)
            if ([rail isKindOfClass:UICollectionView.class] && !rail.hidden)
                _offsets[@(rail.tag)] = [NSValue valueWithCGPoint:rail.contentOffset];
    }
    _tokens = tokens;
    [self loadSearch];
    _songs.contentOffset = CGPointZero;
    [self refresh];
    if (!_tokens.count) _offsets = nil;
}
- (void)refresh {
    CGFloat previous = self.height;
    BOOL wasLatest = _showsLatest;
    NSMutableDictionary *sections = [NSMutableDictionary dictionary];
    NSMutableSet *matches = [NSMutableSet set];
    NSMutableArray *results = [NSMutableArray array];
    NSMutableDictionary *contexts = [NSMutableDictionary dictionary];
    BOOL available = NO, featured = NO;
    NSMutableArray *latest = [NSMutableArray array];
    NSSet *hidden = [NSSet setWithArray:_hidden.allKeys];
    for (SGRDiscRecord *item in _display) {
        if ([item hiddenBy:hidden]) continue;
        BOOL displayed = item.local || [_albums containsObject:item.uri];
        if (!displayed && !_tokens.count) continue;
        if (displayed) available = YES;
        BOOL match = NO;
        if (_tokens.count) for (SGLocalMusicSong *song in item.local.songs) {
            if (!containsTokens(fold([NSString stringWithFormat:@"%@ %@ %@", song.title, song.performer, song.artist]), _tokens)) continue;
            SGRLocalSongCredit *track = [SGRLocalSongCredit new];
            track.uri = [@"file:" stringByAppendingString:song.name];
            track.title = song.title;
            track.artists = song.performer;
            track.albumKey = item.local.key;
            [results addObject:track];
            contexts[track.uri] = item.title;
            match = YES;
        }
        if (_tokens.count && _tracks.count) for (NSString *uri in item.tracks) {
            SGSpotifyCredit *track = _tracks[uri];
            if (!track || (item.featured && ![track.artistIDs containsObject:_artist])) continue;
            NSString *text = fold([NSString stringWithFormat:@"%@ %@", track.title, track.artists]);
            if (!containsTokens(text, _tokens)) continue;
            match = YES;
            if (!contexts[uri]) {
                [results addObject:track];
                contexts[uri] = item.title;
            }
        }
        // ArtistV4 establishes album membership; track credits only qualify individual songs.
        if (!match) match = containsTokens(item.searchText, _tokens);
        if (!match) continue;
        [matches addObject:item.uri];
        if (_includesFeatured && !_tokens.count) {
            [latest addObject:item];
            featured |= item.featured;
        }
        NSNumber *key = @(item.shelf);
        if (!sections[key]) sections[key] = [NSMutableArray array];
        [sections[key] addObject:item];
    }
    _showsLatest = featured;
    if (featured) {
        sections[@(Latest)] = latest;
        SGSpotifyRelease *first = [sections[@(Latest)] firstObject];
        SGLog(@"artist disc: latest count=%lu featuredFirst=%d date=%@", (unsigned long)latest.count, first.featured, first.date);
    }
    if (!available) {
        _selection = nil;
        _tokens = nil;
        _offsets = nil;
        _search.text = @"";
        [_search resignFirstResponder];
        [sections removeAllObjects];
        [matches removeAllObjects];
        [results removeAllObjects];
        [contexts removeAllObjects];
    }
    _matches = matches;
    NSDictionary *old = _sections;
    _sections = sections;
    _bar.hidden = !available && !SGRArtistReleaseOverrides(_artist)[@"local"];
    _search.enabled = _mode.enabled = available;
    _results = results;
    _contexts = contexts;
    _songs.hidden = !available || !results.count;
    [_songs reloadData];
    NSString *message = !available && !_bar.hidden ? SGL(@"settings.artist.disc.missing", @"Files unavailable") : nil;
    if (available && _tokens.count) {
        if (_cancel) message = SGL(@"settings.artist.disc.loading", @"Searching songs and collaborations…");
        else {
            if (!matches.count)
                message = [NSString stringWithFormat:SGL(@"liked.search.no_results", @"No results found for “%@”."), _search.text];
            if (_partial) {
                NSString *notice = SGL(@"settings.artist.disc.partial", @"Only some songs and collaborations were searched.");
                message = message ? [NSString stringWithFormat:@"%@\n%@", message, notice] : notice;
            }
        }
    }
    _empty.hidden = !message;
    _empty.text = message;
    _messageHeight = [self messageHeight];
    for (UIView *part in self.subviews) {
        if (!part.tag) continue;
        NSNumber *key = @(part.tag);
        part.hidden = !sections[key];
        if (![part isKindOfClass:UICollectionView.class]) continue;
        UICollectionView *rail = (id)part;
        if (![old[key] isEqual:sections[key]]) [rail reloadData];
        if (!_tokens.count && _offsets[key] && !part.hidden) {
            [rail layoutIfNeeded];
            CGPoint point = _offsets[key].CGPointValue;
            point.x = MIN(point.x, MAX(0, rail.contentSize.width - rail.bounds.size.width));
            rail.contentOffset = point;
        }
    }
    [self updateSelection];
    if ((previous != self.height || wasLatest != _showsLatest) && _heightChanged) _heightChanged();
}
- (void)updateSelection {
    _actions.hidden = !_selection;
    [_mode setTitle:_selection ? SGL(@"common.cancel", @"Cancel") : SGL(@"settings.pixie.library.select", @"Select")
           forState:UIControlStateNormal];
    _all.enabled = _matches.count > 0;
    BOOL all = _selection && _all.enabled && [_matches isSubsetOfSet:_selection];
    [_all setTitle:all ? SGL(@"liked.none", @"Deselect All") : SGL(@"liked.all", @"Select All") forState:UIControlStateNormal];
    _count.text = _selection.count == 1 ? SGL(@"settings.artist.hidden_releases.selected_one", @"1 release selected")
        : [NSString stringWithFormat:SGL(@"settings.pixie.artist.selected_releases", @"%lu releases selected"), (unsigned long)_selection.count];
    _hide.enabled = _selection.count > 0;
    for (UICollectionView *rail in self.subviews)
        if ([rail isKindOfClass:UICollectionView.class] && !rail.hidden)
            for (SGRDiscCard *card in rail.visibleCells) [card updateCheck];
    [self setNeedsLayout];
}
- (void)toggleMode {
    _selection = _selection ? nil : [NSMutableSet set];
    [self updateSelection];
    if (_heightChanged) _heightChanged();
}
- (BOOL)canActOnRelease:(NSString *)uri {
    return !_invalidated && [_matches containsObject:uri] && [_artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(self), NULL)];
}
- (void)selectHeld:(NSString *)uri {
    if (![self canActOnRelease:uri]) return;
    if (!_selection) [self toggleMode];
    [_selection addObject:uri];
    [self updateSelection];
}
static void editDate(NSString *artist, NSString *uri, UIView *anchor) {
    NSDictionary *edit = SGRArtistReleaseOverrides(artist)[@"releases"][uri];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.artist.disc.date", @"Release date")
        message:SGL(@"settings.artist.disc.format", @"YYYY or YYYY-MM-DD. Leave blank to reset.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        field.text = edit[@"date"];
        field.placeholder = SGL(@"menu.default", @"Default");
    }];
    UITextField *input = alert.textFields.firstObject;
    __block NSString *date = input.text;
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) {
            SGRArtistSetRelease(artist, uri, date.length ? date : nil, edit[@"type"]);
        }];
    [input addAction:[UIAction actionWithHandler:^(UIAction *action) {
        UITextField *field = action.sender;
        date = [field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        save.enabled = !date.length || SGRReleaseDateValid(date);
    }] forControlEvents:UIControlEventEditingChanged];
    [alert addAction:save];
    presentEditor(alert, anchor);
}
static void editType(NSString *artist, SGRDiscRecord *item, UIView *anchor) {
    NSDictionary *edit = SGRArtistReleaseOverrides(artist)[@"releases"][item.uri];
    NSDictionary *labels = typeLabels();
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:SGL(@"settings.artist.disc.type", @"Release type")
        message:item.title preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *type in [@[@""] arrayByAddingObjectsFromArray:SGRReleaseTypes()]) {
        NSString *title = labels[type] ?: SGL(@"menu.default", @"Default");
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            SGRArtistSetRelease(artist, item.uri, edit[@"date"], type.length ? type : nil);
        }]];
    }
    presentEditor(sheet, anchor);
}
- (NSArray<SGRDiscRecord *> *)editableShelf:(NSInteger)tag {
    NSArray<SGRDiscRecord *> *items = _sections[@(tag)];
    if (tag != Latest && _tokens.count) {
        NSSet *hidden = [NSSet setWithArray:_hidden.allKeys];
        NSMutableArray *category = [NSMutableArray array];
        for (SGRDiscRecord *item in _display) {
            if (item.shelf != (ReleaseKind)tag || [item hiddenBy:hidden]) continue;
            if (item.local || [_albums containsObject:item.uri] || [_matches containsObject:item.uri]) [category addObject:item];
        }
        items = category;
    }
    return items;
}
static void editRelease(NSString *artist, SGRDiscRecord *item, NSArray *items, UIView *anchor, SGRArtistDiscography *owner) {
    NSString *uri = item.uri;
    NSDictionary *page = SGRArtistReleaseOverrides(artist);
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:item.title message:item.year
        preferredStyle:UIAlertControllerStyleActionSheet];
    void (^option)(NSString *, dispatch_block_t) = ^(NSString *title, dispatch_block_t run) {
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            run();
        }]];
    };
    option(SGL(@"settings.artist.disc.date", @"Release date"), ^{ editDate(artist, uri, anchor); });
    option(SGL(@"settings.artist.disc.type", @"Release type"), ^{ editType(artist, item, anchor); });
    NSMutableArray *shelf = [[items valueForKey:@"uri"] mutableCopy];
    NSUInteger index = [shelf indexOfObject:uri];
    void (^move)(NSUInteger) = ^(NSUInteger destination) {
        [shelf exchangeObjectAtIndex:index withObjectAtIndex:destination];
        NSArray *prefix = [shelf subarrayWithRange:NSMakeRange(0, MAX(index, destination) + 1)];
        SGRArtistSetReleaseOrder(artist, [prefix arrayByAddingObjectsFromArray:page[@"order"] ?: @[]]);
    };
    if (index != NSNotFound) {
        if (index) option(SGL(@"settings.artist.disc.earlier", @"Move earlier"), ^{ move(index - 1); });
        if (index + 1 < shelf.count) option(SGL(@"settings.artist.disc.later", @"Move later"), ^{ move(index + 1); });
    }
    if (page[@"releases"][uri]) option(SGL(@"settings.artist.disc.reset", @"Reset release details"), ^{
        SGRArtistSetRelease(artist, uri, nil, nil);
    });
    if (page[@"order"]) option(SGL(@"settings.artist.disc.reset_order", @"Reset artist’s release order"), ^{
        SGRArtistSetReleaseOrder(artist, nil);
    });
    if (item.local) {
        option(SGL(@"settings.pixie.library.select", @"Select"), ^{ [owner selectHeld:uri]; });
        option(SGL(@"settings.artist.disc.unlink", @"Unlink album"), ^{
            SGRArtistSetLocalAlbums(artist, @[uri], NO);
        });
    }
    presentEditor(sheet, anchor);
}
- (void)editRelease:(NSString *)uri inShelf:(NSInteger)tag {
    if (![self canActOnRelease:uri]) return;
    NSArray *items = [self editableShelf:tag];
    for (SGRDiscRecord *item in items) {
        if (![item.uri isEqual:uri]) continue;
        editRelease(_artist, item, items, _bar, self);
        return;
    }
}
+ (void)editNativeRelease:(NSString *)uri title:(NSString *)title artist:(NSString *)artist
                   onPage:(UIView *)page allowMoves:(BOOL)allowMoves anchor:(UIView *)anchor {
    SGRArtistDiscography *owner = (id)SGFirstView(page, ^BOOL(UIView *view) {
        return [view isKindOfClass:SGRArtistDiscography.class] && [((SGRArtistDiscography *)view).artist isEqual:artist];
    });
    SGRDiscRecord *record = nil;
    if (owner) for (SGRDiscRecord *item in owner->_display) {
        if ([item.uri isEqual:uri]) { record = item; break; }
        if ([item.editions containsObject:uri]) record = item;
    }
    NSArray *items = record && allowMoves ? [owner editableShelf:record.shelf] : @[];
    if (!record) {
        record = [SGRDiscRecord new];
        record.uri = uri;
        record.title = title;
    }
    editRelease(artist, record, items, anchor, owner);
}
- (void)toggleAll {
    if ([_matches isSubsetOfSet:_selection]) [_selection minusSet:_matches];
    else [_selection unionSet:_matches];
    [self updateSelection];
}
- (void)confirmHide {
    NSString *name;
    if (![_artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(self), &name)]) return;
    NSMutableArray *local = [NSMutableArray array];
    for (NSString *uri in _selection) if (SGRLocalAlbumKey(uri)) [local addObject:uri];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:_count.text
        message:local.count ? SGL(@"settings.artist.disc.hide_local", @"Spotify releases will be hidden on this page. Local albums will be unlinked without deleting files.")
            : SGL(@"settings.artist.hidden_releases.hide.message", @"Only on this artist’s page and its Show all list. Bring it back in Screens › Artists › Hidden releases.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:_hide.currentTitle style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        NSMutableDictionary *titles = [NSMutableDictionary dictionary];
        for (SGSpotifyRelease *item in self->_records)
            if ([self.selection containsObject:item.uri]) titles[item.uri] = item.title;
        if (self.selection) [self toggleMode];
        if (local.count) SGRArtistSetLocalAlbums(self.artist, local, NO);
        SGRArtistSetReleasesHidden(self.artist, titles, name, YES);
    }]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}
- (NSArray *)sgr_releaseTitles {
    NSMutableArray *titles = [NSMutableArray array];
    for (SGSpotifyRelease *item in _records) if (!item.featured) [titles addObject:item.title];
    return titles;
}
- (CGFloat)messageHeight {
    if (_empty.hidden) return 0;
    CGFloat width = MAX(0, self.bounds.size.width - 2 * SGRSideMargin);
    return MAX(SGRReleaseHeadingHeight, ceil([_empty sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height) + 2 * SGRGrid);
}
- (CGFloat)songHeight {
    return _songs.hidden ? 0 : MIN(4, _results.count) * _songs.rowHeight;
}
- (void)setBelowNativeLatest:(BOOL)below {
    if (_belowNativeLatest == below) return;
    _belowNativeLatest = below;
    [self setNeedsLayout];
}
- (CGFloat)barInset {
    return _belowNativeLatest ? SGRGrid : 0;
}
- (CGFloat)height {
    if (!_bar || _bar.hidden) return 0;
    return [self barInset] + SGRReleaseHeadingHeight * (1 + !!_selection) + _messageHeight + [self songHeight] +
        _sections.count * (SGRReleaseHeadingHeight + SGRReleaseCoverSide + SGRReleaseCaptionHeight);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat y = [self barInset];
    if (!_bar || _bar.hidden) return;
    CGFloat measured = [self messageHeight];
    if (_messageHeight != measured) {
        _messageHeight = measured;
        if (_heightChanged) _heightChanged();
    }
    for (UIView *control in @[_bar, _actions, _empty]) {
        if (control.hidden) continue;
        control.semanticContentAttribute = self.semanticContentAttribute;
        CGFloat height = control == _empty ? _messageHeight : SGRReleaseHeadingHeight;
        control.frame = CGRectMake(SGRSideMargin, y, MAX(0, self.bounds.size.width - 2 * SGRSideMargin), height);
        y += height;
    }
    _songs.frame = CGRectMake(0, y, self.bounds.size.width, [self songHeight]);
    y += [self songHeight];
    for (UIView *part in self.subviews) {
        if (!part.tag || part.hidden) continue;
        part.semanticContentAttribute = self.semanticContentAttribute;
        CGFloat height = [part isKindOfClass:UIButton.class] ? SGRReleaseHeadingHeight : SGRReleaseCoverSide + SGRReleaseCaptionHeight;
        part.frame = CGRectMake(0, y, self.bounds.size.width, height);
        y += height;
    }
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _results.count;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    SGRDiscSongCell *cell = [table dequeueReusableCellWithIdentifier:@"song" forIndexPath:path];
    SGSpotifyCredit *track = _results[path.row];
    cell.songTitle.font = _songTitleFont;
    cell.songTitle.text = track.title;
    cell.credits.font = _songCreditsFont;
    cell.credits.text = [NSString stringWithFormat:@"%@ · %@", track.artists, _contexts[track.uri]];
    cell.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", cell.songTitle.text, cell.credits.text];
    [cell setTrackMenuForURI:[track isKindOfClass:SGRLocalSongCredit.class] ? nil : track.uri];
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    if (_invalidated || ![_artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(self), NULL)]) return;
    SGSpotifyCredit *track = _results[path.row];
    if ([track isKindOfClass:SGRLocalSongCredit.class]) openAlbum(((SGRLocalSongCredit *)track).albumKey);
    else SGOpenSpotifyURI([NSURL URLWithString:track.uri]);
}
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section {
    return _sections[@(list.tag)].count;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    SGRDiscCard *cell = [list dequeueReusableCellWithReuseIdentifier:@"release" forIndexPath:path];
    cell.tag = list.tag;
    [cell show:_sections[@(list.tag)][path.item] owner:self];
    return cell;
}
- (void)collectionView:(UICollectionView *)list willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path {
    [(SGRDiscCard *)cell updateCheck];
}
- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)path {
    [list deselectItemAtIndexPath:path animated:NO];
    if (![_artist isEqual:SGRArtistPageArtist(SGRArtistPageOf(self), NULL)]) return;
    SGRDiscRecord *item = _sections[@(list.tag)][path.item];
    NSString *uri = item.uri;
    if (!_selection && item.local) openAlbum(item.local.key);
    else if (!_selection) SGOpenSpotifyURI([NSURL URLWithString:uri]);
    else {
        if ([_selection containsObject:uri]) [_selection removeObject:uri];
        else [_selection addObject:uri];
        [self updateSelection];
    }
}
@end
