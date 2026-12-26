#import <UIKit/UIKit.h>

@interface SGRLogoTrimView : UIView
@property (nonatomic) UIImage *picture;
@property (nonatomic) CGRect trim;
@property (nonatomic, copy) void (^changed)(CGRect trim);
@end
