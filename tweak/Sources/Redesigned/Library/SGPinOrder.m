#import "SGPinOrder.h"
#import "SGRLibraryHelpers.h"
#import "Shared/AdBlock/Protobuf.h"

@implementation SGPin
@end

// YourLibraryRequestHeader (field 1), common to 9.1.90 and 9.2.10.
enum { kLower = 10, kSkip = 11, kText = 13, kFilters = 14, kFolder = 16, kTag = 24, kIgnorePins = 26, kCurated = 29, kUpper = 37 };

SGPinList SGPinListOf(NSData *request) {
    NSArray *header = SGPBParse(SGPBFirst(SGPBParse(request), 1).payload);
    if (!header.count || SGPBFirst(header, kLower) || SGPBFirst(header, kUpper) || SGPBFirst(header, kSkip).varint || SGPBFirst(header, kFolder).varint
        || SGPBFirst(header, kText).payload.length || SGPBFirst(header, kIgnorePins).varint) return SGPinListOther;
    BOOL filtered = SGPBFirst(header, kFilters).payload.length || SGPBFirst(header, kTag).payload.length || SGPBFirst(header, kCurated).payload.length;
    return filtered ? SGPinListFiltered : SGPinListWhole;
}

NSArray<NSString *> *SGPinOrderOf(NSArray<NSString *> *stored, NSArray<NSString *> *current) {
    NSMutableArray *first = [NSMutableArray array], *known = [NSMutableArray array], *last = [NSMutableArray array];
    for (NSString *uri in stored) if ([current containsObject:uri] && ![known containsObject:uri]) [known addObject:uri];
    BOOL below = NO;
    for (NSString *uri in current) {
        if ([known containsObject:uri]) below = YES;
        else [below ? last : first addObject:uri];
    }
    return [[first arrayByAddingObjectsFromArray:known] arrayByAddingObjectsFromArray:last];
}

NSArray<NSString *> *SGPinOrderMoved(NSArray<NSString *> *order, NSArray<NSString *> *shown, NSString *uri) {
    NSUInteger at = [shown indexOfObject:uri];
    if (at == NSNotFound || shown.count < 2) return order;
    NSMutableArray *moved = [order mutableCopy];
    [moved removeObject:uri];
    NSString *above = nil;
    for (NSString *pin in shown) {
        if ([pin isEqual:uri]) continue;
        if (![moved containsObject:pin]) [moved insertObject:pin atIndex:above ? [moved indexOfObject:above] + 1 : 0];
        above = pin;
    }
    NSUInteger beside = [moved indexOfObject:at ? shown[at - 1] : shown[1]];
    [moved insertObject:uri atIndex:at ? beside + 1 : beside];
    return moved;
}

NSData *SGPinOrderAnswer(NSData *answer, NSArray<NSString *> *stored, SGPinHidden hidden,
                         NSArray<SGPin *> **pins, NSArray<NSString *> **completeOrder) {
    *pins = @[];
    *completeOrder = nil;
    NSMutableArray<SGPBField *> *fields = SGPBParse(answer);
    if (!fields) return nil;
    // YourLibraryResponse: 1 header, 2 entity, 3 pinned_entity when requested separately.
    uint32_t number = SGPBFirst(fields, 3) ? 3 : 2;
    NSMutableArray<NSNumber *> *places = [NSMutableArray array];
    NSMutableDictionary<NSString *, SGPBField *> *entities = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, SGPin *> *byURI = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *current = [NSMutableArray array];
    for (NSUInteger i = 0; i < fields.count; i++) {
        if (fields[i].number != number) continue;
        NSArray *info = SGPBParse(SGPBFirst(SGPBParse(fields[i].payload), 1).payload);
        if (number == 2 && !SGPBFirst(info, 7).varint) break;
        SGPin *pin = [SGPin new];
        pin.uri = SGPBText(SGPBFirst(info, 3));
        pin.name = SGPBText(SGPBFirst(info, 2)) ?: @"";
        if (!pin.uri.length || byURI[pin.uri]) return nil;
        [places addObject:@(i)];
        [current addObject:pin.uri];
        entities[pin.uri] = fields[i];
        byURI[pin.uri] = pin;
    }
    // Partial and still-loading responses cannot establish which pins have been removed.
    NSArray *header = SGPBParse(SGPBFirst(fields, 1).payload);
    NSArray<NSString *> *order = SGPinOrderOf(stored, current);
    if (!SGPBFirst(header, 12).varint && SGPBFirst(header, 18).varint == current.count) *completeOrder = order;
    NSMutableArray<SGPin *> *shown = [NSMutableArray array];
    for (NSString *uri in order)
        if (!SGRLibraryShouldHideURI(uri, hidden.liked, hidden.episodes, hidden.local)) [shown addObject:byURI[uri]];
    *pins = shown;
    if ([order isEqualToArray:current]) return nil;
    for (NSUInteger i = 0; i < order.count; i++) fields[places[i].unsignedIntegerValue] = entities[order[i]];
    return SGPBSerialize(fields);
}
