#import <UIKit/UIKit.h>

@interface SGLikedMark : UIControl
@property (nonatomic, copy, readonly) NSString *uri;
@property (nonatomic, strong, readonly) UIImageView *indicator;
- (void)bind:(NSString *)uri selected:(BOOL)selected;
@end

typedef NSDictionary<NSIndexPath *, NSString *> SGLikedRows;

NSString *SGLikedValidTrack(NSString *uri);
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
