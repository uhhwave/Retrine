// Drawing choices, separate from the existing size/spacing/blur/glow/wave look.
#import "LyricsLook.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "Core/SGLocalize.h"

NSNotificationName const SGRLyricsStyleDidChangeNotification = @"spotifyglass.redesign.lyricsStyleDidChange";

static NSDictionary *lyricsColors(void) {
    NSDictionary *colors = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyLyricsColors];
    return SGRLyricsColorsValid(colors) ? colors : @{};
}

SGRLyricsColorMode SGRLyricsColorModeNow(void) {
    return [lyricsColors()[@"mode"] integerValue];
}

static void storeColors(NSDictionary *colors) {
    [NSUserDefaults.standardUserDefaults setObject:colors forKey:SGRKeyLyricsColors];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsStyleDidChangeNotification object:nil];
}

void SGRSetLyricsColorMode(SGRLyricsColorMode mode) {
    NSMutableDictionary *colors = [lyricsColors() mutableCopy];
    colors[@"mode"] = @(mode);
    storeColors(colors);
}

void SGRResetLyricsColors(void) {
    storeColors(@{@"mode": @(SGRLyricsColorModeNow())});
}

void SGRSetLyricsVoiceRGB(SGRLyricsVoice voice, NSInteger rgb) {
    NSMutableDictionary *colors = [lyricsColors() mutableCopy];
    colors[SGRLyricsVoiceKeys()[voice]] = @(rgb);
    storeColors(colors);
}

static UIColor *coverColor;

void SGRSetLyricsCoverColor(UIColor *color) {
    CGFloat saturation;
    if (![color getHue:NULL saturation:&saturation brightness:NULL alpha:NULL] || saturation < SGRCoverMinimumSaturation)
        color = nil;
    if (color == coverColor || [color isEqual:coverColor]) return;
    coverColor = color;
    if (SGRLyricsColorModeNow() == SGRLyricsColorCover)
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsStyleDidChangeNotification object:nil];
}

static UIColor *automaticColor(SGRLyricsVoice voice) {
    switch (voice) {
        case SGRLyricsSolo:
        case SGRLyricsLead:
        case SGRLyricsBacking: return nil;
        case SGRLyricsSecond: return SGRNonTokenRGB(168.0 / 255.0, 204.0 / 255.0, 1);
    }
}

NSInteger SGRLyricsVoiceRGB(SGRLyricsVoice voice) {
    NSNumber *saved = lyricsColors()[SGRLyricsVoiceKeys()[voice]];
    if (saved) return saved.integerValue;
    CGFloat r, g, b;
    [(automaticColor(voice) ?: UIColor.whiteColor) getRed:&r green:&g blue:&b alpha:NULL];
    return (lround(r * 255) << 16) | (lround(g * 255) << 8) | lround(b * 255);
}

UIColor *SGRLyricsVoiceColor(SGRLyricsVoice voice, SGRLyricsColorMode mode, BOOL contrast) {
    if (mode == SGRLyricsColorDefault) return automaticColor(voice);
    if (mode == SGRLyricsColorWhite) return UIColor.whiteColor;
    CGFloat r, g, b, minimum;
    if (mode == SGRLyricsColorCover) {
        if (![coverColor getRed:&r green:&g blue:&b alpha:NULL]) return UIColor.whiteColor;
        // Flow colors are dimmed for the backdrop. Restore full brightness before lifting low-luma hues.
        CGFloat peak = MAX(r, MAX(g, b));
        r /= peak;
        g /= peak;
        b /= peak;
        minimum = contrast ? 0.89 : 0.82;
    } else {
        NSInteger rgb = SGRLyricsVoiceRGB(voice);
        if (rgb == 0xFFFFFF) return UIColor.whiteColor;
        r = (rgb >> 16) / 255.;
        g = ((rgb >> 8) & 255) / 255.;
        b = (rgb & 255) / 255.;
        minimum = contrast ? 0.7 : 0.55;
    }
    // Lyrics sit on dark glass. Lift only dark picks toward white, without changing the stored swatch.
    CGFloat luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    CGFloat lift = luma < minimum ? (minimum - luma) / (1 - luma) : 0;
    return SGRNonTokenRGB(r + lift * (1 - r), g + lift * (1 - g), b + lift * (1 - b));
}

NSArray<NSString *> *SGRLyricsStyleIDs(void) {
    static NSArray<NSString *> *identifiers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ identifiers = @[@"apple_music", @"aurora", @"neon", @"shimmer", @"outline"]; });
    return identifiers;
}

SGRLyricsDrawingStyle SGRLyricsDrawingStyleForID(NSString *identifier) {
    NSUInteger index = identifier ? [SGRLyricsStyleIDs() indexOfObject:identifier] : NSNotFound;
    return index == NSNotFound ? SGRLyricsDrawingAppleMusic : (SGRLyricsDrawingStyle)index;
}

NSString *SGRLyricsStyleNow(void) {
    id saved = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyLyricsStyle];
    return SGRLyricsStyleIDs()[SGRLyricsDrawingStyleForID([saved isKindOfClass:NSString.class] ? saved : nil)];
}

NSString *SGRLyricsStyleName(NSString *identifier) {
    switch (SGRLyricsDrawingStyleForID(identifier)) {
        case SGRLyricsDrawingAurora: return SGL(@"settings.lyricsstyle.aurora", @"Aurora");
        case SGRLyricsDrawingNeon: return SGL(@"settings.lyricsstyle.neon", @"Neon");
        case SGRLyricsDrawingShimmer: return SGL(@"settings.lyricsstyle.shimmer", @"Shimmer");
        case SGRLyricsDrawingOutline: return SGL(@"settings.lyricsstyle.outline", @"Outline");
        default: return SGL(@"settings.lyricslook.choice.apple_music", @"Apple Music");
    }
}

void SGRSetLyricsStyle(NSString *identifier) {
    NSString *chosen = SGRLyricsStyleIDs()[SGRLyricsDrawingStyleForID(identifier)];
    void (^store)(void) = ^{
        if ([chosen isEqualToString:SGRLyricsStyleNow()]) return;
        if ([chosen isEqualToString:SGRLyricsStyleIDs().firstObject])
            [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyLyricsStyle];
        else
            [NSUserDefaults.standardUserDefaults setObject:chosen forKey:SGRKeyLyricsStyle];
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsStyleDidChangeNotification object:nil];
    };
    if (NSThread.isMainThread) store();
    else dispatch_async(dispatch_get_main_queue(), store);
}

UIMenu *SGRLyricsStyleMenu(NSString *title) {
    NSMutableArray<UIMenuElement *> *choices = [NSMutableArray array];
    NSString *current = SGRLyricsStyleNow();
    for (NSString *identifier in SGRLyricsStyleIDs()) {
        UIAction *action = [UIAction actionWithTitle:SGRLyricsStyleName(identifier) image:nil identifier:nil
            handler:^(UIAction *sender) { SGRSetLyricsStyle(identifier); }];
        action.state = [identifier isEqualToString:current] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [choices addObject:action];
    }
    return [UIMenu menuWithTitle:title image:[UIImage systemImageNamed:@"textformat"] identifier:@"lyricsStyle" options:0 children:choices];
}
