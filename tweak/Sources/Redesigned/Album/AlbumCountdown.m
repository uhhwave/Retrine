#import "AlbumCountdown.h"
#import "Album.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRHeaderClip.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Player/Player.h"

static char kCountdown, kGlass, kScroll;
enum { minute = 60, hour = 60 * minute, day = 24 * hour };

// Never let a bare year, a track duration or a partial date acquire missing
// components from the formatter. Spotify also uses dotted day/month/year.
static NSDate *labelDate(NSString *text) {
    if ([text containsString:@"T"]) return SGRAlbumReleaseDate(text);
    NSDateFormatter *reader = [NSDateFormatter new];
    reader.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    for (NSString *format in @[@"yyyy-MM-dd", @"d. M. yyyy", @"yyyy. M. d.",
                               [NSDateFormatter dateFormatFromTemplate:@"yMd" options:0 locale:NSLocale.currentLocale],
                               [NSDateFormatter dateFormatFromTemplate:@"yMMMd" options:0 locale:NSLocale.currentLocale],
                               [NSDateFormatter dateFormatFromTemplate:@"yMMMMd" options:0 locale:NSLocale.currentLocale]]) {
        reader.dateFormat = format;
        NSDate *day = [reader dateFromString:text];
        if (day && [[reader stringFromDate:day] isEqual:text]) return day;
    }
    return nil;
}

static NSDate *headerDate(NSArray<NSString *> *metadata) {
    static NSString *lastText;
    static NSDate *lastDate;
    for (NSString *part in metadata.reverseObjectEnumerator) {
        if (part.length < 8 || [part rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location == NSNotFound) continue;
        if (![lastText isEqual:part]) {
            lastText = [part copy];
            lastDate = labelDate(part);
        }
        if (lastDate) return lastDate;
    }
    return nil;
}

@interface SGRAlbumCountdown : UIView
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, strong) NSDate *releaseDate;
@property (nonatomic, weak) UIView *prereleaseHeader;
@property (nonatomic, copy) NSString *releaseLabel;
- (void)fitNativeRow;
- (void)refresh;
@end

@implementation SGRAlbumCountdown {
    UILabel *_label;
    SGRHeaderPage *_page;
    NSHashTable *_scrolls;
    NSTimer *_timer;
    NSMapTable<UIView *, NSNumber *> *_nativeOpacity;
    BOOL _inactive, _sceneInactive, _released;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    _label = [UILabel new];
    _label.textColor = UIColor.whiteColor;
    _label.textAlignment = NSTextAlignmentCenter;
    _label.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightSemibold];
    _label.adjustsFontSizeToFitWidth = YES;
    _label.accessibilityTraits |= UIAccessibilityTraitUpdatesFrequently;
    [self addSubview:_label];
    _scrolls = NSHashTable.weakObjectsHashTable;
    __weak typeof(self) weakSelf = self;
    _page = [[SGRHeaderPage alloc] initWithRefresh:^{ [weakSelf refresh]; }];
    for (NSNotificationName event in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
        UIApplicationDidBecomeActiveNotification, UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification,
        UISceneDidActivateNotification, SGRPlayerVisibilityDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(activity:) name:event object:nil];
    }
    return self;
}

- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric, 40); }

- (void)fitNativeRow {
    UIView *row = self.superview;
    if (!_nativeOpacity) _nativeOpacity = NSMapTable.weakToStrongObjectsMapTable;
    for (UIView *child in row.subviews) {
        if (child == self) continue;
        if (![_nativeOpacity objectForKey:child]) [_nativeOpacity setObject:@(child.layer.opacity) forKey:child];
        if (child.layer.opacity) child.layer.opacity = 0;
    }
    CGFloat height = MIN(self.intrinsicContentSize.height, row.bounds.size.height);
    CGRect frame = CGRectMake(CGRectGetMinX(row.bounds), CGRectGetMidY(row.bounds) - height / 2, row.bounds.size.width, height);
    if (!CGRectEqualToRect(self.frame, frame)) self.frame = frame;
    [self refresh];
}

- (void)willMoveToSuperview:(UIView *)parent {
    if (parent != self.superview && _nativeOpacity) {
        for (UIView *child in _nativeOpacity) child.layer.opacity = [_nativeOpacity objectForKey:child].floatValue;
        _nativeOpacity = nil;
    }
    [super willMoveToSuperview:parent];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = MIN(344, self.bounds.size.width - 32);
    if (width > 0) {
        SGRGlassCapsuleInside(self, &kGlass, CGSizeMake(width, self.bounds.size.height), NO);
        _label.frame = CGRectInset(self.bounds, (self.bounds.size.width - width) / 2 + 12, 0);
    }
    [self refresh];
}

- (void)activity:(NSNotification *)note {
    if ([note.name isEqual:UIApplicationDidBecomeActiveNotification]) _inactive = NO;
    else if ([note.name isEqual:UIApplicationWillResignActiveNotification] ||
             [note.name isEqual:UIApplicationDidEnterBackgroundNotification]) _inactive = YES;
    else if (note.object && note.object == self.window.windowScene)
        _sceneInactive = ![note.name isEqual:UISceneDidActivateNotification];
    [self refresh];
}

- (void)hierarchyChanged {
    [_page bindHeader:self];
    SGRBindViewportScrolls(self, _scrolls, self, &kScroll);
    [self refresh];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    __weak typeof(self) weakSelf = self;
    SGRObserveVisibility(self, self.window ? ^{ [weakSelf hierarchyChanged]; } : nil);
    if (!self.window) _sceneInactive = NO;
    [self hierarchyChanged];
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kScroll) [self refresh];
    else [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}

- (void)stop {
    [_timer invalidate];
    _timer = nil;
}

- (void)dealloc {
    [_timer invalidate];
    for (UIScrollView *scroll in _scrolls) [scroll removeObserver:self forKeyPath:@"contentOffset" context:&kScroll];
}

- (void)tick {
    long remaining = (long)ceil(_releaseDate.timeIntervalSinceNow);
    if (remaining <= 0) {
        [self stop];
        _released = YES;
        _label.text = SGL(@"album.countdown.released", @"Released");
        return;
    }
    _label.text = [NSString stringWithFormat:SGL(@"album.countdown.time", @"%ldd · %02ldh · %02ldm · %02lds"),
        remaining / day, remaining % day / hour, remaining % hour / minute, remaining % minute];
    if (_timer) return;
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { [weakSelf tick]; }];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)refresh {
    if (_released) return;
    UIWindow *window = self.window;
    UIWindowScene *scene = window.windowScene;
    UIView *header = self.prereleaseHeader;
    if (!window || _inactive || _sceneInactive || UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        (scene && scene.activationState != UISceneActivationStateForegroundActive) ||
        (header && !CGRectIntersectsRect(header.bounds, [self convertRect:self.bounds toView:header])) ||
        ![_page visibleInViewport:SGRViewInViewport(self, SGRSettledPlayerRect(window))]) {
        [self stop];
    } else if (!_timer) {
        [self tick];
    }
}
@end

// The localized accessibility sentence is an identity, not a date format.
// The native stack supplies days, hours, minutes and seconds in arranged order.
static NSDate *prereleaseDeadline(UIView *row) {
    UIView *first = SGFirstView(row, ^BOOL(UIView *v) {
        return SGClassNamed(v.class, @"CountdownUnitView");
    });
    UIStackView *stack = (UIStackView *)first.superview;
    if (![stack isKindOfClass:UIStackView.class]) return nil;
    NSNumberFormatter *reader = [NSNumberFormatter new];
    reader.numberStyle = NSNumberFormatterDecimalStyle;
    const long factors[] = {day, hour, minute, 1};
    NSUInteger count = 0;
    NSTimeInterval seconds = 0;
    for (UIView *unit in stack.arrangedSubviews) {
        if (!SGClassNamed(unit.class, @"CountdownUnitView")) continue;
        NSString *text = SGRFirstLabelText(unit);
        if (count >= 4 || !text.length || [text rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound) return nil;
        NSNumber *value = [reader numberFromString:text];
        if (!value || (count && value.doubleValue >= factors[count - 1] / factors[count])) return nil;
        seconds += value.doubleValue * factors[count++];
    }
    return count == 4 && seconds > 0 && seconds < (double)LONG_MAX ? [NSDate dateWithTimeIntervalSinceNow:seconds] : nil;
}

void SGRAlbumPrereleaseUpdate(UIView *header, UIView *row) {
    SGRAlbumCountdown *badge = objc_getAssociatedObject(header, &kCountdown);
    if (!SGEnabled(SGRKeyAlbumCountdown)) row = nil;
    NSString *label = row.accessibilityLabel;
    if (badge && (!row || badge.superview != row || (label.length && badge.releaseLabel.length && ![label isEqual:badge.releaseLabel]))) {
        [badge removeFromSuperview];
        objc_setAssociatedObject(header, &kCountdown, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        badge = nil;
    }
    if (!row) return;
    if (!badge) {
        NSDate *deadline = prereleaseDeadline(row);
        if (!deadline) return;
        badge = [SGRAlbumCountdown new];
        badge.prereleaseHeader = header;
        badge.releaseDate = deadline;
        objc_setAssociatedObject(header, &kCountdown, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [row addSubview:badge];
    }
    if (!badge.releaseLabel.length) badge.releaseLabel = label;
    [badge fitNativeRow];
}

void SGRAlbumCountdownUpdate(UIView *page, UIView *headerItem, NSString *uri, NSArray<NSString *> *metadata, NSDate *release) {
    SGRAlbumCountdown *badge = objc_getAssociatedObject(page, &kCountdown);
    if (headerItem && ![uri hasPrefix:@"spotify:show:"]) release = release ?: headerDate(metadata);
    else release = nil;
    BOOL same = [badge.releaseDate isEqual:release] && (badge.uri == uri || [badge.uri isEqual:uri]);
    if (!release || (!same && release.timeIntervalSinceNow <= 0) || !SGEnabled(SGRKeyAlbumCountdown)) {
        if (badge) {
            [badge removeFromSuperview];
            objc_setAssociatedObject(page, &kCountdown, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!same) {
        [badge removeFromSuperview];
        badge = [SGRAlbumCountdown new];
        badge.uri = uri;
        badge.releaseDate = release;
        objc_setAssociatedObject(page, &kCountdown, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIStackView *stack = (UIStackView *)headerItem.superview;
    NSUInteger slot = [stack.arrangedSubviews indexOfObjectIdenticalTo:headerItem] + 1;
    if ([stack.arrangedSubviews indexOfObjectIdenticalTo:badge] != slot) {
        [badge removeFromSuperview];
        [stack insertArrangedSubview:badge atIndex:slot];
    }
}
