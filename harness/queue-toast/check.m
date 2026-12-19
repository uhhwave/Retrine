#import <UIKit/UIKit.h>
#import "../harness-wait.h"
#import "Core/SGPrefs.h"
#import "Shared/Player/QueueToast.h"

#define CHECK(condition) do { if (!(condition)) { fprintf(stderr, "Failed: %s\n", #condition); exit(1); } } while (0)

static NSDictionary *prefs;
NSInteger SGInt(NSString *key, NSInteger fallback) {
    return prefs[key] ? [prefs[key] integerValue] : fallback;
}
BOOL SGFlag(NSString *key, BOOL fallback) {
    return prefs[key] ? [prefs[key] boolValue] : fallback;
}

@interface ToastBundle : NSObject
@end
@implementation ToastBundle
+ (instancetype)mainBundle { return [self new]; }
+ (instancetype)bundleWithURL:(NSURL *)url { return [self new]; }
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)ext { return [NSURL fileURLWithPath:@"/"]; }
- (NSArray *)preferredLocalizations { return @[@"ko", @"es", @"it"]; }
@end

@interface ToastAsset : NSObject
@property NSData *data;
@end
@implementation ToastAsset
- (instancetype)initWithName:(NSString *)name bundle:(ToastBundle *)bundle {
    NSDictionary *assets = @{
        @"_i18n.KEYS": @[@"Queue:sAddToQueueConfirmationSnackbarTitle", @"Queue:sAddToQueueConfirmationSnackbarActionTitle",
                         @"Queue:sAddToQueueErrorSnackbarTitle", @"SPTSearch:sAddedToQueue", @"SPTSearch:sAddToQueueSnackbarActionTitle",
                         @"Queue:sSongAddedToUpNext", @"Queue:sAddToUpNextSnackbarActionTitle",
                         @"FreeTierPlaylistSwift:sPlaylistAddedToUpNextTitle", @"FreeTierPlaylistSwift:sPlaylistActionAddToUpNextSnackbarActionTitle",
                         @"CreativeWorkCommons_RetrievalRowImpl:sAddToQueueSuccessMessage", @"CreativeWorkCommons_RetrievalRowImpl:sAddToUpNextSnackbarActionTitle"],
        @"_i18n.INDEX": @{@"ko": @"ko", @"en": @"en", @"es": @"es", @"it": @"it"},
        @"_i18n.es": @[@"Se ha añadido a la cola", @"Abrir", @"Error", @"", @"", @"Añadida a la cola", @"Abrir"],
        @"_i18n.it": @[@"", @"", @"", @"", @"", @"Aggiunto alla coda", @"Apri", @"Aggiunta in coda", @"Apri", @"Aggiunto in coda", @"Apri"],
        @"_i18n.ko": @[@"재생목록에 추가됨", @"열기", @"오류", NSNull.null, NSNull.null],
        @"_i18n.en": @[@"Added to Queue", @"Open", @"Couldn't add to queue", @"Queued", @"Show"]
    };
    if ((self = [super init])) _data = [NSJSONSerialization dataWithJSONObject:assets[name] options:0 error:nil];
    return self;
}
@end

@interface TestSwipe : UISwipeGestureRecognizer
@property (weak) id receiver;
@property SEL action;
@end
@implementation TestSwipe
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if ((self = [super initWithTarget:target action:action])) {
        _receiver = target;
        _action = action;
    }
    return self;
}
- (void)fire {
    IMP imp = [_receiver methodForSelector:_action];
    ((void (*)(id, SEL, id))imp)(_receiver, _action, self);
}
@end

@interface SPTSnackbarSimpleTextContentViewModel : NSObject
@property NSString *text;
@property NSInteger status;
@property (copy) void (^presentationEndedBlock)(NSInteger);
@end
@implementation SPTSnackbarSimpleTextContentViewModel
@end
@interface SPTSnackbarTextButtonContentViewModel : SPTSnackbarSimpleTextContentViewModel
@property NSString *buttonTitle;
@end
@implementation SPTSnackbarTextButtonContentViewModel
@end

@interface SPTSnackbarView : UIView
@property UIView *containerView;
@property UIButton *open;
@end
@implementation SPTSnackbarView
@end

@interface SPTSnackbarViewPresenter : NSObject
@property SPTSnackbarView *currentPresentedSnackbar;
@end
@implementation SPTSnackbarViewPresenter
- (BOOL)animationView:(UIView *)view shouldHandleTouchAtPoint:(CGPoint)point {
    return CGRectContainsPoint(_currentPresentedSnackbar.bounds, [view convertPoint:point toView:_currentPresentedSnackbar]);
}
@end

@interface SPTSnackbarAnimationView : UIView
@property SPTSnackbarViewPresenter *delegate;
@end
@implementation SPTSnackbarAnimationView
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return [_delegate animationView:self shouldHandleTouchAtPoint:point];
}
@end

@interface SPTSnackbarInternalPresenterImplementation : NSObject
@property id currentViewModel;
@property UIView *view;
@property NSTimer *presentationTimer;
@property NSTimeInterval delay;
@end
@implementation SPTSnackbarInternalPresenterImplementation
- (void)queueSnackbarForViewModel:(id)model withMetadata:(id)metadata messageType:(NSInteger)type {
    CHECK(!_currentViewModel);
    _currentViewModel = model;
    _view = [self snackbarViewWithViewModel:model];
    _delay = [self timeIntervalForType:1];
    _presentationTimer = [NSTimer timerWithTimeInterval:_delay repeats:NO block:^(NSTimer *timer) {}];
}
- (UIView *)snackbarViewWithViewModel:(id)model {
    SPTSnackbarView *view = [[SPTSnackbarView alloc] initWithFrame:CGRectMake(0, 0, 360, 48)];
    view.contentScaleFactor = 2;
    view.containerView = [[UIView alloc] initWithFrame:view.bounds];
    view.open = [[UIButton alloc] initWithFrame:CGRectMake(288, 8, 60, 32)];
    [view.containerView addSubview:view.open];
    [view addSubview:view.containerView];
    return view;
}
- (NSTimeInterval)timeIntervalForType:(NSUInteger)type { return 5; }
- (void)handleSwipe:(UISwipeGestureRecognizer *)gesture {
    CHECK(gesture.view == _view);
    [_presentationTimer invalidate];
    _currentViewModel = nil;
    _view = nil;
}
@end

#define NSBundle ToastBundle
#define NSDataAsset ToastAsset
#define UISwipeGestureRecognizer TestSwipe
#import "QueueToast.gen.m"

static SPTSnackbarTextButtonContentViewModel *message(NSString *text, NSString *button) {
    SPTSnackbarTextButtonContentViewModel *model = [SPTSnackbarTextButtonContentViewModel new];
    model.text = text;
    model.buttonTitle = button;
    return model;
}

static void checkCompact(UIView *root, BOOL modal, dispatch_block_t next) {
    prefs = @{SGKeyQueueToastStyle: @1, SGKeyQueueToastSwipe: @YES};
    SPTSnackbarInternalPresenterImplementation *presenter = [SPTSnackbarInternalPresenterImplementation new];
    [presenter queueSnackbarForViewModel:message(@"Added to Queue", @"Open") withMetadata:nil messageType:1];
    SPTSnackbarViewPresenter *host = [SPTSnackbarViewPresenter new];
    SPTSnackbarView *toast = (SPTSnackbarView *)presenter.view;
    host.currentPresentedSnackbar = toast;
    UIView *parent = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    [root addSubview:parent];
    UIControl *track = [[UIControl alloc] initWithFrame:CGRectMake(0, 630, 390, 70)];
    UIButton *more = [[UIButton alloc] initWithFrame:CGRectMake(344, 13, 44, 44)];
    [track addSubview:more];
    [parent addSubview:track];
    SPTSnackbarAnimationView *overlay = [[SPTSnackbarAnimationView alloc] initWithFrame:CGRectMake(4, 600, 382, 120)];
    overlay.delegate = host;
    overlay.userInteractionEnabled = modal;
    [parent addSubview:overlay];
    UIView *owner = modal ? overlay : parent;
    toast.frame = [parent convertRect:CGRectMake(8, 641, 374, 48) toView:owner];
    [owner addSubview:toast];
    UIView *card = toast.containerView;
    card.bounds = modal ? CGRectMake(0, 0, 240, 48) : toast.bounds;
    card.center = CGPointMake(187, 24);
    toast.open.frame = CGRectMake(card.bounds.size.width - 72, 8, 60, 32);
    CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    scale.fromValue = @0.8;
    scale.toValue = @1;
    scale.fillMode = kCAFillModeForwards;
    scale.removedOnCompletion = NO;
    scale.duration = 0.2;
    scale.beginTime = [toast.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    [toast.layer addAnimation:scale forKey:@"ScaleAnimation"];
    [CATransaction flush];
    HarnessWhen(@"persistent scale animation settled", ^BOOL{
        return card.layer.presentationLayer && [toast.layer convertTime:CACurrentMediaTime() fromLayer:nil] >= scale.beginTime + scale.duration;
    }, ^{
        CHECK([toast.layer animationForKey:@"ScaleAnimation"]);
        CALayer *rendered = card.layer.presentationLayer;
        CGRect footprint = [rendered convertRect:rendered.bounds toLayer:parent.layer.presentationLayer];
        CGFloat displayScale = parent.traitCollection.displayScale;
        CGRect pixels = CGRectMake(round(CGRectGetMinX(footprint) * displayScale), round(CGRectGetMinY(footprint) * displayScale),
                                   round(footprint.size.width * displayScale), round(footprint.size.height * displayScale));
        CHECK(CGRectEqualToRect(pixels, modal ? CGRectMake(190, 1290, 400, 80) : CGRectMake(78, 1290, 623, 80)));
        CGPoint edge = CGPointMake(CGRectGetMinX(footprint) + 1, 665);
        CHECK([parent hitTest:edge withEvent:nil] == card);
        CHECK([parent hitTest:CGPointMake(CGRectGetMaxX(footprint) - 1, 665) withEvent:nil] == card);
        CHECK([parent hitTest:CGPointMake(195, 646) withEvent:nil] == card);
        CHECK([parent hitTest:CGPointMake(195, 684) withEvent:nil] == card);
        CHECK([parent hitTest:CGPointMake(365, 665) withEvent:nil] == more);
        CHECK([parent hitTest:CGPointMake(20, 653) withEvent:nil] == track);
        CHECK([parent hitTest:CGPointMake(195, 643) withEvent:nil] == track);
        CHECK([parent hitTest:CGPointMake(195, 687) withEvent:nil] == track);
        CALayer *button = toast.open.layer.presentationLayer;
        CGRect open = [button convertRect:button.bounds toLayer:parent.layer.presentationLayer];
        CHECK([parent hitTest:CGPointMake(CGRectGetMaxX(open) - 1, 665) withEvent:nil] == toast.open);
        TestSwipe *swipe = (TestSwipe *)toast.gestureRecognizers.firstObject;
        CHECK([[parent hitTest:edge withEvent:nil] isDescendantOfView:swipe.view]);
        [swipe fire];
        CHECK(!presenter.currentViewModel);
        [parent removeFromSuperview];
        next();
    });
}

static void checkQueue(UIView *parent) {
    @autoreleasepool {
        SPTSnackbarInternalPresenterImplementation *presenter = [SPTSnackbarInternalPresenterImplementation new];
        SPTSnackbarTextButtonContentViewModel *queue = message(@"재생목록에 추가됨", @"열기");
        prefs = @{SGKeyStock: @YES};
        [presenter queueSnackbarForViewModel:queue withMetadata:nil messageType:1];
        CHECK(presenter.delay == 5 && !presenter.view.gestureRecognizers.count);
        CHECK(CGAffineTransformIsIdentity([(SPTSnackbarView *)presenter.view containerView].transform));
        CHECK([presenter.view pointInside:CGPointMake(1, 1) withEvent:nil]);

        prefs = @{SGKeyQueueToastStyle: @2};
        __block NSInteger result = -1;
        SPTSnackbarSimpleTextContentViewModel *silent = [SPTSnackbarSimpleTextContentViewModel new];
        silent.text = @"Added to Queue";
        silent.presentationEndedBlock = ^(NSInteger status) { result = status; };
        [presenter queueSnackbarForViewModel:silent withMetadata:nil messageType:1];
        CHECK(result == 0 && presenter.currentViewModel == queue && presenter.presentationTimer.valid);
        presenter = [SPTSnackbarInternalPresenterImplementation new];
        [presenter queueSnackbarForViewModel:queue withMetadata:nil messageType:1];
        CHECK(!presenter.currentViewModel && !presenter.view);
        for (id localized in @[message(@"Añadida a la cola", @"Abrir"), message(@"Aggiunta in coda", @"Apri"),
                               message(@"Aggiunto in coda", @"Apri")]) {
            [presenter queueSnackbarForViewModel:localized withMetadata:nil messageType:1];
            CHECK(!presenter.currentViewModel);
        }

        prefs = @{SGKeyQueueToastStyle: @1, SGKeyQueueToastSeconds: @1, SGKeyQueueToastSwipe: @YES};
        [presenter queueSnackbarForViewModel:queue withMetadata:nil messageType:1];
        NSTimer *timer = presenter.presentationTimer;
        CHECK(presenter.delay == 1);
        TestSwipe *swipe = (TestSwipe *)presenter.view.gestureRecognizers.firstObject;
        CHECK(swipe.direction == UISwipeGestureRecognizerDirectionDown);
        [swipe fire];
        CHECK(!timer.valid && !presenter.currentViewModel);
        [presenter queueSnackbarForViewModel:message(@"Queued", @"Show") withMetadata:nil messageType:1];
        CHECK(presenter.presentationTimer.valid && presenter.delay == 1);

        for (id other in @[message(@"Couldn't add to queue", @"Open"), message(@"Offline", @"Open"),
                           message(@"Log in", @"Open"), message(@"Added to Queue", @"Undo"),
                           message(@"Añadida a la cola", @"Undo"), message(@"Error", @"Abrir")]) {
            for (NSNumber *style in @[@1, @2]) {
                prefs = @{SGKeyQueueToastStyle: style, SGKeyQueueToastSeconds: @2, SGKeyQueueToastSwipe: @YES};
                presenter = [SPTSnackbarInternalPresenterImplementation new];
                [presenter queueSnackbarForViewModel:other withMetadata:nil messageType:1];
                CHECK(presenter.currentViewModel == other && presenter.delay == 5);
                CHECK(CGAffineTransformIsIdentity([(SPTSnackbarView *)presenter.view containerView].transform) && !presenter.view.gestureRecognizers.count);
                CHECK([presenter.view pointInside:CGPointMake(1, 1) withEvent:nil]);
            }
        }
        checkCompact(parent, NO, ^{
            checkCompact(parent, YES, ^{
                puts("Queue toast: direct and modal routes, pass-through on all sides, Open, swipe, persistent scale, duration and isolation passed");
                exit(0);
            });
        });
    }
}

@interface QueueToastScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation QueueToastScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.traitOverrides.displayScale = 2;
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    dispatch_async(dispatch_get_main_queue(), ^{ checkQueue(self.window.rootViewController.view); });
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
