#import "RadioNowPlaying.h"
#import "RadioArtwork.h"
#import "RadioBrowser.h"
#import "RadioLayout.h"
#import "RadioPlayer.h"
#import "Core/SGTopController.h"
#import "Core/SGGlass.h"
#import "Core/SGPrefs.h"
#import "Core/SGUIMode.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Player/Player.h"
#import <AVKit/AVKit.h>

extern NSString *const SGRKeyPlayerShrinkOnPause;

// The volume row's height (PlayerVolume.m).
static const CGFloat kVolumeHeight = 34;
// How much of its color each side of the LIVE rail keeps at its end beside LIVE.
static const CGFloat kRailFade = 0.35;

static UIColor *stationField(SGRStation *station) {
    return [UIColor colorWithHue:station.hue saturation:.53 brightness:.24 alpha:1];
}

static UILabel *text(UIView *host, UIFont *font) {
    UILabel *label = [UILabel new];
    label.font = font;
    label.textColor = UIColor.whiteColor;
    [host addSubview:label];
    return label;
}

static UIButton *control(UIView *host, NSString *symbol, CGFloat size, NSString *title, id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tintColor = UIColor.whiteColor;
    if (size > 0) [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold]
                                        forImageInState:UIControlStateNormal];
    if (symbol) [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    button.accessibilityLabel = title;
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [host addSubview:button];
    return button;
}

static void updateToggle(UIButton *button, SGRRadioPlayer *radio) {
    [button setImage:[UIImage systemImageNamed:radio.actionSymbol] forState:UIControlStateNormal];
    button.accessibilityLabel = radio.actionTitle;
}

static UILabel *badge(UIView *host) {
    UILabel *live = text(host, SGCategoryCappedFont(UIFontTextStyleCaption2, UIFontWeightHeavy, UIContentSizeCategoryLarge));
    live.text = SGL(@"radio.live", @"Live").localizedUppercaseString;
    live.textAlignment = NSTextAlignmentCenter;
    live.backgroundColor = UIColor.systemRedColor;
    live.layer.cornerRadius = SGRRadiusThumb;
    live.clipsToBounds = YES;
    live.adjustsFontSizeToFitWidth = YES;
    live.minimumScaleFactor = .7;
    return live;
}

@interface SGRRadioMini : UIView
@end

@implementation SGRRadioMini {
    UIImageView *_cover;
    UILabel *_title, *_detail, *_live;
    UIButton *_toggle, *_open;
    SGRStation *_station;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = @"radio.mini";
    self.clipsToBounds = YES;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFit;
    _cover.layer.cornerRadius = SGRRadiusThumb;
    _cover.clipsToBounds = YES;
    [self addSubview:_cover];
    _title = text(self, SGCategoryCappedFont(UIFontTextStyleSubheadline, UIFontWeightBold, UIContentSizeCategoryLarge));
    _detail = text(self, SGCategoryCappedFont(UIFontTextStyleCaption1, UIFontWeightMedium, UIContentSizeCategoryLarge));
    _detail.textColor = [UIColor.whiteColor colorWithAlphaComponent:.78];
    _live = badge(self);
    _title.isAccessibilityElement = _detail.isAccessibilityElement = _live.isAccessibilityElement = NO;
    _open = control(self, nil, 0, SGL(@"radio.now_playing", @"Now playing"), self, @selector(open));
    _toggle = control(self, nil, 22, nil, SGRRadioPlayer.shared, @selector(toggle));
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGRRadioDidChange object:nil];
    [self refresh:nil];
    return self;
}

- (void)open {
    UIViewController *host = SGTopControllerInWindow(self.window, nil, nil);
    if (!SGRRadioPlayer.shared.station || host.presentedViewController || [host isKindOfClass:SGRRadioNowPlayingViewController.class]) return;
    SGRRadioNowPlayingViewController *screen = [SGRRadioNowPlayingViewController new];
    screen.modalPresentationStyle = UIModalPresentationOverFullScreen;
    SGPresentDark(screen);
    [host presentViewController:screen animated:!SGRReduceMotion() completion:nil];
}

- (void)refresh:(NSNotification *)note {
    SGRRadioPlayer *radio = SGRRadioPlayer.shared;
    if (!radio.station) return;
    if (_station != radio.station) {
        SGRStation *station = _station = radio.station;
        _title.text = station.name;
        self.backgroundColor = stationField(station);
        __weak typeof(self) weakSelf = self;
        SGRRadioArtwork(station, YES, ^(UIImage *image) {
            SGRRadioMini *mini = weakSelf;
            if (mini && mini->_station == station) mini->_cover.image = image;
        });
    }
    _detail.text = radio.subtitle;
    _open.accessibilityValue = [NSString stringWithFormat:@"%@, %@", _title.text, _detail.text];
    _live.hidden = radio.state != SGRRadioPlaying;
    updateToggle(_toggle, radio);
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (CGRectIsEmpty(self.bounds)) return;
    CGFloat gap = SGRGrid, w = self.bounds.size.width, h = self.bounds.size.height;
    CGFloat side = MAX(0, h - 2 * gap), button = MIN(w, MAX(SGRGlassCircleSize, h));
    _cover.frame = CGRectMake(1.5 * gap, gap, side, side);
    _toggle.frame = CGRectMake(MAX(0, w - button - gap/2), 0, button, h);
    _open.frame = CGRectMake(0, 0, CGRectGetMinX(_toggle.frame), h);
    CGFloat x = CGRectGetMaxX(_cover.frame) + gap;
    CGFloat width = MAX(0, CGRectGetMinX(_toggle.frame) - x);
    CGFloat badgeWidth = _live.hidden ? 0 : MIN(width / 2, ceil(_live.intrinsicContentSize.width) + gap);
    CGFloat y = (h - _title.font.lineHeight - _detail.font.lineHeight) / 2;
    _title.frame = CGRectMake(x, y, width, _title.font.lineHeight);
    _live.frame = CGRectMake(x, CGRectGetMaxY(_title.frame), badgeWidth, _detail.font.lineHeight);
    CGFloat inset = badgeWidth ? badgeWidth + gap/2 : 0;
    _detail.frame = CGRectMake(x + inset, CGRectGetMinY(_live.frame), MAX(0, width-inset), _detail.font.lineHeight);
}
@end

UIView *SGRRadioMiniPlayer(UIView *existing) {
    if (SGRRadioLocation() == SGRRadioDisabled || !SGRRadioPlayer.shared.station) return nil;
    return existing ?: [SGRRadioMini new];
}

@interface SGRRadioNowPlayingViewController ()
@property (nonatomic, weak) UIViewController *spotifyHost;
@property (nonatomic, weak) CALayer *playerLayer;
@end

static char playerGeometry;

// One side of the LIVE rail: a capsule in the progress bar's color, fading toward LIVE.
@interface SGRRadioRail : UIView
@end

@implementation SGRRadioRail
+ (Class)layerClass { return CAGradientLayer.class; }
@end

static SGRRadioRail *rail(UIView *host, CGFloat from) {
    SGRRadioRail *rail = [SGRRadioRail new];
    rail.userInteractionEnabled = NO;
    rail.accessibilityIdentifier = @"radio.liveRail";
    CAGradientLayer *layer = (CAGradientLayer *)rail.layer;
    layer.startPoint = CGPointMake(from, .5);
    layer.endPoint = CGPointMake(1 - from, .5);
    layer.masksToBounds = YES;
    [host addSubview:rail];
    return rail;
}

static void paintRail(UIView *rail, UIColor *color) {
    CGFloat alpha = CGColorGetAlpha(color.CGColor);
    ((CAGradientLayer *)rail.layer).colors = @[(id)color.CGColor, (id)[color colorWithAlphaComponent:alpha * kRailFade].CGColor];
}

@implementation SGRRadioNowPlayingViewController {
    UIImageView *_backdrop, *_cover;
    UIView *_blur, *_grip, *_railLeading, *_railTrailing, *_volume;
    SGRShadowPlate *_shadow;
    UIButton *_close, *_previous, *_toggle, *_next, *_stop;
    AVRoutePickerView *_route;
    UILabel *_title, *_track, *_region, *_live;
    SGRStation *_station;
    BOOL _shrunk;
}

- (void)matchPlayerGeometry:(CALayer *)layer {
    UIView *overlay = self.view;
    overlay.layer.anchorPoint = layer.anchorPoint;
    overlay.bounds = layer.bounds;
    overlay.center = layer.position;
    overlay.layer.transform = layer.transform;
}

- (void)setPlayerLayer:(CALayer *)layer {
    CALayer *previous = _playerLayer;
    if (previous == layer) return;
    _playerLayer = layer;
    // A frame change writes bounds and position; the frame itself is
    // undefined while the swipe-down transition applies a transform.
    for (NSString *key in @[@"bounds", @"position", @"anchorPoint", @"transform"]) {
        [previous removeObserver:self forKeyPath:key context:&playerGeometry];
        [layer addObserver:self forKeyPath:key options:0 context:&playerGeometry];
    }
    if (layer) [self matchPlayerGeometry:layer];
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &playerGeometry) {
        if (object == _playerLayer) [self matchPlayerGeometry:object];
    } else [super observeValueForKeyPath:key ofObject:object change:change context:context];
}

- (void)dealloc {
    self.playerLayer = nil;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIView *view = self.view;
    view.accessibilityIdentifier = @"radio.nowPlaying";
    view.accessibilityViewIsModal = YES;
    view.backgroundColor = UIColor.blackColor;
    _backdrop = [UIImageView new];
    _backdrop.contentMode = UIViewContentModeScaleAspectFill;
    _backdrop.alpha = .58;
    [view addSubview:_backdrop];
    _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
    [view addSubview:_blur];
    _close = control(view, nil, 0, SGL(@"radio.collapse", @"Minimize player"), self, @selector(close));
    _grip = [UIView new];
    _grip.userInteractionEnabled = NO;
    _grip.backgroundColor = [UIColor.whiteColor colorWithAlphaComponent:.65];
    [_close addSubview:_grip];
    _shadow = [SGRShadowPlate new];
    [view addSubview:_shadow];
    _cover = [UIImageView new];
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    _cover.clipsToBounds = YES;
    _cover.contentMode = UIViewContentModeScaleAspectFit;
    [view addSubview:_cover];
    _title = text(view, SGRPlayerTitleFont(UIContentSizeCategoryExtraLarge));
    _track = text(view, SGRPlayerArtistFont(UIContentSizeCategoryExtraLarge));
    _region = text(view, SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryLarge));
    _region.accessibilityIdentifier = @"radio.region";
    _region.textAlignment = NSTextAlignmentCenter;
    _region.layer.cornerRadius = SGRRadiusThumb;
    _region.layer.cornerCurve = kCACornerCurveContinuous;
    _region.clipsToBounds = YES;
    for (UILabel *label in @[_title, _track, _region]) {
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = .75;
    }
    _railLeading = rail(view, 0);
    _railTrailing = rail(view, 1);
    _live = text(view, SGCategoryCappedFont(UIFontTextStyleSubheadline, UIFontWeightBold, UIContentSizeCategoryLarge));
    _live.text = SGL(@"radio.live", @"Live").localizedUppercaseString;
    _live.textAlignment = NSTextAlignmentCenter;
    _live.adjustsFontSizeToFitWidth = YES;
    _live.minimumScaleFactor = .75;
    SGRRadioPlayer *radio = SGRRadioPlayer.shared;
    _previous = control(view, @"backward.end.fill", 26, SGL(@"radio.previous", @"Previous station"), radio, @selector(previous));
    _next = control(view, @"forward.end.fill", 26, SGL(@"radio.next", @"Next station"), radio, @selector(next));
    _toggle = control(view, nil, 46, nil, radio, @selector(toggle));
    if (SGRPlayerVolumeOn()) {
        _volume = SGRPlayerMakeVolumeRow();
        _volume.accessibilityIdentifier = @"radio.volume";
        [view addSubview:_volume];
    }
    _stop = control(view, @"stop.fill", 18, SGL(@"radio.stop", @"Stop"), radio, @selector(stop));
    _route = [AVRoutePickerView new];
    _route.tintColor = UIColor.whiteColor;
    _route.activeTintColor = SGRAccent();
    _route.accessibilityLabel = SGL(@"radio.route", @"AirPlay");
    [view addSubview:_route];
    [view addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    for (NSNotificationName name in @[SGRRadioDidChange, UIAccessibilityReduceMotionStatusDidChangeNotification,
                                      UIAccessibilityReduceTransparencyStatusDidChangeNotification,
                                      UIAccessibilityDarkerSystemColorsStatusDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:name object:nil];
    [self refresh:nil];
}

- (void)close {
    UIViewController *host = self.spotifyHost ?: self;
    if (host.isBeingDismissed) return;
    if (host.navigationController.topViewController == host && host.navigationController.viewControllers.count > 1)
        [host.navigationController popViewControllerAnimated:!SGRReduceMotion()];
    else [host dismissViewControllerAnimated:!SGRReduceMotion() completion:nil];
}

- (BOOL)accessibilityPerformEscape { [self close]; return YES; }

- (void)drag:(UIPanGestureRecognizer *)pan {
    UIView *target = self.view;
    CGFloat distance = MAX(0, [pan translationInView:target.superview].y);
    CALayer *player = _playerLayer;
    CATransform3D base = player ? player.transform : CATransform3DIdentity;
    if (pan.state == UIGestureRecognizerStateChanged && !SGRReduceMotion()) {
        CATransform3D dragged = base;
        dragged.m42 += distance;
        target.layer.transform = dragged;
    }
    if (pan.state == UIGestureRecognizerStateCancelled || pan.state == UIGestureRecognizerStateEnded) {
        BOOL close = pan.state == UIGestureRecognizerStateEnded && distance > self.view.bounds.size.height / 6;
        [UIView animateWithDuration:SGRReduceMotion() || close ? 0 : SGRCrossfade animations:^{
            target.layer.transform = base;
        }];
        if (close) [self close];
    }
}

- (void)refresh:(NSNotification *)note {
    SGRRadioPlayer *radio = SGRRadioPlayer.shared;
    if (!radio.station) {
        if (!self.spotifyHost && self.presentingViewController) [self dismissViewControllerAnimated:NO completion:nil];
        return;
    }
    if (_station != radio.station) {
        SGRStation *station = _station = radio.station;
        self.view.backgroundColor = stationField(station);
        _title.text = station.name;
        _region.text = [NSString stringWithFormat:@"%@ · %@", station.region.length ? station.region : station.countryCode,
                        SGRRadioFilterName(station.genre)];
        __weak typeof(self) weakSelf = self;
        SGRRadioArtwork(station, NO, ^(UIImage *image) {
            SGRRadioNowPlayingViewController *screen = weakSelf;
            if (!screen || screen->_station != station) return;
            screen->_backdrop.image = screen->_cover.image = image;
            screen->_shadow.hidden = !image;
        });
    }
    _track.text = radio.subtitle;
    // The station's field stays dark under every theme, so its ink is the stock white over a dark field.
    _track.textColor = _region.textColor = SGRStockSecondary();
    _region.backgroundColor = SGRStockHairline();
    BOOL live = radio.state == SGRRadioPlaying;
    _live.textColor = live ? UIColor.whiteColor : SGRStockSecondary();
    _live.isAccessibilityElement = live;
    UIColor *bar = live ? SGRStockSecondary() : SGRStockHairline();
    if (_volume) SGRPlayerInkVolumeRow(_volume, SGRStockSecondary(), SGRStockHairline(), SGRStockSecondary());
    paintRail(_railLeading, bar);
    paintRail(_railTrailing, bar);
    _backdrop.hidden = _blur.hidden = SGRReduceTransparency();
    _shadow.hidden = !_cover.image;
    _previous.enabled = _next.enabled = radio.canSkip;
    updateToggle(_toggle, radio);
    BOOL shrunk = !radio.active && SGEnabled(SGRKeyPlayerShrinkOnPause);
    if (shrunk != _shrunk) {
        _shrunk = shrunk;
        SGRAnimate(SGRMotionLayout, ^{ [self shapeCover]; }, nil);
    } else [self shapeCover];
    [self.view setNeedsLayout];
}

- (void)shapeCover {
    SGRRadioCoverLook look = SGRRadioCoverLookFor(SGRPlayerCoverSize(), _shrunk, SGRReduceMotion());
    _cover.transform = _shadow.transform = CGAffineTransformMakeScale(look.scale, look.scale);
    _cover.alpha = look.alpha;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *view = self.view;
    CGRect bounds = view.bounds;
    if (CGRectIsEmpty(bounds)) return;
    _blur.frame = _backdrop.frame = bounds;
    CGFloat gap = SGRGrid, hit = SGRGlassCircleSize;
    SGRRadioLayout layout = SGRRadioLayoutMake((SGRRadioLayoutInput){
        .bounds = bounds, .safe = UIEdgeInsetsInsetRect(bounds, view.safeAreaInsets),
        .grid = gap, .hit = hit, .margin = SGRPlayerSideMargin, .bar = SGRPlayerBarHeight,
        .volumeToRow = SGRPlayerVolumeToRow, .volume = _volume ? kVolumeHeight : 0,
        .title = ceil(_title.font.lineHeight), .track = ceil(_track.font.lineHeight),
        .live = ceil(_live.font.lineHeight), .region = ceil(_region.font.lineHeight),
        .liveWidth = ceil(_live.intrinsicContentSize.width), .regionWidth = ceil(_region.intrinsicContentSize.width),
    });
    _close.frame = layout.close;
    _grip.frame = CGRectMake(hit / 2, (hit - gap / 2) / 2, hit, gap / 2);
    _grip.layer.cornerRadius = gap / 4;
    CGRect cover = layout.cover;
    CGFloat radius = MIN(cover.size.width / 2, SGRPlayerCoverRadius());
    for (UIView *art in @[_shadow, _cover]) {
        art.bounds = (CGRect){CGPointZero, cover.size};
        art.center = CGPointMake(CGRectGetMidX(cover), CGRectGetMidY(cover));
    }
    _cover.layer.cornerRadius = radius;
    if (_shadow.cornerRadius != radius) _shadow.cornerRadius = radius;
    _title.frame = layout.title;
    _track.frame = layout.track;
    _live.frame = layout.live;
    _railLeading.frame = layout.railLeading;
    _railTrailing.frame = layout.railTrailing;
    _railLeading.layer.cornerRadius = _railTrailing.layer.cornerRadius = SGRPlayerBarHeight / 2;
    _region.frame = layout.region;
    _previous.frame = layout.previous;
    _toggle.frame = layout.toggle;
    _next.frame = layout.next;
    _volume.frame = layout.volumeRow;
    _volume.hidden = !layout.volume;
    _stop.frame = layout.stop;
    _route.frame = layout.route;
}
@end

static void syncPlayer(void) {
    static SGRRadioNowPlayingViewController *attached;
    UIViewController *host = nil;
    if (SGRRadioLocation() != SGRRadioDisabled && SGRRadioPlayer.shared.station && SGRPlayerIsVisible()) {
        Class player = NSClassFromString(@"_TtC19NowPlaying_ViewImpl24NowPlayingViewController");
        for (UIResponder *r = (UIView *)SGRPlayerField(); r; r = r.nextResponder) {
            if ([r isKindOfClass:player]) { host = (UIViewController *)r; break; }
        }
    }
    UIView *player = host.viewIfLoaded, *container = player.superview;
    SGRRadioNowPlayingViewController *screen = attached;
    if (screen && (!container || screen.spotifyHost != host || screen.playerLayer != player.layer || screen.view.superview != container)) {
        screen.playerLayer = nil;
        [screen willMoveToParentViewController:nil];
        [screen.view removeFromSuperview];
        [screen removeFromParentViewController];
        attached = screen = nil;
    }
    if (!container || screen) return;
    // Spotify raises its lyrics and queue inside the player on every wide
    // layout. Keep both drawing and hit testing above that entire subtree.
    attached = screen = [SGRRadioNowPlayingViewController new];
    screen.spotifyHost = host;
    UIViewController *owner = host.parentViewController;
    [owner addChildViewController:screen];
    UIView *overlay = screen.view;
    overlay.translatesAutoresizingMaskIntoConstraints = YES;
    overlay.autoresizingMask = player.autoresizingMask;
    screen.playerLayer = player.layer;
    [container insertSubview:overlay aboveSubview:player];
    if (owner) [screen didMoveToParentViewController:owner];
}

__attribute__((constructor)) static void observePlayer(void) {
    if (!SGRedesignedUI()) return;
    for (NSNotificationName name in @[SGRRadioDidChange, SGRPlayerVisibilityDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) { syncPlayer(); }];
}
