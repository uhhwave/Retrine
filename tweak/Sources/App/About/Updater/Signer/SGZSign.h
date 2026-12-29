#import <Foundation/Foundation.h>
#import <Security/Security.h>

@interface SGZSign : NSObject
- (instancetype)initWithIdentity:(SecIdentityRef)identity certificates:(NSArray *)chain team:(NSString *)team;
@property(nonatomic, readonly) NSString *team;
@property(nonatomic, readonly) NSData *leafHash;
@property(nonatomic, readonly) NSData *anchorHash;
- (NSData *)cmsForCodeDirectoryHash:(NSData *)digest;
@end

NSData *SGZDEREntitlements(NSDictionary *entitlements);
NSData *SGZXML(NSDictionary *plist);
NSData *SGZHash(NSData *data);
BOOL SGZSignMachO(SGZSign *signer, NSURL *file, NSString *identifier,
                  NSData *info, NSData *resources, NSDictionary *entitlements, NSProgress *progress);
