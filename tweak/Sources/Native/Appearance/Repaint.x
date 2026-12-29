// Keeps the areas the native look's tweaks stripped transparent when Spotify repaints them.
#import "Core/SGCore.h"
#import "Repaint.h"
#import "PlayerSurfaces.h"
#import "Shared/AppBackground/SGAppBackground.h"

__weak UIView *sg_lyricsCardRoot = nil;
__weak UIView *sg_lyricsPageRoot = nil;
__weak UIView *sg_homeRoot = nil;
__weak UIView *sg_npvBackdropRoot = nil;
char sg_npvPaintKey;

%hook CALayer
- (void)setBackgroundColor:(CGColorRef)color {
    if (!NSThread.isMainThread || (SGBackgroundPaint && SGBackgroundLayer(self))) {
        %orig;
        return;
    }
    UIView *home = sg_homeRoot;
    if (home && !SGIsBaseSurface(color)) home = nil;
    if (color && (sg_lyricsCardRoot || sg_lyricsPageRoot || home || sg_npvBackdropRoot)) {
        UIView *view = (UIView *)self.delegate;
        if ([view isKindOfClass:UIView.class] && view.layer == self && !SGKeepsColor(view)) {
            UIView *card = sg_lyricsCardRoot, *page = sg_lyricsPageRoot, *plane = sg_npvBackdropRoot;
            for (UIView *v = view; v; v = v.superview) {
                if ([v isKindOfClass:UIVisualEffectView.class]) break;
                if (v == card || v == page || v == plane || v == home) {
                    if (v == plane)
                        [(SGCardPaint *)objc_getAssociatedObject(v, &sg_npvPaintKey) rememberColor:color forLayer:self];
                    color = NULL;
                    break;
                }
            }
        }
    }
    if (SGBackgroundPaint) color = SGBackgroundPaint(self, color);
    %orig(color);
}
%end

%ctor {
    if (!SGNativeUI()) return;
    %init;
}
