#import "SGShaderPort.h"

@protocol SGPortBarLighting <NSObject>
@property (nonatomic, readonly) BOOL secondary;
- (UIView *)sg_miniPlayerGlass;
- (UIView *)sg_splitPlate;
- (CGFloat)sg_barLightOpacity;
@end
