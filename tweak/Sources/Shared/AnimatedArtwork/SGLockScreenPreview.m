// The phone is laid out in shares of its screen's width, so it is the same picture at every size; the widget's and the
// presets' words follow the reader's text size up to the largest size before the accessibility ones.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "AnimatedArtwork.h"
#import "SGLockScreenPreview.h"
#import "Shared/Lyrics/Lyrics.h"

// The reference screen the lock screen's artwork is placed on (harness/lyrics-clip/main.m), height over width.
static const CGFloat kScreenAspect = 2556.0 / 1179.0;
static const CGFloat kPhoneWidthShare = 0.64, kPhoneMaxWidth = 236;   // of the page's column, in points
static const CGFloat kTop = 6, kStripGap = 14, kBottom = 14, kChipGap = 8, kChipPad = 4;
static const NSTimeInterval kFade = 0.35;
static const size_t kCoverPixels = 640;
static const NSUInteger kCachedScreens = 12;
// Shares of the screen's width.
static const CGFloat kBezel = 0.03, kScreenCorner = 0.135;
static const CGFloat kIslandWidth = 0.3, kIslandHeight = 0.088, kIslandTop = 0.028;
static const CGFloat kClockTop = 0.15, kDateSize = 0.048, kTimeSize = 0.24;
static const CGFloat kPlatterSide = 0.04, kPlatterFoot = 0.075, kPlatterCorner = 0.085, kPlatterPad = 0.045;
static const CGFloat kThumb = 0.15, kTitleSize = 0.046, kSubtitleSize = 0.042, kTimesSize = 0.03;
static const CGFloat kBarHeight = 0.011, kRowGap = 0.032, kControlsHeight = 0.1, kControlSize = 0.058, kPlaySize = 0.074;
// How far into the made-up song the bar is, and its length in seconds.
static const CGFloat kElapsedShare = 0.38;
static const NSInteger kSongSeconds = 222;
static NSString *const kSampleTranslation = @"La ciudad canta de noche";

static UIColor *white(CGFloat alpha) { return [UIColor colorWithWhite:1 alpha:alpha]; }

static UITraitCollection *cappedTraits(UITraitCollection *traits) {
    UIContentSizeCategory size = traits.preferredContentSizeCategory;
    if (UIContentSizeCategoryIsAccessibilityCategory(size)) size = UIContentSizeCategoryExtraExtraExtraLarge;
    return [UITraitCollection traitCollectionWithPreferredContentSizeCategory:size];
}

static CGFloat textScale(UITraitCollection *traits) {
    return [UIFontMetrics.defaultMetrics scaledValueForValue:1 compatibleWithTraitCollection:cappedTraits(traits)];
}

static UILabel *label(UIColor *color, NSTextAlignment alignment) {
    UILabel *label = [UILabel new];
    label.textColor = color;
    label.textAlignment = alignment;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    return label;
}

static void legible(UIView *view) {
    view.layer.shadowColor = UIColor.blackColor.CGColor;
    view.layer.shadowOpacity = 0.35;
    view.layer.shadowRadius = 4;
    view.layer.shadowOffset = CGSizeMake(0, 1);
}

static UIImage *symbol(NSString *name, CGFloat size, UIImageSymbolWeight weight) {
    return [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
}

static NSString *clockTime(NSInteger seconds) {
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(seconds / 60), (long)(seconds % 60)];
}

// The made-up song's cover, made once and shared with the render queue.
static CGImageRef sampleCover(void) {
    static CGImageRef cover;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cover = SGLockScreenSampleCoverCreate(kCoverPixels); });
    return cover;
}

#pragma mark - clock

@implementation SGLockClockView

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _dateLabel = label(white(0.9), NSTextAlignmentCenter);
    _timeLabel = label(white(0.95), NSTextAlignmentCenter);
    _timeLabel.adjustsFontSizeToFitWidth = YES;
    _timeLabel.minimumScaleFactor = 0.6;
    legible(_dateLabel);
    legible(_timeLabel);
    [self addSubview:_dateLabel];
    [self addSubview:_timeLabel];
    [self fitScreenWidth:320];
    return self;
}

- (void)showDate:(NSDate *)date {
    NSLocale *locale = NSLocale.currentLocale;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = locale;
    formatter.dateFormat = [NSDateFormatter dateFormatFromTemplate:@"EEEEdMMMM" options:0 locale:locale];
    _dateLabel.text = [formatter stringFromDate:date];
    NSString *format = [NSDateFormatter dateFormatFromTemplate:@"jmm" options:0 locale:locale];
    formatter.dateFormat = [[format stringByReplacingOccurrencesOfString:@"a" withString:@""]
                            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _timeLabel.text = [formatter stringFromDate:date];
}

- (void)fitScreenWidth:(CGFloat)width {
    _dateLabel.font = [UIFont systemFontOfSize:round(width * kDateSize * textScale(self.traitCollection)) weight:UIFontWeightSemibold];
    UIFontDescriptor *rounded = [[UIFont systemFontOfSize:width * kTimeSize weight:UIFontWeightBold].fontDescriptor
                                 fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    _timeLabel.font = [UIFont fontWithDescriptor:rounded size:round(width * kTimeSize)];
    [self setNeedsLayout];
}

- (CGSize)sizeThatFits:(CGSize)size {
    return CGSizeMake(size.width, ceil(_dateLabel.font.lineHeight) + ceil(_timeLabel.font.lineHeight));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, date = ceil(_dateLabel.font.lineHeight);
    _dateLabel.frame = CGRectMake(0, 0, width, date);
    _timeLabel.frame = CGRectMake(0, date, width, ceil(_timeLabel.font.lineHeight));
}

@end

#pragma mark - widget

@implementation SGLockPlatterView {
    UIVisualEffectView *_glass;
    UIView *_track, *_fill;
    UILabel *_elapsed, *_remaining;
    UIImageView *_previous, *_play, *_next;
    NSString *_leadingName, *_trailingName;   // the buttons' symbols, nil for none
    CGFloat _screenWidth, _textScale;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _glass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    _glass.contentView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.22];
    _glass.clipsToBounds = YES;
    _glass.layer.cornerCurve = kCACornerCurveContinuous;
    _glass.layer.borderWidth = 1 / UIScreen.mainScreen.scale;
    _glass.layer.borderColor = white(0.16).CGColor;
    [self addSubview:_glass];
    UIView *content = _glass.contentView;
    _thumbnail = [UIImageView new];
    _thumbnail.contentMode = UIViewContentModeScaleAspectFill;
    _thumbnail.clipsToBounds = YES;
    _thumbnail.layer.cornerCurve = kCACornerCurveContinuous;
    _titleLabel = label(UIColor.whiteColor, NSTextAlignmentNatural);
    _subtitleLabel = label(white(0.65), NSTextAlignmentNatural);
    _track = [UIView new];
    _track.backgroundColor = white(0.25);
    _fill = [UIView new];
    _fill.backgroundColor = white(0.85);
    [_track addSubview:_fill];
    _elapsed = label(white(0.55), NSTextAlignmentLeft);
    _remaining = label(white(0.55), NSTextAlignmentRight);
    _elapsed.text = clockTime((NSInteger)(kSongSeconds * kElapsedShare));
    _remaining.text = [@"-" stringByAppendingString:clockTime(kSongSeconds - (NSInteger)(kSongSeconds * kElapsedShare))];
    _previous = [UIImageView new];
    _play = [UIImageView new];
    _next = [UIImageView new];
    _leadingButton = [UIImageView new];
    _trailingButton = [UIImageView new];
    for (UIImageView *control in @[_previous, _play, _next, _leadingButton, _trailingButton]) {
        control.tintColor = UIColor.whiteColor;
        control.contentMode = UIViewContentModeCenter;
    }
    _leadingButton.tintColor = _trailingButton.tintColor = white(0.8);
    for (UIView *view in @[_thumbnail, _titleLabel, _subtitleLabel, _track, _elapsed, _remaining, _previous, _play, _next,
                           _leadingButton, _trailingButton]) [content addSubview:view];
    [self heightForScreenWidth:320];
    return self;
}

- (void)showState:(SGLockScreenState)state words:(SGLockScreenWords)words cover:(UIImage *)cover artwork:(UIImage *)artwork {
    _thumbnail.image = SGLockScreenWidgetShowsCover(state) || !artwork ? cover : artwork;
    _titleLabel.text = words.title;
    _subtitleLabel.text = SGLockScreenWidgetSubtitle(state, words);
    _subtitleLabel.textColor = state.widgetLyrics ? white(0.85) : white(0.65);
    NSString *leading = nil, *trailing = nil;
    switch (SGLockScreenWidgetButtons(state)) {
        case SGLockWidgetButtonsStar:
            // LockScreenStar.x fills the star while the lyrics show.
            leading = SGLockArtworkShowsLyrics(state.artwork) ? @"star.fill" : @"star";
            break;
        case SGLockWidgetButtonsLikeDislike:
            leading = @"hand.thumbsdown";
            trailing = @"hand.thumbsup";
            break;
        case SGLockWidgetButtonsNone:
            break;
    }
    _leadingName = leading;
    _trailingName = trailing;
    [self drawControls];
}

- (void)drawControls {
    CGFloat w = _screenWidth;
    _previous.image = symbol(@"backward.fill", w * kControlSize, UIImageSymbolWeightRegular);
    _play.image = symbol(@"pause.fill", w * kPlaySize, UIImageSymbolWeightRegular);
    _next.image = symbol(@"forward.fill", w * kControlSize, UIImageSymbolWeightRegular);
    NSString *leading = _leadingName, *trailing = _trailingName;
    _leadingButton.image = leading ? symbol(leading, w * kControlSize * 0.85, UIImageSymbolWeightMedium) : nil;
    _trailingButton.image = trailing ? symbol(trailing, w * kControlSize * 0.85, UIImageSymbolWeightMedium) : nil;
    _leadingButton.hidden = !leading;
    _trailingButton.hidden = !trailing;
}

- (CGFloat)heightForScreenWidth:(CGFloat)width {
    CGFloat scale = textScale(self.traitCollection);
    if (width != _screenWidth || scale != _textScale) {
        _screenWidth = width;
        _textScale = scale;
        _titleLabel.font = [UIFont systemFontOfSize:round(width * kTitleSize * scale * 2) / 2 weight:UIFontWeightSemibold];
        _subtitleLabel.font = [UIFont systemFontOfSize:round(width * kSubtitleSize * scale * 2) / 2 weight:UIFontWeightRegular];
        UIFont *times = [UIFont monospacedDigitSystemFontOfSize:round(width * kTimesSize * scale * 2) / 2 weight:UIFontWeightMedium];
        _elapsed.font = _remaining.font = times;
        [self drawControls];
        [self setNeedsLayout];
    }
    CGFloat pad = width * kPlatterPad;
    CGFloat words = ceil(_titleLabel.font.lineHeight) + ceil(_subtitleLabel.font.lineHeight) + 1;
    CGFloat top = MAX(width * kThumb, words);
    CGFloat bar = MAX(2, round(width * kBarHeight)) + 3 + ceil(_elapsed.font.lineHeight);
    return ceil(pad + top + width * kRowGap + bar + width * kRowGap * 0.6 + width * kControlsHeight + pad * 0.6);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = _screenWidth, width = self.bounds.size.width;
    _glass.frame = self.bounds;
    _glass.layer.cornerRadius = w * kPlatterCorner;
    CGFloat pad = w * kPlatterPad, thumb = w * kThumb;
    CGFloat title = ceil(_titleLabel.font.lineHeight), subtitle = ceil(_subtitleLabel.font.lineHeight);
    CGFloat top = MAX(thumb, title + subtitle + 1);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat textX = pad + thumb + pad * 0.7, textWidth = width - textX - pad;
    _thumbnail.frame = CGRectMake(rtl ? width - pad - thumb : pad, pad + (top - thumb) / 2, thumb, thumb);
    _thumbnail.layer.cornerRadius = thumb * 0.18;
    CGFloat textTop = pad + (top - title - subtitle - 1) / 2;
    _titleLabel.frame = CGRectMake(rtl ? pad : textX, textTop, textWidth, title);
    _subtitleLabel.frame = CGRectMake(rtl ? pad : textX, textTop + title + 1, textWidth, subtitle);

    CGFloat barHeight = MAX(2, round(w * kBarHeight)), y = pad + top + w * kRowGap;
    _track.frame = CGRectMake(pad, y, width - 2 * pad, barHeight);
    _track.layer.cornerRadius = _fill.layer.cornerRadius = barHeight / 2;
    CGFloat filled = round(_track.bounds.size.width * kElapsedShare);
    _fill.frame = CGRectMake(rtl ? _track.bounds.size.width - filled : 0, 0, filled, barHeight);
    CGFloat times = ceil(_elapsed.font.lineHeight), half = (width - 2 * pad) / 2;
    _elapsed.frame = CGRectMake(rtl ? pad + half : pad, y + barHeight + 3, half, times);
    _remaining.frame = CGRectMake(rtl ? pad : pad + half, y + barHeight + 3, half, times);
    _elapsed.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _remaining.textAlignment = rtl ? NSTextAlignmentLeft : NSTextAlignmentRight;

    CGFloat controlsY = y + barHeight + 3 + times + w * kRowGap * 0.6, slot = (width - 2 * pad) / 5, height = w * kControlsHeight;
    NSArray<UIImageView *> *slots = @[_leadingButton, _previous, _play, _next, _trailingButton];
    for (NSUInteger i = 0; i < slots.count; i++) {
        NSUInteger at = rtl ? slots.count - 1 - i : i;
        slots[i].frame = CGRectMake(pad + slot * at, controlsY, slot, height);
    }
    _previous.transform = _next.transform = rtl ? CGAffineTransformMakeScale(-1, 1) : CGAffineTransformIdentity;
}

@end

#pragma mark - the preview

static NSString *presetName(SGLockScreenPreset preset) {
    switch (preset) {
        case SGLockScreenPresetClassic: return SGL(@"settings.lockscreen.preset.classic", @"Classic");
        case SGLockScreenPresetMoving: return SGL(@"settings.lockscreen.preset.moving", @"Moving");
        case SGLockScreenPresetLyrics: return SGL(@"settings.lockscreen.artwork.choice.lyrics", @"Lyrics");
        case SGLockScreenPresetPoster: return SGL(@"settings.lockscreen.lyrics_style.choice.poster", @"Poster");
        case SGLockScreenPresetVinyl: return SGL(@"settings.lockscreen.lyrics_layout.choice.vinyl", @"Vinyl");
        case SGLockScreenPresetChat: return SGL(@"settings.lockscreen.lyrics_style.choice.chat", @"Chat");
        case SGLockScreenPresetTrackInfo: return SGL(@"settings.lockscreen.preset.track_info", @"Track info");
        case SGLockScreenPresetLyricsLine: return SGL(@"settings.player.lyrics_line.title", @"Lyrics line");
    }
    return nil;
}

static NSString *presetSymbol(SGLockScreenPreset preset) {
    switch (preset) {
        case SGLockScreenPresetClassic: return @"lock";
        case SGLockScreenPresetMoving: return @"play.rectangle";
        case SGLockScreenPresetLyrics: return @"quote.bubble";
        case SGLockScreenPresetPoster: return @"textformat.size";
        case SGLockScreenPresetVinyl: return @"record.circle";
        case SGLockScreenPresetChat: return @"message";
        case SGLockScreenPresetTrackInfo: return @"music.note";
        case SGLockScreenPresetLyricsLine: return @"text.quote";
    }
    return nil;
}

static dispatch_queue_t renderQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("app.retrine.lockscreen.preview", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    return queue;
}

static NSCache<NSString *, UIImage *> *screenCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = kCachedScreens;
    });
    return cache;
}

@implementation SGLockScreenPreview {
    NSString *_likeDislikeFlag;
    NSString *_previousLine, *_line, *_translation, *_next, *_title, *_artist;
    UIImage *_cover, *_artworkStill;
    UIView *_phone, *_screen, *_island;
    UIImageView *_backdrop;
    UILabel *_badge;
    UIScrollView *_strip;
    NSArray<UIButton *> *_pills;
    SGLockScreenState _state;
    NSString *_shownScreen, *_wantedScreen, *_shownLook;
    NSUInteger _generation;
    BOOL _reloadPending;
}

- (instancetype)initWithLikeDislikeFlag:(NSString *)likeDislikeFlag {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _likeDislikeFlag = [likeDislikeFlag copy];
    _previousLine = SGL(@"settings.lockscreen.preview.sample.previous", @"Streetlights hum a quiet tune");
    _line = SGL(@"settings.lockscreen.lyrics_style.sample.line", @"The city sings at night");
    _translation = kSampleTranslation;
    _next = SGL(@"settings.lockscreen.lyrics_style.sample.next", @"and we sing along");
    _title = SGL(@"settings.lockscreen.preview.sample.title", @"Paper Lanterns");
    _artist = SGL(@"settings.lockscreen.preview.sample.artist", @"The Quiet Harbor");
    _cover = [UIImage imageWithCGImage:sampleCover()];

    _phone = [UIView new];
    _phone.backgroundColor = UIColor.blackColor;
    _phone.layer.cornerCurve = kCACornerCurveContinuous;
    _phone.layer.borderWidth = 1;
    _phone.layer.borderColor = white(0.16).CGColor;
    _phone.layer.shadowColor = UIColor.blackColor.CGColor;
    _phone.layer.shadowOpacity = 0.45;
    _phone.layer.shadowRadius = 18;
    _phone.layer.shadowOffset = CGSizeMake(0, 8);
    _phone.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [self addSubview:_phone];
    _screen = [UIView new];
    _screen.clipsToBounds = YES;
    _screen.layer.cornerCurve = kCACornerCurveContinuous;
    _screen.backgroundColor = [UIColor colorWithRed:0.09 green:0.06 blue:0.12 alpha:1];
    [_phone addSubview:_screen];
    _backdrop = [UIImageView new];
    _backdrop.contentMode = UIViewContentModeScaleAspectFill;
    [_screen addSubview:_backdrop];
    _clock = [SGLockClockView new];
    [_screen addSubview:_clock];
    _badge = label(UIColor.whiteColor, NSTextAlignmentCenter);
    _badge.backgroundColor = white(0.18);
    _badge.clipsToBounds = YES;
    _badge.hidden = YES;
    [_screen addSubview:_badge];
    _platter = [SGLockPlatterView new];
    [_screen addSubview:_platter];
    _island = [UIView new];
    _island.backgroundColor = UIColor.blackColor;
    [_screen addSubview:_island];

    _strip = [UIScrollView new];
    _strip.showsHorizontalScrollIndicator = NO;
    _strip.alwaysBounceHorizontal = YES;
    _strip.accessibilityLabel = SGL(@"settings.lockscreen.preset.a11y", @"Lock screen presets");
    [self addSubview:_strip];
    BOOL available = NO;
    if (@available(iOS 26.0, *)) available = YES;
    NSMutableArray<UIButton *> *pills = [NSMutableArray array];
    for (NSNumber *preset in SGLockScreenPresets(available)) {
        UIButton *pill = [UIButton buttonWithType:UIButtonTypeSystem];
        pill.tag = preset.integerValue;
        [pill addTarget:self action:@selector(tappedPill:) forControlEvents:UIControlEventTouchUpInside];
        [pills addObject:pill];
        [_strip addSubview:pill];
    }
    _pills = pills;

    _phone.isAccessibilityElement = YES;
    _phone.accessibilityLabel = SGL(@"settings.lockscreen.preview.a11y.label", @"Preview of the lock screen");
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(defaultsChanged) name:NSUserDefaultsDidChangeNotification object:nil];
#if SG_CLOVER
    [center addObserver:self selector:@selector(defaultsChanged) name:SGLockArtworkOverrideChanged object:nil];
#endif
    [self reload];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

// Posted on whichever thread wrote; read on main, once for a burst of writes.
- (void)defaultsChanged {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGLockScreenPreview *preview = weakSelf;
        if (!preview || preview->_reloadPending) return;
        preview->_reloadPending = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            preview->_reloadPending = NO;
            SGPrefsChanged();
            [preview reload];
        });
    });
}

- (SGLockScreenState)stateNow {
    SGLockScreenState state = {0};
    if (@available(iOS 26.0, *)) state.artworkAvailable = YES;
#if SG_CLOVER
    state.shaderOverride = state.artworkAvailable && SGShaderPortLockOverride();
#endif
    state.artwork = SGLockScreenArtwork();
    state.style = (SGLyricsClipStyle)SGInt(SGKeyLockScreenLyricsStyle, SGLyricsClipStill);
    state.layout = (SGLyricsClipLayout)SGInt(SGKeyLockScreenLyricsLayout, SGLyricsClipLeft);
    state.textSize = SGLyricsClipNormalizedTextSize(SGInt(SGKeyLockScreenLyricsSize, SGLyricsClipTextMedium));
    state.dimArtwork = SGFlag(SGKeyLockScreenDimArtwork, NO);
    state.translation = SGFlag(SGKeyLockScreenTranslation, NO);
    state.keepWidgetCover = SGFlag(SGKeyLockScreenKeepWidgetCover, NO);
    state.star = SGHidden(SGKeyLockScreenStar);
    // As the page's row reads it: only an override it stored turns the buttons on.
    state.likeDislike = [SGFlagOverride(_likeDislikeFlag) boolValue];
    state.widgetLyrics = SGFlag(SGKeyLockScreenLyrics, NO);
    state.line = (SGLockScreenLyricsLine)SGInt(SGKeyLockScreenLyricsLine, SGLockScreenLyricsLineOriginal);
    state.background = SGLyricsBackgroundRead(SGLyricsBackgroundLockScreen);
    return state;
}

- (SGLockScreenWords)words {
    return (SGLockScreenWords){_previousLine, _line, _translation, _next, _title, _artist};
}

- (void)reload {
    _state = [self stateNow];
    [_clock showDate:[NSDate date]];
    SGLockScreenWords words = [self words];
    NSString *look = [NSString stringWithFormat:@"%d%d%d%d%ld|%@", _state.keepWidgetCover, _state.star, _state.likeDislike,
                      _state.widgetLyrics, (long)_state.line, SGLockScreenScreenIdentity(_state, words, CGSizeZero)];
    BOOL animated = _shownLook && ![look isEqualToString:_shownLook] && self.window;
    _shownLook = look;
    void (^change)(void) = ^{ [self showWidget]; };
    if (animated) [UIView transitionWithView:_platter duration:kFade options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction animations:change completion:nil];
    else change();
#if SG_CLOVER
    _badge.text = [@"  " stringByAppendingString:[SGL(@"clover.settings.lock", @"Lock Screen shader") stringByAppendingString:@"  "]];
#endif
    _badge.hidden = !_state.shaderOverride;
    [self updatePills];
    [self renderScreen];
    NSMutableArray<NSString *> *value = [NSMutableArray array];
    for (UIButton *pill in _pills) if (pill.selected) [value addObject:presetName(pill.tag)];
    if (_state.shaderOverride) [value addObject:_badge.text];
    [value addObject:[NSString stringWithFormat:@"%@, %@", _title, SGLockScreenWidgetSubtitle(_state, words)]];
    _phone.accessibilityValue = [value componentsJoinedByString:@". "];
    [self setNeedsLayout];
}

- (void)showWidget {
    [_platter showState:_state words:[self words] cover:_cover artwork:_artworkStill];
}

#pragma mark presets

- (void)updatePills {
    UIFont *font = [UIFont systemFontOfSize:[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote
        compatibleWithTraitCollection:cappedTraits(self.traitCollection)].pointSize weight:UIFontWeightSemibold];
    for (UIButton *pill in _pills) {
        SGLockScreenPreset preset = pill.tag;
        BOOL chosen = SGLockScreenPresetMatches(preset, _state);
        UIButtonConfiguration *config = chosen ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
        config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        config.baseBackgroundColor = chosen ? SGAccentMark() : white(0.1);
        config.baseForegroundColor = chosen ? SGOnAccent() : UIColor.whiteColor;
        config.image = [UIImage systemImageNamed:presetSymbol(preset) withConfiguration:
                        [UIImageSymbolConfiguration configurationWithPointSize:font.pointSize weight:UIImageSymbolWeightSemibold]];
        config.imagePadding = 5;
        config.contentInsets = NSDirectionalEdgeInsetsMake(7, 12, 7, 14);
        config.attributedTitle = [[NSAttributedString alloc] initWithString:presetName(preset) attributes:@{NSFontAttributeName: font}];
        pill.configuration = config;
        pill.selected = chosen;
        pill.accessibilityTraits = UIAccessibilityTraitButton | (chosen ? UIAccessibilityTraitSelected : 0);
    }
}

- (void)tappedPill:(UIButton *)pill {
    [self applyPreset:pill.tag];
}

- (void)applyPreset:(SGLockScreenPreset)preset {
    NSDictionary<NSString *, NSNumber *> *values = SGLockScreenPresetValues(preset);
    // What the page's rows do before the same writes: the artwork's choice row, and the restart the widget's
    // lyrics switch waits for.
    if (values[SGKeyLockScreenArtwork]) {
        SGLockScreenStarWillChange();
        SGKaraokeReaderWillChange();
    }
    if (values[SGKeyLockScreenLyrics]) SGRestartWillChange(SGKeyLockScreenLyrics, ^id { return @(SGFlag(SGKeyLockScreenLyrics, NO)); });
    for (NSString *key in values) {
        NSNumber *value = values[key];
        if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) SGSetEnabled(key, value.boolValue);
        else SGSetInt(key, value.integerValue);
    }
    [self reload];
    if (self.presetApplied) self.presetApplied();
}

#pragma mark the screen

// Draws the screen behind the clock and the widget for the look, off main, unless it shows or is kept already.
- (void)renderScreen {
    CGSize points = _screen.bounds.size;
    if (!self.window || points.width < 1) return;
    CGFloat scale = self.traitCollection.displayScale > 0 ? self.traitCollection.displayScale : UIScreen.mainScreen.scale;
    CGSize pixels = CGSizeMake(round(points.width * scale), round(points.height * scale));
    SGLockScreenState state = _state;
    NSString *identity = SGLockScreenScreenIdentity(state, [self words], pixels);
    if ([identity isEqualToString:_wantedScreen]) return;
    _wantedScreen = identity;
    // A render still on its way for an older look is dropped, a kept screen shown in its place included.
    NSUInteger generation = ++_generation;
    UIImage *kept = [screenCache() objectForKey:identity];
    if (kept) {
        [self showScreen:kept identity:identity];
        return;
    }
    NSString *previous = _previousLine, *line = _line, *translation = _translation, *next = _next, *title = _title, *artist = _artist;
    __weak typeof(self) weakSelf = self;
    dispatch_async(renderQueue(), ^{
        SGLockScreenWords words = {previous, line, translation, next, title, artist};
        CGImageRef drawn = SGLockScreenScreenCreate(sampleCover(), state, words, pixels);
        UIImage *image = drawn ? [UIImage imageWithCGImage:drawn scale:scale orientation:UIImageOrientationUp] : nil;
        CGImageRelease(drawn);
        if (image) [screenCache() setObject:image forKey:identity];
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLockScreenPreview *preview = weakSelf;
            if (!preview || preview->_generation != generation) return;
            if (!image) {
                SGLog(@"lock screen preview: the screen for %@ did not draw", identity);
                return;
            }
            [preview showScreen:image identity:identity];
        });
    });
}

- (void)showScreen:(UIImage *)image identity:(NSString *)identity {
    BOOL animated = _shownScreen != nil && self.window;
    _shownScreen = identity;
    if (SGLockScreenBackdrop(_state) == SGLockBackdropWallpaper) _artworkStill = nil;
    else {
        CGRect rect = SGLockScreenArtworkRect(CGSizeMake(CGImageGetWidth(image.CGImage), CGImageGetHeight(image.CGImage)));
        CGImageRef still = CGImageCreateWithImageInRect(image.CGImage, rect);
        _artworkStill = [UIImage imageWithCGImage:still];
        CGImageRelease(still);
    }
    void (^change)(void) = ^{
        self->_backdrop.image = image;
        [self showWidget];
    };
    if (!animated) {
        change();
        return;
    }
    [UIView transitionWithView:_screen duration:kFade options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                    animations:change completion:nil];
}

#pragma mark layout

- (CGFloat)phoneWidthFor:(CGFloat)width {
    CGFloat inner = width - self.layoutMargins.left - self.layoutMargins.right;
    return floor(MIN(inner * kPhoneWidthShare, kPhoneMaxWidth));
}

static CGFloat bezelFor(CGFloat phone) { return round(phone * kBezel); }
static CGFloat phoneHeightFor(CGFloat phone) {
    CGFloat bezel = bezelFor(phone);
    return round((phone - 2 * bezel) * kScreenAspect) + 2 * bezel;
}

- (CGFloat)stripHeight {
    CGFloat most = 0;
    for (UIButton *pill in _pills) most = MAX(most, ceil([pill sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].height));
    return most + 2 * kChipPad;
}

- (CGSize)sizeThatFits:(CGSize)size {
    CGFloat phone = [self phoneWidthFor:size.width];
    return CGSizeMake(size.width, kTop + phoneHeightFor(phone) + kStripGap + [self stripHeight] + kBottom);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, left = self.layoutMargins.left, right = self.layoutMargins.right;
    CGFloat inner = width - left - right, phone = [self phoneWidthFor:width], bezel = bezelFor(phone);
    if (phone <= 2 * bezel) return;
    _phone.frame = CGRectMake(round(left + (inner - phone) / 2), kTop, phone, phoneHeightFor(phone));
    _screen.frame = CGRectInset(_phone.bounds, bezel, bezel);
    CGFloat w = _screen.bounds.size.width, h = _screen.bounds.size.height;
    _screen.layer.cornerRadius = round(w * kScreenCorner);
    _phone.layer.cornerRadius = _screen.layer.cornerRadius + bezel;
    _phone.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_phone.bounds cornerRadius:_phone.layer.cornerRadius].CGPath;
    _backdrop.frame = _screen.bounds;
    CGFloat islandWidth = round(w * kIslandWidth), islandHeight = round(w * kIslandHeight);
    _island.frame = CGRectMake(round((w - islandWidth) / 2), round(w * kIslandTop), islandWidth, islandHeight);
    _island.layer.cornerRadius = islandHeight / 2;
    [_clock fitScreenWidth:w];
    CGFloat clock = [_clock sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
    _clock.frame = CGRectMake(0, round(w * kClockTop), w, clock);
    _badge.font = [UIFont systemFontOfSize:round(w * kTimesSize * textScale(self.traitCollection) * 2) / 2 weight:UIFontWeightSemibold];
    CGSize badge = [_badge sizeThatFits:CGSizeMake(w * 0.8, CGFLOAT_MAX)];
    badge = CGSizeMake(MIN(ceil(badge.width), w * 0.8), ceil(badge.height) + 4);
    _badge.frame = CGRectMake(round((w - badge.width) / 2), CGRectGetMaxY(_clock.frame) + 4, badge.width, badge.height);
    _badge.layer.cornerRadius = badge.height / 2;
    CGFloat platter = [_platter heightForScreenWidth:w], side = round(w * kPlatterSide);
    _platter.frame = CGRectMake(side, h - round(w * kPlatterFoot) - platter, w - 2 * side, platter);

    CGFloat strip = [self stripHeight], x = 0;
    for (UIButton *pill in _pills) {
        CGSize fits = [pill sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
        pill.frame = CGRectMake(x, kChipPad, ceil(fits.width), strip - 2 * kChipPad);
        x += ceil(fits.width) + kChipGap;
    }
    CGFloat content = MAX(0, x - kChipGap);
    _strip.frame = CGRectMake(0, CGRectGetMaxY(_phone.frame) + kStripGap, width, strip);
    _strip.contentSize = CGSizeMake(content, strip);
    // Centered under the phone while they fit, else scrolled from the column's edge.
    CGFloat lead = content < inner ? left + (inner - content) / 2 : left;
    _strip.contentInset = UIEdgeInsetsMake(0, lead, 0, content < inner ? 0 : right);
    if (self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
        for (UIButton *pill in _pills) pill.frame = CGRectMake(content - CGRectGetMaxX(pill.frame), pill.frame.origin.y, pill.frame.size.width, pill.frame.size.height);
    if (!_strip.isTracking && !_strip.isDecelerating && content < inner) _strip.contentOffset = CGPointMake(-lead, 0);
    [self renderScreen];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self setNeedsLayout];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory]
        && previous.displayScale == self.traitCollection.displayScale) return;
    [self updatePills];
    [_platter setNeedsLayout];
    [self setNeedsLayout];
}

@end

#pragma mark - the page

@interface SGLockScreenPage : SGModPage
@property (nonatomic, strong) SGLockScreenPreview *preview;
@end

@implementation SGLockScreenPage

- (void)viewDidLoad {
    [super viewDidLoad];
    [self leadWithPreview:self.preview below:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.preview reload];
}

@end

SGModPage *SGLockScreenPreviewPage(NSString *title, NSString *intro, NSArray<SGModSection *> *sections, NSString *likeDislikeFlag) {
    SGLockScreenPage *page = [[SGLockScreenPage alloc] initWithTitle:title intro:intro sections:sections footer:nil];
    page.preview = [[SGLockScreenPreview alloc] initWithLikeDislikeFlag:likeDislikeFlag];
    __weak SGLockScreenPage *weakPage = page;
    page.preview.presetApplied = ^{
        [weakPage.tableView reloadData];
        [weakPage refreshVisibility];
    };
    return page;
}
