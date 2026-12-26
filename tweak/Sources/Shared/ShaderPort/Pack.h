#import <Foundation/Foundation.h>

@interface CloverPack : NSObject
@property (nonatomic) NSUInteger player, lyrics, lockScreen, tabBar, failed;
@property (nonatomic, copy) NSString *problem;
@end

// A draft returns nil without a problem so the WGSL importer can read it.
CloverPack *CloverInstallPack(NSData *zip, NSString **problem);
