#import "SavedInSheet.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGPowerMode.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"

extern void SGRPlainCheckRefreshButton(UIButton *button);

static NSString *const kHeaderIdentifier = @"Components.UI.SavedInHeaderAddToPlaylist";
static NSString *const kNewPlaylistRowIdentifier = @"NewPlaylist.Row.AddToPlaylist";
static NSString *const kArtworkIdentifier = @"Encore.ImageView";
static NSString *const kTableIdentifier = @"AddToPlaylistTableView";
static NSString *const kTopNewPlaylistIdentifier = @"AddToPlaylist.TopBar.NewPlaylistButton";
static NSString *const kHeaderNewPlaylistIdentifier = @"SavedInHeaderAddToPlaylist.NewPlaylistButton";
static NSString *const kManageDefaultsIdentifier = @"SavedInHeaderAddToPlaylist.ManageDefaultsButton";
static NSString *const kDoneButtonIdentifier = @"done-button";
static NSString *const kSearchFieldIdentifier = @"Components.Header.UI.Toolbar.SearchField";

static NSString *const kSheetSurfaceIdentifier = @"SGR.SavedIn.GlassSurface";
static NSString *const kTopCloseIdentifier = @"SGR.SavedIn.CloseButton";
static NSString *const kTopDoneIdentifier = @"SGR.SavedIn.DoneButton";
static NSString *const kTopTitleIdentifier = @"SGR.SavedIn.TopTitle";
static NSString *const kSearchGlassIdentifier = @"SGR.SavedIn.SearchGlass";
static NSString *const kTopNewPlaylistProxyIdentifier = @"SGR.SavedIn.NewPlaylistButton";

// Spotify's icon box for a folder and New playlist is 48 pt; SGRRadiusCover (8pt) rounds thumbnails and tiles.
static const CGFloat kBoxSmallestSide = 40, kThumbLargestSide = 64;
static const CGFloat kDefaultSheetRadius = 28;
static const CGFloat kTopBarDefaultY = 14, kTopBarTitleGap = 12;
static const CGFloat kActionBarGap = 4, kActionButtonGap = 12;
static const CGFloat kActionMinHeight = 32, kActionCompactHeight = 36, kActionMaxHeaderHeight = 44, kActionMinWidth = 44;
static const CGFloat kSearchMaxRadius = 18;
static const CGFloat kAccentMinContrast = 4.5;
static const NSInteger kDefaultLightGlassRGB = 0xE8EEF6, kDefaultDarkGlassRGB = 0x1F1F1F;
static const CGFloat kAccentGlassTintAlpha = 0.62, kAccentBlurTintAlpha = 0.78;
// The "Default" line is set smaller than the title under it; Spotify's title and subtitle differ by less.
static const CGFloat kEyebrowShare = 0.85;
static const CGFloat kShownAlpha = 0.01;
// Spotify's divider is a line at most this many points thick, across at least this share of the list.
static const CGFloat kDividerThickest = 2, kDividerShare = 0.5;
// Spotify wraps the container in opaque/translucent gray washes (#121212..#404040) spanning the sheet width.
static const CGFloat kWashWidthShare = 0.85, kWashMaxWhite = 68.0 / 255.0;

static char kRowKey, kArtKey, kHeaderKey, kNewRowKey, kRowLineKey, kDividerKey, kDividerLineKey;
static char kAddButtonKey, kCurationButtonKey, kCurationIconKey, kAddBoxKey, kMainViewKey, kListKey;
static char kDoneHostKey, kDoneButtonKey, kLabelStyleKey, kLabelObservedKey;
static char kSheetSurfaceKey, kTopBarKey, kTopCloseGlassKey, kTopDoneGlassKey, kCircleStateKey;
static char kHeaderTitleSourceKey, kHeaderTitleSyncedKey, kSearchGlassKey, kToggleObservedKey, kPendingTapKey;
static char kHeaderNewPlaylistKey, kManageKey, kDoneObservedKey, kListPresentationKey;
static BOOL sg_stylingContainer = NO, sg_layingOutActions = NO;
@interface SGRSavedInLabelStyle : NSObject
@property (nonatomic, strong) UIFont *font;
@property (nonatomic, strong) UIColor *ink;
@end
@implementation SGRSavedInLabelStyle @end

@interface SGRSavedInGlassState : NSObject
@property (nonatomic) BOOL solid;
@property (nonatomic) BOOL accent;
@property (nonatomic) BOOL legacy;
@property (nonatomic) UIUserInterfaceStyle style;
@property (nonatomic, strong) UIColor *accentColor;
@property (nonatomic, strong) SGRThemePalette *palette;
@end
@implementation SGRSavedInGlassState @end

@interface SGRSavedInSelection : NSObject
@property (nonatomic, strong) NSMutableDictionary<id<NSCopying>, NSNumber *> *initial;
@property (nonatomic, strong) NSMutableSet *current;
@property (nonatomic, strong) NSCountedSet *pendingAdds;
@property (nonatomic, strong) NSCountedSet *visibleSaved;
@property (nonatomic) NSUInteger pendingRemovals;
@property (nonatomic) BOOL hadSaved;
@end
@implementation SGRSavedInSelection
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _initial = [NSMutableDictionary dictionary];
    _current = [NSMutableSet set];
    _pendingAdds = [NSCountedSet set];
    return self;
}
- (BOOL)active {
    // An initially saved row is either still saved or a pending removal.
    return _hadSaved || _current.count != 0 || _pendingAdds.count != 0 || _pendingRemovals != 0;
}
- (void)record:(id<NSCopying>)identity saved:(BOOL)saved {
    if (!_initial[identity]) {
        _initial[identity] = @(saved);
        if (saved) _hadSaved = YES;
    }
    if (saved) [_current addObject:identity];
    else [_current removeObject:identity];
}
- (void)observeCheckedGroup:(NSArray *)group {
    // More checked namesakes than additions proves at least one was saved before the sheet opened.
    [_visibleSaved addObject:group];
    NSUInteger checked = _visibleSaved ? [_visibleSaved countForObject:group] : 1;
    if (checked > [_pendingAdds countForObject:group]) _hadSaved = YES;
}
- (void)applyTap:(NSArray *)group saved:(BOOL)saved {
    if (saved) [_pendingAdds addObject:group];
    else if ([_pendingAdds countForObject:group]) [_pendingAdds removeObject:group];
    else _pendingRemovals++;
}
- (void)replaceTap:(NSArray *)group saved:(BOOL)saved consumedAddition:(BOOL)consumed {
    if (!saved) [_pendingAdds removeObject:group];
    else if (consumed) [_pendingAdds addObject:group];
    else _pendingRemovals--;
    [self applyTap:group saved:saved];
}
@end

@interface SGRSavedInGlassSurface : UIVisualEffectView
@property (nonatomic) BOOL configured;
@property (nonatomic) BOOL solid;
@property (nonatomic) UIUserInterfaceStyle appearanceStyle;
@property (nonatomic, strong) SGRThemePalette *palette;
@end

@implementation SGRSavedInGlassSurface
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = kSheetSurfaceIdentifier;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.layer.zPosition = -1;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    return self;
}
@end

static BOOL activateControl(UIView *source) {
    if (!source || !SGRSourceEnabled(source)) return NO;
    UIControl *control = SGFirstControlIn(source);
    if (control && SGRFire(control)) return YES;
    id target = control ?: source;
    return [target accessibilityActivate];
}

static void dismissSheetFrom(UIView *view) {
    for (UIResponder *r = view; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        UIViewController *vc = (UIViewController *)r;
        if (vc.presentingViewController) {
            [vc dismissViewControllerAnimated:YES completion:nil];
            return;
        }
    }
}

@interface SGRSavedInTopBar : NSObject
@property (nonatomic, weak) UIView *container;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *doneButton;
@property (nonatomic, strong) UIButton *createPlaylistProxy;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, weak) UIControl *cancelSource;
@property (nonatomic, weak) UIControl *doneTopSource;
@property (nonatomic, weak) UIControl *doneBottomSource;
@property (nonatomic, weak) UIControl *topNewPlaylistSource;
@property (nonatomic, weak) UILabel *titleSource;
@property (nonatomic, weak) UIView *lastSurfaceRoot;
@property (nonatomic, strong) SGRSavedInSelection *selection;
@property (nonatomic) BOOL stylingList;
@end
@implementation SGRSavedInTopBar
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _selection = [SGRSavedInSelection new];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(environmentChanged:)
                                               name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(environmentChanged:)
                                               name:SGOptimizedModeDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(environmentChanged:)
                                               name:SGPageThemeDidChange object:nil];
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)environmentChanged:(NSNotification *)note {
    dispatch_block_t refresh = ^{
        UIView *container = self.container;
        if (!container.window) return;
        UIView *surfaceRoot = SGRSheetAround(container) ?: container;
        SGRSavedInGlassSurface *surface = objc_getAssociatedObject(surfaceRoot, &kSheetSurfaceKey);
        if (surface) surface.configured = NO;
        SGRSavedInStyleContainer(container);
    };
    if (NSThread.isMainThread) refresh();
    else dispatch_async(dispatch_get_main_queue(), refresh);
}
- (void)closeTapped:(UIButton *)sender {
    if (activateControl(self.cancelSource)) return;
    dismissSheetFrom(self.container);
}
- (void)doneTapped:(UIButton *)sender {
    if (activateControl(self.doneBottomSource)) return;
    if (activateControl(self.doneTopSource)) return;
    dismissSheetFrom(self.container);
}
- (void)createPlaylistTapped:(UIButton *)sender {
    activateControl(self.topNewPlaylistSource);
}
@end

typedef struct {
    UIColor *primary, *secondary, *tertiary, *accent, *hairline;
} SGRSavedInInk;

static Class atpContainerViewClass(void) {
    static Class cls;
    if (!cls) cls = SGFileprivateViewClass("_TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView",
                                           UIView.class);
    return cls;
}

static Class atpMainViewClass(void) {
    static Class cls;
    if (!cls) cls = objc_getClass("_TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView")
                 ?: NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPMainView");
    return cls;
}

static Class atpTableViewClass(void) {
    static Class cls;
    if (!cls) cls = objc_getClass("_TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView")
                 ?: NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPTableView");
    return cls;
}

static Class atpDoneViewClass(void) {
    static Class cls;
    if (!cls) cls = objc_getClass("_TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView")
                 ?: NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPDoneButtonView");
    return cls;
}

static UIView *containerFor(UIView *view) {
    Class containerCls = atpContainerViewClass();
    for (UIView *v = view; v; v = v.superview) {
        if (objc_getAssociatedObject(v, &kTopBarKey)) return v;
        if ((containerCls && [v isKindOfClass:containerCls]) || SGClassEndsWith(v.class, @"ATPContainerView")) return v;
    }
    return nil;
}

static SGRThemePalette *paletteFor(UIView *view) {
    SGRThemePalette *viewPalette = SGRThemeForView ? SGRThemeForView(view) : nil;
    // Below iOS 26, SGRSheetPaneSurface/SGRSurfacePlate resolves its backing via SGRThemeForView;
    // match it so ink never diverges from the rendered legacy backing polarity.
    if (SGBelowiOS26()) return viewPalette;
    // On iOS 26+, Saved in paints its own Liquid Glass surface instead of SGRSurfacePlate,
    // so a Light app theme wins over SGRTheme.x's darkPanel fallback for unstyled sheets.
    SGRThemePalette *pagePalette = SGRThemeForPage(nil);
    if (pagePalette && [pagePalette respondsToSelector:@selector(style)] && pagePalette.style == UIUserInterfaceStyleLight) {
        return pagePalette;
    }
    return viewPalette ?: pagePalette;
}

static UIUserInterfaceStyle effectiveStyleFor(UIView *view, SGRThemePalette *palette) {
    if (palette && [palette respondsToSelector:@selector(style)] && palette.style != UIUserInterfaceStyleUnspecified) {
        return palette.style;
    }
    // Unthemed Spotify is always dark regardless of iOS system appearance.
    return UIUserInterfaceStyleDark;
}

static BOOL rgbFromColor(UIColor *color, UIUserInterfaceStyle style, NSInteger *rgbOut, CGFloat *alphaOut) {
    if (!color) return NO;
    UIColor *resolved = [color resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:style]];
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![resolved getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0;
        if (![resolved getWhite:&w alpha:&a]) return NO;
        r = g = b = w;
    }
    r = MAX(0, MIN(1, r));
    g = MAX(0, MIN(1, g));
    b = MAX(0, MIN(1, b));
    if (rgbOut) *rgbOut = (lround(r * 255) << 16) | (lround(g * 255) << 8) | lround(b * 255);
    if (alphaOut) *alphaOut = a;
    return YES;
}

static UIColor *readableAccentFor(UIColor *accent, SGRThemePalette *palette, UIUserInterfaceStyle style) {
    NSInteger rgb = 0;
    CGFloat alpha = 1;
    if (!rgbFromColor(accent, style, &rgb, &alpha)) return accent;
    BOOL light = style == UIUserInterfaceStyleLight;
    NSInteger bgRGB = light ? kDefaultLightGlassRGB : kDefaultDarkGlassRGB;
    UIColor *backing = palette ? (palette.glass ?: palette.card) : nil;
    if (backing) rgbFromColor(backing, style, &bgRGB, NULL);
    CGFloat surfaceLum = light ? SGLuminanceRGB(SGMixRGB(0, bgRGB, SGRThemeGlassOpacity))
                               : MIN(0.10, MAX(SGLuminanceRGB(bgRGB), SGLuminanceRGB(kDefaultDarkGlassRGB)));
    CGFloat targetLum = light ? MAX(0.0, (surfaceLum + 0.05) / kAccentMinContrast - 0.05)
                              : MIN(1.0, (surfaceLum + 0.05) * kAccentMinContrast - 0.05);
    NSInteger constrained = SGConstrainRGB(rgb, !light, targetLum);
    if (constrained == rgb) return accent;
    return [UIColor colorWithRed:((constrained >> 16) & 255) / 255.0
                           green:((constrained >> 8) & 255) / 255.0
                            blue:(constrained & 255) / 255.0
                           alpha:alpha];
}

static SGRSavedInInk inkFor(UIView *view, SGRThemePalette *palette, UIUserInterfaceStyle style) {
    BOOL light = style == UIUserInterfaceStyleLight;
    UIColor *accent = readableAccentFor(palette.accent ?: SGRAccent(), palette, style);
    if (palette) {
        CGFloat secAlpha = CGColorGetAlpha(SGRSecondary().CGColor);
        CGFloat tertAlpha = CGColorGetAlpha(SGRTertiary().CGColor);
        CGFloat lineAlpha = CGColorGetAlpha(SGRHairline().CGColor);
        return (SGRSavedInInk){
            palette.primary ?: (light ? UIColor.blackColor : SGRPrimary()),
            palette.secondary ?: (light ? [UIColor colorWithWhite:0 alpha:secAlpha] : SGRSecondary()),
            palette.tertiary ?: (light ? [UIColor colorWithWhite:0 alpha:tertAlpha] : SGRTertiary()),
            accent,
            palette.hairline ?: (light ? [UIColor colorWithWhite:0 alpha:lineAlpha] : SGRHairline()),
        };
    }
    return (SGRSavedInInk){SGRPrimary(), SGRSecondary(), SGRTertiary(), accent, SGRHairline()};
}

static NSSet<NSString *> *rowIdentifiers(void) {
    static NSSet<NSString *> *rows;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        rows = [NSSet setWithObjects:@"Playlist.Row.AddToPlaylist", @"Folder.Row.AddToPlaylist", kNewPlaylistRowIdentifier,
                                     @"YourLibrary.Row.AddToPlaylist", nil];
    });
    return rows;
}

// Capped at the default text size: Spotify gives every row and the header a fixed height.
static UIFont *cappedFont(UIFontTextStyle style, UIFontWeight weight) {
    return SGCategoryCappedFont(style, weight, UIContentSizeCategoryLarge);
}

static CGFloat hairlineThickness(UIView *view) {
    return 1 / MAX(view.traitCollection.displayScale, 1);
}

static CGFloat effectivePointSize(UILabel *label) {
    if (label.attributedText.length) {
        UIFont *font = [label.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
        if (font) return font.pointSize;
    }
    return label.font.pointSize;
}

static BOOL isRowContainerControl(UIView *view) {
    return SGClassNamed(view.class, @"ListRow");
}

// A label in sight under `root`, not one of an embedded button's (header buttons, saved marks).
// Encore.ListRow wraps row content as a UIControl subclass and must be traversed.
static BOOL shownLabel(UIView *view, UIView *root) {
    if (![view isKindOfClass:UILabel.class] || view.hidden || view.alpha < kShownAlpha) return NO;
    UILabel *label = (UILabel *)view;
    if (!label.text.length && !label.attributedText.length) return NO;
    for (UIView *v = view.superview; v && v != root; v = v.superview) {
        if (v.hidden) return NO;
        if ([v isKindOfClass:UIControl.class] && !isRowContainerControl(v)) return NO;
    }
    return YES;
}

static BOOL sg_dressingLabel = NO;

static BOOL isSheetWash(UIView *view) {
    UIColor *bg = view.backgroundColor;
    if (!bg && view.layer.backgroundColor) bg = [UIColor colorWithCGColor:view.layer.backgroundColor];
    if (!bg) return NO;
    UIColor *resolved = [bg resolvedColorWithTraitCollection:view.traitCollection];
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([resolved getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat hi = MAX(r, MAX(g, b)), lo = MIN(r, MIN(g, b));
        if (a <= 0 || (hi - lo) > 0.04) return NO;
        return hi <= kWashMaxWhite || a >= 0.99;
    }
    CGFloat w = 1;
    if ([resolved getWhite:&w alpha:&a]) {
        if (a <= 0) return NO;
        return w <= kWashMaxWhite || a >= 0.99;
    }
    return NO;
}

static void applyLabelStyle(UILabel *label, UIFont *font, UIColor *ink) {
    if (!label || !font || !ink || sg_dressingLabel) return;
    sg_dressingLabel = YES;
    BOOL fontChanged = ![label.font isEqual:font];
    NSAttributedString *attributed = label.attributedText;
    if (attributed.length) {
        __block BOOL differs = NO;
        __block BOOL attrFontChanged = NO;
        NSRange full = NSMakeRange(0, attributed.length);
        [attributed enumerateAttributesInRange:full options:0 usingBlock:^(NSDictionary<NSAttributedStringKey, id> *attrs, NSRange range, BOOL *stop) {
            UIFont *runFont = attrs[NSFontAttributeName];
            UIColor *runColor = attrs[NSForegroundColorAttributeName];
            if (![runFont isEqual:font]) {
                differs = YES;
                attrFontChanged = YES;
            }
            if (![runColor isEqual:ink]) differs = YES;
            if (differs && attrFontChanged) *stop = YES;
        }];
        if (differs) {
            NSMutableAttributedString *mapped = [attributed mutableCopy];
            [mapped addAttribute:NSFontAttributeName value:font range:full];
            [mapped addAttribute:NSForegroundColorAttributeName value:ink range:full];
            label.attributedText = mapped;
        }
        if (attrFontChanged) fontChanged = YES;
    }
    if (![label.font isEqual:font]) label.font = font;
    if (![label.textColor isEqual:ink]) label.textColor = ink;
    if (label.numberOfLines == 1 && label.lineBreakMode != NSLineBreakByTruncatingTail) label.lineBreakMode = NSLineBreakByTruncatingTail;
    if (fontChanged) {
        [label invalidateIntrinsicContentSize];
        UIView *parent = label.superview;
        [parent invalidateIntrinsicContentSize];
        if (parent && SGClassIs(parent.class, @"SPTEncoreLabel")) [parent.superview invalidateIntrinsicContentSize];
    }
    sg_dressingLabel = NO;
}

// Updates both plain and attributedText (SPTEncoreLabel paints Encore.Label-internal through attributedText) and
// re-applies if SPTEncoreLabel writes new text after our layout pass.
static void dress(UILabel *label, UIFont *font, UIColor *ink) {
    if (!label || !font || !ink) return;
    SGRSavedInLabelStyle *style = objc_getAssociatedObject(label, &kLabelStyleKey);
    if (!style) {
        style = [SGRSavedInLabelStyle new];
        objc_setAssociatedObject(label, &kLabelStyleKey, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    style.font = font;
    style.ink = ink;
    applyLabelStyle(label, font, ink);
    if (!objc_getAssociatedObject(label, &kLabelObservedKey)) {
        objc_setAssociatedObject(label, &kLabelObservedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRObserveText(label, ^(UILabel *updated) {
            SGRSavedInLabelStyle *kept = objc_getAssociatedObject(updated, &kLabelStyleKey);
            if (kept) applyLabelStyle(updated, kept.font, kept.ink);
        });
    }
}

static UILabel *firstButtonLabel(UIView *button) {
    return (UILabel *)SGFirstView(button, ^BOOL(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return NO;
        UILabel *l = (UILabel *)v;
        return l.text.length > 0 || l.attributedText.length > 0;
    });
}

static UIColor *contrastInkFor(UIColor *fill) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![fill getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0;
        if ([fill getWhite:&w alpha:&a]) r = g = b = w;
    }
    CGFloat luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    return luminance > 0.5 ? UIColor.blackColor : UIColor.whiteColor;
}

static void tintEncoreIcon(UIView *icon, UIColor *ink) {
    if (!icon || !ink) return;
    if (![icon.tintColor isEqual:ink]) icon.tintColor = ink;
    SEL setFg = @selector(setForegroundColor:);
    if ([icon respondsToSelector:setFg]) ((void (*)(id, SEL, id))objc_msgSend)(icon, setFg, ink);
    SEL setActiveFg = @selector(setActiveForegroundColor:);
    if ([icon respondsToSelector:setActiveFg]) ((void (*)(id, SEL, id))objc_msgSend)(icon, setActiveFg, ink);
}

static BOOL isOwnedTopBarView(UIView *view) {
    NSString *identifier = view.accessibilityIdentifier;
    return [identifier isEqualToString:kTopCloseIdentifier] ||
           [identifier isEqualToString:kTopDoneIdentifier] ||
           [identifier isEqualToString:kTopTitleIdentifier] ||
           [identifier isEqualToString:kTopNewPlaylistProxyIdentifier];
}

static UIView *artworkIn(UIView *row) {
    Class icon = objc_getClass("SPTEncoreIconView");
    return SGFindRemembered(row, &kArtKey, ^BOOL(UIView *v) {
        if (v.hidden || v.alpha < kShownAlpha) return NO;
        if ([v.accessibilityIdentifier isEqualToString:kArtworkIdentifier]) return YES;
        CGSize side = v.bounds.size;
        return icon && [v isMemberOfClass:UIView.class] && side.width == side.height && side.width >= kBoxSmallestSide &&
               side.width <= kThumbLargestSide && SGRChildOfClass(v, icon);
    });
}

static void applyThumbCorner(UIView *view) {
    if (!view) return;
    CALayer *layer = view.layer;
    if (layer.cornerRadius != SGRRadiusCover) layer.cornerRadius = SGRRadiusCover;
    if (![layer.cornerCurve isEqualToString:kCACornerCurveContinuous]) layer.cornerCurve = kCACornerCurveContinuous;
    if (!view.clipsToBounds) view.clipsToBounds = YES;
}

static void roundArtwork(UIView *art) {
    if (!art) return;
    applyThumbCorner(art);
    if ([art.accessibilityIdentifier isEqualToString:kArtworkIdentifier]) {
        for (UIView *child in art.subviews) {
            if ([child isKindOfClass:UIImageView.class]) applyThumbCorner(child);
        }
    }
}

static void styleNewPlaylistTile(UIView *row, SGRSavedInInk ink, UIUserInterfaceStyle style) {
    Class icon = objc_getClass("SPTEncoreIconView");
    if (!row || !icon) return;
    BOOL legacy = SGBelowiOS26();
    SGForEachView(row, ^(UIView *box) {
        if (![box isMemberOfClass:UIView.class] || !CGSizeEqualToSize(box.bounds.size, CGSizeMake(48, 48)) ||
            !SGRChildOfClass(box, icon)) return;
        if (box.backgroundColor && ![box.backgroundColor isEqual:UIColor.clearColor]) box.backgroundColor = UIColor.clearColor;
        if (box.opaque) box.opaque = NO;
        applyThumbCorner(box);
        if (legacy) SGRGlassFlatBox(box, NO);
        else SGRGlassAddBox(box, &kAddBoxKey, SGRRadiusCover);
        for (UIView *sub in box.subviews) {
            if ([sub isKindOfClass:icon]) {
                tintEncoreIcon(sub, ink.accent);
            } else if (SGIsGlassSurface(sub)) {
                if (sub.overrideUserInterfaceStyle != style) sub.overrideUserInterfaceStyle = style;
            }
        }
    });
}

static void styleStandaloneCell(UITableViewCell *cell, BOOL toggle);

static void watchSelectionToggle(UIControl *control, UIView *row) {
    if (!control || objc_getAssociatedObject(control, &kToggleObservedKey)) return;
    objc_setAssociatedObject(control, &kToggleObservedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *cell = row;
    while (cell && ![cell isKindOfClass:UITableViewCell.class]) cell = cell.superview;
    __weak UITableViewCell *weakCell = (UITableViewCell *)cell;
    [control addAction:[UIAction actionWithHandler:^(UIAction *action) {
        styleStandaloneCell(weakCell, YES);
    }] forControlEvents:UIControlEventTouchUpInside];
}

static void refreshIndicator(UIView *row) {
    UIView *add = SGRFindByIdentifier(row, @"Components.UI.AddToButton", &kAddButtonKey);
    if ([add isKindOfClass:UIButton.class]) {
        watchSelectionToggle((UIButton *)add, row);
        SGRPlainCheckRefreshButton((UIButton *)add);
    } else if (add) {
        [add setNeedsLayout];
        [add layoutIfNeeded];
    }
    UIView *curation = SGRFindByIdentifier(row, @"Components.UI.CurationButton", &kCurationButtonKey);
    if (curation) {
        if ([curation isKindOfClass:UIControl.class]) watchSelectionToggle((UIControl *)curation, row);
        Class iconClass = objc_getClass("SPTEncoreIconView");
        UIView *icon = iconClass ? SGFindRemembered(curation, &kCurationIconKey, ^BOOL(UIView *v) {
            return [v isKindOfClass:iconClass];
        }) : nil;
        if (icon) {
            [icon setNeedsLayout];
            [icon layoutIfNeeded];
        }
    }
}

// The row's title, for the hairline to start at.
static UILabel *styleRow(UIView *row, SGRSavedInInk ink, UIUserInterfaceStyle style) {
    BOOL isNewPlaylist = [row.accessibilityIdentifier isEqualToString:kNewPlaylistRowIdentifier];
    roundArtwork(artworkIn(row));
    if (isNewPlaylist) styleNewPlaylistTile(row, ink, style);
    refreshIndicator(row);
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    SGForEachView(row, ^(UIView *v) { if (shownLabel(v, row)) [labels addObject:(UILabel *)v]; });
    [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGFloat top = CGRectGetMinY([a convertRect:a.bounds toView:row]), other = CGRectGetMinY([b convertRect:b.bounds toView:row]);
        return top < other ? NSOrderedAscending : top > other ? NSOrderedDescending : NSOrderedSame;
    }];
    UILabel *eyebrow = nil, *title = labels.firstObject, *subtitle = nil;
    if (labels.count >= 3) {
        eyebrow = labels[0];
        title = labels[1];
        subtitle = labels[2];
    } else if (labels.count == 2) {
        if (effectivePointSize(labels[0]) < effectivePointSize(labels[1]) * kEyebrowShare) {
            eyebrow = labels[0];
            title = labels[1];
        } else subtitle = labels[1];
    }
    dress(eyebrow, cappedFont(UIFontTextStyleCaption1, UIFontWeightSemibold), ink.secondary);
    dress(title, cappedFont(UIFontTextStyleBody, UIFontWeightRegular), isNewPlaylist ? ink.accent : ink.primary);
    dress(subtitle, cappedFont(UIFontTextStyleFootnote, UIFontWeightRegular), ink.secondary);
    return title;
}

// CGRectNull hides the line.
static void placeLine(UIView *host, const void *key, CGRect frame, UIColor *ink) {
    CALayer *line = objc_getAssociatedObject(host, key);
    BOOL shown = !CGRectIsEmpty(frame);
    if (!line && !shown) return;
    if (!line) {
        line = [CALayer layer];
        line.zPosition = 1;
        objc_setAssociatedObject(host, key, line, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (line.superlayer != host.layer) [host.layer addSublayer:line];
    if (line.hidden == shown) line.hidden = !shown;
    if (shown) {
        if (!CGRectEqualToRect(line.frame, frame)) line.frame = frame;
        if (!CGColorEqualToColor(line.backgroundColor, ink.CGColor)) line.backgroundColor = ink.CGColor;
    }
    [CATransaction commit];
}

// From the title's leading edge to the trailing margin, mirrored right to left.
static CGRect rowLineFrame(UITableViewCell *cell, UILabel *title, CGFloat thickness) {
    if (!title) return CGRectNull;
    CGRect text = [title convertRect:title.bounds toView:cell];
    BOOL rtl = SGRRightToLeft(cell);
    CGFloat start = rtl ? SGRSideMargin : CGRectGetMinX(text);
    CGFloat end = rtl ? CGRectGetMaxX(text) : cell.bounds.size.width - SGRSideMargin;
    if (end <= start) return CGRectNull;
    return CGRectMake(start, cell.bounds.size.height - thickness, end - start, thickness);
}

// Spotify's full-width line between the sections gives way to a hairline across the margins. The search bar's header
// holds controls and is left alone.
static void styleDividers(UITableView *list, SGRSavedInInk ink, CGFloat thickness) {
    CGFloat width = list.bounds.size.width;
    for (UIView *header in list.subviews) {
        if ([header isKindOfClass:UITableViewCell.class]) continue;
        [header layoutIfNeeded];
        if (header.bounds.size.width >= width * kWashWidthShare && isSheetWash(header)) {
            header.backgroundColor = UIColor.clearColor;
            header.opaque = NO;
        }
        BOOL controls = SGFirstView(header, ^BOOL(UIView *v) { return [v isKindOfClass:UIControl.class]; }) != nil;
        UIView *line = controls ? nil : SGFindRemembered(header, &kDividerKey, ^BOOL(UIView *v) {
            CGSize size = v.bounds.size;
            return v != header && !v.subviews.count && size.height > 0 && size.height <= kDividerThickest &&
                   size.width >= width * kDividerShare && v.backgroundColor && CGColorGetAlpha(v.backgroundColor.CGColor) > 0;
        });
        CGRect frame = CGRectNull;
        if (line) {
            SGRVanish(line);
            CGFloat y = CGRectGetMidY([line convertRect:line.bounds toView:header]) - thickness / 2;
            frame = CGRectMake(SGRSideMargin, y, MAX(0, header.bounds.size.width - 2 * SGRSideMargin), thickness);
        }
        placeLine(header, &kDividerLineKey, frame, ink.hairline);
    }
}

static void clearSheetWashes(UIView *view, UIView *stopAt, CGFloat sheetWidth) {
    if (!view || view == stopAt || sheetWidth <= 0 || SGIsGlassSurface(view) ||
        SGClassIs(view.class, @"SGRSurfacePlate") || [view isKindOfClass:UIControl.class] ||
        [view isKindOfClass:UIImageView.class] || [view isKindOfClass:UITableViewCell.class] ||
        [view.accessibilityIdentifier isEqualToString:kArtworkIdentifier] || SGKeepsColor(view) ||
        isOwnedTopBarView(view)) return;
    if (view.bounds.size.width >= sheetWidth * kWashWidthShare && isSheetWash(view)) {
        view.backgroundColor = UIColor.clearColor;
        view.opaque = NO;
    }
    for (UIView *child in view.subviews) clearSheetWashes(child, stopAt, sheetWidth);
}

static id<NSCopying> rowIdentity(UITableView *list, NSIndexPath *path) {
    id source = list.dataSource;
    if ([source respondsToSelector:@selector(itemIdentifierForIndexPath:)]) {
        id item = [(UITableViewDiffableDataSource *)source itemIdentifierForIndexPath:path];
        if ([item conformsToProtocol:@protocol(NSCopying)]) return item;
    }
    return nil;
}

static BOOL readCellSelection(UITableViewCell *cell, BOOL *savedOut) {
    UIView *add = SGRFindByIdentifier(cell, @"Components.UI.AddToButton", &kAddButtonKey);
    if ([add isKindOfClass:UIButton.class] && !add.hidden) {
        *savedOut = ((UIButton *)add).isSelected;
        return YES;
    }
    UIView *curation = SGRFindByIdentifier(cell, @"Components.UI.CurationButton", &kCurationButtonKey);
    if (curation && !curation.hidden) {
        UIView *savedMark = SGFirstView(curation, ^BOOL(UIView *v) {
            return [v.accessibilityIdentifier isEqualToString:SGRPlainCheckIdentifier] && !v.hidden && v.alpha > kShownAlpha;
        });
        *savedOut = savedMark != nil;
        return YES;
    }
    return NO;
}

static NSArray *rowGroup(UIView *row, UILabel *title) {
    NSString *text = title.text.length ? title.text : title.attributedText.string;
    return text.length && row.accessibilityIdentifier ? @[row.accessibilityIdentifier, text] : nil;
}

static void syncDone(SGRSavedInTopBar *bar, SGRSavedInInk ink, UIUserInterfaceStyle style, SGRThemePalette *palette);

typedef void (^SGRSavedInTap)(SGRSavedInSelection *, NSArray *, BOOL);

static void recordTap(UITableViewCell *cell, UITableView *list, UIView *row, UILabel *title,
                      SGRSavedInSelection *selection, id<NSCopying> identity, BOOL saved) {
    NSArray *group = identity ? nil : rowGroup(row, title);
    BOOL consumed = group && !saved && [selection.pendingAdds countForObject:group] != 0;
    if (identity) [selection record:identity saved:saved];
    else if (group) [selection applyTap:group saved:saved];

    // Spotify may update the control after our action. Only the latest tap on the same binding can be corrected.
    __weak SGRSavedInSelection *weakSelection = selection;
    __block BOOL corrected = NO;
    SGRSavedInTap tap = ^(SGRSavedInSelection *state, NSArray *binding, BOOL updated) {
        if (corrected || saved == updated || state != weakSelection || ![group isEqual:binding]) return;
        corrected = YES;
        [state replaceTap:group saved:updated consumedAddition:consumed];
    };
    objc_setAssociatedObject(cell, &kPendingTapKey, tap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UITableViewCell *weakCell = cell;
    __weak UITableView *weakList = list;
    __weak UIView *weakRow = row;
    __weak UILabel *weakTitle = title;
    dispatch_async(dispatch_get_main_queue(), ^{
        UITableView *table = weakList;
        UITableViewCell *target = weakCell;
        SGRSavedInTopBar *bar = objc_getAssociatedObject(containerFor(table), &kTopBarKey);
        if (!table.window || bar.selection != selection || objc_getAssociatedObject(target, &kPendingTapKey) != tap) return;
        objc_setAssociatedObject(target, &kPendingTapKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSIndexPath *path = [table indexPathForCell:target];
        BOOL updated = NO;
        if (path && readCellSelection(target, &updated) && updated != saved) {
            id current = rowIdentity(table, path);
            if (identity && [current isEqual:identity]) [selection record:identity saved:updated];
            else if (!current) tap(selection, rowGroup(weakRow, weakTitle), updated);
        }
        SGRThemePalette *palette = paletteFor(table);
        UIUserInterfaceStyle style = effectiveStyleFor(table, palette);
        syncDone(bar, inkFor(table, palette, style), style, palette);
    });
}

static void styleCellInList(UITableViewCell *cell, UITableView *list, SGRSavedInInk ink, UIUserInterfaceStyle style,
                            CGFloat thickness, SGRSavedInSelection *selection, BOOL toggle) {
    SGRClearCellPaint(cell);
    NSSet<NSString *> *rows = rowIdentifiers();
    UIView *row = SGFindRemembered(cell, &kRowKey, ^BOOL(UIView *v) {
        NSString *identifier = v.accessibilityIdentifier;
        return identifier && [rows containsObject:identifier];
    });
    UILabel *title = row ? styleRow(row, ink, style) : nil;
    NSIndexPath *path = [list indexPathForCell:cell];
    BOOL between = path && path.row + 1 < [list numberOfRowsInSection:path.section];
    placeLine(cell, &kRowLineKey, between ? rowLineFrame(cell, title, thickness) : CGRectNull, ink.hairline);
    BOOL saved = NO;
    if (selection && path && row && readCellSelection(cell, &saved)) {
        id<NSCopying> identity = rowIdentity(list, path);
        if (toggle) recordTap(cell, list, row, title, selection, identity, saved);
        else if (identity) [selection record:identity saved:saved];
        else if (saved) {
            NSArray *group = rowGroup(row, title);
            SGRSavedInTap tap = objc_getAssociatedObject(cell, &kPendingTapKey);
            if (tap) tap(selection, group, saved);
            if (group) [selection observeCheckedGroup:group];
        }
    }
}

static void styleCircleGlass(UIButton *button, const void *glassKey, BOOL accentTinted,
                             SGRSavedInInk ink, UIUserInterfaceStyle style, SGRThemePalette *palette) {
    UIView *shape = SGRGlassInside(button, glassKey, SGRGlassCircleSize);
    if (!shape) return;
    if (shape.overrideUserInterfaceStyle != style) shape.overrideUserInterfaceStyle = style;
    BOOL solid = SGRReduceTransparency() || SGOptimizedModeActive();
    BOOL legacy = SGBelowiOS26();
    BOOL solidShape = solid || ![shape isKindOfClass:UIVisualEffectView.class];
    SGRSavedInGlassState *state = objc_getAssociatedObject(shape, &kCircleStateKey);
    BOOL effectMissing = !solidShape && [shape isKindOfClass:UIVisualEffectView.class] && ((UIVisualEffectView *)shape).effect == nil;
    BOOL changed = !state || state.solid != solid || state.accent != accentTinted || state.legacy != legacy ||
                   state.style != style || state.palette != palette || effectMissing ||
                   (accentTinted && ![state.accentColor isEqual:ink.accent]);
    if (changed) {
        if (!state) {
            state = [SGRSavedInGlassState new];
            objc_setAssociatedObject(shape, &kCircleStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        state.solid = solid;
        state.accent = accentTinted;
        state.legacy = legacy;
        state.style = style;
        state.accentColor = ink.accent;
        state.palette = palette;
    }
    if (solidShape) {
        if ([shape isKindOfClass:UIVisualEffectView.class]) {
            UIVisualEffectView *ev = (UIVisualEffectView *)shape;
            if (ev.effect) ev.effect = nil;
            if (ev.contentView.backgroundColor && ![ev.contentView.backgroundColor isEqual:UIColor.clearColor]) {
                ev.contentView.backgroundColor = UIColor.clearColor;
            }
        }
        // SGRGlassInside rewrites solid shapes to SGRSolidGlassFill() on every call; always re-assert the intended fill.
        UIColor *fill = accentTinted ? ink.accent
                      : palette ? (palette.card ?: palette.glass)
                      : (style == UIUserInterfaceStyleLight ? [UIColor colorWithWhite:0 alpha:0.08] : SGRSolidGlassFill());
        if (![shape.backgroundColor isEqual:fill]) shape.backgroundColor = fill;
        if (shape.layer.cornerRadius != SGRGlassCircleSize / 2) shape.layer.cornerRadius = SGRGlassCircleSize / 2;
        if (![shape.layer.cornerCurve isEqualToString:kCACornerCurveContinuous]) shape.layer.cornerCurve = kCACornerCurveContinuous;
        if (!shape.clipsToBounds) shape.clipsToBounds = YES;
    } else if (changed) {
        UIVisualEffectView *ev = (UIVisualEffectView *)shape;
        ev.backgroundColor = UIColor.clearColor;
        if (!legacy) {
            UIVisualEffect *fx = SGRGlassEffect();
            BOOL isNativeGlass = NO;
            if (@available(iOS 26.0, *)) {
                if ([fx isKindOfClass:UIGlassEffect.class]) {
                    isNativeGlass = YES;
                    UIGlassEffect *glass = (UIGlassEffect *)fx;
                    if (accentTinted) {
                        glass.tintColor = [ink.accent colorWithAlphaComponent:kAccentGlassTintAlpha];
                    } else if (palette && palette.glass) {
                        glass.tintColor = [palette.glass colorWithAlphaComponent:style == UIUserInterfaceStyleLight ? 0.40 : 0.30];
                    }
                }
            }
            if (isNativeGlass) {
                ev.effect = fx;
                ev.contentView.backgroundColor = UIColor.clearColor;
                SGShapeGlass(ev, SGRGlassCircleSize / 2, YES);
            } else {
                ev.effect = fx ?: [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                                   ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                ev.contentView.backgroundColor = accentTinted ? [ink.accent colorWithAlphaComponent:kAccentBlurTintAlpha]
                                               : (palette.glass ? [palette.glass colorWithAlphaComponent:0.45] : UIColor.clearColor);
                SGShapeGlass(ev, SGRGlassCircleSize / 2, YES);
            }
        } else {
            if (accentTinted) {
                ev.effect = [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                             ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                ev.contentView.backgroundColor = [ink.accent colorWithAlphaComponent:kAccentBlurTintAlpha];
            } else if (palette) {
                SGRThemeGlass(ev, palette);
            } else {
                ev.effect = [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                             ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                ev.contentView.backgroundColor = UIColor.clearColor;
            }
            ev.layer.cornerRadius = SGRGlassCircleSize / 2;
            ev.layer.cornerCurve = kCACornerCurveContinuous;
            ev.clipsToBounds = YES;
        }
    }
    UIColor *glyphInk = accentTinted ? contrastInkFor(ink.accent) : ink.primary;
    if (![button.tintColor isEqual:glyphInk]) button.tintColor = glyphInk;
}

static void styleSearchPill(UIView *pill, SGRSavedInInk ink, UIUserInterfaceStyle style, SGRThemePalette *palette) {
    if (!pill || CGRectIsEmpty(pill.bounds)) return;
    if (pill.backgroundColor && ![pill.backgroundColor isEqual:UIColor.clearColor]) pill.backgroundColor = UIColor.clearColor;
    if (pill.opaque) pill.opaque = NO;
    if (pill.overrideUserInterfaceStyle != style) pill.overrideUserInterfaceStyle = style;

    if ([pill isKindOfClass:UITextField.class]) {
        UITextField *field = (UITextField *)pill;
        if (field.borderStyle != UITextBorderStyleNone) field.borderStyle = UITextBorderStyleNone;
        if (![field.textColor isEqual:ink.primary]) field.textColor = ink.primary;
        if (![field.tintColor isEqual:ink.accent]) field.tintColor = ink.accent;
        UIKeyboardAppearance wantKb = style == UIUserInterfaceStyleLight ? UIKeyboardAppearanceLight : UIKeyboardAppearanceDark;
        if (field.keyboardAppearance != wantKb) field.keyboardAppearance = wantKb;
        NSString *placeholderText = field.attributedPlaceholder.string ?: field.placeholder;
        if (placeholderText.length) {
            UIColor *currentColor = field.attributedPlaceholder.length
                ? [field.attributedPlaceholder attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] : nil;
            if (![currentColor isEqual:ink.secondary]) {
                field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:placeholderText
                                                                              attributes:@{NSForegroundColorAttributeName: ink.secondary}];
            }
        }
        for (UIView *sub in field.subviews) {
            if (SGClassNamed(sub.class, @"SearchFieldBackgroundView")) {
                sub.hidden = YES;
                sub.alpha = 0;
            }
        }
    }

    UIVisualEffectView *glass = objc_getAssociatedObject(pill, &kSearchGlassKey);
    if (!glass) {
        glass = [[UIVisualEffectView alloc] initWithFrame:pill.bounds];
        glass.accessibilityIdentifier = kSearchGlassIdentifier;
        glass.userInteractionEnabled = NO;
        glass.accessibilityElementsHidden = YES;
        glass.layer.zPosition = -1;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(pill, &kSearchGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (glass.superview != pill || pill.subviews.firstObject != glass) [pill insertSubview:glass atIndex:0];
    if (!CGRectEqualToRect(glass.frame, pill.bounds)) glass.frame = pill.bounds;
    CGFloat height = CGRectGetHeight(pill.bounds);
    CGFloat radius = height > 0 ? MIN(height / 2, kSearchMaxRadius) : kSearchMaxRadius;
    SGShapeGlass(glass, radius, height > 0 && height <= 44);
    if (glass.overrideUserInterfaceStyle != style) glass.overrideUserInterfaceStyle = style;

    BOOL solid = SGRReduceTransparency() || SGOptimizedModeActive();
    BOOL legacy = SGBelowiOS26();
    SGRSavedInGlassState *state = objc_getAssociatedObject(glass, &kCircleStateKey);
    BOOL changed = !state || state.solid != solid || state.legacy != legacy || state.style != style || state.palette != palette;
    if (changed) {
        if (!state) {
            state = [SGRSavedInGlassState new];
            objc_setAssociatedObject(glass, &kCircleStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        state.solid = solid;
        state.legacy = legacy;
        state.style = style;
        state.palette = palette;
        if (solid) {
            glass.effect = nil;
            glass.backgroundColor = palette ? (palette.card ?: palette.glass)
                                  : (style == UIUserInterfaceStyleLight ? [UIColor colorWithWhite:0.88 alpha:1] : [UIColor colorWithWhite:0.20 alpha:1]);
            glass.contentView.backgroundColor = UIColor.clearColor;
        } else if (!legacy) {
            UIVisualEffect *fx = SGRGlassEffect();
            BOOL isNativeGlass = NO;
            if (@available(iOS 26.0, *)) {
                if ([fx isKindOfClass:UIGlassEffect.class]) {
                    isNativeGlass = YES;
                    UIGlassEffect *g = (UIGlassEffect *)fx;
                    g.interactive = NO;
                    if (palette && palette.glass) g.tintColor = [palette.glass colorWithAlphaComponent:0.35];
                }
            }
            glass.backgroundColor = UIColor.clearColor;
            if (isNativeGlass) {
                glass.effect = fx;
                glass.contentView.backgroundColor = UIColor.clearColor;
            } else {
                glass.effect = fx ?: [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                                      ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                glass.contentView.backgroundColor = palette.glass ? [palette.glass colorWithAlphaComponent:0.40]
                                                  : [UIColor colorWithWhite:style == UIUserInterfaceStyleLight ? 0 : 1 alpha:0.06];
            }
        } else {
            glass.backgroundColor = UIColor.clearColor;
            glass.effect = [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                            ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
            glass.contentView.backgroundColor = palette.glass ? [palette.glass colorWithAlphaComponent:0.45]
                                              : [UIColor colorWithWhite:style == UIUserInterfaceStyleLight ? 0 : 1 alpha:0.08];
        }
    }

    if (![pill isKindOfClass:UITextField.class]) {
        Class iconClass = objc_getClass("SPTEncoreIconView");
        SGForEachView(pill, ^(UIView *v) {
            if (v == pill || v == glass || [v isDescendantOfView:glass]) return;
            if ([v isKindOfClass:UILabel.class]) {
                dress((UILabel *)v, cappedFont(UIFontTextStyleBody, UIFontWeightRegular), ink.secondary);
            } else if ((iconClass && [v isKindOfClass:iconClass]) || [v isKindOfClass:UIImageView.class]) {
                tintEncoreIcon(v, ink.secondary);
            }
        });
    }
}

static void styleSearchBars(UIView *root, SGRSavedInInk ink, UIUserInterfaceStyle style, SGRThemePalette *palette) {
    if (!root) return;
    SGForEachView(root, ^(UIView *v) {
        if (v.hidden || v.alpha < kShownAlpha) return;
        if ([v.accessibilityIdentifier isEqualToString:kSearchFieldIdentifier]) {
            styleSearchPill(v, ink, style, palette);
        } else if ([v isKindOfClass:UISearchBar.class]) {
            UISearchBar *bar = (UISearchBar *)v;
            bar.backgroundColor = UIColor.clearColor;
            bar.barTintColor = UIColor.clearColor;
            if (!bar.backgroundImage) bar.backgroundImage = [UIImage new];
            bar.searchBarStyle = UISearchBarStyleMinimal;
            bar.overrideUserInterfaceStyle = style;
            styleSearchPill(bar.searchTextField, ink, style, palette);
        } else if ([v isKindOfClass:UITextField.class]) {
            for (UIView *p = v.superview; p && p != root; p = p.superview) {
                if ([p isKindOfClass:UISearchBar.class] || [p.accessibilityIdentifier isEqualToString:kSearchFieldIdentifier]) return;
            }
            styleSearchPill(v, ink, style, palette);
        }
    });
}

static BOOL sg_hidingDoneHost = NO;

static void keepDoneHostHidden(UIView *doneHost) {
    if (!doneHost || sg_hidingDoneHost) return;
    sg_hidingDoneHost = YES;
    if (doneHost.backgroundColor && ![doneHost.backgroundColor isEqual:UIColor.clearColor]) doneHost.backgroundColor = UIColor.clearColor;
    if (doneHost.opaque) doneHost.opaque = NO;
    if ([doneHost.layer isKindOfClass:CAGradientLayer.class]) {
        CAGradientLayer *gradient = (CAGradientLayer *)doneHost.layer;
        if (gradient.colors.count) gradient.colors = nil;
    }
    for (CALayer *layer in doneHost.layer.sublayers) {
        if ([layer isKindOfClass:CAGradientLayer.class] && !layer.hidden) layer.hidden = YES;
    }
    // Suppress holds alpha=0 across Spotify's Swift setAlpha: mutations on row toggles; ConcealView masks the layer.
    SGRSuppress(doneHost);
    SGRConcealView(doneHost);
    if (![doneHost.superview isKindOfClass:UIStackView.class] && !doneHost.hidden) doneHost.hidden = YES;
    sg_hidingDoneHost = NO;
}

static UIControl *hideDoneButtonView(UIView *sheet, UITableView *list) {
    Class doneCls = atpDoneViewClass();
    UIView *doneHost = SGFindRemembered(sheet, &kDoneHostKey, ^BOOL(UIView *v) {
        return (doneCls && [v isKindOfClass:doneCls]) || SGClassEndsWith(v.class, @"ATPDoneButtonView");
    });
    UIView *doneView = SGRFindByIdentifier(doneHost ?: sheet, kDoneButtonIdentifier, &kDoneButtonKey);
    UIControl *doneControl = [doneView isKindOfClass:UIControl.class] ? (UIControl *)doneView : SGFirstControlIn(doneView);
    if (doneHost) {
        keepDoneHostHidden(doneHost);
        if (!objc_getAssociatedObject(doneHost, &kDoneObservedKey)) {
            objc_setAssociatedObject(doneHost, &kDoneObservedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak UIView *weakHost = doneHost;
            SGRObserveVisibility(doneHost, ^{
                UIView *host = weakHost;
                if (host && (host.alpha > 0 || !host.hidden || host.userInteractionEnabled || !host.layer.hidden)) {
                    keepDoneHostHidden(host);
                }
            });
        }
        if (list) {
            UIEdgeInsets insets = list.contentInset;
            if (insets.bottom > SGRSideMargin) {
                insets.bottom = SGRSideMargin;
                list.contentInset = insets;
            }
            UIEdgeInsets scrollInsets = list.verticalScrollIndicatorInsets;
            if (scrollInsets.bottom > 0) {
                scrollInsets.bottom = 0;
                list.verticalScrollIndicatorInsets = scrollInsets;
            }
            UIView *footer = list.tableFooterView;
            if (footer && !footer.subviews.count && CGRectGetHeight(footer.frame) > SGRSideMargin) {
                CGRect footerFrame = footer.frame;
                footerFrame.size.height = SGRSideMargin;
                footer.frame = footerFrame;
                list.tableFooterView = footer;
            }
            CGFloat sheetHeight = CGRectGetHeight(sheet.bounds);
            if (sheetHeight > 0 && CGRectGetMinY(doneHost.frame) >= CGRectGetMaxY(list.frame) - 2 &&
                CGRectGetMaxY(list.frame) < sheetHeight - 1) {
                CGRect listFrame = list.frame;
                listFrame.size.height = MAX(0, sheetHeight - CGRectGetMinY(listFrame));
                list.frame = listFrame;
            }
        }
    }
    return doneControl;
}

static SGRSavedInTopBar *topBarFor(UIView *container) {
    SGRSavedInTopBar *bar = objc_getAssociatedObject(container, &kTopBarKey);
    if (bar) return bar;
    bar = [SGRSavedInTopBar new];
    bar.container = container;

    UIImageSymbolConfiguration *closeConfig = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.accessibilityIdentifier = kTopCloseIdentifier;
    close.accessibilityTraits = UIAccessibilityTraitButton;
    [close setImage:[[UIImage systemImageNamed:@"xmark" withConfiguration:closeConfig] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]
           forState:UIControlStateNormal];
    [close addTarget:bar action:@selector(closeTapped:) forControlEvents:UIControlEventTouchUpInside];
    bar.closeButton = close;

    UIImageSymbolConfiguration *doneConfig = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold];
    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    done.accessibilityIdentifier = kTopDoneIdentifier;
    done.accessibilityTraits = UIAccessibilityTraitButton;
    [done setImage:[[UIImage systemImageNamed:@"checkmark" withConfiguration:doneConfig] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]
          forState:UIControlStateNormal];
    [done addTarget:bar action:@selector(doneTapped:) forControlEvents:UIControlEventTouchUpInside];
    bar.doneButton = done;

    UILabel *title = [UILabel new];
    title.accessibilityIdentifier = kTopTitleIdentifier;
    title.textAlignment = NSTextAlignmentCenter;
    title.numberOfLines = 1;
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    title.adjustsFontSizeToFitWidth = YES;
    title.minimumScaleFactor = 0.8;
    title.userInteractionEnabled = NO;
    title.isAccessibilityElement = YES;
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    bar.titleLabel = title;

    objc_setAssociatedObject(container, &kTopBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return bar;
}

static UILabel *headerTitleSourceIn(UIView *header) {
    if (!header) return nil;
    UILabel *remembered = objc_getAssociatedObject(header, &kHeaderTitleSourceKey);
    if (remembered && [remembered isDescendantOfView:header]) return remembered;
    UILabel *found = (UILabel *)SGFirstView(header, ^BOOL(UIView *v) { return shownLabel(v, header); });
    if (found) objc_setAssociatedObject(header, &kHeaderTitleSourceKey, found, OBJC_ASSOCIATION_ASSIGN);
    return found;
}

static NSString *accessibilityLabelFrom(UIView *source, NSString *fallback) {
    NSString *explicit = source.accessibilityLabel;
    if (explicit.length) return explicit;
    NSString *text = SGRFirstLabelText(source);
    return text.length ? text : fallback;
}

static void syncDone(SGRSavedInTopBar *bar, SGRSavedInInk ink, UIUserInterfaceStyle style, SGRThemePalette *palette) {
    UIControl *primaryDone = bar.doneBottomSource ?: bar.doneTopSource;
    NSString *doneLabel = accessibilityLabelFrom(primaryDone, SGL(@"common.done", @"Done"));
    if (![bar.doneButton.accessibilityLabel isEqualToString:doneLabel]) bar.doneButton.accessibilityLabel = doneLabel;
    BOOL doneEnabled = !primaryDone || SGRSourceEnabled(primaryDone);
    bar.doneButton.enabled = doneEnabled;
    bar.doneButton.alpha = doneEnabled ? 1.0 : 0.5;
    styleCircleGlass(bar.doneButton, &kTopDoneGlassKey, doneEnabled && bar.selection.active, ink, style, palette);
}

static void syncTopBarState(SGRSavedInTopBar *bar, UIView *mainView,
                            SGRSavedInInk ink, UIUserInterfaceStyle style, SGRThemePalette *palette) {
    if (!bar) return;

    UIView *header = mainView ? SGRFindByIdentifier(mainView, kHeaderIdentifier, &kHeaderKey) : nil;
    UILabel *sourceTitle = headerTitleSourceIn(header);
    if (sourceTitle) {
        bar.titleSource = sourceTitle;
        NSString *liveText = sourceTitle.text.length ? sourceTitle.text : sourceTitle.attributedText.string;
        if (liveText.length && ![bar.titleLabel.text isEqualToString:liveText]) bar.titleLabel.text = liveText;
        if (!objc_getAssociatedObject(sourceTitle, &kHeaderTitleSyncedKey)) {
            objc_setAssociatedObject(sourceTitle, &kHeaderTitleSyncedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak SGRSavedInTopBar *weakBar = bar;
            SGRObserveText(sourceTitle, ^(UILabel *updated) {
                SGRSavedInTopBar *strongBar = weakBar;
                if (!strongBar) return;
                NSString *next = updated.text.length ? updated.text : updated.attributedText.string;
                if (next.length && ![strongBar.titleLabel.text isEqualToString:next]) strongBar.titleLabel.text = next;
                SGRVanish(updated);
                if (updated.superview && SGClassIs(updated.superview.class, @"SPTEncoreLabel")) SGRVanish(updated.superview);
            });
        }
        SGRVanish(sourceTitle);
        if (sourceTitle.superview && SGClassIs(sourceTitle.superview.class, @"SPTEncoreLabel")) SGRVanish(sourceTitle.superview);
    }

    UIFont *titleFont = cappedFont(UIFontTextStyleHeadline, UIFontWeightBold);
    if (![bar.titleLabel.font isEqual:titleFont]) bar.titleLabel.font = titleFont;
    if (![bar.titleLabel.textColor isEqual:ink.primary]) bar.titleLabel.textColor = ink.primary;
    bar.titleLabel.hidden = bar.titleLabel.text.length == 0;

    NSString *closeLabel = accessibilityLabelFrom(bar.cancelSource, SGL(@"common.close", @"Close"));
    if (![bar.closeButton.accessibilityLabel isEqualToString:closeLabel]) bar.closeButton.accessibilityLabel = closeLabel;

    styleCircleGlass(bar.closeButton, &kTopCloseGlassKey, NO, ink, style, palette);
    syncDone(bar, ink, style, palette);
}

static CGFloat measuredActionWidth(UIView *control, CGFloat maxWidth) {
    if (!control || maxWidth <= 0) return 0;
    UILabel *lbl = firstButtonLabel(control);
    CGFloat textW = 0;
    if (lbl) {
        CGSize fit = [lbl sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
        textW = ceil(fit.width);
    }
    CGFloat iconW = 0;
    Class iconClass = objc_getClass("SPTEncoreIconView");
    UIView *icon = SGFirstView(control, ^BOOL(UIView *v) {
        if (v == control || v.hidden || v.alpha < kShownAlpha) return NO;
        return (iconClass && [v isKindOfClass:iconClass]) || [v isKindOfClass:UIImageView.class];
    });
    if (icon) iconW = ceil(CGRectGetWidth(icon.bounds)) + 6;
    CGFloat contentW = textW + iconW + (textW > 0 ? 4 : 0);
    if ([control isKindOfClass:UIButton.class]) {
        CGFloat btnFit = ceil([control sizeThatFits:CGSizeMake(maxWidth, CGFLOAT_MAX)].width);
        contentW = MAX(contentW, btnFit);
    }
    if (contentW <= 0) contentW = CGRectGetWidth(control.bounds);
    return MIN(maxWidth, MAX(MIN(kActionMinWidth, maxWidth), contentW));
}

static void layoutControlInternals(UIView *control, BOOL rtl) {
    if (!control || [control isKindOfClass:UIButton.class]) return;
    CGRect bounds = control.bounds;
    CGFloat w = CGRectGetWidth(bounds), h = CGRectGetHeight(bounds);
    UILabel *lbl = firstButtonLabel(control);
    UIView *labelHost = lbl;
    if (lbl.superview && lbl.superview != control && SGClassIs(lbl.superview.class, @"SPTEncoreLabel")) {
        labelHost = lbl.superview;
    }
    Class iconClass = objc_getClass("SPTEncoreIconView");
    UIView *icon = SGFirstView(control, ^BOOL(UIView *v) {
        if (v == control || v.hidden || v.alpha < kShownAlpha) return NO;
        return (iconClass && [v isKindOfClass:iconClass]) || [v isKindOfClass:UIImageView.class];
    });
    if (icon && icon.superview == control && icon.translatesAutoresizingMaskIntoConstraints) {
        CGFloat iw = CGRectGetWidth(icon.bounds), ih = CGRectGetHeight(icon.bounds);
        CGFloat ix = rtl ? MAX(0, w - iw) : 0;
        CGFloat iy = round((h - ih) / 2);
        CGRect iconFrame = CGRectMake(ix, iy, iw, ih);
        if (!CGRectEqualToRect(icon.frame, iconFrame)) icon.frame = iconFrame;
    }
    if (labelHost && labelHost.superview == control && labelHost.translatesAutoresizingMaskIntoConstraints) {
        CGFloat iconSpan = (icon && icon.superview == control) ? (CGRectGetWidth(icon.bounds) + 4) : 0;
        CGFloat lx = rtl ? 0 : iconSpan;
        CGFloat lw = MAX(0, w - iconSpan);
        CGRect lf = CGRectMake(lx, 0, lw, h);
        if (!CGRectEqualToRect(labelHost.frame, lf)) labelHost.frame = lf;
    }
    if (lbl) {
        if (lbl.numberOfLines != 1) lbl.numberOfLines = 1;
        if (lbl.lineBreakMode != NSLineBreakByTruncatingTail) lbl.lineBreakMode = NSLineBreakByTruncatingTail;
        NSTextAlignment align = icon ? (rtl ? NSTextAlignmentRight : NSTextAlignmentLeft)
                                     : (rtl ? NSTextAlignmentLeft : NSTextAlignmentRight);
        if (lbl.textAlignment != align) lbl.textAlignment = align;
    }
}

static void styleActionControl(UIView *control, SGRSavedInInk ink) {
    if (!control) return;
    dress(firstButtonLabel(control), cappedFont(UIFontTextStyleSubheadline, UIFontWeightSemibold), ink.accent);
    if (![control.tintColor isEqual:ink.accent]) control.tintColor = ink.accent;
    Class iconClass = objc_getClass("SPTEncoreIconView");
    if (iconClass) {
        SGForEachView(control, ^(UIView *v) {
            if ([v isKindOfClass:iconClass]) tintEncoreIcon(v, ink.accent);
        });
    }
}

static void placeActionControl(UIView *control, CGRect rectInContainer, UIView *container, BOOL rtl) {
    if (!control || !control.superview) return;
    CGRect target = [container convertRect:rectInContainer toView:control.superview];
    target = CGRectMake(round(target.origin.x), round(target.origin.y), round(target.size.width), round(target.size.height));
    if (!CGRectEqualToRect(control.frame, target)) {
        control.frame = target;
        [control layoutIfNeeded];
    }
    layoutControlInternals(control, rtl);
}

static void bringOwnedTopBarToFront(UIView *container, SGRSavedInTopBar *bar) {
    for (UIView *owned in @[bar.titleLabel, bar.closeButton, bar.doneButton]) {
        if (owned.superview != container) [container addSubview:owned];
        else [container bringSubviewToFront:owned];
    }
}

static UIButton *ensureNewPlaylistProxy(SGRSavedInTopBar *bar, UIView *container, SGRSavedInInk ink, BOOL rtl) {
    UIButton *proxy = bar.createPlaylistProxy;
    if (!proxy) {
        proxy = [UIButton buttonWithType:UIButtonTypeSystem];
        proxy.accessibilityIdentifier = kTopNewPlaylistProxyIdentifier;
        proxy.accessibilityTraits = UIAccessibilityTraitButton;
        proxy.titleLabel.numberOfLines = 1;
        proxy.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [proxy addTarget:bar action:@selector(createPlaylistTapped:) forControlEvents:UIControlEventTouchUpInside];
        bar.createPlaylistProxy = proxy;
    }
    UILabel *srcLabel = firstButtonLabel(bar.topNewPlaylistSource);
    NSString *title = srcLabel.text.length ? srcLabel.text : srcLabel.attributedText.string;
    if (!title.length) title = accessibilityLabelFrom(bar.topNewPlaylistSource, @"");
    if (title.length && ![[proxy titleForState:UIControlStateNormal] isEqualToString:title]) {
        [proxy setTitle:title forState:UIControlStateNormal];
    }
    UIFont *font = cappedFont(UIFontTextStyleSubheadline, UIFontWeightSemibold);
    if (![proxy.titleLabel.font isEqual:font]) proxy.titleLabel.font = font;
    if (![[proxy titleColorForState:UIControlStateNormal] isEqual:ink.accent]) {
        [proxy setTitleColor:ink.accent forState:UIControlStateNormal];
    }
    if (![proxy.tintColor isEqual:ink.accent]) proxy.tintColor = ink.accent;
    UIControlContentHorizontalAlignment align = rtl ? UIControlContentHorizontalAlignmentLeft : UIControlContentHorizontalAlignmentRight;
    if (proxy.contentHorizontalAlignment != align) proxy.contentHorizontalAlignment = align;
    NSString *a11y = accessibilityLabelFrom(bar.topNewPlaylistSource, title);
    if (a11y.length && ![proxy.accessibilityLabel isEqualToString:a11y]) proxy.accessibilityLabel = a11y;
    proxy.enabled = SGRSourceEnabled(bar.topNewPlaylistSource);
    proxy.hidden = NO;
    if (proxy.superview != container) [container addSubview:proxy];
    else [container bringSubviewToFront:proxy];
    return proxy;
}

static UIView *siblingSearchHostIn(UIView *mainView, UIView *header, UITableView *list) {
    if (!mainView) return nil;
    UIView *searchView = SGFirstView(mainView, ^BOOL(UIView *v) {
        if (v == mainView || v.hidden || v.alpha < kShownAlpha) return NO;
        if (list && (v == list || [v isDescendantOfView:list])) return NO;
        if (header && (v == header || [v isDescendantOfView:header])) return NO;
        return [v.accessibilityIdentifier isEqualToString:kSearchFieldIdentifier] ||
               [v isKindOfClass:UISearchBar.class] ||
               [v isKindOfClass:UITextField.class];
    });
    if (!searchView) return nil;
    UIView *host = searchView;
    while (host.superview && host.superview != mainView &&
           (!header || ![header isDescendantOfView:host.superview]) &&
           (!list || ![list isDescendantOfView:host.superview])) {
        host = host.superview;
    }
    return host;
}

static CGRect headerRestingRectInContainer(UIView *header, UITableView *list, UIView *container) {
    if (!header || !container) return CGRectNull;
    if (list && [header isDescendantOfView:list] && list.superview) {
        CGRect inList = [header convertRect:header.bounds toView:list];
        CGRect listRect = [list.superview convertRect:list.frame toView:container];
        BOOL inTableHeader = list.tableHeaderView && [header isDescendantOfView:list.tableHeaderView];
        CGFloat headerContentY = inTableHeader ? CGRectGetMinY(inList) : 0;
        CGFloat restingOffsetY = -list.adjustedContentInset.top;
        return CGRectMake(CGRectGetMinX(listRect) + CGRectGetMinX(inList),
                          CGRectGetMinY(listRect) + headerContentY - restingOffsetY,
                          CGRectGetWidth(inList),
                          CGRectGetHeight(inList));
    }
    return [header convertRect:header.bounds toView:container];
}

static void layoutActionPair(UIView *activeNew, UIView *activeManage, CGFloat rowY, CGFloat rowH,
                             CGFloat width, UIView *container, UIView *mainView,
                             SGRSavedInTopBar *bar, SGRSavedInInk ink, BOOL rtl) {
    if (!activeNew && !activeManage) return;
    CGFloat availWidth = MAX(0, width - 2 * SGRSideMargin);
    CGFloat newW = 0, manageW = 0;

    if (activeNew && activeManage) {
        CGFloat newDesired = measuredActionWidth(activeNew, availWidth);
        CGFloat manageDesired = measuredActionWidth(activeManage, availWidth);
        CGFloat maxManageW = MIN(manageDesired, floor(MAX(0, availWidth - kActionButtonGap) * 0.45));
        CGFloat maxNewW = MAX(MIN(kActionMinWidth, availWidth), availWidth - kActionButtonGap - maxManageW);
        newW = MIN(newDesired, maxNewW);
        manageW = MIN(manageDesired, MAX(MIN(kActionMinWidth, availWidth), availWidth - kActionButtonGap - newW));
        if (newW + kActionButtonGap + manageW > availWidth) {
            newW = MAX(0, availWidth - kActionButtonGap - manageW);
        }
    } else if (activeNew) {
        newW = measuredActionWidth(activeNew, availWidth);
    } else {
        manageW = measuredActionWidth(activeManage, availWidth);
    }

    CGFloat manageX = rtl ? SGRSideMargin : (width - SGRSideMargin - manageW);
    CGFloat newX = activeManage
        ? (rtl ? (manageX + manageW + kActionButtonGap) : (manageX - kActionButtonGap - newW))
        : (rtl ? SGRSideMargin : (width - SGRSideMargin - newW));

    if (activeManage) {
        placeActionControl(activeManage, CGRectMake(manageX, rowY, manageW, rowH), container, rtl);
    }
    if (activeNew) {
        CGRect newRect = CGRectMake(newX, rowY, newW, rowH);
        if (activeNew == bar.topNewPlaylistSource) {
            UIView *srcSuper = bar.topNewPlaylistSource.superview;
            CGRect inSuper = srcSuper ? [container convertRect:newRect toView:srcSuper] : CGRectNull;
            BOOL fitsInSuper = srcSuper && CGRectContainsRect(CGRectInset(srcSuper.bounds, -1, -1), inSuper);
            if (fitsInSuper) {
                if (bar.createPlaylistProxy) bar.createPlaylistProxy.hidden = YES;
                bar.topNewPlaylistSource.alpha = 1;
                bar.topNewPlaylistSource.userInteractionEnabled = YES;
                bar.topNewPlaylistSource.accessibilityElementsHidden = NO;
                placeActionControl(bar.topNewPlaylistSource, newRect, container, rtl);
                UIView *topNewHost = bar.topNewPlaylistSource;
                while (topNewHost.superview && topNewHost.superview != container) topNewHost = topNewHost.superview;
                if (topNewHost.superview == container && topNewHost != mainView) {
                    [container bringSubviewToFront:topNewHost];
                }
            } else {
                SGRVanish(bar.topNewPlaylistSource);
                UIButton *proxy = ensureNewPlaylistProxy(bar, container, ink, rtl);
                CGRect pf = CGRectMake(round(newRect.origin.x), round(newRect.origin.y), round(newRect.size.width), round(newRect.size.height));
                if (!CGRectEqualToRect(proxy.frame, pf)) proxy.frame = pf;
            }
        } else {
            placeActionControl(activeNew, newRect, container, rtl);
        }
    }
}

@interface SGRSavedInListScrollState : NSObject
@property (nonatomic, weak) UIView *surfaceRoot;
@property (nonatomic, weak) UIPanGestureRecognizer *pan;
@property (nonatomic) NSUInteger generation;
@property (nonatomic) BOOL userInteracted;
@property (nonatomic) BOOL corrected;
@property (nonatomic) BOOL settled;
@property (nonatomic) BOOL settleArmed;
@end

@implementation SGRSavedInListScrollState
- (void)dealloc {
    [self.pan removeTarget:self action:@selector(panChanged:)];
}
- (void)panChanged:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged) {
        self.userInteracted = YES;
    }
}
@end

static void alignInitialListOffset(UITableView *list, UIView *surfaceRoot) {
    if (!list || !surfaceRoot) return;
    if (CGRectIsEmpty(list.bounds) || (list.visibleCells.count == 0 && list.contentSize.height <= 0)) return;
    SGRSavedInListScrollState *state = objc_getAssociatedObject(list, &kListPresentationKey);
    if (!state) {
        state = [SGRSavedInListScrollState new];
        state.pan = list.panGestureRecognizer;
        [list.panGestureRecognizer addTarget:state action:@selector(panChanged:)];
        objc_setAssociatedObject(list, &kListPresentationKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state.surfaceRoot != surfaceRoot) {
        state.surfaceRoot = surfaceRoot;
        state.generation++;
        state.userInteracted = NO;
        state.corrected = NO;
        state.settled = NO;
        state.settleArmed = NO;
    }
    if (list.isTracking || list.isDragging || list.isDecelerating) {
        state.userInteracted = YES;
        return;
    }
    if (state.userInteracted || state.corrected || state.settled) return;
    CGFloat restingY = -list.adjustedContentInset.top;
    if (list.contentOffset.y > restingY + 0.5 && list.contentOffset.y - restingY <= 120) {
        list.contentOffset = CGPointMake(list.contentOffset.x, restingY);
        state.corrected = YES;
        state.settled = YES;
        return;
    }
    if (!state.settleArmed) {
        state.settleArmed = YES;
        NSUInteger gen = state.generation;
        __weak SGRSavedInListScrollState *weakState = state;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRSavedInListScrollState *strong = weakState;
            if (strong && strong.generation == gen) strong.settled = YES;
        });
    }
}

static void layoutHeaderActions(UIView *container, UIView *mainView, UITableView *list,
                                SGRSavedInTopBar *bar, SGRSavedInInk ink, BOOL rtl) {
    if (!container || !bar || sg_layingOutActions) return;
    CGFloat width = CGRectGetWidth(container.bounds);
    if (width <= 0) return;
    sg_layingOutActions = YES;

    CGFloat topBarBottom = CGRectGetMaxY(bar.doneButton.frame);
    if (topBarBottom <= 0) topBarBottom = kTopBarDefaultY + SGRGlassCircleSize;
    CGFloat contentMinY = topBarBottom + kActionBarGap;

    UIView *header = mainView ? SGRFindByIdentifier(mainView, kHeaderIdentifier, &kHeaderKey) : nil;
    UIView *headerNew = mainView ? SGRFindByIdentifier(mainView, kHeaderNewPlaylistIdentifier, &kHeaderNewPlaylistKey) : nil;
    UIView *manage = mainView ? SGRFindByIdentifier(mainView, kManageDefaultsIdentifier, &kManageKey) : nil;
    UIView *rowNew = mainView ? SGRFindByIdentifier(mainView, kNewPlaylistRowIdentifier, &kNewRowKey) : nil;

    styleActionControl(headerNew, ink);
    styleActionControl(manage, ink);

    BOOL headerVisible = header && !header.hidden && header.alpha >= kShownAlpha;
    BOOL headerNewVisible = headerVisible && headerNew && !headerNew.hidden && headerNew.alpha >= kShownAlpha;
    BOOL rowNewVisible = rowNew && !rowNew.hidden && rowNew.alpha >= kShownAlpha;
    BOOL manageVisible = headerVisible && manage && !manage.hidden && manage.alpha >= kShownAlpha;
    BOOL hasInnerNewPlaylist = headerNewVisible || rowNewVisible;
    BOOL topNewVisible = bar.topNewPlaylistSource && !bar.topNewPlaylistSource.hidden && !hasInnerNewPlaylist;

    if (bar.topNewPlaylistSource) {
        if (!topNewVisible) {
            SGRVanish(bar.topNewPlaylistSource);
            if (bar.createPlaylistProxy) bar.createPlaylistProxy.hidden = YES;
        } else {
            styleActionControl(bar.topNewPlaylistSource, ink);
        }
    } else if (bar.createPlaylistProxy) {
        bar.createPlaylistProxy.hidden = YES;
    }

    BOOL headerInList = header && list && [header isDescendantOfView:list];
    UIView *headerHost = header;
    while (headerHost && headerHost.superview && mainView && headerHost.superview != mainView &&
           (!list || ![list isDescendantOfView:headerHost.superview])) {
        headerHost = headerHost.superview;
    }
    UIView *listHost = list;
    while (listHost && listHost.superview && mainView && listHost.superview != mainView &&
           (!headerHost || (headerHost.superview != listHost.superview && ![headerHost isDescendantOfView:listHost.superview]))) {
        listHost = listHost.superview;
    }
    UIView *searchHost = siblingSearchHostIn(mainView, header, list);

    BOOL topNewPlaced = NO;
    // 1. Stationary header (outside UITableView) carrying visible actions clears the circular top bar.
    if (header && !headerInList && (headerNewVisible || manageVisible)) {
        CGRect headerRect = [header convertRect:header.bounds toView:container];
        if (headerHost && headerHost.superview) {
            CGRect hf = headerHost.frame;
            BOOL needsY = CGRectGetMinY(headerRect) < contentMinY;
            BOOL needsH = hf.size.height < kActionMinHeight || (needsY && hf.size.height > kActionMaxHeaderHeight);
            if (needsY) hf.origin.y = round(hf.origin.y + (contentMinY - CGRectGetMinY(headerRect)));
            if (hf.size.height < kActionMinHeight) hf.size.height = kActionMinHeight;
            else if (needsY && hf.size.height > kActionMaxHeaderHeight) hf.size.height = kActionCompactHeight;
            if ((needsY || needsH) && !CGRectEqualToRect(headerHost.frame, hf)) {
                headerHost.frame = hf;
                if (header != headerHost && !CGRectEqualToRect(header.frame, headerHost.bounds)) {
                    header.frame = headerHost.bounds;
                }
                headerRect = [header convertRect:header.bounds toView:container];
            }
        }
        UIView *rowNewBtn = headerNewVisible ? headerNew : (topNewVisible ? bar.topNewPlaylistSource : nil);
        UIView *rowManageBtn = manageVisible ? manage : nil;
        CGFloat rowY = CGRectGetMinY(headerRect);
        CGFloat rowH = CGRectGetHeight(headerRect) > 0 ? CGRectGetHeight(headerRect) : kActionMinHeight;
        layoutActionPair(rowNewBtn, rowManageBtn, rowY, rowH, width, container, mainView, bar, ink, rtl);
        if (rowNewBtn == bar.topNewPlaylistSource) topNewPlaced = YES;
        contentMinY = MAX(contentMinY, MAX(CGRectGetMaxY(headerRect), rowY + rowH));
    }

    // 2. Standalone top-bar NewPlaylistButton (when not sharing a stationary header row).
    if (topNewVisible && !topNewPlaced) {
        CGFloat rowH = MAX(kActionMinHeight, MIN(kActionMaxHeaderHeight, CGRectGetHeight(bar.topNewPlaylistSource.bounds) ?: kActionCompactHeight));
        layoutActionPair(bar.topNewPlaylistSource, nil, contentMinY, rowH, width, container, mainView, bar, ink, rtl);
        contentMinY += rowH;
    }

    // 3. Optional sibling Search bar outside UITableView stacks cleanly below the header/action strip and above the list.
    if (searchHost && searchHost.superview) {
        CGRect searchInContainer = [searchHost convertRect:searchHost.bounds toView:container];
        if (CGRectGetMinY(searchInContainer) < contentMinY) {
            CGFloat shift = contentMinY - CGRectGetMinY(searchInContainer);
            CGRect sf = searchHost.frame;
            sf.origin.y = round(sf.origin.y + shift);
            if (!CGRectEqualToRect(searchHost.frame, sf)) searchHost.frame = sf;
            searchInContainer = [searchHost convertRect:searchHost.bounds toView:container];
        }
        contentMinY = MAX(contentMinY, CGRectGetMaxY(searchInContainer));
    }

    // 4. UITableView viewport starts at or below contentMinY, invariant to list.contentOffset.y.
    if (list && listHost && listHost.superview) {
        CGRect listRect = [listHost.superview convertRect:listHost.frame toView:container];
        CGFloat viewportTop = CGRectGetMinY(listRect);
        if (headerInList && (headerNewVisible || manageVisible)) {
            CGRect restingHeader = headerRestingRectInContainer(header, list, container);
            viewportTop = MIN(viewportTop, CGRectGetMinY(restingHeader));
        }
        if (viewportTop < contentMinY) {
            CGFloat shift = contentMinY - viewportTop;
            CGRect lf = listHost.frame;
            lf.origin.y = round(lf.origin.y + shift);
            lf.size.height = MAX(0, CGRectGetHeight(listHost.superview.bounds) - lf.origin.y);
            if (!CGRectEqualToRect(listHost.frame, lf)) listHost.frame = lf;
            if (!headerInList && list.contentInset.top > SGRSideMargin) {
                UIEdgeInsets insets = list.contentInset;
                insets.top = MAX(0, insets.top - MIN(insets.top - SGRSideMargin, shift));
                list.contentInset = insets;
            }
        }
        // Lay out controls embedded inside a scrolling in-list header using the header's live scrolled frame
        // so they remain anchored inside their header and scroll offscreen with it instead of pinning over rows.
        if (headerInList && (headerNewVisible || manageVisible)) {
            CGRect liveHeaderRect = [header convertRect:header.bounds toView:container];
            CGFloat rowY = CGRectGetMinY(liveHeaderRect);
            CGFloat rowH = CGRectGetHeight(liveHeaderRect) > 0 ? CGRectGetHeight(liveHeaderRect) : kActionMinHeight;
            layoutActionPair(headerNewVisible ? headerNew : nil, manageVisible ? manage : nil,
                             rowY, rowH, width, container, mainView, bar, ink, rtl);
        }
        alignInitialListOffset(list, SGRSheetAround(container) ?: container);
    }

    bringOwnedTopBarToFront(container, bar);
    sg_layingOutActions = NO;
}

static void layoutTopBar(UIView *container, UIView *mainView, UITableView *list) {
    CGFloat width = CGRectGetWidth(container.bounds);
    if (width <= 0) return;
    SGRSavedInTopBar *bar = topBarFor(container);
    if (bar.cancelSource && ![bar.cancelSource isDescendantOfView:container]) bar.cancelSource = nil;
    if (bar.doneTopSource && ![bar.doneTopSource isDescendantOfView:container]) bar.doneTopSource = nil;
    if (bar.topNewPlaylistSource && ![bar.topNewPlaylistSource isDescendantOfView:container]) bar.topNewPlaylistSource = nil;
    if (bar.doneBottomSource && (!mainView || ![bar.doneBottomSource isDescendantOfView:mainView])) bar.doneBottomSource = nil;

    CGFloat mid = width * 0.5;
    BOOL rtl = SGRRightToLeft(container);
    for (UIView *child in container.subviews) {
        if (child == mainView || (mainView && [child isDescendantOfView:mainView]) || isOwnedTopBarView(child) ||
            SGIsGlassSurface(child) || SGClassIs(child.class, @"SGRSurfacePlate")) continue;
        SGForEachView(child, ^(UIView *v) {
            if (![v isKindOfClass:UIControl.class]) return;
            UIControl *control = (UIControl *)v;
            NSString *identifier = control.accessibilityIdentifier;
            if ([identifier isEqualToString:kTopNewPlaylistIdentifier]) {
                bar.topNewPlaylistSource = control;
            } else if ([identifier isEqualToString:@"Encore.Button.Tertiary"] || SGClassEndsWith(control.class, @"8Tertiary")) {
                CGFloat centerX = CGRectGetMidX([control convertRect:control.bounds toView:container]);
                BOOL leading = rtl ? centerX >= mid : centerX < mid;
                if (leading) bar.cancelSource = control;
                else bar.doneTopSource = control;
            }
        });
    }

    if (bar.cancelSource) SGRVanish(bar.cancelSource);
    if (bar.doneTopSource) SGRVanish(bar.doneTopSource);

    CGFloat topBarY = kTopBarDefaultY;
    UIView *ref = bar.cancelSource ?: bar.doneTopSource;
    if (ref && !CGRectIsEmpty(ref.frame)) {
        CGFloat refMidY = CGRectGetMidY([ref convertRect:ref.bounds toView:container]);
        if (refMidY >= 22 && refMidY <= 52) topBarY = MAX(12, round(refMidY - SGRGlassCircleSize / 2));
    }
    UIView *header = mainView ? SGRFindByIdentifier(mainView, kHeaderIdentifier, &kHeaderKey) : nil;
    if (header && !header.hidden && header.alpha >= kShownAlpha && !CGRectIsEmpty(header.frame)) {
        CGFloat headerTopInContainer = CGRectGetMinY(headerRestingRectInContainer(header, list, container));
        if (headerTopInContainer >= SGRGlassCircleSize + 12 && topBarY + SGRGlassCircleSize > headerTopInContainer - kActionBarGap) {
            topBarY = MAX(8, headerTopInContainer - SGRGlassCircleSize - kActionBarGap);
        }
    }

    CGRect closeFrame = CGRectMake(rtl ? width - SGRSideMargin - SGRGlassCircleSize : SGRSideMargin,
                                   topBarY, SGRGlassCircleSize, SGRGlassCircleSize);
    CGRect doneFrame = CGRectMake(rtl ? SGRSideMargin : width - SGRSideMargin - SGRGlassCircleSize,
                                  topBarY, SGRGlassCircleSize, SGRGlassCircleSize);
    CGFloat titleInset = SGRSideMargin + SGRGlassCircleSize + kTopBarTitleGap;
    CGRect titleFrame = CGRectMake(titleInset, topBarY, MAX(0, width - 2 * titleInset), SGRGlassCircleSize);
    if (!CGRectEqualToRect(bar.closeButton.frame, closeFrame)) bar.closeButton.frame = closeFrame;
    if (!CGRectEqualToRect(bar.doneButton.frame, doneFrame)) bar.doneButton.frame = doneFrame;
    if (!CGRectEqualToRect(bar.titleLabel.frame, titleFrame)) bar.titleLabel.frame = titleFrame;

}

static void applyModernSheetSurface(UIView *surfaceRoot, UIUserInterfaceStyle style, SGRThemePalette *palette) {
    if (!surfaceRoot || CGRectIsEmpty(surfaceRoot.bounds)) return;
    CGFloat radius = surfaceRoot.layer.cornerRadius > 0 ? surfaceRoot.layer.cornerRadius : kDefaultSheetRadius;
    if (surfaceRoot.layer.cornerRadius != radius) surfaceRoot.layer.cornerRadius = radius;
    if (![surfaceRoot.layer.cornerCurve isEqualToString:kCACornerCurveContinuous]) surfaceRoot.layer.cornerCurve = kCACornerCurveContinuous;
    CACornerMask topCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    if (surfaceRoot.layer.maskedCorners != topCorners) surfaceRoot.layer.maskedCorners = topCorners;
    if (!surfaceRoot.clipsToBounds) surfaceRoot.clipsToBounds = YES;

    SGRSavedInGlassSurface *surface = objc_getAssociatedObject(surfaceRoot, &kSheetSurfaceKey);
    if (!surface) {
        surface = [[SGRSavedInGlassSurface alloc] initWithFrame:surfaceRoot.bounds];
        objc_setAssociatedObject(surfaceRoot, &kSheetSurfaceKey, surface, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (surface.superview != surfaceRoot || surfaceRoot.subviews.firstObject != surface) {
        [surfaceRoot insertSubview:surface atIndex:0];
    }

    BOOL solid = SGRReduceTransparency() || SGOptimizedModeActive();
    BOOL changed = !surface.configured || surface.solid != solid || surface.appearanceStyle != style || surface.palette != palette;
    if (changed) {
        surface.configured = YES;
        surface.solid = solid;
        surface.appearanceStyle = style;
        surface.palette = palette;
        surface.overrideUserInterfaceStyle = style;
        if (solid) {
            surface.effect = nil;
            UIColor *fill = palette ? (palette.glass ?: palette.card)
                          : (style == UIUserInterfaceStyleLight ? [UIColor colorWithWhite:0.95 alpha:1]
                                                                : [UIColor colorWithWhite:0.12 alpha:1]);
            surface.backgroundColor = fill;
            surface.contentView.backgroundColor = UIColor.clearColor;
        } else {
            surface.backgroundColor = UIColor.clearColor;
            UIVisualEffect *fx = SGRGlassEffect();
            BOOL isNativeGlass = NO;
            if (@available(iOS 26.0, *)) {
                if ([fx isKindOfClass:UIGlassEffect.class]) {
                    isNativeGlass = YES;
                    UIGlassEffect *glass = (UIGlassEffect *)fx;
                    glass.interactive = NO;
                    if (palette) {
                        UIColor *tint = palette.glass ?: palette.card;
                        if (tint) glass.tintColor = [tint colorWithAlphaComponent:style == UIUserInterfaceStyleLight ? 0.52 : 0.44];
                    }
                }
            }
            if (isNativeGlass) {
                surface.effect = fx;
                surface.contentView.backgroundColor = UIColor.clearColor;
            } else if (palette) {
                surface.effect = [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                                  ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                UIColor *tint = palette.glass ?: palette.card;
                surface.contentView.backgroundColor = tint ? [tint colorWithAlphaComponent:0.52] : UIColor.clearColor;
            } else {
                surface.effect = fx ?: [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                                        ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                surface.contentView.backgroundColor = UIColor.clearColor;
            }
        }
    }

    SGShapeGlass(surface, radius, NO);
    if (!surface.clipsToBounds) {
        CGRect extended = CGRectMake(0, 0, CGRectGetWidth(surfaceRoot.bounds), CGRectGetHeight(surfaceRoot.bounds) + radius);
        if (!CGRectEqualToRect(surface.frame, extended)) surface.frame = extended;
    } else {
        if (surface.layer.maskedCorners != topCorners) surface.layer.maskedCorners = topCorners;
        if (!CGRectEqualToRect(surface.frame, surfaceRoot.bounds)) surface.frame = surfaceRoot.bounds;
    }
}

static UIView *mainViewIn(UIView *container) {
    Class mainCls = atpMainViewClass();
    return SGFindRemembered(container, &kMainViewKey, ^BOOL(UIView *v) {
        return (mainCls && [v isKindOfClass:mainCls]) || SGClassEndsWith(v.class, @"ATPMainView");
    });
}

static UITableView *listIn(UIView *sheet) {
    UIView *table = SGRFindByIdentifier(sheet, kTableIdentifier, &kListKey) ?: SGTableIn(sheet, 4);
    return [table isKindOfClass:UITableView.class] ? (UITableView *)table : nil;
}

void SGRSavedInStyleContainer(UIView *container) {
    if (!container.window || sg_stylingContainer) return;
    sg_stylingContainer = YES;
    static NSMutableSet<NSString *> *logged;
    if (SGLogFirst(&logged, @"container")) SGLog(@"redesign saved in: styling container %@", NSStringFromClass(container.class));
    UIView *mainView = mainViewIn(container);
    UIView *sheet = SGRSheetAround(container);
    UIView *surfaceRoot = sheet ?: container;
    CGFloat width = CGRectGetWidth(surfaceRoot.bounds);

    SGRSavedInTopBar *existingBar = objc_getAssociatedObject(container, &kTopBarKey);
    if (existingBar && existingBar.lastSurfaceRoot != surfaceRoot) {
        existingBar.selection = [SGRSavedInSelection new];
        existingBar.lastSurfaceRoot = surfaceRoot;
    }

    SGRThemePalette *palette = paletteFor(container);
    UIUserInterfaceStyle style = effectiveStyleFor(container, palette);
    SGRSavedInInk ink = inkFor(container, palette, style);
    objc_setAssociatedObject(container, sel_registerName("sgr_savedInPalette"), palette, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(container, sel_registerName("sgr_savedInAccent"), ink.accent, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (surfaceRoot.overrideUserInterfaceStyle != style) {
        surfaceRoot.overrideUserInterfaceStyle = style;
        if (@available(iOS 17.0, *)) [surfaceRoot updateTraitsIfNeeded];
    }
    if (container != surfaceRoot && container.overrideUserInterfaceStyle != style) {
        container.overrideUserInterfaceStyle = style;
        if (@available(iOS 17.0, *)) [container updateTraitsIfNeeded];
    }
    // Strip opaque gray fills on sheet drop-shadow/clipping ancestors (UIDropShadowView -> _UIDropShadowClippingView -> sheet-view)
    // without touching UITransitionView or modal dimming views.
    for (UIView *ancestor = sheet.superview; ancestor && ![ancestor isKindOfClass:UIWindow.class]; ancestor = ancestor.superview) {
        if (SGClassNamed(ancestor.class, @"TransitionView") || SGClassNamed(ancestor.class, @"Dimming")) break;
        if (SGClassNamed(ancestor.class, @"DropShadow") && isSheetWash(ancestor)) {
            ancestor.backgroundColor = UIColor.clearColor;
            ancestor.opaque = NO;
        }
    }
    clearSheetWashes(surfaceRoot, mainView, width);

    if (SGBelowiOS26()) {
        UIView *modernSurface = objc_getAssociatedObject(surfaceRoot, &kSheetSurfaceKey);
        if (modernSurface) {
            [modernSurface removeFromSuperview];
            objc_setAssociatedObject(surfaceRoot, &kSheetSurfaceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (sheet) SGRSheetPaneSurface(sheet);
        else if (width > 0) SGRSurfaceIn(container, container.layer.cornerRadius ?: kDefaultSheetRadius);
        if (surfaceRoot.overrideUserInterfaceStyle != style) surfaceRoot.overrideUserInterfaceStyle = style;
    } else {
        applyModernSheetSurface(surfaceRoot, style, palette);
    }

    layoutTopBar(container, mainView, mainView ? listIn(mainView) : nil);
    SGRSavedInTopBar *bar = objc_getAssociatedObject(container, &kTopBarKey);
    if (bar && bar.lastSurfaceRoot != surfaceRoot) bar.lastSurfaceRoot = surfaceRoot;
    if (mainView) SGRSavedInStyleSheet(mainView);
    else if (bar) {
        layoutHeaderActions(container, nil, nil, bar, ink, SGRRightToLeft(container));
        syncTopBarState(bar, nil, ink, style, palette);
    }
    sg_stylingContainer = NO;
}

static void styleList(UITableView *list, UIView *sheet, SGRSavedInTopBar *bar, BOOL fromSheet);

void SGRSavedInStyleSheet(UIView *sheet) {
    if (!sheet.window) return;
    UIView *container = containerFor(sheet);
    SGRSavedInTopBar *bar = container ? objc_getAssociatedObject(container, &kTopBarKey) : nil;
    if (container && !bar && !sg_stylingContainer && container.window && CGRectGetWidth(container.bounds) > 0) {
        SGRSavedInStyleContainer(container);
        return;
    }
    static NSMutableSet<NSString *> *logged;
    if (SGLogFirst(&logged, @"sheet")) SGLog(@"redesign saved in: styling sheet %@", NSStringFromClass(sheet.class));
    if (isSheetWash(sheet)) {
        sheet.backgroundColor = UIColor.clearColor;
        sheet.opaque = NO;
    }
    SGRThemePalette *palette = paletteFor(sheet);
    UIUserInterfaceStyle style = effectiveStyleFor(sheet, palette);
    SGRSavedInInk ink = inkFor(sheet, palette, style);

    BOOL hasTopBar = bar != nil;
    UIView *header = SGRFindByIdentifier(sheet, kHeaderIdentifier, &kHeaderKey);
    if (!hasTopBar) {
        UILabel *title = headerTitleSourceIn(header);
        dress(title, cappedFont(UIFontTextStyleTitle3, UIFontWeightBold), ink.primary);
    }

    UITableView *list = listIn(sheet);
    clearSheetWashes(sheet, list, CGRectGetWidth(sheet.bounds));
    UIControl *doneBottom = hideDoneButtonView(sheet, list);
    if (hasTopBar) {
        if (doneBottom) bar.doneBottomSource = doneBottom;
        layoutHeaderActions(container, sheet, list, bar, ink, SGRRightToLeft(container));
    } else {
        styleActionControl(SGRFindByIdentifier(sheet, kHeaderNewPlaylistIdentifier, &kHeaderNewPlaylistKey), ink);
        styleActionControl(SGRFindByIdentifier(sheet, kManageDefaultsIdentifier, &kManageKey), ink);
    }
    styleSearchBars(sheet, ink, style, palette);
    UIView *row = SGRFindByIdentifier(sheet, kNewPlaylistRowIdentifier, &kNewRowKey);
    if (row) styleRow(row, ink, style);
    if (list) styleList(list, sheet, bar, YES);
    if (SGBelowiOS26()) SGRGlassIdentifiedControls(sheet, @[@"SavedInHeaderAddToPlaylist.back",
                                                            @"Components.Header.UI.Toolbar.ButtonContainer"]);
    syncTopBarState(bar, sheet, ink, style, palette);
}

void SGRSavedInStyleList(UITableView *list) {
    if (!list.window) return;
    UIView *container = containerFor(list);
    SGRSavedInTopBar *bar = container ? objc_getAssociatedObject(container, &kTopBarKey) : nil;
    if (container && !bar && !sg_stylingContainer && container.window && CGRectGetWidth(container.bounds) > 0) {
        SGRSavedInStyleContainer(container);
        return;
    }
    if (bar.stylingList || sg_layingOutActions) return;
    styleList(list, bar ? mainViewIn(container) : nil, bar, NO);
}

static void styleList(UITableView *list, UIView *sheet, SGRSavedInTopBar *bar, BOOL fromSheet) {
    bar.stylingList = YES;
    if (isSheetWash(list)) {
        list.backgroundColor = UIColor.clearColor;
        list.opaque = NO;
    }
    if (list.backgroundView && isSheetWash(list.backgroundView)) {
        list.backgroundView.backgroundColor = UIColor.clearColor;
        list.backgroundView.opaque = NO;
    }
    SGRThemePalette *palette = paletteFor(list);
    UIUserInterfaceStyle style = effectiveStyleFor(list, palette);
    SGRSavedInInk ink = inkFor(list, palette, style);
    if (!fromSheet) {
        UIControl *done = hideDoneButtonView(sheet ?: list.superview, list);
        if (done) bar.doneBottomSource = done;
        if (sheet && bar) layoutHeaderActions(bar.container, sheet, list, bar, ink, SGRRightToLeft(bar.container));
    }
    CGFloat thickness = hairlineThickness(list);
    SGRSavedInSelection *selection = bar.selection;
    if ((selection.pendingAdds.count || selection.pendingRemovals) && !selection.hadSaved) selection.visibleSaved = [NSCountedSet set];
    for (UITableViewCell *cell in list.visibleCells) {
        [cell layoutIfNeeded];
        styleCellInList(cell, list, ink, style, thickness, selection, NO);
    }
    selection.visibleSaved = nil;
    styleDividers(list, ink, thickness);
    if (!fromSheet) {
        styleSearchBars(list, ink, style, palette);
        syncTopBarState(bar, sheet, ink, style, palette);
    }
    bar.stylingList = NO;
}

static void styleStandaloneCell(UITableViewCell *cell, BOOL toggle) {
    if (!cell.window) return;
    Class tableCls = atpTableViewClass();
    UITableView *list = nil;
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v isKindOfClass:UITableView.class]) {
            if ([v.accessibilityIdentifier isEqualToString:kTableIdentifier] ||
                (tableCls && [v isKindOfClass:tableCls]) || SGClassEndsWith(v.class, @"ATPTableView")) {
                list = (UITableView *)v;
            }
            break;
        }
    }
    if (!list) return;
    SGRSavedInTopBar *bar = objc_getAssociatedObject(containerFor(list), &kTopBarKey);
    if (bar.stylingList || sg_layingOutActions) return;
    SGRThemePalette *palette = paletteFor(list);
    UIUserInterfaceStyle style = effectiveStyleFor(list, palette);
    SGRSavedInInk ink = inkFor(list, palette, style);
    BOOL active = bar.selection.active;
    styleCellInList(cell, list, ink, style, hairlineThickness(list), bar.selection, toggle);
    if (bar && (toggle || active != bar.selection.active)) syncDone(bar, ink, style, palette);
}

void SGRSavedInStyleCell(UITableViewCell *cell) {
    styleStandaloneCell(cell, NO);
}