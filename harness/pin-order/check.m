#import "Shared/AdBlock/Protobuf.h"
#import "Redesigned/Library/SGPinOrder.h"
#import "../harness-fail.h"

static NSArray *w(NSString *words) { return [words componentsSeparatedByString:@" "]; }

static SGPBField *entity(uint32_t number, NSString *uri, BOOL pinned) {
    NSMutableArray *info = [@[SGPBString(2, [uri.uppercaseString stringByAppendingString:@" name"]), SGPBString(3, uri), SGPBVarint(11, 1700000000)] mutableCopy];
    if (pinned) [info insertObject:SGPBVarint(7, 1) atIndex:2];
    return SGPBBytes(number, SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(info)), SGPBBytes(4, SGPBSerialize(@[SGPBString(1, @"someone")]))]));
}

static NSData *answer(NSArray *pins, uint64_t count, BOOL loading, uint32_t number) {
    NSArray *header = @[SGPBVarint(17, pins.count + 2), SGPBVarint(18, count), SGPBVarint(12, loading)];
    NSMutableArray *fields = [NSMutableArray arrayWithObject:SGPBBytes(1, SGPBSerialize(header))];
    for (NSString *uri in pins) [fields addObject:entity(number, uri, YES)];
    for (NSString *uri in @[@"p", @"q"]) [fields addObject:entity(2, uri, NO)];
    [fields addObject:SGPBVarint(98, 200)];
    return SGPBSerialize(fields);
}

static NSData *request(NSArray *header) { return SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(header)), SGPBVarint(5, 100)]); }

int main(void) {
    @autoreleasepool {
        const uint8_t playlists[] = {0x0a, 0x01, 0x02}, sort[] = {0x08, 0x06};
        SGPBField *length = SGPBVarint(12, 200), *none = SGPBBytes(14, NSData.data), *order = SGPBBytes(15, [NSData dataWithBytes:sort length:2]);
        HARNESS_CHECK(SGPinListOf(request(@[length, none, order])) == SGPinListWhole);
        HARNESS_CHECK(SGPinListOf(request(@[length, SGPBBytes(14, [NSData dataWithBytes:playlists length:3]), order])) == SGPinListFiltered);
        HARNESS_CHECK(SGPinListOf(request(@[SGPBVarint(11, 200), length, none])) == SGPinListOther);
        HARNESS_CHECK(SGPinListOf(request(@[length, SGPBString(13, @"a")])) == SGPinListOther);
        HARNESS_CHECK(SGPinListOf(request(@[length, SGPBVarint(16, 7)])) == SGPinListOther);
        HARNESS_CHECK(SGPinListOf(request(@[length, SGPBVarint(26, 1)])) == SGPinListOther);
        HARNESS_CHECK([SGPinOrderOf(nil, w(@"a b c")) isEqual:w(@"a b c")]);
        HARNESS_CHECK([SGPinOrderOf(w(@"b a"), w(@"m n a b o p")) isEqual:w(@"m n b a o p")]);
        HARNESS_CHECK([SGPinOrderOf(w(@"c a b"), w(@"b c")) isEqual:w(@"c b")]);
        HARNESS_CHECK([SGPinOrderOf(w(@"x y z"), w(@"a b")) isEqual:w(@"a b")]);
        HARNESS_CHECK([SGPinOrderOf(w(@"b a a"), w(@"a b")) isEqual:w(@"b a")]);
        HARNESS_CHECK([SGPinOrderMoved(w(@"a b c d"), w(@"b c a d"), @"a") isEqual:w(@"b c a d")]);
        HARNESS_CHECK([SGPinOrderMoved(w(@"a b c d"), w(@"d a b c"), @"d") isEqual:w(@"d a b c")]);
        HARNESS_CHECK([SGPinOrderMoved(w(@"a X b Y c"), w(@"b c a"), @"a") isEqual:w(@"X b Y c a")]);
        HARNESS_CHECK([SGPinOrderMoved(w(@"X a b Y c"), w(@"c a b"), @"c") isEqual:w(@"X c a b Y")]);
        HARNESS_CHECK([SGPinOrderMoved(w(@"a X b Y c"), w(@"n c a b"), @"c") isEqual:w(@"n c a X b Y")]);
        HARNESS_CHECK([SGPinOrderMoved(w(@"a X b"), w(@"a b n"), @"b") isEqual:w(@"a b n X")]);
        HARNESS_CHECK([SGPinOrderMoved(w(@"a X b"), w(@"a n b"), @"n") isEqual:w(@"a n X b")]);
        HARNESS_CHECK([SGPinOrderMoved(@[], w(@"b c a"), @"a") isEqual:w(@"b c a")]);
        NSArray<SGPin *> *pins;
        NSArray<NSString *> *complete;
        SGPinHidden noneHidden = {0}, hideLiked = {.liked = YES};
        for (uint32_t field = 2; field <= 3; field++) {
            NSData *original = answer(w(@"a b c"), 3, NO, field);
            NSData *changed = SGPinOrderAnswer(original, w(@"c a b"), noneHidden, &pins, &complete);
            HARNESS_CHECK([changed isEqual:answer(w(@"c a b"), 3, NO, field)]);
            HARNESS_CHECK(complete && [[pins valueForKey:@"uri"] isEqual:w(@"c a b")] && [pins[0].name isEqualToString:@"C name"]);
            HARNESS_CHECK(!SGPinOrderAnswer(original, w(@"a b c"), noneHidden, &pins, &complete) && pins.count == 3 && complete);

            NSData *raw = answer(w(@"spotify:collection:tracks a b"), 3, NO, field);
            SGPinOrderAnswer(raw, w(@"b spotify:collection:tracks a"), hideLiked, &pins, &complete);
            HARNESS_CHECK([[pins valueForKey:@"uri"] isEqual:w(@"b a")]);
            HARNESS_CHECK([complete isEqual:w(@"b spotify:collection:tracks a")]);
            NSArray *saved = complete;
            SGPinOrderAnswer(raw, saved, noneHidden, &pins, &complete);
            HARNESS_CHECK([[pins valueForKey:@"uri"] isEqual:w(@"b spotify:collection:tracks a")]);
        }
        SGPinOrderAnswer(answer(w(@"a b"), 3, NO, 2), nil, noneHidden, &pins, &complete);
        HARNESS_CHECK(!complete);
        SGPinOrderAnswer(answer(w(@"a b"), 2, YES, 2), nil, noneHidden, &pins, &complete);
        HARNESS_CHECK(!complete);
        HARNESS_CHECK(!SGPinOrderAnswer(answer(@[], 0, NO, 2), w(@"q p"), noneHidden, &pins, &complete) && !pins.count);
        HARNESS_CHECK(!SGPinOrderAnswer(answer(w(@"a a"), 2, NO, 3), w(@"a b"), noneHidden, &pins, &complete) && !pins.count);
        HARNESS_CHECK(!SGPinOrderAnswer([NSData dataWithBytes:"\xff\xff\xff" length:3], w(@"a"), noneHidden, &pins, &complete) && !complete);
        puts("PASS library pin order, filtered moves and complete response integrity");
    }
    return 0;
}
