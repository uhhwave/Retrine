// The Lock screen page's preview (Shared/AnimatedArtwork/SGLockScreenLook.m): its local presets, what the widget
// shows for the settings, and the screen behind the clock drawn through the same SGLyricsClip.m as the lock screen's
// clips, the line's 3:4 artwork placed a tenth of the way down at the screen's width. Saves lockscreen-*.png in `out`.
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Shared/AnimatedArtwork/SGLockScreenLook.h"

static int failures;

static void check(BOOL ok, NSString *what) {
    printf("  %s %s\n", ok ? "ok  " : "FAIL", what.UTF8String);
    if (!ok) failures++;
}

static NSData *rgba(CGImageRef image) {
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    NSMutableData *data = [NSMutableData dataWithLength:width * height * 4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(data.mutableBytes, width, height, 8, width * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return data;
}

// The largest difference of any channel between two images of one size, 256 for another size.
static int largestDifference(CGImageRef a, CGImageRef b) {
    if (!a || !b || CGImageGetWidth(a) != CGImageGetWidth(b) || CGImageGetHeight(a) != CGImageGetHeight(b)) return 256;
    NSData *x = rgba(a), *y = rgba(b);
    const uint8_t *p = x.bytes, *q = y.bytes;
    int most = 0;
    for (NSUInteger i = 0; i < x.length; i++) most = MAX(most, abs(p[i] - q[i]));
    return most;
}

static void save(CGImageRef image, NSURL *out, NSString *name) {
    NSURL *url = [out URLByAppendingPathComponent:name];
    CGImageDestinationRef destination = CGImageDestinationCreateWithURL((__bridge CFURLRef)url, (__bridge CFStringRef)UTTypePNG.identifier, 1, NULL);
    CGImageDestinationAddImage(destination, image, NULL);
    CGImageDestinationFinalize(destination);
    CFRelease(destination);
}

static NSString *presetList(NSArray<NSNumber *> *presets, SGLockScreenState state) {
    NSMutableArray *matched = [NSMutableArray array];
    for (NSNumber *preset in presets)
        if (SGLockScreenPresetMatches(preset.integerValue, state)) [matched addObject:preset];
    return [matched componentsJoinedByString:@","];
}

static SGLockScreenState baseState(void) {
    SGLockScreenState state = {0};
    state.artworkAvailable = YES;
    state.artwork = SGLockArtworkOff;
    state.style = SGLyricsClipStill;
    state.layout = SGLyricsClipLeft;
    state.textSize = SGLyricsClipTextMedium;
    state.background = (SGLyricsBackgroundStyle){SGLyricsBackgroundBlur, 0.45, 60, 0x18181B};
    return state;
}

static void presets(void) {
    printf("lock screen presets\n");
    check([SGLockScreenPresets(YES) isEqual:@[@0, @1, @2, @3, @4, @5]], @"iOS 26 offers Classic, Moving, Lyrics, Poster, Vinyl and Chat");
    check([SGLockScreenPresets(NO) isEqual:@[@6, @7]], @"below iOS 26 only the widget's Track info and Lyrics line");
    check([SGLockScreenPresetValues(SGLockScreenPresetClassic) isEqual:@{@"spotifyglass.lockscreen.artwork": @0}], @"Classic turns the full-screen artwork off");
    check([SGLockScreenPresetValues(SGLockScreenPresetMoving) isEqual:@{@"spotifyglass.lockscreen.artwork": @1}], @"Moving picks Moving artwork");
    check([SGLockScreenPresetValues(SGLockScreenPresetVinyl) isEqual:@{@"spotifyglass.lockscreen.artwork": @2, @"spotifyglass.lockscreen.lyricsStyle": @3}],
          @"Vinyl picks Lyrics in the Record style");
    check([SGLockScreenPresetValues(SGLockScreenPresetChat) isEqual:@{@"spotifyglass.lockscreen.artwork": @2, @"spotifyglass.lockscreen.lyricsStyle": @4}],
          @"Chat picks Lyrics in the Chat style");
    NSDictionary *line = SGLockScreenPresetValues(SGLockScreenPresetLyricsLine);
    check([line isEqual:@{@"spotifyglass.lockScreenLyrics": @YES, @"spotifyglass.lockScreenLyrics.line": @0}]
          && CFGetTypeID((__bridge CFTypeRef)line[@"spotifyglass.lockScreenLyrics"]) == CFBooleanGetTypeID(),
          @"Lyrics line switches the widget's lyrics on (a boolean) with the original line");

    NSArray *all = SGLockScreenPresets(YES), *widget = SGLockScreenPresets(NO);
    SGLockScreenState state = baseState();
    check([presetList(all, state) isEqual:@"0"], @"artwork off matches Classic alone");
    state.artwork = SGLockArtworkLyrics;
    check([presetList(all, state) isEqual:@"2"], @"Lyrics, Still matches Lyrics alone");
    state.style = SGLyricsClipRecord;
    check([presetList(all, state) isEqual:@"4"], @"Lyrics, Record matches Vinyl alone");
    state.style = SGLyricsClipAnimated;
    check([presetList(all, state) isEqual:@""], @"Lyrics, Animated matches none");
    state.artwork = SGLockArtworkMotionLyrics;
    state.style = SGLyricsClipStill;
    check([presetList(all, state) isEqual:@""], @"Moving artwork with lyrics matches none");
    state = baseState();
    check([presetList(widget, state) isEqual:@"6"], @"the widget's lyrics off match Track info");
    state.widgetLyrics = YES;
    check([presetList(widget, state) isEqual:@"7"], @"on with the original line match Lyrics line");
    state.line = SGLockScreenLyricsLineTranslation;
    check([presetList(widget, state) isEqual:@""], @"on with the translation match none");
}

static void widget(void) {
    printf("lock screen widget\n");
    SGLockScreenState state = baseState();
    SGLockScreenWords words = {@"before", @"the line", @"la línea", @"after", @"Title", @"Artist"};
    check(SGLockScreenBackdrop(state) == SGLockBackdropWallpaper, @"Off shows the wallpaper");
    state.artwork = SGLockArtworkMotion;
    check(SGLockScreenBackdrop(state) == SGLockBackdropMotion, @"Moving artwork shows the moving artwork's stand-in");
    state.artwork = SGLockArtworkEverySong;
    check(SGLockScreenBackdrop(state) == SGLockBackdropMotion, @"so does Every song");
    state.artwork = SGLockArtworkMotionLyrics;
    check(SGLockScreenBackdrop(state) == SGLockBackdropLyrics, @"Moving artwork with lyrics shows the line's clip");
    state.artwork = SGLockArtworkLyrics;
    check(SGLockScreenBackdrop(state) == SGLockBackdropLyrics, @"so does Lyrics");
    state.artworkAvailable = NO;
    check(SGLockScreenBackdrop(state) == SGLockBackdropWallpaper && SGLockScreenWidgetShowsCover(state),
          @"below iOS 26 the wallpaper and the cover whatever is stored");
    state.artworkAvailable = YES;

    check(!SGLockScreenWidgetShowsCover(state), @"with artwork the widget shows its still");
    state.keepWidgetCover = YES;
    check(SGLockScreenWidgetShowsCover(state), @"Keep original widget cover keeps the cover");

    state.style = SGLyricsClipStylePoster;
    state.layout = SGLyricsClipOverArtwork;
    state.dimArtwork = YES;
    check(SGLockScreenEffectiveLayout(state) == SGLyricsClipLeft && !SGLockScreenEffectiveDim(state),
          @"a designed style takes Left and is never dimmed");
    state.style = SGLyricsClipStill;
    check(SGLockScreenEffectiveLayout(state) == SGLyricsClipOverArtwork && SGLockScreenEffectiveDim(state),
          @"Still keeps Over the artwork, dimmed whole");

    state.star = YES;
    state.likeDislike = YES;
    check(SGLockScreenWidgetButtons(state) == SGLockWidgetButtonsStar, @"the star takes like and dislike's place");
    state.artwork = SGLockArtworkOff;
    check(SGLockScreenWidgetButtons(state) == SGLockWidgetButtonsLikeDislike, @"with artwork off the star has nothing to switch");
    state.likeDislike = NO;
    check(SGLockScreenWidgetButtons(state) == SGLockWidgetButtonsNone, @"neither");

    check([SGLockScreenWidgetSubtitle(state, words) isEqual:@"Artist"], @"the artist without the widget's lyrics");
    state.widgetLyrics = YES;
    check([SGLockScreenWidgetSubtitle(state, words) isEqual:@"the line"], @"the line with them");
    state.line = SGLockScreenLyricsLineTranslation;
    check([SGLockScreenWidgetSubtitle(state, words) isEqual:@"la línea"], @"its translation when asked for");
    words.translation = nil;
    check([SGLockScreenWidgetSubtitle(state, words) isEqual:@"the line"], @"a line without a translation shows the original");
}

static CGImageRef screen(CGImageRef cover, SGLockScreenState state, SGLockScreenWords words, CGSize pixels) CF_RETURNS_RETAINED {
    return SGLockScreenScreenCreate(cover, state, words, pixels);
}

static CGImageRef band(CGImageRef image, CGSize pixels) CF_RETURNS_RETAINED {
    return CGImageCreateWithImageInRect(image, SGLockScreenArtworkRect(pixels));
}

static void screens(NSURL *out) {
    printf("lock screen preview screens\n");
    // 384 wide: the clip's own width, so the artwork lands one pixel for one.
    CGSize pixels = CGSizeMake(384, 832), clip = SGLyricsClipSize(384);
    CGRect rect = SGLockScreenArtworkRect(pixels);
    check(CGRectEqualToRect(rect, CGRectMake(0, 83, 384, 512)) && CGSizeEqualToSize(clip, CGSizeMake(384, 512)),
          @"the artwork spans the width a tenth of the way down");
    CGImageRef cover = SGLockScreenSampleCoverCreate(640);
    SGLockScreenWords words = {@"Streetlights hum a quiet tune", @"The city sings at night", @"La ciudad canta de noche", @"and we sing along", @"Paper Lanterns", @"The Quiet Harbor"};
    SGLockScreenState state = baseState();

    CGImageRef off = screen(cover, state, words, pixels);
    check(off && CGImageGetWidth(off) == 384 && CGImageGetHeight(off) == 832, @"Off draws the whole screen");
    state.style = SGLyricsClipChat;
    CGImageRef offChat = screen(cover, state, words, pixels);
    check(largestDifference(off, offChat) == 0, @"the wallpaper ignores the lyrics' settings");
    save(off, out, @"lockscreen-off.png");

    state = baseState();
    state.artwork = SGLockArtworkLyrics;
    CGImageRef lyrics = screen(cover, state, words, pixels);
    CGImageRef backdrop = SGLyricsBackgroundCreate(cover, clip, state.background);
    CGImageRef expected = SGLyricsClipFrameWithFont(backdrop, cover, words.previous, words.line, nil, words.next, clip,
                                                    SGLyricsClipStill, SGLyricsClipLeft, SGLyricsClipTextMedium, (SGLyricsClipFont){0});
    CGImageRef lyricsBand = band(lyrics, pixels);
    int difference = largestDifference(lyricsBand, expected);
    check(difference <= 2, [NSString stringWithFormat:@"Lyrics shows the lock screen's own frame (%d of 255 off)", difference]);
    CGImageRef topRow = CGImageCreateWithImageInRect(lyrics, CGRectMake(0, 0, 384, 1));
    CGImageRef firstRow = CGImageCreateWithImageInRect(lyrics, CGRectMake(0, 83, 384, 1));
    CGImageRef footRow = CGImageCreateWithImageInRect(lyrics, CGRectMake(0, 831, 384, 1));
    CGImageRef lastRow = CGImageCreateWithImageInRect(lyrics, CGRectMake(0, 594, 384, 1));
    check(largestDifference(topRow, firstRow) <= 2 && largestDifference(footRow, lastRow) <= 2,
          @"the artwork's top and bottom rows carry on to the screen's edges");
    save(lyrics, out, @"lockscreen-lyrics.png");

    state.translation = YES;
    CGImageRef translated = screen(cover, state, words, pixels);
    CGImageRef translatedExpected = SGLyricsClipFrameWithFont(backdrop, cover, words.previous, words.line, words.translation, words.next, clip,
                                                              SGLyricsClipStill, SGLyricsClipLeft, SGLyricsClipTextMedium, (SGLyricsClipFont){0});
    CGImageRef translatedBand = band(translated, pixels);
    check(largestDifference(translatedBand, translatedExpected) <= 2 && largestDifference(translatedBand, lyricsBand) > 2,
          @"Translations adds the translation under the line");
    state.translation = NO;

    state.textSize = SGLyricsClipTextLarge;
    CGImageRef large = screen(cover, state, words, pixels);
    check(largestDifference(large, lyrics) > 2, @"the lyrics size changes the line");
    state.textSize = SGLyricsClipTextMedium;

    state.background.mode = SGLyricsBackgroundSolid;
    CGImageRef solid = screen(cover, state, words, pixels);
    check(largestDifference(solid, lyrics) > 2, @"the selected background is behind the line");

    state.style = SGLyricsClipChat;
    CGImageRef chatSolid = screen(cover, state, words, pixels);
    state.background.mode = SGLyricsBackgroundBlur;
    CGImageRef chat = screen(cover, state, words, pixels);
    CGImageRef chatExpected = SGLyricsClipFrameWithFont(NULL, cover, words.previous, words.line, nil, words.next, clip,
                                                        SGLyricsClipChat, SGLyricsClipLeft, SGLyricsClipTextMedium, (SGLyricsClipFont){0});
    CGImageRef chatBand = band(chat, pixels);
    check(largestDifference(chatBand, chatExpected) <= 2 && largestDifference(chat, lyrics) > 2,
          @"Chat draws its own picture");
    check(largestDifference(chat, chatSolid) == 0, @"a designed style ignores the background");
    save(chat, out, @"lockscreen-chat.png");

    state.style = SGLyricsClipStill;
    state.layout = SGLyricsClipOverArtwork;
    CGImageRef sharp = screen(cover, state, words, pixels);
    state.dimArtwork = YES;
    CGImageRef dimmed = screen(cover, state, words, pixels);
    CGImageRef dimBackdrop = SGLyricsClipDimmedArtwork(cover, clip);
    CGImageRef dimExpected = SGLyricsClipFrameWithFont(dimBackdrop, cover, words.previous, words.line, nil, words.next, clip,
                                                       SGLyricsClipStill, SGLyricsClipOverArtwork, SGLyricsClipTextMedium, (SGLyricsClipFont){0});
    CGImageRef dimBand = band(dimmed, pixels);
    check(largestDifference(dimBand, dimExpected) <= 2 && largestDifference(dimmed, sharp) > 2,
          @"Dim the whole artwork dims Over the artwork");
    save(dimmed, out, @"lockscreen-over-dimmed.png");

    state = baseState();
    state.artwork = SGLockArtworkMotion;
    CGImageRef motion = screen(cover, state, words, pixels);
    state.style = SGLyricsClipChat;
    CGImageRef motionChat = screen(cover, state, words, pixels);
    check(largestDifference(motion, off) > 2 && largestDifference(motion, lyrics) > 2 && largestDifference(motion, motionChat) == 0,
          @"Moving artwork shows the cover in its place, whatever the lyrics' style");
    save(motion, out, @"lockscreen-moving.png");

    SGLockScreenState one = baseState(), other = baseState();
    other.star = other.keepWidgetCover = other.widgetLyrics = YES;
    check([SGLockScreenScreenIdentity(one, words, pixels) isEqual:SGLockScreenScreenIdentity(other, words, pixels)],
          @"the widget's settings leave the screen's cache key alone");
    other.style = SGLyricsClipRecord;
    BOOL style = ![SGLockScreenScreenIdentity(one, words, pixels) isEqual:SGLockScreenScreenIdentity(other, words, pixels)];
    other = baseState();
    other.background.darkness = 0.6;
    BOOL background = ![SGLockScreenScreenIdentity(one, words, pixels) isEqual:SGLockScreenScreenIdentity(other, words, pixels)];
    check(style && background && ![SGLockScreenScreenIdentity(one, words, pixels) isEqual:SGLockScreenScreenIdentity(one, words, CGSizeMake(390, 845))],
          @"the style, the background and the size each change it");

    CGImageRef drawn[] = {off, offChat, lyrics, lyricsBand, translated, translatedBand, large, solid, chatSolid, chat, chatBand,
                          sharp, dimmed, dimBand, motion, motionChat, topRow, firstRow, footRow, lastRow, backdrop, expected,
                          translatedExpected, chatExpected, dimBackdrop, dimExpected, cover};
    for (size_t i = 0; i < sizeof drawn / sizeof *drawn; i++) CGImageRelease(drawn[i]);
}

int lockScreenMain(NSURL *out) {
    presets();
    widget();
    screens(out);
    return failures;
}
