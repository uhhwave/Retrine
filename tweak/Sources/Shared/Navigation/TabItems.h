#import "Core/SGViewTree.h"

static inline UIView *SGStockHomeTab(UIView *bar) {
    return SGRowIn(bar).arrangedSubviews.firstObject;
}

static inline UIView *SGStockBarOfTab(UIView *item) {
    Class barClass = NSClassFromString(@"_TtC23NavigationUI_TabBarImpl10TabBarView");
    for (UIView *v = item.superview; v; v = v.superview) if ([v isKindOfClass:barClass]) return v;
    return nil;
}
