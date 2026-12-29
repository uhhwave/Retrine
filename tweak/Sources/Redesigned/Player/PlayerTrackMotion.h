#import "Redesigned/Kit/SGRTokens.h"
#import "Shared/Player/PlayerState.h"

#define SGRKeyBarTrackDepth @"spotifyglass.redesign.nowPlayingBar.trackDepth"
#define SGRKeyPlayerTrackDepth @"spotifyglass.redesign.player.trackDepth"

NSString *SGRTrackQueueID(SPTPlayerTrack *track);
UIImage *SGRTrackVisiblePicture(UIImageView *host, SPTPlayerTrack *track);
BOOL SGRTrackWentBack(NSString *origin, SPTPlayerState *state);

typedef struct {
    CGFloat scale, alpha, blur;
} SGRTrackDepth;

SGRTrackDepth SGRTrackDrag(CGFloat progress, BOOL incoming);
SGRTrackDepth SGRTrackRestore(SGRTrackDepth depth, CGFloat phase);
SGRMotionTiming SGRTrackSettle(void);
CGFloat SGRTrackSpring(SGRMotionTiming timing, NSTimeInterval elapsed, CGFloat velocity);
void SGRTrackBlur(CALayer *layer, CGFloat radius);

@interface SGRTrackFace : NSObject
@property(nonatomic, readonly, weak) UIView *view;
- (instancetype)initWithView:(UIView *)view;
- (void)show:(SGRTrackDepth)depth shift:(CGFloat)x;
- (void)clear;
@end

static const NSTimeInterval SGRTrackHandoffSeconds = 3;

typedef struct { BOOL cover, text; } SGRTrackContent;

@interface SGRTrackChange : NSObject
@property(nonatomic, readonly) UIView *oldCover;
@property(nonatomic, readonly) UIView *oldText;
- (instancetype)initWithCover:(UIView *)cover metadata:(UIView *)metadata width:(CGFloat)width backwards:(BOOL)backwards
                  leavingCover:(UIView *)oldCover crossfadeLayer:(CALayer *)crossfadeLayer text:(UIView *)oldText
                    whileValid:(BOOL (^)(void))valid arriving:(SGRTrackContent (^)(void))arriving;
- (void)cancel;
@end

static inline void SGRTrackMotion(UIView *cover, UIView *metadata, BOOL fadeCover) {
    static __weak CALayer *lastCover, *lastMetadata;
    NSString *key = @"retrine.track";
    [lastCover removeAnimationForKey:key];
    [lastMetadata removeAnimationForKey:key];
    lastCover = lastMetadata = nil;
    if (!cover.window || metadata.window != cover.window || !UIView.areAnimationsEnabled || SGRReduceMotion()) return;
    CABasicAnimation *enter = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
    enter.additive = YES;
    enter.fromValue = @(SGRGrid);
    enter.toValue = @0;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0;
    fade.toValue = @1;
    CAAnimationGroup *motion = [CAAnimationGroup animation];
    motion.animations = @[enter, fade];
    motion.duration = SGRMotionToken(SGRMotionFade, SGRCurrentMotion()).duration;
    motion.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    lastCover = cover.layer;
    lastMetadata = metadata.layer;
    [lastMetadata addAnimation:motion forKey:key];
    if (!fadeCover) motion.animations = @[enter];
    [lastCover addAnimation:motion forKey:key];
}
