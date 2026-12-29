#import "Core/SGCore.h"
#import "Native/Declutter/Declutter.h"

static char kClippingKey;

void SGNativeRestoreClipping(UIView *cell) {
    if (!objc_getAssociatedObject(cell, &kClippingKey)) return;
    cell.clipsToBounds = NO;
    objc_setAssociatedObject(cell, &kClippingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

UICollectionViewLayoutAttributes *SGNativeFitCell(UIView *cell, UICollectionViewLayoutAttributes *result, BOOL collapse) {
    if (!collapse) {
        SGNativeRestoreClipping(cell);
        return result;
    }
    if (!cell.clipsToBounds) {
        objc_setAssociatedObject(cell, &kClippingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        cell.clipsToBounds = YES;
    }
    UICollectionViewLayoutAttributes *collapsed = [result copy];
    collapsed.size = CGSizeMake(result.size.width, 0);
    return collapsed;
}

static BOOL namesPage(UICollectionViewCell *cell, NSString *name) {
    return SGClassNamed(cell.subviews.firstObject.class, name) || SGClassNamed(cell.contentView.subviews.firstObject.class, name);
}

static BOOL collapseCell(UICollectionViewCell *cell, NSIndexPath *path) {
    SGNativeMarkerFilter filter = NULL;
    if (SGNativeHomeFilter && namesPage(cell, @"Home_EvoPageImpl")) filter = SGNativeHomeFilter;
    else if (SGNativePlayerFilter && namesPage(cell, @"NowPlaying_ScrollAPI")) filter = SGNativePlayerFilter;
    if (!filter && !SGNativeAlbumFilter && !SGNativeArtistFilter) return NO;
    BOOL nested;
    SGNativeListPage page;
    UICollectionView *list = SGNativeOuterList(cell, &nested, filter ? NULL : &page);
    if (nested) return NO;
    if (filter) return filter(cell);
    if (page == SGNativeAlbum) return SGNativeAlbumFilter && SGNativeAlbumFilter(cell, list, path);
    return (page == SGNativeArtist || !list) && SGNativeArtistFilter && SGNativeArtistFilter(cell, list, path);
}

%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    return SGNativeFitCell(cell, result, collapseCell(cell, attributes.indexPath));
}
- (void)prepareForReuse {
    SGNativeRestoreClipping((UIView *)self);
    %orig;
}
%end

%ctor {
    if (!SGNativeUI()) return;
    %init;
    SGRequireClasses(@[@"_TtC12Element_List18CollectionViewCell"]);
}
