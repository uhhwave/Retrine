// The lock screen artwork's settings, Foundation only so the Mac harnesses read the same keys and choices.
#import <Foundation/Foundation.h>

// What the lock screen fills the screen with, stored as the index of SGLockArtwork. It took over from the
// Moving artwork switch, whose key is moved onto it once: on is Moving artwork, off is Off.
#define SGKeyLockScreenArtwork @"spotifyglass.lockscreen.artwork"
#define SGKeyLockScreenMotion @"spotifyglass.lockscreen.motion"
typedef NS_ENUM(NSInteger, SGLockArtwork) {
    SGLockArtworkOff = 0,
    SGLockArtworkMotion,   // the Canvas, else Apple Music's animated cover (LockScreenMotion.x)
    SGLockArtworkLyrics,   // a clip per line of lyrics (Shared/LockScreenLyrics/LyricsArtwork.x)
    SGLockArtworkEverySong,   // Moving artwork, else the cover over a moving blur of it (LockScreenMotion.x)
    // The lyrics over the moving artwork, else Lyrics: LockScreenMotion.x finds the clip, LyricsArtwork.x
    // draws the lines over it.
    SGLockArtworkMotionLyrics,
};
static inline BOOL SGLockArtworkShowsLyrics(SGLockArtwork artwork) {
    return artwork == SGLockArtworkLyrics || artwork == SGLockArtworkMotionLyrics;
}
// How the lyrics are drawn, stored as the index of SGLyricsClipStyle (Still unless changed).
#define SGKeyLockScreenLyricsStyle @"spotifyglass.lockscreen.lyricsStyle"
// Where the lyrics sit, stored as the index of SGLyricsClipLayout (Left unless changed).
#define SGKeyLockScreenLyricsLayout @"spotifyglass.lockscreen.lyricsLayout"
// Size of the lyrics in every layout, stored as SGLyricsClipTextSize (Medium by default).
#define SGKeyLockScreenLyricsSize @"spotifyglass.lockscreen.lyricsSize"
// Off until switched on: Over the artwork blurs and darkens the whole artwork, moving artwork included, and the
// lines float over it, instead of a shade beside them over the cover kept sharp (SGLyricsClipDimmedArtwork).
#define SGKeyLockScreenDimArtwork @"spotifyglass.lockscreen.dimArtwork"
// Off until switched on: the line's translation, where the lyrics have one (or automatic translation makes
// one), shows smaller under the line. Read on each tick, so a change applies at once.
#define SGKeyLockScreenTranslation @"spotifyglass.lockscreen.translation"
#define SGKeyLockScreenKeepWidgetCover @"spotifyglass.lockscreen.keepWidgetCover"
// Off until switched on: the lock screen widget's star switches the choice between a choice with lyrics and
// one without (LockScreenStar.x), and takes the place of Spotify's like and dislike buttons. StarBack is the
// choice the star left, to go back to.
#define SGKeyLockScreenStar @"spotifyglass.lockscreen.star"
#define SGKeyLockScreenStarBack @"spotifyglass.lockscreen.star.back"
