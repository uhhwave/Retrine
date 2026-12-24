#import <UIKit/UIKit.h>

@class SGTrackSearchResults;

@interface SGLikedSelection : NSObject
@property (nonatomic, weak) SGTrackSearchResults *panel;
@property (nonatomic, strong) UIBarButtonItem *searchButton;
@property (nonatomic, readonly) BOOL selecting;
- (void)installAlbum:(NSString *)uri list:(UICollectionView *)list page:(UIViewController *)page;
- (void)uninstall;
- (void)begin;
- (void)cancel;
- (void)refresh;
- (void)matchesChanged;
- (void)markCell:(UIView *)cell uri:(NSString *)uri;
@end
