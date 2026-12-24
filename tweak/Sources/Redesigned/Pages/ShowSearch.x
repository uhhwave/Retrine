#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRChips.h"

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26()) return;
    for (NSString *name in @[@"ShowPage_ShowSearchPageImpl.ShowSearchViewController",
                              @"ShowPage_ShowSearchPageKit.ShowSearchViewController"])
        SGRPassController(NSClassFromString(name), ^(UIViewController *c) {
            SGRGlassIdentifiedControls(c.viewIfLoaded, @[@"Components.SearchHeader.Private.SearchField",
                                                         @"Components.SearchHeader.Private.CancelButton"]);
        });
}
