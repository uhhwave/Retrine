#import "Core/SGUIMode.h"
#import "Native/Player/FrontCover.h"

%hook UIView
- (void)didAddSubview:(UIView *)view {
    SGNativeForgetCover(self);
    %orig;
}
- (void)willRemoveSubview:(UIView *)view {
    SGNativeForgetCover(self);
    %orig;
}
// Reordering siblings does not necessarily send attachment callbacks.
- (void)bringSubviewToFront:(UIView *)view {
    %orig;
    SGNativeForgetCover(self);
}
- (void)sendSubviewToBack:(UIView *)view {
    %orig;
    SGNativeForgetCover(self);
}
- (void)exchangeSubviewAtIndex:(NSInteger)first withSubviewAtIndex:(NSInteger)second {
    %orig;
    SGNativeForgetCover(self);
}
- (void)insertSubview:(UIView *)view atIndex:(NSInteger)index {
    %orig;
    SGNativeForgetCover(self);
}
- (void)insertSubview:(UIView *)view aboveSubview:(UIView *)sibling {
    %orig;
    SGNativeForgetCover(self);
}
- (void)insertSubview:(UIView *)view belowSubview:(UIView *)sibling {
    %orig;
    SGNativeForgetCover(self);
}
- (void)addSubview:(UIView *)view {
    %orig;
    SGNativeForgetCover(self);
}
%end

%ctor {
    if (!SGNativeUI()) return;
    %init;
}
