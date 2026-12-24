#import "Core/SGViewTree.h"
#import "Core/SGLog.h"

static inline UIControl *SGFirstControlIn(UIView *source) {
    return (UIControl *)SGFirstView(source, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIControl.class];
    });
}

// UIKit can synthesize NotEnabled on a UIControl when concealment turns off touches.
// Its enabled flag remains authoritative then; a wrapper's own trait still applies.
static inline BOOL SGRSourceEnabled(UIView *source) {
    if (!source) return NO;
    UIControl *control = SGFirstControlIn(source);
    if (source != control && (source.accessibilityTraits & UIAccessibilityTraitNotEnabled)) return NO;
    if (!control) return YES;
    return control.enabled && (!control.userInteractionEnabled || !(control.accessibilityTraits & UIAccessibilityTraitNotEnabled));
}

static inline BOOL SGRFire(UIControl *control) {
    if (![control isKindOfClass:UIControl.class]) return NO;
    __block UIControlEvents registered = control.allControlEvents;
    [control enumerateEventHandlers:^(UIAction *action, id target, SEL selector, UIControlEvents events, BOOL *stop) {
        registered |= events;
    }];
    UIControlEvents fire = (registered & UIControlEventPrimaryActionTriggered) ? UIControlEventPrimaryActionTriggered
                         : (registered & UIControlEventTouchUpInside) ? UIControlEventTouchUpInside : 0;
    static NSMutableSet<NSString *> *logged;
    NSString *name = NSStringFromClass(control.class);
    if (SGLogFirst(&logged, name)) {
        SGLog(@"redesign kit: %@ fires %@ (events 0x%lx)", name, fire == UIControlEventPrimaryActionTriggered ? @"its primary action" : fire ? @"touch up inside" : @"nothing", (unsigned long)registered);
    }
    if (!fire) return NO;
    [control sendActionsForControlEvents:fire];
    return YES;
}

// Encore controls that use gesture recognizers respond through accessibility.
static inline BOOL SGRActivate(UIView *source) {
    if (!SGRSourceEnabled(source)) return NO;
    UIControl *control = SGFirstControlIn(source);
    if (control && SGRFire(control)) return YES;
    id target = control ?: source;
    static NSMutableSet<NSString *> *logged;
    NSString *name = NSStringFromClass([target class]);
    SGLogOnce(&logged, name, @"redesign kit: %@ fired through accessibility");
    [target accessibilityActivate];
    return YES;
}
