#import <UIKit/UIKit.h>

// A film-specific reflection inside the existing glass, below the button row.
void SGRPlaceCinemaLight(UITabBar *bar, UIView *pane, UIView *selectedButton);

@interface SGRModeTabSurface : UIView
@end

@interface SGRLegacyLens : UIView
@property(nonatomic, readonly) CALayer *accentMask;
@property(nonatomic, weak) UIView *normalInk, *selectedInk;
- (void)place:(CGRect)rect raised:(BOOL)raised animate:(BOOL)animate;
- (void)stop;
@end