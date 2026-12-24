#import "Core/SGViewTree.h"
#import "SongRow.h"
#import "Shared/AlbumQueue/AlbumPage.h"
#import "Shared/ContextMenu/SGMenuPageURI.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

static inline UIView *SGSongPageOf(UIView *cell, NSString *identifier) {
    BOOL list = NO;
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v.accessibilityIdentifier isEqual:identifier]) return v;
        if ([v isKindOfClass:UICollectionView.class]) {
            if (list) return nil;
            list = YES;
        }
    }
    return nil;
}

static inline UIView *SGSearchStreamRow(UICollectionViewCell *cell) {
    UIView *list = cell.superview;
    while (list && ![list isKindOfClass:UICollectionView.class]) list = list.superview;
    if (![list.accessibilityIdentifier isEqual:@"search.results"] &&
        ![list.superview.accessibilityIdentifier isEqual:@"FilterSERPViewController"] &&
        ![list.superview.accessibilityIdentifier isEqual:@"AutocompleteSERPViewController"]) return nil;
    static char key;
    return SGFindRemembered(cell.contentView, &key, ^BOOL(UIView *view) {
        return [view.accessibilityIdentifier isEqual:SGSearchTrackRowIdentifier];
    });
}

static inline UIView *SGAlbumStreamRow(UICollectionViewCell *cell, NSString **album) {
    UIView *page = SGSongPageOf(cell, @"CreativeWorkPlatform.CreativeWorkTemplateView");
    if (!page) return nil;
    static char key;
    UIView *row = SGFindIdentifier(cell.contentView, @"Components.UI.RetrievalRowElementUI", &key);
    if (!row) return nil;
    // Shows use the same row and untyped menu ID. Require an album before treating it as a track.
    NSString *uri = nil;
    for (UIResponder *r = page.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        NSString *candidate = SGRPageURI(r, @"spt_pageURI") ?: SGRPageURI(r, @"URI");
        if ([candidate hasPrefix:@"spotify:"]) { uri = candidate; break; }
    }
    uri = SGSongMenuCanonicalURI(uri ?: SGAlbumPageURI(page));
    if (!SGSpotifyValidURI(uri, @"album")) return nil;
    if (album) *album = uri;
    return row;
}
