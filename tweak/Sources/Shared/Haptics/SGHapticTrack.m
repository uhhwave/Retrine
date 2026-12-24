// SGHapticTrack.h says what this reads and where its field numbers come from.
#import "SGHapticTrack.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

// Track.external_id; ExternalId.type and .id.
enum { kTrackExternalID = 10, kExternalType = 1, kExternalID = 2 };

NSString *SGHapticISRC(NSString *code) {
    if (![code isKindOfClass:NSString.class] || code.length != 12) return nil;
    NSString *upper = code.uppercaseString;
    NSRange whole = [upper rangeOfString:@"^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$" options:NSRegularExpressionSearch];
    return whole.location == NSNotFound ? nil : upper;
}

BOOL SGHapticIsTrackURI(NSString *uri) {
    if (![uri isKindOfClass:NSString.class]) return NO;
    return [uri rangeOfString:@"^spotify:track:[0-9A-Za-z]{22}$" options:NSRegularExpressionSearch].location != NSNotFound;
}

NSData *SGHapticTrackRequest(NSString *trackURI) {
    return SGSpotifyExtensionRequest(@[trackURI], @[@(SGSpotifyTrackV4)]);
}

NSString *SGHapticISRCInReply(NSData *reply, NSString *trackURI, BOOL *answered) {
    NSArray *track = SGSpotifyTrackInReply(reply, trackURI);
    *answered = track != nil;
    return SGHapticISRCInTrack(track);
}

NSString *SGHapticISRCInTrack(NSArray *track) {
    for (SGPBField *externalField in SGTrackFields(track, kTrackExternalID, 2)) {
        NSArray<SGPBField *> *external = SGPBParse(externalField.payload);
        if ([SGPBText(SGTrackFields(external, kExternalType, 2).firstObject).lowercaseString isEqualToString:@"isrc"]) {
            NSString *isrc = SGHapticISRC(SGPBText(SGTrackFields(external, kExternalID, 2).firstObject));
            if (isrc) return isrc;
        }
    }
    return nil;
}

static id valueAt(id dictionary, NSString *key) {
    return [dictionary isKindOfClass:NSDictionary.class] ? dictionary[key] : nil;
}

NSString *SGHapticSongIn(NSArray *songs, NSString *isrc, double ms) {
    NSString *wanted = SGHapticISRC(isrc);
    if (!wanted || ms <= 0 || ![songs isKindOfClass:NSArray.class]) return nil;
    for (id song in songs) {
        id identifier = valueAt(song, @"id"), attributes = valueAt(song, @"attributes");
        id length = valueAt(attributes, @"durationInMillis"), haptics = valueAt(attributes, @"hasHaptics");
        if (![identifier isKindOfClass:NSString.class] || ![identifier length]) continue;
        if (![SGHapticISRC(valueAt(attributes, @"isrc")) isEqualToString:wanted]) continue;
        if (![length isKindOfClass:NSNumber.class] || fabs([length doubleValue] - ms) > kHapticLengthSlack) continue;
        if (![haptics isKindOfClass:NSNumber.class] || ![haptics boolValue]) continue;
        return identifier;
    }
    return nil;
}
