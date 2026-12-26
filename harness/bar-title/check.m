#import "../harness-fail.h"
#import "Redesigned/Kit/SGRBarTitle.h"

static void run(CGFloat width) {
    UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 874)];
    page.traitOverrides.displayScale = 2;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(80, 62, width - 160, 44)];
    [page addSubview:title];
    UIView *button = [[UIView alloc] initWithFrame:CGRectMake(width - 60, 62, 44, 44)];
    [page addSubview:button];
    SGRColorBarShade(page, UIColor.blueColor, 0);
    CAGradientLayer *shade = SGRBarShade(page);
    title.alpha = SGRBarTitleAlpha(60, 44);
    SGRLayoutBarShade(title, NO);
    HARNESS_CHECK(shade.opacity == 0 && CGRectGetMaxY(shade.frame) == 150);
    HARNESS_CHECK([page.layer.sublayers indexOfObject:shade] < [page.layer.sublayers indexOfObject:title.layer]);
    HARNESS_CHECK([page.layer.sublayers indexOfObject:title.layer] < [page.layer.sublayers indexOfObject:button.layer]);
    title.alpha = SGRBarTitleAlpha(22, 44);
    SGRLayoutBarShade(title, YES);
    HARNESS_CHECK(shade.opacity == 0.5 && CGRectGetMaxY(shade.frame) == 112);
    title.alpha = SGRBarTitleAlpha(-1, 44);
    SGRLayoutBarShade(title, YES);
    SGRColorBarShade(page, UIColor.redColor, 0);
    HARNESS_CHECK(shade.opacity == 1 && CGColorEqualToColor((__bridge CGColorRef)shade.colors.firstObject, UIColor.redColor.CGColor));
    HARNESS_CHECK(CGColorGetAlpha((__bridge CGColorRef)shade.colors.lastObject) == 0);
    title.alpha = SGRBarTitleAlpha(9, 18);
    SGRLayoutBarShade(title, NO);
    HARNESS_CHECK(shade.opacity == 0.5 && [page.layer.sublayers count] == 3);
}

int main(void) {
    @autoreleasepool {
        run(402);
        run(1000);
        puts("PASS bar title handoff, shade, tabs, color and reverse");
    }
    return 0;
}
