#import "Core/SGCore.h"
#import "SGRGlass.h"
#import "SGRSurface.h"

%hook _TtC14Home_PillUIKit8PillView
- (void)layoutSubviews {
    %orig;
    UIView *pill = (UIView *)self;
    if (CGRectIsEmpty(pill.bounds) || !SGRSheetAround(pill)) return;
    static char kPill;
    CGFloat white, alpha;
    if ([pill.backgroundColor getWhite:&white alpha:&alpha] && white <= 0.35 && alpha > 0) pill.backgroundColor = UIColor.clearColor;
    SGRGlassCapsuleInside(pill, &kPill, pill.bounds.size, NO);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26()) return;
    %init;
}
