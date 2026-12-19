#import "SGArtistProfileClip.h"
#import "SGArtistIdentity.h"
#import "Core/SGViewTree.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

static char clipsKey, hiddenKey, scrollKey, layerKey, hierarchyKey;

static void watchLayers(NSHashTable<CALayer *> *observed, NSHashTable<CALayer *> *live,
                        NSArray<NSString *> *keys, id observer, void *context) {
    for (CALayer *layer in observed.allObjects) {
        if ([live containsObject:layer]) continue;
        for (NSString *key in keys) [layer removeObserver:observer forKeyPath:key context:context];
        [observed removeObject:layer];
    }
    for (CALayer *layer in live) {
        if ([observed containsObject:layer]) continue;
        for (NSString *key in keys) [layer addObserver:observer forKeyPath:key options:0 context:context];
        [observed addObject:layer];
    }
}

@implementation SGArtistProfileClip {
    __weak UIView *_header;
    __weak UIViewController *_owner;
    NSHashTable<UIScrollView *> *_scrolls;
    NSHashTable<CALayer *> *_ancestors, *_overlays;
    CGRect (^_coverage)(UIWindow *);
    BOOL _rebind, _scheduled;
    AVQueuePlayer *_player;
    AVPlayerLooper *_looper;
    AVPlayerLayer *_video;
    BOOL _collapsed;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.clipsToBounds = YES;
    self.contentMode = UIViewContentModeScaleAspectFill;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scrolls = NSHashTable.weakObjectsHashTable;
    for (NSString *name in @[SGSceneActivityDidChangeNotification, NSProcessInfoPowerStateDidChangeNotification,
         NSProcessInfoThermalStateDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification,
         UIAccessibilityVideoAutoplayStatusDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:name object:nil];
    return self;
}
- (void)observePlayer:(NSNotificationName)notification coverage:(CGRect (^)(UIWindow *))coverage {
    _coverage = coverage;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:notification object:nil];
}
- (void)watchAncestors:(NSHashTable *)ancestors overlays:(NSHashTable *)overlays {
    // Watch backing layers rather than change the runtime classes of Swift views.
    watchLayers(_ancestors, ancestors, @[@"hidden", @"opacity", @"sublayers"], self, &hierarchyKey);
    watchLayers(_overlays, overlays, @[@"hidden", @"opacity", @"position", @"bounds", @"transform", @"backgroundColor"], self, &layerKey);
}
- (void)stop {
    [_player pause];
    [_looper disableLooping];
    _video.player = nil;
    [_video removeFromSuperlayer];
    [_player removeAllItems];
    _player = nil;
    _video = nil;
    _looper = nil;
}
- (void)dealloc {
    [self watchAncestors:nil overlays:nil];
    [self stop];
    for (UIScrollView *scroll in _scrolls) [scroll removeObserver:self forKeyPath:@"contentOffset" context:&scrollKey];
}
+ (void)controller:(UIViewController *)owner visible:(BOOL)visible {
    NSHashTable *clips = objc_getAssociatedObject(owner, &clipsKey);
    if (!clips) return;
    objc_setAssociatedObject(owner, &hiddenKey, @(!visible), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (SGArtistProfileClip *clip in clips.allObjects) [clip refresh];
}
- (void)bindViewport {
    UIResponder *r = self.nextResponder;
    while (r && ![r isKindOfClass:UIViewController.class]) r = r.nextResponder;
    UIViewController *owner = (UIViewController *)r;
    if (_owner != owner) {
        [objc_getAssociatedObject(_owner, &clipsKey) removeObject:self];
        _owner = owner;
        if (owner) {
            NSHashTable *clips = objc_getAssociatedObject(owner, &clipsKey);
            if (!clips) {
                clips = NSHashTable.weakObjectsHashTable;
                objc_setAssociatedObject(owner, &clipsKey, clips, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [clips addObject:self];
        }
    }
    for (UIScrollView *scroll in _scrolls.allObjects) {
        if (self.window && [self isDescendantOfView:scroll]) continue;
        [scroll removeObserver:self forKeyPath:@"contentOffset" context:&scrollKey];
        [_scrolls removeObject:scroll];
    }
    NSHashTable *ancestors = NSHashTable.weakObjectsHashTable, *overlays = NSHashTable.weakObjectsHashTable;
    for (UIView *child = self.window ? self : nil; child.superview; child = child.superview) {
        UIView *v = child.superview;
        [ancestors addObject:v.layer];
        for (UIView *sibling in v.subviews.reverseObjectEnumerator) {
            if (sibling == child) break;
            [overlays addObject:sibling.layer];
        }
        if ([v isKindOfClass:UIScrollView.class] && ![_scrolls containsObject:(UIScrollView *)v]) {
            [_scrolls addObject:(UIScrollView *)v];
            [v addObserver:self forKeyPath:@"contentOffset" options:0 context:&scrollKey];
        }
    }
    [self watchAncestors:ancestors overlays:overlays];
}
- (void)show:(SGArtistProfile *)profile header:(UIView *)header collapsed:(BOOL)collapsed {
    _header = header;
    _collapsed = collapsed;
    if (profile != _profile) {
        [self stop];
        _profile = profile;
        self.image = profile.poster;
    }
    if (_profile.video && !_ancestors) {
        _ancestors = NSHashTable.weakObjectsHashTable;
        _overlays = NSHashTable.weakObjectsHashTable;
        [self bindViewport];
    }
    [self refresh];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (_profile.video) [self bindViewport];
    [self refresh];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [self refresh];
}
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &scrollKey) [self refresh];
    else if (context == &layerKey || context == &hierarchyKey) {
        _rebind |= [key isEqual:@"sublayers"];
        if (_scheduled) return;
        _scheduled = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_scheduled = NO;
            if (self->_rebind) [self bindViewport];
            self->_rebind = NO;
            [self refresh];
        });
    }
    else [super observeValueForKeyPath:key ofObject:object change:change context:context];
}
- (BOOL)visible {
    if (_collapsed || !_owner || [objc_getAssociatedObject(_owner, &hiddenKey) boolValue] || !SGViewForegroundActive(self)) return NO;
    CGRect visible = self.window.bounds;
    for (UIView *v = self; v; v = v.superview) {
        if (v.hidden || v.alpha <= 0) return NO;
        if (v.clipsToBounds) visible = CGRectIntersection(visible, [v convertRect:v.bounds toView:self.window]);
    }
    if (CGRectIsEmpty(visible) || (_coverage && CGRectContainsRect(_coverage(self.window), visible))) return NO;
    for (CALayer *layer in _overlays) {
        if (layer.hidden || layer.opacity < 1) continue;
        UIView *view = (UIView *)layer.delegate;
        if (![view isKindOfClass:UIView.class] || view.window != self.window) continue;
        if ((!layer.backgroundColor || CGColorGetAlpha(layer.backgroundColor) < 1) &&
            ![view.nextResponder isKindOfClass:UIViewController.class]) continue;
        if (CGRectContainsRect([view convertRect:view.bounds toView:self.window], visible)) return NO;
    }
    for (UIViewController *owner = _owner; owner; owner = owner.parentViewController) {
        UIView *cover = owner.presentedViewController.viewIfLoaded;
        if (cover.window == self.window && !cover.hidden && cover.alpha == 1 &&
            CGRectContainsRect([cover convertRect:cover.bounds toView:self.window], visible)) return NO;
    }
    return YES;
}
- (void)refresh {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
        return;
    }
    if (!_profile.video) return;
    NSProcessInfo *info = NSProcessInfo.processInfo;
    if (![self visible] || UIAccessibilityIsReduceMotionEnabled() || !UIAccessibilityIsVideoAutoplayEnabled() ||
        info.lowPowerModeEnabled || info.thermalState >= NSProcessInfoThermalStateSerious) {
        [self stop];
        return;
    }
    if (!_player) {
        if ([SGArtistProfile forArtist:SGArtistIdentity(_header)] != _profile) return;
        _player = [AVQueuePlayer new];
        _player.muted = YES;
        _player.preventsDisplaySleepDuringVideoPlayback = NO;
        _looper = [AVPlayerLooper playerLooperWithPlayer:_player templateItem:[AVPlayerItem playerItemWithURL:_profile.video]];
        _video = [AVPlayerLayer playerLayerWithPlayer:_player];
        _video.videoGravity = AVLayerVideoGravityResizeAspectFill;
        [self.layer addSublayer:_video];
        [_player play];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _video.frame = self.bounds;
    [CATransaction commit];
}
@end
