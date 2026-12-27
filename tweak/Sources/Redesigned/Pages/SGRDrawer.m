#import "SGRDrawer.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Theme/SGRTheme.h"

static char wellKey;
static CGFloat wellSide(void) { return SGRGlassCircleSize - SGRGrid; }

// Leave the canvas to the page (or its wallpaper), including between recycled cells.
static void clearBands(UIView *view, CGFloat width, SGRThemePalette *theme) {
    if (SGKeepsColor(view) || view.layer.cornerRadius > 0 || SGRIsGlassShape(view) ||
        [view isKindOfClass:UIScrollView.class] || SGClassNamed(view.class, @"SGAppBackgroundView")) return;
    if (width > 0 && view.bounds.size.width >= width - 2 * SGRSideMargin) {
        CGColorRef fill = view.layer.backgroundColor;
        CGFloat white, alpha;
        if (fill && ((theme && (CGColorEqualToColor(fill, theme.canvas.CGColor) || CGColorEqualToColor(fill, theme.card.CGColor))) ||
                     ([[UIColor colorWithCGColor:fill] getWhite:&white alpha:&alpha] && alpha == 1 && white <= 32.0 / 255))) {
            view.backgroundColor = UIColor.clearColor;
            view.opaque = NO;
        }
    }
    for (UIView *child in view.subviews) clearBands(child, width, theme);
}

void SGRDrawerPage(UIView *root) {
    SGRThemePalette *theme = SGRThemeForPage(@"drawer");
    UIColor *canvas = theme.canvas ?: UIColor.blackColor;
    if (![root.backgroundColor isEqual:canvas]) root.backgroundColor = canvas;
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

void SGRDrawerList(UICollectionView *list, BOOL refreshAccent) {
    SGRThemePalette *theme = SGRThemeForPage(@"drawer");
    if (!theme && SGIsVisibleColor(list.layer.backgroundColor)) list.backgroundColor = UIColor.clearColor;
    for (UIView *child in list.subviews) clearBands(child, list.bounds.size.width, theme);
    for (UICollectionViewCell *cell in list.visibleCells) {
        UIView *host = cell.contentView;
        UIView *icon = SGFirstView(host, ^BOOL(UIView *view) {
            return [view isKindOfClass:SGClassOnce(objc_lookUpClass("SPTEncoreIconView"))];
        });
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
            if (v.layer.cornerRadius > 0 || SGClassNamed(v.class, @"Facepile")) leading = NO;
        if (leading) iconWell(host, center, refreshAccent);
        else {
            UIView *well = objc_getAssociatedObject(host, &wellKey);
            well.hidden = YES;
        }
    }
}
