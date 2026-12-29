// The double tap and the hold on the tabs and the now playing bar: the recognizers, what an action does, and the now
// playing bar's own hookup, the same under both looks. The tabs' are each look's (Native/Navbar/TabBarHooks.x,
// Redesigned/Navbar/TabBar.x).
//
// The now playing bar answers a tap and a hold of its own, both on its controller: -didPerformTap opens the player and
// -didPerformLongPress: drags the bar to another size (9.2.6, 9.2.10). The tap is held back there while it
// may be the first of two, and Spotify's hold waits for ours to fail, so ours wins while it is set.
#import "Core/SGCore.h"
#import "TapActions.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Keyboard/Keyboard.h"
#import "Shared/Navigation/Links.h"
#import "Shared/MusicRecognition/MusicRecognition.h"
#import "Shared/Navigation/TabItems.h"

static void (^sg_openLyrics)(void);

void SGTapSetLyricsOpener(void (^open)(void)) {
    sg_openLyrics = [open copy];
}

#pragma mark - what an action does

static NSString *kindLabel(SGTapKind kind) {
    switch (kind) {
        case SGTapDouble: return @"double tap";
        case SGTapHold: return @"hold";
        case SGTapSwipeUp: return @"swipe up";
        case SGTapSwipeSide: return @"swipe sideways";
    }
    return @"gesture";
}

void SGTapPerform(NSString *place, SGTapKind kind) {
    NSInteger action = SGTapActionOf(place, kind);
    SGLog(@"taps: %@ on %@: %@", kindLabel(kind), place, SGTapActionName(action));
    switch (action) {
        case SGTapSearch: SGKeyboardOpenSearch(); break;
        case SGTapQueue: SGOpenSpotifyURI([NSURL URLWithString:@"spotify:now-playing:queue"]); break;
        case SGTapMusicRecognition: SGOpenSpotifyURI([NSURL URLWithString:SGMusicURI]); break;
        case SGTapLyrics: if (sg_openLyrics) sg_openLyrics(); break;
        // A hold or swipe has had its own haptic.
        default: SGGesturePerform((SGGestureAction)action, kind == SGTapDouble); break;
    }
}

void SGTapHeld(NSString *place) {
    SGPlayFeedback(SGFeedbackToggle);
    SGTapPerform(place, SGTapHold);
}

void SGTapSwiped(NSString *place, SGTapKind kind) {
    if (kind != SGTapSwipeUp && kind != SGTapSwipeSide) return;
    if (!SGTapActionOf(place, kind)) return;
    SGPlayFeedback(SGFeedbackToggle);
    SGTapPerform(place, kind);
}

#pragma mark - the recognizers

static char kPlaceKey, kHoldKey, kTapKey, kSwipeUpKey, kSwipeLeftKey, kSwipeRightKey, kYieldsKey, kSpokenKey, kElementKey;

static SGTapKind swipeKind(UISwipeGestureRecognizer *swipe) {
    return swipe.direction == UISwipeGestureRecognizerDirectionUp ? SGTapSwipeUp : SGTapSwipeSide;
}

@interface SGTapTarget : NSObject <UIGestureRecognizerDelegate>
@end

@implementation SGTapTarget

// The recognizers stay on once attached. Given no touch while nothing is set, they hold no tap back. A tab with no double
// tap set gives its tap up only while another's is held back, which this one then replaces. The now playing bar's buttons
// keep their holds.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    NSString *place = objc_getAssociatedObject(recognizer.view, &kPlaceKey);
    if ([place isEqualToString:SGTapNowPlayingBar] && [touch.view isKindOfClass:UIControl.class]) return NO;
    if ([recognizer isKindOfClass:UITapGestureRecognizer.class])
        return (SGTapWaiting() || SGTapActionOf(place, SGTapDouble)) && SGTabRouteTap(recognizer.view, NO);
    if ([recognizer isKindOfClass:UISwipeGestureRecognizer.class])
        return SGTapActionOf(place, swipeKind((UISwipeGestureRecognizer *)recognizer)) != SGGestureNothing;
    return SGTapActionOf(place, SGTapHold) != SGGestureNothing;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return [recognizer isKindOfClass:UILongPressGestureRecognizer.class] && [other isKindOfClass:UILongPressGestureRecognizer.class]
        && SGTapActionOf(objc_getAssociatedObject(recognizer.view, &kPlaceKey), SGTapHold) != SGGestureNothing;
}

- (void)held:(UILongPressGestureRecognizer *)hold {
    if (hold.state == UIGestureRecognizerStateBegan) SGTapHeld(objc_getAssociatedObject(hold.view, &kPlaceKey));
}

- (void)swiped:(UISwipeGestureRecognizer *)swipe {
    if (swipe.state == UIGestureRecognizerStateEnded) SGTapSwiped(objc_getAssociatedObject(swipe.view, &kPlaceKey), swipeKind(swipe));
}

- (void)tapped:(UITapGestureRecognizer *)tap {
    __weak UIView *item = tap.view;
    void (^open)(void) = ^{
        if (item && !SGTabRouteTap(item, YES)) SGLog(@"taps: a tab took no tap");
    };
    if (!SGTapWaits(objc_getAssociatedObject(item, &kPlaceKey), open, nil)) open();
}

@end

static SGTapTarget *target(void) {
    static SGTapTarget *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [SGTapTarget new]; });
    return shared;
}

static void attach(UIView *view, UIGestureRecognizer *recognizer, const void *key) {
    recognizer.delegate = target();
    [view addGestureRecognizer:recognizer];
    objc_setAssociatedObject(view, key, recognizer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Spotify's own tap on the item waits for ours to fail, which is at once when ours takes no touch.
static void yieldSingleTaps(UIView *item, UITapGestureRecognizer *ours) {
    SGForEachView(item, ^(UIView *view) {
        for (UIGestureRecognizer *tap in view.gestureRecognizers) {
            if (tap == ours || ![tap isKindOfClass:UITapGestureRecognizer.class] || objc_getAssociatedObject(tap, &kYieldsKey)) continue;
            [tap requireGestureRecognizerToFail:ours];
            objc_setAssociatedObject(tap, &kYieldsKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    });
}

static void attachHold(UIView *view, NSString *place) {
    if (!SGTapActionOf(place, SGTapHold) || objc_getAssociatedObject(view, &kHoldKey)) return;
    attach(view, [[UILongPressGestureRecognizer alloc] initWithTarget:target() action:@selector(held:)], &kHoldKey);
}

static void attachSwipe(UIView *view, UISwipeGestureRecognizerDirection direction, const void *key) {
    if (objc_getAssociatedObject(view, key)) return;
    UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:target() action:@selector(swiped:)];
    swipe.direction = direction;
    attach(view, swipe, key);
}

static void attachSwipes(UIView *view, NSString *place) {
    if (SGTapActionOf(place, SGTapSwipeUp)) attachSwipe(view, UISwipeGestureRecognizerDirectionUp, &kSwipeUpKey);
    if (SGTapActionOf(place, SGTapSwipeSide)) {
        attachSwipe(view, UISwipeGestureRecognizerDirectionLeft, &kSwipeLeftKey);
        attachSwipe(view, UISwipeGestureRecognizerDirectionRight, &kSwipeRightKey);
    }
}

void SGTapAttach(UIView *view, NSString *place) {
    objc_setAssociatedObject(view, &kPlaceKey, place, OBJC_ASSOCIATION_COPY_NONATOMIC);
    attachHold(view, place);
    attachSwipes(view, place);
    if (!SGTapAnySet() || [view isKindOfClass:UIControl.class]) return;
    if (!objc_getAssociatedObject(view, &kTapKey))
        attach(view, [[UITapGestureRecognizer alloc] initWithTarget:target() action:@selector(tapped:)], &kTapKey);
    yieldSingleTaps(view, objc_getAssociatedObject(view, &kTapKey));
}

#pragma mark - VoiceOver

@interface SGTapVoiceAction : UIAccessibilityCustomAction
@end
@implementation SGTapVoiceAction
@end

// What a view was last told to offer, for which state of the settings.
@interface SGTapSpoken : NSObject
@property (nonatomic) NSUInteger generation;
@property (nonatomic, copy) NSString *place;
@property (nonatomic, copy) NSArray<NSNumber *> *kinds;
@property (nonatomic, copy) NSArray<NSString *> *names;
@end
@implementation SGTapSpoken
@end

// VoiceOver keeps the double tap and the hold for itself, so what they do is on the element's list of actions.
void SGTapSpeak(UIView *view, NSString *place) {
    SGTapSpoken *spoken = objc_getAssociatedObject(view, &kSpokenKey);
    NSUInteger generation = SGTapActionsGeneration();
    BOOL samePlace = spoken && (spoken.place == place || [spoken.place isEqualToString:place]);
    if (samePlace && spoken.generation == generation) return;
    NSMutableArray<NSNumber *> *kinds = [NSMutableArray array];
    NSMutableSet<NSNumber *> *seenActions = [NSMutableSet set];
    for (NSNumber *kind in @[@(SGTapDouble), @(SGTapHold), @(SGTapSwipeUp), @(SGTapSwipeSide)]) {
        NSInteger action = SGTapActionOf(place, (SGTapKind)kind.integerValue);
        if (!action || [seenActions containsObject:@(action)]) continue;
        [seenActions addObject:@(action)];
        [kinds addObject:kind];
    }
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSNumber *kind in kinds) [names addObject:SGTapActionName(SGTapActionOf(place, (SGTapKind)kind.integerValue))];
    BOOL same = samePlace ? [spoken.kinds isEqualToArray:kinds] && [spoken.names isEqualToArray:names]
                          : !names.count && !spoken.names.count;
    if (!spoken) {
        spoken = [SGTapSpoken new];
        objc_setAssociatedObject(view, &kSpokenKey, spoken, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    spoken.generation = generation;
    spoken.place = place;
    spoken.kinds = kinds;
    spoken.names = names;
    if (same) return;
    NSMutableArray<UIAccessibilityCustomAction *> *actions = [NSMutableArray array];
    for (UIAccessibilityCustomAction *action in view.accessibilityCustomActions) {
        if (![action isKindOfClass:SGTapVoiceAction.class]) [actions addObject:action];
    }
    [kinds enumerateObjectsUsingBlock:^(NSNumber *kind, NSUInteger i, BOOL *stop) {
        [actions addObject:[[SGTapVoiceAction alloc] initWithName:names[i] actionHandler:^BOOL(UIAccessibilityCustomAction *action) {
            SGTapPerform(place, (SGTapKind)kind.integerValue);
            return YES;
        }]];
    }];
    view.accessibilityCustomActions = actions;
}

void SGTapSpeakIn(UIView *view, NSString *place) {
    UIView *element = objc_getAssociatedObject(view, &kElementKey);
    BOOL any = SGTapActionOf(place, SGTapDouble) || SGTapActionOf(place, SGTapHold)
        || SGTapActionOf(place, SGTapSwipeUp) || SGTapActionOf(place, SGTapSwipeSide);
    if (!element && !objc_getAssociatedObject(view, &kSpokenKey) && !any) return;
    if (![element isDescendantOfView:view]) {
        element = SGFirstView(view, ^BOOL(UIView *v) {
            return v.isAccessibilityElement && (v == view || ![v isKindOfClass:UIControl.class]);
        }) ?: view;
        if (element != view) objc_setAssociatedObject(view, &kElementKey, element, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGTapSpeak(element, place);
}

#pragma mark - the now playing bar

static __weak UIView *sg_nowPlayingBar;

void SGTapActionsChanged(void) {
    [sg_nowPlayingBar setNeedsLayout];
}

%hook _TtC18NowPlaying_BarImpl27NowPlayingBarViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *view = ((UIViewController *)self).view;
    sg_nowPlayingBar = view;
    objc_setAssociatedObject(view, &kPlaceKey, SGTapNowPlayingBar, OBJC_ASSOCIATION_COPY_NONATOMIC);
    attachHold(view, SGTapNowPlayingBar);
    attachSwipes(view, SGTapNowPlayingBar);
    SGTapSpeakIn(view, SGTapNowPlayingBar);
}

- (void)didPerformTap {
    void (^open)(void) = ^{
        %orig;
    };
    if (!SGTapWaits(SGTapNowPlayingBar, open, nil)) open();
}
%end

%ctor {
    Class bar = NSClassFromString(@"_TtC18NowPlaying_BarImpl27NowPlayingBarViewController");
    if (!class_getInstanceMethod(bar, NSSelectorFromString(@"didPerformTap"))) {
        SGLog(@"taps: the now playing bar has no tap to hold back");
        return;
    }
    %init;
    SGRequireClasses(@[@"_TtC18NowPlaying_BarImpl27NowPlayingBarViewController"]);
}
