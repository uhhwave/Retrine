#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "Core/SGViewTree.h"
#import "../harness-wait.h"

@interface ProfileEnergy : NSObject
@property (nonatomic) BOOL lowPowerModeEnabled;
@property (nonatomic) NSProcessInfoThermalState thermalState;
@end
@implementation ProfileEnergy
+ (instancetype)processInfo {
    static ProfileEnergy *energy;
    if (!energy) energy = [ProfileEnergy new];
    return energy;
}
@end
#define NSProcessInfo ProfileEnergy
#define SGViewForegroundActive(view) ((view).window != nil)
#define UIAccessibilityIsReduceMotionEnabled() NO
#define UIAccessibilityIsVideoAutoplayEnabled() YES
#import "Shared/ArtistProfile/SGArtistProfileClip.m"
#undef NSProcessInfo

extern __weak UIView *harnessSettledPlayerField;
extern NSNotificationName const SGRPlayerVisibilityDidChangeNotification;

static AVQueuePlayer *playing(SGArtistProfileClip *clip) {
    for (CALayer *layer in clip.layer.sublayers) {
        if ([layer isKindOfClass:AVPlayerLayer.class]) return (AVQueuePlayer *)[(AVPlayerLayer *)layer player];
    }
    return nil;
}

void checkPlayback(SGArtistProfileClip *clip, UIView *ancestor) {
    HARNESS_AWAIT(playing(clip).items.count);
    HARNESS_CHECK(playing(clip).muted && !playing(clip).preventsDisplaySleepDuringVideoPlayback);
    AVQueuePlayer *old = playing(clip);
    ancestor.hidden = YES;
    HARNESS_AWAIT(!playing(clip) && !old.items.count);
    HARNESS_CHECK(clip.image);
    ancestor.hidden = NO;
    HARNESS_AWAIT(playing(clip).items.count);
    ancestor.alpha = 0;
    HARNESS_AWAIT(!playing(clip));
    ancestor.alpha = 1;
    HARNESS_AWAIT(playing(clip).items.count);
    UIView *cover = [[UIView alloc] initWithFrame:ancestor.frame];
    [ancestor.superview addSubview:cover];
    harnessSettledPlayerField = cover;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    HARNESS_AWAIT(!playing(clip));
    harnessSettledPlayerField = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    HARNESS_AWAIT(playing(clip).items.count);
    [cover removeFromSuperview];
    cover.backgroundColor = UIColor.blackColor;
    [ancestor.superview addSubview:cover];
    HARNESS_AWAIT(!playing(clip));
    [cover removeFromSuperview];
    HARNESS_AWAIT(playing(clip).items.count);
    puts("PASS local decoder release and resume: hidden, alpha, settled player, opaque sibling");
}
