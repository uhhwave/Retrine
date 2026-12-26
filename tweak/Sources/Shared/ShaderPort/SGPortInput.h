#import "SGShaderPort.h"
#import <simd/simd.h>

typedef struct {
    simd_float4 rect, corners, selection, press;
    float plane, fold, origin;
} SGPortRail;

@protocol SGPortRailHost <NSObject>
@property (nonatomic, readonly) SGPortPlates plate;
- (SGPortRail)railAt:(CFTimeInterval)now;
@end
void SGPortWakeRail(UIView *host);

enum { SGPortFingers = 4, SGPortElements = 32 };
typedef struct {
    simd_float4 touches[SGPortFingers], times[SGPortFingers];
    float count, pinch, since, downCount, newDowns;
} SGPortContactFrame;

#if TARGET_OS_IOS || TARGET_OS_MACCATALYST
@interface SGPortObserver : UIGestureRecognizer
@property (nonatomic, copy) void (^sample)(UITouch *, UITouchPhase);
@end

@interface SGPortContacts : NSObject
- (void)update:(id)finger phase:(UITouchPhase)phase point:(CGPoint)point at:(CFTimeInterval)now;
- (SGPortContactFrame)frameAt:(CFTimeInterval)now size:(CGSize)size;
- (void)submitted;
@end
#endif
