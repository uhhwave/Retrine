#import "Settings/SGPageStyle.h"
#import "../harness-fail.h"
#import <objc/runtime.h>

@interface Region : NSObject
@property (nonatomic) CGRect frame;
@end
@implementation Region
@end

@interface Host : UIView
@property (nonatomic) CGRect fold;
@end
@implementation Host
@end

static NSArray *regions(Host *self, SEL cmd, id kind, NSUInteger options) {
    if (CGRectIsEmpty(self.fold) || !(options & 1)) return @[];
    Region *region = [Region new];
    region.frame = self.fold;
    return @[region];
}

@interface Table : UITableView
@property (nonatomic, weak) UITableViewController *page;
@property (nonatomic, strong) UITraitCollection *traits;
@property (nonatomic) UIEdgeInsets screen;
@end
@implementation Table
- (UITraitCollection *)traitCollection { return self.traits ?: super.traitCollection; }
- (UIEdgeInsets)safeAreaInsets {
    UIEdgeInsets safe = self.screen, added = self.page.additionalSafeAreaInsets;
    return UIEdgeInsetsMake(safe.top + added.top, safe.left + added.left, safe.bottom + added.bottom, safe.right + added.right);
}
- (UIEdgeInsets)layoutMargins {
    UIEdgeInsets safe = self.safeAreaInsets;
    return UIEdgeInsetsMake(safe.top + 8, safe.left + 16, safe.bottom + 8, safe.right + 16);
}
@end

static void resize(Table *table, Host *host, CGSize size, UIEdgeInsets safe, BOOL wide, BOOL tall, CGRect fold) {
    host.frame = (CGRect){CGPointZero, size};
    host.fold = fold;
    table.traits = [UITraitCollection traitCollectionWithTraitsFromCollections:@[
        [UITraitCollection traitCollectionWithDisplayScale:2],
        [UITraitCollection traitCollectionWithHorizontalSizeClass:wide ? UIUserInterfaceSizeClassRegular : UIUserInterfaceSizeClassCompact],
        [UITraitCollection traitCollectionWithVerticalSizeClass:tall ? UIUserInterfaceSizeClassRegular : UIUserInterfaceSizeClassCompact]]];
    table.screen = safe;
    table.frame = host.bounds;
    SGFitPageColumn(table.page);
    UIEdgeInsets added = table.page.additionalSafeAreaInsets;
    SGFitPageColumn(table.page);
    HARNESS_CHECK(UIEdgeInsetsEqualToEdgeInsets(added, table.page.additionalSafeAreaInsets));
}

static void expectSpan(Table *table, Host *host, CGFloat left, CGFloat right, CGFloat barLeft, CGFloat barRight) {
    CGFloat x = 0, width = 0;
    HARNESS_CHECK(table.layoutMargins.left == left && CGRectGetWidth(host.bounds) - table.layoutMargins.right == right);
    HARNESS_CHECK(SGPageBarSpan(host, table, 480, &x, &width));
    HARNESS_CHECK(x == barLeft && x + width == barRight);
}

int main(void) {
    @autoreleasepool {
        class_addMethod(Host.class, NSSelectorFromString(@"reservedRegionsOfKind:options:"), (IMP)regions, "@@:@Q");
        Host *host = [Host new];
        UITableViewController *page = [[UITableViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        Table *table = [[Table alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
        table.page = page;
        page.tableView = table;
        CGFloat x, width;
        resize(table, host, CGSizeMake(393, 852), UIEdgeInsetsMake(59, 0, 34, 0), NO, YES, CGRectZero);
        HARNESS_CHECK(!SGPageBarSpan(host, table, 480, &x, &width));
        resize(table, host, CGSizeMake(956, 440), UIEdgeInsetsMake(0, 62, 21, 62), YES, NO, CGRectZero);
        HARNESS_CHECK(UIEdgeInsetsEqualToEdgeInsets(page.additionalSafeAreaInsets, UIEdgeInsetsZero));
        HARNESS_CHECK(UIEdgeInsetsEqualToEdgeInsets(SGPageColumnSides(table), UIEdgeInsetsZero));
        HARNESS_CHECK(!SGPageBarSpan(host, table, 480, &x, &width));

        resize(table, host, CGSizeMake(744, 1133), UIEdgeInsetsMake(32, 0, 20, 0), YES, YES, CGRectZero);
        expectSpan(table, host, 36, 708, 132, 612);
        resize(table, host, CGSizeMake(1133, 744), UIEdgeInsetsMake(32, 0, 20, 0), YES, YES, CGRectZero);
        expectSpan(table, host, 230.5, 902.5, 326.5, 806.5);

        resize(table, host, CGSizeMake(669, 951), UIEdgeInsetsMake(82, 0, 34, 0), YES, YES, CGRectMake(0, 455.5, 669, 40));
        expectSpan(table, host, 16, 653, 94.5, 574.5);
        UIEdgeInsets controls = UIEdgeInsetsMake(0, 0, 34, 84);
        resize(table, host, CGSizeMake(951, 669), controls, YES, YES, CGRectMake(455.5, 0, 40, 669));
        expectSpan(table, host, 97.5, 769.5, 495.5, 769.5);
        resize(table, host, CGSizeMake(466, 678), controls, NO, YES, CGRectZero);
        expectSpan(table, host, 16, 366, 16, 366);
        HARNESS_CHECK(UIEdgeInsetsEqualToEdgeInsets(SGPageColumnSides(table), UIEdgeInsetsMake(0, 0, 0, 84)));
        puts("PASS settings column and bar placement");
    }
    return 0;
}
