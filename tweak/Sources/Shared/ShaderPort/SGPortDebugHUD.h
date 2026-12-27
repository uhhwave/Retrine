#import "SGPortPerformance.h"

@interface SGPortDebugHUDView : UIView
@property (nonatomic, readonly) SGPortShaderHealth health;
@property (nonatomic, readonly, copy) NSString *shaderName;
- (void)updateWithShaderName:(NSString *)name health:(SGPortShaderHealth)health;
+ (NSString *)reasonSummary:(SGPortSlowdownReason)reasons;
+ (NSString *)thermalName:(NSProcessInfoThermalState)state;
+ (NSString *)spotName:(SGShaderPortSpot)spot;
@end

// Creates zero views or timers when SGKeyShaderPortDebugHUD is disabled.
void SGPortDebugHUDUpdate(UIView *hostView, NSString *shaderName, SGPortShaderHealth health);
void SGPortDebugHUDRemove(UIView *hostView);
SGPortDebugHUDView *SGPortDebugHUDViewForHost(UIView *hostView);
