#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/KaraokePanel.h"
#import "Core/SGGlassThumb.h"

void SGGlassThumbAttach(UISlider *slider, CGSize size) {}
void SGPlayerStylePanel(UIView *content) {}
BOOL SGRedesignAvailable(void) { return YES; }
BOOL SGSingMenuOffered(void) { return NO; }

@implementation SGKaraokePanel
- (instancetype)initInSheet:(BOOL)inSheet { return [super initWithFrame:CGRectZero]; }
- (CGFloat)height { return 0; }
- (void)refresh {}
@end

UIViewController *SGKaraokePanelController(void) { return [UIViewController new]; }
