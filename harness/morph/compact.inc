// 9.1.90's ownership contract: one property animator, setup before start/pause, UIKit progress,
// Spotify's finish/cancel intent and its completion. No production-private geometry helpers.
static CGFloat recordedFactor;
#ifdef COVER_TRANSITION_ONLY
static dispatch_block_t atCapture;
#else
void SGRPlayerLandOpeningCover(UIView *host) {}
#endif
static CGFloat originalFactor;
static id<UITimingCurveProvider> recordedTiming, originalTiming;
static NSUInteger continuations;
#ifndef COVER_TRANSITION_ONLY
static NSMutableSet<CADisplayLink *> *transitionLinks;
static void (*invalidateUIKit)(id,SEL);
static void recordInvalidate(CADisplayLink *link, SEL sel) {
    [transitionLinks removeObject:link];
    invalidateUIKit(link,sel);
}
#endif
static void (*continueUIKit)(id, SEL, id<UITimingCurveProvider>, CGFloat);
static void recordContinue(id object, SEL selector, id<UITimingCurveProvider> timing, CGFloat factor) {
    recordedFactor = factor;
    recordedTiming = timing;
    continuations++;
    continueUIKit(object, selector, timing, factor);
}

@interface MorphUIKitBoundary : NSObject
@end
@implementation MorphUIKitBoundary
+ (void)load {
    // +load precedes Logos constructors: record what the hook hands to UIKit, not its input.
    Method method = class_getInstanceMethod(UIViewPropertyAnimator.class, @selector(continueAnimationWithTimingParameters:durationFactor:));
    continueUIKit = (void *)method_setImplementation(method, (IMP)recordContinue);
}
@end

@interface CompactContext : NSObject <UIViewControllerContextTransitioning>
@property (nonatomic, strong) UIView *containerView;
@property (nonatomic, strong) UIViewController *from, *to;
@property (nonatomic, getter=isInteractive) BOOL interactive;
@property (nonatomic) BOOL cancelled, completed, result;
@property (nonatomic) NSInteger completions;
@property (nonatomic) BOOL captureClaim;
@property (nonatomic, copy) dispatch_block_t atSetup;
@property (nonatomic) BOOL reenterOnRelease;
@property (nonatomic) BOOL missingMini, detachedMini;
@property (nonatomic, copy) dispatch_block_t atCompletion;
@end
@implementation CompactContext
- (BOOL)isAnimated { return YES; }
- (BOOL)transitionWasCancelled { return self.cancelled; }
- (UIModalPresentationStyle)presentationStyle { return UIModalPresentationFullScreen; }
- (CGAffineTransform)targetTransform { return CGAffineTransformIdentity; }
- (UIViewController *)viewControllerForKey:(UITransitionContextViewControllerKey)key {
    return [key isEqual:UITransitionContextFromViewControllerKey] ? self.from : self.to;
}
- (UIView *)viewForKey:(UITransitionContextViewKey)key {
    return [key isEqual:UITransitionContextFromViewKey] ? self.from.view : self.to.view;
}
- (CGRect)initialFrameForViewController:(UIViewController *)vc { return self.containerView.bounds; }
- (CGRect)finalFrameForViewController:(UIViewController *)vc { return self.containerView.bounds; }
- (void)updateInteractiveTransition:(CGFloat)p {}
- (void)finishInteractiveTransition { self.interactive = NO; }
- (void)cancelInteractiveTransition { self.cancelled = YES; self.interactive = NO; }
- (void)pauseInteractiveTransition {}
- (void)completeTransition:(BOOL)didComplete {
    self.completions++;
    self.completed = YES;
    self.result = didComplete;
    if (self.atCompletion) self.atCompletion();
    self.atCompletion = nil;
}
@end

@interface CompactPresentedController : UIViewController
@end
@implementation CompactPresentedController
- (BOOL)isBeingPresented { return YES; }
@end

// The alternate owner still performs Spotify's transition, but exposes no overlayView ivar.
// Compile the same fixture methods against its renamed storage, not a subclass inheriting the ivar.
#if MORPH_UNSUPPORTED_OWNER
#define overlayView unsupportedOverlayStorage
#endif
@interface _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition : NSObject {
@public
    UIViewPropertyAnimator *animator;
    CompactContext *transitionContext;
    UIView *overlayView, *npbSnapshotView, *tabBarSnapshotView, *blockingContentView;
    UIView *npbView, *tabBarView;
    CGRect npbFrame;
}
- (void)animateTransition:(CompactContext *)context;
- (void)startInteractiveTransition:(CompactContext *)context;
- (NSTimeInterval)transitionDuration:(CompactContext *)context;
- (void)releaseCancelling:(BOOL)cancel;
@end
@implementation _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition
- (NSTimeInterval)transitionDuration:(CompactContext *)context { return 0.30; }
- (void)setup:(CompactContext *)context {
#ifdef COVER_TRANSITION_ONLY
    atCapture();
#else
    context.captureClaim = sg_claims.count > 0;
    if (context.atSetup) context.atSetup();
#endif
    transitionContext = context;
    BOOL presenting = context.to.isBeingPresented;
    overlayView = presenting ? context.to.view : context.from.view;
    npbFrame = CGRectMake(0, 697, 390, 64); // Device trace: same top as the card, different width/height.
    npbSnapshotView = context.missingMini ? nil : [[UIView alloc] initWithFrame:npbFrame];
    npbSnapshotView.alpha = 0;
    tabBarSnapshotView = [UIView new];
#ifndef COVER_TRANSITION_ONLY
    if (sg_barArt && npbSnapshotView && (!presenting || SGRedesignAvailable())) {
        if (SGRedesignAvailable()) {
            npbSnapshotView.transform = CGAffineTransformMakeTranslation(0,-20);
            npbSnapshotView.backgroundColor = UIColor.greenColor;
            if (presenting) npbSnapshotView.alpha = 1;
        }
        UIView *thumb = [[UIView alloc] initWithFrame:CGRectMake(16,0,40,40)];
        thumb.backgroundColor = UIColor.redColor;
        [npbSnapshotView addSubview:thumb];
        UIView *title = [[UIView alloc] initWithFrame:CGRectMake(80,20,100,12)];
        title.backgroundColor = UIColor.whiteColor;
        [npbSnapshotView addSubview:title];
    }
    if (!SGRedesignAvailable()) {
        npbView = sg_card;
        if (imageTab) tabBarSnapshotView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"house"]];
        tabBarView = [[UIView alloc] initWithFrame:CGRectMake(0,760,390,62)];
        static char key;
        SGGlassFor(tabBarView,&key).frame = tabBarView.bounds;
        [context.containerView.superview insertSubview:tabBarView belowSubview:sg_card];
        tabBarSnapshotView.frame = tabBarView.frame;
    }
#endif
    blockingContentView = [UIView new];
    if (npbSnapshotView && !context.detachedMini) [context.containerView addSubview:npbSnapshotView];
    [context.containerView addSubview:tabBarSnapshotView];
    [context.containerView addSubview:blockingContentView];
    UIView *overlay = overlayView, *bar = npbSnapshotView;
    if (presenting) {
        overlay.frame = CGRectOffset(context.containerView.bounds, 0, 697);
        overlay.alpha = 0;
    }
    animator = [[UIViewPropertyAnimator alloc] initWithDuration:0.30 curve:UIViewAnimationCurveEaseOut animations:^{
        overlay.frame = CGRectOffset(context.containerView.bounds, 0, presenting ? 0 : 697);
        overlay.alpha = presenting ? 1 : 0;
        bar.alpha = presenting ? 0 : 1;
#ifndef COVER_TRANSITION_ONLY
        if (!presenting && SGRedesignAvailable()) bar.alpha = .5;
        if (presenting && SGRedesignAvailable()) bar.transform = CGAffineTransformMakeTranslation(0,-80);
#endif
    }];
    [animator addCompletion:^(__unused UIViewAnimatingPosition position) {
        if (context.transitionWasCancelled) {
            overlay.frame = context.containerView.bounds;
            overlay.alpha = 1;
        } else if (!presenting) {
            [overlay removeFromSuperview];
            [context.containerView removeFromSuperview];
        }
        [context completeTransition:!context.transitionWasCancelled];
    }];
}
- (void)animateTransition:(CompactContext *)context {
    if (animator && transitionContext == context) {
#ifndef COVER_TRANSITION_ONLY
        if (!SGRedesignAvailable() && context.reenterOnRelease) {
            [tabBarSnapshotView removeFromSuperview];
            tabBarSnapshotView = [[UIView alloc] initWithFrame:tabBarView.frame];
            [context.containerView addSubview:tabBarSnapshotView];
        }
#endif
        return;
    }
    [self setup:context];
    [animator startAnimation];
}
- (void)startInteractiveTransition:(CompactContext *)context { [self setup:context]; [animator pauseAnimation]; }
- (void)releaseCancelling:(BOOL)cancel {
    if (cancel) [transitionContext cancelInteractiveTransition];
    else [transitionContext finishInteractiveTransition];
    if (transitionContext.reenterOnRelease) [self animateTransition:transitionContext];
    animator.reversed = cancel;
    CGFloat fraction = animator.fractionComplete;
    originalTiming = [[UICubicTimingParameters alloc] initWithAnimationCurve:2];
    originalFactor = cancel ? fraction : 1 - fraction;
    [animator continueAnimationWithTimingParameters:originalTiming durationFactor:originalFactor];
}
@end

#if MORPH_UNSUPPORTED_OWNER
#undef overlayView
#endif

@interface CompactPan : UIPanGestureRecognizer
@property (nonatomic) CGFloat progress, velocity;
@property (nonatomic) BOOL presenting;
@property (nonatomic) UIGestureRecognizerState testState;
@end
@implementation CompactPan
- (CGPoint)translationInView:(UIView *)view {
    return CGPointMake(0, self.presenting ? -self.progress * self.view.window.bounds.size.height : self.progress * 697 + 41);
}
- (CGPoint)velocityInView:(UIView *)view { return CGPointMake(0, self.velocity * 697); }
- (UIGestureRecognizerState)state { return self.testState; }
@end

@interface CompactDelegate : NSObject {
@public
    _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition *activeTransition;
}
@end
@implementation CompactDelegate
@end

@interface _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator : NSObject {
@public
    CompactDelegate *transitioningDelegate;
}
@property (nonatomic, strong) _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition *transition;
@property (nonatomic) BOOL cancel;
@property (nonatomic, strong) CompactContext *presentation;
- (void)handlePresentPan:(CompactPan *)pan;
- (void)handleDismissPan:(CompactPan *)pan;
- (void)scrollPanAction:(CompactPan *)pan;
@end
@implementation _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator
- (void)handlePresentPan:(CompactPan *)pan {
    CGFloat height = pan.view.window.bounds.size.height;
    CGFloat y = [pan translationInView:pan.view].y;
    if (pan.state == UIGestureRecognizerStateBegan) {
        transitioningDelegate = [CompactDelegate new];
        transitioningDelegate->activeTransition = self.transition;
        [self.transition startInteractiveTransition:self.presentation];
    } else if (transitioningDelegate && transitioningDelegate->activeTransition) {
        if (pan.state == UIGestureRecognizerStateChanged) {
            self.transition->animator.fractionComplete = MIN(1, MAX(0, -y / height));
        } else {
            CGFloat vy = [pan velocityInView:pan.view].y;
            [self.transition releaseCancelling:pan.state != UIGestureRecognizerStateEnded || vy > 0 || -(y + vy) / height <= .1];
            transitioningDelegate->activeTransition = nil;
        }
    } else HARNESS_FAIL(@"orphaned presentation callback");
}
- (void)handleDismissPan:(CompactPan *)pan {
    if (pan.state == UIGestureRecognizerStateChanged) {
        self.transition->animator.fractionComplete = [pan translationInView:pan.view].y / 697;
        [self.transition->transitionContext updateInteractiveTransition:pan.progress];
    } else {
        [self.transition releaseCancelling:self.cancel];
    }
}
- (void)scrollPanAction:(CompactPan *)pan {
    if (pan.state == UIGestureRecognizerStateChanged) {
        self.transition->animator.fractionComplete = pan.progress;
        [self.transition->transitionContext updateInteractiveTransition:pan.progress];
    } else [self handleDismissPan:pan];
}
@end

#ifndef COVER_TRANSITION_ONLY
static void nearValue(CGFloat actual, CGFloat expected, NSString *what) {
    if (!(fabs(actual - expected) <= 0.15))
        HARNESS_FAIL(@"%@ expected %.6f, got %.6f", what, expected, actual);
}
static void afterFrames(void (^block)(void)) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), block);
}

@interface CompactChecks : NSObject
@property (nonatomic, strong) UIView *delayedSlot;
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) CompactContext *context;
@property (nonatomic, strong) _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition *transition;
@property (nonatomic, strong) _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator *coordinator;
@property (nonatomic, strong) CompactPan *pan;
@property (nonatomic) NSTimeInterval declaredDuration;
@property (nonatomic) BOOL cropCheck;
@property (nonatomic, strong) _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition *native;
@property (nonatomic, weak) UIButton *control;
@property (nonatomic, strong) CADisplayLink *observedLink;
@property (nonatomic, strong) id observedTarget;
@property (nonatomic) SEL observedTick;
@property (nonatomic) BOOL regular;
@property (nonatomic) BOOL pullFromBar;
@property (nonatomic) NSInteger variant;
@property (nonatomic) NSInteger moveIndex;
@property (nonatomic) CGFloat lastTop;
@property (nonatomic) BOOL descended, reversed;
@end
@implementation CompactChecks
- (NSUInteger)observeLinksDuring:(dispatch_block_t)operation {
    Method factory = class_getClassMethod(CADisplayLink.class, @selector(displayLinkWithTarget:selector:));
    IMP original = method_getImplementation(factory);
    __block NSUInteger created = 0;
    IMP capture = imp_implementationWithBlock(^CADisplayLink *(id cls, id target, SEL tick) {
        CADisplayLink *link = ((id (*)(id, SEL, id, SEL))original)(cls,
            @selector(displayLinkWithTarget:selector:), target, tick);
        BOOL morph = [target isKindOfClass:NSClassFromString(@"SGRMorphFollower")];
        if (morph) {
            self.observedTarget = target;
            self.observedTick = tick;
            self.observedLink = link;
        }
        if (morph || [target isKindOfClass:NSClassFromString(@"SGRStandInTick")]) {
            [transitionLinks addObject:link];
            created++;
        }
        return link;
    });
    method_setImplementation(factory, capture);
    operation();
    method_setImplementation(factory, original);
    imp_removeBlock(capture);
    return created;
}
- (void)fixtureInteractive:(BOOL)interactive opening:(BOOL)opening {
    if (self.native) { [self.native->animator stopAnimation:YES]; self.native = nil; }
    for (UIView *view in self.window.rootViewController.view.subviews) [view removeFromSuperview];
    UIView *root = self.window.rootViewController.view;
    UIButton *card = [[UIButton alloc] initWithFrame:CGRectMake(8, 697, 374, 56)];
    [root addSubview:card];
    sg_card = card;
    if (SGRedesignAvailable()) {
        UIVisualEffectView *pane = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
        pane.frame = card.bounds;
        [root insertSubview:pane belowSubview:card];
        sg_pane = pane;
        if (!opening && !interactive) {
            card.traitOverrides.displayScale = 1;
            pane.contentView.backgroundColor = UIColor.blackColor;
            UIView *cap = [[UIView alloc] initWithFrame:CGRectMake(0,0,60,56)];
            cap.backgroundColor = UIColor.greenColor;
            [card addSubview:cap];
            UIView *row = [[UIView alloc] initWithFrame:CGRectMake(60,38,300,8)];
            row.backgroundColor = UIColor.greenColor;
            [card addSubview:row];
            // Enlarge a partially covered glyph edge so it can be sampled through the arrival blur.
            UIView *edge = [[UIView alloc] initWithFrame:CGRectMake(172,20,8,12)];
            edge.backgroundColor = [UIColor colorWithWhite:1 alpha:.5];
            [card addSubview:edge];
            UIView *rail = [[UIView alloc] initWithFrame:CGRectMake(72,48,240,6)];
            rail.backgroundColor = [UIColor colorWithWhite:1 alpha:.2];
            UIView *played = [[UIView alloc] initWithFrame:CGRectMake(0,0,144,6)];
            played.backgroundColor = UIColor.whiteColor;
            [rail addSubview:played];
            [card addSubview:rail];
        } else card.backgroundColor = UIColor.greenColor;
        UIView *title = [[UIView alloc] initWithFrame:CGRectMake(72,20,100,12)];
        title.backgroundColor = UIColor.whiteColor;
        title.userInteractionEnabled = NO;
        [card addSubview:title];
    } else {
        if (inlineCard) card.transform = CGAffineTransformMakeTranslation(0,64);
        static char key;
        sg_pane = SGGlassFor(card,&key);
        sg_pane.frame = card.bounds;
        SGShapeGlass(sg_pane,28,YES);
    }
    sg_barArt = nil;
    sg_cover = nil;
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    container.traitOverrides.displayScale = 1;
    if (self.regular) container.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassRegular;
    [root addSubview:container];
    CompactContext *context = [CompactContext new];
    context.missingMini = self.variant == 1;
    context.detachedMini = self.variant == 2;
    context.containerView = container;
    context.from = [UIViewController new];
    context.to = opening ? [CompactPresentedController new] : [UIViewController new];
    context.from.view = [[UIView alloc] initWithFrame:container.bounds];
    context.from.view.backgroundColor = UIColor.blackColor;
    if (opening) {
        context.to.view = [[UIView alloc] initWithFrame:container.bounds];
        [container addSubview:context.to.view];
    } else {
        [container addSubview:context.from.view];
    }
    UIView *player = opening ? context.to.view : context.from.view;
    MorphField *field = [[MorphField alloc] initWithFrame:opening ? CGRectZero : player.bounds];
    field.backgroundColor = UIColor.blackColor;
    [player addSubview:field];
    if (opening) {
        field.translatesAutoresizingMaskIntoConstraints = NO;
        [NSLayoutConstraint activateConstraints:@[
            [field.leadingAnchor constraintEqualToAnchor:player.leadingAnchor],
            [field.trailingAnchor constraintEqualToAnchor:player.trailingAnchor],
            [field.topAnchor constraintEqualToAnchor:player.topAnchor],
            [field.bottomAnchor constraintEqualToAnchor:player.bottomAnchor]
        ]];
    }
    liveField = field;
    UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake(165,52,60,6)];
    grabber.backgroundColor = UIColor.whiteColor;
    [player addSubview:grabber];
    sg_header = grabber;
    UIView *topEdge = [[UIView alloc] initWithFrame:CGRectMake(165,0,60,4)];
    topEdge.backgroundColor = UIColor.whiteColor;
    [player addSubview:topEdge];
    UIButton *control = [[UIButton alloc] initWithFrame:CGRectMake(24, 490, 42, 44)];
    [player addSubview:control];
    self.control = control;
    sg_stage = self.variant == 4 || self.variant == 10;
    if (self.cropCheck) {
        sg_art = markedCover();
        UIView *mini = [[UIView alloc] initWithFrame:CGRectMake(8,8,40,40)];
        mini.layer.cornerRadius = 20;
        [card addSubview:mini];
        sg_barArt = mini;
        UIView *slot = [[UIView alloc] initWithFrame:CGRectMake(24,115,342,342)];
        [player addSubview:slot];
        sg_cover = slot;
        UIView *proxy = [[UIView alloc] initWithFrame:slot.bounds];
        [slot addSubview:proxy];
        sg_proxy = proxy;
        _TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView *holder =
            [[_TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView alloc] initWithFrame:slot.bounds];
        holder->image = sg_art;
        [holder addSubview:[UIImageView new]];
        [proxy addSubview:holder];
        [holder layoutIfNeeded];
        checkCoverPixels(container.layer, slot.frame, @"ordinary rest");
        UIView *disc = [[UIView alloc] initWithFrame:CGRectMake(288, 236, 100, 100)];
        [player insertSubview:disc belowSubview:slot];
        sg_liveDisc = self.variant == 7 ? nil : disc;
        switch (self.variant) {
            case 1: sg_card = nil; break;
            case 2: [card removeFromSuperview]; break;
            case 3: sg_art = nil; break;
            case 4: slot.alpha = 0; break;
            case 5: {
                AVPlayerLayer *video = [AVPlayerLayer playerLayerWithPlayer:nil];
                video.frame = slot.bounds;
                [slot.layer addSublayer:video];
                break;
            }
            case 6:
                slot.layer.cornerRadius = slot.bounds.size.width / 2;
                slot.clipsToBounds = YES;
                break;
            case 8:
                mini.backgroundColor = UIColor.redColor;
                break;
            case 9:
            case 10: {
                self.delayedSlot = slot;
                [slot removeFromSuperview];
                [field removeFromSuperview];
                liveField = nil;
                sg_liveDisc = nil;
                sg_fieldColor = UIColor.redColor;
                break;
            }
        }
    }
    context.interactive = interactive;
    if (!opening && !interactive && self.cropCheck && !sg_reduced && !self.regular) {
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
        format.scale = 1;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:container.bounds format:format];
        UIImage *(^frame)(BOOL) = ^UIImage *(BOOL updates) {
            return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
                HARNESS_CHECK([container drawViewHierarchyInRect:container.bounds afterScreenUpdates:updates]);
            }];
        };
        frame(YES);
        context.atSetup = ^{
            UIImageView *screen = [[UIImageView alloc] initWithImage:frame(NO)];
            checkCoverPixel(screen.layer,CGPointMake(195,286),0,0,255,@"tap lost the sleeve before the first flying frame");
        };
    }
    self.context = context;
    self.transition = [_TtC19MainUI_TabBarUIImpl24CompactOverlayTransition new];
    self.declaredDuration = [self.transition transitionDuration:context]; // UIKit asks before setup.
    self.coordinator = [_TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator new];
    self.coordinator.transition = self.transition;
    self.pan = [CompactPan new];
    self.pan.presenting = self.pullFromBar;
    [(self.pullFromBar ? card : context.from.view) addGestureRecognizer:self.pan];
    self.observedLink = nil;
    self.observedTarget = nil;
    [self observeLinksDuring:^{
        if (self.pullFromBar) {
            self.coordinator.presentation = context;
            sg_pullUp = NO;
            self.pan.testState = UIGestureRecognizerStateBegan;
            [self.coordinator handlePresentPan:self.pan];
            sg_pullUp = YES;
            self.pan.testState = UIGestureRecognizerStateChanged;
            [self.coordinator handlePresentPan:self.pan];
            self.pan.testState = UIGestureRecognizerStateEnded;
            [self.coordinator handlePresentPan:self.pan];
            HARNESS_CHECK(!self.coordinator->transitioningDelegate && !self.transition->animator);
            self.pan.testState = UIGestureRecognizerStateBegan;
            [self.coordinator handlePresentPan:self.pan];
            sg_pullUp = NO;
        } else if (interactive) [self.transition startInteractiveTransition:context];
        else [self.transition animateTransition:context];
    }];
    HARNESS_CHECK(context.captureClaim);
    if (interactive && !opening) {
        CompactContext *reference = [CompactContext new];
        reference.missingMini = context.missingMini;
        reference.detachedMini = context.detachedMini;
        reference.containerView = [[UIView alloc] initWithFrame:container.frame];
        [root insertSubview:reference.containerView atIndex:0];
        reference.from = [UIViewController new]; reference.to = [UIViewController new];
        reference.from.view.frame = reference.containerView.bounds;
        [reference.containerView addSubview:reference.from.view];
        self.native = [_TtC19MainUI_TabBarUIImpl24CompactOverlayTransition new];
        [self.native setup:reference];
        [self.native->animator pauseAnimation];
    }
}
- (void)drag:(CGFloat)p velocity:(CGFloat)velocity {
    self.pan.progress = p;
    self.pan.velocity = velocity;
    self.pan.testState = UIGestureRecognizerStateChanged;
    if (self.pullFromBar) [self.coordinator handlePresentPan:self.pan];
    else [self.coordinator scrollPanAction:self.pan];
    if (self.native) self.native->animator.fractionComplete = p;
}
- (CGRect)drawn:(UIView *)view {
    CALayer *shown = view.layer.presentationLayer;
    return shown ? [shown convertRect:shown.bounds toLayer:self.window.layer.presentationLayer] : CGRectNull;
}
- (CALayer *)cardShadow {
    for (CALayer *field in self.context.containerView.layer.sublayers) {
        if ([field.mask isKindOfClass:CAShapeLayer.class] && field.sublayers.firstObject.shadowPath)
            return field.sublayers.firstObject;
    }
    return nil;
}
- (UIView *)landingControls {
    for (UIView *view in self.context.containerView.subviews)
        if (SGIsGlassSurface(view.subviews.firstObject) && view.subviews.count > 1) return view.subviews[1];
    return nil;
}
- (UIView *)face {
    for (UIView *v in self.context.containerView.subviews.reverseObjectEnumerator) {
        if (!v.clipsToBounds || [v isKindOfClass:UIImageView.class]) continue;
        if ([liveField isDescendantOfView:v]) return v;
        if (v.subviews.count == 1 && [v.subviews.lastObject isKindOfClass:UIImageView.class] &&
            ((UIImageView *)v.subviews.lastObject).image != sg_art) return v;
    }
    return nil;
}
- (void)movingFrame:(CADisplayLink *)link {
    CGRect face = [self drawn:self.face];
    if (!CGRectIsNull(face) && face.origin.y != self.lastTop && face.origin.y > 0) {
        self.descended |= face.origin.y > self.lastTop;
        self.reversed |= face.origin.y < self.lastTop;
        self.lastTop = face.origin.y;
        CGRect art = [self drawn:self.flyer];
        CGFloat grabberY = face.origin.y + 55 * face.size.width / 390;
        HARNESS_CHECK(CGRectGetMinY(art) > grabberY + 3 && CGRectContainsRect(face,art));
        CALayer *scene = self.context.containerView.layer.presentationLayer;
        uint8_t column[60][4] = {};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(column,1,60,8,4,space,kCGBitmapByteOrder32Big|(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        CGContextTranslateCTM(ctx,-195,-floor(face.origin.y));
        [scene renderInContext:ctx];
        CGContextRelease(ctx);
        int edge = column[59-2][0], pill = column[59-(int)(grabberY-face.origin.y)][0];
        if (column[59-12][0] || !edge || edge != pill)
            HARNESS_FAIL(@"split face %@: top %d, field %d, grabber %d at %.1f",NSStringFromCGRect(face),edge,column[59-12][0],pill,grabberY);
    }
    static const CGFloat positions[] = {.03,.08,.13,.18,.23,.28,.32,.29,.24,.19,.14,.09,.04,.01};
    if (self.moveIndex < sizeof(positions)/sizeof(*positions)) {
        [self drag:positions[self.moveIndex++] velocity:self.reversed ? -1 : 1];
        return;
    }
    [link invalidate];
    HARNESS_CHECK(self.descended && self.reversed);
    [self held:0];
}
- (void)roundedFlight {
    CALayer *mask = self.face.layer.presentationLayer;
    CGRect art = [self drawn:self.flyer];
    HARNESS_CHECK(mask.cornerRadius > 24 && mask.cornerRadius < 55);
    HARNESS_CHECK(mask.bounds.size.width < 390 && mask.bounds.size.width >= 374);
    HARNESS_CHECK(activeMorphs.count);
    HARNESS_CHECK(mask.bounds.size.height < 844 && mask.bounds.size.height > 56);
    HARNESS_CHECK(sg_coverHeld && sg_cover.alpha == 0 && art.size.width > 40 && art.size.width < 342);
    nearValue(art.size.width, art.size.height, @"square flying sleeve");
    CGRect face = mask.frame;
    HARNESS_CHECK(CGRectContainsRect(face,art));
    [self checkDiscPrint];
}
- (void)checkLanding {
    CALayer *scene = self.context.containerView.layer.presentationLayer;
    checkCoverPixel(scene, CGPointMake(36,700), 0,255,0, @"card above the single thumbnail");
    checkCoverPixel(scene, CGPointMake(12,725), 0,255,0, @"intact left cap behind the sleeve");
    checkCoverPixel(scene, CGPointMake(290,740), 0,255,0, @"no exposed row at landing");
    checkCoverPixel(scene, CGPointMake(130,688), 0,0,0, @"no sliding pill above the card");
    checkCoverPixel(scene, CGPointMake(36,725), 0,0,255, @"one blue thumbnail at live card");
    checkCoverPixel(scene, CGPointMake(130,723), 255,255,255, @"unobscured bar title");
}
- (void)nativeFade {
    UIView *player = self.context.from.view, *bar = self.transition->npbSnapshotView;
    HARNESS_CHECK(!bar.hidden && !sg_claims.count);
    CGFloat a = self.native->transitionContext.from.view.layer.presentationLayer.opacity;
    HARNESS_CHECK(a > 0 && a < 1);
    HARNESS_CHECK(fabs(player.layer.presentationLayer.opacity - a) < .001);
    if (self.context.missingMini || self.context.detachedMini) {
        HARNESS_CHECK(!bar.window && !self.native->npbSnapshotView.window && !player.layer.mask && !self.observedLink);
    } else {
        CGFloat b = self.native->npbSnapshotView.layer.presentationLayer.opacity;
        HARNESS_CHECK(b > 0 && b < 1 && fabs(bar.layer.presentationLayer.opacity - b) < .001);
    }
}
- (void)held:(NSInteger)index {
    static const CGFloat positions[] = {.02, .23, .47};
    CGFloat p = positions[index];
    [self drag:p velocity:1];
    afterFrames(^{
        UIView *player = self.context.from.view;
        [self roundedFlight];
        nearValue([self drawn:player].origin.y, 697*p, @"scroll displacement accepted by Spotify");
        [self nativeFade];
        if (!index) checkCoverPixels(self.context.containerView.layer.presentationLayer, [self drawn:self.flyer], @"first drag frame");
        if (index < 2) [self held:index+1];
        else {
            [self drag:.53 velocity:2];
            [self release:YES then:^{
                checkCoverPixels(self.context.containerView.layer, CGRectMake(24,115,342,342), @"rest after cancellation");
                [self landingFocus];
            }];
        }
    });
}
- (void)release:(BOOL)cancel then:(dispatch_block_t)next {
    __weak UIButton *control = self.control;
    __weak UIWindow *window = self.window;
    self.context.atCompletion = ^{
        UIView *target = cancel ? control : sg_card;
        CGPoint at = [target convertPoint:CGPointMake(CGRectGetMidX(target.bounds), CGRectGetMidY(target.bounds)) toView:window];
        UIView *hit = [window hitTest:at withEvent:nil];
        if (!target || hit != target) HARNESS_FAIL(@"completion hit at %@: expected %@, got %@",
            NSStringFromCGPoint(at), target, hit);
    };
    self.coordinator.cancel = cancel;
    self.pan.testState = UIGestureRecognizerStateEnded;
    NSUInteger count = continuations;
    [self.coordinator handleDismissPan:self.pan];
    HARNESS_CHECK(continuations == count + 1 && recordedTiming == originalTiming && recordedFactor == originalFactor);
    HARNESS_CHECK(!sg_claims.count && self.context.containerView.layer.speed != 1.5);
    HarnessWhen(@"Spotify completes its decision", ^BOOL { return self.context.completed; }, ^{
        HARNESS_CHECK(self.context.completions == 1 && self.context.result != cancel && !sg_claims.count);
        HARNESS_CHECK(!activeMorphs.count);
        HARNESS_CHECK(!self.context.from.view.layer.mask && !sg_coverHeld && !self.flyer && !transitionLinks.count);
        HARNESS_CHECK(CATransform3DIsIdentity(self.context.from.view.layer.sublayerTransform));
        next();
    });
}
- (void)landingFocus {
    [self fixtureInteractive:YES opening:NO];
    [self drag:.94 velocity:1];
    HarnessWhen(@"landing content emerges under the fading sheet", ^BOOL {
        return fabs(self.face.layer.bounds.size.height - 66.666368) < .15;
    }, ^{
        UIView *controls = self.landingControls;
        nearValue([[controls.layer valueForKeyPath:@"filters.sgrMorphArrival.inputRadius"] doubleValue], 3.3721, @"mini blur");
        HARNESS_CHECK(fabs(controls.transform.a - .971899) < .001);
        [self drag:1 velocity:1];
        HarnessWhen(@"landing fully focused", ^BOOL {
            return self.face.layer.bounds.size.height == 56 && controls.layer.filters.count == 0;
        }, ^{
            HARNESS_CHECK(CGAffineTransformIsIdentity(controls.transform));
            [self.transition->animator stopAnimation:YES];
            HARNESS_CHECK(!self.cardShadow && !self.landingControls);
            [self nearEnd:.99];
        });
    });
}
- (void)nearEnd:(CGFloat)p {
    [self fixtureInteractive:YES opening:NO];
    self.context.reenterOnRelease = YES;
    [self drag:p velocity:2];
    afterFrames(^{
        CALayer *mask = self.face.layer.presentationLayer;
        HARNESS_CHECK(mask && self.face.subviews.lastObject.layer.presentationLayer.opacity == 0 && mask.bounds.size.height < 65);
        [self checkLanding];
        if (p == 1) {
            nearValue(mask.bounds.size.height, 56, @"landed card height");
            nearValue(mask.cornerRadius, 24, @"landed card radius");
            CGRect art = [self drawn:self.flyer];
            nearValue(art.origin.x, 16, @"mini thumbnail left");
            nearValue(art.origin.y, 705, @"mini thumbnail top");
            nearValue(art.size.width, 40, @"mini thumbnail size");
            CALayer *sleeve = self.flyer.layer.presentationLayer;
            nearValue(sleeve.cornerRadius * sleeve.transform.m11, 20, @"mini thumbnail radius");
            HARNESS_CHECK(self.flyingDisc.layer.presentationLayer.opacity == 0);
        }
        [self release:NO then:^{
            HARNESS_CHECK(fabs(recordedFactor - (1-p)) < .000001);
            if (p < 1) [self nearEnd:1]; else [self regrab:NO];
        }];
    });
}
- (void)regrab:(BOOL)cancel {
    [self fixtureInteractive:YES opening:NO];
    self.context.containerView.layer.speed = .5;
    [self drag:.25 velocity:2];
    afterFrames(^{
        [self.transition releaseCancelling:NO];
        HARNESS_CHECK(recordedTiming == originalTiming && recordedFactor == originalFactor);
        HarnessWhen(@"running forward settle", ^BOOL {
            return self.context.completed || [self drawn:self.context.from.view].origin.y > 180;
        }, ^{
            HARNESS_CHECK(!self.context.completed);
            [self.transition->animator pauseAnimation];
            self.context.interactive = YES;
            [self drag:.39 velocity:1];
            afterFrames(^{
                [self roundedFlight];
                [self nativeFade];
                [self release:cancel then:^{
                    if (!cancel) [self regrab:YES]; else [self stopped:0 running:NO];
                }];
            });
        });
    });
}
- (void)tapCheck {
    [self fixtureInteractive:NO opening:NO];
    BOOL music = SGHidden(@"spotifyglass.redesign.player.musicClose");
    HARNESS_CHECK(self.declaredDuration == .30 && self.transition->animator.duration == self.declaredDuration);
    HARNESS_CHECK(self.context.containerView.layer.speed == 1);
    UIViewPropertyAnimator *running = self.transition->animator;
    [running pauseAnimation];
    running.fractionComplete = 0;
    HarnessWhen(@"first presented tap frame", ^BOOL {
        return self.context.from.view.layer.presentationLayer != nil;
    }, ^{
        CALayer *disc = self.flyingDisc.layer.presentationLayer;
        HARNESS_CHECK(disc.opacity == 1);
        checkCoverPixel(self.context.containerView.layer.presentationLayer,CGPointMake(195,55),255,255,255,
                        @"tap must preserve the grabber before Spotify fades its overlay");
        CGFloat pixels = self.window.screen.scale;
        CGRect flight = disc.frame, live = sg_liveDisc.frame;
        HARNESS_CHECK(round(CGRectGetMinX(flight)*pixels) == round(CGRectGetMinX(live)*pixels) &&
                      round(CGRectGetMaxX(flight)*pixels) == round(CGRectGetMaxX(live)*pixels) &&
                      round(CGRectGetMinY(flight)*pixels) == round(CGRectGetMinY(live)*pixels) &&
                      round(CGRectGetMaxY(flight)*pixels) == round(CGRectGetMaxY(live)*pixels));
        running.fractionComplete = .99;
        HarnessWhen(@"tap reaches the bar", ^BOOL {
            return self.face.layer.presentationLayer && self.face.layer.presentationLayer.bounds.size.height < 57;
        }, ^{
            [self checkLanding];
            // renderInContext: alone omits the render server's filter on the controls.
            UIView *landing = self.landingControls.superview;
            HARNESS_CHECK(landing.window);
            UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
            format.scale = 1;
            UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:landing.bounds format:format];
            UIImage *frame = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
                HARNESS_CHECK([landing drawViewHierarchyInRect:landing.bounds afterScreenUpdates:YES]);
            }];
            UIImageView *picture = [[UIImageView alloc] initWithImage:frame];
            checkCoverPixel(picture.layer, CGPointMake(176,26),128,128,128,@"title edge retains partial coverage");
            checkCoverPixel(picture.layer, CGPointMake(120,51),255,255,255,@"played rail");
            checkCoverPixel(picture.layer, CGPointMake(270,51),51,51,51,@"unplayed rail stays dim");
            [self checkTapFlight:music];
        });
    });
}
- (void)checkTapFlight:(BOOL)music {
    UIViewPropertyAnimator *running = self.transition->animator;
    __weak id owner = self.transition;
    running.fractionComplete = .55;
    afterFrames(^{
        UIView *player = self.context.from.view;
        UIImageView *flyer = self.flyer;
        HARNESS_CHECK(flyer && sg_cover.alpha == 0);
        checkCoverPixels(self.context.containerView.layer.presentationLayer, flyer.layer.presentationLayer.frame, @"tap flight crop");
        [self roundedFlight];
        CALayer *mask = self.face.layer;
        CGFloat height = mask.presentationLayer.bounds.size.height;
        HARNESS_CHECK(height < 460 && self.face.subviews.lastObject.layer.presentationLayer.opacity < .5);
        if (music) HARNESS_CHECK(mask.presentationLayer.bounds.size.width > 381.2);
        else HARNESS_CHECK(mask.presentationLayer.bounds.size.width < 381.2);
        [running continueAnimationWithTimingParameters:nil durationFactor:1];
        self.coordinator.transition = nil;
        self.transition = nil;
        __block BOOL advancedWithoutOwner = NO;
        HarnessWhen(@"tap close releases artwork", ^BOOL {
            if (!owner && running.isRunning && !self.context.completed) {
                if (self.face.layer != mask || self.flyer != flyer || !sg_coverHeld || sg_cover.alpha != 0 || sg_claims.count != 1)
                    HARNESS_FAIL(@"running tap lost its visuals when the transition owner was released");
                CALayer *shown = mask.presentationLayer;
                if (shown && shown.bounds.size.height < height) advancedWithoutOwner = YES;
            }
            return self.context.completed && !sg_claims.count;
        }, ^{
            HARNESS_CHECK(!owner && advancedWithoutOwner);
            HARNESS_CHECK(running.state == UIViewAnimatingStateInactive && self.context.result && self.context.completions == 1);
            HARNESS_CHECK(!player.layer.mask && !self.flyer && !sg_coverHeld && sg_cover.alpha == 1);
            [self cancelPullUp:4];
        });
    });
}
- (void)checkRestoredField:(UIView *)overlay {
    HARNESS_CHECK(liveField && overlay.subviews.firstObject == liveField && !liveField.translatesAutoresizingMaskIntoConstraints);
    CGRect bounds = overlay.bounds;
    overlay.bounds = CGRectMake(0, 0, 360, 780);
    [overlay layoutIfNeeded];
    HARNESS_CHECK(CGRectEqualToRect(liveField.frame, overlay.bounds));
    overlay.bounds = bounds;
    [overlay layoutIfNeeded];
}
- (void)cancelPullUp:(NSInteger)variant {
    self.variant = variant;
    [self fixtureInteractive:YES opening:YES];
    [self drag:.8 velocity:1];
    HarnessWhen(@"pulled up with the native sleeve held", ^BOOL {
        return sg_coverHeld && [self drawn:self.flyer].size.width > 250;
    }, ^{
        if (variant) HARNESS_CHECK(!self.flyingDisc || self.flyingDisc.alpha == 0);
        else {
            [self checkDiscPrint];
            sg_art = replacementCover();
            [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
            HARNESS_CHECK(self.flyer.image == sg_art && self.flyingDisc.artwork == sg_art);
        }
        [self.transition releaseCancelling:YES];
        HarnessWhen(@"cancelled pull-up releases the artwork", ^BOOL {
            return self.context.completed && !sg_coverHeld;
        }, ^{
            HARNESS_CHECK(!self.flyingDisc && (!sg_liveDisc || sg_liveDisc.alpha == 1) && !self.context.result);
            [self checkRestoredField:self.context.to.view];
            if (variant) [self cancelPullUp:variant == 4 ? 7 : 0];
            else [self renderAheadOpen];
        });
    });
}
- (void)stopped:(NSInteger)variant running:(BOOL)running {
    self.variant = variant;
    [self fixtureInteractive:YES opening:NO];
    [self drag:.33 velocity:2];
    afterFrames(^{
        [self nativeFade];
        if (variant == 4) HARNESS_CHECK(!self.flyingDisc && self.flyer.layer.presentationLayer.opacity == 0);
        if (running) [self.transition releaseCancelling:NO];
        [self.transition->animator stopAnimation:YES];
        HARNESS_CHECK(!activeMorphs.count && !self.cardShadow);
        HARNESS_CHECK(!self.context.from.view.layer.mask && !self.transition->npbSnapshotView.layer.mask &&
            !self.face && !self.flyer && !self.flyingDisc && !sg_coverHeld && !transitionLinks.count && !sg_claims.count);
        afterFrames(^{
            HARNESS_CHECK(self.context.completions == 0 && !self.context.from.view.layer.mask &&
                !self.transition->npbSnapshotView.hidden && !transitionLinks.count && !sg_claims.count && !sg_coverHeld);
            HARNESS_CHECK(sg_cover.alpha == (variant == 4 ? 0 : 1) && self.context.containerView.layer.speed == 1);
            if (!running) [self stopped:variant running:YES];
            else if (variant < 6) [self stopped:variant+1 running:NO];
            else { self.variant = 0; [self backgroundClose]; }
        });
    });
}
- (void)backgroundClose {
    [self fixtureInteractive:YES opening:NO];
    [self drag:.5 velocity:1];
    HarnessWhen(@"closing cover leaves its slot", ^BOOL {
        return sg_coverHeld && [self drawn:self.flyer].size.width < 250;
    }, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
        UIView *player = self.context.from.view;
        HARNESS_CHECK(!player.layer.mask && CATransform3DIsIdentity(player.layer.sublayerTransform));
        HARNESS_CHECK(!sg_coverHeld && sg_cover.alpha == 1 && !self.flyer && !self.flyingDisc && !transitionLinks.count);
        [self.transition->animator stopAnimation:YES];
        [self interrupted:NO];
    });
}
- (UIImageView *)flyer {
    for (UIView *v in self.context.containerView.subviews)
        if ([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image == sg_art) return (id)v;
    return nil;
}
- (SGRPlayerCoverCDView *)flyingDisc {
    for (UIView *v in self.context.containerView.subviews)
        if ([v isKindOfClass:SGRPlayerCoverCDView.class]) return (id)v;
    return nil;
}
- (void)checkDiscPrint {
    SGRPlayerCoverCDView *disc = self.flyingDisc;
    CALayer *shown = disc.layer.presentationLayer;
    CATransform3D rotation = disc.subviews.firstObject.layer.presentationLayer.transform;
    CGFloat angle = atan2(rotation.m12, rotation.m11);
    if (fabs(angle - M_PI / 3) > .001)
        HARNESS_FAIL(@"CD print at two seconds should render at 60 degrees, got %.2f", angle * 180 / M_PI);
    CGRect sleeve = self.flyer.layer.presentationLayer.frame;
    HARNESS_CHECK(shown && shown.opacity > .98 && CGRectGetMaxX(shown.frame) > CGRectGetMaxX(sleeve));
    CGPoint print = CGPointMake(CGRectGetMaxX(sleeve) + (CGRectGetMaxX(shown.frame)-CGRectGetMaxX(sleeve))*.3,
                                CGRectGetMidY(shown.frame));
    checkCoverPixel(self.context.containerView.layer.presentationLayer, print, 0, 0, 255, @"exposed morph CD print");
}
- (void)interrupted:(BOOL)reparent {
    [self fixtureInteractive:YES opening:YES];
    liveField.backgroundColor = UIColor.whiteColor;
    [self drag:.35 velocity:1];
    afterFrames(^{
        UIView *overlay = self.context.to.view;
        nearValue([self drawn:liveField].size.width, 379.6, @"interactive open face");
        HARNESS_CHECK(liveField.superview == overlay && !liveField.translatesAutoresizingMaskIntoConstraints);
        // Sample the same presentation clock as the follower; UIKit snapshots resample the paused native animator.
        CALayer *scene = self.context.containerView.layer.presentationLayer;
        // At 35% the white field covers x=5.2…384.8, y=453.05…784.85 at 35% opacity.
        checkCoverPixel(scene, CGPointMake(6,620), 89,89,89, @"open left edge");
        checkCoverPixel(scene, CGPointMake(383,620), 89,89,89, @"open right edge");
        checkCoverPixel(scene, CGPointMake(195,783), 89,89,89, @"open bottom edge");
        checkCoverPixel(scene, CGPointMake(195,454), 89,89,89, @"open top edge");
        checkCoverPixel(scene, CGPointMake(195,452), 0,0,0, @"above open face");
        checkCoverPixel(scene, CGPointMake(195,785), 0,0,0, @"below open face");
        CGFloat artWidth = [self drawn:self.flyer].size.width;
        HARNESS_CHECK(sg_header.layer.mask && CGRectGetMaxY(sg_header.layer.mask.frame) <= 0);
        [self checkDiscPrint];
        HARNESS_CHECK(artWidth > 40 && artWidth < 342 && sg_cover.alpha == 0);
        CAFrameRateRange range = self.observedLink.preferredFrameRateRange;
        HARNESS_CHECK(range.minimum == 80 && range.maximum == 120 && range.preferred == 120);
        [self drag:.98 velocity:1];
        afterFrames(^{
            nearValue([self drawn:liveField].size.width, 389.68, @"held open face");
            HARNESS_CHECK(CGRectContainsRect(sg_header.layer.mask.frame, sg_header.bounds));
            [self checkDiscPrint];
            UIImageView *oldArt = self.flyer;
            HARNESS_CHECK([self drawn:oldArt].size.width > artWidth);
            _TtC19MainUI_TabBarUIImpl24CompactOverlayTransition *openingOwner = self.transition;
            UIViewPropertyAnimator *opening = self.transition->animator;
            CompactContext *openingContext = self.context;
            CompactContext *close = [CompactContext new];
            close.from = self.context.to; close.to = [UIViewController new];
            close.interactive = YES;
            close.containerView = self.context.containerView;
            if (reparent) {
                close.containerView = [[UIView alloc] initWithFrame:self.context.containerView.frame];
                [self.context.containerView.superview addSubview:close.containerView];
                [close.containerView addSubview:overlay];
                [self.context.containerView removeFromSuperview];
            }
            self.context = close;
            self.transition = [_TtC19MainUI_TabBarUIImpl24CompactOverlayTransition new];
            self.coordinator.transition = self.transition;
            [self.transition startInteractiveTransition:close];
            UIImageView *closeArt = self.flyer;
            HARNESS_CHECK(!oldArt.superview && closeArt && overlay.layer.mask && !overlay.layer.filters.count && sg_coverHeld && !sg_header.layer.mask);
            SEL tick = self.observedTick, finish = NSSelectorFromString(@"finish");
            ((void (*)(id,SEL,id))[self.observedTarget methodForSelector:tick])(self.observedTarget,tick,self.observedLink);
            ((void (*)(id,SEL))[self.observedTarget methodForSelector:finish])(self.observedTarget,finish);
            afterFrames(^{
                // The paused native open still contributes its presentation-layer position.
                CGFloat initialY = [self drawn:overlay].origin.y;
                [self drag:.47 velocity:1];
                afterFrames(^{
                    openingContext.interactive = NO;
                    [openingOwner animateTransition:openingContext];
                    if (self.flyer != closeArt || !sg_coverHeld)
                        HARNESS_FAIL(@"superseded open displaced the close");
                    [self roundedFlight];
                    nearValue([self drawn:overlay].origin.y - initialY, .47*697, @"single displacement during interruption");
                    [self drag:1 velocity:1];
                    afterFrames(^{
                        nearValue([self drawn:overlay].origin.y - initialY, 697, @"single displacement at full drag");
                        HARNESS_CHECK(self.flyer == closeArt && sg_coverHeld);
                        [opening continueAnimationWithTimingParameters:nil durationFactor:1];
                        HarnessWhen(@"native opening finishes underneath the held close", ^BOOL { return openingContext.completed; }, ^{
                            afterFrames(^{
                                nearValue([self drawn:overlay].origin.y, 697, @"native close endpoint");
                                [self release:NO then:^{
                                    [self checkRestoredField:overlay];
                                    HARNESS_CHECK(!activeMorphs.count);
                                    if (!reparent) [self interrupted:YES];
                                    else [self tapCheck];
                                }];
                            });
                        });
                    });
                });
            });
        });
    });
}
// The render server draws the presented player where its animation is at display time, past the position the
// follower last read. Moving the player on without a tick must move the card's color with its face.
- (void)renderAheadOpen {
    self.variant = 0;
    sg_fieldColor = UIColor.redColor;
    [self fixtureInteractive:YES opening:YES];
    liveField.backgroundColor = UIColor.whiteColor;
    UIView *overlay = self.context.to.view;
    [self drag:.35 velocity:1];
    afterFrames(^{
        self.observedLink.paused = YES;
        self.transition->animator.fractionComplete = .45;
        HarnessWhen(@"player drawn past the follower's frame", ^BOOL {
            return fabs([self drawn:overlay].origin.y - 697 * .55) < .5;
        }, ^{
            CALayer *scene = self.context.containerView.layer.presentationLayer;
            // Placed at 35% (face y 453.05…784.85), drawn 69.7pt higher at 45% opacity: the face ends at y 715.15.
            checkCoverPixel(scene, CGPointMake(195,690), 115,115,115, @"face drawn ahead");
            checkCoverPixel(scene, CGPointMake(195,770), 0,0,0, @"no card color left at the follower's bottom edge");
            checkCoverPixel(scene, CGPointMake(6,770), 0,0,0, @"no card color left at the follower's bottom corner");
            self.observedLink.paused = NO;
            sg_fieldColor = nil;
            [self.transition releaseCancelling:NO];
            HarnessWhen(@"render-ahead open completes", ^BOOL { return self.context.completed && !overlay.layer.mask; }, ^{
                HARNESS_CHECK(self.context.result && !overlay.layer.backgroundColor);
                [self clipTakesSleeveOpen];
            });
        });
    });
}
// The first open after a launch: the player's clip arrives after the morph has begun and takes the sleeve.
// The bar's thumbnail shows exactly once throughout: under the flying sleeve, then on the card itself.
- (void)clipTakesSleeveOpen {
    self.variant = 8;
    [self fixtureInteractive:NO opening:YES];
    CGRect thumbnail = [sg_barArt convertRect:sg_barArt.bounds toView:self.context.containerView];
    CGPoint art = CGPointMake(CGRectGetMidX(thumbnail), CGRectGetMidY(thumbnail));
    UIViewPropertyAnimator *running = self.transition->animator;
    [running pauseAnimation];
    running.fractionComplete = .01;
    HarnessWhen(@"open's first drawn frame", ^BOOL { return self.context.to.view.layer.presentationLayer != nil; }, ^{
        sg_card.alpha = 0; // Spotify hides the bar while its stand-ins move
        checkCoverPixel(self.context.containerView.layer.presentationLayer, art, 0,0,255, @"sleeve over the bar's thumbnail");
        running.fractionComplete = .45;
        afterFrames(^{
            // The sleeve has flown off; the black player face, not a second thumbnail, is over the card.
            checkCoverPixel(self.context.containerView.layer.presentationLayer, art, 0,0,0, @"no thumbnail left behind the flying sleeve");
            running.fractionComplete = .01;
            sg_stage = YES;
            afterFrames(^{
                HARNESS_CHECK(self.flyer.layer.presentationLayer.opacity == 0);
                checkCoverPixel(self.context.containerView.layer.presentationLayer, art, 255,0,0, @"thumbnail kept when no sleeve flies");
                [running continueAnimationWithTimingParameters:nil durationFactor:1];
                HarnessWhen(@"clip open completes", ^BOOL { return self.context.completed && !self.context.to.view.layer.mask; }, ^{
                    sg_stage = NO;
                    sg_card.alpha = 1;
                    HARNESS_CHECK(self.context.result && !self.flyer && !sg_coverHeld);
                    [self coldFirstOpenCancelling:YES];
                });
            });
        });
    });
}
- (void)coldFirstOpenCancelling:(BOOL)cancel {
    self.variant = 9;
    [self fixtureInteractive:YES opening:YES];
    UIView *overlay = self.context.to.view;
    CGRect thumbnail = [sg_barArt convertRect:sg_barArt.bounds toView:self.context.containerView];
    HARNESS_CHECK(!liveField && CGRectIsNull(SGRPlayerCoverFrameIn(overlay)));
    HARNESS_CHECK(self.flyer && !self.flyer.hidden && self.flyer.alpha == 1);
    checkCoverPixel(self.context.containerView.layer, CGPointMake(CGRectGetMidX(thumbnail), CGRectGetMidY(thumbnail)), 0,0,255,
                    @"sleeve on the cold open's first frame");
    if (SGRedesignAvailable()) HARNESS_CHECK(CGColorEqualToColor(overlay.layer.backgroundColor, UIColor.redColor.CGColor));
    [self drag:.4 velocity:1];
    HarnessWhen(@"sleeve expanding before the player exists", ^BOOL {
        return [self drawn:self.flyer].size.width > 120;
    }, ^{
        CGRect before = self.flyer.frame;
        checkCoverPixels(self.context.containerView.layer.presentationLayer, [self drawn:self.flyer], @"cold flight");
        MorphField *field = [[MorphField alloc] initWithFrame:overlay.bounds];
        field.backgroundColor = sg_fieldColor;
        [overlay insertSubview:field atIndex:0];
        liveField = field;
        self.delayedSlot.alpha = sg_coverHeld ? 0 : 1;
        [overlay addSubview:self.delayedSlot];
        self.delayedSlot = nil;
        SEL tick = self.observedTick;
        ((void (*)(id,SEL,id))[self.observedTarget methodForSelector:tick])(self.observedTarget,tick,self.observedLink);
        HARNESS_CHECK(CGRectEqualToRect(self.flyer.frame, before) && sg_coverHeld && sg_cover.alpha == 0);
        [self drag:.95 velocity:1];
        HarnessWhen(@"sleeve converges to the larger real slot", ^BOOL {
            return [self drawn:self.flyer].size.width > 315;
        }, ^{
            HARNESS_CHECK(sg_coverHeld && sg_cover.alpha == 0);
            [self.transition releaseCancelling:cancel];
            HarnessWhen(@"cold open releases the native sleeve", ^BOOL {
                return self.context.completed && !overlay.layer.mask;
            }, ^{
                sg_fieldColor = nil;
                HARNESS_CHECK(self.context.result == !cancel && !self.flyer && !sg_coverHeld && sg_cover.alpha == 1);
                HARNESS_CHECK(!overlay.layer.backgroundColor);
                if (cancel) [self coldFirstOpenCancelling:NO];
                else [self stalledColdTapOpen];
            });
        });
    });
}
// Cold-launch tap open when the main thread stalls before the display link ticks: the render server
// advances Spotify's overlay animation, so the mask, scale, landing fade, and flying cover must
// advance with it instead of floating an unexpanded pill while the landing card stays opaque below.
// When a transient displaced native slot arrives at landing before finish, the locked predicted cover
// target must keep the flyer at the landed slot instead of jumping over the controls.
- (void)stalledColdTapOpen {
    sg_coverScale = 0.73;
    self.variant = 9;
    [self fixtureInteractive:NO opening:YES];
    self.observedLink.paused = YES;
    __block CFTimeInterval completedAt = 0;
    __weak typeof(self) weakSelf = self;
    self.context.atCompletion = ^{
        completedAt = CACurrentMediaTime();
        weakSelf.coordinator.transition = nil;
        weakSelf.transition = nil;
    };
    UIView *overlay = self.context.to.view;
    UIView *landing = nil;
    for (UIView *view in self.context.containerView.subviews)
        if (SGIsGlassSurface(view.subviews.firstObject)) landing = view;
    HARNESS_CHECK(landing && overlay.layer.mask);
    CGRect predicted = SGRPlayerOpeningCoverIn(overlay);
    HarnessWhen(@"stalled cold tap open advances on the render server", ^BOOL {
        CGRect drawn = [self drawn:overlay];
        return !CGRectIsNull(drawn) && drawn.origin.y < 420;
    }, ^{
        CGRect drawn = [self drawn:overlay];
        CALayer *mask = overlay.layer.mask.presentationLayer;
        HARNESS_CHECK(mask && mask.bounds.size.height > 200);
        HARNESS_CHECK(landing.layer.presentationLayer.opacity < 0.7);
        CGRect art = [self drawn:self.flyer];
        HARNESS_CHECK(!CGRectIsNull(art) && art.size.width > 80 && CGRectGetMidY(art) < 600);
        CALayer *scene = self.context.containerView.layer.presentationLayer;
        uint8_t pixel[4] = {};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space,
                                                 kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        // Sample clear of the flying cover (maxX <= 333) and 64pt below a frozen 56pt pill.
        CGContextTranslateCTM(ctx, -360, -floor(drawn.origin.y + 120));
        [scene renderInContext:ctx];
        CGContextRelease(ctx);
        if (pixel[0] < 40)
            HARNESS_FAIL(@"stalled cold open stayed pill-sized at y=%.1f: pixel (%d,%d,%d) mask h=%.1f",
                         drawn.origin.y, pixel[0], pixel[1], pixel[2], mask.bounds.size.height);
        // Keep display link paused through animator completion and transition release, then inject a
        // transient +332pt vertically displaced native cover slot and tick once before finish.
        HarnessWhen(@"stalled cold tap open completes underneath paused display link", ^BOOL {
            return self.context.completed && completedAt > 0;
        }, ^{
            CGRect displaced = CGRectOffset(predicted, 0, 332);
            self.delayedSlot.frame = displaced;
            self.delayedSlot.alpha = sg_coverHeld ? 0 : 1;
            [overlay addSubview:self.delayedSlot];
            SEL tick = self.observedTick;
            ((void (*)(id,SEL,id))[self.observedTarget methodForSelector:tick])(self.observedTarget, tick, self.observedLink);
            HARNESS_CHECK(overlay.layer.mask && self.flyer && sg_coverHeld && sg_cover.alpha == 0);
            nearValue(self.flyer.frame.origin.y, predicted.origin.y, @"model flyer y stays at predicted slot");
            nearValue(self.flyer.frame.size.width, predicted.size.width, @"model flyer width stays at predicted slot");
            CGRect drawnFlyer = [self drawn:self.flyer];
            if (!CGRectIsNull(drawnFlyer)) {
                nearValue(drawnFlyer.origin.y, predicted.origin.y, @"presented flyer y stays at predicted slot");
                nearValue(drawnFlyer.size.width, predicted.size.width, @"presented flyer width stays at predicted slot");
            }
            uint8_t controlPixel[4] = {};
            CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
            CGContextRef cctx = CGBitmapContextCreate(controlPixel, 1, 1, 8, 4, rgb,
                                                      kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
            CGColorSpaceRelease(rgb);
            CGContextTranslateCTM(cctx, -CGRectGetMidX(displaced), -CGRectGetMidY(displaced));
            [self.context.containerView.layer renderInContext:cctx];
            CGContextRelease(cctx);
            if (controlPixel[2] > 40 || controlPixel[0] < 150)
                HARNESS_FAIL(@"flyer jumped into +332pt controls zone: pixel (%d,%d,%d) model %@",
                             controlPixel[0], controlPixel[1], controlPixel[2], NSStringFromCGRect(self.flyer.frame));
            self.delayedSlot.frame = predicted;
            self.delayedSlot = nil;
            CFTimeInterval unpausedAt = CACurrentMediaTime();
            self.observedLink.paused = NO;
            HarnessWhen(@"stalled cold tap open finishes promptly without duplicate cover", ^BOOL {
                return !overlay.layer.mask;
            }, ^{
                CFTimeInterval settleDelay = CACurrentMediaTime() - unpausedAt;
                if (settleDelay >= 0.45)
                    HARNESS_FAIL(@"stalled cold tap open hung %.2fs after resume (retained sgr.morph.* keys)", settleDelay);
                sg_coverScale = 1;
                sg_fieldColor = nil;
                HARNESS_CHECK(self.context.result && !overlay.layer.backgroundColor && !overlay.layer.animationKeys.count);
                HARNESS_CHECK(!landing.superview && !self.flyer && !sg_coverHeld && sg_cover.alpha == 1);
                [self stalledColdFullBleedTapOpen];
            });
        });
    });
}
- (void)stalledColdFullBleedTapOpen {
    self.variant = 10;
    [self fixtureInteractive:NO opening:YES];
    self.observedLink.paused = YES;
    __block CFTimeInterval completedAt = 0;
    __weak typeof(self) weakSelf = self;
    self.context.atCompletion = ^{
        completedAt = CACurrentMediaTime();
        weakSelf.coordinator.transition = nil;
        weakSelf.transition = nil;
    };
    UIView *overlay = self.context.to.view;
    UIView *landing = nil;
    for (UIView *view in self.context.containerView.subviews)
        if (SGIsGlassSurface(view.subviews.firstObject)) landing = view;
    HARNESS_CHECK(landing && overlay.layer.mask && SGRPlayerCoverHidden());
    HARNESS_CHECK(!self.flyer || self.flyer.hidden || self.flyer.alpha == 0);
    HarnessWhen(@"stalled full-bleed cold tap open advances on the render server", ^BOOL {
        CGRect drawn = [self drawn:overlay];
        return !CGRectIsNull(drawn) && drawn.origin.y < 420;
    }, ^{
        CGRect drawn = [self drawn:overlay];
        CALayer *mask = overlay.layer.mask.presentationLayer;
        HARNESS_CHECK(mask && mask.bounds.size.height > 200);
        HARNESS_CHECK(landing.layer.presentationLayer.opacity < 0.7);
        HARNESS_CHECK(!self.flyer || self.flyer.hidden || self.flyer.alpha == 0);
        CALayer *scene = self.context.containerView.layer.presentationLayer;
        uint8_t pixel[4] = {};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space,
                                                 kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        CGContextTranslateCTM(ctx, -360, -floor(drawn.origin.y + 120));
        [scene renderInContext:ctx];
        CGContextRelease(ctx);
        if (pixel[0] < 40)
            HARNESS_FAIL(@"stalled full-bleed cold open stayed pill-sized at y=%.1f: pixel (%d,%d,%d)",
                         drawn.origin.y, pixel[0], pixel[1], pixel[2]);
        self.observedLink.paused = NO;
        HarnessWhen(@"stalled full-bleed cold tap open finishes promptly", ^BOOL {
            return self.context.completed && completedAt > 0 && !overlay.layer.mask;
        }, ^{
            CFTimeInterval settleDelay = CACurrentMediaTime() - completedAt;
            if (settleDelay >= 0.45)
                HARNESS_FAIL(@"stalled full-bleed cold tap open hung %.2fs after completion", settleDelay);
            sg_stage = NO;
            sg_fieldColor = nil;
            self.delayedSlot = nil;
            HARNESS_CHECK(self.context.result && !overlay.layer.backgroundColor && !overlay.layer.animationKeys.count);
            HARNESS_CHECK(!landing.superview && !self.flyer && !sg_coverHeld);
            [self stalledWarmTapOpen];
        });
    });
}
// Warm non-interactive tap open where the native cover slot already exists at t=0: an early tick
// followed by a mid-flight main-thread hitch must keep sgr.morph.* active on the flyer so it
// advances in lockstep with the overlay instead of lagging over the title/artist region.
- (void)stalledWarmTapOpen {
    self.variant = 0;
    [self fixtureInteractive:NO opening:YES];
    __block CFTimeInterval completedAt = 0;
    __weak typeof(self) weakSelf = self;
    self.context.atCompletion = ^{
        completedAt = CACurrentMediaTime();
        weakSelf.coordinator.transition = nil;
        weakSelf.transition = nil;
    };
    UIView *overlay = self.context.to.view;
    UIView *landing = nil;
    for (UIView *view in self.context.containerView.subviews)
        if (SGIsGlassSurface(view.subviews.firstObject)) landing = view;
    HARNESS_CHECK(landing && overlay.layer.mask && self.flyer && !CGRectIsNull(SGRPlayerCoverFrameIn(overlay)));
    SEL tick = self.observedTick;
    NSUInteger reads = sg_coverReads;
    ((void (*)(id,SEL,id))[self.observedTarget methodForSelector:tick])(self.observedTarget, tick, self.observedLink);
    HARNESS_CHECK(sg_coverReads == reads && [sg_header.layer.mask animationForKey:@"sgr.morph.position"]);
    HARNESS_CHECK(self.flyer.layer.animationKeys.count > 0);
    self.observedLink.paused = YES;
    HarnessWhen(@"stalled warm tap open advances flyer in lockstep with overlay", ^BOOL {
        CGRect drawn = [self drawn:overlay];
        return !CGRectIsNull(drawn) && drawn.origin.y < 120;
    }, ^{
        CGRect drawn = [self drawn:overlay];
        CGFloat t = 1 - drawn.origin.y / 697;
        CALayer *shade = self.cardShadow.presentationLayer;
        HARNESS_CHECK(shade.shadowPath && CGPathGetBoundingBox(shade.shadowPath).size.height > 650);
        HARNESS_CHECK(shade.shadowOpacity < .05);
        HARNESS_CHECK([[overlay.layer.presentationLayer valueForKeyPath:@"filters.sgrMorphArrival.inputRadius"] doubleValue] < 2);
        HARNESS_CHECK([self drawn:self.flyingDisc].size.width > 85);
        CGFloat expectedW = 40 + (342 - 40) * t;
        CGFloat expectedY = 705 + (115 - 705) * t;
        CGRect art = [self drawn:self.flyer];
        HARNESS_CHECK(self.flyer.layer.animationKeys.count > 0);
        if (CGRectIsNull(art) || fabs(art.size.width - expectedW) > 25 || fabs(art.origin.y - expectedY) > 40)
            HARNESS_FAIL(@"warm tap-open flyer lagged behind overlay at t=%.2f (expected w=%.1f y=%.1f): %@",
                         t, expectedW, expectedY, NSStringFromCGRect(art));
        CFTimeInterval unpausedAt = CACurrentMediaTime();
        self.observedLink.paused = NO;
        HarnessWhen(@"stalled warm tap open finishes promptly", ^BOOL {
            return self.context.completed && completedAt > 0 && !overlay.layer.mask;
        }, ^{
            CFTimeInterval settleDelay = CACurrentMediaTime() - MAX(completedAt, unpausedAt);
            if (settleDelay >= 0.45)
                HARNESS_FAIL(@"stalled warm tap open hung %.2fs after resume", settleDelay);
            HARNESS_CHECK(self.context.result && !overlay.layer.backgroundColor && !overlay.layer.animationKeys.count);
            HARNESS_CHECK(!landing.superview && !self.flyer && !sg_coverHeld && sg_cover.alpha == 1 && !sg_header.layer.mask);
            [self tapOpen:4];
        });
    });
}
- (void)tapOpen:(NSInteger)variant {
    self.variant = variant;
    [self fixtureInteractive:NO opening:YES];
    HARNESS_CHECK(fabs(self.transition->animator.duration - 0.30) < 0.0001);
    HARNESS_CHECK(fabs([self.transition transitionDuration:self.context] - 0.30) < 0.0001);
    HARNESS_CHECK(self.context.containerView.layer.speed == 1);
    HARNESS_CHECK(!self.context.to.view.maskView && self.context.to.view.layer.mask);
    UIViewPropertyAnimator *running = self.transition->animator;
    [running pauseAnimation];
    UIView *landing = nil;
    for (UIView *view in self.context.containerView.subviews)
        if (SGIsGlassSurface(view.subviews.firstObject)) landing = view;
    HARNESS_CHECK(landing && SGRPlayerCoverHidden() == (variant == 4));
    [self sampleTapOpen:landing first:YES];
}
- (void)sampleTapOpen:(UIView *)landing first:(BOOL)first {
    UIView *bar = self.transition->npbSnapshotView;
    UIView *thumb = bar.subviews.firstObject;
    CGRect card = [sg_card convertRect:sg_card.bounds toView:self.window];
    UIViewPropertyAnimator *running = self.transition->animator;
    CGFloat fraction = first ? .02 : .45;
    running.fractionComplete = fraction;
    HarnessWhen(@"tap open follows the moving native bar", ^BOOL {
        CALayer *overlay = self.context.to.view.layer.presentationLayer;
        return overlay && fabs(overlay.opacity - fraction) < .001 &&
               [self drawn:liveField].size.width > (first ? 374 : 380);
    }, ^{
        CALayer *shown = landing.layer.presentationLayer;
        HARNESS_CHECK(shown.opacity > 0 && !shown.hidden && shown.masksToBounds && shown.cornerRadius == 24);
        nearValue(self.context.to.view.layer.mask.bounds.size.height,
                  56 * 390.0 / 374 * (1 - fraction) + 844 * fraction, @"paused tap keeps the primed mask height");
        HARNESS_CHECK(CGRectEqualToRect([self drawn:landing], card));
        CGRect native = [self drawn:thumb];
        HARNESS_CHECK(bar.layer.presentationLayer.opacity > 0 && !bar.hidden && !CGRectIsEmpty(native));
        HARNESS_CHECK(CGRectGetMinY(native) < CGRectGetMinY(card) - 20);
        nearValue(CGRectGetMinY(native), CGRectGetMinY(card) - 20 - 60 * fraction, @"moving native thumbnail");
        CGPoint tip = CGPointMake(CGRectGetMidX(native), CGRectGetMinY(native) + 2);
        CALayer *art = self.flyer.layer.presentationLayer;
        if (SGRPlayerCoverHidden()) HARNESS_CHECK(!art || art.hidden || art.opacity == 0);
        else {
            HARNESS_CHECK(sg_coverHeld && sg_cover.alpha == 0 && !art.hidden && art.opacity == 1);
            HARNESS_CHECK(!CGRectContainsPoint(art.frame, tip));
            HARNESS_CHECK(art.frame.size.width > 40 && art.frame.size.width < 342);
            nearValue(art.frame.size.width, art.frame.size.height, @"square tap-open sleeve");
            checkCoverPixel(self.context.containerView.layer.presentationLayer,
                            CGPointMake(CGRectGetMidX(art.frame), CGRectGetMidY(art.frame)), 0,0,255,
                            @"square tap-open sleeve is visible");
        }
        checkCoverPixel(self.context.containerView.layer.presentationLayer, tip, 0,0,0,
                        @"no native thumbnail above the stationary open card");
        if (first) { [self sampleTapOpen:landing first:NO]; return; }
        [running continueAnimationWithTimingParameters:nil durationFactor:1];
        HarnessWhen(@"tap open releases the landing and cover", ^BOOL {
            return self.context.completed && !self.context.to.view.layer.mask;
        }, ^{
            HARNESS_CHECK(self.context.result && !landing.superview && !bar.layer.mask && !sg_coverHeld && !self.flyer);
            [self checkRestoredField:self.context.to.view];
            if (self.variant == 4) [self tapOpen:0];
            else [self protectedPathsCheck];
        });
    });
}
- (void)protectedPathsCheck {
    sg_card = nil;
    self.context.from = self.context.to;
    self.context.to = [UIViewController new];
    self.context.from.view.frame = self.context.containerView.bounds;
    self.context.from.view.alpha = 1;
    self.context.completed = NO;
    self.transition = [_TtC19MainUI_TabBarUIImpl24CompactOverlayTransition new];
    [self.transition animateTransition:self.context];
    HARNESS_CHECK(fabs([self.transition transitionDuration:self.context] - 0.30) < 0.0001);
    HARNESS_CHECK(fabs(self.transition->animator.duration - 0.30) < 0.0001);
    HARNESS_CHECK(!self.context.from.view.layer.mask && self.context.containerView.layer.speed == 1);
    HarnessWhen(@"tap close without the bar", ^BOOL { return self.context.completed; }, ^{
        HARNESS_CHECK(self.context.result);
        [self fallback:NO];
    });
}
- (void)fallback:(BOOL)regular {
    self.regular = regular;
    sg_reduced = !regular;
    [self fixtureInteractive:NO opening:NO];
    HARNESS_CHECK(!self.context.from.view.layer.mask && !self.observedLink && !sg_claims.count &&
                  !self.context.from.view.layer.filters.count && !self.cardShadow);
    HarnessWhen(@"unmodified Spotify tap", ^BOOL { return self.context.completed; }, ^{
        HARNESS_CHECK(self.context.completions == 1 && self.context.result);
        if (!regular) [self fallback:YES];
        else { NSLog(@"[morph] PASS rounded close, release/cancel/re-grab/stop, interactive open, interruption, tap and fallback"); exit(0); }
    });
}
- (void)unsupportedOwnerCheck {
    [self fixtureInteractive:NO opening:NO];
    if (fabs(self.declaredDuration - 0.30) > 0.0001)
        HARNESS_FAIL(@"unsupported owner duration expected 0.30, got %.2f", self.declaredDuration);
    HARNESS_CHECK(fabs([self.transition transitionDuration:self.context] - 0.30) < 0.0001);
    HARNESS_CHECK(fabs(self.transition->animator.duration - 0.30) < 0.0001);
    // The original follower, not Music-close geometry or its clock, still handles the close.
    HARNESS_CHECK(!self.context.from.view.maskView && self.context.from.view.layer.mask);
    HARNESS_CHECK(self.context.containerView.layer.speed == 1.5);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        HARNESS_CHECK(self.context.completed && self.context.result);
        HARNESS_CHECK(!self.context.from.view.layer.mask && self.context.containerView.layer.speed == 1);
        NSLog(@"[morph] PASS unsupported owner keeps original duration, animator and follower with switch on");
        exit(0);
    });
}
- (void)pullUp:(BOOL)cancel {
    self.pullFromBar = YES;
    [self fixtureInteractive:YES opening:YES];
    UIView *player = self.context.to.view;
    HARNESS_CHECK(self.coordinator->transitioningDelegate && self.coordinator->transitioningDelegate->activeTransition == self.transition);
    [self drag:.5 velocity:-1];
    HarnessWhen(@"native up-pan drives half-open player", ^BOOL {
        return fabs([self drawn:liveField].size.width - 382) < .15;
    }, ^{
        nearValue([[player.layer valueForKeyPath:@"filters.sgrMorphArrival.inputRadius"] doubleValue], 4, @"half-open player blur");
        CALayer *shade = self.cardShadow;
        HARNESS_CHECK(shade.shadowPath && fabs(shade.shadowOpacity * shade.superlayer.opacity - .05) < .001);
        nearValue(CGPathGetBoundingBox(shade.shadowPath).size.height, 450, @"card shadow follows height");
        nearValue(shade.shadowRadius, 6, @"shadow softening");
        nearValue(shade.shadowOffset.height, 2, @"shadow offset");
        if (SGRedesignAvailable()) {
            nearValue([self drawn:self.flyer].size.width, 183.5611, @"independent sleeve growth");
            nearValue([self drawn:self.flyingDisc].size.width, 70, @"independent disc growth");
            HARNESS_CHECK(fabs(self.landingControls.transform.a - .975) < .001);
        }
        [self drag:1 + 100 / self.window.bounds.size.height velocity:-1];
        HarnessWhen(@"upward pull past paused endpoint", ^BOOL {
            return fabs(CGRectGetMinY([self drawn:liveField]) + 30.463766) < .15;
        }, ^{
            nearValue(CGRectGetMaxY([self drawn:liveField]), 844, @"no exposed bottom edge");
            HARNESS_CHECK(!player.layer.filters.count && shade.shadowOpacity == 0);
            [self drag:.75 velocity:1];
            HarnessWhen(@"reversal brings blur back", ^BOOL {
                return fabs([self drawn:liveField].size.width - 386) < .15;
            }, ^{
                nearValue([[player.layer valueForKeyPath:@"filters.sgrMorphArrival.inputRadius"] doubleValue], 2, @"reversed player blur");
                HARNESS_CHECK(fabs(shade.shadowOpacity * shade.superlayer.opacity - .0125) < .001);
                [self drag:1 + 1000 / self.window.bounds.size.height velocity:-1];
                HarnessWhen(@"saturated pull", ^BOOL {
                    return fabs(CGRectGetMinY([self drawn:liveField]) + 40) < .15;
                }, ^{
                    HARNESS_CHECK(!player.layer.filters.count && shade.shadowOpacity == 0);
                    CATransform3D held = player.layer.sublayerTransform;
                    self.pan.velocity = cancel ? 1 : -1;
                    self.pan.testState = UIGestureRecognizerStateEnded;
                    [self.coordinator handlePresentPan:self.pan];
                    HARNESS_CHECK(!self.coordinator->transitioningDelegate->activeTransition);
                    SEL tick = self.observedTick;
                    ((void (*)(id,SEL,id))[self.observedTarget methodForSelector:tick])(self.observedTarget,tick,self.observedLink);
                    HARNESS_CHECK(CATransform3DEqualToTransform(player.layer.sublayerTransform, held));
                    HarnessWhen(@"native open resolves after release", ^BOOL {
                        return self.context.completed && !player.layer.mask;
                    }, ^{
                        HARNESS_CHECK(self.context.result != cancel && !player.layer.filters.count &&
                                      !self.cardShadow && !transitionLinks.count && CATransform3DIsIdentity(player.layer.sublayerTransform));
                        sg_pullUp = YES;
                        self.pullFromBar = NO;
                        if (cancel) [self pullUp:NO];
                        else if (SGRedesignAvailable()) [self startCloseChecks];
                        else [self legacyTerminal:0];
                    });
                });
            });
        });
    });
}
- (void)run {
    class_replaceMethod(UIScreen.class, NSSelectorFromString(@"_displayCornerRadius"),
                        imp_implementationWithBlock(^CGFloat(id screen) { return 55; }), "d@:");
#if MORPH_UNSUPPORTED_OWNER
    [self unsupportedOwnerCheck];
    return;
#endif
    self.cropCheck = YES;
    transitionLinks = [NSMutableSet set];
    Method invalidate = class_getInstanceMethod(CADisplayLink.class,@selector(invalidate));
    invalidateUIKit = (void *)method_setImplementation(invalidate,(IMP)recordInvalidate);
    [self pullUp:YES];
}
- (void)startCloseChecks {
    [self fixtureInteractive:YES opening:NO];
    HARNESS_CHECK(self.declaredDuration == .30 && self.transition->animator.duration == self.declaredDuration);
    CADisplayLink *motion = [CADisplayLink displayLinkWithTarget:self selector:@selector(movingFrame:)];
    [motion addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)legacyTerminal:(NSUInteger)path {
    [self fixtureInteractive:YES opening:YES];
    UIView *overlay = self.context.to.view;
    HARNESS_CHECK(overlay.layer.mask && self.transition->tabBarSnapshotView.hidden);
    [self drag:.8 velocity:1];
    HarnessWhen(@"live glass and CD in the open morph", ^BOOL {
        return [self drawn:liveField].size.width > 380 && sg_coverHeld;
    }, ^{
        __block SGRPlayerCoverCDView *disc = nil;
        __block UIView *glass = nil;
        for (UIView *host in self.context.containerView.subviews) {
            for (UIView *view in host.subviews) {
                if ([view isKindOfClass:SGRPlayerCoverCDView.class]) disc = (id)view;
                if ([view conformsToProtocol:@protocol(SGAdaptiveGlass)] && host.clipsToBounds) glass = view;
            }
        }
        HARNESS_CHECK(transitionLinks.count == 1 && self.transition->tabBarView.alpha == 1);
        HARNESS_CHECK(activeMorphs.count == 1);
        HARNESS_CHECK(disc && disc.rotationPhase == 2 && disc.superview.clipsToBounds);
        HARNESS_CHECK(CGRectContainsRect(disc.superview.bounds,disc.frame) && disc.bounds.size.width == 100);
        HARNESS_CHECK(glass.window && glass.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
        if (path == 2) [overlay removeFromSuperview];
        else if (path == 3) [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
        if ((path == 2 || path == 3) && (transitionLinks.count || overlay.layer.mask || disc.window || glass.window || sg_coverHeld))
            HARNESS_FAIL(@"interrupted %lu: %lu links, mask %@, CD %@, glass %@, sleeve held %d",
                (unsigned long)path,(unsigned long)transitionLinks.count,overlay.layer.mask,disc.window,glass.window,sg_coverHeld);
        UIView *oldTab = self.transition->tabBarSnapshotView;
        CGRect realFrame = self.transition->tabBarView.frame;
        BOOL interrupted = path == 2 || path == 3;
        BOOL cancel = path == 1 || path == 2;
        self.context.reenterOnRelease = path == 1 || interrupted;
        NSUInteger created = [self observeLinksDuring:^{ [self.transition releaseCancelling:cancel]; }];
        if (interrupted) HARNESS_CHECK(created == 0 && !transitionLinks.count);
        if (self.context.reenterOnRelease) {
            HARNESS_CHECK(self.transition->tabBarSnapshotView != oldTab && self.transition->tabBarSnapshotView.hidden);
            HARNESS_CHECK(self.transition->tabBarView.alpha == 1 && CGRectEqualToRect(self.transition->tabBarView.frame,realFrame));
        }
        HarnessWhen(@"compact animator completes", ^BOOL { return self.context.completed; }, ^{
            HARNESS_CHECK(!activeMorphs.count);
            HARNESS_CHECK(!transitionLinks.count && !overlay.layer.mask && !sg_claims.count && !sg_coverHeld && !disc.window && !glass.window);
            HARNESS_CHECK(self.context.result == !cancel);
            HARNESS_CHECK(!self.cardShadow && !overlay.layer.filters.count);
            if (path < 4) [self legacyTerminal:path+1];
            else [self legacyDrag:NO];
        });
    });
}
- (void)legacyDrag:(BOOL)cancel {
    [self fixtureInteractive:YES opening:NO];
    [self drag:.5 velocity:1];
    HarnessWhen(@"inline close reaches halfway", ^BOOL {
        return fabs(self.face.layer.presentationLayer.bounds.size.height - 450) < .15;
    }, ^{
        HARNESS_CHECK(sg_coverHeld && self.transition->tabBarSnapshotView.hidden);
        if (cancel) [self release:YES then:^{ [self legacyStops]; }];
        else {
            [self drag:1 velocity:1];
            HarnessWhen(@"inline glass at landing", ^BOOL {
                return fabs(self.face.layer.presentationLayer.bounds.size.height - 56) < .15;
            }, ^{
                NSArray *layers = self.context.containerView.subviews;
                UIView *glass = nil;
                for (UIView *v in layers) if ([v conformsToProtocol:@protocol(SGAdaptiveGlass)]) glass = v;
                HARNESS_CHECK(inlineCard && glass.layer.presentationLayer.opacity == 1 &&
                    [layers indexOfObjectIdenticalTo:glass] < [layers indexOfObjectIdenticalTo:self.transition->npbSnapshotView]);
                [self release:NO then:^{ [self legacyDrag:YES]; }];
            });
        }
    });
}
- (void)legacyStops {
    inlineCard = NO;
    for (NSNumber *opening in @[@YES,@NO]) for (NSNumber *immediate in @[@YES,@NO]) {
        [self fixtureInteractive:opening.boolValue opening:opening.boolValue];
        UIViewPropertyAnimator *animator = self.transition->animator;
        if (!opening.boolValue) [animator pauseAnimation];
        animator.fractionComplete = .55;
        UIView *overlay = opening.boolValue ? self.context.to.view : self.context.from.view;
        UIView *snapshot = self.transition->npbSnapshotView;
        NSArray *order = self.context.containerView.subviews;
        NSUInteger index = [order indexOfObjectIdenticalTo:snapshot];
        HARNESS_CHECK(index != NSNotFound && index > 0);
        UIView *holder = order[index-1];
        HARNESS_CHECK([holder.subviews.firstObject conformsToProtocol:@protocol(SGAdaptiveGlass)]);
        NSUInteger overlayIndex = [order indexOfObjectIdenticalTo:overlay];
        HARNESS_CHECK(overlayIndex>0);
        if (opening.boolValue) HARNESS_CHECK(overlayIndex<index-1 && [order indexOfObjectIdenticalTo:self.transition->blockingContentView]<index-1);
        else HARNESS_CHECK(index < overlayIndex-1);
        UIView *sheet = order[overlayIndex-1];
        HARNESS_CHECK(sheet.clipsToBounds && !sheet.userInteractionEnabled && sheet.window==overlay.window);
        HARNESS_CHECK(overlay.layer.mask && sg_coverHeld && sg_claims.count);
        [animator stopAnimation:immediate.boolValue];
        HARNESS_CHECK(!activeMorphs.count);
        if (holder.window || overlay.layer.mask || sg_coverHeld || sg_claims.count || transitionLinks.count)
            HARNESS_FAIL(@"%@ stop %@: holder %@ mask %@ cover %d claims %lu links %lu",opening.boolValue ? @"open":@"close",
                immediate,holder.window,overlay.layer.mask,sg_coverHeld,(unsigned long)sg_claims.count,(unsigned long)transitionLinks.count);
        if (!immediate.boolValue) [animator finishAnimationAtPosition:UIViewAnimatingPositionCurrent];
    }
    imageTab = YES;
    sg_reduced = YES;
    for (NSNumber *immediate in @[@YES,@NO]) {
        [self fixtureInteractive:YES opening:YES];
        HARNESS_CHECK([self.transition->tabBarSnapshotView isKindOfClass:UIImageView.class] && self.transition->tabBarView.alpha<.1);
        [self.transition->animator stopAnimation:immediate.boolValue];
        HARNESS_CHECK(self.transition->tabBarView.alpha==1 && !transitionLinks.count);
        if (!immediate.boolValue) [self.transition->animator finishAnimationAtPosition:UIViewAnimatingPositionCurrent];
    }
    puts("[morph] PASS Legacy CD handoff, replacement, expanded glass ordering and animator stops");
    exit(0);
}
@end

static void runCompactChecks(UIWindow *window) {
    static CompactChecks *checks;
    checks = [CompactChecks new];
    checks.window = window;
    afterFrames(^{ [checks run]; });
}
#endif
