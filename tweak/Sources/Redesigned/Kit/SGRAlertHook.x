#import "Core/SGCore.h"
#import "SGRAlertScreen.h"

static char kScreen;

static void updateScreen(UIAlertController *alert) {
    SGRAlertScreen *screen = objc_getAssociatedObject(alert, &kScreen);
    if (screen && ![screen show]) objc_setAssociatedObject(alert, &kScreen, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%hook UIViewController
- (void)presentViewController:(UIViewController *)presented animated:(BOOL)animated completion:(void (^)(void))completion {
    if ([presented isMemberOfClass:UIAlertController.class]) {
        UIAlertController *alert = (UIAlertController *)presented;
        SGRAlertScreen *screen = [SGRAlertScreen screenForAlert:alert];
        if (screen) {
            objc_setAssociatedObject(alert, &kScreen, screen, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SGPresentDark(alert);
        }
    }
    %orig;
}
%end

%hook UIAlertController
- (void)viewDidLoad {
    %orig;
    [SGRAlertScreen rememberNativeContent:(UIAlertController *)self];
}
- (void)viewDidLayoutSubviews {
    %orig;
    updateScreen(self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    updateScreen(self);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    [(SGRAlertScreen *)objc_getAssociatedObject(self, &kScreen) detach];
    objc_setAssociatedObject(self, &kScreen, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26()) return;
    %init;
}
