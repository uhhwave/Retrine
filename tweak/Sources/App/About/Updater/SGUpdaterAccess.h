#import <Foundation/Foundation.h>
#import <Security/Security.h>

#if TARGET_OS_IPHONE
typedef struct __SecTask *SecTaskRef;
extern SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef);
extern CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef, CFStringRef, CFErrorRef *);
#endif

static inline BOOL SGUpdaterValidBundleID(NSString *value) {
    return [value isKindOfClass:NSString.class] &&
        [value rangeOfString:@"\\A[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)*\\z" options:NSRegularExpressionSearch].location != NSNotFound;
}

static inline NSString *SGUpdaterAccessGroup(void) {
    // The default access group can be shared with extensions.
    SecTaskRef task = SecTaskCreateFromSelf(NULL);
    if (!task) return nil;
    NSString *app = CFBridgingRelease(SecTaskCopyValueForEntitlement(task, CFSTR("application-identifier"), NULL));
    CFRelease(task);
    return SGUpdaterValidBundleID(app) && [app containsString:@"."] ? app : nil;
}
