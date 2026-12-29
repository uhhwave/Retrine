// Page transitions: coming back to a page that has no navigation bar of its own — Home, the full
// screen search — the page is laid out 54pt low, and drops into place about half a second later.
//
// On older builds Spotify's Liquid Glass path is what does it. -[SPNavigationController
// navigationController:willShowViewController:animated:] settles what the bar is to do, and for a
// page that wants it gone the call that would do it is -[SPNavigationController
// setNavigationBarHidden:]. With +[SPTLiquidGlass isEnabled] answering yes and a transition
// running, that call is not made there: the bar's alpha alone is animated away and the call is left
// to the transition's completion block. So the bar is invisible but still on the controller for the
// whole transition and a while after — measured at 534ms, from willShow to the bar going — and its
// 54pt still count against the page: Home's header lands at y 116 instead of 62 and its list is
// inset 166 instead of 112 (trees/test5.txt against trees/test6.txt, the same screen a moment
// later), until the bar goes and the page jumps up. Liquid Glass is on for iOS 26 unless the app
// opts out in its Info.plist. Spotify 9.2.6 already hides the bar in willShow.
//
// So the bar is taken away at the start of the transition instead: the same call Spotify's own
// completion block makes, made 534ms earlier, while the page is still coming in. Animated, so that
// UIKit takes the bar out over the transition the way the alpha used to and the page has its own
// height from the first frame. Compensating the page instead — handing it those 54pt back as a
// negative additionalSafeAreaInsets — is what this hook did first, and it did nothing at all: the
// page's safe area reads 62 with the bar up, so the 54pt reach the page through Spotify's own
// layout guide (SessionContainerServiceImpl.provideMainContentLayoutGuide, whose observers are told
// through layoutGuideChanged), not through UIKit's safe area, and there is nothing to compensate.
//
// The cost is that the page being left behind is measured against the bar too, and reflows by the
// same 54pt as it slides away under the swipe. It is on its way off screen, which is the better
// place for the jump than the page being arrived at. A canceled swipe puts the bar back on its
// own: Spotify's completion block sees the cancellation and asks for the state again, which for the
// page that stayed is a bar shown.
//
// Tree (trees/test5.txt): UILayoutContainerView holds UINavigationTransitionView and, beside it,
// SPNavigationBar {{0, 62}, {402, 54}} at alpha 0, gone from the tree altogether once the page has
// settled (trees/test6.txt).
#import "Core/SGCore.h"
#import <objc/runtime.h>

// SPNavigationController's own states: 0 shows the bar, 1 gives it the page's own alpha, 2 hides it.
static const NSInteger kBarStateHidden = 2;

// SPTNavigationControllerNavigationBarState, which every page on the stack answers.
@interface UIViewController (SGNavigationBarState)
- (NSInteger)preferredNavigationBarState;
- (BOOL)prefersLiquidGlassNavigationBar;
@end

// The two questions SPNavigationController itself asks the page before it hides the bar: a page
// that asks for the glass bar is given one, however hidden it says it wants the bar to be.
static BOOL wantsNoBar(UIViewController *page) {
    if (![page respondsToSelector:@selector(preferredNavigationBarState)]) return NO;
    if (page.preferredNavigationBarState != kBarStateHidden) return NO;
    return !([page respondsToSelector:@selector(prefersLiquidGlassNavigationBar)] && page.prefersLiquidGlassNavigationBar);
}

// A pressed back button scales around its center. The center, unlike its
// frame origin, moves only when the outgoing bar loses its platter inset.
static CGFloat buttonCenter(UIView *button, UINavigationBar *bar) {
    return CGRectGetMidX([button convertRect:button.bounds toView:bar]);
}

static void preservePlatters(UINavigationController *nav, UIView *button, CGFloat center) {
    static char restoreKey;
    UINavigationBar *bar = nav.navigationBar;
    UIView *host = button;
    while (host && ![NSStringFromClass(host.class) isEqual:@"UIKit.NavigationBarPlatterContainer"]) host = host.superview;
    if (!host) return;
    __block NSValue *restore;
    [nav.transitionCoordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (![button isDescendantOfView:host] || ![host isDescendantOfView:bar]) return;
        CGFloat delta = center - buttonCenter(button, bar);
        if (!delta) return;
        // UIKit rewrites the host's frame and bounds while sliding. Its glass
        // and controls share a layer coordinate space independent of that layout.
        CATransform3D current = host.layer.sublayerTransform;
        NSValue *prior = objc_getAssociatedObject(host, &restoreKey);
        restore = [NSValue valueWithCATransform3D:prior ? prior.CATransform3DValue : current];
        objc_setAssociatedObject(host, &restoreKey, restore, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [UIView performWithoutAnimation:^{
            host.layer.sublayerTransform = CATransform3DTranslate(current, delta, 0, 0);
        }];
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (!restore || objc_getAssociatedObject(host, &restoreKey) != restore) return;
        objc_setAssociatedObject(host, &restoreKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        host.layer.sublayerTransform = restore.CATransform3DValue;
    }];
}

%hook SPNavigationController

- (void)navigationController:(UINavigationController *)controller willShowViewController:(UIViewController *)page animated:(BOOL)animated {
    UINavigationController *nav = (UINavigationController *)self;
    UIView *button = nil;
    CGFloat center = 0;
    if (@available(iOS 26.0, *)) {
        if (animated && !nav.navigationBarHidden) {
            Class buttonClass = NSClassFromString(@"_UIButtonBarButton");
            button = SGFirstView(nav.navigationBar, ^BOOL(UIView *v) { return [v isKindOfClass:buttonClass]; });
            if (button) center = buttonCenter(button, nav.navigationBar);
        }
    }
    %orig;
    if (!nav.navigationBarHidden) {
        if (!wantsNoBar(page)) return;
        SGLog(@"page transition: %@ wants no bar, taking it now rather than at the end", NSStringFromClass(page.class));
        [nav setNavigationBarHidden:YES animated:animated];
    }
    if (button) preservePlatters(nav, button, center);
}

%end

// Spotify adds a whole-stack fade just before pushing or popping Find without
// UIKit animation. It composites the playlist's controls over the search bar;
// Core Animation uses kCATransition even when Spotify supplies a nil key.
static void removePlaylistSearchFade(UINavigationController *nav, UIViewController *search) {
    Class searchClass = SGClassOnce(NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl23FTPSearchViewController"));
    if (![search isKindOfClass:searchClass]) return;
    CALayer *layer = nav.viewIfLoaded.layer;
    CATransition *transition = (id)[layer animationForKey:kCATransition];
    if ([transition isKindOfClass:CATransition.class] && [transition.type isEqual:kCATransitionFade])
        [layer removeAnimationForKey:kCATransition];
}

%group PlaylistSearchTransition
%hook SPNavigationController
- (void)pushViewController:(UIViewController *)page animated:(BOOL)animated {
    if (!animated) removePlaylistSearchFade((UINavigationController *)self, page);
    %orig;
}
- (UIViewController *)popViewControllerAnimated:(BOOL)animated {
    UINavigationController *nav = (UINavigationController *)self;
    if (!animated) removePlaylistSearchFade(nav, nav.topViewController);
    return %orig;
}
%end
%end

%ctor {
    %init;
    if (SGRedesignedUI()) {
        %init(PlaylistSearchTransition);
    }
    SGRequireClasses(@[@"SPNavigationController"]);
}
