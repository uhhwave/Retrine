#import "Core/SGViewTree.h"
#import "Core/SGRuntime.h"
#import <objc/runtime.h>

static inline UIView *SGStockHomeTab(UIView *bar) {
    return SGRowIn(bar).arrangedSubviews.firstObject;
}

static inline UIView *SGStockBarOfTab(UIView *item) {
    Class barClass = SGClassOnce(NSClassFromString(@"_TtC23NavigationUI_TabBarImpl10TabBarView"));
    for (UIView *v = item.superview; v; v = v.superview) if ([v isKindOfClass:barClass]) return v;
    return nil;
}

// Spotify paints the selected tab's label white and the rest #B3B3B3.
static inline BOOL SGTabLabelActive(UILabel *label) {
    UIColor *color = label.textColor;
    CGFloat white = 0, alpha = 0, r, g, b;
    if (![color getWhite:&white alpha:&alpha] && [color getRed:&r green:&g blue:&b alpha:&alpha]) white = MIN(r, MIN(g, b));
    return white > 0.95;
}

static inline BOOL SGIvarFitsWord(id owner, Ivar field) {
    ptrdiff_t offset = ivar_getOffset(field);
    size_t size = class_getInstanceSize(object_getClass(owner));
    return offset >= 0 && size >= sizeof(uintptr_t) && (size_t)offset <= size - sizeof(uintptr_t);
}

// Whether `item` answers a tap, its own recognizer's or a control's in it; with `send`, the tap is passed on (TabRoute.m).
BOOL SGTabRouteTap(UIView *item, BOOL send);
