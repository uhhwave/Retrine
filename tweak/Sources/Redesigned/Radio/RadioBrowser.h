#import <UIKit/UIKit.h>
#import "RadioPlacement.h"
#import "RadioCatalog.h"

@interface SGRRadioBrowser : UIViewController
- (void)scrollToTop;
@end

NSString *SGRRadioFilterName(SGRRadioFilter filter);
UIView *SGRRadioHomeShelf(void);
