#import "Lyrics.h"

NSString *SGLyricsShownTranslationFor(NSString *translation, NSString *shownText);
NSString *SGKaraokeOrdinaryKanji(NSString *text);
NSString *SGKaraokeFilledText(SGKaraokeLine *line);
NSArray<NSString *> *SGKaraokeValueKeys(SGKaraokeLine *line);
NSString *SGKaraokeLineValue(NSDictionary *values, SGKaraokeLine *line);

// Published sheets keep their word clocks until source replacement. Main-thread readers.
SGKaraokeTiming SGKaraokePublishedTiming(NSArray<SGKaraokeLine *> *lines);
NSInteger SGKaraokePublishedLead(NSArray<SGKaraokeLine *> *lines, NSInteger position, NSInteger *msToChange);
