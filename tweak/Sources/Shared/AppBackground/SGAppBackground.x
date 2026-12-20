#import "SGAppBackground.h"
#import "SGAppBackgroundStore.h"
#import "SGAppBackgroundView.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Core/SGCore.h"
#import "Core/SGTopController.h"

CGColorRef (*SGBackgroundPaint)(CALayer *, CGColorRef);
static NSMapTable<UIView *, SGAppBackgroundView *> *hosts;
static NSMapTable<UIView *, id> *fills;
static NSHashTable<UIView *> *decorations;
static BOOL updating;

@interface SGBackgroundSizing : NSObject
@end
static SGBackgroundSizing *sizing;
static NSHashTable<CALayer *> *awaitingSize;

static void stopSizing(CALayer *layer) {
    if (![awaitingSize containsObject:layer]) return;
    [awaitingSize removeObject:layer];
    [layer removeObserver:sizing forKeyPath:@"bounds"];
}

CGColorRef SGBackgroundUnderlyingFill(UIView *view) {
    return view.layer.backgroundColor ?: (__bridge CGColorRef)[fills objectForKey:view];
}

@protocol SGPageField <NSObject>
@property (nonatomic, readonly) UIView *accentPage;
@end

static BOOL decoration(UIView *view) {
    return [view isKindOfClass:objc_lookUpClass("SGHomeGradientView")] ||
        [view isKindOfClass:objc_lookUpClass("SGRHomeTintView")] ||
        [view isKindOfClass:objc_lookUpClass("SGRPageAmbient")] ||
        ([view isKindOfClass:objc_lookUpClass("SGRArtworkField")] && [(id<SGPageField>)view accentPage]);
}

static BOOL excluded(UIView *view) {
    if (SGIsGlassSurface(view) || [view isKindOfClass:UIControl.class] || [view isKindOfClass:UIImageView.class] ||
        [view isKindOfClass:UILabel.class] || [view isKindOfClass:UITextView.class] ||
        [view isKindOfClass:objc_lookUpClass("SGRPlayerBackground")] ||
        [view isKindOfClass:objc_lookUpClass("SGRKaraokeView")] ||
        [view isKindOfClass:objc_lookUpClass("SGRSurfacePlate")] ||
        [view isKindOfClass:objc_lookUpClass("SGRSearchCardPlate")] ||
        [view isKindOfClass:SGAppBackgroundView.class] || [view isKindOfClass:UINavigationBar.class] ||
        [view isKindOfClass:UITabBar.class] || [view isKindOfClass:UISearchBar.class]) return YES;
    NSString *identifier = view.accessibilityIdentifier;
    if ([identifier isEqual:@"sheet-view"] || [identifier isEqual:@"SPTNowPlayingBar"] ||
        [identifier isEqual:@"SearchToolBar.Header"] || [identifier hasPrefix:@"NPV"]) return YES;
    UIResponder *owner = view.nextResponder;
    if (![owner isKindOfClass:UIViewController.class]) return NO;
    if ([owner isKindOfClass:objc_lookUpClass("SGPage")] || [owner isKindOfClass:UIAlertController.class] ||
        [owner isKindOfClass:objc_lookUpClass("_TtC18Search_FeatureImpl20HeaderViewController")]) return YES;
    Class cls = owner.class;
    if (SGClassNamed(cls, @"NowPlaying") || SGClassNamed(cls, @"NPV") || SGClassNamed(cls, @"Lyrics") ||
        SGClassNamed(cls, @"Settings") || SGClassNamed(cls, @"Sheet") || SGClassNamed(cls, @"Menu")) return YES;
    return [(UIViewController *)owner presentingViewController] != nil;
}

static BOOL candidate(UIView *view, CGColorRef color) {
    if (!color || view.layer.cornerRadius > 0) return NO;
    if (objc_getAssociatedObject((__bridge id)color, SGBackgroundCanvasKey())) return YES;
    if (!SGIsBaseSurface(color)) return NO;
    return [view isMemberOfClass:UIView.class] || [view isKindOfClass:UIScrollView.class] ||
        [view isKindOfClass:UICollectionReusableView.class] || [view isKindOfClass:UITableViewCell.class] ||
        SGBrowsingPage(view) || SGClassNamed(view.class, @"CellContentView") ||
        [view isKindOfClass:objc_lookUpClass("_TtC21YourLibrary_CommonKit22YourLibraryContentView")] ||
        SGClassNamed(view.class, @"ListRow") || SGClassNamed(view.class, @"Shelf") ||
        [view.accessibilityIdentifier hasPrefix:@"Components.UI.RetrievalRowElementUI"] ||
        [view.accessibilityIdentifier isEqual:@"Encore.ListRow"];
}

static BOOL participating(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        if (excluded(v) || decoration(v)) return NO;
        if ([hosts objectForKey:v]) return YES;
    }
    return NO;
}

// Auto Layout can attach a painted list or wrapper before it has a height. A hairline
// can start the same way, so wait for real bounds rather than stripping both.
static BOOL readyToClear(UIView *view) {
    if (!SGKeepsColor(view)) return YES;
    if (!view.bounds.size.height && ![awaitingSize containsObject:view.layer]) {
        [awaitingSize addObject:view.layer];
        [view.layer addObserver:sizing forKeyPath:@"bounds" options:0 context:NULL];
    }
    return NO;
}

static CGColorRef repaint(CALayer *layer, CGColorRef color) {
    if (updating) return color;
    UIView *view = (id)layer.delegate;
    if (![view isKindOfClass:UIView.class] || view.layer != layer) return color;
    if (candidate(view, color) && participating(view) && readyToClear(view)) {
        [fills setObject:(__bridge id)color forKey:view];
        return NULL;
    }
    [fills removeObjectForKey:view];
    return color;
}

static void bind(UIView *view) {
    if (decoration(view)) {
        if (!view.hidden) {
            [decorations addObject:view];
            view.hidden = YES;
        }
    } else {
        CGColorRef color = view.layer.backgroundColor;
        if (candidate(view, color) && readyToClear(view)) {
            [fills setObject:(__bridge id)color forKey:view];
            view.layer.backgroundColor = NULL;
        }
    }
}

@implementation SGBackgroundSizing
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(CALayer *)layer change:(NSDictionary *)change context:(void *)context {
    if (!layer.bounds.size.height) return;
    stopSizing(layer);
    UIView *view = (id)layer.delegate;
    if (![view isKindOfClass:UIView.class] || view.layer != layer || !view.window || !participating(view)) return;
    BOOL outer = updating;
    updating = YES;
    bind(view);
    updating = outer;
}
@end

static void restore(UIView *view) {
    stopSizing(view.layer);
    id fill = [fills objectForKey:view];
    if (fill) {
        [fills removeObjectForKey:view];
        if (!view.layer.backgroundColor) view.layer.backgroundColor = (__bridge CGColorRef)fill;
    }
    if ([decorations containsObject:view]) {
        [decorations removeObject:view];
        view.hidden = NO;
    }
    SGAppBackgroundView *host = [hosts objectForKey:view];
    if (host) {
        [hosts removeObjectForKey:view];
        [host removeFromSuperview];
        [NSNotificationCenter.defaultCenter postNotificationName:SGBackgroundHostDidChange object:view];
    }
}

SGAppBackgroundView *SGBackgroundForRoot(UIView *root) {
    return [hosts objectForKey:root];
}

void SGBackgroundRefreshRoot(UIView *root) {
    [[hosts objectForKey:root] refresh:objc_getAssociatedObject(root, SGBackgroundCanvasKey()) ?: SGPageColors];
}

static void scan(UIView *view, BOOL inside) {
    if (excluded(view)) return;
    if (!inside && SGBrowsingPage(view) && ![view isKindOfClass:UIScrollView.class]) {
        inside = YES;
        if (![hosts objectForKey:view]) {
            SGAppBackgroundView *back = [[SGAppBackgroundView alloc] initWithFrame:view.bounds];
            [hosts setObject:back forKey:view];
            [view insertSubview:back atIndex:0];
            SGBackgroundRefreshRoot(view);
            [NSNotificationCenter.defaultCenter postNotificationName:SGBackgroundHostDidChange object:view];
        }
    }
    if (inside) bind(view);
    if (decoration(view)) return;
    for (UIView *child in view.subviews) scan(child, inside);
}

static void moved(UIView *view) {
    if (updating || !NSThread.isMainThread || [view isKindOfClass:UILabel.class] || [view isKindOfClass:UIImageView.class]) return;
    updating = YES;
    restore(view);
    if (view.window && !excluded(view)) {
        if (SGBrowsingPage(view) && ![view isKindOfClass:UIScrollView.class]) {
            BOOL allowed = YES;
            for (UIView *v = view.superview; v; v = v.superview) {
                if (excluded(v) || SGBrowsingPage(v)) { allowed = NO; break; }
            }
            if (allowed) scan(view, NO);
            else if (participating(view.superview)) bind(view);
        } else if ((decoration(view) || candidate(view, view.layer.backgroundColor)) && participating(view.superview)) bind(view);
    }
    updating = NO;
}

%group SGBackgroundAttachments
%hook UIView
- (void)didMoveToWindow {
    %orig;
    if (SGBackgroundPaint) moved(self);
}
%end
%end

static void stop(void) {
    SGBackgroundPaint = NULL;
    for (CALayer *layer in awaitingSize.allObjects) stopSizing(layer);
    for (UIView *view in fills.keyEnumerator.allObjects) restore(view);
    for (UIView *view in decorations.allObjects) restore(view);
    for (UIView *root in hosts.keyEnumerator.allObjects) restore(root);
}

static void refreshAll(void) {
    for (UIView *root in hosts) SGBackgroundRefreshRoot(root);
}

static void reconcile(void) {
    SGBackgroundMode mode = SGBackgroundEffectiveMode();
    if (SGNativeUI()) SGEnablePlayingArtwork(mode == SGBackgroundArtwork);
    if (mode == SGBackgroundDefault) {
        if (SGBackgroundPaint) stop();
        return;
    }
    if (SGBackgroundPaint) { refreshAll(); return; }
    if (!hosts) {
        hosts = [NSMapTable weakToStrongObjectsMapTable];
        fills = [NSMapTable weakToStrongObjectsMapTable];
        decorations = [NSHashTable weakObjectsHashTable];
        awaitingSize = [NSHashTable weakObjectsHashTable];
        sizing = [SGBackgroundSizing new];
        %init(SGBackgroundAttachments);
    }
    updating = YES;
    SGBackgroundPaint = repaint;
    UIWindow *window = SGAppWindow();
    if (window) scan(window, NO);
    updating = NO;
}

%ctor {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:NSUserDefaultsDidChangeNotification object:NSUserDefaults.standardUserDefaults
            queue:nil usingBlock:^(NSNotification *note) {
                if (NSThread.isMainThread) SGBackgroundReload();
                else dispatch_async(dispatch_get_main_queue(), ^{ SGBackgroundReload(); });
            }];
        [center addObserverForName:SGBackgroundThemeWillChange object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (SGBackgroundPaint) stop();
        }];
        for (NSString *name in @[SGAppBackgroundChanged, SGPageThemeDidChange])
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) { reconcile(); }];
        [center addObserverForName:SGCurrentArtworkDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (SGBackgroundEffectiveMode() == SGBackgroundArtwork) refreshAll();
        }];
        [center addObserverForName:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { refreshAll(); }];
        SGBackgroundReload();
    });
}
