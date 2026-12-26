#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Player/PlayerState.h"
#import "Album.h"

@interface SGROffsetFollower : NSObject
@property (nonatomic, weak) UIScrollView *scroll;
@property (nonatomic, copy) void (^follow)(UIScrollView *scroll);
@end

@implementation SGROffsetFollower
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    UIScrollView *scroll = self.scroll;
    if (scroll) self.follow(scroll);
}
@end

void SGRFollowOffset(UIScrollView *scroll, const void *key, void (^follow)(UIScrollView *scroll)) {
    if (objc_getAssociatedObject(scroll, key)) return;
    SGROffsetFollower *follower = [SGROffsetFollower new];
    follower.scroll = scroll;
    follower.follow = follow;
    [scroll addObserver:follower forKeyPath:@"contentOffset" options:0 context:NULL];
    objc_setAssociatedObject(scroll, key, follower, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#pragma mark - the tabs

static void *kLineContext = &kLineContext;

@interface SGRShowTabs : UISegmentedControl
@end

@implementation SGRShowTabs {
    NSArray<UIView *> *_tabs, *_lines;
    NSArray<NSString *> *_names;
}

static UIView *lineOf(UIView *tab) {
    return SGFirstView(tab, ^BOOL(UIView *v) { return v.bounds.size.height == 2 && !v.subviews.count; });
}

static UIView *buttonOf(UIView *tab) {
    return SGFirstView(tab, ^BOOL(UIView *v) { return [v isKindOfClass:UIButton.class] && v.accessibilityLabel.length; });
}

- (void)take:(NSArray<UIView *> *)tabs {
    NSMutableArray<UIView *> *lines = [NSMutableArray array];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (UIView *tab in tabs) {
        [lines addObject:lineOf(tab)];
        [names addObject:buttonOf(tab).accessibilityLabel];
    }
    if (![lines isEqualToArray:_lines] || ![names isEqualToArray:_names]) {
        [self stopWatching];
        [self removeAllSegments];
        for (NSUInteger i = 0; i < names.count; i++) [self insertSegmentWithTitle:names[i] atIndex:i animated:NO];
        _tabs = [tabs copy];
        _lines = lines;
        _names = names;
        for (UIView *line in lines) [line addObserver:self forKeyPath:@"alpha" options:0 context:kLineContext];
    }
    [self follow];
}

- (void)follow {
    NSUInteger front = [_lines indexOfObjectPassingTest:^BOOL(UIView *line, NSUInteger i, BOOL *stop) { return line.alpha > 0.5; }];
    if (front != NSNotFound && self.selectedSegmentIndex != (NSInteger)front) self.selectedSegmentIndex = front;
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == kLineContext) [self follow];
    else [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}

- (void)stopWatching {
    for (UIView *line in _lines) [line removeObserver:self forKeyPath:@"alpha" context:kLineContext];
    _lines = nil;
}

- (void)dealloc { [self stopWatching]; }

- (void)picked {
    NSInteger index = self.selectedSegmentIndex;
    if (index >= 0 && index < (NSInteger)_tabs.count) SGRActivate(buttonOf(_tabs[index]));
}
@end

static char kHeadingKey, kTabsKey, kOverlayKey;
static const CGFloat kTabsHeight = 32, kTabsBelow = 2;

static void layTabs(UIView *heading) {
    NSMutableArray<UIView *> *tabs = [NSMutableArray array];
    SGForEachView(heading, ^(UIView *v) {
        if (SGClassEndsWith(v.class, @"TabButton") && !v.hidden && lineOf(v) && buttonOf(v)) [tabs addObject:v];
    });
    SGRShowTabs *control = objc_getAssociatedObject(heading, &kTabsKey);
    if (tabs.count < 2) {
        control.hidden = YES;
        return;
    }
    if (!control) {
        control = [[SGRShowTabs alloc] initWithFrame:CGRectZero];
        control.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        control.apportionsSegmentWidthsByContent = YES;
        [control addTarget:control action:@selector(picked) forControlEvents:UIControlEventValueChanged];
        objc_setAssociatedObject(heading, &kTabsKey, control, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [heading addSubview:control];
    }
    control.hidden = NO;
    [control take:tabs];
    for (UIView *sub in heading.subviews) {
        if (sub != control) SGRBlankView(sub);
    }
    CGSize size = heading.bounds.size;
    UIEdgeInsets safe = SGRSideways(heading) ? heading.safeAreaInsets : UIEdgeInsetsZero;
    CGRect frame = CGRectMake(safe.left + SGRSideMargin, size.height - kTabsHeight - kTabsBelow,
                              size.width - safe.left - safe.right - 2 * SGRSideMargin, kTabsHeight);
    if (!CGRectEqualToRect(control.frame, frame)) control.frame = frame;
}

#pragma mark - the trailer

static char kTrailerKey, kTrailerScrollKey, kTrailerCardKey;
static const CGFloat kTrailerFade = 48;

static BOOL trailerSurface(CGColorRef color) {
    if (!color || CGColorGetAlpha(color) < 0.95) return NO;
    const CGFloat *c = CGColorGetComponents(color);
    size_t n = CGColorGetNumberOfComponents(color);
    if (n == 2) return c[0] <= 0.20;
    return n >= 3 && c[0] <= 0.20 && fabs(c[0] - c[1]) < 0.02 && fabs(c[1] - c[2]) < 0.02;
}

static void dressTrailer(UIView *tabs, UIScrollView *scroll) {
    UIView *section = nil;
    for (UIView *part in tabs.superview.subviews) {
        if (part != tabs && (section = SGRFindByIdentifier(part, @"creative-work-trailer-section", &kTrailerKey))) break;
    }
    if (!section) return;
    SGForEachView(section, ^(UIView *v) {
        if (v.bounds.size.width > section.bounds.size.width / 2 && trailerSurface(v.layer.backgroundColor)) v.backgroundColor = SGRSolidGlassFill();
    });
    // The scroll view is followed once, and the card can be another by then.
    NSHashTable<UIView *> *current = objc_getAssociatedObject(scroll, &kTrailerCardKey);
    if (!current) {
        current = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(scroll, &kTrailerCardKey, current, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![current containsObject:section]) {
        [current removeAllObjects];
        [current addObject:section];
    }
    void (^fade)(UIScrollView *) = ^(UIScrollView *view) {
        UIView *card = current.anyObject;
        if (!card.window) return;
        CGFloat top = [view convertRect:card.bounds fromView:card].origin.y - view.contentOffset.y;
        CGFloat alpha = MAX(0, MIN(1, (top - view.safeAreaInsets.top) / kTrailerFade));
        if (card.alpha != alpha) card.alpha = alpha;
    };
    SGRFollowOffset(scroll, &kTrailerScrollKey, fade);
    fade(scroll);
}

void SGRShowDressPage(UIView *page) {
    UIView *heading = SGRFindByIdentifier(page, @"Components.UI.TabsSectionHeading", &kHeadingKey);
    UIView *container = heading.superview;
    while (container && ![container isKindOfClass:UIScrollView.class]) container = container.superview;
    if (!container) return;
    dressTrailer(heading.superview, (UIScrollView *)container);
    // Both the overlay and its mirrored container blur the show's pinned tab labels.
    if (@available(iOS 26.0, *)) {
        UIScrollEdgeEffect *edge = ((UIScrollView *)container).topEdgeEffect;
        if (!edge.hidden) edge.hidden = YES;
        UIView *overlay = SGRFindByIdentifier(page, @"PCFFTabLayoutViewController.overlayScrollView", &kOverlayKey);
        if ([overlay isKindOfClass:UIScrollView.class]) {
            edge = ((UIScrollView *)overlay).topEdgeEffect;
            if (!edge.hidden) edge.hidden = YES;
        }
    }
    SGRObserveLayout(heading, ^(UIView *view) { layTabs(view); });
    layTabs(heading);
}

#pragma mark - an episode's play button

@interface SGREpisodePlay : UIButton <SGPlayerStateObserver>
@property (nonatomic, weak) UIView *source;
@property (nonatomic, copy) NSString *episode;
@property (nonatomic, copy) NSString *length;
@end

static BOOL isPlaying(NSString *episode, SPTPlayerState *state) {
    return episode && !state.isPaused && [SGURIString(state.track.URI) isEqualToString:[@"spotify:episode:" stringByAppendingString:episode]];
}

@implementation SGREpisodePlay {
    BOOL _playing, _drawn;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    UIButtonConfiguration *look = [UIButtonConfiguration plainButtonConfiguration];
    look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    look.baseForegroundColor = SGRPrimary();
    look.background.backgroundColor = SGRSolidGlassFill();
    look.background.backgroundInsets = NSDirectionalEdgeInsetsMake(9, 0, 9, 0);
    look.contentInsets = NSDirectionalEdgeInsetsMake(0, 12, 0, 12);
    look.imagePadding = 5;
    look.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightBold];
    look.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *attributes) {
        NSMutableDictionary *own = [attributes mutableCopy];
        own[NSFontAttributeName] = SGMonospacedDigitsFont(SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryExtraExtraLarge));
        return own;
    };
    self.configuration = look;
    [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    SGAddPlayerStateObserver(self);
    return self;
}

- (void)tapped { SGRActivate(self.source); }

- (void)showEpisode:(NSString *)episode length:(NSString *)length {
    BOOL playing = isPlaying(episode, SGPlayerState());
    self.episode = episode;
    if (_drawn && playing == _playing && (length == _length || [length isEqualToString:_length])) return;
    _playing = playing;
    _drawn = YES;
    self.length = length;
    UIButtonConfiguration *look = self.configuration;
    look.image = [UIImage systemImageNamed:playing ? @"pause.fill" : @"play.fill"];
    look.title = length;
    self.configuration = look;
}

- (void)playerStateDidChange:(SPTPlayerState *)state { [self showEpisode:self.episode length:self.length]; }

- (NSString *)accessibilityLabel {
    NSString *word = self.source.accessibilityLabel ?: @"";
    return self.length ? [NSString stringWithFormat:@"%@, %@", word, self.length] : word;
}
@end

#pragma mark - an episode's row

@interface SGREpisodeRow : NSObject
@property (nonatomic, strong) NSHashTable<UIView *> *moved;
@property (nonatomic, strong) NSHashTable<UIView *> *disabled;
@property (nonatomic, weak) UIView *play;
@property (nonatomic, weak) UILabel *label;
@property (nonatomic, strong) NSAttributedString *full;
@property (nonatomic, copy) NSString *shown;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic, weak) NSLayoutConstraint *foot;
@property (nonatomic) CGFloat cut;
@end
@implementation SGREpisodeRow
@end

static char kDressKey, kPlayPillKey, kArtKey, kNameKey, kLabelKey, kMoreKey, kPlayKey, kDescriptionKey, kDividerKey, kRowKey;
static const CGFloat kLineGap = 2;
static NSString *const kBullet = @" • ";

static void move(SGREpisodeRow *dress, UIView *view, CGFloat x, CGFloat y) {
    if (!view) return;
    [dress.moved addObject:view];
    SGRAlbumMove(view, x, y);
}

static CGRect laid(UIView *view, UIView *row) {
    return CGRectOffset(SGFrameIn(view, row), -view.transform.tx, -view.transform.ty);
}

void SGRShowRestoreRow(UICollectionViewCell *cell) {
    SGREpisodeRow *dress = objc_getAssociatedObject(cell, &kDressKey);
    if (!dress) return;
    objc_setAssociatedObject(cell, &kDressKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *view in dress.moved) SGRAlbumMove(view, 0, 0);
    for (UIView *view in dress.disabled) view.userInteractionEnabled = YES;
    UILabel *label = dress.label;
    if ([label.text isEqualToString:dress.shown]) label.attributedText = dress.full;
    label.textColor = dress.color;
    dress.play.alpha = 1;
    [(UIView *)objc_getAssociatedObject(cell, &kPlayPillKey) removeFromSuperview];
    dress.foot.constant = 0;
}

static NSAttributedString *withoutLength(NSAttributedString *line, NSString **length) {
    NSRange bullet = [line.string rangeOfString:kBullet options:NSBackwardsSearch];
    if (bullet.location == NSNotFound) return line;
    *length = [line.string substringFromIndex:NSMaxRange(bullet)];
    return [line attributedSubstringFromRange:NSMakeRange(0, bullet.location)];
}

BOOL SGRShowDressRow(UICollectionViewCell *cell, UIView *row) {
    UILabel *label = (UILabel *)SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Metadata-internal", &kLabelKey);
    UIView *more = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton*", &kMoreKey);
    UIView *play = SGRFindByIdentifier(row, @"header-play-button", &kPlayKey);
    UIView *name = SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Title", &kNameKey).superview;
    if (![label isKindOfClass:UILabel.class] || !label.text.length || !more || !play || !name) return NO;
    UIView *line = label, *buttons = play, *strip;
    while (line && line != row && !SGClassEndsWith(line.class, @"ContentSizeCategoryDynamicLayout")) line = line.superview;
    while (buttons && ![more isDescendantOfView:buttons]) buttons = buttons.superview;
    strip = buttons.superview;
    if (!line || line == row || !strip || ![strip isDescendantOfView:row]) return NO;
    SGREpisodeRow *dress = objc_getAssociatedObject(cell, &kDressKey);
    if (!dress) {
        dress = [SGREpisodeRow new];
        dress.moved = [NSHashTable weakObjectsHashTable];
        dress.disabled = [NSHashTable weakObjectsHashTable];
        dress.color = label.textColor;
        objc_setAssociatedObject(cell, &kDressKey, dress, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    dress.play = play;
    dress.label = label;
    if (![label.text isEqualToString:dress.shown]) dress.full = label.attributedText;
    NSString *length = nil;
    NSAttributedString *shown = withoutLength(dress.full, &length);
    dress.shown = shown.string;
    if (![label.text isEqualToString:shown.string]) label.attributedText = shown;
    if (![label.textColor isEqual:SGRPageSecondary()]) label.textColor = SGRPageSecondary();

    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    UIView *art = SGRFindByIdentifier(row, @"Encore.ImageView", &kArtKey);
    CGRect artwork = art ? laid(art, row) : CGRectZero, title = laid(name, row), text = laid(line, row);
    CGFloat height = text.size.height + kLineGap + title.size.height;
    CGFloat wide = ceil(shown.size.width) + (rtl ? line.bounds.size.width - CGRectGetMaxX([line convertRect:label.bounds fromView:label])
                                                 : [line convertRect:label.bounds fromView:label].origin.x);
    BOOL beside = art && title.size.width >= wide
               && (rtl ? CGRectGetMaxX(title) <= artwork.origin.x + 1 : title.origin.x >= CGRectGetMaxX(artwork) - 1);
    UIView *about = SGRFindByIdentifier(row, @"EncoreConsumerMobile.View.Granular.Description", &kDescriptionKey);
    if (about.hidden) about = nil;
    CGFloat cut = 0, spill = MAX(0, ceil(height - artwork.size.height));
    if (beside) {
        CGFloat top = round(artwork.origin.y + (artwork.size.height + spill - height) / 2);
        move(dress, line, rtl ? CGRectGetMaxX(title) - CGRectGetMaxX(text) : title.origin.x - text.origin.x, top - text.origin.y);
        move(dress, name, 0, top + text.size.height + kLineGap - title.origin.y);
        move(dress, about, 0, spill);
        cut = CGRectGetMaxY(text) - spill - CGRectGetMaxY(about ? laid(about, row) : artwork);
    } else {
        move(dress, line, 0, 0);
        move(dress, name, 0, 0);
        move(dress, about, 0, 0);
    }
    dress.cut = MAX(0, round(cut));
    dress.play.alpha = 0;
    CGRect played = [buttons convertRect:play.bounds fromView:play];
    CGFloat last = rtl ? buttons.bounds.size.width : 0;
    for (UIView *sub in buttons.subviews) {
        if ([play isDescendantOfView:sub] || sub.bounds.size.width < 1) continue;
        last = rtl ? MIN(last, CGRectGetMinX(sub.frame)) : MAX(last, CGRectGetMaxX(sub.frame));
    }
    move(dress, buttons, rtl ? CGRectGetMinX(played) - last : CGRectGetMaxX(played) - last, 0);
    move(dress, strip, 0, -dress.cut);
    UIView *divider = SGFindRemembered(row, &kDividerKey, ^BOOL(UIView *v) { return SGClassEndsWith(v.class, @"ListRow7Divider"); });
    move(dress, divider, 0, -dress.cut);

    SGREpisodePlay *pill = objc_getAssociatedObject(cell, &kPlayPillKey);
    if (!pill) {
        pill = [[SGREpisodePlay alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(cell, &kPlayPillKey, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    pill.source = play;
    NSRange dash = [more.accessibilityIdentifier rangeOfString:@"-"];
    [pill showEpisode:dash.location == NSNotFound ? nil : [more.accessibilityIdentifier substringFromIndex:NSMaxRange(dash)] length:length];
    // The stack asks the empty spacer for touches before it asks the pill.
    for (UIView *sub in strip.subviews) {
        if ([sub isMemberOfClass:UIView.class] && sub.userInteractionEnabled) {
            [dress.disabled addObject:sub];
            sub.userInteractionEnabled = NO;
        }
    }
    CGSize room = strip.bounds.size;
    CGFloat width = ceil([pill sizeThatFits:CGSizeMake(CGFLOAT_MAX, room.height)].width);
    CGRect frame = CGRectMake(rtl ? room.width - width : 0, 0, width, room.height);
    if (!CGRectEqualToRect(pill.frame, frame)) pill.frame = frame;
    if (pill.superview != strip) [strip addSubview:pill];
    return YES;
}

static NSLayoutConstraint *footOf(UIView *content) {
    for (NSLayoutConstraint *pin in content.constraints) {
        if (pin.firstItem == content.subviews.firstObject && pin.firstAttribute == NSLayoutAttributeBottom && pin.secondItem == content) return pin;
    }
    return nil;
}

UICollectionViewLayoutAttributes *SGRShowFitRow(UICollectionViewCell *cell, UICollectionViewLayoutAttributes *result) {
    [cell.contentView layoutIfNeeded];
    // The row has its identifier only after Spotify has measured it.
    UIView *row = SGFindRemembered(cell.contentView, &kRowKey, ^BOOL(UIView *v) { return SGClassEndsWith(v.class, @"Encore7ListRow"); });
    CGFloat before = ((SGREpisodeRow *)objc_getAssociatedObject(cell, &kDressKey)).foot.constant;
    if (!row || !SGRShowDressRow(cell, row)) SGRShowRestoreRow(cell);
    SGREpisodeRow *dress = objc_getAssociatedObject(cell, &kDressKey);
    dress.foot = footOf(cell.contentView);
    CGFloat foot = dress.foot ? dress.cut : 0;
    if (dress && dress.foot.constant != foot) dress.foot.constant = foot;
    result.size = CGSizeMake(result.size.width, result.size.height + before - foot);
    return result;
}
