#import <objc/runtime.h>
#import "Player.h"
#import "PlayerChip.h"
#import "PlayerChorus.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Core/SGCore.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"

NSNotificationName const SGRChorusDidChangeNotification = @"spotifyglass.redesign.player.chorusesChanged";
static NSString *sg_track;
static NSArray<NSValue *> *sg_ranges;
static double sg_durationMs;
static BOOL sg_ahead, sg_marksOn;
static NSTimer *sg_clock;
static NSInteger sg_jumpedTo;
static CFTimeInterval sg_until;
static const CFTimeInterval kCatchUp = 1.5;
static const NSInteger kReachedMs = 1000;
static const NSUInteger kMinRepeatedLines = 8;
static const NSInteger kMinChorusDurationMs = 5000, kMaxChorusDurationMs = 75000;
static const NSInteger kMinChorusGapMs = 10000;
static const NSUInteger kMinChorusGapLines = 4;

BOOL SGRChorusMarksEnabled(void) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPlayerChorusMarks];
    if (value != nil) return [value boolValue];
    return SGEnabled(SGRKeyPlayerChoruses);
}

BOOL SGRChorusButtonEnabled(void) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPlayerChorusButton];
    if (value != nil) return [value boolValue];
    return SGEnabled(SGRKeyPlayerChoruses);
}

static NSString *normalizeLyricLine(NSString *raw) {
    if (!raw.length) return nil;
    static NSCharacterSet *stripSet;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSMutableCharacterSet punctuationCharacterSet];
        [set formUnionWithCharacterSet:NSCharacterSet.symbolCharacterSet];
        stripSet = [set copy];
    });
    NSString *lower = raw.lowercaseString;
    NSArray<NSString *> *parts = [lower componentsSeparatedByCharactersInSet:stripSet];
    NSString *joined = [parts componentsJoinedByString:@" "];
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (NSString *token in [joined componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        if (token.length) [words addObject:token];
    }
    if (!words.count) return nil;
    NSString *normalized = [words componentsJoinedByString:@" "];
    return (words.count >= 2 || normalized.length >= 6) ? normalized : nil;
}

static NSArray<NSValue *> *repeatedBlockRanges(NSArray<SGKaraokeLine *> *lines, NSInteger delay) {
    NSMutableArray<SGKaraokeLine *> *timed = [NSMutableArray array];
    NSMutableArray *norms = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) {
        if (line.timing == SGKaraokeTimingNone) continue;
        [timed addObject:line];
        NSString *norm = normalizeLyricLine(SGKaraokeSourceText(line));
        [norms addObject:norm ?: NSNull.null];
    }
    NSUInteger n = timed.count;
    if (n < kMinRepeatedLines) return nil;

    // Group candidate start indices by 2-line normalized key.
    NSMutableDictionary<NSString *, NSMutableArray<NSNumber *> *> *seeds = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i + 1 < n; i++) {
        if (norms[i] == NSNull.null || norms[i + 1] == NSNull.null) continue;
        NSString *key = [NSString stringWithFormat:@"%@\n%@", norms[i], norms[i + 1]];
        NSMutableArray<NSNumber *> *list = seeds[key];
        if (!list) {
            list = [NSMutableArray array];
            seeds[key] = list;
        }
        [list addObject:@(i)];
    }

    NSArray<NSValue *> *bestSpans = nil;
    NSUInteger bestCoverage = 0, bestCount = 0;
    NSInteger bestDuration = 0;

    for (NSArray<NSNumber *> *starts in seeds.allValues) {
        if (starts.count < 2) continue;
        // Extend common block length across at least the first two non-overlapping occurrences.
        NSUInteger first = starts[0].unsignedIntegerValue;
        NSUInteger maxLen = 2;
        for (NSUInteger s = 1; s < starts.count; s++) {
            NSUInteger other = starts[s].unsignedIntegerValue;
            if (other < first + 2) continue;
            NSUInteger len = 2;
            while (first + len < other && other + len < n &&
                   norms[first + len] != NSNull.null &&
                   [norms[first + len] isEqual:norms[other + len]]) {
                len++;
            }
            if (len > maxLen) maxLen = len;
        }
        // Check distinct substantive line count in [first, first + maxLen).
        NSMutableSet<NSString *> *distinct = [NSMutableSet set];
        for (NSUInteger k = 0; k < maxLen; k++) [distinct addObject:norms[first + k]];
        if (maxLen < 3 && distinct.count < 2) continue;

        // Collect all matching occurrences of this block length.
        NSMutableArray<NSNumber *> *matched = [NSMutableArray array];
        for (NSNumber *startNum in starts) {
            NSUInteger idx = startNum.unsignedIntegerValue;
            if (idx + maxLen > n) continue;
            BOOL ok = YES;
            for (NSUInteger k = 0; k < maxLen; k++) {
                if (norms[idx + k] == NSNull.null || ![norms[idx + k] isEqual:norms[first + k]]) {
                    ok = NO;
                    break;
                }
            }
            if (ok) [matched addObject:@(idx)];
        }
        if (matched.count < 2) continue;

        // Filter for non-overlapping, well-separated occurrences with valid duration (5s-75s).
        NSMutableArray<NSValue *> *spans = [NSMutableArray array];
        NSUInteger prevEndIdx = 0;
        NSInteger prevEndMs = 0, totalDuration = 0;
        for (NSNumber *startNum in matched) {
            NSUInteger idx = startNum.unsignedIntegerValue;
            NSUInteger endIdx = idx + maxLen;
            if (spans.count && idx < prevEndIdx) continue;
            double rawStart = timed[idx].start + (double)delay;
            if (rawStart >= sg_durationMs) break;
            NSInteger startMs = (NSInteger)MIN(sg_durationMs, MAX(0, rawStart));

            SGKaraokeLine *lastLine = timed[endIdx - 1];
            double rawEnd = lastLine.end > lastLine.start ? (lastLine.end + (double)delay)
                          : (endIdx < n ? (timed[endIdx].start + (double)delay) : (lastLine.start + (double)delay + 4000));
            NSInteger endMs = (NSInteger)MIN(sg_durationMs, MAX((double)startMs, rawEnd));
            NSInteger dur = endMs - startMs;
            if (dur < kMinChorusDurationMs || dur > kMaxChorusDurationMs) continue;

            if (spans.count) {
                NSInteger gapMs = startMs - prevEndMs;
                NSUInteger gapLines = idx - prevEndIdx;
                if (gapMs < kMinChorusGapMs && gapLines < kMinChorusGapLines) continue;
            }
            [spans addObject:[NSValue valueWithRange:NSMakeRange(startMs, dur)]];
            prevEndIdx = endIdx;
            prevEndMs = endMs;
            totalDuration += dur;
        }
        if (spans.count < 2) continue;
        NSUInteger coverage = spans.count * maxLen;
        if (coverage > bestCoverage ||
            (coverage == bestCoverage && spans.count > bestCount) ||
            (coverage == bestCoverage && spans.count == bestCount && totalDuration > bestDuration)) {
            bestCoverage = coverage;
            bestCount = spans.count;
            bestDuration = totalDuration;
            bestSpans = spans;
        }
    }
    return bestSpans ?: @[];
}

// The installed sheet retains timed section headings, not TTML div attributes. A heading without
// a following named section gives a start only, never a duration inferred from the words.
static NSArray<NSValue *> *ranges(NSArray<SGKaraokeLine *> *lines) {
    static NSRegularExpression *heading;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        heading = [NSRegularExpression regularExpressionWithPattern:
            @"^\\[(chorus|pre[- ]?chorus|post[- ]?chorus|verse|bridge|intro|outro|instrumental|interlude|refrain)(?: [0-9]+)?(?:: [^\\[\\]]+)?\\]$"
            options:NSRegularExpressionCaseInsensitive error:nil];
    });
    NSMutableArray<NSValue *> *found = [NSMutableArray array];
    NSInteger start = NSNotFound;
    BOOL hasBracketHeading = NO;
    // The track watcher may not have updated SGKaraokeDelayMs's current track yet.
    NSInteger delay = SGInt(SGKeyLyricsDelay, 0) + SGLyricsTrackOffsetMs(sg_track) + SGLyricsRouteOffsetMs();
    for (SGKaraokeLine *line in lines) {
        if (line.timing == SGKaraokeTimingNone) continue;
        NSString *text = SGKaraokeSourceText(line);
        if (![text hasPrefix:@"["]) continue;
        NSTextCheckingResult *part = [heading firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
        if (!part) continue;
        hasBracketHeading = YES;
        double at = line.start + (double)delay;
        NSInteger position = MIN(sg_durationMs, MAX(0, at));
        if (start != NSNotFound && position > start)
            [found addObject:[NSValue valueWithRange:NSMakeRange(start, position - start)]];
        if (at >= sg_durationMs) return found;
        BOOL chorus = [[text substringWithRange:[part rangeAtIndex:1]] caseInsensitiveCompare:@"Chorus"] == NSOrderedSame;
        start = chorus ? position : NSNotFound;
    }
    if (start != NSNotFound) [found addObject:[NSValue valueWithRange:NSMakeRange(start, 0)]];
    if (hasBracketHeading) return found;
    return repeatedBlockRanges(lines, delay);
}

BOOL SGRChorusAhead(void) { return SGRChorusButtonEnabled() && sg_ahead; }

static NSInteger nextStart(void) {
    NSInteger at = SGKaraokePositionMs();
    if (at < 0) return NSNotFound;
    if (CACurrentMediaTime() < sg_until) at = MAX(at, sg_jumpedTo);
    for (NSValue *range in sg_ranges) {
        NSInteger start = range.rangeValue.location;
        if (start > at + kReachedMs) return start;
    }
    return NSNotFound;
}

static void refresh(BOOL marksChanged) {
    [sg_clock invalidate];
    sg_clock = nil;
    NSTimeInterval catchUp = sg_until - CACurrentMediaTime();
    // Keep the last tap target while the player catches up, so another quick tap cannot seek the bar.
    BOOL ahead = SGRChorusButtonEnabled() && sg_ranges.count && (catchUp > 0 || nextStart() != NSNotFound);
    if (marksChanged || ahead != sg_ahead) {
        sg_ahead = ahead;
        [NSNotificationCenter.defaultCenter postNotificationName:SGRChorusDidChangeNotification object:nil];
    }
    if (!ahead) return;
    NSTimeInterval wait = catchUp;
    if (wait <= 0) {
        SPTPlayerState *state = SGPlayerState();
        if (state.isPaused || !(state.playbackSpeed > 0)) return;
        NSInteger last = (NSInteger)sg_ranges.lastObject.rangeValue.location;
        wait = (last - kReachedMs - SGKaraokePositionMs()) / (1000.0 * state.playbackSpeed);
    }
    sg_clock = [NSTimer scheduledTimerWithTimeInterval:MAX(0, wait) + 0.05 repeats:NO block:^(NSTimer *timer) {
        refresh(NO);
    }];
    sg_clock.tolerance = 0.2;
}

void SGRChorusRead(void) {
    if (!SGRedesignedUI() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *track = SGKaraokePlayingTrack();
    double duration = SGPlayerState().duration * 1000;
    BOOL changed = ![track isEqual:sg_track] || duration != sg_durationMs;
    sg_track = [track copy];
    sg_durationMs = duration;
    BOOL marksOn = SGRChorusMarksEnabled();
    BOOL active = marksOn || SGRChorusButtonEnabled();
    NSArray *lines = track && isfinite(duration) && duration > 0 && active
        ? SGKaraokeLinesForTrack(track) : nil;
    NSArray *marks = lines.count ? ranges(lines) : nil;
    BOOL redraw = ((sg_ranges.count || marks.count) && (changed || ![marks isEqual:sg_ranges])) || (marksOn != sg_marksOn);
    sg_marksOn = marksOn;
    if (redraw) sg_until = 0;
    sg_ranges = marks;
    refresh(redraw);
}

void SGRChorusJump(void) {
    if (!sg_ahead || ![sg_track isEqual:SGKaraokePlayingTrack()]) return;
    NSInteger start = nextStart();
    if (start == NSNotFound) return;
    sg_jumpedTo = start;
    sg_until = CACurrentMediaTime() + kCatchUp;
    SGPlayFeedback(SGFeedbackSkip);
    SGRSeekTapForget();
    SGKaraokeSeek(start);
    refresh(NO);
}

@interface SGRChorusWatcher : NSObject <SGPlayerStateObserver>
@end

@implementation SGRChorusWatcher
- (void)playerStateDidChange:(SPTPlayerState *)state { SGRChorusRead(); }
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *track = SGKaraokePlayingTrack();
    if (state.duration * 1000 != sg_durationMs || (track != sg_track && ![track isEqual:sg_track])) SGRChorusRead();
    else if (sg_ranges.count) refresh(NO);
}
- (void)linesKept:(NSNotification *)note {
    if ([note.object isEqual:sg_track]) SGRChorusRead();
}
- (void)read { SGRChorusRead(); }
- (void)stop {
    [sg_clock invalidate];
    sg_clock = nil;
}
@end

void SGRChorusStart(void) {
    static SGRChorusWatcher *watcher;
    watcher = [SGRChorusWatcher new];
    SGAddPlayerStateObserver(watcher);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:watcher selector:@selector(linesKept:) name:SGKaraokeLinesKeptNotification object:nil];
    [center addObserver:watcher selector:@selector(read) name:SGLyricsOffsetsDidChangeNotification object:nil];
    [center addObserver:watcher selector:@selector(read) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:watcher selector:@selector(stop) name:UIApplicationWillResignActiveNotification object:nil];
}

const CGFloat SGRChorusSoftEdge = 4;
static const CGFloat kLeastStretch = 10, kLeastApart = 4;

BOOL SGRChorusHasMarks(void) { return sg_marksOn && sg_ranges.count; }

NSArray<NSValue *> *SGRChorusStretches(CGFloat length) {
    if (!SGRChorusHasMarks() || length <= 0) return nil;
    NSMutableArray<NSValue *> *spans = [NSMutableArray array];
    for (NSValue *value in sg_ranges) {
        NSRange range = value.rangeValue;
        CGFloat start = range.location / sg_durationMs * length;
        CGFloat end = MIN(length, MAX(NSMaxRange(range) / sg_durationMs * length, start + kLeastStretch));
        start = MAX(0, MIN(start, end - kLeastStretch));
        CGPoint previous = spans.lastObject.CGPointValue;
        if (spans.count && start - previous.y < kLeastApart) {
            start = previous.x;
            end = MAX(end, previous.y);
            [spans removeLastObject];
        }
        [spans addObject:[NSValue valueWithCGPoint:CGPointMake(start, end)]];
    }
    return spans;
}

@implementation SGRChorusMarks
- (instancetype)init {
    if (!(self = [super init])) return nil;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(setNeedsLayout) name:SGRChorusDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(setNeedsLayout) name:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil];
    return self;
}

- (void)placeOn:(CGRect)bar {
    if (CGRectEqualToRect(self.frame, bar)) return;
    BOOL resized = !CGSizeEqualToSize(self.bounds.size, bar.size);
    self.frame = bar;
    if (resized) [self setNeedsLayout];
}

- (void)layoutSublayers {
    [super layoutSublayers];
    NSArray<NSValue *> *spans = SGRChorusStretches(self.bounds.size.width);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    while (self.sublayers.count > spans.count) [self.sublayers.lastObject removeFromSuperlayer];
    UIColor *white = [UIColor colorWithWhite:1 alpha:UIAccessibilityDarkerSystemColorsEnabled() ? 0.6 : 0.37];
    UIColor *clear = [white colorWithAlphaComponent:0];
    for (NSUInteger i = 0; i < spans.count; i++) {
        if (i == self.sublayers.count) [self addSublayer:[CAGradientLayer layer]];
        CAGradientLayer *layer = (CAGradientLayer *)self.sublayers[i];
        CGPoint pair = spans[i].CGPointValue;
        layer.frame = CGRectMake(pair.x, 0, pair.y - pair.x, self.bounds.size.height);
        CGFloat soft = MIN(0.5, SGRChorusSoftEdge / layer.bounds.size.width);
        layer.startPoint = CGPointMake(0, 0.5);
        layer.endPoint = CGPointMake(1, 0.5);
        layer.colors = @[(id)clear.CGColor, (id)white.CGColor, (id)white.CGColor, (id)clear.CGColor];
        layer.locations = @[@0, @(soft), @(1 - soft), @1];
    }
    [CATransaction commit];
}
@end

static const CGFloat kChipInsetX = 7, kChipInsetY = 3, kGlyphGap = 4, kChipGap = 8;
static const CGFloat kMinTouchWidth = 64;
static char kButtonKey, kChipsKey, kHandsKey;

@implementation SGRChorusButton {
    UILabel *_word;
    UIImageView *_chevrons;
    BOOL _suppressed;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _word = [UILabel new];
    _word.text = SGL(@"player.chorus.title", @"Chorus");
    _chevrons = [UIImageView new];
    _chevrons.contentMode = UIViewContentModeCenter;
    [self addSubview:_word];
    [self addSubview:_chevrons];
    self.layer.cornerRadius = 6;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _reach = UIEdgeInsetsMake(6, kChipGap / 2, 8, kChipGap / 2);
    _fits = YES;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = self.largeContentTitle = SGL(@"player.chorus.next", @"Next chorus");
    self.showsLargeContentViewer = YES;
    [self addInteraction:[UILargeContentViewerInteraction new]];
    [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(show) name:SGRChorusDidChangeNotification object:nil];
    [super setHidden:!SGRChorusAhead()];
    return self;
}

- (void)tapped { SGRChorusJump(); }
- (BOOL)accessibilityActivate {
    [self sendActionsForControlEvents:UIControlEventTouchUpInside];
    return YES;
}

- (void)setFits:(BOOL)fits {
    _fits = fits;
    [super setHidden:_suppressed || !_fits || !SGRChorusAhead()];
}

- (void)setHidden:(BOOL)hidden {
    _suppressed = hidden;
    self.fits = _fits;
}

- (void)show {
    self.fits = _fits;
    [self.superview setNeedsLayout];
}

- (void)placeAt:(CGPoint)middle like:(UILabel *)time {
    UIFont *font = time.font;
    if (!_chevrons.image || ![_word.font isEqual:font]) {
        _word.font = font;
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithFont:font scale:UIImageSymbolScaleSmall];
        _chevrons.image = [UIImage systemImageNamed:@"chevron.forward.2" withConfiguration:config];
    }
    BOOL contrast = UIAccessibilityDarkerSystemColorsEnabled();
    UIColor *ink = (!_plain && contrast) ? UIColor.whiteColor : time.textColor;
    _word.textColor = _chevrons.tintColor = ink;
    self.backgroundColor = _plain ? nil : (contrast ? [UIColor colorWithWhite:1 alpha:0.28] : [time.textColor colorWithAlphaComponent:0.14]);
    self.layer.borderColor = _plain ? NULL : [ink colorWithAlphaComponent:contrast ? 0.32 : 0.18].CGColor;
    CGFloat scale = self.traitCollection.displayScale > 0 ? self.traitCollection.displayScale : 2.0;
    self.layer.borderWidth = _plain ? 0 : (1.0 / scale);
    CGSize text = _word.intrinsicContentSize;
    CGFloat width = ceil(text.width) + kGlyphGap + ceil(_chevrons.image.size.width);
    self.bounds = CGRectMake(0, 0, width + (_plain ? 0 : 2 * kChipInsetX), ceil(text.height) + (_plain ? 0 : 2 * kChipInsetY));
    self.layer.cornerRadius = _plain ? 0 : self.bounds.size.height / 2;
    self.center = middle;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    self.layer.cornerRadius = _plain ? 0 : size.height / 2;
    CGFloat inset = _plain ? 0 : kChipInsetX;
    CGFloat glyph = ceil(_chevrons.image.size.width);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _word.frame = CGRectMake(rtl ? inset + glyph + kGlyphGap : inset, 0, size.width - 2 * inset - glyph - kGlyphGap, size.height);
    _chevrons.frame = CGRectMake(rtl ? inset : size.width - inset - glyph, 0, glyph, size.height);
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGRect touched = UIEdgeInsetsInsetRect(self.bounds, UIEdgeInsetsMake(-_reach.top, -_reach.left, -_reach.bottom, -_reach.right));
    if (_plain && touched.size.width < kMinTouchWidth) touched = CGRectInset(touched, (touched.size.width - kMinTouchWidth) / 2, 0);
    return CGRectContainsPoint(touched, point);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    _word.alpha = _chevrons.alpha = highlighted ? 0.5 : 1;
}
@end

UIControl *SGRChipAt(UIView *unit, CGPoint point) {
    for (UIControl *chip in (NSHashTable<UIControl *> *)objc_getAssociatedObject(unit, &kChipsKey)) {
        if (!chip.hidden && chip.alpha > 0.01 && chip.userInteractionEnabled &&
            [chip pointInside:[unit convertPoint:point toView:chip] withEvent:nil]) return chip;
    }
    return nil;
}

static BOOL inControl(UIView *view, UIView *stack) {
    for (; view && view != stack; view = view.superview) if ([view isKindOfClass:UIControl.class]) return YES;
    return NO;
}

// The empty top of the unit that lies over this one leaves the chips their touches; a control there keeps its own,
// but for SGRChipOverControls under the quality chip. Asked of the units in the stack at each touch: Spotify keeps
// a set of units for each kind of playback (music, a video, a podcast) and swaps them in one stack, bottomStackView.
void SGRChipTakesTouches(UIView *unit, UIControl *chip) {
    if (!unit || !chip) return;
    NSHashTable<UIControl *> *chips = objc_getAssociatedObject(unit, &kChipsKey);
    if (!chips) {
        chips = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(unit, &kChipsKey, chips, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [chips addObject:chip];
    UIView *stack = unit.superview;
    if (!stack || objc_getAssociatedObject(stack, &kHandsKey)) return;
    objc_setAssociatedObject(stack, &kHandsKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakStack = stack;
    BOOL hands = SGRFilterHitTest(stack, ^UIView *(UIView *hit, CGPoint point) {
        UIView *over = weakStack;
        if (!hit) return hit;
        for (UIView *under in over.subviews) {
            UIControl *found = under.hidden || under.alpha < 0.01 ? nil : SGRChipAt(under, [over convertPoint:point toView:under]);
            if (!found) continue;
            CGPoint at = [over convertPoint:point toView:found];
            if (inControl(hit, over)) {
                CGRect face = found.bounds;
                if ([found isKindOfClass:SGRChorusButton.class] || at.y < CGRectGetMinY(face) || at.y > CGRectGetMaxY(face) + SGRChipOverControls) return hit;
            }
            return [found hitTest:at withEvent:nil] ?: hit;
        }
        return hit;
    });
    if (!hands) SGLog(@"redesign player: %@ cannot hand the chips their touches", NSStringFromClass(object_getClass(stack)));
}

BOOL SGRChorusTakes(UIView *unit, CGPoint point) {
    SGRChorusButton *button = objc_getAssociatedObject(unit, &kButtonKey);
    return button && !button.hidden && !unit.hidden && unit.alpha > 0.01 &&
        [button pointInside:[unit convertPoint:point toView:button] withEvent:nil];
}

static CGFloat chorusRoom(UIView *unit, UILabel *taken, UILabel *remaining, CGFloat *middleOut) {
    CGRect a = [unit convertRect:taken.bounds fromView:taken], b = [unit convertRect:remaining.bounds fromView:remaining];
    CGRect left = CGRectGetMidX(a) < CGRectGetMidX(b) ? a : b, right = CGRectGetMidX(a) < CGRectGetMidX(b) ? b : a;
    CGFloat middle = (CGRectGetMinX(left) + CGRectGetMaxX(right)) / 2;
    if (middleOut) *middleOut = middle;
    return 2 * MIN(middle - CGRectGetMaxX(left), CGRectGetMinX(right) - middle) - 2 * kChipGap;
}

BOOL SGRChorusFitsBeside(UIView *unit, CGFloat beside, CGFloat room) {
    if (!SGRChorusAhead()) return YES;
    SGRChorusButton *button = objc_getAssociatedObject(unit, &kButtonKey);
    CGFloat width = button.bounds.size.width;
    if (width <= 0) return YES;
    return width + (beside > 0 ? beside + kChipGap : 0) <= room;
}

void SGRChorusPlaceBetween(UIView *unit, UILabel *taken, UILabel *remaining, UIView *badge, CGFloat drop) {
    SGRChorusButton *button = objc_getAssociatedObject(unit, &kButtonKey);
    if (!SGRChorusAhead() || !taken || !remaining || taken.superview.alpha <= 0.01 || remaining.superview.alpha <= 0.01 ||
        !SGShownUnder(taken, unit) || !SGShownUnder(remaining, unit)) {
        button.fits = NO;
        return;
    }
    if (!button) {
        button = [SGRChorusButton new];
        [unit addSubview:button];
        objc_setAssociatedObject(unit, &kButtonKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRChipTakesTouches(unit, button);
    CGRect a = [unit convertRect:taken.bounds fromView:taken];
    CGFloat middle = 0;
    CGFloat room = chorusRoom(unit, taken, remaining, &middle);
    CGFloat y = badge ? badge.center.y : CGRectGetMidY(a) - taken.superview.transform.ty + drop;
    [button placeAt:CGPointMake(middle, y) like:taken];
    CGFloat beside = badge ? badge.bounds.size.width + kChipGap : 0;
    CGFloat width = button.bounds.size.width;
    button.fits = width + beside <= room;
    button.reach = UIEdgeInsetsMake(6, badge ? kChipGap / 2 : 12, 8, 12);
    if (!badge || !button.fits) return;
    CGFloat side = unit.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft ? -1 : 1;
    button.center = CGPointMake(middle + side * beside / 2, y);
    badge.center = CGPointMake(middle - side * (width + kChipGap) / 2, y);
}
