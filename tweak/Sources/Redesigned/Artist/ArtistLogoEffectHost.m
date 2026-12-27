// The effect over the logo of an artist's or an album's header (ArtistLogoEffect.h): made with the first pass that finds one picked
// and taken away with the first that finds it off, so a header without one is as it always was. The logo stays drawn
// until the effect's first frame for that picture is there, then the two cross over; a new picture shows plain again
// until its own is. The view sits in the logo's, so it fades and collapses with it, and is held still or stopped by
// what stops the header's animated artwork (ArtistArtwork.m), by anything presented over the page, and by the page's bar
// once it has cut the whole logo away.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRHeaderClip.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRLogoMotion.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Artist.h"
#import "ArtistLogoEffect.h"

static char kHostKey, kScrollContext;

@interface SGRLogoEffectHost : NSObject
@property (nonatomic, readonly) SGRLogoEffectView *view;
@property (nonatomic, weak) SGRHeaderInfo *info;
- (void)coverPicture:(UIImageView *)picture in:(UIView *)room;
- (void)look;
- (void)leave;
@end

@implementation SGRLogoEffectHost {
    __weak UIView *_room;
    NSHashTable<UIView *> *_overlays;
    __weak UIViewController *_cover;
    NSString *_visibility;
    __weak UIImageView *_picture;
    SGRHeaderPage *_page;
    NSHashTable *_scrolls;
    CGImageRef _shownPixels;   // compared, never read
    BOOL _standsIn;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _view = [[SGRLogoEffectView alloc] initWithFrame:CGRectZero];
    _view.alpha = 0;
    _view.moves = YES;
    _scrolls = [NSHashTable weakObjectsHashTable];
    _overlays = [NSHashTable weakObjectsHashTable];
    __weak SGRLogoEffectHost *weakSelf = self;
    _view.drawn = ^{ [weakSelf standIn]; };
    _page = [[SGRHeaderPage alloc] initWithRefresh:^{ [weakSelf look]; }];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(look) name:SGRPlayerVisibilityDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(look) name:SGRControllersDidMoveNotification object:nil];
    SGRObserveSceneChanges(self, @selector(look));
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    for (UIView *overlay in _overlays) SGRObserveVisibilityForKey(overlay, &_overlays, nil);
    SGRBindViewportScrolls(nil, _scrolls, self, &kScrollContext);
}

- (void)coverPicture:(UIImageView *)picture in:(UIView *)room {
    if (room != _room) {
        [self leave];
        _room = room;
        _picture = picture;
        __weak SGRLogoEffectHost *weakSelf = self;
        SGRObserveVisibility(room, ^{ [weakSelf hierarchyChanged]; });
        [self hierarchyChanged];
    }
    if (picture.image.CGImage != _shownPixels) [self standAside];
    _shownPixels = picture.image.CGImage;
    if (_view.superview != room) [room addSubview:_view];
    CGFloat margin = SGRLogoEffectMargin(_view.effect);
    CGRect frame = CGRectInset(room.bounds, -margin, -margin);
    if (!CGRectEqualToRect(_view.frame, frame)) [UIView performWithoutAnimation:^{ self->_view.frame = frame; }];
    if (_standsIn) room.clipsToBounds = margin == 0;
    BOOL template = picture.image.renderingMode == UIImageRenderingModeAlwaysTemplate;
    [_view showImage:picture.image frame:CGRectOffset(picture.frame, margin, margin) room:CGRectOffset(room.bounds, margin, margin)
                 ink:template ? picture.tintColor : nil
               paper:SGRThemeForPage(@"detail").style == UIUserInterfaceStyleLight];
    [self look];
}

- (void)standIn {
    UIView *room = _room;
    UIImageView *picture = _picture;
    if (_standsIn || !room || !picture.image) return;
    _standsIn = YES;
    SGLog(@"artist logo effect: %ld first frame", (long)_view.effect);
    CGFloat margin = SGRLogoEffectMargin(_view.effect);
    void (^swap)(void) = ^{
        self->_view.alpha = 1;
        picture.alpha = 0;
    };
    // The picture is cut to its room and the glow is not: a picture larger than its room cannot show without the cut.
    BOOL cut = !CGRectContainsRect(CGRectInset(room.bounds, -1, -1), picture.frame);
    room.clipsToBounds = margin == 0;
    if (!room.window || !UIView.areAnimationsEnabled || (margin > 0 && cut)) [UIView performWithoutAnimation:swap];
    else SGRAnimate(SGRMotionFade, swap, nil);
}

- (void)standAside {
    if (!_standsIn) return;
    _standsIn = NO;
    [UIView performWithoutAnimation:^{
        self->_view.alpha = 0;
        self->_picture.alpha = 1;
    }];
    for (UIView *view in @[_view, _picture ?: _view]) [view.layer removeAnimationForKey:@"opacity"];
    _room.clipsToBounds = YES;
}

- (void)leave {
    [self standAside];
    [_view removeFromSuperview];
    [_view showImage:nil frame:CGRectZero room:CGRectZero ink:nil paper:NO];
    _shownPixels = NULL;
    SGRBindViewportScrolls(nil, _scrolls, self, &kScrollContext);
    if (_room) SGRObserveVisibility(_room, nil);
    _room = nil;
    _picture = nil;
}

- (void)hierarchyChanged {
    SGRBindViewportScrolls(_room, _scrolls, self, &kScrollContext);
    [self look];
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kScrollContext) { [self look]; return; }
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}

- (void)look {
    UIView *room = _room;
    if (!room) { _view.shown = NO; return; }
    [_page bindHeader:room];
    CGRect rect = SGRVisibleRectInWindow(room);
    BOOL player = !CGRectIsEmpty(rect) && CGRectContainsRect(SGRSettledPlayerRect(room.window), rect);
    BOOL visible = [_page visibleInViewport:!CGRectIsEmpty(rect) && !player];
    UIResponder *owner = room;
    while (owner && ![owner isKindOfClass:UIViewController.class]) owner = owner.nextResponder;
    UIViewController *cover = nil;
    NSMutableArray *stale = _overlays.count ? _overlays.allObjects.mutableCopy : nil;
    for (UIViewController *vc = ((UIViewController *)owner).presentedViewController; vc; vc = vc.presentedViewController) {
        UIView *overlay = vc.viewIfLoaded;
        if (!overlay || vc.isBeingDismissed) continue;
        if ([_overlays containsObject:overlay]) [stale removeObjectIdenticalTo:overlay];
        else {
            [_overlays addObject:overlay];
            __weak SGRLogoEffectHost *weakSelf = self;
            SGRObserveVisibilityForKey(overlay, &_overlays, ^{ [weakSelf look]; });
        }
        CGRect presented = SGRVisibleRectInWindow(overlay);
        if (CGRectIsEmpty(presented) || [room isDescendantOfView:overlay]) continue;
        // A sheet dims the whole page and on Catalyst may have its own window.
        BOOL sheet = vc.modalPresentationStyle == UIModalPresentationPageSheet ||
            vc.modalPresentationStyle == UIModalPresentationFormSheet || vc.sheetPresentationController != nil;
        if (sheet || CGRectIntersectsRect(rect, [overlay.window convertRect:presented toWindow:room.window])) cover = vc;
    }
    for (UIView *overlay in stale) {
        SGRObserveVisibilityForKey(overlay, &_overlays, nil);
        [_overlays removeObject:overlay];
    }
    SGRHeaderInfo *info = _info;
    NSString *reason = nil;
    if (!room.window) reason = @"no window";
    else if (SGRSceneBackgrounded(room.window)) reason = @"background";
    else if (player) reason = @"player";
    else if (CGRectIsEmpty(rect)) reason = @"outside viewport";
    else if (!visible) reason = @"page";
    else if (cover) reason = @"presentation";
    else if ([info barCutsAway:[_view convertRect:_view.bounds toView:info]]) reason = @"bar";
    NSString *state = reason ?: @"visible";
    if (_cover != cover || _visibility != state) {
        _cover = cover;
        _visibility = state;
        SGLog(@"artist logo effect: %@ owner=%@ presented=%@", state, owner.class, cover.class);
    }
    _view.shown = !reason;
}
@end

void SGRLogoEffectApply(SGRHeaderInfo *info, SGRLogoEffect effect) {
    BOOL moving = SGRLogoMoves(info);
    if (moving) effect = SGRLogoEffectOff;
    SGRLogoEffectHost *host = objc_getAssociatedObject(info, &kHostKey);
    if (effect == SGRLogoEffectOff) {
        if (!host) return;
        if (!moving) {
            info.titleImagePlaced = nil;
            info.barCutMoved = nil;
        }
        [host leave];
        objc_setAssociatedObject(info, &kHostKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!host) {
        host = [SGRLogoEffectHost new];
        host.info = info;
        objc_setAssociatedObject(info, &kHostKey, host, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // SGRStopLogo takes both away with the motion it stops, which an album's logo may do between two passes.
    if (!info.titleImagePlaced) {
        __weak SGRLogoEffectHost *weakHost = host;
        info.titleImagePlaced = ^(UIView *room, UIImageView *picture) { [weakHost coverPicture:picture in:room]; };
        info.barCutMoved = ^{ [weakHost look]; };
        [info setNeedsLayout];
    }
    host.view.tilts = SGEnabled(SGRKeyArtistLogoTilt);
    if (host.view.effect == effect) return;
    host.view.effect = effect;
    [info setNeedsLayout];
}

void SGRArtistLogoEffectApply(SGRHeaderInfo *info) {
    SGRLogoEffectApply(info, SGRArtistLogoEffect());
}
