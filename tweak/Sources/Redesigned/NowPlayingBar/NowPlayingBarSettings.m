#import "Core/SGCore.h"
#import "Core/SGFlagForce.h"
#import "Settings/SGModPage.h"
#import "Redesigned/Kit/SGRMiniatures.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/Navbar/BarTint.h"
#import "Redesigned/Player/PlayerTrackMotion.h"
#import "NowPlayingBar.h"

// Keep Spotify's collection observer and action alive for live preset changes, even for legacy off overrides.
__attribute__((constructor)) static void registerAddForcer(void) {
    SGRegisterFlagRestartValue(SGRBarAddFlag, ^id {
        return SGRedesignedUI() ? @(SGRBarLegacyLike()) : SGFlagOverride(SGRBarAddFlag);
    });
    SGFlagForcer add = ^id(NSString *key) {
        return [key isEqualToString:SGRBarAddFlag] && SGRedesignedUI() ? @YES : nil;
    };
    SGRegisterFlagForcer(YES, add, add);
}

NSArray<SGModRow *> *SGRNowPlayingBarRows(UIWindow *window) {
    NSArray *modes = @[SGL(@"menu.default", @"Default"), SGL(@"settings.player.follows_cover.title", @"Follow the cover"),
                       SGL(@"menu.custom", @"Custom")];
    SGModRow *tint = SGPickRow(SGRBarTintTitle(), nil, SGRKeyMiniTintMode, modes, SGRMiniTintDefault);
    tint.chosen = ^(NSInteger mode) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGRKeyMiniTintMode object:nil];
    };
    SGModRow *color = SGStatActionRow(modes[SGRMiniTintCustom], nil, ^NSString *{
        return [NSString stringWithFormat:@"#%06lX", (long)SGRMiniTintRGB()];
    }, ^{
        SGPickColor(SGRBarTintTitle(), SGRMiniTintRGB(), ^(NSInteger rgb) {
            SGSetInt(SGRKeyMiniTint, rgb);
            [NSNotificationCenter.defaultCenter postNotificationName:SGRKeyMiniTintMode object:nil];
        });
    });
    color.swatch = ^UIColor *{ return SGColorRGB(SGRMiniTintRGB()); };
    color.searchIdentifier = SGRKeyMiniTint;
    color.visible = ^BOOL { return SGInt(SGRKeyMiniTintMode, SGRMiniTintDefault) == SGRMiniTintCustom; };
    // The tab bar reads the switch as each scroll goes; a bar minimized when it goes off grows back at once.
    SGModRow *minimize = SGSwitchRow(SGL(@"settings.nowplayingbar.minimize.title", @"Minimize while scrolling"), SGL(@"settings.nowplayingbar.minimize.subtitle", @"Between two tabs as a page scrolls down"), SGRKeyNavbarMinimize);
    minimize.changed = ^(BOOL on) {
        SGRUIKitTabBarMinimizeChanged();
        if (!on) SGRSetTabBarMinimized(NO, NO);
        SGRRefreshTabBar();
    };
    SGModRow *inlineConnect = SGOptionRow(SGL(@"settings.nowplayingbar.device_button.title", @"Device button when minimized"), SGL(@"settings.nowplayingbar.device_button.subtitle", @"Kept on the bar between the tabs"), SGRKeyBarInlineConnect);
    inlineConnect.waitsOn = SGRKeyNavbarMinimize;
    inlineConnect.changed = ^(BOOL on) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *inlineArtist = SGOptionRow(SGL(@"settings.nowplayingbar.inline_artist.title", @"Artist under the title when minimized"), SGL(@"settings.nowplayingbar.inline_artist.subtitle", @"A second line on the bar between the tabs, when it fits"), SGRKeyBarInlineArtist);
    inlineArtist.waitsOn = SGRKeyNavbarMinimize;
    inlineArtist.changed = ^(BOOL on) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *artists = SGPickRow(SGL(@"settings.nowplayingbar.artists.title", @"Artists"), nil, SGRKeyBarArtists,
        @[SGL(@"settings.nowplayingbar.artists.all", @"All"), SGL(@"settings.nowplayingbar.artists.main", @"Main artist"),
          SGL(@"settings.nowplayingbar.artists.none", @"None")], SGRBarArtistsAll);
    artists.chosen = ^(NSInteger index) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *titleLines = SGPickRow(SGL(@"settings.nowplayingbar.title_lines.title", @"Title lines"),
        SGL(@"settings.nowplayingbar.title_lines.subtitle", @"When the mini player is expanded"), SGRKeyBarTitleLines,
        @[SGL(@"settings.nowplayingbar.title_lines.one", @"1 line"), SGL(@"settings.nowplayingbar.title_lines.two", @"2 lines")],
        SGRBarTitleLinesOne);
    titleLines.chosen = ^(NSInteger index) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *artistPosition = SGPickRow(SGL(@"settings.nowplayingbar.artist_position.title", @"Artist position"), nil, SGRKeyBarArtistPosition,
        @[SGL(@"settings.nowplayingbar.artist_position.under", @"Under title"), SGL(@"settings.nowplayingbar.artist_position.beside", @"Beside title")],
        SGRBarArtistUnder);
    artistPosition.chosen = ^(NSInteger index) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *buttonSize = SGPickRow(SGL(@"settings.nowplayingbar.button_size.title", @"Control button size"), nil, SGRKeyBarButtonSize,
        @[SGL(@"settings.nowplayingbar.button_size.compact", @"Compact"), SGL(@"settings.nowplayingbar.button_size.standard", @"Standard"),
          SGL(@"settings.nowplayingbar.button_size.large", @"Large")], SGRBarButtonSizeStandard);
    buttonSize.chosen = ^(NSInteger index) { SGRNowPlayingBarFollowTabBar(); };
    NSArray *presets = @[SGL(@"settings.nowplayingbar.controls.play", @"Play only"),
                         SGL(@"settings.nowplayingbar.controls.like", @"Play & Like"),
                         SGL(@"settings.nowplayingbar.controls.next", @"Play & Next"),
                         SGL(@"settings.nowplayingbar.controls.previous", @"Previous, Play & Next")];
    SGModRow *controls = SGPickRow(SGL(@"settings.nowplayingbar.controls.title", @"Mini player controls"), nil,
                                   SGRKeyBarControls, presets, SGRBarFullControls());
    controls.chosen = ^(NSInteger index) { SGRNowPlayingBarFollowTabBar(); };
    SGSearchKeywords(controls, SGL(@"settings.nowplayingbar.next_button.title", @"Next button"));
    SGSearchKeywords(controls, SGL(@"settings.nowplayingbar.hide_like.title", @"Like button"));
    SGModRow *inlineControls = SGPickRow(SGL(@"settings.nowplayingbar.inline_controls.title", @"Controls when minimized"), nil,
                                         SGRKeyBarInlineControls, presets, SGRBarPlayOnly);
    inlineControls.waitsOn = SGRKeyNavbarMinimize;
    inlineControls.chosen = controls.chosen;
    SGModRow *inlineMotion = SGSwitchRow(SGL(@"settings.nowplayingbar.inline_motion.title", @"Animate song changes when minimized"), nil, SGRKeyBarInlineTrackDepth);
    inlineMotion.waitsOn = SGRKeyNavbarMinimize;
    SGModRow *compact = (SGRBarCompactByDefault(window) ? SGSwitchRow : SGOptionRow)(
        SGL(@"settings.nowplayingbar.compact.title", @"Compact mini player"),
        SGL(@"settings.nowplayingbar.compact.subtitle", @"A slimmer bar with smaller artwork"), SGRKeyBarCompact);
    compact.changed = ^(BOOL on) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *shape = SGPickRow(SGL(@"settings.nowplayingbar.artwork_shape.title", @"Artwork shape"), nil, SGRKeyBarArtworkShape,
                                  @[SGL(@"settings.nowplayingbar.artwork_shape.rounded_square", @"Rounded square"), SGL(@"settings.nowplayingbar.artwork_shape.circle", @"Circle")],
                                  SGRBarDefaultArtworkShape(window));
    shape.chosen = ^(NSInteger index) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *moving = SGAppliesAtOnce(SGSwitchRow(SGL(@"settings.nowplayingbar.animated_cover.title", @"Animated mini player cover"),
        SGL(@"settings.nowplayingbar.animated_cover.subtitle", @"Plays once per album. Sends artist and album names to Apple Music and may use mobile data. Local-only animation takes priority."), SGRKeyBarMotion));
    moving.changed = ^(BOOL on) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGRKeyBarMotion object:nil];
    };
    SGModRow *cover = SGShownRow(SGL(@"settings.nowplayingbar.cover.title", @"Cover artwork"), nil, SGRHideBarCover);
    cover.changed = ^(BOOL on) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *device = SGShownRow(SGL(@"settings.nowplayingbar.hide_device_button.title", @"Device button"),
        SGL(@"settings.nowplayingbar.hide_device_button.subtitle", @"On the full mini player"), SGRHideBarConnect);
    device.defaultOn = YES;
    SGModRow *progress = SGShownRow(SGL(@"settings.liveactivity.progressbar.title", @"Progress bar"), nil, SGRHideBarProgress);
    SGSearchKeywords(progress, SGL(@"settings.nowplayingbar.hide_progress.title", @"Hide the progress bar"));
    progress.changed = ^(BOOL on) { SGRNowPlayingBarFollowTabBar(); };
    SGRWithLooks(progress, SGRMiniatureBar, SGRMiniatureBarProgress);
    NSMutableArray *rows = [NSMutableArray arrayWithObject:minimize];
    BOOL uikit = SGRUIKitTabBarOn();
    if (SGRSystemTabBarAvailable()) {
        SGModRow *apple = SGNeedsRestart(SGOptionRow(SGL(@"settings.nowplayingbar.apple_tabbar.title", @"Apple's tab bar"),
            SGL(@"settings.nowplayingbar.apple_tabbar.subtitle", @"iOS draws and shrinks the bar, not Retrine"), SGRKeySystemTabBar));
        [rows addObject:apple];
    }
    if (SGBelowiOS26()) {
        SGModRow *expand = SGSwitchRow(SGL(@"settings.nowplayingbar.expand.title", @"Expand on scroll up"),
            SGL(@"settings.nowplayingbar.expand.subtitle", @"Off: only at the top of the page or on a tap on a tab"), SGRKeyNavbarExpandOnScrollUp);
        expand.waitsOn = SGRKeyNavbarMinimize;
        [rows addObject:expand];
    }
    [rows addObjectsFromArray:@[
        inlineControls,
        inlineMotion,
        inlineConnect,
        inlineArtist,
        artists,
        titleLines,
        artistPosition,
        SGSwitchRow(SGL(@"settings.nowplayingbar.motion.title", @"Animate song changes"), nil, SGRKeyBarTrackDepth),
        controls,
        buttonSize,
    ]];
    if (!uikit) [rows addObject:compact];
    [rows addObjectsFromArray:@[
        cover,
        shape,
        moving,
        tint, color,
        device,
        progress,
        SGShownRow(SGL(@"settings.nowplayingbar.listening_banner.title", @"“Listening on” banner"), nil, SGHideListeningBanner),
    ]];
    return rows;
}
