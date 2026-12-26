#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRPass.h"

static void placeHeading(UIView *label) {
    UIView *line = label.superview;
    if (![line.superview.superview.superview.accessibilityIdentifier isEqualToString:@"Components.UI.SectionHeadingSearch"]) return;
    UILabel *text = (UILabel *)label.subviews.firstObject;
    if (![text isKindOfClass:UILabel.class] || label.bounds.size.width < 1) return;
    UIFont *font = SGCategoryCappedFont(UIFontTextStyleTitle2, UIFontWeightBold, UIContentSizeCategoryExtraExtraExtraLarge);
    if (![text.font isEqual:font]) text.font = font;
    CGSize size = [text sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    BOOL rtl = SGRRightToLeft(label);
    CGFloat width = MIN(ceil(size.width), rtl ? CGRectGetMaxX(label.frame) : line.bounds.size.width - label.frame.origin.x);
    CGRect frame = CGRectMake(rtl ? label.bounds.size.width - width : 0, (label.bounds.size.height - ceil(size.height)) / 2, width, ceil(size.height));
    if (!CGRectEqualToRect(text.frame, frame)) text.frame = frame;
}

%ctor {
    if (!SGRedesignedUI()) return;
    SGRPassView(NSClassFromString(@"SPTEncoreLabel"), ^(UIView *view) { placeHeading(view); });
    SGRPassView(NSClassFromString(@"_TtC18Search_FeatureImplP33_C487A23DE67BE7155768DE3A0EC24AA927TrackVersionsBackgroundView"), ^(UIView *background) {
        UIView *bar = background.superview;
        for (NSLayoutConstraint *edge in bar.superview.constraints) {
            if (edge.firstItem != bar || (edge.firstAttribute != NSLayoutAttributeLeading && edge.firstAttribute != NSLayoutAttributeTrailing)) continue;
            CGFloat constant = copysign(SGRSideMargin, edge.constant);
            if (edge.constant != 0 && edge.constant != constant) edge.constant = constant;
        }
    });
}
