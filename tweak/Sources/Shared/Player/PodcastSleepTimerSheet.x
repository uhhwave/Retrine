#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PodcastChapters.h"
#import "Shared/Player/SleepTimer.h"

static char kRowKey;

static SPTPlayerState *activeState(void) {
    SPTPlayerState *state = SGPlayerState();
    return SGURIString(state.track.URI).length ? state : [(id<SPTPlayer>)(SGPlayer() ?: SGKaraokePlayer()) state];
}

static SGPodcastChapter *currentChapter(SPTPlayerState *state) {
    double position = state.isPaused ? state.positionAsOfTimestamp : state.position;
    return SGPodcastChapterAt(state, isfinite(position) && position >= 0 ? (NSInteger)(position * 1000) : SGKaraokePositionMs());
}

@interface SGChapterTimerRow : UIButton <SGPlayerStateObserver>
@property (nonatomic, weak) UIViewController *host;
@property (nonatomic, copy) NSString *episode;
@property (nonatomic, weak) NSLayoutConstraint *height;
@property (nonatomic) CGFloat addedHeight, lastHeight, inset, extra;
@property (nonatomic) BOOL updating;
- (void)refresh;
@end

@implementation SGChapterTimerRow
- (void)playerStateDidChange:(SPTPlayerState *)state { [self refresh]; }
- (void)loaded:(NSNotification *)note {
    if ([note.object isEqual:_episode]) [self refresh];
}
- (void)tapped {
    SPTPlayerState *state = activeState();
    BOOL active = SGSleepTimerCurrentMode() == SGSleepTimerEndOfChapter;
    if (![_episode isEqual:SGURIString(state.track.URI)] || (!active && !currentChapter(state))) return;
    id player = SGPlayer() ?: SGKaraokePlayer();
    if ((state.sleepTimer.type || [(id<SPTPlayer>)player state].sleepTimer.type) &&
        [player respondsToSelector:@selector(setSleepTimer:durationSeconds:options:loggingParams:)]) {
        SGSleepTimerNoteNativeCleared();
        [(id<SGPlayerSleepTimerControl>)player setSleepTimer:0 durationSeconds:nil options:nil loggingParams:nil];
    }
    SGSetSleepTimer(active ? SGSleepTimerOff : SGSleepTimerEndOfChapter, 0);
    [_host dismissViewControllerAnimated:YES completion:nil];
}

- (void)resize:(UIScrollView *)scroll extra:(CGFloat)extra {
    NSLayoutConstraint *height = nil;
    for (UIView *parent = scroll; parent && !height; parent = parent.superview) {
        for (NSLayoutConstraint *c in parent.constraints) {
            if (c.active && c.firstItem == scroll && c.firstAttribute == NSLayoutAttributeHeight &&
                !c.secondItem && c.relation == NSLayoutRelationEqual) { height = c; break; }
        }
    }
    if (_height && _height != height && _height.constant == _lastHeight) _height.constant -= _addedHeight;
    if (height) {
        BOOL unchanged = _height == height && height.constant == _lastHeight;
        CGFloat base = height.constant - (unchanged ? _addedHeight : 0);
        _addedHeight = extra;
        _lastHeight = base + extra;
        if (height.constant != _lastHeight) height.constant = _lastHeight;
    }
    _height = height;
    if (_inset != extra) {
        UIEdgeInsets inset = scroll.contentInset;
        inset.bottom += extra - _inset;
        scroll.contentInset = inset;
        UIEdgeInsets indicator = scroll.verticalScrollIndicatorInsets;
        indicator.bottom += extra - _inset;
        scroll.verticalScrollIndicatorInsets = indicator;
        _inset = extra;
    }
    CGFloat preferred = height ? 0 : extra;
    if (_extra != preferred) {
        _extra = preferred;
        [_host.parentViewController preferredContentSizeDidChangeForChildContentContainer:_host];
    }
}

- (void)refresh {
    if (_updating || !_host.viewIfLoaded) return;
    SPTPlayerState *state = activeState();
    _episode = [SGURIString(state.track.URI) copy];
    BOOL episode = [_episode hasPrefix:@"spotify:episode:"];
    if (episode) SGPodcastChaptersPrefetch(_episode);
    BOOL active = SGSleepTimerCurrentMode() == SGSleepTimerEndOfChapter;
    BOOL visible = episode && (currentChapter(state) || (active && !SGPodcastChaptersFailedForURI(_episode)));
    UIScrollView *scroll = (id)SGFirstView(_host.viewIfLoaded, ^BOOL(UIView *view) {
        return [view isKindOfClass:UICollectionView.class] || [view isKindOfClass:UITableView.class];
    });
    if (!scroll) return;
    _updating = YES;
    if (self.superview && self.superview != scroll) {
        [self resize:(UIScrollView *)self.superview extra:0];
        [self removeFromSuperview];
    }
    CGRect last = CGRectZero;
    CGFloat gap = 0;
    UIView *cell = nil;
    if (visible && [scroll isKindOfClass:UICollectionView.class]) {
        UICollectionView *cv = (id)scroll;
        for (NSInteger section = cv.numberOfSections - 1; section >= 0; section--) {
            NSInteger n = [cv numberOfItemsInSection:section];
            if (!n) continue;
            NSIndexPath *path = [NSIndexPath indexPathForItem:n - 1 inSection:section];
            last = [cv.collectionViewLayout layoutAttributesForItemAtIndexPath:path].frame;
            cell = [cv cellForItemAtIndexPath:path] ?: cv.visibleCells.firstObject;
            if (n > 1) {
                CGRect previous = [cv.collectionViewLayout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:n - 2 inSection:section]].frame;
                if (!CGRectIsEmpty(previous)) gap = MAX(0, last.origin.y - CGRectGetMaxY(previous));
            }
            break;
        }
    } else if (visible) {
        cell = [(UITableView *)scroll visibleCells].lastObject;
        last = CGRectMake(0, scroll.contentSize.height - cell.bounds.size.height, scroll.bounds.size.width, cell.bounds.size.height);
    }
    self.hidden = CGRectIsEmpty(last);
    if (!self.hidden) {
        if (self.superview != scroll) [scroll addSubview:self];
        self.frame = CGRectMake(last.origin.x, CGRectGetMaxY(last) + gap, last.size.width, last.size.height);
        UILabel *label = (id)SGFirstView(cell, ^BOOL(UIView *view) { return [view isKindOfClass:UILabel.class] && !view.hidden; });
        UIFont *font = label.font ?: [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:self.traitCollection];
        CGRect text = [label convertRect:label.bounds toView:cell];
        CGFloat margin = !label ? 16 : cell.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft
            ? cell.bounds.size.width - CGRectGetMaxX(text) : CGRectGetMinX(text);
        UIButtonConfiguration *configuration = self.configuration;
        NSAttributedString *title = [[NSAttributedString alloc] initWithString:SGL(@"player.sleep_timer.chapter", @"End of Chapter")
                                                                    attributes:@{NSFontAttributeName: font}];
        UIColor *color = active ? SGGreen() : label.textColor ?: UIColor.labelColor;
        if (configuration.contentInsets.leading != margin || ![configuration.attributedTitle isEqualToAttributedString:title] ||
            ![configuration.baseForegroundColor isEqual:color] || (configuration.image != nil) != active) {
            configuration.contentInsets = NSDirectionalEdgeInsetsMake(0, margin, 0, margin);
            configuration.attributedTitle = title;
            configuration.baseForegroundColor = color;
            configuration.image = active ? [UIImage systemImageNamed:@"checkmark"] : nil;
            self.configuration = configuration;
        }
        self.accessibilityTraits = UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0);
    }
    [self resize:scroll extra:self.hidden ? 0 : last.size.height + gap];
    _updating = NO;
}
@end

%hook _TtC30PlaybackControl_SleepTimerImpl21OptionsViewController
- (CGSize)preferredContentSize {
    CGSize size = %orig;
    SGChapterTimerRow *row = objc_getAssociatedObject(self, &kRowKey);
    if (size.height > 0) size.height += row.extra;
    return size;
}
- (void)viewDidLoad {
    %orig;
    SGChapterTimerRow *row = [[SGChapterTimerRow alloc] initWithFrame:CGRectZero];
    row.host = (UIViewController *)self;
    row.configuration = UIButtonConfiguration.plainButtonConfiguration;
    row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    row.titleLabel.adjustsFontForContentSizeCategory = YES;
    [row addTarget:row action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    objc_setAssociatedObject(self, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [NSNotificationCenter.defaultCenter addObserver:row selector:@selector(loaded:) name:SGPodcastChaptersDidLoadNotification object:nil];
    SGAddPlayerStateObserver(row);
    [row refresh];
}
- (void)viewDidLayoutSubviews {
    %orig;
    [(SGChapterTimerRow *)objc_getAssociatedObject(self, &kRowKey) refresh];
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"_TtC30PlaybackControl_SleepTimerImpl21OptionsViewController"]);
}
