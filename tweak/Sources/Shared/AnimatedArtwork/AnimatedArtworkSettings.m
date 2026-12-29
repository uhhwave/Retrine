// What the lock screen fills the screen with, the lyrics' style and whether the downloads run in Low Data
// Mode. iOS 26 and up only.
#import "Core/SGCore.h"
#import "Core/SGOptionalWork.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "AnimatedArtwork.h"
#import "SGLyricsClipPicture.h"
#import "Shared/ArtworkManager/SGArtworkStudio.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"
#import "Shared/LyricsBackground/LyricsBackgroundSettings.h"
#import "Shared/Lyrics/Lyrics.h"

SGModRow *SGLoadAheadRow(void) {
    return SGSwitchRow(SGL(@"settings.load_ahead.title", @"Load ahead"),
                      SGL(@"settings.load_ahead.subtitle", @"Prepare the next track's artwork and lyrics. Turning this off does not affect the current track."),
                      SGKeyLoadAhead);
}

SGLockArtwork SGLockScreenArtwork(void) {
    if (@available(iOS 26.0, *)) {
        // The old switch's YES and NO read as Moving artwork and Off, the enum's first two.
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGMigrateKey(SGKeyLockScreenMotion, SGKeyLockScreenArtwork); });
#if SG_CLOVER
        if (SGShaderPortLockOverride()) return SGLockArtworkOff;
#endif
        return (SGLockArtwork)SGInt(SGKeyLockScreenArtwork, SGLockArtworkOff);
    }
    return SGLockArtworkOff;
}

// Read as each song and line comes, on a page whose other rows wait for a restart.
static NSArray<SGModRow *> *atOnce(NSArray<SGModRow *> *rows) {
    for (SGModRow *row in rows) row.appliesAtOnce = YES;
    return rows;
}

NSArray *SGLockScreenMotionRows(void) {
    if (@available(iOS 26.0, *)) {
        SGLockScreenArtwork();   // moves the old switch over before the row reads the new key
        NSString *title = SGL(@"settings.lockscreen.lyrics_style.title", @"Lyrics style");
        NSArray *choices = @[SGL(@"settings.lockscreen.lyrics_style.choice.still", @"Still"),
                             SGL(@"settings.lockscreen.lyrics_style.choice.animated", @"Animated"),
                             SGL(@"settings.lockscreen.lyrics_style.choice.poster", @"Poster"),
                             SGL(@"settings.lockscreen.lyrics_style.choice.record", @"Record"),
                             SGL(@"settings.lockscreen.lyrics_style.choice.chat", @"Chat")];
        SGModRow *style = SGPictureRow(title, choices,
            ^NSInteger { return SGInt(SGKeyLockScreenLyricsStyle, SGLyricsClipStill); },
            ^(NSInteger index) { SGSetInt(SGKeyLockScreenLyricsStyle, index); },
            ^UIImage *(NSInteger index, CGSize size) { return SGLyricsClipPicture(index, size); });
        style.searchIdentifier = SGKeyLockScreenLyricsStyle;
        style.subtitle = SGL(@"settings.lockscreen.lyrics_style.subtitle", @"How each line looks when moving artwork is unavailable.");
        style.slowPicture = YES;
        style.visible = ^BOOL { return SGLockArtworkShowsLyrics(SGLockScreenArtwork()); };
        SGModRow *layout = SGChoiceRow(SGL(@"settings.lockscreen.lyrics_layout.title", @"Layout"), SGL(@"settings.lockscreen.lyrics_layout.subtitle", @"Where the lyrics sit. Poster shows the line alone, larger."),
                                       SGKeyLockScreenLyricsLayout, @[SGL(@"settings.lockscreen.lyrics_layout.choice.left", @"Left"), SGL(@"settings.lockscreen.lyrics_layout.choice.centered", @"Centered"), SGL(@"settings.lockscreen.lyrics_layout.choice.poster", @"Poster"), SGL(@"settings.lockscreen.lyrics_layout.choice.messages", @"Messages"), SGL(@"settings.lockscreen.lyrics_layout.choice.vinyl", @"Vinyl"), SGL(@"settings.lockscreen.lyrics_layout.choice.over_artwork", @"Over the artwork")], 0);
        BOOL (^usesLayout)(void) = ^BOOL {
            return SGLockArtworkShowsLyrics(SGLockScreenArtwork()) && !SGLyricsClipHasDesign(SGInt(SGKeyLockScreenLyricsStyle, SGLyricsClipStill));
        };
        layout.visible = usesLayout;
        SGModRow *dim = SGOptionRow(SGL(@"settings.lockscreen.dim_artwork.title", @"Dim the whole artwork"), SGL(@"settings.lockscreen.dim_artwork.subtitle", @"Blurs and darkens the whole artwork, moving artwork included, and floats the lyrics over it instead of shading only around them."), SGKeyLockScreenDimArtwork);
        dim.visible = ^BOOL {
            return usesLayout() && SGInt(SGKeyLockScreenLyricsLayout, SGLyricsClipLeft) == SGLyricsClipOverArtwork;
        };
        SGModRow *size = SGChoiceRow(SGL(@"settings.lockscreen.lyrics_size.title", @"Lock Screen lyrics size"),
                                     SGL(@"settings.lockscreen.lyrics_size.subtitle", @"Size of the lyrics and translation on the lock screen."),
                                     SGKeyLockScreenLyricsSize, @[SGL(@"settings.lockscreen.lyrics_size.choice.small", @"Small"),
                                                                  SGL(@"settings.lockscreen.lyrics_size.choice.medium", @"Medium"),
                                                                  SGL(@"settings.lockscreen.lyrics_size.choice.large", @"Large")], SGLyricsClipTextMedium);
        size.visible = style.visible;
        SGModRow *translation = SGOptionRow(SGL(@"settings.lockscreen.translations.title", @"Translations"), SGL(@"settings.lockscreen.translations.subtitle", @"Under the line, when the lyrics have one or automatic translation makes one"), SGKeyLockScreenTranslation);
        translation.visible = style.visible;
        SGModRow *widgetCover = SGOptionRow(SGL(@"settings.lockscreen.keep_widget_cover.title", @"Keep original widget cover"),
            SGL(@"settings.lockscreen.keep_widget_cover.subtitle", @"Keeps the original album cover in the lock screen widget, Control Center, and Dynamic Island. It may flash briefly when full-screen artwork or lyrics change."), SGKeyLockScreenKeepWidgetCover);
        SGModRow *star = SGOptionRow(SGL(@"settings.lockscreen.star_toggle", @"Star button switches artwork and lyrics"),
            SGL(@"settings.lockscreen.star_toggle.note", @"In place of Spotify’s like and dislike buttons"), SGKeyLockScreenStar);
        SGSearchKeywords(star, SGL(@"settings.lockscreen.star_switch.title", @"Switch with the star"));
        star.visible = ^BOOL { return SGLockScreenArtwork() != SGLockArtworkOff; };
        widgetCover.visible = star.visible;
        star.willChange = ^{ SGLockScreenStarWillChange(); };
        SGModRow *artwork = SGPickRow(SGL(@"settings.lockscreen.artwork.title", @"Full-screen artwork"), SGL(@"settings.lockscreen.artwork.where", @"Behind the player on the lock screen"),
                        SGKeyLockScreenArtwork, @[SGL(@"common.off", @"Off"), SGL(@"settings.lockscreen.artwork.choice.moving", @"Moving artwork"), SGL(@"settings.lockscreen.artwork.choice.lyrics", @"Lyrics"), SGL(@"settings.lockscreen.artwork.choice.every_song", @"Every song"), SGL(@"settings.lockscreen.artwork.choice.moving_with_lyrics", @"Moving artwork with lyrics")],
                        SGLockArtworkOff);
        artwork.willChange = ^{
            SGLockScreenStarWillChange();
            SGKaraokeReaderWillChange();
        };
        artwork.choiceNotes = @[
            SGL(@"settings.lockscreen.artwork.note.off", @"Leaves Spotify's artwork unchanged."),
            SGL(@"settings.lockscreen.artwork.note.moving", @"Plays Spotify Canvas or an animated Apple Music cover. The cover stays still without a clip, in Low Power Mode or with Reduce Motion on."),
            SGL(@"settings.lockscreen.artwork.note.lyrics", @"Lyrics, a line at a time."),
            SGL(@"settings.lockscreen.artwork.note.every_song", @"Uses moving artwork when available; otherwise uses your selected background."),
            SGL(@"settings.lockscreen.artwork.subtitle", @"Puts the lyrics over the Canvas or animated cover."),
        ];
        NSMutableArray *rows = [@[
            artwork,
            style,
            layout,
            dim,
            size,
            translation,
            widgetCover,
            star,
        ] mutableCopy];
        NSArray<SGModRow *> *background = SGLyricsBackgroundRows(@"spotifyglass.lockscreen.background");
        background.firstObject.subtitle = SGL(@"settings.background.mode.subtitle", @"Used when moving artwork is unavailable.");
        for (SGModRow *row in background) {
            BOOL (^visible)(void) = row.visible;
            row.visible = ^BOOL {
                SGLockArtwork picked = SGLockScreenArtwork();
                return (picked == SGLockArtworkEverySong || usesLayout()) && (!visible || visible());
            };
        }
        [rows insertObjects:background atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(3, background.count)]];
        return atOnce(rows);
    }
    return @[SGLockScreenArtworkNeedsRow()];
}

#pragma mark - downloaded covers and artist photos

// Main queue. The size shown is measured off main when the row is built and again after each clear; a measurement
// or clear that began before the epoch last changed no longer owns the row.
static NSString *sg_cacheSize;
static BOOL sg_cacheMeasuring, sg_cacheClearing;
static NSUInteger sg_cacheEpoch;

static NSString *cacheDetail(void) {
    if (sg_cacheClearing) return SGL(@"settings.artwork_clear.clearing", @"Clearing…");
    if (sg_cacheSize) return sg_cacheSize;
    if (!sg_cacheMeasuring) {
        sg_cacheMeasuring = YES;
        NSUInteger epoch = sg_cacheEpoch;
        SGMotionCacheBytes(^(uint64_t bytes) {
            if (epoch != sg_cacheEpoch) return;
            sg_cacheMeasuring = NO;
            sg_cacheSize = [NSByteCountFormatter stringFromByteCount:(long long)bytes countStyle:NSByteCountFormatterCountStyleFile];
        });
    }
    return SGL(@"settings.artwork_clear.calculating", @"Calculating…");
}

static void clearCache(void) {
    if (sg_cacheClearing) return;
    sg_cacheClearing = YES;
    sg_cacheEpoch++;
    sg_cacheMeasuring = NO;
    sg_cacheSize = nil;
    SGMotionCacheClear(^(BOOL complete) {
        sg_cacheClearing = NO;
        sg_cacheEpoch++;
        if (!complete)
            SGPresentInformation(SGTopController(), SGL(@"settings.artwork_clear.title", @"Clear Downloaded Covers and Artist Photos"),
                                 SGL(@"settings.artwork_clear.failed", @"Some files couldn't be removed."));
    });
}

static void confirmClearCache(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.artwork_clear.alert.title", @"Clear Downloaded Covers and Artist Photos?")
                                                                  message:SGL(@"settings.artwork_clear.alert.message", @"Animated covers and artist photos are fetched again when needed. Your songs are not touched.")
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.artwork_clear.alert.action", @"Clear") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { clearCache(); }]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

SGModRow *SGArtworkCacheRow(void) {
    if (!sg_cacheClearing) {   // a page opened again measures again
        sg_cacheEpoch++;
        sg_cacheMeasuring = NO;
        sg_cacheSize = nil;
    }
    NSUInteger count = SGAlbumLogoRevisions(nil).count;
    NSString *logos = count ? [NSString stringWithFormat:SGL(@"studio.storage", @"Album logos (%lu) are kept. Manage them in Appearance → Cover & Logo Studio."), (unsigned long)count] : nil;
    return SGStatActionRow(SGL(@"settings.artwork_clear.title", @"Clear Downloaded Covers and Artist Photos"), logos, ^NSString *{ return cacheDetail(); }, ^{ confirmClearCache(); });
}

// Show the fallback and the OS requirement without making people open the alert.
SGModRow *SGLockScreenArtworkNeedsRow(void) {
    NSString *requirement = SGL(@"settings.lockscreen.needs_ios26.alert.title", @"Animated artwork requires iOS 26 or later");
    SGModRow *row = SGStatActionRow(SGL(@"settings.lockscreen.artwork.row.title", @"Full-screen artwork"), requirement, ^NSString *{
        return SGL(@"settings.lockscreen.needs_ios26.status", @"Still only");
    }, nil);
    return SGWithStyle(SGExplainRow(row, requirement, ^NSString *{
        return [NSString stringWithFormat:SGL(@"settings.lockscreen.needs_ios26.alert.message",
            @"On iOS %@, the Lock Screen shows a still cover even when Canvas plays in Spotify. "
            @"To show the current line instead of the artist, turn on Lock screen lyrics and restart Spotify."), UIDevice.currentDevice.systemVersion];
    }), SGActionStylePlain);
}
