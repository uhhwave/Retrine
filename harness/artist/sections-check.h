#import "Core/SGViewTree.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"

static SGBackgroundMode backgroundMode;
SGBackgroundMode SGBackgroundEffectiveMode(void) { return backgroundMode; }
NSNotificationName const SGAppBackgroundChanged = @"SGAppBackgroundChanged";

extern BOOL fixtureReduceTransparency, fixtureContrast;

static void layoutSection(UICollectionViewCell *cell) {
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
}

@interface LikedFixtureList : UICollectionView
@property (nonatomic) BOOL scanned;
@property (nonatomic, strong) UICollectionViewCell *popular;
@end
@implementation LikedFixtureList
- (NSArray<UICollectionViewCell *> *)visibleCells {
    self.scanned = YES;
    return self.popular ? @[self.popular] : @[];
}
@end

static UICollectionViewCell *earlyLikedRow(UIView *page) {
    LikedFixtureList *list = [[LikedFixtureList alloc] initWithFrame:CGRectMake(0, 0, 320, 64)
                                               collectionViewLayout:[UICollectionViewFlowLayout new]];
    [page addSubview:list];
    UICollectionViewCell *cell = (id)box(list, _TtC12Element_List18CollectionViewCell.class, list.bounds, nil);
    UIView *row = box(cell.contentView, UIView.class, cell.bounds, @"Components.UI.LikedSongs.Row");
    box(row, UIButton.class, CGRectMake(12, 8, 48, 48), @"artist-avatar");
    label(row, row.bounds, @"12 liked songs", 15, UIColor.whiteColor, nil);
    layoutSection(cell);
    HARNESS_CHECK(!SGRArtistLikedLabelForPage(page));
    HARNESS_CHECK([row.subviews.firstObject isKindOfClass:UIVisualEffectView.class]);
    return cell;
}

static void verifyLikedRow(UICollectionViewCell *cell, UIView *page, UIView *header, MockArtistPageController *root) {
    LikedFixtureList *list = (id)cell.superview;
    UIView *row = cell.contentView.subviews.firstObject;
    HARNESS_CHECK([SGRArtistLikedLabelForPage(page) isEqual:@"12 liked songs"] && SGRArtistLikedRowForPage(page) == row);
    list.popular = [[UICollectionViewCell alloc] initWithFrame:list.bounds];
    UIView *loaded = box(list.popular.contentView, UIView.class, list.bounds, @"Components.UI.RetrievalRowElementUI_Loaded");
    UIImageView *art = (id)box(loaded, UIImageView.class, CGRectMake(0, 0, 40, 40), nil);
    art.image = veilRedStill();
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    id style = [prefs objectForKey:SGRKeyArtistLikedStyle], hidden = [prefs objectForKey:SGRKeyArtistHideLikedPill];
    SGSetInt(SGRKeyArtistLikedStyle, SGRArtistLikedStylePill);
    list.scanned = NO;
    layoutSection(cell);
    HARNESS_CHECK(!list.scanned);
    UIView *avatar = SGRFindByIdentifier(row, @"artist-avatar", NULL);
    UIView *card = row.subviews.firstObject;
    HARNESS_CHECK([card isKindOfClass:UIVisualEffectView.class] && CGRectContainsRect(card.frame, CGRectInset(avatar.frame, -4, -4)));
    extern NSURL *artistHarnessRoute;
    NSURL *savedRoute = artistHarnessRoute;
    [page bringSubviewToFront:list];
    list.center = CGPointMake(CGRectGetMidX(page.bounds), CGRectGetMidY(page.bounds));
    UIWindow *window = cell.window;
    __block BOOL selected = NO;
    UIControl *action = [UIControl new];
    [action addAction:[UIAction actionWithHandler:^(UIAction *sender) {
        selected = YES;
    }] forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:action];
    for (NSNumber *x in @[@36, @160]) {
        artistHarnessRoute = nil;
        selected = NO;
        action.enabled = YES;
        CGPoint point = [cell convertPoint:CGPointMake(x.doubleValue, 32) toView:window];
        UIView *target = [window hitTest:point withEvent:nil];
        HARNESS_CHECK([target isDescendantOfView:cell] && [list touchesShouldCancelInContentView:target]);
        HARNESS_CHECK(!target.isAccessibilityElement && target.accessibilityElementsHidden);
        SGHarnessTap(window, point);
        HARNESS_AWAIT(selected);
        HARNESS_CHECK(!artistHarnessRoute);
        action.enabled = NO;
        selected = NO;
        SGHarnessTap(window, point);
        HARNESS_AWAIT([artistHarnessRoute.absoluteString isEqual:@"spotify:user:_:collection:artist:7n2wHs1TKAczGzO7Dd2rGr"]);
        HARNESS_CHECK(!selected);
    }
    [action removeFromSuperview];
    artistHarnessRoute = savedRoute;
    list.scanned = NO;
    SGSetInt(SGRKeyArtistLikedStyle, SGRArtistLikedStyleCovers);
    SGSetEnabled(SGRKeyArtistHideLikedPill, YES);
    layoutSection(cell);
    HARNESS_CHECK(!list.scanned);
    SGSetEnabled(SGRKeyArtistHideLikedPill, NO);
    UICollectionViewLayoutAttributes *fit = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:discPath(0)];
    fit.frame = cell.bounds;
    [cell preferredLayoutAttributesFittingAttributes:fit];
    HARNESS_CHECK(!list.scanned && !SGRArtistLikedForPage(page).covers.count);
    layoutSection(cell);
    HARNESS_CHECK(list.scanned && SGRArtistLikedForPage(page).covers.firstObject == art.image);
    HARNESS_CHECK(CGRectContainsRect(row.subviews.firstObject.frame, CGRectInset(avatar.frame, -4, -4)));
    list.scanned = NO;
    layoutSection(cell);
    HARNESS_CHECK(!list.scanned);
    SGSetInt(SGRKeyArtistLikedStyle, SGRArtistLikedStyleHeader);
    layoutSection(cell);
    HARNESS_CHECK(!list.scanned && !SGRArtistLikedForPage(page).covers.count);
    UIView *more = SGRFindByIdentifier(header, @"Components.UI.ContextMenuButton*", NULL);
    NSString *identifier = more.accessibilityIdentifier;
    NSURL *original = root.fixtureURI;
    root.fixtureURI = [NSURL URLWithString:@"spotify:artist:1Xyo4u8uXC1ZmMpatF05PJ"];
    more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-1Xyo4u8uXC1ZmMpatF05PJ";
    HARNESS_CHECK(!SGRArtistLikedLabelForPage(page) && !SGRArtistLikedRowForPage(page));
    [header setNeedsLayout];
    [header layoutIfNeeded];
    layoutSection(cell);
    HARNESS_CHECK(!SGRArtistLikedLabelForPage(page) && !SGRArtistLikedRowForPage(page));
    [list removeFromSuperview];
    [prefs setObject:style forKey:SGRKeyArtistLikedStyle];
    [prefs setObject:hidden forKey:SGRKeyArtistHideLikedPill];
    SGPrefsChanged();
    more.accessibilityIdentifier = identifier;
    root.fixtureURI = original;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(!SGRArtistLikedLabelForPage(page));
}

static CGFloat sectionLinear(CGFloat value) {
    return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4);
}

static UIColor *checkCardInk(UIView *card, UILabel *label, BOOL solid, CGFloat minimum) {
    UIVisualEffectView *pane = (id)card.subviews.firstObject;
    HARNESS_CHECK([pane isKindOfClass:UIVisualEffectView.class] && !!pane.effect == !solid &&
                  !pane.userInteractionEnabled && CGRectEqualToRect(pane.frame, card.bounds));
    HARNESS_CHECK(sameColor(label.textColor, UIColor.whiteColor));
    CAGradientLayer *film = nil;
    for (CALayer *layer in pane.contentView.layer.sublayers)
        if ([layer isKindOfClass:CAGradientLayer.class]) film = (id)layer;
    HARNESS_CHECK(film.colors.count && CGRectEqualToRect(film.frame, card.bounds));
    for (id color in film.colors) {
        CGFloat r, g, b, a;
        HARNESS_CHECK([[UIColor colorWithCGColor:(__bridge CGColorRef)color] getRed:&r green:&g blue:&b alpha:&a]);
        if (solid) HARNESS_CHECK(a == 1);
        CGFloat luminance = 0.2126 * sectionLinear(r * a + 1 - a) + 0.7152 * sectionLinear(g * a + 1 - a) +
                            0.0722 * sectionLinear(b * a + 1 - a);
        HARNESS_CHECK(1.05 / (luminance + 0.05) >= minimum);
    }
    return [UIColor colorWithCGColor:(__bridge CGColorRef)film.colors.firstObject];
}

@interface _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow : UIView @end
@implementation _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow @end
@interface FixtureSwipeView : UIView @end
@implementation FixtureSwipeView @end
@interface _TtCOOOE11Home_ECMKitO19LegacyUI_ECMCoreKit10Components18SectionHeadingHome2UI7Private28NoIntrinsicContentSizeButton : UIButton @end
@implementation _TtCOOOE11Home_ECMKitO19LegacyUI_ECMCoreKit10Components18SectionHeadingHome2UI7Private28NoIntrinsicContentSizeButton @end

static UIView *sectionArrow(UIView *heading) {
    UIView *arrow = nil;
    for (UIView *child in heading.subviews) {
        if (child.hidden || child.alpha == 0) continue;
        if (([child isKindOfClass:UIButton.class] && [(UIButton *)child currentImage]) ||
            ([child isKindOfClass:UIImageView.class] && [(UIImageView *)child image])) {
            HARNESS_CHECK(!arrow);
            arrow = child;
        }
    }
    return arrow;
}

static void verifySections(UIView *page) {
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 180, 320, 112)
                                                collectionViewLayout:[UICollectionViewFlowLayout new]];
    [page addSubview:list];
    UICollectionViewCell *cell = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:list.bounds];
    [list addSubview:cell];
    UIView *element = box(cell.contentView, UIView.class, cell.bounds, nil);
    UIView *card = box(element, UIView.class, CGRectInset(element.bounds, 16, 4), nil);
    card.layer.cornerRadius = 8;
    UIColor *muted = [UIColor colorWithWhite:1 alpha:0.55];
    UILabel *word = label(card, CGRectMake(12, 8, 180, 24), @"Release", 15, muted, @"Encore.Label");
    for (NSString *kind in @[@"Components.UI.AlbumReleaseCard", @"Components.UI.PinnedItemUI", @"Components.UI.UpcomingReleaseRow"]) {
        element.accessibilityIdentifier = kind;
        layoutSection(cell);
        layoutSection(cell);
        HARNESS_CHECK(card.subviews.count == 2);
        UIColor *last = nil;
        for (UIColor *color in @[UIColor.whiteColor, UIColor.blackColor, UIColor.magentaColor]) {
            SGRArtistField(page).overrideColor = color;
            UIColor *tint = checkCardInk(card, word, NO, 4.5);
            HARNESS_CHECK(![tint isEqual:last]);
            last = tint;
        }
        if ([kind isEqual:@"Components.UI.AlbumReleaseCard"]) {
            backgroundMode = SGBackgroundPhoto;
            [NSNotificationCenter.defaultCenter postNotificationName:SGAppBackgroundChanged object:nil];
            UIVisualEffectView *pane = (id)card.subviews.firstObject;
            HARNESS_CHECK(!pane.effect && sameColor(word.textColor, UIColor.whiteColor));
            CAGradientLayer *film = (id)pane.contentView.layer.sublayers.lastObject;
            HARNESS_CHECK(film.colors.count > 0);
            for (id color in film.colors) {
                CGFloat opacity = CGColorGetAlpha((__bridge CGColorRef)color);
                HARNESS_CHECK(opacity > 0 && opacity < 0.5);
            }
            backgroundMode = SGBackgroundDefault;
            [NSNotificationCenter.defaultCenter postNotificationName:SGAppBackgroundChanged object:nil];
            HARNESS_CHECK(sameColor(checkCardInk(card, word, NO, 4.5), last));
        }
        fixtureReduceTransparency = YES;
        [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
        checkCardInk(card, word, YES, 4.5);
        fixtureReduceTransparency = NO;
        fixtureContrast = YES;
        [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil];
        checkCardInk(card, word, YES, 7);
        fixtureContrast = NO;
        element.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI";
        layoutSection(cell);
        HARNESS_CHECK(card.subviews.count == 1 && sameColor(word.textColor, muted));
    }
    element.accessibilityIdentifier = @"Components.UI.PinnedItemUI";
    layoutSection(cell);
    UIColor *pickTint = checkCardInk(card, word, NO, 4.5);
    [element removeFromSuperview];
    Class listRow = _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow.class;
    for (Class type in @[listRow, FixtureSwipeView.class]) {
        UIView *row = box(cell.contentView, type, cell.bounds, @"Components.UI.RetrievalRowElementUI");
        layoutSection(cell);
        row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
        UILabel *pre = label(row, CGRectMake(96, 8, 180, 15), @"New", 12, muted, @"Encore.Label");
        UILabel *album = label(row, CGRectMake(96, 24, 180, 24), @"Record", 16, muted, @"Encore.Label");
        label(row, CGRectMake(96, 48, 180, 16), @"Album", 14, muted, @"Encore.Label");
        if (type == listRow) {
            row.alpha = 0;
            pre.frame = CGRectZero;
            [row setNeedsLayout];
            [row layoutIfNeeded];
            row.alpha = 1;
            pre.frame = pre.superview.bounds;
            HARNESS_CHECK(sameColor(pre.textColor, UIColor.whiteColor));
            HARNESS_CHECK(sameColor(checkCardInk(row, album, NO, 4.5), pickTint));
            pre.superview.alpha = 0;
            [row setNeedsLayout];
            [row layoutIfNeeded];
            HARNESS_CHECK(![row.subviews.firstObject isKindOfClass:UIVisualEffectView.class] && sameColor(album.textColor, muted));
            [cell removeFromSuperview];
            [cell prepareForReuse];
            pre.superview.alpha = 1;
            layoutSection(cell);
            HARNESS_CHECK(sameColor(pre.textColor, muted));
            [list addSubview:cell];
            [cell layoutIfNeeded];
            checkCardInk(row, pre, NO, 4.5);
            pre.superview.hidden = YES;
            [row setNeedsLayout];
            [row layoutIfNeeded];
        } else layoutSection(cell);
        HARNESS_CHECK(![row.subviews.firstObject isKindOfClass:UIVisualEffectView.class] && sameColor(album.textColor, muted));
        [row removeFromSuperview];
    }
    [cell.contentView addSubview:element];
    [card removeFromSuperview];
    element.accessibilityIdentifier = @"Components.UI.SectionHeadingHome";
    element.frame = CGRectMake(0, 0, 320, 44);
    UIButton *button = (id)box(element, _TtCOOOE11Home_ECMKitO19LegacyUI_ECMCoreKit10Components18SectionHeadingHome2UI7Private28NoIntrinsicContentSizeButton.class,
                               CGRectMake(16, 8, 120, 28), nil);
    [button addAction:[UIAction actionWithHandler:^(UIAction *action) {}] forControlEvents:UIControlEventTouchUpInside];
    UILabel *title = label(button, button.bounds, @"Pick", 15, UIColor.whiteColor, @"Encore.Label");
    UIView *column = box(element, UIView.class, CGRectMake(232, 0, 88, 44), nil);
    UIButton *show = (id)box(column, UIButton.class, column.bounds, @"Components.UI.NavigationButtonHome");
    show.accessibilityLabel = @"Show all";
    show.isAccessibilityElement = YES;
    __block BOOL opened = NO;
    [show addAction:[UIAction actionWithHandler:^(UIAction *action) { opened = YES; }]
        forControlEvents:UIControlEventPrimaryActionTriggered];
    column.hidden = YES;
    show.alpha = 0;
    [button layoutIfNeeded];
    layoutSection(cell);
    HARNESS_CHECK(!sectionArrow(element) && !button.accessibilityCustomActions.count);
    column.hidden = NO;
    title.text = @"Releases";
    [button setNeedsLayout];
    layoutSection(cell);
    UIView *arrow = sectionArrow(element);
    HARNESS_CHECK(arrow && !arrow.isAccessibilityElement && [button.accessibilityCustomActions.firstObject.name isEqual:@"Show all"]);
    SGHarnessTap(title.window, [title convertPoint:CGPointMake(12, 12) toView:nil]);
    HARNESS_AWAIT(opened);
    element.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    button.frame = CGRectMake(184, 8, 120, 28);
    column.frame = CGRectMake(0, 0, 88, 44);
    layoutSection(cell);
    UIView *visibleTitle = SGFirstView(button, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && view.alpha && [((UILabel *)view).text isEqual:@"Releases"];
    });
    HARNESS_CHECK(sectionArrow(element) && visibleTitle &&
                  CGRectGetMaxX(arrow.frame) <= CGRectGetMinX([visibleTitle convertRect:visibleTitle.bounds toView:element]));
    column.hidden = YES;
    title.text = @"Popular";
    [button setNeedsLayout];
    layoutSection(cell);
    HARNESS_CHECK(!sectionArrow(element) && !button.accessibilityCustomActions.count);
    NSLog(@"[harness] PASS artist sections: cards, contrast, reuse, heading tap, exclusions and RTL");
    exit(0);
}
