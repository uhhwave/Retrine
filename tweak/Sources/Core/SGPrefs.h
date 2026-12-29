// The mod's own settings, in Spotify's NSUserDefaults. Every key is declared by the feature that
// owns it, in that feature's header, and starts with "spotifyglass.": Reset all settings on the Mod
// page sweeps by that prefix and knows no key by name. The accessors here are what the hooks and the
// pages share.
#import <Foundation/Foundation.h>

// Set by the reset, after the sweep: an unset switch then reads off rather than the way the build
// came, so a reset is stock Spotify, for every switch there is and every one added later.
#define SGKeyStock @"spotifyglass.stock"
// Shared with Diagnostics so screen dumps omit the user's server URL.
#define SGKeySponsorBlockServer @"spotifyglass.sponsorblock.serverURL"
#define SGKeySponsorBlockUserIDServer @"spotifyglass.sponsorblock.userIDServer"
#define SGKeySponsorBlockDrafts @"spotifyglass.sponsorblock.drafts"
#define SGKeyLyricsOpenAIBaseURL @"spotifyglass.lyrics.openai.baseURL"
#define SGKeyVitrineDJMemory @"spotifyglass.vitrineDJ.memory"
#define SGKeyVitrineDJQueues @"spotifyglass.vitrineDJ.queues"
#define SGKeyVitrineDJTasteFiles @"spotifyglass.vitrineDJ.tasteFiles"
#define SGKeyVitrineDJCredits @"spotifyglass.vitrineDJ.credits"
// Install-local authentication for the debug driver, never part of settings backups or reports.
#define SGKeyDriverToken @"spotifyglass.driver.token"
// Install-local rotation receipt, not branding: renaming it would rotate an existing token again.
#define SGKeyDriverTokenRotated @"vitrine.private.driver.token.rotated"
#define SGKeyDriverTokenLegacyRotation @"spotifyglass.driver.token.rotated"
// Device-local state stays out of backups and screen trees.
#define SGKeyLyricsOutputDelays @"spotifyglass.lyricsOutputDelays"
NSSet<NSString *> *SGPrivatePreferenceKeys(void);
BOOL SGPrivatePreferenceKey(NSString *key);

NSDictionary *SGKeptFor(NSString *key, NSString *identifier);
// Main-thread writes. Updating moves an entry to newest; nil removes it.
void SGKeepFor(NSString *key, NSString *identifier, NSDictionary *entry, NSUInteger limit);

BOOL SGFlag(NSString *key, BOOL fallback);
BOOL SGEnabled(NSString *key);   // an unset switch is on
BOOL SGHidden(NSString *key);    // an unset switch is off
void SGSetEnabled(NSString *key, BOOL on);

// A setting picked from a list, stored as the index into it; the choice rows of
// Settings/SGModPage.h write these.
NSInteger SGInt(NSString *key, NSInteger fallback);
void SGSetInt(NSString *key, NSInteger value);

// The accessors keep what they read until the defaults change. This drops it.
void SGPrefsChanged(void);
// Runs `changed` after every defaults write, on the thread that wrote. What the accessors kept is dropped before (not
// for SGPrefsWriteUnmemoized), once for all who ask here; an NSUserDefaultsDidChangeNotification observer of one's own
// would have to drop it again, as those are not called in a set order.
void SGObservePrefs(void (^changed)(void));
// Runs `write`, whose defaults writes go to keys the accessors never read (a counter, the last track), without
// dropping what they keep: the change notification such a write posts, on this thread before it returns, is
// passed over, as is any SGPrefsChanged() made inside. Nothing in `write` may change a key the accessors read.
void SGPrefsWriteUnmemoized(void (^write)(void));

// A yes or no that `ask` works out from several of the switches above ("is any of this page's on"), kept in `kept` until
// the defaults change: for a hook that runs on every cell or layout of the app. `kept` starts zeroed. Main thread only.
typedef struct {
    NSUInteger generation;
    BOOL yes;
} SGPrefsAnswer;
BOOL SGPrefsAnswered(SGPrefsAnswer *kept, BOOL (*ask)(void));

// Overrides of Spotify's remote-config flags, stored under SGFlagOverridePrefix + flag key;
// nil keeps Spotify's value. Shared/Flags reads them, the All flags page and flag rows write them.
extern NSString *const SGFlagOverridePrefix;
id SGFlagOverride(NSString *key);
void SGSetFlagOverride(NSString *key, id value);
void SGRegisterFlagRestartValue(NSString *key, id (^read)(void));

void SGRestartWillChange(NSString *setting, id (^value)(void));
NSUInteger SGRestartCount(void);
extern void (^SGRestartMayHaveChanged)(void);

// Moves a stored setting to another key, once: nothing happens unless `from` is set and `to` is not.
// A feature that leaves Redesigned/ for Shared/ loses the ".redesign." from its keys this way, so the
// switch someone already flipped is still the one they get.
void SGMigrateKey(NSString *from, NSString *to);

// Posted on main by SGRestartSpotify just before it exits, which skips UIApplicationWillTerminateNotification.
// Whatever a feature holds in memory that termination would save goes to disk synchronously in its observer.
extern NSNotificationName const SGWillRestartNotification;
// Posts SGWillRestartNotification on the calling thread.
// Declared so a harness can run it without the process exiting.
void SGRestartPrepareExit(void);
// Quits Spotify so the hooks read the switches afresh on the next launch; the writes reach cfprefsd first.
void SGRestartSpotify(void);
// Run a reset after observers save, so their pending writes cannot undo it.
void SGRestartSpotifyAfter(void (^last)(void));
// Set immediately when a restart is requested, until process exit. Safe to read on any thread.
BOOL SGRestartPending(void);

// Apple Music's red, 0xRRGGBB, offered under either look's accent color.
#define SGAppleMusicRed 0xFA2D48
// Spotify's own green, the token either look's accent replaces.
#define SGSpotifyGreen 0x1ED760
#define SGKeyAccent @"spotifyglass.accent"
#define SGRKeyAccent @"spotifyglass.redesign.accent"
#define SGRDefaultAccent 0x37F200
