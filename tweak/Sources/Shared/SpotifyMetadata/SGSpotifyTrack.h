#import "SGSpotifyMetadata.h"

static const uint64_t SGSpotifyTrackV4 = 10;

static inline NSArray<SGPBField *> *SGTrackFields(NSArray<SGPBField *> *fields, uint32_t number, uint8_t wire) {
    NSMutableArray *found = [NSMutableArray array];
    for (SGPBField *field in fields) {
        if (field.number == number && field.wire == wire) [found addObject:field];
    }
    return found;
}

static inline NSArray<SGPBField *> *SGTrackMessage(NSArray<SGPBField *> *fields, uint32_t number) {
    SGPBField *field = SGTrackFields(fields, number, 2).firstObject;
    return field ? SGPBParse(field.payload) : nil;
}

static inline NSString *SGSpotifyVisitEntityPage(NSData *reply, NSSet<NSString *> *wanted,
        uint64_t extension, NSString *type, BOOL allowUnavailable, BOOL (^visit)(NSString *, NSArray<SGPBField *> *)) {
    enum { kReplyArrays = 2, kArrayHeader = 1, kArrayKind = 2, kArrayData = 3, kArrayStatus = 1 };
    enum { kDataHeader = 1, kDataURI = 2, kDataAny = 3, kDataStatus = 1, kAnyType = 1, kAnyValue = 2 };
    NSArray *root = SGPBParse(reply);
    if (!root.count) return @"empty or malformed reply";
    NSString *failure = nil;
    BOOL answered = NO;
    for (SGPBField *arrayField in SGTrackFields(root, kReplyArrays, 2)) {
        NSArray<SGPBField *> *array = SGPBParse(arrayField.payload);
        if (!array.count) { failure = @"empty or malformed provider array"; continue; }
        SGPBField *kind = SGTrackFields(array, kArrayKind, 0).firstObject;
        if (kind && kind.varint != extension) continue;
        NSArray *header = SGTrackMessage(array, kArrayHeader);
        if (SGPBFirst(array, kArrayHeader) && !header) { failure = @"malformed provider header"; continue; }
        SGPBField *status = SGTrackFields(header, kArrayStatus, 0).firstObject;
        if (status && status.varint != 200) {
            failure = [NSString stringWithFormat:@"provider status=%llu", (unsigned long long)status.varint];
            continue;
        }
        NSArray *entries = SGTrackFields(array, kArrayData, 2);
        if (!entries.count) { failure = @"empty provider array"; continue; }
        for (SGPBField *dataField in entries) {
            NSArray<SGPBField *> *data = SGPBParse(dataField.payload);
            NSString *uri = SGPBText(SGTrackFields(data, kDataURI, 2).firstObject);
            if (!uri.length) { failure = @"malformed entity entry"; continue; }
            if (![wanted containsObject:uri]) continue;
            answered = YES;
            uint64_t code = SGTrackFields(SGTrackMessage(data, kDataHeader), kDataStatus, 0).firstObject.varint;
            if (code != 200) {
                if (allowUnavailable && code) continue;
                failure = [NSString stringWithFormat:@"entity status=%llu", (unsigned long long)code];
                continue;
            }
            NSArray<SGPBField *> *any = SGTrackMessage(data, kDataAny);
            if (![SGPBText(SGTrackFields(any, kAnyType, 2).firstObject) isEqualToString:
                    [@"type.googleapis.com/spotify.metadata." stringByAppendingString:type]]) {
                failure = [NSString stringWithFormat:@"non-%@ payload", type];
                continue;
            }
            NSArray *entity = SGTrackMessage(any, kAnyValue);
            if (!entity) failure = [NSString stringWithFormat:@"malformed %@", type];
            else if (visit(uri, entity)) return failure;
        }
    }
    return failure ?: (answered ? nil : @"no matching provider entries");
}

static inline NSString *SGSpotifyVisitEntities(NSData *reply, NSSet<NSString *> *wanted,
        uint64_t extension, NSString *type, BOOL (^visit)(NSString *, NSArray<SGPBField *> *)) {
    return SGSpotifyVisitEntityPage(reply, wanted, extension, type, NO, visit);
}

static inline NSString *SGSpotifyVisitTracks(NSData *reply, NSSet<NSString *> *wanted,
                                             BOOL (^visit)(NSString *, NSArray<SGPBField *> *)) {
    return SGSpotifyVisitEntities(reply, wanted, SGSpotifyTrackV4, @"Track", visit);
}

static inline NSArray<SGPBField *> *SGSpotifyTrackInReply(NSData *reply, NSString *trackURI) {
    if (!trackURI) return nil;
    __block NSArray *result = nil;
    SGSpotifyVisitTracks(reply, [NSSet setWithObject:trackURI], ^BOOL(NSString *uri, NSArray *track) {
        result = track;
        return YES;
    });
    return result;
}
