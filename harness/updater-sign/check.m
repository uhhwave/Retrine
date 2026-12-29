#import "../SGUpdaterPKCS12.m"
#import <Security/Security.h>
#include <openssl/cms.h>
#include <openssl/pkcs12.h>
#include <openssl/x509v3.h>

#define CHECK(test) do { if (!(test)) { fprintf(stderr, "signing fixture failed at %d: %s\n", __LINE__, #test); exit(1); } } while (0)
#import "../updater-cert/P12Fixture.h"

// Limit the test anchor to these ephemeral SecTrust objects, never the system trust store.
static SecCertificateRef anchor, issuer;
extern OSStatus SecTrustAddToInputCertificates(SecTrustRef trust, CFTypeRef certificates);
static BOOL evaluate(SecTrustRef trust, CFErrorRef *error) {
    if (anchor) {
        Boolean retrieve = false;
        CHECK(!SecTrustGetNetworkFetchAllowed(trust, &retrieve));
        if (retrieve && issuer) CHECK(!SecTrustAddToInputCertificates(trust, issuer));
        SecPolicyRef policy = SecPolicyCreateBasicX509();
        CHECK(!SecTrustSetPolicies(trust, policy));
        CFRelease(policy);
        CHECK(!SecTrustSetAnchorCertificates(trust, (__bridge CFArrayRef)@[(__bridge id)anchor]));
    }
    return SecTrustEvaluateWithError(trust, error);
}
// macOS FileManager ignores TMPDIR; keep this fixture isolated in the harness workspace.
@interface NSFileManager (SGSigningFixture)
- (NSURL *)fixtureDirectory;
@end
@implementation NSFileManager (SGSigningFixture)
- (NSURL *)fixtureDirectory {
    return [NSURL fileURLWithPath:@(getenv("TMPDIR")) isDirectory:YES];
}
@end
#define temporaryDirectory fixtureDirectory
#define SecTrustEvaluateWithError evaluate
#import "../SGUpdaterCertificate.m"
#import <CommonCrypto/CommonDigest.h>

static NSProgress *cancelHash;
static NSUInteger hashedBytes;
static int hashChunk(CC_SHA256_CTX *context, const void *bytes, CC_LONG length) {
    int result = CC_SHA256_Update(context, bytes, length);
    if (cancelHash) {
        hashedBytes += length;
        if (hashedBytes >= 1 << 20) [cancelHash cancel];
    }
    return result;
}
#define CC_SHA256_Update hashChunk
#import "SGUpdaterSigner.m"
#undef CC_SHA256_Update

static NSProgress *cancelImage;
static NSUInteger imageBytes;
static unsigned char *hashPage(const void *data, CC_LONG length, unsigned char *digest) {
    unsigned char *result = CC_SHA256(data, length, digest);
    if (cancelImage) {
        imageBytes += length;
        [cancelImage cancel];
    }
    return result;
}
#define CC_SHA256 hashPage
#import "SGZMachO.m"
#undef CC_SHA256

static void cancelNativeImage(SGZSign *signer, NSURL *app) {
    NSURL *folder = [app URLByAppendingPathComponent:@"Frameworks"];
    NSURL *file = [folder URLByAppendingPathComponent:@"Helper.dylib"];
    NSData *original = [NSData dataWithContentsOfURL:file];
    NSFileManager *manager = NSFileManager.defaultManager;
    NSSet *before = [NSSet setWithArray:[manager contentsOfDirectoryAtPath:folder.path error:nil]];
    CHECK(signer && original.length > pageBytes && [before containsObject:file.lastPathComponent]);
    cancelImage = [NSProgress progressWithTotalUnitCount:0];
    CHECK(!SGZSignMachO(signer, file, file.lastPathComponent, nil, nil, nil, cancelImage));
    CHECK(cancelImage.cancelled && imageBytes == pageBytes);
    cancelImage = nil;
    CHECK([original isEqual:[NSData dataWithContentsOfURL:file]]);
    CHECK([before isEqualToSet:[NSSet setWithArray:[manager contentsOfDirectoryAtPath:folder.path error:nil]]]);
}

static NSData *Provision(EVP_PKEY *key, X509 *certificate, NSData *der, NSDictionary *grants, BOOL store) {
    NSMutableDictionary *profile = [@{@"Entitlements":grants, @"DeveloperCertificates":@[der],
        @"TeamIdentifier":@[@"TEST123456"], @"ApplicationIdentifierPrefix":@[@"TEST123456"],
        @"Platform":@[@"iOS"],
        @"CreationDate":[NSDate dateWithTimeIntervalSinceNow:-60],
        @"ExpirationDate":[NSDate dateWithTimeIntervalSinceNow:3600]} mutableCopy];
    if (!store) profile[@"ProvisionedDevices"] = @[@"synthetic"];
    NSData *xml = [NSPropertyListSerialization dataWithPropertyList:profile format:NSPropertyListXMLFormat_v1_0
                                                           options:0 error:nil];
    BIO *content = BIO_new_mem_buf(xml.bytes, (int)xml.length);
    CMS_ContentInfo *cms = CMS_sign(certificate, key, NULL, content, CMS_BINARY);
    CHECK(cms);
    unsigned char *bytes = NULL;
    int length = i2d_CMS_ContentInfo(cms, &bytes);
    CHECK(length > 0);
    NSData *result = [NSData dataWithBytes:bytes length:length];
    OPENSSL_free(bytes);
    CMS_ContentInfo_free(cms);
    BIO_free(content);
    return result;
}

static void Metadata(NSURL *bundle, NSString *name, NSString *identifier, NSString *kind) {
    NSDictionary *plist = @{@"CFBundleIdentifier":identifier, @"CFBundleExecutable":name,
                            @"CFBundlePackageType":kind, @"CFBundleVersion":@"1"};
    CHECK([plist writeToURL:[bundle URLByAppendingPathComponent:@"Info.plist"] error:nil]);
}

static X509 *authority(EVP_PKEY *key, const char *label, X509 *parent, EVP_PKEY *signingKey) {
    X509 *ca = X509_new();
    CHECK(ca && X509_set_version(ca, 2) && ASN1_INTEGER_set(X509_get_serialNumber(ca), 2));
    CHECK(X509_gmtime_adj(X509_getm_notBefore(ca), -60) && X509_gmtime_adj(X509_getm_notAfter(ca), 3600));
    CHECK(X509_set_pubkey(ca, key));
    X509_NAME *name = X509_get_subject_name(ca);
    CHECK(X509_NAME_add_entry_by_txt(name, "CN", MBSTRING_ASC, (const unsigned char *)label, -1, -1, 0));
    CHECK(X509_set_issuer_name(ca, parent ? X509_get_subject_name(parent) : name));
    X509_EXTENSION *constraints = X509V3_EXT_conf_nid(NULL, NULL, NID_basic_constraints, "critical,CA:TRUE");
    CHECK(constraints && X509_add_ext(ca, constraints, -1));
    X509_EXTENSION_free(constraints);
    CHECK(X509_sign(ca, signingKey, EVP_sha256()));
    return ca;
}

static NSData *certificateData(X509 *certificate) {
    unsigned char *bytes = NULL;
    int length = i2d_X509(certificate, &bytes);
    CHECK(length > 0);
    NSData *der = [NSData dataWithBytes:bytes length:length];
    OPENSSL_free(bytes);
    return der;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        CHECK(argc == 3);
        NSURL *app = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSURL *plain = [NSURL fileURLWithPath:@(argv[2]) isDirectory:YES];
        NSURL *ext = [app URLByAppendingPathComponent:@"PlugIns/WidgetExtension.appex"];
        NSString *identifier = @"app.example.music";
        Metadata(app, @"Spotify", identifier, @"APPL");
        Metadata(ext, @"WidgetExtension", @"app.example.music.WidgetExtension", @"XPC!");
        Metadata(plain, @"Spotify", identifier, @"APPL");
        Metadata([plain URLByAppendingPathComponent:@"PlugIns/OpenInRetrine.appex"], @"OpenInRetrine",
                 @"app.example.music.openinretrine", @"XPC!");
        Metadata([app URLByAppendingPathComponent:@"Frameworks/Library.framework"], @"Library", @"app.library", @"FMWK");
        EVP_PKEY *rootKey = EVP_RSA_gen(2048), *issuerKey = EVP_RSA_gen(2048);
        CHECK(rootKey && issuerKey);
        X509 *root = authority(rootKey, "Fixture Root", NULL, rootKey);
        X509 *intermediate = authority(issuerKey, "Fixture Intermediate", root, rootKey);
        EVP_PKEY *key = EVP_RSA_gen(2048);
        X509 *certificate = X509_new();
        CHECK(key && certificate && X509_set_version(certificate, 2));
        CHECK(ASN1_INTEGER_set(X509_get_serialNumber(certificate), 1));
        CHECK(X509_gmtime_adj(X509_getm_notBefore(certificate), -60));
        CHECK(X509_gmtime_adj(X509_getm_notAfter(certificate), 3600));
        CHECK(X509_set_pubkey(certificate, key));
        X509_NAME *name = X509_get_subject_name(certificate);
        CHECK(X509_NAME_add_entry_by_txt(name, "CN", MBSTRING_ASC, (const unsigned char *)"Fixture", -1, -1, 0));
        CHECK(X509_NAME_add_entry_by_txt(name, "OU", MBSTRING_ASC, (const unsigned char *)"TEST123456", -1, -1, 0));
        CHECK(X509_set_issuer_name(certificate, X509_get_subject_name(intermediate)));
        X509_EXTENSION *usage = X509V3_EXT_conf_nid(NULL, NULL, NID_key_usage, "critical,digitalSignature");
        X509_EXTENSION *purpose = X509V3_EXT_conf_nid(NULL, NULL, NID_ext_key_usage, "critical,codeSigning");
        CHECK(usage && purpose && X509_add_ext(certificate, usage, -1) && X509_add_ext(certificate, purpose, -1));
        X509_EXTENSION_free(usage);
        X509_EXTENSION_free(purpose);
        CHECK(X509_sign(certificate, issuerKey, EVP_sha256()));
        NSData *der = certificateData(certificate);
        NSMutableDictionary *grants = [@{@"application-identifier":@"TEST123456.app.example.*",
            @"com.apple.developer.team-identifier":@"TEST123456",
            @"keychain-access-groups":@[@"TEST123456.*"],
            @"com.apple.security.application-groups":@[@"group.app.example.widget"]} mutableCopy];
        NSData *profile = Provision(rootKey, root, der, grants, NO);
        NSData *store = Provision(rootKey, root, der, grants, YES);
        grants[@"application-identifier"] = @"TEST123456.app.other.*";
        NSData *other = Provision(rootKey, root, der, grants, NO);
        grants[@"application-identifier"] = @"TEST123456.app.example.*";
        grants[@"com.apple.security.application-groups"] = @[@"group.app.example.widget", @"group.unrelated"];
        NSData *ambiguous = Provision(rootKey, root, der, grants, NO);
        [grants removeObjectForKey:@"com.apple.security.application-groups"];
        NSData *groupLess = Provision(rootKey, root, der, grants, NO);
        NSString *password = NSUUID.UUID.UUIDString;
        PKCS12 *container = PKCS12_create(password.UTF8String, NULL, key, certificate, NULL,
            NID_pbe_WithSHA1And3_Key_TripleDES_CBC, NID_pbe_WithSHA1And3_Key_TripleDES_CBC, 0, 0, 0);
        CHECK(container);
        NSData *p12 = exportP12(container);
        NSProgress *progress = [NSProgress progressWithTotalUnitCount:0];
        CHECK(!SGUpdaterSign(app, p12, password, profile, identifier, YES, progress));
        anchor = SecCertificateCreateWithData(NULL, (__bridge CFDataRef)certificateData(root));
        CHECK(anchor);
        SGUpdaterImportError failure = SGUpdaterImportNone;
        CHECK(!SGUpdaterValidateIdentity(p12, password, profile, &failure, nil) && failure == SGUpdaterImportTrust);
        issuer = SecCertificateCreateWithData(NULL, (__bridge CFDataRef)certificateData(intermediate));
        CHECK(issuer);
        X509_free(intermediate);
        X509_free(root);
        EVP_PKEY_free(rootKey);
        EVP_PKEY_free(issuerKey);
        CHECK(SGUpdaterValidateIdentity(p12, password, profile, NULL, ^BOOL(NSDictionary *info, SecIdentityRef identity, NSArray *chain) {
            cancelNativeImage([[SGZSign alloc] initWithIdentity:identity certificates:chain
                team:info[@"Entitlements"][@"com.apple.developer.team-identifier"]], app);
            return chain.count == 3 && CFEqual((__bridge CFTypeRef)chain[1], issuer) && CFEqual((__bridge CFTypeRef)chain.lastObject, anchor);
        }));
        CHECK(!SGUpdaterSign(app, p12, NSUUID.UUID.UUIDString, profile, identifier, YES, progress));
        CHECK(!SGUpdaterSign(app, p12, password, profile, @"app.other.music", YES, progress));
        CHECK(!SGUpdaterSign(app, p12, password, other, identifier, YES, progress));
        CHECK(!SGUpdaterSign(app, p12, password, store, identifier, NO, progress));
        CHECK(!SGUpdaterSign(app, p12, password, ambiguous, identifier, YES, progress));
        CHECK(!SGUpdaterSign(app, p12, password, groupLess, identifier, YES, progress));
        NSURL *existingSeal = [app URLByAppendingPathComponent:@"Frameworks/Library.framework/_CodeSignature/CodeResources"];
        CHECK([[NSString stringWithContentsOfURL:existingSeal encoding:NSUTF8StringEncoding error:nil] isEqual:@"stale\n"]);
        NSURL *cancelWork = [SGUpdaterWorkRoot() URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSURL *cancelPayload = [cancelWork URLByAppendingPathComponent:@"Payload"];
        NSURL *cancelApp = [cancelPayload URLByAppendingPathComponent:@"Spotify.app"];
        NSURL *plugin = [cancelApp URLByAppendingPathComponent:@"PlugIns/OpenInRetrine.appex"];
        CHECK([NSFileManager.defaultManager createDirectoryAtURL:cancelPayload withIntermediateDirectories:YES attributes:nil error:nil]);
        CHECK([NSFileManager.defaultManager copyItemAtURL:plain toURL:cancelApp error:nil]);
        NSData *large = [NSMutableData dataWithLength:4 << 20];
        CHECK([large writeToURL:[plugin URLByAppendingPathComponent:@"resource"] atomically:YES]);
        cancelHash = [NSProgress progressWithTotalUnitCount:0];
        CHECK(!SGUpdaterSign(cancelApp, p12, password, groupLess, identifier, YES, cancelHash));
        CHECK(cancelHash.cancelled && hashedBytes < large.length);
        cancelHash = nil;
        CHECK(![NSFileManager.defaultManager fileExistsAtPath:[plugin URLByAppendingPathComponent:@"_CodeSignature/CodeResources"].path]);
        CHECK(![NSFileManager.defaultManager fileExistsAtPath:[cancelApp URLByAppendingPathComponent:@"embedded.mobileprovision"].path]);
        CHECK([NSFileManager.defaultManager removeItemAtURL:cancelWork error:nil]);
        for (OmittedParameters omit = CertificatePRF; omit <= BothPRFs; omit++) {
            NSData *variant = exportP12(omittedP12(key, certificate, password, omit, EVP_sha256()));
            NSURL *work = [SGUpdaterWorkRoot() URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
            NSURL *payload = [work URLByAppendingPathComponent:@"Payload"];
            NSURL *copy = [payload URLByAppendingPathComponent:@"Spotify.app"];
            CHECK([NSFileManager.defaultManager createDirectoryAtURL:payload withIntermediateDirectories:YES attributes:nil error:nil]);
            CHECK([NSFileManager.defaultManager copyItemAtURL:plain toURL:copy error:nil]);
            CHECK(SGUpdaterSign(copy, variant, password, groupLess, identifier, YES, progress));
        }
        X509_free(certificate);
        EVP_PKEY_free(key);
        CHECK(SGUpdaterSign(app, p12, password, profile, identifier, YES, progress));
        CHECK(SGUpdaterSign(plain, berP12(p12), password, groupLess, identifier, YES, progress));
        CHECK([profile isEqual:[NSData dataWithContentsOfURL:[ext URLByAppendingPathComponent:@"embedded.mobileprovision"]]]);
        CFRelease(anchor);
        CFRelease(issuer);
    }
}
