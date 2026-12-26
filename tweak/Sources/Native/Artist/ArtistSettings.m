#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Artist.h"
#import "Shared/ArtistProfile/SGArtistFollow.h"
#import "Shared/SongStats/PopularSettings.inc"

UIViewController *SGArtistSettingsPage(void) {
    NSArray<SGModSection *> *sections = @[
        SGSection(SGL(@"settings.artist.header.header", @"Header"), @[
            SGOptionRow(SGL(@"settings.artist.photo_fade.title", @"Fade into a blur"), nil, SGKeyArtistPhotoFade),
            SGOptionRow(SGL(@"settings.artist.follow_heart.title", @"Heart icon for Follow"), nil, SGKeyArtistFollowHeart),
            SGShownRow(SGL(@"settings.artist.hide.explore.title", @"Explore (video deck)"), nil, SGHideArtistExplore),
            SGShownRow(SGL(@"settings.artist.hide.follow.title", @"Follow"), nil, SGHideArtistFollow),
            SGShownRow(SGL(@"settings.artist.hide.more.title", @"More options"), nil, SGHideArtistMore),
            SGShownRow(SGL(@"settings.artist.hide.shuffle.title", @"Shuffle"), nil, SGHideArtistShuffle),
            SGShownRow(SGL(@"settings.artist.hide.verified_badge.title", @"Verified badge"), nil, SGHideArtistVerified),
            SGShownRow(SGL(@"settings.artist.hide.listeners.title", @"Monthly listeners"), nil, SGHideArtistListeners),
            SGSearchKeywords(SGShownRow(SGL(@"settings.artist.hide.tabs.title", @"Music, Video and Merch tabs"), nil, SGHideArtistTabBar),
                             SGL(@"settings.artist.hide.tab_bar.title", @"Hide the tab bar")),
        ]),
        SGPopularSettings(),
        SGNotedSection(SGL(@"settings.visibility.on_page", @"On the page"), @[
            SGShownRow(SGL(@"settings.artist.hide.liked_songs.title", @"Songs you liked"), nil, SGHideArtistLikedSongs),
            SGShownRow(SGL(@"settings.artist.hide.popular.title", @"Popular"), nil, SGHideArtistPopular),
            SGShownRow(SGL(@"settings.artist.hide.pick.title", @"Artist pick"), nil, SGHideArtistPick),
            SGShownRow(SGL(@"settings.artist.hide.releases.title", @"Popular releases"), nil, SGHideArtistReleases),
            SGShownRow(SGL(@"settings.artist.hide.featuring.title", @"Featuring"), nil, SGHideArtistFeaturing),
            SGShownRow(SGL(@"settings.artist.native.hide.music_videos.title", @"Music videos"), nil, SGHideArtistVideos),
            SGShownRow(SGL(@"settings.artist.hide.about.title", @"About"), nil, SGHideArtistAbout),
            SGShownRow(SGL(@"settings.artist.hide.playlists.title", @"Artist playlists"), nil, SGHideArtistPlaylists),
            SGShownRow(SGL(@"settings.artist.hide.fans_like.title", @"Fans also like"), nil, SGHideArtistFansAlsoLike),
            SGShownRow(SGL(@"settings.artist.hide.appears_on.title", @"Appears on"), nil, SGHideArtistAppearsOn),
            SGShownRow(SGL(@"settings.artist.hide.discovered_on.title", @"Discovered on"), nil, SGHideArtistDiscoveredOn),
        ], SGL(@"settings.artist.hide_on_page.note", @"Some sections may stay visible depending on Spotify’s language.")),
        SGNotedSection(SGL(@"settings.artist.spotify_own.header", @"Spotify's own"), @[
            SGFlagRow(SGL(@"settings.artist.share_in_header.title", @"Share button in the header"), @"ios-creator-impl.share_in_action_row_enabled_artist"),
            SGFlagRow(SGL(@"settings.artist.more_in_nav.title", @"More options in the navigation bar"), @"ios-creator-impl.context_menu_in_navigation_bar_enabled_artist"),
            SGFlagRow(SGL(@"settings.artist.top_collaborators.title", @"Top collaborators"), @"ios-creator-impl.is_top_collaborators_enabled"),
            SGFlagRow(SGL(@"settings.artist.artist_facts.title", @"Artist facts"), @"ios-creator-impl.is_artist_facts_enabled"),
        ], SGL(@"settings.flags.force_note", @"On forces this feature on. Off lets Spotify decide.")),
    ];
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.main.artists.title", @"Artists") intro:nil sections:sections footer:nil];
}
