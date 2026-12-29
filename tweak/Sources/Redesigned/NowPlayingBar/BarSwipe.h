#import <UIKit/UIKit.h>

@class SPTPlayerTrack;
void SGRBarMotionStop(void);
void SGRBarRestoreArtworkShape(UIView *artwork);
static inline CGFloat SGRBarDisplayedRadius(UIView *artwork) {
    return artwork.layer.cornerRadius * fabs(artwork.transform.a);
}
UIView *SGRBarPreviewText(SPTPlayerTrack *track, UIScrollView *pager, CGFloat pageX);
CGRect SGRBarTextFrame(UIScrollView *pager, CGFloat pageX);
BOOL SGRBarSyncPreview(UIView *preview, UIScrollView *pager, CGFloat pageX, SPTPlayerTrack *track);
typedef struct { NSString *title, *artists; } SGRBarLabels;
SGRBarLabels SGRBarRenderedLabels(UIScrollView *pager, SPTPlayerTrack *track);
SGRBarLabels SGRBarTrackLabels(SPTPlayerTrack *track);
UIView *SGRBarLeavingText(UIScrollView *pager, SGRBarLabels labels);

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
    SGRBarCoverAwaitingImage,
};

@interface SGRBarSwipe (NativeArtwork)
- (SGRBarCoverOwnership)ownershipOf:(UIImageView *)host forTrack:(SPTPlayerTrack *)track;
@end
