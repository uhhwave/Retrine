#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Shared/Player/SpeedPitch.h"

static UIView *popoverBlur(UIView *view) {
    if ([view isKindOfClass:NSClassFromString(@"SGRSurfacePlate")]) return nil;
    if ([view isKindOfClass:UIVisualEffectView.class] || [view isKindOfClass:NSClassFromString(@"_UIBackdropView")]) return view;
    for (UIView *child in view.subviews) {
        UIView *blur = popoverBlur(child);
        if (blur) return blur;
    }
    return nil;
}

void SGPlayerStylePanel(UIView *content) {
    if (!SGRedesignedUI() || !SGBelowiOS26() || !content.window) return;
    for (UIView *branch = content, *host = branch.superview; host && host != content.window; branch = host, host = host.superview) {
        if ([host isKindOfClass:NSClassFromString(@"UITransitionView")]) break;
        for (UIView *sibling in host.subviews) {
            if (sibling == branch) continue;
            UIView *blur = popoverBlur(sibling);
            if (!blur) continue;
            SGRSurfaceIn(blur.superview, blur.superview.layer.cornerRadius);
            blur.hidden = YES;
            return;
        }
    }
}
