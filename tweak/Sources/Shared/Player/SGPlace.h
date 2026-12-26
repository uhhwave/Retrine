#import "PlayerState.h"

@interface SGPlace : NSObject
+ (instancetype)placeIn:(SPTPlayerState *)state;
+ (instancetype)placeInContext:(NSString *)context track:(NSString *)track title:(NSString *)title seconds:(double)seconds;
@property (nonatomic, copy, readonly) NSString *context, *track, *title;
@property (nonatomic, readonly) double seconds;
@property (nonatomic) BOOL shuffled;
- (BOOL)play;
@end

// Reading -position on a stale snapshot moves Speed and pitch's clock backwards.
static inline double SGReportedSeconds(SPTPlayerState *state) {
    double since = state.isPaused || !state.isPlaying ? 0 : -state.timestamp.timeIntervalSinceNow * state.playbackSpeed;
    double seconds = MAX(0, state.positionAsOfTimestamp + since);
    return state.duration > 0 ? MIN(seconds, state.duration) : seconds;
}
