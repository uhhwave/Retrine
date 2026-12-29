#import "Settings/SGPageTheme.h"
#import "SGRThemeStore.h"
#import <objc/runtime.h>
#import <stdatomic.h>

extern atomic_bool SGRThemeActive;
static inline BOOL SGRThemeEnabled(void) {
    return atomic_load_explicit(&SGRThemeActive, memory_order_relaxed);
}

@interface SGRThemePalette : NSObject <SGPageTheme>
@property (nonatomic, readonly) UIColor *tertiary, *glass;
@property (nonatomic, readonly) NSDictionary<NSString *, NSNumber *> *requested;
@property (nonatomic, readonly) NSInteger accentRGB;
@end

@interface SGRThemePalette (Press)
- (UIColor *)pressInkWithAlpha:(CGFloat)alpha;
@end

SGRThemePalette *SGRThemeResolve(NSDictionary *preset, NSString *page, UIColor *artwork, BOOL increasedContrast);
SGRThemePalette *SGRThemePreview(NSString *page);
NSString *SGRThemeSelection(NSDictionary *document);
void SGRThemeNoteSystemStyleChange(UIUserInterfaceStyle style);
SGRThemePalette *SGRThemeForPage(NSString *page);
extern SGRThemePalette *(*SGRThemeForView)(UIView *view);
UIColor *SGRThemeBackgroundSource(UIView *view, CGColorRef displayed);
// Component-owned ink and fill; pass nil for both to release a reused view.
extern void (*SGRThemeStyle)(UIView *view, UIColor *ink, UIColor *fill);
extern void (*SGRBindThemeTrackTitle)(UILabel *title);
extern void (*SGRThemeHeaderCoverageChanged)(UIView *page);
void SGRSetTokenTheme(NSDictionary<NSString *, SGRThemePalette *> *palettes);
void SGRSetThemeAccent(NSNumber *rgb);
NSInteger SGRInheritedAccentRGB(void);
static NSNotificationName const SGRInheritedAccentDidChange = @"spotifyglass.redesign.theme.inheritedAccent";
UIViewController *SGRThemeSettingsPage(void);

static const CGFloat SGRThemeGlassOpacity = 0.96;
static inline const void *SGRThemeFillKey(void) { return sel_registerName("sgr_themeFill"); }
static inline void SGRThemeGlass(UIVisualEffectView *view, SGRThemePalette *theme) {
    BOOL solid = UIAccessibilityIsReduceTransparencyEnabled();
    view.overrideUserInterfaceStyle = theme.style;
    view.effect = solid ? nil : [UIBlurEffect effectWithStyle:theme.style == UIUserInterfaceStyleLight
        ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
    view.contentView.backgroundColor = solid ? theme.glass : [theme.glass colorWithAlphaComponent:SGRThemeGlassOpacity];
}
