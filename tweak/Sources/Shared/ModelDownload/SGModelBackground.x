#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "SGModelStore.h"

static void (*original)(id, SEL, UIApplication *, NSString *, void (^)(void));

static void handleEvents(id self, SEL cmd, UIApplication *application, NSString *identifier, void (^done)(void)) {
    if (SGModelBackgroundEvents(identifier, done)) return;
    if (original) original(self, cmd, application, identifier, done);
    else done();
}

%ctor {
    // On an iOS relaunch handleEvents must attach the completion before the session is opened.
    __block id active = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        [NSNotificationCenter.defaultCenter removeObserver:active];
        active = nil;
        SGModelCarryOn();
    }];
    Class delegate = objc_getClass("_TtC24MusicApp_ContainerWiring18SpotifyAppDelegate");
    SEL host = NSSelectorFromString(@"lcMainBundle");
    if (!delegate || getenv("LC_HOME_PATH") || [NSBundle respondsToSelector:host] || [NSUserDefaults respondsToSelector:host]) return;
    SEL selector = @selector(application:handleEventsForBackgroundURLSession:completionHandler:);
    Method method = class_getInstanceMethod(delegate, selector);
    if (method) original = (void *)method_getImplementation(method);
    if (!class_addMethod(delegate, selector, (IMP)handleEvents, method ? method_getTypeEncoding(method) : "v@:@@@?")) {
        if (!method) return;
        original = (void *)method_setImplementation(method, (IMP)handleEvents);
    }
    SGModelInBackground = YES;
}
