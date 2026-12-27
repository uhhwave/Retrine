#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRGlass.h"

@interface SGRSearchChipMask : CALayer
@property(nonatomic) CGAffineTransform nativeTransform;
@end
@implementation SGRSearchChipMask
@end

static CGFloat searchStripHeight(UIView *chip) {
    UICollectionView *strip = nil;
    for (UIView *v = chip.superview; v; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) {
            if (![v.accessibilityIdentifier isEqual:@"Layout.CollectionView"]) return 0;
            strip = (UICollectionView *)v;
        }
        if (![v.accessibilityIdentifier isEqual:@"Components.UI.FiltersView"]) continue;
        Class header = SGClassOnce(NSClassFromString(@"_TtC18Search_FeatureImpl20HeaderViewController"));
        for (UIResponder *r = v.nextResponder; r; r = r.nextResponder)
            if ([r isKindOfClass:header]) return CGRectGetHeight(strip.bounds);
        break;
    }
    return 0;
}

// Search sizes its strip from one label, but fallback fonts can add leading to a later chip.
// Trim equal padding above and below without resizing the self-sizing cell or scaling its text.
static void fitSearchChip(UIView *chip) {
    CALayer *layer = chip.layer;
    if (layer.mask && ![layer.mask isKindOfClass:SGRSearchChipMask.class]) return;
    SGRSearchChipMask *mask = (id)layer.mask;
    CGFloat height = searchStripHeight(chip);
    CGFloat excess = CGRectGetHeight(chip.bounds) - height;
    BOOL trim = height > 0 && excess > 0;
    if (!trim && !mask) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (trim) {
        if (!mask) {
            mask = [SGRSearchChipMask layer];
            mask.backgroundColor = UIColor.blackColor.CGColor;
            mask.nativeTransform = chip.transform;
            layer.mask = mask;
        }
        // Glass touch scales the sublayers about the chip's midpoint. Move that pivot with the pill.
        mask.frame = CGRectInset(chip.bounds, 0, excess / 2);
        mask.cornerRadius = height / 2;
        chip.transform = CGAffineTransformTranslate(mask.nativeTransform, 0, -excess / 2);
    } else {
        chip.transform = mask.nativeTransform;
        layer.mask = nil;
    }
    [CATransaction commit];
}

%ctor {
    if (!SGRedesignedUI()) return;
    BOOL legacy = SGBelowiOS26();
    NSString *filter = @"EncoreConsumerMobile_BaseKit.FilterChipView";
    NSArray *classes = legacy ? @[filter, @"_TtC28EncoreConsumerMobile_BaseKitP33_0DE25E4485417E35B7827869974977D613ClearChipView"] : @[filter];
    for (NSString *name in classes)
        SGRPassView(NSClassFromString(name), ^(UIView *v) {
            if ([name isEqual:filter]) fitSearchChip(v);
            if (!legacy) return;
            if (!v.window || CGRectIsEmpty(v.bounds)) return;
            for (UIView *up = v.superview; up; up = up.superview) {
                NSString *identifier = up.accessibilityIdentifier;
                if (![identifier isEqual:@"Components.UI.FilterChips"] && ![identifier isEqual:@"Components.UI.FiltersView"] &&
                    ![up isKindOfClass:SGClassOnce(NSClassFromString(@"_TtC21YourLibrary_CommonKit35YourLibraryHeaderContentFiltersView"))]) continue;
                static char key;
                UIView *pane = SGRGlassCapsuleInside(v, &key, v.bounds.size, NO);
                for (UIView *fill in v.subviews) {
                    if (fill == pane || ![fill isMemberOfClass:UIView.class] || fill.layer.cornerRadius <= 0 ||
                        !CGSizeEqualToSize(fill.bounds.size, v.bounds.size)) continue;
                    UIColor *color = fill.backgroundColor ?: (fill.layer.backgroundColor ? [UIColor colorWithCGColor:fill.layer.backgroundColor] : nil);
                    CGFloat alpha = color ? CGColorGetAlpha(color.CGColor) : 0;
                    if (alpha >= 0.95) fill.backgroundColor = [color colorWithAlphaComponent:0.62];
                    else if (alpha > 0 && alpha < 0.3) fill.backgroundColor = nil;
                }
                break;
            }
        });
}
