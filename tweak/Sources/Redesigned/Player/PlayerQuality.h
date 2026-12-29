// The streaming quality menu on the redesigned player's audio quality badge (PlayerQualityMenu.x, #699/#709).
#import <UIKit/UIKit.h>
#import "Core/SGLocalize.h"

// Spotify's streaming quality setting, as its page stores it (seen on 9.1.90 and 9.2.10): 0 automatic, then the levels
// of the file playing from low on. nil for a number that nothing is known of.
static inline NSString *SGRQualitySettingName(NSInteger setting) {
    switch (setting) {
    case 0: return SGL(@"player.audio_quality.setting.automatic", @"Automatic");
    case 1: return SGL(@"player.audio_quality.tier.low", @"Low");
    case 2: return SGL(@"player.audio_quality.tier.normal", @"Normal");
    case 3: return SGL(@"player.audio_quality.tier.high", @"High");
    case 4: return SGL(@"player.audio_quality.tier.very_high", @"Very high");
    case 5: return SGL(@"player.audio_quality.tier.lossless", @"Lossless");
    default: return nil;
    }
}

// What the menu offers. `account` is the account's "audio-quality", by which Spotify's page locks Very High. Lossless is only
// there when it is the one stored: Spotify's page asks about crossfade and headphone effects before it turns it on.
static inline NSArray<NSNumber *> *SGRQualityChoices(NSString *account, NSInteger stored) {
    NSMutableArray<NSNumber *> *choices = [@[@0, @1, @2, @3] mutableCopy];
    for (NSInteger more = 4; more <= 5; more++) {
        if (stored == more || (more == 4 && account.integerValue >= 1)) [choices addObject:@(more)];
    }
    return choices;
}

UIMenu *SGRQualityMenu(void);
// Pending "Next: <Level>" text for the redesigned badge after a pick, or nil. Main thread.
NSString *SGRQualityNextText(void);
// Another level was picked for the connection in use: until it plays, the chip says what comes next. All on the main thread.
void SGRQualityPicked(NSInteger setting, BOOL cellular);
// Spotify holds the pick now. A level above the one playing starts at once, or when a paused song goes on (PlayerReplay.h).
void SGRQualityTakenUp(NSInteger setting);
// The setting was changed elsewhere, on Spotify's page.
void SGRQualityStored(NSInteger setting, BOOL cellular);
// The pick was for a connection that is no longer the one in use.
void SGRQualityForgetPick(void);
// No network: the song could not be loaded again, so the pick waits for the next one.
void SGRQualityWaitForNext(void);
// Watches for that while a pick waits (PlayerQualityMenu.x).
void SGRQualityWatchConnection(BOOL on, BOOL cellular);
// What it holds, answered on the main thread: the levels for the connection in use, and Spotify's page. Only the page, and why,
// while Data Saver holds the level or Spotify plays on another device.
void SGRQualityOffer(void (^answer)(NSArray<UIMenuElement *> *sections));
