#import "Core/SGCore.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/LikedSongs/LikedMarks.h"
#import "Shared/SpotifyMetadata/SGSpotifyCounts.h"
#import "Shared/SpotifyMetadata/SGStreamNumber.h"
#import "Popular.h"
#import "SongPage.h"
#import "StreamLabel.h"

@interface SGStreamBinding : NSObject
@property (nonatomic, weak) UIView *row;
@property (nonatomic, copy) NSString *uri, *number;
@end
@implementation SGStreamBinding @end

static char bindingKey;
static BOOL albums, playlists, liked, artistLiked, search, hidePopular;
static NSInteger popularLimit;

static void unbind(UIView *cell) {
    SGStreamBinding *binding = objc_getAssociatedObject(cell, &bindingKey);
    if (!binding) return;
    SGShowStreams(binding.row, nil);
    objc_setAssociatedObject(cell, &bindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void bindTrack(UIView *cell, UIView *row, NSString *uri) {
    SGStreamBinding *binding = objc_getAssociatedObject(cell, &bindingKey);
    if (row && binding.row == row && [binding.uri isEqual:uri]) {
        if (binding.number) SGShowStreams(row, binding.number);
        return;
    }
    unbind(cell);
    if (!cell.window || !row || !SGSpotifyValidURI(uri, @"track")) return;
    binding = [SGStreamBinding new];
    binding.row = row;
    binding.uri = uri;
    objc_setAssociatedObject(cell, &bindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakCell = cell;
    [SGSpotifyTrackCounts.shared loadTrack:uri current:^BOOL {
        UIView *live = weakCell;
        return live.window && objc_getAssociatedObject(live, &bindingKey) == binding &&
            [binding.row isDescendantOfView:live];
    } completion:^(NSNumber *count) {
        binding.number = SGStreamNumber(count);
        if (binding.number) [weakCell setNeedsLayout];
    }];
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
    if (!cell.window || (!albums && !search)) return;
    UIView *row = search ? SGSearchStreamRow(cell) : nil;
    NSString *uri = nil;
    if (row) {
        uri = SGLikedValidTrack([SGSongRow searchTrack:cell.contentView]);
    } else if (albums) {
        row = SGAlbumStreamRow(cell);
        if (row) uri = menuTrack(row);
    }
    bindTrack(cell, row, uri);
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
    UIView *cell = (id)self;
    if (cell.window) [cell setNeedsLayout];
    else unbind(cell);
}
- (void)prepareForReuse {
    unbind((id)self);
    SGPopularReset((id)self);
    %orig;
}
%end

%end

%group SongRows
%hook _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow
- (void)layoutSubviews {
    %orig;
    UIView *row = (id)self;
    if ([row.accessibilityIdentifier isEqual:@"Encore.ListRow"] || [row.accessibilityIdentifier isEqual:@"Track.Row"]) {
        UIView *cell = row.superview;
        while (cell && ![cell isKindOfClass:UICollectionViewCell.class] && ![cell isKindOfClass:UITableViewCell.class])
            cell = cell.superview;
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
    UIScrollView *list = (id)cell.superview;
    while (list && ![list isKindOfClass:UIScrollView.class]) list = (id)list.superview;
    BOOL enabled = NO;
    if (artist) {
        enabled = [list isKindOfClass:UITableView.class] && [list.accessibilityIdentifier isEqual:@"CollectionArtistView.tableView"];
    } else if ([list isKindOfClass:UICollectionView.class] && [cell.accessibilityIdentifier isEqual:@"Playlist.ItemCell"]) {
        UIResponder *owner = list.nextResponder;
        while (owner && ![owner isKindOfClass:UIViewController.class]) owner = owner.nextResponder;
        if (owner) enabled = SGLikedPlaylist((id)owner) ? liked : playlists;
    }
    static char key;
    UIView *row = enabled ? SGFindIdentifier(cell, artist ? @"Track.Row" : @"Encore.ListRow", &key) : nil;
    bindTrack(cell, row, row ? SGLikedTrackURI(list, cell) : nil);
}

%group SongPlaylist
%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell
- (void)layoutSubviews {
    %orig;
    layoutPlaylist((id)self, NO);
}
- (void)didMoveToWindow {
    %orig;
    UIView *cell = (id)self;
    if (cell.window) [cell setNeedsLayout];
    else unbind(cell);
}
- (void)prepareForReuse {
    unbind((id)self);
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
    UIView *cell = (id)self;
    if (cell.window) [cell setNeedsLayout];
    else unbind(cell);
}
- (void)prepareForReuse {
    unbind((id)self);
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
    if (popularLimit || hidePopular || albums || search) {
        %init(SongElements);
    }
    if (popularLimit || hidePopular || albums || search || playlists || liked || artistLiked) {
        %init(SongRows);
    }
    if (playlists || liked) {
        %init(SongPlaylist);
    }
    if (artistLiked) {
        %init(SongArtistLiked);
    }
}
