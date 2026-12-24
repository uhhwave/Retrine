#import "RadioBrowser.h"
#import "RadioPlayer.h"
#import "Core/SGLocalize.h"
#import "Core/SGTopController.h"
#import "Core/SGGlass.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRGlass.h"

static NSString *filterName(SGRRadioFilter filter) {
    switch (filter) {
        case SGRRadioAll: return SGL(@"radio.all", @"All");
        case SGRRadioChill: return SGL(@"radio.chill", @"Chill");
        case SGRRadioFocus: return SGL(@"radio.focus", @"Focus");
        case SGRRadioEnergy: return SGL(@"radio.energy", @"Energy");
        case SGRRadioSleep: return SGL(@"radio.sleep", @"Sleep");
        case SGRRadioElectronic: return SGL(@"radio.electronic", @"Electronic");
        case SGRRadioIndie: return SGL(@"radio.indie", @"Indie");
        case SGRRadioJazz: return SGL(@"radio.jazz", @"Jazz");
        case SGRRadioClassical: return SGL(@"radio.classical", @"Classical");
        case SGRRadioHipHop: return SGL(@"radio.hiphop", @"Hip-hop");
        case SGRRadioLoFi: return SGL(@"radio.lofi", @"Lo-fi");
        case SGRRadioRock: return SGL(@"radio.rock", @"Rock");
        case SGRRadioPop: return SGL(@"radio.pop", @"Pop");
        case SGRRadioWorld: return SGL(@"radio.world", @"World");
        case SGRRadioAmbient: return SGL(@"radio.ambient", @"Ambient");
        case SGRRadioFilterCount: break;
    }
    return nil;
}

static NSString *stationSymbol(SGRRadioFilter genre) {
    switch (genre) {
        case SGRRadioIndie: return @"bolt.fill";
        case SGRRadioJazz: return @"music.note";
        case SGRRadioLoFi: return @"headphones";
        case SGRRadioRock: return @"guitars.fill";
        case SGRRadioClassical: return @"pianokeys";
        case SGRRadioWorld: return @"globe.americas.fill";
        case SGRRadioHipHop: return @"mic.fill";
        case SGRRadioAmbient: return @"moon.stars.fill";
        case SGRRadioPop: return @"sparkles";
        default: return @"waveform";
    }
}

static UILabel *label(UIView *parent, UIFontTextStyle style, UIFontWeight weight) {
    UILabel *view = [UILabel new];
    view.font = SGCategoryCappedFont(style, weight, UIContentSizeCategoryLarge);
    view.textColor = SGRPrimary();
    [parent addSubview:view];
    return view;
}

static UIButton *button(UIView *parent, NSString *symbol, NSString *title, id target, SEL action) {
    UIButton *view = [UIButton buttonWithType:UIButtonTypeSystem];
    view.tintColor = SGRPrimary();
    [view setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    view.accessibilityLabel = title;
    [view addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [parent addSubview:view];
    return view;
}

static NSString *status(SGRRadioPlayer *radio) {
    switch (radio.state) {
        case SGRRadioWaitingForSpotify: return SGL(@"radio.wait", @"Pausing Spotify…");
        case SGRRadioBuffering: return SGL(@"radio.buffer", @"Connecting…");
        case SGRRadioPlaying: return SGL(@"radio.live", @"Live");
        case SGRRadioPaused: return SGL(@"radio.paused", @"Paused");
        case SGRRadioFailed: return SGL(@"radio.failed", @"Unable to play. Tap to retry.");
        case SGRRadioStopped: return nil;
    }
}

@interface SGRStationCard : UIControl
@property (nonatomic, readonly) SGRStation *station;
@end

@implementation SGRStationCard {
    UILabel *_name, *_style, *_live;
    UIImageView *_art;
}

+ (Class)layerClass { return CAGradientLayer.class; }

- (instancetype)initWithStation:(SGRStation *)station {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _station = station;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.layer.cornerRadius = SGRRadiusCard;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    CAGradientLayer *gradient = (id)self.layer;
    gradient.startPoint = CGPointMake(1, 0);
    gradient.endPoint = CGPointMake(0, 1);
    CGFloat hue = (CGFloat)[SGRStations(SGRRadioAll) indexOfObject:station] / SGRStations(SGRRadioAll).count;
    UIColor *bright = [UIColor colorWithHue:hue saturation:.78 brightness:.85 alpha:1];
    UIColor *deep = [UIColor colorWithHue:fmod(hue + .12, 1) saturation:.86 brightness:.24 alpha:1];
    gradient.colors = @[(id)bright.CGColor, (id)deep.CGColor];
    _art = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:stationSymbol(station.genre)]];
    _art.contentMode = UIViewContentModeScaleAspectFit;
    _art.tintColor = [UIColor.whiteColor colorWithAlphaComponent:.23];
    [self addSubview:_art];
    _live = label(self, UIFontTextStyleCaption1, UIFontWeightBold);
    _name = label(self, UIFontTextStyleHeadline, UIFontWeightBold);
    _name.numberOfLines = 2;
    _name.adjustsFontSizeToFitWidth = YES;
    _name.minimumScaleFactor = .75;
    _name.text = station.name;
    _style = label(self, UIFontTextStyleCaption1, UIFontWeightSemibold);
    _style.text = [NSString stringWithFormat:@"%@ · %@", filterName(station.genre), filterName(station.mood)];
    _style.adjustsFontSizeToFitWidth = YES;
    _style.minimumScaleFactor = .75;
    _live.textColor = _name.textColor = _style.textColor = UIColor.whiteColor;
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", _name.text, _style.text];
    [self addTarget:self action:@selector(selectStation) forControlEvents:UIControlEventTouchUpInside];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGRRadioDidChange object:nil];
    [self refresh:nil];
    return self;
}

- (void)refresh:(NSNotification *)note {
    SGRRadioPlayer *radio = SGRRadioPlayer.shared;
    BOOL selected = radio.station == _station;
    NSString *live = SGL(@"radio.live", @"Live");
    _live.text = selected ? [@"●  " stringByAppendingString:status(radio)] : [@"▶  " stringByAppendingString:live];
    self.accessibilityValue = selected ? status(radio) : live;
    self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
}

- (void)selectStation {
    SGRRadioPlayer *radio = SGRRadioPlayer.shared;
    if (radio.station == _station) [radio toggle];
    else [radio play:_station];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, pad = SGRGrid * 1.5;
    _art.frame = CGRectMake(w - h, -pad, h, h);
    _live.frame = CGRectMake(pad, pad, w - 2 * pad, _live.font.lineHeight);
    _style.frame = CGRectMake(pad, h - pad - _style.font.lineHeight, w - 2 * pad, _style.font.lineHeight);
    CGFloat height = ceil([_name sizeThatFits:CGSizeMake(w - 2 * pad, CGFLOAT_MAX)].height);
    _name.frame = CGRectMake(pad, CGRectGetMinY(_style.frame) - height - SGRGrid / 2, w - 2 * pad, height);
}
@end

@interface SGRRadioShelf : UIView
@end

@implementation SGRRadioShelf {
    UIButton *_open;
    UIScrollView *_rail;
    NSArray<SGRStationCard *> *_cards;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = @"radio.shelf";
    _open = [UIButton buttonWithType:UIButtonTypeSystem];
    _open.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    _open.titleLabel.font = SGCategoryCappedFont(UIFontTextStyleTitle2, UIFontWeightBold, UIContentSizeCategoryLarge);
    [_open setTitleColor:SGRPrimary() forState:UIControlStateNormal];
    NSString *title = SGL(@"radio.title", @"Radio");
    [_open setTitle:[title stringByAppendingString:@"  ›"] forState:UIControlStateNormal];
    _open.accessibilityLabel = title;
    [_open addTarget:self action:@selector(browse) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_open];
    _rail = [UIScrollView new];
    _rail.showsHorizontalScrollIndicator = NO;
    [self addSubview:_rail];
    NSMutableArray *cards = [NSMutableArray array];
    for (SGRStation *entry in SGRStations(SGRRadioAll)) {
        SGRStationCard *card = [[SGRStationCard alloc] initWithStation:entry];
        [cards addObject:card];
        [_rail addSubview:card];
    }
    _cards = cards;
    return self;
}

- (void)browse { SGRShowRadio(self.window); }

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    _open.frame = CGRectMake(SGRSideMargin, 0, width - 2 * SGRSideMargin, SGRActionHeight);
    CGFloat height = self.bounds.size.height - SGRActionHeight - 2 * SGRGrid;
    _rail.frame = CGRectMake(0, SGRActionHeight, width, height);
    CGFloat x = SGRSideMargin;
    for (SGRStationCard *card in _cards) {
        card.frame = CGRectMake(x, 0, height * 1.5, height);
        x = CGRectGetMaxX(card.frame) + SGRGrid;
    }
    _rail.contentSize = CGSizeMake(x - SGRGrid + SGRSideMargin, height);
}
@end

UIView *SGRRadioHomeShelf(void) {
    if (SGRRadioLocation() != SGRRadioHome) return nil;
    return [[SGRRadioShelf alloc] initWithFrame:CGRectMake(0, 0, 0, SGRActionHeight + 18 * SGRGrid)];
}

@interface SGRRadioBrowser : UIViewController
@end

@implementation SGRRadioBrowser {
    UIScrollView *_filters, *_grid;
    NSArray<UIButton *> *_chips;
    NSArray<SGRStationCard *> *_cards;
    UILabel *_title, *_station, *_detail;
    UIButton *_done, *_toggle, *_stop;
    UIView *_controls;
    SGRRadioFilter _filter;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.accessibilityIdentifier = @"radio.browser";
    self.view.backgroundColor = SGRNeutralField();
    _title = label(self.view, UIFontTextStyleLargeTitle, UIFontWeightBold);
    _title.text = SGL(@"radio.title", @"Radio");
    _done = button(self.view, @"xmark", SGL(@"common.done", @"Done"), self, @selector(close));
    _filters = [UIScrollView new];
    _filters.showsHorizontalScrollIndicator = NO;
    [self.view addSubview:_filters];
    NSMutableArray *chips = [NSMutableArray array];
    for (NSInteger index = SGRRadioAll; index < SGRRadioFilterCount; index++) {
        UIButton *chip = [UIButton buttonWithType:UIButtonTypeSystem];
        chip.tag = index;
        NSString *title = filterName(index);
        [chip setTitle:title forState:UIControlStateNormal];
        chip.accessibilityLabel = title;
        chip.titleLabel.font = SGCategoryCappedFont(UIFontTextStyleSubheadline, UIFontWeightSemibold, UIContentSizeCategoryLarge);
        [chip addTarget:self action:@selector(filter:) forControlEvents:UIControlEventTouchUpInside];
        [_filters addSubview:chip];
        [chips addObject:chip];
    }
    _chips = chips;
    _grid = [UIScrollView new];
    [self.view addSubview:_grid];
    _controls = [UIView new];
    [self.view addSubview:_controls];
    _station = label(_controls, UIFontTextStyleSubheadline, UIFontWeightBold);
    _detail = label(_controls, UIFontTextStyleCaption1, UIFontWeightMedium);
    _detail.numberOfLines = 2;
    _detail.textColor = SGRSecondary();
    _toggle = button(_controls, @"play.fill", nil, SGRRadioPlayer.shared, @selector(toggle));
    _stop = button(_controls, @"stop.fill", SGL(@"radio.stop", @"Stop"), SGRRadioPlayer.shared, @selector(stop));
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGRRadioDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGRRadioPlacementChanged object:nil];
    [self filter:_chips.firstObject];
    [self refresh:nil];
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)filter:(UIButton *)selected {
    _filter = selected.tag;
    for (UIButton *chip in _chips) {
        chip.backgroundColor = chip == selected ? SGRPrimary() : SGRFlatControlFill();
        [chip setTitleColor:chip == selected ? SGRNeutralField() : SGRPrimary() forState:UIControlStateNormal];
        chip.accessibilityTraits = UIAccessibilityTraitButton | (chip == selected ? UIAccessibilityTraitSelected : 0);
    }
    [_filters scrollRectToVisible:CGRectInset(selected.frame, -SGRSideMargin, 0) animated:!SGRReduceMotion()];
    for (UIView *card in _cards) [card removeFromSuperview];
    NSMutableArray *cards = [NSMutableArray array];
    for (SGRStation *entry in SGRStations(_filter)) {
        SGRStationCard *card = [[SGRStationCard alloc] initWithStation:entry];
        [_grid addSubview:card];
        [cards addObject:card];
    }
    _cards = cards;
    _grid.contentOffset = CGPointZero;
    [self.view setNeedsLayout];
}

- (void)refresh:(NSNotification *)note {
    if (SGRRadioLocation() == SGRRadioDisabled) { [self close]; return; }
    SGRRadioPlayer *radio = SGRRadioPlayer.shared;
    _controls.hidden = !radio.station;
    _station.text = radio.station.name;
    _detail.text = radio.track.length && radio.state == SGRRadioPlaying ?
        [NSString stringWithFormat:@"%@ · %@", status(radio), radio.track] : status(radio);
    BOOL retry = radio.state == SGRRadioFailed;
    [_toggle setImage:[UIImage systemImageNamed:retry ? @"arrow.clockwise" : radio.active ? @"pause.fill" : @"play.fill"]
             forState:UIControlStateNormal];
    _toggle.accessibilityLabel = retry ? SGL(@"radio.retry", @"Retry") :
        radio.active ? SGL(@"radio.pause", @"Pause") : SGL(@"radio.play", @"Play");
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.safeAreaLayoutGuide.layoutFrame;
    CGFloat left = CGRectGetMinX(bounds), top = CGRectGetMinY(bounds) + SGRSideMargin;
    CGFloat w = bounds.size.width, margin = SGRSideMargin, gap = SGRGrid, side = SGRGlassCircleSize;
    CGFloat inner = MAX(0, w - 2 * margin);
    _title.frame = CGRectMake(left + margin, top, inner - side, side);
    _done.frame = CGRectMake(CGRectGetMaxX(bounds) - margin - side, top, side, side);
    static char closeGlass, controlGlass;
    SGRGlassInside(_done, &closeGlass, side);
    _filters.frame = CGRectMake(left, CGRectGetMaxY(_title.frame) + gap, w, side);
    CGFloat x = margin;
    for (UIButton *chip in _chips) {
        CGFloat width = ceil(chip.intrinsicContentSize.width) + 4 * gap;
        chip.frame = CGRectMake(x, 0, width, side);
        chip.layer.cornerRadius = side / 2;
        x += width + gap;
    }
    _filters.contentSize = CGSizeMake(x + margin - gap, side);
    CGFloat controlHeight = side + 4 * gap;
    _controls.frame = CGRectMake(left + margin, CGRectGetMaxY(bounds) - controlHeight - gap, inner, controlHeight);
    SGRGlassCapsuleInside(_controls, &controlGlass, _controls.bounds.size, NO);
    CGFloat textWidth = MAX(0, inner - 2 * side - 3 * margin);
    _station.frame = CGRectMake(1.5 * margin, gap * 1.5, textWidth, _station.font.lineHeight);
    _detail.frame = CGRectMake(1.5 * margin, CGRectGetMaxY(_station.frame), textWidth, 2 * _detail.font.lineHeight);
    _toggle.frame = CGRectMake(inner - 2 * side - margin, margin, side, side);
    _stop.frame = CGRectMake(inner - side - margin, margin, side, side);
    CGFloat gridTop = CGRectGetMaxY(_filters.frame) + margin;
    _grid.frame = CGRectMake(left, gridTop, w, MAX(0, CGRectGetMaxY(bounds) - gridTop));
    _grid.contentInset = UIEdgeInsetsMake(0, 0, _controls.hidden ? margin : controlHeight + margin, 0);
    NSInteger columns = MAX(1, floor((inner + gap) / (18 * gap + gap)));
    CGFloat cell = (inner + gap) / columns - gap, y = 0;
    NSInteger column = 0;
    for (SGRStationCard *card in _cards) {
        BOOL featured = card == _cards.firstObject && _filter == SGRRadioAll;
        card.frame = CGRectMake(margin + column * (cell + gap), y, featured ? inner : cell, (featured ? 22 : 17) * gap);
        if (featured || ++column == columns || card == _cards.lastObject) {
            y = CGRectGetMaxY(card.frame) + gap;
            column = 0;
        }
    }
    _grid.contentSize = CGSizeMake(w, y);
}
@end

void SGRShowRadio(UIWindow *window) {
    if (SGRRadioLocation() == SGRRadioDisabled) return;
    UIViewController *host = SGTopControllerInWindow(window, nil, nil);
    if ([host isKindOfClass:SGRRadioBrowser.class] || host.presentedViewController) return;
    SGRRadioBrowser *browser = [SGRRadioBrowser new];
    browser.modalPresentationStyle = UIModalPresentationPageSheet;
    browser.sheetPresentationController.prefersGrabberVisible = YES;
    SGPresentDark(browser);
    [host presentViewController:browser animated:YES completion:nil];
}
