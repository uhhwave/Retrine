// The redesign's Albums page: Apple Music's animated covers on album pages, whether their downloads run in Low
// Data Mode, each track's play count, and what the redesign takes off the page. It leads with a preview of an
// album's page (Kit/SGRPagePreview.h) that follows them.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/AlbumSearch/AlbumSearchRow.inc"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Redesigned/Kit/SGRPagePreview.h"
#import "Redesigned/Kit/SGRDiscView.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRMiniatures.h"
#import "Redesigned/Kit/SGRRestingCovers.h"
#import "Redesigned/Artist/ArtistLogoEffect.h"
#import "Redesigned/Artist/ArtistDiscography.h"
#import "Album.h"
#import "AlbumNotes.h"
#import "SGRCoverBeside.h"

// The mock album's cover and its tracks, each with its plays.
static const NSUInteger kCover = 5;
static const NSUInteger kPlays[] = {12, 8, 5, 3};
static const NSUInteger kTracks = sizeof(kPlays) / sizeof(kPlays[0]);
// The album notes: lines of the short note.
static const NSUInteger kNoteLines = 3;

// The sections under an album's tracks, each with its switch and the tiles it is drawn with.
typedef struct {
    __unsafe_unretained NSString *key;   // a literal, never freed
    SGRPreviewTiles tiles;
} SGRAlbumSection;
static const SGRAlbumSection kSections[] = {
    {SGRKeyAlbumHideMoreBy, SGRPreviewTilesSquare},
    {SGRKeyAlbumHideVideos, SGRPreviewTilesWide},
    {SGRKeyAlbumHideConcerts, SGRPreviewTilesWide},
    {SGRKeyAlbumHideMerch, SGRPreviewTilesSquare},
    {SGRKeyAlbumHideYouMightLike, SGRPreviewTilesSquare},
    {SGRKeyAlbumHideOther, SGRPreviewTilesTall},
};
static const NSUInteger kSectionCount = sizeof(kSections) / sizeof(kSections[0]);

// An album as the redesign lays it out, from the top: the cover with its header and controls (a badge on the cover
// while an animated one is asked for), the notes under Play when they go there, the tracks with their plays in the
// row or their artist line when they show, the notes under the tracks when they go there, then the sections under
// the tracks while they are kept, each headed by its switch's name; over them the back button and the ⋯, and the
// track's ⋯ menu with its plays while they go there.
static SGRPagePreview *albumPreview(NSDictionary<NSString *, NSString *> *names) {
    SGRPagePreview *card = [[SGRPagePreview alloc] initWithLabel:SGL(@"settings.album.preview.a11y", @"Preview of an album")];
    SGRPreviewHeader *header = SGRPreviewAddHeader(card, kCover, @"livephoto", @"shuffle", @"plus");
    SGRDiscView *disc = [SGRDiscView new];
    disc.covered = YES;
    disc.artwork = SGRPreviewArt(kCover);
    disc.albumColour = SGRPreviewColor(kCover);
    header.disc = disc;
    UIView *notesUnderPlay = SGRPreviewAddParagraph(card, kNoteLines);
    SGRPreviewTracks *tracks = SGRPreviewAddTracks(card, kTracks, NO, 0);
    UIView *notesUnderTracks = SGRPreviewAddParagraph(card, kNoteLines);
    notesUnderPlay.accessibilityLabel = notesUnderTracks.accessibilityLabel = names[SGRKeyAlbumNotesPlace];
    NSMutableArray<UIView *> *sections = [NSMutableArray array];
    for (NSUInteger i = 0; i < kSectionCount; i++) {
        NSString *name = names[kSections[i].key];
        UIView *section = SGRPreviewAddShelf(card, name, kCover + 1 + i, kSections[i].tiles);
        section.accessibilityLabel = name;
        [sections addObject:section];
    }
    SGRPreviewAddTopBar(card);
    NSMutableArray<NSString *> *plays = [NSMutableArray array];
    for (NSUInteger i = 0; i < kTracks; i++) [plays addObject:SGRAlbumPlaysText(kPlays[i])];
    SGRPreviewMenu *menu = SGRPreviewAddMenu(card, @[@"chart.bar", @"plus.circle", @"square.and.arrow.up"], @[plays.firstObject]);
    menu.overlay.accessibilityLabel = names[SGRKeyAlbumPlayCountsPlace];

    card.state = ^id<NSObject> {
        NSMutableDictionary *state = [NSMutableDictionary dictionary];
        // As AlbumHeader.x asks: the switch, and Apple Music among the animated artwork's sources.
        state[SGRKeyAlbumMotion] = @(SGEnabled(SGRKeyAlbumMotion) && SGMotionAppleMusicOn());
        state[SGRKeyAlbumFullCover] = @(SGRPageFullCover(SGRKeyAlbumFullCover));
        state[SGRKeyAlbumDisc] = @(SGHidden(SGRKeyAlbumDisc));
        state[SGRKeyAlbumHeaderStyle] = @(SGRPageStyleFor(SGRKeyAlbumHeaderStyle));
        state[SGRKeyAlbumDiscPrint] = @(SGRAlbumDiscStyle());
        state[SGRKeyAlbumDiscVideo] = @(SGHidden(SGRKeyAlbumDiscVideo));
        state[SGRKeyAlbumNotesPlace] = @(SGRAlbumNotesWhere());
        state[SGRKeyAlbumPlayCountsPlace] = @(SGRAlbumPlayCountsWhere());
        state[SGRKeyAlbumPlayCountsSource] = @(SGRAlbumUsesSpotifyCounts());
        state[SGRKeyAlbumHideTrackArtists] = @(SGEnabled(SGRKeyAlbumHideTrackArtists));
        for (NSUInteger i = 0; i < kSectionCount; i++) state[kSections[i].key] = @(SGEnabled(kSections[i].key));
        return state;
    };
    card.apply = ^(SGRPagePreview *preview, NSDictionary *state) {
        BOOL motion = [state[SGRKeyAlbumMotion] boolValue];
        SGRPageStyle style = [state[SGRKeyAlbumHeaderStyle] integerValue];
        BOOL cd = style == SGRPageClassic && [state[SGRKeyAlbumDisc] boolValue];
        BOOL fullCover = style == SGRPageClassic && !cd && [state[SGRKeyAlbumFullCover] boolValue];
        BOOL video = cd && motion && [state[SGRKeyAlbumDiscVideo] boolValue];
        SGRDiscPrint print = [state[SGRKeyAlbumDiscPrint] integerValue];
        if (video && print != SGRDiscVinyl) print = SGRDiscArtwork;
        if (header.fullCover != fullCover || disc.covered == cd || header.pageStyle != style ||
            disc.print != print || header.badgeOnDisc != video) [preview revealPart:header.part];
        header.pageStyle = style;
        header.badgeOnDisc = video;
        disc.print = print;
        disc.covered = !cd || print == SGRDiscNone;
        header.fullCover = fullCover;
        if (header.badge.alpha != motion) [preview revealPart:header.part];
        header.badge.alpha = motion;
        header.part.accessibilityLabel = cd ? names[SGRKeyAlbumDisc] : motion ? names[SGRKeyAlbumMotion] : nil;
        SGRAlbumNotesPlace notes = [state[SGRKeyAlbumNotesPlace] integerValue];
        [preview setPart:notesUnderPlay shown:notes == SGRAlbumNotesUnderPlay];
        [preview setPart:notesUnderTracks shown:notes == SGRAlbumNotesUnderTracks];
        SGRAlbumPlayCountsPlace counts = [state[SGRKeyAlbumPlayCountsPlace] integerValue];
        BOOL artists = ![state[SGRKeyAlbumHideTrackArtists] boolValue];
        if ((tracks.trailing != nil) != (counts == SGRAlbumPlayCountsInRow) || tracks.showsArtists != artists) [preview revealPart:tracks.part];
        NSMutableArray *shownPlays = [NSMutableArray array];
        for (NSUInteger i = 0; i < kTracks; i++) [shownPlays addObject:[state[SGRKeyAlbumPlayCountsSource] boolValue]
            ? SGRAlbumSpotifyPlaysText(@(kPlays[i])) : SGRAlbumPlaysText(kPlays[i])];
        tracks.trailing = counts == SGRAlbumPlayCountsInRow ? shownPlays : nil;
        [menu setRow:0 word:shownPlays.firstObject];
        tracks.showsArtists = artists;
        tracks.part.accessibilityLabel = counts == SGRAlbumPlayCountsInRow ? names[SGRKeyAlbumPlayCountsPlace] : nil;
        [preview setPart:menu.overlay shown:counts == SGRAlbumPlayCountsInMenu];
        [sections enumerateObjectsUsingBlock:^(UIView *section, NSUInteger i, BOOL *stop) {
            [preview setPart:section shown:![state[kSections[i].key] boolValue]];
        }];
    };
    return card;
}

static SGModRow *drawn(SGModRow *row, SGRMiniature kind) {
    row.thumbnail = ^UIImage *(CGSize size) { return SGRMiniatureImage(kind, size); };
    return row;
}

UIViewController *SGRAlbumSettingsPage(void) {
    SGModRow *style = SGAppliesAtOnce(SGChoiceRow(SGL(@"settings.album.header_style", @"Header style"), nil, SGRKeyAlbumHeaderStyle,
        @[SGL(@"settings.album.header_classic", @"Classic"), SGL(@"settings.album.header_round", @"Round"),
          SGL(@"settings.album.header_beside", @"Beside")], SGRPageStyleFor(SGRKeyAlbumHeaderStyle)));
    SGModRow *cover = SGRCoverPictureRow(SGL(@"settings.album.cover_layout", @"Cover layout"), SGRKeyAlbumFullCover);
    // Only the Full screen cover has a picture to read for the page and to keep sharp under the title. In a section of
    // its own, so its footer goes with it.
    SGModRow *adaptive = SGOptionRow(SGL(@"settings.album.adaptive_cover.title", @"Picture-aware cover"), nil, SGRKeyAlbumAdaptiveCover);
    adaptive.visible = ^BOOL { return SGRPageStyleFor(SGRKeyAlbumHeaderStyle) == SGRPageClassic &&
        !SGHidden(SGRKeyAlbumDisc) && SGRPageFullCover(SGRKeyAlbumFullCover); };
    SGModRow *disc = SGOptionRow(SGL(@"settings.album.disc.title", @"CD cover"),
                                SGL(@"settings.album.disc.subtitle", @"Show a square sleeve. Tap the disc to zoom in or spin it."), SGRKeyAlbumDisc);
    cover.visible = disc.visible = ^BOOL { return SGRPageStyleFor(SGRKeyAlbumHeaderStyle) == SGRPageClassic; };
    NSArray<NSString *> *prints =
        @[SGL(@"settings.album.disc.art", @"Cover art"), SGL(@"settings.album.disc.colour", @"Album colour"),
          SGL(@"settings.album.disc.silver", @"Silver"), SGL(@"settings.album.disc.none", @"None"),
          SGL(@"settings.album.disc.vinyl", @"Vinyl")];
    SGModRow *print = SGSearchIdentified(SGMenuRow(SGL(@"settings.album.disc.print", @"Disc style"), prints,
        ^NSString *{ return prints[SGRAlbumDiscStyle()]; }, ^(NSInteger index) {
            BOOL vinyl = index == SGRDiscVinyl;
            if (!vinyl) SGSetInt(SGRKeyAlbumDiscPrint, index);
            if (vinyl != SGHidden(SGRKeyDiscVinyl)) SGSetEnabled(SGRKeyDiscVinyl, vinyl);
        }), SGRKeyAlbumDiscPrint);
    SGModRow *entrance = SGSwitchRow(SGL(@"settings.album.disc.entrance", @"Slide out on open"), nil, SGRKeyAlbumDiscEntrance);
    SGModRow *shine = SGSwitchRow(SGL(@"settings.album.disc.shine", @"Shine with tilt"), nil, SGRKeyAlbumDiscShine);
    SGModRow *video = SGOptionRow(SGL(@"settings.album.disc.video", @"Animated cover on disc"),
        SGL(@"settings.album.disc.video.subtitle", @"When off, animated covers fill the top instead."), SGRKeyAlbumDiscVideo);
    print.visible = entrance.visible = shine.visible = video.visible = ^BOOL {
        return SGRPageStyleFor(SGRKeyAlbumHeaderStyle) == SGRPageClassic && SGHidden(SGRKeyAlbumDisc);
    };
    // Read on every pass of the header, so unlike the page's other switches it applies to the albums open.
    SGModRow *artistPicture = SGSwitchRow(SGL(@"settings.album.artist_picture.title", @"Artist picture"),
                                          SGL(@"settings.album.artist_picture.subtitle", @"Shows the artists' pictures beside their names."),
                                          SGRKeyAlbumArtistPicture);
    // The artist logo effect over an album's own logo; nothing to follow while no effect is picked.
    SGModRow *logoEffect = SGSwitchRow(SGL(@"settings.album.logo_effect.title", @"Logo effect on album logos"),
                                       SGL(@"settings.album.logo_effect.subtitle", @"Uses the logo effect picked for artists."),
                                       SGRKeyAlbumLogoEffect);
    logoEffect.visible = ^BOOL { return SGRArtistLogoEffect() != SGRLogoEffectOff; };
    SGModRow *motion = SGSwitchRow(SGL(@"settings.album.animated_covers.title", @"Animated covers"), SGL(@"settings.album.animated_covers.subtitle", @"At the top of an album that has one, about 5 MB each"), SGRKeyAlbumMotion);
    SGModRow *notes = SGChoiceRow(SGL(@"settings.album.notes.title", @"Album notes"), nil, SGRKeyAlbumNotesPlace,
        @[SGL(@"settings.album.notes.under_play", @"Under Play"), SGL(@"settings.album.notes.under_tracks", @"Under tracks"),
          SGL(@"settings.album.notes.off", @"Off")], SGRAlbumNotesWhere());
    SGModRow *source = SGChoiceRow(SGL(@"settings.album.play_counts.source", @"Count source"), nil, SGRKeyAlbumPlayCountsSource,
        @[SGL(@"settings.album.play_counts.your_plays", @"Your plays"), SGL(@"settings.album.play_counts.spotify_plays", @"Spotify plays")],
        SGRAlbumUsesSpotifyCounts());
    source.visible = ^BOOL { return SGRAlbumPlayCountsWhere() != SGRAlbumPlayCountsOff; };
    SGModRow *plays = SGChoiceRow(SGL(@"settings.album.play_counts.title", @"Play counts"), nil, SGRKeyAlbumPlayCountsPlace,
                                  @[SGL(@"settings.album.play_counts.choice.off", @"Off"), SGL(@"settings.album.play_counts.choice.in_row", @"In the row"),
                                    SGL(@"settings.album.play_counts.choice.in_menu", @"In menu")], SGRAlbumPlayCountsWhere());
    SGModRow *trackArtists = SGHiddenAtFirstRow(SGL(@"settings.album.track_artists.title", @"Artist under every track"),
        SGL(@"settings.album.track_artists.subtitle", @"Even when it is the album's own"), SGRKeyAlbumHideTrackArtists);
    SGSearchKeywords(trackArtists, SGL(@"settings.album.hide_track_artists.title", @"Repeated track artists"));
    NSArray<SGModRow *> *underTracks = @[
        SGHiddenAtFirstRow(SGL(@"settings.album.hide.more_by_artist.title", @"More by the artist"), nil, SGRKeyAlbumHideMoreBy),
        SGHiddenAtFirstRow(SGL(@"settings.album.hide.related_videos.title", @"Related music videos"), nil, SGRKeyAlbumHideVideos),
        SGHiddenAtFirstRow(SGL(@"settings.album.hide.concerts.title", @"Concerts"), nil, SGRKeyAlbumHideConcerts),
        SGHiddenAtFirstRow(SGL(@"settings.album.hide.merch.title", @"Merch"), nil, SGRKeyAlbumHideMerch),
        SGHiddenAtFirstRow(SGL(@"settings.album.hide.you_might_like.title", @"You might also like"), nil, SGRKeyAlbumHideYouMightLike),
        SGHiddenAtFirstRow(SGL(@"settings.album.hide.everything_else.title", @"Everything else"), SGL(@"settings.album.hide.everything_else.subtitle", @"Any other section Spotify sends"), SGRKeyAlbumHideOther),
    ];
    // The card names what it shows by the rows' own titles, by their keys; a choice row keeps no key of its own.
    NSMutableDictionary<NSString *, NSString *> *names = [NSMutableDictionary dictionary];
    for (SGModRow *row in [@[motion, trackArtists] arrayByAddingObjectsFromArray:underTracks]) names[row.key] = row.title;
    names[SGRKeyAlbumNotesPlace] = notes.title;
    names[SGRKeyAlbumDisc] = disc.title;
    names[SGRKeyAlbumPlayCountsPlace] = plays.title;
    SGModRow *countdown = SGSwitchRow(SGL(@"settings.album.countdown", @"Countdown to album release"), nil, SGRKeyAlbumCountdown);
    countdown.changed = ^(BOOL on) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGRReleasePresentationDidChange object:nil];
    };

    return SGRPagePreviewPage(SGL(@"settings.album.title", @"Albums"), albumPreview(names), SGRestartNote, @[
        SGSection(SGL(@"settings.album.cover.header", @"Cover"), @[style, cover, drawn(SGAppliesAtOnce(disc), SGRMiniatureDiscCover),
            SGAppliesAtOnce(print), SGAppliesAtOnce(entrance), SGAppliesAtOnce(shine), SGAppliesAtOnce(video)]),
        SGNotedSection(nil, @[adaptive], SGL(@"settings.album.adaptive_cover.footer",
                                             @"Picks the page colour from the cover and keeps it sharp under the title.")),
        SGSection(nil, @[SGAppliesAtOnce(artistPicture), SGAppliesAtOnce(logoEffect),
            SGAppliesAtOnce(SGOptionRow(SGL(@"settings.album.download_menu", @"Move Download to the ⋯ menu"), nil, SGKeyAlbumDownloadMenu)),
            SGAppliesAtOnce(countdown),
            SGAppliesAtOnce(SGOptionRow(SGL(@"settings.album.compact_metadata", @"Compact album metadata"), nil, SGRKeyAlbumCompactMetadata))]),
        SGSection(SGL(@"settings.album.details.header", @"Page details"), @[
            SGAppliesAtOnce(SGShownRow(SGL(@"settings.album.hide.type.title", @"Album type"),
                SGL(@"settings.album.hide.type.subtitle", @"Album, Single or EP in the header"), SGRKeyAlbumHideType)),
            SGAppliesAtOnce(SGShownRow(SGL(@"settings.album.hide.year.title", @"Release year"),
                SGL(@"settings.album.hide.year.subtitle", @"Release year in the header"), SGRKeyAlbumHideYear)),
            SGAppliesAtOnce(SGShownRow(SGL(@"settings.album.hide.date.title", @"Release date"),
                SGL(@"settings.album.hide.date.subtitle", @"Full release date below the tracks"), SGRKeyAlbumHideDate)),
            SGAppliesAtOnce(SGShownRow(SGL(@"settings.album.hide.count.title", @"Song count"),
                SGL(@"settings.album.hide.count.subtitle", @"Number of songs below the tracks"), SGRKeyAlbumHideCount)),
            SGAppliesAtOnce(SGShownRow(SGL(@"settings.album.hide.length.title", @"Album length"),
                SGL(@"settings.album.hide.length.subtitle", @"Total duration below the tracks"), SGRKeyAlbumHideLength)),
            SGAppliesAtOnce(SGShownRow(SGL(@"settings.album.hide.label.title", @"Label and copyright"),
                SGL(@"settings.album.hide.label.subtitle", @"Record label and copyright lines below the tracks"), SGRKeyAlbumHideLabel)),
        ]),
        SGNotedSection(SGL(@"settings.album.apple_music.header", @"Apple Music"), @[
            SGAppliesAtOnce(motion),
            SGAppliesAtOnce(SGOptionRow(SGL(@"settings.album.resting_covers.title", @"Animated covers on Home and Search"),
                SGL(@"settings.album.resting_covers.subtitle", @"One at a time when you stop scrolling or typing, only on Wi-Fi"), SGRKeyRestingCovers)),
            drawn(SGAppliesAtOnce(notes), SGRMiniatureNote),
            SGAppliesAtOnce(SGOptionRow(SGL(@"settings.album.genre", @"Album genre"), nil, SGRKeyAlbumGenre)),
        ], SGL(@"settings.album.apple_music.note", @"Apple Music receives album and artist names and may also receive album or track identifiers. Animated covers on Home and Search include visible albums and the top search result. Covers stay still in Low Power Mode.")),
        SGNotedSection(SGL(@"settings.album.tracks.header", @"Tracks"), @[
            SGAppliesAtOnce(SGAlbumSearchRow()),
            SGAppliesAtOnce(SGAlbumSearchButtonRow()),
            drawn(SGOptionRow(SGL(@"settings.album.track_numbers", @"Track numbers"), nil, SGRKeyAlbumTrackNumbers), SGRMiniatureTrackNumbers),
            drawn(SGAppliesAtOnce(plays), SGRMiniaturePlayCounts), SGAppliesAtOnce(source), trackArtists],
                       SGL(@"settings.album.play_counts.sources_note", @"Your plays uses Listening stats on this phone, matched by album and track names. Spotify plays uses Spotify's track metadata and may be unavailable.")),
        SGNotedSection(SGL(@"settings.album.under_tracks", @"Under an album's tracks"), underTracks,
                       SGL(@"settings.album.under_tracks.note", @"Everything else controls sections Retrine doesn’t recognize in Spotify’s language.")),
    ]);
}
