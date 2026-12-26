#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import "Core/SGLog.h"
#include <openssl/cms.h>
#include <openssl/pkcs12.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "updater-cert: failed at %d\n", __LINE__); exit(1); } } while (0)

static NSDictionary *stored;
static NSString *accessGroup = @"TEAM012345.com.example.app";
static BOOL locked, lockAfterInsert;
static NSProgress *cancelDuringValidation, *cancelDuringInsert;

static void checkScope(NSDictionary *q) {
    CHECK([q[(__bridge id)kSecAttrAccessGroup] isEqual:accessGroup]);
    CHECK([q[(__bridge id)kSecAttrSynchronizable] isEqual:@NO]);
    CHECK([q[(__bridge id)kSecAttrAccessible] isEqual:(__bridge id)kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly]);
}

static OSStatus add(CFDictionaryRef attributes, CFTypeRef *out) {
    CHECK(!cancelDuringValidation);
    NSDictionary *q = (__bridge NSDictionary *)attributes;
    checkScope(q);
    if (locked) return errSecInteractionNotAllowed;
    CHECK(!stored);
    stored = [q copy];
    locked = lockAfterInsert;
    [cancelDuringInsert cancel];
    return errSecSuccess;
}

static OSStatus lookup(CFDictionaryRef attributes, CFTypeRef *out) {
    NSDictionary *q = (__bridge NSDictionary *)attributes;
    checkScope(q);
    if (!stored) return errSecItemNotFound;
    if (q[(__bridge id)kSecAttrAccount]) {
        CHECK([q[(__bridge id)kSecAttrAccount] isEqual:stored[(__bridge id)kSecAttrAccount]]);
        *out = CFBridgingRetain(stored[(__bridge id)kSecValueData]);
    } else {
        CHECK(!q[(__bridge id)kSecReturnData]);
        NSMutableDictionary *catalog = [stored mutableCopy];
        [catalog removeObjectForKey:(__bridge id)kSecValueData];
        *out = CFBridgingRetain(@[catalog]);
    }
    return errSecSuccess;
}

static OSStatus erase(CFDictionaryRef attributes) {
    NSDictionary *q = (__bridge NSDictionary *)attributes;
    checkScope(q);
    CHECK(!q[(__bridge id)kSecValueData]);
    CHECK([q[(__bridge id)kSecAttrAccount] isEqual:stored[(__bridge id)kSecAttrAccount]]);
    if (locked) return errSecInteractionNotAllowed;
    stored = nil;
    return errSecSuccess;
}

static SecCertificateRef anchor;
static BOOL evaluate(SecTrustRef trust, CFErrorRef *error) {
    [cancelDuringValidation cancel];
    if (anchor) {
        SecPolicyRef policy = SecPolicyCreateBasicX509();
        CHECK(SecTrustSetPolicies(trust, policy) == errSecSuccess);
        CFRelease(policy);
        CHECK(SecTrustSetAnchorCertificates(trust, (__bridge CFArrayRef)@[(__bridge id)anchor]) == errSecSuccess);
    }
    return SecTrustEvaluateWithError(trust, error);
}

#define SecTaskCreateFromSelf(a) ((SecTaskRef)CFRetain(kCFBooleanTrue))
#define SecTaskCopyValueForEntitlement(a,b,c) CFBridgingRetain(accessGroup)
#define SecTrustEvaluateWithError evaluate
#define SecItemAdd add
#define SecItemCopyMatching lookup
#define SecItemDelete erase
#import "App/About/Updater/SGUpdaterCertificate.m"
#undef SecItemCopyMatching
#define SecItemCopyMatching(q, out) (exit(1), errSecInteractionNotAllowed)
#import "App/About/SGDiagnosticRedaction.m"
#undef SecItemCopyMatching

static EVP_PKEY *key;
static X509 *cert;
static NSData *pfx, *leaf;
static NSString *pass;

static void identity(long validity) {
    X509_free(cert);
    cert = X509_new();
    CHECK(X509_set_version(cert, 2));
    CHECK(ASN1_INTEGER_set(X509_get_serialNumber(cert), 1));
    CHECK(X509_gmtime_adj(X509_getm_notBefore(cert), -3600));
    CHECK(X509_gmtime_adj(X509_getm_notAfter(cert), validity));
    CHECK(X509_set_pubkey(cert, key));
    X509_NAME *subject = X509_get_subject_name(cert);
    CHECK(X509_NAME_add_entry_by_txt(subject, "CN", MBSTRING_ASC, (const unsigned char *)"Test identity", -1, -1, 0));
    CHECK(X509_set_issuer_name(cert, subject));
    CHECK(X509_sign(cert, key, EVP_sha256()));
    unsigned char *bytes = NULL;
    int length = i2d_X509(cert, &bytes);
    CHECK(length > 0);
    leaf = [NSData dataWithBytes:bytes length:length];
    OPENSSL_free(bytes);
    PKCS12 *container = PKCS12_create(pass.UTF8String, NULL, key, cert, NULL,
        NID_pbe_WithSHA1And3_Key_TripleDES_CBC, NID_pbe_WithSHA1And3_Key_TripleDES_CBC, 0, 0, 0);
    CHECK(container);
    bytes = NULL;
    length = i2d_PKCS12(container, &bytes);
    CHECK(length > 0);
    pfx = [NSData dataWithBytes:bytes length:length];
    OPENSSL_clear_free(bytes, length);
    PKCS12_free(container);
}

static NSData *signedProfile(NSDictionary *profile) {
    NSData *xml = [NSPropertyListSerialization dataWithPropertyList:profile format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
    BIO *bio = BIO_new_mem_buf(xml.bytes, (int)xml.length);
    CMS_ContentInfo *cms = CMS_sign(cert, key, NULL, bio, CMS_BINARY);
    CHECK(cms);
    unsigned char *bytes = NULL;
    int length = i2d_CMS_ContentInfo(cms, &bytes);
    CHECK(length > 0);
    NSData *data = [NSData dataWithBytes:bytes length:length];
    OPENSSL_free(bytes);
    CMS_ContentInfo_free(cms);
    BIO_free(bio);
    return data;
}

static SGUpdaterCertificate *load(NSDictionary *info) {
    return [SGUpdaterCertificate importP12:pfx password:pass profile:signedProfile(info) progress:nil];
}

int main(void) {
    @autoreleasepool {
        NSDictionary *defaults = NSUserDefaults.standardUserDefaults.dictionaryRepresentation;
        SGLogRemember(@"settings opened");
        key = EVP_RSA_gen(2048);
        CHECK(key);
        pass = NSUUID.UUID.UUIDString;
        identity(-60);
        NSData *expired = pfx, *oldLeaf = leaf;
        identity(3600);
        NSData *untrusted = pfx, *untrustedLeaf = leaf;
        EVP_PKEY_free(key);
        key = EVP_RSA_gen(2048);
        CHECK(key);
        identity(3600);
        NSMutableDictionary *entitlements = [@{@"application-identifier": @"TEAM012345.com.example.*",
                                               @"com.apple.developer.team-identifier": @"TEAM012345",
                                               @"com.apple.security.application-groups": @[@"group.com.example.shared"],
                                               @"get-task-allow": @YES} mutableCopy];
        NSMutableDictionary *info = [@{@"Entitlements": entitlements, @"Platform": @[@"iOS"],
            @"TeamIdentifier": @[@"TEAM012345"], @"ApplicationIdentifierPrefix": @[@"TEAM012345"],
            @"ExpirationDate": [NSDate dateWithTimeIntervalSinceNow:7200],
            @"CreationDate": [NSDate dateWithTimeIntervalSinceNow:-3600],
            @"DeveloperCertificates": @[leaf], @"ProvisionedDevices": @[@"device"]} mutableCopy];
        NSData *profile = signedProfile(info);
        CHECK(!load(info));
        anchor = SecCertificateCreateWithData(NULL, (__bridge CFDataRef)leaf);
        CHECK(anchor);
        BOOL (^unexpectedIdentity)(NSDictionary *, SecIdentityRef, NSArray *) =
            ^BOOL(NSDictionary *verified, SecIdentityRef ref, NSArray *chain) { exit(1); };
        info[@"DeveloperCertificates"] = @[untrustedLeaf];
        NSData *untrustedProfile = signedProfile(info);
        CHECK(![SGUpdaterCertificate importP12:untrusted password:pass profile:untrustedProfile progress:nil]);
        CHECK(!SGUpdaterValidateIdentity(untrusted, pass, untrustedProfile, unexpectedIdentity));
        info[@"DeveloperCertificates"] = @[leaf];
        NSDictionary *metadata = SGUpdaterValidateIdentity(pfx, pass, profile, ^BOOL(NSDictionary *verified, SecIdentityRef ref, NSArray *chain) {
            SecCertificateRef actual = NULL;
            CHECK(SecIdentityCopyCertificate(ref, &actual) == errSecSuccess);
            CHECK(CFEqual(actual, anchor) && CFEqual((__bridge CFTypeRef)chain.firstObject, anchor));
            CFRelease(actual);
            return [verified[@"Entitlements"] isEqual:entitlements];
        });
        CHECK([metadata[@"kind"] isEqual:@"development"]);
        CHECK(!SGUpdaterValidateIdentity(pfx, pass, profile, ^BOOL(NSDictionary *verified, SecIdentityRef ref, NSArray *chain) {
            return NO;
        }));
        CHECK(![SGUpdaterCertificate importP12:pfx password:pass profile:encode(info) progress:nil]);
        NSMutableData *tampered = [profile mutableCopy];
        NSRange range = [profile rangeOfData:[@"com.example" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, profile.length)];
        CHECK(range.location != NSNotFound);
        ((unsigned char *)tampered.mutableBytes)[range.location] ^= 1;
        CHECK(![SGUpdaterCertificate importP12:pfx password:pass profile:tampered progress:nil]);
        CHECK(![SGUpdaterCertificate importP12:pfx password:NSUUID.UUID.UUIDString profile:profile progress:nil]);
        CHECK(![SGUpdaterCertificate importP12:leaf password:pass profile:profile progress:nil]);
        info[@"DeveloperCertificates"] = @[oldLeaf];
        CHECK(!load(info));
        CHECK(![SGUpdaterCertificate importP12:expired password:pass profile:signedProfile(info) progress:nil]);
        info[@"DeveloperCertificates"] = @[leaf];
        info[@"ExpirationDate"] = [NSDate dateWithTimeIntervalSinceNow:-60];
        CHECK(!load(info));
        info[@"ExpirationDate"] = [NSDate dateWithTimeIntervalSinceNow:7200];
        for (NSString *bad in @[@"OTHER.com.example", @"TEAM012345.com.*.app", @"TEAM012345.com.ex*", @"TEAM012345..app"]) {
            entitlements[@"application-identifier"] = bad;
            CHECK(!load(info));
        }
        entitlements[@"application-identifier"] = @"TEAM012345.com.example.*";
        locked = YES;
        CHECK(!load(info));
        locked = NO;
        CHECK(!stored);
        NSString *app = accessGroup;
        accessGroup = @"TEAM012345.*";
        CHECK(!load(info) && !stored);
        accessGroup = app;
        cancelDuringValidation = [NSProgress progressWithTotalUnitCount:0];
        CHECK(![SGUpdaterCertificate importP12:pfx password:pass profile:profile progress:cancelDuringValidation]);
        CHECK(cancelDuringValidation.cancelled && !stored);
        cancelDuringValidation = nil;
        cancelDuringInsert = [NSProgress progressWithTotalUnitCount:0];
        CHECK(![SGUpdaterCertificate importP12:pfx password:pass profile:profile progress:cancelDuringInsert]);
        CHECK(cancelDuringInsert.cancelled && !stored);
        lockAfterInsert = YES;
        cancelDuringInsert = [NSProgress progressWithTotalUnitCount:0];
        SGUpdaterCertificate *pending = [SGUpdaterCertificate importP12:pfx password:pass profile:profile progress:cancelDuringInsert];
        CHECK(cancelDuringInsert.cancelled && pending && stored);
        locked = lockAfterInsert = NO;
        CHECK([pending remove] && !stored);
        cancelDuringInsert = nil;
        SGUpdaterCertificate *item = [SGUpdaterCertificate importP12:pfx password:pass profile:profile progress:nil];
        CHECK(item && [item.kind isEqual:@"development"] && item.canKeepWidgets);
        CHECK(item.expiration.timeIntervalSinceNow > 0 && item.expiration.timeIntervalSinceNow <= 3600);
        CHECK([item allowsBundleID:@"com.example.app.widget"]);
        for (NSString *bad in @[@"com.example", @"com.example.", @"com.examples.app", @"com.example..app", @"com.example.*", @"com.example.a_b"])
            CHECK(![item allowsBundleID:bad]);
        SGUpdaterCertificate *again = SGUpdaterCertificate.all.firstObject;
        CHECK([again.identifier isEqual:item.identifier] && [again.name isEqual:@"Test identity"]);
        NSMutableDictionary *catalog = [stored mutableCopy];
        [catalog removeObjectForKey:(__bridge id)kSecValueData];
        NSData *attributes = encode(catalog);
        for (NSData *secret in @[pfx, [pass dataUsingEncoding:NSUTF8StringEncoding], profile])
            CHECK([attributes rangeOfData:secret options:0 range:NSMakeRange(0, attributes.length)].location == NSNotFound);
        CHECK([again withCredentials:^BOOL(NSData *data, NSString *password, NSData *cms) {
            return [data isEqual:pfx] && [password isEqual:pass] && [cms isEqual:profile];
        }]);
        NSString *log = [[SGLogRecent(0) valueForKey:@"text"] componentsJoinedByString:@"\n"];
        CHECK([log isEqual:@"settings opened"]);
        CHECK([SGRedactDiagnostics(log, NSUserDefaults.standardUserDefaults.dictionaryRepresentation) isEqual:@"settings opened"]);
        CHECK([again remove] && !SGUpdaterCertificate.all.count);
        BOOL (^unexpected)(NSData *, NSString *, NSData *) = ^BOOL(NSData *a, NSString *b, NSData *c) { exit(1); };
        CHECK(![item withCredentials:unexpected]);
        entitlements[@"application-identifier"] = @"TEAM012345.com.example.app";
        entitlements[@"get-task-allow"] = @NO;
        item = load(info);
        CHECK([item.kind isEqual:@"adhoc"] && !item.canKeepExtensions && !item.canKeepWidgets);
        CHECK([item allowsBundleID:@"com.example.app"] && ![item allowsBundleID:@"com.example.app.widget"]);
        CHECK([item remove]);
        [info removeObjectForKey:@"ProvisionedDevices"];
        entitlements[@"application-identifier"] = @"TEAM012345.*";
        item = load(info);
        CHECK([item.kind isEqual:@"store"] && !item.canKeepExtensions && ![item withCredentials:unexpected]);
        CHECK(!SGUpdaterValidateIdentity(pfx, pass, signedProfile(info), unexpectedIdentity));
        CHECK([item remove]);
        info[@"ProvisionsAllDevices"] = @YES;
        [entitlements removeObjectForKey:@"com.apple.security.application-groups"];
        item = load(info);
        CHECK(item.canKeepExtensions && !item.canKeepWidgets);
        CHECK(SGUpdaterCertificate.all.firstObject.canKeepExtensions);
        CHECK([item remove]);
        entitlements[@"com.apple.security.application-groups"] = @[@"group.com.example.shared", @"group.com.other"];
        item = load(info);
        CHECK(item && !item.canKeepWidgets);
        CHECK([item remove]);
        entitlements[@"com.apple.security.application-groups"] = @[@"group.*"];
        item = load(info);
        CHECK([item.kind isEqual:@"enterprise"] && [item allowsBundleID:@"any.app"] && !item.canKeepWidgets);
        CHECK([item remove]);
        CHECK([defaults isEqual:NSUserDefaults.standardUserDefaults.dictionaryRepresentation]);
        CFRelease(anchor);
        X509_free(cert);
        EVP_PKEY_free(key);
        puts("Updater certificates: OK");
    }
}
