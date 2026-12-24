#import "SGShowCover.h"
#import "SGSpotifyTrack.h"

// spotify.metadata.Show.cover_image, ImageGroup.image, Image.file_id and .width.
enum { kShowCover = 69, kGroupImage = 1, kImageFile = 1, kImageWidth = 3 };

NSString *SGShowCoverIn(NSData *reply, NSString *showURI) {
    __block NSData *file = nil;
    __block uint64_t widest = 0;
    SGSpotifyVisitEntities(reply, [NSSet setWithObject:showURI], SGMetadataShow, @"Show", ^BOOL(NSString *uri, NSArray<SGPBField *> *message) {
        for (SGPBField *image in SGTrackFields(SGTrackMessage(message, kShowCover), kGroupImage, 2)) {
            NSArray<SGPBField *> *fields = SGPBParse(image.payload);
            NSData *candidate = SGPBFirst(fields, kImageFile).payload;
            // A sint32, so twice the width: the order is the same.
            uint64_t width = SGPBFirst(fields, kImageWidth).varint;
            if (candidate.length != 20 || (file && width <= widest)) continue;
            file = candidate;
            widest = width;
        }
        return YES;
    });
    if (!file) return nil;
    NSMutableString *digits = [NSMutableString string];
    const uint8_t *bytes = file.bytes;
    for (NSUInteger i = 0; i < file.length; i++) [digits appendFormat:@"%02x", bytes[i]];
    return digits;
}
