#import <UIKit/UIKit.h>

#define SGKeyHiddenVideos @"spotifyglass.customVideo.hidden"
#define SGCustomVideoClosedNotification @"spotifyglass.customVideo.closed"
#define SGCustomVideoPiPChangedNotification @"spotifyglass.customVideo.pipChanged"

@interface SGCustomVideo : NSObject
+ (instancetype)shared;
- (UIMenu *)menuFrom:(UIView *)anchor sheet:(UIViewController *)sheet;
- (void)useCover:(UIView *(^)(void))cover motionChanged:(void (^)(UIView *video))changed;
- (void)refresh;
- (BOOL)fullscreen;
@end

static inline SGCustomVideo *SGCustomVideos(void) {
    return [NSClassFromString(@"SGCustomVideo") shared];
}
