#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "store.h"

static void note(NSString *text) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/log.txt"];
    FILE *file = fopen(path.fileSystemRepresentation, "a");
    fprintf(file, "%d %s\n", getpid(), text.UTF8String);
    fclose(file);
}

@interface _TtC24MusicApp_ContainerWiring18SpotifyAppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation _TtC24MusicApp_ContainerWiring18SpotifyAppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    note(@"launch");
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (sg_repo) {
        [defaults setObject:sg_repo forKey:@"harness.repo"];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(startDownload:) name:UIApplicationDidBecomeActiveNotification object:nil];
    } else {
        sg_repo = [defaults stringForKey:@"harness.repo"];
    }
    SGModelRegister(@"Background", store);
    [(id<UIApplicationDelegate>)self application:application handleEventsForBackgroundURLSession:@"com.spotify.other" completionHandler:^{ note(@"answered"); }];
    return YES;
}

// didFinishLaunching precedes foreground activation even for the initial simctl launch.
- (void)startDownload:(NSNotification *)notification {
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIApplicationDidBecomeActiveNotification object:nil];
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive || !SGModelInBackground) {
        note(@"failed: not active or background sessions unavailable");
        return;
    }
    note(@"active");
    store().chosen = 2;
    [NSUserDefaults.standardUserDefaults synchronize];
    [NSNotificationCenter.defaultCenter addObserverForName:@"harness" object:nil queue:nil usingBlock:^(NSNotification *change) {
        if (store().error) {
            note([@"failed: " stringByAppendingString:store().error]);
            return;
        }
        double progress = store().progress;
        if (progress < 0.3) return;
        if (!store().downloading || progress >= 1 || !exists(@"downloading.plist")) {
            note(@"failed: no partial download to interrupt");
            return;
        }
        note([NSString stringWithFormat:@"left %.6f", progress]);
        _exit(0);
    }];
    [store() downloadOverCellular];
}
#ifdef OWN
- (void)application:(UIApplication *)application handleEventsForBackgroundURLSession:(NSString *)identifier completionHandler:(void (^)(void))done {
    note([@"own " stringByAppendingString:identifier]);
    done();
}
#endif
@end

@interface Scene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation Scene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
}
@end

@interface NSObject (Done)
- (void)setEventsDone:(void (^)(void))done;
@end

static void (*sg_setDone)(id, SEL, void (^)(void));
static void setDone(id self, SEL cmd, void (^done)(void)) {
    if (done) note(UIApplication.sharedApplication.applicationState == UIApplicationStateBackground ? @"background" : @"failed: foreground session callback");
    sg_setDone(self, cmd, !done ? nil : ^{
        BOOL complete = store().urls.count == 2 && !store().downloading && !store().error && !exists(@"downloading.plist");
        done();
        note(complete ? @"done" : @"failed: incomplete at completion");
    });
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 2 && !strcmp(argv[1], "leave")) sg_repo = @(argv[2]);
        Method method = class_getInstanceMethod(objc_getClass("SGModelSession"), @selector(setEventsDone:));
        sg_setDone = (void *)method_setImplementation(method, (IMP)setDone);
        return UIApplicationMain(argc, argv, nil, @"_TtC24MusicApp_ContainerWiring18SpotifyAppDelegate");
    }
}
