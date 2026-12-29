#import "Shared/Lyrics/KaraokeTiming.h"

typedef struct {
    NSInteger start, end;
    BOOL resting;
} SGLyricsRest;

static inline NSInteger SGLyricsRestStart(SGKaraokeLine *line) {
    return SGKaraokeSungEnd(line) + SGKaraokeBreakMs + 1;
}

static inline SGLyricsRest SGLyricsRestAt(NSArray<SGKaraokeLine *> *lines, NSInteger index, NSInteger position) {
    NSInteger start = index < 0 ? 0 : SGLyricsRestStart(lines[index]);
    NSInteger end = index + 1 < (NSInteger)lines.count ? lines[index + 1].start - SGKaraokeBreakMs : NSIntegerMax;
    return (SGLyricsRest){start, end, index < 0 || (position >= start && position < end)};
}
