#import <UIKit/UIKit.h>
#import "harness-fail.h"

@interface HarnessSheetTable : UITableView
@property (nonatomic) BOOL checkingFooter;
- (void)checkStableFooterIn:(UIViewController *)sheet;
@end

@implementation HarnessSheetTable
- (void)setTableFooterView:(UIView *)footer {
    if (self.checkingFooter) HARNESS_FAIL(@"sheet layout reinstalled a settled footer");
    [super setTableFooterView:footer];
}
- (void)invalidateIntrinsicContentSize {
    if (self.checkingFooter) HARNESS_FAIL(@"sheet layout invalidated a settled table");
    [super invalidateIntrinsicContentSize];
}
- (void)checkStableFooterIn:(UIViewController *)sheet {
    [self layoutIfNeeded];
    UIView *footer = self.tableFooterView;
    CGRect placed = footer.frame;
    HARNESS_CHECK(placed.origin.y > 0);
    self.checkingFooter = YES;
    [sheet viewDidLayoutSubviews];
    self.checkingFooter = NO;
    HARNESS_CHECK(CGRectEqualToRect(footer.frame, placed));
}
@end
