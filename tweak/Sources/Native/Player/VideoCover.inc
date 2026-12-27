#import "Core/SGViewTree.h"
#import "Core/SGRuntime.h"
#import "NowPlaying.h"
#import "Shared/CustomVideo/CustomVideo.h"

@interface SGNativeVideoCover : UIView
@end

@implementation SGNativeVideoCover {
    NSPointerArray *_ancestors;
}

static char visibilityContext;

- (void)didMoveToWindow {
    [super didMoveToWindow];
    for (UIView *view in _ancestors.allObjects) {
        [view removeObserver:self forKeyPath:@"hidden" context:&visibilityContext];
        [view removeObserver:self forKeyPath:@"alpha" context:&visibilityContext];
        if ([view isKindOfClass:UIScrollView.class]) [view removeObserver:self forKeyPath:@"contentOffset" context:&visibilityContext];
    }
    _ancestors = [NSPointerArray weakObjectsPointerArray];
    if (self.window) {
        for (UIView *view = self.superview; view; view = view.superview) {
            [_ancestors addPointer:(__bridge void *)view];
            [view addObserver:self forKeyPath:@"hidden" options:0 context:&visibilityContext];
            [view addObserver:self forKeyPath:@"alpha" options:0 context:&visibilityContext];
            if ([view isKindOfClass:UIScrollView.class]) [view addObserver:self forKeyPath:@"contentOffset" options:0 context:&visibilityContext];
        }
    }
    // A window change can be caused by attaching this very cover during playback refresh.
    dispatch_async(dispatch_get_main_queue(), ^{ [SGCustomVideos() refresh]; });
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &visibilityContext) [SGCustomVideos() refresh];
    else [super observeValueForKeyPath:path ofObject:object change:change context:context];
}
@end

static UIView *nativeCover(UIScrollView *list, CGFloat radius) {
    if (!list.window) return nil;
    Class tiltClass = SGClassOnce(NSClassFromString(@"_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView"));
    for (UIView *cell in list.subviews) {
        if (round(CGRectGetMidX(cell.frame)) != round(CGRectGetMidX(list.bounds))) continue;
        __block UIView *tilt;
        SGForEachView(cell, ^(UIView *v) {
            if ([v isKindOfClass:tiltClass] && SGInPlayerCover(v)) tilt = v;
        });
        if (!tilt || CGRectIsEmpty(tilt.bounds)) continue;
        static __weak SGNativeVideoCover *active;
        SGNativeVideoCover *cover = active;
        if (cover.superview != tilt) {
            [cover removeFromSuperview];
            cover = [[SGNativeVideoCover alloc] initWithFrame:tilt.bounds];
            active = cover;
            cover.userInteractionEnabled = NO;
            cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            cover.clipsToBounds = YES;
            cover.layer.cornerCurve = kCACornerCurveContinuous;
            [tilt addSubview:cover];
        }
        cover.layer.cornerRadius = radius ?: tilt.layer.cornerRadius;
        CGRect visible = [tilt convertRect:tilt.bounds toView:list.window];
        for (UIView *v = tilt; v; v = v.superview) {
            if (v.hidden || v.alpha == 0) return nil;
            if (v.clipsToBounds || v == list.window) visible = CGRectIntersection(visible, [v convertRect:v.bounds toView:list.window]);
        }
        return CGRectIsEmpty(visible) ? nil : cover;
    }
    return nil;
}

static void placeNativeVideo(UIScrollView *list, CGFloat radius) {
    static __weak UIScrollView *current;
    static CGFloat corners;
    if (!list.window) return;
    if (current != list || corners != radius) {
        current = list;
        corners = radius;
        [SGCustomVideos() useCover:^UIView *{ return nativeCover(current, corners); } motionChanged:nil];
    } else [SGCustomVideos() refresh];
}
