#import "Redesigned/Kit/SGRTokens.h"

// Each surface owns one pair of presentation animations. No snapshots or model-layer changes survive a handoff.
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
