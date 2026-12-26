#import "Core/SGLog.h"
#import "PlayerState.h"

static const NSInteger kBarShown = 0, kBarHidden = 1;

@interface _TtC19MainUI_TabBarUIImpl15MainUIContainer : UIViewController
@property (nonatomic) NSInteger nowPlayingUIMode;
@end

static __weak _TtC19MainUI_TabBarUIImpl15MainUIContainer *sg_main;
static BOOL sg_modeSet;

// A restored song is loaded (isPlaying) even while paused. Its metadata can follow on a later report.
static void showBar(void) {
    SPTPlayerState *state = SGPlayerState();
    if (sg_modeSet || !sg_main || !state.isPlaying || !state.track.metadata.count) return;
    if (sg_main.nowPlayingUIMode == kBarHidden) sg_main.nowPlayingUIMode = kBarShown;
}

@interface SGBarAtLaunch : NSObject <SGPlayerStateObserver>
@end
@implementation SGBarAtLaunch
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state { showBar(); }
@end
static SGBarAtLaunch *sg_observer;

%hook _TtC19MainUI_TabBarUIImpl15MainUIContainer
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (sg_modeSet || sg_main) return;
    sg_main = self;
    showBar();
}
- (void)setNowPlayingUIMode:(NSInteger)mode {
    sg_modeSet = YES;
    sg_observer = nil;
    %orig;
}
%end

%ctor {
    Class container = NSClassFromString(@"_TtC19MainUI_TabBarUIImpl15MainUIContainer");
    if (![container instancesRespondToSelector:@selector(nowPlayingUIMode)] ||
        ![container instancesRespondToSelector:@selector(setNowPlayingUIMode:)]) {
        SGLog(@"now playing bar: Spotify has no bar mode");
        return;
    }
    %init;
    sg_observer = [SGBarAtLaunch new];
    SGAddPlayerStateObserver(sg_observer);
}
