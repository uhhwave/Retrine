#import <UIKit/UIKit.h>

#define SGKeyLikedPullSearch @"spotifyglass.likedSongs.pullSearch"

static const CGFloat SGTrackSearchPullDistance = 64;

static inline CGFloat SGSearchScrollDistance(UIScrollView *scroll) {
    return scroll ? scroll.contentOffset.y + scroll.adjustedContentInset.top : 0;
}

typedef BOOL (^SGAlbumTrackPlayback)(NSArray<NSString *> *uris, NSURL *selected);

@interface SGTrackSearchResults : UIView
@property (nonatomic, copy) dispatch_block_t cancelRequest;
@property (nonatomic, copy) NSArray<UIAction *> *(^albumMenu)(NSString *uri);
- (void)followAlbumOverlay:(UIScrollView *)overlay list:(UIScrollView *)list;
- (void)showOn:(UIView *)root playAlbumTrack:(SGAlbumTrackPlayback)play;
- (void)setTracks:(NSArray<NSString *> *)uris metadata:(NSDictionary<NSString *, NSArray<NSString *> *> *)metadata;
- (void)dismiss;
@end

@interface SGLikedSearch : NSObject
- (instancetype)initWithPage:(UIViewController *)page list:(UICollectionView *)list;
- (void)detach;
@end
