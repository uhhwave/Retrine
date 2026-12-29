// Spotify's preferences object, the one Settings > Playback reads and writes, captured as Spotify makes it at launch
// (SpotifyPrefs.x). Lossless lowers the streaming quality through it, AutoMix sets Automix and Crossfade, and
// AdBlock/Crossfade.x hooks it.
#import <Foundation/Foundation.h>

@interface _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation : NSObject
- (NSInteger)audioPlayBitrate;
- (NSInteger)audioPlayBitrateNonMetered;
- (void)setAudioPlayBitrate:(NSInteger)level;
- (void)setAudioPlayBitrateNonMetered:(NSInteger)level;
- (BOOL)audioAutomix;
- (void)setAudioAutomix:(BOOL)on;
- (BOOL)audioCrossfade;
- (void)setAudioCrossfade:(BOOL)on;
- (NSInteger)audioCrossfadeTime;   // milliseconds
- (void)setAudioCrossfadeTime:(NSInteger)milliseconds;
- (NSInteger)playbackSpeed;        // percent, 100 at normal speed
@end
@compatibility_alias SPTPreferences _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation;

// Only main probes readiness. Nil until Spotify has read its user's settings, about 3 s into a launch:
// before that every user setting reads 0, which is not the user's.
SPTPreferences *SGSpotifyPreferences(void);
dispatch_queue_t SGSpotifyPreferencesQueue(void);   // serial

// The DJ reads the last complete snapshot on main, without waiting for Spotify's audio thread.
typedef struct { BOOL known, automix, crossfade; NSInteger milliseconds; } SGSpotifyBlends;
SGSpotifyBlends SGSpotifyKeptBlends(void);
void SGSpotifyReadBlends(void);
