#import "Core/SGLocalize.h"
#import "Settings/SGModPage.h"
#import "Playlist.h"
#import "Shared/SongStats/SongStats.h"

UIViewController *SGPlaylistSettingsPage(void) {
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.playlist.title", @"Playlists") intro:nil sections:@[
        SGSection(SGL(@"settings.playlist.header", @"Header"), @[
            SGOptionRow(SGL(@"settings.playlist.artwork_background.title", @"Artwork background"), nil, SGKeyPlaylistBackdrop),
            SGShownRow(SGL(@"settings.playlist.hide.artwork.title", @"Cover artwork"), nil, SGHidePlaylistArtwork),
            SGShownRow(SGL(@"settings.playlist.hide.description.title", @"Description"), nil, SGHidePlaylistDescription),
            SGShownRow(SGL(@"settings.playlist.hide.creator.title", @"Creator and collaborators"), nil, SGHidePlaylistCreator),
            SGShownRow(SGL(@"settings.playlist.hide.length.title", @"Length and saves"), nil, SGHidePlaylistLength),
        ]),
        SGSection(SGL(@"settings.album.tracks.header", @"Tracks"), @[
            SGNeedsRestart(SGOptionRow(SGL(@"settings.streams.show", @"Show Spotify stream counts"), nil, SGKeyPlaylistStreams)),
        ]),
        SGSection(SGL(@"settings.player.buttons.header", @"Buttons"), @[
            SGShownRow(SGL(@"settings.playlist.hide.video.title", @"Video"), nil, SGHidePlaylistVideo),
            SGShownRow(SGL(@"settings.playlist.hide.add_to_library.title", @"Add to library"), nil, SGHidePlaylistAddTo),
            SGShownRow(SGL(@"settings.playlist.hide.download.title", @"Download"), nil, SGHidePlaylistDownload),
            SGShownRow(SGL(@"settings.playlist.hide.share.title", @"Share"), nil, SGHidePlaylistShare),
            SGShownRow(SGL(@"settings.album.hide.more.title", @"More options"), nil, SGHidePlaylistMore),
        ]),
        SGSection(SGL(@"settings.playlist.above_tracks", @"Above the tracks"), @[
            SGShownRow(SGL(@"settings.playlist.hide.pills.title", @"Curation pills"), nil, SGHidePlaylistPills),
            SGShownRow(SGL(@"settings.playlist.hide.find_bar.title", @"Find and sort bar"), nil, SGHidePlaylistFind),
        ]),
    ] footer:nil];
}
