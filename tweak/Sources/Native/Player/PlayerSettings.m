// The native player's settings: Spotify's own player screen and the parts of it to hide, and the queue
// and devices flags. The Player page that holds them is App/Pages.m's.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/Flags/Flags.h"
#import "NowPlaying.h"
#import "Shared/Player/PlayerSettings.h"

NSArray<SGModSection *> *SGNativePlayerScreenSections(void) {
    return @[
        SGSection(SGL(@"settings.player.player_screen.header", @"Player screen"), @[
            SGAppliesAtOnce(SGOptionRow(SGL(@"settings.player.artwork_background.title", @"Artwork background"), nil, SGKeyPlayerBackdrop)),
            SGAppliesAtOnce(SGOptionRow(SGL(@"settings.player.glass_header_buttons.title", @"Glass header buttons"), nil, SGKeyPlayer)),
            SGSearchKeywords(SGShownFlagRow(SGL(@"settings.artwork.sources.first.canvas", @"Canvas"), @"ios-feature-canvas.canvas_enabled"),
                             SGL(@"settings.player.disable_canvas.title", @"Disable Canvas")),
        ]),
        SGSection(SGL(@"settings.player.on_player", @"On the player"), @[
            SGWithPartSymbol(SGAppliesAtOnce(SGNativeVideoSwitchRow()), @"play.rectangle"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.lyrics_preview.title", @"Lyrics preview"), nil, SGHideLyricsInline), @"quote.bubble"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.shuffle.title", @"Shuffle"), nil, SGHideShuffle), @"shuffle"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.repeat.title", @"Repeat"), nil, SGHideRepeat), @"repeat"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.add_to_playlist.title", @"Add to playlist"), nil, SGHideAddTo), @"plus.circle"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.queue.title", @"Queue"), nil, SGHideQueue), @"list.bullet"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.share.title", @"Share"), nil, SGHideShare), @"square.and.arrow.up"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.connect.title", @"Connect to a device"), nil, SGHideConnect), @"hifispeaker"),
        ]),
        SGSection(SGL(@"settings.player.cards", @"Cards below the player"), @[
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.lyrics.title", @"Lyrics"), nil, SGHideLyricsCard), @"quote.bubble"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.about_artist.title", @"About the artist"), nil, SGHideAboutArtist), @"person.crop.square"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.related_videos.title", @"Related videos"), nil, SGHideRelatedVideos), @"play.rectangle"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.song_dna.title", @"SongDNA"), nil, SGHideSongDNA), @"point.3.connected.trianglepath.dotted"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.live_events.title", @"Live events"), nil, SGHideLiveEvents), @"ticket"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.explore_artist.title", @"Explore the artist"), nil, SGHideExploreArtist), @"safari"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.credits.title", @"Credits"), nil, SGHideCredits), @"list.bullet.rectangle"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.merch.title", @"Merch"), nil, SGHideMerch), @"bag"),
            SGWithPartSymbol(SGShownRow(SGL(@"settings.player.hide.recommendations.title", @"Recommendations"), nil, SGHideRecommendations), @"star"),
        ]),
        SGNotedSection(SGL(@"settings.artist.spotify_own.header", @"Spotify's own"), @[
            SGFlagRow(SGL(@"settings.player.sheet_style.title", @"Sheet style player"), @"ios-feature-nowplaying.sheet_style_npv"),
            SGFlagRow(SGL(@"settings.player.redesigned_header.title", @"Redesigned header"), @"ios-feature-nowplaying.new_redesign_header_with_context_menu_enabled"),
            SGFlagRow(SGL(@"settings.player.new_slider.title", @"New progress slider"), @"ios-feature-encoreexperiments.new_npv_slider_enabled"),
            SGFlagRow(SGL(@"settings.player.expand_sticky_header.title", @"Expand the sticky header on tap"), @"ios-feature-nowplaying.expand_sticky_header_on_tap"),
        ], SGL(@"settings.flags.force_note", @"On forces this feature on. Off lets Spotify decide.")),
    ];
}

SGModRow *SGGlassLyricsRow(void) {
    return SGOptionRow(SGL(@"settings.player.glass_lyrics.title", @"Glass lyrics"), nil, SGKeyLyricsCard);
}

UIViewController *SGQueueSettingsPage(void) {
    NSString *key = @"ios-feature-queue.is_play_next_context_menu_enabled";
    SGModRow *playNext = SGFlagRow(SGL(@"settings.player.play_next_menu.title", @"Play next in the context menu"), key);
    playNext.visible = ^BOOL { return SGFlagCatalogContains(SGGetFlagCatalog(), key); };
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.player.queue_and_devices.title", @"Queue & devices") intro:SGRestartNote sections:@[
        SGSection(SGL(@"settings.player.bottom_sheets.header", @"Bottom sheets"), @[
            SGFlagRow(SGL(@"settings.player.queue_bottom_sheet.title", @"Queue as a bottom sheet"), @"ios-feature-nowplaying.bottom_sheet_queue_enabled"),
            SGFlagRow(SGL(@"settings.player.connect_bottom_sheet.title", @"Connect as a bottom sheet"), @"ios-feature-nowplaying-elements.enable_connect_bottom_sheet"),
            SGFlagRow(SGL(@"settings.player.connect_sheet_switcher.title", @"Connect sheet from the video switcher"), @"ios-playbackcontrol-audiovideoswitcher-impl.enable_connect_bottom_sheet"),
        ]),
        SGSection(SGL(@"settings.player.queue.header", @"Queue"), @[
            SGFlagRow(SGL(@"settings.player.queue_flip.title", @"Queue flip transition"), @"ios-feature-nowplaying.queue_flip_transition_enabled"),
            playNext,
        ]),
    ] footer:SGL(@"settings.flags.force_note", @"On forces this feature on. Off lets Spotify decide.")];
}
