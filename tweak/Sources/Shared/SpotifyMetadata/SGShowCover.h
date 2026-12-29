// The covers in what Spotify's server says of a podcast and of a song.
// Foundation only, for harness/haptics/track.m.
#import <Foundation/Foundation.h>
#import "Shared/AdBlock/Protobuf.h"

@class UIImage;
enum { SGMetadataShow = 11, SGMetadataEpisode = 12 };
// All answer the picture's id at i.scdn.co, 40 hex digits; nil without one. The show's is the largest, out of a reply with
// its SGMetadataShow.
NSString *SGShowCoverIn(NSData *reply, NSString *showURI);
// The album's picture in a song's SGSpotifyTrackV4 message: the first Spotify names, 300 pixels wide.
NSString *SGTrackCoverIn(NSArray<SGPBField *> *track);
// An episode's own picture in its Episode message, the smallest that fills a row of a list.
NSString *SGEpisodeCoverIn(NSArray<SGPBField *> *episode);
void SGSpotifyShowCover(NSString *showURI, void (^done)(UIImage *cover));
