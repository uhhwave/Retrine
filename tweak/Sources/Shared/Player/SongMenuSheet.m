#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "PlayerState.h"
#import "SongMenuSheet.h"
#import "SongMenuAlbum.h"

@interface SGSongHeader : NSObject
@property(nonatomic, copy) NSString *uri, *original, *subtitle;
@property(nonatomic, strong) SGSongMenuRecord *record;
@property(nonatomic, weak) UIView *root;
@property(nonatomic, weak) UILabel *label;
@property(nonatomic, strong) SGSongMenuAlbum *lookup;
@end
@implementation SGSongHeader
@end

static char kSheetHeader;

BOOL SGSongMenuSheetLoading(UIViewController *sheet) {
    SGSongHeader *header = objc_getAssociatedObject(sheet, &kSheetHeader);
    return header.lookup.loading;
}

void SGSongMenuDetach(UIViewController *sheet) {
    SGSongHeader *old = objc_getAssociatedObject(sheet, &kSheetHeader);
    if (!old) return;
    [old.lookup cancel];
    if ([old.label.text isEqual:old.subtitle]) SGSongMenuSetSubtitle(old.root, old.label, old.original);
    objc_setAssociatedObject(sheet, &kSheetHeader, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

NSString *SGSongMenuSheetArtist(UIViewController *sheet, NSString *uri, UILabel *label) {
    SGSongHeader *header = objc_getAssociatedObject(sheet, &kSheetHeader);
    return header.label == label && [header.uri isEqual:uri] ? header.record.trackArtist ?: header.original : label.text;
}

NSString *SGSongMenuSheetSubtitle(UIViewController *sheet, SGSongMenuModel *model, SPTPlayerTrack *player) {
    NSString *playing = SGSongMenuCanonicalURI(SGURIString(player.URI));
    NSString *uri = model.uri ?: playing;
    SGSongHeader *active = objc_getAssociatedObject(sheet, &kSheetHeader);
    if (![active.uri isEqual:uri]) {
        SGSongMenuDetach(sheet);
        active = nil;
    }
    if (!SGSongMenuTrack(uri)) return nil;
    if (!active && sheet) {
        active = [SGSongHeader new];
        active.uri = uri;
        objc_setAssociatedObject(sheet, &kSheetHeader, active, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!player) {
        player = SGPlayerState().track;
        playing = SGSongMenuCanonicalURI(SGURIString(player.URI));
    }
    if (![playing isEqual:uri]) player = nil;
    UIView *root = nil;
    UILabel *label = active ? SGSongMenuArtistLabel(sheet.viewIfLoaded, &root, NULL) : nil;
    if (active.label != label || ![label.text isEqual:active.subtitle]) {
        active.label = label;
        active.root = root;
        active.original = label.text;
    }
    NSDictionary *local = SGLocalFileIs(uri) ? SGLocalFileInfo(uri) : nil;
    NSDictionary *metadata = player.metadata;
    NSString *album = SGSongMenuText(local[@"album"]) ?: SGSongMenuText(model.album);
    if (!album && [metadata isKindOfClass:NSDictionary.class]) album = SGSongMenuText(metadata[@"album_title"]);
    if (active && !active.lookup && !SGLocalFileIs(uri)) {
        active.lookup = [SGSongMenuAlbum new];
        __weak UIViewController *weakSheet = sheet;
        __weak SGSongHeader *weakHeader = active;
        [active.lookup load:uri completion:^(SGSongMenuRecord *record) {
            UIViewController *live = weakSheet;
            SGSongHeader *header = weakHeader;
            if (!live || !header || objc_getAssociatedObject(live, &kSheetHeader) != header) return;
            header.record = record;
            [live.viewIfLoaded setNeedsLayout];
        }];
    }
    album = album ?: active.record.album;
    NSString *artist = SGSongMenuCredit(SGSongMenuText(model.artist),
        SGTrackArtists(nil, metadata) ?: SGSongMenuText(player.artistName) ?: SGSongMenuMetadataArtists(metadata));
    artist = SGSongMenuText(local[@"artist"]) ?: SGSongMenuCredit(active.record.trackArtist, artist);
    NSString *original = SGSongMenuText(active.original);
    if (album && [original hasSuffix:[@" • " stringByAppendingString:album]])
        original = [original substringToIndex:original.length - album.length - @" • ".length];
    artist = SGSongMenuCredit(artist, original);
    NSString *albumArtist = active.record.albumArtist;
    if (albumArtist && (!artist.length || ![albumArtist isEqual:@"Various Artists"])) artist = albumArtist;
    NSString *subtitle = SGSongMenuSubtitle(artist, album);
    active.subtitle = subtitle;
    if (label.text.length) SGSongMenuSetSubtitle(root, label, subtitle);
    return subtitle;
}
