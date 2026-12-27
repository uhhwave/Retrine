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
    if (!app || ([app isKindOfClass:NSString.class] && [app hasSuffix:@".*"])) {
        NSString *team = CFBridgingRelease(SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.developer.team-identifier"), NULL));
        NSArray *groups = CFBridgingRelease(SecTaskCopyValueForEntitlement(task, CFSTR("keychain-access-groups"), NULL));
        NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
        NSString *group = SGUpdaterValidBundleID(team) && ![team containsString:@"."] && SGUpdaterValidBundleID(bundle) ?
            [team stringByAppendingFormat:@".%@", bundle] : nil;
        app = group && (!app || [group hasPrefix:[app substringToIndex:app.length - 1]]) &&
            [groups isKindOfClass:NSArray.class] && [groups containsObject:group] ? group : nil;
    }
    CFRelease(task);
    return SGUpdaterValidBundleID(app) && [app containsString:@"."] ? app : nil;
}
