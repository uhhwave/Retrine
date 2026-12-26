#import "Core/SGCore.h"
#import "BarTint.h"
#import "Redesigned/Kit/SGRBackdropLuma.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Theme/AppLook.h"

void SGRStyleTabPlatter(UIView *pane) {
    SGRGlassRestyle(pane);
    if (SGRTabTintRGB() >= 0 || SGRThemeEnabled() || SGRLookNow() || UIAccessibilityIsReduceTransparencyEnabled()) {
        SGRStopBehind(pane);
        SGRTintTabPane(pane, YES);
        return;
    }
    BOOL bright = SGRBrightBehind(pane, ^(UIView *changed) { SGRStyleTabPlatter(changed); });
    UIColor *shade = bright ? [UIColor colorWithWhite:0 alpha:0.45] : nil;
    SGRPlaceBarFilm(pane, shade, pane.bounds.size.height / 2, YES);
}
