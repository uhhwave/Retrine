#import "SGRHeroVeil.h"
#import <objc/runtime.h>

static inline CGFloat SGRBarTitleAlpha(CGFloat remaining, CGFloat travel) {
    return remaining <= 0 ? 1 : SGRHeroVeilRamp(1 - remaining / travel);
}

static inline CAGradientLayer *SGRBarShade(UIView *page) {
    return objc_getAssociatedObject(page, sel_registerName("sgr_barShade"));
}

static inline void SGRColorBarShade(UIView *page, UIColor *color, NSTimeInterval duration) {
    CAGradientLayer *shade = SGRBarShade(page);
    if (!shade) {
        shade = [CAGradientLayer layer];
        shade.opacity = 0;
        objc_setAssociatedObject(page, sel_registerName("sgr_barShade"), shade, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (duration && shade.opacity && shade.superlayer) {
        CATransition *fade = [CATransition animation];
        fade.duration = duration;
        [shade addAnimation:fade forKey:@"color"];
    }
    shade.colors = @[(id)color.CGColor, (id)color.CGColor, (id)[color colorWithAlphaComponent:0].CGColor];
    [CATransaction commit];
}

static inline void SGRLayoutBarShade(UILabel *title, BOOL tabs) {
    UIView *page = title.superview;
    CAGradientLayer *shade = SGRBarShade(page);
    if (!shade) return;
    CGFloat bar = CGRectGetMaxY(title.frame), under = tabs ? 6 : 44;
    CGRect frame = CGRectMake(0, 0, page.bounds.size.width, bar + under);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (shade.superlayer != page.layer) [page.layer insertSublayer:shade below:title.layer];
    if (!CGRectEqualToRect(shade.frame, frame)) {
        shade.frame = frame;
        shade.locations = @[@0, @(bar / (bar + under)), @1];
    }
    shade.opacity = title.alpha;
    [CATransaction commit];
}
