#import "Settings/SGModPage.h"
@class SGAppBackgroundView;
@interface SGBackgroundPreviewPage : SGModPage
@property (nonatomic, strong) SGAppBackgroundView *preview;
@end
SGModRow *SGAppBackgroundRow(void);
SGModRow *SGParticleSettingsRow(void);
