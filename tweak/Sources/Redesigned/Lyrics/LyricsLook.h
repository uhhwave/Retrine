// How the redesign's lyrics are set, from the Lyrics page: the size of the words, the room between two
// lines, how strongly the lines away from the one sung blur, and how strongly a held word glows and its
// letters wave. A preset sets all five, the sheet of sliders each one; they apply at once to every lyrics
// view there is, the Lyrics page's own preview among them (LyricsLookSettings.m).
#import <UIKit/UIKit.h>
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"

typedef NS_ENUM(NSInteger, SGRLyricsMotion) {
    SGRLyricsMotionDefault,
    SGRLyricsMotionNatural,
    SGRLyricsMotionExpressive,
};

typedef NS_ENUM(NSInteger, SGRLyricsAnchor) {
    SGRLyricsAnchorDefault, SGRLyricsAnchorTop, SGRLyricsAnchorUpperMiddle, SGRLyricsAnchorCenter,
};

typedef NS_ENUM(NSInteger, SGRLyricsContext) {
    SGRLyricsContextFull, SGRLyricsContextCompact, SGRLyricsContextBalanced,
};

// Size and spacing in points; blur, glow and wave as shares of the original. Motion is independent of the five sliders.
typedef struct {
    CGFloat size, spacing, blur, glow, wave;
    SGRLyricsMotion motion;
    SGRLyricsAnchor anchor;
    SGRLyricsContext context;
} SGRLyricsLook;

// One dictionary; unset is the first preset with default motion.
#define SGRKeyLyricsLook @"spotifyglass.redesign.lyricsLook"

// Posted on the main queue when the look changes; the object is whoever changed it, nil for none named.
extern NSNotificationName const SGRLyricsLookDidChangeNotification;

// Independent of the five look sliders. Missing or unknown IDs use the original drawing.
#define SGRKeyLyricsStyle @"spotifyglass.redesign.lyricsStyle"
#define SGRKeyLyricsColors @"spotifyglass.redesign.lyricsColors"
#define SGRKeyLyricsTapHighlight @"spotifyglass.redesign.lyrics.tapHighlight"
typedef NS_ENUM(NSInteger, SGRLyricsColorMode) {
    SGRLyricsColorDefault, SGRLyricsColorWhite, SGRLyricsColorCustom, SGRLyricsColorCover,
};
typedef NS_ENUM(NSInteger, SGRLyricsVoice) {
    SGRLyricsSolo, SGRLyricsLead, SGRLyricsSecond, SGRLyricsBacking,
};
static inline NSArray<NSString *> *SGRLyricsVoiceKeys(void) {
    return @[@"solo", @"lead", @"second", @"backing"];
}
static inline BOOL SGRLyricsColorsValid(NSDictionary *colors) {
    if (![colors isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in colors) {
        id value = colors[key];
        if ((![key isEqual:@"mode"] && ![SGRLyricsVoiceKeys() containsObject:key]) ||
            ![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
        double n = [value doubleValue];
        if (!(n >= 0 && n <= ([key isEqual:@"mode"] ? SGRLyricsColorCover : 0xFFFFFF) && n == floor(n))) return NO;
    }
    return YES;
}
SGRLyricsColorMode SGRLyricsColorModeNow(void);
void SGRSetLyricsColorMode(SGRLyricsColorMode mode);
void SGRSetLyricsCoverColor(UIColor *color);
NSInteger SGRLyricsVoiceRGB(SGRLyricsVoice voice);
void SGRSetLyricsVoiceRGB(SGRLyricsVoice voice, NSInteger rgb);
void SGRResetLyricsColors(void);
UIColor *SGRLyricsVoiceColor(SGRLyricsVoice voice, SGRLyricsColorMode mode, BOOL contrast);
UIColor *SGRLyricsLineColor(SGKaraokeLine *line, BOOL backing, BOOL duet, SGRLyricsColorMode mode, BOOL contrast);
#define SGRKeyLyricsRhymes @"spotifyglass.redesign.lyrics.rhymes"
typedef NS_ENUM(NSUInteger, SGRLyricsDrawingStyle) {
    SGRLyricsDrawingAppleMusic,
    SGRLyricsDrawingAurora,
    SGRLyricsDrawingNeon,
    SGRLyricsDrawingShimmer,
    SGRLyricsDrawingOutline,
};
extern NSNotificationName const SGRLyricsStyleDidChangeNotification;
NSArray<NSString *> *SGRLyricsStyleIDs(void);
NSString *SGRLyricsStyleNow(void);
SGRLyricsDrawingStyle SGRLyricsDrawingStyleForID(NSString *identifier);
NSString *SGRLyricsStyleName(NSString *identifier);
void SGRSetLyricsStyle(NSString *identifier);
UIMenu *SGRLyricsStyleMenu(NSString *title);
UIViewController *SGRLyricsStylesSettingsPage(void);

SGRLyricsLook SGRLyricsLookNow(void);
void SGRSetLyricsLook(SGRLyricsLook look, id changer);

// The words' size in the lyrics in the player (PlayerLyrics.x) and the
// landscape screen and full-screen lyrics (PlayerLandscape.x, KaraokePage.x), the look's size. Each place's choice is
// stored as the index into SGRLyricsSizeNames under its own key; unset, the first, is the place's size as it is. A
// change posts SGRLyricsLookDidChangeNotification.
typedef NS_ENUM(NSInteger, SGRLyricsPlace) {
    SGRLyricsPlaceNone = 0,     // a view with no place of its own (the Lyrics page's previews): the look's size
    SGRLyricsPlacePlayer,
    SGRLyricsPlaceFullScreen,
};
#define SGRKeyLyricsSizePlayer @"spotifyglass.redesign.lyricsSize.player"
#define SGRKeyLyricsSizeFullScreen @"spotifyglass.redesign.lyricsSize.fullScreen"
// The share of the place's own size the words are set at: exactly 1 until a size is chosen for it.
CGFloat SGRLyricsSizeShare(SGRLyricsPlace place);
NSInteger SGRLyricsSizeChoice(SGRLyricsPlace place);
void SGRSetLyricsSizeChoice(SGRLyricsPlace place, NSInteger choice);
// The choices by index, the place's own size first.
NSArray<NSString *> *SGRLyricsSizeNames(void);
NSString *SGRLyricsPoints(CGFloat points);

// The presets, by name, Apple Music's first.
NSArray<NSString *> *SGRLyricsLookPresetNames(void);
SGRLyricsLook SGRLyricsLookPreset(NSUInteger index);
// The preset the look is, or -1 for a look of the sliders' own.
NSInteger SGRLyricsLookPresetIndex(SGRLyricsLook look);

// A few lines of the preview's own, words timed, one held long enough to glow and wave, and how long
// they take to come round again.
NSArray<SGKaraokeLine *> *SGRLyricsSampleLines(void);
NSInteger SGRLyricsSampleLength(void);
// The same timing in Korean, each line with a pronunciation and a translation, for the Text sizes page's preview.
NSArray<SGKaraokeLine *> *SGRLyricsSampleLinesWithExtras(void);

// LyricsLookSettings.m: the Lyrics page in the redesign, leading with the preview, the presets under it
// and their sliders in a sheet, then `sections`.
@class SGModSection;
UIViewController *SGRLyricsSettingsPage(NSString *title, NSString *intro, NSArray<SGModSection *> *sections);
