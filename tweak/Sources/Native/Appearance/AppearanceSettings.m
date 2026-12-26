#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGLikedColorRow.inc"
#import "Shared/TrackColors/TrackColorSettings.h"
#import "Appearance.h"
#import "Shared/ContextMenu/MenuSettings.h"

// The preset is read off the color stored, so the hooks keep the one key they read and a color set before
// presets existed stays in effect: Apple Music's red reads as Apple Music, any other color as Custom, none
// as Spotify. The custom color is put aside while a preset is in place, so Custom brings it back.
static NSArray<NSString *> *presets(void) {
    return @[@"Spotify", @"Apple Music", SGL(@"settings.appearance.accent_preset.choice.custom", @"Custom")];
}

static NSInteger preset(void) {
    NSInteger rgb = SGInt(SGKeyAccent, -1);
    if (rgb < 0 || rgb > 0xFFFFFF) return 0;
    return rgb == SGAppleMusicRed ? 1 : 2;
}

// Either row stores the color through this.
static void setAccent(NSInteger rgb) {
    SGRestartWillChange(SGKeyAccent, ^id { return @(SGInt(SGKeyAccent, -1)); });
    SGSetInt(SGKeyAccent, rgb);
}

static NSInteger customColor(void) {
    if (preset() == 2) return SGAccentRGB();
    NSInteger custom = SGInt(SGKeyAccentCustom, SGSpotifyGreen);
    return custom < 0 || custom > 0xFFFFFF ? SGSpotifyGreen : custom;
}

static void choosePreset(NSInteger index) {
    if (preset() == 2) SGSetInt(SGKeyAccentCustom, SGAccentRGB());
    setAccent(index == 0 ? -1 : index == 1 ? SGAppleMusicRed : customColor());
}

// A color from the sheet, a swatch's or the picker's: Custom, and first among the recent colors when it is another.
static void chooseColor(NSInteger rgb) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSArray<NSNumber *> *recent = SGAccentRecentFrom([store objectForKey:SGKeyAccentRecent]);
    [store setObject:SGAccentRecentAdding(recent, rgb, SGAccentRGB()) forKey:SGKeyAccentRecent];
    setAccent(rgb);
    SGSetInt(SGKeyAccentCustom, rgb);
}

NSArray<SGModSection *> *SGNativeAppearanceSections(void) {
    SGModRow *explicit = SGShownRow(SGL(@"settings.appearance.explicit_badge.title", @"Explicit badge"),
        SGL(@"settings.appearance.explicit_badge.note", @"The E mark. Content restrictions and VoiceOver stay the same."), SGKeyHideExplicit);
    SGSearchKeywords(explicit, SGL(@"settings.appearance.hide_explicit.title", @"Hide explicit badge"));
    explicit.changed = ^(BOOL on) { SGRefreshExplicitBadges(); };
    SGModRow *palette = SGPictureRow(SGL(@"settings.appearance.accent_preset.title", @"Accent color preset"), presets(),
        ^NSInteger { return preset(); }, ^(NSInteger index) { choosePreset(index); }, ^UIImage *(NSInteger index, CGSize size) {
            NSInteger rgb = index == 0 ? SGSpotifyGreen : index == 1 ? SGAppleMusicRed : customColor();
            return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
                [SGColorRGB(rgb) setFill];
                UIRectFill((CGRect){CGPointZero, size});
            }];
        });
    palette.pictureSize = CGSizeMake(36, 36);
    palette.pictureState = ^NSString *{ return @(customColor()).stringValue; };
    SGSearchKeywords(palette, [presets() componentsJoinedByString:@" "]);
    SGModRow *colour = SGStatActionRow(SGL(@"settings.appearance.accent_color.title", @"Accent color"), nil, ^NSString *{ return [NSString stringWithFormat:@"#%06lX", (long)SGAccentRGB()]; }, ^{
        SGPickAccent(SGL(@"settings.appearance.accent_color.title", @"Accent color"), SGAccentRGB(),
                     SGAccentRecentFrom([NSUserDefaults.standardUserDefaults objectForKey:SGKeyAccentRecent]), ^(NSInteger rgb) { chooseColor(rgb); });
    });
    colour.swatch = ^UIColor *{ return SGColorRGB(SGAccentRGB()); };
    return @[
        SGSection(SGL(@"settings.appearance.theme.header", @"Theme"), @[
            SGWithSymbol(SGNeedsRestart(SGOptionRow(SGL(@"settings.appearance.amoled_background.title", @"AMOLED background"), nil, SGKeyAmoled)), @"moon")]),
        SGSection(SGL(@"settings.appearance.accent.header", @"Accent"), @[
            SGAppliesAtOnce(SGSearchIdentified(palette, @"menu.native.accentPreset")),
            SGWithSymbol(SGSearchIdentified(colour, SGKeyAccent), @"eyedropper"),
            SGLikedColorRow(SGAccentRGB(), SGPickAccent)]),
        SGMenuSection(NO),
        SGTrackColorSection(),
        SGSection(SGL(@"settings.appearance.pages.header", @"Pages & badges"), @[SGWithSymbol(explicit, @"e.square")]),
    ];
}
