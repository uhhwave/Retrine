#import "SGSpotifyAlbumIdentity.h"
#import "SGSpotifyTrack.h"

enum { SGSpotifyArtistV4 = 8, SGSpotifyAlbumV4 = 9 };
static const NSUInteger SGSpotifyAlbumBatchSize = 10;

static inline NSString *SGSpotifyEntityURI(NSArray *fields, NSString *kind) {
    NSData *gid = SGPBFirst(fields, 1).payload;
    if (gid.length != 16) return nil;
    const uint8_t *bytes = gid.bytes;
    __uint128_t value = 0;
    for (NSUInteger i = 0; i < gid.length; i++) value = (value << 8) | bytes[i];
    unichar digits[22];
    for (NSInteger i = 21; i >= 0; i--, value /= 62) digits[i] = [SGSpotifyBase62 characterAtIndex:value % 62];
    return [NSString stringWithFormat:@"spotify:%@:%@", kind, [NSString stringWithCharacters:digits length:22]];
}

static inline NSURL *SGSpotifyAlbumCover(NSArray *fields) {
    NSArray *images = [SGTrackFields(fields, 9, 2) arrayByAddingObjectsFromArray:SGTrackFields(SGTrackMessage(fields, 17), 1, 2)];
    NSData *selected = nil;
    for (SGPBField *entry in images) {
        NSArray *image = SGPBParse(entry.payload);
        NSData *file = SGPBFirst(image, 1).payload;
        if (file.length != 20) continue;
        uint64_t size = SGPBFirst(image, 2).varint;
        if (!selected || size == 0 || size == 2) selected = file;
        if (size == 2) break;
    }
    if (!selected) return nil;
    NSMutableString *address = [@"https://i.scdn.co/image/" mutableCopy];
    const uint8_t *bytes = selected.bytes;
    for (NSUInteger i = 0; i < selected.length; i++) [address appendFormat:@"%02x", bytes[i]];
    return [NSURL URLWithString:address];
}

static inline NSString *SGSpotifyAlbumYear(NSArray *fields) {
    uint64_t year = SGPBFirst(SGTrackMessage(fields, 6), 1).varint;
    return year && !(year & 1) && year / 2 <= 9999 ? @(year / 2).stringValue : nil;
}
