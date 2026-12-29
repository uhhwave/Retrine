#import "SGRDrawer.h"
#import "Core/SGCore.h"
#import "Core/SGVisualMode.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Home/SGRPageAmbient.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRPlayingColour.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Library/Library.h"
#import "Redesigned/Theme/AppLook.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"

static char wellKey, washKey, pageKey, leadingKey;
static CGFloat wellSide(void) { return SGRGlassCircleSize - SGRGrid; }

static NSInteger drawerRGB(UIColor *color) {
    CGFloat r, g, b;
    if (![color getRed:&r green:&g blue:&b alpha:NULL] ||
        r < 0 || g < 0 || b < 0 || r > 1 || g > 1 || b > 1) return -1;
    return (lround(r * 255) << 16) | (lround(g * 255) << 8) | lround(b * 255);
}

static CGFloat washOpacity(SGRThemePalette *theme) {
    BOOL increased = UIAccessibilityDarkerSystemColorsEnabled();
    CGFloat maximum = increased || UIAccessibilityIsReduceTransparencyEnabled() ? 0.06 : theme ? 0.16 : 1;
    BOOL light = theme.style == UIUserInterfaceStyleLight;
    NSInteger canvas = theme ? drawerRGB(theme.canvas) : 0;
    CGFloat ink = theme ? SGLuminanceRGB(drawerRGB(theme.primary)) : 1;
    CGFloat ratio = increased ? 7 : 4.5;
    CGFloat target = (ink + 0.05) * (light ? ratio : 1 / ratio) - 0.05;
    // A cached tint can come from the opposite theme. Bound the entire group, including
    // the moving field, against the least readable possible pixel at any point in the fade.
    NSInteger low = 0, high = floor(maximum * 255) + 1;
    while (low + 1 < high) {
        NSInteger mid = (low + high) / 2;
        CGFloat y = SGLuminanceRGB(SGMixRGB(canvas, light ? 0 : 0xFFFFFF, mid / 255.0));
        if (light ? y >= target : y <= target) low = mid;
        else high = mid;
    }
    return low / 255.0;
}

@interface SGRDrawerWash : UIView
- (void)refresh;
@end

@implementation SGRDrawerWash
+ (Class)layerClass { return CAGradientLayer.class; }

- (void)didMoveToWindow {
    [super didMoveToWindow];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self];
    if (!self.window) {
        [self.subviews.firstObject removeFromSuperview];
        return;
    }
    for (NSString *name in @[NSUserDefaultsDidChangeNotification, SGRPlayingColourDidChangeNotification,
                             SGRPageAmbientChanged, SGAppBackgroundChanged, SGPageThemeDidChange,
                             UIAccessibilityReduceTransparencyStatusDidChangeNotification,
                             UIAccessibilityDarkerSystemColorsStatusDidChangeNotification])
        [center addObserver:self selector:@selector(changed:) name:name object:nil];
    [self refresh];
}

- (void)changed:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self changed:note]; });
        return;
    }
    if (self.window) [self refresh];
}

- (void)refresh {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    BOOL available = SGBackgroundEffectiveMode() == SGBackgroundDefault;
    BOOL follow = available && ([prefs boolForKey:SGRKeyLibraryPlayingColour] ||
        (SGRHomeLook() && [prefs boolForKey:SGRKeyHomePlayingColour]));
    BOOL flow = available && [prefs boolForKey:SGRKeyPageAmbient];
    UIColor *color = follow ? [SGRPalette playingColour] : nil;
    CAGradientLayer *layer = (id)self.layer;
    NSArray *colors = color ? @[(id)color.CGColor, (id)[color colorWithAlphaComponent:0].CGColor] : nil;
    if (layer.colors != colors && ![layer.colors isEqualToArray:colors]) layer.colors = colors;
    UIView *ambient = self.subviews.firstObject;
    if (!flow) [ambient removeFromSuperview];
    else if (!ambient) [self addSubview:SGRBackgroundAmbient(self)];

    SGRThemePalette *theme = SGRThemeForPage(@"drawer");
    BOOL hidden = !color && !flow;
    if (!hidden) self.alpha = washOpacity(theme);
    if (self.hidden != hidden) self.hidden = hidden;
    if (theme && SGRThemeStyle) {
        UIView *list = SGFirstView(self.superview, ^BOOL(UIView *view) {
            return [view isKindOfClass:UICollectionView.class] && SGClassNamed(view.class, @"SideDrawerListCollectionView");
        });
        if (list) SGRThemeStyle(list, nil, hidden ? theme.canvas : UIColor.clearColor);
    }
}
@end

static BOOL bandFill(CGColorRef fill, SGRThemePalette *theme) {
    if (!fill || CGColorGetAlpha(fill) != 1) return NO;
    NSInteger rgb = drawerRGB([UIColor colorWithCGColor:fill]);
    if (rgb < 0) return NO;
    if (theme && (rgb == drawerRGB(theme.canvas) || rgb == drawerRGB(theme.card))) return YES;
    NSInteger red = rgb >> 16;
    return red <= 32 && red == ((rgb >> 8) & 255) && red == (rgb & 255);
}

BOOL SGRDrawerActivityList(UIView *view) {
    if (![view isKindOfClass:UICollectionView.class]) return NO;
    BOOL insideCell = NO;
    for (UIView *parent = view.superview; parent; parent = parent.superview) {
        if ([parent isKindOfClass:UIScrollView.class])
            return insideCell && SGClassNamed(parent.class, @"SideDrawerListCollectionView");
        if ([parent isKindOfClass:UICollectionViewCell.class]) insideCell = YES;
    }
    return NO;
}

static BOOL clearBand(UIView *view, CGFloat width, SGRThemePalette *theme) {
    if ([view isKindOfClass:SGRDrawerWash.class] || SGKeepsColor(view) || view.layer.cornerRadius > 0 || SGRIsGlassShape(view) ||
        SGClassNamed(view.class, @"SGAppBackgroundView")) return NO;
    BOOL scroll = [view isKindOfClass:UIScrollView.class];
    if (scroll) {
        if (!SGRDrawerActivityList(view)) return NO;
        UIView *back = ((UICollectionView *)view).backgroundView;
        // A reused collection can still have the canvas binding from its previous parent.
        if (SGRThemeStyle) {
            SGRThemeStyle(view, nil, nil);
            if (back) SGRThemeStyle(back, nil, nil);
        }
        if (back) clearBand(back, view.bounds.size.width, theme);
    }
    if ((scroll || (width > 0 && view.bounds.size.width >= width - 2 * SGRSideMargin)) &&
        bandFill(view.layer.backgroundColor, theme)) {
        view.backgroundColor = UIColor.clearColor;
        view.opaque = NO;
    }
    return !scroll;
}

// Leave the canvas to the page (or its wallpaper), including between recycled cells.
static void clearBands(UIView *view, CGFloat width, SGRThemePalette *theme) {
    if (!clearBand(view, width, theme)) return;
    for (UIView *child in view.subviews) clearBands(child, width, theme);
}

// The list lays out after its controller. The page owns the canvas even when a look replaces the wash.
static UIView *clearListContainers(UIView *view, SGRThemePalette *theme) {
    if (!view) return nil;
    if (objc_getAssociatedObject(view, &pageKey)) return view;
    UIView *root = clearListContainers(view.superview, theme);
    return root && clearBand(view, root.bounds.size.width, theme) ? root : nil;
}

void SGRDrawerPage(UIView *root) {
    objc_setAssociatedObject(root, &pageKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRThemePalette *theme = SGRThemeForPage(@"drawer");
    UIColor *canvas = theme.canvas ?: UIColor.blackColor;
    if (![root.backgroundColor isEqual:canvas]) root.backgroundColor = canvas;
    if (!SGCurrentVisualMode() && !SGRLookNow()) {
        SGRDrawerWash *wash = objc_getAssociatedObject(root, &washKey);
        if (!wash) {
            wash = [[SGRDrawerWash alloc] initWithFrame:root.bounds];
            wash.userInteractionEnabled = NO;
            wash.accessibilityElementsHidden = YES;
            wash.opaque = NO;
            wash.layer.allowsGroupOpacity = YES;
            wash.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            objc_setAssociatedObject(root, &washKey, wash, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (root.subviews.firstObject != wash) [root insertSubview:wash atIndex:0];
        if (wash.window) [wash refresh];
    }
    for (UIView *child in root.subviews) clearBands(child, root.bounds.size.width, theme);
}

static void iconWell(UIView *host, CGPoint center, BOOL refreshAccent) {
    UIView *shape = SGRGlassInsideAt(host, &wellKey, wellSide(), center);
    if (refreshAccent) SGRRefreshGlass(shape);
}

void SGRDrawerEntry(UIControl *entry, UIImageView *icon, UILabel *title, BOOL refreshAccent) {
    SGRThemePalette *theme = SGRThemeForPage(@"drawer");
    UIColor *accent = theme.accent ?: [UIColor colorWithCGColor:SGRAccent().CGColor];
    UIColor *primary = theme.primary ?: SGRPrimary();
    if (![icon.tintColor isEqual:accent]) icon.tintColor = accent;
    if (![title.textColor isEqual:primary]) title.textColor = primary;
    iconWell(entry, icon.center, refreshAccent);
}

BOOL SGRDrawerLeadingIcon(UIView *icon) {
    for (UIView *view = icon.superview; view; view = view.superview) {
        if ([view isKindOfClass:UICollectionViewCell.class]) return NO;
        if (objc_getAssociatedObject(view, &leadingKey) == icon) return YES;
    }
    return NO;
}

static UIView *rowIcon(UIView *host) {
    return SGFirstView(host, ^BOOL(UIView *view) {
        return [view isKindOfClass:SGClassOnce(objc_lookUpClass("SPTEncoreIconView"))];
    });
}

static void layoutRow(UICollectionViewCell *cell, UIView *icon, SGRThemePalette *theme, BOOL refreshAccent) {
    UIView *host = cell.contentView;
    CGRect frame = icon ? SGFrameIn(icon, host) : CGRectZero;
    CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    CGFloat lead = host.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft
        ? host.bounds.size.width - center.x : center.x;
    // Only the leading action glyph, never an account disc, status mark or trailing accessory.
    CGFloat radius = wellSide() / 2;
    BOOL leading = icon && SGShownUnder(icon, host) && lead >= radius && lead + radius <= SGRActionHeight &&
        center.y >= radius && center.y + radius <= host.bounds.size.height &&
        !CGRectIsEmpty(frame) && MAX(frame.size.width, frame.size.height) <= wellSide() &&
        !SGClassNamed(cell.class, @"AddAccountCell") && !SGClassNamed(cell.class, @"ListeningActivity");
    for (UIView *v = icon; leading && v != host; v = v.superview)
        if (v.layer.cornerRadius > 0 || [v isKindOfClass:UIScrollView.class] || SGClassNamed(v.class, @"Facepile")) leading = NO;
    UIView *previous = objc_getAssociatedObject(host, &leadingKey);
    UIView *current = leading && theme ? icon : nil;
    if (previous != current) {
        objc_setAssociatedObject(host, &leadingKey, current, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (previous && SGRThemeStyle && [previous isDescendantOfView:host]) SGRThemeStyle(previous, nil, nil);
    }
    if (current && SGRThemeStyle) SGRThemeStyle(current, theme.primary, nil);
    if (leading) iconWell(host, center, refreshAccent);
    else {
        UIView *well = objc_getAssociatedObject(host, &wellKey);
        well.hidden = YES;
    }
}

void SGRDrawerLayoutIcon(UIView *icon) {
    UICollectionViewCell *cell = nil;
    for (UIView *parent = icon.superview; parent; parent = parent.superview) {
        if ([parent isKindOfClass:UICollectionViewCell.class]) cell = (id)parent;
        if (![parent isKindOfClass:UIScrollView.class]) continue;
        if (cell && SGClassNamed(parent.class, @"SideDrawerListCollectionView") && rowIcon(cell.contentView) == icon)
            layoutRow(cell, icon, SGRThemeForPage(@"drawer"), NO);
        return;
    }
}

void SGRDrawerList(UICollectionView *list, BOOL refreshAccent) {
    SGRThemePalette *theme = SGRThemeForPage(@"drawer");
    UIView *root = clearListContainers(list.superview, theme);
    CGColorRef fill = list.layer.backgroundColor;
    if (!theme && (SGIsVisibleColor(fill) || bandFill(fill, nil))) list.backgroundColor = UIColor.clearColor;
    if (theme && SGRThemeStyle && root && fill && CGColorGetAlpha(fill) > 0) {
        SGRDrawerWash *wash = objc_getAssociatedObject(root, &washKey);
        if (!wash || !wash.hidden) SGRThemeStyle(list, nil, UIColor.clearColor);
    }
    for (UIView *child in list.subviews) clearBands(child, list.bounds.size.width, theme);
    for (UICollectionViewCell *cell in list.visibleCells)
        layoutRow(cell, rowIcon(cell.contentView), theme, refreshAccent);
}
