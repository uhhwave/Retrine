#import "Core/SGCore.h"
#import "Core/SGUIMode.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/AdBlock/Protobuf.h"
#import "../harness-fail.h"

static BOOL redesigned = YES, previews, nativeHides;
static NSUInteger seen, dropped;
BOOL SGRedesignedUI(void) { return redesigned; }
BOOL SGNativeUI(void) { return !redesigned; }
BOOL SGHidden(NSString *key) {
    if ([key isEqual:@"spotifyglass.redesign.home.previews"]) return previews;
    if ([key isEqual:@"spotifyglass.hide.homePreviews"]) return nativeHides;
    HARNESS_FAIL(@"unexpected preference: %@", key);
}
void SGSetEnabled(NSString *key, BOOL on) { HARNESS_FAIL(@"unexpected write: %@", key); }
void SGMigrateKey(NSString *from, NSString *to) { HARNESS_FAIL(@"unexpected migration: %@", from); }
void SGAdBlockSawOne(NSString *label) { seen++; }
void SGAdBlockCountOne(NSString *label) { dropped++; }

static NSData *feed(NSArray *items) {
    NSMutableArray *sections = [NSMutableArray array];
    for (SGPBField *item in items) [sections addObject:SGPBBytes(1, SGPBSerialize(@[item]))];
    return SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(sections))]);
}

int main(void) {
    @autoreleasepool {
        NSURL *home = [NSURL URLWithString:@"https://fixture.invalid/casita/v1/home/all"];
        NSURL *following = [home.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"music-following-chip"];
        SGPBField *video = SGPBString(4, @"video"), *playlist = SGPBString(6, @"playlist");
        SGPBField *dj = SGPBString(6, @"spotify:playlist:37i9dQZF1EYkqdzj48dyYq");
        SGPBField *shelf = SGPBString(2, @"shelf"), *ad = SGPBString(1, @"spotify:ad:1");
        NSData *mixed = feed(@[shelf, video, dj, playlist, ad]);
        HARNESS_CHECK(([SGStripFeed(home, mixed, NO) isEqual:feed(@[shelf, dj, ad])]));
        HARNESS_CHECK(!seen && !dropped);
        HARNESS_CHECK(!SGStripFeed(following, mixed, NO));
        HARNESS_CHECK(([SGStripFeed(home, mixed, YES) isEqual:feed(@[shelf, dj])]));
        HARNESS_CHECK(seen == 5 && dropped == 1);
        previews = nativeHides = YES;
        HARNESS_CHECK(!SGStripFeed(home, mixed, NO));
        redesigned = NO;
        HARNESS_CHECK(([SGStripFeed(home, mixed, NO) isEqual:feed(@[shelf, dj, ad])]));
        nativeHides = NO;
        HARNESS_CHECK(!SGStripFeed(home, mixed, NO));
    }
    return 0;
}
