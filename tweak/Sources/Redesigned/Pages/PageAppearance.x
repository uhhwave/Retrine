#import "Core/SGCore.h"
#import "Pages.h"
#import "Redesigned/Kit/SGRPass.h"

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26()) return;
    Class spotifyBar = NSClassFromString(@"SPNavigationBar");
    SGRPassView(spotifyBar, ^(UIView *v) { SGRLayoutPageBar((UINavigationBar *)v); });
    SGRPassView(NSClassFromString(@"_UINavigationBarContentView"), ^(UIView *v) {
        if ([v.superview isKindOfClass:spotifyBar]) SGRLayoutPageBar((UINavigationBar *)v.superview);
    });
}
