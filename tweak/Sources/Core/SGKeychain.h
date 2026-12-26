#import <Foundation/Foundation.h>
#import <Security/Security.h>

NSString *SGKeychainRead(NSString *service, NSString *account);
OSStatus SGKeychainStore(NSString *service, NSString *account, NSString *value);
NSArray<NSString *> *SGKeychainAccounts(NSString *service);
BOOL SGKeychainForget(NSString *service);

// Replace in place: failure to save a new key must not destroy the old one.
static inline OSStatus SGStoreDeviceKey(NSDictionary *identity, NSString *key) {
    NSMutableDictionary *query = [identity mutableCopy];
    query[(__bridge id)kSecAttrSynchronizable] = @NO;
    if (!key.length) {
        OSStatus status = SecItemDelete((__bridge CFDictionaryRef)query);
        return status == errSecItemNotFound ? errSecSuccess : status;
    }
    NSDictionary *attributes = @{(__bridge id)kSecValueData:[key dataUsingEncoding:NSUTF8StringEncoding],
        (__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly};
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)attributes);
    if (status != errSecItemNotFound) return status;
    [query addEntriesFromDictionary:attributes];
    return SecItemAdd((__bridge CFDictionaryRef)query, NULL);
}
