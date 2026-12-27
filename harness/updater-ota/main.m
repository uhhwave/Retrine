#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import <Network/Network.h>
#import "../harness-fail.h"
#define SecTaskCreateFromSelf fixtureTask
#define SecTaskCopyValueForEntitlement fixtureEntitlement
#import "App/About/Updater/SGUpdaterAccess.h"
#undef SecTaskCopyValueForEntitlement
#undef SecTaskCreateFromSelf

@interface OTAFixtureBundle : NSBundle
@end
@implementation OTAFixtureBundle
+ (NSBundle *)mainBundle { return [self new]; }
- (NSString *)bundleIdentifier { return @"net.example.app"; }
@end

static NSString *entitlement;
static NSData *stored;

SecTaskRef fixtureTask(CFAllocatorRef allocator) {
    return (SecTaskRef)CFRetain(kCFBooleanTrue);
}

CFTypeRef fixtureEntitlement(SecTaskRef task, CFStringRef name, CFErrorRef *error) {
    if (!CFEqual(name, CFSTR("application-identifier"))) {
        HARNESS_CHECK(CFEqual(name, CFSTR("com.apple.developer.team-identifier")) || CFEqual(name, CFSTR("keychain-access-groups")));
        return NULL;
    }
    return CFBridgingRetain(entitlement);
}

static void checkScope(CFDictionaryRef attributes) {
    NSDictionary *query = (__bridge NSDictionary *)attributes;
    HARNESS_CHECK(entitlement);
    HARNESS_CHECK([query[(__bridge id)kSecAttrAccessGroup] isEqual:@"TEAM012345.net.example.app"]);
    HARNESS_CHECK([query[(__bridge id)kSecAttrSynchronizable] isEqual:@NO]);
}

static OSStatus lookup(CFDictionaryRef query, CFTypeRef *out) {
    checkScope(query);
    if (!stored) return errSecItemNotFound;
    *out = CFBridgingRetain(stored);
    return errSecSuccess;
}

static OSStatus save(CFDictionaryRef query, CFDictionaryRef values, BOOL inserting) {
    checkScope(query);
    if (inserting && stored) return errSecDuplicateItem;
    if (!inserting && !stored) return errSecItemNotFound;
    NSDictionary *data = (__bridge NSDictionary *)values;
    HARNESS_CHECK([data[(__bridge id)kSecAttrAccessible] isEqual:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly]);
    stored = data[(__bridge id)kSecValueData];
    return errSecSuccess;
}

#define NSBundle OTAFixtureBundle
#define SecItemCopyMatching lookup
#define SecItemAdd(attributes, out) save(attributes, attributes, YES)
#define SecItemUpdate(query, values) save(query, values, NO)
#import "App/About/Updater/SGUpdaterOTA.m"
#undef SecItemUpdate
#undef SecItemAdd
#undef SecItemCopyMatching
#undef NSBundle

void SGPresentDark(UIViewController *controller) { HARNESS_FAIL(@"Unexpected presentation"); }

static NSDictionary *plist(NSData *data) {
    HARNESS_CHECK(data.length);
    return [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil];
}

static void checkCredentials(void) {
    HARNESS_CHECK(!credentials(YES));
    entitlement = @"TEAM012345.net.example.app";
    NSDictionary *created = credentials(YES);
    HARNESS_CHECK(created && [credentials(NO) isEqual:created]);
    entitlement = nil;
    HARNESS_CHECK(!credentials(NO));
    entitlement = @"TEAM012345.net.example.app";
    NSMutableDictionary *expired = [plist(stored) mutableCopy];
    expired[@"expires"] = NSDate.distantPast;
    stored = [NSPropertyListSerialization dataWithPropertyList:expired format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    HARNESS_CHECK(stored);
    NSDictionary *renewed = credentials(YES);
    HARNESS_CHECK(renewed && ![renewed[@"root"] isEqual:created[@"root"]] && [credentials(NO) isEqual:renewed]);
    stored = nil;
}

static sec_identity_t testCertificate(void) {
    NSDictionary *pair = issue();
    HARNESS_CHECK(pair && !trustedIdentity(pair));
    HARNESS_CHECK(![pair[@"root"] isEqual:issue()[@"root"]]);
    NSDictionary *payload = [plist(profile(pair))[@"PayloadContent"] firstObject];
    HARNESS_CHECK([payload[@"PayloadType"] isEqual:@"com.apple.security.root"]);
    HARNESS_CHECK([payload[@"PayloadContent"] isKindOfClass:NSData.class]);
    id anchor = CFBridgingRelease(SecCertificateCreateWithData(NULL, (__bridge CFDataRef)payload[@"PayloadContent"]));
    id leaf = CFBridgingRelease(SecCertificateCreateWithData(NULL, (__bridge CFDataRef)pair[@"leaf"]));
    HARNESS_CHECK(anchor && leaf);
    for (NSString *address in @[@"127.0.0.1", @"127.0.0.2"]) {
        id policy = CFBridgingRelease(SecPolicyCreateSSL(true, (__bridge CFStringRef)address));
        SecTrustRef trust = NULL;
        HARNESS_CHECK(!SecTrustCreateWithCertificates((__bridge CFTypeRef)leaf, (__bridge SecPolicyRef)policy, &trust));
        HARNESS_CHECK(!SecTrustSetNetworkFetchAllowed(trust, false));
        HARNESS_CHECK(!SecTrustSetAnchorCertificates(trust, (__bridge CFArrayRef)@[anchor]));
        HARNESS_CHECK(SecTrustEvaluateWithError(trust, NULL) == [address isEqual:@"127.0.0.1"]);
        CFRelease(trust);
    }
    id key = CFBridgingRelease(SecKeyCreateWithData((__bridge CFDataRef)pair[@"key"], (__bridge CFDictionaryRef)keyAttributes(), NULL));
    HARNESS_CHECK(key);
    id identity = CFBridgingRelease(SecIdentityCreate(NULL, (__bridge SecCertificateRef)leaf, (__bridge SecKeyRef)key));
    HARNESS_CHECK(identity);
    return sec_identity_create((__bridge SecIdentityRef)identity);
}

static NSString *headers(SGOTAResponse *response) {
    HARNESS_CHECK(response.header.length);
    return [[NSString alloc] initWithData:response.header encoding:NSASCIIStringEncoding];
}

static void checkRoutes(SGOTARoutes *routes, NSURL *install) {
    NSURLComponents *link = [NSURLComponents componentsWithURL:install resolvingAgainstBaseURL:NO];
    HARNESS_CHECK([link.scheme isEqual:@"itms-services"]);
    HARNESS_CHECK(link.queryItems.count >= 2);
    HARNESS_CHECK([link.queryItems[0].name isEqual:@"action"] && [link.queryItems[0].value isEqual:@"download-manifest"]);
    HARNESS_CHECK([link.queryItems[1].name isEqual:@"url"] && link.queryItems[1].value.length);
    NSURL *manifest = [NSURL URLWithString:link.queryItems[1].value];
    HARNESS_CHECK([manifest.scheme isEqual:@"https"] && [manifest.host isEqual:@"127.0.0.1"] && manifest.port.intValue);
    SGOTAResponse *response = [routes response:[NSString stringWithFormat:@"GET %@ HTTP/1.1\r\n\r\n", manifest.path]];
    NSDictionary *item = [plist(response.body)[@"items"] firstObject];
    NSDictionary *meta = item[@"metadata"];
    HARNESS_CHECK([meta[@"bundle-identifier"] isEqual:@"net.example.user"] && [meta[@"bundle-version"] isEqual:@"712"]);
    HARNESS_CHECK([meta[@"title"] isEqual:@"A & B"]);
    NSDictionary *asset = [item[@"assets"] firstObject];
    HARNESS_CHECK([asset[@"kind"] isEqual:@"software-package"] && [asset[@"url"] isKindOfClass:NSString.class]);
    NSURL *ipa = [NSURL URLWithString:asset[@"url"]];
    HARNESS_CHECK([ipa.scheme isEqual:@"https"] && [ipa.host isEqual:@"127.0.0.1"] && [ipa.port isEqual:manifest.port]);
    HARNESS_CHECK(![routes response:@"GET /signed.ipa HTTP/1.1\r\n\r\n"]);
    HARNESS_CHECK((![routes response:[NSString stringWithFormat:@"POST %@ HTTP/1.1\r\n\r\n", ipa.path]]));
    response = [routes response:[NSString stringWithFormat:@"HEAD %@ HTTP/1.1\r\n\r\n", ipa.path]];
    HARNESS_CHECK([headers(response) containsString:@"Content-Length: 5\r\n"] && !response.file && !response.body);
    response = [routes response:[NSString stringWithFormat:@"GET %@ HTTP/1.1\r\nRange: bytes=1-3\r\n\r\n", ipa.path]];
    HARNESS_CHECK([headers(response) containsString:@"206 Partial Content"] && [headers(response) containsString:@"Content-Range: bytes 1-3/5"]);
    HARNESS_CHECK([[response.file readDataUpToLength:response.remaining error:nil] isEqual:[@"bcd" dataUsingEncoding:NSUTF8StringEncoding]]);
    response = [routes response:[NSString stringWithFormat:@"GET %@ HTTP/1.1\r\nRange: bytes=5-\r\n\r\n", ipa.path]];
    HARNESS_CHECK([headers(response) containsString:@"416 Range Not Satisfiable"] && !response.file);
    response = [routes response:[NSString stringWithFormat:@"GET %@ HTTP/1.1\r\n\r\n", ipa.path]];
    HARNESS_CHECK([headers(response) containsString:@"200 OK"] && response.remaining == 5);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 2);
        checkCredentials();
        NSURL *dir = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSURL *ipa = [dir URLByAppendingPathComponent:@"signed.ipa"];
        NSDictionary *info = @{@"CFBundleIdentifier":@"net.example.user", @"CFBundleVersion":@"712", @"CFBundleDisplayName":@"A & B"};
        HARNESS_CHECK([info writeToURL:[dir URLByAppendingPathComponent:@"Info.plist"] error:nil]);
        HARNESS_CHECK([@"abcde" writeToURL:ipa atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        sec_identity_t identity = testCertificate();
        HARNESS_CHECK(identity);
        dispatch_queue_t queue = dispatch_queue_create("ota-check", DISPATCH_QUEUE_SERIAL);
        SGOTAServer *server = [[SGOTAServer alloc] initWithQueue:queue];
        __weak SGOTAServer *weak = server;
        [server start:identity app:dir ipa:ipa ready:^(NSURL *url) {
            HARNESS_CHECK(url);
            dispatch_async(queue, ^{
                checkRoutes(weak.routes, url);
                NSString *oldPath = weak.routes.payloadPath;
                [weak stop];
                dispatch_async(queue, ^{
                    HARNESS_CHECK(weak && !weak.listener && !weak.routes && !weak.connections.count);
                    SGOTAServer *next = [[SGOTAServer alloc] initWithQueue:queue];
                    [next start:identity app:dir ipa:ipa ready:^(NSURL *retry) {
                        HARNESS_CHECK(retry);
                        dispatch_async(queue, ^{
                            NSString *stale = [NSString stringWithFormat:@"GET %@ HTTP/1.1\r\n\r\n", oldPath];
                            HARNESS_CHECK(next.routes && ![next.routes response:stale]);
                            [next stop];
                            dispatch_async(queue, ^{
                                HARNESS_CHECK(!weak.listener && !next.listener);
                                puts("PASS: scoped Keychain and missing entitlement, trust, TLS listener, signed manifest, scoped IPA and range routing, cleanup and re-entry");
                                exit(0);
                            });
                        });
                    }];
                });
            });
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            HARNESS_FAIL(@"%@ listener did not complete", server.class);
        });
        dispatch_main();
    }
}
