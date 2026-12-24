#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static inline Class SGHomeIAFeedClass(void) {
    return objc_lookUpClass("_TtC16Home_EvoPageImpl39HomeIAEvoLoadableResourceViewController");
}

static inline BOOL SGHomeFeedController(id owner) {
    return [owner isKindOfClass:objc_lookUpClass("_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController")] ||
           [owner isKindOfClass:SGHomeIAFeedClass()];
}
