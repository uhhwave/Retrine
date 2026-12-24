#import <Foundation/Foundation.h>

// Owned by one visible sheet. Main thread, including delivery.
@interface SGSongMenuAlbum : NSObject
+ (dispatch_block_t)loadTrack:(NSString *)uri completion:(void (^)(NSString *album, NSString *title, NSString *artist))completion;
- (void)load:(NSString *)uri completion:(void (^)(NSString *album))completion;
- (void)cancel;
@end
