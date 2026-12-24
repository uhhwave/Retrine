#import "Core/SGCore.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/LikedSongs/LikedMarks.h"
#import "Shared/TrackColors/TrackColors.h"
#import "Shared/TrackColors/TrackInk.h"
#import "Settings/SGModPage.h"
#import "Popular.h"
#import "SongPage.h"
#import "StreamLabel.h"

#import "StreamBinding.inc"

static BOOL albums, playlists, liked, artistLiked, search, hidePopular;
static NSInteger popularLimit;
static NSHashTable<UIView *> *visibleCells;

static void resetCell(UIView *cell) {
    unbind(cell);
    SGClearTrackInk(cell);
}

static void moved(UIView *cell) {
    if (cell.window) {
        [visibleCells addObject:cell];
        [cell setNeedsLayout];
    } else {
        [visibleCells removeObject:cell];
        resetCell(cell);
    }
}

static void paint(UIView *cell, UIView *row, NSString *track, NSString *album) {
    if (!track || !SGTrackColors().count || ((cell.accessibilityTraits | row.accessibilityTraits) & UIAccessibilityTraitNotEnabled)) {
        SGClearTrackInk(cell);
        return;
    }
    NSNumber *title = SGTrackColorRGB(SGTrackColorTitle, track, album);
    NSNumber *artist = SGTrackColorRGB(SGTrackColorArtist, track, album);
    SGSetTrackInk(cell, title ? SGSongTitleLabel(row) : nil, title ? SGColorRGB(title.integerValue) : nil,
                  artist ? SGSongArtistLabel(row) : nil, artist ? SGColorRGB(artist.integerValue) : nil);
}

static NSString *menuTrack(UIView *row) {
    static char key;
    return SGSpotifyTrackFromMenu(SGFindIdentifier(row, SGAlbumQueueButtonPrefix, &key).accessibilityIdentifier);
}

static SGPopularSong popularSong(UICollectionViewCell *cell) {
    return SGSongPageOf(cell, @"creator-page") ? SGPopularSongIn(cell.contentView) : (SGPopularSong){0};
}

static void layoutElement(UICollectionViewCell *cell) {
    if (popularLimit || hidePopular) SGPopularLayout(cell, popularSong(cell), popularLimit, hidePopular);
    if (!cell.window) return;
    UIView *row = search ? SGSearchStreamRow(cell) : nil;
    NSString *uri = nil, *album = nil;
    if (row) {
        uri = SGLikedValidTrack([SGSongRow searchTrack:cell.contentView]);
    } else if (albums || SGTrackColors().count) {
        row = SGAlbumStreamRow(cell, &album);
        if (row) uri = menuTrack(row);
    }
    BOOL colorable = album && uri && SGTrackColors().count && ![SGSongRow albumTrackDisabled:cell.contentView];
    paint(cell, row, colorable ? uri : nil, album);
    if (albums || search) bindTrack(cell, row, album && !albums ? nil : uri, SGSpotifyTrackCounts.shared);
}

%group NativePopularSizing
%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = %orig;
    UICollectionViewCell *cell = (id)self;
    SGPopularFit(cell, popularSong(cell), popularLimit, result);
    return result;
}
%end
%end

%group SongElements
%hook _TtC12Element_List18CollectionViewCell
- (void)layoutSubviews {
    %orig;
    layoutElement((id)self);
}
- (void)didMoveToWindow {
    %orig;
    moved((id)self);
}
- (void)prepareForReuse {
    resetCell((id)self);
    SGPopularReset((id)self);
    %orig;
}
%end

%end

static void layoutPlaylist(UIView *cell, BOOL artist);

%group SongRows
%hook _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow
- (void)layoutSubviews {
    %orig;
    UIView *row = (id)self;
    if ([row.accessibilityIdentifier isEqual:@"Encore.ListRow"] || [row.accessibilityIdentifier isEqual:@"Track.Row"]) {
        UIView *cell = row.superview;
        while (cell && ![cell isKindOfClass:UICollectionViewCell.class] && ![cell isKindOfClass:UITableViewCell.class])
            cell = cell.superview;
        if ([cell isKindOfClass:%c(_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell)]) {
            layoutPlaylist(cell, NO);
            return;
        }
        if ([cell isKindOfClass:%c(SPTEncoreSwipeableTableViewCell)]) {
            layoutPlaylist(cell, YES);
            return;
        }
        SGStreamBinding *binding = objc_getAssociatedObject(cell, &bindingKey);
        if (binding.row == row && binding.number) SGShowStreams(row, binding.number);
        return;
    }
    if (![row.accessibilityIdentifier hasPrefix:@"Components.UI.RetrievalRowElementUI"] &&
        ![row.accessibilityIdentifier isEqual:SGSearchTrackRowIdentifier]) return;
    UIView *v = row.superview;
    while (v && ![v isKindOfClass:UICollectionViewCell.class]) v = v.superview;
    if ([v isKindOfClass:%c(_TtC12Element_List18CollectionViewCell)]) layoutElement((id)v);
}
%end
%end

static void layoutPlaylist(UIView *cell, BOOL artist) {
    if (!cell.window) return;
    BOOL streams = artist ? artistLiked : playlists || liked;
    BOOL colors = SGTrackColors().count != 0;
    if (!streams && !colors) { SGClearTrackInk(cell); return; }
    UIScrollView *list = (id)cell.superview;
    while (list && ![list isKindOfClass:UIScrollView.class]) list = (id)list.superview;
    BOOL supported = NO;
    if (artist) {
        supported = [list isKindOfClass:UITableView.class] && [list.accessibilityIdentifier isEqual:@"CollectionArtistView.tableView"];
    } else if ([list isKindOfClass:UICollectionView.class] && [cell.accessibilityIdentifier isEqual:@"Playlist.ItemCell"]) {
        UIResponder *owner = list.nextResponder;
        while (owner && ![owner isKindOfClass:UIViewController.class]) owner = owner.nextResponder;
        supported = owner != nil;
        if (owner && liked != playlists) streams = SGLikedPlaylist((id)owner) ? liked : playlists;
    }
    static char key;
    UIView *row = supported && (streams || colors) ? SGFindIdentifier(cell, artist ? @"Track.Row" : @"Encore.ListRow", &key) : nil;
    BOOL disabled = NO;
    NSString *uri = row ? SGListRowURI(list, cell, colors ? &disabled : NULL) : nil;
    paint(cell, row, colors && !disabled && SGSongMenuTrack(uri) ? SGTrackColorSubject(uri) : nil, nil);
    if (streams) bindTrack(cell, row, uri, SGSpotifyTrackCounts.shared);
    else unbind(cell);
}

%group SongPlaylist
%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell
- (void)layoutSubviews {
    %orig;
    layoutPlaylist((id)self, NO);
}
- (void)didMoveToWindow {
    %orig;
    moved((id)self);
}
- (void)prepareForReuse {
    resetCell((id)self);
    %orig;
}
%end
%end

%group SongArtistLiked
%hook SPTEncoreSwipeableTableViewCell
- (void)layoutSubviews {
    %orig;
    layoutPlaylist((id)self, YES);
}
- (void)didMoveToWindow {
    %orig;
    moved((id)self);
}
- (void)prepareForReuse {
    resetCell((id)self);
    %orig;
}
%end
%end

%ctor {
    BOOL native = SGNativeUI();
    albums = SGStreamsEnabled(SGKeyAlbumStreams, native);
    playlists = SGStreamsEnabled(SGKeyPlaylistStreams, native);
    liked = SGStreamsEnabled(SGKeyLikedStreams, native);
    artistLiked = SGStreamsEnabled(SGKeyArtistLikedStreams, native);
    search = SGStreamsEnabled(SGKeySearchStreams, native);
    hidePopular = SGFlag(SGKeyHidePopularStreams, NO);
    popularLimit = SGPopularLimit();
    if (native && popularLimit) {
        %init(NativePopularSizing);
    }
    visibleCells = [NSHashTable weakObjectsHashTable];
    [NSNotificationCenter.defaultCenter addObserverForName:SGTrackColorsChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
        for (UIView *cell in visibleCells) [cell setNeedsLayout];
    }];
    %init(SongElements);
    %init(SongRows);
    %init(SongPlaylist);
    %init(SongArtistLiked);
}
