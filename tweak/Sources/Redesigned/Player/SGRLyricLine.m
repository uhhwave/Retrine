#import "SGRLyricLine.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGROrientation.h"
#import "Redesigned/Theme/PlayerSkin.h"
#import "Redesigned/Lyrics/SGRKaraokeInternal.h"
#import "Shared/Player/PlayerState.h"
#import "Player.h"
#import "PlayerLyricLine.h"
#import "PlayerQueue.h"

static const CGFloat kChevronGap = 8, kChevronSize = 11, kFade = 24, kFeather = 12;
static const NSTimeInterval kOut = 0.1, kIn = 0.15, kSlack = 0.05, kWakeTolerance = 0.02;
// Core Animation treats a zero beginTime as "now".
static const CFTimeInterval kEpoch = 1000;

static CAKeyframeAnimation *timeline(NSArray<NSValue *> *points, BOOL steps, CGFloat (^place)(CGFloat)) {
    double length = points.lastObject.CGPointValue.x + (steps ? 1 : 0);
    NSMutableArray *times = [NSMutableArray array], *values = [NSMutableArray array];
    for (NSValue *point in points) {
        [times addObject:@(length ? point.CGPointValue.x / length : 0)];
        [values addObject:@(place(point.CGPointValue.y))];
    }
    if (times.firstObject && [times.firstObject doubleValue] > 0) {
        [times insertObject:@0 atIndex:0];
        [values insertObject:values.firstObject atIndex:0];
    }
    if (steps || !length) {
        [times addObject:@1];
        if (!steps) [values addObject:values.lastObject];
    }
    CAKeyframeAnimation *run = [CAKeyframeAnimation animationWithKeyPath:@"position.x"];
    run.calculationMode = steps ? kCAAnimationDiscrete : kCAAnimationLinear;
    run.keyTimes = times;
    run.values = values;
    run.duration = length ?: 1;
    run.beginTime = kEpoch;
    run.fillMode = kCAFillModeBoth;
    run.removedOnCompletion = NO;
    return run;
}

static UILabel *wordsLabel(NSString *text, UIFont *font, CGRect frame, CGFloat alpha, BOOL rtl) {
    UILabel *label = [[UILabel alloc] initWithFrame:frame];
    label.font = font;
    label.text = text;
    label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
    label.lineBreakMode = NSLineBreakByClipping;
    label.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    return label;
}

@interface SGRLyricRun : UIView
@property (nonatomic, readonly) SGKaraokeLine *line;
@property (nonatomic, readonly) CGFloat reach;
- (instancetype)initWithLine:(SGKaraokeLine *)line font:(UIFont *)font size:(CGSize)size leftward:(BOOL)leftward;
- (void)showMs:(NSInteger)ms speed:(double)speed;
@end

@implementation SGRLyricRun {
    CALayer *_clock;
}

- (instancetype)initWithLine:(SGKaraokeLine *)line font:(UIFont *)font size:(CGSize)size leftward:(BOOL)leftward {
    if (!(self = [super initWithFrame:(CGRect){CGPointZero, size}])) return nil;
    self.userInteractionEnabled = NO;
    _line = line;
    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.forward" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:kChevronSize weight:UIImageSymbolWeightSemibold]]];
    CGFloat dim = SGRIncreaseContrast() ? 0.65 : 0.45;
    chevron.tintColor = [UIColor colorWithWhite:1 alpha:dim];
    CGFloat arrow = ceil(chevron.bounds.size.width);
    NSMutableArray<NSNumber *> *ends = [NSMutableArray array];
    NSMutableString *text = [NSMutableString string];
    NSDictionary *attributes = @{NSFontAttributeName:font};
    for (SGKaraokeWord *word in line.words) {
        if (text.length && !word.joined) [text appendString:@" "];
        [ends addObject:@([text sizeWithAttributes:attributes].width)];
        [text appendString:word.text ?: @""];
        [ends addObject:@([text sizeWithAttributes:attributes].width)];
    }
    CGFloat width = ceil(ends.lastObject.doubleValue);
    CGFloat shown = MIN(size.width - arrow - kChevronGap, width);
    if (shown <= kFade && width > shown) return nil;
    BOOL rtl = SGRKaraokeReadsRightToLeft(text);
    _reach = shown + kChevronGap + arrow;
    CGRect row = CGRectMake(leftward ? size.width - shown : 0, 0, shown, size.height);
    chevron.center = CGPointMake(leftward ? CGRectGetMinX(row) - kChevronGap - arrow / 2 : CGRectGetMaxX(row) + kChevronGap + arrow / 2, size.height / 2);
    [self addSubview:chevron];
    UIView *clip = [[UIView alloc] initWithFrame:row];
    [self addSubview:clip];
    UIView *clock = [[UIView alloc] initWithFrame:clip.bounds];
    [clip addSubview:clock];
    _clock = clock.layer;
    UIView *words = [[UIView alloc] initWithFrame:CGRectMake(rtl ? shown - width : 0, 0, width, size.height)];
    [clock addSubview:words];
    NSArray<NSValue *> *sweep = SGRLyricSweep(line, ends);
    UILabel *bright = wordsLabel(text, font, words.bounds, 1, rtl);
    if (line.timing == SGKaraokeTimingWords || SGFlag(SGKeyLyricsSimulateWords, NO)) {
        [words addSubview:wordsLabel(text, font, words.bounds, dim, rtl)];
        CAGradientLayer *lit = [CAGradientLayer layer];
        CGFloat wide = width + kFeather;
        lit.colors = @[(id)UIColor.whiteColor.CGColor, (id)UIColor.whiteColor.CGColor, (id)UIColor.clearColor.CGColor];
        lit.locations = @[@0, @(width / wide), @1];
        lit.startPoint = CGPointMake(rtl ? 1 : 0, 0.5);
        lit.endPoint = CGPointMake(rtl ? 0 : 1, 0.5);
        lit.bounds = CGRectMake(0, 0, wide, size.height + 8);
        CGFloat (^place)(CGFloat) = ^CGFloat(CGFloat x) {
            CGFloat edge = width > 0 ? x * wide / width : 0;
            return rtl ? width - edge + wide / 2 : edge - wide / 2;
        };
        lit.position = CGPointMake(place(0), size.height / 2);
        [lit addAnimation:timeline(sweep, NO, place) forKey:@"sung"];
        bright.layer.mask = lit;
    }
    [words addSubview:bright];
    if (width > shown) {
        CAGradientLayer *fade = [CAGradientLayer layer];
        fade.frame = CGRectInset(clip.bounds, 0, -4);
        fade.colors = @[(id)UIColor.whiteColor.CGColor, (id)UIColor.clearColor.CGColor];
        fade.startPoint = CGPointMake(rtl ? kFade / shown : 1 - kFade / shown, 0.5);
        fade.endPoint = CGPointMake(rtl ? 0 : 1, 0.5);
        clip.layer.mask = fade;
        CGFloat room = shown - kFade, start = words.center.x;
        BOOL steps = SGRReduceMotion();
        NSArray *movement = steps ? SGRLyricParts(line, ends, width, room) : SGRLyricGlide(sweep, width, room);
        [words.layer addAnimation:timeline(movement, steps, ^CGFloat(CGFloat x) {
            return rtl ? start + x : start - x;
        }) forKey:@"glide"];
    }
    return self;
}

- (void)showMs:(NSInteger)ms speed:(double)speed {
    CFTimeInterval parent = [_clock.superlayer convertTime:CACurrentMediaTime() fromLayer:nil];
    double local = kEpoch + (ms - _line.start) / 1000.0;
    double now = (parent - _clock.beginTime) * _clock.speed + _clock.timeOffset;
    if (_clock.speed == (float)speed && fabs(now - local) < kSlack) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _clock.speed = (float)speed;
    _clock.timeOffset = local;
    _clock.beginTime = parent;
    [CATransaction commit];
}
@end

@interface SGRProgressLyricLine () <SGPlayerStateObserver>
@end

@implementation SGRProgressLyricLine {
    NSArray<SGKaraokeLine *> *_kept, *_lines;
    SGRLyricRun *_run;
    SGRKaraokeBreakView *_dots;
    NSInteger _dotsTo;
    CGSize _builtSize;
    NSTimer *_wake;
    BOOL _underQueue;
}

+ (UIFont *)font {
    return [UIFont systemFontOfSize:SGRPlayerLineSmall() ? 17 : 19 weight:UIFontWeightSemibold];
}

+ (CGFloat)rowHeight {
    return ceil(self.font.lineHeight);
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)]];
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[SGKaraokeLinesKeptNotification, SGLyricsOffsetsDidChangeNotification, SGRPlayerVisibilityDidChangeNotification])
        [center addObserver:self selector:@selector(follow) name:name object:nil];
    for (NSString *name in @[SGSceneActivityDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification,
                               SGLyricsWordTimingDidChangeNotification, SGRPlayerLyricLineDidChangeNotification])
        [center addObserver:self selector:@selector(redraw) name:name object:nil];
    [center addObserver:self selector:@selector(queuePlaced:) name:SGRQueueSheetPlacedNotification object:nil];
    return self;
}

- (void)dealloc {
    [_wake invalidate];
}

- (void)setHeld:(BOOL)held {
    if (_held == held) return;
    _held = held;
    [self follow];
}

- (void)queuePlaced:(NSNotification *)note {
    UIView *sheet = note.object;
    _underQueue = self.window && sheet.window == self.window &&
        CGRectContainsRect(sheet.bounds, [self convertRect:self.bounds toView:sheet]);
    [self follow];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self redraw];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self redraw];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!CGSizeEqualToSize(self.bounds.size, _builtSize)) [self redraw];
}

- (void)playerStateDidChange:(SPTPlayerState *)state { [self follow]; }
- (void)playerStateDidReport:(SPTPlayerState *)state { [self follow]; }

- (void)redraw {
    _builtSize = self.bounds.size;
    [_run removeFromSuperview];
    [_dots removeFromSuperview];
    _run = nil;
    _dots = nil;
    [UIView performWithoutAnimation:^{ [self follow]; }];
}

- (void)follow {
    [_wake invalidate];
    _wake = nil;
    BOOL landscape = SGRIsLandscapePlayer(self.window);
    if (_held || _underQueue || !SGViewForegroundActive(self) || CGRectIsEmpty(self.bounds) ||
        (!landscape && (SGRPlayerPageOpen() || SGRPlayerSkinShowing() || SGRPlayerLandscapeCovers(self.window)))) {
        [_run removeFromSuperview];
        [_dots removeFromSuperview];
        _run = nil;
        _dots = nil;
        return;
    }
    NSArray *kept = SGKaraokeLinesForTrack(SGKaraokePlayingTrack());
    if (kept != _kept) {
        _kept = kept;
        _lines = SGRLyricRowLines(kept);
    }
    NSInteger position = SGKaraokePositionMs();
    BOOL timed = position >= 0 && _lines.count;
    if (timed) position -= SGKaraokeDelayMs();
    SPTPlayerState *state = SGPlayerState();
    double speed = state.isPaused ? 0 : state.playbackSpeed;
    SGRLyricMoment moment = timed ? SGRLyricMomentAt(_lines, position) : (SGRLyricMoment){-1, 0, -1, -1};
    SGKaraokeLine *line = moment.line < 0 ? nil : _lines[(NSUInteger)moment.line];
    BOOL rests = !line && moment.restTo - moment.restFrom >= SGLyricsPageBreakMs;
    if (_run.line != line || (_dots != nil) != rests || (rests && _dotsTo != moment.restTo)) {
        SGRLyricRun *oldRun = _run;
        UIView *old = _run ?: (UIView *)_dots;
        _run = nil;
        _dots = nil;
        BOOL right = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        if (line) {
            _run = [[SGRLyricRun alloc] initWithLine:line font:[SGRProgressLyricLine font] size:self.bounds.size leftward:right];
        } else if (rests) {
            _dots = [[SGRKaraokeBreakView alloc] initWithFont:[SGRProgressLyricLine font]];
            _dots.userInteractionEnabled = NO;
            _dots.frame = self.bounds;
            _dots.right = right;
            _dotsTo = moment.restTo;
            for (SGKaraokeLine *next in _lines) {
                if (next.start != _dotsTo) continue;
                _dots.rightToLeft = SGRKaraokeReadsRightToLeft(SGKaraokeLineText(next));
                break;
            }
            [_dots playFrom:moment.restFrom to:_dotsTo];
        }
        // Better lines of the song came, and the one sung says the same in them: nothing to see but its timing.
        if (oldRun && _run && [_lines indexOfObjectIdenticalTo:oldRun.line] == NSNotFound &&
            [SGKaraokeLineText(oldRun.line) isEqualToString:SGKaraokeLineText(line)]) {
            [old removeFromSuperview];
            [self addSubview:_run];
        } else {
            if (old) [UIView animateWithDuration:kOut animations:^{ old.alpha = 0; } completion:^(BOOL finished) { [old removeFromSuperview]; }];
            UIView *fresh = _run ?: (UIView *)_dots;
            if (fresh) {
                fresh.alpha = 0;
                [self addSubview:fresh];
                [UIView animateWithDuration:kIn delay:old ? kOut : 0 options:UIViewAnimationOptionAllowUserInteraction
                                 animations:^{ fresh.alpha = 1; } completion:nil];
            }
        }
    }
    [_run showMs:position speed:speed];
    if (speed > 0 && _dots.layer.speed != (float)speed) _dots.layer.speed = (float)speed;
    [_dots showTime:position running:speed > 0 at:CACurrentMediaTime()];
    if (speed <= 0 || moment.change < 0) return;
    __weak SGRProgressLyricLine *weakSelf = self;
    _wake = [NSTimer timerWithTimeInterval:(moment.change - position) / 1000.0 / speed repeats:NO block:^(NSTimer *timer) { [weakSelf follow]; }];
    _wake.tolerance = kWakeTolerance;
    [NSRunLoop.mainRunLoop addTimer:_wake forMode:NSRunLoopCommonModes];
}

- (void)tapped {
    if ((_run || _dots) && !SGRPlayerPageOpen()) SGRPlayerToggleLyrics();
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (!_run && !_dots) return NO;
    CGFloat reach = MAX(44, _run.reach);
    BOOL right = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    return CGRectContainsPoint(CGRectMake(right ? self.bounds.size.width - reach : 0, 0, reach, self.bounds.size.height), point);
}

- (BOOL)isAccessibilityElement { return _run != nil; }
- (NSString *)accessibilityLabel { return _run ? SGKaraokeLineText(_run.line) : nil; }
- (NSString *)accessibilityHint { return SGL(@"settings.player.lyric_line.hint", @"Opens the lyrics."); }
- (UIAccessibilityTraits)accessibilityTraits { return UIAccessibilityTraitButton; }
- (BOOL)accessibilityActivate {
    if (!_run || SGRPlayerPageOpen()) return NO;
    [self tapped];
    return YES;
}
@end

__attribute__((constructor)) static void playerLyricsFlags(void) {
    SGRedesignForceFlags(@"player lyrics", @{
        @"ios-feature-lyrics.lyrics_entry_point_enabled": @NO,
        @"ios-feature-lyrics.lyrics_context_menu_toggle_enabled": @YES,
        @"ios-feature-lyrics.persistent_selected_state_enabled": @YES,
    });
}
