#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT BOOL SGUpdaterSign(NSURL *app, NSData *p12, NSString *password,
                                    NSData *profile, NSString *bundleID, BOOL keepExtensions);

NS_ASSUME_NONNULL_END
