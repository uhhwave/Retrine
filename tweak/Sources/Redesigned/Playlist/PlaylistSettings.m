// The redesign's Playlists page: the cover full screen from the header's picture (PlaylistHeader.x), the curation
// pills closed up (PlaylistRows.x) and Sort and Mix on the ⋯ sheet (PlaylistMenu.x), each on until switched off and
// read at launch. It leads with a preview of a playlist's page (Kit/SGRPagePreview.h) that follows the three.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRPagePreview.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRDiscView.h"
#import "Redesigned/Kit/SGRMiniatures.h"
#import "Playlist.h"
#import "Shared/SongStats/SongStats.h"
#import "Redesigned/Album/SGRCoverBeside.h"

// The mock playlist's cover, whose color the page's field takes, and its tracks.
static const NSUInteger kCover = 2, kTracks = 5;
// The curation pills: a glyph and a word each.
static const CGFloat kPill = 24, kPillPad = 9, kPillGlyph = 11, kPillWord = 18, kPillWordHeight = 6, kPillTextGap = 6, kPillGap = 6;

// A playlist as the redesign lays it out, from the top: the cover with its header and controls (a badge on the
// cover while a tap opens it full screen), the pills, the tracks, and over them the back button, the pinned ⋯ and
// its menu, Sort and Mix at its top while they are on it.
static SGRPagePreview *playlistPreview(NSString *coverName, NSString *pillsName, NSString *sortMixName) {
    SGRPagePreview *card = [[SGRPagePreview alloc] initWithLabel:SGL(@"settings.playlist.preview.a11y", @"Preview of a playlist")];
    SGRPreviewHeader *header = SGRPreviewAddHeader(card, kCover, @"arrow.up.left.and.arrow.down.right", @"shuffle", @"plus");
    SGRDiscView *disc = [SGRDiscView new];
    disc.covered = YES;
    disc.artwork = SGRPreviewArt(kCover);
    header.disc = disc;

    // Add, Sort, Edit and Mix over the first track.
    NSArray<NSString *> *pillGlyphs = @[@"plus", @"arrow.up.arrow.down", @"pencil", @"wand.and.stars"];
    NSMutableArray<UIView *> *pillViews = [NSMutableArray array];
    UIView *pills = [card addPartWithLayout:^CGFloat(UIView *part, CGFloat width, CGFloat unit) {
        CGFloat x = SGRPagePreviewMargin, height = kPill * unit;
        for (UIView *pill in pillViews) {
            CGFloat pad = kPillPad * unit, glyph = kPillGlyph * unit, word = kPillWord * unit;
            pill.frame = CGRectMake(x, 0, pad + glyph + kPillTextGap * unit + word + pad, height);
            pill.layer.cornerRadius = height / 2;
            pill.subviews[0].frame = CGRectMake(pad, (height - glyph) / 2, glyph, glyph);
            pill.subviews[1].frame = CGRectMake(pad + glyph + kPillTextGap * unit, (height - kPillWordHeight * unit) / 2, word, kPillWordHeight * unit);
            x = CGRectGetMaxX(pill.frame) + kPillGap * unit;
        }
        return height;
    }];
    for (NSString *symbol in pillGlyphs) {
        UIView *pill = SGRPreviewGlass();
        SGRPreviewAddSymbol(pill, symbol, SGRPrimary());
        [pill addSubview:SGRPreviewBar(SGRSecondary())];
        [pills addSubview:pill];
        [pillViews addObject:pill];
    }
    pills.accessibilityLabel = pillsName;

    SGRPreviewAddTracks(card, kTracks, YES, kCover + 1);
    SGRPreviewAddTopBar(card);
    SGRPreviewMenu *menu = SGRPreviewAddMenu(card, @[@"arrow.up.arrow.down", @"wand.and.stars", @"plus.circle", @"square.and.arrow.up"],
                                             @[SGL(@"settings.playlist.preview.sort", @"Sort"), SGL(@"settings.playlist.preview.mix", @"Mix")]);

    card.state = ^id<NSObject> {
        return @[@(SGEnabled(SGRKeyPlaylistCoverViewer)), @(SGEnabled(SGRKeyPlaylistHideCuration)), @(SGEnabled(SGRKeyPlaylistMenuSortMix)),
                 @(SGRPageFullCover(SGRKeyPlaylistFullCover)), @(SGEnabled(SGRKeyPlaylistCreatorLine)),
                 @(SGEnabled(SGRKeyPlaylistCreatorPicture)), @(SGEnabled(SGRKeyPlaylistDescription)),
                 @(SGRedesignAvailable() && SGHidden(SGRKeyPlaylistGlassChips)), @(SGRPageStyleFor(SGRKeyPlaylistHeaderStyle)),
                 @(SGInt(SGRKeyPlaylistDisc, SGRPlaylistDiscOff))];
    };
    card.apply = ^(SGRPagePreview *preview, NSArray<NSNumber *> *state) {
        BOOL viewer = state[0].boolValue, hidePills = state[1].boolValue, sortMix = state[2].boolValue;
        SGRPageStyle style = state[8].integerValue;
        SGRPlaylistDisc look = style == SGRPageClassic ? state[9].integerValue : SGRPlaylistDiscOff;
        BOOL full = style == SGRPageClassic && !look && state[3].boolValue;
        SGRDiscPrint print = look == SGRPlaylistVinyl ? SGRDiscVinyl : SGRDiscSilver;
        if (header.fullCover != full || header.pageStyle != style || disc.covered != !look || disc.print != print) [preview revealPart:header.part];
        disc.print = print;
        disc.covered = !look;
        header.pageStyle = style;
        header.fullCover = full;
        [header setCreatorLine:state[4].boolValue picture:state[5].boolValue description:state[6].boolValue];
        if (header.badge.alpha != viewer) [preview revealPart:header.part];
        header.badge.alpha = viewer;
        header.part.accessibilityLabel = viewer ? coverName : nil;
        [preview setPart:pills shown:!hidePills];
        for (UIView *pill in pillViews) {
            pill.layer.borderColor = SGRHairline().CGColor;
            pill.layer.borderWidth = state[7].boolValue ? 1 : 0;
        }
        [menu setRow:0 shown:sortMix];
        [menu setRow:1 shown:sortMix];
        menu.overlay.accessibilityLabel = sortMix ? sortMixName : nil;
    };
    return card;
}

UIViewController *SGRPlaylistSettingsPage(void) {
    NSString *coverName = SGL(@"settings.playlist.open_cover_on_tap.title", @"Open cover on tap");
    NSString *pillsName = SGL(@"settings.playlist.hide.pills.title", @"Curation pills");
    NSString *sortMixName = SGL(@"settings.playlist.sort_mix.title", @"Sort and Mix");
    SGModRow *chips = SGOptionRow(SGL(@"settings.playlist.glass_chips.title", @"Glass playlist chips"),
        SGL(@"settings.playlist.glass_chips.subtitle", @"Liked Songs' genres and a playlist's Add, Mix and Edit on Liquid Glass"),
        SGRKeyPlaylistGlassChips);
    chips.visible = ^BOOL { return SGRedesignAvailable(); };
    SGModRow *style = SGAppliesAtOnce(SGChoiceRow(SGL(@"settings.playlist.header_style", @"Header style"), nil, SGRKeyPlaylistHeaderStyle,
        @[SGL(@"settings.album.header_classic", @"Classic"), SGL(@"settings.album.header_round", @"Round"),
          SGL(@"settings.album.header_beside", @"Beside")], SGRPageStyleFor(SGRKeyPlaylistHeaderStyle)));
    SGModRow *cover = SGRCoverPictureRow(SGL(@"settings.playlist.cover_layout", @"Cover layout"), SGRKeyPlaylistFullCover);
    SGModRow *disc = SGAppliesAtOnce(SGChoiceRow(SGL(@"settings.album.disc.print", @"Disc style"), nil, SGRKeyPlaylistDisc,
        @[SGL(@"settings.album.disc.none", @"None"), SGL(@"settings.album.disc.title", @"CD cover"),
          SGL(@"settings.album.disc.vinyl", @"Vinyl")], SGInt(SGRKeyPlaylistDisc, SGRPlaylistDiscOff)));
    disc.visible = ^BOOL { return SGRPageStyleFor(SGRKeyPlaylistHeaderStyle) == SGRPageClassic; };
    cover.visible = ^BOOL { return SGRPageStyleFor(SGRKeyPlaylistHeaderStyle) == SGRPageClassic &&
        SGInt(SGRKeyPlaylistDisc, SGRPlaylistDiscOff) == SGRPlaylistDiscOff; };
    return SGRPagePreviewPage(SGL(@"settings.playlist.title", @"Playlists"), playlistPreview(coverName, pillsName, sortMixName), SGRestartNote, @[
        SGSection(SGL(@"settings.liked.title", @"Liked Songs"), @[
            SGSearchIdentified(SGPageRow(SGL(@"settings.liked.title", @"Liked Songs"),
                ^UIViewController *{ return SGRLikedSettingsPage(); }), @"spotifyglass.redesign.liked"),
        ]),
        SGSection(SGL(@"settings.playlist.cover.header", @"Cover"), @[
            style, disc, cover,
            SGSwitchRow(coverName, SGL(@"settings.playlist.full_screen_cover.subtitle", @"Tap the picture at the top of a playlist to zoom in or share it"),
                        SGRKeyPlaylistCoverViewer),
            SGAppliesAtOnce(SGSwitchRow(SGL(@"settings.playlist.motion", @"Animated covers"),
                        SGL(@"settings.playlist.motion.subtitle", @"Touch and hold a playlist cover to choose a video or photo"),
                        SGRKeyPlaylistMotion)),
        ]),
        SGSection(SGL(@"settings.playlist.header_details", @"Playlist details"), @[
            SGSwitchRow(SGL(@"settings.playlist.creator_line", @"Creator and length"), nil, SGRKeyPlaylistCreatorLine),
            SGSwitchRow(SGL(@"settings.playlist.creator_picture", @"Creator picture"), nil, SGRKeyPlaylistCreatorPicture),
            SGSwitchRow(SGL(@"settings.playlist.description", @"Description"), nil, SGRKeyPlaylistDescription),
            SGAppliesAtOnce(SGShownRow(SGL(@"settings.playlist.hide.count.title", @"Song count"), nil, SGRKeyPlaylistHideCount)),
            SGAppliesAtOnce(SGShownRow(SGL(@"settings.playlist.hide.duration.title", @"Total length"), nil, SGRKeyPlaylistHideLength)),
            SGAppliesAtOnce(SGShownRow(SGL(@"settings.playlist.hide.saves.title", @"Saves"), nil, SGRKeyPlaylistHideSaves)),
        ]),
        SGSection(SGL(@"settings.album.tracks.header", @"Tracks"), @[
            SGOptionRow(SGL(@"settings.streams.show", @"Show Spotify stream counts"), nil, SGKeyPlaylistStreams),
            SGAppliesAtOnce(SGShownRow(SGL(@"settings.playlist.hide.row_covers.title", @"Song covers"), nil, SGRKeyPlaylistHideRowCovers)),
            SGAppliesAtOnce(SGShownRow(SGL(@"settings.playlist.hide.added_by.title", @"Added-by picture"),
                SGL(@"settings.playlist.hide.added_by.subtitle", @"Collaborator avatar on track rows"), SGRKeyPlaylistHideAddedByPicture)),
            chips,
        ]),
        SGSection(SGL(@"settings.playlist.hide_on_page.header", @"Hide on a playlist's page"), @[
            SGSwitchRow(pillsName, SGL(@"settings.playlist.hide.pills.subtitle", @"Add, Mix, Sort and the rest, over the first track"),
                        SGRKeyPlaylistHideCuration),
            SGAppliesAtOnce(SGOptionRow(SGL(@"settings.playlist.hide.recommendations.title", @"Recommended songs"),
                        SGL(@"settings.playlist.hide.recommendations.subtitle", @"Hide recommendations and Refresh below the tracks. Reopen the playlist to apply"),
                        SGRKeyPlaylistHideRecommendations)),
        ]),
        SGNotedSection(SGL(@"settings.playlist.more_menu.header", @"More menu"), @[
            SGAppliesAtOnce(SGSwitchRow(sortMixName, SGL(@"settings.playlist.sort_mix.subtitle", @"At the top of a playlist's ⋯ menu"),
                        SGRKeyPlaylistMenuSortMix)),
        ], SGL(@"settings.playlist.sort_mix.note", @"The two curation pills the ⋯ menu does not already offer, so they stay a tap away with the pills hidden.")),
    ]);
}

#pragma mark - Liked Songs settings

static const NSUInteger kLikedCover = 4, kLikedTracks = 4;
static const CGFloat kLikedPillHeight = 22, kLikedPillGap = 6, kLikedFindHeight = 24;

static SGRPagePreview *likedPreview(NSDictionary<NSString *, NSString *> *names) {
    SGRPagePreview *card = [[SGRPagePreview alloc] initWithLabel:SGL(@"settings.liked.preview.a11y", @"Preview of Liked Songs")];
    SGRPreviewHeader *header = SGRPreviewAddHeader(card, kLikedCover, nil, @"shuffle", @"arrow.down.circle");

    UIView *findBar = SGRPreviewGlass();
    UIImageView *findGlyph = SGRPreviewAddSymbol(findBar, @"magnifyingglass", SGRSecondary());
    UIView *findText = SGRPreviewBar(SGRTertiary());
    [findBar addSubview:findText];
    UIView *findPart = [card addPartWithLayout:^CGFloat(UIView *part, CGFloat width, CGFloat unit) {
        CGFloat h = kLikedFindHeight * unit, g = 11 * unit, pad = 9 * unit;
        findBar.frame = CGRectMake(SGRPagePreviewMargin, 0, width - 2 * SGRPagePreviewMargin, h);
        findBar.layer.cornerRadius = h / 2;
        findGlyph.frame = CGRectMake(pad, (h - g) / 2, g, g);
        findText.frame = CGRectMake(pad * 2 + g, (h - 6 * unit) / 2, findBar.bounds.size.width * 0.35, 6 * unit);
        return h;
    }];
    [findPart addSubview:findBar];
    findPart.accessibilityLabel = names[SGRKeyLikedFindStays];

    NSMutableArray<UIView *> *chips = [NSMutableArray array];
    UIView *pills = [card addPartWithLayout:^CGFloat(UIView *part, CGFloat width, CGFloat unit) {
        __block CGFloat x = SGRPagePreviewMargin;
        CGFloat h = kLikedPillHeight * unit;
        NSArray<NSNumber *> *widths = @[@52, @64, @48];
        [chips enumerateObjectsUsingBlock:^(UIView *chip, NSUInteger i, BOOL *stop) {
            CGFloat w = widths[i].doubleValue * unit;
            chip.frame = CGRectMake(x, 0, w, h);
            chip.layer.cornerRadius = h / 2;
            chip.subviews[0].frame = CGRectMake(10 * unit, (h - 6 * unit) / 2, w - 20 * unit, 6 * unit);
            x = CGRectGetMaxX(chip.frame) + kLikedPillGap * unit;
        }];
        return h;
    }];
    for (NSUInteger i = 0; i < 3; i++) {
        UIView *chip = SGRPreviewGlass();
        [chip addSubview:SGRPreviewBar(SGRSecondary())];
        [pills addSubview:chip];
        [chips addObject:chip];
    }
    pills.accessibilityLabel = names[SGRKeyLikedHidePills];

    SGRPreviewTracks *tracksWithArt = SGRPreviewAddTracks(card, kLikedTracks, YES, kLikedCover + 1);
    SGRPreviewTracks *tracksNoArt = SGRPreviewAddTracks(card, kLikedTracks, NO, kLikedCover + 1);
    SGRPreviewAddTopBar(card);

    card.state = ^id<NSObject> {
        return @[
            @(SGRPageStyleFor(SGRKeyLikedHeaderStyle)),
            @(SGHidden(SGRKeyLikedHidePills)),
            @(SGHidden(SGRKeyLikedFindStays)),
            @(SGHidden(SGRKeyLikedHideRowCovers)),
            @(SGHidden(SGRKeyLikedHideChecks)),
        ];
    };
    card.apply = ^(SGRPagePreview *preview, NSArray<NSNumber *> *state) {
        SGRPageStyle style = (SGRPageStyle)state[0].integerValue;
        BOOL hidePills = state[1].boolValue;
        BOOL findStays = state[2].boolValue;
        BOOL hideCovers = state[3].boolValue;
        if (header.pageStyle != style) [preview revealPart:header.part];
        header.pageStyle = style;
        header.fullCover = style == SGRPageClassic && SGRPageFullCover(SGRKeyPlaylistFullCover);
        [preview setPart:findPart shown:findStays];
        [preview setPart:pills shown:!hidePills];
        [preview setPart:tracksWithArt.part shown:!hideCovers];
        [preview setPart:tracksNoArt.part shown:hideCovers];
    };
    return card;
}

UIViewController *SGRLikedSettingsPage(void) {
    SGModRow *style = SGAppliesAtOnce(SGChoiceRow(SGL(@"settings.liked.header_style.title", @"Header style"), nil, SGRKeyLikedHeaderStyle,
        @[SGL(@"settings.album.header_classic", @"Classic"),
          SGL(@"settings.album.header_round", @"Round"),
          SGL(@"settings.album.header_beside", @"Beside")], SGRPageStyleFor(SGRKeyLikedHeaderStyle)));
    SGModRow *findStays = SGAppliesAtOnce(SGOptionRow(SGL(@"settings.liked.find_stays.title", @"Keep Find and Sort at top"),
        SGL(@"settings.liked.find_stays.subtitle", @"Keep the search and sort bar visible without pulling down"), SGRKeyLikedFindStays));
    SGModRow *pills = SGAppliesAtOnce(SGShownRow(SGL(@"settings.liked.hide.pills.title", @"Genre and mood filters"),
        SGL(@"settings.liked.hide.pills.subtitle", @"Filter chips above your liked songs"), SGRKeyLikedHidePills));
    SGModRow *count = SGAppliesAtOnce(SGShownRow(SGL(@"settings.liked.hide.count.title", @"Song count"),
        nil, SGRKeyLikedHideCount));
    SGModRow *length = SGAppliesAtOnce(SGShownRow(SGL(@"settings.liked.hide.length.title", @"Total length"),
        nil, SGRKeyLikedHideLength));
    SGModRow *rowCovers = SGAppliesAtOnce(SGShownRow(SGL(@"settings.liked.hide.row_covers.title", @"Song covers"),
        nil, SGRKeyLikedHideRowCovers));
    SGModRow *rowLine = SGAppliesAtOnce(SGChoiceRow(SGL(@"settings.liked.row_line.title", @"Subtitle line"),
        SGL(@"settings.liked.row_line.subtitle", @"Information shown under each song title"), SGRKeyLikedRowLine,
        @[SGL(@"settings.liked.row_line.artist", @"Artist"),
          SGL(@"settings.liked.row_line.artist_album", @"Artist and album"),
          SGL(@"settings.liked.row_line.artist_date", @"Artist and date added")], SGRLikedRowLineNow()));
    SGModRow *checks = SGAppliesAtOnce(SGShownRow(SGL(@"settings.liked.hide.checks.title", @"Saved checkmarks"),
        SGL(@"settings.liked.hide.checks.subtitle", @"Green checkmark icon on each liked song"), SGRKeyLikedHideChecks));

    NSDictionary<NSString *, NSString *> *names = @{
        SGRKeyLikedFindStays: findStays.title,
        SGRKeyLikedHidePills: pills.title,
    };

    return SGRPagePreviewPage(SGL(@"settings.liked.title", @"Liked Songs"), likedPreview(names), nil, @[
        SGSection(SGL(@"settings.playlist.cover.header", @"Cover"), @[style]),
        SGSection(SGL(@"settings.playlist.header_details", @"Playlist details"), @[count, length, pills, findStays]),
        SGSection(SGL(@"settings.album.tracks.header", @"Tracks"), @[rowCovers, rowLine, checks]),
    ]);
}
