#import <MediaPlayer/MediaPlayer.h>

static inline NSString *SGNowPlayingSpotifyURI(NSDictionary *info) {
    NSString *uri = info[MPNowPlayingInfoPropertyExternalContentIdentifier];
    return [uri isKindOfClass:NSString.class] && [uri hasPrefix:@"spotify:"] ? uri : nil;
}
