#import "Shared/Player/SongMenu.h"

#define SGKeyTrackColors @"spotifyglass.trackColors"
#define SGTrackColorsGlobal @"global"
#define SGTrackColorTitle @"title"
#define SGTrackColorArtist @"artist"

static inline NSString *SGTrackColorSubject(NSString *uri) {
    uri = SGSongMenuCanonicalURI(uri);
    if (SGSpotifyValidURI(uri, @"album")) return uri;
    if (!SGSongMenuTrack(uri)) return nil;
    if ([uri hasPrefix:@"spotify:local:"]) {
        NSString *seconds = [uri componentsSeparatedByString:@":"].lastObject;
        if (![seconds length] || [seconds rangeOfCharacterFromSet:
            [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location != NSNotFound) return nil;
    }
    return uri;
}

extern NSNotificationName const SGTrackColorsChanged;
extern const NSUInteger SGTrackColorsLimit;
BOOL SGTrackColorsValid(id snapshot);
NSDictionary *SGTrackColors(void);
void SGReloadTrackColors(void);
NSNumber *SGTrackColorRGB(NSString *field, NSString *track, NSString *album);
BOOL SGTrackColorsFullFor(NSString *subject);
BOOL SGSetTrackColor(NSString *subject, NSString *field, NSNumber *rgb);
