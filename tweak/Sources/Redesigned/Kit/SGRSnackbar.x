#import "Core/SGCore.h"
#import "SGRSurface.h"
#import "SGRGlass.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"

static UILabel *innerLabel(UIView *view) {
    if ([view isKindOfClass:UILabel.class]) return (UILabel *)view;
    for (UIView *child in view.subviews) {
        UILabel *label = innerLabel(child);
        if (label) return label;
    }
    return nil;
}

static void sizeContent(UIView *content, UIView *card, UIView *snackbar) {
    UIView *caption = nil, *action = nil;
    for (UIView *view in content.subviews) {
        if ([view isKindOfClass:NSClassFromString(@"SPTSnackbarTextActionButton")]) action = view;
        else if (!caption && innerLabel(view)) caption = view;
    }
    UILabel *label = innerLabel(caption);
    NSString *title = caption.accessibilityLabel.length ? caption.accessibilityLabel : label.text;
    if (!label || !title.length) return;
    CGFloat side = 20, gap = 12;
    UILabel *actionLabel = innerLabel(action);
    NSString *spoken = action.accessibilityLabel ?: actionLabel.text;
    CGFloat actionWidth = action ? MAX(44, ceil([spoken sizeWithAttributes:@{NSFontAttributeName:actionLabel.font ?: label.font}].width) + 20) : 0;
    CGFloat room = snackbar.bounds.size.width - 32 - 2*side - (action ? actionWidth+gap : 0);
    if (room <= 0) return;
    CGFloat textWidth = MIN(room, ceil([title sizeWithAttributes:@{NSFontAttributeName:label.font}].width));
    CGFloat width = 2*side + textWidth + (action ? actionWidth+gap : 0);
    CGFloat height = snackbar.bounds.size.height;
    if (height <= 0) return;
    [UIView performWithoutAnimation:^{
        CGRect bounds = CGRectMake(0, 0, width, height);
        if (!CGRectEqualToRect(card.bounds, bounds)) card.bounds = bounds;
        CGPoint center = CGPointMake(CGRectGetMidX(snackbar.bounds), CGRectGetMidY(snackbar.bounds));
        if (!CGPointEqualToPoint(card.center, center)) card.center = center;
        if (!CGRectEqualToRect(content.frame, bounds)) content.frame = bounds;
        CGRect text = CGRectMake(side, 0, textWidth, height);
        if (!CGRectEqualToRect(caption.frame, text)) caption.frame = text;
        if (label != caption && !CGRectEqualToRect(label.frame, caption.bounds)) label.frame = caption.bounds;
        if (action) {
            CGRect box = CGRectMake(width-side-actionWidth, (height-32)/2, actionWidth, 32);
            if (!CGRectEqualToRect(action.frame, box)) action.frame = box;
        }
    }];
}

static void styleToast(UIView *snackbar) {
    for (UIView *card in snackbar.subviews) {
        if (![card isMemberOfClass:UIView.class]) continue;
        SGRSurfaceIn(card, MIN(28, CGRectGetHeight(card.bounds) / 2));
        for (UIView *content in card.subviews) {
            if (content == card.subviews.firstObject) continue;
            if ([content isKindOfClass:NSClassFromString(@"SPTSnackbarWithActionView")] || [content isKindOfClass:NSClassFromString(@"SPTSimpleSnackbarContentView")])
                sizeContent(content, card, snackbar);
            if (content.backgroundColor && ![content.backgroundColor isEqual:UIColor.clearColor]) content.backgroundColor = UIColor.clearColor;
            SGRSurfaceForeground(content);
        }
        break;
    }
}

%hook SPTSnackbarView
- (void)layoutSubviews {
    %orig;
    styleToast((UIView *)self);
}
%end

%hook SPTSnackbarViewFactoryView
- (void)layoutSubviews {
    %orig;
    styleToast((UIView *)self);
}
%end

%hook SPTSnackbarTextActionButton
- (void)layoutSubviews {
    %orig;
    static char kAction;
    UIView *action = (UIView *)self;
    if (!CGRectIsEmpty(action.bounds)) SGRGlassCapsuleInside(action, &kAction, action.bounds.size, NO);
}
%end

%group Tooltip
%hook SGRTooltipContainer
- (void)layoutSubviews {
    %orig;
    UIView *tooltip = (UIView *)self;
    SGRBarTrackListeningBanner(tooltip, SGApplyListeningBanner(tooltip, SGListeningBannerFormats()));
    if (!SGBelowiOS26()) return;
    UIView *card = nil;
    for (UIView *child in ((UIView *)self).subviews) {
        if (!card || CGRectGetWidth(child.bounds) > CGRectGetWidth(card.bounds)) card = child;
    }
    SGRSurfaceIn(card, MIN(28, CGRectGetHeight(card.bounds) / 2));
    SGRSurfaceForeground(card);
    for (UIView *child in ((UIView *)self).subviews) {
        if (child != card && child.bounds.size.width <= 24 && child.bounds.size.height <= 24) SGRSurfaceIn(child, 0);
    }
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (SGBelowiOS26()) {
        %init;
    }
    Class tooltip = NSClassFromString(@"Messaging_TooltipPresenterImpl.TooltipContainerView");
    if (tooltip) {
        %init(Tooltip, SGRTooltipContainer = tooltip);
    }
}
