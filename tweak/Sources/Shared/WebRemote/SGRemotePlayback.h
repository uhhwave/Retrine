#import "Headers/SPTPlayer.h"
#import "Shared/Lyrics/Lyrics.h"

NSDictionary *SGRemoteTrack(SPTPlayerTrack *track, NSString *uri, NSString *uid, NSURL *artwork);
NSDictionary *SGRemoteLyrics(NSArray<SGKaraokeLine *> *lines, NSInteger delay);
NSDictionary *SGRemotePlayback(SPTPlayerState *state, NSDictionary *track, NSString *trackID, NSInteger position,
                               float volume, NSArray *queue, NSDictionary *lyrics);
BOOL SGRemotePerform(NSDictionary *command, id<SPTPlayer> player, SPTPlayerState *state,
                     NSArray<SPTPlayerTrack *> *queue, BOOL (^volume)(NSNumber *level, BOOL up));
