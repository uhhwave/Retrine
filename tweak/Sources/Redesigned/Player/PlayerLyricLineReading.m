#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "PlayerLyricLineReading.h"

@implementation SGRPlayerReadings

+ (void)observe:(id)observer selector:(SEL)selector {
    for (NSString *name in @[SGLyricsLanguageDidChangeNotification, SGLyricsRomanisedDidChangeNotification,
                             SGLyricsReadingsDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:observer selector:selector name:name object:nil];
}

+ (SGKaraokeLine *)readingIn:(NSArray *)lines index:(NSInteger)index {
    SGKaraokeLine *under = nil;
    SGKaraokeLine *first = SGLyricsShownLine(SGKaraokePlayingTrack(), lines, index, &under);
    return first == lines[index] ? under : first;
}

@end
