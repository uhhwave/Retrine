#import "TrackArtists.h"

static inline NSString *SGSongMenuMetadataArtists(NSDictionary *metadata) {
    if (![metadata isKindOfClass:NSDictionary.class]) return nil;
    NSString *lead = metadata[@"artist_name"];
    return SGTrackArtists(nil, metadata) ?: ([lead isKindOfClass:NSString.class] ? lead : nil);
}

static inline NSString *SGSongMenuCredit(NSString *preferred, NSString *other) {
    if (!preferred.length) return other;
    return [other hasPrefix:[preferred stringByAppendingString:@", "]] ? other : preferred;
}
