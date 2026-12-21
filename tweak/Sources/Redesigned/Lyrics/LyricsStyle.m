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

static NSInteger speakerRGB(NSUInteger index, NSUInteger groupNumber) {
    static const NSInteger palette[] = {
        0xA8CCFF, 0xFFB8C7, 0xE4D8FF,
        0x9AE8D4, 0xFFD6B3, 0xD6E4FF,
        0xBFE8FF, 0xF6C8FF, 0xFFDDF2,
    };
    static const NSUInteger groups[] = {2, 5, 8};
    if (!index) return 0xFFFFFF;
    return groupNumber ? palette[groups[(groupNumber - 1) % (sizeof(groups) / sizeof(*groups))]]
                       : palette[(index - 1) % (sizeof(palette) / sizeof(*palette))];
}

NSInteger SGRLyricsVoiceRGB(SGRLyricsVoice voice) {
    NSNumber *saved = lyricsColors()[SGRLyricsVoiceKeys()[voice]];
    return saved ? saved.integerValue : speakerRGB(voice == SGRLyricsSecond, 0);
}

static UIColor *voiceColor(SGRLyricsVoice voice, NSUInteger index, NSUInteger groupNumber, SGRLyricsColorMode mode, BOOL contrast) {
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
        BOOL automatic = mode == SGRLyricsColorDefault || index > 1 || (index && groupNumber);
        NSInteger rgb = automatic ? speakerRGB(index, groupNumber) : SGRLyricsVoiceRGB(voice);
        if (rgb == 0xFFFFFF) return automatic ? nil : UIColor.whiteColor;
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

UIColor *SGRLyricsVoiceColor(SGRLyricsVoice voice, SGRLyricsColorMode mode, BOOL contrast) {
    return voiceColor(voice, voice == SGRLyricsSecond, 0, mode, contrast);
}

UIColor *SGRLyricsLineColor(SGKaraokeLine *line, BOOL backing, BOOL duet, SGRLyricsColorMode mode, BOOL contrast) {
    if (backing) return SGRLyricsVoiceColor(SGRLyricsBacking, mode, contrast);
    NSUInteger index = line.voice.length ? line.voiceIndex : (line.align == SGKaraokeAlignTrailing);
    SGRLyricsVoice role = index ? SGRLyricsSecond : duet ? SGRLyricsLead : SGRLyricsSolo;
    return voiceColor(role, index, line.groupNumber, mode, contrast);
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
