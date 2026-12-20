#import "SGSpotifyMetadata.h"
#import "SGSpotifyAlbumIdentity.h"

enum { SGSpotifyCountBatchLimit = 500 };
typedef void (^SGSpotifyCountTransport)(NSString *path, NSData *body, SGSpotifyMetadataReply done);
typedef void (^SGSpotifyCountsReply)(NSDictionary<NSString *, NSNumber *> *counts);

NSString *SGSpotifyTrackFromMenu(NSString *identifier);
NSDictionary<NSString *, NSNumber *> *SGSpotifyCountsInReply(NSData *data, NSArray<NSString *> *tracks);
void SGSpotifyFetchCounts(NSArray<NSString *> *tracks, SGSpotifyCountTransport transport,
                          dispatch_queue_t queue, SGSpotifyCountsReply done);

// Owned by the caller's serial utility queue. Album entries retain the AlbumCounts.plist format.
@interface SGSpotifyCountsCache : NSObject
- (instancetype)initWithURL:(NSURL *)url albums:(BOOL)albums;
- (NSDictionary *)countsForURI:(NSString *)uri;
- (void)storeCounts:(NSDictionary *)counts forURI:(NSString *)uri;
- (void)save;
@end

@interface SGSpotifyTrackCounts : NSObject
+ (instancetype)shared;
- (instancetype)initWithCacheURL:(NSURL *)url transport:(SGSpotifyCountTransport)transport;
// Both registration and delivery run on main. A detached or reused row drops out before dispatch.
- (void)loadTrack:(NSString *)uri current:(BOOL (^)(void))current completion:(void (^)(NSNumber *count))done;
@end
