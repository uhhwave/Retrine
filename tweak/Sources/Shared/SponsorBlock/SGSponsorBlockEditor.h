#import <UIKit/UIKit.h>

@class SGSponsorBlockSegment;
BOOL SGSponsorBlockContributeAvailable(void);
void SGSponsorBlockShowContribute(void);
BOOL SGSponsorBlockShowToast(SGSponsorBlockSegment *segment, NSString *message, NSString *buttonTitle, dispatch_block_t action);
void SGSponsorBlockDismissToast(void);
