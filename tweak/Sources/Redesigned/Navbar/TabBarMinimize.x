// What minimizes the glass bar and what brings it back (TabBar.x draws it): a page scrolled down by a
// finger or the fling after it, and scrolled back up or to its top (MinimizeStep.h). After the bar changes some
// other way (a tap on its circle, a tab, the player), only a new touch minimizes it again: the fling still
// running would otherwise undo the tap at once. TabBar.x owns tab and player transitions.
//
// Only a page's own scroll views count: those inside Spotify's tab bar container. The player and the now
// playing bar are outside it, and a shelf scrolling sideways has nothing to scroll down.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRSideways.h"
#import "Navbar.h"
#import "MinimizeStep.h"
#import "Shared/Player/PlayerEvents.h"

static Class sg_containerClass;
static __weak UIScrollView *sg_page;
static __weak UIScrollView *sg_classified;
// Raw view pointers: a parent view in -dealloc removes its scroll view and can trigger -setContentOffset:
// while the parent is still its superview, where forming a weak reference aborts.
static CFMutableSetRef sg_ancestors;
static BOOL sg_inside;
static SGRMinimizeTrack sg_track;
static BOOL sg_waitForTouch;
static BOOL sg_pending;
static CGFloat sg_dragAnchor;
static BOOL sg_dragging;

static void clearClassified(void) {
    sg_classified = nil;
    if (sg_ancestors) CFSetRemoveAllValues(sg_ancestors);
}

static BOOL inContainer(UIView *view) {
    for (UIResponder *r = view.nextResponder; r; r = r.nextResponder) if ([r isKindOfClass:sg_containerClass]) return YES;
    return NO;
}

static CGFloat scrollPosition(UIScrollView *scrollView, CGFloat *range) {
    UIEdgeInsets inset = scrollView.adjustedContentInset;
    *range = scrollView.contentSize.height + inset.top + inset.bottom - scrollView.bounds.size.height;
    return scrollView.contentOffset.y + inset.top;
}

// UIKit can still report dragging during deceleration, after the pan has reset.
static BOOL dragging(UIScrollView *scrollView) {
    return scrollView.isTracking && scrollView.isDragging;
}

static void applyScroll(void) {
    sg_pending = NO;
    UIScrollView *scrollView = sg_page;
    if (!scrollView || !(scrollView == sg_classified ? sg_inside : inContainer(scrollView))) return;
    if (sg_track.minimized != SGRTabBarMinimized()) return;
    CGFloat range;
    CGFloat offset = scrollPosition(scrollView, &range);
    // Rubber-band resistance at the foot isn't travel. A shrinking top inset can briefly put
    // the feed above its new top, so keep the pan direction there without counting the excess.
    if (dragging(scrollView) && offset <= range) {
        offset = fmax(0, offset);
        // A collapsing header can move the content under a steady finger between layout passes.
        // Move the turn by that correction, leaving only the pan's travel toward the threshold.
        CGFloat anchor = offset + [scrollView.panGestureRecognizer translationInView:scrollView.window].y;
        CGFloat turn = sg_track.turn + (sg_dragging ? anchor - sg_dragAnchor : 0);
        // A layout reset to the top is not a return to the top while still dragging forward.
        BOOL advancing = sg_dragging && sg_track.minimized && turn <= offset;
        sg_dragAnchor = anchor;
        sg_dragging = YES;
        sg_track.turn = fmax(0, fmin(range, advancing ? offset : turn));
        if (advancing) return;
    } else sg_dragging = NO;
    BOOL legacy = SGBelowiOS26();
    BOOL minimized = SGRMinimizeStepEx(&sg_track, offset, 0, range, !legacy || SGEnabled(SGRKeyNavbarExpandOnScrollUp));
    BOOL sideways = SGRSideways(scrollView.window);
    if (minimized == SGRTabBarMinimized() || (minimized ? !sideways && !SGEnabled(SGRKeyNavbarMinimize) : sideways)) {
        sg_track.minimized = SGRTabBarMinimized();
        return;
    }
    if (minimized && sg_waitForTouch) return;
    SGRSetTabBarMinimized(minimized, !legacy || !SGRLegacyNowPlayingHeld());
    // A slot that was not ready is not a tab tap: the rest of the fling still counts.
    sg_track.minimized = SGRTabBarMinimized();
}

static void scrolled(UIScrollView *scrollView) {
    // The bar changed some other way (a tab, the player): the scroll counts from here.
    BOOL minimized = SGRTabBarMinimized();
    if (scrollView != sg_page || sg_track.minimized != minimized) {
        CGFloat range;
        CGFloat offset = scrollPosition(scrollView, &range);
        if (scrollView != sg_page && range < kSGRMinimizeRange) return;
        if (scrollView == sg_page) sg_waitForTouch = YES;
        sg_page = scrollView;
        sg_dragging = NO;
        sg_track = (SGRMinimizeTrack){fmax(0, fmin(offset, range)), minimized};
    }
    if (scrollView.isTracking) sg_waitForTouch = NO;
    // A header layout can write several offsets before the row is drawn. A minimize reversed
    // in that pass would expand from circles that were never on screen.
    if (sg_pending) return;
    sg_pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ applyScroll(); });
}

// Moving a wrapper mid-fling does not send didMoveToSuperview to its scroll view.
%hook UIView
- (void)didMoveToSuperview {
    if (sg_classified && sg_ancestors && CFSetContainsValue(sg_ancestors, (__bridge const void *)self)) clearClassified();
    %orig;
}
%end

%hook UIScrollView
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
    BOOL begin = %orig;
    // A wrapper may have changed page without changing our window or superview.
    if (begin && recognizer == self.panGestureRecognizer) {
        if (sg_page == self) sg_dragging = NO;
        if (sg_classified == self) clearClassified();
    }
    return begin;
}
- (void)didMoveToWindow {
    %orig;
    if (sg_classified == self) clearClassified();
}
- (void)setContentOffset:(CGPoint)offset {
    %orig;
    if (SGRUIKitTabBarOn()) return;
    UIScrollView *scroll = (UIScrollView *)self;
    // Off, only a phone on its side minimizes the bar. The count starts afresh once a scroll matters again.
    if (!SGEnabled(SGRKeyNavbarMinimize) && !SGRTabBarMinimized() && !SGRSideways(scroll.window)) {
        if (scroll == sg_page) sg_page = nil;
        return;
    }
    if (sg_classified == scroll && !sg_inside) return;
    if (!scroll.isTracking && !scroll.isDecelerating) return;
    if (scroll != sg_page && dragging(sg_page) && !dragging(scroll) && [scroll isDescendantOfView:sg_page]) return;
    if (sg_classified != scroll) {
        sg_classified = scroll;
        sg_inside = inContainer(scroll);
        if (!sg_ancestors) sg_ancestors = CFSetCreateMutable(NULL, 0, NULL);
        CFSetRemoveAllValues(sg_ancestors);
        for (UIView *view = scroll; view; view = view.superview) CFSetAddValue(sg_ancestors, (__bridge const void *)view);
    }
    if (sg_inside) scrolled(scroll);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    sg_containerClass = NSClassFromString(@"_TtC23NavigationUI_TabBarImpl19TabBarContainerImpl");
    if (!sg_containerClass) return;
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerTransitionNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        sg_waitForTouch = YES;
    }];
}
