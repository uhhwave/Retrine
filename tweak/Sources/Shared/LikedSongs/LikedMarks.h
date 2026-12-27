#import <UIKit/UIKit.h>

@interface SGLikedMark : UIControl
@property (nonatomic, copy, readonly) NSString *uri;
@property (nonatomic, strong, readonly) UIImageView *indicator;
- (void)bind:(NSString *)uri selected:(BOOL)selected;
@end

typedef NSDictionary<NSIndexPath *, NSString *> SGLikedRows;
static NSString *const SGLikedSearchListID = @"SPTFreeTierPlaylistSearchTableView";

NSString *SGLikedValidTrack(NSString *uri);
BOOL SGLikedPlaylist(UIViewController *controller);
NSString *SGListRowURI(UIScrollView *list, UIView *cell, BOOL *disabled);
NSString *SGLikedTrackURI(UIScrollView *list, UIView *cell);
NSArray<NSString *> *SGLikedPlaylistURIs(UICollectionView *list, id controller, NSArray<NSString *> *visible);

@interface SGLikedMarks : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, strong, readonly) NSMutableOrderedSet<NSString *> *selected;
@property (nonatomic, copy) SGLikedRows *(^rows)(void);
@property (nonatomic, copy) dispatch_block_t changed;
- (instancetype)initWithList:(UIScrollView *)list;
- (void)detach;
- (BOOL)allSelected:(NSArray<NSString *> *)uris;
- (void)selectAll:(NSArray<NSString *> *)uris;
- (void)deselectAll;
- (void)restrictTo:(NSSet<NSString *> *)available;
@end
