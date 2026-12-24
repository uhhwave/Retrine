#import <UIKit/UIKit.h>

@interface SGTrackReleasesSheet : UITableViewController
- (instancetype)initWithTrack:(NSString *)track;
@end

void SGShowTrackReleases(NSString *track, UIViewController *menu);
