#import "SGRLogoMotion.h"
#import "SGRHeaderInfo.h"
#import "SGRHeaderClip.h"
#import "SGRMotionBudget.h"
#import "SGRRestyle.h"
#import "SGRTokens.h"
#import "Redesigned/Player/Player.h"
#import "Shared/AnimatedArtwork/SGArtistLogoMedia.h"
#import <objc/runtime.h>

static char kMotionKey, kScrollContext;

@interface SGRLogoMotion : NSObject
@property (nonatomic, weak) SGRHeaderInfo *info;
@property (nonatomic) SGRLogoFrames *frames;
@property (nonatomic, copy) UIImage *(^render)(UIImage *);
- (void)attach;
- (void)stop;
@end

@implementation SGRLogoMotion {
    NSHashTable *_scrolls;
    SGRHeaderPage *_page;
    UIImage *_still;
    NSUInteger _next, _run;
    BOOL _moving;
}

- (void)attach {
    UIImageView *picture = _info.titleImageView;
    _still = picture.image;
    _scrolls = [NSHashTable weakObjectsHashTable];
    __weak SGRLogoMotion *weak = self;
    _page = [[SGRHeaderPage alloc] initWithRefresh:^{ [weak update]; }];
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification,
            NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification,
            UIAccessibilityReduceMotionStatusDidChangeNotification,
            SGRControllersDidMoveNotification, SGRPlayerVisibilityDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateSoon) name:name object:nil];
    }
    SGRObserveSceneChanges(self, @selector(updateSoon));
    SGRObserveVisibilityForKey(picture, &kMotionKey, ^{ [weak update]; });
    _info.barCutMoved = ^{ [weak update]; };
    _info.titleImagePlaced = ^(UIView *room, UIImageView *image) { [weak update]; };
    [self update];
}

- (void)stop {
    _moving = NO;
    _run++;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    SGRBindViewportScrolls(nil, _scrolls, self, &kScrollContext);
    SGRHeaderInfo *info = _info;
    if (info) {
        SGRObserveVisibilityForKey(info.titleImageView, &kMotionKey, nil);
        info.titleImagePlaced = nil;
        info.barCutMoved = nil;
        info.titleImageView.image = _still;
        _info = nil;
    }
}

- (void)dealloc {
    [self stop];
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kScrollContext) [self update];
    else [super observeValueForKeyPath:path ofObject:object change:change context:context];
}

- (void)updateSoon {
    __weak SGRLogoMotion *weak = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weak update]; });
}

- (void)update {
    SGRHeaderInfo *info = _info;
    UIImageView *picture = info.titleImageView;
    if (!picture) return;
    SGRBindViewportScrolls(picture, _scrolls, self, &kScrollContext);
    [_page bindHeader:picture];
    BOOL visible = picture.window && SGRViewInViewport(picture, SGRSettledPlayerRect(picture.window));
    UIResponder *owner = picture;
    while (owner && ![owner isKindOfClass:UIViewController.class]) owner = owner.nextResponder;
    UIViewController *presented = ((UIViewController *)owner).presentedViewController;
    BOOL reduced = SGRReduceMotion();
    BOOL may = !reduced && !SGRMotionHeldForPowerOrHeat() &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        !SGRSceneBackgrounded(picture.window) && !presented && [_page visibleInViewport:visible] &&
        ![info barCutsAway:[picture convertRect:picture.bounds toView:info]];
    if (reduced && picture.image.CGImage != _still.CGImage)
        picture.image = [_still imageWithRenderingMode:picture.image.renderingMode];
    if (may == _moving) return;
    _moving = may;
    _run++;
    if (may) [self drawNextFor:CACurrentMediaTime()];
}

- (void)drawNextFor:(CFTimeInterval)due {
    SGRLogoFrames *frames = _frames;
    UIImage *(^render)(UIImage *) = _render;
    NSUInteger run = _run, next = _next;
    __weak SGRLogoMotion *weak = self;
    SGArtistLogoPerformMedia(^{
        UIImage *frame = [frames frameAt:next];
        UIImage *image = frame ? render(frame) : nil;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(0, due - CACurrentMediaTime()) * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            SGRLogoMotion *motion = weak;
            if (!motion || run != motion->_run) return;
            if (!image) {
                motion.info.titleImageView.image = motion->_still;
                return;
            }
            UIImageView *picture = motion.info.titleImageView;
            picture.image = [image imageWithRenderingMode:picture.image.renderingMode];
            motion->_next = (next + 1) % frames.delays.count;
            [motion drawNextFor:CACurrentMediaTime() + frames.delays[next].doubleValue];
        });
    });
}
@end

void SGRStopLogo(SGRHeaderInfo *info) {
    SGRLogoMotion *motion = objc_getAssociatedObject(info, SGRLogoMotionKey());
    [motion stop];
    objc_setAssociatedObject(info, SGRLogoMotionKey(), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    info.titleImageScale = 1;
    info.titleImagePlace = 0;
}

void SGRPlayLogo(SGRHeaderInfo *info, SGRLogoLook *look, SGArtworkDesign design,
                 SGArtistLogoAdjustments adjustments, UIColor *accent) {
    info.titleImageScale = look ? look.size : 1;
    info.titleImagePlace = look.place;
    if (!info || look.frames.delays.count < 2) return;
    SGRLogoMotion *motion = [SGRLogoMotion new];
    objc_setAssociatedObject(info, SGRLogoMotionKey(), motion, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    motion.info = info;
    motion.frames = look.frames;
    SGRLogoLook *snapshot = [SGRLogoLook new];
    snapshot.trim = look.trim;
    snapshot.frames = look.frames;
    snapshot.color = look.color;
    motion.render = ^UIImage *(UIImage *frame) {
        SGArtistLogoAdjustments draft = adjustments;
        CGRect ink = snapshot.frames.ink;
        return SGRLogoRender(frame, snapshot, design, &ink, &draft, accent);
    };
    [motion attach];
}
