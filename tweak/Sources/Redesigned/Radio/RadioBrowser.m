#import "RadioBrowser.h"
#import "RadioPlayer.h"
#import "RadioDirectory.h"
#import "RadioArtwork.h"
#import "RadioNowPlaying.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
#import "Redesigned/Theme/AppLook.h"
#import "Core/SGLocalize.h"
#import "Core/SGTopController.h"
#import "Core/SGGlass.h"
#import "Core/SGVisualMode.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Settings/SGPageStyle.h"

NSString *SGRRadioFilterName(SGRRadioFilter filter) {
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

static NSLocale *displayLocale(void) {
    return [NSLocale localeWithLocaleIdentifier:SGLanguage()];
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

@interface SGRStationCard : UIControl
@property (nonatomic, readonly) SGRStation *station;
- (void)configure:(SGRStation *)station stations:(NSArray *)stations;
- (void)loadImage;
@end

@implementation SGRStationCard {
    UILabel *_name, *_style, *_live, *_location;
    UIImageView *_art;
    NSArray *_stations;
}

+ (Class)layerClass { return CAGradientLayer.class; }

- (instancetype)initWithStation:(SGRStation *)station stations:(NSArray *)stations {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.isAccessibilityElement = YES;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    CAGradientLayer *gradient = (id)self.layer;
    gradient.startPoint = CGPointMake(1, 0);
    gradient.endPoint = CGPointMake(0, 1);
    gradient.colors = SGRRadioPalette(station);
    _art = [UIImageView new];
    _art.contentMode = UIViewContentModeScaleAspectFit;
    _art.layer.cornerRadius = SGRRadiusCover;
    _art.clipsToBounds = YES;
    [self addSubview:_art];
    _live = label(self, UIFontTextStyleCaption1, UIFontWeightBold);
    _name = label(self, UIFontTextStyleHeadline, UIFontWeightBold);
    _name.numberOfLines = 2;
    _name.adjustsFontSizeToFitWidth = YES;
    _name.minimumScaleFactor = .75;
    _style = label(self, UIFontTextStyleCaption1, UIFontWeightSemibold);
    _style.adjustsFontSizeToFitWidth = YES;
    _style.minimumScaleFactor = .75;
    _location = label(self, UIFontTextStyleCaption1, UIFontWeightMedium);
    _location.adjustsFontSizeToFitWidth = YES;
    _location.minimumScaleFactor = .72;
    _location.textColor = _live.textColor = _name.textColor = _style.textColor = UIColor.whiteColor;
    [self addTarget:self action:@selector(selectStation) forControlEvents:UIControlEventTouchUpInside];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGRRadioDidChange object:nil];
    [self configure:station stations:stations];
    return self;
}

- (void)configure:(SGRStation *)station stations:(NSArray *)stations {
    _stations = stations;
    CGFloat radius = SGRLookNow().square || SGCurrentVisualMode() == SGModePixelCity ? 2 : SGRRadiusCard;
    if (self.layer.cornerRadius != radius) self.layer.cornerRadius = radius;
    if (_station == station) return;
    _station = station;
    _art.image = nil;
    _name.text = station.name;
    NSString *genre = SGRRadioFilterName(station.genre);
    _style.text = station.mood ? [NSString stringWithFormat:@"%@ · %@", genre, SGRRadioFilterName(station.mood)] : genre;
    NSString *place = station.region.length ? [NSString stringWithFormat:@"%@ · %@", station.region, station.countryCode] : station.countryCode;
    _location.text = [NSString stringWithFormat:@"%@ · %@", place, [displayLocale() localizedStringForLanguageCode:station.languageCode] ?: station.languageCode];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %@", _name.text, _location.text, _style.text];
    [self refresh:nil];
    [self setNeedsLayout];
}

- (void)loadImage {
    if (_art.image) return;
    __weak typeof(self) weakSelf = self;
    SGRStation *station = _station;
    SGRRadioArtwork(station, YES, ^(UIImage *image) {
        SGRStationCard *card = weakSelf;
        if (card.station == station) card->_art.image = image;
    });
}

- (void)refresh:(NSNotification *)note {
    SGRRadioPlayer *radio = SGRRadioPlayer.shared;
    BOOL selected = [radio.station.stationID isEqual:_station.stationID];
    NSString *live = SGL(@"radio.live", @"Live");
    _live.text = selected ? [@"●  " stringByAppendingString:radio.status] : [@"▶  " stringByAppendingString:live];
    self.accessibilityValue = selected ? radio.status : live;
    self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
}

- (void)selectStation {
    SGRRadioPlayer *radio = SGRRadioPlayer.shared;
    if ([radio.station.stationID isEqual:_station.stationID]) [radio toggle];
    else [radio play:_station inStations:_stations];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (CGRectIsEmpty(self.bounds)) return;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, pad = SGRGrid * 1.5;
    CGFloat width = MAX(0, w - 2 * pad);
    CGFloat side = MIN(width, MIN(h/3, SGRActionHeight));
    _art.frame = CGRectMake(w - side - pad, pad, side, side);
    _live.frame = CGRectMake(pad, pad, MAX(0, width - side - pad), _live.font.lineHeight);
    _location.frame = CGRectMake(pad, h - pad - _location.font.lineHeight, width, _location.font.lineHeight);
    _style.frame = CGRectMake(pad, CGRectGetMinY(_location.frame) - _style.font.lineHeight, width, _style.font.lineHeight);
    CGFloat height = width ? ceil([_name sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height) : 0;
    _name.frame = CGRectMake(pad, CGRectGetMinY(_style.frame) - height - SGRGrid / 2, width, height);
}
@end

@interface SGRRadioShelf : UIView
@end

static void showHomeBrowser(UIWindow *window);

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
    NSArray *stations = [[SGRRadioQuery new] matches:SGRStations(SGRRadioAll)];
    for (SGRStation *entry in stations) {
        SGRStationCard *card = [[SGRStationCard alloc] initWithStation:entry stations:stations];
        [card loadImage];
        [cards addObject:card];
        [_rail addSubview:card];
    }
    _cards = cards;
    return self;
}

- (void)browse { showHomeBrowser(self.window); }

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    _open.frame = CGRectMake(SGRSideMargin, 0, MAX(0, width - 2 * SGRSideMargin), SGRActionHeight);
    CGFloat height = MAX(0, self.bounds.size.height - SGRActionHeight - 2 * SGRGrid);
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

@interface SGRRadioBrowser () <UIScrollViewDelegate, UITextFieldDelegate>
@property (nonatomic) BOOL fromHome;
@end

static SGRRadioQuery *query;
static CGFloat lastOffset;

@implementation SGRRadioBrowser {
    UIScrollView *_filters, *_scopes, *_grid;
    NSArray<UIButton *> *_chips;
    NSArray<SGRStationCard *> *_cards;
    NSArray<SGRStation *> *_catalog;
    UILabel *_title, *_heading;
    UIButton *_done, *_local, *_country, *_language, *_region;
    UISearchTextField *_search;
    UIView *_controls;
    NSMutableSet<NSString *> *_pending;
    BOOL _restoring;
}

- (UIButton *)chip:(NSString *)title rail:(UIScrollView *)rail {
    UIButton *chip = [UIButton buttonWithType:UIButtonTypeSystem];
    [chip setTitle:title forState:UIControlStateNormal];
    chip.accessibilityLabel = title;
    chip.titleLabel.font = SGCategoryCappedFont(UIFontTextStyleSubheadline, UIFontWeightSemibold, UIContentSizeCategoryLarge);
    [rail addSubview:chip];
    return chip;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.accessibilityIdentifier = @"radio.browser";
    self.view.backgroundColor = SGRNeutralField();
    _title = label(self.view, UIFontTextStyleLargeTitle, UIFontWeightBold);
    _title.text = SGL(@"radio.title", @"Radio");
    _done = button(self.view, @"xmark", SGL(@"common.done", @"Done"), self, @selector(close));
    _done.hidden = !self.fromHome;
    if (!query) query = [SGRRadioQuery new];
    _catalog = SGRStations(SGRRadioAll);
    _pending = [NSMutableSet set];
    _grid = [UIScrollView new];
    _grid.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _grid.delegate = self;
    _grid.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _grid.accessibilityIdentifier = @"radio.grid";
    [self.view addSubview:_grid];
    _search = [UISearchTextField new];
    _search.font = SGCategoryCappedFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryLarge);
    _search.placeholder = SGL(@"radio.search", @"Search stations");
    _search.accessibilityLabel = _search.placeholder;
    _search.delegate = self;
    _search.text = query.search;
    [_search addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged];
    [self.view addSubview:_search];
    _scopes = [UIScrollView new];
    _scopes.showsHorizontalScrollIndicator = NO;
    [_grid addSubview:_scopes];
    _local = [self chip:SGL(@"radio.local", @"Local") rail:_scopes];
    [_local addTarget:self action:@selector(local) forControlEvents:UIControlEventTouchUpInside];
    _country = [self chip:nil rail:_scopes];
    _region = [self chip:nil rail:_scopes];
    _language = [self chip:nil rail:_scopes];
    _filters = [UIScrollView new];
    _filters.showsHorizontalScrollIndicator = NO;
    [_grid addSubview:_filters];
    NSMutableArray *chips = [NSMutableArray array];
    for (NSInteger index = SGRRadioAll; index < SGRRadioFilterCount; index++) {
        UIButton *chip = [self chip:SGRRadioFilterName(index) rail:_filters];
        chip.tag = index;
        [chip addTarget:self action:@selector(filter:) forControlEvents:UIControlEventTouchUpInside];
        [chips addObject:chip];
    }
    _chips = chips;
    _heading = label(_grid, UIFontTextStyleHeadline, UIFontWeightBold);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGRRadioDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGRRadioPlacementChanged object:nil];
    for (NSString *name in @[SGRRadioBarDidChange, SGPlayerBarMovedNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(barChanged:) name:name object:nil];
    [self reload];
    _restoring = YES;
    [self refresh:nil];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self.view setNeedsLayout];
    [self discover];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    lastOffset = _grid.contentOffset.y;
    [_search resignFirstResponder];
}

- (void)close {
    if (self.navigationController.topViewController == self)
        [self.navigationController popViewControllerAnimated:!SGRReduceMotion()];
    else if (self.navigationController) {
        NSMutableArray *stack = [self.navigationController.viewControllers mutableCopy];
        [stack removeObject:self];
        self.navigationController.viewControllers = stack;
    } else if (self.presentingViewController) [self dismissViewControllerAnimated:!SGRReduceMotion() completion:nil];
}

- (void)scrollToTop {
    [_grid setContentOffset:CGPointZero animated:!SGRReduceMotion()];
}

- (void)discover {
    NSString *country = query.country ?: query.localCountry;
    NSString *request = country ?: @"";
    if ([_pending containsObject:request]) return;
    [_pending addObject:request];
    __weak typeof(self) weakSelf = self;
    SGRRadioDiscover(country, ^(NSArray *catalog) {
        SGRRadioBrowser *page = weakSelf;
        if (!page) return;
        [page->_pending removeObject:request];
        if (![request isEqual:query.country ?: query.localCountry ?: @""] || [page->_catalog isEqual:catalog]) return;
        page->_catalog = catalog;
        [page reload];
    });
}

- (void)local {
    query.local = !query.local;
    query.country = query.region = nil;
    [self changed];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [field resignFirstResponder];
    return YES;
}

- (void)searchChanged {
    query.search = _search.text;
    _grid.contentOffset = CGPointZero;
    [self updateCards];
}

- (void)changed {
    _grid.contentOffset = CGPointZero;
    [self reload];
    [self discover];
}

- (void)style:(UIButton *)chip selected:(BOOL)selected {
    chip.backgroundColor = selected ? SGRPrimary() : SGRFlatControlFill();
    [chip setTitleColor:selected ? SGRNeutralField() : SGRPrimary() forState:UIControlStateNormal];
    chip.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
}

- (void)picker:(UIButton *)chip title:(NSString *)title selected:(NSString *)selected choices:(NSDictionary *)choices {
    NSArray *keys = [choices keysSortedByValueUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    NSMutableArray *items = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    __weak UIButton *picker = chip;
    for (NSString *key in [@[@""] arrayByAddingObjectsFromArray:keys]) {
        NSString *value = key.length ? key : nil;
        UIAction *item = [UIAction actionWithTitle:choices[key] ?: SGL(@"radio.all", @"All") image:nil identifier:value ?: @"all"
            handler:^(UIAction *action) {
                SGRRadioBrowser *page = weakSelf;
                if (!page) return;
                if (picker == page->_country) {
                    query.local = NO;
                    query.country = value;
                    query.region = nil;
                } else if (picker == page->_language) query.language = value;
                else query.region = value;
                [page changed];
            }];
        if ([key isEqual:selected ?: @""]) item.state = UIMenuElementStateOn;
        [items addObject:item];
    }
    chip.menu = [UIMenu menuWithTitle:title children:items];
    chip.showsMenuAsPrimaryAction = YES;
    chip.accessibilityLabel = title;
    chip.accessibilityValue = selected ? choices[selected] ?: selected : nil;
    [chip setTitle:[(chip.accessibilityValue ?: title) stringByAppendingString:@" ⌄"] forState:UIControlStateNormal];
    [self style:chip selected:selected != nil];
}

- (void)reload {
    NSMutableDictionary *countries = [NSMutableDictionary dictionary], *regions = [NSMutableDictionary dictionary], *languages = [NSMutableDictionary dictionary];
    NSLocale *locale = displayLocale();
    for (NSString *code in NSLocale.ISOCountryCodes) countries[code] = [locale localizedStringForCountryCode:code] ?: code;
    NSString *country = query.local ? query.localCountry : query.country;
    for (SGRStation *station in _catalog) {
        if (country && ![country isEqual:station.countryCode]) continue;
        if (station.region.length) regions[station.region] = station.region;
        languages[station.languageCode] = [locale localizedStringForLanguageCode:station.languageCode] ?: station.languageCode;
    }
    [self style:_local selected:query.local];
    [self picker:_country title:SGL(@"radio.country", @"Country") selected:query.country choices:countries];
    [self picker:_region title:SGL(@"radio.region", @"Region") selected:query.region choices:regions];
    [self picker:_language title:SGL(@"radio.language", @"Language") selected:query.language choices:languages];
    [self updateCards];
}

- (void)showStations:(NSArray<SGRStation *> *)matches {
    NSMutableDictionary<NSString *, SGRStationCard *> *previous = [NSMutableDictionary dictionaryWithCapacity:_cards.count];
    for (SGRStationCard *card in _cards) previous[card.station.stationID] = card;
    NSMutableArray *cards = [NSMutableArray array];
    for (SGRStation *entry in matches) {
        SGRStationCard *card = previous[entry.stationID];
        if (card) {
            [previous removeObjectForKey:entry.stationID];
            [card configure:entry stations:matches];
        } else {
            card = [[SGRStationCard alloc] initWithStation:entry stations:matches];
            [_grid addSubview:card];
        }
        [cards addObject:card];
    }
    for (SGRStationCard *card in previous.objectEnumerator) [card removeFromSuperview];
    _cards = cards;
}

- (void)updateCards {
    for (UIButton *chip in _chips) [self style:chip selected:chip.tag == query.filter];
    NSArray<SGRStation *> *matches = [query matches:_catalog];
    [self showStations:matches];
    _heading.text = !matches.count ? SGL(@"radio.empty", @"No stations found") :
        [matches.firstObject.countryCode isEqual:query.localCountry] ? SGL(@"radio.local_first", @"Local stations first") :
        SGL(@"radio.stations", @"Stations");
    [self.view setNeedsLayout];
}

- (void)filter:(UIButton *)selected {
    query.filter = selected.tag;
    if (!CGRectIsEmpty(selected.frame))
        [_filters scrollRectToVisible:CGRectInset(selected.frame, -SGRSideMargin, 0) animated:!SGRReduceMotion()];
    _grid.contentOffset = CGPointZero;
    [self updateCards];
}

- (void)refresh:(NSNotification *)note {
    if (self.fromHome && SGRRadioLocation() != SGRRadioHome) { [self close]; return; }
    [self.view setNeedsLayout];
}

- (void)barChanged:(NSNotification *)note {
    if (self.viewIfLoaded.window && !self.presentingViewController) [self.view setNeedsLayout];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    for (SGRStationCard *card in _cards) if (CGRectIntersectsRect(_grid.bounds, card.frame)) [card loadImage];
}

- (void)layoutRail:(UIScrollView *)rail chips:(NSArray *)chips y:(CGFloat)y {
    CGFloat side = SGRGlassCircleSize, x = SGRSideMargin;
    rail.frame = CGRectMake(0, y, _grid.bounds.size.width, side);
    CGFloat available = MAX(0, _grid.bounds.size.width - 2 * SGRSideMargin);
    for (UIButton *chip in chips) {
        CGFloat width = MIN(available, ceil(chip.intrinsicContentSize.width) + 4 * SGRGrid);
        chip.frame = CGRectMake(x, 0, width, side);
        chip.layer.cornerRadius = SGRLookNow().square || SGCurrentVisualMode() == SGModePixelCity ? 2 : side/2;
        x += width + SGRGrid;
    }
    rail.contentSize = CGSizeMake(x + SGRSideMargin - SGRGrid, side);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.safeAreaLayoutGuide.layoutFrame;
    if (CGRectIsEmpty(bounds)) return;
    CGFloat left = CGRectGetMinX(bounds), top = CGRectGetMinY(bounds) + SGRSideMargin;
    CGFloat w = bounds.size.width, margin = SGRSideMargin, gap = SGRGrid, side = SGRGlassCircleSize;
    CGFloat inner = MAX(0, w - 2 * margin);
    _title.frame = CGRectMake(left + margin, top, MAX(0, inner - side), side);
    _done.frame = CGRectMake(CGRectGetMaxX(bounds) - margin - side, top, side, side);
    static char closeGlass, miniGlass;
    if (!_done.hidden) SGRGlassInside(_done, &closeGlass, side);
    _search.frame = CGRectMake(left + margin, CGRectGetMaxY(_title.frame) + gap, inner, side);
    CGFloat gridTop = CGRectGetMaxY(_search.frame) + margin, bottom = CGRectGetMaxY(bounds);
    BOOL hosted = NO;
    UIWindow *window = self.view.window;
    if (window && !self.presentingViewController) {
        CGRect row = SGRTabBarGlassRow(self.view);
        if (CGRectIntersectsRect(row, bounds)) bottom = MIN(bottom, CGRectGetMinY(row));
        UIView *card = SGRNowPlayingRadioMini();
        hosted = card.window == window && !CGRectIsEmpty(SGRVisibleRectInWindow(card));
        if (!hosted) SGRNowPlayingCardSource(&card);
        if (hosted || (card.window == window && !CGRectIsEmpty(SGRVisibleRectInWindow(card)))) {
            CGRect frame = [self.view convertRect:card.bounds fromView:card];
            if (CGRectIntersectsRect(frame, bounds)) bottom = MIN(bottom, CGRectGetMinY(frame));
        }
    }
    UIView *fallback = hosted ? nil : SGRRadioMiniPlayer(_controls);
    if (_controls != fallback) {
        [_controls removeFromSuperview];
        _controls = fallback;
        if (fallback) [self.view addSubview:fallback];
    }
    CGFloat controlHeight = side + 2 * gap;
    if (_controls) {
        _controls.frame = CGRectMake(left + margin, bottom - controlHeight - gap, inner, controlHeight);
        _controls.layer.cornerRadius = SGRRadiusCard;
        SGRGlassCapsuleInside(_controls, &miniGlass, _controls.bounds.size, NO);
    }
    _grid.frame = CGRectMake(left, gridTop, w, MAX(0, CGRectGetMaxY(bounds) - gridTop));
    _grid.contentInset = UIEdgeInsetsMake(0, 0, CGRectGetMaxY(bounds) - bottom + margin + (_controls ? controlHeight : 0), 0);
    [self layoutRail:_scopes chips:@[_local, _country, _region, _language] y:0];
    [self layoutRail:_filters chips:_chips y:side + gap];
    _heading.frame = CGRectMake(margin, CGRectGetMaxY(_filters.frame) + margin, inner, ceil(_heading.font.lineHeight));
    NSInteger columns = MAX(1, floor((inner + gap) / (18 * gap + gap)));
    CGFloat cell = (inner + gap) / columns - gap, y = CGRectGetMaxY(_heading.frame) + gap;
    NSInteger column = 0;
    for (SGRStationCard *card in _cards) {
        BOOL featured = card == _cards.firstObject && query.filter == SGRRadioAll;
        card.frame = CGRectMake(margin + column * (cell + gap), y, featured ? inner : cell, (featured ? 22 : 19) * gap);
        if (featured || ++column == columns || card == _cards.lastObject) {
            y = CGRectGetMaxY(card.frame) + gap;
            column = 0;
        }
    }
    _grid.contentSize = CGSizeMake(w, y);
    if (_restoring) {
        _restoring = NO;
        _grid.contentOffset = CGPointMake(0, lastOffset);
    }
    [self scrollViewDidScroll:_grid];
}
@end

static void showHomeBrowser(UIWindow *window) {
    if (SGRRadioLocation() != SGRRadioHome) return;
    UIViewController *host = SGTopControllerInWindow(window, nil, nil);
    if ([host isKindOfClass:SGRRadioBrowser.class] || host.presentedViewController) return;
    SGRRadioBrowser *browser = [SGRRadioBrowser new];
    browser.fromHome = YES;
    if (host.navigationController) {
        [host.navigationController pushViewController:browser animated:!SGRReduceMotion()];
        return;
    }
    browser.modalPresentationStyle = UIModalPresentationFullScreen;
    SGPresentDark(browser);
    [host presentViewController:browser animated:!SGRReduceMotion() completion:nil];
}
