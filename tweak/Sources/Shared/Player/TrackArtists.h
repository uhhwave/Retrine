#import "Headers/SPTPlayer.h"

// artistName can be only the lead. Use the structured credits when Spotify supplied them.
static inline NSString *SGTrackArtists(SPTPlayerTrack *track, NSDictionary *metadata) {
    if (![metadata isKindOfClass:NSDictionary.class]) return track.artistName;
    NSString *lead = metadata[@"artist_name"];
    if (![lead isKindOfClass:NSString.class] || !lead.length || !metadata[@"artist_name:1"]) return track.artistName;
    NSMutableArray *names = [NSMutableArray arrayWithObject:lead];
    for (NSUInteger i = 1; ; i++) {
        NSString *name = metadata[[NSString stringWithFormat:@"artist_name:%lu", (unsigned long)i]];
        if (![name isKindOfClass:NSString.class] || !name.length) break;
        [names addObject:name];
    }
    return [names componentsJoinedByString:@", "];
}
