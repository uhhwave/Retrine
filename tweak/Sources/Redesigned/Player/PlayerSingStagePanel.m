#import "PlayerSingStagePanel.h"
#import "Player.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Sing/Sing.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGROrientation.h"

#pragma mark - Vertical Glass Fader Strip

@interface SGRStemFaderControl : UIControl
@property (nonatomic) float value; // 0..1
@property (nonatomic) float neutralValue; // e.g. 0.5 for vocals (0..2), 1.0 for instruments
@property (nonatomic) BOOL muted;
@property (nonatomic, copy) void (^onValueChanged)(float value);
@property (nonatomic, copy) NSString *(^accessibilityValueProvider)(float value);
@end

@implementation SGRStemFaderControl {
    UIView *_track;
    UIView *_fill;
    UIView *_tick;
    UISelectionFeedbackGenerator *_feedback;
    float _lastHapticValue;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _value = 1.0f;
    _neutralValue = 1.0f;
    _lastHapticValue = -1;
    _track = [UIView new];
    _track.userInteractionEnabled = NO;
    _track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _track.clipsToBounds = YES;
    _track.layer.cornerCurve = kCACornerCurveContinuous;
    _track.layer.borderWidth = 0.5;
    _track.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    [self addSubview:_track];

    _fill = [UIView new];
    _fill.userInteractionEnabled = NO;
    _fill.backgroundColor = [UIColor colorWithWhite:0.94 alpha:0.92];
    [_track addSubview:_fill];

    _tick = [UIView new];
    _tick.userInteractionEnabled = NO;
    _tick.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35];
    [_track addSubview:_tick];

    _feedback = [UISelectionFeedbackGenerator new];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = MIN(30, self.bounds.size.width);
    CGFloat h = self.bounds.size.height;
    _track.frame = CGRectMake(round((self.bounds.size.width - w) / 2), 0, w, h);
    _track.layer.cornerRadius = w / 2;
    [self updateFill];
}

- (void)updateFill {
    CGFloat w = _track.bounds.size.width;
    CGFloat h = _track.bounds.size.height;
    CGFloat filled = h * fmaxf(0, fminf(1, _value));
    _fill.frame = CGRectMake(0, h - filled, w, filled);
    _fill.alpha = _muted || !self.enabled ? 0.35 : 0.92;
    _fill.backgroundColor = _muted ? [UIColor colorWithWhite:0.75 alpha:1] : [UIColor colorWithWhite:0.94 alpha:1];
    BOOL showTick = _neutralValue > 0.05f && _neutralValue < 0.95f;
    _tick.hidden = !showTick;
    if (showTick) {
        CGFloat tickW = round(w * 0.48);
        CGFloat y = round(h * (1.0f - _neutralValue) - 0.5);
        _tick.frame = CGRectMake(round((w - tickW) / 2), y, tickW, 1);
        _tick.backgroundColor = _value > _neutralValue ? [UIColor colorWithWhite:0 alpha:0.28] : [UIColor colorWithWhite:1 alpha:0.35];
    }
}

- (void)setValue:(float)value {
    _value = fmaxf(0, fminf(1, value));
    [self updateFill];
}

- (void)setMuted:(BOOL)muted {
    _muted = muted;
    [self updateFill];
}

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    self.alpha = enabled ? 1.0 : 0.45;
    [self updateFill];
}

- (void)applyPoint:(CGPoint)point {
    CGFloat h = _track.bounds.size.height;
    if (h <= 0) return;
    CGFloat y = point.y - _track.frame.origin.y;
    float raw = 1.0f - (float)(y / h);
    float stepped = roundf(fmaxf(0, fminf(1, raw)) * 20.0f) / 20.0f;
    if (fabsf(stepped - _value) < 0.001f) return;
    BOOL edge = stepped <= 0.001f || stepped >= 0.999f || fabsf(stepped - _neutralValue) < 0.001f;
    if (edge && fabsf(stepped - _lastHapticValue) > 0.01f) {
        _lastHapticValue = stepped;
        [_feedback selectionChanged];
    }
    self.value = stepped;
    if (self.onValueChanged) self.onValueChanged(stepped);
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (!self.enabled) return NO;
    [_feedback prepare];
    [self applyPoint:[touch locationInView:self]];
    return YES;
}

- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    [self applyPoint:[touch locationInView:self]];
    return YES;
}

- (NSString *)accessibilityValue {
    if (self.accessibilityValueProvider) return self.accessibilityValueProvider(_value);
    return [NSString stringWithFormat:@"%.0f%%", _value * 100];
}

- (void)accessibilityIncrement {
    if (!self.enabled) return;
    float next = fminf(1.0f, roundf((_value + 0.1f) * 20.0f) / 20.0f);
    self.value = next;
    if (self.onValueChanged) self.onValueChanged(next);
}

- (void)accessibilityDecrement {
    if (!self.enabled) return;
    float next = fmaxf(0.0f, roundf((_value - 0.1f) * 20.0f) / 20.0f);
    self.value = next;
    if (self.onValueChanged) self.onValueChanged(next);
}

@end

@interface SGRStemFaderStrip : UIView
@property (nonatomic, readonly) SGSingStem stem;
@property (nonatomic, readonly) SGRStemFaderControl *fader;
@property (nonatomic, readonly) UILabel *percentLabel;
@property (nonatomic, readonly) UILabel *titleLabel;
@property (nonatomic, readonly) UIButton *muteButton;
@property (nonatomic, readonly) UIButton *soloButton;
@property (nonatomic, copy) void (^onMuteTap)(SGSingStem stem);
@property (nonatomic, copy) void (^onSoloTap)(SGSingStem stem);
@end

@implementation SGRStemFaderStrip

static UIButton *makeMiniPillButton(NSString *title, NSString *a11yLabel, id target, SEL action) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
    b.layer.cornerRadius = 7;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    b.layer.borderWidth = 0.5;
    b.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.2].CGColor;
    b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.accessibilityLabel = a11yLabel;
    [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (instancetype)initWithStem:(SGSingStem)stem title:(NSString *)title {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _stem = stem;

    _percentLabel = [UILabel new];
    _percentLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
    _percentLabel.textColor = [UIColor colorWithWhite:1 alpha:0.78];
    _percentLabel.textAlignment = NSTextAlignmentCenter;
    _percentLabel.adjustsFontSizeToFitWidth = YES;
    _percentLabel.minimumScaleFactor = 0.7;
    [self addSubview:_percentLabel];

    _fader = [SGRStemFaderControl new];
    _fader.accessibilityLabel = title;
    [self addSubview:_fader];

    _titleLabel = [UILabel new];
    _titleLabel.text = title;
    _titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    _titleLabel.textColor = UIColor.whiteColor;
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    _titleLabel.adjustsFontSizeToFitWidth = YES;
    _titleLabel.minimumScaleFactor = 0.75;
    [self addSubview:_titleLabel];

    _muteButton = makeMiniPillButton(@"M", [NSString stringWithFormat:SGL(@"player.mixer.mute_format", @"Mute %@"), title], self, @selector(muteTapped));
    _soloButton = makeMiniPillButton(@"S", [NSString stringWithFormat:SGL(@"player.mixer.solo_format", @"Solo %@"), title], self, @selector(soloTapped));
    [self addSubview:_muteButton];
    [self addSubview:_soloButton];
    return self;
}

- (void)muteTapped {
    if (self.onMuteTap) self.onMuteTap(_stem);
}

- (void)soloTapped {
    if (self.onSoloTap) self.onSoloTap(_stem);
}

- (void)setMuteActive:(BOOL)muted soloActive:(BOOL)soloed {
    _muteButton.backgroundColor = muted ? [UIColor.systemRedColor colorWithAlphaComponent:0.85] : [UIColor colorWithWhite:1 alpha:0.1];
    _muteButton.accessibilityTraits = UIAccessibilityTraitButton | (muted ? UIAccessibilityTraitSelected : 0);
    _soloButton.backgroundColor = soloed ? [UIColor.systemYellowColor colorWithAlphaComponent:0.9] : [UIColor colorWithWhite:1 alpha:0.1];
    [_soloButton setTitleColor:soloed ? UIColor.blackColor : UIColor.whiteColor forState:UIControlStateNormal];
    _soloButton.accessibilityTraits = UIAccessibilityTraitButton | (soloed ? UIAccessibilityTraitSelected : 0);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    BOOL compact = h < 125;
    CGFloat pctH = compact ? 13 : 16;
    CGFloat titleH = compact ? 13 : 16;
    CGFloat btnH = compact ? 20 : 22;
    CGFloat gap = compact ? 3 : 6;
    CGFloat btnGapY = compact ? 3 : 4;
    CGFloat faderTop = pctH + gap;
    CGFloat reservedBelow = gap + titleH + btnGapY + btnH;
    CGFloat faderH = MAX(compact ? 36 : 48, h - faderTop - reservedBelow);

    _percentLabel.frame = CGRectMake(0, 0, w, pctH);
    _fader.frame = CGRectMake(0, faderTop, w, faderH);
    _titleLabel.frame = CGRectMake(0, faderTop + faderH + gap, w, titleH);

    CGFloat btnY = CGRectGetMaxY(_titleLabel.frame) + btnGapY;
    CGFloat btnGap = 4;
    CGFloat btnW = MAX(18, floor((w - btnGap) / 2));
    CGFloat startX = floor((w - (2 * btnW + btnGap)) / 2);
    _muteButton.frame = CGRectMake(startX, btnY, btnW, btnH);
    _soloButton.frame = CGRectMake(startX + btnW + btnGap, btnY, btnW, btnH);
}

@end

#pragma mark - Horizontal Chip Strip

@interface SGRChipStripView : UIScrollView
@property (nonatomic) NSInteger selectedIndex;
@property (nonatomic, copy) void (^onSelect)(NSInteger index);
- (void)setTitles:(NSArray<NSString *> *)titles;
@end

@implementation SGRChipStripView {
    NSArray<UIButton *> *_buttons;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.showsHorizontalScrollIndicator = NO;
    self.alwaysBounceHorizontal = YES;
    return self;
}

- (void)setTitles:(NSArray<NSString *> *)titles {
    for (UIButton *b in _buttons) [b removeFromSuperview];
    NSMutableArray<UIButton *> *made = [NSMutableArray arrayWithCapacity:titles.count];
    for (NSUInteger i = 0; i < titles.count; i++) {
        UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
        cfg.contentInsets = NSDirectionalEdgeInsetsMake(6, 12, 6, 12);
        cfg.attributedTitle = [[NSAttributedString alloc] initWithString:titles[i] attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold],
        }];
        UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
        b.tag = (NSInteger)i;
        b.layer.cornerRadius = 14;
        b.layer.cornerCurve = kCACornerCurveContinuous;
        b.layer.borderWidth = 0.5;
        [b addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:b];
        [made addObject:b];
    }
    _buttons = made;
    [self applySelection];
    [self setNeedsLayout];
}

- (void)chipTapped:(UIButton *)sender {
    _selectedIndex = sender.tag;
    [self applySelection];
    if (self.onSelect) self.onSelect(sender.tag);
}

- (void)setSelectedIndex:(NSInteger)selectedIndex {
    _selectedIndex = selectedIndex;
    [self applySelection];
}

- (void)applySelection {
    UIColor *accent = SGRAccentColor() ?: UIColor.systemGreenColor;
    for (UIButton *b in _buttons) {
        BOOL sel = b.tag == _selectedIndex;
        b.backgroundColor = sel ? [accent colorWithAlphaComponent:0.28] : [UIColor colorWithWhite:1 alpha:0.09];
        b.layer.borderColor = (sel ? accent : [UIColor colorWithWhite:1 alpha:0.18]).CGColor;
        [b setTitleColor:sel ? UIColor.whiteColor : [UIColor colorWithWhite:1 alpha:0.78] forState:UIControlStateNormal];
        b.accessibilityTraits = UIAccessibilityTraitButton | (sel ? UIAccessibilityTraitSelected : 0);
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat x = 0;
    CGFloat h = self.bounds.size.height;
    for (UIButton *b in _buttons) {
        CGSize sz = [b sizeThatFits:CGSizeMake(CGFLOAT_MAX, h)];
        CGFloat bh = MIN(h, MAX(28, ceil(sz.height)));
        b.frame = CGRectMake(x, round((h - bh) / 2), ceil(sz.width), bh);
        x += ceil(sz.width) + 8;
    }
    self.contentSize = CGSizeMake(MAX(x - 8, 0), h);
}

@end

#pragma mark - SGRPlayerSingStagePanelView

@implementation SGRPlayerSingStagePanelView {
    UISegmentedControl *_tabs;
    UIScrollView *_mixerScroll;
    UIView *_mixerContainer;
    UISwitch *_singSwitch;
    UILabel *_singStatus;
    UIButton *_mixerReset;
    NSArray<SGRStemFaderStrip *> *_strips;
    UIView *_voiceOnlyBanner;
    UILabel *_voiceOnlyLabel;
    UIButton *_voiceOnlyButton;

    UIScrollView *_stageScroll;
    UIView *_stageContent;
    UISwitch *_stageSwitch;
    UILabel *_stageStatus;
    UIButton *_stageReset;
    UIView *_stageHost;
    SGStageView *_stageView;
    UISegmentedControl *_partPicker;
    SGStagePlace _selectedPlace;
    UILabel *_azLabel, *_azValue, *_radLabel, *_radValue, *_sprLabel, *_sprValue, *_levelLabel, *_levelValue;
    UISlider *_azSlider, *_radSlider, *_sprSlider, *_levelSlider;
    UILabel *_seatHeader, *_venueHeader, *_presetHeader;
    SGRChipStripView *_seatChips, *_venueChips, *_presetChips;
    UIButton *_savePreset;
    NSArray<NSNumber *> *_presetSlots;
    NSArray<NSString *> *_presetNames;
    BOOL _trackingStageSlider;
    BOOL _stageMounted;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _selectedPlace = SGStageVoice;

    _tabs = [[UISegmentedControl alloc] initWithItems:@[
        SGL(@"player.mixer.tab.mixer", @"Mixer"),
        SGL(@"settings.stage.title", @"Stage"),
    ]];
    _tabs.selectedSegmentIndex = 0;
    [_tabs addTarget:self action:@selector(tabChanged) forControlEvents:UIControlEventValueChanged];
    [self addSubview:_tabs];

    [self buildMixerTab];
    [self buildStageTab];
    [self syncTabVisibility];

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(refresh) name:SGSingChangedNotification object:nil];
    [center addObserver:self selector:@selector(defaultsChanged) name:NSUserDefaultsDidChangeNotification object:nil];
    [self refresh];
    return self;
}

- (void)dealloc {
    [self teardown];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)teardown {
    if (_stageMounted) {
        [_stageView removeFromSuperview];
        _stageMounted = NO;
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) {
        [self teardown];
    } else {
        [self syncTabVisibility];
        [self refresh];
    }
}

- (void)defaultsChanged {
    if (NSThread.isMainThread) {
        if (!_trackingStageSlider) [self refresh];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self->_trackingStageSlider) [self refresh];
        });
    }
}

- (NSInteger)selectedTab {
    return _tabs.selectedSegmentIndex;
}

- (void)setSelectedTab:(NSInteger)selectedTab {
    _tabs.selectedSegmentIndex = selectedTab == 1 ? 1 : 0;
    [self syncTabVisibility];
    [self refresh];
}

- (void)tabChanged {
    [self syncTabVisibility];
    [self refresh];
    [self setNeedsLayout];
}

- (void)syncTabVisibility {
    BOOL stageTab = _tabs.selectedSegmentIndex == 1;
    _mixerScroll.hidden = stageTab;
    _stageScroll.hidden = !stageTab;
    if (stageTab && self.window) {
        if (!_stageMounted) {
            [_stageHost addSubview:_stageView];
            _stageMounted = YES;
            [_stageView refresh];
            [self setNeedsLayout];
        }
    } else if (_stageMounted) {
        [_stageView removeFromSuperview];
        _stageMounted = NO;
    }
}

#pragma mark - Mixer Tab

static UIButton *makeResetButton(id target, SEL action) {
    UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(5, 11, 5, 11);
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:SGL(@"common.reset", @"Reset") attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold],
    }];
    UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
    b.tintColor = [UIColor colorWithWhite:1 alpha:0.85];
    b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    b.layer.cornerRadius = 12;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)buildMixerTab {
    _mixerScroll = [UIScrollView new];
    _mixerScroll.showsVerticalScrollIndicator = NO;
    [self addSubview:_mixerScroll];

    _mixerContainer = [UIView new];
    [_mixerScroll addSubview:_mixerContainer];

    _singSwitch = [UISwitch new];
    _singSwitch.onTintColor = SGRAccentColor() ?: UIColor.systemGreenColor;
    _singSwitch.accessibilityLabel = SGL(@"settings.karaoke.title", @"Karaoke");
    [_singSwitch addTarget:self action:@selector(singSwitchChanged) forControlEvents:UIControlEventValueChanged];
    [_mixerContainer addSubview:_singSwitch];

    _singStatus = [UILabel new];
    _singStatus.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _singStatus.textColor = [UIColor colorWithWhite:1 alpha:0.75];
    [_mixerContainer addSubview:_singStatus];

    _mixerReset = makeResetButton(self, @selector(resetMixerTapped));
    [_mixerContainer addSubview:_mixerReset];

    NSArray<NSString *> *titles = @[
        SGL(@"player.mixer.vocals", @"Vocals"),
        SGL(@"settings.karaoke.drums", @"Drums"),
        SGL(@"settings.karaoke.bass", @"Bass"),
        SGL(@"settings.karaoke.guitar", @"Guitar"),
        SGL(@"settings.karaoke.piano", @"Piano"),
        SGL(@"settings.karaoke.other", @"Other"),
    ];
    NSMutableArray<SGRStemFaderStrip *> *strips = [NSMutableArray arrayWithCapacity:SGSingStemCount];
    __weak typeof(self) weakSelf = self;
    for (NSInteger i = 0; i < SGSingStemCount; i++) {
        SGSingStem stem = (SGSingStem)i;
        SGRStemFaderStrip *strip = [[SGRStemFaderStrip alloc] initWithStem:stem title:titles[i]];
        strip.fader.neutralValue = (stem == SGSingStemVocals) ? 0.5f : 1.0f;
        strip.fader.onValueChanged = ^(float value) {
            [weakSelf faderChangedForStem:stem value:value];
        };
        strip.fader.accessibilityValueProvider = ^NSString *(float value) {
            if (stem == SGSingStemVocals) return SGSingLevelText(value * 2.0f);
            return [NSString stringWithFormat:@"%.0f%%", value * 100.0f];
        };
        strip.onMuteTap = ^(SGSingStem s) {
            SGSetSingStemMuted(s, !SGSingStemMuted(s));
            [weakSelf refresh];
        };
        strip.onSoloTap = ^(SGSingStem s) {
            SGSetSingSoloStem(s);
            [weakSelf refresh];
        };
        [_mixerContainer addSubview:strip];
        [strips addObject:strip];
    }
    _strips = strips;

    _voiceOnlyBanner = [UIView new];
    _voiceOnlyBanner.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    _voiceOnlyBanner.layer.cornerRadius = 12;
    _voiceOnlyBanner.layer.cornerCurve = kCACornerCurveContinuous;
    _voiceOnlyBanner.layer.borderWidth = 0.5;
    _voiceOnlyBanner.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
    [_mixerContainer addSubview:_voiceOnlyBanner];

    _voiceOnlyLabel = [UILabel new];
    _voiceOnlyLabel.text = SGL(@"player.mixer.voice_only_note", @"Switch to the Instruments or Combined model in Karaoke settings to mix Drums, Bass, Guitar, and Piano separately.");
    _voiceOnlyLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    _voiceOnlyLabel.textColor = [UIColor colorWithWhite:1 alpha:0.78];
    _voiceOnlyLabel.numberOfLines = 0;
    [_voiceOnlyBanner addSubview:_voiceOnlyLabel];

    _voiceOnlyButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_voiceOnlyButton setTitle:SGL(@"player.mixer.open_karaoke_settings", @"Karaoke Settings") forState:UIControlStateNormal];
    _voiceOnlyButton.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [_voiceOnlyButton setTitleColor:SGRAccentColor() ?: UIColor.systemGreenColor forState:UIControlStateNormal];
    _voiceOnlyButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    [_voiceOnlyButton addTarget:self action:@selector(openKaraokeSettingsTapped) forControlEvents:UIControlEventTouchUpInside];
    [_voiceOnlyBanner addSubview:_voiceOnlyButton];
}

- (void)singSwitchChanged {
    SGSetSingOn(_singSwitch.on);
    [self refresh];
}

- (void)resetMixerTapped {
    SGSingResetMixer();
    [self refresh];
}

- (void)openKaraokeSettingsTapped {
    if (self.onOpenKaraokeSettings) {
        self.onOpenKaraokeSettings();
        return;
    }
    UIViewController *settings = SGSingSettingsPage();
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settings];
    SGPresentDark(nav);
    __weak UINavigationController *weakNav = nav;
    settings.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weakNav dismissViewControllerAnimated:YES completion:nil]; }]];
    [SGTopController() presentViewController:nav animated:YES completion:nil];
}

- (NSString *)instrumentKeyForStem:(SGSingStem)stem {
    switch (stem) {
        case SGSingStemDrums: return SGKeySingDrums;
        case SGSingStemBass: return SGKeySingBass;
        case SGSingStemGuitar: return SGKeySingGuitar;
        case SGSingStemPiano: return SGKeySingPiano;
        case SGSingStemOther: return SGKeySingOther;
        default: return nil;
    }
}

- (void)faderChangedForStem:(SGSingStem)stem value:(float)value {
    if (!SGStagePartsApart()) {
        // Voice-only model: Vocals strip controls 0..1, Other strip acts as Accompaniment (1..2).
        if (stem == SGSingStemVocals) {
            SGSetSingLevel(value);
        } else if (stem == SGSingStemOther) {
            SGSetSingLevel(2.0f - value);
        }
        [self refresh];
        return;
    }
    if (stem == SGSingStemVocals) {
        SGSetSingLevel(value * 2.0f);
    } else {
        NSString *key = [self instrumentKeyForStem:stem];
        if (key) SGSetSingInstrument(key, value);
    }
    [self refresh];
}

#pragma mark - Stage Tab

- (UILabel *)makeSliderTitle:(NSString *)text {
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    l.textColor = [UIColor colorWithWhite:1 alpha:0.8];
    return l;
}

- (UILabel *)makeSliderValue {
    UILabel *l = [UILabel new];
    l.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    l.textColor = [UIColor colorWithWhite:1 alpha:0.68];
    l.textAlignment = NSTextAlignmentRight;
    return l;
}

- (UISlider *)makeSliderMin:(float)min max:(float)max action:(SEL)action {
    UISlider *s = [UISlider new];
    s.minimumValue = min;
    s.maximumValue = max;
    s.minimumTrackTintColor = SGRAccentColor() ?: UIColor.systemGreenColor;
    s.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.18];
    [s addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [s addTarget:self action:@selector(stageSliderTouchDown) forControlEvents:UIControlEventTouchDown];
    [s addTarget:self action:@selector(stageSliderTouchUp) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    return s;
}

- (void)buildStageTab {
    _stageScroll = [UIScrollView new];
    _stageScroll.showsVerticalScrollIndicator = NO;
    [self addSubview:_stageScroll];

    _stageContent = [UIView new];
    [_stageScroll addSubview:_stageContent];

    _stageSwitch = [UISwitch new];
    _stageSwitch.onTintColor = SGRAccentColor() ?: UIColor.systemGreenColor;
    _stageSwitch.accessibilityLabel = SGL(@"settings.stage.title", @"Stage");
    [_stageSwitch addTarget:self action:@selector(stageSwitchChanged) forControlEvents:UIControlEventValueChanged];
    [_stageContent addSubview:_stageSwitch];

    _stageStatus = [UILabel new];
    _stageStatus.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _stageStatus.textColor = [UIColor colorWithWhite:1 alpha:0.75];
    [_stageContent addSubview:_stageStatus];

    _stageReset = makeResetButton(self, @selector(resetStageTapped));
    [_stageContent addSubview:_stageReset];

    _stageHost = [UIView new];
    [_stageContent addSubview:_stageHost];

    _stageView = [[SGStageView alloc] initWithFrame:CGRectZero];
    _stageView.compactPlayerStyle = YES;
    _stageView.selectedPlace = _selectedPlace;
    __weak typeof(self) weakSelf = self;
    _stageView.onSelectPlace = ^(SGStagePlace place) {
        [weakSelf selectStagePlace:place];
    };
    _stageView.onSpotChanged = ^(SGStagePlace place, SGStageSpot spot) {
        [weakSelf selectStagePlace:place];
        [weakSelf syncStageSliders];
    };

    _partPicker = [[UISegmentedControl alloc] initWithItems:@[
        SGL(@"settings.stage.voice", @"Voice"),
        SGL(@"settings.karaoke.drums", @"Drums"),
        SGL(@"settings.karaoke.bass", @"Bass"),
        SGL(@"settings.karaoke.other", @"Other"),
    ]];
    _partPicker.selectedSegmentIndex = 0;
    [_partPicker addTarget:self action:@selector(partPickerChanged) forControlEvents:UIControlEventValueChanged];
    [_stageContent addSubview:_partPicker];

    _azLabel = [self makeSliderTitle:SGL(@"player.stage.azimuth", @"Azimuth")];
    _azValue = [self makeSliderValue];
    _azSlider = [self makeSliderMin:-90 max:90 action:@selector(azimuthChanged)];
    _radLabel = [self makeSliderTitle:SGL(@"player.stage.radius", @"Distance")];
    _radValue = [self makeSliderValue];
    _radSlider = [self makeSliderMin:SGStageNearest max:SGStageFarthest action:@selector(radiusChanged)];
    _sprLabel = [self makeSliderTitle:SGL(@"player.stage.spread", @"Spread")];
    _sprValue = [self makeSliderValue];
    _sprSlider = [self makeSliderMin:0 max:200 action:@selector(spreadChanged)];
    _levelLabel = [self makeSliderTitle:SGL(@"settings.audioeffects.ambient.level", @"Level")];
    _levelValue = [self makeSliderValue];
    _levelSlider = [self makeSliderMin:0 max:200 action:@selector(levelChanged)];
    _levelSlider.accessibilityLabel = _levelLabel.text;
    for (UIView *v in @[_azLabel, _azValue, _azSlider, _radLabel, _radValue, _radSlider, _sprLabel, _sprValue, _sprSlider, _levelLabel, _levelValue, _levelSlider]) {
        [_stageContent addSubview:v];
    }

    _seatHeader = [self makeSliderTitle:SGL(@"settings.stage.seat.title", @"Seat")];
    _seatChips = [SGRChipStripView new];
    [_seatChips setTitles:@[
        SGL(@"settings.stage.seat.custom", @"Custom"),
        SGL(@"settings.stage.seat.center", @"Center"),
        SGL(@"settings.stage.seat.front_row", @"Front Row"),
        SGL(@"settings.stage.seat.balcony", @"Balcony"),
        SGL(@"settings.stage.seat.on_stage", @"On Stage"),
    ]];
    _seatChips.onSelect = ^(NSInteger index) {
        SGApplyStageSeat((SGStageSeat)index);
        [weakSelf refresh];
    };

    _presetHeader = [self makeSliderTitle:SGL(@"settings.audioeffects.curve.presets", @"Presets")];
    _savePreset = [UIButton buttonWithType:UIButtonTypeSystem];
    [_savePreset setTitle:SGL(@"common.save", @"Save") forState:UIControlStateNormal];
    _savePreset.tintColor = UIColor.whiteColor;
    _savePreset.showsMenuAsPrimaryAction = YES;
    _presetChips = [SGRChipStripView new];
    _presetChips.onSelect = ^(NSInteger index) {
        typeof(self) strongSelf = weakSelf;
        if (strongSelf) SGApplyStagePreset(strongSelf->_presetSlots[index].integerValue);
    };

    _venueHeader = [self makeSliderTitle:SGL(@"settings.stage.venue", @"Venue")];
    _venueChips = [SGRChipStripView new];
    [_venueChips setTitles:@[
        SGL(@"common.off", @"Off"),
        SGL(@"settings.stage.voice_only", @"Voice only"),
        SGL(@"settings.stage.studio", @"Studio"),
        SGL(@"settings.stage.club", @"Club"),
        SGL(@"settings.stage.hall", @"Concert hall"),
        SGL(@"settings.stage.open_air", @"Open air"),
    ]];
    _venueChips.onSelect = ^(NSInteger index) {
        SGSetInt(SGKeyStageVenue, index);
        SGStageChanged();
        [weakSelf refresh];
    };
    for (UIView *v in @[_seatHeader, _seatChips, _presetHeader, _savePreset, _presetChips, _venueHeader, _venueChips]) {
        [_stageContent addSubview:v];
    }
}

- (void)stageSwitchChanged {
    SGSetStageOn(_stageSwitch.on);
    [self refresh];
}

- (void)resetStageTapped {
    SGStageResetAll();
    [self refresh];
}

- (void)stageSliderTouchDown { _trackingStageSlider = YES; }
- (void)stageSliderTouchUp {
    _trackingStageSlider = NO;
    [self syncStageSliders];
}

- (NSArray<NSNumber *> *)activeStagePlaces {
    BOOL apart = SGHidden(SGKeyStageBands) || SGStagePartsApart();
    return apart ? @[@(SGStageVoice), @(SGStageDrums), @(SGStageBass), @(SGStageOther)] : @[@(SGStageVoice), @(SGStageBand)];
}

- (void)selectStagePlace:(SGStagePlace)place {
    NSArray<NSNumber *> *places = [self activeStagePlaces];
    NSUInteger idx = [places indexOfObject:@(place)];
    if (idx == NSNotFound) {
        idx = 0;
        place = (SGStagePlace)places[0].integerValue;
    }
    _selectedPlace = place;
    _stageView.selectedPlace = place;
    if (_partPicker.selectedSegmentIndex != (NSInteger)idx) _partPicker.selectedSegmentIndex = (NSInteger)idx;
    [self syncStageSliders];
}

- (void)partPickerChanged {
    NSArray<NSNumber *> *places = [self activeStagePlaces];
    NSInteger idx = _partPicker.selectedSegmentIndex;
    if (idx < 0 || idx >= (NSInteger)places.count) return;
    _selectedPlace = (SGStagePlace)places[idx].integerValue;
    _stageView.selectedPlace = _selectedPlace;
    [self syncStageSliders];
}

- (void)azimuthChanged {
    SGStageSpot spot = SGStageSpotOf(_selectedPlace);
    spot.degrees = roundf(_azSlider.value);
    SGSetStageSpot(_selectedPlace, spot);
    [_stageView placeMarksAnimated:NO];
    [self syncStageSliders];
}

- (void)radiusChanged {
    SGStageSpot spot = SGStageSpotOf(_selectedPlace);
    spot.meters = roundf(_radSlider.value * 10.0f) / 10.0f;
    SGSetStageSpot(_selectedPlace, spot);
    [_stageView placeMarksAnimated:NO];
    [self syncStageSliders];
}

- (void)spreadChanged {
    float spread = roundf(_sprSlider.value / 5.0f) * 5.0f / 100.0f;
    SGSetStageSpread(_selectedPlace, spread);
    [self syncStageSliders];
}

- (void)levelChanged {
    SGSetStageGain(_selectedPlace, roundf(_levelSlider.value) / 100);
    [self syncStageSliders];
}

- (void)syncStageSliders {
    SGStageSpot spot = SGStageSpotOf(_selectedPlace);
    float spread = SGStageSpreadOf(_selectedPlace);
    float level = SGStageGainOf(_selectedPlace);
    if (!_trackingStageSlider) {
        _azSlider.value = spot.degrees;
        _radSlider.value = spot.meters;
        _sprSlider.value = spread * 100.0f;
        _levelSlider.value = level * 100;
    }
    long deg = lroundf(spot.degrees);
    _azValue.text = deg == 0 ? @"0°" : [NSString stringWithFormat:@"%s%ld°", deg > 0 ? "+" : "−", labs(deg)];
    _radValue.text = [NSString stringWithFormat:@"%.1f m", spot.meters];
    _sprValue.text = [NSString stringWithFormat:@"%.0f%%", spread * 100.0f];
    _levelSlider.accessibilityValue = _levelValue.text = [NSString stringWithFormat:@"%.0f%%", level * 100];
    NSInteger active = SGStageActivePreset();
    _seatChips.selectedIndex = active < 0 ? SGStageSeatNow() : -1;
    _presetChips.selectedIndex = active < 0 ? -1 : (NSInteger)[_presetSlots indexOfObject:@(active)];
}

- (void)syncPresets {
    NSMutableArray *slots = [NSMutableArray array], *names = [NSMutableArray array];
    for (NSInteger slot = 0; slot < kSGStageUserPresetCount; ++slot) {
        if (!SGStageHasPreset(slot)) continue;
        [slots addObject:@(slot)];
        [names addObject:SGStagePresetName(slot)];
    }
    if ([_presetSlots isEqual:slots] && [_presetNames isEqual:names]) return;
    _presetSlots = slots;
    _presetNames = names;
    _presetChips.hidden = !slots.count;
    [_presetChips setTitles:names];
    NSMutableArray *actions = [NSMutableArray array];
    NSMutableArray *deletions = [NSMutableArray array];
    for (NSInteger slot = 0; slot < kSGStageUserPresetCount; ++slot) {
        UIAction *save = [UIAction actionWithTitle:SGStagePresetName(slot) image:nil identifier:nil handler:^(UIAction *action) {
            SGSaveStagePreset(slot, nil);
        }];
        if (SGStageHasPreset(slot)) {
            save.attributes = UIMenuElementAttributesDestructive;
            UIAction *remove = [UIAction actionWithTitle:save.title image:nil identifier:nil handler:^(UIAction *action) {
                SGDeleteStagePreset(slot);
            }];
            remove.attributes = UIMenuElementAttributesDestructive;
            [deletions addObject:remove];
        }
        [actions addObject:save];
    }
    if (deletions.count) [actions addObject:[UIMenu menuWithTitle:SGL(@"common.delete", @"Delete") children:deletions]];
    _savePreset.menu = [UIMenu menuWithTitle:SGL(@"settings.stage.preset.save", @"Save current layout") children:actions];
}

#pragma mark - Refresh & Layout

- (void)refresh {
    if (self.window) [self syncTabVisibility];
    BOOL singOn = SGSingOn();
    BOOL apart = SGStagePartsApart();
    _singSwitch.on = singOn;
    _singStatus.text = SGSingStatusText();

    NSInteger solo = SGSingSoloStem();
    float vocalsLevel = SGSingLevel();
    _voiceOnlyBanner.hidden = apart;
    for (SGRStemFaderStrip *strip in _strips) {
        SGSingStem stem = strip.stem;
        if (!apart) {
            BOOL isVocals = stem == SGSingStemVocals;
            BOOL isAccomp = stem == SGSingStemOther;
            strip.hidden = !(isVocals || isAccomp);
            if (isVocals) {
                strip.titleLabel.text = SGL(@"player.mixer.vocals", @"Vocals");
                float v = fminf(1.0f, vocalsLevel);
                strip.fader.neutralValue = 1.0f;
                strip.fader.value = v;
                strip.fader.enabled = singOn;
                strip.fader.muted = SGSingStemMuted(SGSingStemVocals) || (solo >= 0 && solo != SGSingStemVocals);
                strip.percentLabel.text = [NSString stringWithFormat:@"%.0f%%", v * 100.0f];
                [strip setMuteActive:SGSingStemMuted(SGSingStemVocals) soloActive:solo == SGSingStemVocals];
            } else if (isAccomp) {
                strip.titleLabel.text = SGL(@"player.mixer.accompaniment", @"Backing");
                float v = vocalsLevel <= 1.0f ? 1.0f : fmaxf(0.0f, 2.0f - vocalsLevel);
                strip.fader.neutralValue = 1.0f;
                strip.fader.value = v;
                strip.fader.enabled = singOn;
                strip.fader.muted = (solo == SGSingStemVocals);
                strip.percentLabel.text = [NSString stringWithFormat:@"%.0f%%", v * 100.0f];
                [strip setMuteActive:NO soloActive:NO];
                strip.muteButton.hidden = YES;
                strip.soloButton.hidden = YES;
            }
            continue;
        }
        strip.hidden = NO;
        strip.muteButton.hidden = NO;
        strip.soloButton.hidden = NO;
        if (stem == SGSingStemOther) strip.titleLabel.text = SGL(@"settings.karaoke.other", @"Other");
        BOOL muted = SGSingStemMuted(stem);
        BOOL soloed = solo == stem;
        BOOL effectivelyMuted = muted || (solo >= 0 && !soloed);
        strip.fader.enabled = singOn;
        strip.fader.muted = effectivelyMuted;
        [strip setMuteActive:muted soloActive:soloed];
        if (stem == SGSingStemVocals) {
            strip.fader.neutralValue = 0.5f;
            strip.fader.value = vocalsLevel / 2.0f;
            strip.percentLabel.text = [NSString stringWithFormat:@"%.0f%%", vocalsLevel * 100.0f];
        } else {
            float g = SGSingInstrument([self instrumentKeyForStem:stem]);
            strip.fader.neutralValue = 1.0f;
            strip.fader.value = g;
            strip.percentLabel.text = [NSString stringWithFormat:@"%.0f%%", g * 100.0f];
        }
    }

    // Stage tab
    BOOL stageOn = SGStageOn();
    _stageSwitch.on = stageOn;
    _stageStatus.text = SGStageStatusText();
    BOOL stageApart = SGHidden(SGKeyStageBands) || apart;
    NSArray<NSString *> *partTitles = stageApart
        ? @[SGL(@"settings.stage.voice", @"Voice"), SGL(@"settings.karaoke.drums", @"Drums"), SGL(@"settings.karaoke.bass", @"Bass"), SGL(@"settings.karaoke.other", @"Other")]
        : @[SGL(@"settings.stage.voice", @"Voice"), SGL(@"settings.stage.band", @"Band")];
    if (_partPicker.numberOfSegments != partTitles.count) {
        [_partPicker removeAllSegments];
        for (NSUInteger i = 0; i < partTitles.count; i++) {
            [_partPicker insertSegmentWithTitle:partTitles[i] atIndex:i animated:NO];
        }
        [self selectStagePlace:SGStageVoice];
    }
    _azSlider.enabled = _radSlider.enabled = _sprSlider.enabled = _levelSlider.enabled = stageOn;
    _partPicker.enabled = stageOn;
    _savePreset.enabled = stageOn;
    _seatChips.userInteractionEnabled = _venueChips.userInteractionEnabled = _presetChips.userInteractionEnabled = stageOn;
    _seatChips.alpha = _venueChips.alpha = _presetChips.alpha = stageOn ? 1.0 : 0.45;
    [self syncPresets];
    _venueChips.selectedIndex = SGStageVenueNow();
    [self syncStageSliders];
    if (_stageMounted) [_stageView refresh];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat pad = 14;
    CGFloat innerW = MAX(0, w - 2 * pad);

    CGFloat tabH = ceil([_tabs sizeThatFits:CGSizeMake(innerW, CGFLOAT_MAX)].height);
    CGFloat topPad = h < 230 ? 4 : 8;
    CGFloat tabGap = h < 230 ? 6 : 10;
    _tabs.frame = CGRectMake(pad, topPad, innerW, tabH);
    CGFloat bodyY = CGRectGetMaxY(_tabs.frame) + tabGap;
    CGFloat bodyH = MAX(0, h - bodyY - topPad);

    // Mixer layout (scrollable on compact landscape phones, non-overlapping with voice-only banner)
    BOOL compactMixer = bodyH < 210;
    _mixerScroll.frame = CGRectMake(0, bodyY, w, bodyH);
    CGSize swSz = _singSwitch.intrinsicContentSize;
    CGSize rstSz = [_mixerReset sizeThatFits:CGSizeMake(innerW, 32)];
    CGFloat topBarH = MAX(swSz.height, ceil(rstSz.height));
    _singSwitch.frame = CGRectMake(pad, round((topBarH - swSz.height) / 2), swSz.width, swSz.height);
    _mixerReset.frame = CGRectMake(pad + innerW - ceil(rstSz.width), round((topBarH - ceil(rstSz.height)) / 2), ceil(rstSz.width), ceil(rstSz.height));
    CGFloat statusX = CGRectGetMaxX(_singSwitch.frame) + 10;
    _singStatus.frame = CGRectMake(statusX, 0, MAX(0, CGRectGetMinX(_mixerReset.frame) - statusX - 8), topBarH);

    CGFloat bannerH = 0;
    CGFloat bannerTextW = MAX(0, innerW - 24);
    CGFloat bannerLblH = 0;
    if (!_voiceOnlyBanner.hidden) {
        bannerLblH = ceil([_voiceOnlyLabel sizeThatFits:CGSizeMake(bannerTextW, CGFLOAT_MAX)].height);
        bannerH = 10 + bannerLblH + 4 + 26 + 8;
    }

    CGFloat stripsTop = topBarH + (compactMixer ? 6 : 12);
    CGFloat availStripsH = bodyH - stripsTop - (bannerH > 0 ? bannerH + 10 : 0);
    CGFloat stripsH = MAX(compactMixer ? 96 : 120, availStripsH);
    NSMutableArray<SGRStemFaderStrip *> *visible = [NSMutableArray array];
    for (SGRStemFaderStrip *s in _strips) if (!s.hidden) [visible addObject:s];
    if (visible.count) {
        CGFloat gap = visible.count <= 2 ? 20 : 6;
        CGFloat stripW = floor((innerW - gap * (visible.count - 1)) / visible.count);
        if (visible.count == 2) stripW = MIN(stripW, 110);
        CGFloat totalW = stripW * visible.count + gap * (visible.count - 1);
        CGFloat startX = pad + floor((innerW - totalW) / 2);
        for (NSUInteger i = 0; i < visible.count; i++) {
            visible[i].frame = CGRectMake(startX + i * (stripW + gap), stripsTop, stripW, stripsH);
        }
    }

    CGFloat mixerContentH = stripsTop + stripsH;
    if (!_voiceOnlyBanner.hidden) {
        CGFloat bannerY = mixerContentH + 10;
        _voiceOnlyBanner.frame = CGRectMake(pad, bannerY, innerW, bannerH);
        _voiceOnlyLabel.frame = CGRectMake(12, 10, bannerTextW, bannerLblH);
        _voiceOnlyButton.frame = CGRectMake(12, 10 + bannerLblH + 4, bannerTextW, 26);
        mixerContentH = bannerY + bannerH + 4;
    }
    _mixerContainer.frame = CGRectMake(0, 0, w, MAX(bodyH, mixerContentH));
    _mixerScroll.contentSize = CGSizeMake(w, mixerContentH);

    // Stage layout
    _stageScroll.frame = CGRectMake(0, bodyY, w, bodyH);
    CGFloat y = 0;
    CGSize stSwSz = _stageSwitch.intrinsicContentSize;
    CGSize stRstSz = [_stageReset sizeThatFits:CGSizeMake(innerW, 32)];
    CGFloat stTopH = MAX(stSwSz.height, stRstSz.height);
    _stageSwitch.frame = CGRectMake(pad, y + round((stTopH - stSwSz.height) / 2), stSwSz.width, stSwSz.height);
    _stageReset.frame = CGRectMake(pad + innerW - ceil(stRstSz.width), y + round((stTopH - ceil(stRstSz.height)) / 2), ceil(stRstSz.width), ceil(stRstSz.height));
    CGFloat stStatusX = CGRectGetMaxX(_stageSwitch.frame) + 10;
    _stageStatus.frame = CGRectMake(stStatusX, y, MAX(0, CGRectGetMinX(_stageReset.frame) - stStatusX - 8), stTopH);
    y += stTopH + 8;

    CGFloat stageH = ceil([_stageView sizeThatFits:CGSizeMake(innerW, CGFLOAT_MAX)].height);
    _stageHost.frame = CGRectMake(pad, y, innerW, stageH);
    _stageView.frame = _stageHost.bounds;
    y += stageH + 8;

    CGFloat pickerH = ceil([_partPicker sizeThatFits:CGSizeMake(innerW, CGFLOAT_MAX)].height);
    _partPicker.frame = CGRectMake(pad, y, innerW, pickerH);
    y += pickerH + 10;

    NSArray<NSArray *> *sliderRows = @[
        @[_levelLabel, _levelValue, _levelSlider],
        @[_azLabel, _azValue, _azSlider],
        @[_radLabel, _radValue, _radSlider],
        @[_sprLabel, _sprValue, _sprSlider],
    ];
    for (NSArray *row in sliderRows) {
        UILabel *lbl = row[0], *val = row[1];
        UISlider *sl = row[2];
        lbl.frame = CGRectMake(pad, y, innerW * 0.6, 16);
        val.frame = CGRectMake(pad + innerW * 0.6, y, innerW * 0.4, 16);
        y += 18;
        sl.frame = CGRectMake(pad, y, innerW, 28);
        y += 32;
    }

    _seatHeader.frame = CGRectMake(pad, y, innerW, 16);
    y += 20;
    _seatChips.frame = CGRectMake(pad, y, innerW, 32);
    y += 40;

    CGFloat saveWidth = MAX(44, ceil(_savePreset.intrinsicContentSize.width) + 12);
    _presetHeader.frame = CGRectMake(pad, y, innerW - saveWidth, 44);
    _savePreset.frame = CGRectMake(pad + innerW - saveWidth, y, saveWidth, 44);
    y += 44;
    if (!_presetChips.hidden) {
        _presetChips.frame = CGRectMake(pad, y, innerW, 32);
        y += 40;
    }

    _venueHeader.frame = CGRectMake(pad, y, innerW, 16);
    y += 20;
    _venueChips.frame = CGRectMake(pad, y, innerW, 32);
    y += 40;

    _stageContent.frame = CGRectMake(0, 0, w, y);
    _stageScroll.contentSize = CGSizeMake(w, y);
}

@end

#pragma mark - Sheet & Popover Presentation

@interface SGRSingStageController : UIViewController
@property (nonatomic, readonly) SGRPlayerSingStagePanelView *panel;
@end

@implementation SGRSingStageController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"player.mixer.title", @"Mixer & Stage");
    if (@available(iOS 26.0, *)) self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    else self.view.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.95];
    _panel = [SGRPlayerSingStagePanelView new];
    __weak typeof(self) weakSelf = self;
    _panel.onOpenKaraokeSettings = ^{
        UIViewController *settings = SGSingSettingsPage();
        [weakSelf.navigationController pushViewController:settings animated:YES];
    };
    [self.view addSubview:_panel];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets safe = self.view.safeAreaInsets;
    _panel.frame = CGRectMake(0, safe.top, self.view.bounds.size.width, self.view.bounds.size.height - safe.top - safe.bottom);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_panel refresh];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        [_panel teardown];
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed || !self.view.window) {
        [_panel teardown];
    }
}

- (BOOL)accessibilityPerformEscape {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
    return YES;
}

@end

static __weak UINavigationController *sg_singSheet;

@interface SGRSingStageNavigation : UINavigationController <UISheetPresentationControllerDelegate, UIPopoverPresentationControllerDelegate>
@end

@implementation SGRSingStageNavigation {
    UIControl *_shield;
}

- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller {
    return UIModalPresentationNone;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    UIView *container = self.presentationController.containerView;
    if (self.popoverPresentationController || _shield || !container) return;
    _shield = [[UIControl alloc] initWithFrame:container.bounds];
    _shield.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_shield addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [container insertSubview:_shield atIndex:0];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if (sg_singSheet == self) sg_singSheet = nil;
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed && sg_singSheet == self) sg_singSheet = nil;
}

@end

static UIViewController *ownerController(UIView *source) {
    UIResponder *responder = source;
    while (responder && ![responder isKindOfClass:UIViewController.class]) responder = responder.nextResponder;
    return (UIViewController *)responder;
}

static UIViewController *presenterController(UIView *source) {
    UIViewController *host = nil;
    for (UIViewController *candidate = source.window.rootViewController; candidate; candidate = candidate.presentedViewController) {
        if ([source isDescendantOfView:candidate.viewIfLoaded]) host = candidate;
    }
    return host;
}

dispatch_block_t SGRPlayerSingStagePresentation(UIView *anchor, BOOL (^isCurrent)(UIView *)) {
    __weak UIView *source = anchor;
    __weak UIWindow *window = anchor.window;
    __weak UIViewController *player = ownerController(anchor), *original = presenterController(anchor);
    return ^{
        if (sg_singSheet || !window || !player || !original) return;
        SGRSingStageController *vc = [SGRSingStageController new];
        SGRSingStageNavigation *nav = [[SGRSingStageNavigation alloc] initWithRootViewController:vc];
        __weak SGRSingStageNavigation *weakNav = nav;
        vc.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
            primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weakNav dismissViewControllerAnimated:YES completion:nil]; }]];
        BOOL popover = SGRIsLandscapePlayer(window) || window.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPad ||
                       window.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact;
        nav.modalPresentationStyle = popover ? UIModalPresentationPopover : UIModalPresentationPageSheet;
        SGPresentDark(nav);
        if (popover) {
            nav.preferredContentSize = CGSizeMake(360, MIN(560, window.bounds.size.height * 0.85));
            nav.popoverPresentationController.sourceView = source;
            nav.popoverPresentationController.sourceRect = source.bounds;
            nav.popoverPresentationController.delegate = nav;
        } else {
            UISheetPresentationController *sheet = nav.sheetPresentationController;
            sheet.delegate = nav;
            NSString *underCover = @"underCover";
            UISheetPresentationControllerDetent *detent = [UISheetPresentationControllerDetent customDetentWithIdentifier:underCover
                resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
                    CGFloat most = context.maximumDetentValue;
                    CGRect area = SGRPlayerArtworkAreaIn(window);
                    CGFloat height = CGRectIsNull(area) ? most * 0.58 :
                        window.bounds.size.height - CGRectGetMaxY(area) - window.safeAreaInsets.bottom - 12;
                    return MIN(MAX(height, 340), most * 0.68);
                }];
            sheet.detents = @[detent, UISheetPresentationControllerDetent.largeDetent];
            sheet.selectedDetentIdentifier = underCover;
            sheet.largestUndimmedDetentIdentifier = underCover;
            sheet.prefersGrabberVisible = YES;
        }
        sg_singSheet = nav;
        __block NSUInteger attempts = 0;
        __block dispatch_block_t present;
        present = ^{
            UIViewController *from = original;
            BOOL valid = from && source.window && source.window == window && (!isCurrent || isCurrent(source)) && ownerController(source) == player &&
                player && presenterController(source) == from && !player.isBeingDismissed && !from.isBeingDismissed &&
                !SGRPlayerClosePending() && (!SGRPlayerField() || SGRPlayerIsVisible());
            if (valid && (!from.presentedViewController || from.presentedViewController.isBeingDismissed)) {
                if (!from.isBeingPresented && !from.transitionCoordinator && !from.presentedViewController) {
                    [from presentViewController:nav animated:YES completion:nil];
                    present = nil;
                    return;
                }
                if (++attempts < 20) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_main_queue(), present);
                    return;
                }
            }
            sg_singSheet = nil;
            present = nil;
        };
        dispatch_async(dispatch_get_main_queue(), present);
    };
}

void SGRPlayerShowSingStagePanel(UIView *anchor) {
    dispatch_block_t present = SGRPlayerSingStagePresentation(anchor, nil);
    if (present) present();
}

NSString *SGRPlayerSingStageMenuSubtitle(void) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (SGSingOn()) [parts addObject:SGL(@"settings.karaoke.title", @"Karaoke")];
    if (SGStageOn()) [parts addObject:SGL(@"settings.stage.title", @"Stage")];
    return parts.count ? [parts componentsJoinedByString:@" · "] : SGL(@"common.off", @"Off");
}
