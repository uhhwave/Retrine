#import "SGAccountScope.h"
#import "Shared/SpotifyMetadata/SGSpotifyCollection.h"
#import "Core/SGLog.h"
#import "Shared/WireGuard/SGWGABI.h"
#import <CommonCrypto/CommonDigest.h>
#import <objc/message.h>

NSNotificationName const SGAccountDidChange = @"SGAccountDidChange";
static SGAccountScope *active;
static __weak id sessionOwner, directoryOwner;
static NSString *sessionKey, *directoryKey;
static BOOL requiresNewSession;
static char lifetimeKey;

@interface SGAccountScope (Lifetime)
+ (void)ownerReleased;
@end
@interface SGAccountLifetime : NSObject
@end
@implementation SGAccountLifetime
- (void)dealloc {
    [SGAccountScope ownerReleased];
}
@end

static NSString *accountKey(NSString *name) {
    if (![name isKindOfClass:NSString.class] || !name.length) return nil;
    NSData *bytes = [[@"retrine.artistProfile.v1:" stringByAppendingString:name] dataUsingEncoding:NSUTF8StringEncoding];
    if (!bytes || bytes.length > UINT32_MAX) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes, (CC_LONG)bytes.length, digest);
    NSMutableString *hex = [NSMutableString string];
    for (NSUInteger i = 0; i < sizeof(digest); i++) [hex appendFormat:@"%02x", digest[i]];
    return hex.copy;
}

@implementation SGAccountScope
+ (instancetype)current {
    @synchronized (self) {
        return sessionOwner && (!directoryKey || directoryOwner) ? active : nil;
    }
}

+ (void)ownerReleased {
    @synchronized (self) {
        if (sessionOwner && (!directoryKey || directoryOwner)) return;
        if (!directoryOwner) directoryKey = nil;
        requiresNewSession = YES;
        if (!active) return;
        active = nil;
    }
    dispatch_async(dispatch_get_main_queue(), ^{ [self changed:nil]; });
}

+ (void)update:(id)owner session:(BOOL)session opening:(BOOL)opening username:(NSString *)name {
    if (!owner) return;
    NSString *key = accountKey(name);
    @synchronized (self) {
        if (!opening && owner != sessionOwner) return;
        if (opening && !objc_getAssociatedObject(owner, &lifetimeKey))
            objc_setAssociatedObject(owner, &lifetimeKey, [SGAccountLifetime new], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        BOOL newSession = session && opening && sessionOwner != owner;
        if (session) {
            if (newSession) requiresNewSession = NO;
            sessionOwner = owner;
            sessionKey = key;
        } else {
            directoryOwner = owner;
            directoryKey = key ?: @"";
        }
        // A directory corroborates authentication; it cannot grant it or revive a conflicted session.
        if (directoryKey && sessionKey && (!directoryOwner || ![directoryKey isEqual:sessionKey])) requiresNewSession = YES;
        key = sessionOwner && !requiresNewSession ? sessionKey : nil;
        if ((!newSession && [active.key isEqual:key]) || (!active && !key)) return;
        active = key ? [SGAccountScope new] : nil;
        if (active) active->_key = key;
    }
    [self changed:key];
}

+ (void)close:(id)owner {
    @synchronized (self) {
        if (!owner || (sessionOwner != owner && directoryOwner != owner)) return;
        if (owner == directoryOwner) {
            directoryOwner = nil;
            directoryKey = nil;
        }
        sessionOwner = nil;
        sessionKey = nil;
        if (!active) return;
        active = nil;
    }
    [self changed:nil];
}

+ (void)changed:(NSString *)key {
    SGLog(@"artist profiles: canonicalUsername %@", key ? [@"captured " stringByAppendingString:[key substringToIndex:8]] : @"cleared");
    dispatch_block_t notify = ^{ [NSNotificationCenter.defaultCenter postNotificationName:SGAccountDidChange object:nil]; };
    if (NSThread.isMainThread) notify();
    else dispatch_async(dispatch_get_main_queue(), notify);
}
@end

@implementation SGAccountScope (Collection)
- (NSData *)artistPageRequestAfter:(NSString *)cursor limit:(NSUInteger)limit {
    id session;
    @synchronized (SGAccountScope.class) {
        if (active != self) return nil;
        session = sessionOwner;
    }
    NSString *name = ((id (*)(id, SEL))objc_msgSend)(session, NSSelectorFromString(@"canonicalUsername"));
    if (self != SGAccountScope.current || ![accountKey(name) isEqual:self.key]) return nil;
    NSMutableArray *fields = [NSMutableArray arrayWithObjects:SGPBString(1, name), SGPBString(2, @"artist"), SGPBVarint(4, limit), nil];
    if (cursor.length) [fields addObject:SGPBString(3, cursor)];
    return SGPBSerialize(fields);
}
@end

static void opened(id session) {
    id name = ((id (*)(id, SEL))objc_msgSend)(session, NSSelectorFromString(@"canonicalUsername"));
    [SGAccountScope update:session session:YES opening:YES username:name];
}

%hook SPTAuthSessionImplementation
// Non-trivial unique_ptr values are passed indirectly on arm64. Forward their addresses untouched.
- (id)initWithSession:(void *)s productState:(id)p accesspointHandler:(void *)a credentialsStorage:(void *)c coreThreadScheduler:(id)t {
    id result = %orig;
    opened(result);
    return result;
}
- (id)initWithSession:(void *)s accesspointHandler:(void *)a credentialsStorage:(void *)c coreThreadScheduler:(id)t {
    id result = %orig;
    opened(result);
    return result;
}
- (id)initWithAuthenticatedSession:(void *)s minimalSession:(void *)m productState:(id)p productStateSetup:(void *)setup credentialsStorage:(void *)c coreThreadScheduler:(id)t {
    id result = %orig;
    opened(result);
    return result;
}
- (id)canonicalUsername {
    id name = %orig;
    [SGAccountScope update:self session:YES opening:NO username:name];
    return name;
}
- (void)logout {
    [SGAccountScope close:self];
    %orig;
}
- (void)logoutWithReason:(NSInteger)reason {
    [SGAccountScope close:self];
    %orig;
}
- (void)callSessionDidLogoutOnDelegateWithReason:(NSInteger)reason {
    [SGAccountScope close:self];
    %orig;
}
- (void)destroy {
    [SGAccountScope close:self];
    %orig;
}
%end

%hook SPTUserDirectoryManager
- (id)initWithCanonicalUsername:(id)name cachePath:(id)cache settingsPath:(id)settings {
    id result = %orig;
    [SGAccountScope update:result session:NO opening:YES username:name];
    return result;
}
- (void)invalidate {
    [SGAccountScope close:self];
    %orig;
}
%end

static NSString *uniquePointer(NSString *space, NSString *type) {
    return [NSString stringWithFormat:@"{unique_ptr<spotify::%@::%@, std::default_delete<spotify::%@::%@>>={?=^{%@}}}", space, type, space, type, type];
}

static BOOL matches(Class cls, NSString *selector, const char *result, NSArray *arguments) {
    BOOL ok = SGWGMethodMatches(class_getInstanceMethod(cls, NSSelectorFromString(selector)), result, arguments);
    if (!ok) SGLog(@"artist profiles: account hooks disabled, ABI mismatch %@", selector);
    return ok;
}

%ctor {
    @autoreleasepool {
        Class auth = NSClassFromString(@"SPTAuthSessionImplementation"), directory = NSClassFromString(@"SPTUserDirectoryManager");
        NSString *space = @"connectivity::auth";
        NSString *session = uniquePointer(space, @"Session"), *storage = uniquePointer(space, @"CredentialsStorage");
        NSString *handler = @"^{ApHandler=^^?}";
        if (!matches(auth, @"initWithSession:productState:accesspointHandler:credentialsStorage:coreThreadScheduler:", "@", @[session, @"@", handler, storage, @"@"]) ||
            !matches(auth, @"initWithSession:accesspointHandler:credentialsStorage:coreThreadScheduler:", "@", @[session, handler, storage, @"@"]) ||
            !matches(auth, @"initWithAuthenticatedSession:minimalSession:productState:productStateSetup:credentialsStorage:coreThreadScheduler:", "@",
                     @[uniquePointer(@"authenticated_sessions", @"AuthenticatedSession"), uniquePointer(space, @"MinimalSession"), @"@", uniquePointer(@"connectivity", @"ProductStateSetup"), storage, @"@"]) ||
            !matches(auth, @"canonicalUsername", "@", @[]) || !matches(auth, @"logout", "v", @[]) ||
            !matches(auth, @"logoutWithReason:", "v", @[@"q"]) ||
            !matches(auth, @"callSessionDidLogoutOnDelegateWithReason:", "v", @[@"q"]) ||
            !matches(auth, @"destroy", "v", @[]) ||
            !matches(directory, @"initWithCanonicalUsername:cachePath:settingsPath:", "@", @[@"@", @"@", @"@"]) ||
            !matches(directory, @"invalidate", "v", @[])) return;
        %init;
        SGLog(@"artist profiles: account session and directory hooks installed");
    }
}
