#import <objc/runtime.h>

static inline void MSHookMessageEx(Class cls, SEL sel, IMP replacement, IMP *original) {
    Method method = class_getInstanceMethod(cls, sel);
    *original = method_getImplementation(method);
    class_replaceMethod(cls, sel, replacement, method_getTypeEncoding(method));
}
