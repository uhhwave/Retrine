#import <UIKit/UIKit.h>

@interface SGRMovingCover : UIView
+ (instancetype)play:(NSURL *)file over:(UIView *)still;
+ (instancetype)playing;
+ (BOOL)mayPlayIn:(UIView *)view;
@property (nonatomic, readonly) NSTimeInterval played;
@property (nonatomic, readonly) BOOL ranOut;
- (void)leaveOver:(NSTimeInterval)duration;
@end

extern NSNotificationName const SGRMovingCoverDidEndNotification;
