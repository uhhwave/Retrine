#import "Core/SGCore.h"
#import "SGRKit.h"
#import "SGRRefit.h"
#import "SGRStretchHero.h"

// Element_List can rebuild all estimates as a lazy section arrives. Re-submit the measurements
// before UIKit chooses its scroll anchor, not after PCFF has propagated the new offset to its overlay.
@interface SGRPageRowSizes ()
@property (nonatomic, strong) NSMutableDictionary<NSIndexPath *, NSNumber *> *fittedChanges;
@property (nonatomic) BOOL awaitingUpdates;
@end
@implementation SGRPageRowSizes @end

static BOOL pageList(UICollectionView *list, UICollectionViewCell *cell) {
    if ([list.accessibilityIdentifier isEqual:@"Releases.Page.CollectionView"]) return YES;
    if (SGClassNamed(cell.contentView.subviews.firstObject.class, @"ArtistsDNAPageStructuredData")) {
        for (UIResponder *r = list.nextResponder; r; r = r.nextResponder) {
            if ([r isKindOfClass:UIViewController.class])
                return SGClassNamed(r.class, @"SongDNAPages_ArtistsDNAPageImpl.BlendViewController");
        }
        return NO;
    }
    if (!SGClassNamed(list.superview.class, @"CreativeWorkTemplateListView")) return NO;
    for (UIView *v = list.superview; v; v = v.superview) {
        if ([v.accessibilityIdentifier isEqual:@"creator-page"]) return YES;
        if ([v.accessibilityIdentifier isEqual:@"CreativeWorkPlatform.CreativeWorkTemplateView"]) {
            Class content = cell.contentView.subviews.firstObject.class;
            return SGClassNamed(content, @"RetrievalListStructuredData") || SGClassNamed(content, @"Album_PageImpl20FooterStructuredData");
        }
    }
    return NO;
}

%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attrs {
    CGFloat originalHeight = attrs.size.height;
    UICollectionViewLayoutAttributes *next = %orig;
    UIView *parent = ((UIView *)self).superview;
    while (parent && ![parent isKindOfClass:UICollectionView.class]) parent = parent.superview;
    UICollectionView *list = (id)parent;
    UICollectionViewLayout *layout = list.collectionViewLayout;
    if (next.indexPath && [layout isKindOfClass:UICollectionViewCompositionalLayout.class] && pageList(list, (id)self)) {
        SGRPageRowSizes *rows = SGRPageMeasurements(layout);
        if (!rows) {
            rows = [SGRPageRowSizes new];
            rows.sgr_pageRowHeights = [NSMutableDictionary dictionary];
            rows.fittedChanges = [NSMutableDictionary dictionary];
            rows.width = list.bounds.size.width;
            rows.category = list.traitCollection.preferredContentSizeCategory;
            objc_setAssociatedObject(layout, @selector(sgr_pageRowHeights), rows, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!rows.preparing) {
            // UIKit can fit the same row twice against the same estimate before one invalidation.
            rows.fittedChanges[next.indexPath] = @(next.size.height - originalHeight);
            rows.sgr_pageRowHeights[next.indexPath] = @(next.size.height);
        }
    }
    return next;
}
%end

%hook UICollectionViewCompositionalLayout
- (void)invalidateLayoutWithContext:(UICollectionViewLayoutInvalidationContext *)context {
    UICollectionViewLayout *layout = (id)self;
    SGRPageRowSizes *rows = SGRPageMeasurements(layout);
    if (rows && !rows.preparing) {
        // A counts invalidation can prepare the new layout before UIKit supplies the index changes.
        if (rows.updateRows && context.invalidateDataSourceCounts) rows.awaitingUpdates = YES;
        // UIKit applies fitted sizes before invalidating. A rebuild can later move the end by
        // exactly the same amount, so only acknowledge changes already applied at this boundary.
        CGFloat fitted = 0;
        for (NSIndexPath *path in rows.fittedChanges) fitted += rows.fittedChanges[path].doubleValue;
        [rows.fittedChanges removeAllObjects];
        if (fitted && !context.invalidateEverything && !context.invalidateDataSourceCounts) {
            CGFloat height = layout.collectionViewContentSize.height;
            CGFloat scale = layout.collectionView.traitCollection.displayScale;
            if (scale > 0 && round(height * scale) == round((rows.contentHeight + fitted) * scale))
                rows.contentHeight = height;
        }
    }
    %orig;
}
- (void)prepareLayout {
    %orig;
    UICollectionViewLayout *layout = (id)self;
    UICollectionView *list = layout.collectionView;
    SGRPageRowSizes *rows = SGRPageMeasurements(layout);
    if (!rows || rows.preparing || rows.awaitingUpdates) return;
    if (rows.width != list.bounds.size.width || ![rows.category isEqual:list.traitCollection.preferredContentSizeCategory]) {
        objc_setAssociatedObject(layout, @selector(sgr_pageRowHeights), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    [rows.fittedChanges removeAllObjects];
    if (rows.contentHeight == layout.collectionViewContentSize.height) return;
    rows.preparing = YES;
    for (NSIndexPath *path in rows.sgr_pageRowHeights) {
        if (path.section >= list.numberOfSections || path.item >= [list numberOfItemsInSection:path.section]) continue;
        SGRFitHeight(layout, path, rows.sgr_pageRowHeights[path].doubleValue);
    }
    rows.contentHeight = layout.collectionViewContentSize.height;
    rows.preparing = NO;
}
- (void)prepareForCollectionViewUpdates:(NSArray<UICollectionViewUpdateItem *> *)updates {
    SGRPageRowSizes *rows = SGRPageMeasurements((id)self);
    rows.awaitingUpdates = NO;
    NSMutableDictionary *heights = rows.sgr_pageRowHeights;
    if (heights && updates.count) {
        [rows.fittedChanges removeAllObjects];
        if (!rows.updateRows || !rows.updateRows(((UICollectionViewLayout *)self).collectionView, updates)) {
            NSIndexPath *first = SGRFirstChangedItem(updates);
            for (NSIndexPath *path in heights.allKeys)
                if (!first || [path compare:first] != NSOrderedAscending) [heights removeObjectForKey:path];
        }
    }
    %orig;
}
%end

%hook UICollectionView
- (void)reloadData {
    UICollectionViewLayout *layout = ((UICollectionView *)self).collectionViewLayout;
    if (SGRPageMeasurements(layout)) objc_setAssociatedObject(layout, @selector(sgr_pageRowHeights), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
}
%end

%group SGRPageIndicatorHook
%hook _UIScrollViewScrollIndicator
- (void)setFrame:(CGRect)frame {
    frame = SGRPageIndicatorFrame((UIView *)self, frame);
    %orig(frame);
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    Class indicator = NSClassFromString(@"_UIScrollViewScrollIndicator");
    if ([indicator isSubclassOfClass:UIView.class]) %init(SGRPageIndicatorHook);
}
