#import "Core/SGCore.h"
#import "SGRKit.h"

%hook SPTEncoreLabel
- (void)layoutSubviews {
    %orig;
    UILabel *text = (UILabel *)((UIView *)self).subviews.firstObject;
    if (![text isKindOfClass:UILabel.class] || !text.text.length) return;
    CGSize size = text.bounds.size;
    if (size.height < 1 || size.height >= text.font.lineHeight) return;
    // Encore can give the second line the height of its badge, clipping descenders.
    CGFloat height = [text textRectForBounds:CGRectMake(0, 0, size.width, CGFLOAT_MAX) limitedToNumberOfLines:1].size.height;
    if (height > size.height) text.bounds = CGRectMake(0, 0, size.width, ceil(height));
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    SGRequireClasses(@[@"SPTEncoreLabel"]);
    %init;
}
