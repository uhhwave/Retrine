// Library redesign: 4-way layout support (List, Compact, Grid, Small grid) for Your Library's
// compositional layout, plus live invalidation when layout or under-name settings change.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Library.h"

static const CGFloat kSmallGridGap = 10.0;
static const CGFloat kSmallGridRowGap = 12.0;

static NSHashTable<UICollectionViewLayout *> *sg_layouts;
static NSHashTable<UICollectionView *> *sg_collections;

static BOOL isPinsSection(NSCollectionLayoutSection *section) {
    return section.contentInsetsReference != UIContentInsetsReferenceSafeArea &&
           section.interGroupSpacing > 0 &&
           section.contentInsets.bottom > 0 &&
           section.boundarySupplementaryItems.count > 0;
}

// Spotify's grid sections carry horizontal side insets (>= 8pt); list sections span edge-to-edge (0 inset).
static BOOL isGridItemsSection(NSCollectionLayoutSection *section) {
    if (!section) return NO;
    if (section.orthogonalScrollingBehavior != UICollectionLayoutSectionOrthogonalScrollingBehaviorNone) return NO;
    if (isPinsSection(section)) return NO;
    return section.contentInsets.leading >= 8.0 && section.contentInsets.trailing >= 8.0;
}

static NSCollectionLayoutSection *smallGridSection(NSCollectionLayoutSection *original,
                                                   id<NSCollectionLayoutEnvironment> environment) {
    CGFloat width = environment.container.effectiveContentSize.width;
    if (width < 1) width = environment.container.contentSize.width;
    NSInteger cols = SGRLibrarySmallGridColumns(width);
    UIFont *titleFont = SGCategoryCappedFont(UIFontTextStyleCaption1, UIFontWeightSemibold,
                                             UIContentSizeCategoryExtraExtraExtraLarge);
    BOOL showsMeta = SGRLibraryUnderNameStored() != SGRLibraryUnderNameNothing;
    CGSize estimated = SGRLibrarySmallGridItemSize(width, titleFont.lineHeight, showsMeta);

    NSCollectionLayoutSize *itemSize = [NSCollectionLayoutSize
        sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0 / (CGFloat)cols]
               heightDimension:[NSCollectionLayoutDimension estimatedDimension:estimated.height]];
    NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:itemSize];

    NSCollectionLayoutSize *groupSize = [NSCollectionLayoutSize
        sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0]
               heightDimension:[NSCollectionLayoutDimension estimatedDimension:estimated.height]];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:groupSize
                                                                           repeatingSubitem:item
                                                                                      count:cols];
    group.interItemSpacing = [NSCollectionLayoutSpacing fixedSpacing:kSmallGridGap];

    NSCollectionLayoutSection *section = [NSCollectionLayoutSection sectionWithGroup:group];
    section.interGroupSpacing = kSmallGridRowGap;
    section.contentInsets = NSDirectionalEdgeInsetsMake(original.contentInsets.top, SGRSideMargin,
                                                        original.contentInsets.bottom, SGRSideMargin);
    section.contentInsetsReference = original.contentInsetsReference;
    section.supplementaryContentInsetsReference = original.supplementaryContentInsetsReference;
    section.boundarySupplementaryItems = original.boundarySupplementaryItems;
    section.decorationItems = original.decorationItems;
    section.visibleItemsInvalidationHandler = original.visibleItemsInvalidationHandler;
    return section;
}

static void refreshLayoutsOnMain(void) {
    dispatch_block_t work = ^{
        for (UICollectionViewLayout *layout in sg_layouts.allObjects) {
            [layout invalidateLayout];
        }
        for (UICollectionView *list in sg_collections.allObjects) {
            [list.collectionViewLayout invalidateLayout];
            for (UICollectionViewCell *cell in list.visibleCells) {
                [cell setNeedsLayout];
            }
            [list setNeedsLayout];
            [SGRLibraryPageAbove(list) setNeedsLayout];
        }
    };
    if (NSThread.isMainThread) work();
    else dispatch_async(dispatch_get_main_queue(), work);
}

%hook _TtC28YourLibrary_YourLibraryXImpl30YourLibraryCompositionalLayout
- (id)initWithSectionProvider:(UICollectionViewCompositionalLayoutSectionProvider)provider configuration:(id)configuration {
    id result = %orig(^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> environment) {
        NSCollectionLayoutSection *made = provider(section, environment);
        if (SGRLibraryLayoutStored() == SGRLibraryLayoutSmallGrid && isGridItemsSection(made)) {
            return smallGridSection(made, environment);
        }
        return made;
    }, configuration);
    if (result) [sg_layouts addObject:result];
    return result;
}
%end

%hook _TtC21YourLibrary_CommonKit25YourLibraryCollectionView
- (void)didMoveToWindow {
    %orig;
    UICollectionView *list = (UICollectionView *)self;
    if (list.window) [sg_collections addObject:list];
    else [sg_collections removeObject:list];
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    sg_layouts = [NSHashTable weakObjectsHashTable];
    sg_collections = [NSHashTable weakObjectsHashTable];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRLibraryLayoutDidChangeNotification
                                                    object:nil
                                                     queue:nil
                                                usingBlock:^(NSNotification *note) {
        refreshLayoutsOnMain();
    }];
    %init;
}
