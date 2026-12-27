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
@property (nonatomic, readonly) NSString *status, *subtitle, *actionTitle, *actionSymbol;
@property (nonatomic, readonly) BOOL canSkip;
- (void)play:(SGRStation *)station;
- (void)play:(SGRStation *)station inStations:(NSArray<SGRStation *> *)stations;
- (void)previous;
- (void)next;
- (void)toggle;
- (void)stop;
@end
