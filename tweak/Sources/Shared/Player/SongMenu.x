#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/ContextMenu/MenuLayout.h"
#import "Shared/ContextMenu/SheetMenu.h"
#import "Shared/TrackColors/TrackColorSettings.h"
#import "SpeedPitch.h"
#import "PlayerState.h"
#import "SongMenuHeader.h"
#import "SongMenuAlbum.h"
#import "TrackReleasesSheet.h"

@interface SGSongMenuModel : NSObject
@property(nonatomic, readonly) NSString *uri, *album, *trackTitle, *artist;
+ (void)record:(NSArray *)actions uri:(NSString *)uri album:(NSString *)album title:(NSString *)title artist:(NSString *)artist;
+ (instancetype)model:(id)sheet;
@end

@interface SGSongHeader : NSObject
@property(nonatomic, copy) NSString *uri, *album, *artist, *subtitle;
@property(nonatomic, weak) UIView *root;
@property(nonatomic, weak) UILabel *label;
@property(nonatomic, strong) SGSongMenuAlbum *lookup;
@end
@implementation SGSongHeader
@end

static char kSheetHeader;

static void remember(id actions, id uri, id album, id metadata, id title, id artists) {
    if (![actions isKindOfClass:NSArray.class]) return;
    NSDictionary *fields = [metadata isKindOfClass:NSDictionary.class] ? metadata : nil;
    [SGSongMenuModel record:actions uri:SGURIString(uri)
                      album:SGSongMenuText(album) ?: SGSongMenuText(fields[@"album_title"])
                      title:SGSongMenuText(title) ?: SGSongMenuText(fields[@"title"])
                     artist:SGSongMenuText(fields[@"artist_name"]) ?: SGSongMenuText(artists)];
}

%hook _TtC37ContextMenu_PlatformLegacyAdapterImpl16PresenterFactory
- (id)contextMenuPresenterForTrackWithTrackURI:(id)uri trackName:(id)name trackMetadata:(id)metadata playable:(BOOL)playable imageURL:(id)image artists:(id)artists albumName:(id)album albumURI:(id)albumURI viewURI:(id)view contextSourceURI:(id)source metadataTitle:(id)title logContext:(id)log options:(id)options actions:(id)actions {
    remember(actions, uri, album, metadata, name, artists);
    return %orig;
}
- (id)contextMenuPresenterForHeaderImageURL:(id)image headerImagePlaceholder:(id)placeholder imageStyle:(NSInteger)style title:(id)title subtitle:(id)subtitle metadataTitle:(id)metadata actions:(id)actions entityURL:(id)uri options:(id)options {
    remember(actions, uri, nil, nil, title, nil);
    return %orig;
}
%end

static void detach(UIViewController *sheet) {
    SGSongHeader *old = objc_getAssociatedObject(sheet, &kSheetHeader);
    [old.lookup cancel];
    old.lookup = nil;
    if ([old.label.text isEqual:old.subtitle]) SGSongMenuSetSubtitle(old.root, old.label, old.artist);
    objc_setAssociatedObject(sheet, &kSheetHeader, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static NSString *sheetKey(NSString *uri) {
    if (SGSongMenuTrack(uri)) return SGKeyTrackMenuLayout;
    if (!SGNativeUI()) return nil;
    if (SGSpotifyValidURI(uri, @"album")) return SGKeyNativeAlbumMenuLayout;
    if (SGSpotifyValidURI(uri, @"playlist")) return SGKeyNativePlaylistMenuLayout;
    return nil;
}

static BOOL needsDiscovery(UIViewController *sheet, UITableView *table) {
    return table && !SGSheetMenuRead(table) && !SGPlayerMenuReplaced(sheet) &&
        (SGNativeUI() || !SGPlayerMenuIsPlayers(sheet));
}

static void discoverRows(UIViewController *sheet, UITableView *table, SGSongMenuModel *model) {
    NSString *key = sheetKey(model.uri);
    if (!key) return;
    NSMutableDictionary<NSString *, UIAction *> *actions = [NSMutableDictionary dictionary];
    __weak UIViewController *weakSheet = sheet;
    NSString *subject = SGTrackColorSubject(model.uri);
    if (subject && SGTrackColorMenuEnabled()) {
        actions[SGMenuTrackColors] = [UIAction actionWithTitle:SGTrackColorsTitle() image:[UIImage systemImageNamed:@"paintpalette"]
            identifier:SGMenuTrackColors handler:^(UIAction *action) {
            UIViewController *live = weakSheet;
            UIViewController *presenter = live.presentingViewController;
            if (!presenter || live.isBeingDismissed || ![subject isEqual:[SGSongMenuModel model:live].uri]) return;
            [presenter dismissViewControllerAnimated:YES completion:^{
                SGShowTrackColors(presenter, subject);
            }];
        }];
    }
    NSString *uri = model.uri;
    if (SGSpotifyValidURI(uri, @"track")) {
        actions[SGMenuTrackReleases] = [UIAction actionWithTitle:SGL(@"menu.releases", @"View Track Releases") image:[UIImage systemImageNamed:@"square.stack"]
            identifier:SGMenuTrackReleases handler:^(UIAction *action) {
            UIViewController *live = weakSheet;
            if (live.viewIfLoaded.window && !live.isBeingDismissed && [[SGSongMenuModel model:live].uri isEqual:uri])
                SGShowTrackReleases(uri, live);
        }];
        BOOL blocked = SGSongBlocked(uri);
        actions[SGMenuBlockSong] = [UIAction actionWithTitle:blocked ? SGL(@"settings.songblock.unblock", @"Unblock This Song") : SGL(@"settings.songblock.block", @"Block This Song")
            image:[UIImage systemImageNamed:blocked ? @"hand.raised.slash" : @"hand.raised"] identifier:SGMenuBlockSong handler:^(UIAction *action) {
            UIViewController *live = weakSheet;
            if (!live.viewIfLoaded.window || live.isBeingDismissed || SGSongBlocked(uri) != blocked) return;
            SGSongMenuModel *song = [SGSongMenuModel model:live];
            if (![song.uri isEqual:uri]) return;
            SPTPlayerTrack *track = SGPlayerState().track;
            if (![SGSongMenuCanonicalURI(SGURIString(track.URI)) isEqual:uri]) track = nil;
            UIView *root = nil;
            UILabel *title = nil;
            UILabel *artist = SGSongMenuArtistLabel(live.view, &root, &title);
            NSString *credit = SGSongMenuText(track.artistName) ?: SGSongMenuText(song.artist);
            NSString *name = SGSongMenuText(track.trackTitle) ?: SGSongMenuText(song.trackTitle);
            BOOL resolve = !blocked && (!credit || !name);
            if (!credit) {
                SGSongHeader *header = objc_getAssociatedObject(live, &kSheetHeader);
                NSString *line = header.label == artist && [header.uri isEqual:uri] ? header.artist : artist.text;
                // A bullet can belong to the artist. Leave an ambiguous credit blank until TRACK_V4 answers.
                if (![line containsString:@" • "]) credit = SGSongMenuText(line);
            }
            SGSetSongBlocked(uri, name ?: title.text, credit, !blocked);
            if (resolve) {
                NSArray *previous = SGBlockedSongs()[uri];
                [SGSongMenuAlbum loadTrack:uri completion:^(NSString *album, NSString *title, NSString *artist) {
                    if (title.length || artist.length) SGUpdateBlockedSongCredit(uri, previous, title, artist);
                }];
            }
            [live dismissViewControllerAnimated:YES completion:nil];
        }];
    }
    SGSheetMenuUpdate(table, key, actions);
}

static void update(UIViewController *sheet) {
    if (!sheet.viewIfLoaded.window) return;
    UITableView *table = SGTableIn(sheet.view, 6);
    BOOL discover = needsDiscovery(sheet, table);
    BOOL showAlbum = SGHidden(SGKeySongMenuAlbum);
    if (!discover && !showAlbum) return;
    SGSongMenuModel *model = [SGSongMenuModel model:sheet];
    if (discover) discoverRows(sheet, table, model);
    if (!showAlbum) return;
    UIView *root = nil;
    UILabel *label = SGSongMenuArtistLabel(sheet.view, &root, NULL);
    NSString *uri = label.text.length ? model.uri : nil;
    SGSongHeader *active = objc_getAssociatedObject(sheet, &kSheetHeader);
    if (active && (active.label != label || ![active.uri isEqual:uri])) {
        detach(sheet);
        active = nil;
    }
    if (!SGSongMenuTrack(uri)) return;
    if (!active) {
        active = [SGSongHeader new];
        active.uri = uri;
        active.label = label;
        active.root = root;
        objc_setAssociatedObject(sheet, &kSheetHeader, active, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![label.text isEqual:active.subtitle]) active.artist = label.text;
    NSString *album = SGSongMenuText(model.album) ?: active.album;
    if (SGLocalFileIs(uri)) album = SGSongMenuText(SGLocalFileInfo(uri)[@"album"]) ?: album;
    if (!album) {
        SPTPlayerTrack *track = SGPlayerState().track;
        if ([SGSongMenuCanonicalURI(SGURIString(track.URI)) isEqual:uri]) {
            NSDictionary *metadata = track.metadata;
            if ([metadata isKindOfClass:NSDictionary.class]) album = SGSongMenuText(metadata[@"album_title"]);
        }
    }
    if (!album && !active.lookup && !SGLocalFileIs(uri)) {
        active.lookup = [SGSongMenuAlbum new];
        __weak UIViewController *weakSheet = sheet;
        __weak SGSongHeader *weakHeader = active;
        [active.lookup load:uri completion:^(NSString *name) {
            UIViewController *live = weakSheet;
            SGSongHeader *header = weakHeader;
            if (!live || !header || objc_getAssociatedObject(live, &kSheetHeader) != header) return;
            header.album = name;
            update(live);
        }];
        return;
    }
    if (album) {
        active.subtitle = SGSongMenuSubtitle(active.artist, album);
        SGSongMenuSetSubtitle(root, label, active.subtitle);
    }
}

%hook _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewDidLayoutSubviews {
    %orig;
    update((UIViewController *)self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    update((UIViewController *)self);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    UIViewController *sheet = (UIViewController *)self;
    SGSheetMenuDidDisappear(SGTableIn(sheet.viewIfLoaded, 6));
    detach(sheet);
}
%end

// The controller can finish appearing before the asynchronous item factories
// populate tableBinder. Revisit the header when Spotify installs those rows.
%hook _TtC24ContextMenu_InternalImplP33_8435B466A27588C97AB8E35FE583992A20ContextMenuTableView
- (void)reloadData {
    UITableView *table = (UITableView *)self;
    BOOL external = SGSheetMenuWillReload(table);
    %orig;
    if (!external) return;
    for (UIResponder *owner = table.nextResponder; owner; owner = owner.nextResponder) {
        if ([owner isKindOfClass:UIViewController.class]) {
            UIViewController *sheet = (UIViewController *)owner;
            if (!sheet.viewIfLoaded.window) return;
            // Spotify lays out the table immediately after reloadData returns.
            BOOL discover = needsDiscovery(sheet, table);
            if (discover) discoverRows(sheet, table, [SGSongMenuModel model:sheet]);
            if (SGHidden(SGKeySongMenuAlbum) || (discover && !SGSheetMenuRead(table))) [sheet.viewIfLoaded setNeedsLayout];
            break;
        }
    }
}
%end
