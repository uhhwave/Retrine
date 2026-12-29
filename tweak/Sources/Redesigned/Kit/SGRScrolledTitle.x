// Spotify 9.1.90 puts its scrolled title in _UINavigationBarTitleControl under SPNavigationBar.
// Its Back and grouped action buttons are separate _UIButtonBarButton trees, never visited here.
#import "Core/SGCore.h"
#import "SGRActionRow.h"
#import "SGRHeaderInfo.h"
#import "SGRPageTitle.h"
#import "Redesigned/Playlist/Playlist.h"
#import "Redesigned/Artist/Artist.h"

@interface SGAlbumQueuePage : NSObject
+ (NSString *)albumURI:(id)controller;
@end

static char kTitleStateKey, kTransitionKey, kRefusedKey, kPageKey, kInheritedTitleKey;
static NSHashTable<UIView *> *sg_titles;
static BOOL sg_showTitles;

@interface SGRScrolledTitleState : NSObject
@property (nonatomic, strong) CALayer *originalMask, *concealment;
@property (nonatomic) BOOL accessibilityHidden, interactive;
@end
@implementation SGRScrolledTitleState
@end

static UINavigationController *navigationOf(UIView *title) {
    for (UIResponder *r = title; r; r = r.nextResponder) {
        if ([r isKindOfClass:UINavigationController.class]) return (UINavigationController *)r;
    }
    return nil;
}

static BOOL contentRoot(UIView *view) {
    Class profile = SGClassOnce(NSClassFromString(@"_TtC18Profile_CommonImpl11ProfileView"));
    // The Creative Work styling predicate also accepts episodes; use the existing album model reader.
    UIResponder *owner = view.nextResponder;
    BOOL album = [owner isKindOfClass:UIViewController.class] && [NSClassFromString(@"SGAlbumQueuePage") albumURI:owner] != nil;
    return [view isKindOfClass:profile] || SGRPlaylistPageOf(view) || album || SGRArtistPageOf(view);
}

@interface SGRPageClassification : NSObject
@property (nonatomic, weak) UIView *root, *match;
@property (nonatomic, weak) UINavigationController *navigation;
@property (nonatomic, strong) NSHashTable<CALayer *> *layers;
@property (nonatomic) BOOL dirty;
@end

@implementation SGRPageClassification
- (UIView *)findContent:(UIView *)view {
    if (contentRoot(view)) return view;
    [_layers addObject:view.layer];
    for (UIView *child in view.subviews) {
        UIView *match = [self findContent:child];
        if (match) return match;
    }
    return nil;
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kPageKey) _dirty = YES;
    else [super observeValueForKeyPath:path ofObject:object change:change context:context];
}
- (void)dealloc {
    for (CALayer *layer in _layers) [layer removeObserver:self forKeyPath:@"sublayers" context:&kPageKey];
}
@end

static BOOL isContentPage(UIViewController *page) {
    UIView *root = page.viewIfLoaded;
    if (!root) return NO;
    SGRPageClassification *cache = objc_getAssociatedObject(page, &kPageKey);
    if (cache.root == root && cache.navigation == page.navigationController) {
        if (cache.layers && !cache.dirty) return contentRoot(root);
        if ([cache.match isDescendantOfView:root] && contentRoot(cache.match)) return YES;
    }
    cache = [SGRPageClassification new];
    cache.root = root;
    cache.navigation = page.navigationController;
    cache.layers = [NSHashTable weakObjectsHashTable];
    cache.match = [cache findContent:root];
    // A placeholder can acquire the detail inside a nested container after viewWillAppear.
    if (cache.match) cache.layers = nil;
    else for (CALayer *layer in cache.layers)
        [layer addObserver:cache forKeyPath:@"sublayers" options:0 context:&kPageKey];
    objc_setAssociatedObject(page, &kPageKey, cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return cache.match != nil;
}

static void concealTitle(UIView *title) {
    SGRScrolledTitleState *state = objc_getAssociatedObject(title, &kTitleStateKey);
    if (!state) {
        state = [SGRScrolledTitleState new];
        state.concealment = [CALayer layer];
        state.accessibilityHidden = title.accessibilityElementsHidden;
        state.interactive = title.userInteractionEnabled;
        objc_setAssociatedObject(title, &kTitleStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // Spotify can update its own mask while scrolling; keep that latest mask for restoration.
    if (title.layer.mask != state.concealment) {
        state.originalMask = title.layer.mask;
        title.layer.mask = state.concealment;
    }
    title.accessibilityElementsHidden = YES;
    title.userInteractionEnabled = NO;
}

static void restoreTitle(UIView *title) {
    SGRScrolledTitleState *state = objc_getAssociatedObject(title, &kTitleStateKey);
    if (!state) return;
    if (title.layer.mask == state.concealment) title.layer.mask = state.originalMask;
    title.accessibilityElementsHidden = state.accessibilityHidden;
    title.userInteractionEnabled = state.interactive;
    objc_setAssociatedObject(title, &kTitleStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL suppressLargeTitle(UIViewController *page) {
    if (!isContentPage(page)) return NO;
    SGRDisableLargeTitle(page.navigationItem);
    return YES;
}

// Automatic asks the previous item, including a detail whose Never is ours rather than Spotify's.
static void preserveInheritedTitle(UIViewController *page) {
    UINavigationItem *item = page.navigationItem;
    if (item.largeTitleDisplayMode != UINavigationItemLargeTitleDisplayModeAutomatic) return;
    NSArray<UIViewController *> *stack = page.navigationController.viewControllers;
    NSUInteger index = [stack indexOfObjectIdenticalTo:page];
    if (index == NSNotFound || !index) return;
    if (!objc_getAssociatedObject(stack[index - 1].navigationItem, SGRUnsuppressedModeKey())) return;
    while (index) {
        UINavigationItem *previous = stack[--index].navigationItem;
        NSNumber *original = objc_getAssociatedObject(previous, SGRUnsuppressedModeKey());
        UINavigationItemLargeTitleDisplayMode mode = original ? original.integerValue : previous.largeTitleDisplayMode;
        if (mode == UINavigationItemLargeTitleDisplayModeNever) return;
        if (mode == UINavigationItemLargeTitleDisplayModeAlways) break;
    }
    objc_setAssociatedObject(page, &kInheritedTitleKey, item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    item.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
}

static void applyLargeTitle(UIView *title) {
    UINavigationController *navigation = navigationOf(title);
    id<UIViewControllerTransitionCoordinator> transition = navigation.transitionCoordinator;
    UIViewController *from = [transition viewControllerForKey:UITransitionContextFromViewControllerKey];
    UIViewController *to = [transition viewControllerForKey:UITransitionContextToViewControllerKey];
    if (!from || !to || (from != navigation.topViewController && to != navigation.topViewController)) {
        if (suppressLargeTitle(navigation.topViewController)) concealTitle(title);
        else restoreTitle(title);
        return;
    }

    BOOL leaving = suppressLargeTitle(from);
    BOOL entering = suppressLargeTitle(to);
    BOOL hide = leaving || entering;
    if (leaving != entering) {
        // UIKit can mount both endpoints' views under the same bar during a swipe.
        NSString *other = (leaving ? to : from).navigationItem.title;
        NSString *detail = (leaving ? from : to).navigationItem.title;
        // Never already prevents the detail from expanding. A shared name cannot identify a stale detail.
        hide = detail.length && ![other isEqual:detail] && SGFirstView(title, ^BOOL(UIView *v) {
            return [v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqual:detail];
        });
    }
    if (hide) concealTitle(title);
    else restoreTitle(title);
    if ((!leaving && !entering) || objc_getAssociatedObject(title, &kTransitionKey) == transition) return;
    objc_setAssociatedObject(title, &kTransitionKey, transition, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakTitle = title;
    __weak id weakTransition = transition;
    BOOL registered = [transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        UIView *live = weakTitle;
        if (!live || objc_getAssociatedObject(live, &kTransitionKey) != weakTransition) return;
        objc_setAssociatedObject(live, &kTransitionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIViewController *page = [context viewControllerForKey:context.isCancelled ?
            UITransitionContextFromViewControllerKey : UITransitionContextToViewControllerKey];
        if (navigationOf(live) && suppressLargeTitle(page)) concealTitle(live);
        else restoreTitle(live);
        [live setNeedsLayout];
    }];
    if (!registered) objc_setAssociatedObject(title, &kTransitionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@interface SGRRefusedTransition : NSObject
@property (nonatomic, weak) id coordinator;
@end
@implementation SGRRefusedTransition
@end

static void applyTitle(UIView *title) {
    if (!title) return;
    if (sg_showTitles && SGBelowiOS26() && !objc_getAssociatedObject(title, &kTitleStateKey)) return;
    UINavigationController *navigation = navigationOf(title);
    id<UIViewControllerTransitionCoordinator> transition = navigation.transitionCoordinator;
    BOOL owned = !SGBelowiOS26() && SGRLayoutNavigationTitle(navigation, title);
    SGRRefusedTransition *refused = objc_getAssociatedObject(title, &kRefusedKey);
    if (refused && refused.coordinator != transition)
        objc_setAssociatedObject(title, &kRefusedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (transition && refused.coordinator != transition) {
        if (owned || objc_getAssociatedObject(title, &kTitleStateKey)) concealTitle(title);
        if (objc_getAssociatedObject(title, &kTransitionKey) == transition) return;
        objc_setAssociatedObject(title, &kTransitionKey, transition, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIView *weakTitle = title;
        __weak id weakTransition = transition;
        BOOL registered = [transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            UIView *liveTitle = weakTitle;
            id current = weakTransition;
            if (!liveTitle || !current || objc_getAssociatedObject(liveTitle, &kTransitionKey) != current) return;
            objc_setAssociatedObject(liveTitle, &kTransitionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [liveTitle setNeedsLayout];
        }];
        if (!registered && objc_getAssociatedObject(title, &kTransitionKey) == transition) {
            objc_setAssociatedObject(title, &kTransitionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            // Reconcile once even if UIKit still exposes the refusing coordinator on the next layout.
            refused = [SGRRefusedTransition new];
            refused.coordinator = transition;
            objc_setAssociatedObject(title, &kRefusedKey, refused, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [title setNeedsLayout];
        }
        return;
    }
    if (owned || (!sg_showTitles && isContentPage(navigation.topViewController))) concealTitle(title);
    else restoreTitle(title);
}

%hook UIViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    objc_setAssociatedObject(self, &kPageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([self.parentViewController isKindOfClass:UINavigationController.class] &&
        self.navigationController.navigationBar.prefersLargeTitles && !suppressLargeTitle(self))
        preserveInheritedTitle(self);
}
- (void)didMoveToParentViewController:(UIViewController *)parent {
    %orig;
    objc_setAssociatedObject(self, &kPageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (parent) return;
    UINavigationItem *item = objc_getAssociatedObject(self, &kInheritedTitleKey);
    if (!item) return;
    objc_setAssociatedObject(self, &kInheritedTitleKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (item.largeTitleDisplayMode == UINavigationItemLargeTitleDisplayModeAlways)
        item.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAutomatic;
}
%end

%group LargeTitle
%hook _UINavigationBarLargeTitleView
- (void)didMoveToWindow {
    %orig;
    applyLargeTitle((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    applyLargeTitle((UIView *)self);
}
%end
%end

%hook _UINavigationBarTitleControl
- (void)didMoveToWindow {
    %orig;
    UIView *title = (UIView *)self;
    [sg_titles addObject:title];
    applyTitle(title);
}

- (void)layoutSubviews {
    %orig;
    applyTitle((UIView *)self);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    sg_showTitles = SGEnabled(SGRKeyPageTitleWhenScrolled);
    sg_titles = [NSHashTable weakObjectsHashTable];
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                                               usingBlock:^(NSNotification *notification) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGPrefsChanged();
            BOOL shown = SGEnabled(SGRKeyPageTitleWhenScrolled);
            if (shown == sg_showTitles) return;
            sg_showTitles = shown;
            SGRRefreshPinnedTitles();
            for (UIView *title in sg_titles) {
                // Restore before the native title's progress takes over its accessibility state.
                if (shown) restoreTitle(title);
                applyTitle(title);
                [title setNeedsLayout];
            }
        });
    }];
    %init;
    if (NSClassFromString(@"_UINavigationBarLargeTitleView")) {
        %init(LargeTitle);
    }
    SGRequireClasses(@[@"_UINavigationBarTitleControl", @"_UINavigationBarLargeTitleView"]);
}
