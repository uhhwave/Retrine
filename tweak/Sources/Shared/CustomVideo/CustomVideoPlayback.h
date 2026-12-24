#import <AVFoundation/AVFoundation.h>
#import "CustomVideoStore.h"
#import "Shared/Player/PlayerState.h"

@interface SGCustomVideoPlayback : NSObject <SGPlayerStateObserver>
@property (nonatomic, readonly) AVPlayer *player;
@property (nonatomic, readonly) BOOL inactive;
@property (nonatomic) BOOL fullscreen;
@property (nonatomic) BOOL automatic, floating, restoring;
@property (nonatomic, copy) BOOL (^visible)(NSString *key);
@property (nonatomic, copy) void (^display)(AVPlayer *player, BOOL failed);
@property (nonatomic, copy) void (^progress)(double position, double duration, double rate);
- (instancetype)initWithStore:(SGCustomVideoStore *)store;
- (BOOL)readyAtPosition:(double)position;
- (void)refresh;
@end
