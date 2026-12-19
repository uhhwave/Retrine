#import <UIKit/UIKit.h>

// Catalyst fixes Dynamic Type at Large. Supply the phone's Body metrics only to the artist controls.
@interface LikedPhoneFont : UIFont
@end
@implementation LikedPhoneFont
+ (UIFont *)preferredFontForTextStyle:(UIFontTextStyle)style compatibleWithTraitCollection:(UITraitCollection *)traits {
    if ([style isEqual:UIFontTextStyleBody] &&
        [traits.preferredContentSizeCategory isEqual:UIContentSizeCategoryAccessibilityExtraLarge])
        return [UIFont systemFontOfSize:40];
    return [UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:traits];
}
@end
#define UIFont LikedPhoneFont
