#import "Shared/ShaderPort/SGPortHost.h"

// Rendering replaces the artwork, not the slot that supplies its geometry.
@interface SGRShaderCoverMask : CALayer
@end

static inline CGRect SGRShaderVisibleRect(UIView *view, UIView *host) {
    if (!view || view.window != host.window || CGRectIsEmpty(view.bounds)) return CGRectNull;
    CGRect rect = [host convertRect:view.bounds fromView:view];
    CGRect visible = CGRectIntersection(host.bounds,rect);
    for (UIView *v = view; v; v = v.superview) {
        CALayer *mask = v.layer.mask;
        if (v.hidden || v.alpha < .01 || (mask && CGRectIsEmpty(mask.bounds) && ![mask isKindOfClass:SGRShaderCoverMask.class]))
            return CGRectNull;
        if (v.clipsToBounds) visible = CGRectIntersection(visible,[host convertRect:v.bounds fromView:v]);
        if (CGRectIsEmpty(visible)) return CGRectNull;
    }
    return rect;
}

@interface SGRShaderLayout : NSObject
- (void)collect:(UIView *)player;
- (void)bind:(UIView *)view slot:(NSUInteger)slot;
- (void)sample:(UIView *)host frame:(SGPortFrame *)frame;
@property (nonatomic, weak) UIImageView *logo;
@property (nonatomic, weak) UIView *disc;
@end
