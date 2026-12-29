// The Saved in sheet as a Mac Catalyst app; no simulator: SaveFolderGlass.x and SGRPlainCheck.x (through Logos) run
// over stand-ins matching the live 13pro FLEX tree (modal dimming sibling + UIDropShadowView + sheet-view -> dark wash
// wrapper -> ATPContainerViewController / ATPContainerView with top bar Cancel/Done/NewPlaylistButton -> ATPMainView
// with SPTEncoreLabel header, ManageDefaultsButton, search bar, ATPTableView + SPTEncoreTableViewCell + Encore.ImageView
// wrapping UIImageView + AddToButton + CurationButton + 0.67pt section divider + NewPlaylist tile + ATPDoneButtonView),
// while Redesigned/Pages/SavedInSheet.m restyles the sheet.
//
// Checked across modern (iOS 26+) and legacy (< iOS 26) on default Saved mark (SGRSavedMarkSpotify), plus explicit
// PlainCheck, Dot, Heart and Star Saved marks: iOS 26+ Liquid Glass sheet backing, dark/light system style & custom themes,
// Reduce Transparency & Optimized Mode fallbacks, wash clearing without disturbing modal dimming, Apple Music top bar
// (44x44 circular glass Close & Done buttons, neutral vs accent Done state, live centered title without duplication,
// RTL mirroring), hidden bottom ATPDoneButtonView wired to top-right Done, cleaned table bottom insets, translucent
// glass search bar, + New playlist glass tile & accent ink, accent Manage button, 8pt continuous rounded artwork,
// title-inset hairlines, section divider, Apple Music selection indicators, First Save checkbox, in-place toggles,
// cell reuse, contrast updates, and non-interference outside the Saved in sheet.
#import <objc/runtime.h>
#import <UIKit/UIKit.h>
#import "Core/SGGlass.h"
#import "Core/SGUIMode.h"
#import "Core/SGPowerMode.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRMotionPolicy.h"
#import "Redesigned/Kit/SGRRefinements.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Redesigned/Pages/SavedInSheet.h"
#import "../harness-wait.h"

static NSUInteger sg_checks;
static NSString *sg_mode, *sg_mark;
static BOOL sg_contrast, sg_reduceMotion, sg_reduceTransparency, sg_lowPower;
static NSProcessInfoThermalState sg_thermalState = NSProcessInfoThermalStateNominal;
static NSUInteger sg_flatBoxes, sg_addBoxes, sg_identifiedControls, sg_sheetPaneSurfaces, sg_surfacesIn, sg_glassEffects, sg_glassInsides;

#define CHECK(condition, ...) do { sg_checks++; if (!(condition)) HARNESS_FAIL(__VA_ARGS__); } while (0)

#pragma mark - test doubles for the Kit around the code under test

@class SGHarnessPalette;
static SGHarnessPalette *sg_palette, *sg_pagePalette;
static SGRThemePalette *paletteForView(UIView *view) { return (SGRThemePalette *)sg_palette; }

atomic_bool SGRThemeActive;
SGRThemePalette *SGRThemeForPage(NSString *page) { return (SGRThemePalette *)sg_pagePalette; }
SGRThemePalette *(*SGRThemeForView)(UIView *);
void (*SGRThemeStyle)(UIView *, UIColor *, UIColor *);
NSString *SGL(NSString *key, NSString *english) { return english; }

static NSString *harnessArg(NSString *key) {
    return [NSUserDefaults.standardUserDefaults stringForKey:key];
}
static BOOL harnessLowPowerModeEnabled(id self, SEL _cmd) { return sg_lowPower; }
static NSProcessInfoThermalState harnessThermalState(id self, SEL _cmd) { return sg_thermalState; }
static void installPowerModeDoubles(void) {
    Class processClass = object_getClass(NSProcessInfo.processInfo);
    Method lowPower = class_getInstanceMethod(processClass, @selector(isLowPowerModeEnabled));
    Method thermal = class_getInstanceMethod(processClass, @selector(thermalState));
    if (!lowPower || !thermal) HARNESS_FAIL(@"NSProcessInfo missing power/thermal methods");
    class_replaceMethod(processClass, @selector(isLowPowerModeEnabled),
                        (IMP)harnessLowPowerModeEnabled, method_getTypeEncoding(lowPower));
    class_replaceMethod(processClass, @selector(thermalState),
                        (IMP)harnessThermalState, method_getTypeEncoding(thermal));
}
static void pinPowerModeDefaults(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *args = [[defaults volatileDomainForName:NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
    args[SGKeyOptimizeLowPower] = @YES;
    args[SGKeyStock] = @NO;
    [defaults setVolatileDomain:args forName:NSArgumentDomain];
    SGPrefsChanged();
}
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRedesignAvailable(void) { return [harnessArg(@"harness.mode") isEqualToString:@"modern"]; }
BOOL SGRReduceMotion(void) { return sg_reduceMotion; }
BOOL SGRReduceTransparency(void) { return sg_reduceTransparency; }
void SGRAnimate(SGRMotion motion, void (^animations)(void), void (^completion)(BOOL finished)) {
    animations();
    if (completion) completion(YES);
}
const NSTimeInterval SGRCrossfade = 0.35;
const CGFloat SGRRadiusArtwork = 12;
const CGFloat SGRRadiusCover = 8;
const CGFloat SGRSideMargin = 16;
const CGFloat SGRRadiusThumb = 6;
const CGFloat SGRGlassCircleSize = 44;
static UIColor *sg_accent;
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
UIColor *SGRSecondary(void) { return [UIColor colorWithWhite:1 alpha:sg_contrast ? 0.80 : 0.65]; }
UIColor *SGRTertiary(void) { return [UIColor colorWithWhite:1 alpha:sg_contrast ? 0.60 : 0.40]; }
UIColor *SGRAccent(void) { return sg_accent ?: [UIColor colorWithRed:1 green:0.2 blue:0.3 alpha:1]; }
UIColor *SGRSolidGlassFill(void) { return [UIColor colorWithWhite:1 alpha:0.16]; }
UIColor *SGRHairline(void) { return [UIColor colorWithWhite:1 alpha:sg_contrast ? 0.20 : 0.12]; }
UIFont *SGMonospacedDigitsFont(UIFont *font) { return [UIFont monospacedDigitSystemFontOfSize:font.pointSize weight:UIFontWeightRegular]; }
BOOL SGRRollingDigitsWatched(UILabel *label) { return NO; }
void SGRRollingDigitsTextChanged(UILabel *label, NSAttributedString *before) {}
void SGRRollingDigitsMovedToWindow(UILabel *label) {}
// The system's type ramp at the default text size.
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) {
    NSDictionary<UIFontTextStyle, NSNumber *> *sizes = @{
        UIFontTextStyleTitle3: @20, UIFontTextStyleHeadline: @17, UIFontTextStyleBody: @17,
        UIFontTextStyleSubheadline: @15, UIFontTextStyleFootnote: @13, UIFontTextStyleCaption1: @12,
    };
    if (!sizes[style] || ![largest isEqualToString:UIContentSizeCategoryLarge]) HARNESS_FAIL(@"unexpected font request %@ capped at %@", style, largest);
    return [UIFont systemFontOfSize:sizes[style].doubleValue weight:weight];
}
UIVisualEffect *SGRGlassEffect(void) {
    sg_glassEffects++;
    if (@available(iOS 26.0, *)) {
        if (!SGBelowiOS26()) return [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
    }
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
}
void SGShapeGlass(UIView *glass, CGFloat radius, BOOL capsule) {
    if (!glass) return;
    glass.layer.cornerRadius = capsule ? glass.bounds.size.height / 2 : radius;
    glass.layer.cornerCurve = kCACornerCurveContinuous;
    glass.clipsToBounds = YES;
}
UIView *SGRGlassInside(UIView *control, const void *key, CGFloat side) {
    if (!control || !key) return nil;
    sg_glassInsides++;
    static char kStubModeKey;
    BOOL solid = SGRReduceTransparency();
    UIView *shape = objc_getAssociatedObject(control, key);
    if (shape && [objc_getAssociatedObject(shape, &kStubModeKey) boolValue] != solid) {
        [shape removeFromSuperview];
        shape = nil;
    }
    if (!shape) {
        shape = solid ? [UIView new] : [[UIVisualEffectView alloc] initWithEffect:SGRGlassEffect()];
        shape.userInteractionEnabled = NO;
        shape.accessibilityElementsHidden = YES;
        // Mirrors real SGRGlass.m default dark style so tests prove SavedInSheet overrides it in light mode.
        shape.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        objc_setAssociatedObject(shape, &kStubModeKey, @(solid), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(control, key, shape, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // Mirrors production SGRGlass.m keepFilm(): every call under Reduce Transparency rewrites solid fill.
    if (solid) shape.backgroundColor = SGRSolidGlassFill();
    if (shape.superview != control || control.subviews.firstObject != shape) [control insertSubview:shape atIndex:0];
    shape.bounds = CGRectMake(0, 0, side, side);
    shape.center = CGPointMake(CGRectGetMidX(control.bounds), CGRectGetMidY(control.bounds));
    SGShapeGlass(shape, side / 2, YES);
    return shape;
}
void SGRGlassFlatBox(UIView *view, BOOL prominent) { sg_flatBoxes++; }
void SGRGlassAddBox(UIView *box, const void *key, CGFloat radius) {
    if (radius != 8) HARNESS_FAIL(@"New playlist's tile glass at r=%.1f, want 8", radius);
    sg_addBoxes++;
}
void SGRGlassIdentifiedControls(UIView *root, NSArray<NSString *> *identifiers) { sg_identifiedControls++; }
UIView *SGRSheetAround(UIView *content) {
    for (UIView *v = content; v; v = v.superview)
        if ([v.accessibilityIdentifier isEqualToString:@"sheet-view"]) return v;
    return nil;
}
static char kLegacyPlateKey;
static void installStubLegacyPlate(UIView *card) {
    if (!card) return;
    // Mirrors production SGRSurface.m:36-70,94-95 backing polarity.
    SGRThemePalette *plateTheme = SGRThemeForView ? SGRThemeForView(card) : nil;
    UIUserInterfaceStyle plateStyle = plateTheme ? plateTheme.style : UIUserInterfaceStyleDark;
    UIView *plate = objc_getAssociatedObject(card, &kLegacyPlateKey);
    if (!plate) {
        plate = [UIView new];
        plate.accessibilityIdentifier = @"SGR.Harness.LegacyPlate";
        plate.userInteractionEnabled = NO;
        plate.accessibilityElementsHidden = YES;
        plate.layer.zPosition = -1;
        objc_setAssociatedObject(card, &kLegacyPlateKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (plate.superview != card || card.subviews.firstObject != plate) [card insertSubview:plate atIndex:0];
    plate.frame = card.bounds;
    plate.overrideUserInterfaceStyle = plateStyle;
    plate.backgroundColor = plateTheme ? (plateTheme.glass ?: [UIColor colorWithWhite:0.16 alpha:1]) : [UIColor colorWithWhite:0.16 alpha:1];
    card.overrideUserInterfaceStyle = plateStyle;
}
void SGRSheetPaneSurface(UIView *sheet) {
    if (!sheet) return;
    sg_sheetPaneSurfaces++;
    installStubLegacyPlate(sheet);
}
void SGRSurfaceIn(UIView *card, CGFloat radius) {
    if (!card) return;
    sg_surfacesIn++;
    installStubLegacyPlate(card);
}

@interface SGHarnessPalette : NSObject
@property (nonatomic, strong) UIColor *primary, *secondary, *tertiary, *accent, *hairline, *glass, *card;
@property (nonatomic) UIUserInterfaceStyle style;
@end
@implementation SGHarnessPalette @end

#pragma mark - stand-ins of Spotify's classes

@interface _TtC33AlignedCuration_FirstSavePageImpl18FirstSaveSheetView : UIView @end
@implementation _TtC33AlignedCuration_FirstSavePageImpl18FirstSaveSheetView @end

@interface _TtCE18Encore_CheckboxKitO16EncoreFoundation6Encore14CheckboxButton : UIControl @end
@implementation _TtCE18Encore_CheckboxKitO16EncoreFoundation6Encore14CheckboxButton @end

static char savedIconToken, plusIconToken, tuneIconToken, chevronIconToken;
static void *mockCheckAltFill = &savedIconToken;
void **mockCheckAltFillAddressor(void) asm("_$s16EncoreFoundation0A0O4IconC12checkAltFillAEvau");
void **mockCheckAltFillAddressor(void) { return &mockCheckAltFill; }

@interface SPTEncoreIconView : UIView { void *icon; }
@property (nonatomic, strong) UIColor *foregroundColor;
@property (nonatomic, strong) UIColor *activeForegroundColor;
- (id)renderIcon:(void *)value;
@end
@implementation SPTEncoreIconView
- (id)renderIcon:(void *)value {
    icon = value;
    CGSize size = CGSizeMake(value == mockCheckAltFill ? 2 : 3, 2);
    UIImage *image = value ? [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [ctx fillRect:(CGRect){CGPointZero, size}];
    }] : nil;
    id contents = (__bridge id)image.CGImage;
    self.layer.contents = contents;
    return contents;
}
@end

@interface SPTEncoreLabel : UIView
@property (nonatomic, strong) UILabel *internalLabel;
- (void)setSpotifyText:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color;
@end
@implementation SPTEncoreLabel
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.internalLabel = [UILabel new];
    self.internalLabel.accessibilityIdentifier = @"Encore.Label-internal";
    [self addSubview:self.internalLabel];
    return self;
}
- (void)setSpotifyText:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color {
    if (!text.length) {
        self.internalLabel.attributedText = nil;
        self.internalLabel.text = @"";
        return;
    }
    NSDictionary *attrs = @{NSFontAttributeName: [UIFont systemFontOfSize:size weight:weight],
                            NSForegroundColorAttributeName: color};
    self.internalLabel.attributedText = [[NSAttributedString alloc] initWithString:text attributes:attrs];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.internalLabel.frame = self.bounds;
}
@end

@interface _TtC6Lottie19LottieAnimationView : UIView @end
@implementation _TtC6Lottie19LottieAnimationView @end

@interface _TtC16Encore_MotionKit25StateMicroInteractionView : UIView @end
@implementation _TtC16Encore_MotionKit25StateMicroInteractionView @end

@interface _TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView : UIView
@property (nonatomic, strong) CAGradientLayer *gradient;
@property (nonatomic, strong) UIControl *doneButton;
@property (nonatomic, strong) UILabel *doneLabel;
@end
@implementation _TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithRed:0x12 / 255.0 green:0x12 / 255.0 blue:0x12 / 255.0 alpha:0.9];
    self.gradient = [CAGradientLayer layer];
    self.gradient.colors = @[(__bridge id)UIColor.clearColor.CGColor, (__bridge id)UIColor.blackColor.CGColor];
    [self.layer addSublayer:self.gradient];
    self.doneButton = [[UIControl alloc] initWithFrame:CGRectZero];
    self.doneButton.accessibilityIdentifier = @"done-button";
    self.doneButton.backgroundColor = UIColor.whiteColor;
    self.doneLabel = [UILabel new];
    self.doneLabel.text = @"Done";
    self.doneLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    self.doneLabel.textColor = UIColor.blackColor;
    [self.doneButton addSubview:self.doneLabel];
    [self addSubview:self.doneButton];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.gradient.frame = self.bounds;
    self.doneButton.frame = CGRectMake((self.bounds.size.width - 76) / 2, 16, 76, 48);
    self.doneLabel.frame = self.doneButton.bounds;
}
@end

@interface _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView : UIView
@property (nonatomic, strong) UIView *header;
@property (nonatomic, strong) UIView *siblingSearchContainer;
@property (nonatomic, strong) UITableView *list;
@property (nonatomic, strong) _TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView *doneView;
@property (nonatomic) CGFloat headerTop, headerHeight;
@property (nonatomic) BOOL headerInsideList, listStartsAtZero;
@end
@implementation _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _headerTop = 48;
    _headerHeight = 32;
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat headerTop = self.headerTop, headerHeight = self.headerHeight, doneHeight = 98;
    CGFloat y = headerTop;
    if (self.header && !self.headerInsideList) {
        self.header.frame = CGRectMake(0, y, self.bounds.size.width, headerHeight);
        y += headerHeight;
    }
    if (self.siblingSearchContainer && !self.siblingSearchContainer.hidden) {
        CGFloat searchHeight = 44;
        self.siblingSearchContainer.frame = CGRectMake(0, y, self.bounds.size.width, searchHeight);
        y += searchHeight;
    }
    CGFloat listY = self.listStartsAtZero ? 0 : y;
    self.list.frame = CGRectMake(0, listY, self.bounds.size.width, self.bounds.size.height - listY);
    self.doneView.frame = CGRectMake(0, self.bounds.size.height - doneHeight, self.bounds.size.width, doneHeight);
}
@end

@interface _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView : UIView
@property (nonatomic, strong) UIControl *cancelButton, *doneTopButton, *topNewPlaylistButton;
@property (nonatomic, strong) _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView *mainView;
@property (nonatomic) CGFloat mainTop;
@end
@implementation _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _mainTop = 24;
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    self.cancelButton.frame = rtl ? CGRectMake(width - 16 - 48, 24, 48, 32) : CGRectMake(16, 24, 48, 32);
    self.doneTopButton.frame = rtl ? CGRectMake(16, 24, 48, 32) : CGRectMake(width - 16 - 48, 24, 48, 32);
    self.topNewPlaylistButton.frame = rtl ? CGRectMake(16, 24, 96, 32) : CGRectMake(width - 16 - 96, 24, 96, 32);
    self.mainView.frame = CGRectMake(0, self.mainTop, width, self.bounds.size.height - self.mainTop);
}
@end

@interface _TtC34PlaylistCuration_AddToPlaylistImpl26ATPContainerViewController : UIViewController @end
@implementation _TtC34PlaylistCuration_AddToPlaylistImpl26ATPContainerViewController
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; }
@end

@interface _TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView : UITableView
@property (nonatomic) NSUInteger visibleReads;
@end
@implementation _TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView
- (NSArray<UITableViewCell *> *)visibleCells {
    self.visibleReads++;
    return super.visibleCells;
}
- (void)layoutSubviews { [super layoutSubviews]; }
@end

@interface SPTEncoreTableViewCell : UITableViewCell @end
@implementation SPTEncoreTableViewCell
- (void)layoutSubviews { [super layoutSubviews]; }
@end

static const CGFloat kWidth = 390, kRowHeight = 64, kTextLeading = 76, kTextTrailing = 64, kArtSide = 48;
static const CGFloat kSpotifyTitle = 16, kSpotifySubtitle = 14, kSpotifyEyebrow = 12;

static UILabel *label(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = color;
    return label;
}

static CGRect leading(CGRect frame, CGFloat width, BOOL rtl) {
    if (rtl) frame.origin.x = width - CGRectGetMaxX(frame);
    return frame;
}

static UIButton *makeAddToButton(UIView **animationOut) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.accessibilityIdentifier = @"Components.UI.AddToButton";
    button.accessibilityLabel = @"Add to playlist";
    button.accessibilityValue = @"Not added";
    button.accessibilityTraits = UIAccessibilityTraitButton;
    UIView *state = [[_TtC16Encore_MotionKit25StateMicroInteractionView alloc] initWithFrame:CGRectMake(-16, -16, 56, 56)];
    state.userInteractionEnabled = NO;
    UIView *anim = [[_TtC6Lottie19LottieAnimationView alloc] initWithFrame:state.bounds];
    [state addSubview:anim];
    [button addSubview:state];
    if (animationOut) *animationOut = anim;
    return button;
}

// Live 13pro wraps row content inside Encore.ListRow (a UIControl subclass) under `<Kind>.Row.AddToPlaylist`.
@interface SGHarnessEncoreListRow : UIControl @end
@implementation SGHarnessEncoreListRow @end

// Persistent row subtree reused in-place across Playlist (AddToButton), YourLibrary (CurationButton), Folder (chevron),
// NewPlaylist, and placeholder items without destroying/recreating `row`.
@interface SGHarnessCell : SPTEncoreTableViewCell
@property (nonatomic, strong) UIView *row, *skeleton, *iconArt, *addAnimation, *photoWrapper;
@property (nonatomic, strong) SGHarnessEncoreListRow *listRow;
@property (nonatomic, strong) UIImageView *photoArt;
@property (nonatomic, strong) SPTEncoreLabel *eyebrowWrap, *titleWrap, *subtitleWrap;
@property (nonatomic, readonly) UILabel *eyebrow, *title, *subtitle;
@property (nonatomic, strong) UIButton *addButton;
@property (nonatomic, strong) UIControl *curationButton;
@property (nonatomic, strong) SPTEncoreIconView *curationIcon, *mixedIcon, *chevronIcon;
@property (nonatomic, copy) NSString *kind, *indicatorType;
@property (nonatomic, strong) id mixedNativeContents, chevronNativeContents;
@end
@implementation SGHarnessCell
- (UILabel *)eyebrow { return self.eyebrowWrap.internalLabel; }
- (UILabel *)title { return self.titleWrap.internalLabel; }
- (UILabel *)subtitle { return self.subtitleWrap.internalLabel; }
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) return nil;
    self.row = [UIView new];
    [self.contentView addSubview:self.row];

    self.listRow = [SGHarnessEncoreListRow new];
    [self.row addSubview:self.listRow];

    self.skeleton = [UIView new];
    self.skeleton.backgroundColor = [UIColor colorWithWhite:0.3 alpha:1];
    [self.listRow addSubview:self.skeleton];

    self.photoWrapper = [UIView new];
    self.photoWrapper.accessibilityIdentifier = @"Encore.ImageView";
    self.photoArt = [UIImageView new];
    [self.photoWrapper addSubview:self.photoArt];
    [self.listRow addSubview:self.photoWrapper];

    self.iconArt = [UIView new];
    self.iconArt.backgroundColor = [UIColor colorWithRed:0x2A / 255.0 green:0x2A / 255.0 blue:0x2A / 255.0 alpha:1];
    self.iconArt.layer.cornerRadius = 4;
    [self.iconArt addSubview:[SPTEncoreIconView new]];
    [self.listRow addSubview:self.iconArt];

    self.eyebrowWrap = [SPTEncoreLabel new];
    self.titleWrap = [SPTEncoreLabel new];
    self.subtitleWrap = [SPTEncoreLabel new];
    [self.listRow addSubview:self.eyebrowWrap];
    [self.listRow addSubview:self.titleWrap];
    [self.listRow addSubview:self.subtitleWrap];

    self.mixedIcon = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(0, 0, 14, 14)];
    self.mixedIcon.accessibilityIdentifier = @"PlaylistCuration.PlaylistRowAddToPlaylist.MixedIcon";
    [self.listRow addSubview:self.mixedIcon];

    UIView *anim = nil;
    self.addButton = makeAddToButton(&anim);
    self.addAnimation = anim;
    [self.listRow addSubview:self.addButton];

    self.curationButton = [UIControl new];
    self.curationButton.accessibilityIdentifier = @"Components.UI.CurationButton";
    self.curationButton.accessibilityLabel = @"Save to Your Library";
    self.curationButton.accessibilityTraits = UIAccessibilityTraitButton;
    self.curationIcon = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(10, 10, 24, 24)];
    [self.curationButton addSubview:self.curationIcon];
    [self.listRow addSubview:self.curationButton];

    self.chevronIcon = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(0, 0, 16, 16)];
    self.chevronIcon.accessibilityIdentifier = @"Components.UI.ChevronIcon";
    [self.listRow addSubview:self.chevronIcon];
    return self;
}

- (UIView *)activeArt {
    if ([self.kind isEqualToString:@"placeholder"]) return nil;
    return [self.kind isEqualToString:@"Playlist"] ? self.photoWrapper : self.iconArt;
}

- (void)configure:(NSDictionary *)item {
    self.backgroundColor = [UIColor colorWithRed:0x12 / 255.0 green:0x12 / 255.0 blue:0x12 / 255.0 alpha:1];
    NSString *kind = item[@"kind"];
    self.kind = kind;
    BOOL placeholder = [kind isEqualToString:@"placeholder"];
    self.row.accessibilityIdentifier = placeholder ? nil : [kind stringByAppendingString:@".Row.AddToPlaylist"];
    self.skeleton.hidden = !placeholder;

    BOOL isPlaylist = [kind isEqualToString:@"Playlist"];
    self.photoWrapper.hidden = placeholder || !isPlaylist;
    self.iconArt.hidden = placeholder || isPlaylist;
    if (isPlaylist) {
        self.photoWrapper.layer.cornerRadius = 4;
        self.photoArt.layer.cornerRadius = 0;
    } else if ([kind isEqualToString:@"NewPlaylist"]) {
        self.iconArt.backgroundColor = [UIColor colorWithRed:0x2A / 255.0 green:0x2A / 255.0 blue:0x2A / 255.0 alpha:1];
        self.iconArt.layer.cornerRadius = 4;
    }

    NSString *eyebrow = item[@"eyebrow"], *title = item[@"title"], *subtitle = item[@"subtitle"];
    [self.eyebrowWrap setSpotifyText:eyebrow size:kSpotifyEyebrow weight:UIFontWeightRegular color:UIColor.grayColor];
    self.eyebrowWrap.hidden = !eyebrow.length;

    [self.titleWrap setSpotifyText:title size:kSpotifyTitle weight:UIFontWeightBold color:UIColor.whiteColor];
    self.titleWrap.hidden = !title.length;

    [self.subtitleWrap setSpotifyText:subtitle size:kSpotifySubtitle weight:UIFontWeightRegular color:UIColor.grayColor];
    self.subtitleWrap.hidden = !subtitle.length;

    BOOL hasMixed = [item[@"mixed"] boolValue];
    self.mixedIcon.hidden = !hasMixed;
    self.mixedNativeContents = hasMixed ? [self.mixedIcon renderIcon:&tuneIconToken] : [self.mixedIcon renderIcon:NULL];

    NSString *indicator = item[@"indicator"];
    self.indicatorType = indicator;
    BOOL saved = [item[@"saved"] boolValue];
    BOOL enabled = item[@"enabled"] ? [item[@"enabled"] boolValue] : YES;

    BOOL useAdd = [indicator isEqualToString:@"add"];
    self.addButton.hidden = !useAdd;
    self.addButton.enabled = enabled;
    self.addButton.selected = useAdd && saved;
    self.addButton.accessibilityValue = saved ? @"Added" : @"Not added";

    BOOL useCuration = [indicator isEqualToString:@"curation"];
    self.curationButton.hidden = !useCuration;
    self.curationButton.enabled = enabled;
    [self.curationIcon renderIcon:useCuration ? (saved ? mockCheckAltFill : &plusIconToken) : NULL];

    BOOL useChevron = [indicator isEqualToString:@"chevron"];
    self.chevronIcon.hidden = !useChevron;
    self.chevronNativeContents = useChevron ? [self.chevronIcon renderIcon:&chevronIconToken] : [self.chevronIcon renderIcon:NULL];

    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.contentView.bounds.size.width;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    self.row.frame = self.contentView.bounds;
    self.listRow.frame = self.row.bounds;
    self.skeleton.frame = CGRectInset(self.listRow.bounds, 16, 16);
    CGRect artFrame = leading(CGRectMake(16, 8, kArtSide, kArtSide), width, rtl);
    self.photoWrapper.frame = artFrame;
    self.photoArt.frame = self.photoWrapper.bounds;
    self.iconArt.frame = artFrame;
    self.iconArt.subviews.firstObject.frame = CGRectMake(12, 12, 24, 24);
    CGFloat textWidth = width - kTextLeading - kTextTrailing;
    CGFloat titleTop = !self.eyebrowWrap.hidden ? 26 : !self.subtitleWrap.hidden ? 14 : 22;
    self.eyebrowWrap.frame = leading(CGRectMake(kTextLeading, 10, textWidth, 14), width, rtl);
    self.titleWrap.frame = leading(CGRectMake(kTextLeading, titleTop, textWidth, 20), width, rtl);
    self.subtitleWrap.frame = leading(CGRectMake(kTextLeading, 36, textWidth, 16), width, rtl);
    self.mixedIcon.frame = leading(CGRectMake(kTextLeading, 37, 14, 14), width, rtl);
    CGRect addTrailing = leading(CGRectMake(width - 16 - 24, 20, 24, 24), width, rtl);
    self.addButton.frame = addTrailing;
    self.addButton.subviews.firstObject.frame = CGRectMake(-16, -16, 56, 56);
    self.addAnimation.frame = CGRectMake(0, 0, 56, 56);
    CGRect curTrailing = leading(CGRectMake(width - 16 - 44, 10, 44, 44), width, rtl);
    self.curationButton.frame = curTrailing;
    self.curationIcon.frame = CGRectMake(10, 10, 24, 24);
    self.chevronIcon.frame = leading(CGRectMake(width - 16 - 16, 24, 16, 16), width, rtl);
}
@end

@interface SGHarnessTransitionView : UIView @end
@implementation SGHarnessTransitionView @end

@interface SGHarnessDropShadowView : UIView @end
@implementation SGHarnessDropShadowView @end

@interface SGHarnessDropShadowClippingView : UIView @end
@implementation SGHarnessDropShadowClippingView @end

@interface SGHarnessList : NSObject <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<NSArray<NSDictionary *> *> *sections;
@property (nonatomic, strong) UIView *divider, *dividerLine, *searchHeader, *searchLine;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic) BOOL hideSearchHeader;
@end
@implementation SGHarnessList
- (instancetype)init {
    if (!(self = [super init])) return nil;
    self.searchHeader = [UIView new];
    self.searchHeader.backgroundColor = [UIColor colorWithRed:0x1F / 255.0 green:0x1F / 255.0 blue:0x1F / 255.0 alpha:1];
    self.searchField = [[UITextField alloc] initWithFrame:CGRectMake(16, 8, kWidth - 32, 36)];
    self.searchField.placeholder = @"Find in playlists";
    self.searchField.backgroundColor = [UIColor colorWithRed:0x2A / 255.0 green:0x2A / 255.0 blue:0x2A / 255.0 alpha:1];
    [self.searchHeader addSubview:self.searchField];
    self.searchLine = [[UIView alloc] initWithFrame:CGRectMake(0, 51, kWidth, 1)];
    self.searchLine.backgroundColor = UIColor.grayColor;
    [self.searchHeader addSubview:self.searchLine];
    self.divider = [UIView new];
    UIView *inner = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kWidth, 17)];
    self.dividerLine = [[UIView alloc] initWithFrame:CGRectMake(0, 8, kWidth, 0.67)];
    self.dividerLine.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
    [inner addSubview:self.dividerLine];
    [self.divider addSubview:inner];
    return self;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }
- (NSString *)itemIdentifierForIndexPath:(NSIndexPath *)path {
    return self.sections[path.section][path.row][@"uri"];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.sections[section].count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    SGHarnessCell *cell = [tableView dequeueReusableCellWithIdentifier:@"row" forIndexPath:path];
    [cell configure:self.sections[path.section][path.row]];
    return cell;
}
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (section == 0) return self.hideSearchHeader ? nil : self.searchHeader;
    return self.divider;
}
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (section == 0) return self.hideSearchHeader ? 0 : 52;
    return 17;
}
@end

#pragma mark - checks

static BOOL sg_lightSystem;

static BOOL sameFont(UIFont *font, CGFloat size, UIFontWeight weight) {
    return [font isEqual:[UIFont systemFontOfSize:size weight:weight]];
}

static NSArray<CALayer *> *ownLayers(UIView *view) {
    NSMutableArray *layers = [NSMutableArray array];
    for (CALayer *layer in view.layer.sublayers)
        if (![layer.delegate isKindOfClass:UIView.class]) [layers addObject:layer];
    return layers;
}

static CALayer *shownLine(UIView *view, NSString *what) {
    NSArray<CALayer *> *layers = ownLayers(view);
    CHECK(layers.count <= 1, @"%@: %lu lines of the redesign, want at most one", what, (unsigned long)layers.count);
    CALayer *line = layers.firstObject;
    return line.hidden ? nil : line;
}

static void checkFrame(CGRect got, CGRect want, NSString *what) {
    CHECK(CGRectEqualToRect(got, want), @"%@ at %@, want %@", what, NSStringFromCGRect(got), NSStringFromCGRect(want));
}

static NSArray<UIImageView *> *glyphsIn(UIView *host) {
    NSMutableArray<UIImageView *> *views = [NSMutableArray array];
    for (UIView *sub in host.subviews)
        if ([sub isKindOfClass:UIImageView.class]) [views addObject:(UIImageView *)sub];
    return views;
}

static UIView *findById(UIView *root, NSString *identifier) {
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *sub in root.subviews) {
        UIView *hit = findById(sub, identifier);
        if (hit) return hit;
    }
    return nil;
}

static SGHarnessPalette *expectedPalette(void) {
    if ([sg_mode isEqualToString:@"legacy"]) return sg_palette;
    if (sg_pagePalette && sg_pagePalette.style == UIUserInterfaceStyleLight) return sg_pagePalette;
    return sg_palette ?: sg_pagePalette;
}
static UIUserInterfaceStyle expectedStyle(void) {
    SGHarnessPalette *p = expectedPalette();
    if (p) return p.style;
    // Unthemed Spotify is always dark regardless of iOS system appearance.
    return UIUserInterfaceStyleDark;
}
static UIColor *expectedAccent(void) { return expectedPalette().accent ?: SGRAccent(); }
static UIColor *expectedPrimary(void) {
    SGHarnessPalette *p = expectedPalette();
    if (p.primary) return p.primary;
    return expectedStyle() == UIUserInterfaceStyleLight ? UIColor.blackColor : SGRPrimary();
}
static UIColor *expectedSecondary(void) {
    SGHarnessPalette *p = expectedPalette();
    if (p.secondary) return p.secondary;
    return expectedStyle() == UIUserInterfaceStyleLight ? [UIColor colorWithWhite:0 alpha:CGColorGetAlpha(SGRSecondary().CGColor)] : SGRSecondary();
}
static UIColor *expectedTertiary(void) {
    SGHarnessPalette *p = expectedPalette();
    if (p.tertiary) return p.tertiary;
    return expectedStyle() == UIUserInterfaceStyleLight ? [UIColor colorWithWhite:0 alpha:CGColorGetAlpha(SGRTertiary().CGColor)] : SGRTertiary();
}
static UIColor *expectedHairline(void) {
    SGHarnessPalette *p = expectedPalette();
    if (p.hairline) return p.hairline;
    return expectedStyle() == UIUserInterfaceStyleLight ? [UIColor colorWithWhite:0 alpha:CGColorGetAlpha(SGRHairline().CGColor)] : SGRHairline();
}
static CGFloat colorLuminance(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0;
        if ([color getWhite:&w alpha:&a]) r = g = b = w;
    }
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}
static CGFloat linearizeChannel(CGFloat c) {
    return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
}
static CGFloat wcagLuminance(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0;
        if ([color getWhite:&w alpha:&a]) r = g = b = w;
    }
    return 0.2126 * linearizeChannel(MAX(0, MIN(1, r))) +
           0.7152 * linearizeChannel(MAX(0, MIN(1, g))) +
           0.0722 * linearizeChannel(MAX(0, MIN(1, b)));
}
static CGFloat wcagContrast(UIColor *a, UIColor *b) {
    CGFloat la = wcagLuminance(a), lb = wcagLuminance(b);
    return (MAX(la, lb) + 0.05) / (MIN(la, lb) + 0.05);
}
static UIColor *expectedContrastInk(UIColor *fill) {
    return colorLuminance(fill) > 0.5 ? UIColor.blackColor : UIColor.whiteColor;
}
static void checkReadableAgainstBacking(UIColor *ink, UIUserInterfaceStyle backingStyle, NSString *what) {
    CGFloat lum = colorLuminance(ink);
    if (backingStyle == UIUserInterfaceStyleLight) {
        CHECK(lum <= 0.35, @"%@: light-on-light ink (lum=%.2f) over light backing", what, lum);
    } else {
        CHECK(lum >= 0.50, @"%@: dark-on-dark ink (lum=%.2f) over dark backing", what, lum);
    }
}
static void checkAccentContrast(UIColor *accent, UIColor *backing, CGFloat minRatio, NSString *what) {
    CGFloat ratio = wcagContrast(accent, backing);
    CHECK(ratio >= minRatio, @"%@: accent %@ contrast %.2f:1 against %@ below %.1f:1",
          what, accent, ratio, backing, minRatio);
}
static void expectedIndicator(BOOL saved, CGFloat plainSize, NSString **symbolOut, CGFloat *sizeOut, UIImageSymbolWeight *weightOut, UIColor **tintOut) {
    if ([sg_mark isEqualToString:@"plain"]) {
        *symbolOut = saved ? @"checkmark" : @"plus";
        *sizeOut = plainSize;
        *weightOut = UIImageSymbolWeightBold;
        *tintOut = saved ? expectedAccent() : expectedSecondary();
    } else if ([sg_mark isEqualToString:@"dot"]) {
        *symbolOut = saved ? @"circle.fill" : @"circle";
        *sizeOut = saved ? 10 : 22;
        *weightOut = saved ? UIImageSymbolWeightMedium : UIImageSymbolWeightRegular;
        *tintOut = saved ? expectedAccent() : expectedTertiary();
    } else if ([sg_mark isEqualToString:@"heart"]) {
        *symbolOut = saved ? @"heart.fill" : @"heart";
        *sizeOut = 18;
        *weightOut = UIImageSymbolWeightMedium;
        *tintOut = saved ? expectedAccent() : expectedSecondary();
    } else if ([sg_mark isEqualToString:@"star"]) {
        *symbolOut = saved ? @"star.fill" : @"star";
        *sizeOut = plainSize * 0.92;
        *weightOut = UIImageSymbolWeightSemibold;
        *tintOut = saved ? expectedAccent() : expectedSecondary();
    } else {
        *symbolOut = saved ? @"checkmark.circle.fill" : @"circle";
        *sizeOut = 22;
        *weightOut = UIImageSymbolWeightRegular;
        *tintOut = saved ? expectedAccent() : expectedTertiary();
    }
}

static void checkGlyph(UIView *host, BOOL saved, BOOL enabled, CGFloat plainSize, NSString *what) {
    NSArray<UIImageView *> *views = glyphsIn(host);
    CHECK(views.count == 1, @"%@: %lu glyph views inside host, want exactly 1 (no double-draw)", what, (unsigned long)views.count);
    UIImageView *glyph = views.firstObject;
    NSString *symbol = nil;
    CGFloat size = 0;
    UIImageSymbolWeight weight = UIImageSymbolWeightRegular;
    UIColor *tint = nil;
    expectedIndicator(saved, plainSize, &symbol, &size, &weight, &tint);
    UIImageSymbolConfiguration *wantConfig = [[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]
        configurationWithTraitCollection:glyph.image.symbolConfiguration.traitCollection];
    CHECK(glyph.image && [glyph.image.description containsString:symbol],
          @"%@: glyph image %@, want symbol %@", what, glyph.image.description, symbol);
    if ([symbol isEqualToString:@"circle"])
        CHECK(![glyph.image.description containsString:@"circle.fill"] && ![glyph.image.description containsString:@"plus"],
              @"%@: unsaved circle matched wrong symbol %@", what, glyph.image.description);
    if ([symbol isEqualToString:@"heart"])
        CHECK(![glyph.image.description containsString:@"heart.fill"],
              @"%@: unsaved heart matched filled heart %@", what, glyph.image.description);
    if ([symbol isEqualToString:@"star"])
        CHECK(![glyph.image.description containsString:@"star.fill"], @"%@: unselected star is filled", what);
    if ([symbol isEqualToString:@"plus"])
        CHECK(![glyph.image.description containsString:@"circle"],
              @"%@: unsaved plus is circled %@", what, glyph.image.description);
    CHECK([glyph.image.symbolConfiguration isEqualToConfiguration:wantConfig],
          @"%@: symbol config %@, want %.0f pt weight %ld", what, glyph.image.symbolConfiguration, size, (long)weight);
    CHECK([glyph.tintColor isEqual:tint], @"%@: tint %@, want %@", what, glyph.tintColor, tint);
    CGFloat wantAlpha = enabled ? 1.0 : 0.4;
    CHECK(fabs(glyph.alpha - wantAlpha) < 0.01, @"%@: glyph alpha %.2f, want %.2f", what, glyph.alpha, wantAlpha);
    CHECK(!glyph.userInteractionEnabled && !glyph.isAccessibilityElement,
          @"%@: glyph took touches or exposed accessibility", what);
    CHECK(CGRectEqualToRect(glyph.frame, host.bounds),
          @"%@: glyph frame %@ != host bounds %@", what, NSStringFromCGRect(glyph.frame), NSStringFromCGRect(host.bounds));
    BOOL tagged = [glyph.accessibilityIdentifier isEqualToString:SGRPlainCheckIdentifier];
    CHECK(tagged == saved, @"%@: accent identifier tagged=%d, want %d", what, tagged, saved);
}

static void checkIndicatorOnCell(SGHarnessCell *cell, NSDictionary *item, NSString *what) {
    NSString *indicator = item[@"indicator"];
    BOOL saved = [item[@"saved"] boolValue];
    BOOL enabled = item[@"enabled"] ? [item[@"enabled"] boolValue] : YES;
    if ([indicator isEqualToString:@"add"]) {
        CHECK(!cell.addButton.hidden && cell.addButton.userInteractionEnabled, @"%@: AddToButton lost hit target", what);
        CHECK(cell.addButton.isSelected == saved, @"%@: AddToButton selected mutated", what);
        CHECK([cell.addButton.accessibilityLabel isEqualToString:@"Add to playlist"] &&
              [cell.addButton.accessibilityValue isEqualToString:saved ? @"Added" : @"Not added"] &&
              (cell.addButton.accessibilityTraits & UIAccessibilityTraitButton),
              @"%@: AddToButton accessibility mutated", what);
        CHECK(cell.addAnimation.alpha == 0, @"%@: Spotify Lottie animation still visible (alpha %.2f)", what, cell.addAnimation.alpha);
        checkGlyph(cell.addButton, saved, enabled, 16, [what stringByAppendingString:@" AddToButton"]);
    } else if ([indicator isEqualToString:@"curation"]) {
        CHECK(!cell.curationButton.hidden && cell.curationButton.userInteractionEnabled, @"%@: CurationButton lost hit target", what);
        CHECK([cell.curationButton.accessibilityLabel isEqualToString:@"Save to Your Library"] &&
              (cell.curationButton.accessibilityTraits & UIAccessibilityTraitButton),
              @"%@: CurationButton accessibility mutated", what);
        CHECK(cell.curationIcon.layer.contents == nil, @"%@: Spotify CurationButton native contents still visible", what);
        checkGlyph(cell.curationIcon, saved, enabled, 24, [what stringByAppendingString:@" CurationButton"]);
    } else if ([indicator isEqualToString:@"chevron"]) {
        CHECK(!cell.chevronIcon.hidden && cell.chevronIcon.layer.contents == cell.chevronNativeContents && glyphsIn(cell.chevronIcon).count == 0,
              @"%@: folder chevron was altered", what);
    }
    if ([item[@"mixed"] boolValue]) {
        CHECK(!cell.mixedIcon.hidden && cell.mixedIcon.layer.contents == cell.mixedNativeContents && glyphsIn(cell.mixedIcon).count == 0,
              @"%@: MixedIcon (tune badge) was altered", what);
    }
}

static void checkRows(UITableView *list, SGHarnessList *data, BOOL rtl, NSString *pass) {
    UIColor *hairline = expectedHairline();
    for (SGHarnessCell *cell in list.visibleCells) {
        NSIndexPath *path = [list indexPathForCell:cell];
        NSDictionary *item = data.sections[path.section][path.row];
        NSString *what = [NSString stringWithFormat:@"%@ %@ row %ld.%ld (%@)", pass, rtl ? @"rtl" : @"ltr", (long)path.section, (long)path.row,
                          item[@"title"] ?: @"placeholder"];
        CHECK(!cell.backgroundColor || CGColorGetAlpha(cell.backgroundColor.CGColor) == 0, @"%@: Spotify's base paint stays", what);
        BOOL between = path.row + 1 < [list numberOfRowsInSection:path.section];
        CALayer *line = shownLine(cell, what);
        if ([item[@"kind"] isEqualToString:@"placeholder"]) {
            CHECK(!line, @"%@: a placeholder keeps a hairline", what);
            CHECK(cell.addButton.hidden && cell.curationButton.hidden, @"%@: placeholder exposed a button", what);
            continue;
        }
        UIView *art = [cell activeArt];
        CHECK(art.layer.cornerRadius == 8 && [art.layer.cornerCurve isEqualToString:kCACornerCurveContinuous] && art.clipsToBounds,
              @"%@: artwork r=%.1f %@ clips=%d, want 8 continuous clipped", what, art.layer.cornerRadius, art.layer.cornerCurve, art.clipsToBounds);
        if ([item[@"kind"] isEqualToString:@"Playlist"]) {
            CHECK(cell.photoArt.layer.cornerRadius == 8 &&
                  [cell.photoArt.layer.cornerCurve isEqualToString:kCACornerCurveContinuous] &&
                  cell.photoArt.clipsToBounds,
                  @"%@: inner UIImageView under Encore.ImageView not clipped to r=8 continuous", what);
        }
        BOOL isNewPlaylist = [item[@"kind"] isEqualToString:@"NewPlaylist"];
        if (isNewPlaylist) {
            CHECK(!cell.iconArt.backgroundColor || CGColorGetAlpha(cell.iconArt.backgroundColor.CGColor) == 0,
                  @"%@: NewPlaylist + tile kept stock opaque background %@", what, cell.iconArt.backgroundColor);
            SPTEncoreIconView *plusIcon = nil;
            for (UIView *sub in cell.iconArt.subviews) {
                if ([sub isKindOfClass:SPTEncoreIconView.class]) plusIcon = (SPTEncoreIconView *)sub;
            }
            CHECK(plusIcon && [plusIcon.foregroundColor isEqual:expectedAccent()],
                  @"%@: NewPlaylist + icon not tinted accent %@", what, plusIcon.foregroundColor);
        }
        UIColor *wantTitleColor = isNewPlaylist ? expectedAccent() : expectedPrimary();
        CHECK(sameFont(cell.title.font, 17, UIFontWeightRegular) && [cell.title.textColor isEqual:wantTitleColor],
              @"%@: title %@ %@, want %@", what, cell.title.font, cell.title.textColor, wantTitleColor);
        if (cell.title.attributedText.length) {
            UIFont *attrFont = [cell.title.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
            UIColor *attrColor = [cell.title.attributedText attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL];
            CHECK(sameFont(attrFont, 17, UIFontWeightRegular) && [attrColor isEqual:wantTitleColor],
                  @"%@: title attributedText %@ %@, want %@", what, attrFont, attrColor, wantTitleColor);
        }
        if (item[@"subtitle"])
            CHECK(sameFont(cell.subtitle.font, 13, UIFontWeightRegular) && [cell.subtitle.textColor isEqual:expectedSecondary()],
                  @"%@: subtitle %@ %@", what, cell.subtitle.font, cell.subtitle.textColor);
        if (item[@"eyebrow"])
            CHECK(sameFont(cell.eyebrow.font, 12, UIFontWeightSemibold) && [cell.eyebrow.textColor isEqual:expectedSecondary()],
                  @"%@: Default line %@ %@", what, cell.eyebrow.font, cell.eyebrow.textColor);
        checkIndicatorOnCell(cell, item, what);
        if (!between) {
            CHECK(!line, @"%@: a section's last row keeps a hairline", what);
            continue;
        }
        CHECK(line != nil, @"%@: no hairline under a row followed by another", what);
        checkFrame(line.frame, rtl ? CGRectMake(16, kRowHeight - 0.5, kWidth - kTextLeading - 16, 0.5)
                                   : CGRectMake(kTextLeading, kRowHeight - 0.5, kWidth - kTextLeading - 16, 0.5),
                   [what stringByAppendingString:@" hairline"]);
        CHECK(CGColorEqualToColor(line.backgroundColor, hairline.CGColor), @"%@: hairline in another ink", what);
    }
}

static void checkDivider(SGHarnessList *data, NSString *pass) {
    CHECK(data.dividerLine.alpha == 0 && !data.dividerLine.userInteractionEnabled, @"%@: Spotify's full-width divider still shows", pass);
    CALayer *line = shownLine(data.divider, [pass stringByAppendingString:@" divider"]);
    CHECK(line != nil, @"%@: no hairline between the sections", pass);
    CHECK(fabs(line.frame.origin.x - 16) < 0.01 && fabs(line.frame.size.width - (kWidth - 32)) < 0.01 &&
          fabs(line.frame.size.height - 0.5) < 0.01 && fabs(line.frame.origin.y - 8.085) < 0.05,
          @"%@: divider hairline at %@, want x=16 w=%.0f h=0.5 y~8.09", pass, NSStringFromCGRect(line.frame), kWidth - 32);
    CHECK(CGColorEqualToColor(line.backgroundColor, expectedHairline().CGColor), @"%@: divider in another ink", pass);
    CHECK(data.searchLine.alpha == 1 && !shownLine(data.searchHeader, [pass stringByAppendingString:@" search header"]),
          @"%@: the search bar's header was restyled", pass);
}

typedef struct {
    UIViewController *controller;
    UIView *transitionView, *dimmingView, *dropShadowView, *dropShadowClippingView, *sheetView, *washWrapper, *container, *sheet;
    SPTEncoreLabel *titleWrap;
    UILabel *title, *action, *manageLabel, *cancelLabel, *doneTopLabel, *topNewPlaylistLabel;
    SPTEncoreIconView *manageIcon;
    _TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView *doneView;
    UITableView *list;
    SGHarnessList *data;
    NSUInteger *cancelTaps;
    NSUInteger *doneTaps;
} SGHarnessSheet;

static NSUInteger sg_cancelTapCount, sg_doneTapCount;

static SGHarnessSheet makeSheetWithSections(UIWindow *window, NSArray<NSArray<NSDictionary *> *> *sections) {
    SGHarnessSheet sheet = {0};
    sg_cancelTapCount = 0;
    sg_doneTapCount = 0;
    UIView *root = window.rootViewController.view;
    for (UIView *old in root.subviews) [old removeFromSuperview];
    for (UIViewController *child in [window.rootViewController.childViewControllers copy]) {
        [child willMoveToParentViewController:nil];
        [child.view removeFromSuperview];
        [child removeFromParentViewController];
    }

    UIView *transitionView = [[SGHarnessTransitionView alloc] initWithFrame:root.bounds];
    [root addSubview:transitionView];

    UIView *dimmingView = [[UIView alloc] initWithFrame:transitionView.bounds];
    dimmingView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    [transitionView addSubview:dimmingView];

    // Live 13pro FLEX tree: UITransitionView -> UIDropShadowView (#1C1C1E@1.00) -> _UIDropShadowClippingView -> sheet-view.
    UIView *dropShadow = [[SGHarnessDropShadowView alloc] initWithFrame:CGRectMake(0, 47, kWidth, 797)];
    dropShadow.backgroundColor = [UIColor colorWithRed:0x1C / 255.0 green:0x1C / 255.0 blue:0x1E / 255.0 alpha:1];

    UIView *dropShadowClipping = [[SGHarnessDropShadowClippingView alloc] initWithFrame:dropShadow.bounds];
    dropShadowClipping.backgroundColor = [UIColor colorWithRed:0x1C / 255.0 green:0x1C / 255.0 blue:0x1E / 255.0 alpha:0.4];

    UIView *sheetView = [[UIView alloc] initWithFrame:dropShadowClipping.bounds];
    sheetView.accessibilityIdentifier = @"sheet-view";
    sheetView.backgroundColor = [UIColor colorWithRed:0x18 / 255.0 green:0x18 / 255.0 blue:0x18 / 255.0 alpha:1];
    sheetView.clipsToBounds = YES;

    UIView *washWrapper = [[UIView alloc] initWithFrame:sheetView.bounds];
    washWrapper.backgroundColor = [UIColor colorWithRed:0x1F / 255.0 green:0x1F / 255.0 blue:0x1F / 255.0 alpha:0.35];

    _TtC34PlaylistCuration_AddToPlaylistImpl26ATPContainerViewController *vc = [_TtC34PlaylistCuration_AddToPlaylistImpl26ATPContainerViewController new];
    _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView *container =
        [[_TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView alloc] initWithFrame:sheetView.bounds];
    container.backgroundColor = [UIColor colorWithRed:0x1F / 255.0 green:0x1F / 255.0 blue:0x1F / 255.0 alpha:0.35];
    vc.view = container;

    container.cancelButton = [UIControl new];
    container.cancelButton.accessibilityIdentifier = @"Encore.Button.Tertiary";
    container.cancelButton.accessibilityLabel = @"Cancel";
    [container.cancelButton addAction:[UIAction actionWithHandler:^(UIAction *action) { sg_cancelTapCount++; }]
                     forControlEvents:UIControlEventTouchUpInside];
    sheet.cancelLabel = label(@"Cancel", 12, UIFontWeightBold, UIColor.whiteColor);
    sheet.cancelLabel.frame = CGRectMake(0, 0, 48, 32);
    [container.cancelButton addSubview:sheet.cancelLabel];
    [container addSubview:container.cancelButton];

    container.doneTopButton = [UIControl new];
    container.doneTopButton.accessibilityIdentifier = @"Encore.Button.Tertiary";
    container.doneTopButton.hidden = YES;
    sheet.doneTopLabel = label(@"Done", 12, UIFontWeightBold, UIColor.whiteColor);
    sheet.doneTopLabel.frame = CGRectMake(0, 0, 48, 32);
    [container.doneTopButton addSubview:sheet.doneTopLabel];
    [container addSubview:container.doneTopButton];

    container.topNewPlaylistButton = [UIControl new];
    container.topNewPlaylistButton.accessibilityIdentifier = @"AddToPlaylist.TopBar.NewPlaylistButton";
    sheet.topNewPlaylistLabel = label(@"New playlist", 12, UIFontWeightBold, UIColor.greenColor);
    sheet.topNewPlaylistLabel.frame = CGRectMake(0, 0, 96, 32);
    [container.topNewPlaylistButton addSubview:sheet.topNewPlaylistLabel];
    [container addSubview:container.topNewPlaylistButton];

    _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView *main = [_TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView new];
    main.backgroundColor = [UIColor colorWithRed:0x12 / 255.0 green:0x12 / 255.0 blue:0x12 / 255.0 alpha:1];
    main.header = [UIView new];
    main.header.accessibilityIdentifier = @"Components.UI.SavedInHeaderAddToPlaylist";
    main.header.backgroundColor = [UIColor colorWithRed:0x1F / 255.0 green:0x1F / 255.0 blue:0x1F / 255.0 alpha:1];
    sheet.titleWrap = [[SPTEncoreLabel alloc] initWithFrame:CGRectMake(16, 0, 200, 32)];
    [sheet.titleWrap setSpotifyText:@"Saved in" size:17 weight:UIFontWeightBold color:UIColor.whiteColor];
    sheet.title = sheet.titleWrap.internalLabel;
    [main.header addSubview:sheet.titleWrap];

    UIControl *button = [[UIControl alloc] initWithFrame:CGRectMake(kWidth - 180, 0, 104, 32)];
    button.accessibilityIdentifier = @"SavedInHeaderAddToPlaylist.NewPlaylistButton";
    sheet.action = label(@"New playlist", 12, UIFontWeightBold, UIColor.greenColor);
    sheet.action.frame = button.bounds;
    [button addSubview:sheet.action];
    [main.header addSubview:button];

    UIControl *manage = [[UIControl alloc] initWithFrame:CGRectMake(kWidth - 72, 0, 56, 32)];
    manage.accessibilityIdentifier = @"SavedInHeaderAddToPlaylist.ManageDefaultsButton";
    sheet.manageIcon = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(0, 8, 16, 16)];
    sheet.manageLabel = label(@"Manage", 12, UIFontWeightRegular, UIColor.grayColor);
    sheet.manageLabel.frame = CGRectMake(20, 0, 36, 32);
    [manage addSubview:sheet.manageIcon];
    [manage addSubview:sheet.manageLabel];
    [main.header addSubview:manage];
    [main addSubview:main.header];

    sheet.data = [SGHarnessList new];
    sheet.data.sections = sections;
    UITableView *list = [[_TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    list.accessibilityIdentifier = @"AddToPlaylistTableView";
    list.backgroundColor = [UIColor colorWithRed:0x12 / 255.0 green:0x12 / 255.0 blue:0x12 / 255.0 alpha:1];
    list.rowHeight = kRowHeight;
    list.estimatedRowHeight = 0;
    list.estimatedSectionHeaderHeight = 0;
    list.sectionHeaderTopPadding = 0;
    list.separatorStyle = UITableViewCellSeparatorStyleNone;
    // Simulate Spotify reserving 98pt bottom space for ATPDoneButtonView.
    list.contentInset = UIEdgeInsetsMake(0, 0, 98, 0);
    list.verticalScrollIndicatorInsets = UIEdgeInsetsMake(0, 0, 98, 0);
    [list registerClass:SGHarnessCell.class forCellReuseIdentifier:@"row"];
    list.dataSource = sheet.data;
    list.delegate = sheet.data;
    main.list = list;
    [main addSubview:list];

    main.doneView = [_TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView new];
    [main.doneView.doneButton addAction:[UIAction actionWithHandler:^(UIAction *action) { sg_doneTapCount++; }]
                       forControlEvents:UIControlEventTouchUpInside];
    [main addSubview:main.doneView];

    container.mainView = main;
    [container addSubview:main];

    [window.rootViewController addChildViewController:vc];
    [washWrapper addSubview:container];
    [sheetView addSubview:washWrapper];
    [dropShadowClipping addSubview:sheetView];
    [dropShadow addSubview:dropShadowClipping];
    [transitionView addSubview:dropShadow];
    [vc didMoveToParentViewController:window.rootViewController];

    sheet.controller = vc;
    sheet.transitionView = transitionView;
    sheet.dimmingView = dimmingView;
    sheet.dropShadowView = dropShadow;
    sheet.dropShadowClippingView = dropShadowClipping;
    sheet.sheetView = sheetView;
    sheet.washWrapper = washWrapper;
    sheet.container = container;
    sheet.sheet = main;
    sheet.doneView = main.doneView;
    sheet.list = list;
    sheet.cancelTaps = &sg_cancelTapCount;
    sheet.doneTaps = &sg_doneTapCount;
    return sheet;
}

static SGHarnessSheet makeSheet(UIWindow *window) {
    return makeSheetWithSections(window, @[
        @[@{@"kind": @"Playlist", @"eyebrow": @"Default", @"title": @"Liked Songs", @"indicator": @"add", @"saved": @YES},
          @{@"kind": @"Playlist", @"title": @"all that is", @"subtitle": @"3.990 songs", @"indicator": @"add", @"saved": @YES, @"mixed": @YES},
          @{@"kind": @"YourLibrary", @"title": @"Your Library", @"subtitle": @"Saved", @"indicator": @"curation", @"saved": @YES}],
        @[@{@"kind": @"Playlist", @"title": @"zomra ta9ta7em", @"subtitle": @"32 songs", @"indicator": @"add", @"saved": @NO},
          @{@"kind": @"YourLibrary", @"title": @"Episodes", @"subtitle": @"Unsaved", @"indicator": @"curation", @"saved": @NO},
          @{@"kind": @"Folder", @"title": @"Demos lasmer", @"subtitle": @"3 playlists", @"indicator": @"chevron"},
          @{@"kind": @"NewPlaylist", @"title": @"New playlist"}],
    ]);
}

static void layOut(SGHarnessSheet sheet) {
    [sheet.container setNeedsLayout];
    [sheet.sheet setNeedsLayout];
    [sheet.list setNeedsLayout];
    [sheet.sheet.window layoutIfNeeded];
    [sheet.controller viewDidLayoutSubviews];
}

static NSString *snapshot(SGHarnessSheet sheet) {
    NSMutableString *state = [NSMutableString string];
    for (SGHarnessCell *cell in sheet.list.visibleCells) {
        UIImageView *addGlyph = glyphsIn(cell.addButton).firstObject;
        UIImageView *curGlyph = glyphsIn(cell.curationIcon).firstObject;
        [state appendFormat:@"%@|%@|%@|%.2f|%@|%@;", cell.title.font, cell.title.textColor, cell.subtitle.font, [cell activeArt].layer.cornerRadius,
         addGlyph.tintColor, curGlyph.tintColor];
        for (CALayer *layer in ownLayers(cell)) [state appendFormat:@"%@ %d;", NSStringFromCGRect(layer.frame), layer.hidden];
    }
    for (CALayer *layer in ownLayers(sheet.data.divider)) [state appendFormat:@"%@ %d;", NSStringFromCGRect(layer.frame), layer.hidden];
    [state appendFormat:@"%@|%@", sheet.title.font, sheet.action.font];
    return state;
}

static void checkInPlaceToggles(SGHarnessSheet sheet, NSString *pass) {
    // 1. AddToButton in-place saved <-> unsaved <-> disabled <-> hidden (without ATPTableView layout pass).
    SGHarnessCell *addCell = (SGHarnessCell *)[sheet.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    CHECK(addCell && [addCell.indicatorType isEqualToString:@"add"], @"%@: missing unsaved AddToButton row", pass);
    UIView *rowBefore = addCell.row;
    CGRect frameBefore = addCell.addButton.frame;

    // Simulate TouchDown + unsaved -> saved under Reduce Motion ON and OFF.
    sg_reduceMotion = YES;
    [addCell.addButton sendActionsForControlEvents:UIControlEventTouchDown];
    addCell.addButton.selected = YES;
    CHECK(addCell.addAnimation.alpha == 0 && CGAffineTransformIsIdentity(glyphsIn(addCell.addButton).firstObject.transform),
          @"%@: Reduce Motion left transform or Lottie visible", pass);
    checkGlyph(addCell.addButton, YES, YES, 16, [pass stringByAppendingString:@" in-place add->saved (RM)"]);

    addCell.addButton.selected = NO;
    checkGlyph(addCell.addButton, NO, YES, 16, [pass stringByAppendingString:@" in-place add->unsaved"]);

    sg_reduceMotion = NO;
    [addCell.addButton sendActionsForControlEvents:UIControlEventTouchDown];
    addCell.addButton.selected = YES;
    checkGlyph(addCell.addButton, YES, YES, 16, [pass stringByAppendingString:@" in-place add->saved"]);

    addCell.addButton.enabled = NO;
    CHECK(addCell.addAnimation.alpha == 0, @"%@: disabled AddToButton exposed Spotify Lottie", pass);
    checkGlyph(addCell.addButton, YES, NO, 16, [pass stringByAppendingString:@" in-place add disabled"]);

    addCell.addButton.enabled = YES;
    addCell.addButton.selected = NO;
    checkGlyph(addCell.addButton, NO, YES, 16, [pass stringByAppendingString:@" in-place add re-enabled"]);
    CHECK(addCell.row == rowBefore && CGRectEqualToRect(addCell.addButton.frame, frameBefore),
          @"%@: AddToButton frame or row subtree changed on toggle", pass);

    // 2. CurationButton in-place saved -> unsaved -> nil -> saved without recreating row subtree.
    SGHarnessCell *curCell = (SGHarnessCell *)[sheet.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]];
    CHECK(curCell && [curCell.indicatorType isEqualToString:@"curation"], @"%@: missing saved CurationButton row", pass);
    UIView *curRowBefore = curCell.row;
    [curCell.curationIcon renderIcon:&plusIconToken];
    CHECK(curCell.curationIcon.layer.contents == nil, @"%@: CurationButton unsaved exposed native contents", pass);
    checkGlyph(curCell.curationIcon, NO, YES, 24, [pass stringByAppendingString:@" in-place curation->unsaved"]);

    [curCell.curationIcon renderIcon:NULL];
    CHECK(curCell.curationIcon.layer.contents == nil && glyphsIn(curCell.curationIcon).firstObject.alpha == 0,
          @"%@: CurationButton nil icon left stale glyph", pass);

    [curCell.curationIcon renderIcon:mockCheckAltFill];
    CHECK(curCell.curationIcon.layer.contents == nil, @"%@: CurationButton saved exposed native contents", pass);
    checkGlyph(curCell.curationIcon, YES, YES, 24, [pass stringByAppendingString:@" in-place curation->saved"]);
    CHECK(curCell.row == curRowBefore, @"%@: CurationButton row subtree changed on toggle", pass);
}

static void checkFirstSave(UIWindow *window) {
    UIView *sheet = [[_TtC33AlignedCuration_FirstSavePageImpl18FirstSaveSheetView alloc] initWithFrame:window.bounds];
    UIView *row = [[UIView alloc] initWithFrame:sheet.bounds];
    [sheet addSubview:row];
    UIControl *box = [[_TtCE18Encore_CheckboxKitO16EncoreFoundation6Encore14CheckboxButton alloc] initWithFrame:CGRectMake(0, 0, 44, 44)];
    box.accessibilityIdentifier = @"Encore.CheckBoxButton.Selected";
    box.accessibilityLabel = @"선택 해제";
    [row addSubview:box];
    SPTEncoreIconView *off = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(10, 10, 24, 24)];
    SPTEncoreIconView *on = [[SPTEncoreIconView alloc] initWithFrame:off.frame];
    off.hidden = YES;
    [box addSubview:off];
    [box addSubview:on];
    id offContents = [off renderIcon:mockCheckAltFill];
    id onContents = [on renderIcon:&tuneIconToken];
    [window addSubview:sheet];
    CHECK(!box.selected && !on.hidden && off.hidden && !on.layer.contents, @"First Save exposed its native selected icon");
    checkGlyph(on, YES, YES, 24, @"First Save selected, non-check token");
    box.enabled = NO;
    checkGlyph(on, YES, NO, 24, @"First Save disabled");
    box.accessibilityIdentifier = @"Encore.CheckBoxButton.Unselected";
    on.hidden = YES;
    off.hidden = NO;
    [off layoutIfNeeded];
    CHECK(!off.layer.contents && on.hidden, @"First Save exposed its native alternate icon");
    checkGlyph(off, NO, NO, 24, @"First Save unselected despite check token");
    box.enabled = YES;
    checkGlyph(off, NO, YES, 24, @"First Save reenabled");
    box.accessibilityIdentifier = @"Encore.CheckBoxButton.Selected";
    checkGlyph(off, YES, YES, 24, @"First Save same-view toggle");
    CHECK(!box.selected && [box.accessibilityLabel isEqual:@"선택 해제"] && box.userInteractionEnabled,
          @"First Save checkbox action or accessibility changed");
    [window addSubview:row];
    [row layoutIfNeeded];
    CHECK(off.layer.contents == offContents && on.layer.contents == onContents &&
          !glyphsIn(off).firstObject.image && !glyphsIn(on).firstObject.image, @"checkbox reused outside First Save retained a sheet mark");
    [row removeFromSuperview];
    [sheet removeFromSuperview];
}

static void checkOutsideSheetUnchanged(UIWindow *window) {
    // On default preferences (SGRSavedMarkSpotify), AddToButton & CurationButton OUTSIDE Saved in sheet must stay Spotify's.
    if (![sg_mark isEqualToString:@"default"]) return;
    UIView *outside = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, 100)];
    [window addSubview:outside];
    UIView *anim = nil;
    UIButton *add = makeAddToButton(&anim);
    add.frame = CGRectMake(0, 0, 44, 44);
    add.selected = YES;
    [outside addSubview:add];
    [add setNeedsLayout];
    [add layoutIfNeeded];
    CHECK(anim.alpha == 1 && glyphsIn(add).count == 0, @"default Saved mark altered AddToButton outside Saved in sheet");

    UIControl *cur = [[UIControl alloc] initWithFrame:CGRectMake(44, 0, 44, 44)];
    cur.accessibilityIdentifier = @"Components.UI.CurationButton";
    SPTEncoreIconView *icon = [[SPTEncoreIconView alloc] initWithFrame:CGRectMake(10, 10, 24, 24)];
    [cur addSubview:icon];
    [outside addSubview:cur];
    id native = [icon renderIcon:mockCheckAltFill];
    [icon setNeedsLayout];
    [icon layoutIfNeeded];
    CHECK(icon.layer.contents == native && glyphsIn(icon).count == 0, @"default Saved mark altered CurationButton outside Saved in sheet");
    [outside removeFromSuperview];
}

static BOOL colorMatchesRGB(UIColor *a, UIColor *b) {
    if (!a || !b) return NO;
    CGFloat ar = 0, ag = 0, ab = 0, aa = 0, br = 0, bg = 0, bb = 0, ba = 0;
    if (![a getRed:&ar green:&ag blue:&ab alpha:&aa] || ![b getRed:&br green:&bg blue:&bb alpha:&ba]) return NO;
    return aa > 0.5 && fabs(ar - br) < 0.02 && fabs(ag - bg) < 0.02 && fabs(ab - bb) < 0.02;
}

static BOOL circleGlassHasAccentTint(UIView *shape, UIColor *accent) {
    if (colorMatchesRGB(shape.backgroundColor, accent)) return YES;
    if ([shape isKindOfClass:UIVisualEffectView.class]) {
        UIVisualEffectView *ev = (UIVisualEffectView *)shape;
        if (colorMatchesRGB(ev.contentView.backgroundColor, accent)) return YES;
        if (@available(iOS 26.0, *)) {
            if ([ev.effect isKindOfClass:UIGlassEffect.class]) {
                return colorMatchesRGB(((UIGlassEffect *)ev.effect).tintColor, accent);
            }
        }
    }
    return NO;
}

static void checkTopBarAndSearch(SGHarnessSheet sheet, BOOL rtl, BOOL expectDoneActive, NSString *pass) {
    UIButton *topClose = (UIButton *)findById(sheet.container, @"SGR.SavedIn.CloseButton");
    UIButton *topDone = (UIButton *)findById(sheet.container, @"SGR.SavedIn.DoneButton");
    UILabel *topTitle = (UILabel *)findById(sheet.container, @"SGR.SavedIn.TopTitle");
    CHECK(topClose && topDone && topTitle, @"%@: missing Apple Music top bar controls", pass);

    // 44x44 circular glass buttons, RTL mirrored.
    CGFloat wantCloseX = rtl ? (kWidth - 16 - 44) : 16;
    CGFloat wantDoneX = rtl ? 16 : (kWidth - 16 - 44);
    CHECK(CGSizeEqualToSize(topClose.bounds.size, CGSizeMake(44, 44)) && fabs(CGRectGetMinX(topClose.frame) - wantCloseX) < 0.5,
          @"%@: close button frame %@, want x=%.0f 44x44", pass, NSStringFromCGRect(topClose.frame), wantCloseX);
    CHECK(CGSizeEqualToSize(topDone.bounds.size, CGSizeMake(44, 44)) && fabs(CGRectGetMinX(topDone.frame) - wantDoneX) < 0.5,
          @"%@: done button frame %@, want x=%.0f 44x44", pass, NSStringFromCGRect(topDone.frame), wantDoneX);
    CHECK(CGRectGetMinX(topTitle.frame) >= 16 + 44 && CGRectGetMaxX(topTitle.frame) <= kWidth - 16 - 44 &&
          topTitle.textAlignment == NSTextAlignmentCenter,
          @"%@: top title not centered between circular buttons (%@)", pass, NSStringFromCGRect(topTitle.frame));

    // SF Symbols & circular glass shape behind each button.
    UIImage *closeImage = [topClose imageForState:UIControlStateNormal];
    UIImage *doneImage = [topDone imageForState:UIControlStateNormal];
    CHECK(closeImage && [closeImage.description containsString:@"xmark"], @"%@: close button missing xmark glyph (%@)", pass, closeImage);
    CHECK(doneImage && [doneImage.description containsString:@"checkmark"], @"%@: done button missing checkmark glyph (%@)", pass, doneImage);
    UIView *closeGlass = topClose.subviews.firstObject;
    UIView *doneGlass = topDone.subviews.firstObject;
    CHECK(closeGlass && !closeGlass.userInteractionEnabled && closeGlass.accessibilityElementsHidden &&
          CGSizeEqualToSize(closeGlass.bounds.size, CGSizeMake(44, 44)) &&
          closeGlass.overrideUserInterfaceStyle == expectedStyle(),
          @"%@: close glass circle missing or wrong style (%ld vs %ld)", pass, (long)closeGlass.overrideUserInterfaceStyle, (long)expectedStyle());
    CHECK(doneGlass && !doneGlass.userInteractionEnabled && doneGlass.accessibilityElementsHidden &&
          CGSizeEqualToSize(doneGlass.bounds.size, CGSizeMake(44, 44)) &&
          doneGlass.overrideUserInterfaceStyle == expectedStyle(),
          @"%@: done glass circle missing or wrong style (%ld vs %ld)", pass, (long)doneGlass.overrideUserInterfaceStyle, (long)expectedStyle());
    CHECK([topClose.tintColor isEqual:expectedPrimary()],
          @"%@: close glyph tint %@, want %@", pass, topClose.tintColor, expectedPrimary());

    UIColor *wantDoneInk = expectDoneActive ? expectedContrastInk(expectedAccent()) : expectedPrimary();
    CHECK([topDone.tintColor isEqual:wantDoneInk],
          @"%@: done glyph tint %@, want %@ (active=%d)", pass, topDone.tintColor, wantDoneInk, expectDoneActive);
    CHECK(circleGlassHasAccentTint(doneGlass, expectedAccent()) == expectDoneActive,
          @"%@: done glass circle accent-tinted=%d, want %d", pass, circleGlassHasAccentTint(doneGlass, expectedAccent()), expectDoneActive);
    CHECK(!circleGlassHasAccentTint(closeGlass, expectedAccent()),
          @"%@: close glass circle unexpectedly took accent tint", pass);

    // Accessibility labels & traits preserved from Spotify's localized controls.
    CHECK([topClose.accessibilityLabel isEqualToString:@"Cancel"] && (topClose.accessibilityTraits & UIAccessibilityTraitButton),
          @"%@: close button accessibility mutated (%@)", pass, topClose.accessibilityLabel);
    CHECK([topDone.accessibilityLabel isEqualToString:@"Done"] && (topDone.accessibilityTraits & UIAccessibilityTraitButton),
          @"%@: done button accessibility mutated (%@)", pass, topDone.accessibilityLabel);
    CHECK((topTitle.accessibilityTraits & UIAccessibilityTraitHeader) && [topTitle.textColor isEqual:expectedPrimary()] &&
          sameFont(topTitle.font, 17, UIFontWeightBold),
          @"%@: top title font/color/traits invalid (%@ %@)", pass, topTitle.font, topTitle.textColor);

    // Original header title & top bar Cancel/Done/NewPlaylist vanished to avoid duplication or overlap.
    CHECK(sheet.title.alpha == 0 && sheet.titleWrap.alpha == 0 && sheet.titleWrap.accessibilityElementsHidden,
          @"%@: duplicate header title was not hidden", pass);
    _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView *container = (id)sheet.container;
    CHECK(container.cancelButton.alpha == 0 && !container.cancelButton.userInteractionEnabled &&
          container.doneTopButton.alpha == 0 && container.topNewPlaylistButton.alpha == 0,
          @"%@: Spotify stock top bar controls still visible", pass);

    // Translucent glass search bar pill.
    UIVisualEffectView *searchGlass = (UIVisualEffectView *)findById(sheet.data.searchField, @"SGR.SavedIn.SearchGlass");
    BOOL solid = SGRReduceTransparency() || SGOptimizedModeActive();
    CHECK([searchGlass isKindOfClass:UIVisualEffectView.class] && searchGlass.superview == sheet.data.searchField &&
          searchGlass.overrideUserInterfaceStyle == expectedStyle() &&
          (solid ? (searchGlass.effect == nil && CGColorGetAlpha(searchGlass.backgroundColor.CGColor) > 0.5)
                 : (searchGlass.effect != nil && CGColorGetAlpha(searchGlass.backgroundColor.CGColor) == 0)),
          @"%@: search bar glass state wrong (solid=%d effect=%@ bg=%@ style=%ld)", pass, solid, searchGlass.effect,
          searchGlass.backgroundColor, (long)searchGlass.overrideUserInterfaceStyle);
    CHECK([sheet.data.searchField.textColor isEqual:expectedPrimary()] &&
          [sheet.data.searchField.tintColor isEqual:expectedAccent()],
          @"%@: search bar text/tint ink wrong", pass);
}

static void checkSheetSurface(SGHarnessSheet sheet, NSString *pass) {
    BOOL legacy = [sg_mode isEqualToString:@"legacy"];
    BOOL solid = SGRReduceTransparency() || SGOptimizedModeActive();
    UIVisualEffectView *surface = (UIVisualEffectView *)findById(sheet.sheetView, @"SGR.SavedIn.GlassSurface");
    UIUserInterfaceStyle actualBackingStyle = UIUserInterfaceStyleDark;
    if (legacy) {
        CHECK(surface == nil, @"%@: legacy mode unexpectedly installed iOS 26 glass surface", pass);
        UIView *plate = findById(sheet.sheetView, @"SGR.Harness.LegacyPlate");
        CHECK(plate != nil && plate.superview == sheet.sheetView && sheet.sheetView.subviews.firstObject == plate,
              @"%@: legacy sheet surface plate missing", pass);
        actualBackingStyle = plate.overrideUserInterfaceStyle;
        CHECK(actualBackingStyle == expectedStyle(),
              @"%@: legacy plate polarity (%ld) diverged from expected (%ld)", pass, (long)actualBackingStyle, (long)expectedStyle());
    } else {
        CHECK([surface isKindOfClass:UIVisualEffectView.class] && surface.superview == sheet.sheetView &&
              sheet.sheetView.subviews.firstObject == surface &&
              !surface.userInteractionEnabled && surface.accessibilityElementsHidden &&
              surface.overrideUserInterfaceStyle == expectedStyle(),
              @"%@: modern Liquid Glass sheet surface missing or wrong style (%ld vs %ld)",
              pass, (long)surface.overrideUserInterfaceStyle, (long)expectedStyle());
        actualBackingStyle = surface.overrideUserInterfaceStyle;
        if (solid) {
            CHECK(surface.effect == nil && CGColorGetAlpha(surface.backgroundColor.CGColor) == 1.0,
                  @"%@: solid fallback did not clear effect and apply solid fill (effect=%@ bg=%@)",
                  pass, surface.effect, surface.backgroundColor);
        } else {
            CHECK(surface.effect != nil && CGColorGetAlpha(surface.backgroundColor.CGColor) == 0.0,
                  @"%@: translucent Liquid Glass surface missing effect or opaque bg (effect=%@ bg=%@)",
                  pass, surface.effect, surface.backgroundColor);
        }
    }
    // Verify title, close icon, and visible row titles have readable contrast against the actual rendered backing polarity.
    UILabel *topTitle = (UILabel *)findById(sheet.container, @"SGR.SavedIn.TopTitle");
    UIButton *topClose = (UIButton *)findById(sheet.container, @"SGR.SavedIn.CloseButton");
    if (topTitle) checkReadableAgainstBacking(topTitle.textColor, actualBackingStyle, [pass stringByAppendingString:@" topTitle"]);
    if (topClose) checkReadableAgainstBacking(topClose.tintColor, actualBackingStyle, [pass stringByAppendingString:@" topClose"]);
    for (SGHarnessCell *cell in sheet.list.visibleCells) {
        if (![cell.kind isEqualToString:@"placeholder"] && ![cell.kind isEqualToString:@"NewPlaylist"]) {
            checkReadableAgainstBacking(cell.title.textColor, actualBackingStyle, [pass stringByAppendingString:@" rowTitle"]);
        }
    }
    // Opaque gray washes cleared inside sheet, DropShadowClippingView, AND DropShadowView (2 levels up, D1);
    // modal dimming outside sheet untouched.
    CHECK(CGColorGetAlpha(sheet.dropShadowView.backgroundColor.CGColor) == 0 && !sheet.dropShadowView.opaque &&
          CGColorGetAlpha(sheet.dropShadowClippingView.backgroundColor.CGColor) == 0 && !sheet.dropShadowClippingView.opaque &&
          CGColorGetAlpha(sheet.sheetView.backgroundColor.CGColor) == 0 &&
          CGColorGetAlpha(sheet.washWrapper.backgroundColor.CGColor) == 0 &&
          CGColorGetAlpha(sheet.container.backgroundColor.CGColor) == 0 &&
          CGColorGetAlpha(sheet.sheet.backgroundColor.CGColor) == 0 &&
          CGColorGetAlpha(sheet.list.backgroundColor.CGColor) == 0,
          @"%@: opaque/dark sheet washes not cleared (dropShadow=%@ clipping=%@)", pass,
          sheet.dropShadowView.backgroundColor, sheet.dropShadowClippingView.backgroundColor);
    CHECK(fabs(CGColorGetAlpha(sheet.dimmingView.backgroundColor.CGColor) - 0.45) < 0.01,
          @"%@: modal dimming view outside sheet was altered", pass);
}

static void checkNamesakes(UIWindow *window, BOOL rtl, BOOL withIdentifiers);

static void checkSheet(UIWindow *window, BOOL rtl) {
    sg_lightSystem = NO;
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    window.traitOverrides.layoutDirection = rtl ? UITraitEnvironmentLayoutDirectionRightToLeft : UITraitEnvironmentLayoutDirectionLeftToRight;
    SGHarnessSheet sheet = makeSheet(window);
    layOut(sheet);
    HARNESS_AWAIT(sheet.list.visibleCells.count == 7);
    NSString *pass = [NSString stringWithFormat:@"%@/%@", sg_mark, rtl ? @"rtl" : @"ltr"];
    CHECK(!SGOptimizedModeActive(), @"%@: optimized mode should start inactive", pass);
    checkSheetSurface(sheet, pass);
    checkTopBarAndSearch(sheet, rtl, YES, pass);

    // Live localized title syncs when Spotify updates SPTEncoreLabel, without re-showing duplicate label.
    UILabel *topTitle = (UILabel *)findById(sheet.container, @"SGR.SavedIn.TopTitle");
    CHECK([topTitle.text isEqualToString:@"Saved in"], @"%@: top title text %@, want Saved in", pass, topTitle.text);
    [sheet.titleWrap setSpotifyText:@"저장된 위치" size:17 weight:UIFontWeightBold color:UIColor.whiteColor];
    CHECK([topTitle.text isEqualToString:@"저장된 위치"] && sheet.title.alpha == 0 && sheet.titleWrap.alpha == 0,
          @"%@: live title update failed or re-exposed duplicate title (%@)", pass, topTitle.text);
    [sheet.titleWrap setSpotifyText:@"Saved in" size:17 weight:UIFontWeightBold color:UIColor.whiteColor];

    // Header NewPlaylistButton & ManageDefaultsButton both styled in accent.
    CHECK(sameFont(sheet.action.font, 15, UIFontWeightSemibold) && [sheet.action.textColor isEqual:expectedAccent()],
          @"%@: New playlist %@ %@", pass, sheet.action.font, sheet.action.textColor);
    CHECK(sameFont(sheet.manageLabel.font, 15, UIFontWeightSemibold) && [sheet.manageLabel.textColor isEqual:expectedAccent()] &&
          [sheet.manageIcon.foregroundColor isEqual:expectedAccent()] && [sheet.manageIcon.activeForegroundColor isEqual:expectedAccent()],
          @"%@: ManageDefaultsButton label/icon not accent-tinted", pass);

    // Bottom ATPDoneButtonView hidden completely and table bottom insets cleaned up.
    CHECK(sheet.doneView.hidden && sheet.doneView.alpha == 0 && !sheet.doneView.userInteractionEnabled &&
          sheet.doneView.accessibilityElementsHidden && sheet.doneView.gradient.hidden,
          @"%@: bottom ATPDoneButtonView was not hidden", pass);
    CHECK(fabs(sheet.list.contentInset.bottom - SGRSideMargin) < 0.01 &&
          fabs(sheet.list.verticalScrollIndicatorInsets.bottom) < 0.01,
          @"%@: ATPTableView bottom insets not cleaned (content=%.1f scroll=%.1f)",
          pass, sheet.list.contentInset.bottom, sheet.list.verticalScrollIndicatorInsets.bottom);

    // Tapping top-right Done invokes done-button's real target-action; tapping Close invokes Cancel.
    UIButton *topClose = (UIButton *)findById(sheet.container, @"SGR.SavedIn.CloseButton");
    UIButton *topDone = (UIButton *)findById(sheet.container, @"SGR.SavedIn.DoneButton");
    [topDone sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(*sheet.doneTaps == 1, @"%@: tapping top-right Done did not invoke done-button action (%lu)", pass, (unsigned long)*sheet.doneTaps);
    [topClose sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(*sheet.cancelTaps == 1, @"%@: tapping top-left Close did not invoke Cancel action (%lu)", pass, (unsigned long)*sheet.cancelTaps);

    // D2: Simulate Spotify restoring ATPDoneButtonView alpha=1 and hidden=NO after a row toggle WITHOUT laying out
    // ATPMainView; ATPDoneButtonView must stay invisible/non-interactive while top-right Done still invokes done-button.
    sheet.doneView.hidden = NO;
    sheet.doneView.alpha = 1.0;
    CHECK(sheet.doneView.hidden && sheet.doneView.alpha == 0 && !sheet.doneView.userInteractionEnabled &&
          sheet.doneView.accessibilityElementsHidden && sheet.doneView.layer.hidden && sheet.doneView.layer.mask != nil,
          @"%@: ATPDoneButtonView reappeared after Spotify set hidden=NO/alpha=1", pass);
    [topDone sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(*sheet.doneTaps == 2, @"%@: top-right Done failed to invoke done-button after suppression (%lu)", pass, (unsigned long)*sheet.doneTaps);

    // D3: NewPlaylist row under Encore.ListRow (UIControl) -> SPTEncoreLabel stays accent even after attributedText overwrite.
    SGHarnessCell *newPlaylistCell = (SGHarnessCell *)[sheet.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:3 inSection:1]];
    CHECK(newPlaylistCell && [newPlaylistCell.kind isEqualToString:@"NewPlaylist"], @"%@: missing NewPlaylist row", pass);
    [newPlaylistCell.titleWrap setSpotifyText:@"새 플레이리스트" size:16 weight:UIFontWeightRegular color:UIColor.whiteColor];
    CHECK(sameFont(newPlaylistCell.title.font, 17, UIFontWeightRegular) && [newPlaylistCell.title.textColor isEqual:expectedAccent()] &&
          [[newPlaylistCell.title.attributedText attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] isEqual:expectedAccent()],
          @"%@: NewPlaylist label inside Encore.ListRow lost accent after attributedText overwrite (%@)", pass, newPlaylistCell.title.textColor);
    [newPlaylistCell.titleWrap setSpotifyText:@"New playlist" size:16 weight:UIFontWeightBold color:UIColor.whiteColor];

    checkRows(sheet.list, sheet.data, rtl, @"first");
    checkDivider(sheet.data, pass);

    NSString *before = snapshot(sheet);
    layOut(sheet);
    CHECK([snapshot(sheet) isEqualToString:before], @"%@: a second pass changed the sheet:\n%@\n%@", pass, before, snapshot(sheet));

    checkInPlaceToggles(sheet, pass);

    // Remember cell -> row pointers so we prove cell reuse happens in-place without recreating row subtrees.
    NSMapTable<SGHarnessCell *, UIView *> *rowsByCell = [NSMapTable strongToWeakObjectsMapTable];
    for (SGHarnessCell *cell in sheet.list.visibleCells) [rowsByCell setObject:cell.row forKey:cell];

    sheet.data.sections = @[
        @[@{@"kind": @"placeholder"},
          @{@"kind": @"Playlist", @"title": @"forgotten songs", @"subtitle": @"42 songs", @"indicator": @"add", @"saved": @NO, @"mixed": @YES},
          @{@"kind": @"YourLibrary", @"title": @"Liked Episodes", @"subtitle": @"Saved", @"indicator": @"curation", @"saved": @YES}],
        @[@{@"kind": @"Playlist", @"eyebrow": @"Default", @"title": @"Liked Songs", @"indicator": @"add", @"saved": @YES},
          @{@"kind": @"NewPlaylist", @"title": @"New playlist"},
          @{@"kind": @"Folder", @"title": @"Demos lasmer", @"subtitle": @"3 playlists", @"indicator": @"chevron"},
          @{@"kind": @"Playlist", @"title": @"Offline mix", @"subtitle": @"18 songs", @"indicator": @"add", @"saved": @NO, @"enabled": @NO}],
    ];
    [sheet.list reloadData];
    layOut(sheet);
    HARNESS_AWAIT(sheet.list.visibleCells.count == 7);
    NSUInteger preserved = 0;
    for (SGHarnessCell *cell in sheet.list.visibleCells) {
        UIView *prior = [rowsByCell objectForKey:cell];
        if (prior) {
            CHECK(cell.row == prior, @"%@: reused cell recreated its row subtree", pass);
            preserved++;
        }
    }
    CHECK(preserved > 0, @"%@: reloadData did not reuse any existing cell", pass);
    checkRows(sheet.list, sheet.data, rtl, @"reused");
    checkDivider(sheet.data, [pass stringByAppendingString:@" reused"]);

    // Dynamic contrast update reaches hairlines AND unsaved selection indicators.
    sg_contrast = YES;
    layOut(sheet);
    checkRows(sheet.list, sheet.data, rtl, @"contrast");
    checkDivider(sheet.data, [pass stringByAppendingString:@" contrast"]);
    sg_contrast = NO;

    // Reduce Transparency and Optimized Mode: verify stationary live notification refresh (B4) AND repeated layout
    // passes under Reduce Transparency / Optimized Mode preserving Done's accent fill (B2).
    if ([sg_mode isEqualToString:@"modern"]) {
        checkSheetSurface(sheet, [pass stringByAppendingString:@" normal"]);

        // Stationary Reduce Transparency transition via notification only (no manual layOut).
        sg_reduceTransparency = YES;
        [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
        checkSheetSurface(sheet, [pass stringByAppendingString:@" RT-stationary"]);
        checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" RT-stationary"]);
        // Repeated layout passes under Reduce Transparency must preserve Done's accent fill (B2).
        layOut(sheet);
        layOut(sheet);
        checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" RT-repeated"]);
        sg_reduceTransparency = NO;
        [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
        checkSheetSurface(sheet, [pass stringByAppendingString:@" RT-off-stationary"]);
        checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" RT-off-stationary"]);

        // Stationary Low Power Optimized Mode transition via SGOptimizedModeDidChange only (no manual layOut).
        sg_lowPower = YES;
        CHECK(SGOptimizedModeActive(), @"%@: Low Power Mode did not activate optimized mode", pass);
        [NSNotificationCenter.defaultCenter postNotificationName:SGOptimizedModeDidChange object:nil];
        checkSheetSurface(sheet, [pass stringByAppendingString:@" LPM-stationary"]);
        checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" LPM-stationary"]);
        layOut(sheet);
        checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" LPM-repeated"]);
        sg_lowPower = NO;
        CHECK(!SGOptimizedModeActive(), @"%@: clearing Low Power Mode left optimized mode active", pass);
        [NSNotificationCenter.defaultCenter postNotificationName:SGOptimizedModeDidChange object:nil];
        checkSheetSurface(sheet, [pass stringByAppendingString:@" LPM-off-stationary"]);
        checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" LPM-off-stationary"]);

        // Stationary Thermal Optimized Mode transition via SGOptimizedModeDidChange.
        sg_thermalState = NSProcessInfoThermalStateFair;
        CHECK(SGOptimizedModeActive(), @"%@: elevated thermal state did not activate optimized mode", pass);
        [NSNotificationCenter.defaultCenter postNotificationName:SGOptimizedModeDidChange object:nil];
        checkSheetSurface(sheet, [pass stringByAppendingString:@" thermal-stationary"]);
        sg_thermalState = NSProcessInfoThermalStateNominal;
        CHECK(!SGOptimizedModeActive(), @"%@: clearing thermal state left optimized mode active", pass);
        [NSNotificationCenter.defaultCenter postNotificationName:SGOptimizedModeDidChange object:nil];
        checkSheetSurface(sheet, [pass stringByAppendingString:@" thermal-off-stationary"]);
    } else {
        // Legacy Reduce Transparency repeated layout passes also preserve Done's accent fill (B2).
        sg_reduceTransparency = YES;
        [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
        layOut(sheet);
        layOut(sheet);
        checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" legacy-RT-repeated"]);
        sg_reduceTransparency = NO;
        [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
        checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" legacy-RT-off"]);
    }

    // Unthemed iOS System Light Mode (issue #425): both modern and legacy stay dark-backed with readable ink
    // and readable default neon green (#37F200) accent instead of turning light gray with low-contrast green.
    sg_lightSystem = YES;
    sg_accent = [UIColor colorWithRed:0x37 / 255.0 green:0xF2 / 255.0 blue:0.0 alpha:1];
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    layOut(sheet);
    checkSheetSurface(sheet, [pass stringByAppendingString:@" unthemed-light-system"]);
    checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" unthemed-light-system"]);
    checkRows(sheet.list, sheet.data, rtl, @"unthemed-light-system");
    checkDivider(sheet.data, [pass stringByAppendingString:@" unthemed-light-system"]);
    UIColor *darkGlassRef = [UIColor colorWithRed:0x1F / 255.0 green:0x1F / 255.0 blue:0x1F / 255.0 alpha:1];
    CHECK(sheet.sheetView.overrideUserInterfaceStyle == UIUserInterfaceStyleDark &&
          sheet.container.overrideUserInterfaceStyle == UIUserInterfaceStyleDark,
          @"%@: unthemed sheet under iOS Light Mode did not pin Dark override style", pass);
    checkAccentContrast(sheet.action.textColor, darkGlassRef, 4.5, [pass stringByAppendingString:@" unthemed-light-sys NewPlaylist"]);
    checkAccentContrast(sheet.manageLabel.textColor, darkGlassRef, 4.5, [pass stringByAppendingString:@" unthemed-light-sys Manage"]);
    sg_accent = nil;
    sg_lightSystem = NO;
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    layOut(sheet);

    // Custom Dark theme palette applied via stationary SGPageThemeDidChange notification (B4).
    sg_palette = [SGHarnessPalette new];
    sg_palette.primary = [UIColor colorWithRed:0.95 green:0.92 blue:0.88 alpha:1];
    sg_palette.secondary = [UIColor colorWithRed:0.75 green:0.70 blue:0.65 alpha:1];
    sg_palette.tertiary = [UIColor colorWithRed:0.55 green:0.50 blue:0.45 alpha:1];
    sg_palette.accent = [UIColor colorWithRed:0.20 green:0.65 blue:0.95 alpha:1];
    sg_palette.hairline = [UIColor colorWithRed:0.40 green:0.35 blue:0.30 alpha:0.30];
    sg_palette.glass = [UIColor colorWithRed:0.14 green:0.12 blue:0.10 alpha:1];
    sg_palette.card = [UIColor colorWithRed:0.18 green:0.16 blue:0.14 alpha:1];
    sg_palette.style = UIUserInterfaceStyleDark;
    SGRThemeForView = paletteForView;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:sg_palette];
    checkSheetSurface(sheet, [pass stringByAppendingString:@" themed-dark-stationary"]);
    checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" themed-dark-stationary"]);
    CHECK([sheet.action.textColor isEqual:sg_palette.accent] && [sheet.manageLabel.textColor isEqual:sg_palette.accent],
          @"%@: dark theme palette did not repaint header actions", pass);
    checkRows(sheet.list, sheet.data, rtl, @"themed-dark");
    checkDivider(sheet.data, [pass stringByAppendingString:@" themed-dark"]);

    // Custom Light theme palette (mockup panel 3): light backing + dark readable text on both modern and legacy.
    SGHarnessPalette *lightTheme = [SGHarnessPalette new];
    lightTheme.primary = [UIColor colorWithRed:0.08 green:0.09 blue:0.11 alpha:1];
    lightTheme.secondary = [UIColor colorWithRed:0.32 green:0.35 blue:0.40 alpha:1];
    lightTheme.tertiary = [UIColor colorWithRed:0.50 green:0.53 blue:0.58 alpha:1];
    lightTheme.accent = [UIColor colorWithRed:0.72 green:0.10 blue:0.18 alpha:1];
    lightTheme.hairline = [UIColor colorWithRed:0.08 green:0.09 blue:0.11 alpha:0.14];
    lightTheme.glass = [UIColor colorWithRed:0.91 green:0.93 blue:0.96 alpha:1];
    lightTheme.card = [UIColor colorWithRed:0.97 green:0.98 blue:1.00 alpha:1];
    lightTheme.style = UIUserInterfaceStyleLight;
    sg_palette = lightTheme;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:sg_palette];
    checkSheetSurface(sheet, [pass stringByAppendingString:@" themed-light"]);
    checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" themed-light"]);
    checkRows(sheet.list, sheet.data, rtl, @"themed-light");
    checkDivider(sheet.data, [pass stringByAppendingString:@" themed-light"]);

    // Retrine Light App Theme (SGRThemeForPage == lightTheme) while SGRTheme.x gives sheet-view darkPanel (B3):
    // modern renders Light Liquid Glass + dark ink; legacy matches darkPanel backing with light readable ink.
    SGHarnessPalette *darkPanel = [SGHarnessPalette new];
    darkPanel.primary = UIColor.whiteColor;
    darkPanel.secondary = [UIColor colorWithWhite:1 alpha:0.65];
    darkPanel.tertiary = [UIColor colorWithWhite:1 alpha:0.40];
    darkPanel.accent = [UIColor colorWithRed:0.20 green:0.65 blue:0.95 alpha:1];
    darkPanel.hairline = [UIColor colorWithWhite:1 alpha:0.14];
    darkPanel.glass = [UIColor colorWithWhite:0.18 alpha:1];
    darkPanel.card = [UIColor colorWithWhite:0.22 alpha:1];
    darkPanel.style = UIUserInterfaceStyleDark;
    sg_pagePalette = lightTheme;
    sg_palette = darkPanel;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:lightTheme];
    checkSheetSurface(sheet, [pass stringByAppendingString:@" light-page-dark-panel"]);
    checkTopBarAndSearch(sheet, rtl, YES, [pass stringByAppendingString:@" light-page-dark-panel"]);
    checkRows(sheet.list, sheet.data, rtl, @"light-page-dark-panel");
    checkDivider(sheet.data, [pass stringByAppendingString:@" light-page-dark-panel"]);

    // Bright green accents (#37F200 and #1ED760) under Retrine Light theme must be constrained to >= 4.5:1 contrast
    // across header actions, NewPlaylist row, saved row indicators, and Done button on both translucent and solid modes.
    NSArray<UIColor *> *brightGreens = @[
        [UIColor colorWithRed:0x37 / 255.0 green:0xF2 / 255.0 blue:0.0 alpha:1],
        [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1],
    ];
    for (UIColor *rawGreen in brightGreens) {
        SGHarnessPalette *lightBright = [SGHarnessPalette new];
        lightBright.primary = lightTheme.primary;
        lightBright.secondary = lightTheme.secondary;
        lightBright.tertiary = lightTheme.tertiary;
        lightBright.accent = rawGreen;
        lightBright.hairline = lightTheme.hairline;
        lightBright.glass = lightTheme.glass;
        lightBright.card = lightTheme.card;
        lightBright.style = UIUserInterfaceStyleLight;
        sg_pagePalette = lightBright;
        sg_palette = lightBright;
        [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:lightBright];
        checkSheetSurface(sheet, [pass stringByAppendingString:@" light-bright-green"]);
        checkAccentContrast(sheet.action.textColor, lightBright.glass, 4.5, [pass stringByAppendingString:@" light-green NewPlaylist"]);
        checkAccentContrast(sheet.manageLabel.textColor, lightBright.glass, 4.5, [pass stringByAppendingString:@" light-green Manage"]);
        SGHarnessCell *savedAddRow = (SGHarnessCell *)[sheet.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
        CHECK(savedAddRow && [savedAddRow.indicatorType isEqualToString:@"add"], @"%@: missing saved AddToButton row 1.0 under light-bright-green", pass);
        UIImageView *addGlyph = glyphsIn(savedAddRow.addButton).firstObject;
        checkAccentContrast(addGlyph.tintColor, lightBright.glass, 4.5, [pass stringByAppendingString:@" light-green AddToButton"]);
        CHECK([addGlyph.tintColor isEqual:sheet.action.textColor],
              @"%@: SGRPlainCheck AddToButton accent %@ diverged from SavedInSheet accent %@", pass, addGlyph.tintColor, sheet.action.textColor);
        SGHarnessCell *savedCurRow = (SGHarnessCell *)[sheet.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]];
        CHECK(savedCurRow && [savedCurRow.indicatorType isEqualToString:@"curation"], @"%@: missing saved CurationButton row 0.2 under light-bright-green", pass);
        UIImageView *curGlyph = glyphsIn(savedCurRow.curationIcon).firstObject;
        checkAccentContrast(curGlyph.tintColor, lightBright.glass, 4.5, [pass stringByAppendingString:@" light-green CurationButton"]);
        SGHarnessCell *npRow = (SGHarnessCell *)[sheet.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:1]];
        CHECK(npRow && [npRow.kind isEqualToString:@"NewPlaylist"], @"%@: missing NewPlaylist row 1.1 under light-bright-green", pass);
        checkAccentContrast(npRow.title.textColor, lightBright.glass, 4.5, [pass stringByAppendingString:@" light-green NewPlaylistRow"]);
        // Also verify nil-accent light palette falling back to bright SGRAccent().
        sg_accent = rawGreen;
        lightBright.accent = nil;
        [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:lightBright];
        checkAccentContrast(sheet.action.textColor, lightBright.glass, 4.5, [pass stringByAppendingString:@" light-green-fallback NewPlaylist"]);
        sg_accent = nil;
        lightBright.accent = rawGreen;
        [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:lightBright];
        // Also verify under Reduce Transparency solid light surface.
        sg_reduceTransparency = YES;
        [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
        checkSheetSurface(sheet, [pass stringByAppendingString:@" light-bright-green-RT"]);
        checkAccentContrast(sheet.action.textColor, lightBright.glass, 4.5, [pass stringByAppendingString:@" light-green-RT NewPlaylist"]);
        sg_reduceTransparency = NO;
        [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    }

    SGRThemeForView = NULL;
    sg_palette = nil;
    sg_pagePalette = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
    checkSheetSurface(sheet, [pass stringByAppendingString:@" unthemed-stationary"]);
    checkRows(sheet.list, sheet.data, rtl, @"unthemed");
    // B1 (scrollable list): saved row scrolled offscreen must keep Done accented; toggling ON then reverting OFF
    // on an initially empty sheet must return Done to neutral.
    NSMutableArray<NSDictionary *> *savedTopRows = [NSMutableArray array];
    [savedTopRows addObject:@{@"kind": @"Playlist", @"eyebrow": @"Default", @"title": @"Liked Songs", @"indicator": @"add", @"saved": @YES}];
    for (NSInteger i = 1; i < 18; i++) {
        [savedTopRows addObject:@{@"kind": @"Playlist", @"title": [NSString stringWithFormat:@"Playlist %ld", (long)i],
                                  @"subtitle": @"12 songs", @"indicator": @"add", @"saved": @NO}];
    }
    SGHarnessSheet scrollSaved = makeSheetWithSections(window, @[savedTopRows]);
    layOut(scrollSaved);
    HARNESS_AWAIT(scrollSaved.list.visibleCells.count > 0);
    checkTopBarAndSearch(scrollSaved, rtl, YES, [pass stringByAppendingString:@" scroll-top-saved"]);
    scrollSaved.list.contentOffset = CGPointMake(0, 600);
    [scrollSaved.list layoutIfNeeded];
    CHECK([scrollSaved.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]] == nil,
          @"%@: saved row 0 did not scroll offscreen", pass);
    checkTopBarAndSearch(scrollSaved, rtl, YES, [pass stringByAppendingString:@" scroll-offscreen-saved"]);
    scrollSaved.data.sections = @[@[savedTopRows[1]]];
    [scrollSaved.list reloadData];
    layOut(scrollSaved);
    checkTopBarAndSearch(scrollSaved, rtl, YES, @"initial selection filtered out");
    scrollSaved.data.sections = @[@[savedTopRows[0]]];
    scrollSaved.doneView.doneButton.enabled = NO;
    [scrollSaved.list reloadData];
    layOut(scrollSaved);
    SGHarnessCell *initial = (id)[scrollSaved.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    CHECK(initial.addButton.selected, @"%@: initial selection lost on return", pass);
    UIButton *removeDone = (id)findById(scrollSaved.container, @"SGR.SavedIn.DoneButton");
    CHECK(removeDone && !removeDone.enabled, @"%@: initial Done should be disabled", pass);
    initial.addButton.selected = NO;
    scrollSaved.doneView.doneButton.enabled = YES;
    [initial.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(removeDone.enabled, @"%@: removal did not enable Done without layout", pass);
    checkTopBarAndSearch(scrollSaved, rtl, YES, @"pending removal after filtering");

    NSMutableArray<NSDictionary *> *emptyRows = [NSMutableArray array];
    for (NSInteger i = 0; i < 18; i++) {
        [emptyRows addObject:@{@"kind": @"Playlist", @"title": [NSString stringWithFormat:@"Empty %ld", (long)i],
                               @"subtitle": @"8 songs", @"indicator": @"add", @"saved": @NO}];
    }
    SGHarnessSheet unselected = makeSheetWithSections(window, @[emptyRows]);
    layOut(unselected);
    HARNESS_AWAIT(unselected.list.visibleCells.count > 0);
    checkTopBarAndSearch(unselected, rtl, NO, [pass stringByAppendingString:@" unselected"]);

    // Toggle row 0 ON -> Done becomes accented; scroll row 0 offscreen -> stays accented; scroll back & revert OFF -> neutral.
    SGHarnessCell *firstCell = (SGHarnessCell *)[unselected.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    CHECK(firstCell != nil, @"%@: missing row 0 in unselected sheet", pass);
    [firstCell.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    firstCell.addButton.selected = YES;
    SGRSavedInStyleCell(firstCell);
    __block BOOL tapDrained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ tapDrained = YES; });
    HARNESS_AWAIT(tapDrained);
    firstCell.addButton.selected = NO;
    [firstCell.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkTopBarAndSearch(unselected, rtl, NO, [pass stringByAppendingString:@" delayed toggle reverted after cell layout"]);

    firstCell.addButton.selected = YES;
    [firstCell.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkTopBarAndSearch(unselected, rtl, YES, [pass stringByAppendingString:@" toggled-on"]);

    unselected.list.contentOffset = CGPointMake(0, 600);
    [unselected.list layoutIfNeeded];
    CHECK([unselected.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]] == nil,
          @"%@: toggled row 0 did not scroll offscreen", pass);
    checkTopBarAndSearch(unselected, rtl, YES, [pass stringByAppendingString:@" toggled-on-offscreen"]);

    unselected.list.contentOffset = CGPointZero;
    [unselected.list layoutIfNeeded];
    SGHarnessCell *revertedCell = (SGHarnessCell *)[unselected.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    CHECK(revertedCell != nil, @"%@: row 0 did not scroll back onscreen", pass);
    revertedCell.addButton.selected = NO;
    [revertedCell.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkTopBarAndSearch(unselected, rtl, NO, [pass stringByAppendingString:@" toggled-reverted"]);

    _TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView *table = (id)unselected.list;
    NSArray *visible = table.visibleCells;
    table.visibleReads = 0;
    NSUInteger glassBefore = sg_glassInsides;
    for (UITableViewCell *cell in visible) SGRSavedInStyleCell(cell);
    CHECK(!table.visibleReads && sg_glassInsides == glassBefore,
          @"%@: unchanged cells scanned visible rows or repainted the top bar", pass);
    SGRSavedInStyleSheet(unselected.sheet);
    CHECK(sg_glassInsides == glassBefore + 2, @"%@: sheet did not style one pair of top bar controls", pass);

    // Re-select then disable done-button -> top-right Done disables & turns neutral.
    revertedCell.addButton.selected = YES;
    [revertedCell.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkTopBarAndSearch(unselected, rtl, YES, [pass stringByAppendingString:@" selected"]);

    unselected.doneView.doneButton.enabled = NO;
    layOut(unselected);
    UIButton *disabledDone = (UIButton *)findById(unselected.container, @"SGR.SavedIn.DoneButton");
    CHECK(!disabledDone.enabled, @"%@: disabling done-button did not disable top-right Done", pass);
    checkTopBarAndSearch(unselected, rtl, NO, [pass stringByAppendingString:@" done-disabled"]);

    checkNamesakes(window, rtl, YES);
    checkNamesakes(window, rtl, NO);
}

static void checkNamesakes(UIWindow *window, BOOL rtl, BOOL withIdentifiers) {
    NSString *pass = withIdentifiers ? @"diffable namesakes" : @"namesakes without identifiers";
    NSMutableDictionary *first = [@{@"kind": @"Playlist", @"title": @"Mix", @"indicator": @"add"} mutableCopy];
    NSMutableDictionary *second = [first mutableCopy];
    if (withIdentifiers) {
        first[@"uri"] = @"spotify:playlist:first";
        second[@"uri"] = @"spotify:playlist:second";
    }
    second[@"subtitle"] = @"5 songs";
    SGHarnessSheet filtered = makeSheetWithSections(window, @[@[first, second]]);
    layOut(filtered);
    HARNESS_AWAIT(filtered.list.visibleCells.count == 2);
    filtered.data.sections = @[@[second]];
    [filtered.list reloadData];
    layOut(filtered);
    NSIndexPath *top = [NSIndexPath indexPathForRow:0 inSection:0];
    SGHarnessCell *match = (id)[filtered.list cellForRowAtIndexPath:top];
    match.addButton.selected = YES;
    [match.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    second[@"saved"] = @YES;
    filtered.data.sections = @[@[first]];
    [filtered.list reloadData];
    layOut(filtered);
    checkTopBarAndSearch(filtered, rtl, YES, @"same title, selected playlist filtered out");
    SGHarnessCell *other = (id)[filtered.list cellForRowAtIndexPath:top];
    CHECK(other && !other.addButton.selected, @"%@: namesake must be unselected", pass);
    other.addButton.selected = YES;
    [other.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    other.addButton.selected = NO;
    [other.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkTopBarAndSearch(filtered, rtl, YES, @"reverting namesake preserved hidden selection");
    second[@"subtitle"] = @"6 songs";
    filtered.data.sections = @[@[first, second]];
    [filtered.list reloadData];
    layOut(filtered);
    match = (id)[filtered.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    CHECK(match.addButton.selected, @"%@: selected playlist missing after clearing search", pass);
    match.addButton.selected = NO;
    [match.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkTopBarAndSearch(filtered, rtl, NO, @"reverted after moving and changing subtitle");
    if (withIdentifiers) return;

    SGHarnessSheet mixed = makeSheetWithSections(window, @[@[first]]);
    layOut(mixed);
    HARNESS_AWAIT(mixed.list.visibleCells.count == 1);
    SGHarnessCell *added = (id)[mixed.list cellForRowAtIndexPath:top];
    CHECK(added && !added.addButton.selected, @"first Mix should start unchecked");
    added.addButton.selected = YES;
    [added.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    first[@"saved"] = @YES;
    NSDictionary *previouslySaved = [first copy];
    mixed.data.sections = @[@[first, previouslySaved]];
    [mixed.list reloadData];
    layOut(mixed);
    HARNESS_AWAIT(mixed.list.visibleCells.count == 2);
    SGHarnessCell *removed = (id)[mixed.list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    CHECK(removed.addButton.selected, @"newly revealed Mix should start checked");
    removed.addButton.selected = NO;
    [removed.addButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    checkTopBarAndSearch(mixed, rtl, YES, @"adding one Mix and removing another are not a reversal");
}
static void checkNonOverlappingAndTappable(UIView *container, UIView *newBtn, UIView *manageBtn,
                                           UITableView *list, NSUInteger *tapCounter, NSString *what) {
    UIButton *topClose = (UIButton *)findById(container, @"SGR.SavedIn.CloseButton");
    UIButton *topDone = (UIButton *)findById(container, @"SGR.SavedIn.DoneButton");
    UILabel *topTitle = (UILabel *)findById(container, @"SGR.SavedIn.TopTitle");
    CHECK(topClose && topDone && topTitle && newBtn, @"%@: missing required controls", what);
    CHECK(!newBtn.hidden && newBtn.alpha >= 0.99 && newBtn.userInteractionEnabled,
          @"%@: New playlist button not visible/interactive (hidden=%d alpha=%.2f uie=%d)",
          what, newBtn.hidden, newBtn.alpha, newBtn.userInteractionEnabled);

    CGRect closeR = [topClose convertRect:topClose.bounds toView:container];
    CGRect doneR = [topDone convertRect:topDone.bounds toView:container];
    CGRect titleR = [topTitle convertRect:topTitle.bounds toView:container];
    CGRect newR = [newBtn convertRect:newBtn.bounds toView:container];
    CGRect listR = [list convertRect:list.bounds toView:container];

    CHECK(!CGRectIsEmpty(newR) && CGRectGetWidth(newR) >= 44 && CGRectGetHeight(newR) >= 32,
          @"%@: New playlist frame too small (%@)", what, NSStringFromCGRect(newR));
    CHECK(CGRectGetMinX(newR) >= SGRSideMargin - 0.5 && CGRectGetMaxX(newR) <= CGRectGetWidth(container.bounds) - SGRSideMargin + 0.5,
          @"%@: New playlist frame %@ escapes horizontal margins", what, NSStringFromCGRect(newR));
    CHECK(!CGRectIntersectsRect(closeR, titleR) && !CGRectIntersectsRect(doneR, titleR) && !CGRectIntersectsRect(closeR, doneR),
          @"%@: top bar controls intersect (close=%@ title=%@ done=%@)",
          what, NSStringFromCGRect(closeR), NSStringFromCGRect(titleR), NSStringFromCGRect(doneR));
    CHECK(!CGRectIntersectsRect(newR, closeR) && !CGRectIntersectsRect(newR, doneR) && !CGRectIntersectsRect(newR, titleR),
          @"%@: New playlist %@ overlaps top bar (close=%@ title=%@ done=%@)",
          what, NSStringFromCGRect(newR), NSStringFromCGRect(closeR), NSStringFromCGRect(titleR), NSStringFromCGRect(doneR));
    CHECK(!CGRectIntersectsRect(newR, listR),
          @"%@: New playlist %@ overlaps list %@", what, NSStringFromCGRect(newR), NSStringFromCGRect(listR));
    if (manageBtn && !manageBtn.hidden && manageBtn.alpha >= 0.5) {
        CGRect manageR = [manageBtn convertRect:manageBtn.bounds toView:container];
        CHECK(!CGRectIntersectsRect(newR, manageR) && !CGRectIntersectsRect(manageR, doneR) &&
              !CGRectIntersectsRect(manageR, closeR) && !CGRectIntersectsRect(manageR, titleR) &&
              !CGRectIntersectsRect(manageR, listR),
              @"%@: Manage %@ overlaps New playlist %@ or top bar/list",
              what, NSStringFromCGRect(manageR), NSStringFromCGRect(newR));
    }

    // Verify real hit-testing reaches New playlist, Close, and Done without being occluded by ATPMainView or Done.
    CGPoint newCenter = CGPointMake(CGRectGetMidX(newR), CGRectGetMidY(newR));
    UIView *hitNew = [container hitTest:newCenter withEvent:nil];
    CHECK(hitNew == newBtn || [hitNew isDescendantOfView:newBtn],
          @"%@: hitTest at %@ hit %@ instead of New playlist %@", what, NSStringFromCGPoint(newCenter), hitNew, newBtn);
    UIView *hitClose = [container hitTest:CGPointMake(CGRectGetMidX(closeR), CGRectGetMidY(closeR)) withEvent:nil];
    CHECK(hitClose == topClose || [hitClose isDescendantOfView:topClose], @"%@: Close button occluded by %@", what, hitClose);
    UIView *hitDone = [container hitTest:CGPointMake(CGRectGetMidX(doneR), CGRectGetMidY(doneR)) withEvent:nil];
    CHECK(hitDone == topDone || [hitDone isDescendantOfView:topDone], @"%@: Done button occluded by %@", what, hitDone);

    if (tapCounter && [newBtn isKindOfClass:UIControl.class]) {
        NSUInteger before = *tapCounter;
        [(UIControl *)newBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
        CHECK(*tapCounter == before + 1, @"%@: tapping New playlist did not invoke action", what);
    }
}

static void checkNewPlaylistNonOverlap(UIWindow *window, BOOL rtl) {
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    window.traitOverrides.layoutDirection = rtl ? UITraitEnvironmentLayoutDirectionRightToLeft : UITraitEnvironmentLayoutDirectionLeftToRight;
    NSString *dir = rtl ? @"rtl" : @"ltr";
    NSArray<NSDictionary *> *labelCases = @[
        @{@"name": @"korean", @"title": @"저장된 플레이리스트", @"new": @"새 플레이리스트", @"manage": @"기본값 관리"},
        @{@"name": @"long", @"title": @"저장된 플레이리스트 목록이 아주 길 때", @"new": @"새 플레이리스트 만들기 아주 긴 현지화 텍스트", @"manage": @"기본 저장 위치 관리"},
        @{@"name": @"english", @"title": @"Saved in", @"new": @"New playlist", @"manage": @"Manage"},
    ];
    NSArray<NSArray<NSDictionary *> *> *noRowNewSections = @[
        @[@{@"kind": @"Playlist", @"eyebrow": @"기본", @"title": @"좋아요 표시한 곡", @"indicator": @"add", @"saved": @YES},
          @{@"kind": @"Playlist", @"title": @"내 플레이리스트", @"subtitle": @"24곡", @"indicator": @"add", @"saved": @NO}],
    ];

    for (NSDictionary *tc in labelCases) {
        // Variant 1: Header-embedded SavedInHeaderAddToPlaylist.NewPlaylistButton overlapping top bar (exact #425 geometry).
        SGHarnessSheet sheet = makeSheetWithSections(window, noRowNewSections);
        _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView *main = (id)sheet.sheet;
        main.headerTop = 0; // Puts header directly at y=24 in container, colliding with y=14..58 top bar before fix.
        [sheet.titleWrap setSpotifyText:tc[@"title"] size:17 weight:UIFontWeightBold color:UIColor.whiteColor];
        UIControl *headerNew = (UIControl *)findById(main.header, @"SavedInHeaderAddToPlaylist.NewPlaylistButton");
        UIControl *manage = (UIControl *)findById(main.header, @"SavedInHeaderAddToPlaylist.ManageDefaultsButton");
        __block NSUInteger headerNewTaps = 0;
        [headerNew addAction:[UIAction actionWithHandler:^(UIAction *action) { headerNewTaps++; }] forControlEvents:UIControlEventTouchUpInside];
        sheet.action.text = tc[@"new"];
        sheet.manageLabel.text = tc[@"manage"];
        // First test without ManageDefaultsButton (matches #425 screenshot), then with ManageDefaultsButton.
        manage.hidden = YES;
        layOut(sheet);
        HARNESS_AWAIT(sheet.list.visibleCells.count == 2);
        NSString *tag1 = [NSString stringWithFormat:@"overlap/%@/header-only/%@", dir, tc[@"name"]];
        checkNonOverlappingAndTappable(sheet.container, headerNew, nil, sheet.list, &headerNewTaps, tag1);
        CGRect firstFrame = [headerNew convertRect:headerNew.bounds toView:sheet.container];
        // Repeated layout passes including simulated Spotify resetting header.y=0 / list.y=32.
        layOut(sheet);
        [main setNeedsLayout];
        [main layoutIfNeeded];
        CGRect afterReset = [headerNew convertRect:headerNew.bounds toView:sheet.container];
        CHECK(CGRectEqualToRect(firstFrame, afterReset),
              @"%@: repeated pass drifted headerNew %@ -> %@", tag1, NSStringFromCGRect(firstFrame), NSStringFromCGRect(afterReset));
        checkNonOverlappingAndTappable(sheet.container, headerNew, nil, sheet.list, &headerNewTaps, [tag1 stringByAppendingString:@"-repeat"]);

        manage.hidden = NO;
        layOut(sheet);
        NSString *tag2 = [NSString stringWithFormat:@"overlap/%@/header+manage/%@", dir, tc[@"name"]];
        checkNonOverlappingAndTappable(sheet.container, headerNew, manage, sheet.list, &headerNewTaps, tag2);

        // Variant 2: Top-bar AddToPlaylist.TopBar.NewPlaylistButton (headerNew hidden, no NewPlaylist row).
        SGHarnessSheet topSheet = makeSheetWithSections(window, noRowNewSections);
        _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView *topMain = (id)topSheet.sheet;
        _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView *topContainer = (id)topSheet.container;
        topMain.headerTop = 0;
        [topSheet.titleWrap setSpotifyText:tc[@"title"] size:17 weight:UIFontWeightBold color:UIColor.whiteColor];
        findById(topMain.header, @"SavedInHeaderAddToPlaylist.NewPlaylistButton").hidden = YES;
        UIControl *topManage = (UIControl *)findById(topMain.header, @"SavedInHeaderAddToPlaylist.ManageDefaultsButton");
        topManage.hidden = YES;
        topSheet.topNewPlaylistLabel.text = tc[@"new"];
        __block NSUInteger topNewTaps = 0;
        [topContainer.topNewPlaylistButton addAction:[UIAction actionWithHandler:^(UIAction *action) { topNewTaps++; }]
                                    forControlEvents:UIControlEventTouchUpInside];
        layOut(topSheet);
        HARNESS_AWAIT(topSheet.list.visibleCells.count == 2);
        NSString *tag3 = [NSString stringWithFormat:@"overlap/%@/topbar-only/%@", dir, tc[@"name"]];
        checkNonOverlappingAndTappable(topContainer, topContainer.topNewPlaylistButton, nil, topSheet.list, &topNewTaps, tag3);
        CGRect topFirst = [topContainer.topNewPlaylistButton convertRect:topContainer.topNewPlaylistButton.bounds toView:topContainer];
        layOut(topSheet);
        layOut(topSheet);
        CGRect topRepeat = [topContainer.topNewPlaylistButton convertRect:topContainer.topNewPlaylistButton.bounds toView:topContainer];
        CHECK(CGRectEqualToRect(topFirst, topRepeat),
              @"%@: repeated pass drifted topNewPlaylistButton %@ -> %@", tag3, NSStringFromCGRect(topFirst), NSStringFromCGRect(topRepeat));
        checkNonOverlappingAndTappable(topContainer, topContainer.topNewPlaylistButton, nil, topSheet.list, &topNewTaps, [tag3 stringByAppendingString:@"-repeat"]);

        // With ManageDefaultsButton also visible alongside top-bar NewPlaylistButton.
        topSheet.manageLabel.text = tc[@"manage"];
        topManage.hidden = NO;
        layOut(topSheet);
        NSString *tag4 = [NSString stringWithFormat:@"overlap/%@/topbar+manage/%@", dir, tc[@"name"]];
        checkNonOverlappingAndTappable(topContainer, topContainer.topNewPlaylistButton, topManage, topSheet.list, &topNewTaps, tag4);
    }

    // Variant 3: topNewPlaylistButton trapped inside a short 56pt clipped top-bar wrapper -> proxy takes over cleanly.
    SGHarnessSheet wrapped = makeSheetWithSections(window, noRowNewSections);
    _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView *wMain = (id)wrapped.sheet;
    _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView *wContainer = (id)wrapped.container;
    wMain.headerTop = 0;
    [wrapped.titleWrap setSpotifyText:@"저장된 플레이리스트" size:17 weight:UIFontWeightBold color:UIColor.whiteColor];
    findById(wMain.header, @"SavedInHeaderAddToPlaylist.NewPlaylistButton").hidden = YES;
    findById(wMain.header, @"SavedInHeaderAddToPlaylist.ManageDefaultsButton").hidden = YES;
    UIView *shortBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kWidth, 56)];
    shortBar.clipsToBounds = YES;
    [wContainer.topNewPlaylistButton removeFromSuperview];
    [shortBar addSubview:wContainer.topNewPlaylistButton];
    [wContainer insertSubview:shortBar belowSubview:wMain];
    wrapped.topNewPlaylistLabel.text = @"새 플레이리스트";
    __block NSUInteger wrappedTaps = 0;
    [wContainer.topNewPlaylistButton addAction:[UIAction actionWithHandler:^(UIAction *action) { wrappedTaps++; }]
                              forControlEvents:UIControlEventTouchUpInside];
    layOut(wrapped);
    UIView *proxy = findById(wContainer, @"SGR.SavedIn.NewPlaylistButton");
    CHECK(proxy != nil && wContainer.topNewPlaylistButton.alpha == 0,
          @"overlap/%@/wrapped: expected owned proxy button when source is clipped to 56pt bar", dir);
    checkNonOverlappingAndTappable(wContainer, proxy, nil, wrapped.list, &wrappedTaps,
                                   [NSString stringWithFormat:@"overlap/%@/wrapped", dir]);

    // Variant 4 (B1): Sibling Search bar outside UITableView (below header, above list) stays unobstructed and hittable
    // when headerNew/manage or top-bar NewPlaylistButton shifts below the circular top bar, across repeated passes.
    SGHarnessSheet sibSheet = makeSheetWithSections(window, noRowNewSections);
    _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView *sibMain = (id)sibSheet.sheet;
    _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView *sibContainer = (id)sibSheet.container;
    sibMain.headerTop = 0;
    [sibSheet.titleWrap setSpotifyText:@"저장된 플레이리스트" size:17 weight:UIFontWeightBold color:UIColor.whiteColor];
    UIControl *sibHeaderNew = (UIControl *)findById(sibMain.header, @"SavedInHeaderAddToPlaylist.NewPlaylistButton");
    UIControl *sibManage = (UIControl *)findById(sibMain.header, @"SavedInHeaderAddToPlaylist.ManageDefaultsButton");
    sibSheet.action.text = @"새 플레이리스트";
    sibSheet.manageLabel.text = @"기본값 관리";
    __block NSUInteger sibNewTaps = 0;
    [sibHeaderNew addAction:[UIAction actionWithHandler:^(UIAction *action) { sibNewTaps++; }] forControlEvents:UIControlEventTouchUpInside];
    UIView *sibSearchWrap = [[UIView alloc] initWithFrame:CGRectMake(0, 32, kWidth, 44)];
    UITextField *sibSearchField = [[UITextField alloc] initWithFrame:CGRectMake(16, 4, kWidth - 32, 36)];
    sibSearchField.accessibilityIdentifier = @"Components.Header.UI.Toolbar.SearchField";
    sibSearchField.placeholder = @"플레이리스트에서 찾기";
    [sibSearchWrap addSubview:sibSearchField];
    sibMain.siblingSearchContainer = sibSearchWrap;
    [sibMain insertSubview:sibSearchWrap belowSubview:sibMain.list];
    layOut(sibSheet);
    HARNESS_AWAIT(sibSheet.list.visibleCells.count == 2);
    NSString *sibTag = [NSString stringWithFormat:@"overlap/%@/sibling-search", dir];
    checkNonOverlappingAndTappable(sibContainer, sibHeaderNew, sibManage, sibSheet.list, &sibNewTaps, sibTag);
    CGRect sibSearchR = [sibSearchWrap convertRect:sibSearchWrap.bounds toView:sibContainer];
    CGRect sibHeaderNewR = [sibHeaderNew convertRect:sibHeaderNew.bounds toView:sibContainer];
    CGRect sibManageR = [sibManage convertRect:sibManage.bounds toView:sibContainer];
    CGRect sibListR = [sibSheet.list convertRect:sibSheet.list.bounds toView:sibContainer];
    UIButton *sibClose = (UIButton *)findById(sibContainer, @"SGR.SavedIn.CloseButton");
    UIButton *sibDone = (UIButton *)findById(sibContainer, @"SGR.SavedIn.DoneButton");
    UILabel *sibTitle = (UILabel *)findById(sibContainer, @"SGR.SavedIn.TopTitle");
    CGRect sibCloseR = [sibClose convertRect:sibClose.bounds toView:sibContainer];
    CGRect sibDoneR = [sibDone convertRect:sibDone.bounds toView:sibContainer];
    CGRect sibTitleR = [sibTitle convertRect:sibTitle.bounds toView:sibContainer];
    CHECK(!CGRectIntersectsRect(sibSearchR, sibCloseR) && !CGRectIntersectsRect(sibSearchR, sibDoneR) &&
          !CGRectIntersectsRect(sibSearchR, sibTitleR) && !CGRectIntersectsRect(sibSearchR, sibHeaderNewR) &&
          !CGRectIntersectsRect(sibSearchR, sibManageR) && !CGRectIntersectsRect(sibSearchR, sibListR),
          @"%@: sibling search %@ overlaps header/top bar/list (new=%@ manage=%@ list=%@)",
          sibTag, NSStringFromCGRect(sibSearchR), NSStringFromCGRect(sibHeaderNewR), NSStringFromCGRect(sibManageR), NSStringFromCGRect(sibListR));
    CHECK(CGRectGetMinY(sibSearchR) >= CGRectGetMaxY(sibHeaderNewR) - 0.5 && CGRectGetMinY(sibListR) >= CGRectGetMaxY(sibSearchR) - 0.5,
          @"%@: sibling search %@ mis-stacked between header %@ and list %@",
          sibTag, NSStringFromCGRect(sibSearchR), NSStringFromCGRect(sibHeaderNewR), NSStringFromCGRect(sibListR));
    CGPoint sibSearchCenter = CGPointMake(CGRectGetMidX(sibSearchR), CGRectGetMidY(sibSearchR));
    UIView *hitSearch = [sibContainer hitTest:sibSearchCenter withEvent:nil];
    CHECK(hitSearch == sibSearchField || [hitSearch isDescendantOfView:sibSearchWrap],
          @"%@: sibling search occluded by %@", sibTag, hitSearch);
    // Repeated passes including simulated Spotify layout reset keep sibling search frame identical and unhindered.
    layOut(sibSheet);
    [sibMain setNeedsLayout];
    [sibMain layoutIfNeeded];
    CGRect sibSearchAfter = [sibSearchWrap convertRect:sibSearchWrap.bounds toView:sibContainer];
    CGRect sibListAfter = [sibSheet.list convertRect:sibSheet.list.bounds toView:sibContainer];
    CHECK(CGRectEqualToRect(sibSearchR, sibSearchAfter) && CGRectEqualToRect(sibListR, sibListAfter),
          @"%@: repeated pass drifted sibling search/list (%@ -> %@, %@ -> %@)",
          sibTag, NSStringFromCGRect(sibSearchR), NSStringFromCGRect(sibSearchAfter),
          NSStringFromCGRect(sibListR), NSStringFromCGRect(sibListAfter));
    // Also verify top-bar NewPlaylistButton + sibling search (headerNew & manage hidden).
    sibHeaderNew.hidden = YES;
    sibManage.hidden = YES;
    sibSheet.topNewPlaylistLabel.text = @"새 플레이리스트";
    __block NSUInteger sibTopTaps = 0;
    [sibContainer.topNewPlaylistButton addAction:[UIAction actionWithHandler:^(UIAction *action) { sibTopTaps++; }]
                                forControlEvents:UIControlEventTouchUpInside];
    layOut(sibSheet);
    NSString *sibTopTag = [NSString stringWithFormat:@"overlap/%@/sibling-search-topbar", dir];
    checkNonOverlappingAndTappable(sibContainer, sibContainer.topNewPlaylistButton, nil, sibSheet.list, &sibTopTaps, sibTopTag);
    CGRect sibTopNewR = [sibContainer.topNewPlaylistButton convertRect:sibContainer.topNewPlaylistButton.bounds toView:sibContainer];
    CGRect sibTopSearchR = [sibSearchWrap convertRect:sibSearchWrap.bounds toView:sibContainer];
    CGRect sibTopListR = [sibSheet.list convertRect:sibSheet.list.bounds toView:sibContainer];
    CHECK(!CGRectIntersectsRect(sibTopSearchR, sibTopNewR) && !CGRectIntersectsRect(sibTopSearchR, sibTopListR) &&
          CGRectGetMinY(sibTopSearchR) >= CGRectGetMaxY(sibTopNewR) - 0.5 &&
          CGRectGetMinY(sibTopListR) >= CGRectGetMaxY(sibTopSearchR) - 0.5,
          @"%@: topbar NewPlaylist %@ / sibling search %@ / list %@ overlap or mis-stack",
          sibTopTag, NSStringFromCGRect(sibTopNewR), NSStringFromCGRect(sibTopSearchR), NSStringFromCGRect(sibTopListR));
    UIView *hitTopSearch = [sibContainer hitTest:CGPointMake(CGRectGetMidX(sibTopSearchR), CGRectGetMidY(sibTopSearchR)) withEvent:nil];
    CHECK(hitTopSearch == sibSearchField || [hitTopSearch isDescendantOfView:sibSearchWrap],
          @"%@: sibling search occluded under top-bar variant by %@", sibTopTag, hitTopSearch);

    // Variant 5 (B2): Header embedded inside UITableView (tableHeaderView) stays invariant to contentOffset.y
    // across scrolling down, theme/RT refreshes, repeated layout passes, and scrolling back to top.
    NSMutableArray<NSDictionary *> *manyRows = [NSMutableArray array];
    for (NSInteger i = 0; i < 18; i++) {
        [manyRows addObject:@{@"kind": @"Playlist", @"title": [NSString stringWithFormat:@"플레이리스트 %ld", (long)i],
                              @"subtitle": @"12곡", @"indicator": @"add", @"saved": @(i == 0)}];
    }
    SGHarnessSheet scrollSheet = makeSheetWithSections(window, @[manyRows]);
    _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView *scrollMain = (id)scrollSheet.sheet;
    _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView *scrollContainer = (id)scrollSheet.container;
    scrollMain.headerTop = 0;
    scrollMain.headerInsideList = YES;
    [scrollSheet.titleWrap setSpotifyText:@"저장된 플레이리스트" size:17 weight:UIFontWeightBold color:UIColor.whiteColor];
    UIControl *inListNew = (UIControl *)findById(scrollMain.header, @"SavedInHeaderAddToPlaylist.NewPlaylistButton");
    UIControl *inListManage = (UIControl *)findById(scrollMain.header, @"SavedInHeaderAddToPlaylist.ManageDefaultsButton");
    scrollSheet.action.text = @"새 플레이리스트";
    scrollSheet.manageLabel.text = @"기본값 관리";
    __block NSUInteger inListTaps = 0;
    [inListNew addAction:[UIAction actionWithHandler:^(UIAction *action) { inListTaps++; }] forControlEvents:UIControlEventTouchUpInside];
    [scrollMain.header removeFromSuperview];
    scrollMain.header.frame = CGRectMake(0, 0, kWidth, 32);
    scrollSheet.list.tableHeaderView = scrollMain.header;
    layOut(scrollSheet);
    HARNESS_AWAIT(scrollSheet.list.visibleCells.count > 0);
    NSString *b2Tag = [NSString stringWithFormat:@"overlap/%@/in-list-header", dir];
    // At contentOffset.y == 0, header actions clear the circular top bar and are hittable & tappable.
    UIButton *b2Close = (UIButton *)findById(scrollContainer, @"SGR.SavedIn.CloseButton");
    UIButton *b2Done = (UIButton *)findById(scrollContainer, @"SGR.SavedIn.DoneButton");
    UILabel *b2Title = (UILabel *)findById(scrollContainer, @"SGR.SavedIn.TopTitle");
    CGRect b2CloseR = [b2Close convertRect:b2Close.bounds toView:scrollContainer];
    CGRect b2DoneR = [b2Done convertRect:b2Done.bounds toView:scrollContainer];
    CGRect b2TitleR = [b2Title convertRect:b2Title.bounds toView:scrollContainer];
    CGRect b2NewRestR = [inListNew convertRect:inListNew.bounds toView:scrollContainer];
    CGRect b2ManageRestR = [inListManage convertRect:inListManage.bounds toView:scrollContainer];
    CHECK(!CGRectIntersectsRect(b2NewRestR, b2CloseR) && !CGRectIntersectsRect(b2NewRestR, b2DoneR) &&
          !CGRectIntersectsRect(b2NewRestR, b2TitleR) && !CGRectIntersectsRect(b2NewRestR, b2ManageRestR) &&
          !CGRectIntersectsRect(b2ManageRestR, b2DoneR) && !CGRectIntersectsRect(b2ManageRestR, b2CloseR),
          @"%@: at-rest in-list header actions overlap top bar (new=%@ manage=%@ done=%@)",
          b2Tag, NSStringFromCGRect(b2NewRestR), NSStringFromCGRect(b2ManageRestR), NSStringFromCGRect(b2DoneR));
    UIView *hitInListNew = [scrollContainer hitTest:CGPointMake(CGRectGetMidX(b2NewRestR), CGRectGetMidY(b2NewRestR)) withEvent:nil];
    CHECK(hitInListNew == inListNew || [hitInListNew isDescendantOfView:inListNew],
          @"%@: at-rest in-list NewPlaylist occluded by %@", b2Tag, hitInListNew);
    [inListNew sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(inListTaps == 1, @"%@: at-rest in-list NewPlaylist tap failed", b2Tag);

    CGRect restListFrame = scrollSheet.list.frame;
    CGRect restNewInHeader = inListNew.frame;
    CGRect restManageInHeader = inListManage.frame;
    // Scroll down 200pt, fire theme + Reduce Transparency notifications, repeat layouts & simulated Spotify reset.
    scrollSheet.list.contentOffset = CGPointMake(0, 200);
    [scrollSheet.list layoutIfNeeded];
    [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
    sg_reduceTransparency = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    sg_reduceTransparency = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    layOut(scrollSheet);
    [scrollMain setNeedsLayout];
    [scrollMain layoutIfNeeded];
    CHECK(CGRectEqualToRect(scrollSheet.list.frame, restListFrame),
          @"%@: scrolled list.frame displaced (%@ -> %@)",
          b2Tag, NSStringFromCGRect(restListFrame), NSStringFromCGRect(scrollSheet.list.frame));
    CHECK(CGRectEqualToRect(inListNew.frame, restNewInHeader) && CGRectEqualToRect(inListManage.frame, restManageInHeader),
          @"%@: scrolled in-list actions pulled out of header (new %@ -> %@, manage %@ -> %@)",
          b2Tag, NSStringFromCGRect(restNewInHeader), NSStringFromCGRect(inListNew.frame),
          NSStringFromCGRect(restManageInHeader), NSStringFromCGRect(inListManage.frame));
    CGRect scrolledNewInContainer = [inListNew convertRect:inListNew.bounds toView:scrollContainer];
    CGRect listInContainer = [scrollSheet.list.superview convertRect:scrollSheet.list.frame toView:scrollContainer];
    CHECK(CGRectGetMaxY(scrolledNewInContainer) < CGRectGetMinY(listInContainer),
          @"%@: scrolled in-list NewPlaylist %@ pinned over list viewport %@",
          b2Tag, NSStringFromCGRect(scrolledNewInContainer), NSStringFromCGRect(listInContainer));
    // Scroll back to top: no empty gap, list viewport unchanged, actions restored and hittable below top bar.
    scrollSheet.list.contentOffset = CGPointZero;
    [scrollSheet.list layoutIfNeeded];
    layOut(scrollSheet);
    CHECK(CGRectEqualToRect(scrollSheet.list.frame, restListFrame),
          @"%@: list.frame drifted after scrolling back to top (%@ -> %@)",
          b2Tag, NSStringFromCGRect(restListFrame), NSStringFromCGRect(scrollSheet.list.frame));
    CGRect returnedNewR = [inListNew convertRect:inListNew.bounds toView:scrollContainer];
    CHECK(CGRectEqualToRect(returnedNewR, b2NewRestR),
          @"%@: in-list NewPlaylist drifted after scroll-back (%@ -> %@)",
          b2Tag, NSStringFromCGRect(b2NewRestR), NSStringFromCGRect(returnedNewR));
    UIView *hitReturned = [scrollContainer hitTest:CGPointMake(CGRectGetMidX(returnedNewR), CGRectGetMidY(returnedNewR)) withEvent:nil];
    CHECK(hitReturned == inListNew || [hitReturned isDescendantOfView:inListNew],
          @"%@: in-list NewPlaylist occluded after scroll-back by %@", b2Tag, hitReturned);
}

static void checkFirstRowUnclippedBelowTopBar(UIView *container, UITableView *list, UIView *actionBtn, NSString *what) {
    UIButton *topClose = (UIButton *)findById(container, @"SGR.SavedIn.CloseButton");
    UIButton *topDone = (UIButton *)findById(container, @"SGR.SavedIn.DoneButton");
    UILabel *topTitle = (UILabel *)findById(container, @"SGR.SavedIn.TopTitle");
    CHECK(topClose && topDone && topTitle, @"%@: missing top bar controls", what);
    SGHarnessCell *firstCell = (SGHarnessCell *)[list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    CHECK(firstCell != nil, @"%@: missing first row cell", what);

    CGRect closeR = [topClose convertRect:topClose.bounds toView:container];
    CGRect doneR = [topDone convertRect:topDone.bounds toView:container];
    CGRect titleR = [topTitle convertRect:topTitle.bounds toView:container];
    CGRect listR = [list.superview convertRect:list.frame toView:container];
    CGRect rowR = [firstCell convertRect:firstCell.bounds toView:container];
    CGRect eyebrowR = [firstCell.eyebrow convertRect:firstCell.eyebrow.bounds toView:container];
    CGRect artR = [firstCell.photoWrapper convertRect:firstCell.photoWrapper.bounds toView:container];

    CHECK(!CGRectIntersectsRect(rowR, closeR) && !CGRectIntersectsRect(rowR, doneR) && !CGRectIntersectsRect(rowR, titleR),
          @"%@: first row %@ sits behind top bar (close=%@ title=%@ done=%@)",
          what, NSStringFromCGRect(rowR), NSStringFromCGRect(closeR), NSStringFromCGRect(titleR), NSStringFromCGRect(doneR));
    CHECK(CGRectGetMinY(rowR) >= CGRectGetMaxY(closeR) - 0.5 && CGRectGetMinY(rowR) >= CGRectGetMaxY(doneR) - 0.5,
          @"%@: first row minY=%.1f not below top bar maxY=%.1f", what, CGRectGetMinY(rowR), CGRectGetMaxY(doneR));
    if (actionBtn && !actionBtn.hidden && actionBtn.alpha >= 0.5) {
        CGRect actionR = [actionBtn convertRect:actionBtn.bounds toView:container];
        CHECK(!CGRectIntersectsRect(rowR, actionR) && CGRectGetMinY(rowR) >= CGRectGetMaxY(actionR) - 0.5,
              @"%@: first row %@ overlaps action strip %@", what, NSStringFromCGRect(rowR), NSStringFromCGRect(actionR));
    }
    // Verify eyebrow ("기본") and artwork are unclipped inside list's visible viewport.
    CHECK(CGRectGetMinY(eyebrowR) >= CGRectGetMinY(listR) - 0.5 && CGRectGetMinY(artR) >= CGRectGetMinY(listR) - 0.5,
          @"%@: first row clipped at top of list (listMinY=%.1f eyebrowMinY=%.1f artMinY=%.1f)",
          what, CGRectGetMinY(listR), CGRectGetMinY(eyebrowR), CGRectGetMinY(artR));
    // Verify row content is unobstructed for hit-testing (not covered by [X] or title).
    CGPoint rowCenter = CGPointMake(CGRectGetMidX(rowR), CGRectGetMidY(rowR));
    UIView *hitRow = [container hitTest:rowCenter withEvent:nil];
    CHECK(hitRow == firstCell || [hitRow isDescendantOfView:firstCell],
          @"%@: first row occluded at %@ by %@", what, NSStringFromCGPoint(rowCenter), hitRow);
}

static void checkIPadSecondOpenShift(UIWindow *window, BOOL rtl) {
    CGRect savedWindowFrame = window.frame;
    CGFloat iPadSheetWidth = 540, iPadSheetHeight = 300;
    window.frame = CGRectMake(0, 0, iPadSheetWidth, 844);
    window.rootViewController.view.frame = window.bounds;
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    window.traitOverrides.layoutDirection = rtl ? UITraitEnvironmentLayoutDirectionRightToLeft : UITraitEnvironmentLayoutDirectionLeftToRight;
    NSString *dir = rtl ? @"rtl" : @"ltr";

    NSMutableArray<NSDictionary *> *compactRows = [NSMutableArray arrayWithObjects:
        @{@"kind": @"Playlist", @"eyebrow": @"기본", @"title": @"좋아요 표시한 곡", @"indicator": @"add", @"saved": @YES},
        @{@"kind": @"Playlist", @"title": @"느린", @"subtitle": @"곡 24개", @"indicator": @"add", @"saved": @NO},
        @{@"kind": @"Playlist", @"title": @"빠른", @"subtitle": @"곡 30개", @"indicator": @"add", @"saved": @NO},
        @{@"kind": @"Playlist", @"title": @"팝", @"subtitle": @"곡 9개", @"indicator": @"add", @"saved": @NO},
        nil];
    for (NSInteger i = 4; i < 10; i++) {
        [compactRows addObject:@{@"kind": @"Playlist", @"title": [NSString stringWithFormat:@"플레이리스트 %ld", (long)i],
                                 @"subtitle": @"곡 12개", @"indicator": @"add", @"saved": @NO}];
    }
    NSArray<NSArray<NSDictionary *> *> *compactSections = @[compactRows];

    // 1st open on 540pt iPad compact sheet (no search bar, Manage hidden).
    SGHarnessSheet sheet = makeSheetWithSections(window, compactSections);
    sheet.data.hideSearchHeader = YES;
    sheet.dropShadowView.frame = CGRectMake(0, 47, iPadSheetWidth, iPadSheetHeight);
    sheet.dropShadowClippingView.frame = sheet.dropShadowView.bounds;
    sheet.sheetView.frame = sheet.dropShadowClippingView.bounds;
    sheet.washWrapper.frame = sheet.sheetView.bounds;
    sheet.container.frame = sheet.washWrapper.bounds;
    _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView *container = (id)sheet.container;
    _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView *main = (id)sheet.sheet;
    container.mainTop = 20;
    main.headerTop = 0;
    [sheet.titleWrap setSpotifyText:@"저장된 플레이리스트" size:17 weight:UIFontWeightBold color:UIColor.whiteColor];
    UIControl *headerNew = (UIControl *)findById(main.header, @"SavedInHeaderAddToPlaylist.NewPlaylistButton");
    findById(main.header, @"SavedInHeaderAddToPlaylist.ManageDefaultsButton").hidden = YES;
    sheet.action.text = @"새 플레이리스트";
    [sheet.list reloadData];
    layOut(sheet);
    HARNESS_AWAIT(sheet.list.visibleCells.count > 0);
    NSString *firstTag = [NSString stringWithFormat:@"ipad540/%@/1st-open", dir];
    CHECK(sheet.list.contentSize.height > CGRectGetHeight(sheet.list.bounds) + 100,
          @"%@: list not genuinely scrollable (contentH=%.1f boundsH=%.1f)",
          firstTag, sheet.list.contentSize.height, CGRectGetHeight(sheet.list.bounds));
    checkNonOverlappingAndTappable(container, headerNew, nil, sheet.list, NULL, firstTag);
    checkFirstRowUnclippedBelowTopBar(container, sheet.list, headerNew, firstTag);

    // Dismiss -> 2nd open reusing controller/container/main/list inside a fresh sheet-view, with list starting at y=0,
    // collapsed 0-height header, and stale +14pt contentOffset.y applied AFTER didMoveToWindow (B3).
    [sheet.sheetView removeFromSuperview];
    UIView *secondSheetView = [[UIView alloc] initWithFrame:sheet.dropShadowClippingView.bounds];
    secondSheetView.accessibilityIdentifier = @"sheet-view";
    secondSheetView.clipsToBounds = YES;
    [sheet.washWrapper removeFromSuperview];
    [secondSheetView addSubview:sheet.washWrapper];
    [sheet.dropShadowClippingView addSubview:secondSheetView];
    main.listStartsAtZero = YES;
    main.headerHeight = 0;
    sheet.list.contentOffset = CGPointMake(0, 14);
    NSString *secondTag = [NSString stringWithFormat:@"ipad540/%@/2nd-open-reused", dir];
    CHECK(sheet.list.contentSize.height > CGRectGetHeight(sheet.list.bounds) + 100 &&
          fabs(sheet.list.contentOffset.y - 14.0) < 0.5,
          @"%@: test setup failed to hold +14pt offset before SavedInSheet pass (offset=%.1f contentH=%.1f boundsH=%.1f)",
          secondTag, sheet.list.contentOffset.y, sheet.list.contentSize.height, CGRectGetHeight(sheet.list.bounds));
    layOut(sheet);
    [sheet.list setNeedsLayout];
    [sheet.list layoutIfNeeded];
    CHECK(fabs(sheet.list.contentOffset.y) <= 0.5,
          @"%@: stale post-didMoveToWindow contentOffset.y=%.1f not cleared", secondTag, sheet.list.contentOffset.y);
    checkNonOverlappingAndTappable(container, headerNew, nil, sheet.list, NULL, secondTag);
    checkFirstRowUnclippedBelowTopBar(container, sheet.list, headerNew, secondTag);

    // Deliberate small user scroll (+14pt) after correction must survive theme/RT refreshes and repeated layouts.
    sheet.list.contentOffset = CGPointMake(0, 14);
    [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
    sg_reduceTransparency = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    sg_reduceTransparency = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    layOut(sheet);
    [sheet.list setNeedsLayout];
    [sheet.list layoutIfNeeded];
    CHECK(fabs(sheet.list.contentOffset.y - 14.0) < 0.5,
          @"%@: deliberate +14pt user scroll snapped back to %.1f after refresh", secondTag, sheet.list.contentOffset.y);

    // 2nd open variant: fresh sheet with header absent, no visible action strip, mainTop=0, listStartsAtZero=YES,
    // and ATPMainView laying out before ATPContainerView.
    SGHarnessSheet headless = makeSheetWithSections(window, compactSections);
    headless.data.hideSearchHeader = YES;
    headless.dropShadowView.frame = CGRectMake(0, 47, iPadSheetWidth, iPadSheetHeight);
    headless.dropShadowClippingView.frame = headless.dropShadowView.bounds;
    headless.sheetView.frame = headless.dropShadowClippingView.bounds;
    headless.washWrapper.frame = headless.sheetView.bounds;
    headless.container.frame = headless.washWrapper.bounds;
    _TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView *hContainer = (id)headless.container;
    _TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView *hMain = (id)headless.sheet;
    hContainer.mainTop = 0;
    hContainer.topNewPlaylistButton.hidden = YES;
    [hMain.header removeFromSuperview];
    hMain.header = nil;
    hMain.listStartsAtZero = YES;
    hMain.frame = hContainer.bounds;
    [headless.list reloadData];
    // Trigger ATPMainView layout before ATPContainerView lays out to verify pass-order bootstrap.
    [hMain setNeedsLayout];
    [hMain layoutIfNeeded];
    [headless.list setNeedsLayout];
    [headless.list layoutIfNeeded];
    HARNESS_AWAIT(headless.list.visibleCells.count > 0);
    NSString *headlessTag = [NSString stringWithFormat:@"ipad540/%@/2nd-open-no-header", dir];
    checkFirstRowUnclippedBelowTopBar(hContainer, headless.list, nil, headlessTag);

    // After clean presentation settles (no initial offset correction needed), deliberate small scrolls (+14pt, +40pt)
    // must survive theme/RT refreshes and repeated layout passes without snapping back.
    __block BOOL settledTurn = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ settledTurn = YES; });
    HARNESS_AWAIT(settledTurn);
    headless.list.contentOffset = CGPointMake(0, 14);
    [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
    sg_reduceTransparency = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    sg_reduceTransparency = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    layOut(headless);
    [headless.list setNeedsLayout];
    [headless.list layoutIfNeeded];
    CHECK(fabs(headless.list.contentOffset.y - 14.0) < 0.5,
          @"%@: post-settle +14pt scroll snapped back to %.1f", headlessTag, headless.list.contentOffset.y);
    headless.list.contentOffset = CGPointMake(0, 40);
    layOut(headless);
    CHECK(fabs(headless.list.contentOffset.y - 40.0) < 0.5,
          @"%@: post-settle +40pt scroll snapped back to %.1f", headlessTag, headless.list.contentOffset.y);

    window.frame = savedWindowFrame;
    window.rootViewController.view.frame = window.bounds;
}

static void run(UIWindow *window) {
    window.traitOverrides.displayScale = 2;
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    SGRSavedMark wantMark = [sg_mark isEqualToString:@"plain"] ? SGRSavedMarkPlainCheck
                          : [sg_mark isEqualToString:@"dot"] ? SGRSavedMarkDot
                          : [sg_mark isEqualToString:@"heart"] ? SGRSavedMarkHeart
                          : [sg_mark isEqualToString:@"star"] ? SGRSavedMarkStar
                          : SGRSavedMarkSpotify;
    CHECK(SGRSavedMarkChosen() == wantMark, @"launch Saved mark %ld, want %ld (%@)", (long)SGRSavedMarkChosen(), (long)wantMark, sg_mark);
    checkFirstSave(window);
    checkOutsideSheetUnchanged(window);
    checkSheet(window, NO);
    checkSheet(window, YES);
    checkNewPlaylistNonOverlap(window, NO);
    checkNewPlaylistNonOverlap(window, YES);
    checkIPadSecondOpenShift(window, NO);
    checkIPadSecondOpenShift(window, YES);
    BOOL legacy = [sg_mode isEqualToString:@"legacy"];
    CHECK(legacy ? sg_sheetPaneSurfaces > 0 : sg_sheetPaneSurfaces == 0,
          @"%@: SGRSheetPaneSurface called %lu times", sg_mode, (unsigned long)sg_sheetPaneSurfaces);
    CHECK(legacy ? sg_identifiedControls > 0 : sg_identifiedControls == 0,
          @"%@: header controls glassed %lu times", sg_mode, (unsigned long)sg_identifiedControls);
    CHECK(legacy ? sg_flatBoxes > 0 && !sg_addBoxes : sg_addBoxes > 0 && !sg_flatBoxes,
          @"%@: New playlist's tile took %lu flat and %lu rounded glass", sg_mode, (unsigned long)sg_flatBoxes, (unsigned long)sg_addBoxes);
    CHECK(sg_glassInsides > 0, @"%@: SGRGlassInside was never called for top bar circular buttons", sg_mode);
    if (!legacy) CHECK(sg_glassEffects > 0, @"%@: SGRGlassEffect was never called on modern", sg_mode);
    NSString *label = [sg_mark isEqualToString:@"default"] ? sg_mode : sg_mark;
    printf("[harness] saved-in-sheet %s: %lu checks passed\n", label.UTF8String, (unsigned long)sg_checks);
    fflush(stdout);
    exit(0);
}

@interface SavedInSheetApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SavedInSheetApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, kWidth, 844)];
    self.window.rootViewController = [UIViewController new];
    HarnessWhen(@"saved-in sheet window joined its scene", ^BOOL { return self.window.windowScene != nil; }, ^{
        run(self.window);
    });
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        sg_mode = harnessArg(@"harness.mode");
        sg_mark = harnessArg(@"harness.mark") ?: @"default";
        if (![@[@"modern", @"legacy"] containsObject:sg_mode ?: @""] ||
            ![@[@"default", @"plain", @"dot", @"heart", @"star"] containsObject:sg_mark]) {
            fprintf(stderr, "usage: -harness.mode modern|legacy -harness.mark default|plain|dot|heart|star\n");
            return 2;
        }
        installPowerModeDoubles();
        pinPowerModeDefaults();
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SavedInSheetApp.class));
    }
}