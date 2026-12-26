#import "AdBlock.h"
#import "Protobuf.h"

static NSUInteger seen, dropped;
static int failures;
BOOL SGHomeHidesFeedSections(NSURL *url) { return NO; }
BOOL SGHomeHidesFeedSection(NSData *section) { return NO; }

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
            check(!SGStripFeed(nil, feed(@[title]), YES), [@"Unexpected removal: " stringByAppendingString:title]);

        for (NSString *ad in @[@"promo banner", @"promotion card", @"upsell sheet", @"promo popup",
                               @"promo pop-up", @"promotion interstitial", @"filter sponsored",
                               @"spotify:ad:123", @"marquee chip", @"promoted", @"premium-upsell"])
            check([SGStripFeed(nil, feed(@[ad]), YES) isEqual:feed(@[])], [@"Expected removal: " stringByAppendingString:ad]);

        seen = dropped = 0;
        NSData *mixed = SGStripFeed(nil, feed(@[@"Song (Promo)", @"promo banner", @"Album Promotion", @"sponsored"]), YES);
        NSArray<SGPBField *> *sections = SGPBParse(SGPBParse(mixed).firstObject.payload);
        check(sections.count == 2, @"Expected two surviving sections");
        check([SGPBText(SGPBParse(sections.firstObject.payload).firstObject) isEqual:@"Song (Promo)"], @"First survivor");
        check([SGPBText(SGPBParse(sections.lastObject.payload).firstObject) isEqual:@"Album Promotion"], @"Second survivor");
        check(seen == 4 && dropped == 2, @"Expected two of four sections dropped");

        NSData *truncated = [NSData dataWithBytes:"\x0a\x01" length:2];
        check(!SGStripFeed(nil, truncated, YES), @"Malformed container");
        check(!SGStripFeed(nil, SGPBSerialize(@[SGPBBytes(1, truncated)]), YES), @"Malformed sections");
        check(!SGStripFeed(nil, SGPBSerialize(@[SGPBVarint(1, 1)]), YES), @"Not a feed");
        printf("Feed sections: failures=%d\n", failures);
    }
    return failures ? EXIT_FAILURE : EXIT_SUCCESS;
}
