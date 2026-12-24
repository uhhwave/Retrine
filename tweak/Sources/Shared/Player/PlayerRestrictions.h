#import <Foundation/Foundation.h>
#import <objc/message.h>

static inline BOOL SGPlayerRestricted(id state, NSString *name) {
    if (![state respondsToSelector:NSSelectorFromString(@"restrictions")]) return NO;
    id restrictions = [state valueForKey:@"restrictions"];
    SEL selector = NSSelectorFromString(name);
    if (![restrictions respondsToSelector:selector]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(restrictions, selector);
}
