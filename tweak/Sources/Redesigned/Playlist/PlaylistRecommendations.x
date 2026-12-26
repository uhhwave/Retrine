#import "Core/SGCore.h"
#import "Playlist.h"

@interface SGRPlaylistRecommendations : NSObject
+ (BOOL)isExtender:(NSInteger)section inList:(UICollectionView *)list;
@end

static Class listLayout;
static BOOL estimatingTracks;

// ListLayout also asks its section provider for estimates outside prepareLayout on a reload.
%hook NSCollectionLayoutDimension
+ (instancetype)estimatedDimension:(CGFloat)dimension {
    static const CGFloat kSpotifyRowEstimate = 64;
    if (NSThread.isMainThread && estimatingTracks && dimension == kSpotifyRowEstimate) return %orig(SGRPlaylistTrackHeight);
    return %orig;
}
%end

static BOOL hiddenSection(UICollectionView *list, NSInteger section) {
    return list && SGHidden(SGRKeyPlaylistHideRecommendations) &&
        [SGRPlaylistRecommendations isExtender:section inList:list];
}

// ListLayout calls this superclass initializer. Closing the section here keeps the
// extender's estimates out of contentSize even before its first cell is requested.
%hook UICollectionViewCompositionalLayout
- (instancetype)initWithSectionProvider:(UICollectionViewCompositionalLayoutSectionProvider)provider {
    if (object_getClass(self) != listLayout || !provider) return %orig;
    __block __weak UICollectionViewCompositionalLayout *layout;
    UICollectionViewCompositionalLayoutSectionProvider wrapped =
    ^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> environment) {
        UICollectionView *list = layout.collectionView;
        BOOL extender = list && [SGRPlaylistRecommendations isExtender:section inList:list];
        if (!extender || !SGHidden(SGRKeyPlaylistHideRecommendations)) {
            BOOL previous = estimatingTracks;
            estimatingTracks = !extender && SGRPlaylistHeaderOf(list) &&
                !UIContentSizeCategoryIsAccessibilityCategory(list.traitCollection.preferredContentSizeCategory);
            NSCollectionLayoutSection *result = provider(section, environment);
            estimatingTracks = previous;
            return result;
        }
        NSCollectionLayoutSize *size = [NSCollectionLayoutSize
            sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
            heightDimension:[NSCollectionLayoutDimension absoluteDimension:0]];
        return [NSCollectionLayoutSection sectionWithGroup:
            [NSCollectionLayoutGroup verticalGroupWithLayoutSize:size subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]]];
    };
    UICollectionViewCompositionalLayout *made = %orig(wrapped);
    layout = made;
    return made;
}
%end

%hook _TtC24ListUXPlatform_LayoutKit10ListLayout
- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewLayoutAttributes *attributes = %orig;
    if (attributes) return attributes;
    // Diffable updates can ask for a valid item omitted by a zero-height group.
    UICollectionView *list = ((UICollectionViewLayout *)self).collectionView;
    if (path.section >= list.numberOfSections || path.item >= [list numberOfItemsInSection:path.section] ||
        !hiddenSection(list, path.section)) return nil;
    attributes = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:path];
    attributes.frame = CGRectMake(0, 0, list.bounds.size.width, 0);
    attributes.hidden = YES;
    return attributes;
}
%end

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    static char preferenceKey;
    BOOL hidden = SGHidden(SGRKeyPlaylistHideRecommendations);
    NSNumber *previous = objc_getAssociatedObject(self, &preferenceKey);
    objc_setAssociatedObject(self, &preferenceKey, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (previous && previous.boolValue != hidden) {
        UIView *page = ((UIViewController *)self).viewIfLoaded;
        UICollectionView *list = (id)SGFirstView(page, ^BOOL(UIView *view) {
            return [view.accessibilityIdentifier isEqual:SGRPlaylistListIdentifier];
        });
        [list reloadData];
    }
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    listLayout = NSClassFromString(@"_TtC24ListUXPlatform_LayoutKit10ListLayout");
    if ([listLayout isSubclassOfClass:UICollectionViewCompositionalLayout.class]) %init;
}
