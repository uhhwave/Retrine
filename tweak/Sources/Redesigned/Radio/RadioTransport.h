#import <AVFoundation/AVFoundation.h>

@interface SGRRadioTransport : NSObject
@property (nonatomic, readonly) AVPlayer *player;
@property (nonatomic, copy) void (^failed)(void);
@property (nonatomic, copy) void (^metadata)(NSString *);
@property (nonatomic, copy) void (^prepare)(AVPlayerItem *);
- (instancetype)initWithURL:(NSURL *)url;
- (void)start;
- (void)close;
@end
