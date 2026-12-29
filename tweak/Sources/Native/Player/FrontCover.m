#import "FrontCover.h"
#import "Core/SGRuntime.h"
#import "Core/SGViewTree.h"

BOOL SGNativeIsCoverCell(UIView *view) {
    Class cell = SGClassOnce(NSClassFromString(@"_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl"));
    Class legacy = SGClassOnce(NSClassFromString(@"_TtC28NowPlaying_ContentLayersImpl22LegacyCoverArtCellImpl"));
    return [view isKindOfClass:cell] || [view isKindOfClass:legacy];
}

UIView *SGNativeFrontCell(UIScrollView *list) {
    CGFloat middle = CGRectGetMidX(list.bounds);
    for (UIView *cell in list.subviews) {
        if (middle < CGRectGetMinX(cell.frame) || middle > CGRectGetMaxX(cell.frame)) continue;
        if ([cell isKindOfClass:UICollectionViewCell.class] || SGNativeIsCoverCell(cell)) return cell;
    }
    return nil;
}

@interface SGNativeCoverViews : NSObject
@property(nonatomic, weak) UIImageView *image, *placeholder;
@property(nonatomic, weak) UIView *root, *tilt;
@property(nonatomic) CGSize imageSize, tiltSize;
@end
@implementation SGNativeCoverViews @end

static char kCoverViews;
static const CGSize kGlyphSize = {64, 64};

void SGNativeForgetCover(UIView *view) {
    SGNativeCoverViews *views = objc_getAssociatedObject(view, &kCoverViews);
    views.root = nil;
}

static SGNativeCoverViews *cachedCover(UIView *cell) {
    SGNativeCoverViews *views = objc_getAssociatedObject(cell, &kCoverViews);
    return views.root == cell ? views : nil;
}

static SGNativeCoverViews *scanCover(UIView *cell) {
    if (!cell) return nil;
    SGNativeCoverViews *views = [SGNativeCoverViews new];
    views.root = cell;
    Class tilt = SGClassOnce(NSClassFromString(@"_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView"));
    SGForEachView(cell, ^(UIView *v) {
        // A new winning image can appear under any existing descendant, including a former leaf.
        SGNativeForgetCover(v);
        objc_setAssociatedObject(v, &kCoverViews, views, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if ([v isKindOfClass:tilt]) {
            views.tilt = v;
            views.tiltSize = v.bounds.size;
        } else if ([v isKindOfClass:UIImageView.class]) {
            CGSize size = v.bounds.size;
            if (CGSizeEqualToSize(size, kGlyphSize)) views.placeholder = (UIImageView *)v;
            if (size.width >= SGNativeCoverMinWidth && size.width >= views.imageSize.width) {
                views.image = (UIImageView *)v;
                views.imageSize = size;
            }
        }
    });
    return views;
}

static BOOL matches(UIView *view, UIView *root, CGSize size) {
    return [view isDescendantOfView:root] && CGSizeEqualToSize(view.bounds.size, size);
}

UIImageView *SGNativeCoverImage(UIView *root) {
    SGNativeCoverViews *views = cachedCover(root);
    UIImageView *image = views.image;
    if (matches(image, root, views.imageSize)) return image;
    return scanCover(root).image;
}

UIImage *SGNativeArtwork(UIView *cell, BOOL *missing) {
    SGNativeCoverViews *views = cachedCover(cell);
    if (!matches(views.image, cell, views.imageSize) ||
        (!views.image.image && !matches(views.placeholder, cell, kGlyphSize))) views = scanCover(cell);
    UIImage *image = views.image.image;
    UIImageView *glyph = views.placeholder;
    *missing = !image && glyph.image;
    if (*missing) {
        for (UIView *v = glyph; v; v = v.superview) {
            if (v.hidden || v.alpha == 0) { *missing = NO; break; }
            if (v == cell) break;
        }
    }
    return image;
}

UIView *SGNativeCoverTilt(UIView *cell) {
    SGNativeCoverViews *views = cachedCover(cell);
    if (!matches(views.tilt, cell, views.tiltSize)) views = scanCover(cell);
    return views.tilt;
}
