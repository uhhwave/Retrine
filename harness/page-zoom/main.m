#import <UIKit/UIKit.h>
#import "../reduce-motion-fixture.h"
#import <objc/runtime.h>
#import "Redesigned/Navigation/PageZoom.h"
#import "Redesigned/Home/Home.h"
#import "../harness-fail.h"

BOOL SGRedesignedUI(void) { return YES; }
static char largeCoverKey;
UIImageView *SGRHomeLargeCardCover(UIView *card) {
    return objc_getAssociatedObject(card, &largeCoverKey);
}
BOOL SGFlag(NSString *key, BOOL fallback) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return value ? [value boolValue] : fallback;
}
void SGRequireClasses(NSArray *names) {
    for (NSString *name in names) HARNESS_CHECK(NSClassFromString(name));
}

@interface EdgeGesture : UIScreenEdgePanGestureRecognizer
@property (nonatomic) UIGestureRecognizerState reportedState;
@end
@implementation EdgeGesture
- (UIGestureRecognizerState)state { return self.reportedState; }
@end

@interface BarRoot : UIViewController
@property (nonatomic) BOOL hiddenBar, synchronous;
@end
@implementation BarRoot
- (NSInteger)preferredNavigationBarState { return self.hiddenBar ? 2 : 0; }
@end

@interface SPNavigationController : UINavigationController <UINavigationControllerDelegate>
@property (nonatomic, strong) EdgeGesture *testEdge;
@end
@implementation SPNavigationController
- (UIGestureRecognizer *)interactivePopGestureRecognizer { return self.testEdge ?: [super interactivePopGestureRecognizer]; }
- (NSInteger)pageProbe { return 73; }
- (void)navigationController:(UINavigationController *)nav willShowViewController:(UIViewController *)page animated:(BOOL)animated {
    if (![page isKindOfClass:BarRoot.class] || !animated) return;
    BarRoot *root = (id)page;
    if (root.synchronous && root.hiddenBar) [nav setNavigationBarHidden:YES animated:YES];
    [nav.transitionCoordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (context.isCancelled) [nav setNavigationBarHidden:NO animated:NO];
    }];
}
- (id<UIViewControllerAnimatedTransitioning>)navigationController:(UINavigationController *)nav
        animationControllerForOperation:(UINavigationControllerOperation)operation
        fromViewController:(UIViewController *)from toViewController:(UIViewController *)to { return nil; }
@end

@interface TransientDelegate : NSObject <UINavigationControllerDelegate>
@property (nonatomic, weak) id<UINavigationControllerDelegate> original;
@end
@implementation TransientDelegate
- (BOOL)respondsToSelector:(SEL)selector {
    return [super respondsToSelector:selector] || [self.original respondsToSelector:selector];
}
- (id)forwardingTargetForSelector:(SEL)selector { return self.original; }
- (id<UIViewControllerInteractiveTransitioning>)navigationController:(UINavigationController *)nav
        interactionControllerForAnimationController:(id<UIViewControllerAnimatedTransitioning>)animator {
    return nil;
}
- (void)navigationController:(UINavigationController *)nav didShowViewController:(UIViewController *)page animated:(BOOL)animated {
    nav.delegate = self.original;
}
@end

@interface LayoutOnlyView : UIView
@property (nonatomic) BOOL fadedOut;
@property (nonatomic) BOOL sgr_readyForPageZoom;
@property (nonatomic, strong) UIView *veil;
@end
@implementation LayoutOnlyView
- (void)sgr_revealImmediately {
    if (self.veil) HARNESS_CHECK(CGRectEqualToRect(self.superview.frame, [self.veil convertRect:self.veil.bounds toView:self.superview.superview]));
    [self.veil removeFromSuperview];
}
+ (Class)layerClass { return CATransformLayer.class; }
- (void)setAlpha:(CGFloat)alpha {
    [super setAlpha:alpha];
    if (alpha == 0) self.fadedOut = YES;
}
@end

@interface ContentList : UICollectionView <UICollectionViewDataSource>
@end
@implementation ContentList
- (instancetype)init {
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.itemSize = CGSizeMake(100, 50);
    self = [super initWithFrame:CGRectMake(0, 0, 300, 500) collectionViewLayout:layout];
    if (self) {
        self.dataSource = self;
        [self registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"row"];
    }
    return self;
}
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return 1; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    return [view dequeueReusableCellWithReuseIdentifier:@"row" forIndexPath:path];
}
@end

@interface AlbumPage : UIViewController
@property (nonatomic, copy) void (^appeared)(void);
@end
@implementation AlbumPage
- (NSURL *)URI { return [NSURL URLWithString:@"spotify:album:example"]; }
- (NSURL *)spt_pageURI { return nil; }
- (void)loadView {
    self.view = [LayoutOnlyView new];
    UIView *content = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 500)];
    content.backgroundColor = UIColor.blueColor;
    [self.view addSubview:content];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.appeared) self.appeared();
}
@end

@interface PopContext : NSObject <UIViewControllerContextTransitioning>
@property (nonatomic, strong) UIView *containerView;
@property (nonatomic, strong) UIViewController *from;
@property (nonatomic, strong) UIViewController *to;
@property (nonatomic) BOOL cancelled;
@property (nonatomic, copy) void (^completed)(void);
@end
@implementation PopContext
- (BOOL)isAnimated { return YES; }
- (BOOL)isInteractive { return NO; }
- (BOOL)transitionWasCancelled { return self.cancelled; }
- (UIModalPresentationStyle)presentationStyle { return UIModalPresentationNone; }
- (CGAffineTransform)targetTransform { return CGAffineTransformIdentity; }
- (UIViewController *)viewControllerForKey:(UITransitionContextViewControllerKey)key {
    return [key isEqualToString:UITransitionContextFromViewControllerKey] ? self.from : self.to;
}
- (UIView *)viewForKey:(UITransitionContextViewKey)key {
    return [key isEqualToString:UITransitionContextFromViewKey] ? self.from.view : self.to.view;
}
- (CGRect)initialFrameForViewController:(UIViewController *)vc { return self.containerView.bounds; }
- (CGRect)finalFrameForViewController:(UIViewController *)vc { return self.containerView.bounds; }
- (void)updateInteractiveTransition:(CGFloat)percentComplete {}
- (void)finishInteractiveTransition {}
- (void)cancelInteractiveTransition {}
- (void)pauseInteractiveTransition {}
- (void)completeTransition:(BOOL)complete {
    HARNESS_CHECK(complete == !self.cancelled);
    HARNESS_CHECK(self.from.view.superview == self.containerView);
    self.completed();
}
@end

@interface SourcePage : UIViewController
@property (nonatomic, strong) AlbumPage *destination;
@property (nonatomic, strong) UICollectionViewCell *cell;
@property (nonatomic, strong) UIImageView *artwork;
@property (nonatomic, strong) UINavigationController *testedNavigation;
@property (nonatomic, strong) UIView *testContainer;
@property (nonatomic) BOOL started;
@end
@implementation SourcePage
- (void)checkTopPicks:(UIButton *)button {
    UINavigationController *nav = self.testedNavigation;
    AlbumPage *page = [AlbumPage new];
    BOOL (^prepared)(void) = ^BOOL{
        SGRPageZoomPrepare(nav, page, YES);
        return [nav.delegate navigationController:nav animationControllerForOperation:UINavigationControllerOperationPush
            fromViewController:self toViewController:page] != nil;
    };
    UIView *native = self.artwork.superview;
    UIImageView *cover = [[UIImageView alloc] initWithImage:self.artwork.image];
    cover.frame = CGRectMake(15, 10, 60, 60);
    [button addSubview:cover];
    objc_setAssociatedObject(button, &largeCoverKey, cover, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRPageZoomCapture(button);
    native.alpha = 0;
    HARNESS_CHECK(prepared());
    SGRPageZoomCapture(button);
    cover.alpha = 0;
    HARNESS_CHECK(!prepared());
    SGRPageZoomCapture(button);
    cover.alpha = native.alpha = 1;
    HARNESS_CHECK(!prepared());
    cover.hidden = YES;
    SGRPageZoomCapture(button);
    HARNESS_CHECK(prepared());
    button.hidden = YES;
    SGRPageZoomCapture(button);
    button.hidden = NO;
    HARNESS_CHECK(!prepared());
    objc_setAssociatedObject(button, &largeCoverKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [cover removeFromSuperview];
}
- (void)checkTransientDelegate:(UIButton *)button {
    UINavigationController *nav = self.testedNavigation;
    AlbumPage *page = [AlbumPage new];
    __weak id proxy;
    __weak TransientDelegate *released;
    SEL interaction = @selector(navigationController:interactionControllerForAnimationController:);
    @autoreleasepool {
        SGRPageZoomCapture(button);
        SGRPageZoomPrepare(nav, page, YES);
        proxy = nav.delegate;
        HARNESS_CHECK([nav.delegate navigationController:nav animationControllerForOperation:UINavigationControllerOperationPush
            fromViewController:self toViewController:page]);
    }
    @autoreleasepool {
        TransientDelegate *temporary = [TransientDelegate new];
        released = temporary;
        temporary.original = nav.delegate;
        nav.delegate = temporary;
        HARNESS_CHECK(nav.delegate == temporary);
        HARNESS_CHECK([nav.delegate respondsToSelector:@selector(pageProbe)]);
        HARNESS_CHECK([(id)nav.delegate pageProbe] == 73);
        HARNESS_CHECK([nav.delegate respondsToSelector:interaction]);
        SGRPageZoomCapture(button);
        SGRPageZoomPrepare(nav, page, YES);
        HARNESS_CHECK(nav.delegate == temporary);
        HARNESS_CHECK([nav.delegate navigationController:nav animationControllerForOperation:UINavigationControllerOperationPush
            fromViewController:self toViewController:page] == nil);
        [nav.delegate navigationController:nav didShowViewController:page animated:YES];
    }
    HARNESS_CHECK(!released);
    HARNESS_CHECK(proxy && nav.delegate == proxy);
    HARNESS_CHECK(![nav.delegate respondsToSelector:interaction]);
    HARNESS_CHECK([(id)nav.delegate pageProbe] == 73);
    HARNESS_CHECK([nav.delegate navigationController:nav animationControllerForOperation:UINavigationControllerOperationPop
        fromViewController:page toViewController:self] == nil);
}
- (void)open:(id)sender {
    [self.navigationController pushViewController:self.destination animated:YES];
}
- (void)checkPush:(NSUInteger)stage {
    NSLog(@"[harness] page zoom push %lu", (unsigned long)stage);
    if (stage == 3) { [self checkPop:0]; return; }
    for (UIView *view in self.destination.view.subviews.copy) [view removeFromSuperview];
    UIButton *action = [UIButton buttonWithType:UIButtonTypeSystem];
    action.frame = CGRectMake(0, 0, 44, 44);
    [action setTitle:@"More" forState:UIControlStateNormal];
    self.destination.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:action];
    [self.testedNavigation.view layoutIfNeeded];
    [self.testedNavigation.navigationBar layoutIfNeeded];
    UIView *chrome = action;
    while (chrome && ![NSStringFromClass(chrome.class) isEqualToString:@"_UINavigationBarPlatterView"]) chrome = chrome.superview;
    HARNESS_CHECK(chrome);
    chrome.alpha = 0.75;
    BOOL chromeHidden = chrome.hidden;
    UIView *sourceChrome = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 20, 20)];
    sourceChrome.alpha = 0.5;
    [self.view addSubview:sourceChrome];
    PopContext *context = [PopContext new];
    context.cancelled = stage == 2;
    context.containerView = self.testContainer;
    context.from = self;
    context.to = self.destination;
    LayoutOnlyView *page = (id)context.to.view;
    page.sgr_readyForPageZoom = NO;
    context.from.view.frame = context.containerView.bounds;
    [context.containerView addSubview:context.from.view];
    CFTimeInterval start = CACurrentMediaTime();
    context.completed = ^{
        HARNESS_CHECK(CGRectEqualToRect(self.view.frame, self.testContainer.bounds));
        HARNESS_CHECK(self.destination.view.alpha == 1);
        HARNESS_CHECK(!page.veil.superview);
        HARNESS_CHECK(self.destination.view.superview == (stage == 2 ? nil : self.testContainer));
        HARNESS_CHECK(chrome.alpha == 0.75 && chrome.hidden == chromeHidden);
        HARNESS_CHECK(sourceChrome.alpha == 0.5);
        [sourceChrome removeFromSuperview];
        if (stage == 1) HARNESS_CHECK(CACurrentMediaTime() - start >= 0.6);
        dispatch_async(dispatch_get_main_queue(), ^{ [self checkPush:stage + 1]; });
    };
    id<UIViewControllerAnimatedTransitioning> animator = [self.testedNavigation.delegate
        navigationController:self.testedNavigation animationControllerForOperation:UINavigationControllerOperationPush
        fromViewController:self toViewController:self.destination];
    [animator animateTransition:context];
    CADisplayLink *readiness = [(NSObject *)animator valueForKey:@"readinessLink"];
    HARNESS_CHECK(readiness && readiness.preferredFramesPerSecond == 0);
    HARNESS_CHECK(CAFrameRateRangeIsEqualToRange(readiness.preferredFrameRateRange, CAFrameRateRangeDefault));
    HARNESS_CHECK(chrome.alpha == 0 && chrome.hidden == chromeHidden);
    HARNESS_CHECK(sourceChrome.alpha == 0.5);
    HARNESS_CHECK(self.destination.view.alpha == 1);
    UIView *carrier = self.destination.view.superview;
    CGRect tapped = [self.artwork convertRect:self.artwork.bounds toView:self.testContainer];
    HARNESS_CHECK(CGRectEqualToRect(carrier.frame, tapped) && carrier.clipsToBounds);
    page.veil = [[UIView alloc] initWithFrame:carrier.bounds];
    [page addSubview:page.veil];
    UIImageView *cover = nil;
    for (UIView *view in carrier.subviews) {
        if ([view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image == self.artwork.image) cover = (id)view;
    }
    HARNESS_CHECK(cover && cover.alpha == 1 && cover.contentMode == UIViewContentModeScaleAspectFill);
    HARNESS_CHECK(CGRectEqualToRect(cover.frame, carrier.bounds));
    ContentList *list = [ContentList new];
    [self.destination.view addSubview:list];
    [list layoutIfNeeded];
    HARNESS_CHECK(list.visibleCells.count == 1);
    ((LayoutOnlyView *)context.to.view).sgr_readyForPageZoom = stage != 1;
}
- (void)checkPop:(NSUInteger)stage {
    NSLog(@"[harness] page zoom pop %lu", (unsigned long)stage);
    if (stage == 5) {
        fprintf(stderr, "PASS page zoom on: uncapped readiness, destination chrome reveal/restoration/cancel, artwork push, content/cap reveal, interactive fallback, delegate forwarding, rounded cover pop, page restoration/cancel, removal and reuse\n");
        fflush(stderr);
        exit(0);
    }
    BOOL landscape = stage == 1 || stage == 2;
    BOOL cancelled = stage == 2;
    if (stage == 2) {
        self.artwork.superview.frame = CGRectMake(0, 0, 100, 80);
        self.artwork.frame = self.artwork.superview.bounds;
    }
    if (stage == 3) [self.cell removeFromSuperview];
    if (stage == 4) {
        [self.view addSubview:self.cell];
        [self.cell prepareForReuse];
    }
    PopContext *context = [PopContext new];
    context.containerView = self.testContainer;
    context.from = self.destination;
    context.to = self;
    context.cancelled = cancelled;
    LayoutOnlyView *page = (id)self.destination.view;
    page.fadedOut = NO;
    CGRect pageFrame = landscape ? CGRectMake(0, 10, 1024, 768) : CGRectInset(context.containerView.bounds, 0, 10);
    CGFloat pageAlpha = landscape ? 1 : 0.75;
    UIViewAutoresizing mask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    page.frame = pageFrame;
    page.autoresizingMask = mask;
    page.alpha = pageAlpha;
    UIView *backdrop = [[UIView alloc] initWithFrame:page.bounds];
    backdrop.backgroundColor = UIColor.blueColor;
    [page insertSubview:backdrop atIndex:0];
    [context.containerView addSubview:page];
    context.completed = ^{
        [backdrop removeFromSuperview];
        if (stage < 2) HARNESS_CHECK(page.fadedOut);
        HARNESS_CHECK(CGAffineTransformIsIdentity(page.transform));
        HARNESS_CHECK(CGRectEqualToRect(page.frame, pageFrame));
        HARNESS_CHECK(page.alpha == pageAlpha && page.autoresizingMask == mask);
        HARNESS_CHECK(self.view.superview == (cancelled ? nil : self.testContainer));
        HARNESS_CHECK(self.testContainer.subviews.count == (cancelled ? 1 : 2));
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(page.alpha == pageAlpha);
            [self checkPop:stage + 1];
        });
    };
    id<UIViewControllerAnimatedTransitioning> animator = [self.testedNavigation.delegate
        navigationController:self.testedNavigation animationControllerForOperation:UINavigationControllerOperationPop
        fromViewController:self.destination toViewController:self];
    HARNESS_CHECK(animator);
    [animator animateTransition:context];
    // Inspect the rendered page's animated carrier, not a copied geometry calculation.
    UIView *carrier = self.destination.view.superview;
    if (stage < 3) {
        HARNESS_CHECK(CGRectEqualToRect(carrier.frame, CGRectMake(20, 150, 100, stage == 2 ? 80 : 100)));
        HARNESS_CHECK(carrier.alpha == 1);
        HARNESS_CHECK(CGAffineTransformIsIdentity(carrier.transform));
        HARNESS_CHECK(carrier.clipsToBounds && carrier.layer.cornerRadius == 12);
        HARNESS_CHECK(CGSizeEqualToSize(page.bounds.size, pageFrame.size));
        HARNESS_CHECK(page.transform.a == page.transform.d);
        HARNESS_CHECK(CGRectContainsRect([backdrop convertRect:backdrop.bounds toView:carrier], carrier.bounds));
        UIImageView *cover = (id)carrier.subviews.lastObject;
        HARNESS_CHECK([cover isKindOfClass:UIImageView.class] && cover.image == self.artwork.image);
        HARNESS_CHECK(CGRectEqualToRect(cover.frame, carrier.bounds));
        HARNESS_CHECK(cover.contentMode == UIViewContentModeScaleAspectFill && cover.clipsToBounds);
        HARNESS_CHECK(page.alpha == pageAlpha && cover.alpha == 1);
        CAAnimation *fade = [cover.layer animationForKey:@"opacity"];
        HARNESS_CHECK(fade.duration > 0 && fade.duration <= 0.12 && fade.duration < [animator transitionDuration:context]);
    } else {
        HARNESS_CHECK(CGRectEqualToRect(carrier.frame, pageFrame));
        HARNESS_CHECK(carrier.alpha == 0);
    }
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.started) return;
    NSLog(@"[harness] page zoom source appeared");
    self.started = YES;
    self.testedNavigation = self.navigationController;
    self.testedNavigation.delegate = (id)self.testedNavigation;
    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(20, 150, 100, 100)];
    self.cell = cell;
    [self.view addSubview:cell];
    UIButton *button = [[UIButton alloc] initWithFrame:cell.bounds];
    [cell.contentView addSubview:button];
    UIView *holder = [[UIView alloc] initWithFrame:button.bounds];
    holder.accessibilityIdentifier = @"Encore.ImageView";
    holder.layer.cornerRadius = 12;
    holder.clipsToBounds = YES;
    [button addSubview:holder];
    UIImageView *artwork = [[UIImageView alloc] initWithFrame:holder.bounds];
    self.artwork = artwork;
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 1;
    artwork.image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(400, 400) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.redColor setFill];
        UIRectFill(CGRectMake(0, 0, 400, 400));
    }];
    [holder addSubview:artwork];
    [button addTarget:self action:@selector(open:) forControlEvents:UIControlEventTouchUpInside];
    self.destination = [AlbumPage new];
    BOOL enabled = SGFlag(SGRKeyPageZoom, NO);
    UIViewControllerTransition *existing = [UIViewControllerTransition crossDissolveTransition];
    if (!enabled) self.destination.preferredTransition = existing;
    __weak SourcePage *weakSelf = self;
    self.destination.appeared = ^{
        SourcePage *source = weakSelf;
        if (!enabled) {
            HARNESS_CHECK(source.destination.preferredTransition == existing);
            HARNESS_CHECK(source.testedNavigation.delegate == (id)source.testedNavigation);
            fprintf(stderr, "PASS page zoom off: existing transition and delegate untouched\n");
            fflush(stderr);
            exit(0);
        }
        id delegate = source.testedNavigation.delegate;
        HARNESS_CHECK([delegate pageProbe] == 73);
        SPNavigationController *nav = (id)source.testedNavigation;
        nav.testEdge = [EdgeGesture new];
        nav.testEdge.reportedState = UIGestureRecognizerStateBegan;
        HARNESS_CHECK([delegate navigationController:nav
            animationControllerForOperation:UINavigationControllerOperationPop
            fromViewController:source.destination toViewController:source] == nil);
        nav.testEdge = nil;
        HARNESS_CHECK([delegate navigationController:source.testedNavigation
            animationControllerForOperation:UINavigationControllerOperationPush
            fromViewController:source.destination toViewController:[UIViewController new]] == nil);
        SPNavigationController *replacement = [SPNavigationController new];
        source.testedNavigation.delegate = replacement;
        HARNESS_CHECK(source.testedNavigation.delegate == replacement);
        HARNESS_CHECK([(id)source.testedNavigation.delegate pageProbe] == 73);
        source.testedNavigation.delegate = delegate;
        source.testContainer = [[UIView alloc] initWithFrame:source.destination.view.window.bounds];
        [source.destination.view.window addSubview:source.testContainer];
        [source checkPush:0];
    };
    if (enabled) {
        [self checkTransientDelegate:button];
        [self checkTopPicks:button];
    }
    // Real UIControl activation also covers the path used without a finger by accessibility.
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(self.navigationController.topViewController == self.destination);
}
@end

#import "bar-pop.h"

@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl23FTPSearchViewController : UIViewController
@end
@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl23FTPSearchViewController
@end

static void checkPlaylistSearchTransition(void) {
    UIViewController *playlist = [UIViewController new];
    SPNavigationController *nav = [[SPNavigationController alloc] initWithRootViewController:playlist];
    CALayer *layer = nav.view.layer;
    UIViewController *search = [_TtC35ListUXPlatform_FreeTierPlaylistImpl23FTPSearchViewController new];
    CATransition *fade = [CATransition animation];
    fade.type = kCATransitionFade;
    fade.duration = 0.3;
    [layer addAnimation:fade forKey:nil];
    HARNESS_CHECK([layer animationForKey:kCATransition]);
    [nav pushViewController:search animated:NO];
    HARNESS_CHECK(nav.topViewController == search && ![layer animationForKey:kCATransition]);
    [layer addAnimation:fade forKey:nil];
    HARNESS_CHECK([layer animationForKey:kCATransition]);
    HARNESS_CHECK([nav popViewControllerAnimated:NO] == search);
    HARNESS_CHECK(nav.topViewController == playlist && ![layer animationForKey:kCATransition]);

    [layer addAnimation:fade forKey:nil];
    [nav pushViewController:[UIViewController new] animated:NO];
    HARNESS_CHECK([layer animationForKey:kCATransition]);
    [nav popViewControllerAnimated:NO];
    HARNESS_CHECK([layer animationForKey:kCATransition]);

    CATransition *slide = [CATransition animation];
    slide.type = kCATransitionPush;
    [layer addAnimation:slide forKey:nil];
    [nav pushViewController:search animated:NO];
    HARNESS_CHECK([layer animationForKey:kCATransition]);
    [nav popViewControllerAnimated:NO];
    HARNESS_CHECK([layer animationForKey:kCATransition]);
}

@interface App : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation App
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    harnessMotion = allowMotion;
    NSLog(@"[harness] page zoom launched");
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.traitOverrides.displayScale = 3;
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"checkBar"]) {
        checkPlaylistSearchTransition();
        self.window.rootViewController = [[BarPop alloc] initWithRootViewController:[BarRoot new]];
        return YES;
    }
    self.window.rootViewController = [[SPNavigationController alloc] initWithRootViewController:[SourcePage new]];
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(App.class)); }
}
