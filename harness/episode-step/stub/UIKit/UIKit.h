#import <Foundation/Foundation.h>
#import <objc/runtime.h>
typedef NS_ENUM(NSInteger, UISceneActivationState) {
    UISceneActivationStateForegroundActive, UISceneActivationStateBackground
};
extern NSNotificationName const UISceneDidActivateNotification;
@interface UIWindowScene : NSObject
@property (nonatomic) UISceneActivationState activationState;
@end
@interface UIWindow : NSObject
@property (nonatomic, strong) UIWindowScene *windowScene;
@end
@interface UIView : NSObject
@property (nonatomic, strong) UIWindow *window;
@end
@interface UIViewController : NSObject
@property (nonatomic, strong) UIView *view;
@end
