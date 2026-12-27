// The Double tap and hold page: a section for each of the two gestures, with a menu for the now playing bar and for each
// tab on the bar.
#import "Core/SGCore.h"
#import "TapActions.h"
#import "Settings/SGModPage.h"
#import "Shared/Navigation/BarTabs.h"

static NSString *kindIdentifier(SGTapKind kind) {
    switch (kind) {
        case SGTapDouble: return @"double";
        case SGTapHold: return @"hold";
        case SGTapSwipeUp: return @"swipeUp";
        case SGTapSwipeSide: return @"swipeSide";
    }
    return @"double";
}

static SGModRow *actionRow(NSString *title, NSString *place, SGTapKind kind, NSString *gesture, void (^changed)(void)) {
    NSArray<NSNumber *> *choices = SGTapActionChoices(SGRedesignedUIStored());
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSNumber *choice in choices) [names addObject:SGTapActionName(choice.integerValue)];
    SGModRow *row = SGMenuRow(title, names, ^NSString *{
        NSInteger picked = SGTapPickedOf(place, kind);
        return SGTapActionName([choices containsObject:@(picked)] ? picked : SGGestureNothing);
    }, ^(NSInteger index) {
        SGSetTapAction(place, kind, choices[(NSUInteger)index].integerValue);
        SGTapActionsChanged();
        changed();
    });
    SGSearchKeywords(row, gesture);
    return SGSearchIdentified(row, [NSString stringWithFormat:@"taps.%@.%@", kindIdentifier(kind), place]);
}

UIViewController *SGTapActionsSettingsPage(NSArray<NSDictionary *> *tabs, void (^changed)(void)) {
    NSArray<NSDictionary *> *places = [@[@{SGBarTabKeyID: SGTapNowPlayingBar, SGBarTabKeyTitle: SGL(@"settings.player.mini_player.header", @"Mini player")}]
        arrayByAddingObjectsFromArray:SGBarTabsWithPage(tabs)];
    NSString *twice = SGL(@"settings.taps.double", @"Double tap"), *hold = SGL(@"settings.taps.hold", @"Touch and hold");
    NSString *swipeUp = SGL(@"settings.taps.swipe_up", @"Swipe up"), *swipeSide = SGL(@"settings.taps.swipe_side", @"Swipe sideways");
    NSMutableArray<SGModRow *> *doubles = [NSMutableArray array], *holds = [NSMutableArray array];
    NSMutableArray<SGModRow *> *ups = [NSMutableArray array], *sides = [NSMutableArray array];
    for (NSDictionary *place in places) {
        NSString *ident = place[SGBarTabKeyID], *title = place[SGBarTabKeyTitle];
        [doubles addObject:actionRow(title, ident, SGTapDouble, twice, changed)];
        if (SGTapTakesHold(ident)) [holds addObject:actionRow(title, ident, SGTapHold, hold, changed)];
        [ups addObject:actionRow(title, ident, SGTapSwipeUp, swipeUp, changed)];
        if (SGTapTakesSwipeSide(ident)) [sides addObject:actionRow(title, ident, SGTapSwipeSide, swipeSide, changed)];
    }
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.taps.title", @"Double tap and hold") intro:nil sections:@[
        SGNotedSection(twice, doubles, SGL(@"settings.taps.double.footer", @"Where a double tap is set, a single tap waits 0.3 seconds for a second one. With Nothing set, taps are as fast as before.")),
        SGNotedSection(hold, holds, SGL(@"settings.taps.hold.footer", @"Holding Home always opens Retrine settings.")),
        SGSection(swipeUp, ups),
        SGNotedSection(swipeSide, sides, SGL(@"settings.taps.swipe_side.footer", @"Available on tabs. Swiping the mini player sideways switches tracks.")),
    ] footer:nil];
}
