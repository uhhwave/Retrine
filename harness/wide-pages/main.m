#import "../harness-fail.h"
#import "Redesigned/Kit/SGRWide.h"
#import "Redesigned/Kit/SGRSideways.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"

BOOL SGRSideways(UIView *view) { return NO; }
UIEdgeInsets SGRSideInsets(UIView *view) { return UIEdgeInsetsZero; }
const CGFloat SGRHeaderInfoBottom = 14;

static void split(CGSize page, UIEdgeInsets safe, CGRect fold) {
    SGRWideSides sides = SGRWideSidesFor(page, safe, fold);
    CGFloat end = fold.size.width ? CGRectGetMinX(fold) : sides.pane;
    HARNESS_CHECK(sides.cover >= 300 && sides.cover <= 340);
    HARNESS_CHECK(sides.leading >= safe.left + 20 && sides.leading + sides.cover <= end - 19.5);
    HARNESS_CHECK(page.width - safe.right - sides.pane >= 300);
    if (fold.size.width) HARNESS_CHECK(sides.pane == CGRectGetMaxX(fold));
}

int main(void) {
    @autoreleasepool {
        UIEdgeInsets pad = UIEdgeInsetsMake(64, 0, 92, 0), duo = UIEdgeInsetsMake(14, 0, 34, 84);
        split(CGSizeMake(1117, 684), pad, CGRectZero);
        split(CGSizeMake(747, 684), pad, CGRectZero);
        split(CGSizeMake(951, 669), duo, CGRectMake(455.5, 0, 40, 669));
        split(CGSizeMake(951, 669), UIEdgeInsetsMake(14, 84, 34, 0), CGRectMake(455.5, 0, 40, 669));
        split(CGSizeMake(700, 699), UIEdgeInsetsZero, CGRectZero);
        HARNESS_CHECK(!SGRWideSidesFor(CGSizeMake(699, 600), UIEdgeInsetsZero, CGRectZero).pane);
        HARNESS_CHECK(!SGRWideSidesFor(CGSizeMake(800, 800), pad, CGRectZero).pane);
        HARNESS_CHECK(!SGRWideSidesFor(CGSizeMake(980, 984), pad, CGRectZero).pane);
        HARNESS_CHECK(!SGRWideSidesFor(CGSizeMake(951, 669), UIEdgeInsetsMake(14, 300, 34, 84), CGRectZero).pane);
        HARNESS_CHECK(!SGRWideSidesFor(CGSizeMake(466, 678), duo, CGRectZero).pane);
        HARNESS_CHECK(!SGRWideSidesFor(CGSizeZero, UIEdgeInsetsZero, CGRectZero).pane);
        puts("PASS wide pages, fold, side tabs and split view");
    }
    return 0;
}
