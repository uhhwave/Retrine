#import <UIKit/UIKit.h>
#import "Headers/SPTPlayer.h"

BOOL SGPlayerVoice(void);
void SGPlayerSetVoice(BOOL speaks);
extern NSNotificationName const SGPlayerVoiceDidChangeNotification;
// Call often while the DJ is shown: at the first word it gives the circle the voice to move with (PlayerVoiceCircle.x). Main thread.
void SGPlayerVoiceFollow(void);
// Posted at that first word.
extern NSNotificationName const SGPlayerVoiceDidBeginNotification;
// The voice's loudness (SGVoiceLevels) while the DJ is shown and speaks, else nil. Main thread.
NSData *SGPlayerVoiceLevels(void);
// Only the presentation changes. The queue, playback observers and statistics keep Spotify's state.
SPTPlayerState *SGPlayerVoiceShown(SPTPlayerState *state);
UIImage *SGPlayerVoiceArtwork(void);
#define SGPlayerVoiceArtworkIdentity @"retrine.player.dj.voice"

static inline BOOL SGPlayerVoiceMade(SPTPlayerState *state) {
    return state.playbackSpeed == 0 && state.duration == 0 && [@"true" isEqual:state.track.metadata[@"is_narration"]];
}
