#import "Core/SGCore.h"
#import "Navbar.h"
#import "NavbarRadio.h"
#import "BarTint.h"
#import "TabBarLegacy.h"
#import "Redesigned/Radio/RadioBrowser.h"
#import "Settings/SGPage.h"
#import "Shared/Gestures/TapActions.h"
#import "Shared/Navigation/BarTabs.h"
#import "Shared/Navigation/StartPage.h"
#import <objc/message.h>

// Spotify's NativeTabBarContainer inherits iOS 18's UITabBarController. It uses the same tabs at the side and the foot.
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

@interface UITab (SGRNewerUIKit)
@property (nonatomic, strong, nullable) UIImage *selectedImage;
@end
@interface UITabBarController (SGRNewerUIKit)
@property (nonatomic, copy, nullable) NSString *prominentTabIdentifier;
@end
@interface _TtC23NavigationUI_TabBarImpl21NativeTabBarContainer : UITabBarController <UITabBarControllerDelegate>
@end
typedef _TtC23NavigationUI_TabBarImpl21NativeTabBarContainer SGRNativeContainer;

@interface SGRSystemTabs : NSObject
@property (nonatomic, weak) SGRNativeContainer *container;
@property (nonatomic, copy) NSArray<UITab *> *stock;
@property (nonatomic, copy) NSString *prominent;
@property (nonatomic, copy) NSDictionary<NSString *, UITab *> *added;
@property (nonatomic, weak) UITab *lastStock;
@property (nonatomic) BOOL applying, started, leaving, holding;
@property (nonatomic, strong) UIControl *launch;
@end

static __weak SGRSystemTabs *current;
static char kState, kTitle, kImage, kSelected, kEntry, kLink, kHold, kSwipeUp, kSwipeLeft, kSwipeRight;

BOOL SGRSystemTabBarOn(void) {
    return current.container != nil;
}

static NSString *stockTitle(UITab *tab) {
    return objc_getAssociatedObject(tab, &kTitle);
}

static NSString *place(UITab *tab) {
    if (!tab) return nil;
    NSString *title = stockTitle(tab);
    return title ? SGBarStockTabID(title, tab.identifier) : tab.identifier;
}

static BOOL pageTab(UITab *tab) {
    if (!tab) return NO;
    NSString *ident = place(tab);
    return stockTitle(tab) && ![ident isEqual:@"tab:create"] && ![ident isEqual:@"tab:upsell"];
}

static UITab *stockNamed(NSString *name) {
    for (UITab *tab in current.stock) if ([stockTitle(tab) isEqual:name]) return tab;
    return nil;
}

UIImage *SGRSystemTabGlyph(NSString *title, BOOL active) {
    UITab *tab = stockNamed(title);
    return (active ? objc_getAssociatedObject(tab, &kSelected) : nil) ?: objc_getAssociatedObject(tab, &kImage);
}

NSArray *SGRSystemTabGroups(NSArray *visible) {
    NSMutableArray *main = [visible[0] mutableCopy], *apart = [visible[1] mutableCopy];
    SGRLimitDetachedPresentation(main, apart);
    if (!apart.count && current.prominent && !SGRUIKitTabBarOn()) {
        for (NSDictionary *entry in main.copy) {
            if (entry[SGRNavbarURI] || ![stockNamed(entry[SGRNavbarID]).identifier isEqual:current.prominent]) continue;
            [main removeObject:entry];
            [apart addObject:entry];
            break;
        }
    }
    // A link and Create have no page of their own. UIKit needs a stock page even with those alone enabled.
    for (NSDictionary *entry in [main arrayByAddingObjectsFromArray:apart]) {
        if (!entry[SGRNavbarURI] && pageTab(stockNamed(entry[SGRNavbarID]))) return @[main, apart];
    }
    for (UITab *tab in current.stock) if (pageTab(tab)) {
        [main insertObject:@{SGRNavbarID:stockTitle(tab)} atIndex:0];
        break;
    }
    return @[main, apart];
}

static UIView *buttonFor(UITab *tab) {
    SEL linked = NSSelectorFromString(@"_linkedTabBarItem"), view = NSSelectorFromString(@"view");
    if (![tab respondsToSelector:linked]) return nil;
    id item = ((id (*)(id, SEL))objc_msgSend)(tab, linked);
    if (![item respondsToSelector:view]) return nil;
    id button = ((id (*)(id, SEL))objc_msgSend)(item, view);
    return [button isKindOfClass:UIView.class] ? button : nil;
}

static UITab *tabForButton(UIView *button) {
    for (UITab *tab in current.container.tabs) if (buttonFor(tab) == button) return tab;
    return nil;
}

static void styleSelection(UITabBarAppearance *appearance, UIColor *color) {
    for (UITabBarItemAppearance *items in @[appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance,
                                           appearance.compactInlineLayoutAppearance]) {
        items.selected.iconColor = color;
        NSMutableDictionary *title = items.selected.titleTextAttributes.mutableCopy ?: [NSMutableDictionary dictionary];
        title[NSForegroundColorAttributeName] = color;
        items.selected.titleTextAttributes = title;
    }
}

@implementation SGRSystemTabs

- (void)remember:(NSArray<UITab *> *)tabs {
    NSMutableArray *titles = [NSMutableArray array];
    NSMutableDictionary *uris = [NSMutableDictionary dictionary];
    for (UITab *tab in tabs) {
        if (!stockTitle(tab)) {
            objc_setAssociatedObject(tab, &kTitle, tab.title, OBJC_ASSOCIATION_COPY_NONATOMIC);
            objc_setAssociatedObject(tab, &kImage, tab.image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (@available(iOS 26.1, *)) objc_setAssociatedObject(tab, &kSelected, tab.selectedImage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        NSString *title = stockTitle(tab);
        [titles addObject:title];
        uris[title] = tab.identifier;
    }
    self.stock = tabs;
    SGRObserveNavbarStock(titles, YES);
    self.applying = YES;
    SGRSetNavbarStockURIs(uris);
    self.applying = NO;
}

- (UITab *)addedTab:(NSDictionary *)entry {
    NSString *ident = entry[SGRNavbarID];
    UITab *tab = self.added[ident];
    if (!tab) tab = [[UITab alloc] initWithTitle:@"" image:nil identifier:ident viewControllerProvider:^UIViewController *(UITab *made) {
        if ([made.identifier isEqual:SGRRadioTabID]) return [SGRRadioBrowser new];
        return [UIViewController new];
    }];
    NSDictionary *old = objc_getAssociatedObject(tab, &kEntry);
    if (entry[SGRNavbarURI] && ![entry[SGRNavbarURI] isEqual:old[SGRNavbarURI]])
        objc_setAssociatedObject(tab, &kLink, SGRNavbarLinkControl(entry), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(tab, &kEntry, entry, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return tab;
}

- (void)dress:(UITab *)tab entry:(NSDictionary *)entry {
    NSString *name = SGRNavbarEntryTitle(entry);
    tab.title = SGHidden(SGRKeyNavbarHideLabels) ? @"" : name;
    tab.accessibilityLabel = name;
    if (SGRUIKitTabBarOn()) {
        tab.image = [SGRNavbarGlyph(entry, NO) imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        if (@available(iOS 26.1, *))
            tab.selectedImage = [SGRNavbarGlyph(entry, YES) imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        return;
    }
    // The sidebar ignores bar tint; color the actual images as well.
    UIColor *ink = SGRTabTintInk();
    tab.image = [SGRNavbarGlyph(entry, NO) imageWithTintColor:ink ?: SGRBarTextInk(NO) renderingMode:UIImageRenderingModeAlwaysOriginal];
    if (@available(iOS 26.1, *))
        tab.selectedImage = [SGRNavbarGlyph(entry, YES) imageWithTintColor:ink ?: SGRBarSelectedInk() renderingMode:UIImageRenderingModeAlwaysOriginal];
}

- (void)refresh {
    SGRNativeContainer *container = self.container;
    if (self.applying || !container.isViewLoaded || !self.stock.count) return;
    self.applying = YES;
    NSArray *stock = SGRCurrentNavbarStock(NO);
    NSArray *groups = SGRVisibleNavbarGroups(SGRReadNavbarGroups(NSUserDefaults.standardUserDefaults, stock), stock, SGEnabled(SGRKeyNavbar), NULL);
    NSDictionary *radio = nil;
    groups = SGRSystemTabGroups(SGRNavbarWithRadio(groups, &radio));
    NSMutableArray<UITab *> *tabs = [NSMutableArray array];
    NSMutableDictionary *added = [NSMutableDictionary dictionary];
    NSString *prominent = nil;
    UITab *first = nil;
    for (NSArray *group in groups) for (NSDictionary *entry in group) {
        NSString *ident = entry[SGRNavbarID];
        UITab *tab;
        if (entry[SGRNavbarURI] || entry == radio) {
            tab = [self addedTab:entry];
            added[ident] = tab;
        } else tab = stockNamed(ident);
        if (!tab) continue;
        [tabs addObject:tab];
        [self dress:tab entry:entry];
        if (!first && pageTab(tab)) first = tab;
        if (group == groups[1]) prominent = tab.identifier;
    }
    self.added = added;
    UITab *open = container.selectedTab;
    // Hiding the settings page's own tab must not dismiss the editor.
    self.leaving = self.started && pageTab(open) && [self.stock containsObject:open] && ![tabs containsObject:open];
    if (self.leaving) [tabs addObject:open];
    self.started = YES;
    if ([open.identifier isEqual:SGRRadioTabID] && ![tabs containsObject:open] && first)
        container.selectedTab = [tabs containsObject:self.lastStock] ? self.lastStock : first;
    if (first && ![container.tabs isEqualToArray:tabs]) {
        if (container.view.window && [[NSSet setWithArray:container.tabs] isEqualToSet:[NSSet setWithArray:tabs]]) {
            // A sidebar ignores a pure reorder until a tab appears or disappears.
            NSMutableArray *fewer = [tabs mutableCopy];
            [fewer removeObjectAtIndex:tabs.firstObject == open ? 1 : 0];
            container.tabs = fewer;
            [CATransaction flush];
        }
        container.tabs = tabs;
    }
    if ([open.identifier isEqual:SGRRadioTabID] && [tabs containsObject:open]) container.selectedTab = open;
    else if (first && (![tabs containsObject:container.selectedTab] || !pageTab(container.selectedTab))) container.selectedTab = first;
    if (@available(iOS 27.0, *)) {
        if (prominent != container.prominentTabIdentifier && ![prominent isEqual:container.prominentTabIdentifier])
            container.prominentTabIdentifier = prominent;
    }
    UITabBar *bar = container.tabBar;
    SGRStyleTabBar(bar);
    if (SGRUIKitTabBarOn()) {
        bar.tintAdjustmentMode = UIViewTintAdjustmentModeNormal;
        UITabBarAppearance *standard = bar.standardAppearance.copy;
        styleSelection(standard, bar.tintColor);
        bar.standardAppearance = standard;
        UITabBarAppearance *edge = bar.scrollEdgeAppearance.copy;
        if (edge) {
            styleSelection(edge, bar.tintColor);
            bar.scrollEdgeAppearance = edge;
        }
    }
    [container.view setNeedsLayout];
    self.applying = NO;
}

- (BOOL)selectRadio:(UITab *)tab tapped:(BOOL)tapped {
    if (SGRRadioLocation() != SGRRadioTab) return NO;
    UITab *previous = self.container.selectedTab;
    if (previous == tab) {
        if (tapped) [(SGRRadioBrowser *)tab.viewController scrollToTop];
        return NO;
    }
    if (pageTab(previous)) self.lastStock = previous;
    SGRNavbarForgetTab();
    if (tapped) SGRPlayTabSelection();
    return YES;
}

- (void)open:(UITab *)tab tapped:(BOOL)tapped {
    SGRNativeContainer *container = self.container;
    if (![container.tabs containsObject:tab]) return;
    NSDictionary *entry = objc_getAssociatedObject(tab, &kEntry);
    if (entry) {
        UIControl *link = objc_getAssociatedObject(tab, &kLink);
        if (!link) {
            if ([self selectRadio:tab tapped:tapped]) container.selectedTab = tab;
        } else {
            if ([container.selectedTab.identifier isEqual:SGRRadioTabID]) {
                UITab *stock = self.lastStock;
                if (![container.tabs containsObject:stock])
                    for (UITab *candidate in container.tabs) if (pageTab(candidate)) { stock = candidate; break; }
                container.selectedTab = stock;
            }
            if (tapped && link != SGRNavbarLitTab()) SGRPlayTabSelection();
            [link sendActionsForControlEvents:UIControlEventTouchUpInside];
        }
        return;
    }
    UITab *previous = container.selectedTab;
    self.applying = YES;
    BOOL opens = [container tabBarController:container shouldSelectTab:tab];
    self.applying = NO;
    if (!opens) return;
    SGRNavbarForgetTab();
    if (previous == tab) {
        if (tapped && [tab.viewController isKindOfClass:UINavigationController.class])
            [(UINavigationController *)tab.viewController popToRootViewControllerAnimated:YES];
        return;
    }
    container.selectedTab = tab;
    [container tabBarController:container didSelectTab:tab previousTab:previous];
    if (tapped) [self switched:tab];
}

- (void)switched:(UITab *)tab {
    if (!pageTab(tab)) return;
    SGRPlayTabSelection();
    if (![place(tab) isEqual:@"tab:search"]) return;
    __weak SGRNativeContainer *container = self.container;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (container.selectedTab == tab) SGRActivateSearch(container.viewIfLoaded.window);
    });
}

- (void)placeStartPage {
    if (self.applying) return;
    if (!SGStartPagePending) {
        [_launch removeFromSuperview];
        _launch = nil;
        return;
    }
    NSString *wanted = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyStartPage];
    UITab *match = nil;
    for (UITab *tab in self.container.tabs) if ([place(tab) isEqual:wanted]) match = tab;
    if (match != objc_getAssociatedObject(_launch, &kEntry)) {
        [_launch removeFromSuperview];
        _launch = nil;
        if (match) {
            // StartPage owns link readiness, touch cancellation and timeout. Give it the same control route as an added tab.
            _launch = [UIControl new];
            _launch.userInteractionEnabled = NO;
            _launch.accessibilityElementsHidden = YES;
            objc_setAssociatedObject(_launch, &kEntry, match, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak typeof(self) weakSelf = self;
            [_launch addAction:[UIAction actionWithHandler:^(UIAction *action) {
                [weakSelf open:match tapped:NO];
                [weakSelf.launch removeFromSuperview];
                weakSelf.launch = nil;
            }] forControlEvents:UIControlEventTouchUpInside];
            [self.container.view addSubview:_launch];
            NSDictionary *entry = objc_getAssociatedObject(match, &kEntry);
            SGBarTabPlaced(wanted, entry[SGRNavbarURI], _launch);
        }
    }
    SGStartPageTabsPlaced();
}

- (void)held:(UILongPressGestureRecognizer *)hold {
    if (hold.state == UIGestureRecognizerStateBegan) {
        self.holding = YES;
        NSString *ident = place(tabForButton(hold.view));
        if ([ident isEqual:@"tab:home"]) SGOpenModSettings(self.container.selectedViewController.view);
        else SGTapHeld(ident);
    } else if (hold.state != UIGestureRecognizerStateChanged) {
        dispatch_async(dispatch_get_main_queue(), ^{ self.holding = NO; });
    }
}

- (void)swiped:(UISwipeGestureRecognizer *)swipe {
    if (swipe.state != UIGestureRecognizerStateEnded) return;
    NSString *ident = place(tabForButton(swipe.view));
    SGTapKind kind = swipe.direction == UISwipeGestureRecognizerDirectionUp ? SGTapSwipeUp : SGTapSwipeSide;
    SGTapSwiped(ident, kind);
}

- (void)syncSwipeOn:(UIView *)button direction:(UISwipeGestureRecognizerDirection)direction key:(const void *)key enabled:(BOOL)enabled {
    UISwipeGestureRecognizer *swipe = objc_getAssociatedObject(button, key);
    if (!swipe && enabled) {
        swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swiped:)];
        swipe.direction = direction;
        objc_setAssociatedObject(button, key, swipe, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [button addGestureRecognizer:swipe];
    }
    if (swipe && swipe.enabled != enabled) swipe.enabled = enabled;
}

- (void)layout {
    if (self.applying) return;
    SGRNativeContainer *container = self.container;
    NSMutableSet *styled = [NSMutableSet set];
    for (UITab *tab in container.tabs) {
        UIView *button = buttonFor(tab);
        if (!button) continue;
        NSString *ident = place(tab);
        SGTapSpeak(button, ident);
        UILongPressGestureRecognizer *hold = objc_getAssociatedObject(button, &kHold);
        BOOL wanted = [ident isEqual:@"tab:home"] || SGTapActionOf(ident, SGTapHold) != SGGestureNothing;
        if (!hold && wanted) {
            hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)];
            objc_setAssociatedObject(button, &kHold, hold, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [button addGestureRecognizer:hold];
        }
        if (hold.enabled != wanted) hold.enabled = wanted;
        BOOL wantUp = SGTapActionOf(ident, SGTapSwipeUp) != SGGestureNothing;
        BOOL wantSide = SGTapActionOf(ident, SGTapSwipeSide) != SGGestureNothing;
        [self syncSwipeOn:button direction:UISwipeGestureRecognizerDirectionUp key:&kSwipeUp enabled:wantUp];
        [self syncSwipeOn:button direction:UISwipeGestureRecognizerDirectionLeft key:&kSwipeLeft enabled:wantSide];
        [self syncSwipeOn:button direction:UISwipeGestureRecognizerDirectionRight key:&kSwipeRight enabled:wantSide];
        UIView *plate = button.superview;
        while (plate && !SGClassEndsWith(plate.class, @"PlatterView")) plate = plate.superview;
        while (plate && SGClassEndsWith(plate.superview.class, @"PlatterView")) plate = plate.superview;
        if (plate && ![styled containsObject:plate] && SGShownUnder(plate, container.tabBar)) {
            [styled addObject:plate];
            UIUserInterfaceStyle style = container.tabBar.overrideUserInterfaceStyle;
            if (plate.overrideUserInterfaceStyle != style) plate.overrideUserInterfaceStyle = style;
            SGRStyleTabPlatter(plate);
        }
        BOOL prominent = NO;
        if (@available(iOS 27.0, *)) prominent = [tab.identifier isEqual:container.prominentTabIdentifier];
        if (!prominent && tab.title.length && [button isDescendantOfView:container.tabBar]) {
            UIView *name = SGFirstView(button, ^BOOL(UIView *view) { return SGClassNamed(view.class, @"TitleWrapperView"); });
            if (name && name.alpha < 1) name.alpha = 1;
        }
    }
    if (SGRUIKitTabBarMinimized()) for (UIView *view in container.tabBar.subviews) {
        if (view.hidden) continue;
        for (UIView *plate in [@[view] arrayByAddingObjectsFromArray:view.subviews]) {
            if (plate.hidden || !SGClassEndsWith(plate.class, @"PlatterView") || [styled containsObject:plate]) continue;
            [styled addObject:plate];
            UIUserInterfaceStyle style = container.tabBar.overrideUserInterfaceStyle;
            if (plate.overrideUserInterfaceStyle != style) plate.overrideUserInterfaceStyle = style;
            SGRStyleTabPlatter(plate);
        }
    }
    [self placeStartPage];
}
@end

void SGRRefreshSystemTabBar(void) {
    [current refresh];
}

static SGRSystemTabs *state(SGRNativeContainer *container) {
    SGRSystemTabs *tabs = objc_getAssociatedObject(container, &kState);
    if (!tabs) {
        tabs = [SGRSystemTabs new];
        tabs.container = container;
        objc_setAssociatedObject(container, &kState, tabs, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        current = tabs;
    }
    return tabs;
}

%hook _TtC23NavigationUI_TabBarImpl21NativeTabBarContainer
- (void)setTabs:(NSArray<UITab *> *)tabs {
    SGRSystemTabs *owner = state(self);
    if (!owner.applying) [owner remember:tabs];
    %orig;
    if (!owner.applying) [owner refresh];
}
- (void)viewDidLoad {
    %orig;
    SGRSystemTabs *owner = state(self);
    if (!owner.stock) [owner remember:self.tabs];
    if (@available(iOS 27.0, *)) if (!owner.prominent) owner.prominent = self.prominentTabIdentifier;
    [owner refresh];
    SGRUIKitTabBarLoaded(self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    [state(self) layout];
    SGRUIKitTabBarLaidOut();
}
- (BOOL)tabBarController:(UITabBarController *)controller shouldSelectTab:(UITab *)tab {
    SGRSystemTabs *owner = state(self);
    if (owner.applying) {
        if (objc_getAssociatedObject(tab, &kEntry)) return [tab.identifier isEqual:SGRRadioTabID];
        return %orig;
    }
    if (owner.holding) return NO;
    __weak SGRSystemTabs *weakOwner = owner;
    if (SGTapWaits(place(tab), ^{ [weakOwner open:tab tapped:YES]; }, nil)) return NO;
    if ([tab.identifier isEqual:SGRRadioTabID]) return [owner selectRadio:tab tapped:YES];
    if (objc_getAssociatedObject(tab, &kEntry)) {
        [owner open:tab tapped:YES];
        return NO;
    }
    BOOL again = tab == self.selectedTab;
    if (again) SGRWatchTabReturnToTop(tab.viewController);
    BOOL opens = %orig;
    if (opens) {
        SGRNavbarForgetTab();
        if (!again) [owner switched:tab];
    }
    return opens;
}
- (void)tabBarController:(UITabBarController *)controller didSelectTab:(UITab *)tab previousTab:(UITab *)previous {
    SGRSystemTabs *owner = state(self);
    if (!objc_getAssociatedObject(tab, &kEntry)) {
        UITab *prior = objc_getAssociatedObject(previous, &kEntry) ? owner.lastStock : previous;
        %orig(controller, tab, prior);
    }
    if (owner.leaving) dispatch_async(dispatch_get_main_queue(), ^{ [owner refresh]; });
}
%end

%group SGRProminentTab
%hook _TtC23NavigationUI_TabBarImpl21NativeTabBarContainer
- (void)setProminentTabIdentifier:(NSString *)identifier {
    SGRSystemTabs *owner = state(self);
    if (!owner.applying) owner.prominent = identifier;
    %orig;
    if (!owner.applying) [owner refresh];
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (@available(iOS 18.0, *)) {
        Class cls = NSClassFromString(@"_TtC23NavigationUI_TabBarImpl21NativeTabBarContainer");
        if (![cls isSubclassOfClass:UITabBarController.class] ||
            ![cls instancesRespondToSelector:@selector(tabBarController:shouldSelectTab:)] ||
            ![cls instancesRespondToSelector:@selector(tabBarController:didSelectTab:previousTab:)]) return;
        %init;
        if (@available(iOS 27.0, *)) %init(SGRProminentTab);
        for (NSString *name in @[SGRKeyTabTint, SGRAccentDidChangeNotification, UIAccessibilityReduceTransparencyStatusDidChangeNotification, SGPageThemeDidChange]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                SGRRefreshSystemTabBar();
            }];
        }
    }
}
