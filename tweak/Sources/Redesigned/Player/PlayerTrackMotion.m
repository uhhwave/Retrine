#import "PlayerTrackMotion.h"
#import "Core/SGViewTree.h"
#import "Shared/SGMediaClock.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"

NSString *SGRTrackQueueID(SPTPlayerTrack *track) {
    return SGTrackUID(track) ?: [track.URI description];
}

UIImage *SGRTrackVisiblePicture(UIImageView *host, SPTPlayerTrack *track) {
    for (UIImageView *part in host.subviews) {
        if ([part conformsToProtocol:@protocol(SGAlbumCoverPresentation)] && !part.hidden && part.alpha > 0)
            return SGAlbumCoverShowsSelection(host, SGURIString(track.URI), SGTrackAlbumURI(track)) ? part.image : nil;
    }
    return host.image;
}

BOOL SGRTrackWentBack(NSString *origin, SPTPlayerState *state) {
    id next = state.future.firstObject;
    return [next isKindOfClass:NSClassFromString(@"SPTPlayerTrack")] && [origin isEqual:SGRTrackQueueID(next)];
}

static CGFloat unit(CGFloat value) { return MIN(1, MAX(0, value)); }

SGRTrackDepth SGRTrackDrag(CGFloat progress, BOOL incoming) {
    CGFloat p = unit(fabs(progress));
    if (!incoming) return (SGRTrackDepth){1 - .18*p, 1 - MIN(p, .6), 3*p};
    CGFloat q = unit(p / .9);
    return (SGRTrackDepth){.8 + .08*q, unit(2.2*(q - .06)), 5 - 3*q};
}

SGRTrackDepth SGRTrackRestore(SGRTrackDepth depth, CGFloat phase) {
    CGFloat remaining = 1 - phase;
    return (SGRTrackDepth){1 + (depth.scale-1)*remaining, unit(1 + (depth.alpha-1)*remaining), MAX(0, depth.blur*remaining)};
}

SGRMotionTiming SGRTrackSettle(void) {
    return SGRTimingFor(SGRCurrentMotion(), .45, .85);
}

// Sample the damped step on the pager's clock. Velocity is in remaining distances per second.
CGFloat SGRTrackSpring(SGRMotionTiming timing, NSTimeInterval elapsed, CGFloat velocity) {
    if (elapsed >= timing.duration) return 1;
    if (elapsed <= 0) return 0;
    const CGFloat maxVelocity = 30;
    velocity = MIN(maxVelocity, MAX(-maxVelocity, velocity));
    CGFloat decay = 2 * M_PI / timing.duration;
    CGFloat frequency = decay * sqrt(1 / (timing.damping * timing.damping) - 1);
    CGFloat wave = frequency ? sin(frequency * elapsed) / frequency : elapsed;
    return 1 - exp(-decay * elapsed) * (cos(frequency * elapsed) + (decay - velocity) * wave);
}

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

void SGRTrackBlur(CALayer *layer, CGFloat radius) {
    if (!layer) return;
    if (radius <= 0) {
        layer.filters = nil;
        return;
    }
    if (!layer.filters.count) {
        CAFilter *blur = [NSClassFromString(@"CAFilter") filterWithType:@"gaussianBlur"];
        if (!blur) return;
        layer.filters = @[blur];
    }
    [layer setValue:@(radius) forKeyPath:@"filters.gaussianBlur.inputRadius"];
}

// The pager and layout passes must keep seeing the unscaled native geometry.
@implementation SGRTrackFace {
    id _blur;
    CATransform3D _transform;
    CGFloat _opacity;
}
- (instancetype)initWithView:(UIView *)view {
    if ((self = [super init])) _view = view;
    return self;
}
- (void)show:(SGRTrackDepth)depth shift:(CGFloat)x {
    CALayer *layer = _view.layer;
    if (!layer) return;
    if (!layer.filters.count || (_blur && layer.filters.firstObject == _blur)) {
        SGRTrackBlur(layer, depth.blur);
        _blur = layer.filters.firstObject;
    }
    CATransform3D transform = CATransform3DScale(CATransform3DMakeTranslation(x, 0, 0), depth.scale, depth.scale, 1);
    CGFloat opacity = depth.alpha * layer.opacity;
    if (CATransform3DEqualToTransform(_transform, transform) && opacity == _opacity) return;
    _transform = transform;
    _opacity = opacity;
    CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"transform"];
    move.additive = YES;
    move.fromValue = move.toValue = [NSValue valueWithCATransform3D:transform];
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = fade.toValue = @(opacity);
    CAAnimationGroup *pose = [CAAnimationGroup animation];
    pose.animations = @[move, fade];
    pose.duration = move.duration = fade.duration = 1;
    pose.fillMode = kCAFillModeBoth;
    pose.repeatCount = HUGE_VALF;
    [layer addAnimation:pose forKey:@"retrine.depth"];
}
- (void)clear {
    CALayer *layer = _view.layer;
    [layer removeAnimationForKey:@"retrine.depth"];
    if (_blur && layer.filters.count == 1 && layer.filters.firstObject == _blur) layer.filters = nil;
    _blur = nil;
}
@end

static BOOL ready(UIView *cover, UIView *metadata) {
    return cover.window && metadata.window == cover.window && SGShownUnder(cover, nil) && SGShownUnder(metadata, nil) &&
        cover.alpha >= .01 && metadata.alpha >= .01 &&
        !CGRectIsEmpty(cover.bounds) && !CGRectIsEmpty(metadata.bounds) && UIView.areAnimationsEnabled && !SGRReduceMotion();
}

@implementation SGRTrackChange {
    SGRTrackFace *_cover, *_text;
    CGFloat _width;
    BOOL (^_valid)(void);
    SGRTrackContent (^_arriving)(void);
    CALayer *_crossfadeLayer;
    NSTimeInterval _coverWait;
    CFTimeInterval _start;
    CADisplayLink *_link;
    SGRMotionMode _mode;
}

- (instancetype)initWithCover:(UIView *)cover metadata:(UIView *)metadata width:(CGFloat)width backwards:(BOOL)backwards
                  leavingCover:(UIView *)oldCover crossfadeLayer:(CALayer *)crossfadeLayer text:(UIView *)oldText
                    whileValid:(BOOL (^)(void))valid arriving:(SGRTrackContent (^)(void))arriving {
    if (!(self = [super init]) || width <= 0 || !oldCover || !oldText || !ready(cover, metadata) || !valid()) return nil;
    _oldCover = oldCover;
    _crossfadeLayer = crossfadeLayer;
    _oldText = oldText;
    _oldCover.userInteractionEnabled = _oldText.userInteractionEnabled = NO;
    _oldCover.accessibilityElementsHidden = _oldText.accessibilityElementsHidden = YES;
    _mode = SGRCurrentMotion();
    _valid = [valid copy];
    _arriving = [arriving copy];
    _width = (backwards != (metadata.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)) ? -width : width;
    _cover = [[SGRTrackFace alloc] initWithView:cover];
    _text = [[SGRTrackFace alloc] initWithView:metadata];
    _oldCover.frame = cover.frame;
    _oldText.frame = metadata.frame;
    [cover.superview insertSubview:_oldCover aboveSubview:cover];
    [metadata.superview insertSubview:_oldText aboveSubview:metadata];
    _start = SG_MEDIA_CLOCK();
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(sample)];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [self sample];
    return self;
}

- (void)cancel {
    [_link invalidate];
    _link = nil;
    _valid = nil;
    _arriving = nil;
    [_cover clear];
    [_text clear];
    [_oldCover removeFromSuperview];
    [_oldText removeFromSuperview];
    _oldCover = _oldText = nil;
    _crossfadeLayer = nil;
    _cover = _text = nil;
}

static CGFloat ease(CGFloat t) {
    CGFloat p = unit(t);
    return p * p * (3 - 2*p);
}

- (void)sample {
    NSTimeInterval elapsed = SG_MEDIA_CLOCK() - _start;
    NSTimeInterval t = elapsed / SGRTimingFor(_mode, 1, 0).duration;
    const NSTimeInterval growDelay = .47, springSeconds = .60;
    if (!_valid || !_valid() || !ready(_cover.view, _text.view) ||
        _oldCover.superview != _cover.view.superview || _oldText.superview != _text.view.superview) {
        [self cancel];
        return;
    }
    SGRTrackContent content = _arriving();
    const NSTimeInterval entrance = .25, fadeDuration = .23;
    if (!content.cover) _coverWait = t;
    CGFloat mix = ease((t - MAX(entrance, _coverWait)) / fadeDuration);
    BOOL fading = _crossfadeLayer && content.cover && mix < 1;
    if (!fading && (elapsed >= SGRTrackHandoffSeconds || (t >= growDelay + springSeconds && content.cover && content.text))) {
        [self cancel];
        return;
    }
    const CGFloat shrink = .20, radius = 6;
    CGFloat out = ease(t / .30), move = ease((t - .11) / .30), fade = ease((t - .19) / fadeDuration);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (UIView *copy in _crossfadeLayer ? @[_oldText] : @[_oldCover, _oldText]) {
        copy.transform = CGAffineTransformMake(1-shrink*out, 0, 0, 1-shrink*out, -.62*_width*move, 0);
        copy.alpha = 1 - fade;
        SGRTrackBlur(copy.layer, radius*out);
    }
    SGRMotionTiming spring = {springSeconds, 1};
    CGFloat slide = SGRTrackSpring(spring, t - entrance, 0);
    spring.damping = SGRTimingFor(_mode, springSeconds, .72).damping;
    CGFloat grow = SGRTrackSpring(spring, t - growDelay, 0);
    SGRTrackDepth depth = {1 - shrink*(1-grow), ease((t - entrance) / fadeDuration), radius*(1-ease((t - .40) / .42))};
    CGFloat shift = .55*_width*(1-slide);
    SGRTrackDepth waiting = {depth.scale, 0, depth.blur};
    if (_crossfadeLayer) {
        // Keep the old image over the slot until the replacement is ready. Blur inside, not on, the clip.
        _oldCover.alpha = 1 - mix;
        SGRTrackBlur(_crossfadeLayer, radius * mix);
        [_cover show:(SGRTrackDepth){1, mix, 0} shift:0];
    } else [_cover show:content.cover ? depth : waiting shift:shift];
    [_text show:content.text ? depth : waiting shift:shift];
    [CATransaction commit];
}
@end
