#import <Foundation/Foundation.h>
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

#define SGKeyArtistAIBadge @"retrine.artist.aiBadge"
#define SGKeyArtistAIOverrides @"retrine.artist.aiOverrides"

static inline BOOL SGArtistAIOverrideValid(NSString *uri, id value) {
    return SGSpotifyValidURI(uri, @"artist") && [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}

static inline BOOL SGArtistAIOverridesValid(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return NO;
    for (id uri in value) if (!SGArtistAIOverrideValid(uri, value[uri])) return NO;
    return YES;
}

BOOL SGArtistAINativeMarker(NSString *marker);
BOOL SGArtistAIDisclosed(NSString *text);
BOOL SGArtistIsAI(NSString *uri, NSDictionary *overrides, BOOL native, BOOL disclosed);
void SGArtistSetAIOverride(NSString *uri, BOOL marked);
