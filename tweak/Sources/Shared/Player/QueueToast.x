#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "QueueToast.h"

@protocol SGToastModel <NSObject>
@property (nonatomic, readonly) NSString *text;
@property (nonatomic, readonly) NSString *buttonTitle;
@property (nonatomic, readonly) NSInteger status;
@property (nonatomic, readonly) void (^presentationEndedBlock)(NSInteger);
@end

@protocol SGToastPresenter <NSObject>
@property (nonatomic, readonly) id<SGToastModel> currentViewModel;
- (void)handleSwipe:(UISwipeGestureRecognizer *)gesture;
@end

@protocol SGToastView <NSObject>
@property (nonatomic, readonly) UIView *containerView;
@end

@protocol SGToastViewPresenter <NSObject>
@property (nonatomic, readonly) UIView *currentPresentedSnackbar;
@end

static char compactCardKey;

static BOOL insideCard(UIView *snackbar, UIView *source, CGPoint point) {
    UIView *card = objc_getAssociatedObject(snackbar, &compactCardKey);
    return !card || CGRectContainsPoint(card.bounds, [source convertPoint:point toView:card]);
}

static id stringsAsset(NSBundle *bundle, NSString *name) {
    NSData *data = bundle ? [[NSDataAsset alloc] initWithName:name bundle:bundle].data : nil;
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}

static NSString *word(NSArray *keys, NSArray *values, NSString *key) {
    NSUInteger index = [keys indexOfObject:key];
    id value = index < values.count ? values[index] : nil;
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static BOOL queueConfirmation(id<SGToastModel> model) {
    BOOL action = [model isMemberOfClass:NSClassFromString(@"SPTSnackbarTextButtonContentViewModel")];
    if (!action && ![model isMemberOfClass:NSClassFromString(@"SPTSnackbarSimpleTextContentViewModel")]) return NO;
    static NSSet *confirmations;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *url = [NSBundle.mainBundle URLForResource:@"SPTStrings" withExtension:@"bundle"];
        NSBundle *bundle = url ? [NSBundle bundleWithURL:url] : nil;
        NSArray *keys = stringsAsset(bundle, @"_i18n.KEYS");
        NSDictionary *files = stringsAsset(bundle, @"_i18n.INDEX");
        if (![keys isKindOfClass:NSArray.class] || ![files isKindOfClass:NSDictionary.class]) return;
        NSArray *pairs = @[
            @[@"Queue:sAddToQueueConfirmationSnackbarTitle", @"Queue:sAddToQueueConfirmationSnackbarActionTitle"],
            @[@"Queue:sSongAddedToUpNext", @"Queue:sAddToUpNextSnackbarActionTitle"],
            @[@"FreeTierPlaylistSwift:sPlaylistAddedToUpNextTitle", @"FreeTierPlaylistSwift:sPlaylistActionAddToUpNextSnackbarActionTitle"],
            @[@"CreativeWorkCommons_RetrievalRowImpl:sAddToQueueSuccessMessage", @"CreativeWorkCommons_RetrievalRowImpl:sAddToUpNextSnackbarActionTitle"],
            @[@"SPTSearch:sAddedToQueue", @"SPTSearch:sAddToQueueSnackbarActionTitle"],
            @[@"ListUXPlatformConsumers_SelectToolbarPluginImpl:sPlaylistSelectionQueuedSnackbar",
              @"ListUXPlatformConsumers_SelectToolbarPluginImpl:sPlaylistSelectionOpenQueueSnackbarActionTitle"],
        ];
        NSMutableSet *found = [NSMutableSet set];
        for (NSString *language in [NSBundle.mainBundle.preferredLocalizations arrayByAddingObject:@"en"]) {
            NSString *file = files[language];
            if (![file isKindOfClass:NSString.class]) continue;
            NSArray *values = stringsAsset(bundle, [@"_i18n." stringByAppendingString:file]);
            if (![values isKindOfClass:NSArray.class]) continue;
            for (NSArray *pair in pairs) {
                NSString *title = word(keys, values, pair[0]);
                NSString *button = word(keys, values, pair[1]);
                if (title) [found addObject:@[title]];
                if (title && button) [found addObject:@[title, button]];
            }
            for (NSString *key in @[@"SPTListUX:sAddedToQueue", @"SubscriptionManagement_ElementsKit:sAddToQueueConfirmationMessage"]) {
                NSString *title = word(keys, values, key);
                if (title) [found addObject:@[title]];
            }
        }
        confirmations = found;
    });
    NSString *text = model.text;
    if (!text) return NO;
    return [confirmations containsObject:action ? @[text, model.buttonTitle ?: @""] : @[text]];
}

%hook SPTSnackbarInternalPresenterImplementation
- (void)queueSnackbarForViewModel:(id<SGToastModel>)model withMetadata:(id)metadata messageType:(NSInteger)type {
    if (SGInt(SGKeyQueueToastStyle, SGQueueToastDefault) == SGQueueToastHidden && queueConfirmation(model)) {
        // Before orchestration, finish only this request. terminateEarly: also clears the active presentation.
        void (^ended)(NSInteger) = model.presentationEndedBlock;
        if (ended) ended(model.status);
        return;
    }
    %orig;
}

- (UIView *)snackbarViewWithViewModel:(id<SGToastModel>)model {
    UIView *view = %orig;
    BOOL compact = SGInt(SGKeyQueueToastStyle, SGQueueToastDefault) == SGQueueToastCompact;
    BOOL swipe = SGFlag(SGKeyQueueToastSwipe, NO);
    if ((!compact && !swipe) || !queueConfirmation(model)) return view;
    if (compact && [view respondsToSelector:@selector(containerView)]) {
        // Spotify keeps a scale animation on the root. Its card is also what SGR centers by bounds.
        UIView *card = [(id<SGToastView>)view containerView];
        CGFloat scale = 40.0 / 48.0;
        card.transform = CGAffineTransformScale(card.transform, scale, scale);
        objc_setAssociatedObject(view, &compactCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (swipe && [(id)self respondsToSelector:@selector(handleSwipe:)]) {
        UISwipeGestureRecognizer *down = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipe:)];
        down.direction = UISwipeGestureRecognizerDirectionDown;
        [view addGestureRecognizer:down];
    }
    return view;
}

- (NSTimeInterval)timeIntervalForType:(NSUInteger)type {
    NSInteger seconds = SGQueueToastSeconds();
    if (seconds && queueConfirmation([(id<SGToastPresenter>)self currentViewModel])) return seconds;
    return %orig;
}
%end

// Outside a modal Spotify puts the snackbar directly on the root view and disables the animation container.
%hook SPTSnackbarView
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    BOOL inside = %orig;
    return inside && insideCard((UIView *)self, (UIView *)self, point);
}
%end

%hook SPTSnackbarViewPresenter
- (BOOL)animationView:(UIView *)view shouldHandleTouchAtPoint:(CGPoint)point {
    BOOL inside = %orig;
    if (!inside) return NO;
    UIView *snackbar = [(id<SGToastViewPresenter>)self currentPresentedSnackbar];
    return insideCard(snackbar, view, point);
}
%end
