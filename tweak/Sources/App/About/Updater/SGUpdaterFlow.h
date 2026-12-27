#import <UIKit/UIKit.h>

@class SGUpdateRelease, SGModRow;

@protocol SGUpdaterNotes <NSObject>
- (void)showNotesForRelease:(SGUpdateRelease *)release;
@end

@interface SGUpdaterFlow : UITableViewCell
- (instancetype)initWithPage:(UITableViewController<SGUpdaterNotes> *)page switches:(NSArray<SGModRow *> *)switches;
- (void)setReleases:(NSArray<SGUpdateRelease *> *)releases;
- (void)refreshProgress;
- (void)cancel;
@end
