// What the Lock screen page's preview (SGLockScreenPreview.m) shows for the page's settings, and its local presets:
// which backdrop, what the widget's cover, line and button are, and the whole screen drawn through SGLyricsClip.m the
// way LyricsArtwork.x draws a line. Foundation and Core Graphics only, so harness/lyrics-clip checks it on the Mac.
// Pure: every function reads only its arguments. Any thread.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import "SGLockArtworkKeys.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"
#import "Shared/LyricsBackground/LyricsBackground.h"

// A snapshot of the page's settings as the lock screen reads them. `artwork` is the effective choice
// (SGLockScreenArtwork(): Off below iOS 26 and while a Lock Screen shader owns the artwork).
typedef struct {
    BOOL artworkAvailable;      // iOS 26 and up
    BOOL shaderOverride;        // a Lock Screen shader owns the artwork
    SGLockArtwork artwork;
    SGLyricsClipStyle style;
    SGLyricsClipLayout layout;
    SGLyricsClipTextSize textSize;
    BOOL dimArtwork, translation, keepWidgetCover, star, likeDislike;
    BOOL widgetLyrics;
    SGLockScreenLyricsLine line;
    SGLyricsBackgroundStyle background;
} SGLockScreenState;

// The words the preview's made-up song shows.
typedef struct {
    __unsafe_unretained NSString *previous, *line, *translation, *next;
    __unsafe_unretained NSString *title, *artist;
} SGLockScreenWords;

typedef NS_ENUM(NSInteger, SGLockBackdrop) {
    SGLockBackdropWallpaper,   // Off: a dark blur of the cover behind the clock and the widget
    SGLockBackdropMotion,      // Moving artwork or Every song: the cover standing in for the moving artwork
    SGLockBackdropLyrics,      // a line's clip, as LyricsArtwork.x draws it over the cover
};
SGLockBackdrop SGLockScreenBackdrop(SGLockScreenState state);

// The layout a line is drawn in (a designed style takes Left) and whether Over the artwork is dimmed whole, as
// LyricsArtwork.x works them out.
SGLyricsClipLayout SGLockScreenEffectiveLayout(SGLockScreenState state);
BOOL SGLockScreenEffectiveDim(SGLockScreenState state);

// The widget: the cover Spotify sends (YES) or the full-screen artwork's still in its place; the star in place of
// like and dislike while the star switches the artwork; the second line the line being sung, its translation or the
// artist.
BOOL SGLockScreenWidgetShowsCover(SGLockScreenState state);
typedef NS_ENUM(NSInteger, SGLockWidgetButtons) {
    SGLockWidgetButtonsNone,
    SGLockWidgetButtonsStar,
    SGLockWidgetButtonsLikeDislike,
};
SGLockWidgetButtons SGLockScreenWidgetButtons(SGLockScreenState state);
NSString *SGLockScreenWidgetSubtitle(SGLockScreenState state, SGLockScreenWords words);

// Local presets: settings this page stores, nothing fetched. The artwork's below iOS 26 would change nothing shown,
// so there the widget's own are offered.
typedef NS_ENUM(NSInteger, SGLockScreenPreset) {
    SGLockScreenPresetClassic,
    SGLockScreenPresetMoving,
    SGLockScreenPresetLyrics,
    SGLockScreenPresetPoster,
    SGLockScreenPresetVinyl,
    SGLockScreenPresetChat,
    SGLockScreenPresetTrackInfo,
    SGLockScreenPresetLyricsLine,
};
NSArray<NSNumber *> *SGLockScreenPresets(BOOL artworkAvailable);
// The keys a preset stores and their values: an NSNumber integer for a choice, a boolean for a switch.
NSDictionary<NSString *, NSNumber *> *SGLockScreenPresetValues(SGLockScreenPreset preset);
BOOL SGLockScreenPresetMatches(SGLockScreenPreset preset, SGLockScreenState state);

// Everything the drawn screen depends on, for a cache key.
NSString *SGLockScreenScreenIdentity(SGLockScreenState state, SGLockScreenWords words, CGSize pixels);
// The made-up song's cover, `pixels` square.
CGImageRef SGLockScreenSampleCoverCreate(size_t pixels) CF_RETURNS_RETAINED;
// The whole lock screen behind the clock and the widget, `pixels` in size: the wallpaper, or the 3:4 artwork at the
// screen's width a tenth of the way down, its top and bottom rows carried on to the screen's edges.
CGImageRef SGLockScreenScreenCreate(CGImageRef cover, SGLockScreenState state, SGLockScreenWords words, CGSize pixels) CF_RETURNS_RETAINED;
// Where the 3:4 artwork sits in a screen of `pixels`, from the top left.
CGRect SGLockScreenArtworkRect(CGSize pixels);
