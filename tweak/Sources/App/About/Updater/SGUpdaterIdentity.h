#import <Foundation/Foundation.h>
#import <Security/Security.h>

FOUNDATION_EXPORT NSDictionary *SGUpdaterValidateIdentity(NSData *p12, NSString *password, NSData *profile,
    BOOL (^use)(NSDictionary *verifiedProfile, SecIdentityRef identity, NSArray *chain));
