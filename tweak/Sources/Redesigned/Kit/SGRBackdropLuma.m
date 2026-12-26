#import "SGRBackdropLuma.h"
#import "Core/SGCore.h"
#import <objc/runtime.h>

typedef struct { double minimum, maximum; } SGRLumaBounds;
@interface NSObject (SGRLumaTracker)
- (instancetype)initWithTransitionBoundaries:(SGRLumaBounds)bounds delegate:(id)delegate frame:(CGRect)frame;
- (void)setPaused:(BOOL)paused;
- (void)unpauseAfterSeedingWithLumaLevel:(NSUInteger)level;
@end

static const NSUInteger kLight = 1, kDark = 2;
// White type on black stays below both boundaries; a bright cover behind the type does not.
static const SGRLumaBounds kBounds = {0.08, 0.12};
static const CGFloat kBlurReachPt = 14, kTrackerWidthPt = 50;
static const NSUInteger kMostTrackers = 8;
static char kWatchKey;

static Class trackerClass(void) {
    static Class tracker;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class cls = NSClassFromString(@"_UILumaTrackingBackdropView");
        if ([cls isSubclassOfClass:UIView.class] &&
            [cls instancesRespondToSelector:@selector(initWithTransitionBoundaries:delegate:frame:)] &&
            [cls instancesRespondToSelector:@selector(setPaused:)] &&
            [cls instancesRespondToSelector:@selector(unpauseAfterSeedingWithLumaLevel:)]) tracker = cls;
        else SGLog(@"bar glass: no luminance tracker, the bars stay dimmed");
    });
    return tracker;
}

@interface SGRLumaWatch : UIView
@property (nonatomic, weak) UIView *target;
@property (nonatomic) CGRect part;
@property (nonatomic, copy) void (^changed)(UIView *view);
@property (nonatomic) BOOL bright;
@end

@implementation SGRLumaWatch {
    NSMutableArray<UIView *> *_trackers;
    NSHashTable<UIView *> *_lit;
    NSArray<NSLayoutConstraint *> *_edges;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    _part = CGRectNull;
    _trackers = [NSMutableArray array];
    _lit = [NSHashTable weakObjectsHashTable];
    return self;
}

- (void)start:(UIView *)tracker {
    [(id)tracker setPaused:NO];
    [(id)tracker unpauseAfterSeedingWithLumaLevel:[_lit containsObject:tracker] ? kLight : kDark];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    for (UIView *tracker in _trackers) {
        if (self.window) [self start:tracker];
        else [(id)tracker setPaused:YES];
    }
}

- (void)report {
    BOOL bright = _lit.anyObject != nil;
    UIView *target = _target;
    if (bright == _bright || !target) return;
    _bright = bright;
    if (_changed) _changed(target);
}

- (void)backgroundLumaView:(UIView *)view didTransitionToLevel:(NSUInteger)level {
    if (view.superview != self) return;
    if (level == kLight) [_lit addObject:view];
    else [_lit removeObject:view];
    [self report];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    // A single cover under a long line of text would disappear in a whole-line mean.
    NSUInteger count = CGRectIsNull(_part) ? 1 : MIN(kMostTrackers, MAX(1, (NSUInteger)ceil(size.width / kTrackerWidthPt)));
    BOOL lost = NO;
    while (_trackers.count > count) {
        lost |= [_lit containsObject:_trackers.lastObject];
        [_lit removeObject:_trackers.lastObject];
        [_trackers.lastObject removeFromSuperview];
        [_trackers removeLastObject];
    }
    while (_trackers.count < count) {
        UIView *tracker = [[trackerClass() alloc] initWithTransitionBoundaries:kBounds delegate:self frame:CGRectZero];
        tracker.userInteractionEnabled = NO;
        [_trackers addObject:tracker];
        [self addSubview:tracker];
        if (self.window) [self start:tracker];
    }
    for (NSUInteger i = 0; i < count; i++) {
        CGRect frame = CGRectMake(size.width * i / count, 0, size.width / count, size.height);
        if (!CGRectEqualToRect(_trackers[i].frame, frame)) _trackers[i].frame = frame;
    }
    if (lost && ![_lit containsObject:_trackers.lastObject]) {
        [_lit addObject:_trackers.lastObject];
        [(id)_trackers.lastObject setPaused:YES];
        if (self.window) [self start:_trackers.lastObject];
    }
    [self report];
}

- (void)place {
    UIView *target = _target;
    CGRect part = CGRectIsNull(_part) ? target.bounds : CGRectInset(_part, -kBlurReachPt, -kBlurReachPt);
    // UIKit moves the platter again on each minimize pass. A constraint on it requests another pass forever.
    if (SGClassNamed(target.class, @"PlatterView")) {
        CGRect frame = [target convertRect:part toView:self.superview];
        if (!CGRectEqualToRect(self.frame, frame)) self.frame = frame;
        return;
    }
    self.translatesAutoresizingMaskIntoConstraints = NO;
    if (!_edges.firstObject.active) {
        _edges = @[[self.leftAnchor constraintEqualToAnchor:target.leftAnchor], [self.rightAnchor constraintEqualToAnchor:target.rightAnchor],
                   [self.topAnchor constraintEqualToAnchor:target.topAnchor], [self.bottomAnchor constraintEqualToAnchor:target.bottomAnchor]];
        [NSLayoutConstraint activateConstraints:_edges];
    }
    CGRect bounds = target.bounds;
    CGFloat offsets[] = {CGRectGetMinX(part) - CGRectGetMinX(bounds), CGRectGetMaxX(part) - CGRectGetMaxX(bounds),
                         CGRectGetMinY(part) - CGRectGetMinY(bounds), CGRectGetMaxY(part) - CGRectGetMaxY(bounds)};
    for (NSUInteger i = 0; i < 4; i++) if (_edges[i].constant != offsets[i]) _edges[i].constant = offsets[i];
}
@end

static SGRLumaWatch *watchOf(UIView *view) {
    SGRLumaWatch *watch = objc_getAssociatedObject(view, &kWatchKey);
    if (!watch) {
        watch = [SGRLumaWatch new];
        watch.target = view;
        objc_setAssociatedObject(view, &kWatchKey, watch, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return watch;
}

BOOL SGRBrightBehind(UIView *view, void (^changed)(UIView *view)) {
    if (!trackerClass()) return YES;
    SGRLumaWatch *watch = watchOf(view);
    watch.changed = changed;
    UIView *under = view;
    while ([under.superview isKindOfClass:UIVisualEffectView.class] ||
           [under.superview.superview isKindOfClass:UIVisualEffectView.class]) under = under.superview;
    UIView *host = under.superview;
    if (!host) return watch.bright;
    if (watch.superview != host) {
        for (UIView *old in host.subviews) {
            if ([old isKindOfClass:SGRLumaWatch.class] && ![((SGRLumaWatch *)old).target isDescendantOfView:host]) [old removeFromSuperview];
        }
        [host insertSubview:watch belowSubview:under];
    }
    // Glass can move back to index zero. Measuring it instead of the backdrop oscillates over gray.
    CGFloat depth = under.layer.zPosition - 1;
    if (watch.layer.zPosition != depth) watch.layer.zPosition = depth;
    [watch place];
    return watch.bright;
}

void SGRMeasureBehind(UIView *view, CGRect part) {
    if (!trackerClass()) return;
    SGRLumaWatch *watch = watchOf(view);
    if (CGRectEqualToRect(watch.part, part)) return;
    watch.part = part;
    if (watch.superview) [watch place];
    [watch setNeedsLayout];
}

void SGRStopBehind(UIView *view) {
    SGRLumaWatch *watch = objc_getAssociatedObject(view, &kWatchKey);
    watch.changed = nil;
    [watch removeFromSuperview];
}
