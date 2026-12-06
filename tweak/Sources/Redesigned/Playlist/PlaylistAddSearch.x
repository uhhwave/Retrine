#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRPass.h"

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26()) return;
    for (NSString *name in @[@"AssistedCuration_RecommendationsImpl.RecommendationsViewController",
                              @"AssistedCuration_SearchImpl.AssistedCurationSearchContainerViewController"])
        SGRPassController(NSClassFromString(name), ^(UIViewController *c) {
            SGRGlassIdentifiedControls(c.viewIfLoaded, @[@"AssistedCuration.SearchBar"]);
        });
}
