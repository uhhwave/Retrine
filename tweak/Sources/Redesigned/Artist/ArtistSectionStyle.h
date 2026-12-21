// Private to ArtistSections.x. Element can reconfigure a mounted row without prepareForReuse.
#import "Redesigned/Kit/SGRSurface.h"
static char sectionStyleKey;
static NSHashTable<UICollectionViewCell *> *cardCells;

@interface SGRArtistSectionStyle : NSObject
@property (nonatomic, weak) UIView *element;
@property (nonatomic, strong) UIVisualEffectView *pane;
@property (nonatomic, strong) UIColor *paint;
@property (nonatomic, strong) CAGradientLayer *film;
@property (nonatomic, strong) UIColor *field;
@property (nonatomic, strong) UIColor *card;
@property (nonatomic) BOOL solid;
@property (nonatomic) BOOL contrast;
@property (nonatomic, strong) NSMapTable<UILabel *, UIColor *> *ink;
@end
@implementation SGRArtistSectionStyle @end

static void removePane(SGRArtistSectionStyle *style) {
    UIView *surface = style.pane.superview;
    if (style.paint && [surface.backgroundColor isEqual:UIColor.clearColor]) surface.backgroundColor = style.paint;
    style.paint = nil;
    [style.pane removeFromSuperview];
}

static void restoreSection(SGRArtistSectionStyle *style) {
    removePane(style);
    for (UILabel *label in style.ink)
        if ([label.textColor isEqual:SGRPrimary()]) label.textColor = [style.ink objectForKey:label];
}

static void colorSectionCard(SGRArtistSectionStyle *style) {
    UIColor *field = SGRArtistFieldColor(style.element);
    UIColor *card = latestElement(style.element) ? SGRBackgroundCard(@"detail") : nil;
    BOOL contrast = SGRIncreaseContrast();
    BOOL solid = contrast || SGRReduceTransparency();
    if ((card ? [style.card isEqual:card] : !style.card && [style.field isEqual:field]) &&
        style.solid == solid && style.contrast == contrast) return;
    style.field = field;
    style.card = card;
    style.solid = solid;
    style.contrast = contrast;
    if (card) {
        style.pane.effect = nil;
        style.film.colors = @[(id)card.CGColor, (id)card.CGColor];
        return;
    }
    if (solid) style.pane.effect = nil;
    else if (!style.pane.effect) style.pane.effect = SGRGlassEffect();
    // The brighter end admits less backdrop to keep white text above 4.5:1 even over white.
    UIColor *base = SGRFieldColorFor(field);
    UIColor *lift = SGRElevated(base);
    UIColor *top = solid ? (contrast ? base : lift) : [lift colorWithAlphaComponent:0.96];
    UIColor *bottom = solid ? top : [base colorWithAlphaComponent:0.88];
    style.film.colors = @[(id)top.CGColor, (id)bottom.CGColor];
}

static void observeSectionColors(void) {
    cardCells = [NSHashTable weakObjectsHashTable];
    for (NSString *name in @[SGRFieldColorDidChangeNotification, SGAppBackgroundChanged, SGPageThemeDidChange,
                             UIAccessibilityReduceTransparencyStatusDidChangeNotification,
                             UIAccessibilityDarkerSystemColorsStatusDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (UICollectionViewCell *cell in cardCells.allObjects)
                colorSectionCard(objc_getAssociatedObject(cell, &sectionStyleKey));
        }];
    }
}

static void styleCard(SGRArtistSectionStyle *style) {
    UIView *element = style.element;
    UIView *surface = element;
    UIView *text = itemView(element, ^BOOL(UIView *view) { return [view isKindOfClass:UILabel.class]; });
    for (UIView *view = text.superview; view && view != element; view = view.superview) {
        if (view.layer.cornerRadius > 0 && view.bounds.size.width >= element.bounds.size.width - 2 * SGRSideMargin)
            surface = view;
    }
    if (!style.pane) {
        style.pane = [[UIVisualEffectView alloc] initWithEffect:nil];
        style.pane.userInteractionEnabled = NO;
        style.pane.accessibilityElementsHidden = YES;
        style.pane.clipsToBounds = YES;
        style.pane.layer.cornerCurve = kCACornerCurveContinuous;
        style.film = [CAGradientLayer layer];
        style.film.startPoint = CGPointZero;
        style.film.endPoint = CGPointMake(1, 1);
        [style.pane.contentView.layer addSublayer:style.film];
        style.ink = [NSMapTable weakToStrongObjectsMapTable];
    }
    if (surface != style.pane.superview) removePane(style);
    if (surface.backgroundColor && CGColorGetAlpha(surface.backgroundColor.CGColor) > 0) {
        style.paint = surface.backgroundColor;
        surface.backgroundColor = UIColor.clearColor;
    }
    if (surface.subviews.firstObject != style.pane) [surface insertSubview:style.pane atIndex:0];
    style.pane.frame = surface.bounds;
    style.pane.layer.cornerRadius = SGRRadiusCard;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    style.film.frame = style.pane.bounds;
    colorSectionCard(style);
    [CATransaction commit];
    SGForEachView(element, ^(UIView *view) {
        if (![view isKindOfClass:UILabel.class]) return;
        for (UIView *parent = view.superview; parent && parent != element; parent = parent.superview)
            if ([parent isKindOfClass:UIControl.class]) return;
        UILabel *label = (UILabel *)view;
        if (![label.textColor isEqual:SGRPrimary()]) {
            [style.ink setObject:label.textColor forKey:label];
            label.textColor = SGRPrimary();
        }
    });
}

// Loaded albums start with the title; Latest Release alone has a smaller pretitle before it.
// During fitting label bounds can still be empty and the whole row can be fading in.
static BOOL latestRelease(UIView *row) {
    if (!SGClassEndsWith(row.class, @"ListRow")) return NO;
    __block UILabel *first = nil;
    UILabel *second = (id)itemView(row, ^BOOL(UIView *view) {
        if (![view.accessibilityIdentifier isEqual:@"Encore.Label-internal"] ||
            ![view.superview.accessibilityIdentifier isEqual:@"Encore.Label"] ||
            ![view isKindOfClass:UILabel.class] || !((UILabel *)view).text.length) return NO;
        for (UIView *part = view; part != row; part = part.superview)
            if (part.hidden || part.alpha == 0) return NO;
        if (first) return YES;
        first = (UILabel *)view;
        return NO;
    });
    return second && first.font.pointSize < second.font.pointSize;
}

static BOOL latestElement(UIView *view) {
    NSString *name = view.accessibilityIdentifier;
    return ([name isEqual:loadedRowID] && latestRelease(view)) ||
           [name isEqual:@"Components.UI.AlbumReleaseCard"] ||
           ([name isEqual:@"Album.Row.Artist.Content"] && itemIdentifier(view, @"Album.Row.Artist.Content.Pretitle"));
}

static UIView *sectionCard(UICollectionViewCell *cell) {
    return itemView(cell.contentView, ^BOOL(UIView *view) {
        NSString *name = view.accessibilityIdentifier;
        return [name isEqual:pickID] || [name isEqual:countdownID] || latestElement(view);
    });
}

static void styleSection(UICollectionViewCell *cell, UIView *element) {
    SGRArtistSectionStyle *style = objc_getAssociatedObject(cell, &sectionStyleKey);
    if (style && (!element || element != style.element)) {
        restoreSection(style);
        [cardCells removeObject:cell];
        objc_setAssociatedObject(cell, &sectionStyleKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        style = nil;
    }
    if (!element) return;
    if (!style) {
        style = [SGRArtistSectionStyle new];
        style.element = element;
        objc_setAssociatedObject(cell, &sectionStyleKey, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [cardCells addObject:cell];
    }
    styleCard(style);
}
