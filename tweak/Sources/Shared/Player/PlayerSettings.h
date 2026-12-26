// Settings of the player that hold for either look.
#import <UIKit/UIKit.h>
#import "Core/SGPrefs.h"
#import "Core/SGUIMode.h"

UIViewController *SGLockScreenWidgetPage(void);
@class SGModRow, SGModSection;
SGModSection *SGDJSettingsSection(void);
#define SGKeyTrimSilence @"spotifyglass.trimSilence"
#define SGKeyTrimSilenceSaved @"spotifyglass.trimSilence.saved"
SGModRow *SGTrimSilenceRow(void);
SGModRow *SGTrimSavedRow(void);
SGModRow *SGEpisodeStepRow(void);
SGModSection *SGPlaybackRulesSection(SGModRow *blockedArtists, SGModRow *blockedSongs);

// YES hides Spotify's chip. With no override, only the redesigned player hides it.
#define SGKeyHideVideoSwitch @"spotifyglass.hide.videoSwitch"
#define SGKeyPictureInPicture @"spotifyglass.pictureInPicture"
#define SGVideoSwitchIdentifier @"nowplaying-npv-musicvideos-switch"
SGModRow *SGNativeVideoSwitchRow(void);
static inline BOOL SGVideoSwitchHiddenForLook(BOOL redesigned) { return SGFlag(SGKeyHideVideoSwitch, redesigned); }
static inline BOOL SGVideoSwitchHidden(void) { return SGVideoSwitchHiddenForLook(SGRedesignedUI()); }

// A tap on the player's cover opens Spotify's full screen cover unless this is on, under either look: each look's
// handleTap hook on CoverArtTiltView (PlayerGestures.x) returns before Spotify's, as it does while Gestures is on.
// Spotify's flag (cover_art_tilt_enabled) is left alone: with it off the cover has no CoverArtTiltView, which the
// redesign's cover rounding and the native look's hold to play faster hang on. Off until switched on.
#define SGKeyHideFullScreenCover @"spotifyglass.hide.fullScreenCover"
// Next and previous leave a paused song paused, as the Music app does (KeepPaused.x). Off until switched on.
#define SGKeyKeepPausedOnSkip @"spotifyglass.player.keepPausedOnSkip"
void SGSetKeepPausedOnSkip(BOOL on);
// Any thread; presentation updates are posted on main.
BOOL SGKeepPausedHolding(void);
FOUNDATION_EXPORT NSNotificationName const SGKeepPausedDidChangeNotification;
