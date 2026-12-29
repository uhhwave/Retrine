// On iOS 26 the unselected genres, the clear chip and "Make this a playlist" share the Library's glass.
// Spotify fades the views themselves, which stops glass drawing. Fade their contents and effect instead.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Playlist.h"

static const CGFloat kChipStackInset = 4, kWideStackInset = 10, kNamePadding = 16, kGap = 8;
static const NSTimeInterval kFadeOut = 0.1, kFadeIn = 0.2, kFadeInDelay = 0.14, kButtonDelay = 0.04, kButtonOut = 0.2;
static const NSTimeInterval kUnpick = 0.35;
static const CGFloat kStiffness = 420, kDamping = 41;
static NSString *const kSlide = @"sgrSlide";

static char kPaneKey, kAlphaKey, kFromKey, kGreenKey, kRiderKey;
static Class sChipClass, sPillClass, sItemClass, sButtonClass, sRowClass;

static BOOL pillIsSelected(UIView *pill) {
    CGColorRef paint = pill.layer.backgroundColor;
    if (!paint || CGColorGetAlpha(paint) <= 0.3) return NO;
    const CGFloat *c = CGColorGetComponents(paint);
    size_t n = CGColorGetNumberOfComponents(paint);
    if (n == 2) return c[0] > 0.35;
    return n >= 3 && (c[0] > 0.35 || fabs(c[0] - c[1]) >= 0.03 || fabs(c[1] - c[2]) >= 0.03);
}

static UILabel *nameIn(UIView *chip) {
    return (UILabel *)SGFirstView(chip, ^BOOL(UIView *v) { return [v isKindOfClass:UILabel.class]; });
}

static void showAt(UIView *view, CGFloat alpha) {
    UIView *pane = objc_getAssociatedObject(view, &kPaneKey);
    for (UIView *sub in view.subviews) {
        if (sub != pane && sub.alpha != alpha) sub.alpha = alpha;
    }
    if (pane && !pane.hidden) SGRShowGlass(pane, alpha > 0.01);
}

static CGFloat seenX(UIView *item) {
    CALayer *layer = [item.layer animationForKey:kSlide] ? item.layer.presentationLayer : nil;
    return (layer ?: item.layer).position.x - ((UIScrollView *)item.superview).contentOffset.x;
}

static void showTimed(UIView *view, CGFloat alpha) {
    if (UIView.inheritedAnimationDuration <= 0) {
        showAt(view, alpha);
        return;
    }
    BOOL in = alpha > 0.01;
    UIViewAnimationOptions options = UIViewAnimationOptionOverrideInheritedDuration | UIViewAnimationOptionOverrideInheritedCurve
        | UIViewAnimationOptionOverrideInheritedOptions | UIViewAnimationOptionBeginFromCurrentState
        | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut;
    BOOL button = [view isMemberOfClass:sButtonClass];
    NSTimeInterval delay = !in ? 0 : button ? kButtonDelay : kFadeInDelay;
    [UIView animateWithDuration:in ? kFadeIn : button ? kButtonOut : kFadeOut delay:delay options:options animations:^{
        showAt(view, alpha);
    } completion:nil];
}

static void remember(UIView *scroll) {
    for (UIView *item in scroll.subviews) {
        if (![item isMemberOfClass:sItemClass] || objc_getAssociatedObject(item, &kFromKey) || item.alpha <= 0.01) continue;
        objc_setAssociatedObject(item, &kFromKey, @(seenX(item)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// Spotify animates the picked genre to a narrower width. Leave it at its new width and slide it once.
static CGFloat slide(UIView *item, CGFloat ride) {
    [UIView performWithoutAnimation:^{ [item layoutIfNeeded]; }];
    SGForEachView(item, ^(UIView *v) {
        for (NSString *key in v.layer.animationKeys) {
            CAAnimation *animation = [v.layer animationForKey:key];
            if ([key isEqualToString:kSlide] || ![animation isKindOfClass:CAPropertyAnimation.class]) continue;
            NSString *path = ((CAPropertyAnimation *)animation).keyPath;
            if ([path hasPrefix:@"position"] || [path hasPrefix:@"bounds"]) [v.layer removeAnimationForKey:key];
        }
    });
    NSNumber *from = objc_getAssociatedObject(item, &kFromKey);
    objc_setAssociatedObject(item, &kFromKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat off = from ? from.doubleValue - (item.center.x - ((UIScrollView *)item.superview).contentOffset.x) : ride;
    if (fabs(off) < 0.5 || SGRReduceMotion()) return 0;
    CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:@"position.x"];
    spring.additive = YES;
    spring.fromValue = @(off);
    spring.toValue = @0;
    spring.stiffness = kStiffness;
    spring.damping = kDamping;
    spring.duration = spring.settlingDuration;
    [item.layer addAnimation:spring forKey:kSlide];
    return off;
}

static BOOL rightToLeft(UIView *view) {
    return view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
}

static BOOL fade(UIView *item, CGFloat alpha) {
    BOOL ours = [item.superview.superview isKindOfClass:sRowClass] && [item.superview isKindOfClass:UIScrollView.class]
        && SGRPlaylistPageOf(item);
    NSNumber *given = objc_getAssociatedObject(item, &kAlphaKey);
    if (!ours && !given) return NO;
    UIView *drawn = item;
    if ([item isMemberOfClass:sItemClass]) {
        for (UIView *sub in item.subviews) {
            if ([sub isMemberOfClass:sChipClass]) drawn = sub;
        }
    }
    if (!ours) {
        objc_setAssociatedObject(item, &kAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        showAt(drawn, 1);
        item.userInteractionEnabled = YES;
        return NO;
    }
    if (!given && item.alpha < 0.01) {
        [UIView performWithoutAnimation:^{ showAt(drawn, 0); }];
    }
    if (UIView.inheritedAnimationDuration > 0 && alpha != item.alpha && !rightToLeft(item)) remember(item.superview);
    objc_setAssociatedObject(item, &kAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    showTimed(drawn, alpha);
    item.userInteractionEnabled = alpha > 0.01;
    return YES;
}

// Spotify makes these constraints again as a chip is picked. The ✕ has no name and keeps its own.
static void widen(UIView *chip) {
    if (rightToLeft(chip) || !nameIn(chip)) return;
    for (NSLayoutConstraint *c in chip.constraints) {
        NSLayoutAttribute side = c.firstAttribute;
        if (side != NSLayoutAttributeLeading && side != NSLayoutAttributeTrailing) continue;
        if (fabs(fabs(c.constant) - kChipStackInset) > 0.5) continue;
        c.constant = c.constant < 0 ? -kWideStackInset : kWideStackInset;
    }
}

static void unpick(UIView *chip, UIView *pill, UIColor *green) {
    CABasicAnimation *paint = [CABasicAnimation animationWithKeyPath:@"backgroundColor"];
    paint.fromValue = (id)green.CGColor;
    paint.toValue = (id)UIColor.clearColor.CGColor;
    paint.duration = kUnpick;
    paint.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [pill.layer removeAnimationForKey:@"backgroundColor"];
    [pill.layer addAnimation:paint forKey:@"backgroundColor"];
    CATransition *name = [CATransition animation];
    name.duration = kUnpick;
    name.timingFunction = paint.timingFunction;
    [nameIn(chip).layer addAnimation:name forKey:kCATransition];
    UIView *pane = objc_getAssociatedObject(chip, &kPaneKey);
    [UIView performWithoutAnimation:^{ SGRShowGlass(pane, NO); }];
    [UIView animateWithDuration:kUnpick delay:0
                        options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ SGRShowGlass(pane, YES); } completion:nil];
}

static void dressGenre(UIView *chip) {
    if (chip.bounds.size.width <= 1) return;
    UIView *pill = SGRChildOfClass(chip, sPillClass);
    CGFloat alpha = chip.superview.alpha;
    if (pill && pillIsSelected(pill)) {
        ((UIView *)objc_getAssociatedObject(chip, &kPaneKey)).hidden = YES;
        CGColorRef paint = pill.layer.backgroundColor;
        if (paint) objc_setAssociatedObject(chip, &kGreenKey, [UIColor colorWithCGColor:paint], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    UIColor *green = objc_getAssociatedObject(chip, &kGreenKey);
    objc_setAssociatedObject(chip, &kGreenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [UIView performWithoutAnimation:^{
        if (pill.layer.backgroundColor) pill.layer.backgroundColor = NULL;
        SGRGlassCapsuleInside(chip, &kPaneKey, chip.bounds.size, NO).hidden = NO;
        if (alpha < 0.01) showAt(chip, 0);
    }];
    if (green && alpha >= 0.01) unpick(chip, pill, green);
}

static UIView *pickedItem(UIView *scroll) {
    for (UIView *item in scroll.subviews) {
        if (![item isMemberOfClass:sItemClass] || item.hidden) continue;
        for (UIView *chip in item.subviews) {
            if (![chip isMemberOfClass:sChipClass]) continue;
            if (pillIsSelected(SGRChildOfClass(chip, sPillClass))) return item;
        }
    }
    return nil;
}

static UIView *riderIn(UIView *scroll) {
    UIView *picked = pickedItem(scroll);
    if (picked) {
        objc_setAssociatedObject(scroll, &kRiderKey, picked, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return picked;
    }
    UIView *last = objc_getAssociatedObject(scroll, &kRiderKey);
    return last.superview == scroll ? last : nil;
}

static void dressButton(UIView *button) {
    if (button.bounds.size.width <= 1) return;
    SGForEachView(button, ^(UIView *v) {
        for (CALayer *layer in v.layer.sublayers) {
            if (SGClassEndsWith(layer.class, @"BackgroundLayer") && !layer.hidden) layer.hidden = YES;
        }
    });
    SGRGlassCapsuleInside(button, &kPaneKey, button.bounds.size, NO);
    if (button.alpha < 0.01) showAt(button, 0);
}

UIView *SGRPlaylistChipGlass(UIView *chip) {
    return objc_getAssociatedObject(chip, &kPaneKey);
}

static void glassCapsule(UIView *chip) {
    if (!chip.window || chip.bounds.size.width <= 1 || !SGRPlaylistPageOf(chip)) return;
    if (SGRPlaylistSelectHost(chip)) return;
    UIView *pane = SGRGlassCapsuleInside(chip, &kPaneKey, chip.bounds.size, NO);
    for (UIView *part in chip.subviews) {
        if (part == pane) continue;
        if (SGClassNamed(part.class, @"FrostedChipView")) {
            SGRConcealView(part);
            continue;
        }
        for (UIView *sub in part.subviews) {
            if ([sub isKindOfClass:UIVisualEffectView.class]) SGRConcealView(sub);
        }
    }
}

// Spotify removes the button as soon as the genre is let go. A snapshot rides the same spring back.
static void leave(UIView *button) {
    CAAnimation *spring = [button.layer animationForKey:kSlide];
    UIView *content = button.subviews.lastObject;
    if (!spring || !content || content == objc_getAssociatedObject(button, &kPaneKey)) return;
    UIView *picture = [content snapshotViewAfterScreenUpdates:NO];
    UIView *standIn = [[UIView alloc] initWithFrame:button.frame];
    standIn.userInteractionEnabled = NO;
    __block UIView *pane;
    [UIView performWithoutAnimation:^{
        pane = SGRGlassCapsuleInside(standIn, &kPaneKey, standIn.bounds.size, NO);
        picture.frame = content.frame;
        [standIn addSubview:picture];
        [button.superview addSubview:standIn];
    }];
    [standIn.layer addAnimation:spring forKey:kSlide];
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:kButtonOut delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
            picture.alpha = 0;
            SGRShowGlass(pane, NO);
        } completion:^(BOOL done) {
            [standIn removeFromSuperview];
        }];
    });
}

static void space(UIView *row) {
    UIScrollView *scroll = (UIScrollView *)SGFirstView(row, ^BOOL(UIView *v) { return [v isKindOfClass:UIScrollView.class]; });
    if (!scroll || rightToLeft(scroll)) return;
    NSMutableArray<UIView *> *items = [NSMutableArray array];
    UIView *rider = riderIn(scroll);
    BOOL picked = pickedItem(scroll) != nil;
    for (UIView *v in scroll.subviews) {
        BOOL chip = [v isMemberOfClass:sItemClass], button = [v isMemberOfClass:sButtonClass];
        if (button) [UIView performWithoutAnimation:^{ dressButton(v); }];
        if ((chip ? v.alpha > 0.01 : button && picked) && !v.hidden && v.bounds.size.width > 1) [items addObject:v];
    }
    if (!items.count) return;
    [items sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        BOOL first = [a isMemberOfClass:sButtonClass], second = [b isMemberOfClass:sButtonClass];
        if (first != second) return first ? NSOrderedDescending : NSOrderedAscending;
        return [@(CGRectGetMinX(a.frame)) compare:@(CGRectGetMinX(b.frame))];
    }];
    CGFloat x = 0;
    for (UIView *item in items) {
        CGRect frame = item.frame;
        UILabel *name = [item isMemberOfClass:sItemClass] ? nameIn(item) : nil;
        CGFloat width = name ? ceil(name.intrinsicContentSize.width) + 2 * kNamePadding : frame.size.width;
        CGFloat y = !name && rider && [item isMemberOfClass:sButtonClass] ? CGRectGetMidY(rider.frame) - frame.size.height / 2 : frame.origin.y;
        CGRect spaced = CGRectMake(x, y, width, frame.size.height);
        if (!CGRectEqualToRect(frame, spaced)) item.frame = spaced;
        x = CGRectGetMaxX(spaced) + kGap;
    }
    CGFloat end = x - kGap;
    if (fabs(scroll.contentSize.width - end) > 0.5) scroll.contentSize = CGSizeMake(end, scroll.contentSize.height);
    CGFloat ride = 0;
    for (UIView *item in scroll.subviews) {
        if (![item isMemberOfClass:sItemClass]) continue;
        CGFloat off = slide(item, 0);
        if (item == rider) ride = off;
    }
    for (UIView *item in scroll.subviews) {
        if (![item isMemberOfClass:sButtonClass]) continue;
        if (!picked && rider) item.frame = CGRectOffset(item.frame, CGRectGetMaxX(rider.frame) + kGap - CGRectGetMinX(item.frame), 0);
        if (picked) [item.layer removeAnimationForKey:@"opacity"];
        slide(item, ride);
    }
}

%group PlaylistGenres
%hook _TtCE15Encore_ChipsKitO16EncoreFoundation6Encore15NestedChipsView
- (void)layoutSubviews {
    UIView *row = (UIView *)self;
    BOOL playlist = SGRPlaylistPageOf(row) != nil;
    if (playlist) {
        SGForEachView(row, ^(UIView *v) {
            if ([v isMemberOfClass:sChipClass]) widen(v);
        });
    }
    %orig;
    if (!playlist) return;
    space(row);
    SGForEachView(row, ^(UIView *v) {
        if ([v isMemberOfClass:sChipClass]) dressGenre(v);
    });
}
%end

static CGFloat buttonX(UIView *button, CGFloat x) {
    UIView *scroll = button.superview;
    if (![scroll.superview isKindOfClass:sRowClass] || rightToLeft(scroll) || !SGRPlaylistPageOf(scroll)) return x;
    UIView *rider = riderIn(scroll);
    return rider ? CGRectGetMaxX(rider.frame) + kGap : x;
}

%hook _TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button9Secondary
- (void)setFrame:(CGRect)frame {
    frame.origin.x = buttonX((UIView *)self, frame.origin.x);
    %orig(frame);
}
- (void)setCenter:(CGPoint)center {
    CGFloat half = ((UIView *)self).bounds.size.width / 2;
    center.x = buttonX((UIView *)self, center.x - half) + half;
    %orig(center);
}
- (void)setAlpha:(CGFloat)alpha {
    %orig(fade((UIView *)self, alpha) ? 1 : alpha);
}
// Spotify reads back the alpha it set to decide whether to show this button again.
- (CGFloat)alpha {
    NSNumber *given = objc_getAssociatedObject(self, &kAlphaKey);
    return given ? given.doubleValue : %orig;
}
- (void)setHidden:(BOOL)hidden {
    NSNumber *given = objc_getAssociatedObject(self, &kAlphaKey);
    if (hidden && given && given.doubleValue < 0.01) leave((UIView *)self);
    %orig;
}
%end

%hook _TtCE15Encore_ChipsKitO16EncoreFoundation6Encore14NestedChipView
- (void)setAlpha:(CGFloat)alpha {
    %orig(fade((UIView *)self, alpha) ? 1 : alpha);
}
- (CGFloat)alpha {
    NSNumber *given = objc_getAssociatedObject(self, &kAlphaKey);
    return given ? given.doubleValue : %orig;
}
%end

%hook _TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8ChipView
- (void)layoutSubviews {
    %orig;
    UIView *chip = (UIView *)self;
    if (![chip.superview isMemberOfClass:sItemClass] || !SGRPlaylistPageOf(chip)) return;
    widen(chip);
    dressGenre(chip);
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (SGBelowiOS26() || !SGHidden(SGRKeyPlaylistGlassChips)) return;
    sChipClass = NSClassFromString(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8ChipView");
    sPillClass = NSClassFromString(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore8PillView");
    sItemClass = NSClassFromString(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore14NestedChipView");
    sButtonClass = NSClassFromString(@"_TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button9Secondary");
    sRowClass = NSClassFromString(@"_TtCE15Encore_ChipsKitO16EncoreFoundation6Encore15NestedChipsView");
    if (sChipClass && sPillClass && sItemClass && sButtonClass && sRowClass) {
        %init(PlaylistGenres);
        // The readable container owns the scroll insets, not NestedChipsView's cut-out mask.
        for (NSString *name in @[@"_TtC28CollectionSongs_PlaylistImpl24HorizontalEdgeFadingView",
                                 @"_TtC28CollectionSongs_PlaylistImplP33_894BD2856A50CDA1F47031F23BF98EB226ReadableChipsContainerView"]) {
            SGRPassView(NSClassFromString(name), ^(UIView *container) {
                if ([container.layer.mask isKindOfClass:CAGradientLayer.class] && SGRPlaylistPageOf(container))
                    container.layer.mask = nil;
            });
        }
    }
    if (SGEnabled(SGRKeyPlaylistHideCuration)) return;
    SGRPassView(NSClassFromString(@"Toolbar_ChipKit.ToolbarChipControl"), ^(UIView *chip) { glassCapsule(chip); });
    SGRPassView(NSClassFromString(@"PlaylistMixing_ElementKit.MixingDecoratedCapsuleButtonView"), ^(UIView *chip) { glassCapsule(chip); });
}
