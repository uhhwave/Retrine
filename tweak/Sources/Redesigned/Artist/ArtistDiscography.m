#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/ArtistProfile/SGArtistIdentity.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Navigation/Links.h"
#import "Shared/LikedSongs/TrackActions.inc"
#import "Shared/LocalFiles/LocalMusicPages.h"
#import "Shared/LocalFiles/LocalMusicStore.h"
#import "Shared/SpotifyMetadata/SGSpotifyReleases.h"
#import "Shared/SpotifyMetadata/SGSpotifyDiscography.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Artist.h"
#import "ArtistArtwork.h"
#import "ArtistReleasesPass.h"
#import "ArtistHiddenReleases.h"
#import "ArtistReleaseOverrides.h"
#import "ReleaseCard.h"

static const NSUInteger searchTrackLimit = 240, trackBatchSize = 30, searchRequestLimit = 24;
typedef NS_ENUM(NSUInteger, ReleaseKind) { Latest = SGAlbums - 1, Albums = SGAlbums, Singles = SGSingles, Compilations = SGCompilations, Mixtapes, EPs, Appearances };

UIView *SGRArtistReleasesOrigin(UIViewController *controller) {
    UINavigationController *navigation = controller.navigationController;
    if (!navigation) return nil;
    UIViewController *entry = controller;
    while (entry.parentViewController && entry.parentViewController != navigation) entry = entry.parentViewController;
    NSUInteger index = [navigation.viewControllers indexOfObjectIdenticalTo:entry];
    if (index == NSNotFound || index == 0) return nil;
    UIView *below = navigation.viewControllers[index - 1].viewIfLoaded;
    static char key;
    return SGFindRemembered(below, &key, ^BOOL(UIView *view) { return SGRArtistPageOf(view) == view; });
}

static NSString *originArtist(UIView *page, NSString **name) {
    if (SGRedesignedUI()) return SGRArtistPageArtist(page, name);
    static char key;
    UIView *header = SGFindRemembered(page, &key, ^BOOL(UIView *view) {
        return SGClassEndsWith(view.class, @"ImageHeaderView");
    });
    if (name) *name = SGRFirstLabelText(SGRFindByIdentifier(header, @"Encore.AdaptiveTitle", NULL));
    return SGArtistIdentity(header);
}

@interface SGRDiscRecord : SGSpotifyRelease
@property (nonatomic, strong) SGLocalMusicGroup *local;
@property (nonatomic, copy) NSString *year, *searchText, *editURI;
@property (nonatomic) ReleaseKind shelf;
@end
@implementation SGRDiscRecord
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
    return SGLocalMusicStore.sharedStore.index ? SGL(@"settings.localmusic.empty", @"No local audio files found")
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
@property (nonatomic, strong) NSMutableOrderedSet<NSString *> *songSelection;
- (BOOL)currentArtist:(NSString **)name;
- (void)selectHeld:(NSString *)uri;
- (void)editRelease:(NSString *)uri inShelf:(NSInteger)tag;
@end

static CGFloat songLineHeight(UIFont *font) {
    return ceil(font.lineHeight) + SGRGrid / 2;
}

@interface SGRDiscSongCell : UITableViewCell
@property (nonatomic, readonly) UILabel *songTitle, *credits;
- (void)setTrackMenuForURI:(NSString *)uri;
- (void)showTrack:(NSString *)uri selection:(NSOrderedSet *)selection;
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
- (void)showTrack:(NSString *)uri selection:(NSOrderedSet *)selection {
    BOOL selected = uri && [selection containsObject:uri];
    BOOL disabled = selection && !uri;
    self.contentView.alpha = disabled ? 0.45 : 1;
    self.selectionStyle = disabled ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    self.accessibilityTraits = disabled ? UIAccessibilityTraitNotEnabled :
        UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    _note.image = [UIImage systemImageNamed:selection && uri ? (selected ? @"checkmark.circle.fill" : @"circle") : @"music.note"];
    _note.tintColor = selected ? SGRAccent() : SGRSecondary();
    [self setTrackMenuForURI:selection ? nil : uri];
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
        if (owner.selection || owner.songSelection || ![owner currentArtist:name]) return nil;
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
    self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect art = self.art.frame;
    CGFloat x = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft ?
        CGRectGetMaxX(art) - SGRGrid - _check.bounds.size.width : CGRectGetMinX(art) + SGRGrid;
    _check.frame = CGRectMake(x, CGRectGetMinY(art) + SGRGrid, _check.bounds.size.width, _check.bounds.size.height);
}
- (void)show:(SGRDiscRecord *)item owner:(SGRArtistDiscography *)owner {
    // Each category has its own reuse pool so the held category survives reuse during an edit.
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

static NSString *discModeTitle(BOOL selecting) {
    return selecting ? SGL(@"common.cancel", @"Cancel") : SGL(@"settings.pixie.library.select", @"Select");
}

static void presentEditor(UIAlertController *sheet, UIView *anchor) {
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = anchor;
    sheet.popoverPresentationController.sourceRect = anchor.bounds;
    SGPresentDark(sheet);
    [SGTopController() presentViewController:sheet animated:YES completion:nil];
}

@interface SGRDiscHeading : UICollectionReusableView
@property (nonatomic, readonly) UILabel *title;
@end
@implementation SGRDiscHeading
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _title = [[UILabel alloc] initWithFrame:CGRectInset(self.bounds, SGRSideMargin, 0)];
    _title.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _title.font = [UIFont boldSystemFontOfSize:20];
    _title.accessibilityTraits |= UIAccessibilityTraitHeader;
    [self addSubview:_title];
    return self;
}
@end

static char releasesKey;

@implementation SGRArtistDiscography {
    SGSpotifyReleaseLoad *_load;
    dispatch_block_t _cancel;
    NSArray<SGSpotifyRelease *> *_records;
    NSArray<SGRDiscRecord *> *_display;
    NSDictionary *_titles;
    NSDictionary *_hidden;
    NSMutableDictionary<NSNumber *, NSArray<SGRDiscRecord *> *> *_sections;
    UISearchTextField *_search;
    UIView *_bar;
    UIStackView *_actions;
    UILabel *_empty, *_count;
    UIButton *_link, *_mode, *_all, *_hide;
    UIButton *_songActions;
    NSArray<NSString *> *_selectableSongs;
    BOOL _filteredSelection;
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
    __weak UICollectionView *_nativeList;
    __weak UIViewController *_controller;
    UICollectionView *_fullList;
    CGFloat _nativeCoverSide;
    BOOL _compact;
    NSArray<NSNumber *> *_categories;
    NSSet<NSString *> *_unfilteredRows;
    NSSet<NSString *> *_compilationRows;
    BOOL _snapshotChanged;
    NSString *_latestURI;
    ReleaseKind _filter;
    UIButton *_hiddenButton;
}
// A recognized strip with no selection means Show all, not an unknown filter.
NSNumber *SGRArtistReleaseFilter(UIView *chips) {
    Class chipClass = NSClassFromString(SGRReleaseChipClass);
    __block NSNumber *filter = nil;
    SGFirstView(chips, ^BOOL(UIView *chip) {
        if (![chip isKindOfClass:chipClass] || chip.hidden || !chip.alpha) return NO;
        NSString *identifier = chip.accessibilityIdentifier;
        ReleaseKind kind;
        if ([identifier isEqual:@"album"]) kind = Albums;
        else if ([identifier isEqual:@"single"]) kind = Singles;
        else if ([identifier isEqual:@"compilation"]) kind = Compilations;
        else if ([identifier isEqual:@"featured"]) kind = Appearances;
        else return NO;
        BOOL selected = (chip.accessibilityTraits & UIAccessibilityTraitSelected) != 0;
        filter = selected ? @(kind) : @0;
        return selected;
    });
    return filter;
}

+ (void)snapshotChanged:(UIViewController *)controller {
    SGRArtistDiscography *view = objc_getAssociatedObject(controller, &releasesKey);
    if (view) view->_snapshotChanged = YES;
    [controller.viewIfLoaded setNeedsLayout];
}

- (void)applyFilter:(ReleaseKind)filter latest:(NSString *)latest rows:(NSSet *)rows {
    BOOL newMembership = filter == Compilations && rows && ![_compilationRows isEqual:rows];
    if (newMembership) _compilationRows = rows;
    if (!newMembership && _filter == filter && (_latestURI == latest || [_latestURI isEqual:latest])) return;
    _latestURI = latest;
    _filter = filter;
    if (self.selection) [self endSelection];
    [self refresh];
    _fullList.contentOffset = CGPointZero;
}

static BOOL isLatestReleaseHeading(NSString *heading) {
    if (SGRArtistClassifyHeading(heading) == SGRArtistSectionLatest) return YES;
    NSString *normalized = sgr_artistNormHeading(heading);
    return [normalized isEqual:@"new releases"] || [normalized isEqual:@"최신 발매 음악"];
}

static UIView *releaseChips(UIViewController *controller) {
    static char chipsKey;
    return SGRFindByIdentifier(controller.viewIfLoaded, SGRReleaseChipsID, &chipsKey);
}

+ (void)chipsChanged:(UIView *)chips controller:(UIViewController *)controller {
    SGRArtistDiscography *view = objc_getAssociatedObject(controller, &releasesKey);
    if (!view.superview) return;
    NSNumber *selection = SGRArtistReleaseFilter(chips);
    if (selection && selection.unsignedIntegerValue != view->_filter)
        [self layoutReleases:view->_nativeList controller:controller];
    else [view fitList:view->_nativeList chips:chips];
}

+ (void)insetsChanged:(UICollectionView *)list controller:(UIViewController *)controller {
    SGRArtistDiscography *view = objc_getAssociatedObject(controller, &releasesKey);
    if (!view || !view.superview || !view->_fullList || view->_nativeList != list || !list.superview) return;
    [view fitList:list chips:releaseChips(controller)];
}

+ (void)layoutReleases:(UICollectionView *)list controller:(UIViewController *)controller {
    SGRArtistDiscography *view = objc_getAssociatedObject(controller, &releasesKey);
    NSString *artist = list ? originArtist(SGRArtistReleasesOrigin(controller), NULL) : nil;
    BOOL samePage = view && view->_nativeList == list && [view.artist isEqual:artist];
    UIView *chips = releaseChips(controller);
    NSNumber *selection = SGRArtistReleaseFilter(chips);
    ReleaseKind filter = selection.unsignedIntegerValue;
    // Element_List can advance without a collection update. Only Compilations and
    // Show all need its current membership or Latest row on a chip transition.
    BOOL needsRows = selection && samePage && view->_filter != filter && (!filter || filter == Compilations);
    if (samePage && view.superview && !view->_snapshotChanged && selection && !needsRows) {
        [view applyFilter:filter latest:view->_latestURI rows:nil];
        [view fitList:list chips:chips];
        return;
    }
    if (view) view->_snapshotChanged = NO;
    NSDictionary *rows = artist ? [NSClassFromString(@"SGRArtistReleaseRow") rowsIn:nil controller:controller] : nil;
    NSMutableOrderedSet *albums = [NSMutableOrderedSet orderedSet];
    NSString *firstRelease = nil;
    BOOL latestHeading = NO;
    NSMutableSet *laterGroups = [NSMutableSet set];
    NSUInteger headings = 0;
    for (NSIndexPath *path in [rows.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (rows[path] == NSNull.null || ![rows[path] hasPrefix:@"spotify:"]) {
            if (!headings && rows[path] != NSNull.null && SGRedesignedUI())
                latestHeading = isLatestReleaseHeading(rows[path]);
            headings++;
            continue;
        }
        if (![rows[path] hasPrefix:@"spotify:album:"]) continue;
        if (!SGSpotifyValidURI(rows[path], @"album")) {
            [albums removeAllObjects];
            break;
        }
        if (headings == 1) firstRelease = albums.count ? nil : rows[path];
        if (headings > 1) [laterGroups addObject:rows[path]];
        [albums addObject:rows[path]];
    }
    NSSet *required = albums.set;
    // A failed catalog can be retried with just the active pill's rows.
    NSSet *unfiltered = samePage ? view->_unfilteredRows : required;
    if (view && (!samePage ||
                 (!view->_load && required.count && ![view.required isEqual:required] && ![required isSubsetOfSet:view.albums]))) {
        if (view.superview) view->_nativeList.hidden = NO;
        [view removeFromSuperview];
        [view invalidate];
        objc_setAssociatedObject(controller, &releasesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view = nil;
    }
    if (!artist || !list.superview) return;
    if (!required.count) {
        if (view.superview) {
            list.hidden = NO;
            [view removeFromSuperview];
            if (view.selection) [view endSelection];
        }
        return;
    }
    if (!view) {
        view = [[self alloc] initWithFrame:CGRectZero];
        view->_controller = controller;
        view->_nativeList = list;
        view->_artist = [artist copy];
        view->_unfilteredRows = unfiltered;
        view->_required = required;
        view->_load = [SGSpotifyReleaseLoad new];
        objc_setAssociatedObject(controller, &releasesKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak SGRArtistDiscography *weakView = view;
        [view->_load discography:artist rows:albums.array finished:^(NSArray *records) {
            SGRArtistDiscography *disc = weakView;
            if (!disc || disc->_invalidated) return;
            disc->_albums = disc->_load.albums;
            disc->_load = nil;
            if (records) {
                disc->_records = records;
                if (SGRedesignedUI()) {
                    for (UICollectionViewCell *cell in disc->_nativeList.visibleCells) {
                        UIView *cover = SGRHeaderArtworkIn(cell.contentView);
                        if (cover && cover.bounds.size.width == cover.bounds.size.height) {
                            disc->_nativeCoverSide = cover.bounds.size.width;
                            break;
                        }
                    }
                }
                [disc buildFullList];
                [disc hiddenChanged:nil];
            }
            [disc->_controller.viewIfLoaded setNeedsLayout];
        }];
    }
    if (!view->_fullList) return;
    NSString *latest = latestHeading ? firstRelease : nil;
    if (!latest && firstRelease && laterGroups.count) {
        for (SGSpotifyRelease *record in view->_records)
            if ([record.editions containsObject:firstRelease] && [record.editions intersectsSet:laterGroups]) {
                latest = firstRelease;
                break;
            }
    }
    if (!selection && !latest && ![view->_unfilteredRows isSubsetOfSet:required]) {
        for (SGSpotifyRelease *record in view->_records) {
            if (![required intersectsSet:record.editions]) continue;
            ReleaseKind group = record.featured ? Appearances : (ReleaseKind)record.kind;
            if (filter && filter != group) { filter = 0; break; }
            filter = group;
        }
    }
    // A mixed snapshot is not a membership list for the selected chip.
    [view applyFilter:filter latest:latest rows:headings <= 1 ? required : nil];
    [view fitList:list chips:chips];
}
- (void)fitList:(UICollectionView *)list chips:(UIView *)chips {
    if (self.superview != list.superview) [list.superview insertSubview:self aboveSubview:list];
    if (!list.hidden) list.hidden = YES;
    self.backgroundColor = list.backgroundColor ?: UIColor.clearColor;
    self.semanticContentAttribute = list.semanticContentAttribute;
    UIEdgeInsets insets = list.adjustedContentInset;
    insets.top = MAX(insets.top, list.safeAreaInsets.top);
    CGFloat bottom = MAX(0, MAX(insets.bottom, list.safeAreaInsets.bottom));
    insets.bottom = 0;
    if (chips && !chips.hidden && chips.alpha > 0 && ![chips isDescendantOfView:list]) {
        CGRect strip = [chips convertRect:chips.bounds toView:list.superview];
        if (CGRectIntersectsRect(strip, list.frame))
            insets.top = MAX(SGRedesignedUI() ? list.safeAreaInsets.top : insets.top,
                             CGRectGetMaxY(strip) - CGRectGetMinY(list.frame));
    }
    CGRect target = UIEdgeInsetsInsetRect(list.frame, insets);
    if (!CGRectEqualToRect(self.frame, target)) self.frame = target;
    if (!_fullList) return;
    UIEdgeInsets content = UIEdgeInsetsMake(0, 0, bottom, 0);
    if (!UIEdgeInsetsEqualToEdgeInsets(_fullList.contentInset, content))
        _fullList.contentInset = content;
    if (!UIEdgeInsetsEqualToEdgeInsets(_fullList.verticalScrollIndicatorInsets, content))
        _fullList.verticalScrollIndicatorInsets = content;
}
- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange];
    UICollectionView *list = _nativeList;
    if (!_fullList || !self.superview || !list.superview) return;
    [self fitList:list chips:releaseChips(_controller)];
}
- (BOOL)currentArtist:(NSString **)name {
    if (_invalidated) return NO;
    UIView *origin = _fullList ? SGRArtistReleasesOrigin(_controller) : SGRArtistPageOf(self);
    return [_artist isEqual:originArtist(origin, name)];
}
- (void)hiddenChanged:(NSNotification *)note {
    [self filterHidden:SGRArtistHiddenReleases()[_artist] ?: @{}];
}
- (void)colorsChanged:(NSNotification *)note {
    for (UIView *part in _bar.subviews) {
        if (![part isKindOfClass:UIButton.class]) continue;
        UIButton *button = (id)part;
        [button setTitleColor:SGRPrimary() forState:UIControlStateNormal];
        button.tintColor = SGRPrimary();
    }
    [_all setTitleColor:SGRPrimary() forState:UIControlStateNormal];
    _count.textColor = _empty.textColor = SGRSecondary();
    [_fullList reloadData];
}
- (BOOL)compactRows {
    NSInteger layout = SGInt(SGRKeyReleaseLayout, SGRReleaseCompactSelecting);
    return layout == SGRReleaseCompact || (layout == SGRReleaseCompactSelecting && _selection);
}
- (UICollectionViewLayout *)releaseLayout {
    _compact = [self compactRows];
    NSCollectionLayoutDimension *width = [NSCollectionLayoutDimension fractionalWidthDimension:1];
    CGFloat height = _compact ? 9 * SGRGrid : MAX(13 * SGRGrid, _nativeCoverSide + 2 * SGRGrid);
    NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:width
        heightDimension:[NSCollectionLayoutDimension absoluteDimension:height]];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size
        subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]];
    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:group];
    NSCollectionLayoutSize *header = [NSCollectionLayoutSize sizeWithWidthDimension:width
        heightDimension:[NSCollectionLayoutDimension absoluteDimension:SGRReleaseHeadingHeight]];
    section.boundarySupplementaryItems = @[[NSCollectionLayoutBoundarySupplementaryItem
        boundarySupplementaryItemWithLayoutSize:header elementKind:UICollectionElementKindSectionHeader alignment:NSRectAlignmentTop]];
    return [[UICollectionViewCompositionalLayout alloc] initWithSection:section];
}
- (void)buildFullList {
    _fullList = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[self releaseLayout]];
    _fullList.backgroundColor = UIColor.clearColor;
    _fullList.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _fullList.automaticallyAdjustsScrollIndicatorInsets = NO;
    [_fullList registerClass:SGRDiscHeading.class forSupplementaryViewOfKind:UICollectionElementKindSectionHeader withReuseIdentifier:@"heading"];
    for (NSNumber *category in [self fullCategories])
        [_fullList registerClass:SGRDiscCard.class forCellWithReuseIdentifier:category.stringValue];
    _fullList.dataSource = self;
    _fullList.delegate = self;
    [self addSubview:_fullList];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(hiddenChanged:)
        name:SGRArtistHiddenReleasesDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(colorsChanged:)
        name:SGPageThemeDidChange object:nil];
}
- (NSArray<NSNumber *> *)fullCategories {
    return @[@(Latest), @(Albums), @(Singles), @(EPs), @(Compilations), @(Mixtapes), @(Appearances)];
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
    if (![self currentArtist:NULL]) return;
    if (_activateNative && _activateNative()) return;
    SGOpenSpotifyURI([NSURL URLWithString:[_artist stringByAppendingString:@":releases"]]);
}
- (void)overridesChanged:(NSNotification *)note {
    if ([note.name isEqual:SGLocalMusicIndexDidChangeNotification]) {
        if (!SGRArtistReleaseOverrides(_artist)[@"local"]) return;
    } else if (![note.name isEqual:SGRReleasePresentationDidChange] &&
               ![note.name isEqual:SGRArtistLookDidChange] &&
               ![note.object isEqual:_artist]) return;
    [self projectReleases];
    [self refresh];
}
- (void)linkAlbums {
    if (![self currentArtist:NULL]) return;
    SGRLocalAlbumPicker *picker = [[SGRLocalAlbumPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    picker.artist = _artist;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    SGPresentDark(nav);
    [SGTopController() presentViewController:nav animated:YES completion:nil];
}
- (void)projectReleases {
    NSDictionary *page = SGRArtistReleaseOverrides(_artist);
    NSDictionary *labels = SGRReleaseTypeLabels();
    BOOL redesignedList = _fullList && SGRedesignedUI();
    NSInteger details = SGInt(SGRKeyReleaseDetails, -1);
    NSDictionary *kinds = @{@"album":@(Albums), @"single":@(Singles), @"ep":@(_fullList ? EPs : Singles),
                            @"compilation":@(Compilations), @"mixtape":@(Mixtapes)};
    NSDictionary *natural = @{@(Albums):@"album", @(Singles):@"single", @(Compilations):@"compilation"};
    NSMutableDictionary *items = [NSMutableDictionary dictionary];
    NSMutableDictionary *aliases = [NSMutableDictionary dictionary];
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
        NSString *editURI = SGRReleaseEditKey(source, page[@"releases"]);
        NSDictionary *edit = page[@"releases"][editURI];
        NSString *type = edit[@"type"];
        NSString *date = edit[@"date"] ?: source.date;
        SGRDiscRecord *item = [source isKindOfClass:SGRDiscRecord.class] ? (SGRDiscRecord *)source : [SGRDiscRecord new];
        item.uri = source.uri;
        item.editURI = editURI;
        item.title = source.title;
        item.image = source.image;
        item.tracks = source.tracks;
        item.date = date;
        item.featured = source.featured;
        item.editions = source.editions;
        SGReleaseKind kind = source.kind ?: SGAlbums;
        item.kind = source.kind;
        item.shelf = type ? [kinds[type] unsignedIntegerValue] : _fullList && source.featured ? Appearances :
            _fullList && source.ep ? EPs : (ReleaseKind)kind;
        if (!_fullList && !_includesFeatured && !edit[@"date"] && date.length > 4) date = [date substringToIndex:4];
        NSString *term = type ?: natural[@(kind)];
        NSString *label = labels[!type && source.ep ? @"ep" : term];
        NSMutableArray *parts = [NSMutableArray array];
        BOOL nativeSubtitle = redesignedList && !item.local && !edit && !item.featured && details == -1;
        if (nativeSubtitle) {
            if (label) [parts addObject:label];
            if (date.length) [parts addObject:date.length > 4 ? [date substringToIndex:4] : date];
        } else {
            if (details != SGRReleaseType && date.length) [parts addObject:date];
            if ((details == SGRReleaseType || details == SGRReleaseDateAndType || type) && label) [parts addObject:label];
        }
        if (item.local) [parts addObject:SGL(@"settings.localfiles.title", @"Local files")];
        if (item.featured && (_includesFeatured || _fullList)) [parts addObject:SGL(@"settings.artist.hide.appears_on.title", @"Appears on")];
        item.year = [parts componentsJoinedByString:nativeSubtitle ? @" • " : @" · "];
        NSString *category = _titles[@(item.shelf)];
        if ([type isEqual:@"single"]) category = SGL(@"settings.pixie.category.singles", @"Singles");
        else if ([type isEqual:@"ep"]) category = SGL(@"settings.pixie.category.eps", @"EPs");
        item.searchText = fold([NSString stringWithFormat:@"%@ %@ %@ %@ %@s%@ %@", item.title, item.date ?: @"", category,
            labels[term], term, !type && (item.shelf == Singles || source.ep) ? @" eps" : @"", source.artists ?: @""]);
        items[item.uri] = item;
        if (page[@"order"]) for (NSString *uri in item.editions) aliases[uri] = item.uri;
        if ((_fullList || (_includesFeatured && item.local)) && !date.length) [undated addObject:item];
        else [projected addObject:item];
    }
    NSMutableArray *display = [NSMutableArray array];
    for (NSString *uri in page[@"order"]) {
        NSString *key = aliases[uri] ?: uri;
        if (items[key]) [display addObject:items[key]];
        [items removeObjectForKey:key];
    }
    for (SGRDiscRecord *item in (_fullList || _includesFeatured) ? SGSpotifyLatestReleases(projected) : projected)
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
    if ([previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory]) return;
    if (_fullList) [self setNeedsLayout];
    if (!_songs) return;
    CGFloat before = self.height;
    [self sizeSongRows];
    [_songs reloadData];
    [self setNeedsLayout];
    if (before != self.height && _heightChanged) _heightChanged();
}
- (void)buildShelves {
    _titles = @{@(Latest):SGL(@"settings.artist.releases.latest", @"Latest releases"),
                             @(Albums):SGL(@"settings.pixie.category.albums", @"Albums"),
                             @(Singles):_fullList ? SGL(@"settings.pixie.category.singles", @"Singles") :
                                 SGL(@"settings.pixie.category.singles_eps", @"Singles & EPs"),
                             @(EPs):SGL(@"settings.pixie.category.eps", @"EPs"),
                             @(Compilations):SGL(@"settings.pixie.category.compilations", @"Compilations"),
                             @(Mixtapes):SGL(@"settings.artist.disc.mixtapes", @"Mixtapes"),
                             @(Appearances):SGL(@"settings.artist.hide.appears_on.title", @"Appears on")};
    [self projectReleases];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overridesChanged:)
        name:SGRReleasePresentationDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overridesChanged:)
        name:SGRArtistLookDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overridesChanged:)
        name:SGRArtistReleaseOverridesDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overridesChanged:)
        name:SGLocalMusicIndexDidChangeNotification object:SGLocalMusicStore.sharedStore];
    if (SGRArtistReleaseOverrides(_artist)[@"local"]) [SGLocalMusicStore.sharedStore reload];
    if (!_fullList) [self buildSearchShelves];
    _mode = discButton(self, @selector(toggleMode), SGRPrimary());
    UIButton *link = discButton(self, @selector(linkAlbums), SGRPrimary());
    link.accessibilityLabel = SGL(@"settings.artist.disc.link", @"Link local albums");
    UIImage *plus = [UIImage systemImageNamed:@"plus.circle"];
    link.tintColor = SGRPrimary();
    if (_fullList) {
        UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
        config.image = plus;
        config.contentInsets = NSDirectionalEdgeInsetsZero;
        config.imagePadding = SGRGrid;
        config.attributedTitle = [[NSAttributedString alloc] initWithString:link.accessibilityLabel
            attributes:@{NSFontAttributeName:link.titleLabel.font}];
        config.titleLineBreakMode = NSLineBreakByTruncatingTail;
        link.configuration = config;
        link.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        _link = link;
        _mode.contentHorizontalAlignment = UIControlContentHorizontalAlignmentTrailing;
        _hiddenButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _hiddenButton.accessibilityLabel = SGL(@"settings.artist.hidden_releases.title", @"Hidden releases");
        [_hiddenButton setImage:[UIImage systemImageNamed:@"eye.slash"] forState:UIControlStateNormal];
        _hiddenButton.tintColor = SGRPrimary();
        _hiddenButton.showsMenuAsPrimaryAction = YES;
        _bar = [UIView new];
        for (UIButton *button in @[link, _hiddenButton, _mode]) {
            button.clipsToBounds = YES;
            [_bar addSubview:button];
        }
    } else {
        [_mode setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [link setImage:plus forState:UIControlStateNormal];
        [link.widthAnchor constraintEqualToConstant:SGRReleaseHeadingHeight].active = YES;
        UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[_search, link, _mode]];
        bar.spacing = SGRGrid;
        _bar = bar;
    }
    _all = discButton(self, @selector(toggleAll), SGRPrimary());
    _count = [UILabel new];
    _count.textColor = SGRSecondary();
    _count.font = [UIFont systemFontOfSize:14];
    _count.adjustsFontSizeToFitWidth = YES;
    _count.textAlignment = NSTextAlignmentCenter;
    _hide = discButton(self, @selector(confirmHide), UIColor.systemRedColor);
    [_hide setTitle:SGL(@"settings.artist.hidden_releases.hide.selected", @"Hide selected") forState:UIControlStateNormal];
    _actions = [[UIStackView alloc] initWithArrangedSubviews:@[_all, _count, _hide]];
    if (_songs) {
        _songActions = [UIButton buttonWithType:UIButtonTypeSystem];
        [_songActions setImage:[UIImage systemImageNamed:@"ellipsis.circle"] forState:UIControlStateNormal];
        _songActions.tintColor = SGRPrimary();
        _songActions.accessibilityLabel = SGL(@"settings.album.hide.more.title", @"More options");
        _songActions.showsMenuAsPrimaryAction = YES;
        _songActions.menu = [self songMenu];
        NSLayoutConstraint *width = [_songActions.widthAnchor constraintGreaterThanOrEqualToConstant:SGRGlassCircleSize];
        width.priority = UILayoutPriorityDefaultHigh;
        width.active = YES;
        [_actions addArrangedSubview:_songActions];
    }
    _actions.distribution = UIStackViewDistributionFillProportionally;
    _actions.hidden = YES;
    _actions.spacing = SGRGrid;
    _empty = [UILabel new];
    _empty.numberOfLines = 0;
    _empty.lineBreakMode = NSLineBreakByWordWrapping;
    _empty.textAlignment = NSTextAlignmentCenter;
    _empty.textColor = SGRSecondary();
    _empty.font = [UIFont systemFontOfSize:15];
    for (UIView *part in @[_bar, _actions, _empty]) [self addSubview:part];
}
- (void)buildSearchShelves {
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
    _songs = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _songs.backgroundColor = UIColor.clearColor;
    _songs.separatorStyle = UITableViewCellSeparatorStyleNone;
    _songs.scrollsToTop = NO;
    _songs.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self sizeSongRows];
    _songs.dataSource = self;
    _songs.delegate = self;
    [_songs registerClass:SGRDiscSongCell.class forCellReuseIdentifier:@"song"];
    [self addSubview:_songs];
}
- (void)filterHidden:(NSDictionary *)hidden {
    if (!_records || (!_invalidated && [_hidden isEqual:hidden])) return;
    if (!_bar) [self buildShelves];
    _hidden = [hidden copy];
    if (_fullList) {
        _hiddenButton.hidden = !hidden.count;
        NSMutableArray *actions = [NSMutableArray array];
        NSString *artist = _artist;
        for (NSString *uri in hidden) {
            NSString *title = [hidden[uri] firstObject];
            [actions addObject:[UIAction actionWithTitle:title.length ? title : uri image:[UIImage systemImageNamed:@"eye"]
                identifier:nil handler:^(UIAction *action) {
                    SGRArtistSetReleaseHidden(artist, uri, nil, nil, NO);
                }]];
        }
        _hiddenButton.menu = [UIMenu menuWithTitle:SGL(@"settings.artist.hidden_releases.show", @"Show") children:actions];
    }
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
    _songSelection = nil;
    if (_filteredSelection) _selection = nil;
    [self loadSearch];
    _songs.contentOffset = CGPointZero;
    [self refresh];
    if (!_tokens.count) _offsets = nil;
}
static NSSet<NSString *> *visibleReleaseURIs(NSDictionary<NSNumber *, NSArray<SGRDiscRecord *> *> *sections) {
    NSMutableSet *uris = [NSMutableSet set];
    for (NSArray *shelf in sections.allValues)
        for (SGRDiscRecord *release in shelf) [uris addObject:release.uri];
    return uris;
}
- (void)refresh {
    CGFloat previous = self.height;
    BOOL wasLatest = _showsLatest;
    NSMutableDictionary *sections = [NSMutableDictionary dictionary];
    NSMutableArray *results = [NSMutableArray array];
    NSMutableDictionary *contexts = [NSMutableDictionary dictionary];
    BOOL available = NO, featured = NO;
    NSMutableArray *latest = [NSMutableArray array];
    NSSet *hidden = [NSSet setWithArray:_hidden.allKeys];
    for (SGRDiscRecord *item in _display) {
        if ([item hiddenBy:hidden]) continue;
        ReleaseKind shelf = item.shelf;
        if (_filter == Compilations && shelf == Appearances &&
            (item.kind == SGCompilations || [_compilationRows intersectsSet:item.editions])) shelf = Compilations;
        if (_filter && shelf != _filter && !(_filter == Singles && shelf == EPs)) continue;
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
        if (!_filter && _latestURI && [item.editions containsObject:_latestURI]) sections[@(Latest)] = @[item];
        if (_includesFeatured && !_tokens.count) {
            [latest addObject:item];
            featured |= item.featured;
        }
        NSNumber *key = @(shelf);
        if (!sections[key]) sections[key] = [NSMutableArray array];
        [sections[key] addObject:item];
    }
    _showsLatest = featured && !SGHidden(SGRKeyArtistHideLatest);
    if (_showsLatest) {
        sections[@(Latest)] = latest;
        SGSpotifyRelease *first = [sections[@(Latest)] firstObject];
        SGLog(@"artist disc: latest count=%lu featuredFirst=%d date=%@", (unsigned long)latest.count, first.featured, first.date);
    } else if (SGHidden(SGRKeyArtistHideLatest)) {
        [sections removeObjectForKey:@(Latest)];
    }
    if (!_fullList) {
        if (SGHidden(SGRKeyArtistHideAlbums)) [sections removeObjectForKey:@(Albums)];
        if (SGHidden(SGRKeyArtistHideSingles)) {
            [sections removeObjectForKey:@(Singles)];
            [sections removeObjectForKey:@(EPs)];
        }
        if (SGHidden(SGRKeyArtistHideCompilations)) [sections removeObjectForKey:@(Compilations)];
        if (SGHidden(SGRKeyArtistHideAppears)) [sections removeObjectForKey:@(Appearances)];
    }
    if (!available) {
        _selection = nil;
        _tokens = nil;
        _offsets = nil;
        _search.text = @"";
        [_search resignFirstResponder];
        [sections removeAllObjects];
        [results removeAllObjects];
        [contexts removeAllObjects];
    }
    _matches = visibleReleaseURIs(sections);
    [_selection intersectSet:_matches];
    NSDictionary *old = _sections;
    _sections = sections;
    _bar.hidden = !_fullList && !available && !SGRArtistReleaseOverrides(_artist)[@"local"];
    _search.enabled = _mode.enabled = available;
    _results = results;
    _contexts = contexts;
    NSMutableArray *selectable = [NSMutableArray array];
    for (SGSpotifyCredit *track in results)
        if (SGSpotifyValidURI(track.uri, @"track")) [selectable addObject:track.uri];
    _selectableSongs = selectable;
    if (!_selectableSongs.count) _songSelection = nil;
    else if (_songSelection) [_songSelection intersectSet:[NSSet setWithArray:_selectableSongs]];
    _songs.hidden = !available || !results.count;
    NSString *message = !available && !_bar.hidden && SGRArtistReleaseOverrides(_artist)[@"local"] ?
        SGL(@"settings.artist.disc.missing", @"Files unavailable") : nil;
    if (available && _tokens.count) {
        if (_cancel) message = SGL(@"settings.artist.disc.loading", @"Searching songs and collaborations…");
        else {
            if (!_matches.count && !results.count)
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
    if (_fullList) {
        NSMutableArray *categories = [NSMutableArray array];
        for (NSNumber *category in [self fullCategories]) if (sections[category]) [categories addObject:category];
        _categories = categories;
        [_fullList reloadData];
    }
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
    [_songs reloadData];
    if ((previous != self.height || wasLatest != _showsLatest) && _heightChanged) _heightChanged();
}
- (UIMenu *)selectionMenu {
    __weak SGRArtistDiscography *weakSelf = self;
    return [UIMenu menuWithChildren:@[
        [UIAction actionWithTitle:SGL(@"settings.artist.disc.select_songs", @"Select songs")
            image:[UIImage systemImageNamed:@"music.note"] identifier:nil handler:^(UIAction *action) {
                [weakSelf beginSelection:YES];
            }],
        [UIAction actionWithTitle:SGL(@"settings.artist.disc.select_releases", @"Select releases")
            image:[UIImage systemImageNamed:@"square.stack"] identifier:nil handler:^(UIAction *action) {
                [weakSelf beginSelection:NO];
            }]
    ]];
}
- (UIMenu *)songMenu {
    __weak SGRArtistDiscography *weakSelf = self;
    return [UIMenu menuWithChildren:@[
        [UIAction actionWithTitle:SGL(@"settings.album.queue.add", @"Add to Queue")
            image:[UIImage systemImageNamed:@"text.line.first.and.arrowtriangle.forward"] identifier:nil handler:^(UIAction *action) {
                [weakSelf queueSelected];
            }],
        [UIAction actionWithTitle:SGL(@"settings.context_menu.quick.add_to_playlist", @"Add to Playlist")
            image:[UIImage systemImageNamed:@"text.badge.plus"] identifier:nil handler:^(UIAction *action) {
                [weakSelf playlistSelected];
            }],
        [UIAction actionWithTitle:SGL(@"album.search.like", @"Add to Liked Songs")
            image:[UIImage systemImageNamed:@"heart"] identifier:nil handler:^(UIAction *action) {
                [weakSelf likeSelected];
            }]
    ]];
}
- (void)songActionFailed {
    [SGGlassNotice showIn:self.window title:SGL(@"liked.failed", @"Couldn’t update the selected songs.")
                   detail:nil symbol:@"exclamationmark.circle"];
}
- (void)playlistSelected {
    if (!_songSelection.count || ![self currentArtist:NULL]) return;
    if (SGAddTracksToPlaylist(_songSelection.array)) [self endSelection];
    else [self songActionFailed];
}
- (void)queueSelected {
    if (!_songSelection.count || ![self currentArtist:NULL]) return;
    NSOrderedSet *selection = _songSelection;
    NSArray *tracks = [selection.array copy];
    __weak SGRArtistDiscography *weakSelf = self;
    SGQueueTracksWithConfirmation(tracks, self.window, ^{
        if (weakSelf.songSelection == selection && [selection.array isEqual:tracks]) [weakSelf endSelection];
    });
}
- (void)likeSelected {
    if (!_songSelection.count || ![self currentArtist:NULL]) return;
    NSOrderedSet *selection = _songSelection;
    NSArray *tracks = [selection.array copy];
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *uri in tracks) [urls addObject:[NSURL URLWithString:uri]];
    __weak SGRArtistDiscography *weakSelf = self;
    if (!SGAddLikedTracks(urls, ^(BOOL added) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRArtistDiscography *view = weakSelf;
            if (view.songSelection != selection) return;
            if (!added) { [view songActionFailed]; return; }
            if ([selection.array isEqual:tracks]) [view endSelection];
            [SGGlassNotice showIn:view.window title:SGL(@"liked.added", @"Added to Liked Songs") detail:nil symbol:@"heart.fill"];
        });
    })) [self songActionFailed];
}
- (void)updateSelection {
    BOOL selecting = _selection || _songSelection;
    if (_fullList && _compact != [self compactRows])
        [_fullList setCollectionViewLayout:[self releaseLayout] animated:NO];
    _actions.hidden = !selecting;
    _mode.menu = !selecting && _selectableSongs.count ? [self selectionMenu] : nil;
    _mode.showsMenuAsPrimaryAction = _mode.menu != nil;
    [_mode setTitle:discModeTitle(selecting) forState:UIControlStateNormal];
    _all.enabled = _songSelection ? _selectableSongs.count > 0 : _matches.count > 0;
    BOOL all = _songSelection ? _songSelection.count == _selectableSongs.count :
        _selection && _all.enabled && [_matches isSubsetOfSet:_selection];
    [_all setTitle:all ? SGL(@"liked.none", @"Deselect All") : SGL(@"liked.all", @"Select All") forState:UIControlStateNormal];
    _count.text = _songSelection ? [NSString stringWithFormat:SGL(@"liked.selected", @"Selected: %lu"), (unsigned long)_songSelection.count]
        : _selection.count == 1 ? SGL(@"settings.artist.hidden_releases.selected_one", @"1 release selected")
        : [NSString stringWithFormat:SGL(@"settings.pixie.artist.selected_releases", @"%lu releases selected"), (unsigned long)_selection.count];
    _hide.hidden = _songSelection != nil;
    _hide.enabled = _selection.count > 0;
    _songActions.hidden = !_songSelection;
    _songActions.enabled = _songSelection.count > 0;
    _songs.userInteractionEnabled = !_selection;
    _songs.alpha = _selection ? 0.45 : 1;
    for (UICollectionView *rail in self.subviews)
        if ([rail isKindOfClass:UICollectionView.class] && !rail.hidden) {
            rail.alpha = _songSelection ? 0.45 : 1;
            for (SGRDiscCard *card in rail.visibleCells) [card updateCheck];
        }
    [self setNeedsLayout];
}
- (void)beginSelection:(BOOL)songs {
    if (_selection || _songSelection || ![self currentArtist:NULL]) return;
    if (songs) {
        if (!_selectableSongs.count) return;
        _songSelection = [NSMutableOrderedSet orderedSet];
    } else {
        _filteredSelection = _tokens.count > 0;
        _selection = [NSMutableSet set];
    }
    [_search resignFirstResponder];
    [self updateSelection];
    if (songs) [_songs reloadData];
    if (_heightChanged) _heightChanged();
}
- (void)endSelection {
    _selection = nil;
    _songSelection = nil;
    [self updateSelection];
    [_songs reloadData];
    if (_heightChanged) _heightChanged();
}
- (void)toggleMode {
    if (_selection || _songSelection) [self endSelection];
    else if (!_mode.menu) [self beginSelection:NO];
}
- (BOOL)canActOnRelease:(NSString *)uri {
    return [_matches containsObject:uri] && [self currentArtist:NULL];
}
- (void)selectHeld:(NSString *)uri {
    if (![self canActOnRelease:uri]) return;
    if (!_selection) [self beginSelection:NO];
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
    NSDictionary *edit = SGRArtistReleaseOverrides(artist)[@"releases"][item.editURI];
    NSDictionary *labels = SGRReleaseTypeLabels();
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:SGL(@"settings.artist.disc.type", @"Release type")
        message:item.title preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *type in [@[@""] arrayByAddingObjectsFromArray:SGRReleaseTypes()]) {
        NSString *title = labels[type] ?: SGL(@"menu.default", @"Default");
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            SGRArtistSetRelease(artist, item.editURI, edit[@"date"], type.length ? type : nil);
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
    option(SGL(@"settings.artist.disc.date", @"Release date"), ^{ editDate(artist, item.editURI, anchor); });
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
    if (page[@"releases"][item.editURI]) option(SGL(@"settings.artist.disc.reset", @"Reset release details"), ^{
        SGRArtistSetRelease(artist, item.editURI, nil, nil);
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
        if (_fullList && tag == Latest) items = [self editableShelf:item.shelf];
        editRelease(_artist, item, items, _bar, self);
        return;
    }
}
- (SGRDiscRecord *)recordForAlbum:(NSString *)uri {
    SGRDiscRecord *record = nil;
    for (SGRDiscRecord *item in _display) {
        if ([item.uri isEqual:uri]) return item;
        if ([item.editions containsObject:uri]) record = item;
    }
    return record;
}
- (NSDictionary *)editForAlbum:(NSString *)uri {
    SGRDiscRecord *record = [self recordForAlbum:uri];
    return SGRArtistReleaseOverrides(_artist)[@"releases"][record.editURI ?: uri];
}
- (BOOL)albumHidden:(NSString *)uri {
    return _hidden.count && [[self recordForAlbum:uri] hiddenBy:[NSSet setWithArray:_hidden.allKeys]];
}
+ (void)editNativeRelease:(NSString *)uri title:(NSString *)title artist:(NSString *)artist
                   onPage:(UIView *)page allowMoves:(BOOL)allowMoves anchor:(UIView *)anchor {
    SGRArtistDiscography *owner = (id)SGFirstView(page, ^BOOL(UIView *view) {
        return [view isKindOfClass:SGRArtistDiscography.class] && [((SGRArtistDiscography *)view).artist isEqual:artist];
    });
    SGRDiscRecord *record = [owner recordForAlbum:uri];
    NSArray *items = record && allowMoves ? [owner editableShelf:record.shelf] : @[];
    if (!record) {
        record = [SGRDiscRecord new];
        record.uri = uri;
        record.editURI = uri;
        record.title = title;
    }
    editRelease(artist, record, items, anchor, owner);
}
- (void)toggleAll {
    if (_songSelection) {
        if (_songSelection.count == _selectableSongs.count) [_songSelection removeAllObjects];
        else [_songSelection addObjectsFromArray:_selectableSongs];
        [_songs reloadData];
    } else if ([_matches isSubsetOfSet:_selection]) [_selection minusSet:_matches];
    else [_selection unionSet:_matches];
    [self updateSelection];
}
- (void)confirmHide {
    NSString *name;
    if (![self currentArtist:&name]) return;
    NSMutableSet *local = [NSMutableSet set];
    for (NSString *uri in _selection) if (SGRLocalAlbumKey(uri)) [local addObject:uri];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:_count.text
        message:local.count ? SGL(@"settings.artist.disc.hide_local", @"Spotify releases will be hidden on this page. Local albums will be unlinked without deleting files.")
            : SGL(@"settings.artist.hidden_releases.hide.message", @"Only on this artist’s page and its Show all list. Bring it back in Screens › Artists › Hidden releases.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:_hide.currentTitle style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        if (![self currentArtist:NULL] || !self.selection.count) return;
        [local intersectSet:self.selection];
        NSMutableDictionary *titles = [NSMutableDictionary dictionary];
        for (SGSpotifyRelease *item in self->_records)
            if ([self.selection containsObject:item.uri]) titles[item.uri] = item.title;
        [self endSelection];
        if (local.count) SGRArtistSetLocalAlbums(self.artist, local.allObjects, NO);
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
    return [self barInset] + SGRReleaseHeadingHeight * (1 + !_actions.hidden) + _messageHeight + [self songHeight] +
        _sections.count * (SGRReleaseHeadingHeight + SGRReleaseCoverSide + SGRReleaseCaptionHeight);
}
- (void)layoutReleaseBar {
    CGFloat width = _bar.bounds.size.width, height = _bar.bounds.size.height;
    BOOL rtl = _bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    for (UIView *button in _bar.subviews) button.semanticContentAttribute = _bar.semanticContentAttribute;
    CGFloat gap = MIN(SGRGrid, width / 5);
    CGFloat eye = MIN(height, (width - 2 * gap) / 3);
    // Budget for the visible eye and both titles even while the eye is hidden.
    NSDictionary *attributes = @{NSFontAttributeName:_mode.titleLabel.font};
    CGFloat select = [discModeTitle(NO) sizeWithAttributes:attributes].width;
    CGFloat cancel = [discModeTitle(YES) sizeWithAttributes:attributes].width;
    CGFloat mode = MIN(MAX(height, ceil(MAX(select, cancel))), (width - eye - 2 * gap) / 2);
    CGFloat link = width - mode - gap - (_hiddenButton.hidden ? 0 : eye + gap);
    _mode.frame = CGRectMake(rtl ? 0 : width - mode, 0, mode, height);
    _hiddenButton.frame = _hiddenButton.hidden ? CGRectZero :
        CGRectMake(rtl ? mode + gap : link + gap, 0, eye, height);
    _link.frame = CGRectMake(rtl ? width - link : 0, 0, link, height);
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
    if (_fullList) {
        [self layoutReleaseBar];
        _fullList.frame = CGRectMake(0, y, self.bounds.size.width, MAX(0, self.bounds.size.height - y));
        return;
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
    [cell showTrack:SGSpotifyValidURI(track.uri, @"track") ? track.uri : nil selection:_songSelection];
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    if (_selection || ![self currentArtist:NULL] || path.row >= (NSInteger)_results.count) return;
    SGSpotifyCredit *track = _results[path.row];
    if (_songSelection) {
        if (![_selectableSongs containsObject:track.uri]) return;
        if ([_songSelection containsObject:track.uri]) [_songSelection removeObject:track.uri];
        else [_songSelection addObject:track.uri];
        [(SGRDiscSongCell *)[table cellForRowAtIndexPath:path] showTrack:track.uri selection:_songSelection];
        [self updateSelection];
    } else if ([track isKindOfClass:SGRLocalSongCredit.class]) openAlbum(((SGRLocalSongCredit *)track).albumKey);
    else SGOpenSpotifyURI([NSURL URLWithString:track.uri]);
}
- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)list {
    return _fullList ? _categories.count : 1;
}
- (UICollectionReusableView *)collectionView:(UICollectionView *)list viewForSupplementaryElementOfKind:(NSString *)kind
                                atIndexPath:(NSIndexPath *)path {
    SGRDiscHeading *heading = [list dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"heading" forIndexPath:path];
    heading.title.textColor = SGRPrimary();
    heading.title.text = _titles[_categories[path.section]];
    return heading;
}
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section {
    return _sections[_fullList ? _categories[section] : @(list.tag)].count;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    NSNumber *key = _fullList ? _categories[path.section] : @(list.tag);
    SGRDiscCard *cell = [list dequeueReusableCellWithReuseIdentifier:_fullList ? key.stringValue : @"release" forIndexPath:path];
    cell.tag = key.integerValue;
    cell.listRow = _fullList != nil;
    [cell show:_sections[key][path.item] owner:self];
    return cell;
}
- (void)collectionView:(UICollectionView *)list willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path {
    [(SGRDiscCard *)cell updateCheck];
}
- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)path {
    [list deselectItemAtIndexPath:path animated:NO];
    if (_songSelection || ![self currentArtist:NULL]) return;
    SGRDiscRecord *item = _sections[_fullList ? _categories[path.section] : @(list.tag)][path.item];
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
