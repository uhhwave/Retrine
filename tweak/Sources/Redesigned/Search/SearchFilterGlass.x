#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRTokens.h"

static char kOursKey;

static BOOL inSearchFilters(UIView *view) {
    NSNumber *known = objc_getAssociatedObject(view, &kOursKey);
    if (known) return known.boolValue;
    if (!view.window) return NO;
    BOOL ours = NO;
    for (UIView *v = view.superview; v && !ours; v = v.superview)
        ours = [v.accessibilityIdentifier isEqualToString:@"Components.UI.FiltersView"];
    objc_setAssociatedObject(view, &kOursKey, @(ours), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return ours;
}

%hook SGRSearchFrostedChip
- (void)layoutSubviews {
    %orig;
    UIVisualEffectView *frost = (UIVisualEffectView *)self;
    if (!inSearchFilters(frost) || SGRReduceTransparency()) return;
    static Class glass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ glass = NSClassFromString(@"UIGlassEffect"); });
    if ([frost.effect isKindOfClass:glass]) return;
    [UIView performWithoutAnimation:^{
        frost.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        frost.effect = SGRGlassEffect();
        SGShapeGlass(frost, frost.bounds.size.height / 2, YES);
    }];
}
%end

%ctor {
    if (!SGRedesignedUI() || SGBelowiOS26()) return;
    Class frost = NSClassFromString(@"_TtCO22Reprise_LiquidGlassKit11LiquidGlass15FrostedChipView");
    if (![frost isSubclassOfClass:UIVisualEffectView.class]) {
        SGLog(@"class Reprise_LiquidGlassKit FrostedChipView not found, the search filters keep Spotify's look");
        return;
    }
    %init(SGRSearchFrostedChip = frost);
}
