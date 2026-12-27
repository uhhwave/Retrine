#import "LyricsModels.h"

@implementation SGLyricsLink
@end

@implementation SGLyricsResult
@end

@implementation SGLyricsQuery
@end

@implementation SGLyricsProvider
@end

SGLyricsResult *SGLyricsSnapshot(SGLyricsResult *result) {
    if (!result) return nil;
    SGLyricsResult *copy = [SGLyricsResult new];
    copy.provider = result.provider; copy.pageProvider = result.pageProvider;
    copy.creditLinks = result.creditLinks; copy.creditRequired = result.creditRequired;
    copy.synced = result.synced; copy.wordTimed = result.wordTimed;
    copy.starts = result.starts; copy.texts = result.texts; copy.karaokeLines = result.karaokeLines;
    copy.sourceTexts = result.sourceTexts; copy.filledTexts = result.filledTexts;
    copy.starsAskAgain = result.starsAskAgain;
    copy.askedAs = result.askedAs;
    copy.pickMissedAt = result.pickMissedAt;
    copy.catalogMiss = result.catalogMiss;
    copy.lineSource = result.lineSource; copy.pageSource = result.pageSource;
    copy.title = result.title; copy.artist = result.artist; copy.album = result.album; copy.seconds = result.seconds;
    copy.instrumental = result.instrumental; copy.picked = result.picked; copy.provisional = result.provisional;
    copy.doubtful = result.doubtful;
    copy.selection = result.selection; copy.fetchedAt = result.fetchedAt; copy.destination = result.destination;
    copy.cachePolicy = result.cachePolicy;
    copy.walkLease = result.walkLease;
    copy.offlineCopy = result.offlineCopy;
    copy.communityAt = result.communityAt;
    copy.legacyAutomatic = result.legacyAutomatic;
    copy.sourceChoice = result.sourceChoice; copy.recordID = result.recordID;
    copy.wordSets = result.wordSets; copy.comparedWith = result.comparedWith;
    copy.askAgain = result.askAgain; copy.anotherSong = result.anotherSong;
    copy.clean = result.clean; copy.explicitVersion = result.explicitVersion;
    copy.cleanedBy = result.cleanedBy; copy.agreed = result.agreed;
    copy.unspaced = result.unspaced; copy.spacedBy = result.spacedBy;
    return copy;
}

SGLyricsResult *SGLyricsPickedSnapshot(SGLyricsResult *result) {
    result = SGLyricsSnapshot(result);
    if (!result.texts.count && result.karaokeLines.count) {
        NSArray *starts, *texts;
        SGLyricsPageLines(result.karaokeLines, &starts, &texts);
        result.starts = starts; result.texts = texts;
        result.synced = SGKaraokeLinesTiming(result.karaokeLines) != SGKaraokeTimingNone;
    }
    result.picked = YES;
    result.selection = nil;
    result.destination = nil;
    result.walkLease = nil;
    result.offlineCopy = NO;
    result.provisional = NO;
    result.doubtful = NO;
    return result;
}

BOOL SGLyricsSameSheet(SGLyricsResult *a, SGLyricsResult *b) {
    return a && b && a.walkLease == b.walkLease && a.destination == b.destination &&
        a.karaokeLines == b.karaokeLines && (a.texts == b.texts || [a.texts isEqual:b.texts])
        && (a.starts == b.starts || [a.starts isEqual:b.starts])
        && a.synced == b.synced && a.picked == b.picked && a.instrumental == b.instrumental && a.doubtful == b.doubtful
        && (a.provider == b.provider || [a.provider isEqual:b.provider])
        && (a.pageProvider == b.pageProvider || [a.pageProvider isEqual:b.pageProvider])
        && a.creditRequired == b.creditRequired
        && (a.creditLinks == b.creditLinks || [a.creditLinks isEqual:b.creditLinks]);
}

void SGLyricsPageLines(NSArray<SGKaraokeLine *> *lines, NSArray<NSNumber *> **starts, NSArray<NSString *> **texts) {
    NSMutableArray<NSNumber *> *at = [NSMutableArray array];
    NSMutableArray<NSString *> *said = [NSMutableArray array];
    SGKaraokeLine *last = nil;
    for (SGKaraokeLine *line in lines) {
        if (last && line.start - last.end >= SGLyricsPageBreakMs) {
            [at addObject:@(last.end)];
            [said addObject:@"♪"];
        }
        NSString *text = SGKaraokeLineText(line);
        // The backing vocals read on the same line on Spotify's own page, which has one row a line.
        if (line.backing) text = [text stringByAppendingFormat:@" %@", SGKaraokeLineText(line.backing)];
        [at addObject:@(line.start)];
        [said addObject:text];
        last = line;
    }
    if (last) {
        [at addObject:@(last.end)];
        [said addObject:@""];
    }
    *starts = at;
    *texts = said;
}
