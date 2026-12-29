// Player redesign: the current lyric above the progress bar or under the cover, while the lyrics are not open
// in the player (PlayerLyricLine.x). A tap on it opens them, as the footer's lyrics glyph does.
//
// The translation and pronunciation share the secondary row, when the room holds one.
// With synced lyrics the line replaces Spotify's preview regardless of translation settings.
//
// Threading: main thread only.
#import <UIKit/UIKit.h>
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Lyrics/KaraokeTiming.h"

typedef void (*SGRLyricsUnitMoved)(UIViewController *unit, BOOL floating);
void SGRPlayerWatchLyricsUnit(UIViewController *unit, BOOL floating, SGRLyricsUnitMoved moved);
void SGRPlayerClearLyricsUnit(UIView *view, UIViewController *unit);
UIViewController *SGRPlayerAttachedUnitIn(UIView *host, Class unitClass);

// The translation shown under `line`: its own, trimmed, while translations are shown; nil with them off, without
// one, or for one that only repeats the line (SGLyricsShownTranslation).
static inline NSString *SGRPlayerLineTranslation(SGKaraokeLine *line, BOOL translationsShown) {
    if (!translationsShown || !line) return nil;
    NSString *translation = [SGLyricsShownTranslation(line) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return translation.length ? translation : nil;
}

static inline NSString *SGRPlayerLineReading(SGKaraokeLine *line, SGKaraokeLine *prepared, BOOL shown) {
    if (!shown || !line) return nil;
    NSString *reading = [SGKaraokeLineText(line.pronunciation ?: prepared)
                         stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return SGLyricsShownTranslationFor(reading, SGKaraokeLineText(line));
}

static inline NSString *SGRPlayerLineSubtitle(NSString *translation, NSString *reading, CGFloat width, UIFont *font) {
    if (!translation.length) return reading;
    if (!SGLyricsShownTranslationFor(reading, translation)) return translation;
    NSString *both = [NSString stringWithFormat:@"%@ · %@", translation, reading];
    return ceil([both sizeWithAttributes:@{NSFontAttributeName:font}].width) <= width ? both : translation;
}

// Whether Spotify's own lyric preview under the cover is hidden, in a player taller than it is wide (`portrait`).
// With the line off (`lineOn`) always: the room under the cover stays empty, as the Music app keeps it, and the cover
// keeps its whole square there. With the line on, while it has synced lines of its own for the playing track
// (`syncedLines`): the line, with its translation, is placed as if the preview were not there. Else the preview shows
// as Spotify has it and the line stands down while it does: a track the line has nothing to show for keeps Spotify's
// lyrics.
static inline BOOL SGRPlayerHidesPreview(BOOL lineOn, BOOL portrait, BOOL syncedLines) {
    return portrait && (!lineOn || syncedLines);
}

// Prefer both lyric rows to the translation; the cover floor is reserved by the caller.
static inline NSInteger SGRPlayerCompactRows(CGFloat available, CGFloat row, CGFloat *translation) {
    if (2 * row + *translation > available) *translation = 0;
    return available >= 2 * row ? 2 : available >= row ? 1 : 0;
}

// Use the existing gap (normally 37 pt). Leave at least 8 pt above the centre of the rail
// even when an inline video reduces the stack spacing. Never move the controls to fit text.
static inline CGRect SGRPlayerLineAboveBar(CGRect content, CGFloat artistBottom, CGFloat bar, CGFloat height) {
    CGFloat available = bar - artistBottom - height;
    if (available < 10 || content.size.width < 80) return CGRectNull;
    CGFloat top = artistBottom + MIN(5, MAX(2, floor((available - 8) / 2)));
    CGRect slot = CGRectMake(content.origin.x, top, content.size.width, height);
    return CGRectContainsRect(content, slot) ? slot : CGRectNull;
}

// Geometry owned by the portrait cover layout; CGRectNull for unknown cover hierarchies.
CGRect SGRPlayerNormalCover(UIView *host, UIView *tilt, CGFloat maxSide);
void SGRPlayerReserveCover(UIView *tilt, CGFloat side, BOOL animated);
BOOL SGRPlayerReservingCover(void);
// A retained, empty floating strip applies to the player's pages, not just
// whichever page is crossing the middle of the pager during a skip.
void SGRPlayerEmptyStripIn(UIView *host);
// All native preview layers beside this page's tilt, including an empty or
// transparent preview that can start showing without another tilt layout.
NSArray<CALayer *> *SGRPlayerPreviewLayers(UIView *column, BOOL *showing);

// The previews to give back: none while the line takes their place (`takes`); else every one it hid (`hidden`, a
// weak table), whether or not it is still under the covers (one a list keeps for reuse included), and the table is
// emptied with them.
static inline NSArray<UIView *> *SGRPlayerPreviewsToGiveBack(NSHashTable<UIView *> *hidden, BOOL takes) {
    if (takes) return @[];
    NSArray<UIView *> *all = hidden.allObjects;
    [hidden removeAllObjects];
    return all;
}

// Off until switched on, read at launch, as the Music app keeps the room under its cover empty (SGRPlayerHidesPreview); the Player page's
// Controls section has its row (PlayerSettings.m).
#define SGRKeyPlayerLyricLine @"spotifyglass.redesign.player.lyricLine"
#define SGRKeyPlayerLyricLineProgress SGRKeyPlayerLyricLine @".progress"
#define SGRKeyPlayerLyricLineFullScreen @"spotifyglass.redesign.player.lyricLine.fullScreen"
#define SGRPlayerLyricLineDidChangeNotification @"SGRPlayerLyricLineDidChange"
BOOL SGRPlayerLyricLineOn(void);
BOOL SGRPlayerLyricLineFullScreenOn(void);
void SGRSetPlayerLyricLineFullScreen(BOOL on);
BOOL SGRPlayerLyricsSwitchedOff(void);
BOOL SGRPlayerLyricLineWanted(void);
// The two explicitly saved point sizes keep the under-cover layout. Compact is the default size.
BOOL SGRPlayerLineCompact(void);
void SGRSetPlayerLineCompact(void);
BOOL SGRPlayerLineSmall(void);
void SGRSetPlayerLineSmall(BOOL small);
// The line's place in `view`'s coordinates while it has room there (it then shows whatever synced
// line is sung, unless the lyrics are open); CGRectNull while it has none, is off or the player is not up.
CGRect SGRPlayerLyricLineIn(UIView *view);
// Main-thread hand-over with the field clip, including a late arrival between player layouts.
void SGRPlayerLyricClipChanged(void);
CGRect SGRPlayerVisibleClipLineIn(UIView *view);
void SGRPlayerMotionLineMoved(void);
