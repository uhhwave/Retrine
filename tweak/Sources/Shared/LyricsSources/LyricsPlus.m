// LyricsPlus gathers several catalogs behind one query. Its line clock and syllable clocks are
// already milliseconds. Keep a source credit and the backing part instead of flattening the voices.
#import "Core/SGCore.h"
#import "LyricsSources.h"
#import "LyricsHosts.h"
#import "Shared/Haptics/Haptics.h"

static SGKaraokeLine *wordsIn(NSArray *pieces, BOOL background, NSString *plain) {
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    BOOL separated = YES;
    NSUInteger cursor = 0;
    NSInteger previous = -1;
    for (id piece in pieces) {
        if (![piece isKindOfClass:NSDictionary.class]) return nil;
        id flag = piece[@"isBackground"];
        if (flag && ![flag isKindOfClass:NSNumber.class]) return nil;
        if ([flag boolValue] != background) continue;
        NSString *raw = SGLyricsString(piece[@"text"], 1024);
        NSString *text = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        double at, duration;
        if (!raw || !SGLyricsNumber(piece[@"time"], &at) || !SGLyricsNumber(piece[@"duration"], &duration) || at + duration > 86400000) return nil;
        if (!text.length) { separated = YES; continue; }
        if (at < previous) return nil;
        SGKaraokeWord *word = [SGKaraokeWord new];
        word.text = text;
        word.start = llround(at);
        word.end = MAX(word.start + 1, llround(at + duration));
        word.joined = words.count && !separated && ![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[raw characterAtIndex:0]];
        // Word syncs sometimes trim each word. The full line still tells us where spaces belong.
        NSRange found = plain.length && cursor <= plain.length ? [plain rangeOfString:text options:0 range:NSMakeRange(cursor, plain.length - cursor)] : NSMakeRange(NSNotFound, 0);
        if (found.location != NSNotFound) {
            NSString *gap = [plain substringWithRange:NSMakeRange(cursor, found.location - cursor)];
            if (words.count) word.joined = [gap rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound;
            cursor = NSMaxRange(found);
        }
        [words addObject:word];
        separated = [NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[raw characterAtIndex:raw.length - 1]];
        previous = word.start;
    }
    if (!words.count) return nil;
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = words;
    line.start = words.firstObject.start;
    line.end = line.start + 1;
    for (SGKaraokeWord *word in words) line.end = MAX(line.end, word.end);
    line.timing = SGKaraokeTimingWords;
    return line;
}

SGLyricsResult *SGLyricsPlusResult(id root) {
    NSString *type = SGLyricsString(SGLyricsField(root, @"type"), 32);
    BOOL wordTimed = [type isEqualToString:@"Word"] || [type isEqualToString:@"Syllable"];
    BOOL plain = [type isEqualToString:@"None"];
    if (!wordTimed && !plain && ![type isEqualToString:@"Line"]) return nil;
    id rows = SGLyricsField(root, @"lyrics");
    if (![rows isKindOfClass:NSArray.class] || [rows count] > 2000) return nil;
    NSMutableArray<SGKaraokeLine *> *lines = [NSMutableArray array];
    NSMutableArray *untimedWords = [NSMutableArray array];
    for (id row in rows) {
        double at, duration;
        NSString *text = SGLyricsString(SGLyricsField(row, @"text"), 4096);
        if (!text) return nil;
        if (!plain && (!SGLyricsNumber(SGLyricsField(row, @"time"), &at) || !SGLyricsNumber(SGLyricsField(row, @"duration"), &duration) || at + duration > 86400000)) return nil;
        id singer = SGLyricsField(SGLyricsField(row, @"element"), @"singer");
        NSString *voice = SGLyricsString(singer, 64) ?: SGLyricsDecimalID(singer);
        if (!wordTimed) {
            [untimedWords addObject:@{@"at": plain ? @0 : @(llround(at)), @"text": text, @"voice": voice ?: @""}];
            continue;
        }
        id pieces = SGLyricsField(row, @"syllabus");
        if (![pieces isKindOfClass:NSArray.class] || [pieces count] > 1000) return nil;
        SGKaraokeLine *line = wordsIn(pieces, NO, text);
        SGKaraokeLine *backing = wordsIn(pieces, YES, nil);
        // A row sung only in the background still has words worth showing.
        if (!line) { line = backing; backing = nil; }
        if (!line) return nil;
        line.backing = backing;
        line.start = MIN(line.start, llround(at));
        line.end = MAX(line.end, llround(at + duration));
        line.voice = voice;
        [lines addObject:line];
    }
    if (!wordTimed) {
        if (!plain) [untimedWords sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"at"] compare:b[@"at"]]; }];
        NSArray *texts = [untimedWords valueForKey:@"text"];
        NSArray *parsed = plain ? SGKaraokeStaticLines(texts) : SGKaraokeEstimatedLines([untimedWords valueForKey:@"at"], texts);
        if (!parsed.count) return nil;
        [lines addObjectsFromArray:parsed];
        NSUInteger i = 0;
        for (NSDictionary *row in untimedWords) {
            if (SGKaraokeIsBreak(row[@"text"])) continue;
            if ([row[@"voice"] length]) lines[i].voice = row[@"voice"];
            i++;
        }
    }
    id metadata = SGLyricsField(root, @"metadata");
    SGLyricsApplyAgents(lines, SGLyricsField(metadata, @"agents"));
    NSString *source = SGLyricsString(SGLyricsField(metadata, @"source"), 128);
    return SGLyricsResultWithLines(lines, source.length ? [@"LyricsPlus · " stringByAppendingString:source] : @"LyricsPlus");
}

// Mirror selection, starts and completions are confined to main, as is the preference.
static NSString *preferredPlusHost;
static const NSTimeInterval kPlusHedgeSeconds = 0.75;
static void plusLookup(SGLyricsQuery *query, BOOL withISRC, void (^done)(SGLyricsResult *));

@interface SGPlusLookup : NSObject
@property (nonatomic) SGLyricsRequestContext *parent;
@property (nonatomic) NSArray<NSString *> *hosts;
@property (nonatomic) NSDictionary *parameters;
@property (nonatomic) NSMutableArray<SGLyricsRequestContext *> *mirrors;
@property (nonatomic) NSUInteger completed;
@property (nonatomic) BOOL isrcFailed;
@property (nonatomic) NSTimeInterval isrcCooldown;
@property (nonatomic, copy) void (^done)(SGLyricsResult *);
@end

@implementation SGPlusLookup
- (void)complete:(SGLyricsResult *)result host:(NSString *)host {
    if (!self.done || self.parent.cancelled) return;
    self.completed++;
    if (result) {
        preferredPlusHost = host;
        for (SGLyricsRequestContext *mirror in self.mirrors) [mirror cancelRequests];
    } else if (self.mirrors.count < self.hosts.count) {
        [self startNext];
        return;
    } else if (self.completed < self.hosts.count) return;
    else {
        BOOL automatic = !self.parent.userInitiated && self.parent.batch == SGLyricsBatchNone;
        BOOL allUnavailable = YES, uncertain = self.isrcFailed || self.isrcCooldown > 0;
        NSTimeInterval until = self.isrcCooldown;
        for (SGLyricsRequestContext *mirror in self.mirrors) {
            allUnavailable &= mirror.recoveryUnavailable;
            uncertain |= !mirror.definiteMiss && !(automatic && mirror.recoveryUnavailable);
            until = MAX(until, mirror.rateLimitUntil);
        }
        if (!uncertain && !allUnavailable) {
            self.parent.emptyNameSearch = ^(SGLyricsQuery *again, void (^answer)(SGLyricsResult *)) {
                plusLookup(again, NO, answer);
            };
        } else {
            [self.parent noteFailure:YES];
            self.parent.recoveryUnavailable = allUnavailable;
            self.parent.rateLimitUntil = until;
        }
    }
    void (^done)(SGLyricsResult *) = self.done;
    self.done = nil;
    done(result);
}
- (void)startNext {
    if (!self.done || self.parent.cancelled) return;
    NSString *host = self.hosts[self.mirrors.count];
    NSURL *url = SGLyricsURL([NSString stringWithFormat:@"https://%@/v2/lyrics/get", host], self.parameters);
    SGLyricsRequestContext *mirror = [SGLyricsRequestContext childOf:self.parent];
    [self.mirrors addObject:mirror];
    [self.parent onCancel:^{ [mirror cancelRequests]; }];
    NSUInteger started = self.mirrors.count;
    if (started < self.hosts.count) {
        __weak SGPlusLookup *weak = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPlusHedgeSeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SGPlusLookup *active = weak;
            if (active.mirrors.count == started) [active startNext];
        });
    }
    SGLyricsSourceRequestIn(mirror, url, nil, nil, ^(NSData *data, NSInteger status) {
        if (mirror.cancelled) return;
        SGLyricsTransform(^id {
            if (mirror.cancelled) return nil;
            id root = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            id rows = SGLyricsField(root, @"lyrics");
            id sources = SGLyricsField(SGLyricsField(root, @"processingTime"), @"sourcesStatus");
            BOOL upstreamFailed = NO, onlyUnavailable = YES;
            for (id source in [sources isKindOfClass:NSDictionary.class] ? [sources allValues] : @[]) {
                id outcome = SGLyricsField(source, @"status");
                if ([outcome isEqual:@"RTO"] || [outcome isEqual:@"BAD"]) upstreamFailed = YES;
                if (![outcome isEqual:@"BAD"] && ![outcome isEqual:@"SKIP"]) onlyUnavailable = NO;
            }
            BOOL structured404 = status == 404 && [root isKindOfClass:NSDictionary.class] &&
                (([sources isKindOfClass:NSDictionary.class] && [sources count]) ||
                 [SGLyricsField(SGLyricsField(root, @"error"), @"status") isEqual:@404]);
            BOOL malformed = (status == 200 && ![root isKindOfClass:NSDictionary.class]) ||
                (status == 404 && !structured404);
            [mirror noteFailure:upstreamFailed || malformed];
            mirror.definiteMiss = !upstreamFailed && (structured404 ||
                (status == 200 && [rows isKindOfClass:NSArray.class] && ![rows count]));
            mirror.recoveryUnavailable = mirror.recoveryUnavailable || mirror.originUnavailable ||
                (structured404 && upstreamFailed && onlyUnavailable);
            SGLyricsResult *result = status == 200 ? SGLyricsPlusResult(root) : nil;
            if (status == 200 && !mirror.definiteMiss && !result) [mirror noteFailure:YES];
            return result;
        }, ^(SGLyricsResult *result) {
            [mirror finishRequests];
            [self complete:result host:host];
        });
    });
}
@end

static void plusLookup(SGLyricsQuery *query, BOOL withISRC, void (^done)(SGLyricsResult *)) {
    if (!SGLyricsMatchKey(query.title).length || !SGLyricsMatchKey(query.artist).length) { done(nil); return; }
    SGLyricsRequestContext *parent = query.requestContext;
    if (parent.cancelled) return;
    if (SGLyricsRemotePathBlocked()) { [parent noteFailure:YES]; done(nil); return; }
    SGPlusLookup *lookup = [SGPlusLookup new];
    lookup.parent = parent;
    lookup.done = done;
    lookup.mirrors = [NSMutableArray array];
    NSMutableArray *hosts = [SGLyricsPlusHosts() mutableCopy];
    if (preferredPlusHost && [hosts containsObject:preferredPlusHost]) {
        [hosts removeObject:preferredPlusHost];
        [hosts insertObject:preferredPlusHost atIndex:0];
    }
    NSMutableArray *healthy = [NSMutableArray array], *degraded = [NSMutableArray array];
    for (NSString *host in hosts)
        [(SGLyricsHostHealth(host) == SGLyricsHostHealthy ? healthy : degraded) addObject:host];
    lookup.hosts = [healthy arrayByAddingObjectsFromArray:degraded];
    NSMutableDictionary *parameters = [@{@"title": query.title, @"artist": SGLyricsLeadArtist(query.artist), @"album": query.album ?: @"", @"duration": [NSString stringWithFormat:@"%.3f", (double)MAX(0, query.seconds)]} mutableCopy];
    lookup.parameters = parameters;
    BOOL eligible = withISRC && query.trackID.length == 22 && parent.batch == SGLyricsBatchNone;
    if (eligible && !parent.userInitiated) lookup.isrcCooldown = SGLyricsHostRateLimitUntil(@"spclient.wg.spotify.com");
    if (!eligible || lookup.isrcCooldown > 0) {
        [lookup startNext];
        return;
    }
    dispatch_block_t cancel = SGSpotifyISRCWithOutcome([@"spotify:track:" stringByAppendingString:query.trackID], 1,
        ^(NSString *isrc, BOOL failed) {
            lookup.isrcFailed = failed;
            if (isrc.length) parameters[@"isrc"] = isrc;
            [lookup startNext];
        });
    [parent onCancel:cancel];
}

SGLyricsAsk SGLyricsPlusAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ SGLyricsPlusAsk(query, done); }); return; }
    plusLookup(query, YES, done);
};
