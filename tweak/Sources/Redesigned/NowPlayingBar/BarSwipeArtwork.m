#import "BarSwipe.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/Player/PlayerState.h"

@implementation SGRBarSwipe (NativeArtwork)
- (SGRBarCoverOwnership)ownershipOf:(UIImageView *)host forTrack:(SPTPlayerTrack *)track {
    NSString *digest = SGAlbumCoverDigest(host.image);
    if ((digest && [SGAlbumCoverMetadataKeys(track.metadata) containsObject:digest]) ||
        SGAlbumCoverShowsSelection(host, [track.URI description], SGTrackAlbumURI(track))) return SGRBarCoverOwned;
    return digest ? SGRBarCoverMismatch : SGRBarCoverUntagged;
}
@end
