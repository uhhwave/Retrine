#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/AlbumSearch/AlbumSearchRow.inc"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/SongStats/SongStats.h"
#import "Album.h"

UIViewController *SGAlbumSettingsPage(void) {
    NSArray<SGModSection *> *sections = @[
        SGSection(SGL(@"settings.album.header", @"Header"), @[
            SGOptionRow(SGL(@"settings.album.artwork_background.title", @"Artwork background"), nil, SGKeyAlbumBackdrop),
            SGOptionRow(SGL(@"settings.album.download_menu", @"Move Download to the ⋯ menu"), nil, SGKeyAlbumDownloadMenu),
        ]),
        SGSection(SGL(@"settings.album.tracks.header", @"Tracks"), @[
            SGAlbumSearchRow(),
            SGAlbumSearchButtonRow(),
            SGNeedsRestart(SGOptionRow(SGL(@"settings.streams.show", @"Show Spotify stream counts"), nil, SGKeyAlbumStreams)),
        ]),
        SGSection(SGL(@"settings.player.buttons.header", @"Buttons"), @[
            SGShownRow(SGL(@"settings.album.hide.explore.title", @"Explore (video deck)"), nil, SGHideAlbumExplore),
            SGShownRow(SGL(@"settings.album.hide.add_to_library.title", @"Add to library"), nil, SGHideAlbumAddTo),
            SGShownRow(SGL(@"settings.album.hide.download.title", @"Download"), nil, SGHideAlbumDownload),
            SGShownRow(SGL(@"settings.album.hide.more.title", @"More options"), nil, SGHideAlbumMore),
        ]),
        SGNotedSection(SGL(@"settings.visibility.on_page", @"On the page"), @[
            SGShownRow(SGL(@"settings.album.hide.more_by_artist.title", @"More by the artist"), nil, SGHideAlbumMoreBy),
            SGShownRow(SGL(@"settings.album.hide.related_videos.title", @"Related music videos"), nil, SGHideAlbumVideos),
            SGShownRow(SGL(@"settings.album.hide.concerts.title", @"Concerts"), nil, SGHideAlbumConcerts),
            SGShownRow(SGL(@"settings.album.hide.merch.title", @"Merch"), nil, SGHideAlbumMerch),
            SGShownRow(SGL(@"settings.album.hide.you_might_like.title", @"You might also like"), nil, SGHideAlbumYouMightLike),
        ], SGL(@"settings.artist.hide_on_page.note", @"Some sections may stay visible depending on Spotify’s language.")),
    ];
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.main.albums.title", @"Albums") intro:nil sections:sections footer:nil];
}
