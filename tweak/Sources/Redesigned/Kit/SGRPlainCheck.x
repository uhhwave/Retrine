// The add button's glyph: Saved mark (Appearance), Spotify's circled tick on a saved song swapped for a plain
// checkmark, filled dot or filled heart in the accent, and Add button (the Player page), the player's button as a star or a heart,
// outlined until the song is saved and filled in the accent once it is, or as Spotify's own whatever Saved mark is. In
// the player the add style wins (SGRAddGlyphFor, SGRRefinements.h).
//
// The Add button (id=Components.UI.AddToButton, a UIButton) draws its state with a Lottie animation in a
// StateMicroInteractionView<AddToButtonState> (trees: player 1434-1436, the rows' buttons the same): a plus when the
// song is not saved, an accent circle with a tick when it is. Spotify marks a saved song's button selected ("Added to
// playlist"), so the button's own selected state tells which. Where a glyph of the Kit's stands in, the animation
// goes transparent; Plain checkmark also replaces the unsaved circle with a plus. The button stays Spotify's: its action, its
// selected state, its size and its accessibility; the glyph takes no touches and is no element. A disabled player's
// button goes back to Spotify's own glyph, which shows it disabled, and gets the star or the heart again once enabled.
//
// The player's button is the one inside the information unit's view, which answers to the unit as its next
// responder (PlayerLyrics.x finds the units the same way).
#import <dlfcn.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "SGRKit.h"
#import "SGRAddChoice.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"

static const CGFloat kRowSize = 16, kCardSize = 22, kPlayerSize = 24, kGlassSize = 18;
static const CGFloat kStarScale = 0.92;
static const CGFloat kDotSize = 10, kSavedHeartSize = 18, kStarSize = 22, kSavedInCircleSize = 22;
static const CGFloat kSavedInDisabledAlpha = 0.4;
static const CGFloat kSearchHeartOpticalDrop = 1;
static char kGlyphKey, kAnimationKey, kIconKey, kSavedKey, kSymbolKey, kSizeKey, kWeightKey, kTouchedKey, kOnGlassKey;
static const CFTimeInterval kAnswerTime = 2;
static BOOL sPlainCheckHooksActive;

SGRSavedMark SGRSavedMarkChosen(void) {
    static SGRSavedMark mark;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ mark = SGRSavedMarkFrom(SGInt(SGRKeySavedMark, -1), SGHidden(SGRKeyPlainCheck)); });
    return mark;
}

BOOL SGRPlainCheckOn(void) {
    SGRSavedMark mark = SGRSavedMarkChosen();
    return mark == SGRSavedMarkPlainCheck || mark == SGRSavedMarkStar;
}

NSString *SGRSaveSymbol(BOOL saved) {
    if (saved && SGRSavedMarkChosen() == SGRSavedMarkHeart) return @"heart.fill";
    if (SGRSavedMarkChosen() == SGRSavedMarkStar) return saved ? @"star.fill" : @"star";
    return saved ? @"checkmark" : @"plus";
}

SGRPlayerAddStyle SGRPlayerAddStyleChosen(void) {
    static SGRPlayerAddStyle style;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ style = SGRPreferredAddStyle(); });
    return style;
}

BOOL SGRStarAddOn(void) {
    return SGRPlayerAddStyleChosen() != SGRPlayerAddStyleOff;
}

static BOOL inPlayer(UIView *button) {
    for (UIView *view = button; view; view = view.superview) {
        UIResponder *next = view.nextResponder;
        if (![next isKindOfClass:UIViewController.class]) continue;
        NSString *name = NSStringFromClass(next.class);
        if ([name hasSuffix:@"InformationElementsUnit"] || [name hasSuffix:@"DJMInformationUnitViewController"]) return YES;
    }
    return NO;
}

static BOOL inSavedInSheet(UIView *view) {
    static Class mainView, tableView;
    if (!mainView) mainView = objc_getClass("_TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView")
                           ?: NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPMainView");
    if (!tableView) tableView = objc_getClass("_TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView")
                             ?: NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPTableView");
    for (UIView *v = view.superview; v; v = v.superview) {
        NSString *identifier = v.accessibilityIdentifier;
        if ([identifier hasSuffix:@".Row.AddToPlaylist"] || [identifier isEqualToString:@"AddToPlaylistTableView"]) return YES;
        if ((mainView && [v isKindOfClass:mainView]) || (tableView && [v isKindOfClass:tableView]) ||
            SGClassEndsWith(v.class, @"FirstSaveSheetView")) return YES;
    }
    return NO;
}

static UIImage *imageOf(SGRAddGlyph glyph) {
    BOOL dot = glyph == SGRAddGlyphDot;
    BOOL savedHeart = glyph == SGRAddGlyphSavedHeart;
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:dot ? kDotSize : savedHeart ? kSavedHeartSize : kStarSize
                                                                                                 weight:UIImageSymbolWeightMedium];
    NSString *name = dot ? @"circle.fill"
                   : glyph == SGRAddGlyphStarFilled ? @"star.fill" : glyph == SGRAddGlyphStarOutline ? @"star"
                   : (savedHeart || glyph == SGRAddGlyphHeartFilled) ? @"heart.fill" : @"heart";
    return [UIImage systemImageNamed:name withConfiguration:configuration];
}

static UIView *animationIn(UIView *button) {
    static Class lottie;
    if (!lottie) lottie = objc_getClass("_TtC6Lottie19LottieAnimationView") ?: NSClassFromString(@"Lottie.LottieAnimationView");
    return SGFindRemembered(button, &kAnimationKey, ^BOOL(UIView *view) {
        return (lottie && [view isKindOfClass:lottie]) || SGClassEndsWith(view.class, @"LottieAnimationView");
    });
}

// Spotify's animation is 42 pt in a row, 56 on a card and 75 in the player.
static CGFloat sizeForAnimation(CGFloat width) {
    return width < 50 ? kRowSize : width < 65 ? kCardSize : kPlayerSize;
}

static UIColor *restColor(CGFloat size) {
    return size <= kRowSize ? SGRSecondary() : SGRPrimary();
}

static UIImageView *glyphViewFor(UIView *host) {
    UIImageView *glyph = objc_getAssociatedObject(host, &kGlyphKey);
    if (!glyph) {
        glyph = [[UIImageView alloc] initWithFrame:host.bounds];
        glyph.contentMode = UIViewContentModeCenter;
        glyph.userInteractionEnabled = NO;
        glyph.isAccessibilityElement = NO;
        glyph.clipsToBounds = NO;
        objc_setAssociatedObject(host, &kGlyphKey, glyph, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return glyph;
}

static void setGlyphImage(UIImageView *glyph, NSString *symbol, CGFloat size, UIImageSymbolWeight weight) {
    if ([objc_getAssociatedObject(glyph, &kSymbolKey) isEqual:symbol] &&
        [objc_getAssociatedObject(glyph, &kSizeKey) doubleValue] == size &&
        [objc_getAssociatedObject(glyph, &kWeightKey) doubleValue] == weight &&
        glyph.image) return;
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:size weight:weight];
    glyph.image = [UIImage systemImageNamed:symbol withConfiguration:configuration];
    objc_setAssociatedObject(glyph, &kSymbolKey, symbol, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(glyph, &kSizeKey, @(size), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(glyph, &kWeightKey, @(weight), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UIImageView *glyphOver(UIView *button, NSString *symbol, CGFloat size) {
    BOOL created = objc_getAssociatedObject(button, &kGlyphKey) == nil;
    UIImageView *glyph = glyphViewFor(button);
    if (created) glyph.tintColor = restColor(size);
    BOOL star = [symbol hasPrefix:@"star"];
    setGlyphImage(glyph, symbol, star ? size * kStarScale : size, star ? UIImageSymbolWeightSemibold : UIImageSymbolWeightBold);
    if (glyph.superview != button) [button addSubview:glyph];
    if (!CGRectEqualToRect(glyph.frame, button.bounds)) glyph.frame = button.bounds;
    glyph.alpha = 1;
    return glyph;
}

void SGRBounceCheck(UIImageView *check) {
    if (SGRReduceMotion() || !check.window) return;
    if (@available(iOS 17.0, *)) {
        [check addSymbolEffect:[NSSymbolBounceEffect bounceUpEffect]];
        return;
    }
    check.transform = CGAffineTransformMakeScale(0.7, 0.7);
    [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.45 initialSpringVelocity:0
                        options:UIViewAnimationOptionAllowUserInteraction animations:^{ check.transform = CGAffineTransformIdentity; } completion:nil];
}

// Changing songs and reusing a row also change selected state, without a tap.
static void noteTouches(UIControl *button) {
    if (objc_getAssociatedObject(button, &kTouchedKey)) return;
    objc_setAssociatedObject(button, &kTouchedKey, @0, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIControl *weakButton = button;
    [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
        UIControl *touched = weakButton;
        if (touched) objc_setAssociatedObject(touched, &kTouchedKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }] forControlEvents:UIControlEventTouchDown];
}

static BOOL savedInLightStyle(UIView *view, SGRThemePalette *palette) {
    for (UIView *v = view; v && ![v isKindOfClass:UIWindow.class]; v = v.superview) {
        if (v.overrideUserInterfaceStyle != UIUserInterfaceStyleUnspecified) {
            return v.overrideUserInterfaceStyle == UIUserInterfaceStyleLight;
        }
    }
    return palette && [palette respondsToSelector:@selector(style)] && palette.style == UIUserInterfaceStyleLight;
}

static SGRThemePalette *savedInPaletteFor(UIView *view) {
    const void *key = sel_registerName("sgr_savedInPalette");
    for (UIView *v = view; v; v = v.superview) {
        SGRThemePalette *sheetPalette = objc_getAssociatedObject(v, key);
        if (sheetPalette) return sheetPalette;
    }
    return SGRThemeForView ? SGRThemeForView(view) : nil;
}

static UIColor *savedInAccentFor(UIView *view, SGRThemePalette *palette, BOOL light) {
    const void *key = sel_registerName("sgr_savedInAccent");
    for (UIView *v = view; v && ![v isKindOfClass:UIWindow.class]; v = v.superview) {
        UIColor *sheetAccent = objc_getAssociatedObject(v, key);
        if (sheetAccent) return sheetAccent;
    }
    UIColor *raw = palette.accent ?: SGRAccent();
    if (!raw) return raw;
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![raw getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0;
        if (![raw getWhite:&w alpha:&a]) return raw;
        r = g = b = w;
    }
    NSInteger rgb = (lround(MAX(0, MIN(1, r)) * 255) << 16) | (lround(MAX(0, MIN(1, g)) * 255) << 8) | lround(MAX(0, MIN(1, b)) * 255);
    NSInteger bgRGB = light ? 0xE8EEF6 : 0x1F1F1F;
    UIColor *backing = palette ? (palette.glass ?: palette.card) : nil;
    if (backing) {
        CGFloat br = 0, bg = 0, bb = 0, ba = 1;
        if ([backing getRed:&br green:&bg blue:&bb alpha:&ba] || ([backing getWhite:&br alpha:&ba] && (bg = bb = br, YES))) {
            bgRGB = (lround(MAX(0, MIN(1, br)) * 255) << 16) | (lround(MAX(0, MIN(1, bg)) * 255) << 8) | lround(MAX(0, MIN(1, bb)) * 255);
        }
    }
    CGFloat surfaceLum = light ? SGLuminanceRGB(SGMixRGB(0, bgRGB, SGRThemeGlassOpacity))
                               : MIN(0.10, MAX(SGLuminanceRGB(bgRGB), SGLuminanceRGB(0x1F1F1F)));
    CGFloat targetLum = light ? MAX(0.0, (surfaceLum + 0.05) / 4.5 - 0.05)
                              : MIN(1.0, (surfaceLum + 0.05) * 4.5 - 0.05);
    NSInteger constrained = SGConstrainRGB(rgb, !light, targetLum);
    if (constrained == rgb) return raw;
    return [UIColor colorWithRed:((constrained >> 16) & 255) / 255.0
                           green:((constrained >> 8) & 255) / 255.0
                            blue:(constrained & 255) / 255.0
                           alpha:a];
}

// The Saved in sheet always wears Apple Music selection indicators, even on Spotify's default Saved mark, while
// honoring explicit Saved mark choices and pairing each with a matching unsaved glyph in the sheet's palette.
static UIImageView *showSavedInMark(UIControl *button, UIView *host, BOOL saved, CGFloat plainSize, BOOL enabled) {
    SGRThemePalette *palette = savedInPaletteFor(button);
    BOOL light = savedInLightStyle(button, palette);
    if (palette && palette.style != (light ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark)) palette = nil;
    UIColor *accent = savedInAccentFor(button, palette, light);
    UIColor *secondary = palette.secondary ?: (light ? [UIColor colorWithWhite:0 alpha:CGColorGetAlpha(SGRSecondary().CGColor)] : SGRSecondary());
    UIColor *tertiary = palette.tertiary ?: (light ? [UIColor colorWithWhite:0 alpha:CGColorGetAlpha(SGRTertiary().CGColor)] : SGRTertiary());
    SGRSavedMark mark = SGRSavedMarkChosen();
    NSString *symbol;
    CGFloat size;
    UIImageSymbolWeight weight;
    UIColor *tint;
    if (mark == SGRSavedMarkPlainCheck) {
        symbol = saved ? @"checkmark" : @"plus";
        size = plainSize;
        weight = UIImageSymbolWeightBold;
        tint = saved ? accent : secondary;
    } else if (mark == SGRSavedMarkDot) {
        symbol = saved ? @"circle.fill" : @"circle";
        size = saved ? kDotSize : kSavedInCircleSize;
        weight = saved ? UIImageSymbolWeightMedium : UIImageSymbolWeightRegular;
        tint = saved ? accent : tertiary;
    } else if (mark == SGRSavedMarkHeart) {
        symbol = saved ? @"heart.fill" : @"heart";
        size = kSavedHeartSize;
        weight = UIImageSymbolWeightMedium;
        tint = saved ? accent : secondary;
    } else if (mark == SGRSavedMarkStar) {
        symbol = saved ? @"star.fill" : @"star";
        size = plainSize * kStarScale;
        weight = UIImageSymbolWeightSemibold;
        tint = saved ? accent : secondary;
    } else {
        symbol = saved ? @"checkmark.circle.fill" : @"circle";
        size = kSavedInCircleSize;
        weight = UIImageSymbolWeightRegular;
        tint = saved ? accent : tertiary;
    }
    UIImageView *glyph = glyphViewFor(host);
    setGlyphImage(glyph, symbol, size, weight);
    if (glyph.superview != host) [host addSubview:glyph];
    else if (host.subviews.lastObject != glyph) [host bringSubviewToFront:glyph];
    if (!CGRectEqualToRect(glyph.frame, host.bounds)) glyph.frame = host.bounds;
    if (![glyph.tintColor isEqual:tint]) glyph.tintColor = tint;
    CGFloat alpha = enabled ? 1 : kSavedInDisabledAlpha;
    if (glyph.alpha != alpha) glyph.alpha = alpha;
    BOOL tagged = [glyph.accessibilityIdentifier isEqualToString:SGRPlainCheckIdentifier];
    if (saved != tagged) glyph.accessibilityIdentifier = saved ? SGRPlainCheckIdentifier : nil;
    static NSMutableSet<NSString *> *logged;
    if (SGLogFirst(&logged, @"savedInMark")) SGLog(@"redesign saved in: drew %@ mark on %@", symbol, button.accessibilityIdentifier);
    noteTouches(button);
    NSNumber *shown = objc_getAssociatedObject(host, &kSavedKey);
    if (!shown || shown.boolValue != saved) {
        objc_setAssociatedObject(host, &kSavedKey, @(saved), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (saved && shown && CACurrentMediaTime() - [objc_getAssociatedObject(button, &kTouchedKey) doubleValue] < kAnswerTime) SGRBounceCheck(glyph);
    }
    return glyph;
}

static UIImageView *showCheck(UIControl *button, UIView *host, BOOL saved, CGFloat size) {
    UIImageView *check = glyphOver(host, SGRSaveSymbol(saved), size);
    NSNumber *shown = objc_getAssociatedObject(host, &kSavedKey);
    if (shown && shown.boolValue == saved) {
        if (!saved && check.tintColor != restColor(size)) check.tintColor = restColor(size);
        return check;
    }
    objc_setAssociatedObject(host, &kSavedKey, @(saved), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    noteTouches(button);
    check.tintColor = saved ? SGRAccent() : restColor(size);
    if (saved && shown && CACurrentMediaTime() - [objc_getAssociatedObject(button, &kTouchedKey) doubleValue] < kAnswerTime) SGRBounceCheck(check);
    check.accessibilityIdentifier = saved ? SGRPlainCheckIdentifier : nil;
    [button setNeedsLayout];
    return check;
}

static void giveBack(UIButton *button, UIView *animation) {
    UIImageView *glyph = objc_getAssociatedObject(button, &kGlyphKey);
    if (!glyph.superview) return;
    [glyph removeFromSuperview];
    animation.alpha = 1;
    objc_setAssociatedObject(button, &kSavedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void showState(UIButton *button) {
    NSString *identifier = button.accessibilityIdentifier;
    BOOL undo = [identifier isEqualToString:@"Components.UI.CurateUndoButton"];
    if (!undo && ![identifier hasPrefix:@"Components.UI.AddToButton"]) return;
    if (undo && (SGRSavedMarkChosen() == SGRSavedMarkSpotify || !button.imageView.image)) return;
    if (undo && SGRPlainCheckOn()) {
        button.imageView.alpha = 0;
        showCheck(button, button, YES, kRowSize);
        return;
    }
    BOOL savedIn = !undo && inSavedInSheet(button);
    UIView *animation = undo ? button.imageView : animationIn(button);
    if (!animation) {
        animation = SGFindRemembered(button, &kAnimationKey, ^BOOL(UIView *view) {
            return SGClassNamed(view.class, @"StateMicroInteractionView");
        });
    }
    if (!animation) return;
    if (savedIn) {
        animation.alpha = 0;
        if (animation.superview && animation.superview != button) animation.superview.alpha = 0;
        showSavedInMark(button, button, button.isSelected, kRowSize, button.isEnabled);
        return;
    }
    if (!undo && animation.superview && animation.superview != button && animation.superview.alpha == 0) animation.superview.alpha = 1;
    UIImageView *view = objc_getAssociatedObject(button, &kGlyphKey);
    BOOL onGlass = objc_getAssociatedObject(button, &kOnGlassKey) != nil;
    SGRPlayerAddStyle style = SGRPlayerAddStyleChosen();
    BOOL playerOverride = !undo && style != SGRPlayerAddStyleOff && inPlayer(button);
    SGRAddGlyph glyph = SGRAddGlyphFor(undo || button.isSelected, button.isEnabled, playerOverride, style, SGRSavedMarkChosen());
    if (onGlass && !button.isSelected) {
        CGFloat width = animation.superview.bounds.size.width;
        if (width <= 0) return;
        animation.alpha = 0;
        showCheck(button, button, NO, kGlassSize);
        return;
    }
    if (glyph == SGRAddGlyphPlainCheck || glyph == SGRAddGlyphPlainPlus ||
        (!playerOverride && SGRSavedMarkChosen() == SGRSavedMarkStar && (glyph == SGRAddGlyphStarFilled || glyph == SGRAddGlyphStarOutline))) {
        CGFloat width = animation.superview.bounds.size.width;
        if (width <= 0) return;
        animation.alpha = 0;
        showCheck(button, button, button.isSelected, onGlass ? kGlassSize : sizeForAnimation(width));
        return;
    }
    if (objc_getAssociatedObject(button, &kSavedKey)) {
        objc_setAssociatedObject(button, &kSavedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view, &kSymbolKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view, &kWeightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL drawn = glyph != SGRAddGlyphSpotify;
    // A button that never had a glyph of the Kit's is left to Spotify.
    if (!drawn && !view) return;
    if (!view) view = glyphViewFor(button);
    if (drawn) {
        view.image = imageOf(glyph);
        // The accent glyphs carry the identifier Follow the cover paints by, and are given the accent as they come in;
        // the outlines are drawn in the primary color, as Spotify's plus is.
        BOOL accent = glyph != SGRAddGlyphStarOutline && glyph != SGRAddGlyphHeartOutline;
        BOOL wasAccent = [view.accessibilityIdentifier isEqualToString:SGRPlainCheckIdentifier];
        if (accent && !wasAccent) view.tintColor = SGRAccent();
        if (!accent) view.tintColor = SGRPrimary();
        view.accessibilityIdentifier = accent ? SGRPlainCheckIdentifier : nil;
    } else {
        // UIImageView exposes its symbol name when its own identifier is nil.
        view.image = nil;
        view.accessibilityIdentifier = nil;
    }
    if (view && view.superview != button) [button addSubview:view];
    CGRect frame = button.bounds;
    // The filled heart carries more ink above center inside Search's circular plate.
    if (glyph == SGRAddGlyphSavedHeart) {
        for (UIView *v = button.superview; v && ![v isKindOfClass:UICollectionViewCell.class]; v = v.superview) {
            if ([v.accessibilityIdentifier isEqual:@"Components.TrackRowSearch.SaveButton"]) {
                frame.origin.y += kSearchHeartOpticalDrop;
                break;
            }
        }
    }
    view.frame = frame;
    view.alpha = drawn ? 1 : 0;
    // Alpha, not hidden: Lottie's own state keeps running under it.
    animation.alpha = drawn ? 0 : 1;
}

void SGRPlainCheckRefreshButton(UIButton *button);
void SGRPlainCheckRefreshButton(UIButton *button) {
    if (button) showState(button);
}

void SGRPlainCheckOnGlass(UIButton *button, BOOL on) {
    if ((objc_getAssociatedObject(button, &kOnGlassKey) != nil) != on) {
        objc_setAssociatedObject(button, &kOnGlassKey, on ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!on && !sPlainCheckHooksActive) giveBack(button, animationIn(button));
    }
    showState(button);
}

%hook UIButton
- (void)didMoveToWindow {
    %orig;
    showState(self);
}

- (void)layoutSubviews {
    %orig;
    showState(self);
}

- (void)setSelected:(BOOL)selected {
    %orig;
    showState(self);
}

- (void)setEnabled:(BOOL)enabled {
    %orig;
    showState(self);
}
%end

@interface SPTEncoreIconView : UIView @end
static void layoutCurationIcon(UIView *view);
static char kCheckboxObservation;

@interface SGRCurationIconState : NSObject
@property (nonatomic, strong) UIImageView *glyph;
@property (nonatomic, strong) id savedContents;
@property (nonatomic) BOOL suppressing;
@property (nonatomic) BOOL inSavedIn;
@property (nonatomic, weak) UIControl *checkbox;
@property (nonatomic, weak) UIView *iconView;
@end
@implementation SGRCurationIconState
- (void)setCheckbox:(UIControl *)checkbox {
    UIControl *old = _checkbox;
    if (old == checkbox) return;
    _checkbox = checkbox;
    for (NSString *key in @[@"enabled", @"accessibilityIdentifier"]) {
        [old removeObserver:self forKeyPath:key context:&kCheckboxObservation];
        [checkbox addObserver:self forKeyPath:key options:0 context:&kCheckboxObservation];
    }
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &kCheckboxObservation) {
        [super observeValueForKeyPath:path ofObject:object change:change context:context];
        return;
    }
    UIView *view = self.iconView;
    if (view) layoutCurationIcon(view);
}
- (void)dealloc { self.checkbox = nil; }
@end

static Class iconViewClass;
static ptrdiff_t iconOffset;
static void *checkAltFill;
static BOOL sgr_settingCurationContents;
static char kCurationState;

static UIControl *curationButtonFor(UIView *iconView, BOOL *checkbox) {
    for (UIView *v = iconView.superview; v; v = v.superview) {
        if (v == iconView.superview && [v.accessibilityIdentifier hasPrefix:@"Encore.CheckBoxButton."] &&
            [v isKindOfClass:UIControl.class] && inSavedInSheet(v)) {
            *checkbox = YES;
            return (UIControl *)v;
        }
        if ([v.accessibilityIdentifier isEqualToString:@"Components.UI.CurationButton"])
            return [v isKindOfClass:UIControl.class] ? (UIControl *)v : nil;
        if ([v isKindOfClass:UIControl.class]) break;
    }
    return nil;
}

static id curationContents(UIView *view, id nativeContents, BOOL fromSetter) {
    SGRCurationIconState *state = objc_getAssociatedObject(view, &kCurationState);
    if (!fromSetter && state.suppressing) nativeContents = state.savedContents;
    BOOL checkbox = NO;
    UIControl *button = curationButtonFor(view, &checkbox);
    // First Save switches between sibling icons; neither UIControl.selected nor the icon token describes the checkbox.
    void *icon = button && !checkbox ? *(void **)((char *)(__bridge void *)view + iconOffset) : NULL;
    BOOL saved = checkbox ? [button.accessibilityIdentifier isEqual:@"Encore.CheckBoxButton.Selected"] : icon == checkAltFill;
    BOOL savedIn = checkbox || (icon && inSavedInSheet(button));
    BOOL active = savedIn || (SGRSavedMarkChosen() != SGRSavedMarkSpotify && (saved || SGRPlainCheckOn()));
    if (!checkbox && state.checkbox) {
        state.checkbox = nil;
        SGRObserveVisibilityForKey(view, &kCheckboxObservation, nil);
    }
    if ((!checkbox && !icon) || !active) {
        if (state.suppressing) {
            state.suppressing = NO;
            state.inSavedIn = NO;
            state.savedContents = nil;
            state.glyph.alpha = 0;
            state.glyph.image = nil;
            state.glyph.accessibilityIdentifier = nil;
            objc_setAssociatedObject(view, &kSavedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(state.glyph, &kSymbolKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(state.glyph, &kWeightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return nativeContents;
    }
    if (!state) {
        state = [SGRCurationIconState new];
        objc_setAssociatedObject(view, &kCurationState, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.savedContents = nativeContents;
    if (checkbox && state.checkbox != button) {
        state.checkbox = button;
        state.iconView = view;
        __weak UIView *weakView = view;
        SGRObserveVisibilityForKey(view, &kCheckboxObservation, ^{
            [weakView setNeedsLayout];
        });
    }
    if (savedIn) {
        state.glyph = showSavedInMark(button, view, saved, MAX(view.bounds.size.width, kRowSize), button.isEnabled);
    } else if (SGRPlainCheckOn()) {
        state.glyph = showCheck(button, view, saved, MAX(view.bounds.size.width, kRowSize));
    } else if (!state.suppressing || state.inSavedIn) {
        state.glyph = glyphViewFor(view);
        if (state.glyph.superview != view) [view addSubview:state.glyph];
        objc_setAssociatedObject(state.glyph, &kSymbolKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(state.glyph, &kWeightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        state.glyph.image = imageOf(SGRAddGlyphFor(YES, YES, NO, SGRPlayerAddStyleOff, SGRSavedMarkChosen()));
        state.glyph.tintColor = SGRAccent();
        state.glyph.accessibilityIdentifier = SGRPlainCheckIdentifier;
        state.glyph.alpha = 1;
    }
    state.suppressing = YES;
    state.inSavedIn = savedIn;
    state.glyph.frame = view.bounds;
    return nil;
}

static void layoutCurationIcon(UIView *view) {
    CALayer *layer = view.layer;
    id contents = curationContents(view, layer.contents, NO);
    if (layer.contents != contents) {
        sgr_settingCurationContents = YES;
        layer.contents = contents;
        sgr_settingCurationContents = NO;
    }
}

%group SGRCurationMark
%hook SPTEncoreIconView
- (void)layoutSubviews {
    %orig;
    layoutCurationIcon(self);
}
- (void)didMoveToWindow {
    %orig;
    layoutCurationIcon(self);
}
- (void)didMoveToSuperview {
    %orig;
    layoutCurationIcon(self);
}
%end

%hook CALayer
- (void)setContents:(id)contents {
    if (NSThread.isMainThread && !sgr_settingCurationContents && iconViewClass) {
        id delegate = self.delegate;
        if (object_getClass(delegate) == iconViewClass && ((UIView *)delegate).layer == self)
            contents = curationContents(delegate, contents, YES);
    }
    %orig(contents);
}
%end
%end

%group SGRPlainEncore
%hook _TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button8Tertiary
- (void)layoutSubviews {
    %orig;
    UIView *button = (UIView *)self;
    if ([button.accessibilityIdentifier isEqualToString:@"Components.UI.CurationButton"]) {
        animationIn(button).alpha = 0;
    } else if ([button.accessibilityIdentifier isEqualToString:@"feedback_headunit_right_ban_button_accessibility_identifier"]) {
        UIView *drawn = SGFindRemembered(button, &kIconKey, ^BOOL(UIView *v) { return [v isKindOfClass:iconViewClass]; });
        if (!drawn) return;
        drawn.alpha = 0;
        glyphOver(button, @"xmark", kPlayerSize);
    }
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    SGRPlayerAddStyle style = SGRPlayerAddStyleChosen();
    sPlainCheckHooksActive = SGRSavedMarkChosen() != SGRSavedMarkSpotify || style == SGRPlayerAddStyleStar || style == SGRPlayerAddStyleHeart;
    %init;
    iconViewClass = objc_getClass("SPTEncoreIconView");
    if (!iconViewClass) return;
    Ivar ivar = class_getInstanceVariable(iconViewClass, "icon");
    void **(*addressor)(void) = dlsym(RTLD_DEFAULT, "$s16EncoreFoundation0A0O4IconC12checkAltFillAEvau");
    if (!ivar || !addressor) return;
    iconOffset = ivar_getOffset(ivar);
    checkAltFill = *addressor();
    if (!checkAltFill) return;
    %init(SGRCurationMark, SPTEncoreIconView=iconViewClass);
    if (SGRPlainCheckOn()) {
        %init(SGRPlainEncore);
    }
}
