// Classification shared by the native pages; each page publishes its rule only while enabled.
#import <UIKit/UIKit.h>

typedef struct {
    __unsafe_unretained NSString *title, *key;
    BOOL prefix;
    BOOL suffix;
} SGNativeSectionRule;

typedef struct {
    __unsafe_unretained NSString *marker, *key;
} SGNativeMarkerRule;

unsigned SGNativeSectionMask(const SGNativeSectionRule *rules, size_t count);
BOOL SGNativeSectionHidden(NSString *title, const SGNativeSectionRule *rules, size_t count, unsigned mask);
void SGNativeForgetList(UICollectionView *list);
void SGNativeForgetItems(UICollectionView *list, NSArray<NSIndexPath *> *paths, BOOL shiftsFollowingItems);
void SGNativeForgetItemRange(UICollectionView *list, NSInteger section, NSRange range);
void SGNativeForgetSections(UICollectionView *list, NSIndexSet *sections);
void SGNativeForgetSectionsFrom(UICollectionView *list, NSUInteger first);
typedef NS_ENUM(unsigned, SGNativeListPage) { SGNativeOther, SGNativeAlbum, SGNativeArtist };
NSString *SGNativeRecordHeading(UICollectionView *list, SGNativeListPage page, NSIndexPath *path, NSString *title);
#define SGNativeAlbumIdentifier @"CreativeWorkPlatform.CreativeWorkTemplateView"
#define SGNativeArtistIdentifier @"creator-page"
UICollectionView *SGNativeOuterList(UIView *cell, BOOL *nested, SGNativeListPage *page);
unsigned SGNativeMarkerMask(const SGNativeMarkerRule *rules, size_t count);
NSString *SGNativeHiddenMarkerIn(UIView *cell, const SGNativeMarkerRule *rules, size_t count, unsigned mask);

@class UICollectionViewCell, UICollectionViewLayoutAttributes;
typedef BOOL (*SGNativeSectionFilter)(UICollectionViewCell *, UICollectionView *, NSIndexPath *);
typedef BOOL (*SGNativeMarkerFilter)(UICollectionViewCell *);
extern SGNativeSectionFilter SGNativeAlbumFilter, SGNativeArtistFilter;
extern SGNativeMarkerFilter SGNativeHomeFilter, SGNativePlayerFilter;
UICollectionViewLayoutAttributes *SGNativeFitCell(UIView *cell, UICollectionViewLayoutAttributes *result, BOOL collapse);
void SGNativeRestoreClipping(UIView *cell);
