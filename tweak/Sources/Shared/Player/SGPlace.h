#import "PlayerState.h"

@interface SGPlace : NSObject
+ (instancetype)placeIn:(SPTPlayerState *)state;
+ (instancetype)placeInContext:(NSString *)context track:(NSString *)track title:(NSString *)title seconds:(double)seconds;
@property (nonatomic, copy, readonly) NSString *context, *track, *title;
@property (nonatomic, readonly) double seconds;
@property (nonatomic) BOOL shuffled;
- (BOOL)play;
@end

// Starts `context`, the spotify: address of an album, an artist or a playlist, from its beginning. NO when the player is not
// there yet or this Spotify has no such command; YES says the command was sent.
BOOL SGPlayContext(NSString *context);
// Plays one song by its spotify: address, as a context of that song alone: with Repeat on it plays over and over, and otherwise
// what follows it is Spotify's to choose. NO as SGPlayContext.
BOOL SGPlaySong(NSString *song);

// Reading -position on a stale snapshot moves Speed and pitch's clock backwards.
static inline double SGReportedSeconds(SPTPlayerState *state) {
    double since = state.isPaused || !state.isPlaying ? 0 : -state.timestamp.timeIntervalSinceNow * state.playbackSpeed;
    double seconds = MAX(0, state.positionAsOfTimestamp + since);
    return state.duration > 0 ? MIN(seconds, state.duration) : seconds;
}
