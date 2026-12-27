#import "SGLockScreenLook.h"

// The lock screen's 3:4 artwork spans the screen's width a tenth of the way down (harness/lyrics-clip/main.m).
static const CGFloat kArtworkTopShare = 0.10;
// The wallpaper under Off: the cover blurred all the way and darkened, so the clock and the widget stand out.
static const CGFloat kWallpaperDarkness = 0.55;

SGLockBackdrop SGLockScreenBackdrop(SGLockScreenState state) {
    if (!state.artworkAvailable) return SGLockBackdropWallpaper;
    switch (state.artwork) {
        case SGLockArtworkMotion:
        case SGLockArtworkEverySong: return SGLockBackdropMotion;
        case SGLockArtworkLyrics:
        case SGLockArtworkMotionLyrics: return SGLockBackdropLyrics;
        default: return SGLockBackdropWallpaper;
    }
}

SGLyricsClipLayout SGLockScreenEffectiveLayout(SGLockScreenState state) {
    return SGLyricsClipHasDesign(state.style) ? SGLyricsClipLeft : state.layout;
}

BOOL SGLockScreenEffectiveDim(SGLockScreenState state) {
    return SGLockScreenEffectiveLayout(state) == SGLyricsClipOverArtwork && state.dimArtwork;
}

BOOL SGLockScreenWidgetShowsCover(SGLockScreenState state) {
    return SGLockScreenBackdrop(state) == SGLockBackdropWallpaper || state.keepWidgetCover;
}

SGLockWidgetButtons SGLockScreenWidgetButtons(SGLockScreenState state) {
    // LockScreenStar.x: the star needs artwork to switch, and while it shows Spotify's buttons are forced off.
    if (state.star && SGLockScreenBackdrop(state) != SGLockBackdropWallpaper) return SGLockWidgetButtonsStar;
    return state.likeDislike ? SGLockWidgetButtonsLikeDislike : SGLockWidgetButtonsNone;
}

NSString *SGLockScreenWidgetSubtitle(SGLockScreenState state, SGLockScreenWords words) {
    if (!state.widgetLyrics) return words.artist;
    // A line without a translation shows the original.
    if (state.line == SGLockScreenLyricsLineTranslation && words.translation.length) return words.translation;
    return words.line;
}

NSArray<NSNumber *> *SGLockScreenPresets(BOOL artworkAvailable) {
    if (!artworkAvailable) return @[@(SGLockScreenPresetTrackInfo), @(SGLockScreenPresetLyricsLine)];
    return @[@(SGLockScreenPresetClassic), @(SGLockScreenPresetMoving), @(SGLockScreenPresetLyrics),
             @(SGLockScreenPresetPoster), @(SGLockScreenPresetVinyl), @(SGLockScreenPresetChat)];
}

NSDictionary<NSString *, NSNumber *> *SGLockScreenPresetValues(SGLockScreenPreset preset) {
    switch (preset) {
        case SGLockScreenPresetClassic: return @{SGKeyLockScreenArtwork: @(SGLockArtworkOff)};
        case SGLockScreenPresetMoving: return @{SGKeyLockScreenArtwork: @(SGLockArtworkMotion)};
        case SGLockScreenPresetLyrics: return @{SGKeyLockScreenArtwork: @(SGLockArtworkLyrics), SGKeyLockScreenLyricsStyle: @(SGLyricsClipStill)};
        case SGLockScreenPresetPoster: return @{SGKeyLockScreenArtwork: @(SGLockArtworkLyrics), SGKeyLockScreenLyricsStyle: @(SGLyricsClipStylePoster)};
        case SGLockScreenPresetVinyl: return @{SGKeyLockScreenArtwork: @(SGLockArtworkLyrics), SGKeyLockScreenLyricsStyle: @(SGLyricsClipRecord)};
        case SGLockScreenPresetChat: return @{SGKeyLockScreenArtwork: @(SGLockArtworkLyrics), SGKeyLockScreenLyricsStyle: @(SGLyricsClipChat)};
        case SGLockScreenPresetTrackInfo: return @{SGKeyLockScreenLyrics: @NO};
        case SGLockScreenPresetLyricsLine: return @{SGKeyLockScreenLyrics: @YES, SGKeyLockScreenLyricsLine: @(SGLockScreenLyricsLineOriginal)};
    }
    return @{};
}

static NSInteger stateValue(SGLockScreenState state, NSString *key) {
    if ([key isEqualToString:SGKeyLockScreenArtwork]) return state.artwork;
    if ([key isEqualToString:SGKeyLockScreenLyricsStyle]) return state.style;
    if ([key isEqualToString:SGKeyLockScreenLyrics]) return state.widgetLyrics;
    if ([key isEqualToString:SGKeyLockScreenLyricsLine]) return state.line;
    [NSException raise:NSInvalidArgumentException format:@"lock screen preset key %@ has no state", key];
    return 0;
}

BOOL SGLockScreenPresetMatches(SGLockScreenPreset preset, SGLockScreenState state) {
    NSDictionary<NSString *, NSNumber *> *values = SGLockScreenPresetValues(preset);
    for (NSString *key in values)
        if (stateValue(state, key) != values[key].integerValue) return NO;
    return values.count > 0;
}

NSString *SGLockScreenScreenIdentity(SGLockScreenState state, SGLockScreenWords words, CGSize pixels) {
    return [NSString stringWithFormat:@"%d%d|%ld|%ld|%ld|%ld|%d%d|%@|%@|%@|%@|%@|%.0fx%.0f",
            state.artworkAvailable, state.shaderOverride, (long)state.artwork, (long)state.style, (long)state.layout,
            (long)state.textSize, state.dimArtwork, state.translation, SGLyricsBackgroundIdentity(state.background),
            words.previous, words.line, words.translation, words.next, pixels.width, pixels.height];
}

static CGContextRef newContext(CGSize pixels) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, (size_t)pixels.width, (size_t)pixels.height, 8, 0, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    return context;
}

CGImageRef SGLockScreenSampleCoverCreate(size_t pixels) {
    CGFloat side = pixels;
    CGContextRef context = newContext(CGSizeMake(side, side));
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    // A dusk over the bay, coral into plum, a lantern low in it and the water under it.
    CGFloat stops[] = {0.94, 0.54, 0.36, 1, 0.42, 0.17, 0.44, 1};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, stops, NULL, 2);
    CGContextDrawLinearGradient(context, gradient, CGPointMake(0, side), CGPointMake(side, 0), 0);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(context, 1, 0.86, 0.55, 0.9);
    CGContextFillEllipseInRect(context, CGRectMake(side * 0.38, side * 0.22, side * 0.24, side * 0.28));
    CGContextSetRGBFillColor(context, 0, 0, 0, 0.25);
    CGContextFillRect(context, CGRectMake(0, 0, side, side * 0.18));
    CGImageRef cover = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return cover;
}

CGRect SGLockScreenArtworkRect(CGSize pixels) {
    return CGRectMake(0, round(pixels.height * kArtworkTopShare), pixels.width, round(pixels.width * 4 / 3));
}

static void fill(CGContextRef context, CGImageRef image, CGRect rect) {
    CGFloat scale = MAX(rect.size.width / CGImageGetWidth(image), rect.size.height / CGImageGetHeight(image));
    CGSize drawn = CGSizeMake(CGImageGetWidth(image) * scale, CGImageGetHeight(image) * scale);
    CGContextSaveGState(context);
    CGContextClipToRect(context, rect);
    CGContextDrawImage(context, CGRectMake(CGRectGetMidX(rect) - drawn.width / 2, CGRectGetMidY(rect) - drawn.height / 2,
                                           drawn.width, drawn.height), image);
    CGContextRestoreGState(context);
}

// The line's clip as LyricsArtwork.x's newBackdrop and previewFor draw it over the cover, or the cover filling the
// 3:4 artwork in place of the moving artwork.
static CGImageRef newArtwork(CGImageRef cover, SGLockScreenState state, SGLockScreenWords words, CGSize size) CF_RETURNS_RETAINED {
    if (SGLockScreenBackdrop(state) == SGLockBackdropMotion) {
        CGContextRef context = newContext(size);
        fill(context, cover, CGRectMake(0, 0, size.width, size.height));
        CGImageRef image = CGBitmapContextCreateImage(context);
        CGContextRelease(context);
        return image;
    }
    SGLyricsClipLayout layout = SGLockScreenEffectiveLayout(state);
    CGImageRef backdrop = NULL;
    if (!SGLyricsClipHasDesign(state.style) && !SGLyricsClipIsScene(layout)) {
        if (layout == SGLyricsClipOverArtwork) backdrop = SGLockScreenEffectiveDim(state) ? SGLyricsClipDimmedArtwork(cover, size) : NULL;
        else backdrop = SGLyricsBackgroundCreate(cover, size, state.background);
    }
    CGImageRef frame = SGLyricsClipFrameWithFont(backdrop, cover, words.previous, words.line,
                                                 state.translation ? words.translation : nil, words.next, size, state.style,
                                                 layout, SGLyricsClipNormalizedTextSize(state.textSize), (SGLyricsClipFont){0});
    CGImageRelease(backdrop);
    return frame;
}

CGImageRef SGLockScreenScreenCreate(CGImageRef cover, SGLockScreenState state, SGLockScreenWords words, CGSize pixels) {
    if (SGLockScreenBackdrop(state) == SGLockBackdropWallpaper) {
        SGLyricsBackgroundStyle wallpaper = {SGLyricsBackgroundBlur, kWallpaperDarkness, SGLyricsBackgroundMaxBlur, 0};
        return SGLyricsBackgroundCreate(cover, pixels, wallpaper);
    }
    CGImageRef artwork = newArtwork(cover, state, words, SGLyricsClipSize(pixels.width));
    if (!artwork) return NULL;
    CGRect rect = SGLockScreenArtworkRect(pixels);
    CGFloat height = pixels.height;
    CGContextRef context = newContext(pixels);
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    // Core Graphics counts from the bottom.
    CGFloat bottom = height - CGRectGetMaxY(rect);
    size_t rows = CGImageGetHeight(artwork), columns = CGImageGetWidth(artwork);
    CGImageRef top = CGImageCreateWithImageInRect(artwork, CGRectMake(0, 0, columns, 1));
    CGImageRef foot = CGImageCreateWithImageInRect(artwork, CGRectMake(0, rows - 1, columns, 1));
    CGContextDrawImage(context, CGRectMake(0, height - CGRectGetMinY(rect), pixels.width, CGRectGetMinY(rect)), top);
    if (bottom > 0) CGContextDrawImage(context, CGRectMake(0, 0, pixels.width, bottom), foot);
    CGContextDrawImage(context, CGRectMake(0, bottom, rect.size.width, rect.size.height), artwork);
    CGImageRelease(top);
    CGImageRelease(foot);
    CGImageRelease(artwork);
    CGImageRef screen = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return screen;
}
