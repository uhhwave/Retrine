#import "SGPortInput.h"
#import <UIKit/UIGestureRecognizerSubclass.h>

@implementation SGPortObserver
- (instancetype)init {
    if (!(self = [super initWithTarget:nil action:NULL])) return nil;
    self.cancelsTouchesInView = self.delaysTouchesBegan = self.delaysTouchesEnded = NO;
    return self;
}
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.sample) return;
    for (UITouch *touch in touches) self.sample(touch, UITouchPhaseBegan);
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.sample) return;
    for (UITouch *touch in touches) self.sample(touch, UITouchPhaseMoved);
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.sample) for (UITouch *touch in touches) self.sample(touch, UITouchPhaseEnded);
    [self released:event];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.sample) for (UITouch *touch in touches) self.sample(touch, UITouchPhaseCancelled);
    [self released:event];
}
- (void)released:(UIEvent *)event {
    for (UITouch *touch in [event touchesForGestureRecognizer:self])
        if (touch.phase != UITouchPhaseCancelled && touch.phase != UITouchPhaseEnded) return;
    self.state = UIGestureRecognizerStateFailed;
}
@end

static const CFTimeInterval kSGPortEndedTouchMaxAge = 0.35;

@implementation SGPortContacts {
    id _finger[SGPortFingers];
    CGPoint _point[SGPortFingers], _start[SGPortFingers];
    CFTimeInterval _began[SGPortFingers], _last[SGPortFingers], _changed;
    float _phase[SGPortFingers], _speed[SGPortFingers];
    CGFloat _span;
    NSUInteger _downCount, _submitted;
}
- (void)update:(id)finger phase:(UITouchPhase)phase point:(CGPoint)point at:(CFTimeInterval)now {
    if (!finger) return;
    BOOL begin = phase == UITouchPhaseBegan;
    int existing = -1;
    for (int j = 0; j < SGPortFingers; j++) {
        if (_finger[j] == finger) { existing = j; break; }
    }
    int i = existing;
    if (begin && i < 0) {
        for (int j = 0; j < SGPortFingers; j++) {
            if (!_finger[j]) { i = j; break; }
        }
    }
    if (i < 0 || i >= SGPortFingers) return;
    if (begin) {
        if (existing < 0) _downCount++;
        _finger[i] = finger;
        _began[i] = now;
        _start[i] = point;
        _speed[i] = 0;
        _phase[i] = 1;
    } else if (phase == UITouchPhaseMoved) {
        if (now > _last[i]) _speed[i] = hypot(point.x-_point[i].x, point.y-_point[i].y)/(now-_last[i]);
        _phase[i] = 2;
    } else {
        _finger[i] = nil;
        _speed[i] = 0;
        _phase[i] = phase == UITouchPhaseEnded ? 3 : 0;
    }
    _point[i] = point;
    _last[i] = _changed = now;
    CGFloat dist = [self distance];
    if (dist <= 0) _span = 0;
    else if (phase != UITouchPhaseMoved || _span <= 0) _span = dist;
}
- (CGFloat)distance {
    NSInteger first = -1;
    for (int i=0; i<SGPortFingers; i++) if (_finger[i]) {
        if (first >= 0) return hypot(_point[first].x-_point[i].x, _point[first].y-_point[i].y);
        first = i;
    }
    return 0;
}
- (void)submitted { _submitted = _downCount; }
- (SGPortContactFrame)frameAt:(CFTimeInterval)now size:(CGSize)size {
    BOOL validSize = size.width > 0 && size.height > 0;
    CGFloat minDim = validSize ? MIN(size.width, size.height) : 0;
    CGFloat dist = [self distance];
    SGPortContactFrame frame = {.pinch = (_span > 0 && dist > 0) ? (float)(dist/_span) : 1.f,
                                .since = _changed ? MAX(0, now-_changed) : 10000,
                                .downCount = _downCount, .newDowns = _downCount-_submitted};
    for (int i=0; i<SGPortFingers; i++) {
        if (!_phase[i]) continue;
        if (!_finger[i] && _phase[i] == 3 && now - _last[i] > kSGPortEndedTouchMaxAge) {
            _phase[i] = 0;
            _speed[i] = 0;
            continue;
        }
        if (_finger[i]) frame.count++;
        float nx = validSize ? (float)(_point[i].x/size.width) : 0.f;
        float ny = validSize ? (float)(1-_point[i].y/size.height) : 0.f;
        float nspeed = minDim > 0 ? (float)(_speed[i]/minDim) : 0.f;
        float dx = validSize ? (float)((_point[i].x-_start[i].x)/size.width) : 0.f;
        float dy = validSize ? (float)((_start[i].y-_point[i].y)/size.height) : 0.f;
        frame.touches[i] = (simd_float4){nx, ny, _phase[i], nspeed};
        frame.times[i] = (simd_float4){(float)MAX(0, (_finger[i] ? now : _last[i])-_began[i]),
                                       _finger[i] ? 0.f : (float)MAX(0, now-_last[i]),
                                       dx, dy};
    }
    if (frame.count < 2) frame.pinch = 1.f;
    if (frame.count) frame.since = 0;
    return frame;
}
@end
