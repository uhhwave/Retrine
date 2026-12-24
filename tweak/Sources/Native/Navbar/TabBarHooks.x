// What drives the native look's navbar: Spotify's tab bar composed on its layout passes (Navbar.x),
// holding Home opens Mod Settings, and the double taps and holds the user set (TapActions.h).
//
// Tree (trees/home.txt): NavigationUI_TabBarImpl.TabBarView > TabBarCompactView > UIStackView of
//   ElementContentView<TabBarItemElement>, each with an SPTEncoreIconView and an SPTEncoreLabel.
#import "Core/SGCore.h"
#import "Navbar.h"
#import "Shared/Gestures/TapActions.h"
#import "Shared/Navigation/BarTabs.h"
#import "Shared/Navigation/TabItems.h"
#import "Settings/SGPage.h"

@interface SGHomeHold : UILongPressGestureRecognizer
@end

@implementation SGHomeHold
+ (void)held:(SGHomeHold *)hold {
    if (hold.state == UIGestureRecognizerStateBegan) SGOpenModSettings(hold.view);
}
@end

// On Spotify's own bar a hold that begins fails the item's tap recognizer, so Home is not tapped too.
static void holdHome(UIView *stockBar) {
    UIView *home = SGStockHomeTab(stockBar);
    if (!home) return;
    for (UIGestureRecognizer *recognizer in home.gestureRecognizers) {
        if ([recognizer isKindOfClass:SGHomeHold.class]) return;
    }
    [home addGestureRecognizer:[[SGHomeHold alloc] initWithTarget:SGHomeHold.class action:@selector(held:)]];
}

static void takeTaps(UIView *stockBar) {
    static BOOL took;
    if (!took && !SGTapAnySet()) return;
    took = YES;
    for (UIView *item in SGRowIn(stockBar).arrangedSubviews) {
        NSString *ident = SGBarTabID(item);
        if (!ident) continue;
        SGTapAttach(item, ident);
        SGTapSpeakIn(item, ident);
    }
}

static void SGRequestTabBarLayout(UIView *bar) {
    static char pendingKey;
    if (objc_getAssociatedObject(bar, &pendingKey)) return;
    objc_setAssociatedObject(bar, &pendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dispatch_async(dispatch_get_main_queue(), ^{
        objc_setAssociatedObject(bar, &pendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGComposeTabBar(bar);
        holdHome(bar);
        takeTaps(bar);
    });
}

%hook _TtC23NavigationUI_TabBarImpl10TabBarView
- (void)layoutSubviews {
    %orig;
    SGRequestTabBarLayout((UIView *)self);
}
%end

// The bar's own pass runs before Spotify has filled the row; the items lay out as they arrive.
static void itemDidLayOut(UIView *item) {
    UIView *bar = SGStockBarOfTab(item);
    if (!bar) return;
    SGRequestTabBarLayout(bar);
}

%hook _TtC23NavigationUI_TabBarImpl21TabBarItemElementView
- (void)layoutSubviews {
    %orig;
    itemDidLayOut((UIView *)self);
}
%end

%hook _TtC25CreateMenu_TabBarItemImpl24CreateMenuTabBarItemView
- (void)layoutSubviews {
    %orig;
    itemDidLayOut((UIView *)self);
}
%end

%ctor {
    if (!SGNativeUI()) return;
    %init;
    SGRequireClasses(@[
        @"_TtC23NavigationUI_TabBarImpl10TabBarView",
        @"_TtC23NavigationUI_TabBarImpl21TabBarItemElementView",
        @"_TtC25CreateMenu_TabBarItemImpl24CreateMenuTabBarItemView",
    ]);
}
