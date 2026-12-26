// What ListeningStats.x takes from Shared/Player/PlayerState.x and Spotify: the observer is kept so main.m can
// report states to it, and the player's classes are plain objects main.m fills through KVC.
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "../../harness-fail.h"

BOOL SGPlayerPlaybackIsRemote(void) { return NO; }
NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"SGPlayerPlaybackLocationDidChangeNotification";
NSNotificationName const SGAccountDidChange = @"Harness.account";
@implementation SGAccountScope
+ (instancetype)current { return nil; }
@end
void SGSpotifyRecentPlays(SGSpotifyMetadataReply done) {
    HARNESS_FAIL(@"unexpected recents request without an account");
}
void SGSpotifyDJMetadata(NSData *body, SGSpotifyMetadataReply done) {
    HARNESS_FAIL(@"unexpected track metadata request without an account");
}

@implementation SPTPlayerTrack
@end

@implementation SPTPlayerState
@end

@implementation SPTPlayerOptions
@end

id<SGPlayerStateObserver> SGHarnessObserver;

void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    SGHarnessObserver = observer;
}

NSString *SGURIString(id uri) {
    return [uri isKindOfClass:NSString.class] ? uri : nil;
}
