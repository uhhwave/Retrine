#import <UIKit/UIKit.h>

@class SPTPlayerTrack;
UIView *SGRBarPreviewText(SPTPlayerTrack *track, UIScrollView *pager, CGFloat pageX);

@interface SGRBarSwipe : NSObject
@property(nonatomic, readonly) UIView *preview;
@property(nonatomic, readonly) UIView *metadataPreview;
- (void)followPager:(UIScrollView *)pager artwork:(UIView *)artwork;
- (void)trackChanged:(SPTPlayerTrack *)track visible:(BOOL)visible;
- (void)refreshArtwork;
- (void)reset;
@end

typedef NS_ENUM(NSInteger, SGRBarCoverOwnership) {
    SGRBarCoverUntagged,
    SGRBarCoverMismatch,
    SGRBarCoverOwned,
};

@interface SGRBarSwipe (NativeArtwork)
- (SGRBarCoverOwnership)ownershipOf:(UIImageView *)host forTrack:(SPTPlayerTrack *)track;
@end
