// The redesign's Library page: Compact library (Library.h), read at launch. It leads with a preview of Your Library
// (Kit/SGRPagePreview.h) that follows the switch: the chips under the title go, and the menu's glyph comes in before
// the avatar. Its own parts lay out from the left, and the card mirrors them right to left, as Your Library's header
// is (LibraryHeader.x).
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRPagePreview.h"
#import "Redesigned/Kit/SGRMiniatures.h"
#import "Library.h"
#import "Redesigned/Playlist/Playlist.h"
#import "Redesigned/Home/SGRPageAmbientSettings.inc"
#import "SGRLikedArtwork.h"
#import "Shared/LikedSongs/LikedSearch.h"
#import "Shared/LikedSongs/ArtistSettings.inc"

// The title row: the large title, the menu's glyph and the avatar, at the sizes of the Kit's title row
// (SGRPreviewAddTitle), which has no place for a glyph before the avatar.
static const CGFloat kMenuGlyph = 16, kMenuGap = 14;
// The chips: four glass capsules, a bar for each one's name.
static const CGFloat kChip = 24, kChipGap = 6, kChipPad = 10, kChipBar = 6;
static const CGFloat kChipWidths[] = {62, 66, 54, 52};
static const NSUInteger kChipCount = sizeof(kChipWidths) / sizeof(kChipWidths[0]);
// Persistent search capsule below the header.
static const CGFloat kSearchBar = 24, kSearchGlyph = 10, kSearchPad = 10, kSearchGap = 6, kSearchTextBar = 74, kSearchTextHeight = 6;
// Pinned covers row above the list.
static const NSUInteger kPinnedCount = 4;
static const CGFloat kPinnedGap = 6, kPinnedBar = 6, kPinnedBarGap = 4;
// The sort row: the sort glyph and a bar for its order at the leading edge, the view's glyph at the trailing one.
static const CGFloat kSortRow = 22, kSortGlyph = 12, kSortBar = 7, kSortBarWidth = 48, kSortGap = 6;
// The items pool: up to 8 covers (4x2 small grid, 3x2 grid, 6 compact rows, or 5 standard rows).
static const NSUInteger kItemPool = 8, kListRows = 5, kCompactRows = 6, kFirstCover = 2;

static SGRPagePreview *libraryPreview(NSString *title, NSString *menuName, NSString *chipsName, NSString *sortName) {
    SGRPagePreview *card = [[SGRPagePreview alloc] initWithLabel:SGL(@"settings.library.preview.a11y", @"Preview of Your Library")];

    // Where the menu's glyph goes on a page `width` wide: before the avatar, on the title row's middle.
    CGRect (^menuFrame)(CGFloat, CGFloat) = ^CGRect(CGFloat width, CGFloat unit) {
        CGFloat middle = (SGRPreviewTitleTop + SGRPreviewTitleRowHeight / 2) * unit, glyph = kMenuGlyph * unit;
        return CGRectMake(width - SGRPagePreviewMargin - (SGRPreviewAvatarSide + kMenuGap) * unit - glyph, middle - glyph / 2, glyph, glyph);
    };
    __block BOOL compact = NO;
    __block SGRLibraryLayout layout = SGRLibraryLayoutList;
    __block SGRLibraryUnderName underName = SGRLibraryUnderNameTypeAndCreator;
    __block BOOL pinnedRow = NO;
    __block BOOL searchStays = NO;

    UILabel *label = SGRPreviewLabel(title, SGRPrimary());
    UIView *avatar = SGRPreviewAvatar();
    UIView *titlePart = [card addPartWithLayout:^CGFloat(UIView *part, CGFloat width, CGFloat unit) {
        CGFloat top = SGRPreviewTitleTop * unit, row = SGRPreviewTitleRowHeight * unit, middle = top + row / 2, side = SGRPreviewAvatarSide * unit;
        avatar.frame = CGRectMake(width - SGRPagePreviewMargin - side, middle - side / 2, side, side);
        label.font = SGRPreviewFont(SGRPreviewTitleFontSize, UIFontWeightBold, unit);
        CGFloat end = compact ? CGRectGetMinX(menuFrame(width, unit)) : CGRectGetMinX(avatar.frame);
        label.frame = CGRectMake(SGRPagePreviewMargin, top, MAX(0, end - kMenuGap * unit - SGRPagePreviewMargin), row);
        return top + row;
    }];
    for (UIView *view in @[label, avatar]) [titlePart addSubview:view];
    titlePart.accessibilityLabel = title;

    // The menu's glyph over the title row, a name of its own for VoiceOver.
    UIImageView *glyph = SGRPreviewSymbol(@"line.3.horizontal.decrease", SGRPrimary());
    UIView *menu = [card addOverlayWithLayout:^CGRect(UIView *overlay, CGSize page, CGFloat unit) {
        CGRect frame = menuFrame(page.width, unit);
        glyph.frame = (CGRect){CGPointZero, frame.size};
        return frame;
    }];
    [menu addSubview:glyph];
    menu.accessibilityLabel = menuName;

    NSMutableArray<UIView *> *chips = [NSMutableArray array];
    UIView *chipsPart = [card addPartWithLayout:^CGFloat(UIView *part, CGFloat width, CGFloat unit) {
        CGFloat height = kChip * unit, x = SGRPagePreviewMargin;
        for (NSUInteger i = 0; i < chips.count; i++) {
            UIView *chip = chips[i];
            CGFloat chipWidth = kChipWidths[i] * unit;
            chip.frame = CGRectMake(x, 0, chipWidth, height);
            chip.layer.cornerRadius = height / 2;
            chip.subviews.firstObject.frame = CGRectMake(kChipPad * unit, (height - kChipBar * unit) / 2, chipWidth - 2 * kChipPad * unit, kChipBar * unit);
            x += chipWidth + kChipGap * unit;
        }
        return height;
    }];
    for (NSUInteger i = 0; i < kChipCount; i++) {
        UIView *chip = SGRPreviewGlass();
        [chip addSubview:SGRPreviewBar(SGRSecondary())];
        [chipsPart addSubview:chip];
        [chips addObject:chip];
    }
    chipsPart.accessibilityLabel = chipsName;

    UIView *searchCapsule = SGRPreviewGlass();
    UIImageView *searchGlyph = SGRPreviewSymbol(@"magnifyingglass", SGRSecondary());
    UIView *searchBarLine = SGRPreviewBar(SGRSecondary());
    [searchCapsule addSubview:searchGlyph];
    [searchCapsule addSubview:searchBarLine];
    UIView *searchPart = [card addPartWithLayout:^CGFloat(UIView *part, CGFloat width, CGFloat unit) {
        CGFloat height = kSearchBar * unit, icon = kSearchGlyph * unit, pad = kSearchPad * unit;
        CGFloat boxW = MAX(0, width - 2 * SGRPagePreviewMargin);
        searchCapsule.frame = CGRectMake(SGRPagePreviewMargin, 0, boxW, height);
        searchCapsule.layer.cornerRadius = height / 2;
        searchGlyph.frame = CGRectMake(pad, (height - icon) / 2, icon, icon);
        CGFloat barX = CGRectGetMaxX(searchGlyph.frame) + kSearchGap * unit;
        CGFloat barH = kSearchTextHeight * unit;
        searchBarLine.frame = CGRectMake(barX, (height - barH) / 2, MIN(kSearchTextBar * unit, MAX(0, boxW - barX - pad)), barH);
        return height;
    }];
    [searchPart addSubview:searchCapsule];
    searchPart.accessibilityLabel = SGL(@"settings.library.preview.search_bar", @"Persistent search bar");

    NSMutableArray<UIImageView *> *pinCovers = [NSMutableArray arrayWithCapacity:kPinnedCount];
    NSMutableArray<UIView *> *pinBars = [NSMutableArray arrayWithCapacity:kPinnedCount];
    UIView *pinnedPart = [card addPartWithLayout:^CGFloat(UIView *part, CGFloat width, CGFloat unit) {
        CGFloat gap = kPinnedGap * unit;
        CGFloat side = floor((width - SGRPagePreviewMargin - 3 * gap) / 3.25);
        CGFloat barH = kPinnedBar * unit, barGap = kPinnedBarGap * unit;
        CGFloat x = SGRPagePreviewMargin;
        for (NSUInteger i = 0; i < kPinnedCount; i++) {
            pinCovers[i].frame = CGRectMake(x, 0, side, side);
            pinCovers[i].layer.cornerRadius = SGRRadiusCover * unit;
            pinBars[i].frame = CGRectMake(x, side + barGap, side * 0.72, barH);
            x += side + gap;
        }
        return side + barGap + barH;
    }];
    for (NSUInteger i = 0; i < kPinnedCount; i++) {
        UIImageView *cover = SGRPreviewCover(i);
        UIView *bar = SGRPreviewBar(SGRPrimary());
        [pinnedPart addSubview:cover];
        [pinnedPart addSubview:bar];
        [pinCovers addObject:cover];
        [pinBars addObject:bar];
    }
    pinnedPart.accessibilityLabel = SGL(@"settings.library.preview.pinned_row", @"Pinned covers row");

    UIImageView *sortGlyph = SGRPreviewSymbol(@"arrow.up.arrow.down", SGRSecondary());
    UIView *sortBar = SGRPreviewBar(SGRSecondary());
    UIImage *gridToggleImage = SGRPreviewSymbol(@"square.grid.2x2", SGRSecondary()).image;
    UIImage *listToggleImage = SGRPreviewSymbol(@"list.bullet", SGRSecondary()).image;
    UIImageView *viewGlyph = SGRPreviewSymbol(@"square.grid.2x2", SGRSecondary());
    UIView *sortPart = [card addPartWithLayout:^CGFloat(UIView *part, CGFloat width, CGFloat unit) {
        CGFloat height = kSortRow * unit, glyphSize = kSortGlyph * unit, middle = height / 2;
        sortGlyph.frame = CGRectMake(SGRPagePreviewMargin, middle - glyphSize / 2, glyphSize, glyphSize);
        sortBar.frame = CGRectMake(CGRectGetMaxX(sortGlyph.frame) + kSortGap * unit, middle - kSortBar * unit / 2, kSortBarWidth * unit, kSortBar * unit);
        viewGlyph.frame = CGRectMake(width - SGRPagePreviewMargin - glyphSize, middle - glyphSize / 2, glyphSize, glyphSize);
        return height;
    }];
    for (UIView *view in @[sortGlyph, sortBar, viewGlyph]) [sortPart addSubview:view];
    sortPart.accessibilityLabel = sortName;

    NSMutableArray<UIImageView *> *itemCovers = [NSMutableArray arrayWithCapacity:kItemPool];
    NSMutableArray<UIView *> *itemTitles = [NSMutableArray arrayWithCapacity:kItemPool];
    NSMutableArray<UIView *> *itemSubs = [NSMutableArray arrayWithCapacity:kItemPool];
    NSMutableArray<UIView *> *itemLines = [NSMutableArray arrayWithCapacity:kItemPool];
    UIView *itemsPart = [card addPartWithLayout:^CGFloat(UIView *part, CGFloat width, CGFloat unit) {
        BOOL grid = SGRLibraryLayoutIsGrid(layout);
        BOOL smallGrid = layout == SGRLibraryLayoutSmallGrid;
        BOOL compactRows = layout == SGRLibraryLayoutCompact;
        BOOL showSub = underName != SGRLibraryUnderNameNothing;
        CGFloat subFactor = underName == SGRLibraryUnderNameCreator ? 0.36 : 0.58;
        CGFloat innerW = MAX(0, width - 2 * SGRPagePreviewMargin);

        if (grid) {
            NSUInteger cols = smallGrid ? 4 : 3;
            NSUInteger rows = 2;
            NSUInteger visible = MIN(kItemPool, cols * rows);
            CGFloat gap = (smallGrid ? 6.0 : 8.0) * unit;
            CGFloat rowGap = (smallGrid ? 8.0 : 10.0) * unit;
            CGFloat side = floor((innerW - (CGFloat)(cols - 1) * gap) / (CGFloat)cols);
            CGFloat titleH = (smallGrid ? 5.5 : 6.5) * unit;
            CGFloat subH = (smallGrid ? 4.5 : 5.5) * unit;
            CGFloat textGap = (smallGrid ? 4.0 : 5.0) * unit;
            CGFloat lineGap = 3.0 * unit;
            CGFloat cellH = side + textGap + titleH + (showSub ? lineGap + subH : 0);
            CGFloat radius = (smallGrid ? SGRRadiusThumb : SGRRadiusCover) * unit;

            for (NSUInteger i = 0; i < kItemPool; i++) {
                BOOL on = i < visible;
                itemCovers[i].hidden = !on;
                itemTitles[i].hidden = !on;
                itemSubs[i].hidden = !on || !showSub;
                itemLines[i].hidden = YES;
                if (!on) continue;
                NSUInteger r = i / cols, c = i % cols;
                CGFloat x = SGRPagePreviewMargin + (CGFloat)c * (side + gap);
                CGFloat y = (CGFloat)r * (cellH + rowGap);
                itemCovers[i].frame = CGRectMake(x, y, side, side);
                itemCovers[i].layer.cornerRadius = radius;
                itemTitles[i].frame = CGRectMake(x, y + side + textGap, side * (i % 2 ? 0.82 : 0.68), titleH);
                itemSubs[i].frame = CGRectMake(x, y + side + textGap + titleH + lineGap, side * subFactor, subH);
            }
            return (CGFloat)rows * cellH + (CGFloat)(rows - 1) * rowGap;
        }

        NSUInteger visible = compactRows ? kCompactRows : kListRows;
        CGFloat art = (compactRows ? 22.0 : 32.0) * unit;
        CGFloat padY = (compactRows ? 3.0 : 4.0) * unit;
        CGFloat rowH = art + 2 * padY;
        CGFloat textGap = 8.0 * unit;
        CGFloat titleH = (compactRows ? 6.0 : 7.0) * unit;
        CGFloat subH = (compactRows ? 5.0 : 5.5) * unit;
        CGFloat lineGap = (compactRows ? 3.5 : 4.5) * unit;
        CGFloat textX = SGRPagePreviewMargin + art + textGap;
        CGFloat textW = MAX(0, width - SGRPagePreviewMargin - textX);
        CGFloat hairlineH = 1.0 / MAX(1.0, UIScreen.mainScreen.scale);

        for (NSUInteger i = 0; i < kItemPool; i++) {
            BOOL on = i < visible;
            itemCovers[i].hidden = !on;
            itemTitles[i].hidden = !on;
            itemSubs[i].hidden = !on || !showSub;
            itemLines[i].hidden = !on || i + 1 == visible;
            if (!on) continue;
            CGFloat y = (CGFloat)i * rowH;
            itemCovers[i].frame = CGRectMake(SGRPagePreviewMargin, y + padY, art, art);
            itemCovers[i].layer.cornerRadius = (compactRows ? 4.5 : SGRRadiusThumb) * unit;
            CGFloat titleW = textW * (i % 3 == 0 ? 0.62 : i % 3 == 1 ? 0.76 : 0.54);
            if (showSub) {
                CGFloat blockH = titleH + lineGap + subH;
                CGFloat topY = y + (rowH - blockH) / 2;
                itemTitles[i].frame = CGRectMake(textX, topY, titleW, titleH);
                itemSubs[i].frame = CGRectMake(textX, topY + titleH + lineGap, textW * subFactor, subH);
            } else {
                itemTitles[i].frame = CGRectMake(textX, y + (rowH - titleH) / 2, titleW, titleH);
            }
            itemLines[i].frame = CGRectMake(textX, y + rowH - hairlineH, MAX(0, width - textX), hairlineH);
        }
        return (CGFloat)visible * rowH;
    }];
    for (NSUInteger i = 0; i < kItemPool; i++) {
        UIImageView *cover = SGRPreviewCover(kFirstCover + i);
        UIView *rowTitle = SGRPreviewBar(i == 0 ? SGRAccent() : SGRPrimary());
        UIView *rowSub = SGRPreviewBar(SGRSecondary());
        UIView *line = [UIView new];
        line.backgroundColor = SGRHairline();
        for (UIView *v in @[cover, rowTitle, rowSub, line]) [itemsPart addSubview:v];
        [itemCovers addObject:cover];
        [itemTitles addObject:rowTitle];
        [itemSubs addObject:rowSub];
        [itemLines addObject:line];
    }

    [card addTabBarShowing:SGRPreviewTabLibrary];

    card.state = ^id<NSObject> {
        return @[
            @(SGFlag(SGRKeyLibraryHideChips, NO)),
            @(SGHidden(SGRKeyPageAmbient)),
            @(SGRLibraryLayoutStored()),
            @(SGRLibraryUnderNameStored()),
            @(SGFlag(SGRKeyLibraryPinnedRow, NO)),
            @(SGFlag(SGRKeyLibrarySearchStays, NO)),
        ];
    };
    card.apply = ^(SGRPagePreview *preview, NSArray<NSNumber *> *state) {
        BOOL nextCompact = state[0].boolValue;
        BOOL ambient = state[1].boolValue;
        SGRLibraryLayout nextLayout = (SGRLibraryLayout)state[2].integerValue;
        SGRLibraryUnderName nextUnder = (SGRLibraryUnderName)state[3].integerValue;
        BOOL nextPinned = state[4].boolValue;
        BOOL nextSearch = state[5].boolValue;

        BOOL compactChanged = nextCompact != compact;
        BOOL itemsChanged = nextLayout != layout || nextUnder != underName;
        compact = nextCompact;
        layout = nextLayout;
        underName = nextUnder;
        pinnedRow = nextPinned;
        searchStays = nextSearch;

        viewGlyph.image = SGRLibraryLayoutIsGrid(layout) ? listToggleImage : gridToggleImage;
        preview.topTint = ambient ? SGRPreviewColor(kFirstCover) : nil;
        [preview setPart:chipsPart shown:!compact];
        [preview setPart:menu shown:compact];
        [preview setPart:searchPart shown:searchStays];
        [preview setPart:pinnedPart shown:pinnedRow];
        if (compactChanged) [preview revealPart:titlePart];
        else if (itemsChanged) [preview revealPart:itemsPart];
    };
    return card;
}

SGRPagePreview *SGRLibraryPreview(void) {
    NSString *title = SGL(@"settings.library.preview.title", @"Your Library");
    NSString *menuName = SGL(@"settings.library.preview.menu", @"Sort and view menu");
    NSString *chipsName = SGL(@"settings.library.preview.chips", @"Filter chips");
    NSString *sortName = SGL(@"settings.library.preview.sort_row", @"Sort order and view");
    return libraryPreview(title, menuName, chipsName, sortName);
}

static SGModRow *notifyingPickRow(NSString *title, NSString *subtitle, NSString *key, NSArray<NSString *> *choices, NSInteger fallback) {
    SGModRow *row = SGAppliesAtOnce(SGPickRow(title, subtitle, key, choices, fallback));
    void (^original)(NSInteger) = row.chosen;
    row.chosen = ^(NSInteger index) {
        if (original) original(index);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLibraryLayoutDidChangeNotification object:nil];
    };
    return row;
}

SGModSection *SGRLibrarySection(void) {
    SGModRow *layoutRow = notifyingPickRow(
        SGL(@"settings.library.layout.title", @"Layout"),
        SGL(@"settings.library.layout.subtitle", @"Choose between List, Compact, Grid, or Small grid"),
        SGRKeyLibraryLayout,
        @[
            SGL(@"settings.library.menu.list", @"List"),
            SGL(@"settings.library.layout.compact", @"Compact"),
            SGL(@"settings.library.menu.grid", @"Grid"),
            SGL(@"settings.library.layout.small_grid", @"Small grid"),
        ],
        SGRLibraryLayoutList);
    SGModRow *underNameRow = notifyingPickRow(
        SGL(@"settings.library.under_name.title", @"Under name"),
        SGL(@"settings.library.under_name.subtitle", @"Choose what appears beneath each item's title"),
        SGRKeyLibraryUnderName,
        @[
            SGL(@"settings.library.under_name.type_and_creator", @"Type and creator"),
            SGL(@"settings.library.under_name.creator", @"Creator"),
            SGL(@"settings.library.under_name.nothing", @"Nothing"),
        ],
        SGRLibraryUnderNameTypeAndCreator);
    SGModRow *keepFilter = SGAppliesAtOnce(SGOptionRow(
        SGL(@"settings.library.keep_filter.title", @"Keep filter"),
        SGL(@"settings.library.keep_filter.subtitle", @"Remember the active Library filter chip across launches"),
        SGRKeyLibraryKeepFilter));
    SGModRow *searchStays = SGAppliesAtOnce(SGOptionRow(
        SGL(@"settings.library.search_stays.title", @"Persistent search"),
        SGL(@"settings.library.search_stays.subtitle", @"Pin a glass search bar below the Library header"),
        SGRKeyLibrarySearchStays));
    SGModRow *showLiked = SGShownRow(
        SGL(@"settings.library.show_liked_songs.title", @"Liked Songs"),
        SGL(@"settings.library.show_liked_songs.subtitle", @"Show Liked Songs in Your Library"),
        SGRKeyLibraryHideLikedSongs);
    SGModRow *showEpisodes = SGShownRow(
        SGL(@"settings.library.show_your_episodes.title", @"Your Episodes"),
        SGL(@"settings.library.show_your_episodes.subtitle", @"Show Your Episodes in Your Library"),
        SGRKeyLibraryHideYourEpisodes);
    SGModRow *showLocal = SGShownRow(
        SGL(@"settings.library.show_local_files.title", @"Local Files"),
        SGL(@"settings.library.show_local_files.subtitle", @"Show Local Files in Your Library"),
        SGRKeyLibraryHideLocalFiles);

    SGModRow *add = SGSwitchRow(SGL(@"settings.library.glass_add.title", @"Glass add buttons"),
                               SGL(@"settings.library.glass_add.subtitle", @"Add songs in a playlist and Import in Local Files on Liquid Glass"), SGRKeyGlassAddButtons);
    add.visible = ^BOOL { return SGRedesignAvailable(); };
    SGModRow *pinned = SGOptionRow(SGL(@"settings.library.pinned_row", @"Pinned items in a row"),
        SGL(@"settings.library.pinned_row.subtitle", @"Large covers above the list in Your Library, scrolled sideways"), SGRKeyLibraryPinnedRow);
    pinned.visible = ^BOOL { return SGRLibraryPinnedRowAvailable(); };
    NSArray *styles = @[SGL(@"settings.library.liked.default", @"Default"), SGL(@"settings.library.liked.light", @"Light Blue"),
                        SGL(@"settings.library.liked.cobalt", @"Cobalt"), SGL(@"settings.library.liked.navy", @"Navy"),
                        SGL(@"settings.library.liked.sunset", @"Sunset"), SGL(@"settings.library.liked.ocean", @"Ocean"),
                        SGL(@"settings.library.liked.forest", @"Forest"), SGL(@"settings.library.liked.berry", @"Berry"),
                        SGL(@"settings.library.liked.graphite", @"Graphite"), SGL(@"settings.library.liked.accent", @"Accent")];
    SGModRow *liked = SGPictureRow(SGL(@"settings.library.liked.title", @"Liked Songs artwork"), styles,
        ^NSInteger { return SGRLikedStyle(); }, ^(NSInteger index) { SGRChooseLikedStyle(index); },
        ^UIImage *(NSInteger index, CGSize size) { return SGRLikedArtworkForStyle(index); });
    liked.searchIdentifier = SGRKeyLikedStyle;
    return SGNotedSection(SGL(@"settings.library.title", @"Library"), [@[
            layoutRow,
            underNameRow,
            SGWithNew(SGOptionRow(SGL(@"settings.library.compact.title", @"Compact library"),
                        SGL(@"settings.library.compact.subtitle", @"Hides the filter chips under the title. A menu beside it sorts, switches between list and grid, and clears a filter, through Spotify's own controls."),
                        SGRKeyLibraryHideChips), @"libraryPage"),
            keepFilter,
            searchStays,
            SGNeedsRestart(pinned),
            showLiked,
            showEpisodes,
            showLocal,
            SGRWithLooks(SGOptionRow(SGL(@"settings.library.playing_color.title", @"Playing song's color"),
                        SGL(@"settings.library.playing_color.subtitle", @"Use the current song's cover color behind the Library header"), SGRKeyLibraryPlayingColour),
                        SGRMiniatureLibrary, SGRMiniatureLibraryColor),
            add,
            SGAppliesAtOnce(liked),
            SGAppliesAtOnce(SGSwitchRow(SGL(@"settings.library.liked.pull", @"Pull down to search playlists and Liked Songs"),
                        SGL(@"settings.library.liked.pull_hint", @"Pull down at the top of the list to search by title, artist or album."), SGKeyLikedPullSearch)),
            SGArtistSearchPinnedRow(),
        ] arrayByAddingObjectsFromArray:SGRPageAmbientRows()],
        [@[SGL(@"settings.library.compact.note", @"Folders keep their chips. Whenever the menu cannot reach Spotify's controls, the chips stay."),
           SGL(@"settings.library.pin_order.note", @"To move a pinned item in Your Library, hold it until it lifts, then drag right away. The order stays on this device.")] componentsJoinedByString:@"\n\n"]);
}
