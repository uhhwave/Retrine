// The Audio effects page. It is not an SGModPage: its sliders store as they move, its cards open out
// into their controls as their switches go on, and its status line and the effects' errors come and go
// while it is open, none of which a page of fixed rows does.
#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGSettingsIndex.h"
#import "Settings/SGPageStyle.h"
#import "AudioEffectsPage.h"
#import "AudioEffectsPresets.h"
#import "SGDSPCurveView.h"

typedef NS_ENUM(NSInteger, SGDSPRowKind) {
    SGDSPRowSlider,   // a number, stored as the slider moves
    SGDSPRowChoice,   // one of a list of names, stored as its index
    SGDSPRowPage,     // a page of its own, its value beside the chevron
    SGDSPRowCurve,    // the equalizer's or the compressor's gains
};

@interface SGDSPRow : NSObject
@property (nonatomic) SGDSPRowKind kind;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *unit;
@property (nonatomic, copy) NSArray<NSString *> *names;   // a choice's, or what a slider's steps read as
@property (nonatomic) double scale;                        // what a slider's stored number is shown times
@property (nonatomic, copy) NSString *(^value)(void);
@property (nonatomic, copy) UIViewController *(^page)(void);
@end

@implementation SGDSPRow
@end

// An effect's card: the switch at its head and the rows it opens out into while the switch is on.
@interface SGDSPEffect : NSObject
@property (nonatomic, copy) NSString *key;   // the switch; nil for output control, which follows Effects
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSArray<SGDSPRow *> *rows;
@end

@implementation SGDSPEffect
@end

#pragma mark - the effects

static SGDSPRow *row(SGDSPRowKind kind, NSString *title, NSString *key) {
    SGDSPRow *row = [SGDSPRow new];
    row.kind = kind;
    row.title = title;
    row.key = key;
    row.scale = 1;
    return row;
}

static SGDSPRow *slider(NSString *title, NSString *key, NSString *unit) {
    SGDSPRow *r = row(SGDSPRowSlider, title, key);
    r.unit = unit;
    return r;
}

static SGDSPRow *choice(NSString *title, NSString *key, NSArray<NSString *> *names) {
    SGDSPRow *r = row(SGDSPRowChoice, title, key);
    r.names = names;
    return r;
}

static SGDSPRow *pageRow(NSString *title, NSString *(^value)(void), UIViewController *(^page)(void)) {
    SGDSPRow *r = row(SGDSPRowPage, title, nil);
    r.value = value;
    r.page = page;
    return r;
}

static SGDSPRow *fileRow(NSString *title, SGDSPFileKind kind) {
    return pageRow(title, ^NSString *{ return SGDSPChosenFile(kind); }, ^UIViewController *{ return SGDSPLibraryPage(kind); });
}

static SGDSPEffect *effect(NSString *key, NSString *title, NSString *subtitle, NSArray<SGDSPRow *> *rows) {
    SGDSPEffect *e = [SGDSPEffect new];
    e.key = key;
    e.title = title;
    e.subtitle = subtitle;
    e.rows = rows;
    return e;
}

// The response's points, or Flat when every gain is zero, the way the stored text reads before anything is pasted.
static NSString *graphicEqSummary(void) {
    NSString *text = SGDSPString(SGKeyDSPGraphicEqNodes);
    NSRange colon = [text rangeOfString:@":"];
    if (colon.location != NSNotFound) text = [text substringFromIndex:colon.location + 1];
    NSUInteger points = 0;
    BOOL flat = YES;
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    for (NSString *pair in [text componentsSeparatedByString:@";"]) {
        NSArray<NSString *> *parts = [[pair stringByTrimmingCharactersInSet:space] componentsSeparatedByCharactersInSet:space];
        parts = [parts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
        if (parts.count != 2) continue;
        points++;
        flat &= parts[1].doubleValue == 0;
    }
    return flat ? SGL(@"settings.audioeffects.eq.flat", @"Flat") : [NSString stringWithFormat:SGL(@"settings.audioeffects.eq.points.format", @"%lu points"), (unsigned long)points];
}

// The effects' cards. The engine runs them in an order of its own (SGDSPEngine.m).
static NSArray<SGDSPEffect *> *effects(void) {
    // Stored as 0 to 100 around 50, shown as the side's level, 100% leaving it as it is.
    SGDSPRow *width = slider(SGL(@"settings.audioeffects.width.title", @"Width"), SGKeyDSPStereoWideLevel, @"%");
    width.scale = 2;
    return @[
        effect(nil, SGL(@"settings.audioeffects.outputcontrol.title", @"Output control"), SGL(@"settings.audioeffects.outputcontrol.note", @"Gain, balance and limiter apply while Effects is on. Balance and the preset belong to the current output."), @[
            slider(SGL(@"settings.audioeffects.postgain.title", @"Post gain"), SGKeyDSPPostGain, SGL(@"settings.audioeffects.unit.db", @" dB")),
            slider(SGL(@"settings.audioeffects.limiterthreshold.title", @"Limiter threshold"), SGKeyDSPLimiterThreshold, SGL(@"settings.audioeffects.unit.db", @" dB")),
            slider(SGL(@"settings.audioeffects.limiterrelease.title", @"Limiter release"), SGKeyDSPLimiterRelease, SGL(@"settings.audioeffects.unit.ms", @" ms")),
            slider(SGL(@"settings.audioeffects.balance.title", @"Balance"), SGKeyAudioOutputBalance, nil),
        ]),
        effect(SGKeyDSPCompander, SGL(@"settings.audioeffects.compander.title", @"Multiband compander"), SGL(@"settings.audioeffects.compander.subtitle", @"Evens out or livens up the dynamics"), @[
            row(SGDSPRowCurve, nil, SGKeyDSPCompanderGains),
            slider(SGL(@"settings.audioeffects.release.title", @"Release"), SGKeyDSPCompanderTime, SGL(@"settings.audioeffects.unit.s", @" s")),
        ]),
        effect(SGKeyDSPBass, SGL(@"settings.audioeffects.bassboost.title", @"Bass boost"), SGL(@"settings.audioeffects.bassboost.subtitle", @"Lifts the low end"), @[
            slider(SGL(@"settings.audioeffects.maximumgain.title", @"Maximum gain"), SGKeyDSPBassGain, SGL(@"settings.audioeffects.unit.db", @" dB")),
        ]),
        effect(SGKeyDSPEqualizer, SGL(@"settings.audioeffects.equalizer.title", @"Equalizer"), SGL(@"settings.audioeffects.equalizer.subtitle", @"15 bands, with presets"), @[
            row(SGDSPRowCurve, nil, SGKeyDSPEqualizerGains),
        ]),
        effect(SGKeyDSPGraphicEq, SGL(@"settings.audioeffects.graphiceq.title", @"Graphic EQ"), SGL(@"settings.audioeffects.graphiceq.subtitle", @"Any curve, like AutoEq's corrections"), @[
            pageRow(SGL(@"settings.audioeffects.response.title", @"Response"), ^NSString *{ return graphicEqSummary(); }, ^UIViewController *{ return SGDSPGraphicEqPage(); }),
        ]),
        effect(SGKeyDSPConvolver, SGL(@"settings.audioeffects.convolver.title", @"Convolver"), SGL(@"settings.audioeffects.convolver.subtitle", @"Recorded rooms and speakers"), @[
            fileRow(SGL(@"settings.audioeffects.impulseresponse.title", @"Impulse response"), SGDSPFileImpulseResponse),
            choice(SGL(@"settings.audioeffects.optimization.title", @"Optimization"), SGKeyDSPConvolverMode, SGDSPConvolverModeNames()),
        ]),
        effect(SGKeyDSPDDC, SGL(@"settings.audioeffects.viperddc.title", @"ViPER DDC"), SGL(@"settings.audioeffects.viperddc.subtitle", @"Headphone correction files"), @[
            fileRow(SGL(@"settings.audioeffects.ddcfile.title", @"DDC file"), SGDSPFileDDC),
        ]),
        effect(SGKeyDSPLiveprog, SGL(@"settings.audioeffects.liveprog.title", @"Liveprog"), SGL(@"settings.audioeffects.liveprog.subtitle", @"Effects written as EEL scripts"), @[
            fileRow(SGL(@"settings.audioeffects.script.title", @"Script"), SGDSPFileLiveprog),
        ]),
        effect(SGKeyDSPReverb, SGL(@"settings.audioeffects.reverb.title", @"Reverb"), SGL(@"settings.audioeffects.reverb.subtitle", @"A room around the music"), @[
            choice(SGL(@"settings.audioeffects.room.title", @"Room"), SGKeyDSPReverbPreset, SGDSPReverbPresetNames()),
            slider(SGL(@"settings.audioeffects.amount.title", @"Amount"), SGKeyDSPReverbAmount, @"%"),
        ]),
        effect(SGKeyDSPStereoWide, SGL(@"settings.audioeffects.stereowidening.title", @"Stereo widening"), SGL(@"settings.audioeffects.stereowidening.subtitle", @"A wider or narrower stereo image"), @[
            width,
        ]),
        effect(SGKeyDSPCrossfeed, SGL(@"settings.audioeffects.crossfeed.title", @"Crossfeed"), SGL(@"settings.audioeffects.crossfeed.subtitle", @"Softer stereo on headphones"), @[
            choice(SGL(@"settings.audioeffects.preset.title", @"Preset"), SGKeyDSPCrossfeedMode, SGDSPCrossfeedModeNames()),
        ]),
        effect(SGKeyDSPTube, SGL(@"settings.audioeffects.analogmodeling.title", @"Analog modeling"), SGL(@"settings.audioeffects.analogmodeling.subtitle", @"Tube amplifier warmth"), @[
            slider(SGL(@"settings.audioeffects.drive.title", @"Drive"), SGKeyDSPTubeDrive, SGL(@"settings.audioeffects.unit.db", @" dB")),
        ]),
        effect(SGKeyDSPAmbient, SGL(@"settings.audioeffects.ambient.title", @"Ambient sound"), SGL(@"settings.audioeffects.ambient.subtitle", @"Rain, waves, wind or noise under the music"), @[
            choice(SGL(@"settings.audioeffects.ambient.sound", @"Sound"), SGKeyDSPAmbientSound, SGDSPAmbientSoundNames()),
            slider(SGL(@"settings.audioeffects.ambient.level", @"Level"), SGKeyDSPAmbientLevel, @"%"),
        ]),
    ];
}

NSString *SGDSPSummary(void) {
    if (!SGDSPSwitch(SGKeyDSP)) return SGL(@"common.off", @"Off");
    NSUInteger on = 0;
    for (SGDSPEffect *e in effects()) on += e.key && SGDSPSwitch(e.key);
    if (!on) return SGL(@"common.on", @"On");
    return on == 1 ? SGL(@"settings.audioeffects.effects.one", @"1 effect") : [NSString stringWithFormat:SGL(@"settings.audioeffects.effects.count", @"%lu effects"), (unsigned long)on];
}

#pragma mark - numbers

// On the step's grid (every range starts on it), without the float noise of getting there.
static double snapped(NSString *key, double value) {
    SGDSPRange range = SGDSPRangeFor(key);
    if (range.step > 0) value = round(round(value / range.step) * range.step * 1e6) / 1e6;
    return MAX(range.min, MIN(range.max, value));
}

// "−3.5 dB", "+2 dB", "60 ms", "0.22 s", "60%": the step's decimals unless the number is whole, a sign
// where the range runs both ways, and a real minus.
static NSString *numberText(SGDSPRow *row, double value) {
    if ([row.key isEqualToString:SGKeyAudioOutputBalance]) {
        if (!value) return SGL(@"settings.audioeffects.balance.center", @"Center");
        return value < 0 ? [NSString stringWithFormat:SGL(@"settings.audioeffects.balance.left", @"Left %.0f%%"), -value]
                         : [NSString stringWithFormat:SGL(@"settings.audioeffects.balance.right", @"Right %.0f%%"), value];
    }
    SGDSPRange range = SGDSPRangeFor(row.key);
    double step = range.step * row.scale;
    value *= row.scale;
    int decimals = step >= 1 ? 0 : step >= 0.1 ? 1 : 2;
    if (fabs(value - round(value)) < 1e-6) decimals = 0;
    NSString *number = [NSString localizedStringWithFormat:@"%.*f", decimals, fabs(value)];
    NSString *sign = value == 0 ? @"" : value < 0 ? @"−" : range.min < 0 && range.max > 0 ? @"+" : @"";
    // Seconds are written out in some languages' own letters; the other units are the same symbols in all but Russian's.
    if ([row.unit isEqualToString:@" s"]) return [NSString stringWithFormat:SGL(@"settings.audioeffects.unit.seconds", @"%@ s"), [sign stringByAppendingString:number]];
    return [NSString stringWithFormat:@"%@%@%@", sign, number, row.unit ?: @""];
}

#pragma mark - the slider row

// A step at a time for VoiceOver, or a twentieth of the range where the steps are too fine to swipe through.
@interface SGDSPSlider : UISlider
@property (nonatomic) float spokenStep;
@end

@implementation SGDSPSlider

- (void)accessibilityIncrement {
    self.value += self.spokenStep;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (void)accessibilityDecrement {
    self.value -= self.spokenStep;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

@end

// The title and the value over a slider in the accent color, storing each step as the thumb reaches it.
@interface SGDSPSliderCell : UITableViewCell
- (void)showRow:(SGDSPRow *)row;
- (void)showWaiting:(BOOL)waiting;
@end

@implementation SGDSPSliderCell {
    SGDSPRow *_row;
    UILabel *_title, *_value;
    SGDSPSlider *_slider;
    UIView *_neutral;
    UILabel *_output;
    UIButton *_center;
    NSString *_outputUID;
    double _shown;
    BOOL _detents;   // few enough steps that the thumb jumps between them as it is dragged
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier])) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _title = [UILabel new];
    _title.isAccessibilityElement = NO;
    _value = [UILabel new];
    _value.textAlignment = NSTextAlignmentRight;
    _value.isAccessibilityElement = NO;
    _slider = [SGDSPSlider new];
    [_slider addTarget:self action:@selector(moved) forControlEvents:UIControlEventValueChanged];
    [_slider addTarget:self action:@selector(released) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    CGFloat diameter = 4;
    _neutral = [[UIView alloc] initWithFrame:CGRectMake(0, 0, diameter, diameter)];
    _neutral.layer.cornerRadius = diameter / 2;
    _neutral.userInteractionEnabled = NO;
    for (UIView *view in @[_title, _value, _slider, _neutral]) [self.contentView addSubview:view];
    SGSeparatorFrom(self, 16);
    if ([identifier isEqualToString:SGKeyAudioOutputBalance]) {
        _slider.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
        _output = [UILabel new];
        _output.isAccessibilityElement = NO;
        [self.contentView addSubview:_output];
        _center = [UIButton buttonWithType:UIButtonTypeSystem];
        [_center setImage:[UIImage systemImageNamed:@"arrow.counterclockwise"] forState:UIControlStateNormal];
        _center.accessibilityLabel = SGL(@"settings.audioeffects.balance.reset", @"Center balance");
        [_center addTarget:self action:@selector(centerBalance) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_center];
    }
    return self;
}

- (void)showRow:(SGDSPRow *)row {
    _row = row;
    _title.textColor = SGPagePrimary();
    _value.textColor = _output.textColor = SGGrey();
    _slider.maximumTrackTintColor = SGPageTrack();
    SGDSPRange range = SGDSPRangeFor(row.key);
    NSInteger count = range.step > 0 ? (NSInteger)lround((range.max - range.min) / range.step) : 0;
    _detents = count > 0 && count <= 24;
    _title.font = SGTitleFont();
    _value.font = SGMonospacedDigitsFont(SGTitleFont());
    _title.text = row.title;
    _neutral.backgroundColor = SGGrey();
    _neutral.hidden = range.fallback <= range.min || range.fallback >= range.max;
    _slider.minimumTrackTintColor = SGAccentFill();
    _slider.minimumValue = (float)range.min;
    _slider.maximumValue = (float)range.max;
    _slider.spokenStep = (float)(count > 0 && count <= 40 ? range.step : snapped(row.key, range.min + (range.max - range.min) / 20) - range.min);
    _shown = SGDSPNumber(row.key);
    _slider.value = (float)_shown;
    _slider.accessibilityLabel = row.title;
    if (_center) {
        _outputUID = SGAutoEqOutputUID();
        _output.text = SGAutoEqOutputName();
        _output.font = SGSubtitleFont();
        _slider.enabled = _outputUID.length > 0;
        if (_output.text.length) _slider.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", row.title, _output.text];
        _center.tintColor = SGAccentMark();
    }
    [self showValue];
}

- (void)showWaiting:(BOOL)waiting {
    self.contentView.alpha = waiting ? SGWaitingAlpha : 1;
    _slider.enabled = !waiting && (!_center || _outputUID.length);
    _center.enabled = _slider.enabled && _shown != 0;
    _slider.accessibilityHint = waiting ? SGL(@"settings.audioeffects.outputcontrol.requires", @"Turn on Effects first.") : nil;
}

- (void)showValue {
    _value.text = numberText(_row, _shown);
    _slider.accessibilityValue = _value.text;
    _center.enabled = _shown != 0;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.contentView.bounds.size.width, side = 16;
    CGFloat y = SGLayOutSliderText(_title, _value, _output, side, 12, width - 2 * side);
    CGFloat buttonWidth = _center ? 44 : 0;
    _slider.frame = CGRectMake(side, y + 6, width - 2 * side - buttonWidth, 28);
    _center.frame = CGRectMake(width - side - buttonWidth, y - 2, buttonWidth, 44);
    if (!_neutral.hidden) {
        CGRect bounds = _slider.bounds;
        CGRect thumb = [_slider thumbRectForBounds:bounds trackRect:[_slider trackRectForBounds:bounds] value:(float)SGDSPRangeFor(_row.key).fallback];
        _neutral.center = CGPointMake(side + CGRectGetMidX(thumb), CGRectGetMaxY(_slider.frame) + _neutral.bounds.size.height / 2);
    }
}

- (void)centerBalance {
    _slider.value = 0;
    [self moved];
}

- (void)moved {
    double value = snapped(_row.key, _slider.value);
    if (_center && ![_outputUID isEqualToString:SGAutoEqOutputUID()]) return;
    if (_center && fabs(value) <= 3) {
        value = 0;
        if (_shown != 0) [[[UISelectionFeedbackGenerator alloc] init] selectionChanged];
    }
    if (_detents || (_center && !value)) _slider.value = (float)value;
    if (value == _shown) return;
    _shown = value;
    if (_center) SGDSPSetOutputBalance(_outputUID, value);
    else SGDSPSetNumber(_row.key, value);
    [self showValue];
}

- (void)released {
    [_slider setValue:(float)_shown animated:YES];
}

@end

#pragma mark - the curve row

@interface SGDSPCurveCell : UITableViewCell
@property (nonatomic, strong) SGDSPCurveView *curve;
@end

@implementation SGDSPCurveCell
- (void)layoutSubviews {
    [super layoutSubviews];
    self.curve.frame = self.contentView.bounds;
}
@end

#pragma mark - the page

static NSString *statusLine(void) {
    return SGDSPSwitch(SGKeyDSP) ? SGDSPStatus() : nil;
}

@interface SGDSPPage : SGPage <SGSettingsSearchPages>
@end

@implementation SGDSPPage {
    NSArray<SGDSPEffect *> *_effects;
    NSMutableSet<NSString *> *_open;                          // the effects showing their rows
    NSMutableDictionary<NSString *, NSString *> *_errors;     // the errors showing, by switch key
    UIView *_intro;
    UIView *_credits;
    UITextView *_creditsText;
    NSString *_outputUID;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.audioeffects.title", @"Audio effects");
    _effects = effects();
    _open = [NSMutableSet set];
    _errors = [NSMutableDictionary dictionary];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _intro = SGNote(SGL(@"settings.audioeffects.intro", @"Changes apply straight away."));
    self.tableView.tableHeaderView = _intro;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(outputsChanged:) name:SGAutoEqOutputsChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(outputsChanged:) name:SGDSPTrackPresetsChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(buildCredits) name:SGPageThemeDidChange object:nil];
    [self buildCredits];
}

// The libraries two of the effects run on, in the gray of a note with the names as links.
- (void)buildCredits {
    NSDictionary *grey = @{NSFontAttributeName: SGSubtitleFont(), NSForegroundColorAttributeName: SGGrey()};
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:SGL(@"settings.audioeffects.credits.crossfeedis", @"Crossfeed is ") attributes:grey];
    NSArray<NSArray<NSString *> *> *parts = @[
        @[@"libbs2b", @"https://github.com/alexmarsev/libbs2b"], @[SGL(@"settings.audioeffects.credits.mikhaylov", @" by Boris Mikhaylov. Liveprog runs on "), @""],
        @[@"EEL2", @"https://github.com/justinfrankel/WDL"], @[SGL(@"settings.audioeffects.credits.wdl", @", from Cockos' WDL."), @""],
    ];
    for (NSArray<NSString *> *part in parts) {
        NSMutableDictionary *attributes = [grey mutableCopy];
        if (part[1].length) attributes[NSLinkAttributeName] = [NSURL URLWithString:part[1]];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:part[0] attributes:attributes]];
    }
    _creditsText = [UITextView new];
    _creditsText.attributedText = text;
    _creditsText.editable = NO;
    _creditsText.scrollEnabled = NO;
    _creditsText.backgroundColor = UIColor.clearColor;
    _creditsText.textContainerInset = UIEdgeInsetsZero;
    _creditsText.textContainer.lineFragmentPadding = 0;
    _creditsText.linkTextAttributes = @{NSForegroundColorAttributeName: SGPagePrimary()};
    _credits = [UIView new];
    [_credits addSubview:_creditsText];
    self.tableView.tableFooterView = _credits;
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    SGFitNote(self.tableView, _intro, 24, 0);
    // SGFitNote's way, for a text view rather than a label.
    UITableView *table = self.tableView;
    CGFloat inset = table.layoutMargins.left + 16, width = table.bounds.size.width - inset - table.layoutMargins.right - 16;
    CGFloat height = ceil([_creditsText sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    _creditsText.frame = CGRectMake(inset, 8, width, height);
    CGSize size = CGSizeMake(table.bounds.size.width, 8 + height + 24);
    if (CGSizeEqualToSize(_credits.bounds.size, size)) return;
    _credits.frame = (CGRect){_credits.frame.origin, size};
    table.tableFooterView = _credits;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // A choice, a file or the GraphicEQ text may have changed on the page this one opened.
    [self readState];
    [self.tableView reloadData];
    self.refreshSelector = @selector(tick);
}

- (void)outputsChanged:(NSNotification *)note {
    NSString *uid = SGAutoEqOutputUID();
    if ([note.name isEqual:SGAutoEqOutputsChangedNotification] && (_outputUID == uid || [_outputUID isEqualToString:uid])) return;
    [self readState];
    [self.tableView reloadData];
}

- (void)readState {
    _outputUID = SGAutoEqOutputUID();
    [_open removeAllObjects];
    [_errors removeAllObjects];
    for (SGDSPEffect *e in _effects) {
        if (!e.key || SGDSPSwitch(e.key)) [_open addObject:e.key ?: @""];
        if (e.key && SGDSPSwitch(e.key)) _errors[e.key] = SGDSPError(e.key);
    }
}

#pragma mark - rows

// Section 0 is the effects' switch and subpages, then a card per effect, then the reset.
- (SGDSPEffect *)effectIn:(NSInteger)section {
    return section >= 1 && section <= (NSInteger)_effects.count ? _effects[(NSUInteger)section - 1] : nil;
}

- (BOOL)isOpen:(SGDSPEffect *)e {
    return [_open containsObject:e.key ?: @""];
}

- (NSInteger)rowCountOf:(SGDSPEffect *)e {
    if (![self isOpen:e]) return 1;
    return (e.key ? 1 : 0) + (NSInteger)e.rows.count + (e.key && _errors[e.key] ? 1 : 0);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return (NSInteger)_effects.count + 2;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    SGDSPEffect *e = [self effectIn:section];
    return e ? [self rowCountOf:e] : section == 0 ? 1 + (NSInteger)self.sg_searchPageRows.count : 1;
}

- (SGDSPEffect *)outputIn:(NSInteger)section {
    SGDSPEffect *effect = [self effectIn:section];
    return effect.key ? nil : effect;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    SGDSPEffect *output = [self outputIn:section];
    return output ? SGSectionHeader(table, output.title) : nil;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return [self outputIn:section] ? SGSectionHeaderHeight() : SGSectionGap;
}

- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    SGDSPEffect *output = [self outputIn:section];
    return output ? SGSectionFooter(table, output.subtitle) : nil;
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    SGDSPEffect *output = [self outputIn:section];
    return output ? SGSectionFooterHeight(table, output.subtitle) : CGFLOAT_MIN;
}

- (SGDSPRow *)rowAt:(NSIndexPath *)path {
    SGDSPEffect *e = [self effectIn:path.section];
    NSInteger index = path.row - (e.key ? 1 : 0);
    return index >= 0 && index < (NSInteger)e.rows.count ? e.rows[(NSUInteger)index] : nil;
}

- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    // The heads, the values and the errors size themselves; a nil row would read as a slider.
    SGDSPRow *row = [self rowAt:path];
    if (!row) return UITableViewAutomaticDimension;
    // As SGDSPSliderCell lays it out: its text at the cell's width, which the table's margins inset, less 16pt sides.
    CGFloat text = table.bounds.size.width - table.layoutMargins.left - table.layoutMargins.right - 32;
    if (row.kind == SGDSPRowSlider) {
        NSString *subtitle = [row.key isEqualToString:SGKeyAudioOutputBalance] ? SGAutoEqOutputName() : nil;
        return 12 + SGSliderTextHeight(row.title, subtitle, text) + 6 + 28 + 10;
    }
    if (row.kind == SGDSPRowCurve) return [SGDSPCurveView heightForKey:row.key];
    return UITableViewAutomaticDimension;
}

- (UISwitch *)switchOn:(BOOL)on action:(SEL)action tag:(NSInteger)tag {
    UISwitch *toggle = [UISwitch new];
    toggle.onTintColor = SGAccentFill();
    toggle.on = on;
    toggle.tag = tag;
    [toggle addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return toggle;
}

// A row with no symbol, so its line fits beside the switch or chevron.
- (void)fillHead:(UITableViewCell *)cell title:(NSString *)title subtitle:(NSString *)subtitle {
    SGFillCell(cell, title, subtitle.length ? subtitle : nil, nil, nil);
    SGSeparatorFrom(cell, 16);
}

- (NSArray<SGModRow *> *)sg_searchPageRows {
    return @[
        SGSearchIdentified(SGPageRow(SGL(@"settings.audioeffects.presets.title", @"Presets"), ^UIViewController *{ return SGDSPPresetsPage(); }), @"page.audiopresets"),
        SGSearchIdentified(SGPageRow(SGL(@"settings.audioeffects.headphones.title", @"Headphones"), ^UIViewController *{ return SGDSPHeadphonesPage(); }), @"page.headphones"),
        SGSearchIdentified(SGPageRow(SGL(@"settings.audioeffects.tracks.title", @"Per-track presets"), ^UIViewController *{ return SGDSPTrackPresetsPage(); }), @"page.audiotracks"),
    ];
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 0 && path.row > 0)
        return [self valueCell:table title:self.sg_searchPageRows[path.row-1].title
                         value:path.row == 2 ? SGDSPHeadphoneSummary() : path.row == 3 ? SGDSPTrackPresetSummary() : @""];
    if (path.section == 0) {
        UITableViewCell *cell = SGDequeueCell(table, @"master");
        [self fillHead:cell title:SGL(@"settings.audioeffects.effects.title", @"Effects") subtitle:statusLine()];
        cell.accessoryView = [self switchOn:SGDSPSwitch(SGKeyDSP) action:@selector(masterToggled:) tag:0];
        return cell;
    }
    SGDSPEffect *e = [self effectIn:path.section];
    if (!e) {
        UITableViewCell *cell = SGDequeueCell(table, @"reset");
        SGFillActionCell(cell, SGL(@"settings.audioeffects.resetall.title", @"Reset all effects"), nil, YES);
        return cell;
    }
    if (e.key && path.row == 0) {
        UITableViewCell *cell = SGDequeueCell(table, @"effect");
        [self fillHead:cell title:e.title subtitle:e.subtitle];
        cell.accessoryView = [self switchOn:SGDSPSwitch(e.key) action:@selector(effectToggled:) tag:path.section];
        return cell;
    }
    SGDSPRow *row = [self rowAt:path];
    if (!row) {
        UITableViewCell *cell = SGDSPErrorCell(table, _errors[e.key]);
        cell.separatorInset = UIEdgeInsetsMake(0, 48, 0, 0);
        return cell;
    }
    switch (row.kind) {
        case SGDSPRowSlider: {
            NSString *identifier = [row.key isEqualToString:SGKeyAudioOutputBalance] ? row.key : @"slider";
            SGDSPSliderCell *cell = [table dequeueReusableCellWithIdentifier:identifier] ?: [[SGDSPSliderCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
            cell.backgroundColor = SGCardBackground();
            [cell showRow:row];
            [cell showWaiting:!e.key && !SGDSPSwitch(SGKeyDSP)];
            return cell;
        }
        case SGDSPRowCurve: {
            SGDSPCurveCell *cell = [table dequeueReusableCellWithIdentifier:row.key];
            if (!cell) {
                cell = [[SGDSPCurveCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:row.key];
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
                cell.curve = [[SGDSPCurveView alloc] initWithKey:row.key];
                [cell.contentView addSubview:cell.curve];
            }
            cell.backgroundColor = SGCardBackground();
            [cell.curve reload];
            return cell;
        }
        case SGDSPRowChoice: {
            NSInteger index = (NSInteger)lround(SGDSPNumber(row.key));
            NSString *name = index >= 0 && index < (NSInteger)row.names.count ? row.names[(NSUInteger)index] : row.names.firstObject;
            UITableViewCell *cell = SGDequeueCell(table, @"choice");
            [self fillHead:cell title:row.title subtitle:nil];
            NSMutableArray *items = [NSMutableArray array];
            __weak UITableView *weakTable = table;
            [row.names enumerateObjectsUsingBlock:^(NSString *title, NSUInteger i, BOOL *stop) {
                UIAction *item = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *action) {
                    SGDSPSetNumber(row.key, (double)i);
                    [weakTable reloadData];
                }];
                if (index == (NSInteger)i) item.state = UIMenuElementStateOn;
                [items addObject:item];
            }];
            SGEndWithMenu(cell, SGMenuButton(row.title, name, NO, items), name);
            return cell;
        }
        case SGDSPRowPage:
            return [self valueCell:table title:row.title value:row.value()];
    }
    return SGDequeueCell(table, @"row");
}

- (UITableViewCell *)valueCell:(UITableView *)table title:(NSString *)title value:(NSString *)value {
    UITableViewCell *cell = SGDequeueCell(table, @"value");
    [self fillHead:cell title:title subtitle:nil];
    SGEndWithValue(cell, value.length ? value : nil);
    cell.accessibilityValue = SGAccessibilityTextSize() ? nil : value;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section == (NSInteger)_effects.count + 1) {
        [self confirmReset];
        return;
    }
    if (path.section == 0 && path.row > 0) {
        [self.navigationController pushViewController:self.sg_searchPageRows[path.row-1].page() animated:YES];
        return;
    }
    SGDSPRow *row = [self rowAt:path];
    if (!row) return;
    if (row.kind == SGDSPRowPage) [self.navigationController pushViewController:row.page() animated:YES];
}

- (BOOL)tableView:(UITableView *)table shouldHighlightRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == (NSInteger)_effects.count + 1 || (path.section == 0 && path.row > 0)) return YES;
    SGDSPRow *row = [self rowAt:path];
    return row && row.kind == SGDSPRowPage;
}

#pragma mark - changes

- (void)masterToggled:(UISwitch *)toggle {
    SGDSPSetSwitch(SGKeyDSP, toggle.on);
    for (UITableViewCell *cell in self.tableView.visibleCells) {
        NSIndexPath *path = [self.tableView indexPathForCell:cell];
        if ([cell isKindOfClass:SGDSPSliderCell.class] && [self outputIn:path.section])
            [(SGDSPSliderCell *)cell showWaiting:!toggle.on];
    }
    [self showStatus];
}

// The effect's rows come in under its switch, or go, rather than the page reloading around them; then the
// card is scrolled into view, as much of it as the screen holds.
- (void)effectToggled:(UISwitch *)toggle {
    NSInteger section = toggle.tag;
    SGDSPEffect *e = [self effectIn:section];
    if (!e.key) return;
    SGDSPSetSwitch(e.key, toggle.on);
    UITableView *table = self.tableView;
    NSInteger before = [self rowCountOf:e];
    [table performBatchUpdates:^{
        if (toggle.on) [self->_open addObject:e.key];
        else [self->_open removeObject:e.key];
        self->_errors[e.key] = toggle.on ? SGDSPError(e.key) : nil;
        NSInteger after = [self rowCountOf:e];
        NSMutableArray<NSIndexPath *> *paths = [NSMutableArray array];
        for (NSInteger i = 1; i < MAX(before, after); i++) [paths addObject:[NSIndexPath indexPathForRow:i inSection:section]];
        if (after > before) [table insertRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
        else if (after < before) [table deleteRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationFade];
    } completion:^(BOOL finished) {
        if (!toggle.on) return;
        CGRect card = [table rectForSection:section];
        CGFloat room = table.bounds.size.height - table.adjustedContentInset.top - table.adjustedContentInset.bottom;
        card.size.height = MIN(card.size.height, room);
        [table scrollRectToVisible:card animated:YES];
    }];
}

// Once a second while the page shows: what the engine is doing, and whether an effect's change failed.
- (void)tick {
    [self showStatus];
    UITableView *table = self.tableView;
    [_effects enumerateObjectsUsingBlock:^(SGDSPEffect *e, NSUInteger i, BOOL *stop) {
        if (!e.key || ![self isOpen:e]) return;
        NSString *shown = self->_errors[e.key], *now = SGDSPError(e.key);
        if (shown == now || [shown isEqualToString:now]) return;
        NSIndexPath *path = [NSIndexPath indexPathForRow:1 + (NSInteger)e.rows.count inSection:(NSInteger)i + 1];
        [table performBatchUpdates:^{
            self->_errors[e.key] = now;
            if (shown && now) [table reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationFade];
            else if (now) [table insertRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationFade];
            else [table deleteRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationFade];
        } completion:nil];
    }];
}

// Written into the cell rather than reloaded, so the switch beside it is never swapped under a finger.
// The status wraps, so the row's height is measured again without reloading it.
- (void)showStatus {
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
    NSString *status = statusLine();
    if (!content || content.secondaryText == status || [content.secondaryText isEqualToString:status]) return;
    content.secondaryText = status;
    cell.contentConfiguration = content;
    [UIView performWithoutAnimation:^{ [self.tableView performBatchUpdates:nil completion:nil]; }];
}

- (void)confirmReset {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.audioeffects.reset.alert.title", @"Reset All Effects?")
        message:SGL(@"settings.audioeffects.reset.alert.message", @"Every effect goes off, and every value, curve and file choice back to its default. The Effects switch and your imported files stay.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.reset", @"Reset") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        SGDSPResetAll();
        [self readState];
        [UIView transitionWithView:self.tableView duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
            [self.tableView reloadData];
        } completion:nil];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

@end

UIViewController *SGDSPSettingsPage(void) {
    return [SGDSPPage new];
}

// Waits out the system menu the pick came from, which is still going away, as SGPresentPopover does: up to
// kSheetTries looks, kSheetRetrySeconds apart. A transition still running after that is not the menu's, so
// the sheet is dropped rather than presented from a controller that is moving.
static const int kSheetTries = 20;
static const NSTimeInterval kSheetRetrySeconds = 0.05;

// The sheet asked for and not yet presented or dropped, or presented and not yet gone: one at a time, so Close
// always lands on the player.
static __weak UINavigationController *sg_settingsSheet;

void SGDSPShowSettingsSheet(UIView *from) {
    if (sg_settingsSheet) return;
    UIViewController *page = SGDSPSettingsPage();
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
    __weak UINavigationController *weakNavigation = navigation;
    page.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                   primaryAction:[UIAction actionWithHandler:^(UIAction *action) {
        [weakNavigation dismissViewControllerAnimated:YES completion:nil];
    }]];
    // Outside Spotify's own stacks the sheet would take the system's appearance, light in light mode.
    SGPresentDark(navigation);
    sg_settingsSheet = navigation;
    __weak UIView *weakFrom = from;
    __block int tries = 0;
    __block void (^present)(void);
    present = ^{
        UIViewController *top = weakFrom.window.rootViewController;
        while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
        if (!top) {
            present = nil;
            SGLog(@"Audio effects sheet not shown: its source view left the window");
            return;
        }
        if (top.isBeingDismissed || top.isBeingPresented || top.transitionCoordinator) {
            if (++tries < kSheetTries) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSheetRetrySeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), present);
                return;
            }
            present = nil;
            SGLog(@"Audio effects sheet not shown: %@ was still moving after %d tries", NSStringFromClass(top.class), kSheetTries);
            return;
        }
        present = nil;
        [top presentViewController:navigation animated:YES completion:nil];
    };
    dispatch_async(dispatch_get_main_queue(), present);
}
