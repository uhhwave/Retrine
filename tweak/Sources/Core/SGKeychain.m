#import "SGKeychain.h"

static NSDictionary *query(NSString *service, NSString *account) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: service, (__bridge id)kSecAttrAccount: account};
}

NSString *SGKeychainRead(NSString *service, NSString *account) {
    NSMutableDictionary *asked = [query(service, account) mutableCopy];
    asked[(__bridge id)kSecReturnData] = @YES;
    asked[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef data = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)asked, &data) != errSecSuccess || !data) return nil;
    return [[NSString alloc] initWithData:(__bridge_transfer NSData *)data encoding:NSUTF8StringEncoding];
}

OSStatus SGKeychainStore(NSString *service, NSString *account, NSString *value) {
    return SGStoreDeviceKey(query(service, account), value);
}

NSArray<NSString *> *SGKeychainAccounts(NSString *service) {
    NSDictionary *asked = @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrService: service,
                            (__bridge id)kSecReturnAttributes: @YES, (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitAll};
    CFTypeRef found = NULL;
    NSMutableArray<NSString *> *accounts = [NSMutableArray array];
    if (SecItemCopyMatching((__bridge CFDictionaryRef)asked, &found) == errSecSuccess && found) {
        for (NSDictionary *attributes in (__bridge_transfer NSArray *)found) {
            NSString *account = attributes[(__bridge id)kSecAttrAccount];
            if (account) [accounts addObject:account];
        }
    }
    return accounts;
}

BOOL SGKeychainForget(NSString *service) {
    OSStatus status = SecItemDelete((__bridge CFDictionaryRef)@{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                                                               (__bridge id)kSecAttrService: service});
    return status == errSecSuccess || status == errSecItemNotFound;
}
