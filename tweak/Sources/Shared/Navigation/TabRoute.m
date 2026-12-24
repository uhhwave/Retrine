// Passing a tap on to one of the items of Spotify's tab bar row, hidden or not.
#import "TabItems.h"
#import <objc/message.h>
#import <objc/runtime.h>

// NavigationUI_TabBarImpl's TabBarItemElementUI answers a tap recognizer (-handleTap), so the tap is
// replayed through the recognizer's own target-action pairs, the same call a real touch ends in.
@interface SGTargetLayout : NSObject
@property Ivar target;
@property ptrdiff_t actionOffset;
@end
@implementation SGTargetLayout
@end

static SGTargetLayout *layoutOfPair(id pair) {
    static char key;
    Class cls = object_getClass(pair);
    SGTargetLayout *layout = objc_getAssociatedObject(cls, &key);
    if (!layout) {
        layout = [SGTargetLayout new];
        Ivar target = class_getInstanceVariable(cls, "_target"), action = class_getInstanceVariable(cls, "_action");
        const char *t = target ? ivar_getTypeEncoding(target) : NULL, *a = action ? ivar_getTypeEncoding(action) : NULL;
        if (t && *t == '@' && a && !strcmp(a, @encode(SEL)) && SGIvarFitsWord(pair, action)) {
            layout.target = target;
            layout.actionOffset = ivar_getOffset(action);
        }
        objc_setAssociatedObject(cls, &key, layout, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return layout;
}

static BOOL navigationTarget(id target, SEL action) {
    if (!target || action != NSSelectorFromString(@"handleTap")) return NO;
    static char key;
    Class cls = object_getClass(target);
    NSNumber *valid = objc_getAssociatedObject(cls, &key);
    if (!valid) {
        NSString *name = @(class_getName(cls));
        Method method = class_getInstanceMethod(cls, action);
        char result[2] = {};
        if (method) method_getReturnType(method, result, sizeof(result));
        valid = @([name hasPrefix:@"_TtC23NavigationUI_TabBarImpl"] && [name hasSuffix:@"19TabBarItemElementUI"] &&
                  result[0] == 'v' && method_getNumberOfArguments(method) == 2);
        objc_setAssociatedObject(cls, &key, valid, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return valid.boolValue;
}

static BOOL routeAtView(UIView *view, BOOL send) {
    static Ivar targetsIvar;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Ivar field = class_getInstanceVariable(UIGestureRecognizer.class, "_targets");
        const char *type = field ? ivar_getTypeEncoding(field) : NULL;
        if (type && *type == '@') targetsIvar = field;
    });
    for (UITapGestureRecognizer *recognizer in view.gestureRecognizers) {
        if (!targetsIvar || ![recognizer isKindOfClass:UITapGestureRecognizer.class] || !recognizer.enabled ||
            recognizer.numberOfTapsRequired != 1 || recognizer.numberOfTouchesRequired != 1) continue;
        id pairs = object_getIvar(recognizer, targetsIvar);
        if (![pairs isKindOfClass:NSArray.class]) continue;
        for (id pair in pairs) {
            SGTargetLayout *layout = layoutOfPair(pair);
            if (!layout.target) continue;
            id target = object_getIvar(pair, layout.target);
            SEL action;
            memcpy(&action, (char *)(__bridge void *)pair + layout.actionOffset, sizeof(action));
            if (!navigationTarget(target, action)) continue;
            if (send) ((void (*)(id, SEL))objc_msgSend)(target, action);
            return YES;
        }
    }
    UIControl *control = (UIControl *)view;
    if (![control isKindOfClass:UIControl.class] || !control.enabled || !(control.allControlEvents & UIControlEventTouchUpInside)) return NO;
    if (send) [control sendActionsForControlEvents:UIControlEventTouchUpInside];
    return YES;
}

BOOL SGTabRouteTap(UIView *item, BOOL send) {
    // A steady layout checks only the last routing view, not every descendant of every tab.
    static NSMapTable<UIView *, UIView *> *hosts;
    if (!hosts) hosts = [NSMapTable weakToWeakObjectsMapTable];
    UIView *host = [hosts objectForKey:item];
    if (host && [host isDescendantOfView:item] && routeAtView(host, send)) return YES;
    // While on the stock row, recognizers can become available on an existing view.
    // Rediscover descendants only when a child isn't in the last unsuccessful search.
    static char missingKey;
    NSHashTable<UIView *> *known = objc_getAssociatedObject(item, &missingKey);
    if (known) {
        BOOL changed = NO;
        for (UIView *v in known) {
            if (![v isDescendantOfView:item]) continue;
            if (routeAtView(v, send)) {
                [hosts setObject:v forKey:item];
                objc_setAssociatedObject(item, &missingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                return YES;
            }
            for (UIView *child in v.subviews) if (![known containsObject:child]) { changed = YES; break; }
        }
        if (!changed) return NO;
    }
    __block UIView *found = nil;
    known = [NSHashTable weakObjectsHashTable];
    SGForEachView(item, ^(UIView *v) {
        [known addObject:v];
        if (!found && v != host && routeAtView(v, send)) found = v;
    });
    objc_setAssociatedObject(item, &missingKey, found ? nil : known, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (found) [hosts setObject:found forKey:item];
    else [hosts removeObjectForKey:item];
    return found != nil;
}
