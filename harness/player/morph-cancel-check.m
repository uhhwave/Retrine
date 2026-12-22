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
static NSString *const SGCurrentArtworkDidChange = @"harness.art";
static CGFloat SGRPlayerCoverScale(void) { return 0.73; }
static CGRect SGRPlayerCoverFrameIn(UIView *host) { return [host convertRect:sleeve.bounds fromView:sleeve]; }
static CGRect SGRPlayerOpeningCoverIn(UIView *host) { return CGRectNull; }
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
static UIImage *currentArtwork;
static UIView *barCard;
static __weak UIImageView *landed;
static void SGRPlayerLandOpeningCover(UIView *host) {
    UIImageView *picture = [[UIImageView alloc] initWithImage:currentArtwork];
    picture.frame = sleeve.frame;
    [host addSubview:picture];
    landed = picture;
}
static UIView *SGRNowPlayingCardSource(UIView **glass) {
    *glass = barCard;
    return barCard;
}
#define SGCurrentArtwork() currentArtwork
#define SGRPlayerBackdropShowing() YES
#define SGRPlayerField() ((CoverOwner *)nil)
#define SGRInlineGlassSource(shift) nil
#define SGRCopyBarGlass(glass) [UIView new]
#define SGRExtraCovers() ((CoverOwner *)nil)
#define SGRSyncCompactStandIns(transition, bar, glass)
#define SGBelowiOS26() NO
#define SGRRetireBarStandIn(view) ((void)0)
#define SGRRestoreInlineGlass() ((void)0)
#define SGShapeGlass(view, radius, dark)
#define SGLog(...) ((void)0)
static __weak UIView *expectedOverlay;
static __weak id retiredMorph;
static NSUInteger retirements;
void SGRPlayerFieldMorphChanged(id morph, BOOL active) {
    HARNESS_CHECK(!active && sleeve.superview == expectedOverlay && !expectedOverlay.layer.mask &&
                  CATransform3DIsIdentity(expectedOverlay.layer.sublayerTransform));
    retiredMorph = morph;
    retirements++;
}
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
    expectedOverlay = overlay;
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
    currentArtwork = sleeve.image;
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
    currentArtwork = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
    [morph apply:0.6];
    HARNESS_CHECK(!sleeve.hidden && !((UIImageView *)flyer).image);
    currentArtwork = [UIImage systemImageNamed:@"star.fill"];
    [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
    [morph apply:1];
    HARNESS_CHECK(sleeve.hidden && ((UIImageView *)flyer).image == currentArtwork);
    CGRect frame = flyer.frame;
    CGPoint leading = [title convertPoint:CGPointZero toView:container];
    HARNESS_CHECK(fabs(flyer.layer.cornerRadius - 8.76) < 0.001 && flyer.alpha == 1 && !flyer.hidden);
    [morph finish];
    [morph finish];
    HARNESS_CHECK(retiredMorph == morph && retirements == 1);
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

    barCard = [[UIView alloc] initWithFrame:CGRectMake(12, 720, 369, 58)];
    barCard.traitOverrides.displayScale = 3;
    [container insertSubview:barCard belowSubview:overlay];
    UIImage *placeholder = sleeve.image;
    UIImage *replacement = currentArtwork;
    NSArray *resting = container.subviews;
    NSArray *native = overlay.subviews;
    void (^open)(BOOL, BOOL) = ^(BOOL deliver, BOOL cancel) {
        currentArtwork = nil;
        SGRMorphRoute *opening = [SGRMorphRoute new];
        opening.opening = YES;
        SGRPlayerMorph *flight = [[SGRPlayerMorph alloc] initWithContainer:container overlay:overlay bar:nil route:opening];
        [flight apply:.25];
        UIImageView *art = (id)container.subviews.lastObject;
        UIView *thumbnail = nil;
        for (UIView *view in container.subviews)
            if (CGRectEqualToRect(view.frame, barCard.frame) && view != barCard) thumbnail = view.subviews.lastObject;
        HARNESS_CHECK(thumbnail && !thumbnail.hidden && !sleeve.hidden && sleeve.image == placeholder);
        HARNESS_CHECK(![flight fliesSleeve] && !art.image);
        if (deliver) {
            currentArtwork = replacement;
            [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
            [flight apply:.6];
            HARNESS_CHECK([flight fliesSleeve] && sleeve.hidden && thumbnail.hidden);
            HARNESS_CHECK(art.image == replacement && !art.hidden && art.alpha == 1 && art.bounds.size.width > 42);
            if (cancel) {
                currentArtwork = nil;
                [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
                HARNESS_CHECK(![flight fliesSleeve] && !sleeve.hidden && !thumbnail.hidden && !art.image);
                currentArtwork = replacement;
                [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
            }
        }
        [flight apply:1];
        [flight landOpeningCoverAtProgress:1 cancelled:cancel];
        NSUInteger before = retirements;
        [flight finish];
        HARNESS_CHECK(retiredMorph == flight && retirements == before + 1);
        HARNESS_CHECK(!sleeve.hidden && !overlay.layer.mask && [container.subviews isEqual:resting]);
        if (cancel) HARNESS_CHECK([overlay.subviews isEqual:native]);
        else {
            HARNESS_CHECK(landed.image == replacement && landed.superview == overlay && overlay.subviews.count == native.count + 1);
            [landed removeFromSuperview];
        }
        currentArtwork = placeholder;
        [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
        HARNESS_CHECK(!art.superview && art.image != placeholder && !sleeve.hidden);
    };
    open(NO, YES);
    open(YES, YES);
    open(YES, NO);
    puts("PASS opening without art: delayed sleeve lands once, cancellation and withdrawal restore native art");
    return 0;
} @catch (NSException *e) { HARNESS_FAIL(@"%@", e); } } }
