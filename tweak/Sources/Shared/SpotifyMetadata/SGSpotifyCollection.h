#import "Shared/Account/SGAccountScope.h"
#import "SGSpotifyMetadata.h"

@interface SGAccountScope (Collection)
- (NSData *)artistPageRequestAfter:(NSString *)cursor limit:(NSUInteger)limit;
@end

dispatch_block_t SGSpotifyReadArtistPage(NSData *body, SGSpotifyMetadataReply done);
