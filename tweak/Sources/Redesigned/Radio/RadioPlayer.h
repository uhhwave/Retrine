#import "RadioCatalog.h"

typedef NS_ENUM(NSInteger, SGRRadioState) {
    SGRRadioStopped, SGRRadioWaitingForSpotify, SGRRadioBuffering,
    SGRRadioPlaying, SGRRadioPaused, SGRRadioFailed
};

extern NSNotificationName const SGRRadioDidChange;

@interface SGRRadioPlayer : NSObject
@property (class, nonatomic, readonly) SGRRadioPlayer *shared;
@property (nonatomic, readonly) SGRStation *station;
@property (nonatomic, readonly) SGRRadioState state;
@property (nonatomic, readonly) NSString *track;
@property (nonatomic, readonly) BOOL active;
- (void)play:(SGRStation *)station;
- (void)toggle;
- (void)stop;
@end
