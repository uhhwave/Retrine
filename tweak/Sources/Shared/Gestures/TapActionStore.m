// Which action each place has, and the wait that tells one tap from two.
#import "Core/SGLocalize.h"
#import <stdatomic.h>
#import "Core/SGUIMode.h"
#import "TapActions.h"
#import "Shared/Navigation/StartPage.h"

NSString *const SGTapNowPlayingBar = @"nowPlayingBar";
static const NSTimeInterval kSecondTap = 0.3;

// One list for every place, so with nothing set a tap and a pass of the bar read one empty setting.
static NSString *const kPlace = @"place";
static NSString *const kKinds[] = {@"double", @"hold", @"swipeUp", @"swipeSide"};

static BOOL known(NSInteger action) {
    return (action > SGGestureNothing && action <= SGGestureLike) || action == SGTapSearch || action == SGTapQueue ||
           action == SGTapLyrics || action == SGTapMusicRecognition;
}

static BOOL isAction(id action) {
    return [action isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)action) != CFBooleanGetTypeID();
}

// What has the wrong type or names no action is left out: an action of another build is not one here.
static NSArray<NSDictionary *> *parsed(void) {
    NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
    for (NSDictionary *entry in [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyTapActions]) {
        if (![entry isKindOfClass:NSDictionary.class] || ![entry[kPlace] isKindOfClass:NSString.class]) continue;
        NSMutableDictionary *kept = [NSMutableDictionary dictionaryWithObject:entry[kPlace] forKey:kPlace];
        for (NSUInteger kind = SGTapDouble; kind <= SGTapSwipeSide; kind++) {
            NSNumber *action = entry[kKinds[kind]];
            if (isAction(action) && known(action.integerValue)) kept[kKinds[kind]] = action;
        }
        if (kept.count > 1) [entries addObject:kept];
    }
    return entries;
}

// Only the generation crosses threads. Invalidate on the writer without consulting another defaults observer.
NSUInteger SGTapActionsGeneration(void) {
    static _Atomic NSUInteger generation;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) { generation++; }];
    });
    return generation;
}

// Tag the result with the generation before the read so a racing write invalidates it too.
static NSArray<NSDictionary *> *stored(void) {
    static NSArray<NSDictionary *> *kept;
    static NSUInteger keptOf;
    NSUInteger generation = SGTapActionsGeneration();
    if (kept && keptOf == generation) return kept;
    kept = parsed();
    keptOf = generation;
    return kept;
}

BOOL SGTapAnySet(void) {
    return stored().count > 0;
}

BOOL SGTapTakesHold(NSString *place) {
    return ![place isEqualToString:@"tab:home"];
}

BOOL SGTapTakesSwipeSide(NSString *place) {
    return ![place isEqualToString:SGTapNowPlayingBar];
}

NSInteger SGTapPickedOf(NSString *place, SGTapKind kind) {
    if (!place || kind < SGTapDouble || kind > SGTapSwipeSide) return SGGestureNothing;
    if (kind == SGTapHold && !SGTapTakesHold(place)) return SGGestureNothing;
    if (kind == SGTapSwipeSide && !SGTapTakesSwipeSide(place)) return SGGestureNothing;
    for (NSDictionary *entry in stored()) {
        if ([entry[kPlace] isEqual:place]) return [entry[kKinds[kind]] integerValue];
    }
    return SGGestureNothing;
}

NSInteger SGTapActionOf(NSString *place, SGTapKind kind) {
    NSInteger action = SGTapPickedOf(place, kind);
    return action == SGTapLyrics && !SGRedesignedUI() ? SGGestureNothing : action;
}

void SGSetTapAction(NSString *place, SGTapKind kind, NSInteger action) {
    if (!place || kind < SGTapDouble || kind > SGTapSwipeSide) return;
    NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
    NSMutableDictionary *mine = [NSMutableDictionary dictionaryWithObject:place forKey:kPlace];
    for (NSDictionary *entry in stored()) {
        if ([entry[kPlace] isEqual:place]) [mine addEntriesFromDictionary:entry];
        else [entries addObject:entry];
    }
    mine[kKinds[kind]] = action == SGGestureNothing ? nil : @(action);
    if (mine.count > 1) [entries addObject:mine];
    if (entries.count) [NSUserDefaults.standardUserDefaults setObject:entries forKey:SGKeyTapActions];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyTapActions];
}

NSArray<NSNumber *> *SGTapActionChoices(BOOL lyrics) {
    NSMutableArray<NSNumber *> *choices = [@[@(SGGestureNothing), @(SGTapSearch), @(SGTapQueue)] mutableCopy];
    if (lyrics) [choices addObject:@(SGTapLyrics)];
    [choices addObject:@(SGTapMusicRecognition)];
    [choices addObjectsFromArray:@[@(SGGesturePlayPause), @(SGGestureNextTrack), @(SGGesturePreviousTrack), @(SGGestureLike),
                                   @(SGGestureShuffle), @(SGGestureRepeat), @(SGGestureSeekBack), @(SGGestureSeekForward)]];
    return choices;
}

NSString *SGTapActionName(NSInteger action) {
    switch (action) {
        case SGTapSearch: return SGL(@"settings.taps.action.search", @"Search with keyboard");
        case SGTapQueue: return SGL(@"settings.player.ipad.queue", @"Queue");
        case SGTapLyrics: return SGL(@"settings.main.lyrics.title", @"Lyrics");
        case SGTapMusicRecognition: return SGL(@"settings.tabbar.preset.music_recognition", @"Music Recognition");
    }
    return SGGestureActionNames()[known(action) ? (NSUInteger)action : SGGestureNothing];
}

#pragma mark - one tap or two

static NSString *sg_waiting;
static void (^sg_single)(void);
static NSUInteger sg_turn;

BOOL SGTapWaiting(void) {
    return sg_waiting != nil;
}

BOOL SGTapWaits(NSString *place, void (^single)(void), void (^twice)(void)) {
    SGStartPageGiveUp();
    NSString *before = sg_waiting;
    void (^waiting)(void) = sg_single;
    sg_waiting = nil;
    sg_single = nil;
    NSUInteger turn = ++sg_turn;
    if (before && ![before isEqualToString:place]
        && ([before isEqualToString:SGTapNowPlayingBar] || [place isEqualToString:SGTapNowPlayingBar])) waiting();
    if (!SGTapActionOf(place, SGTapDouble)) return NO;
    if ([before isEqualToString:place]) {
        SGTapPerform(place, SGTapDouble);
        if (twice) twice();
        return YES;
    }
    sg_waiting = place;
    sg_single = [single copy];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSecondTap * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (turn != sg_turn) return;
        sg_waiting = nil;
        sg_single = nil;
        single();
    });
    return YES;
}
