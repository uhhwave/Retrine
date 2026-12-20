#import "LyricsSources.h"
#import "LyricsCache.h"

// The credits that carry links or must show, by their text, as their sources answered. Main queue.
static NSMutableDictionary<NSString *, SGLyricsResult *> *sg_noted;
static SGLyricsRecency sg_notedOrder = {.limit = 100};

void SGLyricsNoteCredit(SGLyricsResult *result) {
    if (!result.provider.length || !(result.creditRequired || result.creditLinks.count)) return;
    if (!sg_noted) sg_noted = [NSMutableDictionary dictionary];
    SGLyricsResult *credit = [SGLyricsResult new];
    credit.provider = result.provider;
    credit.creditLinks = result.creditLinks;
    credit.creditRequired = result.creditRequired;
    SGLyricsCachePut(sg_noted, &sg_notedOrder, credit.provider, credit);
}

BOOL SGLyricsCreditRequired(NSString *credit) {
    SGLyricsResult *result = credit ? SGLyricsCacheGet(sg_noted, &sg_notedOrder, credit) : nil;
    return result.creditRequired;
}

NSArray<SGLyricsLink *> *SGLyricsCreditLinks(NSString *text) {
    if (!text.length) return nil;
    SGLyricsResult *exact = SGLyricsCacheGet(sg_noted, &sg_notedOrder, text);
    if (exact) return exact.creditLinks;
    // The longest credit the text holds, so "Spicy Lyrics, synced by a" is not read as a shorter one.
    SGLyricsResult *found = nil;
    for (NSString *credit in sg_noted) {
        if ([text containsString:credit] && credit.length > found.provider.length) found = sg_noted[credit];
    }
    if (found) SGLyricsCacheTouch(&sg_notedOrder, found.provider);
    return found.creditLinks;
}
