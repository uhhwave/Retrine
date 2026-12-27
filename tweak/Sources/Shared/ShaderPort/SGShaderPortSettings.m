// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
#import "SGShaderPort.h"
#import "SGPortInput.h"
#import "SGPortPerformance.h"
#import "SGPortBenchmark.h"
#import "SGPortGallery.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"

UIImage *SGCloverTile(void) {
    static UIImage *tile;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGRect box = CGRectMake(0, 0, 29, 29);
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:box.size];
        tile = [[renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [[UIColor colorWithRed:.045 green:.075 blue:.065 alpha:1] setFill];
            [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:7] fill];
            CGContextRef c = ctx.CGContext;
            CGContextTranslateCTM(c, 14.5, 14.5);
            CGContextRotateCTM(c, -M_PI / 12);
            UIBezierPath *leaf = [UIBezierPath bezierPath];
            [leaf moveToPoint:CGPointMake(0, -.55)];
            [leaf addCurveToPoint:CGPointMake(0, -9.5) controlPoint1:CGPointMake(-10, -7)
                     controlPoint2:CGPointMake(-3.2, -14)];
            [leaf addCurveToPoint:CGPointMake(0, -.55) controlPoint1:CGPointMake(3.2, -14)
                     controlPoint2:CGPointMake(10, -7)];
            [leaf closePath];
            for (int i = 0; i < 4; i++) {
                [[UIColor colorWithRed:.18 green:i % 2 ? .78 : .95 blue:.48 alpha:1] setFill];
                [leaf fill];
                CGContextRotateCTM(c, M_PI_2);
            }
        }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    });
    return tile;
}

static NSString *spotTitle(SGShaderPortSpot spot) {
    switch (spot) {
        case SGShaderPortSpotPlayer: return SGL(@"clover.settings.player", @"Player shader");
        case SGShaderPortSpotTabBar: return SGL(@"settings.tabbar.shader.title", @"Tab bar shader");
        case SGShaderPortSpotLyrics: return SGL(@"clover.settings.lyrics", @"Lyrics shader");
        case SGShaderPortSpotLockScreen: return SGL(@"clover.settings.lock", @"Lock Screen shader");
    }
}

static NSString *spotSubtitle(SGShaderPortSpot spot) {
    switch (spot) {
        case SGShaderPortSpotPlayer: return SGL(@"clover.settings.player_note", @"Draws over the player background");
        case SGShaderPortSpotTabBar: return SGL(@"settings.tabbar.shader.subtitle", @"Choose an effect behind, inside or above the glass, even when the fade is off.");
        case SGShaderPortSpotLyrics: return SGL(@"clover.settings.lyrics_note", @"Styles lyrics or their background in the player, full screen and landscape");
        case SGShaderPortSpotLockScreen: return SGL(@"clover.settings.lock_note", @"Replaces Lock Screen artwork and lyrics until turned off");
    }
    return nil;
}

static void setParameter(SGShaderPortSpot spot, SGPortShaderParam *p, float value) {
    p.value = value;
    for (SGPortShaderParam *live in SGShaderPortPick(spot).params)
        if ([live.preference isEqual:p.preference]) live.value = value;
}

@interface SGPortParameterPage : SGModPage
@end
@implementation SGPortParameterPage
- (void)sceneChanged:(NSNotification *)note { [self tick]; }
@end

static void fillParameters(SGShaderPortSpot spot, SGModPage *page) {
    SGPortShader *shader = SGShaderPortPick(spot);
    NSMutableArray *rows = [NSMutableArray array];
    for (SGPortShaderParam *p in shader.params) {
        void (^change)(double) = ^(double value) {
            if (p.value == (float)value) return;
            setParameter(spot, p, value);
            [NSUserDefaults.standardUserDefaults setDouble:value forKey:p.preference];
            [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortDidChangeNotification object:@(spot)];
        };
        SGModRow *row = nil;
        if (p.color) {
            row = SGStatActionRow(p.label, nil, ^{ return [NSString stringWithFormat:@"#%06X",(unsigned)p.value]; }, ^{
                SGPickColor(p.label,p.value,^(NSInteger rgb) { change(rgb); });
            });
            row.swatch = ^{ return SGColorRGB(p.value); };
        } else if (p.toggle || p.options.count) {
            NSArray *choices = p.toggle ? @[SGL(@"common.off", @"Off"), SGL(@"common.on", @"On")] : p.options;
            row = SGMenuRow(p.label,choices,^{
                return choices[MIN((NSUInteger)MAX(0,p.value),choices.count-1)];
            },^(NSInteger index) { change(index); });
        } else if (p.maximum > p.minimum && p.step > 0) {
            row = SGSliderRow(p.label,nil,p.minimum,p.maximum,p.step,^{ return (double)p.value; },change,
                ^(double value) { return [NSString stringWithFormat:@"%.4g",value]; });
        }
        if (row) [rows addObject:row];
    }
    if (rows.count) {
        [rows addObject:SGActionRow(SGL(@"clover.settings.reset", @"Reset to defaults"),nil,^{
            if (shader.bundledSceneVideo && !SGEnabled(SGPortSceneVideoPreference(shader))) {
                SGSetEnabled(SGPortSceneVideoPreference(shader), YES);
                [NSNotificationCenter.defaultCenter postNotificationName:SGPortSceneVideoChanged object:shader];
            }
            for (SGPortShaderParam *p in shader.params) {
                [NSUserDefaults.standardUserDefaults removeObjectForKey:p.preference];
                setParameter(spot, p, p.initial);
            }
            [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortDidChangeNotification object:@(spot)];
        })];
    }
    if (shader.usesSceneVideo) {
        if (shader.bundledSceneVideo) {
            NSString *key = SGPortSceneVideoPreference(shader);
            SGModRow *movie = SGBlockSwitchRow(SGL(@"settings.clover.bundled_video", @"Use included video"),
                SGL(@"settings.clover.bundled_hint", @"Loops silently offline. Turn off to use the original animation."),
                ^BOOL { return SGEnabled(key); }, ^(BOOL on) {
                    SGSetEnabled(key, on);
                    [NSNotificationCenter.defaultCenter postNotificationName:SGPortSceneVideoChanged object:shader];
                });
            movie.visible = ^BOOL { return !SGPortSceneVideoURL(shader); };
            [rows addObject:movie];
        }
        [rows addObject:SGActionRow(SGL(@"settings.clover.video", @"Choose scene video"),
            SGL(@"settings.clover.video_hint", @"Loop a silent clip from Files, up to 30 seconds. It stays on this device."),
            ^{ SGPortChooseSceneVideo(shader); })];
        SGModRow *remove = SGActionRow(SGL(@"settings.clover.video_remove", @"Remove scene video"), nil, ^{
            SGPortRemoveSceneVideo(shader);
        });
        remove.visible = ^BOOL { return SGPortSceneVideoURL(shader) != nil; };
        [rows addObject:remove];
        [NSNotificationCenter.defaultCenter addObserver:page selector:@selector(sceneChanged:) name:SGPortSceneVideoChanged object:shader];
    }
    page.title = shader.name ?: spotTitle(spot);
    NSString *intro = rows.count ? nil : SGL(@"clover.settings.no_params", @"Select a shader with adjustable parameters first.");
    NSArray *sections = rows.count ? @[SGSection(nil,rows)] : @[];
    [page updateIntro:intro sections:sections];
}

static UIViewController *parameters(SGShaderPortSpot spot) {
    SGModPage *page = [[SGPortParameterPage alloc] initWithTitle:spotTitle(spot) intro:nil sections:@[] footer:nil];
    __weak SGModPage *pending = page;
    SGShaderPortWhenReady(^{
        SGModPage *current = pending;
        if (current) fillParameters(spot, current);
    });
    return page;
}

#pragma mark - tab bar preview

static const CGFloat kTabCardTop = 8, kTabCardHeight = 132, kTabCardRadius = 22, kTabNoteGap = 8, kTabNoteBottom = 12;
static const CGFloat kTabPillHeight = 62, kTabPillBottom = 14, kTabPillWidest = 380, kTabPillSides = 12;
static const CGFloat kTabLensInsetX = 4, kTabLensInsetY = 5;
static const NSTimeInterval kTabLensSeconds = .42;

@class SGPortTabPreview;

@interface SGPortTabPlate : UIView <SGPortRailHost>
@property (nonatomic) SGPortPlates plate;
@property (nonatomic, weak) SGPortTabPreview *preview;
@end

@interface SGPortTabItem : UIView
@property (nonatomic, readonly) UIImageView *icon;
@property (nonatomic, readonly) UILabel *label;
@property (nonatomic, copy) dispatch_block_t activate;
@end

// A dark glass bar of mock tabs over real behind, glass and front plates: a tap switches tabs and a finger on
// the bar presses it, so the picked shader answers here the way it does on the live bar.
@interface SGPortTabPreview : UIView
@property (nonatomic, readonly) UIView *pane;
@property (nonatomic, readonly) NSInteger from, to;
@property (nonatomic, readonly) float origin, destination;
@property (nonatomic, readonly) CFTimeInterval selected, pressed;
@property (nonatomic, readonly) CGPoint point;
@property (nonatomic, readonly) BOOL down;
@end

@implementation SGPortTabPlate
- (SGPortRail)railAt:(CFTimeInterval)now {
    SGPortTabPreview *preview = self.preview;
    UIView *pane = preview.pane;
    CGRect box = [pane convertRect:pane.bounds toView:self];
    CGFloat radius = pane.layer.cornerRadius, height = self.bounds.size.height;
    CGPoint press = [self convertPoint:preview.point fromView:preview];
    return (SGPortRail){
        .plane = self.plate == SGPlateBehind ? 0 : self.plate == SGPlateGlass ? 1 : 2,
        .rect = {box.origin.x, height-CGRectGetMaxY(box), box.size.width, box.size.height},
        .corners = {radius,radius,radius,radius},
        .origin = preview.origin,
        .selection = {preview.from, preview.to, preview.selected ? now-preview.selected : 10000, preview.destination},
        .press = {press.x, height-press.y, preview.down, preview.pressed ? now-preview.pressed : 10000}
    };
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    SGShaderPortAttach(self, SGShaderPortSpotTabBar, NO);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    SGPortShader *pick = SGShaderPortPick(SGShaderPortSpotTabBar);
    if (pick) self.alpha = [pick opacityOnPlate:self.plate];
    SGShaderPortAttach(self, SGShaderPortSpotTabBar, NO);
}
@end

@implementation SGPortTabItem
- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.userInteractionEnabled = NO;
    UIImageSymbolConfiguration *shape = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold];
    _icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:shape]];
    _icon.contentMode = UIViewContentModeCenter;
    _label = [UILabel new];
    _label.text = title;
    _label.font = [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold];
    _label.textAlignment = NSTextAlignmentCenter;
    _label.adjustsFontSizeToFitWidth = YES;
    _label.minimumScaleFactor = .7;
    [self addSubview:_icon];
    [self addSubview:_label];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = title;
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    _icon.frame = CGRectMake(0, size.height/2-17, size.width, 20);
    _label.frame = CGRectMake(2, size.height/2+5, size.width-4, 13);
}
- (BOOL)accessibilityActivate {
    self.activate();
    return YES;
}
@end

@implementation SGPortTabPreview {
    UIView *_card, *_lens;
    CAGradientLayer *_shade;
    NSArray<UIView *> *_filler;
    NSArray<SGPortTabItem *> *_items;
    NSArray<SGPortTabPlate *> *_plates;
    SGPortObserver *_observer;
    UILabel *_note;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _card = [UIView new];
    _card.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _card.layer.cornerRadius = kTabCardRadius;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.clipsToBounds = YES;
    _shade = [CAGradientLayer layer];
    _shade.colors = @[(id)[UIColor colorWithRed:.11 green:.12 blue:.16 alpha:1].CGColor,
                      (id)[UIColor colorWithRed:.02 green:.02 blue:.03 alpha:1].CGColor];
    [_card.layer addSublayer:_shade];
    NSMutableArray *filler = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        UIView *shape = [UIView new];
        shape.backgroundColor = [UIColor colorWithWhite:1 alpha:i ? .06 : .09];
        shape.layer.cornerCurve = kCACornerCurveContinuous;
        [_card addSubview:shape];
        [filler addObject:shape];
    }
    _filler = filler;
    _pane = [UIView new];
    _pane.backgroundColor = [UIColor colorWithWhite:1 alpha:.08];
    _pane.layer.borderWidth = .5;
    _pane.layer.borderColor = [UIColor colorWithWhite:1 alpha:.18].CGColor;
    _pane.layer.cornerCurve = kCACornerCurveContinuous;
    _lens = [UIView new];
    _lens.userInteractionEnabled = NO;
    _lens.backgroundColor = [UIColor colorWithWhite:1 alpha:.12];
    _lens.layer.cornerCurve = kCACornerCurveContinuous;
    [_pane addSubview:_lens];
    NSArray *titles = @[SGL(@"settings.tabbar.tab.home", @"Home"), SGL(@"settings.tabbar.tab.search", @"Search"),
                        SGL(@"settings.tabbar.tab.library", @"Your Library"), SGL(@"radio.title", @"Radio")];
    NSArray *symbols = @[@"house.fill", @"magnifyingglass", @"books.vertical.fill", @"dot.radiowaves.left.and.right"];
    __weak SGPortTabPreview *weak = self;
    NSMutableArray *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles.count; i++) {
        SGPortTabItem *item = [[SGPortTabItem alloc] initWithTitle:titles[i] symbol:symbols[i]];
        item.activate = ^{
            [weak pickTab:i];
            [weak wake];
        };
        [_pane addSubview:item];
        [items addObject:item];
    }
    _items = items;
    NSMutableArray *plates = [NSMutableArray array];
    for (SGPortPlates plate = SGPlateBehind; plate <= SGPlateFront; plate <<= 1) {
        SGPortTabPlate *view = [SGPortTabPlate new];
        view.plate = plate;
        view.preview = self;
        view.userInteractionEnabled = NO;
        if (plate == SGPlateBehind) [_card addSubview:view];
        else {
            view.clipsToBounds = YES;
            view.layer.cornerCurve = kCACornerCurveContinuous;
            if (plate == SGPlateGlass) [_pane insertSubview:view atIndex:0];
            else [_pane addSubview:view];
        }
        [plates addObject:view];
    }
    _plates = plates;
    [_card addSubview:_pane];
    _observer = [SGPortObserver new];
    _observer.sample = ^(UITouch *touch, UITouchPhase phase) { [weak touch:touch phase:phase]; };
    [_pane addGestureRecognizer:_observer];
    _note = [UILabel new];
    _note.numberOfLines = 0;
    _note.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    _note.adjustsFontForContentSizeCategory = YES;
    _note.textColor = UIColor.secondaryLabelColor;
    _note.text = spotSubtitle(SGShaderPortSpotTabBar);
    [self addSubview:_card];
    [self addSubview:_note];
    _destination = _origin = [self targetOf:0];
    [self paint];
    return self;
}

// The slot a tab shows in, which is also the tab shown in that slot.
- (NSUInteger)slotOf:(NSUInteger)index {
    BOOL flipped = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    return flipped ? _items.count-1-index : index;
}

- (float)targetOf:(NSUInteger)index {
    return ([self slotOf:index]+.5f)/_items.count;
}

- (CGRect)slotRect:(NSUInteger)index {
    CGFloat width = _pane.bounds.size.width/_items.count;
    return CGRectMake([self slotOf:index]*width, 0, width, _pane.bounds.size.height);
}

- (CGFloat)noteHeightForWidth:(CGFloat)width {
    return ceil([_note sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
}

- (CGSize)sizeThatFits:(CGSize)size {
    CGFloat inner = size.width-self.layoutMargins.left-self.layoutMargins.right;
    return CGSizeMake(size.width, kTabCardTop+kTabCardHeight+kTabNoteGap+[self noteHeightForWidth:inner]+kTabNoteBottom);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    UIEdgeInsets margins = self.layoutMargins;
    CGFloat width = MAX(0, self.bounds.size.width-margins.left-margins.right);
    _card.frame = CGRectMake(margins.left, kTabCardTop, width, kTabCardHeight);
    _shade.frame = _card.bounds;
    CGFloat inset = kTabPillSides+6;
    _filler[0].frame = CGRectMake(inset, inset, 40, 40);
    _filler[1].frame = CGRectMake(inset+52, inset+6, MAX(0, width*.45), 10);
    _filler[2].frame = CGRectMake(inset+52, inset+24, MAX(0, width*.3), 8);
    for (UIView *shape in _filler) shape.layer.cornerRadius = MIN(8, shape.bounds.size.height/2);
    CGFloat pill = MAX(0, MIN(width-2*kTabPillSides, kTabPillWidest));
    _pane.frame = CGRectMake((width-pill)/2, kTabCardHeight-kTabPillBottom-kTabPillHeight, pill, kTabPillHeight);
    _pane.layer.cornerRadius = kTabPillHeight/2;
    for (SGPortTabPlate *plate in _plates) {
        plate.frame = plate.plate == SGPlateBehind ? _card.bounds : _pane.bounds;
        if (plate.plate != SGPlateBehind) plate.layer.cornerRadius = _pane.layer.cornerRadius;
    }
    for (NSUInteger i = 0; i < _items.count; i++) _items[i].frame = [self slotRect:i];
    [self placeLens];
    _note.frame = CGRectMake(margins.left, CGRectGetMaxY(_card.frame)+kTabNoteGap, width, [self noteHeightForWidth:width]);
}

- (void)placeLens {
    _lens.frame = CGRectInset([self slotRect:_to], kTabLensInsetX, kTabLensInsetY);
    _lens.layer.cornerRadius = _lens.bounds.size.height/2;
}

- (void)paint {
    for (NSUInteger i = 0; i < _items.count; i++) {
        BOOL on = (NSInteger)i == _to;
        UIColor *ink = [UIColor colorWithWhite:1 alpha:on ? 1 : .55];
        _items[i].icon.tintColor = ink;
        _items[i].label.textColor = ink;
        _items[i].accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
    }
}

- (void)pickTab:(NSUInteger)index {
    if ((NSInteger)index == _to) return;
    _from = _to;
    _to = index;
    _selected = CACurrentMediaTime();
    _origin = _destination;
    _destination = [self targetOf:index];
    dispatch_block_t move = ^{
        [self placeLens];
        [self paint];
    };
    if (UIAccessibilityIsReduceMotionEnabled()) move();
    else [UIView animateWithDuration:kTabLensSeconds delay:0 usingSpringWithDamping:.82 initialSpringVelocity:0
                             options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                          animations:move completion:nil];
}

- (void)touch:(UITouch *)touch phase:(UITouchPhase)phase {
    _point = [touch locationInView:self];
    if (phase != UITouchPhaseMoved) {
        _down = phase == UITouchPhaseBegan;
        _pressed = CACurrentMediaTime();
    }
    CGPoint spot = [touch locationInView:_pane];
    if (phase == UITouchPhaseEnded && CGRectContainsPoint(_pane.bounds, spot)) {
        NSUInteger slot = MIN(_items.count-1, (NSUInteger)(spot.x/(_pane.bounds.size.width/_items.count)));
        [self pickTab:[self slotOf:slot]];
    }
    [self wake];
}

- (void)wake {
    for (SGPortTabPlate *plate in _plates) SGPortWakeRail(plate);
}
@end

static NSString *layerBadges(SGPortShader *shader) {
    NSMutableArray<NSString *> *badges = [NSMutableArray array];
    if (shader.plates & SGPlateBehind) [badges addObject:SGL(@"clover.layer.behind", @"Behind")];
    if (shader.plates & SGPlateGlass) [badges addObject:SGL(@"clover.layer.glass", @"Glass")];
    if (shader.plates & SGPlateFront) [badges addObject:SGL(@"clover.layer.front", @"Front")];
    if (shader.usesPress) [badges addObject:SGL(@"clover.layer.touch", @"Reacts to touch")];
    return badges.count ? [badges componentsJoinedByString:@" · "] : nil;
}

// The spot's picker: Off, then the imported shaders of that kind with a checkmark against the one
// in use. A file the store marked broken shows grayed out with the reason, whatever its kind, so
// an import that did not take says why without leaving the app.
static void fillPicker(SGShaderPortSpot spot, SGModPage *page, SGModSection *choices) {
    // SGModPage's readValues updates value labels, not checked accessories.
    __weak SGModPage *picker = page;
    void (^select)(SGPortShader *) = ^(SGPortShader *shader) {
        SGShaderPortSetPick(spot, shader.identifier);
        [UIView performWithoutAnimation:^{ [picker.tableView reloadData]; }];
    };
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    SGModRow *off = SGActionRow(SGL(@"common.off", @"Off"), nil, ^{
        select(nil);
    });
    off.checked = ^{
        return [SGShaderPortPickIdentifier(spot) isEqualToString:@"off"];
    };
    [rows addObject:off];
    for (SGPortShader *shader in SGShaderPortLibrary()) {
        BOOL broken = shader.problem.length > 0;
        if (shader.spot != spot) continue;
        NSString *note = broken ? shader.problem : shader.lockStyle ? SGL(@"clover.settings.card", @"Synced Lock Screen card") :
            spot == SGShaderPortSpotTabBar ? layerBadges(shader) : nil;
        SGModRow *row = SGActionRow(shader.name, note, ^{
            if (broken) return;
            select(shader);
        });
        row.checked = ^{
            return [SGShaderPortPickIdentifier(spot) isEqualToString:shader.identifier];
        };
        if (broken) row.color = UIColor.secondarySystemFillColor;
        [rows addObject:row];
    }
    choices.rows = rows;
}

static SGModRow *importRow(BOOL forBar, dispatch_block_t refreshed) {
    SGModRow *row = SGActionRow(SGL(@"clover.settings.import", @"Import shader from Files"),
        forBar ? SGL(@"clover.settings.formats", @"WGSL draft ZIP, Workshop JSON or Metal source") :
            SGL(@"clover.pack.formats", @"A whole pack as a ZIP, or one shader"),
        ^{ SGShaderPortImport(forBar, refreshed); });
    row.symbol = @"square.and.arrow.down";
    row.tint = UIColor.systemGreenColor;
    return row;
}

static UIViewController *pickPage(SGShaderPortSpot spot) {
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    if (spot != SGShaderPortSpotLockScreen)
        [sections addObject:SGSection(nil,@[SGPageRow(SGL(@"clover.settings.adjust", @"Adjust selected shader"),^{ return parameters(spot); })])];
    else {
        SGModRow *dim = SGOptionRow(SGL(@"settings.lockscreen.dim_artwork.title", @"Dim the whole artwork"),
            SGL(@"settings.lockscreen.dim_artwork.subtitle", @"Blurs and darkens the whole artwork, moving artwork included, and floats the lyrics over it instead of shading only around them."), SGKeyLockScreenDimArtwork);
        dim.changed = ^(BOOL on) { SGShaderPortChanged(); };
        SGModRow *trace = SGOptionRow(SGL(@"settings.clover.trace", @"Highlight sung words"),
            SGL(@"settings.clover.trace_note", @"Follow the words on Messages, Duotone and Newspaper cards."), SGKeyShaderPortCardTrace);
        trace.changed = dim.changed;
        [sections addObject:SGSection(nil, @[dim, trace])];
    }
    SGModSection *choices = SGSection(nil, @[]);
    [sections addObject:choices];
    SGCloverPicker *page = [[SGCloverPicker alloc] initWithTitle:spotTitle(spot) intro:nil sections:sections footer:nil];
    page.spot = spot;
    if (spot == SGShaderPortSpotTabBar) page.headerPreview = [SGPortTabPreview new];
    __weak SGCloverPicker *picker = page;
    dispatch_block_t refresh = ^{
        SGCloverPicker *current = picker;
        if (!current) return;
        fillPicker(spot, current, choices);
        [current reloadGallery];
        if (current.isViewLoaded) [current tick];
    };
    page.openParameters = ^UIViewController *{ return parameters(spot); };
    page.triggerImport = ^{ SGShaderPortImport(spot == SGShaderPortSpotTabBar, refresh); };
    if (spot == SGShaderPortSpotTabBar)
        sections.firstObject.rows = [sections.firstObject.rows arrayByAddingObject:importRow(YES,refresh)];
    SGShaderPortWhenReady(^{
        refresh();
        SGCloverPicker *current = picker;
        if (!current) return;
        current.reloadShaders = refresh;
        [NSNotificationCenter.defaultCenter addObserver:current selector:@selector(libraryChanged:) name:SGShaderPortDidChangeNotification object:nil];
    });
    return page;
}

static SGModRow *pickRow(SGShaderPortSpot spot, NSString *symbol, UIColor *tint) {
    SGModRow *row = SGPageRow(spotTitle(spot), ^UIViewController *{ return pickPage(spot); });
    row.whenPageReady = ^(dispatch_block_t ready) { SGShaderPortWhenReady(ready); };
    row.subtitle = spotSubtitle(spot);
    row.symbol = symbol;
    row.tint = tint;
    row.value = ^NSString *{
        if (spot == SGShaderPortSpotLockScreen && SGShaderPortOn()) {
            NSString *status = SGShaderPortPick(spot).clipStatus;
            if (status) return status;
        }
        return SGShaderPortPickName(spot);
    };
    if (spot != SGShaderPortSpotTabBar) row.waitsOn = SGKeyShaderPort;
    return row;
}

SGModRow *SGShaderPortBarRow(void) {
    return SGSearchIdentified(pickRow(SGShaderPortSpotTabBar, @"rectangle.3.group.fill", UIColor.systemIndigoColor), SGKeyShaderPortTabBar);
}

static SGModRow *performanceRow(void) {
    NSString *title = SGL(@"clover.performance.title", @"Performance");
    NSArray *names = @[SGL(@"clover.performance.auto", @"Automatic"), SGL(@"clover.performance.saver", @"Battery Saver"),
                       SGL(@"clover.performance.balanced", @"Balanced"), SGL(@"clover.performance.quality", @"Quality")];
    SGModRow *entry = SGPageRow(title, ^UIViewController *{
        __block __weak SGModPage *picker;
        NSMutableArray *rows = [NSMutableArray array];
        for (NSInteger mode = SGAutomatic; mode <= SGQuality; mode++) {
            SGPerformanceLimits limits = SGLimits(mode, NSProcessInfoThermalStateNominal);
            NSString *detail = mode == SGAutomatic
                ? [NSString stringWithFormat:SGL(@"clover.performance.device", @"On this device: %@"), names[SGDeviceMode(MTLCreateSystemDefaultDevice())]]
                : mode == SGQuality
                ? [NSString stringWithFormat:SGL(@"clover.performance.full", @"Up to %ld FPS · Original shader resolution"), (long)limits.fps]
                : [NSString stringWithFormat:SGL(@"clover.performance.scaled", @"Up to %ld FPS · %ld%% player resolution"), (long)limits.fps, lround(limits.scale * 100)];
            SGModRow *row = SGActionRow(names[mode], detail, ^{
                SGSetInt(SGPerformanceKey, mode);
                [NSNotificationCenter.defaultCenter postNotificationName:SGPerformanceChanged object:nil];
                [picker.tableView reloadData];
            });
            row.checked = ^BOOL{ return SGSelectedMode() == mode; };
            [rows addObject:row];
        }
        SGModRow *optimize = SGOptionRow(SGL(@"clover.performance.optimize", @"Optimize shaders"),
            SGL(@"clover.performance.optimize_note", @"Tightens render scale and reacts sooner to heavy GPU load to keep playback smooth."), SGKeyShaderPortOptimize);
        optimize.symbol = @"bolt.shield.fill";
        optimize.tint = UIColor.systemTealColor;
        optimize.changed = ^(BOOL on) {
            [NSNotificationCenter.defaultCenter postNotificationName:SGPerformanceChanged object:nil];
        };

        SGModRow *heat = SGOptionRow(SGL(@"clover.performance.heat", @"Ignore heat"),
            SGL(@"clover.performance.heat_note", @"Skips Fair and Serious thermal slowdown. Critical heat and Low Power Mode still pause effects."), SGKeyShaderPortHeatOverride);
        heat.symbol = @"thermometer.sun.fill";
        heat.tint = UIColor.systemOrangeColor;
        heat.changed = ^(BOOL on) {
            [NSNotificationCenter.defaultCenter postNotificationName:SGPerformanceChanged object:nil];
        };

        SGModRow *benchmark = SGPageRow(SGL(@"clover.benchmark.title", @"Shader benchmark"), ^UIViewController *{
            SGPortBenchmarkController *vc = [SGPortBenchmarkController new];
            vc.onApply = ^(SGPerformanceMode mode) {
                [picker.tableView reloadData];
            };
            return vc;
        });
        benchmark.subtitle = SGL(@"clover.benchmark.row_note", @"Measure local Metal GPU speed and recommend a preset");
        benchmark.symbol = @"gauge.with.needle";
        benchmark.tint = UIColor.systemBlueColor;
        benchmark.value = ^NSString *{
            SGPortBenchmarkResult *saved = [SGPortBenchmarkResult lastSavedResult];
            return saved ? SGPortPerformanceModeName(saved.recommendedMode) : SGL(@"clover.benchmark.not_run", @"Not run");
        };

        SGModRow *debugHUD = SGOptionRow(SGL(@"clover.performance.debug_hud", @"Shader debug HUD"),
            SGL(@"clover.performance.debug_hud_note", @"Show live GPU frame time, FPS, scale, slowdown reasons, and touch/element counts."), SGKeyShaderPortDebugHUD);
        debugHUD.symbol = @"ladybug.fill";
        debugHUD.tint = UIColor.systemPurpleColor;
        debugHUD.changed = ^(BOOL on) {
            [NSNotificationCenter.defaultCenter postNotificationName:SGPerformanceChanged object:nil];
        };

        NSArray *sections = @[
            SGSection(nil, rows),
            SGNotedSection(nil, @[optimize, heat],
                SGL(@"clover.performance.note", @"By default, effects slow down or pause as the device heats up. Even with this on, critical heat or Low Power Mode pauses effects. Demanding shaders may run more slowly.")),
            SGSection(nil, @[benchmark, debugHUD]),
        ];
        SGModPage *page = [[SGModPage alloc] initWithTitle:title intro:nil sections:sections footer:nil];
        picker = page;
        return page;
    });
    entry.symbol = @"speedometer";
    entry.tint = UIColor.systemGreenColor;
    entry.value = ^NSString *{ return names[SGSelectedMode()]; };
    return entry;
}

NSArray<SGModSection *> *SGShaderPortSections(void) {
    SGModRow *toggle = SGOptionRow(SGL(@"clover.settings.enable", @"Enable Clover"), SGRedesignedUI()
        ? SGL(@"clover.settings.select", @"Select a shader for each surface below")
        : SGL(@"clover.settings.redesign", @"Enable Redesigned UI and restart Spotify for in-app shaders"), SGKeyShaderPort);
    toggle.changed = ^(BOOL on) { SGShaderPortChanged(); };
    toggle.symbol = SGCloverSymbol;
    toggle.tint = UIColor.systemGreenColor;
    toggle.tileImage = SGCloverTile();
    toggle.info = SGL(@"clover.settings.info", @"Import a shader pack or WGSL draft ZIP, Workshop JSON package or Metal file from Files. Clover compiles shaders on your device. They can react to the music, playback position and cover colors. Lock Screen videos are prepared while Spotify is active.");

    SGModRow *hdr = SGOptionRow(SGL(@"clover.settings.hdr", @"HDR highlights"),
        SGL(@"clover.settings.hdr.subtitle", @"Make bright areas of live shaders shine more on supported displays"), SGKeyShaderPortHDR);
    hdr.symbol = @"sun.max.fill";
    hdr.tint = UIColor.systemOrangeColor;
    hdr.changed = ^(BOOL on) { SGShaderPortChanged(); };

    SGModRow *rescan = SGActionRow(SGL(@"clover.settings.rescan", @"Rescan library"), nil, ^{
        if (!SGShaderPortLibraryLoading()) SGShaderPortReloadLibrary();
    });
    rescan.value = ^NSString *{
        NSUInteger imported = 0, broken = 0;
        NSArray *library = SGShaderPortLibrary();
        if (SGShaderPortLibraryLoading()) return @"…";
        for (SGPortShader *shader in library) {
            if (![shader.identifier hasPrefix:@"builtin:"] && !shader.bundledTabEffect && !shader.bundledLyricVisualiser) imported++;
            if (shader.problem) broken++;
        }
        return broken ? [NSString stringWithFormat:SGL(@"clover.settings.issues", @"Issues: %lu"), (unsigned long)broken]
                      : [NSString stringWithFormat:SGL(@"clover.settings.count", @"Imported: %lu"), (unsigned long)imported];
    };

    NSMutableArray *rows = [@[
        pickRow(SGShaderPortSpotPlayer, @"music.note.house.fill", UIColor.systemPurpleColor),
        pickRow(SGShaderPortSpotLyrics, @"music.quarternote.3", UIColor.systemPinkColor),
    ] mutableCopy];
    if (@available(iOS 26.0, *))
        [rows addObject:pickRow(SGShaderPortSpotLockScreen, @"lock.fill", UIColor.systemBlueColor)];
    rescan.symbol = @"arrow.clockwise";
    rescan.tint = UIColor.systemOrangeColor;
    return @[
        SGSection(nil, @[toggle, performanceRow(), hdr]),
        SGSection(nil, rows),
        SGNotedSection(nil, @[importRow(NO,nil), rescan], SGL(@"clover.settings.power", @"Effects pause in Low Power Mode or when the device gets too hot.")),
        SGSection(nil, @[
            SGWithSymbol(SGLinkRow(SGL(@"clover.settings.github", @"GitHub"), nil, @"https://github.com/SpyGdev/Clover"), @"chevron.left.forwardslash.chevron.right"),
            SGWithSymbol(SGLinkRow(SGL(@"clover.settings.telegram", @"Telegram"), nil, @"https://t.me/spyg_vault"), @"paperplane"),
            SGWithSymbol(SGLinkRow(SGL(@"clover.settings.discord", @"Discord"), nil, @"https://discord.gg/JsJBJE4AvX"), @"bubble.left.and.bubble.right")
        ])
    ];
}
