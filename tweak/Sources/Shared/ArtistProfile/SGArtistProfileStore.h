#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Shared/Account/SGAccountScope.h"

extern NSNotificationName const SGArtistProfileDidChange;

// Retain for the lifetime of any player reading the URL.
@interface SGArtistProfile : NSObject
@property (nonatomic, readonly) UIImage *poster;
@property (nonatomic, readonly) NSURL *video;
+ (instancetype)forArtist:(NSString *)uri;
+ (NSArray<NSString *> *)artistsForAccount:(SGAccountScope *)scope;
+ (UIImage *)avatarForArtist:(NSString *)uri account:(SGAccountScope *)scope;
@end

@interface SGArtistProfileEdit : NSObject
+ (instancetype)begin:(NSString *)uri account:(SGAccountScope *)account;
// Synchronous, off main, while the picker still grants access.
- (BOOL)importFile:(NSURL *)file type:(UTType *)type;
- (BOOL)remove;
@end

typedef NS_ENUM(NSInteger, SGProfileClearResult) {
    SGProfileClearFailed, SGProfileClearComplete, SGProfileClearIncomplete
};
BOOL SGArtistProfileUsage(SGAccountScope *account, NSUInteger *count, uint64_t *bytes);
SGProfileClearResult SGArtistProfilesClear(SGAccountScope *account);
