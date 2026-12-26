#import <UIKit/UIKit.h>

@class SPTPlayerTrack;
void SGRBarMotionStop(void);
static inline CGFloat SGRBarDisplayedRadius(UIView *artwork) {
    return artwork.layer.cornerRadius * fabs(artwork.transform.a);
}
UIView *SGRBarPreviewText(SPTPlayerTrack *track, UIScrollView *pager, CGFloat pageX);
typedef struct { NSString *title, *artists; } SGRBarLabels;
SGRBarLabels SGRBarRenderedLabels(UIScrollView *pager);
SGRBarLabels SGRBarTrackLabels(SPTPlayerTrack *track);
UIView *SGRBarLeavingText(UIScrollView *pager, SGRBarLabels labels);
BOOL SGRBarShowsPreview(UIScrollView *pager, UIView *preview);

@interface SGRBarSwipe : NSObject
@property(nonatomic, readonly) UIView *preview;
@property(nonatomic, readonly) UIView *metadataPreview;
- (void)followPager:(UIScrollView *)pager artwork:(UIView *)artwork;
- (void)trackChanged:(SPTPlayerTrack *)track visible:(BOOL)visible;
- (void)refreshArtwork;
- (void)refreshCredits;
- (void)reset;
@end

typedef NS_ENUM(NSInteger, SGRBarCoverOwnership) {
    SGRBarCoverUntagged,
    SGRBarCoverMismatch,
    SGRBarCoverOwned,
    SGRBarCoverAwaitingKeys,
};

@interface SGRBarSwipe (NativeArtwork)
- (SGRBarCoverOwnership)ownershipOf:(UIImageView *)host forTrack:(SPTPlayerTrack *)track;
@end
