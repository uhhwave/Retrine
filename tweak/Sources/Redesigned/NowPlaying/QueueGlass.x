#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Redesigned/Kit/SGRGlass.h"

static char kGlass, kControls;
static char kQueueShade;

@interface SGRQueueShade : UIView
@property(nonatomic, strong) CALayer *dimmer;
@property(nonatomic, strong) CADisplayLink *link;
@property(nonatomic, strong) id background;
- (void)bind;
@end
@implementation SGRQueueShade
- (void)stop { [_link invalidate]; _link = nil; }
- (void)setDimmer:(CALayer *)dimmer {
    if (_dimmer == dimmer) return;
    [self stop];
    for (NSString *key in @[@"backgroundColor", @"opacity", @"hidden"])
        [_dimmer removeObserver:self forKeyPath:key context:&kQueueShade];
    _dimmer = dimmer;
    for (NSString *key in @[@"backgroundColor", @"opacity", @"hidden"])
        [dimmer addObserver:self forKeyPath:key options:0 context:&kQueueShade];
}
- (void)dealloc {
    self.dimmer = nil;
    if (_background) [NSNotificationCenter.defaultCenter removeObserver:_background];
}
- (BOOL)hasMovingAnimation {
    CFTimeInterval now = [_dimmer convertTime:CACurrentMediaTime() fromLayer:nil];
    for (NSString *key in _dimmer.animationKeys) {
        CAAnimation *animation = [_dimmer animationForKey:key];
        if (animation.removedOnCompletion) return YES;
        CFTimeInterval duration = animation.repeatDuration ?: animation.duration * (animation.autoreverses ? 2 : 1) * (animation.repeatCount ?: 1);
        CFTimeInterval elapsed = (now - animation.beginTime) * animation.speed + animation.timeOffset;
        if (animation.speed > 0 ? elapsed < duration : animation.speed < 0 && elapsed > 0) return YES;
    }
    return NO;
}
- (void)update {
    CALayer *layer = _dimmer.animationKeys.count ? _dimmer.presentationLayer ?: _dimmer : _dimmer;
    CGFloat external = layer && !layer.hidden && layer.backgroundColor ? layer.opacity * CGColorGetAlpha(layer.backgroundColor) : 0;
    // Compositing this shade over Spotify's existing dim should yield 70% black.
    CGFloat film = external >= 0.7 ? 0 : (0.7-external)/(1-external);
    [UIView performWithoutAnimation:^{ self.backgroundColor = [UIColor colorWithWhite:0 alpha:film]; }];
    if (![self hasMovingAnimation]) [self stop];
}
- (void)follow {
    if (!self.dimmer || !self.window || UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) return;
    // KVO may precede the transaction installing the animation. Check the committed layer at the next frame.
    [self update];
    if (!_link) {
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(update)];
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &kQueueShade) { [super observeValueForKeyPath:path ofObject:object change:change context:context]; return; }
    if (NSThread.isMainThread) [self follow]; else dispatch_async(dispatch_get_main_queue(), ^{ [self follow]; });
}
- (void)bind {
    CALayer *dimmer = nil;
    for (UIView *view = self.superview; self.window && view && view != self.window; view = view.superview) {
        if (![view isKindOfClass:NSClassFromString(@"UIDropShadowView")]) continue;
        for (UIView *sibling in view.superview.subviews) {
            if ([sibling.accessibilityIdentifier isEqual:@"Components.UI.SheetPresentation.Dimming"]) { dimmer = sibling.layer; break; }
        }
        break;
    }
    self.dimmer = dimmer;
    if ([self hasMovingAnimation]) [self follow]; else [self update];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window && !self.background) {
        __weak SGRQueueShade *weak = self;
        self.background = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (NSThread.isMainThread) [weak stop]; else dispatch_async(dispatch_get_main_queue(), ^{ [weak stop]; });
        }];
    } else if (!self.window && self.background) {
        [NSNotificationCenter.defaultCenter removeObserver:self.background];
        self.background = nil;
    }
    [self bind];
}
@end

static void capsule(UIView *view, BOOL prominent) {
    if (!view || CGRectIsEmpty(view.bounds)) return;
    if (view.backgroundColor && ![view.backgroundColor isEqual:UIColor.clearColor]) view.backgroundColor = UIColor.clearColor;
    SGRGlassCapsuleInside(view, &kGlass, view.bounds.size, prominent);
}

static NSString *const controlPrefixes[] = {
    @"reshuffle-button", @"queue-close-edit-button", @"queue-edit-toolbar-move-up",
    @"queue-edit-toolbar-remove", @"queue-edit-toolbar-clear-selection"
};
enum { kControlCount = sizeof(controlPrefixes) / sizeof(controlPrefixes[0]) };

@interface SGRQueueBranch : NSObject
@property(nonatomic, weak) UIView *view, *parent;
@property(nonatomic) NSUInteger count;
@property(nonatomic, weak) UIView *header;
@end
@implementation SGRQueueBranch
@end

@interface SGRQueueControls : NSObject
- (void)styleIn:(UIView *)root;
@end

@implementation SGRQueueControls {
    __weak UIView *_controls[kControlCount];
    __weak UIView *_edit;
    NSMutableArray<SGRQueueBranch *> *_branches;
}
- (void)collect:(UIView *)view {
    SGRQueueBranch *branch = [SGRQueueBranch new];
    [_branches addObject:branch];
    branch.view = view;
    branch.parent = view.superview;
    branch.count = NSNotFound;
    if ([view isKindOfClass:UITableView.class]) {
        branch.header = ((UITableView *)view).tableHeaderView;
        if (branch.header) [self collect:branch.header];
        return;
    }
    if ([view isKindOfClass:UICollectionView.class] || [view isKindOfClass:UITableViewCell.class] ||
        [view isKindOfClass:UICollectionViewCell.class]) return;
    NSString *identifier = view.accessibilityIdentifier;
    if ([identifier hasPrefix:@"queue-edit-button"]) _edit = view;
    for (NSUInteger i = 0; i < kControlCount; i++) {
        if (![identifier hasPrefix:controlPrefixes[i]]) continue;
        if (!_controls[i]) _controls[i] = view;
        return;
    }
    NSArray<UIView *> *children = view.subviews;
    branch.count = children.count;
    UIView *glass = objc_getAssociatedObject(view, &kGlass);
    for (UIView *child in children) if (child != glass) [self collect:child];
}
- (BOOL)needsDiscovery {
    if (!_branches.count) return YES;
    if (_edit && ![_edit.accessibilityIdentifier hasPrefix:@"queue-edit-button"]) return YES;
    for (SGRQueueBranch *branch in _branches) {
        UIView *view = branch.view;
        if (!view || view.superview != branch.parent) return YES;
        if ([view isKindOfClass:UITableView.class]) {
            if (((UITableView *)view).tableHeaderView != branch.header) return YES;
        } else if (branch.count != NSNotFound && view.subviews.count != branch.count) return YES;
    }
    for (NSUInteger i = 0; i < kControlCount; i++)
        if (_controls[i] && ![_controls[i].accessibilityIdentifier hasPrefix:controlPrefixes[i]]) return YES;
    return NO;
}
- (void)styleIn:(UIView *)root {
    if ([self needsDiscovery]) {
        _branches = [NSMutableArray new];
        _edit = nil;
        for (NSUInteger i = 0; i < kControlCount; i++) _controls[i] = nil;
        [self collect:root];
    }
    capsule(_controls[0], YES);
    capsule(_controls[1], NO);
    for (NSUInteger i = 2; i < kControlCount; i++) capsule(_controls[i].superview, NO);
}
@end

%hook _TtC14Queue_ViewImpl19QueueViewController
- (void)viewDidLayoutSubviews {
    %orig;
    SGRSheetSurface((UIViewController *)self);
    UIView *root = ((UIViewController *)self).viewIfLoaded;
    UIView *sheet = SGRSheetAround(root);
    if (sheet && SGUseLegacyGlass()) {
        SGRQueueShade *shade = objc_getAssociatedObject(sheet, &kQueueShade);
        if (!shade) {
            shade = [[SGRQueueShade alloc] initWithFrame:sheet.bounds];
            shade.userInteractionEnabled = NO;
            shade.accessibilityElementsHidden = YES;
            shade.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            shade.layer.zPosition = -0.5;
            [sheet insertSubview:shade atIndex:MIN((NSUInteger)1, sheet.subviews.count)];
            objc_setAssociatedObject(sheet, &kQueueShade, shade, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [shade bind];
    }
    SGRQueueControls *controls = objc_getAssociatedObject(root, &kControls);
    if (!controls) {
        controls = [SGRQueueControls new];
        objc_setAssociatedObject(root, &kControls, controls, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [controls styleIn:root];
}
%end

%hook _TtCOOO17NowPlaying_ECMKit11QueueHeader2UI7Private10PillButton
- (void)layoutSubviews {
    %orig;
    capsule((UIView *)self, NO);
}
%end

%hook _TtC14Queue_ViewImpl9QueueCell
- (void)layoutSubviews {
    %orig;
    UIView *cell = (UIView *)self;
    SGRClearSheetBands(cell, cell.bounds.size.width);
}
- (void)didMoveToWindow {
    %orig;
    UIView *cell = (UIView *)self;
    if (cell.window) SGRClearSheetBands(cell, cell.bounds.size.width);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26()) return;
    %init;
}
