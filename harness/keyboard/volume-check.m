#import <UIKit/UIKit.h>
#import "../dispatch-clock.h"
#import "Shared/Keyboard/Keyboard.h"

// A command-line Catalyst host has no window scene. Use real UIView parenting
// with the immediate parent standing in for the app window.
static UIView *host;
static UIView *SGAppWindow(void) { return host; }

@interface TestVolumeView : UIView
@end
@implementation TestVolumeView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) [self addSubview:[UISlider new]];
    return self;
}
@end

@interface TestSession : NSObject
@property(nonatomic) float outputVolume;
+ (instancetype)sharedInstance;
@end
@implementation TestSession
+ (instancetype)sharedInstance {
    static TestSession *session;
    if (!session) session = [TestSession new];
    return session;
}
@end

#define dispatch_time HarnessTime
#define dispatch_after HarnessAfter
#import "Shared/Keyboard/KeyboardCommands.m"
#define MPVolumeView TestVolumeView
#define AVAudioSession TestSession
#define UIWindow UIView
#define window superview
#import "volume.inc"
#undef window
#undef UIWindow
#undef AVAudioSession
#undef MPVolumeView
#undef dispatch_after
#undef dispatch_time

int main(void) {
    @autoreleasepool {
        HarnessStartClock();
        host = [UIView new];
        NSUInteger search = SGKeyboardRunBegin(^SGKeyboardRunStep(UIControl **control, UIResponder **field) {
            return SGKeyboardRunStop;
        }, nil, 0.45, 0, 1);

        TestSession.sharedInstance.outputVolume = 0.5;
        stepVolume(YES);
        HARNESS_CHECK(host.subviews.count == 1);
        UIView *volume = host.subviews.firstObject;
        UISlider *slider = (UISlider *)volume.subviews.firstObject;
        HARNESS_CHECK(slider.value == 0.5625f);
        HARNESS_CHECK(SGKeyboardRunOwns(search));

        HarnessAdvanceClock(200 * NSEC_PER_MSEC);
        TestSession.sharedInstance.outputVolume = slider.value;
        stepVolume(NO);
        HARNESS_CHECK(slider.value == 0.5f);
        HarnessAdvanceClock(1300 * NSEC_PER_MSEC);
        HARNESS_CHECK(volume.superview == host);
        HarnessAdvanceClock(200 * NSEC_PER_MSEC);
        HARNESS_CHECK(host.subviews.count == 0);
        HARNESS_CHECK(SGKeyboardRunOwns(search));

        TestSession.sharedInstance.outputVolume = 0.25;
        stepVolume(NO);
        HARNESS_CHECK(volume.superview == host && slider.value == 0.1875f);
        HarnessAdvanceClock(1500 * NSEC_PER_MSEC);
        HARNESS_CHECK(volume.superview == nil);

        [slider removeFromSuperview];
        stepVolume(YES);
        HARNESS_CHECK(volume.superview == host);
        HarnessAdvanceClock(1500 * NSEC_PER_MSEC);
        HARNESS_CHECK(volume.superview == nil);

        [volume addSubview:slider];
        stepVolume(YES);
        UIView *oldHost = host;
        HARNESS_CHECK(volume.superview == oldHost && slider.value == 0.3125f);
        HarnessAdvanceClock(100 * NSEC_PER_MSEC);
        host = [UIView new];
        TestSession.sharedInstance.outputVolume = slider.value;
        stepVolume(YES);
        HARNESS_CHECK(oldHost.subviews.count == 0 && volume.superview == host);
        HARNESS_CHECK(slider.value == 0.375f);
        HarnessAdvanceClock(1400 * NSEC_PER_MSEC);
        HARNESS_CHECK(volume.superview == host);
        HarnessAdvanceClock(100 * NSEC_PER_MSEC);
        HARNESS_CHECK(volume.superview == nil);
        HarnessStopClock();
        puts("keyboard-volume: ok");
    }
    return 0;
}
