#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRPass.h"

static void placeCancel(UIView *container, UIView *cancel) {
    if (!cancel) return;
    CGFloat over = 0;
    for (NSLayoutConstraint *c in cancel.constraints) {
        if (c.secondItem == cancel && c.firstAttribute == NSLayoutAttributeTrailing) over = MIN(over, -c.constant);
    }
    for (NSLayoutConstraint *edge in cancel.superview.constraints) {
        if (edge.firstItem == cancel && edge.secondItem == cancel.superview && edge.firstAttribute == NSLayoutAttributeTrailing &&
            edge.constant != over) edge.constant = over;
    }
    // Cancel stays on the first line when the field wraps.
    CGFloat off = CGRectGetMidY(container.bounds) - [cancel.superview convertPoint:cancel.center toView:container].y;
    CGAffineTransform moved = cancel.transform;
    moved.ty = fabs(off) < 4 ? off : 0;
    if (!CGAffineTransformEqualToTransform(cancel.transform, moved)) cancel.transform = moved;
}

static void dressField(UIView *container) {
    if (!container.window) return;
    static char kCancel;
    UIView *cancel = SGRFindByIdentifier(container, @"SearchBarSearch.CancelButton", &kCancel);
    placeCancel(container, cancel);
    if (!SGBelowiOS26()) return;
    for (UIView *wrapper in container.subviews) {
        for (UIView *fill in wrapper.subviews) {
            if (![fill isMemberOfClass:UIView.class] || fill.bounds.size.width < 100 || fill.layer.cornerRadius <= 0) continue;
            SGRGlassFlatBox(fill, YES);
            if (cancel) SGRGlassFlatBox(cancel, YES);
            return;
        }
    }
}

%ctor {
    if (!SGRedesignedUI()) return;
    if (SGBelowiOS26()) SGRPassController(NSClassFromString(@"_TtC18Search_FeatureImpl20HeaderViewController"), ^(UIViewController *page) {
        static char field;
        UIView *root = page.viewIfLoaded;
        if (!root.window) return;
        root.opaque = NO;
        root.backgroundColor = UIColor.clearColor;
        dressField(SGRFindByIdentifier(root, @"SearchBarSearch", &field));
    });
    SGRPassView(NSClassFromString(@"_TtC13Search_ECMKitP33_4AAD529A9116A2BD7185A1FC1B0C084527MultilineSearchBarContainer"), ^(UIView *v) {
        if ([v.accessibilityIdentifier isEqual:@"SearchBarSearch"]) dressField(v);
    });
}
