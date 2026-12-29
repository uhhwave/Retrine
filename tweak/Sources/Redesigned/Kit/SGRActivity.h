#import "SGRRestyle.h"
#import <objc/runtime.h>

static inline id SGRWindowScene(UIWindow *window) {
    return [window respondsToSelector:@selector(windowScene)] ? window.windowScene : nil;
}

// Inline consumers can be linked separately. Use the same key across translation units.
static inline const void *SGRActivityKey(void) {
    return sel_registerName("sgr_lastActivityNotification");
}

static inline BOOL SGRActivityBackgrounded(UIWindow *window) {
    return [objc_getAssociatedObject(SGRWindowScene(window), SGRActivityKey()) isEqual:UISceneDidEnterBackgroundNotification]
        || SGRSceneBackgrounded(window);
}

static inline BOOL SGRSceneEntering(UIWindow *window) {
    return [objc_getAssociatedObject(SGRWindowScene(window), SGRActivityKey()) isEqual:UISceneWillEnterForegroundNotification];
}

static inline BOOL SGRWindowActive(UIWindow *window) {
    UIApplication *app = UIApplication.sharedApplication;
    return !objc_getAssociatedObject(NSNotificationCenter.defaultCenter, SGRActivityKey()) &&
        (!app || app.applicationState == UIApplicationStateActive) && !SGRActivityBackgrounded(window);
}

static NSString *const SGRActivityChanged = @"spotifyglass.redesign.activityChanged";

// Publish after recording the transition: UIKit's state can still be the previous one during delivery.
static inline void SGRTrackActivity(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    const void *key = sel_registerName("sgr_trackingActivity");
    if (objc_getAssociatedObject(center, key)) return;
    objc_setAssociatedObject(center, key, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (NSNotificationName name in @[UISceneDidEnterBackgroundNotification, UISceneWillEnterForegroundNotification,
                                     UISceneDidActivateNotification, UIApplicationWillResignActiveNotification,
                                     UIApplicationDidEnterBackgroundNotification, UIApplicationDidBecomeActiveNotification]) {
        BOOL sceneEvent = [name isEqual:UISceneDidEnterBackgroundNotification] ||
            [name isEqual:UISceneWillEnterForegroundNotification] || [name isEqual:UISceneDidActivateNotification];
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            id scene = sceneEvent ? note.object : nil;
            if (sceneEvent && !scene) return;
            dispatch_block_t apply = ^{
                BOOL active = [name isEqual:UISceneDidActivateNotification] || [name isEqual:UIApplicationDidBecomeActiveNotification];
                objc_setAssociatedObject(scene ?: NSNotificationCenter.defaultCenter, SGRActivityKey(),
                                         active ? nil : name, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [NSNotificationCenter.defaultCenter postNotificationName:SGRActivityChanged object:scene];
            };
            if (NSThread.isMainThread) apply();
            else dispatch_async(dispatch_get_main_queue(), apply);
        }];
    }
}
