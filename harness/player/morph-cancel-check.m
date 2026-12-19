#import <UIKit/UIKit.h>
#import "Redesigned/Player/PlayerCoverCD.h"
#import "Shared/WireGuard/SGWGABI.h"
#import "../harness-fail.h"

@interface SGRMorphAttachment : UIView
@property(nonatomic,copy) dispatch_block_t retired;
@end
@interface CoverOwner : NSObject
@property(nonatomic,readonly) UIColor *fieldColor;
- (void)claim:(id)owner active:(BOOL)active;
@end
static UIImageView *sleeve;
static const CGFloat SGRRadiusArtwork = 12;
static NSString *const SGRNowPlayingArtworkDidChangeNotification = @"harness.art";
static CGFloat SGRPlayerCoverScale(void) { return 0.73; }
static CGRect SGRPlayerCoverFrameIn(UIView *host) { return [host convertRect:sleeve.bounds fromView:sleeve]; }
static CGRect SGRNowPlayingCardFrameIn(UIView *host, CGFloat *radius) {
    *radius = 25;
    return CGRectMake(12, 720, 369, 58);
}
static CGRect SGRNowPlayingArtworkFrameIn(UIView *host, CGFloat *radius) {
    *radius = 6;
    return CGRectMake(24, 728, 42, 42);
}
void SGAlbumCoverMarkOwnedImageView(UIImageView *view) {}
#define SGRPlayerCoverCDFrameIn(host, phase) CGRectNull
#define SGRPlayerCoverHidden() NO
#define SGRPlayerSetCoverHidden(hiddenValue) sleeve.hidden = (hiddenValue)
#define SGRNowPlayingArtwork(owner, identity) sleeve.image
#define SGRPlayerBackdropShowing() YES
#define SGRPlayerField() ((CoverOwner *)nil)
#define SGRNowPlayingCardSource(glass) nil
#define SGRInlineGlassSource(shift) nil
#define SGRCopyBarGlass(glass) nil
#define SGRExtraCovers() ((CoverOwner *)nil)
#define SGRSyncCompactStandIns(transition, bar, glass)
#define SGBelowiOS26() NO
#define SGRRetireBarStandIn(view) ((void)0)
#define SGRRestoreInlineGlass() ((void)0)
#define SGShapeGlass(view, radius, dark)
#define SGLog(...) ((void)0)
#include "morph.inc"
#include "dismiss.inc"

@protocol DismissActions
@property(nonatomic) BOOL atTop;
@property(nonatomic, readonly) UIGestureRecognizerState received;
- (void)handleDismissPan:(UIPanGestureRecognizer *)pan;
- (void)scrollPanAction:(UIPanGestureRecognizer *)pan;
@end

@interface MorphContainer : UIView
@end
@implementation MorphContainer
- (UITraitCollection *)traitCollection {
    return [UITraitCollection traitCollectionWithDisplayScale:3];
}
@end

@interface DismissFixture : UIPanGestureRecognizer
@property(nonatomic) CGFloat distance, speed;
@property(nonatomic) UIGestureRecognizerState phase;
@end
@implementation DismissFixture
- (UIGestureRecognizerState)state { return self.phase; }
- (CGPoint)translationInView:(UIView *)view { return CGPointMake(0, self.distance); }
- (CGPoint)velocityInView:(UIView *)view { return CGPointMake(0, self.speed); }
@end

int main(void) { @autoreleasepool { @try {
    UIView *container = [[MorphContainer alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
    UIView *overlay = [[UIView alloc] initWithFrame:container.bounds];
    [container addSubview:overlay];
    DismissFixture *pan = [DismissFixture new];
    [overlay addGestureRecognizer:pan];
    installCompactDismiss();
    id<DismissActions> coordinator = [NSClassFromString(@"MainUI_TabBarUIImpl.CompactGestureCoordinator") new];
    pan.phase = UIGestureRecognizerStateEnded;
    pan.distance = 45;
    [coordinator handleDismissPan:pan];
    HARNESS_CHECK(coordinator.received == UIGestureRecognizerStateCancelled && pan.state == UIGestureRecognizerStateEnded);
    pan.speed = 900;
    [coordinator handleDismissPan:pan];
    HARNESS_CHECK(coordinator.received == UIGestureRecognizerStateEnded);
    pan.distance = 120;
    pan.speed = 0;
    [coordinator handleDismissPan:pan];
    HARNESS_CHECK(coordinator.received == UIGestureRecognizerStateEnded);
    UIGestureRecognizerState (^scroll)(CGFloat, CGFloat, CGFloat) = ^(CGFloat before, CGFloat travel, CGFloat speed) {
        pan.phase = UIGestureRecognizerStateBegan;
        pan.distance = 0;
        coordinator.atTop = NO;
        [coordinator scrollPanAction:pan];
        pan.phase = UIGestureRecognizerStateChanged;
        pan.speed = 100;
        pan.distance = before;
        [coordinator scrollPanAction:pan];
        coordinator.atTop = YES;
        [coordinator scrollPanAction:pan];
        pan.distance += travel;
        [coordinator scrollPanAction:pan];
        pan.phase = UIGestureRecognizerStateEnded;
        pan.speed = speed;
        [coordinator scrollPanAction:pan];
        return coordinator.received;
    };
    HARNESS_CHECK(scroll(0, 45, 0) == UIGestureRecognizerStateCancelled);
    HARNESS_CHECK(scroll(125, 45, 0) == UIGestureRecognizerStateCancelled);
    HARNESS_CHECK(scroll(125, 110, 0) == UIGestureRecognizerStateEnded);
    HARNESS_CHECK(scroll(125, 45, 600) == UIGestureRecognizerStateEnded);
    pan.phase = UIGestureRecognizerStateChanged;
    pan.distance = -45;
    pan.speed = -100;
    [coordinator scrollPanAction:pan];
    pan.phase = UIGestureRecognizerStateEnded;
    [coordinator scrollPanAction:pan];
    HARNESS_CHECK(coordinator.received == UIGestureRecognizerStateEnded);
    sleeve = [[UIImageView alloc] initWithFrame:CGRectMake(24, 150, 345, 345)];
    sleeve.image = [UIImage systemImageNamed:@"music.note"];
    sleeve.layer.cornerRadius = 12;
    sleeve.transform = CGAffineTransformMakeScale(0.73, 0.73);
    [overlay addSubview:sleeve];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(24, 550, 260, 24)];
    title.text = @"A long track title that is wider than its available space";
    [overlay addSubview:title];
    SGRMorphRoute *route = [SGRMorphRoute new];
    route.closing = route.drag = route.live = YES;
    SGRPlayerMorph *morph = [[SGRPlayerMorph alloc] initWithContainer:container overlay:overlay bar:nil route:route];
    [morph apply:0.45];
    UIView *flyer = container.subviews.lastObject;
    HARNESS_CHECK(sleeve.hidden && flyer.frame.size.width < 200);
    [morph apply:1];
    CGRect frame = flyer.frame;
    CGPoint leading = [title convertPoint:CGPointZero toView:container];
    HARNESS_CHECK(fabs(flyer.layer.cornerRadius - 8.76) < 0.001 && flyer.alpha == 1 && !flyer.hidden);
    [morph finish];
    HARNESS_CHECK(!sleeve.hidden && sleeve.superview == overlay && !flyer.superview);
    CGRect restored = SGRPlayerCoverFrameIn(container);
    CGFloat pixels = container.traitCollection.displayScale;
    CGAffineTransform raster = CGAffineTransformMakeScale(pixels, pixels);
    CGRect expected = CGRectMake(211, 589, 757, 757);
    HARNESS_CHECK(CGRectEqualToRect(CGRectIntegral(CGRectApplyAffineTransform(frame, raster)), expected));
    HARNESS_CHECK(CGRectEqualToRect(CGRectIntegral(CGRectApplyAffineTransform(restored, raster)), expected));
    HARNESS_CHECK(CGPointEqualToPoint(leading, CGPointMake(24, 550)) &&
                  CGPointEqualToPoint(leading, [title convertPoint:CGPointZero toView:container]));
    puts("PASS paused live dismiss cancellation: matching sleeve, corners and long-title origin");
    return 0;
} @catch (NSException *e) { HARNESS_FAIL(@"%@", e); } } }
