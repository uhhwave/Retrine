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
    for (UITouch *touch in touches) self.sample(touch, UITouchPhaseBegan);
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) self.sample(touch, UITouchPhaseMoved);
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) self.sample(touch, UITouchPhaseEnded);
    [self released:event];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) self.sample(touch, UITouchPhaseCancelled);
    [self released:event];
}
- (void)released:(UIEvent *)event {
    for (UITouch *touch in [event touchesForGestureRecognizer:self])
        if (touch.phase != UITouchPhaseCancelled && touch.phase != UITouchPhaseEnded) return;
    self.state = UIGestureRecognizerStateFailed;
}
@end

@implementation SGPortContacts {
    id _finger[SGPortFingers];
    CGPoint _point[SGPortFingers], _start[SGPortFingers];
    CFTimeInterval _began[SGPortFingers], _last[SGPortFingers], _changed;
    float _phase[SGPortFingers], _speed[SGPortFingers];
    CGFloat _span;
    NSUInteger _downCount, _submitted;
}
- (void)update:(id)finger phase:(UITouchPhase)phase point:(CGPoint)point at:(CFTimeInterval)now {
    BOOL begin = phase == UITouchPhaseBegan;
    int i = 0;
    while (i < SGPortFingers && _finger[i] != (begin ? nil : finger)) i++;
    if (i == SGPortFingers) return;
    if (begin) {
        _downCount++;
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
        _phase[i] = phase == UITouchPhaseEnded ? 3 : 0;
    }
    _point[i] = point;
    _last[i] = _changed = now;
    if (phase != UITouchPhaseMoved || !_span) _span = [self distance];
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
    SGPortContactFrame frame = {.pinch = _span > 0 ? [self distance]/_span : 1, .since = _changed ? now-_changed : 10000,
                                .downCount = _downCount, .newDowns = _downCount-_submitted};
    for (int i=0; i<SGPortFingers; i++) {
        if (!_phase[i]) continue;
        if (_finger[i]) frame.count++;
        frame.touches[i] = (simd_float4){_point[i].x/size.width,1-_point[i].y/size.height,_phase[i],_speed[i]/MIN(size.width,size.height)};
        frame.times[i] = (simd_float4){(_finger[i] ? now : _last[i])-_began[i],_finger[i] ? 0 : now-_last[i],
                                      (_point[i].x-_start[i].x)/size.width,(_start[i].y-_point[i].y)/size.height};
    }
    if (frame.count) frame.since = 0;
    return frame;
}
@end
