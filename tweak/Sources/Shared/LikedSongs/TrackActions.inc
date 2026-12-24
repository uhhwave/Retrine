#import "Core/SGLocalize.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/Navigation/Links.h"

static BOOL SGAddTracksToPlaylist(NSArray<NSString *> *tracks) {
    NSURLComponents *components = [NSURLComponents componentsWithString:@"spotify:add-to-playlist"];
    components.queryItems = @[[NSURLQueryItem queryItemWithName:@"entities" value:[tracks componentsJoinedByString:@","]]];
    return SGOpenSpotifyURI(components.URL);
}

static void SGQueueTracksWithConfirmation(NSArray<NSString *> *tracks, UIWindow *window, dispatch_block_t success) {
    SGQueueTrackURIs(tracks, ^(BOOL queued) {
        if (queued) {
            if (success) success();
            SGShowQueueConfirmation(window, nil);
        }
        else [SGGlassNotice showIn:window
            title:SGL(@"liked.queue_failed", @"Couldn’t confirm the selection was queued. Check the queue before trying again.")
            detail:nil symbol:@"exclamationmark.circle"];
    });
}
