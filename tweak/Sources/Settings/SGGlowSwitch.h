// A switch that glows when on: a capsule whose rim is then a slowly circling rainbow with a soft glow of the same
// colors, and a plain grey line when off, so it reads as off. A white knob slides on a spring.
// For the one switch of a page that changes the whole app (Redesigned UI, the first row of Mod Settings); every other
// switch stays a UISwitch.
//
// It answers isOn and sends UIControlEventValueChanged the way a UISwitch does, so a page treats both
// alike. It never turns under Reduce Motion or in Low Power Mode (SGMotion.h has the switches that keep it
// turning, and turning there), and the glow is left out under Reduce Transparency.
// Threading: main thread only.
#import <UIKit/UIKit.h>

@interface SGGlowSwitch : UIControl
// The rainbow goes round once from now, on the switches that come into a window or are painted meanwhile.
+ (void)turnOnce;
@property (nonatomic, getter=isOn) BOOL on;
- (void)setOn:(BOOL)on animated:(BOOL)animated;
@end
