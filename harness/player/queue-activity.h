#import <UIKit/UIKit.h>

// Only queue-check.sh builds with these inputs. Desktop focus belongs to other Catalyst jobs.
@interface UIApplication (QueueFixture)
- (UIApplicationState)queueApplicationState;
@end
@interface UIScene (QueueFixture)
- (UISceneActivationState)queueActivationState;
@end
@interface UIWindow (QueueFixture)
- (BOOL)queueIsKeyWindow;
@end

#define applicationState queueApplicationState
#define activationState queueActivationState
#define isKeyWindow queueIsKeyWindow
#define UIApplicationWillResignActiveNotification @"queue.check.resign"
#define UIApplicationDidEnterBackgroundNotification @"queue.check.background"
#define UIApplicationDidBecomeActiveNotification @"queue.check.activate"
