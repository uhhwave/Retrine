#import <AVFoundation/AVFoundation.h>
#import "Shared/Player/PlayerEvents.h"
#import "SGRAnimatedCovers.h"
#import "SGRBridges.h"
#import "SGRMotionBudget.h"
#import "SGRMovingCover.h"
#import "SGRRestyle.h"
#import "SGRTokens.h"

NSNotificationName const SGRMovingCoverDidEndNotification = @"SGRMovingCoverDidEnd";
static __weak SGRMovingCover *sg_playing;
static char kReady, kStatus, kVisibility;
static const UIViewAnimationOptions kFade = UIViewAnimationOptionOverrideInheritedDuration | UIViewAnimationOptionOverrideInheritedCurve;

@implementation SGRMovingCover {
    NSURL *_lease;
    AVPlayer *_player;
    AVPlayerItem *_item;
    BOOL _shown, _leaving;
}

+ (Class)layerClass { return AVPlayerLayer.class; }
+ (instancetype)playing { return sg_playing; }

+ (BOOL)mayPlayIn:(UIView *)view {
    return view.window && UIApplication.sharedApplication.applicationState == UIApplicationStateActive
        && !SGPlayerIsOpen() && !SGRPlayerIsTransitioning() && !SGRReduceMotion()
        && UIAccessibilityIsVideoAutoplayEnabled() && !SGRMotionHeldForPowerOrHeat()
        && [SGRExtraCovers() mayPlayOnceIn:view replacing:sg_playing];
}

+ (instancetype)play:(NSURL *)file over:(UIView *)still {
    if (!file || ![self mayPlayIn:still]) return nil;
    [sg_playing leaveOver:0];
    SGRMovingCover *cover = [[self alloc] initWithFrame:still.bounds];
    cover.userInteractionEnabled = NO;
    cover.accessibilityElementsHidden = YES;
    cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    cover.alpha = 0;
    sg_playing = cover;
    [SGRExtraCovers() claim:cover active:YES];
    [still addSubview:cover];
    [cover start:file];
    return cover;
}

- (void)start:(NSURL *)file {
    _lease = file;
    _item = [AVPlayerItem playerItemWithURL:file];
    _player = [AVPlayer playerWithPlayerItem:_item];
    _player.muted = YES;
    _player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
    _player.allowsExternalPlayback = NO;
    _player.preventsDisplaySleepDuringVideoPlayback = NO;
    _player.automaticallyWaitsToMinimizeStalling = NO;
    AVPlayerLayer *layer = (id)self.layer;
    layer.player = _player;
    layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    [layer addObserver:self forKeyPath:@"readyForDisplay" options:NSKeyValueObservingOptionInitial context:&kReady];
    [_item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionInitial context:&kStatus];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[AVPlayerItemDidPlayToEndTimeNotification, AVPlayerItemFailedToPlayToEndTimeNotification])
        [center addObserver:self selector:@selector(ended:) name:name object:_item];
    for (NSString *name in @[UIApplicationWillResignActiveNotification, UISceneWillDeactivateNotification,
                             UIWindowDidResignKeyNotification, NSProcessInfoPowerStateDidChangeNotification,
                             NSProcessInfoThermalStateDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification,
                             UIAccessibilityVideoAutoplayStatusDidChangeNotification, NSUserDefaultsDidChangeNotification])
        [center addObserver:self selector:@selector(checkSoon) name:name object:nil];
    [center addObserver:self selector:@selector(yieldCover) name:SGRExtraCoverClaimed object:nil];
    [center addObserver:self selector:@selector(yieldCover) name:SGPlayerTransitionNotification object:nil];
    __weak typeof(self) weak = self;
    SGRObserveVisibilityForKey(self.superview, &kVisibility, ^{ [weak checkSoon]; });
    [_player play];
}

- (void)dealloc {
    if (_item) {
        [self.layer removeObserver:self forKeyPath:@"readyForDisplay" context:&kReady];
        [_item removeObserver:self forKeyPath:@"status" context:&kStatus];
    }
}

- (NSTimeInterval)played {
    CMTime at = _player.currentTime;
    return CMTIME_IS_NUMERIC(at) ? CMTimeGetSeconds(at) : 0;
}

- (void)ended:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_ranOut = [note.name isEqual:AVPlayerItemDidPlayToEndTimeNotification];
        [self leaveOver:self->_ranOut ? SGRCrossfade : 0];
    });
}

- (void)yieldCover { [self leaveOver:0]; }

- (void)checkSoon {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_leaving && ![SGRMovingCover mayPlayIn:self.superview]) [self leaveOver:0];
    });
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &kReady && context != &kStatus) {
        [super observeValueForKeyPath:key ofObject:object change:change context:context];
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_leaving) return;
        if (self->_item.status == AVPlayerItemStatusFailed || ![SGRMovingCover mayPlayIn:self.superview]) {
            [self leaveOver:0];
        } else if (!self->_shown && ((AVPlayerLayer *)self.layer).readyForDisplay) {
            self->_shown = YES;
            [UIView animateWithDuration:SGRCrossfade delay:0 options:kFade animations:^{ self.alpha = 1; } completion:nil];
        }
    });
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window || _leaving) return;
    [_player pause];
    dispatch_async(dispatch_get_main_queue(), ^{ [self leaveOver:0]; });
}

- (void)leaveOver:(NSTimeInterval)duration {
    if (_leaving) return;
    _leaving = YES;
    [_player pause];
    SGRObserveVisibilityForKey(self.superview, &kVisibility, nil);
    [NSNotificationCenter.defaultCenter removeObserver:self];
    sg_playing = nil;
    [SGRExtraCovers() claim:self active:NO];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRMovingCoverDidEndNotification object:self];
    if (duration > 0 && self.window) {
        [UIView animateWithDuration:duration delay:0 options:kFade | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{ self.alpha = 0; } completion:^(BOOL finished) { [self removeFromSuperview]; }];
    } else [self removeFromSuperview];
}
@end
