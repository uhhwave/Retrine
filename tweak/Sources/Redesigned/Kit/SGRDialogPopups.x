#import "Core/SGCore.h"
#import "SGRSurface.h"
#import "SGRGlass.h"

static void dialogIn(UIView *view) {
    NSString *identifier = view.accessibilityIdentifier;
    if ([identifier isEqual:@"PopUp.Dialog"] || [identifier isEqual:@"PopUpConfirmationDialog"] ||
        [identifier isEqual:@"PlaylistsProfileVisibility.MakePublicDialog"] ||
        [identifier isEqual:@"GenAlpha.KidAccountCreation.CloseConfirmationDialog"]) {
        SGRSurfaceIn(view, 35);
        SGRSurfaceForeground(view);
        SGForEachView(view, ^(UIView *child) {
            static char kAction;
            NSString *ident = child.accessibilityIdentifier;
            BOOL primary = [ident isEqual:@"Components.UI.PrimaryButton"] || [ident isEqual:@"Encore.Button.Primary"];
            if (!primary && ![ident isEqual:@"Components.UI.TertiaryButton"] && ![ident isEqual:@"Encore.Button.Tertiary"]) return;
            SGRGlassCapsuleInside(child, &kAction, child.bounds.size, primary);
        });
        return;
    }
    for (UIView *child in view.subviews) dialogIn(child);
}

%hook UIWindow
- (void)layoutSubviews {
    %orig;
    UIWindow *window = (UIWindow *)self;
    if (window.windowLevel >= UIWindowLevelStatusBar && (window.class == UIWindow.class ||
        [NSBundle bundleForClass:window.class] == NSBundle.mainBundle)) dialogIn(window);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26()) return;
    %init;
}
