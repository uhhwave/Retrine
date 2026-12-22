#import <objc/runtime.h>

static id noCommandQueue(id device, SEL selector) { return nil; }

static void withMetalMethod(SEL selector, IMP replacement, dispatch_block_t exercise) {
    Method method = class_getInstanceMethod(object_getClass(MTLCreateSystemDefaultDevice()), selector);
    IMP original = method_setImplementation(method, replacement);
    @try { exercise(); }
    @finally { method_setImplementation(method, original); }
}

static void withoutCommandQueue(dispatch_block_t exercise) {
    withMetalMethod(@selector(newCommandQueue), (IMP)noCommandQueue, exercise);
}

static inline void withLibraryError(MTLLibraryError code, dispatch_block_t exercise) {
    IMP failure = imp_implementationWithBlock(^id(id device, NSString *source, MTLCompileOptions *options, NSError **error) {
        if (error) *error = [NSError errorWithDomain:MTLLibraryErrorDomain code:code userInfo:nil];
        return nil;
    });
    @try { withMetalMethod(@selector(newLibraryWithSource:options:error:), failure, exercise); }
    @finally { imp_removeBlock(failure); }
}
