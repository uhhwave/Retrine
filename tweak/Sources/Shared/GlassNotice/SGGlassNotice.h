#import <UIKit/UIKit.h>

// Main thread. Only for outcomes Retrine owns, never for forwarded menu actions.
@interface SGGlassNotice : UIView
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol;
@end

void SGShowQueueConfirmation(UIWindow *window, NSString *detail);
