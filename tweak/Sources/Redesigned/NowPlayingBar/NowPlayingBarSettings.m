#import "Core/SGCore.h"
#import "Core/SGFlagForce.h"
#import "Settings/SGModPage.h"
#import "Redesigned/Kit/SGRMiniatures.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/Navbar/BarTint.h"
#import "Redesigned/Player/PlayerTrackMotion.h"
#import "NowPlayingBar.h"

BOOL SGRBarAddHidden(void) {
    id shown = SGFlagOverride(SGRBarAddFlag);
    return shown ? ![shown boolValue] : !SGFlag(SGKeyStock, NO);
}

// After an override (the row's own or the All flags page's), so a stored choice wins; read once, as Spotify reads the
// flag at launch, and only in the redesign.
__attribute__((constructor)) static void registerAddForcer(void) {
    SGRegisterFlagRestartValue(SGRBarAddFlag, ^id {
        return SGRedesignedUI() ? @(!SGRBarAddHidden()) : SGFlagOverride(SGRBarAddFlag);
    });
    SGRegisterFlagForcer(NO, ^id(NSString *key) {
        if (![key isEqualToString:SGRBarAddFlag]) return nil;
        static BOOL hidden;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ hidden = SGRedesignedUI() && SGRBarAddHidden(); });
        return hidden ? @NO : nil;
    }, nil);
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
        if (!on) SGRSetTabBarMinimized(NO, NO);
        SGRRefreshTabBar();
    };
    SGModRow *inlineConnect = SGOptionRow(SGL(@"settings.nowplayingbar.device_button.title", @"Device button when minimized"), SGL(@"settings.nowplayingbar.device_button.subtitle", @"Kept on the bar between the tabs"), SGRKeyBarInlineConnect);
    inlineConnect.waitsOn = SGRKeyNavbarMinimize;
    SGModRow *inlineArtist = SGOptionRow(SGL(@"settings.nowplayingbar.inline_artist.title", @"Artist under the title when minimized"), SGL(@"settings.nowplayingbar.inline_artist.subtitle", @"A second line on the bar between the tabs, when it fits"), SGRKeyBarInlineArtist);
    inlineArtist.waitsOn = SGRKeyNavbarMinimize;
    inlineArtist.changed = ^(BOOL on) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *artists = SGPickRow(SGL(@"settings.nowplayingbar.artists.title", @"Artists"), nil, SGRKeyBarArtists,
        @[SGL(@"settings.nowplayingbar.artists.all", @"All"), SGL(@"settings.nowplayingbar.artists.main", @"Main artist"),
          SGL(@"settings.nowplayingbar.artists.none", @"None")], SGRBarArtistsAll);
    artists.chosen = ^(NSInteger index) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *next = SGSwitchRow(SGL(@"settings.nowplayingbar.next_button.title", @"Next button"), SGL(@"settings.nowplayingbar.next_button.subtitle", @"After play on the full mini player"), SGRKeyBarNextButton);
    next.changed = ^(BOOL on) { SGRNowPlayingBarFollowTabBar(); };
    SGRWithLooks(next, SGRMiniatureBar, SGRMiniatureBarNext);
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
    // Spotify's own flag for the bar's save button, off unless shown (SGRBarAddFlag): a flip stores the override
    // either way, so a stored choice wins over the redesign's default.
    SGModRow *like = SGBlockSwitchRow(SGL(@"settings.nowplayingbar.hide_like.title", @"Like button"), nil,
        ^BOOL { return !SGRBarAddHidden(); },
        ^(BOOL on) { SGSetFlagOverride(SGRBarAddFlag, @(on)); });
    like.searchIdentifier = SGRBarAddFlag;
    SGModRow *device = SGShownRow(SGL(@"settings.nowplayingbar.hide_device_button.title", @"Device button"),
        SGL(@"settings.nowplayingbar.hide_device_button.subtitle", @"On the full mini player"), SGRHideBarConnect);
    device.defaultOn = YES;
    SGModRow *progress = SGShownRow(SGL(@"settings.liveactivity.progressbar.title", @"Progress bar"), nil, SGRHideBarProgress);
    SGSearchKeywords(progress, SGL(@"settings.nowplayingbar.hide_progress.title", @"Hide the progress bar"));
    progress.changed = ^(BOOL on) { SGRNowPlayingBarFollowTabBar(); };
    SGRWithLooks(progress, SGRMiniatureBar, SGRMiniatureBarProgress);
    NSMutableArray *rows = [NSMutableArray arrayWithObject:minimize];
    if (SGBelowiOS26()) {
        SGModRow *expand = SGSwitchRow(SGL(@"settings.nowplayingbar.expand.title", @"Expand on scroll up"),
            SGL(@"settings.nowplayingbar.expand.subtitle", @"Off: only at the top of the page or on a tap on a tab"), SGRKeyNavbarExpandOnScrollUp);
        expand.waitsOn = SGRKeyNavbarMinimize;
        [rows addObject:expand];
    }
    [rows addObjectsFromArray:@[
        inlineConnect,
        inlineArtist,
        artists,
        SGSwitchRow(SGL(@"settings.nowplayingbar.motion.title", @"Animate song changes"), nil, SGRKeyBarTrackDepth),
        next,
        compact,
        shape,
        moving,
        tint, color,
        device,
        progress,
        SGShownRow(SGL(@"settings.nowplayingbar.listening_banner.title", @"“Listening on” banner"), nil, SGHideListeningBanner),
        like,
    ]];
    return rows;
}
