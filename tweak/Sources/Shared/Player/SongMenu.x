#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/ContextMenu/MenuLayout.h"
#import "Shared/ContextMenu/SheetMenu.h"
#import "Shared/TrackColors/TrackColorSettings.h"
#import "SpeedPitch.h"
#import "PlayerState.h"
#import "SongMenuSheet.h"
#import "SongMenuAlbum.h"
#import "TrackReleasesSheet.h"

@interface SGSongMenuModel (Presenter)
+ (void)record:(NSArray *)actions uri:(NSString *)uri album:(NSString *)album title:(NSString *)title artist:(NSString *)artist;
@end

static void remember(id actions, id uri, id album, id metadata, id title, id artists) {
    if (![actions isKindOfClass:NSArray.class]) return;
    NSDictionary *fields = [metadata isKindOfClass:NSDictionary.class] ? metadata : nil;
    [SGSongMenuModel record:actions uri:SGURIString(uri)
                      album:SGSongMenuText(album) ?: SGSongMenuText(fields[@"album_title"])
                      title:SGSongMenuText(title) ?: SGSongMenuText(fields[@"title"])
                     artist:SGSongMenuArtists(fields, artists)];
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

NSDictionary<NSString *, UIAction *> *SGSongMenuActions(UIViewController *sheet, NSString *uri) {
    NSMutableDictionary<NSString *, UIAction *> *actions = [NSMutableDictionary dictionary];
    __weak UIViewController *weakSheet = sheet;
    NSString *subject = SGTrackColorSubject(uri);
    if (subject && SGTrackColorMenuEnabled()) {
        actions[SGMenuTrackColors] = [UIAction actionWithTitle:SGTrackColorsTitle() image:[UIImage systemImageNamed:@"paintpalette"]
            identifier:SGMenuTrackColors handler:^(UIAction *action) {
            UIViewController *live = weakSheet;
            UIViewController *presenter = live.presentingViewController;
            if (!presenter || live.isBeingDismissed || ![subject isEqual:[SGSongMenuModel model:live].uri]) return;
            BOOL replaced = SGPlayerMenuReplaced(live);
            [presenter dismissViewControllerAnimated:!replaced completion:^{
                SGShowTrackColors(replaced ? SGTopController() : presenter, subject);
            }];
        }];
    }
    if (SGSpotifyValidURI(uri, @"track")) {
        actions[SGMenuTrackReleases] = [UIAction actionWithTitle:SGL(@"menu.releases", @"View Track Releases") image:[UIImage systemImageNamed:@"square.stack"]
            identifier:SGMenuTrackReleases handler:^(UIAction *action) {
            UIViewController *live = weakSheet;
            if (!live.viewIfLoaded.window || live.isBeingDismissed || ![[SGSongMenuModel model:live].uri isEqual:uri]) return;
            if (SGPlayerMenuReplaced(live))
                [live dismissViewControllerAnimated:NO completion:^{ SGShowTrackReleases(uri, nil); }];
            else SGShowTrackReleases(uri, live);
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
            NSString *credit = SGSongMenuCredit(SGSongMenuText(song.artist), SGSongMenuText(SGTrackArtists(track, track.metadata)));
            NSString *name = SGSongMenuText(track.trackTitle) ?: SGSongMenuText(song.trackTitle);
            BOOL resolve = !blocked && (!credit || !name);
            NSString *line = SGSongMenuSheetArtist(live, uri, artist);
            // A bullet can belong to the artist. Leave an ambiguous credit blank until TRACK_V4 answers.
            if (![line containsString:@" • "]) credit = SGSongMenuCredit(credit, SGSongMenuText(line));
            SGSetSongBlocked(uri, name ?: title.text, credit, !blocked);
            if (resolve) {
                NSArray *previous = SGBlockedSongs()[uri];
                [SGSongMenuAlbum loadTrack:uri completion:^(SGSongMenuRecord *record) {
                    if (record.title || record.trackArtist) SGUpdateBlockedSongCredit(uri, previous, record.title, record.trackArtist);
                }];
            }
            [live dismissViewControllerAnimated:YES completion:nil];
        }];
    }
    return actions;
}

static void discoverRows(UIViewController *sheet, UITableView *table, SGSongMenuModel *model) {
    NSString *key = sheetKey(model.uri);
    if (key) SGSheetMenuUpdate(table, key, SGSongMenuActions(sheet, model.uri));
}

static void update(UIViewController *sheet) {
    if (!sheet.viewIfLoaded.window) return;
    UITableView *table = SGTableIn(sheet.view, 6);
    BOOL discover = needsDiscovery(sheet, table);
    BOOL showAlbum = SGHidden(SGKeySongMenuAlbum);
    if (!showAlbum) SGSongMenuDetach(sheet);
    if (!discover && (!showAlbum || SGPlayerMenuReplaced(sheet))) return;
    SGSongMenuModel *model = [SGSongMenuModel model:sheet];
    if (discover) discoverRows(sheet, table, model);
    if (showAlbum) SGSongMenuSheetSubtitle(sheet, model, nil);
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
    SGSongMenuDetach(sheet);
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
