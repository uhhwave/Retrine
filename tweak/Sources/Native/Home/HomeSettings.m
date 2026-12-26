#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/Flags/Flags.h"
#import "Shared/LikedSongs/ArtistSettings.inc"
#import "Home.h"

static SGModRow *choiceRow(NSString *title, SGHomeChoice choice) {
    SGModRow *row = SGPickRow(title, nil, SGHomeChoiceKey(choice), SGHomeChoiceNames(choice), SGHomeChoiceDefault(choice));
    row.dimsWithout = SGKeyHomeGradient;
    return SGAppliesAtOnce(row);
}

static SGModRow *colorRow(void) {
    NSString *title = SGL(@"settings.home.gradient.color.title", @"Color");
    NSString *key = SGHomeChoiceKey(SGHomeChoiceTint);
    NSArray *names = SGHomeChoiceNames(SGHomeChoiceTint);
    NSInteger custom = SGHomeCustomTintIndex();
    SGModRow *row = SGPictureRow(title, names, ^NSInteger { return SGHomeChoiceValue(SGHomeChoiceTint); },
        ^(NSInteger index) { SGSetInt(key, index); }, ^UIImage *(NSInteger index, CGSize size) {
            return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
                [SGColorRGB(SGHomeTint(index, YES)) setFill];
                UIRectFill((CGRect){CGPointZero, size});
            }];
        });
    row.pictureSize = CGSizeMake(32, 32);
    row.pictureState = ^NSString *{ return @(SGHomeTint(custom, YES)).stringValue; };
    row.dimsWithout = SGKeyHomeGradient;
    return SGSearchIdentified(SGAppliesAtOnce(row), key);
}

SGModSection *SGNativeLibrarySection(void) {
    NSString *key = @"ios-feature-yourlibaryx.denser_rows_enabled";
    SGModRow *denser = SGFlagRow(SGL(@"settings.home.library.denser_rows.title", @"Denser rows"), key);
    denser.visible = ^BOOL { return SGFlagCatalogContains(SGGetFlagCatalog(), key); };
    return SGSection(SGL(@"settings.home.library.header", @"Library"), @[
            SGArtistSearchPinnedRow(),
            denser,
            SGFlagRow(SGL(@"settings.home.library.sort_playlists_recent.title", @"Sort playlists by recently updated"), @"ios-feature-yourlibaryx.recently_updated_playlists_sort_enabled"),
            SGFlagRow(SGL(@"settings.home.library.sort_artists_recent.title", @"Sort artists by recently updated"), @"ios-feature-yourlibaryx.recently_updated_artists_sort_enabled"),
            SGFlagRow(SGL(@"settings.home.library.recents.title", @"Recents"), @"ios-feature-yourlibaryx.recents_enabled"),
            SGFlagRow(SGL(@"settings.home.library.recents_sort_order.title", @"Recents sort order"), @"ios-feature-yourlibaryx.recents_sort_order_enabled"),
            SGFlagRow(SGL(@"settings.home.library.library_settings.title", @"Library settings"), @"ios-feature-yourlibaryx.library_settings_enabled"),
            SGFlagRow(SGL(@"settings.home.library.library_pro.title", @"Library Pro"), @"ios-feature-yourlibaryx.your_library_pro_enabled"),
    ]);
}

UIViewController *SGHomeSettingsPage(void) {
    SGModRow *gradient = SGNeedsRestart(SGOptionRow(SGL(@"settings.home.gradient.title", @"Gradient"), nil, SGKeyHomeGradient));
    SGSearchKeywords(gradient, SGL(@"settings.home.gradient.show.title", @"Show"));
    NSString *custom = SGL(@"menu.custom", @"Custom");
    SGModRow *edit = SGActionRow(custom, nil, ^{
        SGPickColor(custom, SGHomeTint(SGHomeCustomTintIndex(), YES), ^(NSInteger rgb) {
            SGSetInt(SGKeyHomeGradientCustom, rgb);
        });
    });
    edit.visible = ^BOOL { return SGHomeChoiceValue(SGHomeChoiceTint) == SGHomeCustomTintIndex(); };
    edit.value = ^NSString *{ return [NSString stringWithFormat:@"#%06X", SGHomeTint(SGHomeCustomTintIndex(), YES)]; };
    edit.swatch = ^UIColor *{ return SGColorRGB(SGHomeTint(SGHomeCustomTintIndex(), YES)); };
    edit.dimsWithout = SGKeyHomeGradient;

    NSArray<SGModSection *> *sections = @[
        SGSection(SGL(@"settings.home.gradient.header", @"Gradient"), @[
            gradient, colorRow(), SGWithStyle(edit, SGActionStyleEdit),
            choiceRow(SGL(@"settings.home.gradient.strength.title", @"Strength"), SGHomeChoiceStrength),
            choiceRow(SGL(@"settings.home.gradient.height.title", @"Height"), SGHomeChoiceHeight),
        ]),
        SGSection(SGL(@"settings.home.on_home.header", @"On Home"), @[
            SGShownRow(SGL(@"settings.home.hide.pills.title", @"Filter pills"), nil, SGHideHomePills),
            SGShownRow(SGL(@"settings.home.hide.shortcuts.title", @"Shortcuts grid"), nil, SGHideHomeShortcuts),
            SGShownRow(SGL(@"settings.home.hide.promo.title", @"Promo cards"), nil, SGHideHomePromo),
            SGShownRow(SGL(@"settings.home.hide.previews.title", @"Preview cards"), nil, SGHideHomePreviews),
        ]),
        SGNotedSection(SGL(@"settings.artist.spotify_own.header", @"Spotify's own"), @[
            SGFlagRow(SGL(@"settings.home.pull_to_refresh.title", @"Pull to refresh"), @"ios-home-evopage-impl.pull_to_refresh_enabled"),
        ], SGL(@"settings.flags.force_note", @"On forces this feature on. Off lets Spotify decide.")),
    ];
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.main.home.title", @"Home") intro:SGRestartNote sections:sections footer:nil];
}
