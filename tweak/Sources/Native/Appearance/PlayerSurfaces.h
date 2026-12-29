#import <UIKit/UIKit.h>

@interface SGCardPaint : NSObject
- (void)rememberColor:(CGColorRef)color forLayer:(CALayer *)layer;
- (void)restore;
@end

void SGStripPlayerSurface(UIView *view, SGCardPaint *original, UIView *excluded);
