#import "Core/SGRuntime.h"

static inline Class SGHomeIAFeedClass(void) {
    return SGClassOnce(objc_lookUpClass("_TtC16Home_EvoPageImpl39HomeIAEvoLoadableResourceViewController"));
}

static inline BOOL SGHomeFeedController(id owner) {
    if (![owner isKindOfClass:UIViewController.class]) return NO;
    Class original = SGClassOnce(objc_lookUpClass("_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController"));
    if (original && [owner isKindOfClass:original]) return YES;
    Class sibling = SGHomeIAFeedClass();
    return sibling && [owner isKindOfClass:sibling];
}

static inline Class SGHomeShelfClass(void) {
    return SGClassOnce(NSClassFromString(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView"));
}

static inline Class SGHomeDJCardClass(void) {
    return SGClassOnce(NSClassFromString(@"_TtC30Discovery_MediumDensityCardKit9DJMDCView"));
}
