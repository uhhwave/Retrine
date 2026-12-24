// The player's open and close, told from the appearance callbacks of a controller inside the player,
// which UIKit sends as the presentation or the dismissal begins, whatever animates it; the transition
// coordinator says when it is over, a canceled swipe included. Spotify 9.1.78 presents the player
// through SPTBarInteractivePresentationController, never through NowPlaying_ViewPageImpl's
// Show/CloseFullscreenAnimatedTransitioning animators, whose hooks never once fired.
#import "Core/SGCore.h"
#import "PlayerEvents.h"

NSString *const SGPlayerTransitionNotification = @"spotifyglass.playerTransition";
NSString *const SGPlayerTransitionEndedNotification = @"spotifyglass.playerTransitionEnded";
static CFTimeInterval sg_transitionEnds;
static BOOL sg_interactiveClose;
static NSUInteger sg_transitionGeneration;
static BOOL sg_playerOpen;
BOOL SGPlayerIsOpen(void) { return sg_playerOpen; }
static __weak id<UIViewControllerTransitionCoordinator> sg_coordinator;

static void postTransition(NSString *name) {
    [NSNotificationCenter.defaultCenter postNotificationName:name object:nil
        userInfo:@{@"generation": @(sg_transitionGeneration), @"open": @(sg_playerOpen)}];
}

CFTimeInterval SGPlayerTransitionEnds(void) {
    return sg_transitionEnds > CACurrentMediaTime() ? sg_transitionEnds : 0;
}

CFTimeInterval SGPlayerRenderHoldEnds(void) {
    return sg_interactiveClose ? 0 : SGPlayerTransitionEnds();
}

static void announceTransition(UIViewController *unit, BOOL animated, BOOL opening, NSString *what) {
    id<UIViewControllerTransitionCoordinator> coordinator = unit.transitionCoordinator;
    // UIKit can send the inverse appearance callback on the same interactive cancellation.
    if (animated && coordinator && coordinator == sg_coordinator) return;
    sg_coordinator = animated ? coordinator : nil;
    NSUInteger generation = ++sg_transitionGeneration;
    BOOL wasActive = sg_transitionEnds > 0;
    BOOL stateChanged = sg_playerOpen != opening;
    sg_playerOpen = opening;
    sg_interactiveClose = animated && !opening && coordinator.initiallyInteractive;
    if (!animated || !coordinator) {
        sg_transitionEnds = 0;
        if (wasActive || stateChanged) postTransition(SGPlayerTransitionEndedNotification);
        return;
    }
    NSTimeInterval duration = MAX(0.1, coordinator.transitionDuration);
    sg_transitionEnds = CACurrentMediaTime() + duration;
    postTransition(SGPlayerTransitionNotification);
    [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (generation != sg_transitionGeneration) return;
        sg_coordinator = nil;
        sg_interactiveClose = NO;
        sg_transitionEnds = 0;
        if (context.isCancelled) sg_playerOpen = !opening;
        postTransition(SGPlayerTransitionEndedNotification);
    }];
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"player %@ over %.2fs, by its appearance callbacks", what, duration); });
}

%hook _TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    announceTransition((UIViewController *)self, animated, YES, @"opens");
}
- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    announceTransition((UIViewController *)self, animated, NO, @"closes");
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"_TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController"]);
}
