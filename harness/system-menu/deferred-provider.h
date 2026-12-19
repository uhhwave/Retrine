typedef void (^MenuProvider)(void (^)(NSArray<UIMenuElement *> *));

// Capture UIKit's provider boundary; the provider and row lifecycle remain production code.
static MenuProvider deferredProvider(SGRMenuSession *session) {
    Method factory = class_getClassMethod(UIDeferredMenuElement.class, @selector(elementWithUncachedProvider:));
    IMP original = method_getImplementation(factory);
    __block MenuProvider provider;
    IMP replacement = imp_implementationWithBlock(^id(id cls, MenuProvider supplied) {
        provider = [supplied copy];
        return ((id (*)(id, SEL, id))original)(cls, @selector(elementWithUncachedProvider:), supplied);
    });
    method_setImplementation(factory, replacement);
    [session deferredRows];
    method_setImplementation(factory, original);
    imp_removeBlock(replacement);
    if (!provider) HARNESS_FAIL(@"Missing deferred row provider");
    return provider;
}
