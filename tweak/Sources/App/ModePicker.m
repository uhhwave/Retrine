#import "ModePicker.h"
#import "Core/SGPrefs.h"
#import "Core/SGVisualMode.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Kit/SGRModeRail.h"
#import "Redesigned/Player/PlayerPoster.h"
#import "Settings/SGPageStyle.h"

static UIImage *placeholderCover(void) {
    static UIImage *cover;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(58, 58)];
        cover = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [SGColorRGB(0x1B2028) setFill];
            [ctx fillRect:CGRectMake(0, 0, 58, 58)];
            UIImage *note = [[UIImage systemImageNamed:@"music.note"
                withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold]]
                imageWithTintColor:[UIColor colorWithWhite:1 alpha:0.82] renderingMode:UIImageRenderingModeAlwaysOriginal];
            CGSize s = note.size;
            [note drawInRect:CGRectMake((58 - s.width) / 2, (58 - s.height) / 2, s.width, s.height)];
        }];
    });
    return cover;
}

// One opening snapshot for the entire comparison. The preview never starts
// an artwork fetch or talks to the transport, even while a song is playing.
@interface SGModeSample : UIView
@property (nonatomic, readonly) UIImageView *scene;
@property (nonatomic, readonly) UIView *panel;
@property (nonatomic) BOOL player, poster;
- (void)showMode:(SGVisualMode)mode name:(NSString *)name;
@end

@implementation SGModeSample {
    UIImageView *_art, *_glyph, *_rim;
    UILabel *_track, *_artist;
    CALayer *_rail;
    CALayer *_face, *_key;
    CAGradientLayer *_deck;
    CGFloat _share;
    SGVisualMode _mode;
    BOOL _example;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    self.layer.cornerRadius = 22;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _scene = [UIImageView new];
    _scene.contentMode = UIViewContentModeScaleAspectFill;
    _scene.clipsToBounds = YES;
    [self addSubview:_scene];
    _deck = [CAGradientLayer layer];
    _deck.colors = SGRPosterColors();
    [_scene.layer addSublayer:_deck];
    _panel = [UIView new];
    _panel.userInteractionEnabled = NO;
    _panel.isAccessibilityElement = YES;
    _panel.accessibilityTraits = UIAccessibilityTraitImage;
    [self addSubview:_panel];

    SPTPlayerState *state = SGPlayerState();
    _example = !state.track.trackTitle.length;
    double length = state.duration, position = state.position;
    _share = !_example && isfinite(length) && length > 0 && isfinite(position) ? position / length : _example ? 0.38 : 0;
    _art = [UIImageView new];
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.clipsToBounds = YES;
    _art.image = SGRCurrentTrackArtwork(NULL) ?: placeholderCover();
    _rim = [UIImageView new];
    [_art addSubview:_rim];
    _track = [UILabel new];
    _artist = [UILabel new];
    _track.text = state.track.trackTitle;
    _artist.text = _example ? @"Retrine" : state.track.artistName;
    _glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(_example || state.isPaused) ? @"play.fill" : @"pause.fill"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightBold]]];
    _glyph.contentMode = UIViewContentModeCenter;
    for (UIView *view in @[_art, _track, _artist, _glyph]) [_panel addSubview:view];
    return self;
}

- (void)showMode:(SGVisualMode)mode name:(NSString *)name {
    _mode = mode;
    BOOL cinema = SGModeCinema(mode) != NULL;
    _rim.image = cinema ? nil : SGRModeCoverTexture(mode, 52);
    if (_example) _track.text = name;
    _panel.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", _track.text, _artist.text ?: @""];
    UIFont *title = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold], *artist = [UIFont systemFontOfSize:14];
    _track.font = cinema ? title : SGRModeLabelFontFor(mode, title, UIFontWeightSemibold);
    _artist.font = cinema ? artist : SGRModeLabelFontFor(mode, artist, UIFontWeightRegular);
    _track.textColor = mode == SGModeAeroDay ? SGColorRGB(0x082947) :
        mode == SGModeTokyoStereo ? SGColorRGB(0x93FFDC) : UIColor.whiteColor;
    _artist.textColor = cinema ? SGColorRGB(0xE0E4EA) : [_track.textColor colorWithAlphaComponent:0.84];
    _glyph.tintColor = SGRModeMiniInk(mode);
    // Replace the three small layers on selection. A gradient's direction,
    // stops and type must never leak from the previous selection.
    [_face removeFromSuperlayer];
    [_key removeFromSuperlayer];
    [_rail removeFromSuperlayer];
    _face = SGRModePlateFor(mode, SGRModeBar);
    if (cinema) _face.opacity = SGRCinemaBarOpacity();
    _key = SGRModePlateFor(mode, SGRModeMiniPlay);
    [_panel.layer insertSublayer:_face atIndex:0];
    [_panel.layer insertSublayer:_key above:_face];
    _rail = SGRModeMakeRail(mode);
    if (cinema) _rail.sublayers.firstObject.backgroundColor = _glyph.tintColor.CGColor;
    if (mode == SGModeAeroDay) {
        _rail.backgroundColor = [SGColorRGB(0x18638C) colorWithAlphaComponent:0.24].CGColor;
        _rail.sublayers.firstObject.backgroundColor = SGColorRGB(0x054D72).CGColor;
    }
    [_panel.layer addSublayer:_rail];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect frame = self.bounds;
    BOOL photoOnly = _panel.hidden;
    _scene.contentMode = photoOnly ? UIViewContentModeScaleAspectFit : UIViewContentModeScaleAspectFill;
    if (_player || (photoOnly && SGModeCinema(_mode))) {
        frame.origin.y += 58;
        frame.size.height = MAX(0, frame.size.height - 58);
    }
    if (_player && !photoOnly) {
        CGFloat width = MIN(frame.size.width, frame.size.height * 9 / 19.5);
        frame.origin.x = (frame.size.width - width) / 2;
        frame.size.width = width;
        if (_poster) frame = SGRPosterFrame(frame, _scene.image.size);
    }
    _scene.frame = frame;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _deck.hidden = !_poster || photoOnly;
    _deck.frame = _scene.bounds;
    _deck.locations = SGRPosterStops(_scene.bounds.size);
    [CATransaction commit];
    CGFloat w = CGRectGetWidth(self.bounds) - 28, h = 92;
    if (w < 160) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat top = _mode ? CGRectGetHeight(self.bounds) - h - 14 : (CGRectGetHeight(self.bounds) - h) / 2;
    _panel.frame = CGRectMake(14, top, w, h);
    _art.frame = CGRectMake(rtl ? w - 64 : 12, 10, 52, 52);
    _rim.frame = _art.bounds;
    _art.layer.cornerRadius = SGRModeMiniCoverRadiusFor(_mode, _art.bounds.size.width, h);
    _art.layer.cornerCurve = _art.layer.cornerRadius >= _art.bounds.size.width / 2 ? kCACornerCurveCircular : kCACornerCurveContinuous;
    _glyph.frame = CGRectMake(rtl ? 12 : w - 56, 14, 44, 44);
    CGFloat x = rtl ? 66 : 74;
    _track.frame = CGRectMake(x, 14, w - 140, 23);
    _artist.frame = CGRectMake(x, 37, w - 140, 21);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _face.frame = _panel.bounds;
    _face.cornerRadius = SGRModeSurfaceRadiusFor(_mode, SGRModeBar, h);
    _key.frame = _glyph.frame;
    _key.cornerRadius = SGRModeSurfaceRadiusFor(_mode, SGRModeMiniPlay, 44);
    SGRModePlaceRail(_rail, _mode, CGRectMake(22, 68, w - 44, 14), _share, rtl);
    [CATransaction commit];
}
@end

static UILabel *caption(UIFontTextStyle style, UIColor *ink) {
    UILabel *label = [UILabel new];
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    label.textColor = ink;
    return label;
}

@interface SGModePickerController : UIViewController
@property (nonatomic, copy) NSArray<NSString *> *names, *notes;
@end

@implementation SGModePickerController {
    SGModeSample *_sample;
    NSLayoutConstraint *_homeHeight, *_playerHeight;
    UIScrollView *_strip;
    UISegmentedControl *_collection, *_frameChoice;
    SGVisualMode _lastChoice[2];
    BOOL _thumbnailQueued[SGModeCount];
    NSArray<UIButton *> *_chips;
    UILabel *_name, *_detail, *_credit, *_amount, *_hint;
    UIStackView *_adjustment;
    UISlider *_strength;
    UIButton *_eye;
    SGVisualMode _choice;
    NSInteger _percent[SGModeCount];
    NSBundle *_bundle;
    NSOperationQueue *_images;
    NSOperation *_requestedPhoto;
    BOOL _reveal;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = UIColor.blackColor;
    self.title = SGL(@"settings.visual_mode.title", @"Visual mode");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"common.save", @"Save")
        style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    _bundle = SGResourceBundle();
    _images = [NSOperationQueue new];
    _images.maxConcurrentOperationCount = 1;
    _images.qualityOfService = NSQualityOfServiceUserInitiated;
    UIScrollView *scroll = [UIScrollView new];
    scroll.alwaysBounceVertical = YES;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:scroll];
    UIStackView *column = [UIStackView new];
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 12;
    column.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:column];
    _collection = [[UISegmentedControl alloc] initWithItems:@[
        SGL(@"settings.home.layout.classic", @"Classic"), SGL(@"settings.player.landscape.cinema", @"Cinema")]];
    _collection.accessibilityIdentifier = @"retrine.collection";
    [_collection addTarget:self action:@selector(changeCollection) forControlEvents:UIControlEventValueChanged];
    [column addArrangedSubview:_collection];
    _sample = [SGModeSample new];
    [column addArrangedSubview:_sample];
    _eye = [UIButton buttonWithType:UIButtonTypeSystem];
    _eye.tintColor = UIColor.whiteColor;
    _eye.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    _eye.layer.cornerRadius = 22;
    _eye.translatesAutoresizingMaskIntoConstraints = NO;
    [_eye addTarget:self action:@selector(togglePhoto) forControlEvents:UIControlEventTouchUpInside];
    [_sample addSubview:_eye];
    _frameChoice = [[UISegmentedControl alloc] initWithItems:@[
        SGL(@"settings.home.title", @"Home"), SGL(@"settings.player.title", @"Player")]];
    _frameChoice.selectedSegmentIndex = 0;
    _frameChoice.accessibilityIdentifier = @"retrine.cinema.frame";
    _frameChoice.backgroundColor = [UIColor colorWithWhite:0 alpha:.72];
    _frameChoice.translatesAutoresizingMaskIntoConstraints = NO;
    [_frameChoice addTarget:self action:@selector(loadFrame) forControlEvents:UIControlEventValueChanged];
    [_sample addSubview:_frameChoice];
    for (NSInteger i = 0; i < 2; ++i) {
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swipe:)];
        swipe.direction = i ? UISwipeGestureRecognizerDirectionLeft : UISwipeGestureRecognizerDirectionRight;
        [_sample addGestureRecognizer:swipe];
    }

    _strip = [UIScrollView new];
    _strip.showsHorizontalScrollIndicator = NO;
    _strip.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [column addArrangedSubview:_strip];
    [self makeStrip];
    _name = caption(UIFontTextStyleTitle2, UIColor.whiteColor);
    _name.accessibilityTraits |= UIAccessibilityTraitHeader;
    _detail = caption(UIFontTextStyleSubheadline, UIColor.secondaryLabelColor);
    _credit = caption(UIFontTextStyleFootnote, UIColor.secondaryLabelColor);
    for (UILabel *label in @[_name, _detail, _credit]) {
        [column addArrangedSubview:label];
        [column setCustomSpacing:5 afterView:label];
    }
    [column setCustomSpacing:14 afterView:_credit];
    UILabel *strengthTitle = caption(UIFontTextStyleBody, UIColor.whiteColor);
    strengthTitle.text = SGL(@"settings.visual_mode.strength", @"Photo strength");
    _amount = caption(UIFontTextStyleSubheadline, UIColor.secondaryLabelColor);
    [_amount setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[strengthTitle, _amount]];
    row.spacing = 10;
    _strength = [UISlider new];
    _strength.maximumValue = 100;
    _strength.accessibilityLabel = strengthTitle.text;
    _strength.accessibilityIdentifier = @"retrine.mode.strength";
    [_strength addTarget:self action:@selector(adjust) forControlEvents:UIControlEventValueChanged];
    [_strength.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    _adjustment = [[UIStackView alloc] initWithArrangedSubviews:@[row, _strength]];
    _adjustment.axis = UILayoutConstraintAxisVertical;
    [column addArrangedSubview:_adjustment];
    _hint = caption(UIFontTextStyleFootnote, UIColor.secondaryLabelColor);
    [column addArrangedSubview:_hint];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *frame = scroll.frameLayoutGuide, *content = scroll.contentLayoutGuide;
    NSLayoutConstraint *width = [column.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-32];
    width.priority = 999;
    _homeHeight = [_sample.heightAnchor constraintEqualToAnchor:_sample.widthAnchor multiplier:0.83];
    _playerHeight = [_sample.heightAnchor constraintEqualToAnchor:_sample.widthAnchor multiplier:1.22];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:frame.widthAnchor],
        [column.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [column.topAnchor constraintEqualToAnchor:content.topAnchor constant:10],
        [column.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-28],
        width, [column.widthAnchor constraintLessThanOrEqualToConstant:460],
        _homeHeight,
        [_eye.widthAnchor constraintEqualToConstant:44], [_eye.heightAnchor constraintEqualToConstant:44],
        [_eye.topAnchor constraintEqualToAnchor:_sample.topAnchor constant:10],
        [_eye.trailingAnchor constraintEqualToAnchor:_sample.trailingAnchor constant:-10],
        [_frameChoice.leadingAnchor constraintEqualToAnchor:_sample.leadingAnchor constant:10],
        [_frameChoice.trailingAnchor constraintLessThanOrEqualToAnchor:_eye.leadingAnchor constant:-8],
        [_frameChoice.centerYAnchor constraintEqualToAnchor:_eye.centerYAnchor],
        [_strip.heightAnchor constraintEqualToConstant:92],
    ]];
    NSInteger initial = SGInt(SGKeyVisualMode, SGModeNormal);
    SGVisualMode mode = (NSUInteger)initial < SGModeCount ? (SGVisualMode)initial : SGModeNormal;
    _lastChoice[0] = SGModeFilmStyle(mode) ? SGModeNormal : mode;
    _lastChoice[1] = SGModeCinema(mode) ? mode : SGModeNightCity;
    _collection.selectedSegmentIndex = SGModeCinema(mode) ? 1 : 0;
    [self changeCollection];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(contrastChanged:)
        name:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil];
}

- (void)contrastChanged:(NSNotification *)note {
    [self refreshStrength];
}

- (void)makeStrip {
    NSMutableArray *chips = [NSMutableArray array];
    for (NSInteger i = 0; i < SGModeCount; ++i) {
        SGVisualMode mode = (SGVisualMode)i;
        _percent[i] = SGModePhotoStrength(mode);
        UIButton *chip = [UIButton buttonWithType:UIButtonTypeCustom];
        chip.tag = i;
        chip.accessibilityLabel = self.names[i];
        chip.accessibilityIdentifier = [NSString stringWithFormat:@"retrine.mode.%ld", (long)i];
        chip.imageView.contentMode = UIViewContentModeScaleAspectFill;
        chip.clipsToBounds = YES;
        chip.layer.cornerRadius = 10;
        chip.layer.borderColor = UIColor.whiteColor.CGColor;
        chip.backgroundColor = UIColor.secondarySystemBackgroundColor;
        chip.tintColor = UIColor.whiteColor;
        NSLayoutConstraint *chipWidth = [chip.widthAnchor constraintEqualToConstant:54];
        chipWidth.priority = 999; // The hidden collection collapses in the stack.
        chipWidth.active = YES;
        [chip.heightAnchor constraintEqualToConstant:80].active = YES;
        [chip addTarget:self action:@selector(pick:) forControlEvents:UIControlEventTouchUpInside];
        [chips addObject:chip];
        if (mode == SGModeNormal) {
            [chip setImage:[UIImage systemImageNamed:@"circle.lefthalf.filled"] forState:UIControlStateNormal];
            chip.imageView.contentMode = UIViewContentModeCenter;
            continue;
        }
        chip.contentHorizontalAlignment = UIControlContentHorizontalAlignmentFill;
        chip.contentVerticalAlignment = UIControlContentVerticalAlignmentFill;
    }
    _chips = [chips copy];
    UIStackView *items = [[UIStackView alloc] initWithArrangedSubviews:_chips];
    items.alignment = UIStackViewAlignmentCenter;
    items.spacing = 10;
    items.translatesAutoresizingMaskIntoConstraints = NO;
    [_strip addSubview:items];
    UILayoutGuide *content = _strip.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [items.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [items.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [items.topAnchor constraintEqualToAnchor:content.topAnchor],
        [items.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [items.heightAnchor constraintEqualToAnchor:_strip.frameLayoutGuide.heightAnchor],
    ]];
}

- (void)changeCollection {
    NSInteger group = _collection.selectedSegmentIndex;
    if (group < 0 || group > 1) return;
    for (UIButton *chip in _chips) {
        SGVisualMode mode = (SGVisualMode)chip.tag;
        const SGCinemaStyle *film = SGModeCinema(mode);
        chip.hidden = group ? !film : SGModeFilmStyle(mode);
        if (chip.hidden) continue;
        chip.accessibilityLabel = group ? film->film : self.names[mode];
        if (!mode || _thumbnailQueued[mode]) continue;
        _thumbnailQueued[mode] = YES;
        NSBundle *bundle = _bundle;
        __weak UIButton *weakChip = chip;
        [_images addOperationWithBlock:^{
            UIImage *photo = SGModePhotoPreview(bundle, mode);
            if (photo) dispatch_async(dispatch_get_main_queue(), ^{
                [weakChip setImage:photo forState:UIControlStateNormal];
            });
        }];
    }
    _frameChoice.selectedSegmentIndex = 0;
    [self selectMode:_lastChoice[group]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.navigationController.viewControllers.firstObject == self)
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
            target:self action:@selector(close)];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!_reveal || !_strip.bounds.size.width) return;
    _reveal = NO;
    UIButton *chip = _chips[_choice];
    [_strip scrollRectToVisible:CGRectInset([chip convertRect:chip.bounds toView:_strip], -8, 0) animated:NO];
}

- (void)dealloc {
    [_images cancelAllOperations];
}

- (void)pick:(UIButton *)chip {
    if (chip.tag != _choice) [self selectMode:(SGVisualMode)chip.tag];
}

- (void)swipe:(UISwipeGestureRecognizer *)swipe {
    BOOL left = swipe.direction == UISwipeGestureRecognizerDirectionLeft;
    BOOL rtl = self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    NSInteger step = left != rtl ? 1 : -1;
    for (NSInteger next = _choice + step; next >= 0 && next < SGModeCount; next += step) {
        if (_chips[next].hidden) continue;
        [self selectMode:(SGVisualMode)next];
        break;
    }
}

- (void)setPhotoOnly:(BOOL)photoOnly {
    _sample.panel.hidden = photoOnly;
    [_sample setNeedsLayout];
    _eye.accessibilityLabel = photoOnly ? SGL(@"settings.visual_mode.show_player", @"Show controls")
                                        : SGL(@"settings.visual_mode.show_photo", @"Show photo only");
    [_eye setImage:[UIImage systemImageNamed:photoOnly ? @"eye.slash" : @"eye"] forState:UIControlStateNormal];
    [self refreshStrength];
}

- (void)togglePhoto {
    [self setPhotoOnly:!_sample.panel.hidden];
}

- (void)refreshStrength {
    _amount.text = [NSString stringWithFormat:@"%ld%%", (long)_percent[_choice]];
    _strength.accessibilityValue = _amount.text;
    BOOL contrast = UIAccessibilityDarkerSystemColorsEnabled();
    _sample.scene.alpha = _sample.panel.hidden ? 1 : _sample.player
        ? SGModePlayerOpacity(_choice, contrast, _percent[_choice])
        : SGModeSceneLimit(_choice, contrast) * _percent[_choice] / 100.0;
}

- (void)adjust {
    _percent[_choice] = lround(_strength.value);
    if (_sample.panel.hidden) [self setPhotoOnly:NO];
    else [self refreshStrength];
}

- (void)selectMode:(SGVisualMode)mode {
    _choice = mode;
    _lastChoice[_collection.selectedSegmentIndex == 1] = mode;
    const SGCinemaStyle *film = SGModeCinema(mode);
    _frameChoice.hidden = !film;
    if (!film) _frameChoice.selectedSegmentIndex = 0;
    _reveal = YES;
    [self.view setNeedsLayout];
    for (UIButton *chip in _chips) {
        BOOL selected = chip.tag == mode;
        chip.layer.borderWidth = selected ? 3 : 0;
        chip.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    }
    _name.text = _collection.selectedSegmentIndex && film && !SGModeFilmStyle(mode)
        ? [NSString stringWithFormat:@"%@ · %@", self.names[mode], film->film] : self.names[mode];
    _detail.text = self.notes[mode];
    _hint.text = mode ? SGL(@"settings.visual_mode.footer", @"Swipe to compare. At 0% you keep the controls without the photo. Choose Default in Background to see photos. Switching modes requires a restart.") : nil;
    _hint.hidden = !mode;
    _eye.hidden = _adjustment.hidden = !mode;
    [_strength setThumbImage:SGRModeSliderThumb(mode) forState:UIControlStateNormal];
    _strength.minimumTrackTintColor = SGRModeRailInk(mode);
    _strength.value = _percent[mode];
    _sample.backgroundColor = !mode ? UIColor.secondarySystemBackgroundColor :
        mode == SGModeAeroDay || mode == SGModeLunaXP ? UIColor.whiteColor : UIColor.blackColor;
    [_sample showMode:mode name:_name.text];
    [self setPhotoOnly:mode && _sample.panel.hidden];
    [self loadFrame];
}

- (void)loadFrame {
    SGVisualMode mode = _choice;
    const SGCinemaStyle *film = SGModeCinema(mode);
    NSString *poster = film && _frameChoice.selectedSegmentIndex == 1 ? film->poster : nil;
    NSDictionary *credit = poster ? nil : SGModePhotoCredit(_bundle, mode);
    _credit.text = credit[@"archive"] ?: (credit ? [NSString stringWithFormat:@"%@ · %@", credit[@"artist"], credit[@"license"]] : nil);
    _credit.hidden = !_credit.text.length;
    [_requestedPhoto cancel];
    _requestedPhoto = nil;
    // Never show the previous film while a new player image is decoding.
    _sample.player = poster != nil;
    _sample.poster = poster && mode != SGModeNightCity;
    if (_playerHeight.active != _sample.player) {
        (_sample.player ? _homeHeight : _playerHeight).active = NO;
        (_sample.player ? _playerHeight : _homeHeight).active = YES;
    }
    _sample.scene.image = mode && !poster ? _chips[mode].currentImage : nil;
    [_sample setNeedsLayout];
    [self refreshStrength];
    if (!mode) return;
    NSBundle *bundle = _bundle;
    __weak SGModePickerController *weakSelf = self;
    NSBlockOperation *request = [NSBlockOperation blockOperationWithBlock:^{
        UIImage *photo = nil;
        if (poster && bundle) {
            UIImage *frame = [UIImage imageWithContentsOfFile:[bundle.resourcePath stringByAppendingPathComponent:poster]];
            photo = [frame imageByPreparingThumbnailOfSize:CGSizeMake(720, 850)];
        }
        BOOL hasPoster = photo != nil;
        if (!photo) photo = SGModePickerPhoto(bundle, mode);
        if (photo) dispatch_async(dispatch_get_main_queue(), ^{
            SGModePickerController *page = weakSelf;
            if (page && page->_choice == mode && (page->_frameChoice.selectedSegmentIndex == 1) == (poster != nil)) {
                page->_sample.poster = hasPoster && mode != SGModeNightCity;
                page->_sample.scene.image = photo;
                [page->_sample setNeedsLayout];
            }
        });
    }];
    request.queuePriority = NSOperationQueuePriorityVeryHigh;
    _requestedPhoto = request;
    [_images addOperation:request];
}

- (void)closeWithCompletion:(void (^)(void))completion {
    UINavigationController *nav = self.navigationController;
    if (nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
        if (completion && ![nav.transitionCoordinator animateAlongsideTransition:nil
            completion:^(id<UIViewControllerTransitionCoordinatorContext> context) { completion(); }]) completion();
    } else {
        [self dismissViewControllerAnimated:YES completion:completion];
    }
}

- (void)close {
    [self closeWithCompletion:nil];
}

- (void)save {
    SGVisualMode live = SGCurrentVisualMode();
    BOOL refresh = live && SGModePhotoStrength(live) != _percent[live];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *strengths = [NSMutableDictionary dictionary];
    for (NSInteger i = 1; i < SGModeCount; ++i) {
        if (_percent[i] != 100) strengths[SGModePhotoKey((SGVisualMode)i)] = @(_percent[i]);
    }
    if (![strengths isEqualToDictionary:[defaults dictionaryForKey:SGKeyModeStrengths] ?: @{}]) {
        if (strengths.count) [defaults setObject:strengths forKey:SGKeyModeStrengths];
        else [defaults removeObjectForKey:SGKeyModeStrengths];
        SGPrefsChanged();
    }
    if (_choice != SGInt(SGKeyVisualMode, SGModeNormal)) {
        SGRestartWillChange(SGKeyVisualMode, ^id { return @(SGInt(SGKeyVisualMode, SGModeNormal)); });
        SGSetInt(SGKeyVisualMode, _choice);
    }
    if (refresh) [NSNotificationCenter.defaultCenter postNotificationName:SGModeStrengthDidChange object:nil];
    if (_choice == live) [self close];
    else [self closeWithCompletion:^{
        SGOfferRestart(SGL(@"settings.visual_mode.restart", @"Restart Spotify to apply the new mode."));
    }];
}
@end

UIViewController *SGModePicker(NSArray<NSString *> *names, NSArray<NSString *> *notes) {
    SGModePickerController *page = [SGModePickerController new];
    page.names = names;
    page.notes = notes;
    return page;
}