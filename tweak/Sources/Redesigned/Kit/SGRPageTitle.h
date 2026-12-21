#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static inline UIViewController *SGRNavigationPage(UIView *view) {
    for (UIResponder *r = view; r; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class] &&
            [((UIViewController *)r).parentViewController isKindOfClass:UINavigationController.class])
            return (UIViewController *)r;
    }
    return nil;
}

static inline const void *SGRUnsuppressedModeKey(void) {
    return sel_registerName("sgr_unsuppressedLargeTitleDisplayMode");
}

static inline void SGRDisableLargeTitle(UINavigationItem *item) {
    if (!item || item.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeNever) return;
    objc_setAssociatedObject(item, SGRUnsuppressedModeKey(), @(item.largeTitleDisplayMode), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    item.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
}
