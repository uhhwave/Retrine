// Artist redesign: the header the playlist and album pages have. The photo runs full bleed across the top
// of the page and dissolves into the page's color; the name and the monthly listeners are centered on the
// bottom of that dissolve; and under them one row -- Info, Play, and Follow.
//
// Tree (trees/clean/artist/01.txt:37-170). The header is TemplateKit's HeaderContainer, 568pt, the first view
// of the page's stack, holding an element view that holds the ImageHeaderView:
//
//     UIView 402x424 clips                    the photo (Components.Header.UI.ArtworkImage) and a gradient
//     UIView {16, 334}                        the name, Encore.AdaptiveTitle, 45pt
//     ImageHeaderView.VerifiedBadge           "Verified by Spotify"
//     Components.Header.UI.Metadata           "58,4M monthly listeners"
//     UIStackView {4, 456} 394x48             explore, Follow (Curation.FollowButtonElementKit.FollowButton,
//                                             a text button), more, Components.UI.ShuffleButton, and
//                                             header-play-button
//     UIStackView {0, 504} 402x64             Components.UI.ArtistHeadline, "Pre-save the upcoming album"
//     HeaderForegroundView                    the 100pt navigation bar with the name, shown collapsed
//
// Scrolled (02.txt:26-30), the container keeps its 568pt and scrolls away with the page, while the element
// view slides down inside it and the ImageHeaderView shrinks to the 100pt bar, pinned at the top of the
// screen. So the photo and the redesign's text are the container's, not the ImageHeaderView's: in the header
// view they would be pinned at the top with it. The bar stays Spotify's, drawing the name once the page is
// scrolled, with its gradient masked out as the album's is.
//
// Everything else of the ImageHeaderView is drawn by nothing (an empty mask) and takes no touches: the badge,
// Explore, and the headline go with it -- the headline's pre-save is also the list's own Release Countdown
// section. The Kit's SGRHeaderInfo reads the name and the listeners off Spotify's concealed labels and draws
// and fires Spotify's shuffle, play and Follow, Follow as a glyph from the collection (SGArtistFollow.x). More stays in Spotify's row, where the row needs it (ArtistField.x), and the Kit's pinned ⋯
// (SGRPinnedMore) draws and fires it from the top trailing corner of the page, level with the back button.
//
// With the Portrait or Circle header style (ArtistPhotoShape.h) the same photo views stand in a shape under the page's
// bar, over a blur of the photo that has dissolved into the page by the time the name starts below the shape. As the
// page scrolls the shape shrinks onto the name, never under the bar, and is gone before it.
#import "Redesigned/Kit/SGRMotionBudget.h"
#import "Shared/ArtistProfile/SGArtistIdentity.h"
#import "Shared/ArtistProfile/SGArtistProfileClip.h"
#import "Shared/ArtistProfile/SGArtistProfileMenu.h"
static char kBoundHeroKey;
#ifndef SG_ARTIST_HEADER_ARTWORK_TEST
#import "Shared/ArtistProfile/SGArtistAIBadge.h"
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Kit/SGRCoverRead.h"
#import "Redesigned/Kit/SGRHeroVeil.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#import "Shared/Navigation/Links.h"
#import "Redesigned/Album/Album.h"
#import "Artist.h"
#import "ArtistArtwork.h"
#import "ArtistLogoBinding.h"
#import "ArtistLogoEffect.h"
#import "ArtistPhotoShape.h"
#import "ArtistShuffleHold.h"

static NSString *canonicalArtist(NSString *identifier) {
    if (identifier.length != 22) return nil;
    for (NSUInteger i = 0; i < identifier.length; i++) {
        unichar c = [identifier characterAtIndex:i];
        if (!(('0' <= c && c <= '9') || ('a' <= c && c <= 'z') || ('A' <= c && c <= 'Z'))) return nil;
    }
    return [@"spotify:artist:" stringByAppendingString:identifier];
}

NSString *SGRArtistURI(UIView *page, NSString *moreIdentifier) {
    NSString *controller = nil;
    for (UIResponder *responder = page; responder; responder = responder.nextResponder) {
        if (![responder isKindOfClass:UIViewController.class] || ![responder respondsToSelector:@selector(spt_pageURI)]) continue;
        id uri = [(id)responder performSelector:@selector(spt_pageURI)];
        if (!uri) continue;
        NSString *value = [uri isKindOfClass:NSURL.class] ? [uri absoluteString] : nil;
        if (![value hasPrefix:@"spotify:artist:"]) {
            // NSURL can escape the artist separator along with a non-ASCII identifier.
            if ([value.stringByRemovingPercentEncoding.lowercaseString hasPrefix:@"spotify:artist:"]) return nil;
            continue;
        }
        controller = canonicalArtist([value substringFromIndex:@"spotify:artist:".length]);
        if (!controller) return nil;
        break;
    }
    NSString *prefix = @"Components.UI.ContextMenuButton-";
    if (!moreIdentifier || [moreIdentifier isEqual:@"Components.UI.ContextMenuButton"]) return controller;
    if (![moreIdentifier hasPrefix:prefix]) return nil;
    NSString *button = canonicalArtist([moreIdentifier substringFromIndex:prefix.length]);
    return controller && ![controller isEqual:button] ? nil : button;
}

// A picture shorter than this is one mid load.
static const CGFloat kMinHero = 120;
// How far at most the photo starts above the header's container, under the status bar.
static const CGFloat kTopOverscanMax = 36;
// On wide/landscape windows, cap artwork height to a share of the page so name, actions and list stay reachable.
static const CGFloat kMaxHeroPageShare = 0.60;
static const CGFloat kBar = 100, kSidewaysBar = 78, kSidewaysFade = 100;
// A shaped photo: the room over it, under the page's bar, and under it, over the name; and the share of the header its
// backdrop takes to dissolve, down to the name.
static const CGFloat kShapeAbove = 8, kShapeBelow = 18, kShapeDissolve = 0.72;

static char kInfoKey, kHeroKey, kContainerHeightKey, kRowWatchedKey, kSizeKey, kTabsShiftKey, kHeaderShiftKey;
static char kTitleKey, kMetaKey, kShuffleKey, kPlayKey, kFollowKey, kArtworkKey, kBarKey, kMoreKey, kMoreButtonKey;
static char kPageHeaderKey, kBarFootKey;

@interface SGRArtistHeaderReference : NSObject
@property (nonatomic, weak) UIView *header;
@property (nonatomic, copy) NSString *artist;   // what the last pass found, for SGRArtistPageArtistDidChange
@property (nonatomic) BOOL disclosed;
@end
@implementation SGRArtistHeaderReference @end

@interface SGRArtistTabsShift : NSObject
@property (nonatomic, weak) UIView *owner;
@property (nonatomic, weak) UIView *tabs;
@property (nonatomic, weak) UIView *container;
@property (nonatomic, weak) SGRHeaderInfo *info;
@property (nonatomic) BOOL active;
@property (nonatomic) BOOL disabledContainer;
- (void)setStackHosted:(BOOL)stackHosted;
- (void)restoreTabs;
- (void)teardown;
@end
@implementation SGRArtistTabsShift
- (void)setStackHosted:(BOOL)stackHosted {
    // PCFF forwards touches to HeaderContainer before hit-testing the stack that now owns the controls.
    if (stackHosted && _container.userInteractionEnabled) {
        _disabledContainer = YES;
        _container.userInteractionEnabled = NO;
    } else if (!stackHosted && _disabledContainer) {
        _disabledContainer = NO;
        _container.userInteractionEnabled = YES;
    }
}
- (void)restoreTabs {
    UIView *tabs = _tabs;
    BOOL active = _active;
    _tabs = nil;
    _active = NO;
    if (active && tabs && !CGAffineTransformIsIdentity(tabs.transform)) tabs.transform = CGAffineTransformIdentity;
}
- (void)teardown {
    [self setStackHosted:NO];
    [self restoreTabs];
    UIView *container = _container;
    SGRHeaderInfo *info = _info;
    _owner = nil;
    _container = nil;
    _info = nil;
    if (info && info.superview && info.superview != container) [info removeFromSuperview];
}
- (void)dealloc {
    UIView *tabs = _active ? _tabs : nil;
    UIView *container = _container;
    SGRHeaderInfo *info = _info;
    BOOL restoreInteraction = _disabledContainer;
    if (!tabs && !info && !restoreInteraction) return;
    void (^clean)(void) = ^{
        if (restoreInteraction) container.userInteractionEnabled = YES;
        if (tabs && !CGAffineTransformIsIdentity(tabs.transform)) tabs.transform = CGAffineTransformIdentity;
        if (info && info.superview && info.superview != container) [info removeFromSuperview];
    };
    if (NSThread.isMainThread) clean();
    else dispatch_async(dispatch_get_main_queue(), clean);
}
@end

#pragma mark - Spotify's views

static void setFrame(UIView *view, CGRect frame, BOOL withoutAnimation) {
    if (!view || CGRectIsEmpty(frame)) return;
    void (^apply)(void) = ^{
        if (!CGAffineTransformIsIdentity(view.transform)) view.transform = CGAffineTransformIdentity;
        if (!CGRectEqualToRect(view.frame, frame)) view.frame = frame;
    };
    if (withoutAnimation) [UIView performWithoutAnimation:apply];
    else apply();
}

static char kLogoBindingKey;

// The TemplateKit container the header sits in, which scrolls with the page.
static UIView *containerOf(UIView *header) {
    for (UIView *v = header.superview; v; v = v.superview) {
        if (SGClassNamed(v.class, @"HeaderContainer")) return v;
    }
    return nil;
}

static UIView *tabsViewIn(UIView *stack) {
    for (UIView *v in stack.subviews) {
        if ([v.accessibilityIdentifier isEqualToString:@"PCFFTabLayoutViewController.tabsViewAccessibilityID"]) return v;
    }
    return nil;
}

// Host SGRHeaderInfo in the enclosing stack when the tabs sibling is present so controls pushed below
// HeaderContainer's native bounds remain inside their superview's bounds and hit-testable.
static UIView *infoHostOf(UIView *container, UIView *tabs) {
    return tabs ? container.superview : container;
}

static void mountInfo(SGRHeaderInfo *info, UIView *container, UIView *host, UIView *tabs) {
    if (!info || !host) return;
    // Spotify raises the sticky container above its siblings during collapse.
    info.layer.zPosition = host == container ? 0 : container.layer.zPosition + 1;
    if (info.superview != host) {
        if (tabs && [host.subviews indexOfObjectIdenticalTo:container] < [host.subviews indexOfObjectIdenticalTo:tabs])
            [host insertSubview:info belowSubview:tabs];
        else [host addSubview:info];
    } else if (tabs) {
        NSUInteger infoIdx = [host.subviews indexOfObjectIdenticalTo:info];
        NSUInteger containerIdx = [host.subviews indexOfObjectIdenticalTo:container];
        NSUInteger tabsIdx = [host.subviews indexOfObjectIdenticalTo:tabs];
        if (containerIdx < tabsIdx && (infoIdx < containerIdx || infoIdx > tabsIdx))
            [host insertSubview:info belowSubview:tabs];
    }
}

static void placeInfo(SGRHeaderInfo *info, UIView *container, UIView *host, UIView *tabs,
                      CGRect room, CGFloat height, CGFloat offsetY, BOOL withoutAnimation) {
    mountInfo(info, container, host, tabs);
    CGPoint origin = host == container ? CGPointZero : container.frame.origin;
    setFrame(info, CGRectMake(origin.x + CGRectGetMinX(room), origin.y + offsetY, room.size.width, height), withoutAnimation);
}

static SGRArtistTabsShift *tabsShiftState(UIView *header, UIView *container, SGRHeaderInfo *info) {
    SGRArtistTabsShift *previous = objc_getAssociatedObject(header, &kHeaderShiftKey);
    SGRArtistTabsShift *state = container ? objc_getAssociatedObject(container, &kTabsShiftKey) : nil;
    if (previous && previous != state && previous.owner == header) [previous teardown];
    if (!container) {
        objc_setAssociatedObject(header, &kHeaderShiftKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return nil;
    }
    if (!state) {
        state = [SGRArtistTabsShift new];
        objc_setAssociatedObject(container, &kTabsShiftKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.owner = header;
    state.container = container;
    if (info) state.info = info;
    if (previous != state) objc_setAssociatedObject(header, &kHeaderShiftKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return state;
}

static void setTabsShift(SGRArtistTabsShift *state, UIView *tabs, CGFloat shift) {
    if (!state) return;
    if (state.tabs && state.tabs != tabs) [state restoreTabs];
    if (!tabs || shift <= 0) {
        [state restoreTabs];
        return;
    }
    state.tabs = tabs;
    state.active = YES;
    CGAffineTransform move = CGAffineTransformMakeTranslation(0, shift);
    if (!CGAffineTransformEqualToTransform(tabs.transform, move)) tabs.transform = move;
}

static void teardownShift(UIView *header, UIView *container) {
    SGRArtistTabsShift *previous = objc_getAssociatedObject(header, &kHeaderShiftKey);
    SGRArtistTabsShift *state = container ? objc_getAssociatedObject(container, &kTabsShiftKey) : nil;
    if (previous && previous.owner == header) [previous teardown];
    if (state && state != previous && (!state.owner || state.owner == header)) [state teardown];
    objc_setAssociatedObject(header, &kHeaderShiftKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (container && (!state || !state.owner)) objc_setAssociatedObject(container, &kTabsShiftKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#pragma mark - the photo, full bleed

@interface SGRArtistReflection : UIView
@end
@implementation SGRArtistReflection
+ (Class)layerClass { return CAReplicatorLayer.class; }
@end

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

// Filter the live surface before its single dissolve; a separate material over the fade adds a second edge.
static void blurReflection(CAReplicatorLayer *layer, CGFloat fold) {
    CAFilter *blur = [NSClassFromString(@"CAFilter") filterWithType:@"variableBlur"];
    if (!blur) return;
    CGRect bounds = layer.bounds;
    CAGradientLayer *arc = [CAGradientLayer layer];
    arc.frame = bounds;
    arc.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor];
    SGRHeroArcRamp(arc, bounds.size.width, bounds.size.height, fold - SGRHeaderInfoTitleRise, fold);
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:bounds format:format];
    UIImage *mask = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [arc renderInContext:ctx.CGContext];
    }];
    [blur setValue:(__bridge id)mask.CGImage forKey:@"inputMaskImage"];
    [blur setValue:@(SGRHeaderInfoTitleRise / 4) forKey:@"inputRadius"];
    [blur setValue:@YES forKey:@"inputNormalizeEdges"];
    layer.filters = @[blur];
}

// The rest-sized photo and motion share the stretching surface and its bottom mask.
@interface SGRArtistHero : SGRStretchHero
@property (nonatomic, readonly) UIImageView *picture;
@property (nonatomic, copy) UIColor *fieldColor;
// When compact height caps the hero shorter than its width (e.g. landscape), fit the 1:1 artwork
// to the hero's height so centered aspect-fill does not crop out the lower quarter.
@property (nonatomic) BOOL fitHeight;
@property (nonatomic) CGFloat reflectionHeight;
// Vertical collapse offset matching SGRHeaderInfo and tabs so hero stays above the title/logo during collapse.
@property (nonatomic) CGFloat collapseOffset;
// The photo in Spotify's artwork view, and every photo it puts there afterward: the hero keeps itself
// right, rather than being handed a picture on each of the header's passes and staying empty between them.
// The same view again only re-reads it.
- (void)followArtwork:(UIImageView *)source;
- (void)updateAppleArtwork:(UIView *)header name:(NSString *)name;
- (void)updateAppleArtwork:(UIView *)header name:(NSString *)name cell:(UICollectionViewCell *)cell;
// The photo full bleed, or in a shape: `frame` in the container's coordinates, `whole` the share of its height there is
// room for, and the name's top, where the backdrop behind it has dissolved.
@property (nonatomic) SGRArtistPhotoStyle photoStyle;
- (void)standShape:(CGRect)frame whole:(CGFloat)whole titleTop:(CGFloat)titleTop;
// The scroll veil over the photo (Kit/SGRHeroVeil.h); nil while it is off.
@property (nonatomic, readonly) SGRHeroVeil *veil;
@end

static BOOL roundPlay(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGFlag(SGRKeyArtistRoundPlay, NO); });
    return on;
}

#pragma mark - the picture-aware photo

// The picture-aware photo (SGRKeyArtistAdaptivePhoto): the photo shown is drawn as it always is, and read once
// (Kit/SGRCoverRead.h, SGRPhotoRead) for the page's colour, which goes to the page's field in place of the palette's
// (SGRPhotoPageColor, against the field's own palette colour for the same photo) once both are in. Off, nothing is read.
static BOOL adaptivePhotoOn(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGFlag(SGRKeyArtistAdaptivePhoto, NO); });
    return on;
}

#endif

@implementation SGRArtistHero
#ifndef SG_ARTIST_HEADER_ARTWORK_TEST
{
    __weak UIImageView *_artwork;
    UIView *_stage;
    CAGradientLayer *_titleShade;
    UIImage *_applePhoto;
    NSArray *_artistSources;
    BOOL _artistMotion;
    NSString *_artistIdentity;
    SGRArtistArtworkRequest *_request;
    SGRArtistMotionView *_motion;
    SGArtistProfile *_profile;
    SGArtistProfileClip *_localClip;
    __weak UIView *_profileHeader;
    // The picture-aware photo, on with its setting only; neither is used otherwise.
    BOOL _adaptive;
    UIImage *_photoImage;              // the photo read, or being read
    SGRPhotoReading *_photoReading;    // its reading, nil until it is in
    // The shape the photo stands in and the blur of it behind, made with the first style that has one.
    SGRArtistPhotoShape *_shape;
    UIImageView *_backdrop;
    UIImage *_backdropOf;
    CGRect _shapeFrame;
    CGFloat _shapeWhole, _titleTop;
    BOOL _laidShaped;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.clipsToBounds = YES;

    SGRArtistReflection *reflection = [SGRArtistReflection new];
    reflection.layer.anchorPoint = CGPointZero;
    [self.content addSubview:reflection];
    _stage = [[UIView alloc] initWithFrame:self.restBounds];
    _stage.clipsToBounds = YES;
    [reflection addSubview:_stage];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(setNeedsLayout)
                                               name:SGPageThemeDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(setNeedsLayout)
                                               name:SGAppBackgroundChanged object:nil];
    _titleShade = [CAGradientLayer layer];
    _titleShade.zPosition = 2;
    [self.content.layer addSublayer:_titleShade];
    _picture = [[UIImageView alloc] initWithFrame:_stage.bounds];
    _picture.contentMode = UIViewContentModeScaleAspectFill;
    _picture.clipsToBounds = YES;
    [_stage addSubview:_picture];
    _request = [SGRArtistArtworkRequest new];
    _motion = [[SGRArtistMotionView alloc] initWithFrame:_stage.bounds];
    __weak SGRArtistHero *weakSelf = self;
    _motion.posterChanged = ^{ [weakSelf sgr_updateArtworkColor]; };
    [_stage addSubview:_motion];
    if (SGRHeroScrollVeilOn()) {
        _veil = [[SGRHeroVeil alloc] initWithHero:self];
        _veil.stretchesItself = YES;
        _veil.surface = _stage;
        _veil.art = @[_picture.layer, _motion.layer];
    }
    _adaptive = adaptivePhotoOn();
    self.fieldColor = SGRNeutralField();
    // The color is read off the main thread, so it can land after the last layout pass of the page.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sgr_fieldColorDidChange)
                                               name:SGRFieldColorDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sgr_lookDidChange)
                                               name:SGRArtistLookDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sgr_lookDidChange)
                                               name:SGRArtistLikedRowDidUpdate object:nil];
    // The picture-aware colour waits on the field's palette for the same photo, which can land after the read.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sgr_showPhotoColor)
                                               name:SGRFieldPaletteDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)sgr_fieldColorDidChange {
    if (!self.superview) return;
    UIColor *color = SGRArtistFieldColor(self);
    if ([_fieldColor isEqual:color]) return;
    self.fieldColor = color;
    SGRArtistHeaderReference *reference = objc_getAssociatedObject(SGRArtistPageOf(self), &kPageHeaderKey);
    [reference.header setNeedsLayout];
}

- (void)setFieldColor:(UIColor *)color {
    if (!color || [_fieldColor isEqual:color]) return;
    _fieldColor = [color copy];
    _veil.color = color;
    _shape.fieldColor = color;
}

- (void)sgr_lookDidChange {
    SGRArtistHeaderReference *reference = objc_getAssociatedObject(SGRArtistPageOf(self), &kPageHeaderKey);
    [reference.header setNeedsLayout];
}

- (void)setPhotoStyle:(SGRArtistPhotoStyle)style {
    if (_photoStyle == style) return;
    _photoStyle = style;
    BOOL shaped = style != SGRArtistPhotoClassic;
    if (shaped && !_shape) {
        _shape = [SGRArtistPhotoShape new];
        _shape.fieldColor = _fieldColor;
        // Over the scrim behind the status bar.
        _shape.layer.zPosition = 2;
        [self addSubview:_shape];
        _backdrop = [UIImageView new];
        _backdrop.contentMode = UIViewContentModeScaleAspectFill;
        _backdrop.clipsToBounds = YES;
        [_stage insertSubview:_backdrop atIndex:0];
    }
    if (shaped) _shape.style = style;
    _shape.hidden = _backdrop.hidden = !shaped;
    UIView *home = shaped ? _shape.media : _stage;
    for (UIView *view in @[_picture, _motion]) if (view.superview != home) [home addSubview:view];
    _veil.art = shaped ? @[_backdrop.layer] : @[_picture.layer, _motion.layer];
    if (shaped) [self sgr_showBackdrop:_motion.visiblePoster ?: _picture.image];
    [self setNeedsLayout];
}

- (void)standShape:(CGRect)frame whole:(CGFloat)whole titleTop:(CGFloat)titleTop {
    if (_titleTop != titleTop) [self setNeedsLayout];
    _shapeFrame = frame;
    _shapeWhole = whole;
    _titleTop = titleTop;
    [self sgr_placeShape];
}

// Pulled down, the hero grows upward: the shape keeps to its foot, where the name under it is.
- (void)sgr_placeShape {
    if (_photoStyle == SGRArtistPhotoClassic) return;
    CGPoint foot = CGPointMake(CGRectGetMidX(_shapeFrame), self.topOverhang + CGRectGetMaxY(_shapeFrame) + self.stretch);
    [UIView performWithoutAnimation:^{ [self->_shape standAt:foot size:self->_shapeFrame.size whole:self->_shapeWhole]; }];
}

- (void)sgr_showBackdrop:(UIImage *)image {
    if (_photoStyle == SGRArtistPhotoClassic || image == _backdropOf) return;
    _backdropOf = image;
    if (!image) { _backdrop.image = nil; return; }
    __weak SGRArtistHero *weakSelf = self;
    SGRArtistPhotoBackdrop(image, ^(UIImage *backdrop) {
        SGRArtistHero *hero = weakSelf;
        if (!hero || hero->_backdropOf != image) return;
        if (hero.window && hero->_backdrop.image) {
            CATransition *fade = [CATransition animation];
            fade.type = kCATransitionFade;
            fade.duration = SGRCrossfade;
            [hero->_backdrop.layer addAnimation:fade forKey:@"contents"];
        }
        hero->_backdrop.image = backdrop;
    });
}

- (void)setFitHeight:(BOOL)fitHeight {
    if (_fitHeight == fitHeight) return;
    _fitHeight = fitHeight;
    [self setNeedsLayout];
}

- (void)setCollapseOffset:(CGFloat)collapseOffset {
    if (_collapseOffset == collapseOffset) return;
    _collapseOffset = collapseOffset;
    [self sgr_place];
}

- (void)sgr_place {
    if (self.sideways) {
        SGRFadeUnderPlayer(self, nil);
        [super sgr_place];
        return;
    }
    if (!self.superview || self.restHeight <= 0) return;
    CGFloat pull = self.pull;
    CGFloat offset = pull > 0 ? 0 : _collapseOffset;
    CGRect across = SGRCoverAcross(self.superview);
    CGRect frame = CGRectMake(CGRectGetMinX(across), -pull - self.topOverhang + offset,
                              across.size.width, self.restHeight + pull);
    if (!CGRectEqualToRect(self.frame, frame)) self.frame = frame;
    SGRFadeUnderPlayer(self, self.superview);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.restBounds;
    CGRect photo = bounds;
    photo.size.height -= _reflectionHeight;
    CGRect media = photo;
    BOOL shaped = _photoStyle != SGRArtistPhotoClassic;
    if (_fitHeight && bounds.size.width > photo.size.height && photo.size.height > 0) {
        CGFloat side = photo.size.height;
        media = CGRectMake(round((bounds.size.width - side) / 2), 0, side, side);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [_veil artWillLayOut];
    CAReplicatorLayer *reflection = (CAReplicatorLayer *)_stage.superview.layer;
    if (!CGRectEqualToRect(reflection.frame, bounds) || !CGRectEqualToRect(_stage.frame, photo) || _laidShaped != shaped) {
        _laidShaped = shaped;
        _stage.frame = photo;
        reflection.frame = bounds;
        if (shaped) reflection.filters = nil;
        else if (!CGRectIsEmpty(bounds)) blurReflection(reflection, photo.size.height);
    }
    reflection.instanceCount = _reflectionHeight > 0 ? 2 : 1;
    // Overlap by a texel even at 1x so a fractional pull cannot expose the field at the fold.
    CATransform3D mirror = SGRHeroMirror(photo.size.height);
    mirror.m42 -= 1;
    reflection.instanceTransform = mirror;
    SGRThemePalette *palette = SGRThemeForPage(@"detail");
    BOOL light = palette.style == UIUserInterfaceStyleLight;
    // A height-fitted square has only its lower quarter behind the name; keep detail in that band.
    static const CGFloat fittedShade = 0.32, lightShade = 0.82;
    CGRect shade = media;
    shade.size.height += _reflectionHeight;
    // Finish the dissolve before the title so it reads on the custom page itself, without a second tint.
    BOOL custom = SGBackgroundEffectiveMode() != SGBackgroundDefault;
    CAGradientLayer *mask = (CAGradientLayer *)self.content.layer.mask;
    CGFloat title = photo.size.height - SGRHeaderInfoTitleRise;
    if (shaped) title = self.topOverhang + _titleTop;
    mask.endPoint = CGPointMake(0.5, (custom || shaped) && title > 0 ? MIN(1, title / bounds.size.height) : 1);
    SGRHeroTitleScrim(_titleShade, shade, SGRHeaderInfoTitleRise + _reflectionHeight, SGRHeroScrimLead,
                      light ? palette.canvas : UIColor.blackColor,
                      self.sideways || custom || shaped ? 0 : light ? lightShade : _fitHeight ? fittedShade : SGRHeroTitleShade);
    if (shaped) {
        _backdrop.frame = photo;
        [self sgr_placeShape];
        media = _shape.bounds;
    }
    _picture.frame = media;
    _motion.frame = media;
    [_veil artDidLayOut];
    [CATransaction commit];
}

- (void)followArtwork:(UIImageView *)source {
    if (!source) return;
    if (_artwork == source) {
        [self takeArtwork:source late:NO];
        return;
    }
    _artwork = source;
    [self takeArtwork:source late:NO];
    __weak SGRArtistHero *weakSelf = self;
    SGRObserveImage(source, ^(UIImageView *view) { [weakSelf takeArtwork:view late:YES]; });
}
#endif

// `late` is a photo that arrived after the header had laid out -- the artist opened for the first time,
// whose picture is still being fetched while the page is already on screen (issue #52). The log line says
// once that the watch, and not one of the header's passes, is what filled the hero.
- (void)takeArtwork:(UIImageView *)source late:(BOOL)late {
    if (_profile) return;
    if (_artwork && source != _artwork) return;
    UIImage *image = [_artistSources.firstObject isEqual:SGArtworkApple] ? _applePhoto ?: source.image : source.image ?: _applePhoto;
    if (!image || _picture.image == image) return;
    [self sgr_showPhoto:image];
    static BOOL logged;
    if (late && !logged) {
        logged = YES;
        SGLog(@"redesign artist: the photo landed after the header had laid out; the hero took it");
    }
}

#ifndef SG_ARTIST_HEADER_ARTWORK_TEST
- (void)sgr_showPhoto:(UIImage *)image {
    if (_applePhoto && image != _picture.image && _picture.image && !_motion.visiblePoster && self.window &&
        SGRArtistField(self).sgr_readyForPageZoom && !SGRReduceMotion()) {
        CATransition *fade = [CATransition animation];
        fade.type = kCATransitionFade;
        fade.duration = SGRCrossfade;
        [_picture.layer addAnimation:fade forKey:@"contents"];
    }
    _picture.image = image;
    [self sgr_updateArtworkColor];
}

- (void)sgr_updateArtworkColor {
    UIImage *image = _motion.visiblePoster ?: _picture.image;
    SGRArtistSetArtwork(self, image);
    [self sgr_showBackdrop:image];
    if (_adaptive) [self sgr_readPhoto:image];
}

// The photo read; until its reading and the field's palette colour for it are both in, the field shows the palette's
// colour, as it does for a photo that cannot be read. The reading is taken only while the hero still shows its photo.
- (void)sgr_readPhoto:(UIImage *)image {
    if (image == _photoImage) return;
    _photoImage = image;
    _photoReading = nil;
    SGRArtistField(self).overrideColor = nil;
    __weak SGRArtistHero *weakSelf = self;
    SGRPhotoRead(image, ^(SGRPhotoReading *read) {
        SGRArtistHero *hero = weakSelf;
        if (!hero || hero->_photoImage != image ||
            (hero->_profile && [SGArtistProfile forArtist:SGArtistIdentity(hero->_profileHeader)] != hero->_profile)) return;
        hero->_photoReading = read;
        [hero sgr_showPhotoColor];
    });
}

- (void)sgr_showPhotoColor {
    SGRArtworkField *field = SGRArtistField(self);
    UIColor *palette = field.paletteColor;
    if (!palette) return;
    if (_photoReading) field.overrideColor = SGRPhotoPageColor(_photoReading, palette);
    if (_motion.visiblePoster) field.awaitingArtwork = NO;
}

#endif
- (void)updateAppleArtwork:(UIView *)header name:(NSString *)name {
    [self updateAppleArtwork:header name:name cell:nil];
}
- (void)updateAppleArtwork:(UIView *)header name:(NSString *)name cell:(UICollectionViewCell *)cell {
    UIView *page = SGRArtistPageOf(header);
    if (cell && (!page || SGRArtistPageOf(cell) != page)) return;
    UIView *previous = _profileHeader;
    if (previous && previous != header && objc_getAssociatedObject(previous, &kBoundHeroKey) == self) {
        SGArtistProfileBind(previous, nil, nil, nil, nil);
        objc_setAssociatedObject(previous, &kBoundHeroKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (header && previous != header) objc_setAssociatedObject(header, &kBoundHeroKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    _profileHeader = header;
    UIView *more = header ? SGRFindByIdentifier(header, @"Components.UI.ContextMenuButton*", &kMoreKey) : nil;
    NSString *identifier = more.accessibilityIdentifier;
    NSString *identity = [identifier hasPrefix:@"Components.UI.ContextMenuButton-"] ? SGRArtistURI(page, identifier) : nil;
    // Profile and account changes refresh the bound header. Its cells only contribute title evidence.
    BOOL evidenceOnly = cell && previous == header && !_profile && [_artistIdentity isEqual:identity];
    SGArtistProfile *local = evidenceOnly ? nil : [SGArtistProfile forArtist:SGArtistIdentity(header)];
    if (local != _profile) {
        _profile = local;
        _request = [SGRArtistArtworkRequest new];
        _artistIdentity = nil;
        _applePhoto = nil;
        [_motion showFile:nil];
        SGRArtistField(self).awaitingArtwork = NO;
        [_picture.layer removeAnimationForKey:@"contents"];
        [self sgr_showPhoto:local.poster ?: _artwork.image];
        [_localClip removeFromSuperview];
        _localClip = nil;
        if (local.video) {
            _localClip = [[SGArtistProfileClip alloc] initWithFrame:_picture.bounds];
            [_localClip observePlayer:SGRPlayerVisibilityDidChangeNotification coverage:^CGRect(UIWindow *window) {
                return SGRSettledPlayerRect(window);
            }];
            [_picture addSubview:_localClip];
        }
    }
    if (local) {
        [_localClip show:local header:header collapsed:header.bounds.size.height <= kBar];
        return;
    }
    if (!header) return;
    NSArray *sources = SGArtistSourceOrder();
    BOOL apple = [sources containsObject:SGArtworkApple];
    BOOL photo = apple && ([sources.firstObject isEqual:SGArtworkApple] || !_artwork.image);
    BOOL motion = SGEnabled(SGRKeyArtistMotion);
    if (_artistSources && (![_artistSources isEqual:sources] || _artistMotion != motion)) {
        _request = [SGRArtistArtworkRequest new];
        _applePhoto = nil;
        [_motion showFile:nil];
        SGRArtistField(self).awaitingArtwork = NO;
        [self sgr_showPhoto:_artwork.image];
    }
    _artistSources = sources;
    _artistMotion = motion;
    if (!photo && !motion) return;
    if (!identity) return; // a transient missing button must not erase displayed artwork
    if (![_artistIdentity isEqual:identity]) {
        _artistIdentity = [identity copy];
        _applePhoto = nil;
        SGRArtistField(self).awaitingArtwork = NO;
        [self sgr_showPhoto:_artwork.image];
        [_motion showFile:nil];
    }
    static NSMutableSet<NSString *> *logged;
    NSString *gateKey = [NSString stringWithFormat:@"%@-%@", name, identity ?: @"missing-identity"];
    if (SGLogFirst(&logged, gateKey))
        SGLog(@"artist artwork: %@: identity=%@ photoSetting=%d motionSetting=%d AppleMusicSource=%d LowPowerOrHeat=%d ReduceMotion=%d autoplay=%d LowDataDownloads=%@",
            name, identity ?: @"missing; refuse", photo, SGEnabled(SGRKeyArtistMotion),
            apple, SGRMotionHeldForPowerOrHeat(), SGRReduceMotion(),
            UIAccessibilityIsVideoAutoplayEnabled(), SGFlag(SGKeyMotionLowData, NO) ? @"allowed" : @"blocked on constrained networks");
    __weak SGRArtistHero *weakSelf = self;
    __weak UIView *weakHeader = header, *weakPage = page;
    void (^apply)(UIImage *, NSURL *) = ^(UIImage *photo, NSURL *file) {
        SGRArtistHero *hero = weakSelf;
        if (!hero || !weakHeader || hero->_profile || hero->_profileHeader != weakHeader ||
            [SGArtistProfile forArtist:SGArtistIdentity(weakHeader)]) return;
        hero->_applePhoto = photo;
        [hero takeArtwork:hero->_artwork late:NO];
        [hero->_motion showFile:file];
        if (!file && ![hero->_request needsEvidenceForIdentity:identity]) SGRArtistField(hero).awaitingArtwork = NO;
    };
    [_request applyPendingResultForIdentity:identity apply:apply];
    if (![_request needsEvidenceForIdentity:identity]) return;
    NSMutableArray *titles = [NSMutableArray array], *tracks = [NSMutableArray array];
    if (SGMotionArtistHasMatch(identity, name)) {
        if (motion && !_motion.visiblePoster) SGRArtistField(self).awaitingArtwork = YES;
    } else {
        UIView *root = cell && [_request.identity isEqual:identity] ? cell : page;
        SGRArtistCollectTitles(root, titles, tracks);
    }
    [_request updateIdentity:identity name:name titles:titles tracks:tracks photo:photo
        motion:motion currentIdentity:^NSString *{
            SGRArtistHero *hero = weakSelf;
            if (!hero || !weakHeader || hero->_profileHeader != weakHeader || SGRArtistPageOf(weakHeader) != weakPage ||
                [SGArtistProfile forArtist:SGArtistIdentity(weakHeader)]) return nil;
            NSString *live = SGRFindByIdentifier(weakHeader, @"Components.UI.ContextMenuButton*", &kMoreKey).accessibilityIdentifier;
            return [live hasPrefix:@"Components.UI.ContextMenuButton-"] ? SGRArtistURI(weakPage, live) : nil;
        } apply:apply];
}

@end

static void detachProfile(UIView *header) {
    SGRArtistHero *hero = objc_getAssociatedObject(header, &kBoundHeroKey);
    [hero updateAppleArtwork:nil name:nil];
}

#ifndef SG_ARTIST_HEADER_ARTWORK_TEST
// The dissolve follows the resting container and the measured title, not the stretched photo.
static SGRArtistHero *applyHero(UIView *container, UIView *artwork, SGRArtistPhotoStyle style, CGFloat bottom, CGFloat totalH, CGFloat collapseOffset, BOOL fitHeight, UIColor *fieldColor) {
    SGRArtistHero *hero = objc_getAssociatedObject(container, &kHeroKey);
    if (!hero) {
        hero = [[SGRArtistHero alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(container, &kHeroKey, hero, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (hero.superview != container) [container insertSubview:hero atIndex:0];
    else if (container.subviews.firstObject != hero) [container sendSubviewToBack:hero];

    hero.photoStyle = style;
    hero.sidewaysFrame = SGRSidewaysCoverIn(container);
    if (hero.sideways) {
        hero.reflectionHeight = 0;
        hero.fieldColor = fieldColor;
        [hero followArtwork:SGRHeaderArtworkIn(artwork)];
        return hero;
    }
    // The photo also reaches under the status bar, up to kTopOverscanMax above the container; its bottom stays where
    // it was, so nothing new covers the list.
    CGFloat overhang = container.window ? MIN(kTopOverscanMax, MAX(0, container.window.safeAreaInsets.top)) : 0;
    CGFloat visible = MAX(kMinHero, round(bottom));
    // Keep the original framing; only the mirrored edge continues under the actions to the tabs.
    hero.reflectionHeight = style == SGRArtistPhotoClassic ? MAX(0, totalH - visible) : 0;
    CGFloat target = visible + overhang + hero.reflectionHeight;
    hero.dissolveHeight = style == SGRArtistPhotoClassic ? hero.reflectionHeight + SGRHeaderInfoTitleRise : round(target * kShapeDissolve);
    if (hero.restHeight != target) {
        hero.restHeight = target;
        [hero setNeedsLayout];
    }
    if (hero.topOverhang != overhang) {
        hero.topOverhang = overhang;
        [hero setNeedsLayout];
    }
    hero.collapseOffset = collapseOffset;
    hero.fitHeight = fitHeight;
    [hero sgr_place];
    hero.fieldColor = fieldColor;
    [hero followArtwork:SGRHeaderArtworkIn(artwork)];
    return hero;
}

// The foot of the page's bar (the back button, Share and the ⋯) in the container's coordinates with the page at rest,
// where it was last measured; before that, the height Spotify's own bar keeps at the top of the screen.
static CGFloat barFoot(UIView *container, UIScrollView *list) {
    UIWindow *window = container.window;
    if (window && (!list || fabs(list.contentOffset.y + list.adjustedContentInset.top) < 0.5)) {
        CGRect placed = [container convertRect:container.bounds toView:nil];
        CGFloat foot = window.safeAreaInsets.top + SGRGlassCircleSize - CGRectGetMinY(placed);
        // A page still zooming or sliding in is not where it will stand.
        if (fabs(placed.size.width - container.bounds.size.width) < 0.5 && foot >= SGRGlassCircleSize && foot <= kBar + kTopOverscanMax)
            objc_setAssociatedObject(container, &kBarFootKey, @(foot), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSNumber *foot = objc_getAssociatedObject(container, &kBarFootKey);
    return foot ? foot.doubleValue : kBar;
}

#pragma mark - the header's pass

static char kLikedHeaderPillKey;

@interface SGRArtistLikedHeaderPill : UIControl
@property (nonatomic, weak) UIView *page;
- (void)showLabel:(NSString *)text;
@end

@implementation SGRArtistLikedHeaderPill {
    UIImageView *_heart;
    UILabel *_title;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _heart = [UIImageView new];
    _heart.contentMode = UIViewContentModeScaleAspectFit;
    _heart.image = [UIImage systemImageNamed:@"heart.fill"
                           withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightSemibold]];
    _heart.tintColor = SGRAccent();
    _heart.userInteractionEnabled = NO;
    [self addSubview:_heart];
    _title = [UILabel new];
    _title.font = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryAccessibilityMedium);
    _title.textColor = SGRPrimary();
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _title.userInteractionEnabled = NO;
    [self addSubview:_title];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(sgr_tapped) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)showLabel:(NSString *)text {
    if (![_title.text isEqualToString:text]) {
        _title.text = text;
        self.accessibilityLabel = text;
        [self setNeedsLayout];
    }
    _heart.tintColor = SGRAccent();
    _title.textColor = SGRPrimary();
}
- (CGSize)sizeThatFits:(CGSize)size {
    CGSize t = [_title sizeThatFits:CGSizeMake(MAX(0, size.width - 36), 28)];
    return CGSizeMake(MIN(size.width, ceil(t.width) + 34), 28);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    static char kGlassKey;
    SGRGlassCapsuleInside(self, &kGlassKey, self.bounds.size, self.highlighted);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat h = self.bounds.size.height, w = self.bounds.size.width;
    CGFloat iconSide = 12, pad = 10, gap = 5;
    _heart.frame = CGRectMake(rtl ? w - pad - iconSide : pad, round((h - iconSide) / 2), iconSide, iconSide);
    CGFloat textW = MAX(0, w - pad * 2 - iconSide - gap);
    CGFloat textH = ceil(_title.font.lineHeight);
    _title.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _title.frame = CGRectMake(rtl ? pad : pad + iconSide + gap, round((h - textH) / 2), textW, textH);
}
- (void)sgr_tapped {
    UIView *page = self.page;
    UIView *row = SGRArtistLikedRowForPage(page);
    if (row && SGRActivate(row)) return;
    NSString *uri = SGRArtistPageArtist(page, NULL);
    if ([uri hasPrefix:@"spotify:artist:"]) {
        NSString *artistID = [uri substringFromIndex:@"spotify:artist:".length];
        NSURL *likedURL = [NSURL URLWithString:[@"spotify:user:_:collection:artist:" stringByAppendingString:artistID]];
        if (likedURL) SGOpenSpotifyURI(likedURL);
    }
}
@end

static void updateHeaderLikedPill(UIView *container, UIView *host, UIView *page, SGRHeaderInfo *info, NSString *label, BOOL sideways) {
    SGRArtistLikedHeaderPill *pill = objc_getAssociatedObject(container, &kLikedHeaderPillKey);
    if (!label.length) {
        if (pill) {
            [pill removeFromSuperview];
            objc_setAssociatedObject(container, &kLikedHeaderPillKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!pill) {
        pill = [SGRArtistLikedHeaderPill new];
        objc_setAssociatedObject(container, &kLikedHeaderPillKey, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    pill.page = page;
    [pill showLabel:label];
    if (pill.superview != host) [host addSubview:pill];
    else if (host.subviews.lastObject != pill) [host bringSubviewToFront:pill];
    CGSize infoSize = info.bounds.size;
    SGRHeaderPlacement placement = [info stackedPlacementForSize:infoSize pinnedTop:info.pinnedTop];
    CGFloat maxW = MAX(0, SGRHeaderTextWidth(infoSize.width));
    CGSize fit = [pill sizeThatFits:CGSizeMake(maxW, 28)];
    BOOL rtl = host.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat x = sideways ? (rtl ? CGRectGetMaxX(info.frame) - fit.width : CGRectGetMinX(info.frame))
                         : round(CGRectGetMidX(info.frame) - fit.width / 2);
    CGFloat yInInfo = MAX(0, placement.playTop - fit.height - 10);
    CGFloat y = CGRectGetMinY(info.frame) + yInInfo;
    CGRect frame = CGRectMake(x, y, fit.width, fit.height);
    if (!CGRectEqualToRect(pill.frame, frame)) pill.frame = frame;
    BOOL cut = [info barCutsAway:CGRectMake(0, yInInfo, infoSize.width, fit.height)];
    pill.alpha = cut ? 0 : info.alpha;
    pill.userInteractionEnabled = pill.alpha > 0.25;
}

static void applyHeader(UIView *header, BOOL full);
static void applyContent(UIView *header, UIView *container, SGRHeaderInfo *info, NSString *name, UIView *listeners, UIColor *fieldColor);

// Spotify's navigation bar, the one part of the header kept: collapsed, it is where the name is. Its gradient
// is a flat dark band over the field, as the album's was (Album/AlbumHeader.x); the soft top edge every
// redesigned page has keeps the name legible instead.
static UIView *keepBar(UIView *header) {
    UIView *foreground = nil;
    for (UIView *sub in header.subviews) {
        if (SGClassNamed(sub.class, @"HeaderForegroundView")) foreground = sub;
    }
    if (foreground && !objc_getAssociatedObject(header, &kBarKey)) {
        SGForEachView(foreground, ^(UIView *v) {
            if (SGClassNamed(v.class, @"GradientView") && !v.layer.mask) v.layer.mask = [CALayer layer];
        });
        objc_setAssociatedObject(header, &kBarKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return foreground;
}

NSString *SGRArtistPageArtist(UIView *page, NSString **name) {
    UIView *header = ((SGRArtistHeaderReference *)objc_getAssociatedObject(page, &kPageHeaderKey)).header;
    if (!page || !header || SGRArtistPageOf(header) != page) return nil;
    UIView *more = SGRFindByIdentifier(header, @"Components.UI.ContextMenuButton*", &kMoreKey);
    if (name) *name = SGRFirstLabelText(SGRFindByIdentifier(header, @"Encore.AdaptiveTitle", &kTitleKey)) ?: SGRFirstLabelText(keepBar(header));
    return SGRArtistURI(page, more.accessibilityIdentifier);
}

void SGRArtistSupplyBiography(UIView *page, NSString *biography) {
    SGRArtistHeaderReference *reference = objc_getAssociatedObject(page, &kPageHeaderKey);
    if (![reference.artist isEqual:SGRArtistPageArtist(page, NULL)]) return;
    BOOL disclosed = SGArtistAIDisclosed(biography);
    if (disclosed == reference.disclosed) return;
    reference.disclosed = disclosed;
    [reference.header setNeedsLayout];
}

static UIMenu *artistTitleMenu(UIView *page, SGRHeaderInfo *info) {
    NSString *uri = SGRArtistPageArtist(page, NULL);
    if (!uri || !info.chooseLogo) return nil;
    UIAction *logo = [UIAction actionWithTitle:SGL(@"settings.artist.logo.choose", @"Choose Logo")
        image:[UIImage systemImageNamed:@"photo"] identifier:nil handler:^(UIAction *action) {
            if ([uri isEqual:SGRArtistPageArtist(page, NULL)] && info.chooseLogo) info.chooseLogo();
        }];
    BOOL marked = info.showsArtistAI;
    NSString *title = marked ? SGL(@"artist.ai.unmark", @"Unmark as AI artist") : SGL(@"artist.ai.mark", @"Mark as AI artist");
    UIAction *toggle = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:@"sparkles"] identifier:nil handler:^(UIAction *action) {
        if (![uri isEqual:SGRArtistPageArtist(page, NULL)]) return;
        SGArtistSetAIOverride(uri, !marked);
        [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
    }];
    return [UIMenu menuWithChildren:@[logo, toggle]];
}

// `full` NO is the header's own pass: a step of the collapse (its height changed, its width did not) then only
// moves and fades, unless the name or the listeners changed; any other pass and the row's take everything again.
static void applyHeader(UIView *header, BOOL full) {
    CGSize size = header.bounds.size;
    NSValue *last = objc_getAssociatedObject(header, &kSizeKey);
    if (!full) full = !last || last.CGSizeValue.width != size.width || last.CGSizeValue.height == size.height;
    UIView *container = containerOf(header);
    UIView *artwork = SGRFindByIdentifier(header, @"Components.Header.UI.ArtworkImage", &kArtworkKey);
    if (!container || !artwork || !SGRArtistPageOf(container)) {
        detachProfile(header);
        teardownShift(header, container);
        [(SGRArtistLogoBinding *)objc_getAssociatedObject(header, &kLogoBindingKey) detach];
        return;
    }
    UIView *page = SGRArtistPageOf(container);
    SGRArtistHero *boundHero = objc_getAssociatedObject(header, &kBoundHeroKey);
    if (boundHero && boundHero.superview != container) detachProfile(header);
    UIView *tabs = tabsViewIn(container.superview);
    UIView *host = infoHostOf(container, tabs);
    SGRArtistHeaderReference *reference = objc_getAssociatedObject(page, &kPageHeaderKey);
    if (!reference) {
        reference = [SGRArtistHeaderReference new];
        objc_setAssociatedObject(page, &kPageHeaderKey, reference, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    reference.header = header;
    objc_setAssociatedObject(header, &kSizeKey, [NSValue valueWithCGSize:size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    UIView *bar = keepBar(header);
    for (UIView *sub in header.subviews) {
        if (sub != bar) SGRBlankView(sub);
    }

    SGRHeaderInfo *info = objc_getAssociatedObject(container, &kInfoKey);
    if (!info) {
        info = [[SGRHeaderInfo alloc] initWithFrame:CGRectZero];
        // Follow's only state is its title in the app's language, so the glyph takes it from the collection.
        __weak UIView *weakPage = SGRArtistPageOf(container);
        __weak SGRHeaderInfo *weakInfo = info;
        __weak UIView *weakHeader = header;
        info.trailingState = ^BOOL(BOOL *on) {
            UIView *more = SGRFindByIdentifier(weakHeader, @"Components.UI.ContextMenuButton*", &kMoreKey);
            return SGArtistFollowing(weakPage, SGRArtistURI(weakPage, more.accessibilityIdentifier), on, ^{ [weakInfo trailingStateChanged]; });
        };
        BOOL heart = SGFlag(SGKeyArtistFollowHeart, NO);
        info.trailingOffSymbol = SGArtistFollowSymbol(heart, NO);
        info.trailingOnSymbol = SGArtistFollowSymbol(heart, YES);
        info.roundPlay = roundPlay();
        info.artistControls = YES;
        // The Music app's artist name on iOS 26: large and centered, on the bottom of the photo.
        info.largeTitle = YES;
        objc_setAssociatedObject(container, &kInfoKey, info, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL firstPlacement = CGRectIsEmpty(info.bounds);
    BOOL sideways = SGRSideways(container);
    if (sideways && !info.leading) [container setNeedsLayout];
    info.leading = sideways;
    SGRForgetSideways(header, ^{
        objc_setAssociatedObject(container, &kContainerHeightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
    SGRArtistTabsShift *shiftState = tabsShiftState(header, container, info);
    [shiftState setStackHosted:host != container];
    mountInfo(info, container, host, tabs);
    CGRect room = SGRHeaderRoom(container);
    if (sideways) {
        setFrame(info, [container convertRect:room toView:host], firstPlacement);
    } else if (room.size.width > 0 && room.size.height > 0 && info.bounds.size.width != room.size.width) {
        CGFloat offsetY = firstPlacement ? 0 : (info.frame.origin.y - (host == container ? 0 : container.frame.origin.y));
        placeInfo(info, container, host, tabs, room,
                  MAX(container.bounds.size.height, info.bounds.size.height), offsetY, firstPlacement);
    }

    UIView *title = SGRFindByIdentifier(header, @"Encore.AdaptiveTitle", &kTitleKey);
    BOOL showListeners = SGRArtistShouldShowListenersInHeader(SGHidden(SGRKeyArtistHideListeners), SGRArtistListenersInAbout(), SGHidden(SGRKeyArtistHideAbout));
    UIView *listeners = showListeners ? SGRFindByIdentifier(header, @"Components.Header.UI.Metadata", &kMetaKey) : nil;
    NSString *name = SGRFirstLabelText(title) ?: SGRFirstLabelText(bar);
    NSString *listenersText = SGRFirstLabelText(listeners);
    UIView *button = SGRFindByIdentifier(header, @"Components.UI.ContextMenuButton*", &kMoreKey);
    NSString *pageArtist = SGRArtistURI(page, button.accessibilityIdentifier);
    if (pageArtist != reference.artist && ![pageArtist isEqual:reference.artist]) {
        reference.artist = pageArtist;
        reference.disclosed = NO;
        full = YES;
        [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistPageArtistDidChange object:page];
    }
    BOOL wantHeaderLiked = !SGHidden(SGRKeyArtistHideLikedPill) && SGRArtistLikedStyleNow() == SGRArtistLikedStyleHeader;
    NSString *likedHeaderLabel = wantHeaderLiked ? SGRArtistLikedLabelForPage(page) : nil;
    if (likedHeaderLabel.length) {
        full |= [info showTitle:name creator:listenersText length:@"\u200b" about:nil];
    } else {
        full |= [info showTitle:name creator:nil length:listenersText about:nil];
    }
    SGRArtistLogoBinding *binding = objc_getAssociatedObject(header, &kLogoBindingKey);
    if (![binding ownsInfo:info]) {
        [binding retire];
        __weak UIView *weakHeader = header;
        __weak SGRHeaderInfo *weakInfo = info;
        BOOL (^current)(NSString *, NSString *) = ^BOOL(NSString *uri, NSString *artist) {
            UIView *live = weakHeader;
            UIView *livePage = SGRArtistPageOf(live);
            UIView *liveContainer = containerOf(live);
            UIView *liveHost = liveContainer ? infoHostOf(liveContainer, tabsViewIn(liveContainer.superview)) : nil;
            if (!livePage || !live.window || live.window != weakInfo.window || !liveHost || liveHost != weakInfo.superview) return NO;
            UIView *button = SGRFindByIdentifier(live, @"Components.UI.ContextMenuButton*", &kMoreKey);
            NSString *text = SGRFirstLabelText(SGRFindByIdentifier(live, @"Encore.AdaptiveTitle", &kTitleKey)) ?: SGRFirstLabelText(keepBar(live));
            return [artist isEqual:text] && [uri isEqual:SGRArtistURI(livePage, button.accessibilityIdentifier)];
        };
        binding = [[SGRArtistLogoBinding alloc] initWithInfo:info current:current choose:^(NSString *uri, NSString *artist, SGArtistLogoEdit *edit, BOOL (^opener)(void)) {
            SGRChooseArtistLogo(weakInfo, edit, artist, SGRArtistFieldColor(weakInfo), opener);
        }];
        __weak SGRArtistLogoBinding *weakBinding = binding;
        __weak UIView *ownedContainer = container;
        info.titleOwnerMoved = ^{
            UIView *liveContainer = ownedContainer;
            UIView *expectedHost = liveContainer ? infoHostOf(liveContainer, tabsViewIn(liveContainer.superview)) : nil;
            if (!expectedHost || weakInfo.superview != expectedHost) [weakBinding retire];
            else [weakBinding detach];
            [weakHeader setNeedsLayout];
        };
        info.titleGeometryChanged = ^{ [weakHeader setNeedsLayout]; };
        objc_setAssociatedObject(header, &kLogoBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [binding bindURI:header.window ? pageArtist : nil name:name];
    SGRArtistLogoEffectApply(info);
    // Play's glyph and word are drawn in the field's color, which lands whenever the photo's has been read.
    UIColor *fieldColor = SGRArtistFieldColor(container);
    full |= ![fieldColor isEqual:info.handedPlayColor];
    // Until the buttons' row is found and watched, every pass looks for it: it can arrive after the last full one.
    full |= !info.rowFound;
    if (full) {
        BOOL enabled = SGEnabled(SGKeyArtistAIBadge);
        BOOL nativeBadge = enabled && SGFirstView(header, ^BOOL(UIView *part) {
            return SGArtistAINativeMarker(part.accessibilityIdentifier) || SGArtistAINativeMarker(part.accessibilityLabel);
        }) != nil;
        info.showsArtistAI = enabled && SGArtistIsAI(pageArtist, [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyArtistAIOverrides],
            nativeBadge, reference.disclosed);
        if (enabled && info.chooseLogo && !info.titleMenu) {
            __weak UIView *weakHeader = header;
            __weak SGRHeaderInfo *weakInfo = info;
            info.titleMenu = ^{ return artistTitleMenu(SGRArtistPageOf(weakHeader), weakInfo); };
        } else if (info.titleMenu && (!enabled || !info.chooseLogo)) info.titleMenu = nil;
        info.handedPlayColor = fieldColor;
        applyContent(header, container, info, name, listeners, fieldColor);
    }

    SGRLayoutCompactTitle(page, info, name, bar);
    info.alpha = sideways ? MAX(0, MIN(1, (size.height - kSidewaysBar) / kSidewaysFade)) :
        info.compactTitle ? 1 : SGRHeroVeilRamp((size.height - kBar) / SGRGlassCircleSize);

    // HeaderContainer keeps its native full height while ElementView/ImageHeaderView collapses toward kBar.
    // Only content below the dissolve needs additional space before the tabs.
    NSNumber *rest = objc_getAssociatedObject(container, &kContainerHeightKey);
    UIScrollView *list = SGRStretchHeroScrollAbove(container);
    CGFloat width = room.size.width;
    if (width <= 0) {
        detachProfile(header);
        setTabsShift(shiftState, tabs, 0);
        return;
    }
    if (sideways) {
        rest = @(SGRSidewaysHeaderHeight());
    } else if (container.bounds.size.height >= kMinHero && (!list || list.contentOffset.y + list.adjustedContentInset.top >= 0)) {
        rest = @(container.bounds.size.height);
        objc_setAssociatedObject(container, &kContainerHeightKey, rest, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!rest) {
        detachProfile(header);
        setTabsShift(shiftState, tabs, 0);
        placeInfo(info, container, host, tabs, room, container.bounds.size.height, 0, firstPlacement);
        return;
    }
    CGFloat nativeH = rest.doubleValue;
    CGFloat contentH = [info contentHeightForWidth:width];
    CGFloat fullArt = round(width);
    CGFloat targetArt = fullArt;
    CGFloat pageH = page.bounds.size.height;
    if (pageH > 0) targetArt = MIN(targetArt, round(pageH * kMaxHeroPageShare));
    targetArt = MAX(kMinHero, targetArt);
    CGFloat belowArt = contentH + SGRHeaderInfoBottom - SGRHeaderInfoTitleRise;
    SGRArtistPhotoStyle style = sideways ? SGRArtistPhotoClassic : SGRArtistPhotoStyleNow();
    CGFloat foot = 0;
    CGSize shape = CGSizeZero;
    if (style != SGRArtistPhotoClassic) {
        foot = barFoot(container, list);
        CGFloat above = foot + kShapeAbove;
        shape = SGRArtistPhotoShapeSize(style, width, pageH, tabs ? CGFLOAT_MAX : nativeH - above - kShapeBelow - contentH - SGRHeaderInfoBottom);
        // The name starts under the shape rather than on the photo's foot.
        targetArt = above + shape.height + kShapeBelow + SGRHeaderInfoTitleRise;
    }
    CGFloat extra = tabs && !sideways ? MAX(0, round(targetArt + belowArt - nativeH)) : 0;
    CGFloat totalH = nativeH + extra;
    CGFloat collapseRange = nativeH - kBar;
    CGFloat progress = collapseRange > 0 ? MAX(0, MIN(1, (nativeH - header.bounds.size.height) / collapseRange)) : 1;
    CGFloat shift = round(extra * (1 - progress));
    CGFloat collapseOffset = shift - extra;
    setTabsShift(shiftState, tabs, shift);
    if (!sideways) placeInfo(info, container, host, tabs, room, totalH, collapseOffset, firstPlacement);
    updateHeaderLikedPill(container, host, page, info, likedHeaderLabel, sideways);
    CGFloat bottom = tabs ? targetArt : MIN(targetArt, nativeH - SGRHeaderInfoBottom - contentH + SGRHeaderInfoTitleRise);
    BOOL shaped = style != SGRArtistPhotoClassic;
    SGRArtistHero *hero = applyHero(container, artwork, style, shaped ? totalH : bottom, totalH, collapseOffset, !shaped && targetArt < fullArt, fieldColor);
    if (shaped) {
        CGFloat titleTop = totalH - SGRHeaderInfoBottom - contentH;
        // A header taller than all this needs leaves the shape in the middle of what is over the name.
        CGFloat slack = MAX(0, titleTop - kShapeBelow - shape.height - foot - kShapeAbove);
        CGFloat middle = CGRectGetMidX(room) - CGRectGetMinX(hero.frame);
        CGRect frame = CGRectMake(round(middle - shape.width / 2), foot + kShapeAbove + round(slack / 2), shape.width, shape.height);
        CGFloat scrolled = MAX(0, nativeH - header.bounds.size.height);
        CGFloat whole = (CGRectGetMaxY(frame) + collapseOffset - scrolled - foot) / shape.height;
        [hero standShape:frame whole:whole titleTop:titleTop];
    }
    if (SGRAppTurns()) hero.alpha = sideways ? info.alpha : 1;
    // The container scrolls with the page's scroll view, the hero and the info with it.
    SGRHeroVeil *veil = hero.veil;
    [info clipUnderTopBarFollowing:list onPage:page hero:hero];
    if (veil) {
        [veil followScroll:list];
        [veil update];
    }
    // PCFF forwards hits to the content stack. Its scrolling overlay is a sibling, not a touch ancestor.
    __weak UIView *weakHeader = header;
    [hero updateAppleArtwork:header name:name];
    SGArtistProfileBind(header, hero, page, info, ^{
        UIView *live = weakHeader;
        if (live) applyHeader(live, YES);
    });
    hero.accessibilityElementsHidden = !hero.isAccessibilityElement;
    hero.accessibilityLabel = name;
    hero.accessibilityTraits = UIAccessibilityTraitImage;
}

// What the header shows besides its text: the logo, the buttons, More, and the watch on the buttons' row.
// The artist's link in the share sheet, from the top bar's Share (`from`, the popover's anchor on an iPad).
static void shareArtist(UIView *page, UIView *from) {
    NSString *uri = SGRArtistPageArtist(page, NULL);
    UIViewController *top = SGTopController();
    if (!uri || !top || !from.window) return;
    NSString *artist = [uri substringFromIndex:@"spotify:artist:".length];
    NSURL *link = [NSURL URLWithString:[@"https://open.spotify.com/artist/" stringByAppendingString:artist]];
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[link] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = from;
    sheet.popoverPresentationController.sourceRect = from.bounds;
    SGPresentDark(sheet);
    [top presentViewController:sheet animated:YES completion:nil];
}

static void applyContent(UIView *header, UIView *container, SGRHeaderInfo *info, NSString *name, UIView *listeners, UIColor *fieldColor) {
    UIView *shuffle = SGRFindByIdentifier(header, @"Components.UI.ShuffleButton", &kShuffleKey);
    UIView *play = SGRFindByIdentifier(header, @"header-play-button", &kPlayKey);
    UIView *follow = SGRFindByIdentifier(header, @"Curation.FollowButtonElementKit.FollowButton", &kFollowKey);
    UIView *more = SGRFindByIdentifier(header, @"Components.UI.ContextMenuButton*", &kMoreKey);
    UIView *page = SGRArtistPageOf(container);
    __weak UIView *weakPage = page;
    BOOL named = SGRArtistURI(page, more.accessibilityIdentifier) != nil;
    // The Music app's row: Info where shuffle was. Spotify's shuffle stays in its concealed row, for Play's hold.
    [info showLeadingSymbol:@"info" label:SGL(@"settings.artist.hide.about.title", @"About") action:!named ? nil : ^{
        NSString *uri = SGRArtistPageArtist(weakPage, NULL);
        if (uri) SGOpenSpotifyURI([NSURL URLWithString:[uri stringByAppendingString:@":about"]]);
    }];
    [info showShuffle:nil play:play trailing:follow trailingFallback:nil playColor:fieldColor];
    artistBindHold(info, header, play, shuffle, more.accessibilityIdentifier);

    SGRPinnedMore(page, &kMoreButtonKey, more);
    SGRPinnedShare(page, SGL(@"settings.player.hide.share.title", @"Share"), !named || !more ? nil : ^(UIView *anchor) {
        shareArtist(weakPage, anchor);
    });

    // The buttons arrive after the header has laid out, in a row that keeps its size and so lays nothing out
    // again (Native/Artist/Artist.x): the row's own pass is watched, a plain UIStackView.
    UIView *row = shuffle ?: play ?: follow;
    while (row && row.superview != header) row = row.superview;
    if (row && [row class] == UIStackView.class && !objc_getAssociatedObject(row, &kRowWatchedKey)) {
        objc_setAssociatedObject(row, &kRowWatchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIView *weakHeader = header;
        SGRObserveLayout(row, ^(UIView *view) {
            if (weakHeader) applyHeader(weakHeader, YES);
        });
    }
    if (row && objc_getAssociatedObject(row, &kRowWatchedKey)) info.rowFound = YES;

    static BOOL logged;
    if (!logged && header.window && name) {
        logged = YES;
        SGLog(@"redesign artist: own block \"%@\", \"%@\"; shuffle %@, play %@, follow %@, more %@", name,
              SGRFirstLabelText(listeners) ?: @"no listeners", shuffle ? @"found" : @"missing", play ? @"found" : @"missing",
              follow ? @"found" : @"missing", more ? @"found" : @"missing");
    }
}

%hook _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView
- (void)didMoveToSuperview {
    detachProfile((UIView *)self);
    [(SGRArtistLogoBinding *)objc_getAssociatedObject(self, &kLogoBindingKey) detach];
    %orig;
    if (!containerOf((UIView *)self)) teardownShift((UIView *)self, nil);
    [(UIView *)self setNeedsLayout];
}
- (void)didMoveToWindow {
    detachProfile((UIView *)self);
    [(SGRArtistLogoBinding *)objc_getAssociatedObject(self, &kLogoBindingKey) detach];
    %orig;
    [(UIView *)self setNeedsLayout];
}
- (void)layoutSubviews {
    %orig;
    applyHeader((UIView *)self, NO);
    SGRClearPageNavigationBar((UIView *)self);
}
%end

// Release rows can land after the header's last pass. Read their evidence then,
// rather than a timer which either guesses too early or keeps a page alive.
void SGRArtistSupplyCellEvidence(UICollectionViewCell *cell) {
    UIView *page = SGRArtistPageOf(cell);
    SGRArtistHeaderReference *reference = objc_getAssociatedObject(page, &kPageHeaderKey);
    UIView *header = reference.header;
    if (!header) return;
    UIView *container = containerOf(header);
    UIView *title = SGRFindByIdentifier(header, @"Encore.AdaptiveTitle", &kTitleKey);
    NSString *name = SGRFirstLabelText(title) ?: SGRFirstLabelText(keepBar(header));
    [(SGRArtistHero *)objc_getAssociatedObject(container, &kHeroKey) updateAppleArtwork:header name:name cell:cell];
}

%hook _TtC12Element_List18CollectionViewCell
- (void)layoutSubviews {
    %orig;
    SGRArtistSupplyCellEvidence((UICollectionViewCell *)self);
}
%end

static id ivarNamed(UIView *view, const char *name) {
    Ivar ivar = class_getInstanceVariable(view.class, name);
    return ivar ? object_getIvar(view, ivar) : nil;
}

// Spotify subtracts the scroll distance from a header as tall as the page is wide.
%group SGRArtistSideways
%hook SGHeaderContainer
- (void)layoutSubviews {
    %orig;
    UIView *container = (UIView *)self;
    if (!SGRSideways(container) || !objc_getAssociatedObject(container, &kInfoKey)) return;
    NSLayoutConstraint *room = ivarNamed(container, "containerHeightConstraint"), *header = ivarNamed(container, "headerViewHeightConstraint");
    UIView *tracker = ivarNamed(container, "tracker");
    // Only where it differs: a constraint set in a layout pass asks for another one.
    CGFloat height = SGRSidewaysHeaderHeight(), left = height - CGRectGetMinY(tracker.frame);
    if (fabs(room.constant - height) > 0.5) room.constant = height;
    if (fabs(header.constant - left) > 0.5) header.constant = left;
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [SGRArtistLogoBinding preloadChoices:nil]; });
    %init;
    if (SGRAppTurns()) {
        Class container = SGRPrivateSwiftClass(@"CreativeWorkPlatform_TemplateKit", @"HeaderContainer");
        if (container) %init(SGRArtistSideways, SGHeaderContainer = container);
        else SGLog(@"redesign artist: no HeaderContainer, so the header does not collapse on a phone on its side");
    }
    SGRequireClasses(@[@"_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView"]);
}
#endif
