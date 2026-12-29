#import "SGRLibraryFilter.h"
#import "SGRLibraryHelpers.h"
#import "Shared/AdBlock/Protobuf.h"

// YourLibraryRequestHeader (field 1 of StreamAll request).
enum { kLibraryHeaderSkip = 11, kLibraryHeaderLength = 12 };
// YourLibraryResponseHeader (field 1 of StreamAll response).
enum { kLibraryRespTotalCount = 17, kLibraryRespPinnedCount = 18 };

@implementation SGRLibraryRemovals {
    NSMutableDictionary<NSData *, NSMutableDictionary<NSNumber *, NSNumber *> *> *_lists;
}

- (uint64_t)beforeSkip:(uint64_t)skip list:(NSData *)key {
    NSDictionary<NSNumber *, NSNumber *> *pages = _lists[key];
    uint64_t total = 0;
    for (NSNumber *start in pages)
        if (start.unsignedLongLongValue < skip) total += pages[start].unsignedLongLongValue;
    return total;
}

- (void)record:(NSUInteger)count atSkip:(uint64_t)skip priorRemoved:(uint64_t)prior list:(NSData *)key {
    // A live stream can still answer for an offset superseded by an earlier page refresh.
    if ([self beforeSkip:skip list:key] != prior) return;
    NSMutableDictionary *pages = _lists[key];
    if ([pages[@(skip)] unsignedIntegerValue] == count) return;
    for (NSNumber *start in pages.allKeys)
        if (start.unsignedLongLongValue > skip) [pages removeObjectForKey:start];
    if (!count) {
        [pages removeObjectForKey:@(skip)];
        if (!pages.count) [_lists removeObjectForKey:key];
        return;
    }
    if (!_lists) _lists = [NSMutableDictionary dictionary];
    if (!pages) _lists[key] = pages = [NSMutableDictionary dictionary];
    pages[@(skip)] = @(count);
}
@end

static NSArray<SGPBField *> *pbInside(SGPBField *field) {
    return field.wire == 2 ? SGPBParse(field.payload) : nil;
}

NSData *SGRLibraryFilterListKey(NSData *request) {
    NSArray<SGPBField *> *header = pbInside(SGPBFirst(SGPBParse(request), 1));
    if (!header.count) return nil;
    NSMutableArray<SGPBField *> *filtered = [NSMutableArray arrayWithCapacity:header.count];
    for (SGPBField *field in header) {
        if (field.number != kLibraryHeaderSkip && field.number != kLibraryHeaderLength) {
            [filtered addObject:field];
        }
    }
    return SGPBSerialize(filtered);
}

uint64_t SGRLibraryRequestSkip(NSData *request) {
    NSArray<SGPBField *> *header = pbInside(SGPBFirst(SGPBParse(request), 1));
    return SGPBFirst(header, kLibraryHeaderSkip).varint;
}

NSData *SGRLibraryShiftRequestSkip(NSData *request, uint64_t delta) {
    if (!delta || !request.length) return nil;
    uint64_t skip = SGRLibraryRequestSkip(request);
    if (!skip) return nil;
    return SGPBEdit(request, @[@1], ^NSData *(NSData *inner) {
        NSMutableArray<SGPBField *> *header = SGPBParse(inner);
        SGPBField *field = SGPBFirst(header, kLibraryHeaderSkip);
        if (!field || !field.varint) return inner;
        field.varint += delta;
        return SGPBSerialize(header);
    });
}

NSData *SGRLibraryFilterAnswer(NSData *answer,
                               BOOL hideLikedSongs,
                               BOOL hideYourEpisodes,
                               BOOL hideLocalFiles,
                               uint64_t priorRemovedMain,
                               NSUInteger *removedMain,
                               NSUInteger *removedPins) {
    if (removedMain) *removedMain = 0;
    if (removedPins) *removedPins = 0;
    if (!answer.length || (!hideLikedSongs && !hideYourEpisodes && !hideLocalFiles && !priorRemovedMain)) {
        return nil;
    }
    NSMutableArray<SGPBField *> *fields = SGPBParse(answer);
    if (!fields.count) return nil;

    NSUInteger headerIndex = NSNotFound;
    NSUInteger droppedMain = 0;
    NSUInteger droppedPins = 0;
    NSMutableIndexSet *drop = [NSMutableIndexSet indexSet];

    for (NSUInteger i = 0; i < fields.count; i++) {
        SGPBField *field = fields[i];
        if (field.number == 1) {
            headerIndex = i;
            continue;
        }
        if (field.number != 2 && field.number != 3) continue;
        NSArray<SGPBField *> *info = pbInside(SGPBFirst(pbInside(field), 1));
        NSString *uri = SGPBText(SGPBFirst(info, 3));
        if (!SGRLibraryShouldHideURI(uri, hideLikedSongs, hideYourEpisodes, hideLocalFiles)) continue;
        [drop addIndex:i];
        if (field.number == 2) {
            droppedMain++;
            if (SGPBFirst(info, 7).varint) droppedPins++;
        } else {
            droppedPins++;
        }
    }

    if (removedMain) *removedMain = droppedMain;
    if (removedPins) *removedPins = droppedPins;
    if (!drop.count && !priorRemovedMain) return nil;

    if (drop.count) [fields removeObjectsAtIndexes:drop];
    if (headerIndex != NSNotFound) {
        NSMutableArray<SGPBField *> *header = SGPBParse(fields[headerIndex].payload);
        if (header.count) {
            uint64_t totalDrop = (uint64_t)droppedMain + priorRemovedMain;
            if (totalDrop) {
                SGPBField *total = SGPBFirst(header, kLibraryRespTotalCount);
                if (total) total.varint = total.varint > totalDrop ? total.varint - totalDrop : 0;
            }
            if (droppedPins) {
                SGPBField *pinned = SGPBFirst(header, kLibraryRespPinnedCount);
                if (pinned) pinned.varint = pinned.varint > droppedPins ? pinned.varint - droppedPins : 0;
            }
            fields[headerIndex].payload = SGPBSerialize(header);
        }
    }
    return SGPBSerialize(fields);
}
