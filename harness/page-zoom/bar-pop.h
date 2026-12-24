#import "Core/SGViewTree.h"

static void collectBarButtons(UIView *view, UINavigationBar *bar, NSMutableArray<NSNumber *> *positions) {
    if ([view isKindOfClass:NSClassFromString(@"_UIButtonBarButton")]) {
        [positions addObject:@(CGRectGetMinX([view convertRect:view.bounds toView:bar]))];
        return;
    }
    for (UIView *child in view.subviews) collectBarButtons(child, bar, positions);
}

static NSArray<NSNumber *> *buttonPositions(UINavigationBar *bar) {
    NSMutableArray *positions = [NSMutableArray array];
    collectBarButtons(bar, bar, positions);
    return [positions sortedArrayUsingSelector:@selector(compare:)];
}

@interface BarPopAnimator : NSObject <UIViewControllerAnimatedTransitioning>
@property (nonatomic, weak) UIView *outgoing;
@end

@implementation BarPopAnimator
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context { return 0.45; }
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    UIView *from = [context viewForKey:UITransitionContextFromViewKey];
    UIView *to = [context viewForKey:UITransitionContextToViewKey];
    [context.containerView insertSubview:to belowSubview:from];
    self.outgoing = from;
    [UIView animateWithDuration:[self transitionDuration:context] delay:0 options:UIViewAnimationOptionCurveLinear animations:^{
        from.transform = CGAffineTransformMakeTranslation(from.bounds.size.width, 0);
    } completion:^(BOOL finished) {
        [context completeTransition:!context.transitionWasCancelled];
        from.transform = CGAffineTransformIdentity;
        self.outgoing = nil;
    }];
}
@end

@interface BarPop : SPNavigationController
@end

@implementation BarPop {
    BarPopAnimator *_animator;
    UIPercentDrivenInteractiveTransition *_driver;
    CADisplayLink *_frames;
    UIViewController *_album;
    NSArray<NSNumber *> *_positions;
    CALayer *_fixtureParent;
    CATransform3D _original;
    CGFloat _leading, _top;
    NSInteger _trial;
    BOOL _popReturned, _updated, _released, _observed, _completed;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_frames) return;
    self.delegate = self;
    _frames = [CADisplayLink displayLinkWithTarget:self selector:@selector(sample)];
    [_frames addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)navigationController:(UINavigationController *)nav willShowViewController:(UIViewController *)page animated:(BOOL)animated {
    if (animated && _driver && [page isKindOfClass:BarRoot.class] && ((BarRoot *)page).hiddenBar) {
        // The simulator fades a custom pop. Reproduce the device's missing
        // leading inset upstream of the platters, without changing bar margins.
        BOOL registered = [nav.transitionCoordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            UINavigationBar *bar = nav.navigationBar;
            UIView *container = SGFirstView(bar, ^BOOL(UIView *view) {
                return [NSStringFromClass(view.class) isEqual:@"UIKit.NavigationBarPlatterContainer"];
            });
            HARNESS_CHECK(container.superview);
            self->_fixtureParent = container.superview.layer;
            self->_original = self->_fixtureParent.sublayerTransform;
            [UIView performWithoutAnimation:^{
                self->_fixtureParent.sublayerTransform = CATransform3DTranslate(self->_original, -self->_leading, 0, 0);
            }];
            HARNESS_CHECK(buttonPositions(bar).firstObject.doubleValue == self->_positions.firstObject.doubleValue - self->_leading);
        } completion:nil];
        HARNESS_CHECK(registered);
    }
    [super navigationController:nav willShowViewController:page animated:animated];
    if (!animated || ![page isKindOfClass:BarRoot.class]) return;
    BarRoot *root = (id)page;
    fprintf(stderr, "bar trial %ld willShow %s pop return: host hides=%d hidden=%d leading=%g\n",
            (long)_trial, _popReturned ? "after" : "before", root.synchronous && root.hiddenBar,
            self.navigationBarHidden, self.navigationBar.directionalLayoutMargins.leading);
    HARNESS_CHECK(self.navigationBarHidden == root.hiddenBar);
    HARNESS_CHECK(self.navigationBar.directionalLayoutMargins.leading == _leading);
    id<UIViewControllerTransitionCoordinator> transition = nav.transitionCoordinator;
    BOOL registered = [transition animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        [nav.view layoutIfNeeded];
        CGRect frame = nav.navigationBar.frame;
        fprintf(stderr, "bar trial %ld alongside: interactive=%d bar=%s leading=%g top=%g\n",
                (long)self->_trial, context.isInteractive, NSStringFromCGRect(frame).UTF8String,
                nav.navigationBar.directionalLayoutMargins.leading, root.view.safeAreaInsets.top);
        HARNESS_CHECK(context.isInteractive == (self->_driver != nil));
        // UIKit slides the bar for a standard pop but fades it for a custom animator.
        if (root.hiddenBar && !self->_driver) HARNESS_CHECK(CGRectGetMinX(frame) > 0);
        [self checkInFlight:root];
        self->_frames.paused = NO;
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        HARNESS_CHECK(context.isCancelled == (self->_trial % 3 == 1));
        self->_completed = YES;
    }];
    HARNESS_CHECK(registered);
}

- (void)checkInFlight:(BarRoot *)root {
    UINavigationBar *bar = self.navigationBar;
    if (root.hiddenBar) {
        if (!_released) HARNESS_CHECK([buttonPositions(bar) isEqual:_positions]);
        if (!_released) HARNESS_CHECK(root.view.safeAreaInsets.top == _top);
    } else HARNESS_CHECK(bar.directionalLayoutMargins.leading == _leading);
    _observed = YES;
}

- (id<UIViewControllerAnimatedTransitioning>)navigationController:(UINavigationController *)nav
        animationControllerForOperation:(UINavigationControllerOperation)operation
        fromViewController:(UIViewController *)from toViewController:(UIViewController *)to {
    return operation == UINavigationControllerOperationPop && _driver ? _animator : nil;
}
- (id<UIViewControllerInteractiveTransitioning>)navigationController:(UINavigationController *)nav
        interactionControllerForAnimationController:(id<UIViewControllerAnimatedTransitioning>)animator {
    return animator == _animator ? _driver : nil;
}

- (void)sample {
    BarRoot *root = (id)self.viewControllers.firstObject;
    UINavigationBar *bar = self.navigationBar;
    BOOL tap = _trial % 3 == 0, cancel = _trial % 3 == 1;
    if (!_album) {
        if (self.view.window.windowScene.activationState != UISceneActivationStateForegroundActive) return;
        root.hiddenBar = _trial < 6;
        root.synchronous = _trial < 3;
        [self setNavigationBarHidden:NO animated:NO];
        bar.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 3, 0, 4);
        _album = [UIViewController new];
        _album.navigationItem.leftItemsSupplementBackButton = YES;
        _album.navigationItem.leftBarButtonItems = @[
            [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSearch target:nil action:nil],
            [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle"]
                                             style:UIBarButtonItemStylePlain target:nil action:nil]
        ];
        [self pushViewController:_album animated:NO];
        return;
    }
    if (!_leading) {
        [self.view layoutIfNeeded];
        _leading = bar.directionalLayoutMargins.leading;
        _positions = buttonPositions(bar);
        HARNESS_CHECK(_leading > 3 && bar.backItem && bar.topItem == _album.navigationItem);
        HARNESS_CHECK(_positions.count == 3 && _positions.firstObject.doubleValue >= _leading);
        _top = self.view.window.safeAreaInsets.top;
        if (!tap) {
            _animator = [BarPopAnimator new];
            _driver = [UIPercentDrivenInteractiveTransition new];
        }
        _frames.paused = YES;
        [self popViewControllerAnimated:YES];
        _popReturned = YES;
        return;
    }
    id<UIViewControllerTransitionCoordinator> transition = self.transitionCoordinator;
    if (_completed) {
        if (!transition && !_animator.outgoing) [self completedPop:root];
        return;
    }
    if (transition) {
        if (!_released && !tap) {
            HARNESS_CHECK(transition.isInteractive);
            const CGFloat progress = 0.3, tolerance = 0.001;
            if (!_updated) {
                if (!_animator.outgoing) return;
                [_driver updateInteractiveTransition:progress];
                _updated = YES;
                return;
            }
            if (transition.percentComplete < progress - tolerance) return;
            HARNESS_CHECK(fabs(transition.percentComplete - progress) < tolerance);
        }
        if (root.hiddenBar && (!tap || CGRectGetMinX(bar.frame) > 0)) [self checkInFlight:root];
        if (!tap && !_released) {
            _released = YES;
            if (cancel) [_driver cancelInteractiveTransition];
            else [_driver finishInteractiveTransition];
        }
    }
}

- (void)completedPop:(BarRoot *)root {
    UINavigationBar *bar = self.navigationBar;
    BOOL cancel = _trial % 3 == 1;
    HARNESS_CHECK(_observed);
    if (_driver) HARNESS_CHECK(_updated && _released);
    HARNESS_CHECK(self.topViewController == (cancel ? _album : root));
    HARNESS_CHECK(self.navigationBarHidden == (!cancel && root.hiddenBar));
    if (_fixtureParent) {
        _fixtureParent.sublayerTransform = _original;
        _fixtureParent = nil;
    }
    if (cancel) {
        HARNESS_CHECK(bar.directionalLayoutMargins.leading == _leading);
        HARNESS_CHECK(bar.backItem && bar.topItem.leftBarButtonItems.count == 2 && bar.userInteractionEnabled);
        HARNESS_CHECK([buttonPositions(bar) isEqual:_positions]);
    }
    bar.preservesSuperviewLayoutMargins = NO;
    HARNESS_CHECK(bar.directionalLayoutMargins.leading == 3 && bar.directionalLayoutMargins.trailing == 4);
    bar.preservesSuperviewLayoutMargins = YES;
    _animator = nil;
    _driver = nil;
    if (cancel) [self popViewControllerAnimated:NO];
    _album = nil;
    _popReturned = _updated = _released = _observed = _completed = NO;
    _leading = 0;
    if (++_trial == 9) {
        fprintf(stderr, "PASS page zoom bar: synchronous, legacy and visible destinations; tap, cancel and finish\n");
        exit(0);
    }
}
@end
