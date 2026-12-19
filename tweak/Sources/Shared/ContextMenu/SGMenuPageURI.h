#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "Shared/WireGuard/SGWGABI.h"

static inline NSString *SGRPageURI(id owner, NSString *key) {
    SEL selector = NSSelectorFromString(key);
    if (!SGWGMethodMatches(class_getInstanceMethod(object_getClass(owner), selector), "@", @[])) return nil;
    id value = ((id (*)(id, SEL))objc_msgSend)(owner, selector);
    if ([value isKindOfClass:NSURL.class]) value = [value absoluteString];
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}
