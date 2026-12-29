// Playlist redesign: the artwork field behind the whole page, and what the switch forces.
//
// Tree (trees/clean/playlist/02.txt:23 and :1096): FTPViewController's view holds the list
// (FTPTouchCancellingCollectionView, called FTPPlaylistCollectionView on 9.2.4, id=SPTFreeTierPlaylistTableView,
// the size of the window) and, after it and so over it, the header (id=PL.Header). Neither scrolls the
// other: the list keeps its frame and the header's y runs from -134 at rest to -529 scrolled, so a field
// put behind both stays still while the cover at the top of the header slides up over it -- which is what
// the Music app does with the page color.
//
// So the field is the page's bottom-most view, the size of the view and bleeding past it, with no backdrop
// of its own: the sharp cover at the top of the header is the picture, and PlaylistHeader.x fades it into
// exactly this field's color. What Spotify paints over the field -- the page, the list and every row, all
// of them the base surface -- is kept clear by the Kit's repaint hook while sgr_playlistRoot is this page.
//
// The color is the main color of the cover the header shows (PlaylistHeader.x hands it over), not its
// bottom edge, and until that has loaded the field is the neutral one, as it is for a playlist with no
// cover at all.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRPageTitle.h"
#import "Playlist.h"

NSString *const SGRPlaylistListIdentifier = @"SPTFreeTierPlaylistTableView";
NSString *const SGRCollectionArtistListIdentifier = @"CollectionArtistView.tableView";

static char kFieldKey;

#pragma mark - the page's field

SGRArtworkField *SGRPlaylistField(UIView *view) {
    return SGRPageFieldOn(view, &kFieldKey);
}

UIColor *SGRPlaylistFieldColor(UIView *view) {
    SGRArtworkField *field = SGRPlaylistField(view);
    return field.fieldColor ?: SGRNeutralField();
}

UIColor *SGRPlaylistResolvedColor(UIView *view) {
    return SGRPlaylistField(view).resolvedColor;
}

BOOL SGRPlaylistSetArtwork(UIView *view, UIImage *image) {
    SGRArtworkField *field = SGRPlaylistField(view);
    if (image) [field setArtwork:image identity:nil animated:YES];
    else [field clearArtwork];
    return field != nil;
}

void SGRPlaylistShowPage(UIView *view) {
    [SGRPlaylistField(view) showPage];
}

// The field goes under the page as its bottom-most view and the repaint hook keeps what Spotify paints over it
// clear. The same for the playlist page and for the page of the songs the user liked by one artist, which is
// Liked Songs' header kit with the artist's photo.
static SGRArtworkField *putFieldUnder(UIView *page) {
    SGRDisableLargeTitle(SGRNavigationPage(page).navigationItem);
    sgr_playlistRoot = page;
    return SGRPageFieldIn(page, &kFieldKey, @"playlist");
}

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *page = ((UIViewController *)self).viewIfLoaded;
    if (!page || page.bounds.size.height < 200) return;
    // The page comes in whole once its cover has been read (Kit/SGRField.h).
    [putFieldUnder(page) holdPage:page];
}

// The page the repaint hook keeps clear is the one on screen; another playlist pushed over this one sets
// itself from its own pass, and this one sets itself again when it comes back.
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    UIView *page = ((UIViewController *)self).viewIfLoaded;
    if (page) sgr_playlistRoot = page;
}
%end

// The songs liked by one artist (CollectionArtistView: the list, then the 207pt header over it, as here).
%hook _TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *page = ((UIViewController *)self).viewIfLoaded;
    if (page && page.bounds.size.height >= 200) [putFieldUnder(page) holdPage:page];
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    UIView *page = ((UIViewController *)self).viewIfLoaded;
    if (page) sgr_playlistRoot = page;
}
%end

static char kColumnKey, kFromSafeAreaKey;
static BOOL sWritingMargins;

// FTP centers the toolbar's readable mask on the list, not on the entire page.
// During a side-player transition the list can extend beyond the page's safe edges.
static UIEdgeInsets songMargins(UIView *list, UIView *page, CGFloat top, CGFloat bottom) {
    CGRect room = [page convertRect:UIEdgeInsetsInsetRect(page.bounds, page.safeAreaInsets) toView:list];
    CGFloat left = MAX(0, CGRectGetMinX(room) - CGRectGetMinX(list.bounds));
    CGFloat right = MAX(0, CGRectGetMaxX(list.bounds) - CGRectGetMaxX(room));
    CGFloat inset = MAX(0, (list.bounds.size.width - left - right - SGRHeaderColumn) / 2);
    // Compositional sections read the physical pair as leading/trailing, then mirror their frames.
    if (SGRRightToLeft(list) && [list isKindOfClass:UICollectionView.class] &&
        [((UICollectionView *)list).collectionViewLayout isKindOfClass:UICollectionViewCompositionalLayout.class])
        return UIEdgeInsetsMake(top, right + inset, bottom, left + inset);
    return UIEdgeInsetsMake(top, left + inset, bottom, right + inset);
}

@interface SGRPlaylistColumn : NSObject
@property(nonatomic) CGFloat width, left, right;
@end
@implementation SGRPlaylistColumn @end

void SGRPlaylistWideMargins(UIScrollView *list) {
    if (!list.window) return;
    UIView *page = SGRPlaylistPageOf(list);
    if (!page) return;
    NSNumber *safe = objc_getAssociatedObject(list, &kFromSafeAreaKey);
    if ([SGRWidePane on:page]) {
        if (!safe) objc_setAssociatedObject(list, &kFromSafeAreaKey, @(list.insetsLayoutMarginsFromSafeArea), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (list.insetsLayoutMarginsFromSafeArea) list.insetsLayoutMarginsFromSafeArea = NO;
    } else if (safe) {
        if (safe.boolValue) list.insetsLayoutMarginsFromSafeArea = YES;
        objc_setAssociatedObject(list, &kFromSafeAreaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (list.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPad) return;
    UIEdgeInsets margins = list.layoutMargins;
    UIEdgeInsets wanted = songMargins(list, page, margins.top, margins.bottom);
    UIEdgeInsets minimum = list.insetsLayoutMarginsFromSafeArea ? list.safeAreaInsets : UIEdgeInsetsZero;
    if (margins.left != MAX(wanted.left, minimum.left) || margins.right != MAX(wanted.right, minimum.right)) {
        sWritingMargins = YES;
        list.layoutMargins = wanted;
        sWritingMargins = NO;
        margins = list.layoutMargins;
    }
    if (![list isKindOfClass:UICollectionView.class]) return;
    UICollectionViewLayout *layout = ((UICollectionView *)list).collectionViewLayout;
    if (![layout isKindOfClass:UICollectionViewCompositionalLayout.class]) return;
    SGRPlaylistColumn *column = objc_getAssociatedObject(list, &kColumnKey);
    if (!column) {
        column = [SGRPlaylistColumn new];
        objc_setAssociatedObject(list, &kColumnKey, column, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat width = list.bounds.size.width;
    if (column.width == width && column.left == margins.left && column.right == margins.right) return;
    // A reversed player animator restores bounds without necessarily discarding
    // the expanded section attributes. Publish the new inputs before invalidating.
    column.width = width;
    column.left = margins.left;
    column.right = margins.right;
    [layout invalidateLayout];
}

// The list paints itself the base surface from its own pass rather than through a layer that the repaint
// hook would hear about, so it is cleared where it is laid out. So is the recommendations heading at the
// bottom of some playlists (This Is ...): Spotify mounts it as a plain UICollectionViewCell straight into the
// list, outside visibleCells, where nothing else clears it and it sat on a black strip. Only the plain class:
// the track cells are subclasses, which PlaylistRows.x already clears.
%group PlaylistList
%hook SGRPlaylistList
- (void)setDirectionalLayoutMargins:(NSDirectionalEdgeInsets)margins {
    BOOL writing = sWritingMargins;
    if (!writing) {
        UIView *list = (UIView *)self, *page = SGRPlaylistPageOf(list);
        if ([SGRWidePane on:page]) {
            UIEdgeInsets own = songMargins(list, page, margins.top, margins.bottom);
            BOOL rtl = SGRRightToLeft(list);
            margins.leading = rtl ? own.right : own.left;
            margins.trailing = rtl ? own.left : own.right;
        }
    }
    sWritingMargins = YES;
    %orig(margins);
    sWritingMargins = writing;
}

- (void)setLayoutMargins:(UIEdgeInsets)margins {
    BOOL writing = sWritingMargins;
    if (!writing) {
        UIView *list = (UIView *)self, *page = SGRPlaylistPageOf(list);
        if ([SGRWidePane on:page]) margins = songMargins(list, page, margins.top, margins.bottom);
    }
    sWritingMargins = YES;
    %orig(margins);
    sWritingMargins = writing;
}

- (void)layoutSubviews {
    // On 9.1.x Spotify adds the notch to margins that already hold the songs in a column.
    if (SGRAppTurns()) ((UIView *)self).insetsLayoutMarginsFromSafeArea = NO;
    // The header sets the leading constraint before Auto Layout gives the list its new width.
    UIView *view = (UIView *)self;
    if (objc_getAssociatedObject(self, &kFromSafeAreaKey) || view.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        SGRPlaylistWideMargins((UIScrollView *)view);
    }
    %orig;
    UIScrollView *list = (UIScrollView *)self;
    if (list.backgroundColor && SGIsBaseSurface(list.backgroundColor.CGColor)) list.backgroundColor = UIColor.clearColor;
    for (UIView *sub in list.subviews) {
        if (![sub isMemberOfClass:UICollectionViewCell.class]) continue;
        SGRClearCellPaint(sub);
        // A new one gets its label after this pass. A short playlist may have no next pass.
        static char kSeenKey;
        if (objc_getAssociatedObject(sub, &kSeenKey)) continue;
        objc_setAssociatedObject(sub, &kSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        dispatch_async(dispatch_get_main_queue(), ^{ if (sub.superview == list) SGRClearCellPaint(sub); });
    }
}
%end

%end
// That page's list is an SPTTableView painted the base surface from its own pass, like the one above. Every
// list of the app is one, so it is told by its identifier first.
%hook SPTTableView
- (void)layoutSubviews {
    %orig;
    UIView *list = (UIView *)self;
    if (![list.accessibilityIdentifier isEqualToString:SGRCollectionArtistListIdentifier]) return;
    SGRPlaylistArtistListed((UITableView *)self);
    if (list.backgroundColor && SGIsBaseSurface(list.backgroundColor.CGColor)) list.backgroundColor = UIColor.clearColor;
}
%end

%ctor {
    // Registered whatever the switch says: the flag rows elsewhere lock to these while it is on.
    SGRedesignForceFlags(@"playlist", @{
        // The page the trees were recorded with (trees/clean/playlist/02.txt).
        @"ios-feature-freetierplaylist.use_collection_view": @YES,
        // More stays in Spotify's own header row, concealed with the rest of the block, and the redesign
        // pins its own glass ⋯ over the page (Kit/SGRActionRow.h). Moving it into the navigation bar --
        // which this flag is Spotify's own way of doing, and which the redesign forced until 2026-09-20 --
        // put it somewhere Spotify empties on the way down the page: scrolled, the bar's trailing slot held
        // an empty 48x44 view and there was no ⋯ anywhere (trees/continuous/1.txt, issue #57).
        @"ios-feature-freetierplaylist.context_menu_in_navigation_bar_enabled": @NO,
        // A row is a cover, a title and an artist. The video badge is none of them.
        @"ios-feature-freetierplaylist.hide_video_badge_for_tracks": @YES,
        // The curation row keeps Sort and Mix and gives the rest up to ⋯ (PlaylistRows.x). It scrolls away
        // with the tracks rather than pinning itself over them, as the Music app's sort does.
        @"ios-feature-freetierplaylist.pin_curation_actions": @NO,
    });
    if (!SGRedesignedUI()) return;
    Class list = SGRPlaylistListClass() ?: SGRPlaylistLegacyListClass();
    if (list) {
        %init(PlaylistList, SGRPlaylistList = list);
    } else {
        SGLog(@"redesign playlist: no compatible playlist collection view");
    }
    %init;
    SGRequireClasses(@[
        @"_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController",
        @"_TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController",
        @"SPTTableView",
    ]);
}
