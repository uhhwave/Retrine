// Spotify's existing spclient transport, shared by album counts and Music Haptics.
#import <Foundation/Foundation.h>
#import "Shared/AdBlock/Protobuf.h"

typedef void (^SGSpotifyMetadataReply)(NSData *data, NSInteger status, NSError *error);
static const NSUInteger SGSpotifyMetadataMaxResponseBytes = 2 * 1024 * 1024;
// A nil body is an album JSON GET; a body is an extended-metadata protobuf POST.
// Only the two metadata endpoints are accepted. Transfers use an ephemeral session, refuse
// redirects and stop at 2 MiB. Completion is asynchronous; valid transfers finish on the delegate queue.
// The returned action cancels this transfer, including a pending wait for headers.
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done);
dispatch_block_t SGSpotifyMetadataRequestAllowConstrained(NSString *path, NSData *body, BOOL allowConstrained,
                                                          SGSpotifyMetadataReply done);

// The common BatchedEntityRequest wire shape. Inline so Foundation-only consumers of the
// codec (including the existing haptics harness) need not link the authenticated transport.
static inline NSData *SGSpotifyExtensionRequest(NSArray<NSString *> *uris, NSArray<NSNumber *> *kinds) {
    NSMutableArray *entities = [NSMutableArray array];
    for (NSString *uri in uris) {
        NSMutableArray *entity = [NSMutableArray arrayWithObject:SGPBString(1, uri)];
        for (NSNumber *kind in kinds) {
            [entity addObject:SGPBBytes(2, SGPBSerialize(@[SGPBVarint(1, kind.unsignedLongLongValue)]))];
        }
        [entities addObject:SGPBBytes(2, SGPBSerialize(entity))];
    }
    return SGPBSerialize(entities);
}
#define SGSpotifyExtendedMetadataPath @"/extended-metadata/v0/extended-metadata"

// DJ requests wait for the current account's headers, including catalog lookups for a set.
void SGSpotifyDJMetadata(NSData *body, SGSpotifyMetadataReply done);
void SGSpotifyRecentPlays(SGSpotifyMetadataReply done);

// What Spotify's server answers to `path` as JSON, nil when it could not be read, and the status, 0 for no answer.
// `done` runs on the main queue.
void SGSpotifyJSON(NSString *path, void (^done)(id json, NSInteger status));
// What Spotify's search answers to `words` as a protobuf message, best first, nil when it could not be asked. `types` is
// what to look for: any of artist, track, album and playlist, with commas between. `done` runs on the main queue.
void SGSpotifySearch(NSString *types, NSString *words, void (^done)(NSData *answer));

// The address of the artist, album or other `type` with the 16 byte id a message names it by, nil for another length.
static inline NSString *SGMetadataURI(NSString *type, NSData *identifier) {
    if (identifier.length != 16) return nil;
    static const char digits[] = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
    uint8_t number[16];
    [identifier getBytes:number length:sizeof number];
    char text[23] = {0};
    for (int at = 21; at >= 0; at--) {   // the number divided by 62, for each digit from the last
        unsigned rest = 0;
        for (int i = 0; i < 16; i++) {
            rest = rest << 8 | number[i];
            number[i] = (uint8_t)(rest / 62);
            rest %= 62;
        }
        text[at] = digits[rest];
    }
    return [NSString stringWithFormat:@"spotify:%@:%s", type, text];
}
