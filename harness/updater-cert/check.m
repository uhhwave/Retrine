#import "App/About/Updater/SGUpdaterPKCS12.m"
#import <Security/Security.h>
#import "Core/SGLog.h"
#include <openssl/cms.h>
#include <openssl/pkcs12.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "updater-cert: failed at %d\n", __LINE__); exit(1); } } while (0)
#import "P12Fixture.h"

static NSDictionary *stored;
static NSString *const accessGroup = @"TEAM012345.app.grizzly7460.jackfruit4345";
static NSString *appID;
static NSArray *groups;
static OSStatus addFailure, fallbackFailure;
static int addAttempts;
static BOOL locked, lockAfterInsert;
static NSProgress *cancelDuringValidation, *cancelDuringInsert;

static void checkScope(NSDictionary *q) {
    CHECK([q[(__bridge id)kSecClass] isEqual:(__bridge id)kSecClassGenericPassword]);
    CHECK([q[(__bridge id)kSecAttrService] isEqual:@"app.retrine.updater.identity"]);
    CHECK([q[(__bridge id)kSecAttrAccessGroup] isEqual:accessGroup]);
    CHECK([q[(__bridge id)kSecAttrSynchronizable] isEqual:@NO]);
}

static OSStatus add(CFDictionaryRef attributes, CFTypeRef *out) {
    CHECK(!cancelDuringValidation);
    NSDictionary *q = (__bridge NSDictionary *)attributes;
    checkScope(q);
    addAttempts++;
    if (addFailure == errSecNotAvailable && addAttempts > 1) {
        CHECK(addAttempts == 2);
        CHECK([q[(__bridge id)kSecAttrAccessible] isEqual:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly]);
        if (fallbackFailure) return fallbackFailure;
    } else {
        CHECK([q[(__bridge id)kSecAttrAccessible] isEqual:(__bridge id)kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly]);
        if (addFailure) return addFailure;
    }
    CHECK(!stored);
    stored = [q copy];
    locked = lockAfterInsert;
    [cancelDuringInsert cancel];
    return errSecSuccess;
}

static OSStatus lookup(CFDictionaryRef attributes, CFTypeRef *out) {
    NSDictionary *q = (__bridge NSDictionary *)attributes;
    checkScope(q);
    CHECK(!q[(__bridge id)kSecAttrAccessible]);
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
    CHECK(!q[(__bridge id)kSecAttrAccessible]);
    CHECK(!q[(__bridge id)kSecValueData]);
    CHECK([q[(__bridge id)kSecAttrAccount] isEqual:stored[(__bridge id)kSecAttrAccount]]);
    if (locked) return errSecInteractionNotAllowed;
    stored = nil;
    return errSecSuccess;
}

static SecCertificateRef anchor;
static id secondAnchor;
static BOOL evaluate(SecTrustRef trust, CFErrorRef *error) {
    [cancelDuringValidation cancel];
    if (anchor) {
        SecPolicyRef policy = SecPolicyCreateBasicX509();
        CHECK(SecTrustSetPolicies(trust, policy) == errSecSuccess);
        CFRelease(policy);
        NSArray *anchors = secondAnchor ? @[(__bridge id)anchor, secondAnchor] : @[(__bridge id)anchor];
        CHECK(SecTrustSetAnchorCertificates(trust, (__bridge CFArrayRef)anchors) == errSecSuccess);
    }
    return SecTrustEvaluateWithError(trust, error);
}

@interface FixtureBundle : NSBundle
@end
@implementation FixtureBundle
+ (NSBundle *)mainBundle { return [self new]; }
- (NSString *)bundleIdentifier { return @"app.grizzly7460.jackfruit4345"; }
@end

static CFTypeRef entitlement(CFStringRef name) {
    if (CFEqual(name, CFSTR("application-identifier"))) return CFBridgingRetain(appID);
    if (CFEqual(name, CFSTR("keychain-access-groups"))) return CFBridgingRetain(groups);
    CHECK(CFEqual(name, CFSTR("com.apple.developer.team-identifier")));
    return CFBridgingRetain(@"TEAM012345");
}

#define NSBundle FixtureBundle
#define SecTaskCreateFromSelf(a) ((SecTaskRef)CFRetain(kCFBooleanTrue))
#define SecTaskCopyValueForEntitlement(a,b,c) entitlement(b)
#define SecTrustEvaluateWithError evaluate
#define SecItemAdd add
#define SecItemCopyMatching lookup
#define SecItemDelete erase
#import "App/About/Updater/SGUpdaterCertificate.m"
#undef NSBundle
#undef SecItemCopyMatching
#define SecItemCopyMatching(q, out) (exit(1), errSecInteractionNotAllowed)
#import "App/About/SGDiagnosticRedaction.m"
#undef SecItemCopyMatching

static EVP_PKEY *key;
static X509 *cert;
static NSData *pfx, *leaf;
static NSString *pass;

static NSData *multipleIdentities(NSData *other) {
    const unsigned char *bytes = other.bytes;
    PKCS12 *container = d2i_PKCS12(NULL, &bytes, other.length);
    PKCS12 *modern = PKCS12_create(pass.UTF8String, NULL, key, cert, NULL, 0, 0, 0, 0, 0);
    CHECK(container && modern);
    STACK_OF(PKCS7) *bags = PKCS12_unpack_authsafes(container);
    STACK_OF(PKCS7) *more = PKCS12_unpack_authsafes(modern);
    CHECK(bags && more);
    while (sk_PKCS7_num(more)) CHECK(sk_PKCS7_push(bags, sk_PKCS7_shift(more)));
    CHECK(PKCS12_pack_authsafes(container, bags));
    CHECK(PKCS12_set_mac(container, pass.UTF8String, -1, NULL, 0, 0, NULL));
    sk_PKCS7_pop_free(bags, PKCS7_free);
    sk_PKCS7_free(more);
    PKCS12_free(modern);
    return exportP12(container);
}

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
    pfx = exportP12(container);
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
    return [SGUpdaterCertificate importP12:pfx password:pass profile:signedProfile(info) progress:nil error:NULL];
}

static void rejects(NSData *data, NSString *password, NSData *profile, SGUpdaterImportError expected) {
    SGUpdaterImportError failure = SGUpdaterImportNone;
    CHECK(![SGUpdaterCertificate importP12:data password:password profile:profile progress:nil error:&failure]);
    CHECK(failure == expected && !stored);
}

static void checkRoundTrip(NSData *data, NSString *password, NSData *profile) {
    SGUpdaterCertificate *item = [SGUpdaterCertificate importP12:data password:password profile:profile progress:nil error:NULL];
    CHECK([item withCredentials:^BOOL(NSData *raw, NSString *secret, NSData *cms) {
        return [raw isEqual:data] && [secret isEqual:password] && [cms isEqual:profile];
    }]);
    CHECK([item remove]);
}

static void checkOmittedParameters(NSData *profile) {
    NSString *password = [pass stringByAppendingString:@"한"];
    const EVP_MD *digests[] = {EVP_sha1(), EVP_sha224(), EVP_sha256(), EVP_sha384(), EVP_sha512()};
    OmittedParameters variants[] = {CertificatePRF, KeyPRF, BothPRFs, BothPRFs, BothPRFs};
    for (size_t i = 0; i < sizeof(digests) / sizeof(*digests); i++) {
        NSData *data = exportP12(omittedP12(key, cert, password, variants[i], digests[i]));
        checkRoundTrip(data, password, profile);
    }

    PKCS12 *container = omittedP12(key, cert, password, BothPRFs, EVP_sha256());
    const ASN1_OCTET_STRING *mac;
    const ASN1_INTEGER *iterations;
    const X509_ALGOR *algorithm;
    PKCS12_get0_mac(&mac, &algorithm, NULL, &iterations, container);
    CHECK(mac && iterations && algorithm);
    NSData *digest = [NSData dataWithBytes:mac->data length:mac->length];
    NSData *data = exportP12(container);
    rejects(data, pass, profile, SGUpdaterImportP12);
    rejects([data subdataWithRange:NSMakeRange(0, data.length - 1)], password, profile, SGUpdaterImportP12);
    NSMutableData *damaged = [data mutableCopy];
    NSRange range = [data rangeOfData:digest options:NSDataSearchBackwards range:NSMakeRange(0, data.length)];
    CHECK(range.location != NSNotFound);
    ((uint8_t *)damaged.mutableBytes)[range.location] ^= 1;
    rejects(damaged, password, profile, SGUpdaterImportP12);
    damaged = [data mutableCopy];
    ((uint8_t *)damaged.mutableBytes)[1] = 0xff;
    rejects(damaged, password, profile, SGUpdaterImportP12);
    container = omittedP12(key, cert, password, KeyPRF, EVP_sha256());
    STACK_OF(PKCS7) *safes = PKCS12_unpack_authsafes(container);
    CHECK(safes);
    sk_PKCS7_value(safes, 0)->d.encrypted->enc_data->enc_data->data[0] ^= 1;
    CHECK(PKCS12_pack_authsafes(container, safes));
    sk_PKCS7_pop_free(safes, PKCS7_free);
    rejects(exportP12(container), password, profile, SGUpdaterImportP12);
    container = omittedP12(key, cert, password, BothPRFs, EVP_sha256());
    // A valid MAC just over the fallback limit avoids requesting INT_MAX rounds from Security.
    CHECK(PKCS12_set_mac(container, password.UTF8String, -1, NULL, 0, 1000001, EVP_sha256()));
    rejects(exportP12(container), password, profile, SGUpdaterImportP12);
    container = omittedP12(key, cert, password, BothPRFs, EVP_sha256());
    PKCS12_get0_mac(NULL, &algorithm, NULL, NULL, container);
    CHECK(X509_ALGOR_set0((X509_ALGOR *)algorithm, OBJ_nid2obj(NID_md5), V_ASN1_NULL, NULL));
    rejects(exportP12(container), password, profile, SGUpdaterImportP12);
}

int main(void) {
    @autoreleasepool {
        NSDictionary *defaults = NSUserDefaults.standardUserDefaults.dictionaryRepresentation;
        appID = accessGroup;
        SGLogRemember(@"settings opened");
        key = EVP_RSA_gen(2048);
        CHECK(key);
        pass = NSUUID.UUID.UUIDString;
        identity(-60);
        NSData *expired = pfx, *oldLeaf = leaf;
        identity(3600);
        NSData *untrusted = pfx, *untrustedLeaf = leaf;
        X509 *extra = X509_dup(cert);
        CHECK(extra);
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
        rejects(pfx, pass, profile, SGUpdaterImportProfile);
        anchor = SecCertificateCreateWithData(NULL, (__bridge CFDataRef)leaf);
        CHECK(anchor);
        checkRoundTrip(berP12(pfx), pass, profile);
        checkOmittedParameters(profile);
        BOOL (^unexpectedIdentity)(NSDictionary *, SecIdentityRef, NSArray *) =
            ^BOOL(NSDictionary *verified, SecIdentityRef ref, NSArray *chain) { exit(1); };
        info[@"DeveloperCertificates"] = @[untrustedLeaf];
        NSData *untrustedProfile = signedProfile(info);
        rejects(untrusted, pass, untrustedProfile, SGUpdaterImportTrust);
        CHECK(!SGUpdaterValidateIdentity(untrusted, pass, untrustedProfile, NULL, unexpectedIdentity));
        info[@"DeveloperCertificates"] = @[leaf];
        STACK_OF(X509) *extras = sk_X509_new_null();
        CHECK(extras && sk_X509_push(extras, extra));
        PKCS12 *modern = PKCS12_create(pass.UTF8String, NULL, key, cert, extras, 0, 0, 0, 0, 0);
        CHECK(modern);
        sk_X509_pop_free(extras, X509_free);
        SGUpdaterCertificate *withExtra = [SGUpdaterCertificate importP12:exportP12(modern) password:pass profile:profile progress:nil error:NULL];
        CHECK([withExtra remove]);
        NSData *multi = multipleIdentities(untrusted);
        secondAnchor = CFBridgingRelease(SecCertificateCreateWithData(NULL, (__bridge CFDataRef)untrustedLeaf));
        info[@"DeveloperCertificates"] = @[leaf, untrustedLeaf];
        rejects(multi, pass, signedProfile(info), SGUpdaterImportCertificate);
        secondAnchor = nil;
        info[@"DeveloperCertificates"] = @[leaf];
        NSDictionary *metadata = SGUpdaterValidateIdentity(multi, pass, profile, NULL, ^BOOL(NSDictionary *verified, SecIdentityRef ref, NSArray *chain) {
            SecCertificateRef actual = NULL;
            CHECK(SecIdentityCopyCertificate(ref, &actual) == errSecSuccess);
            CHECK(CFEqual(actual, anchor) && CFEqual((__bridge CFTypeRef)chain.firstObject, anchor));
            CFRelease(actual);
            return [verified[@"Entitlements"] isEqual:entitlements];
        });
        CHECK([metadata[@"kind"] isEqual:@"development"]);
        CHECK(!SGUpdaterValidateIdentity(pfx, pass, profile, NULL, ^BOOL(NSDictionary *verified, SecIdentityRef ref, NSArray *chain) {
            return NO;
        }));
        rejects(pfx, pass, encode(info), SGUpdaterImportProfile);
        NSMutableData *tampered = [profile mutableCopy];
        NSRange range = [profile rangeOfData:[@"com.example" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, profile.length)];
        CHECK(range.location != NSNotFound);
        ((unsigned char *)tampered.mutableBytes)[range.location] ^= 1;
        rejects(pfx, pass, tampered, SGUpdaterImportProfile);
        rejects(pfx, NSUUID.UUID.UUIDString, profile, SGUpdaterImportP12);
        rejects(leaf, pass, profile, SGUpdaterImportP12);
        info[@"DeveloperCertificates"] = @[oldLeaf];
        rejects(pfx, pass, signedProfile(info), SGUpdaterImportCertificate);
        rejects(expired, pass, signedProfile(info), SGUpdaterImportCertificate);
        info[@"DeveloperCertificates"] = @[leaf];
        info[@"ExpirationDate"] = [NSDate dateWithTimeIntervalSinceNow:-60];
        rejects(pfx, pass, signedProfile(info), SGUpdaterImportProfile);
        info[@"ExpirationDate"] = [NSDate dateWithTimeIntervalSinceNow:7200];
        for (NSString *bad in @[@"OTHER.com.example", @"TEAM012345.com.*.app", @"TEAM012345.com.ex*", @"TEAM012345..app"]) {
            entitlements[@"application-identifier"] = bad;
            CHECK(!load(info));
        }
        entitlements[@"application-identifier"] = @"TEAM012345.com.example.*";
        for (NSNumber *failure in @[@(errSecInteractionNotAllowed), @(errSecMissingEntitlement),
                                    @(errSecAuthFailed), @(errSecDuplicateItem)]) {
            addFailure = failure.intValue;
            addAttempts = 0;
            rejects(pfx, pass, profile, addFailure == errSecMissingEntitlement ? SGUpdaterImportAccess : SGUpdaterImportKeychain);
            CHECK(addAttempts == 1);
        }
        addFailure = errSecNotAvailable;
        for (NSNumber *failure in @[@(errSecInteractionNotAllowed), @(errSecMissingEntitlement), @(errSecNotAvailable)]) {
            fallbackFailure = failure.intValue;
            addAttempts = 0;
            rejects(pfx, pass, profile, fallbackFailure == errSecMissingEntitlement ? SGUpdaterImportAccess : SGUpdaterImportKeychain);
            CHECK(addAttempts == 2);
        }
        fallbackFailure = errSecSuccess;
        addFailure = errSecSuccess;
        appID = @"TEAM012345.*";
        groups = @[@"TEAM012345.shared", @"TEAM012345.*"];
        rejects(pfx, pass, profile, SGUpdaterImportAccess);
        groups = @[@"TEAM012345.shared", accessGroup];
        for (NSNumber *primary in @[@(errSecSuccess), @(errSecNotAvailable)]) {
            appID = @"TEAM012345.*";
            addFailure = primary.intValue;
            int expectedAttempts = addFailure == errSecSuccess ? 1 : 2;
            addAttempts = 0;
            SGUpdaterCertificate *added = load(info);
            CHECK(added && stored && addAttempts == expectedAttempts);
            SGUpdaterCertificate *listed = SGUpdaterCertificate.all.firstObject;
            CHECK([listed.identifier isEqual:added.identifier]);
            appID = nil;
            CHECK([listed withCredentials:^BOOL(NSData *data, NSString *password, NSData *cms) {
                return [data isEqual:pfx] && [password isEqual:pass];
            }]);
            CHECK([listed remove] && !stored);
            addAttempts = 0;
            cancelDuringInsert = [NSProgress progressWithTotalUnitCount:0];
            CHECK(![SGUpdaterCertificate importP12:pfx password:pass profile:profile progress:cancelDuringInsert error:NULL]);
            CHECK(cancelDuringInsert.cancelled && !stored && addAttempts == expectedAttempts);
            cancelDuringInsert = nil;
        }
        addFailure = errSecSuccess;
        groups = @[@"TEAM012345.shared"];
        rejects(pfx, pass, profile, SGUpdaterImportAccess);
        appID = accessGroup;
        cancelDuringValidation = [NSProgress progressWithTotalUnitCount:0];
        CHECK(![SGUpdaterCertificate importP12:pfx password:pass profile:profile progress:cancelDuringValidation error:NULL]);
        CHECK(cancelDuringValidation.cancelled && !stored);
        cancelDuringValidation = nil;
        lockAfterInsert = YES;
        cancelDuringInsert = [NSProgress progressWithTotalUnitCount:0];
        SGUpdaterCertificate *pending = [SGUpdaterCertificate importP12:pfx password:pass profile:profile progress:cancelDuringInsert error:NULL];
        CHECK(cancelDuringInsert.cancelled && pending && stored);
        locked = lockAfterInsert = NO;
        CHECK([pending remove] && !stored);
        cancelDuringInsert = nil;
        SGUpdaterCertificate *item = [SGUpdaterCertificate importP12:pfx password:pass profile:profile progress:nil error:NULL];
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
        CHECK(!SGUpdaterValidateIdentity(pfx, pass, signedProfile(info), NULL, unexpectedIdentity));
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
