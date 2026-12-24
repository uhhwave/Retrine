// Player services outside the artwork and tap-routing regressions.
#import "Shared/Gestures/TapActions.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Navigation/StartPage.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/AppBackground/SGAppBackground.h"
CGColorRef (*SGBackgroundPaint)(CALayer *, CGColorRef);

id SGPlayer(void) { return nil; }
id SGPlayerAdvanceRepeat(id<SPTPlayer> player, SPTPlayerOptions *options) { return nil; }

#import "Headers/SPTNowPlayingPlaybackController.h"
@implementation SPTNowPlayingPlaybackControllerImplementation
- (id)initWithPlayer:(id)player testManager:(id)manager inStreamClient:(id)client { return [super init]; }
- (BOOL)seekingAllowed { return YES; }
- (BOOL)isPaused { return NO; }
- (BOOL)isShuffling { return NO; }
- (BOOL)canSkipNext { return YES; }
- (BOOL)disallowPausing { return NO; }
- (BOOL)disallowResuming { return NO; }
- (void)seekForwardBySeconds:(double)s {}
- (void)seekBackwardBySeconds:(double)s {}
- (void)skipToNextWhileDragging:(BOOL)b {}
- (void)skipToPreviousWhileDragging:(BOOL)b {}
- (void)setPaused:(BOOL)b {}
- (void)setGlobalShuffleMode:(BOOL)b {}
- (void)toggleRepeatMode {}
@end
id harnessPlaybackController(void) {
    return [[SPTNowPlayingPlaybackControllerImplementation alloc] initWithPlayer:nil testManager:nil inStreamClient:nil];
}
BOOL SGLikePlayingTrack(void) { return NO; }
// The tab bar's double taps and holds, none set, and its start page, none picked (checked in harness/tap-actions).
void SGTapPerform(NSString *place, SGTapKind kind) {}
void SGTapAttach(UIView *view, NSString *place) {}
void SGTapSpeakIn(UIView *view, NSString *place) {}
BOOL SGStartPagePending = NO;
void SGStartPageTabsPlaced(void) {}
void SGStartPageGiveUp(void) {}
BOOL SGPlayerSpeedAllowed(void) { return NO; }
NSNotificationName const SGPlayerSpeedDidChangeNotification = @"harness.speedChanged";
double SGPlayerSpeed(void) { return 1; }
BOOL SGPlayerBeginSpeedHold(double speed) { return NO; }
void SGPlayerEndSpeedHold(void) {}
void SGSetPlayerSpeed(double speed) {}
void SGPlayFeedback(SGFeedback feedback) {}
// The audio quality badge (Shared/Player/AudioQuality.x), off until switched on: off, Player.x's time unit places none.
void SGAudioQualityPlaceBadge(UIView *unitView) {}
void SGTransitionGlowPlace(UISlider *slider, UIView *rail, UIColor *ink) {}
void SGTransitionGlowSetScrubbing(UISlider *slider, BOOL scrubbing) {}
void SGTransitionGlowRemove(UISlider *slider) {}
void SGNowPlayingSetHideExplicit(BOOL hide) {}
