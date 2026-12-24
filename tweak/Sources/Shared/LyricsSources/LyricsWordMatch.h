#import "Shared/Lyrics/Lyrics.h"

NSUInteger SGLyricsMaskedWords(NSArray<NSString *> *texts);
BOOL SGLyricsStarred(NSArray<SGKaraokeLine *> *lines, NSArray<NSString *> *texts);
NSArray *SGLyricsSelectWords(NSArray<SGKaraokeLine *> *lines, BOOL filled);
// Main queue in and out. Pass nil texts when only the timed sheet is wanted.
void SGLyricsMatchWords(NSArray<SGKaraokeLine *> *lines, NSArray<SGKaraokeLine *> *from,
    NSArray<NSString *> *texts, NSArray<NSNumber *> *starts, void (^done)(NSArray *lines, NSArray *texts));
