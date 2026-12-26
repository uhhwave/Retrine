#import <Foundation/Foundation.h>

@interface SGUpdaterCertificate : NSObject
@property(nonatomic, readonly) NSString *name;
@property(nonatomic, readonly) NSString *pattern;
@property(nonatomic, readonly) NSString *kind;
@property(nonatomic, readonly) NSString *identifier;
@property(nonatomic, readonly) NSDate *expiration;
@property(nonatomic, readonly) BOOL canKeepExtensions;
@property(nonatomic, readonly) BOOL canKeepWidgets;
- (BOOL)allowsBundleID:(NSString *)bundleID;
+ (NSArray<SGUpdaterCertificate *> *)all;
+ (instancetype)importP12:(NSData *)p12 password:(NSString *)password profile:(NSData *)profile progress:(NSProgress *)progress;
- (BOOL)remove;
- (BOOL)withCredentials:(BOOL (^)(NSData *p12, NSString *password, NSData *profile))use;
@end
