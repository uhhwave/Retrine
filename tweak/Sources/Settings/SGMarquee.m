#import "SGMarquee.h"
#import "Core/SGPowerMode.h"
#import "SGMotion.h"

static const CGFloat kSpeed = 30, kFade = 16, kGap = 40;
static const CFTimeInterval kRest = 3, kStartFade = 0.25;
// A line that moves keeps the screen drawing, so it goes round this often and then rests at its start.
static const int kTurns = 2;
static NSString *const kScroll = @"sg.marquee";

static BOOL endlessMarquee(void) {
    return SGFlag(SGKeyMotionTitles, NO);
}

BOOL SGPlayerMarqueeLoops(void) {
    return SGFlag(SGKeyPlayerMarqueeLoop, NO);
}

// A neutral mark takes the paragraph's direction even before a number, which itself reads left to right.
static BOOL readsRightToLeft(NSString *text) {
    __attribute__((objc_precise_lifetime)) NSTextStorage *storage = [[NSTextStorage alloc] initWithString:[@"!" stringByAppendingString:text]];
    NSLayoutManager *layout = [NSLayoutManager new];
    [storage addLayoutManager:layout];
    NSTextContainer *container = [NSTextContainer new];
    [layout addTextContainer:container];
    // TextKit resolves bidi levels during line layout, not glyph generation.
    [layout ensureLayoutForTextContainer:container];
    unsigned char level = 0;
    [layout getGlyphsInRange:NSMakeRange(0, 1) glyphs:NULL properties:NULL characterIndexes:NULL bidiLevels:&level];
    return level & 1;
}

static BOOL sg_marqueeInactive;
static NSHashTable<SGMarqueeLabel *> *sg_marqueeLabels;
static NSHashTable *sg_marqueeBackgroundedScenes;

static id marqueeWindowScene(UIWindow *window) {
    return [window respondsToSelector:@selector(windowScene)] ? window.windowScene : nil;
}

static BOOL marqueeSceneBackgrounded(UIWindow *window) {
    id scene = marqueeWindowScene(window);
    if (!scene) return NO;
    if ([sg_marqueeBackgroundedScenes containsObject:scene]) return YES;
    return [scene respondsToSelector:@selector(activationState)] &&
        [(UIWindowScene *)scene activationState] == UISceneActivationStateBackground;
}

static BOOL marqueeAppIsActive(void) {
    UIApplication *app = UIApplication.sharedApplication;
    return !sg_marqueeInactive && (!app || app.applicationState == UIApplicationStateActive);
}

@interface SGMarqueeLabel ()
- (void)updatePauseState;
@end

static void ensureMarqueeActivityObserver(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_marqueeLabels = [NSHashTable weakObjectsHashTable];
        sg_marqueeBackgroundedScenes = [NSHashTable weakObjectsHashTable];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSNotificationName name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification, UIApplicationDidBecomeActiveNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                BOOL active = [note.name isEqualToString:UIApplicationDidBecomeActiveNotification];
                dispatch_block_t apply = ^{
                    sg_marqueeInactive = !active;
                    for (SGMarqueeLabel *label in [sg_marqueeLabels allObjects]) [label updatePauseState];
                };
                if (NSThread.isMainThread) apply();
                else dispatch_async(dispatch_get_main_queue(), apply);
            }];
        }
        for (NSNotificationName name in @[UISceneDidEnterBackgroundNotification, UISceneWillEnterForegroundNotification, UISceneDidActivateNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                id scene = note.object;
                if (!scene) return;
                BOOL backgrounded = [note.name isEqualToString:UISceneDidEnterBackgroundNotification];
                dispatch_block_t apply = ^{
                    if (backgrounded) [sg_marqueeBackgroundedScenes addObject:scene];
                    else [sg_marqueeBackgroundedScenes removeObject:scene];
                    for (SGMarqueeLabel *label in [sg_marqueeLabels allObjects]) {
                        if (marqueeWindowScene(label.window) == scene) [label updatePauseState];
                    }
                };
                if (NSThread.isMainThread) apply();
                else dispatch_async(dispatch_get_main_queue(), apply);
            }];
        }
    });
}

@implementation SGMarqueeLabel {
    UIView *_strip;
    UILabel *_label, *_copy;
    CAGradientLayer *_fade;
    CGFloat _measuredWidth;
    BOOL _rightToLeft;
    CGFloat _scrolled;   // how far, and which way, the running animation travels; 0 while still, NAN to start over
    BOOL _layerPaused;
    BOOL _endless, _stills;
    int _turns;          // given since it last started again
    CFTimeInterval _begins, _ends;   // the turn that was given last, in CACurrentMediaTime
}

+ (instancetype)playerLabel {
    SGMarqueeLabel *label = [self new];
    [label readPlayerStyle];
    [NSNotificationCenter.defaultCenter addObserver:label selector:@selector(readPlayerStyle)
                                               name:SGPlayerMarqueeDidChange object:nil];
    return label;
}

- (void)readPlayerStyle {
    self.bounces = !SGPlayerMarqueeLoops();
}

- (void)setBounces:(BOOL)bounces {
    if (_bounces == bounces) return;
    _bounces = bounces;
    [self startOver];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    ensureMarqueeActivityObserver();
    [sg_marqueeLabels addObject:self];
    self.clipsToBounds = YES;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitStaticText;
    _strip = [UIView new];
    _label = [UILabel new];
    _copy = [UILabel new];
    [_strip addSubview:_label];
    [_strip addSubview:_copy];
    [self addSubview:_strip];
    _fade = [CAGradientLayer layer];
    id opaque = (id)UIColor.blackColor.CGColor, clear = (id)UIColor.clearColor.CGColor;
    _fade.colors = @[clear, opaque, opaque, clear];
    _fade.startPoint = CGPointMake(0, 0.5);
    _fade.endPoint = CGPointMake(1, 0.5);
    [self applyPauseState];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(scrollAgain)
                                               name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(scrollAgain)
                                               name:UIApplicationWillEnterForegroundNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(scrollAgain)
                                               name:SGOptimizedModeDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(scrollAgainSoon)
                                               name:NSProcessInfoPowerStateDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(motionChanged)
                                               name:SGMotionChangedNotification object:nil];
    _endless = endlessMarquee();
    _stills = SGLowPowerStills();
    return self;
}

// The power state is reported off the main thread.
- (void)scrollAgainSoon {
    dispatch_async(dispatch_get_main_queue(), ^{ [self scrollAgain]; });
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (NSString *)text { return _label.text; }
- (UIFont *)font { return _label.font; }
- (UIColor *)textColor { return _label.textColor; }

- (BOOL)effectivelyPaused {
    return _scrollingPaused || !marqueeAppIsActive() || marqueeSceneBackgrounded(self.window);
}

- (void)applyPauseState {
    BOOL paused = [self effectivelyPaused];
    if (_layerPaused == paused) return;
    _layerPaused = paused;
    CALayer *layer = _strip.layer;
    BOOL hasAnimation = [layer animationForKey:kScroll] && [_fade animationForKey:kScroll] && !isnan(_scrolled);
    if (!hasAnimation && _scrolled != 0) _scrolled = NAN;
    CFTimeInterval offset = [layer convertTime:CACurrentMediaTime() fromLayer:nil];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.speed = _fade.speed = paused ? 0 : 1;
    layer.timeOffset = _fade.timeOffset = paused ? offset : 0;
    if (!paused) {
        layer.beginTime = _fade.beginTime = 0;
        if (hasAnimation) layer.beginTime = _fade.beginTime = [layer convertTime:CACurrentMediaTime() fromLayer:nil] - offset;
    }
    [CATransaction commit];
}

- (void)updatePauseState {
    [self applyPauseState];
    if (![self effectivelyPaused] && isnan(_scrolled) && self.window) {
        [self setNeedsLayout];
        [self layoutIfNeeded];
    }
}

- (void)motionChanged {
    BOOL on = endlessMarquee(), stills = SGLowPowerStills();
    if (on == _endless && stills == _stills) return;
    _endless = on;
    _stills = stills;
    [self startOver];
}

- (void)scrollAgain {
    _stills = SGLowPowerStills();
    if (_endless) {
        [self setNeedsLayout];
        return;
    }
    [self startOver];
}

// Back to its start, with a whole rest before it moves.
- (void)rewind {
    _scrolled = NAN;
    _begins = _ends = 0;
    _turns = 0;
    [_strip.layer removeAnimationForKey:kScroll];
    [_fade removeAnimationForKey:kScroll];
    [self setNeedsLayout];
}

- (void)startOver {
    [self rewind];
    [self.partner rewind];
}

- (BOOL)rests {
    return _held || (!_endless && (_paused || _turns >= kTurns));
}

- (void)updateHold:(BOOL)held {
    if (held && _begins > CACurrentMediaTime()) {   // a turn that has not begun is a new one
        [_strip.layer removeAnimationForKey:kScroll];
        [_fade removeAnimationForKey:kScroll];
        _begins = _ends = 0;
        if (_turns > 0) _turns--;
    }
    [self setNeedsLayout];
}

- (void)setHeld:(BOOL)held {
    if (held == _held) return;
    _held = held;
    [self updateHold:held];
}

- (void)setPaused:(BOOL)paused {
    if (paused == _paused) return;
    _paused = paused;
    if (!_endless) [self updateHold:paused];
}

- (void)setText:(NSString *)text {
    if (!_attributedText && [text isEqualToString:_label.text]) return;
    _attributedText = nil;
    _label.text = _copy.text = text;
    self.accessibilityLabel = text;
    _measuredWidth = 0;
    [self startOver];
}

- (void)setAttributedText:(NSAttributedString *)text {
    if ([text isEqualToAttributedString:_attributedText]) return;
    BOOL sameTitle = [text.string isEqualToString:_label.text];
    _attributedText = [text copy];
    _label.attributedText = _copy.attributedText = _attributedText;
    self.accessibilityLabel = text.string;
    _measuredWidth = 0;
    // A color change alone should not interrupt a turn.
    if (sameTitle) [self setNeedsLayout];
    else [self startOver];
}

- (void)setFont:(UIFont *)font {
    if ([font isEqual:_label.font] && !_attributedText) return;
    _label.font = _copy.font = font;
    if (_attributedText) _attributedText = _label.attributedText;
    _measuredWidth = 0;
    [self startOver];
}

- (void)setTextColor:(UIColor *)textColor {
    _label.textColor = _copy.textColor = textColor;
    if (_attributedText) _attributedText = _label.attributedText;
}

- (void)setScrollingPaused:(BOOL)paused {
    if (_scrollingPaused == paused) return;
    _scrollingPaused = paused;
    [self updatePauseState];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    // A view out of its window loses its animations; back in one, it scrolls again.
    [self rewind];
    [self applyPauseState];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self applyPauseState];
    CGSize size = self.bounds.size;
    if (!_measuredWidth && _label.text.length) {
        _measuredWidth = ceil([_label sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].width);
        _rightToLeft = readsRightToLeft(_label.text);
    }
    BOOL powerStill = SGLowPowerStills() || (NSProcessInfo.processInfo.thermalState >= NSProcessInfoThermalStateFair && SGEnabled(SGKeyOptimizeLowPower));
    BOOL scrolls = size.width > 0 && _measuredWidth - size.width > 0.5 && !UIAccessibilityIsReduceMotionEnabled() && self.window && !powerStill;
    NSLineBreakMode breaks = scrolls ? NSLineBreakByClipping : NSLineBreakByTruncatingTail;
    if (_label.lineBreakMode != breaks) _label.lineBreakMode = _copy.lineBreakMode = breaks;
    CGFloat width = scrolls ? _measuredWidth : size.width;
    CGFloat travel = scrolls ? (_rightToLeft ? 1 : -1) * (_bounces ? width - size.width : width + kGap) : 0;
    CGRect frame = CGRectMake(scrolls && _rightToLeft ? size.width - width : 0, 0, width, size.height);
    if (!CGRectEqualToRect(_strip.frame, self.bounds)) _strip.frame = self.bounds;
    if (!CGRectEqualToRect(_label.frame, frame)) _label.frame = frame;
    CGRect after = CGRectOffset(frame, -travel, 0);
    if (!CGRectEqualToRect(_copy.frame, after)) _copy.frame = after;
    _copy.hidden = !scrolls || _bounces;

    CALayer *mask = scrolls ? _fade : nil;
    if (self.layer.mask != mask) self.layer.mask = mask;
    CALayer *layer = _strip.layer;
    if (travel == _scrolled && (!scrolls || [self rests] || (CGRectEqualToRect(_fade.frame, self.bounds) &&
        [layer animationForKey:kScroll] && [_fade animationForKey:kScroll]))) return;

    if (_begins > CACurrentMediaTime() && _turns > 0) _turns--;   // never seen
    [layer removeAnimationForKey:kScroll];
    [_fade removeAnimationForKey:kScroll];
    _begins = _ends = 0;
    _scrolled = scrolls && _layerPaused ? NAN : travel;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!_layerPaused) {
        layer.beginTime = _fade.beginTime = 0;
        layer.timeOffset = _fade.timeOffset = 0;
    }
    if (!scrolls) {
        [CATransaction commit];
        return;
    }
    _fade.frame = self.bounds;
    CGFloat edge = MIN(kFade / size.width, 0.2);
    NSArray *left = @[@0, @(edge), @1, @1], *right = @[@0, @0, @(1 - edge), @1];
    NSArray *atStart = _rightToLeft ? left : right;
    NSArray *away = @[@0, @(edge), @(1 - edge), @1];
    _fade.locations = atStart;
    [CATransaction commit];
    if (_layerPaused || [self rests]) return;
    _turns++;

    CFTimeInterval rest = _rest > 0 ? _rest : kRest;
    CFTimeInterval glide = fabs(travel) / (_speed > 0 ? _speed : kSpeed);
    CAAnimation *scroll;
    CAKeyframeAnimation *start = [CAKeyframeAnimation animationWithKeyPath:@"locations"];
    CFTimeInterval duration = glide;
    if (_bounces) {
        duration = 2 * glide + rest;
        CGFloat end = glide / duration, fade = MIN(kStartFade, glide / 3) / duration;
        CAKeyframeAnimation *bounce = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
        bounce.values = @[@0, @(travel), @(travel), @0];
        bounce.keyTimes = @[@0, @(end), @(1 - end), @1];
        scroll = bounce;
        NSArray *atEnd = _rightToLeft ? right : left;
        start.values = @[atStart, away, away, atEnd, atEnd, away, away, atStart];
        start.keyTimes = @[@0, @(fade), @(end - fade), @(end), @(1 - end), @(1 - end + fade), @(1 - fade), @1];
    } else {
        CABasicAnimation *loop = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
        loop.fromValue = @0;
        loop.toValue = @(travel);
        scroll = loop;
        start.values = @[atStart, away, away, atStart];
        start.keyTimes = @[@0, @(kStartFade / glide), @(1 - kStartFade / glide), @1];
    }
    // Separate turns leave the compositor idle during the rest.
    __weak SGMarqueeLabel *weakSelf = self;
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{
        SGMarqueeLabel *title = weakSelf;
        if (title.window && ![title effectivelyPaused] && UIApplication.sharedApplication.applicationState != UIApplicationStateBackground) [title setNeedsLayout];
    }];
    // The rest begins once the partner is back at its start too, so nothing is drawn until both leave again. One faded out counts for nothing.
    CFTimeInterval now = CACurrentMediaTime();
    SGMarqueeLabel *partner = self.partner;
    CFTimeInterval partnerRests = partner && partner.alpha > 0 && !partner.hidden
        ? (partner->_begins > now ? partner->_begins - (partner.rest > 0 ? partner.rest : kRest) : partner->_ends) : 0;
    _begins = MAX(now, partnerRests) + rest;
    _ends = _begins + duration;
    CFTimeInterval begin = [layer convertTime:_begins fromLayer:nil];
    for (CAAnimation *animation in @[scroll, start]) {
        animation.beginTime = begin;
        animation.duration = duration;
        animation.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
    }
    [layer addAnimation:scroll forKey:kScroll];
    [_fade addAnimation:start forKey:kScroll];
    [CATransaction commit];
}

@end
