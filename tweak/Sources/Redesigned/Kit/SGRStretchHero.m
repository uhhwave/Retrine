// Adapted from upstream Vitrine's SGRStretchHero (21d46863), GPL-3.0.
#import "SGRStretchHero.h"
#import "SGRTokens.h"
#import "SGRHeaderInfo.h"
#import "SGRSideways.h"
#import <objc/runtime.h>

static void *kListContext = &kListContext;
static char kIndicator;

@interface SGRPageIndicator : NSObject
@property CGFloat offset, range, anchor;
@property CGFloat top, height;
@property CGFloat shift, anchorHeight;
@end
@implementation SGRPageIndicator @end

@interface SGRFeedIndicator : SGRPageIndicator
@property BOOL automatic;
@property UIEdgeInsets supplied, written;
@end
@implementation SGRFeedIndicator @end

// The drawer can leave only a sliver of Home in the safe area, even on a cancelled
// transition. The track belongs to the full feed, not that sliver. Keep the vertical
// clearance UIKit added to Spotify's margins, and use the window's physical side cutouts.
void SGRLayoutFeedIndicator(UIScrollView *feed) {
    SGRFeedIndicator *track = objc_getAssociatedObject(feed, &kIndicator);
    UIEdgeInsets current = feed.verticalScrollIndicatorInsets;
    if (!track) {
        track = [SGRFeedIndicator new];
        track.automatic = feed.automaticallyAdjustsScrollIndicatorInsets;
        track.supplied = current;
        objc_setAssociatedObject(feed, &kIndicator, track, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIEdgeInsets margins = track.supplied;
    if (current.top != track.written.top) margins.top = current.top;
    if (current.bottom != track.written.bottom) margins.bottom = current.bottom;
    track.supplied = margins;
    if (track.automatic) {
        margins.top += feed.safeAreaInsets.top;
        margins.bottom += feed.safeAreaInsets.bottom;
    }
    UIEdgeInsets sides = feed.window.safeAreaInsets;
    margins.left = MIN(feed.safeAreaInsets.left, sides.left);
    margins.right = MIN(feed.safeAreaInsets.right, sides.right);
    track.written = margins;
    if (feed.automaticallyAdjustsScrollIndicatorInsets) feed.automaticallyAdjustsScrollIndicatorInsets = NO;
    if (!UIEdgeInsetsEqualToEdgeInsets(current, margins)) feed.verticalScrollIndicatorInsets = margins;
}

// The list's range changes as offscreen estimates become measured rows. Anchor the
// thumb at the last scroll position and interpolate to UIKit's actual endpoints.
CGRect SGRPageIndicatorFrame(UIView *indicator, CGRect frame) {
    UIScrollView *scroll = (id)indicator.superview;
    SGRPageIndicator *track = objc_getAssociatedObject(scroll, &kIndicator);
    if (!track || frame.size.width >= frame.size.height) return frame;
    UIEdgeInsets inset = scroll.adjustedContentInset;
    CGFloat viewport = scroll.bounds.size.height - inset.top - inset.bottom;
    CGFloat range = scroll.contentSize.height - viewport;
    CGFloat offset = scroll.contentOffset.y + inset.top;
    UIEdgeInsets margins = scroll.verticalScrollIndicatorInsets;
    CGFloat bottom = scroll.bounds.size.height - margins.bottom;
    CGFloat span = bottom - margins.top;
    // UIKit sets the model alpha to zero before the visible fade finishes.
    if (indicator.hidden || (indicator.alpha == 0 && indicator.layer.presentationLayer.opacity == 0) ||
        offset <= 0 || offset >= range || span <= 0) {
        track.range = 0;
        track.anchor = 0;
        return frame;
    }
    if (!track.range && !scroll.tracking && !scroll.decelerating) return frame;
    CGFloat y = frame.origin.y - scroll.bounds.origin.y;
    if (track.range && track.range != range) {
        // An update can remove the old anchor and move the offset back into the new range.
        // In that case the visible thumb, not the pruned offset, is the new starting point.
        track.anchor = track.offset < range ? track.offset : offset;
        track.shift = track.top - y + (offset - track.anchor) * (span - frame.size.height) / range;
        track.anchorHeight = track.height;
    }
    if (track.anchor) {
        CGFloat fraction = offset < track.anchor ? offset / track.anchor : (range - offset) / (range - track.anchor);
        y += track.shift * fraction;
        frame.size.height = MIN(span, track.anchorHeight + (frame.size.height - track.anchorHeight) * (1 - fraction));
        y = MAX(margins.top, MIN(y, bottom - frame.size.height));
        frame.origin.y = scroll.bounds.origin.y + y;
    }
    track.offset = offset;
    track.range = range;
    track.top = y;
    track.height = frame.size.height;
    return frame;
}

UIScrollView *SGRStretchHeroScrollAbove(UIView *view) {
    for (UIView *v = view.superview; v; v = v.superview) {
        if (![v isKindOfClass:UIScrollView.class]) continue;
        if (![v.accessibilityIdentifier isEqualToString:@"PCFFTabLayoutViewController.containerScrollView"])
            return (UIScrollView *)v;
        for (UIView *sibling in v.superview.subviews) {
            if ([sibling isKindOfClass:UIScrollView.class] &&
                [sibling.accessibilityIdentifier isEqualToString:@"PCFFTabLayoutViewController.overlayScrollView"])
                return (UIScrollView *)sibling;
        }
        return nil;
    }
    return nil;
}

// The tab overlay can notify before Spotify moves the sibling containing the hero.
// Resolve the window position at layer layout, without relaying out the artwork.
@interface SGRStretchScrim : CAGradientLayer
@property (nonatomic, weak) SGRStretchHero *hero;
@end

@implementation SGRStretchScrim
- (void)layoutSublayers {
    [super layoutSublayers];
    SGRStretchHero *hero = self.hero;
    if (hero.scrimColor) SGRHeroPinTopScrim(self, hero);
}
@end

@implementation SGRStretchHero {
    __weak UIScrollView *_list;
    SGRPageIndicator *_indicator;
    CAGradientLayer *_mask;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    _restHeight = frame.size.height;
    _content = [[UIView alloc] initWithFrame:self.bounds];
    _content.userInteractionEnabled = NO;
    [self addSubview:_content];
    SGRStretchScrim *scrim = [SGRStretchScrim layer];
    scrim.hero = self;
    _scrim = scrim;
    _scrim.zPosition = 1;
    [self.layer addSublayer:_scrim];
    _mask = [CAGradientLayer layer];
    _stretchesContent = YES;
    _dissolves = YES;
    _content.layer.mask = _mask;
    return self;
}

static void detach(SGRStretchHero *hero, UIScrollView *list, SGRPageIndicator *indicator) {
    [list removeObserver:hero forKeyPath:@"contentOffset" context:kListContext];
    if (indicator && objc_getAssociatedObject(list, &kIndicator) == indicator)
        objc_setAssociatedObject(list, &kIndicator, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)dealloc {
    detach(self, _list, _indicator);
}

- (CGRect)restBounds {
    if (self.sideways) return (CGRect){CGPointZero, _sidewaysFrame.size};
    return CGRectMake(0, 0, self.bounds.size.width, _restHeight);
}

- (CGFloat)pull {
    if (!_list) return 0;
    CGFloat restOffset = -_list.adjustedContentInset.top;
    return MAX(0, restOffset - _list.contentOffset.y);
}

- (CGFloat)stretch {
    return self.sideways ? 0 : MAX(0, self.bounds.size.height - _restHeight);
}

- (void)setDissolves:(BOOL)dissolves {
    if (_dissolves == dissolves) return;
    _dissolves = dissolves;
    [self sgr_applyMask];
    [_statusInfo sgr_updateHeroStatus];
}

- (BOOL)sideways {
    return !CGRectIsEmpty(_sidewaysFrame);
}

- (void)sgr_applyMask {
    _content.layer.mask = _dissolves && !self.sideways ? _mask : nil;
}

- (void)setSidewaysFrame:(CGRect)frame {
    if (CGRectEqualToRect(_sidewaysFrame, frame)) return;
    _sidewaysFrame = frame;
    BOOL sideways = self.sideways;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.cornerRadius = sideways ? SGRRadiusCover : 0;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _scrim.opacity = sideways ? 0 : 1;
    [self sgr_applyMask];
    [CATransaction commit];
    [self setNeedsLayout];
    [self sgr_place];
}

- (void)setStretchesContent:(BOOL)stretchesContent {
    if (_stretchesContent == stretchesContent) return;
    _stretchesContent = stretchesContent;
    [self setNeedsLayout];
}

- (void)setScrimColor:(UIColor *)color {
    if ([_scrimColor isEqual:color]) return;
    _scrimColor = [color copy];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    SGRHeroTopScrimColor(_scrim, color);
    [CATransaction commit];
}

- (void)setDissolveHeight:(CGFloat)dissolveHeight {
    if (_dissolveHeight == dissolveHeight) return;
    _dissolveHeight = dissolveHeight;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.sideways) {
        _content.transform = CGAffineTransformIdentity;
        _content.frame = self.bounds;
        return;
    }
    if (_restHeight <= 0) return;
    CGFloat scale = _stretchesContent ? self.bounds.size.height / _restHeight : 1;
    CGRect rest = self.restBounds;
    CGFloat fade = (_dissolveHeight > 0 ? _dissolveHeight : round((_restHeight - _topOverhang) * SGRStretchHeroDissolve)) / scale;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _content.bounds = rest;
    _content.center = CGPointMake(CGRectGetMidX(rest), _stretchesContent ? self.bounds.size.height / 2
                                                                       : self.stretch + _restHeight / 2);
    _content.transform = CGAffineTransformMakeScale(scale, scale);
    SGRHeroTopScrim(_scrim, self.bounds);
    if (_scrimColor) SGRHeroPinTopScrim(_scrim, self);
    if (_dissolves) SGRHeroDissolve(_mask, rest, fade);
    [CATransaction commit];
}

- (void)sgr_place {
    if (self.sideways) {
        if (!CGRectEqualToRect(self.frame, _sidewaysFrame)) self.frame = _sidewaysFrame;
        SGRFadeUnderPlayer(self, nil);
        return;
    }
    if (!self.superview || _restHeight <= 0) return;
    CGFloat pull = self.pull;
    CGRect across = _dissolves ? SGRCoverAcross(self.superview) : self.superview.bounds;
    CGRect frame = CGRectMake(CGRectGetMinX(across), -pull - _topOverhang, across.size.width, _restHeight + pull);
    if (!CGRectEqualToRect(self.frame, frame)) self.frame = frame;
    SGRFadeUnderPlayer(self, _dissolves ? self.superview : nil);
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != kListContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    if (self.pull > 0 || self.stretch > 0) [self sgr_place];
    if (_scrimColor) [_scrim setNeedsLayout];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_statusInfo sgr_updateHeroStatus];
    UIScrollView *list = self.window ? SGRStretchHeroScrollAbove(self) : nil;
    if (list == _list) return;
    detach(self, _list, _indicator);
    _list = list;
    _indicator = nil;
    if ([list.accessibilityIdentifier isEqualToString:@"PCFFTabLayoutViewController.overlayScrollView"]) {
        _indicator = [SGRPageIndicator new];
        objc_setAssociatedObject(list, &kIndicator, _indicator, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [list addObserver:self forKeyPath:@"contentOffset" options:0 context:kListContext];
    [self sgr_place];
}
@end
