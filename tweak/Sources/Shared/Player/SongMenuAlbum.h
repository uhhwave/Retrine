#import <Foundation/Foundation.h>

@interface SGSongMenuRecord : NSObject
@property(nonatomic, copy) NSString *album, *albumArtist, *trackArtist, *title, *albumURI;
@end

// Owned by one visible sheet. Main thread, including delivery.
@interface SGSongMenuAlbum : NSObject
@property(nonatomic, readonly) BOOL loading;
+ (dispatch_block_t)loadTrack:(NSString *)uri completion:(void (^)(SGSongMenuRecord *))completion;
// Delivers the track first, then any additional album metadata.
- (void)load:(NSString *)uri completion:(void (^)(SGSongMenuRecord *))completion;
- (void)cancel;
@end
