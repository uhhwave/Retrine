#import <UIKit/UIKit.h>

@interface SGRAlertScreen : UIControl
+ (void)rememberNativeContent:(UIAlertController *)alert;
+ (instancetype)screenForAlert:(UIAlertController *)alert;
- (BOOL)show;
- (void)detach;
@end
