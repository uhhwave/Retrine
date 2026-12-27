#import "SGUpdaterCertificate.h"
#import "SGUpdaterAccess.h"
#import "SGUpdaterIdentity.h"

extern SecPolicyRef SecPolicyCreateiPhoneProvisioningProfileSigning(void);
extern OSStatus SecCMSVerifyCopyDataAndAttributes(CFDataRef, CFDataRef, CFTypeRef, SecTrustRef *, CFDataRef *, CFDictionaryRef *);
extern CFAbsoluteTime SecCertificateNotValidBefore(SecCertificateRef);
extern CFAbsoluteTime SecCertificateNotValidAfter(SecCertificateRef);

static id plist(NSData *data) {
    return [data isKindOfClass:NSData.class] ?
        [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL] : nil;
}

static NSData *encode(id value) {
    return [NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
}

static NSDictionary *verifiedProfile(NSData *data) {
    SecPolicyRef policy = SecPolicyCreateiPhoneProvisioningProfileSigning();
    if (!policy) return nil;
    CFDataRef content = NULL;
    SecTrustRef trust = NULL;
    OSStatus status = SecCMSVerifyCopyDataAndAttributes((__bridge CFDataRef)data, NULL, policy, &trust, &content, NULL);
    CFRelease(policy);
    BOOL trusted = status == errSecSuccess && trust && SecTrustEvaluateWithError(trust, NULL);
    if (trust) CFRelease(trust);
    NSData *payload = CFBridgingRelease(content);
    id profile = trusted ? plist(payload) : nil;
    return [profile isKindOfClass:NSDictionary.class] ? profile : nil;
}

static BOOL nonempty(id value) {
    return [value isKindOfClass:NSString.class] && [value length];
}

static BOOL strings(id values) {
    if (![values isKindOfClass:NSArray.class] || ![values count]) return NO;
    for (id item in values) if (!nonempty(item)) return NO;
    return YES;
}

static BOOL wildcard(NSString *pattern) {
    return [pattern isEqual:@"*"] || [pattern hasSuffix:@".*"];
}

static NSString *bundlePattern(NSDictionary *profile, NSDictionary *entitlements) {
    NSString *app = entitlements[@"application-identifier"];
    NSArray *teams = profile[@"TeamIdentifier"], *prefixes = profile[@"ApplicationIdentifierPrefix"];
    if (!nonempty(app) || !strings(prefixes) || !strings(teams) ||
        ![teams containsObject:entitlements[@"com.apple.developer.team-identifier"]]) return nil;
    NSRange separator = [app rangeOfString:@"."];
    if (separator.location == NSNotFound || ![prefixes containsObject:[app substringToIndex:separator.location]]) return nil;
    NSString *pattern = [app substringFromIndex:NSMaxRange(separator)];
    if ([pattern isEqual:@"*"] || SGUpdaterValidBundleID(pattern)) return pattern;
    if ([pattern hasSuffix:@".*"] && SGUpdaterValidBundleID([pattern substringToIndex:pattern.length - 2])) return pattern;
    return nil;
}

static NSString *installKind(NSDictionary *profile, NSDictionary *entitlements) {
    id devices = profile[@"ProvisionedDevices"];
    id all = profile[@"ProvisionsAllDevices"], debug = entitlements[@"get-task-allow"];
    if ((all && CFGetTypeID((__bridge CFTypeRef)all) != CFBooleanGetTypeID()) ||
        (debug && CFGetTypeID((__bridge CFTypeRef)debug) != CFBooleanGetTypeID())) return nil;
    if ([all boolValue]) return devices || [debug boolValue] ? nil : @"enterprise";
    if (devices) return strings(devices) ? ([debug boolValue] ? @"development" : @"adhoc") : nil;
    return [debug boolValue] ? nil : @"store";
}

static BOOL widgetGroups(NSDictionary *entitlements) {
    NSArray *groups = entitlements[@"com.apple.security.application-groups"];
    return strings(groups) && groups.count == 1 && [groups.firstObject hasPrefix:@"group."] && SGUpdaterValidBundleID(groups.firstObject);
}

NSDictionary *SGUpdaterValidateIdentity(NSData *p12, NSString *password, NSData *profile, SGUpdaterImportError *error,
    BOOL (^use)(NSDictionary *verifiedProfile, SecIdentityRef identity, NSArray *chain)) {
    if (error) *error = SGUpdaterImportProfile;
    if (![profile isKindOfClass:NSData.class] || !profile.length) return nil;
    NSDictionary *info = verifiedProfile(profile);
    NSDictionary *entitlements = info[@"Entitlements"];
    NSDate *expires = info[@"ExpirationDate"], *created = info[@"CreationDate"];
    NSArray *certificates = info[@"DeveloperCertificates"];
    if (![entitlements isKindOfClass:NSDictionary.class] || !strings(info[@"Platform"]) ||
        ![info[@"Platform"] containsObject:@"iOS"] || ![certificates isKindOfClass:NSArray.class] || !certificates.count ||
        ![created isKindOfClass:NSDate.class] || created.timeIntervalSinceNow > 0 ||
        ![expires isKindOfClass:NSDate.class] || expires.timeIntervalSinceNow <= 0) return nil;
    NSString *pattern = bundlePattern(info, entitlements), *kind = installKind(info, entitlements);
    if (!pattern || !kind || (use && [kind isEqual:@"store"])) return nil;

    if (error) *error = SGUpdaterImportP12;
    if (![p12 isKindOfClass:NSData.class] || !p12.length || ![password isKindOfClass:NSString.class]) return nil;
    __attribute__((objc_precise_lifetime)) NSArray *items = SGUpdaterImportIdentities(p12, password);
    SecIdentityRef identity = NULL;
    NSArray *chain = nil;
    SGUpdaterImportError failure = SGUpdaterImportP12;
    for (NSDictionary *item in items) {
        SecIdentityRef candidate = (__bridge SecIdentityRef)item[(__bridge id)kSecImportItemIdentity];
        if (!candidate) continue;
        if (failure == SGUpdaterImportP12) failure = SGUpdaterImportCertificate;
        SecCertificateRef cert = NULL;
        if (SecIdentityCopyCertificate(candidate, &cert) != errSecSuccess) continue;
        id leaf = CFBridgingRelease(cert);
        NSData *der = CFBridgingRelease(SecCertificateCopyData(cert));
        if (!der || ![certificates containsObject:der] || SecCertificateNotValidBefore(cert) > CFAbsoluteTimeGetCurrent() ||
            SecCertificateNotValidAfter(cert) <= CFAbsoluteTimeGetCurrent()) continue;

        // PKCS#12's Basic X.509 policy disables issuer retrieval. Only allow it for a profile-authorized leaf.
        failure = SGUpdaterImportTrust;
        SecTrustRef trust = (__bridge SecTrustRef)item[(__bridge id)kSecImportItemTrust];
        if (!trust || SecTrustSetNetworkFetchAllowed(trust, true) || !SecTrustEvaluateWithError(trust, NULL)) continue;
        NSArray *evaluated = CFBridgingRelease(SecTrustCopyCertificateChain(trust));
        if (![leaf isEqual:evaluated.firstObject]) continue;
        if (identity && ![leaf isEqual:chain.firstObject]) {
            if (error) *error = SGUpdaterImportCertificate;
            return nil;
        }
        identity = candidate;
        chain = evaluated;
    }
    if (!identity) {
        if (error) *error = failure;
        return nil;
    }
    SecCertificateRef leaf = (__bridge SecCertificateRef)chain.firstObject;
    NSString *name = CFBridgingRelease(SecCertificateCopySubjectSummary(leaf));
    CFAbsoluteTime end = SecCertificateNotValidAfter(leaf);
    if (error) *error = SGUpdaterImportCertificate;
    if (!nonempty(name) || (use && !use(info, identity, chain))) return nil;
    if (error) *error = SGUpdaterImportNone;
    BOOL extensions = ![kind isEqual:@"store"] && wildcard(pattern);
    return @{@"name": name, @"pattern": pattern, @"kind": kind,
             @"expiration": [expires earlierDate:[NSDate dateWithTimeIntervalSinceReferenceDate:end]],
             @"extensions": @(extensions), @"widgets": @(extensions && widgetGroups(entitlements))};
}

static NSMutableDictionary *query(NSString *account) {
    NSString *app = SGUpdaterAccessGroup();
    if (!app) return nil;
    NSMutableDictionary *q = [@{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                                (__bridge id)kSecAttrService: @"app.retrine.updater.identity",
                                (__bridge id)kSecAttrAccessGroup: app,
                                (__bridge id)kSecAttrSynchronizable: @NO} mutableCopy];
    if (account) q[(__bridge id)kSecAttrAccount] = account;
    return q;
}

@implementation SGUpdaterCertificate

- (instancetype)initWithIdentifier:(NSString *)account metadata:(NSDictionary *)metadata {
    if (!nonempty(account) || ![metadata isKindOfClass:NSDictionary.class] || !nonempty(metadata[@"name"]) ||
        !nonempty(metadata[@"pattern"]) || !nonempty(metadata[@"kind"]) ||
        ![metadata[@"extensions"] isKindOfClass:NSNumber.class] ||
        ![metadata[@"expiration"] isKindOfClass:NSDate.class] || ![metadata[@"widgets"] isKindOfClass:NSNumber.class]) return nil;
    if ((self = [super init])) {
        _identifier = account;
        _name = metadata[@"name"];
        _pattern = metadata[@"pattern"];
        _kind = metadata[@"kind"];
        _expiration = metadata[@"expiration"];
        _canKeepExtensions = [metadata[@"extensions"] boolValue];
        _canKeepWidgets = [metadata[@"widgets"] boolValue];
    }
    return self;
}

- (BOOL)allowsBundleID:(NSString *)bundleID {
    if (!SGUpdaterValidBundleID(bundleID)) return NO;
    if (!wildcard(_pattern)) return [_pattern isEqual:bundleID];
    return [_pattern isEqual:@"*"] || [bundleID hasPrefix:[_pattern substringToIndex:_pattern.length - 1]];
}

+ (NSArray<SGUpdaterCertificate *> *)all {
    NSMutableDictionary *q = query(nil);
    if (!q) return nil;
    q[(__bridge id)kSecReturnAttributes] = @YES;
    q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitAll;
    CFTypeRef found = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)q, &found);
    NSArray *entries = CFBridgingRelease(found);
    if (status == errSecItemNotFound) return @[];
    if (status != errSecSuccess) return nil;
    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *entry in entries) {
        SGUpdaterCertificate *item = [[self alloc] initWithIdentifier:entry[(__bridge id)kSecAttrAccount]
                                                           metadata:plist(entry[(__bridge id)kSecAttrGeneric])];
        if (item) [result addObject:item];
    }
    return result;
}

+ (instancetype)importP12:(NSData *)p12 password:(NSString *)password profile:(NSData *)profile
                 progress:(NSProgress *)progress error:(SGUpdaterImportError *)error {
    @autoreleasepool {
        if (progress.cancelled) return nil;
        NSDictionary *metadata = SGUpdaterValidateIdentity(p12, password, profile, error, nil);
        if (!metadata || progress.cancelled) return nil;
        NSString *account = NSUUID.UUID.UUIDString;
        NSDictionary *scope = query(account);
        if (!scope) {
            if (error) *error = SGUpdaterImportAccess;
            return nil;
        }
        NSMutableDictionary *q = [scope mutableCopy];
        q[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly;
        q[(__bridge id)kSecAttrGeneric] = encode(metadata);
        q[(__bridge id)kSecValueData] = encode(@[p12, password, profile]);
        SGUpdaterCertificate *item = [[self alloc] initWithIdentifier:account metadata:metadata];
        if (!item || progress.cancelled) return nil;
        OSStatus status = SecItemAdd((__bridge CFDictionaryRef)q, NULL);
        if (status == errSecNotAvailable) {
            q[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
            status = SecItemAdd((__bridge CFDictionaryRef)q, NULL);
        }
        if (status != errSecSuccess) {
            if (error) *error = status == errSecMissingEntitlement ? SGUpdaterImportAccess : SGUpdaterImportKeychain;
            return nil;
        }
        if (progress.cancelled) {
            OSStatus status = SecItemDelete((__bridge CFDictionaryRef)scope);
            if (status == errSecSuccess || status == errSecItemNotFound) return nil;
            // A committed item still needs the caller's cancellation rollback and removal error UI.
        }
        return item;
    }
}

- (BOOL)remove {
    if (!_identifier) return NO;
    NSDictionary *q = query(_identifier);
    return q && SecItemDelete((__bridge CFDictionaryRef)q) == errSecSuccess;
}

- (BOOL)withCredentials:(BOOL (^)(NSData *, NSString *, NSData *))use {
    @autoreleasepool {
        if (!use || !_identifier || _expiration.timeIntervalSinceNow <= 0 || [_kind isEqual:@"store"]) return NO;
        NSMutableDictionary *q = query(_identifier);
        if (!q) return NO;
        q[(__bridge id)kSecReturnData] = @YES;
        CFTypeRef found = NULL;
        OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)q, &found);
        NSData *data = CFBridgingRelease(found);
        if (status != errSecSuccess) return NO;
        NSArray *values = plist(data);
        if (![values isKindOfClass:NSArray.class] || values.count != 3) return NO;
        NSDictionary *metadata = SGUpdaterValidateIdentity(values[0], values[1], values[2], NULL, nil);
        return [_pattern isEqual:metadata[@"pattern"]] && [_kind isEqual:metadata[@"kind"]] &&
            _canKeepExtensions == [metadata[@"extensions"] boolValue] &&
            _canKeepWidgets == [metadata[@"widgets"] boolValue] && use(values[0], values[1], values[2]);
    }
}

@end
