#import "AdBlock.h"
#import "Protobuf.h"

static NSUInteger seen, dropped;
static int failures;

static void check(BOOL ok, NSString *label) {
    if (!ok) {
        NSLog(@"FAIL %@", label);
        failures++;
    }
}

void SGAdBlockSawOne(NSString *label) {
    if ([label isEqual:@"Feed sections"]) seen++;
}

void SGAdBlockCountOne(NSString *label) {
    if ([label isEqual:@"Feed sections"]) dropped++;
}

static NSData *feed(NSArray<NSString *> *titles) {
    NSMutableArray *sections = [NSMutableArray array];
    for (NSString *title in titles)
        [sections addObject:SGPBBytes(1, SGPBSerialize(@[SGPBString(1, title)]))];
    return SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(sections))]);
}

int main(void) {
    @autoreleasepool {
        for (NSString *title in @[@"Song (Promo)", @"Album Promotion", @"Deluxe Promo Edition",
                                  @"filter promo banner", @"chip promotion card",
                                  @"pillar upsell sheet", @"browse:chips premium banner"])
            check(!SGStripFeed(feed(@[title])), [@"Unexpected removal: " stringByAppendingString:title]);

        for (NSString *ad in @[@"promo banner", @"promotion card", @"upsell sheet", @"promo popup",
                               @"promo pop-up", @"promotion interstitial", @"filter sponsored",
                               @"spotify:ad:123", @"marquee chip", @"promoted", @"premium-upsell"])
            check([SGStripFeed(feed(@[ad])) isEqual:feed(@[])], [@"Expected removal: " stringByAppendingString:ad]);

        seen = dropped = 0;
        NSData *mixed = SGStripFeed(feed(@[@"Song (Promo)", @"promo banner", @"Album Promotion", @"sponsored"]));
        NSArray<SGPBField *> *sections = SGPBParse(SGPBParse(mixed).firstObject.payload);
        check(sections.count == 2, @"Expected two surviving sections");
        check([SGPBText(SGPBParse(sections.firstObject.payload).firstObject) isEqual:@"Song (Promo)"], @"First survivor");
        check([SGPBText(SGPBParse(sections.lastObject.payload).firstObject) isEqual:@"Album Promotion"], @"Second survivor");
        check(seen == 4 && dropped == 2, @"Expected two of four sections dropped");

        NSData *truncated = [NSData dataWithBytes:"\x0a\x01" length:2];
        check(!SGStripFeed(truncated), @"Malformed container");
        check(!SGStripFeed(SGPBSerialize(@[SGPBBytes(1, truncated)])), @"Malformed sections");
        check(!SGStripFeed(SGPBSerialize(@[SGPBVarint(1, 1)])), @"Not a feed");
        printf("Feed sections: failures=%d\n", failures);
    }
    return failures ? EXIT_FAILURE : EXIT_SUCCESS;
}
