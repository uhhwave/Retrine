// The Lyrics page in the redesign leads with its lyrics playing: a live preview of the lines in the look
// the page sets, the presets under it as a row of glass buttons, and the sliders behind the button after them
// in a sheet that rests at half height without dimming the page, so the preview shows every change as
// it is made. The rest of the page is App/Pages.m's sections, under them.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "LyricsLook.h"
#import "SGRKaraokeView.h"

static const CGFloat kPreviewHeight = 230, kCardRadius = 26;
static const CGFloat kChipHeight = 36, kChipGap = 8, kStripGap = 12, kStripPad = 6;

#pragma mark - the sliders

static SGModRow *sizeRow(NSString *title, SGRLyricsPlace place) {
    return SGMenuRow(title, SGRLyricsSizeNames(), ^NSString * { return SGRLyricsSizeNames()[(NSUInteger)SGRLyricsSizeChoice(place)]; },
                     ^(NSInteger index) { SGRSetLyricsSizeChoice(place, index); });
}

// A page of sliders, each storing as it moves. A preset picked on the page while the sheet is up
// is read back into them; their own changes are not, so a slider is never reloaded under the finger.
@interface SGRLyricsStyleSheet : SGModPage
@property (nonatomic, readonly) CGFloat fittedHeight;   // the table's content once laid out, 0 before
@property (nonatomic, weak) SGModSection *placesSection;
@end

@implementation SGRLyricsStyleSheet {
    CGFloat _fitted;
}

// The sheet's own glass shows through, rather than the black every page is given.
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = UIColor.clearColor;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(lookChanged:) name:SGRLyricsLookDidChangeNotification object:nil];
}

// The sheet rests as tall as its sliders and note, measured once the table has laid them out.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat height = self.tableView.contentSize.height;
    if (height <= 0 || height == _fitted) return;
    _fitted = height;
    [self.navigationController.sheetPresentationController animateChanges:^{
        [self.navigationController.sheetPresentationController invalidateDetents];
    }];
}

- (CGFloat)fittedHeight {
    return _fitted;
}

// Translucent cards, so the sheet reads as glass all through.
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path {
    cell.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
}

- (void)lookChanged:(NSNotification *)note {
    SGModSection *places = self.placesSection;
    NSArray *names = SGRLyricsSizeNames();
    BOOL resized = places && ![places.rows.firstObject.menu isEqualToArray:names];
    if (resized) for (SGModRow *row in places.rows) row.menu = names;
    if (note.object != self) [self.tableView reloadData];
    else if (resized) {
        NSUInteger index = [self.sections indexOfObject:places];
        if (index != NSNotFound) [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:index]
                                               withRowAnimation:UITableViewRowAnimationNone];
    }
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

typedef void (^SGRLookChange)(SGRLyricsLook *look, double value);

static NSString *share(double value) {
    return value <= 0 ? SGL(@"common.off", @"Off") : [NSString stringWithFormat:SGL(@"settings.lyricslook.format.percent", @"%.0f%%"), value * 100];
}

static SGModRow *lookSlider(NSString *title, double least, double most, double step, CGFloat (^read)(SGRLyricsLook look),
                            SGRLookChange change, NSString *(^format)(double value), id __weak *changer) {
    SGModRow *row = SGSliderRow(title, nil, least, most, step, ^double { return read(SGRLyricsLookNow()); }, ^(double value) {
        SGRLyricsLook look = SGRLyricsLookNow();
        change(&look, value);
        SGRSetLyricsLook(look, *changer);
    }, format);
    row.neutral = @(read(SGRLyricsLookPreset(0)));
    return row;
}

static __weak id sheetPage;

static NSArray<NSArray<SGModRow *> *> *styleSliders(void) {
    SGRLyricsLook low = SGRLyricsLookMin, high = SGRLyricsLookMax;
    NSString *(^percent)(double) = ^NSString *(double v) { return share(v); };
    NSArray *lines = @[
        lookSlider(SGL(@"settings.lyricslook.size.title", @"Base lyrics size"), low.size, high.size, 1, ^CGFloat(SGRLyricsLook l) { return l.size; },
                   ^(SGRLyricsLook *l, double v) { l->size = v; }, ^NSString *(double v) { return SGRLyricsPoints(v); }, &sheetPage),
        lookSlider(SGL(@"settings.lyricslook.spacing.title", @"Line spacing"), low.spacing, high.spacing, 1, ^CGFloat(SGRLyricsLook l) { return l.spacing; },
                   ^(SGRLyricsLook *l, double v) { l->spacing = v; }, ^NSString *(double v) { return SGRLyricsPoints(v); }, &sheetPage),
        lookSlider(SGL(@"settings.lyricslook.blur.title", @"Blur"), low.blur, high.blur, 0.1, ^CGFloat(SGRLyricsLook l) { return l.blur; },
                   ^(SGRLyricsLook *l, double v) { l->blur = v; }, percent, &sheetPage),
        lookSlider(SGL(@"settings.lyricslook.waiting.title", @"Unsung brightness"), low.waitingInk, high.waitingInk, 0.1, ^CGFloat(SGRLyricsLook l) { return l.waitingInk; },
                   ^(SGRLyricsLook *l, double v) { l->waitingInk = v; }, percent, &sheetPage),
        lookSlider(SGL(@"settings.lyricslook.trail.title", @"Line cascade"), low.lineTrail, high.lineTrail, 0.1, ^CGFloat(SGRLyricsLook l) { return l.lineTrail; },
                   ^(SGRLyricsLook *l, double v) { l->lineTrail = v; }, percent, &sheetPage),
    ];
    NSArray *words = @[
        lookSlider(SGL(@"settings.lyricslook.glow.title", @"Glow"), low.glow, high.glow, 0.1, ^CGFloat(SGRLyricsLook l) { return l.glow; },
                   ^(SGRLyricsLook *l, double v) { l->glow = v; }, percent, &sheetPage),
        lookSlider(SGL(@"settings.lyricslook.halo.title", @"Glow spread"), low.haloReach, high.haloReach, 0.1, ^CGFloat(SGRLyricsLook l) { return l.haloReach; },
                   ^(SGRLyricsLook *l, double v) { l->haloReach = v; }, percent, &sheetPage),
        lookSlider(SGL(@"settings.lyricslook.edge.title", @"Fill softness"), low.sweepEdge, high.sweepEdge, 0.1, ^CGFloat(SGRLyricsLook l) { return l.sweepEdge; },
                   ^(SGRLyricsLook *l, double v) { l->sweepEdge = v; }, percent, &sheetPage),
        lookSlider(SGL(@"settings.lyricslook.rise.title", @"Word lift"), low.rise, high.rise, 0.1, ^CGFloat(SGRLyricsLook l) { return l.rise; },
                   ^(SGRLyricsLook *l, double v) { l->rise = v; }, percent, &sheetPage),
        lookSlider(SGL(@"settings.lyricslook.wave.title", @"Wave"), low.wave, high.wave, 0.1, ^CGFloat(SGRLyricsLook l) { return l.wave; },
                   ^(SGRLyricsLook *l, double v) { l->wave = v; }, percent, &sheetPage),
    ];
    NSArray *backing = @[
        lookSlider(SGL(@"settings.lyricslook.harmony.size", @"Backing size"), low.harmonyScale, high.harmonyScale, 0.05, ^CGFloat(SGRLyricsLook l) { return l.harmonyScale; },
                   ^(SGRLyricsLook *l, double v) { l->harmonyScale = v; }, percent, &sheetPage),
        lookSlider(SGL(@"settings.lyricslook.harmony.brightness", @"Backing brightness"), low.harmonyInk, high.harmonyInk, 0.05, ^CGFloat(SGRLyricsLook l) { return l.harmonyInk; },
                   ^(SGRLyricsLook *l, double v) { l->harmonyInk = v; }, percent, &sheetPage),
    ];
    return @[lines, words, backing];
}

static void presentStyleSheet(UIViewController *owner) {
    if (owner.presentedViewController) return;
    NSArray *sliders = styleSliders();
    NSString *note = SGL(@"settings.lyricslook.tuning.note", @"Set how bright upcoming words are and how long each line trails the last. Adjust how far the glow spreads, how softly words fill and how high they rise.");
    NSString *footer = SGL(@"settings.lyricslook.footer", @"Blur is how much the lines away from the one sung soften. Glow and Wave are how strongly a held "
                       @"word glows and its letters rise. 100% is Apple Music's.");
    NSArray<SGModRow *> *places = @[
        sizeRow(SGL(@"settings.lyricslook.place.player", @"In the player"), SGRLyricsPlacePlayer),
        sizeRow(SGL(@"settings.lyricslook.place.full_screen", @"Landscape and full screen"), SGRLyricsPlaceFullScreen),
    ];
    NSString *placesFooter = SGL(@"settings.lyricslook.place.footer", @"Default uses the base size. Other sizes in pt scale with it only in the selected view.");
    NSArray *anchors = @[SGL(@"settings.lyricslook.place.default", @"Default"),
                         SGL(@"settings.lyricslook.anchor.top", @"Top"),
                         SGL(@"settings.lyricslook.anchor.upper", @"Upper middle"),
                         SGL(@"settings.lyricslook.anchor.center", @"Center")];
    NSArray *ranges = @[SGL(@"settings.lyricslook.context.full", @"All lines"),
                        SGL(@"settings.lyricslook.context.compact", @"1 line each side"),
                        SGL(@"settings.lyricslook.context.balanced", @"3 lines each side")];
    NSArray *follow = @[
        SGMenuRow(SGL(@"settings.lyricslook.anchor", @"Active line position"), anchors,
                  ^NSString *{ return anchors[SGRLyricsLookNow().anchor]; }, ^(NSInteger index) {
            SGRLyricsLook look = SGRLyricsLookNow();
            look.anchor = index;
            SGRSetLyricsLook(look, nil);
        }),
        SGMenuRow(SGL(@"settings.lyricslook.context", @"Surrounding lines"), ranges,
                  ^NSString *{ return ranges[SGRLyricsLookNow().context]; }, ^(NSInteger index) {
            SGRLyricsLook look = SGRLyricsLookNow();
            look.context = index;
            SGRSetLyricsLook(look, nil);
        }),
    ];
    SGModSection *placesSection = SGNotedSection(SGL(@"settings.lyricslook.place.header", @"Size in each place"),
                                                 places, placesFooter);
    SGModRow *reset = SGEraseRow(SGL(@"common.reset", @"Reset"), nil, ^{
        SGRResetLyricsLook(nil);
    });
    SGRLyricsStyleSheet *page = [[SGRLyricsStyleSheet alloc] initWithTitle:SGL(@"settings.lyricslook.adjust", @"Adjust style") intro:nil
                                                                 sections:@[SGNotedSection(SGL(@"settings.lyricslook.lines", @"Lines"), sliders[0], note),
                                                                            SGNotedSection(SGL(@"settings.lyricslook.words", @"Words"), sliders[1], footer),
                                                                            SGNotedSection(SGL(@"settings.lyricslook.harmony", @"Backing vocals"), sliders[2], nil),
                                                                            SGNotedSection(nil, follow, nil),
                                                                            placesSection,
                                                                            SGSection(nil, @[reset])]
                                                                   footer:nil];
    page.placesSection = placesSection;
    sheetPage = page;
    page.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                          target:page action:@selector(close)];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
    nav.view.backgroundColor = UIColor.clearColor;
    // Outside Spotify's own stacks the sheet would take the system's appearance, light in light mode.
    SGPresentDark(nav);
    SGGlassSheet(nav);
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    // As tall as the sliders, half the screen until they are measured, so the preview at the top of the page stays
    // in sight and undimmed, and its buttons live.
    NSString *fit = @"fit";
    __weak SGRLyricsStyleSheet *weakPage = page;
    sheet.detents = @[[UISheetPresentationControllerDetent customDetentWithIdentifier:fit resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
        CGFloat measured = weakPage.fittedHeight;
        return measured > 0 ? MIN(measured + 56, context.maximumDetentValue * 0.6) : context.maximumDetentValue * 0.5;
    }]];
    sheet.largestUndimmedDetentIdentifier = fit;
    sheet.prefersGrabberVisible = YES;
    sheet.prefersScrollingExpandsWhenScrolledToEdge = NO;   // a slider dragged near the top does not grow it
    [owner presentViewController:nav animated:YES completion:nil];
}

void SGRPresentLyricsStyleSheet(UIViewController *owner) {
    presentStyleSheet(owner);
}

#pragma mark - the page

// Black text on a light accent, white on a dark one.
static UIColor *readableOn(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [color getRed:&r green:&g blue:&b alpha:&a];
    return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.55 ? UIColor.blackColor : UIColor.whiteColor;
}

// The least scroll from where the strip is that shows rect between its insets, kept within the range the insets allow.
// scrollRectToVisible: does not keep to that range: it took the first preset's gap past the inset, and the strip
// bounced back after (issue #41).
static CGPoint stripOffsetShowing(UIScrollView *strip, CGRect rect) {
    UIEdgeInsets inset = strip.adjustedContentInset;
    CGFloat x = strip.contentOffset.x, width = strip.bounds.size.width;
    if (CGRectGetMaxX(rect) > x + width - inset.right) x = CGRectGetMaxX(rect) - width + inset.right;
    if (CGRectGetMinX(rect) < x + inset.left) x = CGRectGetMinX(rect) - inset.left;
    return CGPointMake(MAX(-inset.left, MIN(x, strip.contentSize.width + inset.right - width)), 0);
}

static UIFont *chipFont(void) {
    return [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]];
}

static UIButtonConfiguration *chipConfiguration(NSString *title, NSString *symbol, BOOL chosen) {
    UIButtonConfiguration *config;
    if (@available(iOS 26.0, *)) {
        config = chosen ? [UIButtonConfiguration prominentGlassButtonConfiguration] : [UIButtonConfiguration glassButtonConfiguration];
    } else {
        config = chosen ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
    }
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    if (chosen) config.baseBackgroundColor = SGRAccent();
    config.baseForegroundColor = chosen ? readableOn(SGRAccent()) : UIColor.whiteColor;
    config.contentInsets = NSDirectionalEdgeInsetsMake(0, 14, 0, 14);
    config.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: chipFont()}];
    if (symbol) {
        config.image = [UIImage systemImageNamed:symbol];
        config.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
        config.imagePadding = 6;
    }
    return config;
}

@interface SGRLyricsPage : SGModPage
- (instancetype)initWithTitle:(NSString *)title sections:(NSArray<SGModSection *> *)sections;
@end

@implementation SGRLyricsPage {
    UIView *_card;
    SGRKaraokeView *_preview;
    UIScrollView *_strip;          // the presets, scrolled sideways when they do not all fit
    NSArray<UIButton *> *_chips;
    UIButton *_adjust;             // the sliders' button, after the last preset
    UIButton *_drawingStyle, *_motion;
    UISelectionFeedbackGenerator *_feedback;
    BOOL _appeared, _showChosen;
}

- (instancetype)initWithTitle:(NSString *)title sections:(NSArray<SGModSection *> *)sections {
    if (!(self = [super initWithTitle:title intro:nil sections:sections footer:nil])) return nil;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _card = [UIView new];
    _card.backgroundColor = SGCardBackground();
    _card.layer.cornerRadius = kCardRadius;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.clipsToBounds = YES;
    _card.isAccessibilityElement = YES;
    _card.accessibilityLabel = SGL(@"settings.lyricslook.preview.a11y", @"Preview of the lyrics");
    _preview = [[SGRKaraokeView alloc] initWithSampleLines:SGRLyricsSampleLines() length:SGRLyricsSampleLength()];
    _preview.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_card addSubview:_preview];

    _strip = [UIScrollView new];
    _strip.showsHorizontalScrollIndicator = NO;
    _strip.alwaysBounceHorizontal = YES;
    NSMutableArray<UIButton *> *chips = [NSMutableArray array];
    for (NSUInteger i = 0; i < SGRLyricsLookPresetNames().count; i++) {
        UIButton *chip = [UIButton buttonWithType:UIButtonTypeSystem];
        chip.tag = (NSInteger)i;
        [chip addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventPrimaryActionTriggered];
        [_strip addSubview:chip];
        [chips addObject:chip];
    }
    _chips = chips;
    _adjust = [UIButton buttonWithType:UIButtonTypeSystem];
    [_adjust addTarget:self action:@selector(adjustTapped) forControlEvents:UIControlEventPrimaryActionTriggered];
    [_strip addSubview:_adjust];
    _drawingStyle = [UIButton buttonWithType:UIButtonTypeSystem];
    _drawingStyle.showsMenuAsPrimaryAction = YES;
    _motion = [UIButton buttonWithType:UIButtonTypeSystem];
    _motion.showsMenuAsPrimaryAction = YES;
    _feedback = [UISelectionFeedbackGenerator new];
    [self showLook];
    // The card alone stays over the rows: with the strip kept too, half an iPhone's room would be gone.
    [self leadWithPreview:_card below:@[_strip, _drawingStyle, _motion]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(showLook) name:SGRLyricsLookDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(showLook) name:SGRLyricsStyleDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(tick) name:SGRLyricsStyleDidChangeNotification object:nil];
}

// Which preset the look is, lit and scrolled into sight; a look of the sliders' own lights their button.
- (void)showLook {
    NSString *styleTitle = [NSString stringWithFormat:SGL(@"settings.lyricsstyle.choice", @"Style: %@"),
                           SGRLyricsStyleName(SGRLyricsStyleNow())];
    _drawingStyle.configuration = chipConfiguration(styleTitle, @"textformat", NO);
    _drawingStyle.menu = SGRLyricsStyleMenu(SGL(@"settings.lyricsstyle.menu", @"Lyrics Style"));
    SGRLyricsLook look = SGRLyricsLookNow();
    NSArray<NSString *> *motions = @[SGL(@"settings.lyricslook.motion.default", @"Default"),
                                    SGL(@"settings.lyricslook.motion.natural", @"Natural"),
                                    SGL(@"settings.lyricslook.motion.expressive", @"Expressive")];
    NSString *title = [NSString stringWithFormat:SGL(@"settings.lyricslook.motion.choice", @"Word motion: %@"), motions[look.motion]];
    _motion.configuration = chipConfiguration(title, @"waveform", NO);
    NSMutableArray<UIAction *> *choices = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)motions.count; i++) {
        UIAction *action = [UIAction actionWithTitle:motions[i] image:nil identifier:nil handler:^(UIAction *sender) {
            SGRLyricsLook current = SGRLyricsLookNow();
            if (current.motion == i) return;
            current.motion = (SGRLyricsMotion)i;
            SGRSetLyricsLook(current, sender);
        }];
        action.state = look.motion == i ? UIMenuElementStateOn : UIMenuElementStateOff;
        [choices addObject:action];
    }
    _motion.menu = [UIMenu menuWithChildren:choices];
    NSInteger chosen = SGRLyricsLookPresetIndex(look);
    NSArray<NSString *> *names = SGRLyricsLookPresetNames();
    for (UIButton *chip in _chips) {
        BOOL lit = chip.tag == chosen;
        chip.configuration = chipConfiguration(names[(NSUInteger)chip.tag], nil, lit);
        chip.accessibilityTraits = UIAccessibilityTraitButton | (lit ? UIAccessibilityTraitSelected : 0);
    }
    UIButtonConfiguration *adjust = chipConfiguration(@"", @"slider.horizontal.3", chosen < 0);
    adjust.attributedTitle = nil;
    adjust.contentInsets = NSDirectionalEdgeInsetsZero;
    _adjust.configuration = adjust;
    _adjust.accessibilityLabel = SGL(@"settings.lyricslook.adjust.a11y", @"Adjust");
    _adjust.accessibilityValue = chosen < 0 ? SGL(@"settings.lyricslook.adjust.value.custom", @"Custom") : names[(NSUInteger)chosen];
    _adjust.accessibilityHint = SGL(@"settings.lyricslook.adjust.hint.a11y", @"Opens the sliders");
    _adjust.accessibilityTraits = UIAccessibilityTraitButton | (chosen < 0 ? UIAccessibilityTraitSelected : 0);
    _showChosen = YES;
    [self.view setNeedsLayout];
}

- (void)chipTapped:(UIButton *)chip {
    NSUInteger i = (NSUInteger)chip.tag;
    SGRLyricsLook current = SGRLyricsLookNow();
    if (SGRLyricsLookPresetIndex(current) == (NSInteger)i) return;
    [_feedback selectionChanged];
    SGRLyricsLook preset = SGRLyricsLookPreset(i);
    preset.motion = current.motion;
    preset.anchor = current.anchor;
    preset.context = current.context;
    SGRSetLyricsLook(preset, self);
}

- (void)adjustTapped {
    if (self.presentedViewController) return;
    presentStyleSheet(self);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _appeared = YES;
}

- (CGFloat)layOutHeaderForWidth:(CGFloat)width {
    CGFloat inset = self.tableView.layoutMargins.left, inner = width - inset - self.tableView.layoutMargins.right;
    CGFloat chipHeight = MAX(kChipHeight, ceil(chipFont().lineHeight) + 18);
    _card.frame = CGRectMake(inset, SGRGrid, inner, kPreviewHeight);
    CGFloat x = 0, top = CGRectGetMaxY(_card.frame) + kStripGap;
    for (UIButton *chip in _chips) {
        CGFloat wide = ceil([chip sizeThatFits:CGSizeMake(CGFLOAT_MAX, chipHeight)].width);
        chip.frame = CGRectMake(x, kStripPad, wide, chipHeight);
        x += wide + kChipGap;
    }
    _adjust.frame = CGRectMake(x, kStripPad, chipHeight, chipHeight);
    x += chipHeight + kChipGap;
    // Padded above and below so the glass's shadow is not cut off where the strip clips its sides.
    UIEdgeInsets sides = SGPageColumnSides(self.tableView);
    _strip.frame = CGRectMake(0, top, width, chipHeight + 2 * kStripPad);
    _strip.contentInset = UIEdgeInsetsMake(0, inset - sides.left, 0, self.tableView.layoutMargins.right - sides.right);
    _strip.contentSize = CGSizeMake(MAX(0, x - kChipGap), _strip.bounds.size.height);
    NSInteger chosen = SGRLyricsLookPresetIndex(SGRLyricsLookNow());
    CGRect chosenRect = chosen >= 0 ? CGRectInset(_chips[(NSUInteger)chosen].frame, -kChipGap, 0) : CGRectNull;
    if (!_appeared) {
        // Until the page is on screen the strip is put where it rests on every pass, as the push settles the table's
        // margins, so the presets come in already there: the first button at the inset, where the card starts, then
        // the chosen one in sight. Scrolled once shown, they slid in late (issue #41).
        _strip.contentOffset = CGPointMake(-_strip.adjustedContentInset.left, 0);
        if (chosen >= 0) _strip.contentOffset = stripOffsetShowing(_strip, chosenRect);
    } else if (_showChosen && chosen >= 0) {
        [_strip setContentOffset:stripOffsetShowing(_strip, chosenRect) animated:self.view.window != nil];
    }
    _showChosen = NO;
    CGFloat styleHeight = MAX(44, ceil([_drawingStyle sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height));
    _drawingStyle.frame = CGRectMake(inset, CGRectGetMaxY(_strip.frame) + kStripGap, inner, styleHeight);
    CGFloat motionHeight = MAX(44, ceil([_motion sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height));
    _motion.frame = CGRectMake(inset, CGRectGetMaxY(_drawingStyle.frame) + kStripGap, inner, motionHeight);
    return CGRectGetMaxY(_motion.frame);
}

@end

static SGModSection *colorSection(void) {
    NSArray *choices = @[SGL(@"settings.lyricslook.place.default", @"Default"),
                         SGL(@"settings.lyrics.colors.white", @"All white"),
                         SGL(@"settings.lyrics.colors.custom", @"Custom colors"),
                         SGL(@"settings.player.follows_cover.title", @"Follow the cover")];
    SGModRow *mode = SGMenuRow(SGL(@"settings.lyrics.colors.title", @"Lyric colors"), choices,
        ^NSString *{ return choices[SGRLyricsColorModeNow()]; },
        ^(NSInteger index) { SGRSetLyricsColorMode(index); });
    mode.searchIdentifier = @"lyrics.colors";
    NSMutableArray *rows = [NSMutableArray arrayWithObject:mode];
    BOOL (^custom)(void) = ^BOOL { return SGRLyricsColorModeNow() == SGRLyricsColorCustom; };
    NSArray *titles = @[SGL(@"settings.lyrics.colors.solo", @"Solo lyrics"),
                        SGL(@"settings.lyrics.colors.lead", @"Duet · lead"),
                        SGL(@"settings.lyrics.colors.second", @"Duet · second voice"),
                        SGL(@"settings.lyrics.colors.backing", @"Backing vocals")];
    for (SGRLyricsVoice role = SGRLyricsSolo; role <= SGRLyricsBacking; role++) {
        NSString *title = titles[role];
        SGModRow *row = SGActionRow(title, nil, ^{
            SGPickColor(title, SGRLyricsVoiceRGB(role), ^(NSInteger rgb) { SGRSetLyricsVoiceRGB(role, rgb); });
        });
        row.visible = custom;
        row.swatch = ^UIColor *{ return SGColorRGB(SGRLyricsVoiceRGB(role)); };
        row.value = ^NSString *{ return [NSString stringWithFormat:@"#%06lX", (long)SGRLyricsVoiceRGB(role)]; };
        [rows addObject:row];
    }
    SGModRow *reset = SGActionRow(SGL(@"settings.lyrics.colors.reset", @"Reset custom colors"), nil, ^{
        SGRResetLyricsColors();
    });
    reset.visible = custom;
    [rows addObject:reset];
    return SGSection(nil, rows);
}

UIViewController *SGRLyricsSettingsPage(NSString *title, NSArray<SGModSection *> *sections) {
    SGModRow *rhymes = SGOptionRow(SGL(@"settings.lyrics.rhymes.title", @"Highlight rhymes"),
                                   SGL(@"settings.lyrics.rhymes.subtitle", @"Highlight rhyming words across nearby lines in matching colors"),
                                   SGRKeyLyricsRhymes);
    rhymes.changed = ^(BOOL on) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsRhymesDidChangeNotification object:nil];
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsStyleDidChangeNotification object:nil];
    };
    SGModRow *study = SGOptionRow(SGL(@"settings.lyrics.study.title", @"Word study"),
        SGL(@"settings.lyrics.study.subtitle", @"See readings on the current line. Hold for context. With AI set up, each line is sent for meanings."),
        SGRKeyLyricsStudy);
    study.changed = ^(BOOL on) {
        if (!on) [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsStudyDisabledNotification object:nil];
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsStyleDidChangeNotification object:nil];
    };
    __block __weak SGRLyricsPage *owner;
    SGModRow *adjust = SGStatActionRow(SGL(@"settings.lyricslook.adjust", @"Adjust style"), nil,
        ^{ return SGRLyricsLookSummary(); }, ^{ [owner adjustTapped]; });
    SGWithStyle(SGSearchIdentified(adjust, @"lyrics.adjust"), SGActionStyleEdit);
    SGSearchKeywords(adjust, [@[SGL(@"settings.lyricslook.title", @"Tune look"), SGL(@"settings.lyricslook.size.title", @"Base lyrics size"),
        SGL(@"settings.lyricslook.spacing.title", @"Line spacing"), SGL(@"settings.lyricslook.blur.title", @"Blur"),
        SGL(@"settings.lyricslook.glow.title", @"Glow"), SGL(@"settings.lyricslook.wave.title", @"Wave")] componentsJoinedByString:@" "]);
    SGRLyricsPage *page = [[SGRLyricsPage alloc] initWithTitle:title
        sections:[@[SGSection(nil, @[adjust]), colorSection(), SGSection(nil, @[rhymes, study])] arrayByAddingObjectsFromArray:sections]];
    owner = page;
    return page;
}
