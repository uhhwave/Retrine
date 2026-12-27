// Player redesign: the player grows out of the now playing bar's card and the cover flies out of the
// card's artwork, the way the Music app opens its player, instead of Spotify's slide up and fade.
//
// CompactOverlayTransition owns the player's frame, alpha, gesture and completion. Reading its
// presented position keeps the same geometry through a pause, a reversal and a second grab.
//
// Skipped on a regular width (Spotify's iPad branch), with Reduce Motion on, or while the bar has no
// card (hidden, not styled yet): Spotify's own transition then runs untouched.
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Redesigned/Kit/SGRAnimatedCovers.h"
#import "Shared/WireGuard/SGWGABI.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
#import "Player.h"
#import "Redesigned/Theme/PlayerSkin.h"
#import "PlayerCoverCD.h"

extern UIView *SGRPlayerOpeningStill(UIImage *image, CGRect bounds);
extern BOOL SGRPlayerWantsStill(void);
extern void SGRPlayerOpeningCoverChanged(UIView *overlay, BOOL opening);

static const CGFloat kScreenRadiusFallback = 55;
// Exported here so the settings row and the transition use the same preference.
NSString *const SGRKeyPlayerMusicClose = @"spotifyglass.redesign.player.musicClose";
NSString *const SGRKeyPlayerPullUp = @"spotifyglass.redesign.player.pullUp";
static BOOL sMusicCloseEnabled;
static char kMorphOwner, kEnteredTransitions;
static __weak UIView *sLeavingPage;

void SGRPlayerMorphLeavingPage(UIView *player) { sLeavingPage = player; }

static CGFloat lerp(CGFloat a, CGFloat b, CGFloat t) {
    return a + (b - a) * t;
}

static CGRect lerpRect(CGRect a, CGRect b, CGFloat t) {
    return CGRectMake(lerp(a.origin.x, b.origin.x, t), lerp(a.origin.y, b.origin.y, t),
                      lerp(a.size.width, b.size.width, t), lerp(a.size.height, b.size.height, t));
}

// 0 until `from`, 1 from `to`, eased between.
static CGFloat ramp(CGFloat from, CGFloat to, CGFloat t) {
    CGFloat x = MIN(1, MAX(0, (t - from) / (to - from)));
    return x * x * (3 - 2 * x);
}

// CompactGestureCoordinator divides translation by the window height, not the bar's rest Y.
static CGFloat elasticOffset(CGFloat translation, CGFloat height, BOOL opening) {
    CGFloat distance = opening ? -translation : translation;
    CGFloat excess = distance - MIN(height, MAX(0, distance));
    return (opening ? -40 : 40) * tanh(excess / 100);
}

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

static NSString *const kArrivalRadius = @"filters.sgrMorphArrival.inputRadius";
static const CGFloat kPlayerBlur = 8, kMiniBlur = 6;
static const CGFloat kSleeveStartScale = .9, kMiniEndScale = .95;

static CGFloat screenRadius(void) {
    static CGFloat radius;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        radius = kScreenRadiusFallback;
        @try {
            id value = [UIScreen.mainScreen valueForKey:@"_displayCornerRadius"];
            if ([value respondsToSelector:@selector(doubleValue)] && [value doubleValue] > 0) radius = [value doubleValue];
        } @catch (__unused NSException *e) {}
    });
    return radius;
}

@class SGRPlayerMorph, SGRMorphFollower;
@interface SGRMorphRoute : NSObject
@property (nonatomic) BOOL opening;
@property (nonatomic, strong) UIColor *openingColor;
@property (nonatomic, weak) SGRMorphFollower *visual;
@property (nonatomic, weak) SGRPlayerMorph *morph;
@property (nonatomic, weak) UIView *overlay;
@property (nonatomic) BOOL leavingPage;
@property (nonatomic, strong) UIImage *stage;
@property (nonatomic) BOOL coverHeld;
@property (nonatomic) BOOL closing, drag, staged, live;
@property (nonatomic) BOOL retired;
@end
@implementation SGRMorphRoute
@end

@interface SGRPlayerMorph : NSObject
@property (nonatomic, readonly) CGFloat restY;
@property (nonatomic, weak) UIPanGestureRecognizer *pan;
@property (nonatomic, readonly) CGFloat elasticY;
@property (nonatomic, weak) UIViewPropertyAnimator *openingAnimator;
@property (nonatomic, readonly) BOOL hasOpeningAnimator;
@property (nonatomic,weak) SGRMorphAttachment *attachment;
- (void)primeOpeningAnimations:(UIViewPropertyAnimator *)animator;
- (void)unlockOpeningTarget;
- (void)clearOpeningAnimations;
- (void)finish;
@end

static BOOL hasExternalAnimations(CALayer *layer) {
    for (NSString *key in layer.animationKeys) {
        if (![key hasPrefix:@"sgr.morph."]) return YES;
    }
    return NO;
}

static CABasicAnimation *layerAnimationForKeyPath(CALayer *layer, NSString *keyPath) {
    for (NSString *key in layer.animationKeys) {
        CAAnimation *animation = [layer animationForKey:key];
        if ([animation isKindOfClass:CABasicAnimation.class] && [((CABasicAnimation *)animation).keyPath isEqualToString:keyPath])
            return (CABasicAnimation *)animation;
    }
    return nil;
}

static CABasicAnimation *openingMatch(CAAnimation *source, NSString *keyPath, id from, id to) {
    if (![source isKindOfClass:CABasicAnimation.class]) return nil;
    CABasicAnimation *animation = [source copy];
    animation.keyPath = keyPath;
    animation.fromValue = from;
    animation.toValue = to;
    animation.byValue = nil;
    animation.additive = NO;
    animation.cumulative = NO;
    animation.delegate = nil;
    animation.fillMode = kCAFillModeBoth;
    animation.removedOnCompletion = NO;
    return animation;
}

@implementation SGRPlayerMorph {
    __weak UIView *_container, *_overlay;
    UIView *_sheet, *_landing, *_landingArt, *_landingControls;
    CALayer *_shadowField, *_shadow;
    CAShapeLayer *_exterior;
    CGFloat _shadowOpacity, _shadowRadius;
    CGSize _shadowOffset;
    CAFilter *_blur;
    __weak CALayer *_arrival;
    UIView *_miniGlass, *_fill, *_artClip;
    CGFloat _inlineShift;
    CGFloat _releasedY;
    CFTimeInterval _releasedAt;
    __weak UIView *_barStandIn;
    CALayer *_barMask, *_previousBarMask;
    UIImageView *_cover;
    UIView *_openingStill;
    SGRPlayerCoverCDView *_disc;
    CALayer *_mask, *_previousMask;
    __weak UIView *_header;
    CAGradientLayer *_headerReveal;
    CATransform3D _previousContents, _placedContents;
    BOOL _placed;
    BOOL _openingAnimated, _coverAnimated, _lockedOpeningTarget;
    CGFloat _tapMaskHeight, _tapMaskRadius;
    CFRunLoopObserverRef _commitObserver;
    SGRMorphRoute *_route;
    CGRect _card, _barArtwork;
    CGRect _openingCover, _openingTarget, _openingDisc;
    BOOL _slotFound;
    CGFloat _slotProgress;
    CGFloat _cardRadius, _barArtworkRadius, _sleeveWidth, _sleeveRadius;
    id _overlayColor; // ARC owns the layer's original CGColor even if the transition is abandoned
    UIColor *_overlayPaint; // the sheet's color while the player's own layer carries it
    BOOL _coverHidden;
    UIView *_dim, *_stage;
    CALayer *_scene;
    CGFloat _sceneHeight;
    CAGradientLayer *_lowerEdge;
    NSArray<NSLayoutConstraint *> *_stageConstraints;
    NSArray<UIView *> *_constrainedRoots;
}

// Where the player's top edge rests when it has become the bar: 9.1.90's CompactOverlayTransition slides it down only
// that far (y 727 of 874), not off the screen.
- (CGFloat)restY {
    return CGRectGetMinY(_card) - _inlineShift;
}

- (void)restoreBarMask {
    if (_barMask && _barStandIn.layer.mask == _barMask) _barStandIn.layer.mask = _previousBarMask;
    _barMask = _previousBarMask = nil;
}

- (void)removeBlur {
    CALayer *layer = _arrival;
    _arrival = nil;
    [layer removeAnimationForKey:@"sgr.morph.blur"];
    NSMutableArray *filters = [layer.filters mutableCopy];
    for (id filter in layer.filters) {
        if ([[filter valueForKey:@"name"] isEqual:@"sgrMorphArrival"]) {
            [filters removeObjectIdenticalTo:filter];
            layer.filters = filters.count ? filters : nil;
            break;
        }
    }
}

- (void)focus:(CALayer *)layer radius:(CGFloat)radius {
    if (!_blur) return;
    if (_arrival != layer || radius == 0) [self removeBlur];
    if (!layer || radius == 0) return;
    if (!_arrival) {
        layer.filters = [layer.filters ?: @[] arrayByAddingObject:_blur];
        _arrival = layer;
    }
    [layer setValue:@(radius) forKeyPath:kArrivalRadius];
}

// The glass copies clip their contents. Keep the shadow outside both the clip and
// its translucent interior, even when the player and the bar are cross-fading.
- (void)prepareShadow:(CALayer *)source {
    _shadowField = [CALayer layer];
    _shadowField.frame = _container.bounds;
    _shadow = [CALayer layer];
    _shadow.frame = _shadowField.bounds;
    _shadow.shadowColor = source.shadowColor ?: UIColor.blackColor.CGColor;
    _shadowOpacity = source.shadowOpacity ?: .2;
    _shadowRadius = source.shadowOpacity ? source.shadowRadius : 12;
    _shadowOffset = source.shadowOpacity ? source.shadowOffset : CGSizeMake(0, 4);
    [_shadowField addSublayer:_shadow];
    _exterior = [CAShapeLayer layer];
    _exterior.frame = _shadowField.bounds;
    _exterior.fillRule = kCAFillRuleEvenOdd;
    _shadowField.mask = _exterior;
    UIView *face = _landing ?: (_route.closing && _miniGlass ? _miniGlass : _sheet);
    [_container.layer insertSublayer:_shadowField below:face.layer];
}

- (void)shade:(CGRect)sheet radius:(CGFloat)radius progress:(CGFloat)t prime:(CABasicAnimation *)motion {
    CGPathRef path = CGPathCreateWithRoundedRect(sheet, radius, radius, NULL);
    CGMutablePathRef outside = CGPathCreateMutable();
    CGPathAddRect(outside, NULL, _shadowField.bounds);
    CGPathAddPath(outside, NULL, path);
    if (motion) {
        [_shadowField addAnimation:openingMatch(motion, @"opacity", @1, @0) forKey:@"sgr.morph.opacity"];
        [_shadow addAnimation:openingMatch(motion, @"shadowOpacity", @(_shadowOpacity), @0) forKey:@"sgr.morph.shadowOpacity"];
        [_shadow addAnimation:openingMatch(motion, @"shadowRadius", @(_shadowRadius), @0) forKey:@"sgr.morph.shadowRadius"];
        [_shadow addAnimation:openingMatch(motion, @"shadowOffset", [NSValue valueWithCGSize:_shadowOffset],
                                          [NSValue valueWithCGSize:CGSizeZero]) forKey:@"sgr.morph.shadowOffset"];
        [_shadow addAnimation:openingMatch(motion, @"shadowPath", (__bridge id)_shadow.shadowPath, (__bridge id)path)
                       forKey:@"sgr.morph.shadowPath"];
        [_exterior addAnimation:openingMatch(motion, @"path", (__bridge id)_exterior.path, (__bridge id)outside)
                         forKey:@"sgr.morph.path"];
    } else {
        CGFloat depth = 1 - t;
        _shadowField.opacity = depth;
        _shadow.shadowOpacity = _shadowOpacity * depth;
        _shadow.shadowRadius = _shadowRadius * depth;
        _shadow.shadowOffset = CGSizeMake(_shadowOffset.width * depth, _shadowOffset.height * depth);
        _shadow.shadowPath = path;
        _exterior.path = outside;
    }
    CGPathRelease(outside);
    CGPathRelease(path);
}

- (BOOL)fliesSleeve {
    return _cover.image && !_openingStill && !_route.leavingPage && !SGRPlayerSkinShowing() && !SGRPlayerCoverHidden() &&
        !(_route.opening && SGRPlayerWantsStill());
}

- (void)syncCoverHold {
    BOOL hold = _cover.image || (_route.opening && SGRPlayerWantsStill());
    if (hold == _coverHidden) return;
    SGRPlayerSetCoverHidden(hold);
    _coverHidden = hold;
}

- (void)prepareOpeningStill:(UIImage *)image {
    if (!_route.opening) return;
    [_openingStill removeFromSuperview];
    _openingStill = SGRPlayerOpeningStill(image, _overlay.bounds);
    // The render-server mask and scale already follow the overlay before the field's first layout.
    if (_openingStill) [_overlay insertSubview:_openingStill atIndex:0];
}

- (void)placeBar:(UIView *)mini {
    [self restoreBarMask];
    _barStandIn = mini;
    if (!mini || mini.superview != _container) return;
    if (_route.closing || _landing) {
        [_container insertSubview:mini belowSubview:_sheet];
        _previousBarMask = mini.layer.mask;
        _barMask = [CALayer layer];
        mini.layer.mask = _barMask;
        if (_landing) return;
        _barMask.backgroundColor = UIColor.blackColor.CGColor;
        CGRect visible = mini.bounds;
        if ([self fliesSleeve]) {
            CGRect art = [mini convertRect:_barArtwork fromView:_container];
            if (CGRectGetMidX(art) < CGRectGetMidX(visible)) {
                visible.size.width = CGRectGetMaxX(visible) - CGRectGetMaxX(art);
                visible.origin.x = CGRectGetMaxX(art);
            } else visible.size.width = CGRectGetMinX(art) - CGRectGetMinX(visible);
        }
        _barMask.frame = visible;
        _barMask.opacity = 0;
    } else {
        UIView *art = _artClip ?: _cover;
        if (art.superview == _container) [_container insertSubview:mini belowSubview:art];
        else [_container bringSubviewToFront:mini];
    }
}

// The native stand-in travels independently of the glass. Use the same stationary
// card at both ends so its thumbnail never slides out from under the morph. The thumbnail
// is a view of its own: whether a sleeve flies out of it can change once the player has laid out.
- (void)prepareLanding:(UIView *)card glass:(UIView *)glass {
    if (!card || !glass) return;
    _landing = [[UIView alloc] initWithFrame:_card];
    _landing.userInteractionEnabled = NO;
    _landing.clipsToBounds = YES;
    _landing.layer.cornerCurve = kCACornerCurveContinuous;
    _landing.layer.cornerRadius = _cardRadius;
    UIView *pane = SGRCopyBarGlass(glass);
    pane.frame = _landing.bounds;
    [_landing addSubview:pane];
    CGRect bounds = [card convertRect:_card fromView:_container];
    CGRect art = CGRectIsNull(_barArtwork) ? CGRectNull : [card convertRect:_barArtwork fromView:_container];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:bounds];
    __block UIImage *unmasked;
    UIImage *content = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [card.layer renderInContext:ctx.CGContext];
        if (!CGRectIsEmpty(art)) {
            // Take both parts from one traversal of the live bar, including on a cold tap.
            unmasked = ctx.currentImage;
            CGContextClearRect(ctx.CGContext, art);
        }
    }];
    _landingControls = [[UIImageView alloc] initWithImage:content];
    _landingControls.frame = _landing.bounds;
    [_landing addSubview:_landingControls];
    if (unmasked) {
        _landingArt = [UIView new];
        _landingArt.layer.contents = (__bridge id)unmasked.CGImage;
        CGRect local = CGRectOffset(art, -bounds.origin.x, -bounds.origin.y);
        _landingArt.layer.contentsRect = CGRectApplyAffineTransform(local,
            CGAffineTransformMakeScale(1 / bounds.size.width, 1 / bounds.size.height));
        _landingArt.frame = CGRectOffset(_barArtwork, -_card.origin.x, -_card.origin.y);
        [_landing addSubview:_landingArt];
    }
    [_container insertSubview:_landing belowSubview:_sheet];
}

- (void)synchronizeStandIns:(id)transition bar:(UIView *)mini {
    if (mini != _barStandIn) [self placeBar:mini];
    SGRSyncCompactStandIns(transition,YES,_miniGlass != nil);
}

- (instancetype)initWithContainer:(UIView *)container overlay:(UIView *)overlay bar:(UIView *)bar route:(SGRMorphRoute *)route {
    CGFloat radius = 0;
    CGRect card = SGRNowPlayingCardFrameIn(container, &radius);
    if (CGRectIsNull(card) || CGRectIsEmpty(card)) return nil;
    if (!(self = [super init])) return nil;
    _route = route;
    route.morph = self;
    // Only the snapshot needs a still during an interactive close. The live bar can resume
    // playback while the user holds the player halfway down.
    if (!route.drag) [SGRExtraCovers() claim:self active:YES];
    _container = container;
    _overlay = overlay;
    _card = card;
    _cardRadius = radius;
    _barArtwork = SGRNowPlayingArtworkFrameIn(container, &_barArtworkRadius);

    CGFloat feather = .32;
    _scene = SGRPlayerMorphBackdrop(container, &feather);
    if (_scene) {
        // Keep the wallpaper opaque at the sheet lip and reveal the player
        // through the fog below it. Collapse the entire feather at full height.
        CGFloat top = MAX(0, CGRectGetMinY(card) - CGRectGetMinY(container.bounds));
        _sceneHeight = top + container.bounds.size.height * feather;
        CAGradientLayer *fade = [CAGradientLayer layer];
        fade.anchorPoint = CGPointZero;
        fade.startPoint = CGPointMake(.5, top / _sceneHeight);
        fade.endPoint = CGPointMake(.5, 1);
        fade.colors = @[(id)UIColor.blackColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:.8].CGColor,
                        (id)UIColor.clearColor.CGColor];
        fade.locations = @[@0, @.25, @1];
        _scene.anchorPoint = CGPointZero;
        _scene.mask = fade;
    }
    _sheet = [[UIView alloc] initWithFrame:card];
    BOOL carryPlayer = route.live && route.drag;
    _sheet.userInteractionEnabled = carryPlayer;
    _sheet.backgroundColor = route.opening ? route.openingColor :
        (SGRPlayerBackdropShowing() ? UIColor.blackColor : SGRPlayerField().fieldColor ?: UIColor.blackColor);
    _sheet.layer.cornerCurve = kCACornerCurveContinuous;
    _sheet.clipsToBounds = YES;
    UIView *source = SGRInlineGlassSource(&_inlineShift);
    if (source) {
        _sheet.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        _fill = [UIView new];
        _fill.backgroundColor = _sheet.backgroundColor;
        _sheet.backgroundColor = UIColor.clearColor;
        _miniGlass = SGRCopyBarGlass(source);
        if (!route.closing) [_sheet addSubview:_miniGlass];
        [_sheet addSubview:_fill];
        _artClip = [[UIView alloc] initWithFrame:card];
        _artClip.bounds = card;
        _artClip.userInteractionEnabled = NO;
        _artClip.clipsToBounds = YES;
        _artClip.layer.cornerCurve = kCACornerCurveContinuous;
        _artClip.layer.cornerRadius = radius;
        [container addSubview:_artClip];
    }
    if (carryPlayer) [container insertSubview:_sheet aboveSubview:overlay];
    else [container insertSubview:_sheet belowSubview:overlay];
    if (route.closing) {
        _dim = [[UIView alloc] initWithFrame:container.bounds];
        _dim.backgroundColor = UIColor.blackColor;
        _dim.userInteractionEnabled = NO;
        [container insertSubview:_dim belowSubview:_sheet];
        if (_miniGlass) [container insertSubview:_miniGlass belowSubview:_sheet];
    }

    UIImage *artwork = SGCurrentArtwork();
    [self prepareOpeningStill:artwork];
    if ((artwork || route.opening) && !CGRectIsNull(_barArtwork)) {
        _cover = [UIImageView new];
        SGAlbumCoverMarkOwnedImageView(_cover);
        _cover.image = artwork;
        _cover.hidden = !artwork;
        _cover.userInteractionEnabled = NO;
        _cover.contentMode = UIViewContentModeScaleAspectFill;
        _cover.clipsToBounds = YES;
        _cover.layer.cornerCurve = kCACornerCurveContinuous;
        [(_artClip ?: container) addSubview:_cover];
        if (_artClip) [container bringSubviewToFront:_artClip];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshFlyingCover) name:SGCurrentArtworkDidChange object:nil];
    }
    UIView *glass;
    UIView *cardSource = SGRNowPlayingCardSource(&glass);
    if (!SGBelowiOS26()) [self prepareLanding:cardSource glass:glass];
    [self placeBar:bar];
    [self prepareShadow:glass.layer.shadowOpacity ? glass.layer : cardSource.layer];
    _blur = [NSClassFromString(@"CAFilter") filterWithType:@"gaussianBlur"];
    [_blur setValue:@"sgrMorphArrival" forKey:@"name"];
    // Normalizing the transparent mini controls makes glyph edges and the unplayed rail opaque.
    [_blur setValue:@(route.opening) forKey:@"inputNormalizeEdges"];

    _mask = [CALayer layer];
    if (carryPlayer) {
        // The animator's frame and alpha are a clock, not a second moving face.
        // Keep the hosting tree at player size in the sleeve's coordinate system.
        _stage = [[UIView alloc] initWithFrame:overlay.bounds];
        _stage.bounds = overlay.bounds;
        [_sheet addSubview:_stage];
        NSArray *constraints = overlay.constraints;
        NSMutableArray *roots = [NSMutableArray array];
        for (UIView *child in overlay.subviews) {
            [_stage addSubview:child];
            // Keep the resolved frame while UIKit has detached the overlay's pins.
            if (!child.translatesAutoresizingMaskIntoConstraints) {
                [roots addObject:child];
                child.translatesAutoresizingMaskIntoConstraints = YES;
            }
        }
        _constrainedRoots = roots;
        NSMutableArray *detached = [NSMutableArray array];
        for (NSLayoutConstraint *constraint in constraints)
            if (!constraint.active) [detached addObject:constraint];
        _stageConstraints = detached;
    } else if (route.closing && !route.live) {
        _stage = [[UIImageView alloc] initWithImage:route.stage];
        [_sheet addSubview:_stage];
        if (_cover && route.coverHeld) {
            _coverHidden = YES;
            route.coverHeld = NO;
        }
        CAGradientLayer *edge = [CAGradientLayer layer];
        edge.colors = @[(__bridge id)UIColor.blackColor.CGColor, (__bridge id)UIColor.clearColor.CGColor];
        _stage.layer.mask = edge;
    } else {
        _mask.backgroundColor = UIColor.blackColor.CGColor;
        _mask.cornerCurve = kCACornerCurveContinuous;
        _overlayColor = (__bridge id)overlay.layer.backgroundColor;
        // The render server draws the presented player where its animation is at display time, ahead of the frame
        // this follower read. Under the player's own mask the color moves with it; a sheet beside it trails its edges.
        if (route.opening && !_fill) {
            _overlayPaint = _sheet.backgroundColor;
            _sheet.backgroundColor = nil;
        }
        overlay.layer.backgroundColor = _overlayPaint.CGColor;
        _previousContents = overlay.layer.sublayerTransform;
    }
    if (_scene && (!_stage || carryPlayer)) {
        // Let titles and controls come through gradually as the bottom of
        // the sheet clears them. A captured stage already has its own fade.
        _lowerEdge = [CAGradientLayer layer];
        _lowerEdge.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
        _lowerEdge.endPoint = CGPointMake(.5, 1);
        if (carryPlayer) _stage.layer.mask = _lowerEdge;
        else {
            _lowerEdge.cornerCurve = kCACornerCurveContinuous;
            _mask = _lowerEdge;
        }
    }
    _previousMask = overlay.layer.mask;
    overlay.layer.mask = _mask;

    static NSUInteger logged;
    if (logged++ < 3) SGLog(@"player morph: card %@ r=%.0f, artwork %@, cover %@, screen r=%.0f", NSStringFromCGRect(card), radius,
                            NSStringFromCGRect(_barArtwork), _cover.image ? @"flown" : @"not flown", screenRadius());
    return self;
}

- (void)refreshFlyingCover {
    _cover.image = SGCurrentArtwork();
    [self prepareOpeningStill:_cover.image];
    _disc.artwork = _cover.image;
    if (!_cover.image) {
        [self unlockOpeningTarget];
        [self releaseHeader];
        _cover.hidden = YES;
        _landingArt.hidden = NO;
        [_disc removeFromSuperview];
        _disc = nil;
        [self syncCoverHold];
    }
}

- (void)prepareDisc:(CGRect)frame phase:(CFTimeInterval)phase {
    if (CGRectIsNull(frame) || CGRectIsEmpty(frame) || ![self fliesSleeve]) {
        [_disc removeFromSuperview];
        _disc = nil;
        return;
    }
    if (!_disc) {
        _disc = [SGRPlayerCoverCDView new];
        _disc.playbackVisible = NO;
        _disc.artwork = _cover.image;
        _disc.rotationPhase = phase;
        [_cover.superview insertSubview:_disc belowSubview:_cover];
    }
    if (!CGSizeEqualToSize(_disc.bounds.size, frame.size)) {
        [UIView performWithoutAnimation:^{
            self->_disc.bounds = (CGRect){CGPointZero, frame.size};
            [self->_disc layoutIfNeeded];
        }];
    }
}

- (void)placeDiscFromBar:(CGRect)bar to:(CGRect)target progress:(CGFloat)t alpha:(CGFloat)alpha {
    if (!_disc) return;
    CGFloat scale = lerp(bar.size.width, target.size.width, t) / _disc.bounds.size.width;
    _disc.transform = CGAffineTransformMakeScale(scale, scale);
    _disc.center = CGPointMake(lerp(CGRectGetMidX(bar), CGRectGetMidX(target), t),
                               lerp(CGRectGetMidY(bar), CGRectGetMidY(target), t));
    _disc.alpha = SGRPlayerCoverHidden() ? 0 : alpha;
}

- (void)placeInlineGlass:(CGRect)sheet radius:(CGFloat)radius progress:(CGFloat)t {
    _miniGlass.frame = _route.closing ? sheet : _sheet.bounds;
    SGShapeGlass(_miniGlass,radius,NO);
    _miniGlass.alpha = 1-ramp(.20,.65,t);
    _fill.frame = _sheet.bounds;
    _fill.alpha = _route.closing ? ramp(0,.16,t) : ramp(.12,.55,t);
    if (!_route.closing) _sheet.alpha = 1;
    // Keep container coordinates for both the CD and the sleeve inside the moving clip.
    _artClip.frame = sheet;
    _artClip.bounds = sheet;
    _artClip.layer.cornerRadius = radius;
}

- (CGRect)openingDestination:(CGRect)slot progress:(CGFloat)t {
    if (CGRectIsEmpty(slot)) {
        if (CGRectIsEmpty(_openingCover)) _openingCover = SGRPlayerOpeningCoverIn(_overlay);
        _slotFound = NO;
        return _openingCover;
    }
    if (CGRectIsEmpty(_openingCover) || t == 1) return slot;
    // At the point the cell arrives the sleeve must not move under a stationary finger.
    if (!_slotFound) {
        _slotProgress = t;
        _slotFound = YES;
    }
    return lerpRect(_openingCover, slot, ramp(_slotProgress, 1, t));
}

- (CGFloat)followFinger:(BOOL)interactive atTime:(CFTimeInterval)now progress:(CGFloat)t {
    UIPanGestureRecognizer *pan = _pan;
    if (interactive && pan.state == UIGestureRecognizerStateChanged) {
        CGFloat translation = [pan translationInView:pan.view].y;
        CGFloat height = _container.window.bounds.size.height;
        _elasticY = elasticOffset(translation, height, _route.opening);
        _releasedAt = 0;
        // UIKit's paused presentation can remain a fraction of a point short at fractionComplete == 1.
        if (_route.opening && -translation >= height) return 1;
    } else if (_elasticY != 0) {
        if (!_releasedAt) {
            _releasedAt = now;
            _releasedY = _elasticY;
            if (_route.opening && _releasedY < 0) return 1;
        }
        const CFTimeInterval recoilSeconds = .16;
        _elasticY = _releasedY * (1 - ramp(0, recoilSeconds, now - _releasedAt));
    }
    return t;
}
// Cancel the sheet translation and scale so the photo lines up
// on both sides of its edge. The moving gradient does the reveal.
// Only the background plane participates. Buttons and the flying sleeve
// stay above it, including when a shader owns the cover.
- (void)placeSceneIn:(UIView *)player sheet:(CGRect)sheet scale:(CGFloat)scale progress:(CGFloat)t {
    BOOL snapshot = _stage && !_stageConstraints;
    UIView *host = snapshot ? _sheet : (UIView *)SGRPlayerField();
    if (!host || (!snapshot && ![host isDescendantOfView:player]) || scale <= 0) {
        [_scene removeFromSuperlayer];
        return;
    }
    if (_scene.superlayer != host.layer) {
        if (snapshot) [host.layer insertSublayer:_scene below:_stage.layer];
        else {
            // The shader player and lyrics use 1 and 2 on this plane.
            _scene.zPosition = 3;
            [host.layer addSublayer:_scene];
        }
    }
    CGRect full = _container.bounds;
    CGFloat inverse = snapshot ? 1 : 1 / scale;
    CGPoint local = CGPointMake((full.origin.x - sheet.origin.x) * inverse, (full.origin.y - sheet.origin.y) * inverse);
    _scene.position = snapshot ? local : [host convertPoint:local fromView:player];
    _scene.transform = CATransform3DMakeScale(inverse, inverse, 1);
    _scene.mask.bounds = CGRectMake(0, 0, full.size.width, _sceneHeight * (1 - t));
}

// A visible source title would appear above the thumbnail, be cut in half by the
// growing cover, then appear again. The thumbnail clears the title about three
// quarters of the way up. Leave the row's own alpha and hit testing alone.
static const CGFloat kHeaderRevealStart = .75;
static const CGFloat kHeaderMaskRows = 4;
static CGPoint headerPosition(CGRect bounds, CGFloat t) {
    // Slide the transparent edge past the row first, ending with one opaque row.
    CGFloat travel = kHeaderMaskRows * bounds.size.height / (1 - kHeaderRevealStart);
    return CGPointMake(bounds.origin.x, bounds.origin.y + (t - 1) * travel);
}

- (void)releaseHeader {
    if (_headerReveal && _header.layer.mask == _headerReveal) _header.layer.mask = nil;
    _header = nil;
    _headerReveal = nil;
}

- (void)revealHeaderAt:(CGFloat)t flying:(BOOL)flying {
    UIView *row = _header;
    if (!flying || (row && ![row isDescendantOfView:_overlay])) {
        [self releaseHeader];
        return;
    }
    if (!row && t < 1) {
        row = SGRPlayerOpeningHeaderIn(_overlay);
        if (!row || row.layer.mask) return;
        _header = row;
        _headerReveal = [CAGradientLayer layer];
        _headerReveal.anchorPoint = CGPointZero;
        _headerReveal.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
        _headerReveal.startPoint = CGPointMake(.5, 1 / kHeaderMaskRows);
        _headerReveal.endPoint = CGPointMake(.5, 1);
        row.layer.mask = _headerReveal;
    }
    if (!_headerReveal) return;
    CGRect bounds = row.bounds;
    _headerReveal.bounds = CGRectMake(0, 0, bounds.size.width, kHeaderMaskRows * bounds.size.height);
    _headerReveal.position = headerPosition(bounds, t);
}

- (void)apply:(CGFloat)t presentation:(CALayer *)drawn {
    UIView *container = _container, *overlay = _overlay;
    if (!container || !overlay) return;
    t = MIN(1, MAX(0, t));
    // The model frame is already at the end. Before the first drawn frame the player is at the bar and transparent.
    CGPoint origin = drawn ? drawn.frame.origin : CGPointMake(overlay.frame.origin.x, _route.closing ? 0 : self.restY);
    CGFloat opacity = drawn ? drawn.opacity : 0;
    CGRect full = container.bounds;
    // Track the finger directly through halfway, then ease the remaining distance to zero
    // velocity at the thumbnail. The same curve runs backwards on cancellation.
    if (_route.closing && t < .5) {
        CGFloat remaining = t / .5;
        t *= remaining * (2 - remaining);
    }
    CGRect sheet = lerpRect(_card, full, t);
    // Stretch from the bottom edge instead of uncovering it on an upward pull.
    sheet.origin.y += _elasticY;
    sheet.size.height -= MIN(0, _elasticY);
    if (_scene || _route.staged) {
        // Meet both screen edges before the projected image is fully visible.
        CGFloat sides = ramp(0, _scene ? .48 : .75, t);
        sheet.origin.x = lerp(_card.origin.x, full.origin.x, sides);
        sheet.size.width = lerp(_card.size.width, full.size.width, sides);
    }
    CGFloat radius = lerp(_cardRadius, screenRadius(), t);
    CGFloat scale = full.size.width > 0 ? sheet.size.width / full.size.width : 1;
    CGSize size = overlay.bounds.size;
    CGFloat scaleY = _elasticY < 0 && size.height > 0 ? scale - _elasticY / size.height : scale;
    CGPoint middle = CGPointMake(size.width / 2, size.height / 2);
    CGPoint target = CGPointMake(sheet.origin.x - origin.x, sheet.origin.y - origin.y);
    // A point q of the player lands at middle + scale * (q - middle) + shift; the top left at target.
    CGPoint shift = CGPointMake(target.x - middle.x + scale * middle.x, target.y - middle.y + scaleY * middle.y);

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [UIView performWithoutAnimation:^{
        UIView *player = self->_stageConstraints ? self->_stage : overlay;
        BOOL flying = [self fliesSleeve];
        BOOL locked = self->_lockedOpeningTarget && flying;
        BOOL styled = SGRPlayerSkinShowing();
        CGRect coverInPlayer = self->_openingTarget, disc = CGRectNull;
        CFTimeInterval discPhase = 0;
        if (self->_cover.image && !styled) {
            // Measure in unscaled player coordinates. Finding the visible cell walks
            // every tilt and its ancestors, so skip it once the tap target is locked.
            if (!self->_stage) overlay.layer.sublayerTransform = CATransform3DIdentity;
            if (!locked) coverInPlayer = SGRPlayerCoverFrameIn(player);
            disc = SGRPlayerCoverCDFrameIn(player, &discPhase);
        }

        self->_sheet.frame = sheet;
        self->_sheet.layer.cornerRadius = radius;
        if (!self->_openingAnimated) {
            [self shade:sheet radius:radius progress:t prime:nil];
            CGFloat mini = self->_route.opening ? t : ramp(0, self->_fill ? .16 : .025, t);
            CGFloat miniScale = lerp(1, kMiniEndScale, mini);
            self->_landingControls.transform = CGAffineTransformMakeScale(miniScale, miniScale);
            if (self->_route.opening) [self focus:overlay.layer radius:kPlayerBlur * (1 - t)];
            else [self focus:(self->_landingControls ?: self->_barStandIn).layer radius:kMiniBlur * mini];
        }
        self->_landing.transform = CGAffineTransformMakeTranslation(0, MAX(0, self->_elasticY));
        if (self->_stageConstraints) {
            self->_stage.transform = CGAffineTransformMakeScale(scale, scaleY);
            self->_stage.center = CGPointMake(sheet.size.width / 2, size.height * scaleY / 2);
            self->_stage.alpha = ramp(.025, .25, t);
        } else if (self->_stage) {
            self->_stage.frame = CGRectMake(0, 0, sheet.size.width, size.height * scaleY);
            CAGradientLayer *edge = (CAGradientLayer *)self->_stage.layer.mask;
            edge.frame = self->_sheet.bounds;
            edge.startPoint = CGPointMake(.5, 1 - .35 * ramp(0,.25,1-t));
            edge.endPoint = CGPointMake(.5, 1.05);
            self->_stage.alpha = self->_route.leavingPage ? ramp(.2,.85,t) : ramp(.35,.85,t) * t;
        } else {
            self->_placedContents = CATransform3DScale(CATransform3DMakeTranslation(shift.x, shift.y, 0), scale, scaleY, 1);
            overlay.layer.sublayerTransform = self->_placedContents;
            self->_placed = YES;
            if (self->_route.opening) {
                // The mask shares the player's sublayer transform, including the translation to the sheet.
                // On a primed tap the render server interpolates in mask coordinates.
                // Keep that path when a pause or reversal hands control to the follower.
                BOOL primed = self->_tapMaskHeight && self->_elasticY == 0;
                CGFloat height = primed ? lerp(self->_tapMaskHeight, full.size.height, t) : sheet.size.height / scaleY;
                self->_mask.frame = CGRectMake(0, 0, full.size.width, height);
                self->_mask.cornerRadius = primed ? lerp(self->_tapMaskRadius, screenRadius(), t) : radius / scale;
            } else {
                self->_mask.frame = CGRectMake(target.x, target.y, sheet.size.width, sheet.size.height);
                self->_mask.cornerRadius = radius;
            }
        }
        if (self->_route.closing) {
            self->_dim.alpha = self->_scene.superlayer ? 0 : .25 * t;
            self->_sheet.alpha = ramp(0,.025,t);
            if (!self->_landing) self->_barMask.opacity = 1 - (self->_fill ? ramp(0,.16,t) : self->_sheet.alpha);
        } else {
            self->_sheet.alpha = opacity;
            self->_landing.alpha = 1 - opacity;
        }
        if (self->_miniGlass) [self placeInlineGlass:sheet radius:radius progress:t];
        if (self->_scene) {
            [self placeSceneIn:player sheet:sheet scale:scale progress:t];
            if (self->_lowerEdge) {
                if (self->_stageConstraints) self->_lowerEdge.frame = CGRectMake(0, 0, full.size.width, sheet.size.height / scale);
                self->_lowerEdge.startPoint = CGPointMake(.5, .82 + .1799 * t);
            }
        }

        [self syncCoverHold];
        if (self->_cover.image) {
            CGRect from = CGRectOffset(self->_barArtwork, 0, self->_elasticY);
            [self prepareDisc:CGRectIsNull(coverInPlayer) ? CGRectNull : disc phase:discPhase];
            if (self->_route.opening && !locked) {
                self->_lockedOpeningTarget = NO;
                if (flying) coverInPlayer = [self openingDestination:coverInPlayer progress:t];
                self->_openingTarget = coverInPlayer;
                if (self->_coverAnimated && !flying) [self clearCoverAnimation];
            }
            if (self->_disc) {
                self->_openingDisc = disc;
                [self placeDiscFromBar:from to:CGRectOffset(disc, 0, self->_elasticY) progress:t alpha:ramp(0.05, 0.35, t)];
            }
            if (CGRectIsNull(coverInPlayer)) {
                self->_cover.hidden = YES;
            } else {
                CGRect to = CGRectOffset(coverInPlayer, 0, self->_elasticY);
                self->_cover.hidden = NO;
                // Bounds × scale gives a quadratic flight on both the follower and the render server.
                CGFloat sleeve = lerp(kSleeveStartScale, 1, t);
                self->_cover.bounds = CGRectMake(0, 0, lerp(from.size.width / kSleeveStartScale, to.size.width, t),
                                                       lerp(from.size.height / kSleeveStartScale, to.size.height, t));
                self->_cover.center = CGPointMake(lerp(CGRectGetMidX(from), CGRectGetMidX(to), t),
                                                  lerp(CGRectGetMidY(from), CGRectGetMidY(to), t));
                self->_cover.transform = CGAffineTransformMakeScale(sleeve, sleeve);
                if (self->_sleeveWidth != coverInPlayer.size.width) {
                    self->_sleeveWidth = coverInPlayer.size.width;
                    self->_sleeveRadius = SGRPlayerCoverRadiusFor(self->_sleeveWidth, NO);
                }
                self->_cover.layer.cornerRadius = lerp(self->_barArtworkRadius, self->_sleeveRadius, t) / sleeve;
                // The field itself carries full-bleed art. Only fly to a real sleeve.
                self->_cover.alpha = flying ? 1 : 0;
            }
        }
        BOOL showing = flying && !self->_cover.hidden;
        self->_landingArt.hidden = showing;
        if (self->_route.opening) [self revealHeaderAt:t flying:showing];
    }];
    [CATransaction commit];
}

// Keep the opening mask, scale, landing fade, and flying cover advancing on the render server
// with Spotify's overlay animation so a main-thread stall on cold launch cannot float an
// unexpanded pill while the stationary landing card stays behind.
- (void)primeOpeningAnimations:(UIViewPropertyAnimator *)animator {
    if (!_route.opening || _stage || _inlineShift != 0 || !_placed || !_container || !_overlay) return;
    if (animator && !animator.isRunning) return;
    CABasicAnimation *position = layerAnimationForKeyPath(_overlay.layer, @"position");
    if (!position) return;
    CABasicAnimation *opacity = layerAnimationForKeyPath(_overlay.layer, @"opacity") ?: position;
    CGRect full = _container.bounds;
    [_overlay.layer addAnimation:openingMatch(position, @"sublayerTransform",
                                              [NSValue valueWithCATransform3D:_placedContents],
                                              [NSValue valueWithCATransform3D:CATransform3DIdentity])
                          forKey:@"sgr.morph.sublayerTransform"];
    CGRect maskFrom = _mask.bounds;
    CGRect maskTo = CGRectMake(0, 0, full.size.width, full.size.height);
    _tapMaskHeight = maskFrom.size.height;
    _tapMaskRadius = _mask.cornerRadius;
    [_mask addAnimation:openingMatch(position, @"bounds", [NSValue valueWithCGRect:maskFrom], [NSValue valueWithCGRect:maskTo])
                 forKey:@"sgr.morph.bounds"];
    [_mask addAnimation:openingMatch(position, @"position",
                                     [NSValue valueWithCGPoint:CGPointMake(full.size.width / 2, maskFrom.size.height / 2)],
                                     [NSValue valueWithCGPoint:CGPointMake(full.size.width / 2, full.size.height / 2)])
                 forKey:@"sgr.morph.position"];
    [_mask addAnimation:openingMatch(position, @"cornerRadius", @(_mask.cornerRadius), @(screenRadius()))
                 forKey:@"sgr.morph.cornerRadius"];
    if (_scene.superlayer) {
        UIView *field = (UIView *)SGRPlayerField();
        CGPoint end = [field convertPoint:CGPointZero fromView:_overlay];
        [_scene addAnimation:openingMatch(position, @"position", [NSValue valueWithCGPoint:_scene.position],
                                         [NSValue valueWithCGPoint:end]) forKey:@"sgr.morph.position"];
        [_scene addAnimation:openingMatch(position, @"transform.scale", @(_scene.transform.m11), @1)
                      forKey:@"sgr.morph.scale"];
        [_scene.mask addAnimation:openingMatch(position, @"bounds", [NSValue valueWithCGRect:_scene.mask.bounds],
                                              [NSValue valueWithCGRect:CGRectMake(0, 0, full.size.width, 0)])
                           forKey:@"sgr.morph.bounds"];
    }
    if (_lowerEdge) {
        [_lowerEdge addAnimation:openingMatch(position, @"startPoint", [NSValue valueWithCGPoint:_lowerEdge.startPoint],
                                             [NSValue valueWithCGPoint:CGPointMake(.5, .9999)]) forKey:@"sgr.morph.edge"];
    }
    [self shade:full radius:screenRadius() progress:1 prime:position];
    [_arrival addAnimation:openingMatch(position, kArrivalRadius, @(kPlayerBlur), @0) forKey:@"sgr.morph.blur"];
    if (_landing) {
        [_landing.layer addAnimation:openingMatch(opacity, @"opacity", @(1), @(0)) forKey:@"sgr.morph.opacity"];
        [_landingControls.layer addAnimation:openingMatch(position, @"transform.scale", @1, @(kMiniEndScale))
                                       forKey:@"sgr.morph.scale"];
    }
    if (_cover && !_cover.hidden && _cover.alpha > 0 && !CGRectIsNull(_openingTarget) && !CGRectIsEmpty(_openingTarget)) {
        CGRect from = CGRectMake(0, 0, _barArtwork.size.width / kSleeveStartScale, _barArtwork.size.height / kSleeveStartScale);
        CGRect to = CGRectMake(0, 0, _openingTarget.size.width, _openingTarget.size.height);
        [_cover.layer addAnimation:openingMatch(position, @"transform.scale", @(kSleeveStartScale), @1) forKey:@"sgr.morph.scale"];
        [_cover.layer addAnimation:openingMatch(position, @"bounds", [NSValue valueWithCGRect:from], [NSValue valueWithCGRect:to])
                            forKey:@"sgr.morph.bounds"];
        [_cover.layer addAnimation:openingMatch(position, @"position",
                                                [NSValue valueWithCGPoint:CGPointMake(CGRectGetMidX(_barArtwork), CGRectGetMidY(_barArtwork))],
                                                [NSValue valueWithCGPoint:CGPointMake(CGRectGetMidX(_openingTarget), CGRectGetMidY(_openingTarget))])
                            forKey:@"sgr.morph.position"];
        [_cover.layer addAnimation:openingMatch(position, @"cornerRadius", @(_barArtworkRadius / kSleeveStartScale), @(_sleeveRadius))
                            forKey:@"sgr.morph.cornerRadius"];
        if (_headerReveal) {
            CGRect row = _header.bounds;
            [_headerReveal addAnimation:openingMatch(position, @"position",
                [NSValue valueWithCGPoint:headerPosition(row, 0)], [NSValue valueWithCGPoint:headerPosition(row, 1)])
                                 forKey:@"sgr.morph.position"];
        }
        if (_disc) {
            [_disc.layer addAnimation:openingMatch(position, @"transform.scale", @(_barArtwork.size.width / _openingDisc.size.width), @1)
                               forKey:@"sgr.morph.scale"];
            [_disc.layer addAnimation:openingMatch(position, @"position",
                                                   [NSValue valueWithCGPoint:CGPointMake(CGRectGetMidX(_barArtwork), CGRectGetMidY(_barArtwork))],
                                                   [NSValue valueWithCGPoint:CGPointMake(CGRectGetMidX(_openingDisc), CGRectGetMidY(_openingDisc))])
                               forKey:@"sgr.morph.position"];
            [_disc.layer addAnimation:openingMatch(opacity, @"opacity", @0, @1) forKey:@"sgr.morph.opacity"];
        }
        _coverAnimated = YES;
        // Lock every primed tap-open cover flight (cold or warm) to its target until finish or
        // interactive takeover so a mid-flight hitch or transient slot cannot desync the cover.
        _lockedOpeningTarget = YES;
    }
    _openingAnimator = animator;
    _hasOpeningAnimator = animator != nil;
    _openingAnimated = YES;
    if (animator && !_commitObserver) {
        __weak typeof(self) weak = self;
        // Clear primed animations before Core Animation commits (order 2000000) if the caller pauses
        // or stops the animator later in the same runloop turn.
        _commitObserver = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, kCFRunLoopBeforeWaiting, false, 0,
            ^(CFRunLoopObserverRef observer, CFRunLoopActivity activity) {
                SGRPlayerMorph *strong = weak;
                if (!strong) return;
                if (strong->_commitObserver == observer) {
                    CFRelease(strong->_commitObserver);
                    strong->_commitObserver = NULL;
                }
                if (strong->_hasOpeningAnimator && (!strong->_openingAnimator || !strong->_openingAnimator.isRunning)) {
                    [strong clearOpeningAnimations];
                }
            });
        CFRunLoopAddObserver(CFRunLoopGetMain(), _commitObserver, kCFRunLoopCommonModes);
    }
}

- (void)unlockOpeningTarget {
    if (!_lockedOpeningTarget) return;
    // The real slot may have arrived while Core Animation owned the flight.
    // Blend from that flight's destination just as we do on a cold drag.
    _openingCover = _openingTarget;
    _slotFound = NO;
    _lockedOpeningTarget = NO;
    [self clearCoverAnimation];
}

- (void)clearCoverAnimation {
    if (!_coverAnimated) return;
    _coverAnimated = NO;
    [_cover.layer removeAnimationForKey:@"sgr.morph.scale"];
    [_disc.layer removeAnimationForKey:@"sgr.morph.scale"];
    [_disc.layer removeAnimationForKey:@"sgr.morph.position"];
    [_disc.layer removeAnimationForKey:@"sgr.morph.opacity"];
    [_cover.layer removeAnimationForKey:@"sgr.morph.bounds"];
    [_cover.layer removeAnimationForKey:@"sgr.morph.position"];
    [_cover.layer removeAnimationForKey:@"sgr.morph.cornerRadius"];
    [_headerReveal removeAnimationForKey:@"sgr.morph.position"];
}

- (void)clearOpeningAnimations {
    if (_commitObserver) {
        CFRunLoopObserverInvalidate(_commitObserver);
        CFRelease(_commitObserver);
        _commitObserver = NULL;
    }
    [self clearCoverAnimation];
    if (!_openingAnimated) return;
    _openingAnimated = NO;
    _hasOpeningAnimator = NO;
    [_overlay.layer removeAnimationForKey:@"sgr.morph.sublayerTransform"];
    [_mask removeAnimationForKey:@"sgr.morph.bounds"];
    [_mask removeAnimationForKey:@"sgr.morph.position"];
    [_mask removeAnimationForKey:@"sgr.morph.cornerRadius"];
    [_landing.layer removeAnimationForKey:@"sgr.morph.opacity"];
    [_landingControls.layer removeAnimationForKey:@"sgr.morph.scale"];
    [_arrival removeAnimationForKey:@"sgr.morph.blur"];
    [_shadowField removeAllAnimations];
    [_shadow removeAllAnimations];
    [_exterior removeAllAnimations];
    [_scene removeAllAnimations];
    [_scene.mask removeAllAnimations];
    [_lowerEdge removeAnimationForKey:@"sgr.morph.edge"];
}
- (void)landOpeningCoverAtProgress:(CGFloat)progress cancelled:(BOOL)cancelled {
    if (_route.opening && progress == 1 && !cancelled && [self fliesSleeve]) SGRPlayerLandOpeningCover(_overlay);
}

- (void)finish {
    if (_route.retired) return;
    _route.retired = YES;
    self.attachment.retired = nil;
    [self.attachment removeFromSuperview];
    self.attachment = nil;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    UIView *overlay = _overlay;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _lockedOpeningTarget = NO;
    [self clearOpeningAnimations];
    [self releaseHeader];
    [_scene removeFromSuperlayer];
    _scene = nil;
    [self removeBlur];
    [_shadowField removeFromSuperlayer];
    [_dim removeFromSuperview];
    if (_placed && CATransform3DEqualToTransform(overlay.layer.sublayerTransform, _placedContents))
        overlay.layer.sublayerTransform = _previousContents;
    if (overlay.layer.mask == _mask) overlay.layer.mask = _previousMask;
    for (UIView *child in _constrainedRoots) child.translatesAutoresizingMaskIntoConstraints = NO;
    _constrainedRoots = nil;
    if (_stageConstraints && overlay) {
        NSUInteger index = 0;
        for (UIView *child in _stage.subviews) [overlay insertSubview:child atIndex:index++];
        [NSLayoutConstraint activateConstraints:_stageConstraints];
        _stageConstraints = nil;
    }
    if (!_stage && CGColorEqualToColor(overlay.layer.backgroundColor, _overlayPaint.CGColor))
        overlay.layer.backgroundColor = (__bridge CGColorRef)_overlayColor;
    _overlayColor = nil;
    _overlayPaint = nil;
    [self restoreBarMask];
    [_sheet removeFromSuperview];
    [_landing removeFromSuperview];
    [_openingStill removeFromSuperview];
    [_miniGlass removeFromSuperview];
    [_artClip removeFromSuperview];
    if (SGBelowiOS26()) SGRRetireBarStandIn(_barStandIn);
    if (_miniGlass) SGRRestoreInlineGlass();
    [_disc removeFromSuperview];
    _disc = nil;
    [_cover removeFromSuperview];
    _sheet = nil;
    _mask = _previousMask = nil;
    if (_route.opening) SGRPlayerOpeningCoverChanged(overlay, NO);
    [CATransaction commit];
    if (_coverHidden) SGRPlayerSetCoverHidden(NO);
    _coverHidden = NO;
    _cover = nil;
    if (!_route.drag) [SGRExtraCovers() claim:self active:NO];
    SGRPlayerFieldMorphChanged(self, NO);
}

- (void)dealloc {
    [_scene removeFromSuperlayer];
    if (_commitObserver) {
        CFRunLoopObserverInvalidate(_commitObserver);
        CFRelease(_commitObserver);
    }
}
@end

// Deliver a cancellation to Spotify alone. The real pan can also belong to a scroll view;
// changing its state or translation would change what the other targets receive.
@interface SGRCancelledDismissPan : UIPanGestureRecognizer
@property(nonatomic, weak) UIView *sourceView;
@end
@implementation SGRCancelledDismissPan
- (UIView *)view { return self.sourceView; }
- (UIGestureRecognizerState)state { return UIGestureRecognizerStateCancelled; }
@end

static UIPanGestureRecognizer *dismissPan(UIPanGestureRecognizer *pan, CGFloat originY) {
    if (pan.state != UIGestureRecognizerStateEnded) return pan;
    UIView *view = pan.view;
    const CGFloat minimumTravelPt = 110, flickPtPerSecond = 600;
    if ([pan translationInView:view].y - originY >= minimumTravelPt || [pan velocityInView:view].y >= flickPtPerSecond) return pan;
    SGRCancelledDismissPan *cancel = [SGRCancelledDismissPan new];
    cancel.sourceView = view;
    return cancel;
}

#pragma mark - Compact overlay transition

// 9.1.90 presents the player with MainUI_TabBarUIImpl.CompactOverlayTransition, a UIKit animator that moves the
// player up from below the screen (animateTransition:, and startInteractiveTransition: for a drag) with its own
// stand-ins (npbSnapshotView, tabBarSnapshotView; BarTransition.x). A display link reads how far up Spotify's animation
// has the player and morphs to match. The close lives until its animator finishes or stops. The opening
// follower also watches for the end of motion because an interactive open can leave animation keys behind.
static const CFTimeInterval kGiveUp = 0.9;   // ticking with no move this long; UIKit's whole presentation runs about 0.5 s
static const float kCloseSpeed = 1.5;         // how much faster than Spotify's a close it runs on its own plays
static const CGFloat kDepartedProgress = 0.05; // the player has left the bar once this far up
static const CGFloat kAtRestPt = 1.5;          // the player is back at the bar within this of its rest

@interface SGRMorphFollower : NSObject
@property (nonatomic, strong) SGRPlayerMorph *morph;
@property (nonatomic, weak) UIView *container, *overlay;
@property (nonatomic, weak) id<UIViewControllerContextTransitioning> context;
@property (nonatomic, strong) CADisplayLink *link;
@property (nonatomic) NSInteger still;
@property (nonatomic) CGFloat lastY;
@property (nonatomic) CFTimeInterval settledSince;   // when it last moved or was driven by a finger, or began
@property (nonatomic) CFTimeInterval lastTick;
@property (nonatomic) BOOL sped;                     // the container's layer runs at kCloseSpeed until let go
@property (nonatomic) BOOL departed;                 // the player has been seen away from the bar
@property (nonatomic,weak) UIViewPropertyAnimator *animator;
@property (nonatomic) BOOL closing;
- (void)finish;
@end

// The container's clock runs at `speed` from now on, continuing from where its animations are.
static void runAtSpeed(CALayer *layer, float speed) {
    CFTimeInterval now = CACurrentMediaTime(), local = [layer convertTime:now fromLayer:nil];
    layer.speed = speed;
    layer.beginTime = layer.superlayer ? [layer.superlayer convertTime:now fromLayer:nil] : now;
    layer.timeOffset = local;
}

@implementation SGRMorphFollower
- (void)tick:(CADisplayLink *)link {
    if (!self.link) return;
    UIView *container = self.container, *overlay = self.overlay;
    if (!container || !overlay || !overlay.window || SGRReduceMotion() ||
        ((self.closing || self.animator) && self.animator.state != UIViewAnimatingStateActive)) {
        [self finish];
        return;
    }
    CALayer *drawn = overlay.layer.presentationLayer;
    CGFloat rest = self.morph.restY > 0 ? self.morph.restY : container.bounds.size.height;
    // An open's first frame has no presentation layer yet and its model already holds the end; Spotify starts it at the bar.
    CGFloat y = drawn ? drawn.frame.origin.y : self.closing ? 0 : rest;
    CGFloat t = rest > 0 ? MIN(1, MAX(0, 1 - y / rest)) : 1;
    // A paused dismissal can still present just above the bar at the animator's exact endpoint.
    if (self.closing && self.context.isInteractive && !self.animator.isRunning && self.animator.fractionComplete == 1)
        t = 0;
    CFTimeInterval now = CACurrentMediaTime();
    BOOL interactive = self.context.isInteractive;
    if (self.closing) {
        t = [self.morph followFinger:interactive atTime:now progress:t];
        [self.morph apply:t presentation:drawn];
        return;
    }
    BOOL cancelled = self.context.transitionWasCancelled;
    BOOL external = !interactive && hasExternalAnimations(overlay.layer);
    if (interactive || cancelled) {
        [self.morph unlockOpeningTarget];
    }
    if (interactive || cancelled || overlay.layer.speed == 0 ||
        (self.morph.hasOpeningAnimator && (!self.morph.openingAnimator || !self.morph.openingAnimator.isRunning)) ||
        (drawn && !external)) {
        [self.morph clearOpeningAnimations];
    }
    t = [self.morph followFinger:interactive atTime:now progress:t];
    [self.morph apply:t presentation:drawn];
    BOOL moved = fabs(y - self.lastY) > 0.5;
    // A cancelled interactive open can leave a completed UIKit animation key on the player after it is back at the bar,
    // which is not motion. Only once the player has left the bar: an open's first frames sit there too, easing out.
    if (t > kDepartedProgress) self.departed = YES;
    BOOL atRest = self.departed && !interactive && fabs(y - rest) < kAtRestPt;
    BOOL moving = moved || interactive || self.morph.elasticY != 0 || (!atRest && external);
    self.lastY = y;
    self.still = moving ? 0 : self.still + 1;
    // Let go once still, or kGiveUp after it last moved whatever the layer holds: a mask and a transform left on the player
    // would keep its glass buttons from drawing. Counted from the last move and over ticks only, so a stall of the main
    // thread before the slide (a cold open's first layout) does not use it up.
    if (interactive || moved || !self.settledSince || now - self.lastTick > kGiveUp / 4) self.settledSince = now;
    self.lastTick = now;
    if (self.still >= 3 || now - self.settledSince > kGiveUp) {
        [self.morph landOpeningCoverAtProgress:t cancelled:cancelled];
        [self finish];
    }
}
- (void)finish {
    if (!self.link) return;
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIApplicationWillResignActiveNotification object:nil];
    static NSUInteger logged;
    if (logged++ < 3) SGLog(@"player morph: released %@", self.closing ? @"close" : @"follower");
    [self.link invalidate];
    self.link = nil;
    // Back to 1 from where its animations are, so a close Spotify has not finished does not jump back.
    if (self.sped) runAtSpeed(self.container.layer, 1);
    [self.morph finish];
    self.morph = nil;
}
@end

@interface SGStoredField : NSObject
+ (BOOL)supportsField:(NSString *)name on:(id)object ofClass:(Class)cls;
+ (id)field:(NSString *)name on:(id)object ofClass:(Class)cls;
@end

static UIView *ivarOf(id object, const char *name) {
    return [SGStoredField field:@(name) on:object ofClass:UIView.class];
}

static void retireWithOverlay(SGRPlayerMorph *morph, UIView *overlay, SGRMorphFollower *visual, UIViewPropertyAnimator *animator) {
    SGRMorphAttachment *attachment = [SGRMorphAttachment new];
    [overlay addSubview:attachment];
    // stopAnimation:YES discards the animator's completion before returning. The overlay owns the visual until retirement.
    attachment.retired = ^{ [visual finish]; };
    [attachment retireOnStop:animator];
    morph.attachment = attachment;
}

static BOOL hasSnapshotFields(id transition) {
    return [SGStoredField supportsField:@"npbSnapshotView" on:transition ofClass:UIView.class] &&
           [SGStoredField supportsField:@"tabBarSnapshotView" on:transition ofClass:UIView.class];
}

// A tap can commit the overlay's transparent endpoint inside Spotify's setup. Capture
// the controls before starting it, without the sleeve. A page has already been put away
// in the model, so preserve the last displayed window instead.
static UIView *captureStage(SGRMorphRoute *route) {
    UIView *overlay = route.overlay;
    UIView *presented = nil;
    UIView *source = route.leavingPage ? overlay.window : overlay;
    CGRect bounds = source.bounds;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:bounds];
    UIImage *(^capture)(BOOL) = ^UIImage *(BOOL updates) {
        __block BOOL drawn;
        UIImage *frame = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            drawn = [source drawViewHierarchyInRect:bounds afterScreenUpdates:updates];
        }];
        return drawn ? frame : nil;
    };
    if (!route.leavingPage && SGCurrentArtwork() && !CGRectIsNull(SGRNowPlayingArtworkFrameIn(overlay,NULL))) {
        // Drawing with updates commits the hidden sleeve before the flyer exists.
        // Keep the displayed player above, but outside, the captured hierarchy.
        UIImage *current = capture(YES);
        if (!current) return nil;
        presented = [[UIImageView alloc] initWithImage:current];
        presented.frame = overlay.frame;
        [overlay.superview insertSubview:presented aboveSubview:overlay];
        SGRPlayerSetCoverHidden(YES);
        route.coverHeld = YES;
    }
    route.stage = capture(!route.leavingPage);
    return presented;
}

static void followTransition(id transition, id<UIViewControllerContextTransitioning> context, SGRMorphRoute *route) {
    if (SGRReduceMotion() || !context || !hasSnapshotFields(transition)) return;
    UIView *container = context.containerView;
    if (container.traitCollection.horizontalSizeClass == UIUserInterfaceSizeClassRegular) return;
    UIViewController *to = [context viewControllerForKey:UITransitionContextToViewControllerKey];
    UIView *overlay = to.isBeingPresented ? [context viewForKey:UITransitionContextToViewKey] : [context viewForKey:UITransitionContextFromViewKey];
    if (!overlay || overlay.superview != container || !overlay.window) return;
    UIViewPropertyAnimator *animator = [SGStoredField field:@"animator" on:transition ofClass:UIViewPropertyAnimator.class];
    if (route.closing && (!animator || ivarOf(transition, "overlayView") != overlay)) {
        if (route.drag) return;
        route.closing = route.staged = NO;
    }
    if (route.closing && !route.live && !route.stage) return;
    if (route.opening) route.openingColor = SGRPlayerOpeningColor();
    SGRPlayerMorph *morph = [[SGRPlayerMorph alloc] initWithContainer:container overlay:overlay bar:ivarOf(transition, "npbSnapshotView") route:route];
    if (!morph) return;
    if (!SGBelowiOS26()) SGRDropTabStandIn(ivarOf(transition, "tabBarSnapshotView"));
    SGRMorphFollower *follower = [SGRMorphFollower new];
    follower.morph = morph;
    follower.container = container;
    follower.overlay = overlay;
    follower.context = context;
    follower.lastY = CGFLOAT_MAX;
    follower.closing = route.closing;
    if (!to.isBeingPresented && !route.closing) {
        runAtSpeed(container.layer, kCloseSpeed);
        follower.sped = YES;
    }
    follower.link = [CADisplayLink displayLinkWithTarget:follower selector:@selector(tick:)];
    if (animator) retireWithOverlay(morph,overlay,follower,animator);
    if (SGBelowiOS26() || route.closing) {
        follower.animator = animator;
        __weak typeof(follower) weak = follower;
        [follower.animator addCompletion:^(UIViewAnimatingPosition position) { [weak finish]; }];
    }
    [NSNotificationCenter.defaultCenter addObserver:follower selector:@selector(finish)
                                               name:UIApplicationWillResignActiveNotification object:nil];
    follower.link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
    [follower.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    route.visual = follower;
    objc_setAssociatedObject(transition, &kMorphOwner, route, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRPlayerFieldMorphChanged(morph, YES);
    [follower tick:follower.link];
    if (route.opening && !context.isInteractive) [morph primeOpeningAnimations:animator];
    static NSUInteger logged;
    if (logged++ < 3) SGLog(@"player morph: follows CompactOverlayTransition (%@)", to.isBeingPresented ? @"open" : @"close");
}

static void syncRoute(SGRMorphRoute *route,id transition) {
    if (!SGBelowiOS26() && !route.drag) return;
    UIView *overlay = route.overlay;
    if (overlay && objc_getAssociatedObject(overlay,&kMorphOwner) != route) return;
    if (route.retired) {
        if (SGBelowiOS26()) SGRRetireBarStandIn(ivarOf(transition,"npbSnapshotView"));
        SGRDropTabStandIn(ivarOf(transition,"tabBarSnapshotView"));
        return;
    }
    if (!overlay) return;
    SGRPlayerMorph *morph = route.morph;
    if (morph) [morph synchronizeStandIns:transition bar:ivarOf(transition,"npbSnapshotView")];
    else SGRSyncCompactStandIns(transition,NO,NO);
}

static void compactTransition(id transition, id<UIViewControllerContextTransitioning> context, BOOL interactive, void (^original)(void)) {
    if (!context) { original(); return; }
    // Re-entry is Spotify continuing the same transition, not another snapshot or visual owner.
    NSMapTable *entered = objc_getAssociatedObject(context, &kEnteredTransitions);
    SGRMorphRoute *existing = [entered objectForKey:transition];
    if (existing) {
        original();
        syncRoute(existing,transition);
        return;
    }
    if (!entered) {
        entered = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory|NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
        objc_setAssociatedObject(context, &kEnteredTransitions, entered, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL opening = [context viewControllerForKey:UITransitionContextToViewControllerKey].isBeingPresented;
    UIView *overlay = [context viewForKey:opening ? UITransitionContextToViewKey : UITransitionContextFromViewKey];
    SGRMorphRoute *previous = objc_getAssociatedObject(overlay, &kMorphOwner);
    [previous.visual finish];
    SGRMorphRoute *route = [SGRMorphRoute new];
    route.overlay = overlay;
    [entered setObject:route forKey:transition];
    if (overlay) objc_setAssociatedObject(overlay, &kMorphOwner, route, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    route.opening = opening;
    route.closing = !opening;
    route.drag = !opening && interactive;
    route.staged = !opening && !interactive && sMusicCloseEnabled;
    route.leavingPage = !opening && [sLeavingPage isDescendantOfView:overlay];
    sLeavingPage = nil;
    // A still cannot carry the player's clocks or the video and GPU surfaces.
    // A dismissed page on a tap has already been put away and needs its last frame.
    if (route.closing) {
        route.live = route.drag ? (route.leavingPage || [SGRPlayerField() isDescendantOfView:overlay])
                                : (!route.leavingPage && SGRPlayerCoverHidden());
        route.leavingPage |= SGRPlayerCoverHidden();
    }
    NSObject *setup = [NSObject new];
    UIView *presented = nil;
    [SGRExtraCovers() claim:setup active:YES];
    @try {
        if (route.closing && !route.live && !SGRReduceMotion() && overlay.window && !CGRectIsEmpty(overlay.bounds) &&
            context.containerView.traitCollection.horizontalSizeClass != UIUserInterfaceSizeClassRegular &&
            hasSnapshotFields(transition) && [SGStoredField supportsField:@"overlayView" on:transition ofClass:UIView.class])
            presented = captureStage(route);
        // Spotify can commit the reused pager inside its animator, before the first morph tick.
        if (opening) SGRPlayerOpeningCoverChanged(overlay, YES);
        original();
        if (objc_getAssociatedObject(overlay, &kMorphOwner) == route) {
            if (opening) SGRPlayerOpeningCoverChanged(overlay, YES);
            followTransition(transition, context, route);
            syncRoute(route,transition);
        }
    } @finally {
        if (opening && !route.morph && objc_getAssociatedObject(overlay, &kMorphOwner) == route)
            SGRPlayerOpeningCoverChanged(overlay, NO);
        [presented removeFromSuperview];
        route.stage = nil;
        if (route.coverHeld) SGRPlayerSetCoverHidden(NO);
        [SGRExtraCovers() claim:setup active:NO];
    }
}

// Present and both dismiss actions write the same activeTransition. A competing
// pan can replace the paused opener, leaving its release with nothing to resume.
@interface SGRCompactPull : NSObject
@property(nonatomic, weak) UIPanGestureRecognizer *owner;
@property(nonatomic, weak) UIViewPropertyAnimator *settling;
@end
@implementation SGRCompactPull
@end

static char kCompactPull;
static id activeTransition(id coordinator) {
    id delegate = [SGStoredField field:@"transitioningDelegate" on:coordinator ofClass:NSObject.class];
    return delegate ? [SGStoredField field:@"activeTransition" on:delegate ofClass:NSObject.class] : nil;
}

static void trackFinger(id coordinator, UIPanGestureRecognizer *pan, BOOL opening) {
    if (pan.state != UIGestureRecognizerStateChanged) return;
    SGRMorphRoute *route = objc_getAssociatedObject(activeTransition(coordinator), &kMorphOwner);
    if (route.opening == opening) route.morph.pan = pan;
}

static BOOL competingPan(id coordinator, UIPanGestureRecognizer *pan) {
    static char ignored;
    UIGestureRecognizerState state = pan.state;
    BOOL began = state == UIGestureRecognizerStateBegan;
    BOOL blocked = !began && objc_getAssociatedObject(pan, &ignored);
    SGRCompactPull *pull = objc_getAssociatedObject(coordinator, &kCompactPull);
    if (pull && (pull.owner || pull.settling.state == UIViewAnimatingStateActive)) blocked = YES;
    // A rejected stream's terminal action could cancel a later pull.
    if (began || blocked)
        objc_setAssociatedObject(pan, &ignored, blocked && state <= UIGestureRecognizerStateChanged ? @YES : nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return blocked;
}

%group SGRCompactPresent
%hook _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator
- (void)handlePresentPan:(UIPanGestureRecognizer *)pan {
    SGRCompactPull *pull = objc_getAssociatedObject(self, &kCompactPull);
    UIGestureRecognizerState state = pan.state;
    if (state == UIGestureRecognizerStateBegan) {
        if (!SGEnabled(SGRKeyPlayerPullUp) || competingPan(self, pan)) return;
        pull = [SGRCompactPull new];
        pull.owner = pan;
        objc_setAssociatedObject(self, &kCompactPull, pull, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (pull.owner != pan) return;
    BOOL terminal = state >= UIGestureRecognizerStateEnded;
    if (terminal) {
        id transition = activeTransition(self);
        if (transition) pull.settling = [SGStoredField field:@"animator" on:transition ofClass:UIViewPropertyAnimator.class];
    }
    %orig;
    trackFinger(self, pan, YES);
    if (terminal) pull.owner = nil;
}
%end
%end

%group SGRCompactDismiss
%hook _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator
- (void)handleDismissPan:(UIPanGestureRecognizer *)pan {
    if (competingPan(self, pan)) return;
    %orig(dismissPan(pan, 0));
    trackFinger(self, pan, NO);
}
%end
%end

%group SGRCompactScrollDismiss
%hook _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator
- (void)scrollPanAction:(UIPanGestureRecognizer *)pan {
    // The scroll pan can travel through content before Spotify starts its interactive dismissal.
    static char originKey;
    UIGestureRecognizerState state = pan.state;
    NSNumber *origin = objc_getAssociatedObject(pan, &originKey);
    if (competingPan(self, pan)) {
        if (origin) objc_setAssociatedObject(pan, &originKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (state == UIGestureRecognizerStateChanged) {
        %orig;
        trackFinger(self, pan, NO);
        BOOL dismissing = [[SGStoredField field:@"isDismissing" on:self ofClass:NSNumber.class] boolValue];
        if (dismissing != (origin != nil)) {
            NSNumber *start = dismissing ? @([pan translationInView:pan.view].y) : nil;
            objc_setAssociatedObject(pan, &originKey, start, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } else {
        if (origin) objc_setAssociatedObject(pan, &originKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        %orig(origin ? dismissPan(pan, origin.doubleValue) : pan);
    }
}
%end
%end

static void installCompactDismiss(void) {
    Class gestures = NSClassFromString(@"_TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator");
    if (SGWGMethodMatches(class_getInstanceMethod(gestures, @selector(handlePresentPan:)), "v", @[@"@"])) {
        %init(SGRCompactPresent);
    }
    if (SGWGMethodMatches(class_getInstanceMethod(gestures, @selector(handleDismissPan:)), "v", @[@"@"])) {
        %init(SGRCompactDismiss);
    }
    if (SGWGMethodMatches(class_getInstanceMethod(gestures, @selector(scrollPanAction:)), "v", @[@"@"])) {
        %init(SGRCompactScrollDismiss);
    }
}

%group SGRCompactMorph
%hook _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    compactTransition(self, context, context.isInteractive, ^{
        %orig;
    });
}
- (void)startInteractiveTransition:(id<UIViewControllerContextTransitioning>)context {
    compactTransition(self, context, YES, ^{
        %orig;
    });
}
%end

%end

BOOL SGRCompactMorphSupported(Class compact) {
    return SGWGMethodMatches(class_getInstanceMethod(compact, @selector(animateTransition:)), "v", @[@"@"]) &&
        SGWGMethodMatches(class_getInstanceMethod(compact, @selector(startInteractiveTransition:)), "v", @[@"@"]) &&
        SGWGMethodMatches(class_getInstanceMethod(compact, @selector(transitionDuration:)), "d", @[@"@"]);
}
%ctor {
    if (!SGRedesignedUI()) return;
    Class compact = NSClassFromString(@"_TtC19MainUI_TabBarUIImpl24CompactOverlayTransition");
    BOOL supported = SGRCompactMorphSupported(compact);
    sMusicCloseEnabled = supported && SGHidden(SGRKeyPlayerMusicClose);
    if (supported) {
        %init(SGRCompactMorph);
        installCompactDismiss();
    } else {
        SGLog(@"player morph: compact animator API unavailable");
    }
}
