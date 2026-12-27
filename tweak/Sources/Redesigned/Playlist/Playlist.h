// The playlist redesign: Spotify's playlist page kept, with its controllers, its header and its list, and
// laid out the way the Music app lays a playlist out. Liked Songs and a playlist of the user's own are the
// same page (trees/clean/liked-songs/01.txt, own-playlist/01.txt: one FTPViewController, one
// SPTFreeTierPlaylistEncoreHeaderViewController), so one redesign covers all three. Album and artist pages
// are built by another framework and are left alone. The page of the songs the user liked by one artist
// (CollectionArtist_ArtistImpl) is the same header kit with no cover, like Liked Songs, and is given the same files.
//
//     PlaylistField.x   the artwork field behind the whole page, the artwork it is read from, the flags
//                       the screen forces
//     PlaylistHeader.x  the header: the cover full bleed at the top dissolving into the field, the title,
//                       the creator and the length centered under it, and one row of glass controls --
//                       shuffle, a prominent Play capsule, add, and more where Spotify still has it
//     PlaylistLiked.x   pictures and room for them on the three pages with no artwork of their own
//     LikedCovers.x     the chosen Liked Songs cover elsewhere in Spotify
//     PlaylistChipsGlass.x  the genre and action chips on Liquid Glass, from iOS 26
//     PlaylistRows.x    the track rows on the field with no surface of their own, rounded artwork, a
//                       hairline between them, and the curation pills collapsed
//     PlaylistRecommendations.x and .swift   the extender sections below the tracks
//     PlaylistMenu.x    Sort and Mix, the two of the curation pills the ⋯ menu does not already offer,
//                       put on that menu's own sheet
//     PlaylistSettings.m the redesign's Playlists page
//
// Every hook installs only while Redesigned UI is on (SGRedesignedUI); the native look's do not then.
// Threading: main thread only.
#import <UIKit/UIKit.h>
#import "PlaylistMetadataFilter.h"

// Read at launch, each on until switched off (PlaylistSettings.m). PlaylistHeader.x: a tap on the header's
// picture opens the cover full screen (Kit/SGRCoverViewer.h).
#define SGRKeyPlaylistCoverViewer @"spotifyglass.redesign.playlist.coverViewer"
#define SGRKeyPlaylistHeaderStyle @"spotifyglass.redesign.playlist.headerStyle"
#define SGRKeyPlaylistDisc @"spotifyglass.redesign.playlist.disc"
typedef NS_ENUM(NSInteger, SGRPlaylistDisc) {
    SGRPlaylistDiscOff, SGRPlaylistCD, SGRPlaylistVinyl
};
#define SGRKeyGlassAddButtons @"spotifyglass.redesign.playlist.glassAddButtons"
#define SGRKeyPlaylistMotion @"spotifyglass.redesign.playlist.motion"
#define SGRKeyPlaylistCreatorLine @"spotifyglass.redesign.playlist.creatorLine"
#define SGRKeyPlaylistCreatorPicture @"spotifyglass.redesign.playlist.creatorPicture"
#define SGRKeyPlaylistDescription @"spotifyglass.redesign.playlist.description"
// PlaylistRows.x: the curation pills over the first track closed up.
#define SGRKeyPlaylistHideCuration @"spotifyglass.redesign.playlist.hide.curation"
#define SGRKeyPlaylistGlassChips @"spotifyglass.redesign.playlist.glassChips"
// PlaylistRecommendations.x: the recommendation component's heading, tracks and Refresh. Off by default;
// reopening a playlist applies changes, without restarting Spotify.
#define SGRKeyPlaylistHideRecommendations @"spotifyglass.redesign.playlist.hide.recommendations"
// PlaylistMenu.x: Sort and Mix on the ⋯ sheet.
#define SGRKeyPlaylistMenuSortMix @"spotifyglass.redesign.playlist.menuSortMix"
// Granular Playlist show/hide toggles (all default shown / SGShownRow).
#define SGRKeyPlaylistHideCount @"spotifyglass.redesign.playlist.hide.count"
#define SGRKeyPlaylistHideLength @"spotifyglass.redesign.playlist.hide.length"
#define SGRKeyPlaylistHideSaves @"spotifyglass.redesign.playlist.hide.saves"
#define SGRKeyPlaylistHideRowCovers @"spotifyglass.redesign.playlist.hide.rowCovers"
#define SGRKeyPlaylistHideAddedByPicture @"spotifyglass.redesign.playlist.hide.addedByPicture"
// Local playlist name & description overrides (dictionary: playlist URI -> @{@"name": ..., @"description": ...}).
#define SGRKeyPlaylistEdits @"spotifyglass.redesign.playlist.edits"
#define SGRPlaylistEditsDidChange @"SGRPlaylistEditsDidChange"

// Dedicated Liked Songs settings (applied when SGRPlaylistModelIsLiked(model) is YES).
#define SGRKeyLikedHeaderStyle @"spotifyglass.redesign.liked.headerStyle"
#define SGRKeyLikedHidePills @"spotifyglass.redesign.liked.hide.pills"
#define SGRKeyLikedFindStays @"spotifyglass.redesign.liked.findStays"
#define SGRKeyLikedHideCount @"spotifyglass.redesign.liked.hide.count"
#define SGRKeyLikedHideLength @"spotifyglass.redesign.liked.hide.length"
#define SGRKeyLikedHideRowCovers @"spotifyglass.redesign.liked.hide.rowCovers"
#define SGRKeyLikedRowLine @"spotifyglass.redesign.liked.rowLine"
#define SGRKeyLikedHideChecks @"spotifyglass.redesign.liked.hide.checks"

static inline SGRLikedRowLine SGRLikedRowLineNow(void) {
    id raw = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyLikedRowLine];
    return [raw isKindOfClass:NSNumber.class] ? SGRLikedRowLineFromInteger([raw integerValue]) : SGRLikedRowLineArtist;
}

static inline NSDictionary<NSString *, NSString *> *SGRPlaylistEditForURI(NSString *uri) {
    if (!sgr_validPlaylistURI(uri)) return nil;
    id raw = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPlaylistEdits];
    return SGRPlaylistEditsValid(raw) ? ((NSDictionary *)raw)[uri] : nil;
}

UIViewController *SGRPlaylistSettingsPage(void);
UIViewController *SGRLikedSettingsPage(void);

// PlaylistHeader.x helpers shared with PlaylistRows.x and PlaylistMenu.x.
BOOL SGRPlaylistPageIsLiked(UIView *view);
BOOL SGRPlaylistPageEditInfo(UIView *page, NSString **uri, NSString **spotifyName, NSString **spotifyDescription, UIView **anchor);

// The page's list (trees/clean/playlist/02.txt:23).
extern NSString *const SGRPlaylistListIdentifier;
extern const CGFloat SGRPlaylistTrackHeight;
static inline Class SGRPlaylistListClass(void) {
    return NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25FTPPlaylistCollectionView");
}
static inline Class SGRPlaylistLegacyListClass(void) {
    return NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl32FTPTouchCancellingCollectionView");
}
extern NSString *const SGRCollectionArtistListIdentifier;
// PlaylistMenu.x. The row of curation pills over the first track (own-playlist/01.txt:33).
extern NSString *const SGRPlaylistCurationIdentifier;
// The page keeps the curation row the cell `cell` is laying out, so the ⋯ sheet has Spotify's own Sort and
// Mix buttons to fire once the list has scrolled past them. Does nothing for any other cell.
void SGRPlaylistTakeCuration(UIView *cell);
// And keeps Spotify's own Sort button from the header's find-on-page toolbar, which sorts the same list
// and, unlike the pill, is in the header rather than in a cell the list reuses.
void SGRPlaylistTakeSort(UIView *page, UIView *button);

// The playlist page `view` is on, or nil: SPTFreeTierPlaylistEncoreHeaderViewController's own view, the one
// the tree names PL.Header, for anything under the header, and FTPViewController's view for the list.
UIViewController *SGRPlaylistHeaderOf(UIView *view);

@protocol SGPlaylistHeaderScroll
- (void)forceLayoutUpdate;
@end

@protocol SGPlaylistHeaderLeast
@property (nonatomic, readonly) double minimumHeaderHeight;
- (void)headerHeightDidChange:(double)minimum;
@end

@protocol SGPlaylistHeaderHeights
@property (nonatomic) double fullHeaderHeight;
@property (nonatomic, readonly) double topAccessoryViewHeight;
@property (nonatomic, readonly) NSLayoutConstraint *layoutGuideHeightConstraint;
@property (nonatomic, weak, readonly) UIScrollView *parentScrollView;
@property (nonatomic, weak, readonly) id<SGPlaylistHeaderScroll> entityHeaderViewController;
@property (nonatomic, readonly) id<SGPlaylistHeaderLeast> headerController;
- (void)update;
@end

// The page `view` is on -- FTPViewController's own view, the one the field and the pinned ⋯ belong to --
// or nil when it is on no playlist page.
UIView *SGRPlaylistPageOf(UIView *view);
void SGRPlaylistWideMargins(UIScrollView *list);

// PlaylistField.x. The field belongs to the page `view` is on, found by walking up from it, so two playlist
// pages on the navigation stack keep a field each.
@class SGRArtworkField;
SGRArtworkField *SGRPlaylistField(UIView *view);
// The color the page's field is showing, SGRNeutralField() before one has been read: what the header's
// cover has to dissolve into for there to be no seam.
UIColor *SGRPlaylistFieldColor(UIView *view);
UIColor *SGRPlaylistResolvedColor(UIView *view);
// NO until the field is attached. The same image again is a no-op; nil withdraws the current artwork.
BOOL SGRPlaylistSetArtwork(UIView *view, UIImage *image);
// The page `view` is on has no cover to wait for: shown now rather than after the field's limit.
void SGRPlaylistShowPage(UIView *view);
CGFloat SGRPlaylistRestingOffset(UIScrollView *list);
void SGRPlaylistBindFind(UIScrollView *list, UIView *field);

void SGRPlaylistRaiseFixed(UIView *layout, CGFloat height, CGFloat bar, CGFloat room);
BOOL SGRPlaylistModelIsLiked(id model);
BOOL SGRPlaylistModelIsLocalFiles(id model);
BOOL SGRPlaylistLikedFit(id controller, UIView *layout, CGFloat bar);
UIImage *SGRPlaylistDrawnCover(id model, UIView *layout);
UIImage *SGRLikedSongsCover(NSInteger style);
void SGRLikedCoversChanged(UIImage *before, UIImage *now);

BOOL SGRPlaylistArtistFit(UIView *root, UIView *layout, UIScrollView *list);
void SGRPlaylistArtistSettle(UIScrollView *list, UIView *root);
UIImage *SGRPlaylistArtistPhoto(UIView *root, UIView *layout);
void SGRPlaylistArtistTighten(UITableView *list, UIView *layout);
NSString *SGRPlaylistArtistCount(UITableView *list);
void SGRPlaylistArtistListed(UITableView *list);
