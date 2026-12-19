#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Search.h"

NSString *const SGRSearchListIdentifier = @"BrowsePage.ContentScrollView";
const CGFloat SGRGrid = 8, SGRSideMargin = 16, SGRRadiusCard = 16, SGRRadiusArtwork = 12, SGRRadiusCover = 8, SGRRadiusThumb = 6;
static BOOL legacy, reduced, increased;
static UIContentSizeCategory category;
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGEnabled(NSString *key) { return YES; }
BOOL SGRedesignAvailable(void) { return !legacy; }
BOOL SGRReduceTransparency(void) { return reduced; }
BOOL SGRIncreaseContrast(void) { return increased; }
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
UIColor *SGRTertiary(void) { return [UIColor colorWithWhite:1 alpha:0.4]; }
void SGRequireClasses(NSArray<NSString *> *names) {
    for (NSString *name in names) HARNESS_CHECK(NSClassFromString(name));
}
void SGShapeGlass(UIView *view, CGFloat radius, BOOL capsule) { view.layer.cornerRadius = radius; }
static CALayer *animatedLayer;
static void (^pending)(BOOL);
void SGRAnimate(SGRMotion motion, void (^animations)(void), void (^completion)(BOOL)) {
    if (pending) pending(NO);
    animations();
    if (animatedLayer) {
        CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"transform"];
        animation.speed = 0;
        [animatedLayer addAnimation:animation forKey:@"transform"];
        pending = [completion copy];
    } else if (completion) completion(YES);
}
UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory cap) {
    // Catalyst returns the same preferred font at Large and XXL. Supply the phone's type ramp.
    CGFloat base = [style isEqual:UIFontTextStyleTitle3] ? 20 : [style isEqual:UIFontTextStyleHeadline] ? 17 : 16;
    if ([category isEqual:UIContentSizeCategoryLarge]) return [UIFont systemFontOfSize:base weight:weight];
    HARNESS_CHECK([cap isEqual:UIContentSizeCategoryExtraExtraLarge]);
    return [UIFont systemFontOfSize:base + 4 weight:weight];
}

static NSMapTable<UIView *, dispatch_block_t> *visibility;
void SGRObserveVisibilityForKey(UIView *view, const void *key, dispatch_block_t changed) {
    if (changed) [visibility setObject:[changed copy] forKey:view];
    else [visibility removeObjectForKey:view];
}
static void notifyVisibility(UIView *ancestor) {
    for (UIView *view in visibility.keyEnumerator.allObjects) {
        dispatch_block_t changed = [visibility objectForKey:view];
        if (changed && [view isDescendantOfView:ancestor]) changed();
    }
}
@interface BrowseCell : UICollectionViewCell
@property(nonatomic) NSIndexPath *path;
@end
@implementation BrowseCell
- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    notifyVisibility(self);
}
@end
@interface BrowseList : UICollectionView
@property(nonatomic) NSIndexSet *gridSections;
@property(nonatomic) NSArray<NSNumber *> *sectionCounts;
@end
@implementation BrowseList
- (NSIndexPath *)indexPathForCell:(UICollectionViewCell *)cell { return cell.superview == self ? ((BrowseCell *)cell).path : nil; }
- (NSInteger)numberOfItemsInSection:(NSInteger)section {
    if (self.sectionCounts) return self.sectionCounts[section].integerValue;
    return [self.gridSections containsIndex:section] ? 6 : 1;
}
- (UICollectionViewCell *)cellForItemAtIndexPath:(NSIndexPath *)path {
    for (UIView *view in self.subviews) {
        if ([view isKindOfClass:BrowseCell.class] && [((BrowseCell *)view).path isEqual:path]) return (BrowseCell *)view;
    }
    return nil;
}
- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewLayoutAttributes *item = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:path];
    item.size = [self.gridSections containsIndex:path.section] ? CGSizeMake(177, 108) : CGSizeMake(402, path.section == 0 ? 0 : 224);
    if (self.sectionCounts) item.size = CGSizeMake(171, self.sectionCounts.count > 1 && path.section == 0 ? 63.67 : path.section == 1 ? 105 : 108);
    return item;
}
@end
@interface _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box : UIView
@property(nonatomic, getter=isHighlighted) BOOL highlighted;
@end
@implementation _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box
- (void)layoutSubviews { [super layoutSubviews]; }
@end
@interface SPTEncoreLabel : UIView
@end
@implementation SPTEncoreLabel
- (void)didMoveToSuperview { [super didMoveToSuperview]; notifyVisibility(self); }
- (void)setHidden:(BOOL)hidden {
    BOOL previous = self.hidden;
    [super setHidden:hidden];
    if (previous != self.hidden) notifyVisibility(self);
}
@end
@interface Caption : UILabel
@property(nonatomic, copy) void (^changed)(UILabel *);
@end
@implementation Caption
- (void)setText:(NSString *)text { [super setText:text]; if (_changed) _changed(self); }
- (void)didMoveToSuperview { [super didMoveToSuperview]; notifyVisibility(self); }
- (void)setAlpha:(CGFloat)alpha {
    CGFloat previous = self.alpha;
    [super setAlpha:alpha];
    if (previous != self.alpha) notifyVisibility(self);
}
- (void)setHidden:(BOOL)hidden {
    BOOL previous = self.hidden;
    [super setHidden:hidden];
    if (previous != self.hidden) notifyVisibility(self);
}
@end
BOOL SGRObserveText(UILabel *label, void (^changed)(UILabel *)) {
    ((Caption *)label).changed = changed;
    return YES;
}
@interface CardContent : UIView
@property(nonatomic, copy) void (^laidOut)(UIView *);
@end
@implementation CardContent
- (UITraitCollection *)traitCollection { return [UITraitCollection traitCollectionWithDisplayScale:2]; }
- (void)layoutSubviews { [super layoutSubviews]; if (_laidOut) _laidOut(self); }
@end
BOOL SGRObserveLayout(UIView *view, void (^laidOut)(UIView *)) {
    ((CardContent *)view).laidOut = laidOut;
    return YES;
}

static UIView *child(UIView *parent, Class cls) {
    for (UIView *view in parent.subviews) if ([view isKindOfClass:cls]) return view;
    return nil;
}

static CGFloat channel(CGFloat value) {
    return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4);
}

static CGFloat checkContrast(UILabel *title, UIView *art, UIColor *base, CGFloat target) {
    CAGradientLayer *shade = (id)title.superview.layer;
    HARNESS_CHECK([shade isKindOfClass:CAGradientLayer.class] && !shade.hidden && shade.zPosition > art.layer.zPosition);
    HARNESS_CHECK(CGRectGetMaxY(title.frame) <= shade.bounds.size.height * shade.startPoint.y + 0.001);
    HARNESS_CHECK([title.textColor isEqual:UIColor.whiteColor] && title.alpha == 1);
    UIColor *ink = [UIColor colorWithCGColor:(__bridge CGColorRef)shade.colors.firstObject];
    CGFloat white, alpha;
    HARNESS_CHECK([ink getWhite:&white alpha:&alpha] && white == 0);
    CGFloat r, g, b, opacity;
    HARNESS_CHECK([base getRed:&r green:&g blue:&b alpha:&opacity]);
    CGFloat luminance = 0.2126 * channel(r * (1 - alpha)) + 0.7152 * channel(g * (1 - alpha)) + 0.0722 * channel(b * (1 - alpha));
    HARNESS_CHECK(1.05 / (luminance + 0.05) >= target);
    return alpha;
}

static void checkPhoneGrid(BrowseList *list, BrowseCell *cell, UIView *box, UIView *art, UILabel *title, Caption *native, CAShapeLayer *fill) {
    UIView *content = art.superview;
    list.sectionCounts = @[@5, @4, @21];
    for (NSInteger section = 0; section < 3; section++) {
        BOOL wrapped = section == 1;
        category = wrapped ? UIContentSizeCategoryLarge : UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
        native.text = wrapped ? @"2026 Wrapped 연말결산" : @"나만의 플레이리스트";
        NSInteger count = [list numberOfItemsInSection:section];
        for (NSInteger item = 0; item < count; item++) {
            cell.path = [NSIndexPath indexPathForItem:item inSection:section];
            CGSize size = [list layoutAttributesForItemAtIndexPath:cell.path].size;
            box.bounds = content.bounds = (CGRect){CGPointZero, size};
            BOOL rtl = item % 2;
            content.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
            CGFloat side = section ? 70 : 55;
            art.bounds = CGRectMake(0, 0, side, side);
            // The 105pt tile's rotated bounding box starts at x=113.70, y=18.
            CGFloat trailing = wrapped ? 10.8 : 20;
            art.center = CGPointMake(rtl ? trailing : size.width - trailing, wrapped ? 64.5 : size.height - 28);
            art.transform = CGAffineTransformMakeRotation((rtl ? -25 : 25) * M_PI / 180);
            [box layoutSubviews];
            HARNESS_CHECK(box.layer.cornerRadius == (section ? 12 : 16));
            HARNESS_CHECK((title.superview.layer.borderWidth > 0) == (section == 0));
            HARNESS_CHECK([title.text isEqual:native.text] && !title.superview.hidden && native.alpha == 0);
            HARNESS_CHECK(title.textAlignment == (rtl ? NSTextAlignmentRight : NSTextAlignmentLeft));
            // Separating axes of both rectangles: the card axes and the turned cover's own axes.
            CGRect onCover = [title convertRect:title.bounds toView:art];
            HARNESS_CHECK(!CGRectIntersectsRect(title.frame, art.frame) || !CGRectIntersectsRect(onCover, art.bounds));
            if (wrapped) HARNESS_CHECK(title.bounds.size.width > 97.70);
            HARNESS_CHECK(CGRectContainsRect(CGRectInset(content.bounds, 4, 4), title.frame));
            UILabel *full = [UILabel new];
            full.numberOfLines = 0;
            full.text = native.text;
            full.font = title.font;
            CGFloat needed = [full sizeThatFits:CGSizeMake(title.bounds.size.width, CGFLOAT_MAX)].height;
            HARNESS_CHECK(needed > title.font.lineHeight && needed <= title.bounds.size.height && title.numberOfLines == 2);
        }
    }
    list.sectionCounts = @[@21];
    for (NSInteger item = 0; item < 21; item++) {
        cell.path = [NSIndexPath indexPathForItem:item inSection:0];
        [box layoutSubviews];
        HARNESS_CHECK(box.layer.cornerRadius == (item < 2 ? 16 : 12));
    }
    UIColor *emerald = [UIColor colorWithRed:0.02 green:0.36 blue:0.28 alpha:1];
    for (NSNumber *mode in @[@NO, @YES]) {
        increased = mode.boolValue;
        CGFloat target = increased ? 7 : 4.5;
        CGFloat bright = 1;
        for (UIColor *color in @[UIColor.whiteColor, UIColor.yellowColor, emerald, UIColor.blueColor, UIColor.purpleColor]) {
            fill.fillColor = color.CGColor;
            [box layoutSubviews];
            CGFloat shade = checkContrast(title, art, color, target);
            if (color == UIColor.whiteColor || color == UIColor.yellowColor) bright = MIN(bright, shade);
            else HARNESS_CHECK(shade < bright);
            if (color == emerald) HARNESS_CHECK(shade < 0.25);
        }
    }
    list.sectionCounts = nil;
}

static void checkLaterSection(BrowseList *list, BrowseCell *opening, UIView *firstBox) {
    CGRect bounds = opening.bounds;
    BrowseCell *later = [[BrowseCell alloc] initWithFrame:bounds];
    UIControl *root = [[UIControl alloc] initWithFrame:bounds];
    root.accessibilityIdentifier = @"Components.UI.CategoryCardBrowse";
    [later.contentView addSubview:root];
    UIView *box = [[_TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box alloc] initWithFrame:bounds];
    [root addSubview:box];
    CAShapeLayer *fill = [CAShapeLayer layer];
    fill.fillColor = UIColor.redColor.CGColor;
    [box.layer addSublayer:fill];
    CardContent *content = [[CardContent alloc] initWithFrame:bounds];
    content.clipsToBounds = YES;
    [box addSubview:content];
    later.path = [NSIndexPath indexPathForItem:0 inSection:3];
    [list addSubview:later];
    [box layoutSubviews];
    HARNESS_CHECK(box.layer.cornerRadius == 12 && firstBox.layer.cornerRadius == 16);
    later.path = [NSIndexPath indexPathForItem:1 inSection:3];
    [box layoutSubviews];
    HARNESS_CHECK(box.layer.cornerRadius == 12);
    [opening removeFromSuperview];
    [box layoutSubviews];
    HARNESS_CHECK(box.layer.cornerRadius == 12);
    list.gridSections = [NSIndexSet indexSetWithIndex:3];
    [box layoutSubviews];
    HARNESS_CHECK(box.layer.cornerRadius == 16);
    list.gridSections = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(2, 2)];
    opening.path = [NSIndexPath indexPathForItem:0 inSection:3];
    [list addSubview:opening];
    HARNESS_CHECK(firstBox.layer.cornerRadius == 12);
    [opening removeFromSuperview];
    opening.path = [NSIndexPath indexPathForItem:0 inSection:2];
    [list addSubview:opening];
    HARNESS_CHECK(firstBox.layer.cornerRadius == 16);
    root.accessibilityIdentifier = nil;
    [box layoutSubviews];
    [later removeFromSuperview];
}

int main(void) {
    @autoreleasepool {
        category = UIContentSizeCategoryLarge;
        visibility = [NSMapTable weakToStrongObjectsMapTable];
        CGRect bounds = CGRectMake(0, 0, 177, 108);
        BrowseList *list = [[BrowseList alloc] initWithFrame:CGRectMake(0, 0, 402, 800) collectionViewLayout:[UICollectionViewFlowLayout new]];
        list.accessibilityIdentifier = SGRSearchListIdentifier;
        list.gridSections = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(2, 2)];
        BrowseCell *cell = [[BrowseCell alloc] initWithFrame:bounds];
        UIControl *control = [[UIControl alloc] initWithFrame:bounds];
        [cell.contentView addSubview:control];
        control.accessibilityIdentifier = @"Components.UI.CategoryCardBrowse";
        control.accessibilityLabel = @"Jazz";
        control.accessibilityTraits = UIAccessibilityTraitButton;
        control.isAccessibilityElement = YES;
        _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box *box = [[_TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box alloc] initWithFrame:bounds];
        [control addSubview:box];
        CAShapeLayer *fill = [CAShapeLayer layer];
        fill.fillColor = UIColor.whiteColor.CGColor;
        [box.layer addSublayer:fill];
        CardContent *content = [[CardContent alloc] initWithFrame:bounds];
        content.clipsToBounds = YES;
        content.layer.cornerRadius = 4;
        [box addSubview:content];
        UIView *art = [UIView new];
        art.accessibilityIdentifier = @"Encore.ImageView";
        UIImageView *image = [UIImageView new];
        [art addSubview:image];
        [content addSubview:art];
        SPTEncoreLabel *placeholder = [[SPTEncoreLabel alloc] initWithFrame:CGRectMake(8, 8, 120, 0)];
        placeholder.hidden = YES;
        Caption *empty = [Caption new];
        [placeholder addSubview:empty];
        [content addSubview:placeholder];
        SPTEncoreLabel *holder = [[SPTEncoreLabel alloc] initWithFrame:CGRectMake(8, 8, 120, 18)];
        Caption *native = [Caption new];
        native.text = @"Jazz";
        [holder addSubview:native];
        [content addSubview:holder];
        [box layoutSubviews];
        HARNESS_CHECK(box.layer.cornerRadius == 12);
        cell.path = [NSIndexPath indexPathForItem:0 inSection:2];
        [list addSubview:cell];
        HARNESS_CHECK(box.layer.cornerRadius == 16);
        checkLaterSection(list, cell, box);
        UILabel *title = nil;
        UIView *plate = nil;
        for (UIView *view in content.subviews) {
            if (view == art || view == holder || view == placeholder) continue;
            HARNESS_CHECK(!view.userInteractionEnabled && view.accessibilityElementsHidden);
            if (view.layer.zPosition < 0 && [view.layer isKindOfClass:CAGradientLayer.class]) plate = view;
            if (child(view, UILabel.class)) title = (id)child(view, UILabel.class);
        }
        HARNESS_CHECK(plate && [title.text isEqual:@"Jazz"] && native.alpha == 0);
        HARNESS_CHECK(control.isAccessibilityElement && [control.accessibilityLabel isEqual:@"Jazz"] && control.accessibilityTraits == UIAccessibilityTraitButton);
        HARNESS_CHECK(!title.userInteractionEnabled && title.accessibilityElementsHidden && control.userInteractionEnabled);
        HARNESS_CHECK(box.layer.cornerRadius == 16 && image.layer.cornerRadius == 8 && image.clipsToBounds);
        HARNESS_CHECK(title.superview.layer.borderWidth > 0 && title.frame.origin.x == 16);
        HARNESS_CHECK(child(content, UIVisualEffectView.class).layer.cornerRadius == 16);
        checkContrast(title, art, UIColor.whiteColor, 4.5);
        native.text = nil;
        HARNESS_CHECK(title.superview.hidden && native.alpha == 1 && !title.text.length);
        native.text = @"음악";
        HARNESS_CHECK([title.text isEqual:@"음악"] && native.alpha == 0 && !title.superview.hidden);
        holder.hidden = YES;
        placeholder.frame = holder.frame;
        placeholder.hidden = NO;
        empty.text = @"팟캐스트";
        HARNESS_CHECK([title.text isEqual:@"팟캐스트"] && native.alpha == 1 && empty.alpha == 0);
        holder.hidden = NO;
        native.text = @"Jazz";
        HARNESS_CHECK([title.text isEqual:@"팟캐스트"]);
        placeholder.hidden = YES;
        HARNESS_CHECK([title.text isEqual:@"Jazz"] && native.alpha == 0 && empty.alpha == 1);
        empty.text = @"오디오북";
        HARNESS_CHECK([title.text isEqual:@"Jazz"]);
        placeholder.hidden = NO;
        holder.hidden = YES;
        HARNESS_CHECK([title.text isEqual:@"오디오북"] && native.alpha == 1 && empty.alpha == 0);
        empty.hidden = YES;
        HARNESS_CHECK(title.superview.hidden && empty.alpha == 1);
        empty.hidden = NO;
        HARNESS_CHECK(!title.superview.hidden && empty.alpha == 0);
        [placeholder removeFromSuperview];
        HARNESS_CHECK(!empty.changed && ![visibility objectForKey:empty] && empty.alpha == 1);
        holder.hidden = NO;
        HARNESS_CHECK([title.text isEqual:@"Jazz"] && native.alpha == 0);
        placeholder.hidden = YES;
        [content addSubview:placeholder];
        CGFloat large = title.font.pointSize;
        category = UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
        native.text = @"A long title to wrap";
        HARNESS_CHECK([title.text isEqual:native.text] && title.font.pointSize > large && title.font.pointSize <= 24);
        HARNESS_CHECK(CGRectContainsRect(bounds, title.frame) && title.numberOfLines == 2);
        cell.path = [NSIndexPath indexPathForItem:2 inSection:2];
        category = UIContentSizeCategoryLarge;
        fill.fillColor = UIColor.yellowColor.CGColor;
        increased = YES;
        [content layoutSubviews];
        HARNESS_CHECK(box.layer.cornerRadius == 12 && image.layer.cornerRadius == 6 && title.superview.layer.borderWidth == 0);
        HARNESS_CHECK(child(content, UIVisualEffectView.class).layer.cornerRadius == 12);
        HARNESS_CHECK(title.font.pointSize < large && title.frame.origin.x == 12);
        HARNESS_CHECK(CGColorEqualToColor((__bridge CGColorRef)((CAGradientLayer *)plate.layer).colors.firstObject, fill.fillColor));
        checkContrast(title, art, UIColor.yellowColor, 7);
        box.highlighted = YES;
        HARNESS_CHECK(box.transform.a < 1);
        box.highlighted = NO;
        HARNESS_CHECK(CGAffineTransformIsIdentity(box.transform));
        cell.path = [NSIndexPath indexPathForItem:1 inSection:0];
        content.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
        reduced = YES;
        fill.fillColor = UIColor.blackColor.CGColor;
        [box layoutSubviews];
        HARNESS_CHECK(!child(content, UIVisualEffectView.class) && box.layer.cornerRadius == 16 && title.font.pointSize == large);
        HARNESS_CHECK(title.textAlignment == NSTextAlignmentRight && CGRectGetMaxX(title.frame) == 161);
        checkContrast(title, art, UIColor.blackColor, 7);
        reduced = NO;
        legacy = YES;
        cell.path = nil;
        [box layoutSubviews];
        HARNESS_CHECK(!child(content, UIVisualEffectView.class) && box.layer.cornerRadius == 12);
        legacy = NO;
        list.gridSections = [NSIndexSet indexSetWithIndex:4];
        cell.path = [NSIndexPath indexPathForItem:0 inSection:4];
        box.bounds = content.bounds = CGRectMake(0, 0, 140, 90);
        [box layoutSubviews];
        HARNESS_CHECK(CGRectEqualToRect(plate.frame, box.bounds) && CGRectContainsRect(box.bounds, title.frame));
        HARNESS_CHECK(child(content, UIVisualEffectView.class) && box.layer.cornerRadius == 16);
        checkPhoneGrid(list, cell, box, art, title, native, fill);
        Caption *replacement = [Caption new];
        replacement.text = @"Replacement";
        replacement.alpha = 0.75;
        [native removeFromSuperview];
        HARNESS_CHECK(!native.changed && ![visibility objectForKey:native] && native.alpha == 1);
        [holder addSubview:replacement];
        [box layoutSubviews];
        HARNESS_CHECK(!native.changed && native.alpha == 1 && replacement.changed && replacement.alpha == 0);
        HARNESS_CHECK([title.text isEqual:@"Replacement"]);
        CGAffineTransform resting = CGAffineTransformMakeTranslation(3, 5);
        box.transform = resting;
        animatedLayer = box.layer;
        box.highlighted = YES;
        HARNESS_CHECK([box.layer animationForKey:@"transform"] && !CGAffineTransformEqualToTransform(box.transform, resting));
        CardContent *next = [[CardContent alloc] initWithFrame:box.bounds];
        next.clipsToBounds = YES;
        [content removeFromSuperview];
        [box addSubview:next];
        [box layoutSubviews];
        HARNESS_CHECK(!empty.changed && !replacement.changed && !content.laidOut && replacement.alpha == 0.75 && content.subviews.count == 3);
        HARNESS_CHECK(visibility.count == 1 && next.laidOut && ![box.layer animationForKey:@"transform"]);
        HARNESS_CHECK(CGAffineTransformEqualToTransform(box.transform, resting));
        box.highlighted = NO;
        [next removeFromSuperview];
        [box addSubview:content];
        [box layoutSubviews];
        HARNESS_CHECK(!next.laidOut && next.subviews.count == 0 && replacement.changed && content.laidOut);
        box.highlighted = YES;
        box.highlighted = NO;
        HARNESS_CHECK(pending && [box.layer animationForKey:@"transform"]);
        for (NSString *identifier in @[@"Components.UI.RecentItemRowSearch", @"Components.UI.AutocompleteRowSearch", @"SearchField"]) {
            control.accessibilityIdentifier = identifier;
            [box layoutSubviews];
            native.text = identifier;
            [content layoutSubviews];
            HARNESS_CHECK(content.subviews.count == 3 && replacement.alpha == 0.75 && !fill.hidden);
            HARNESS_CHECK(!empty.changed && !replacement.changed && !content.laidOut && !visibility.count);
            HARNESS_CHECK(![box.layer animationForKey:@"transform"]);
            HARNESS_CHECK(!image.clipsToBounds && image.layer.cornerRadius == 0 && content.layer.cornerRadius == 4);
            HARNESS_CHECK(box.layer.cornerRadius == 0 && !box.clipsToBounds && CGAffineTransformEqualToTransform(box.transform, resting));
        }
        pending(NO);
        pending = nil;
        animatedLayer = nil;
        NSLog(@"PASS search cards");
    }
    return 0;
}
