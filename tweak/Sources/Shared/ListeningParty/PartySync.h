#import "Shared/Player/TrackPlayback.h"

typedef NS_ENUM(NSInteger, SGPartyStatusBadge) {
    SGPartyStatusBadgeNone,
    SGPartyStatusBadgeLocalExcluded,
    SGPartyStatusBadgeAd,
    SGPartyStatusBadgeUnavailable,
};

@interface SGPartyClock : NSObject
@property (nonatomic, readonly) double rttMedianMs;
@property (nonatomic, readonly) double serverOffsetMs;
@property (nonatomic, readonly) BOOL calibrated;
- (void)sampleSentMs:(double)sent receivedMs:(double)received serverMs:(double)server;
@end

typedef struct {
    double (*sourceSeconds)(SPTPlayerState *);
    double (*leadSeconds)(SPTPlayerState *);
} SGPartyPositionReader;

BOOL SGPartyNeedsNormalSpeed(BOOL active, double speed);
SGPartyStatusBadge SGPartyBadge(NSString *state);
NSDictionary *SGPartyHostPlayback(SPTPlayerState *state, NSString *uri, SGPartyPositionReader position);

@interface SGPartySync : NSObject
@property (nonatomic, readonly) SGPartyStatusBadge badge;
@property (nonatomic, readonly) NSNumber *driftMs;
- (void)resetForWelcome;
- (void)follow:(NSDictionary *)playback clock:(SGPartyClock *)clock nowMs:(double)now
        player:(id<SGContextPlayer>)player state:(SPTPlayerState *)state uri:(NSString *)uri position:(SGPartyPositionReader)position;
@end
