#import <UIKit/UIKit.h>
#import "SGRTokens.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"

// The page already constrains the backdrop for its ink. Keep the actual image visible through the card.
static inline UIColor *SGRBackgroundCard(NSString *page) {
    if (SGBackgroundEffectiveMode() == SGBackgroundDefault) return nil;
    UIColor *card = SGRThemeForPage(page).card ?: SGRFlatControlFill();
    static const CGFloat filmOpacity = 0.32;
    return SGRReduceTransparency() || SGRIncreaseContrast() ? card : [card colorWithAlphaComponent:filmOpacity];
}

void SGRSurfaceIn(UIView *card, CGFloat radius);
void SGRSheetSurface(UIViewController *controller);
void SGRSheetPaneSurface(UIView *sheet);
void SGRRemoveSurface(UIView *card);
UIView *SGRSheetAround(UIView *content);
void SGRClearSheetBands(UIView *root, CGFloat sheetWidth);
void SGRSurfaceForeground(UIView *root);
