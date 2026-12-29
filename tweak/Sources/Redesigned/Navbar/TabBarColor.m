#import "Core/SGCore.h"
#import "BarTint.h"
#import "Core/SGBackdropLuma.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Theme/AppLook.h"

void SGRStyleTabPlatter(UIView *pane) {
    SGRGlassRestyle(pane);
    if (SGRTabTintRGB() >= 0 || SGRThemeEnabled() || SGRLookNow() || UIAccessibilityIsReduceTransparencyEnabled()) {
        SGStopBehind(pane);
        SGRTintTabPane(pane, YES);
        return;
    }
    BOOL bright = SGBrightBehind(pane, ^(UIView *changed) { SGRStyleTabPlatter(changed); });
    UIColor *shade = bright ? [UIColor colorWithWhite:0 alpha:SGGlassBrightDim] : nil;
    SGRPlaceBarFilm(pane, shade, pane.bounds.size.height / 2, YES);
}
