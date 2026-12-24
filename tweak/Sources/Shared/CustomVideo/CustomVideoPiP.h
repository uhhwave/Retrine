#import <AVKit/AVKit.h>

@interface SGCustomVideoPiP : UIView <AVPictureInPictureSampleBufferPlaybackDelegate>
@property (nonatomic, readonly) AVPictureInPictureController *controller;
@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic) BOOL acceptingCommands;
@property (nonatomic, readonly) BOOL primed;
@property (nonatomic, readonly) AVQueuedSampleBufferRenderingStatus sampleLayerStatus;
@property (nonatomic, copy) dispatch_block_t availabilityChanged;
- (instancetype)initWithControllerClass:(Class)controllerClass;
- (void)updatePosition:(double)position duration:(double)duration rate:(double)rate;
#if SG_DRIVER
@property (nonatomic, readonly) NSUInteger enqueuedFrames;
@property (nonatomic, readonly) CVPixelBufferRef lastFrame;
@property (nonatomic, readonly) double lastFramePTS;
- (NSNumber *)lastFrameLuma;
#endif
@end
