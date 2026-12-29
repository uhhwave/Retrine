#import <UIKit/UIKit.h>

@interface SGRPlayerSingStagePanelView : UIView
@property (nonatomic, readonly) UISegmentedControl *tabs;
@property (nonatomic) NSInteger selectedTab; // 0 = Mixer, 1 = Stage
@property (nonatomic, copy) dispatch_block_t onOpenKaraokeSettings;
@property (nonatomic, copy) dispatch_block_t onClose;
- (void)refresh;
- (void)teardown;
@end

dispatch_block_t SGRPlayerSingStagePresentation(UIView *anchor, BOOL (^isCurrent)(UIView *));
void SGRPlayerShowSingStagePanel(UIView *anchor);
NSString *SGRPlayerSingStageMenuSubtitle(void);
