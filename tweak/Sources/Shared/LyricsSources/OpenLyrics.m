#import "LyricsSources.h"
#import "Shared/Haptics/Haptics.h"

static const double kLengthSlackSeconds = 4;
static NSString *const kProvider = @"Open Lyrics";

static BOOL matchesLength(SGLyricsQuery *query, id length, BOOL apple) {
    if (!apple && (!length || length == NSNull.null)) return YES;
    double duration;
    if (!SGLyricsNumber(length, &duration)) return NO;
    if (apple) duration /= 1000;
    return query.seconds <= 0 || fabs(duration - query.seconds) <= kLengthSlackSeconds;
}

static NSString *normalizedISRC(id code) {
    if (![code isKindOfClass:NSString.class]) return nil;
    return [code stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].uppercaseString;
}

@interface SGOpenCandidate : NSObject
@property (nonatomic, copy) NSString *isrc;
@property (nonatomic, strong) SGLyricsResult *result;
@end
@implementation SGOpenCandidate
@end

static BOOL credit(NSString *text) {
    static NSRegularExpression *header;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        header = [NSRegularExpression regularExpressionWithPattern:
            @"^\\s*(?:\\[(?:ar|ti|al|by|offset|length):|(?:lyrics(?: by)?|music(?: by)?|written by|composed by|arranged by|produced by|作[詞词曲]|編曲|编曲|[詞词曲]|작사|작곡|편곡)\\s*[:：])"
            options:NSRegularExpressionCaseInsensitive error:nil];
    });
    return [header firstMatchInString:text options:0 range:NSMakeRange(0, text.length)] != nil;
}

static SGLyricsResult *plainResult(NSString *plain) {
    NSArray *rows = [plain componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    if (!rows.count || rows.count > 4000) return nil;
    NSMutableArray *kept = [NSMutableArray array];
    for (NSString *row in rows) {
        if (!kept.count && (credit(row) || ![row stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length)) continue;
        [kept addObject:row];
    }
    return SGLyricsPlainTextResult([kept componentsJoinedByString:@"\n"], kProvider);
}

static SGKaraokeLine *wordLine(NSArray *pieces, NSString *text, BOOL apple) {
    if (![pieces isKindOfClass:NSArray.class] || !pieces.count || pieces.count > 1000) return nil;
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    NSUInteger cursor = 0;
    BOOL part = NO;
    SGKaraokeLine *line = [SGKaraokeLine new];
    for (NSDictionary *piece in pieces) {
        NSString *raw = SGLyricsString(SGLyricsField(piece, @"text"), 1024);
        NSString *token = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!raw) return nil;
        if (!token.length) continue;
        double start, end;
        if (!SGLyricsNumber(piece[apple ? @"timestamp" : @"start"], &start) ||
            !SGLyricsNumber(piece[apple ? @"endtime" : @"end"], &end) || llround(end) <= llround(start) ||
            llround(start) < words.lastObject.start) return nil;
        SGKaraokeWord *word = [SGKaraokeWord new];
        word.text = token;
        word.start = llround(start);
        word.end = llround(end);
        if (apple) {
            word.joined = part;
            part = [piece[@"part"] isEqual:@YES];
        } else {
            NSRange found = [text rangeOfString:token options:0 range:NSMakeRange(cursor, text.length - cursor)];
            if (found.location == NSNotFound) return nil;
            if ([[text substringWithRange:NSMakeRange(cursor, found.location - cursor)]
                rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet].location != NSNotFound) return nil;
            word.joined = words.count && found.location == cursor;
            cursor = NSMaxRange(found);
        }
        [words addObject:word];
        line.end = MAX(line.end, word.end);
    }
    if (!words.count) return nil;
    if (!apple && [[text substringFromIndex:cursor] rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet].location != NSNotFound) return nil;
    line.start = words.firstObject.start;
    line.words = words;
    line.timing = SGKaraokeTimingWords;
    return line;
}

static SGLyricsResult *rowsResult(NSArray *rows, NSString *level, BOOL apple, id agents) {
    if (![rows isKindOfClass:NSArray.class] || rows.count > 2000) return nil;
    BOOL plain = [level isEqual:@"plain"] || [level isEqual:@"none"];
    BOOL lineOnly = [level isEqual:@"line"];
    NSMutableArray<SGKaraokeLine *> *lines = [NSMutableArray array];
    NSMutableArray *texts = [NSMutableArray array];
    NSMutableArray *voices = [NSMutableArray array];
    for (NSDictionary *row in rows) {
        if (![row isKindOfClass:NSDictionary.class]) return nil;
        if ([row[@"isInstrumental"] isEqual:@YES] || [row[@"isCue"] isEqual:@YES]) continue;
        NSArray *pieces = row[apple ? @"text" : @"words"];
        NSString *text = SGLyricsString(row[@"text"], 4096);
        if (apple && [pieces isKindOfClass:NSArray.class] && pieces.count == 1)
            text = SGLyricsString(SGLyricsField(pieces.firstObject, @"text"), 4096);
        if (text && !lines.count && !texts.count && credit(text)) continue;
        NSString *voice = SGLyricsString(row[@"agent"], 64) ?: SGLyricsDecimalID(row[@"agent"]);
        if (plain) {
            for (NSString *part in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
                if (!texts.count && (credit(part) || ![part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length)) continue;
                [texts addObject:part];
                if (!SGKaraokeIsBreak(part)) [voices addObject:voice ?: @""];
            }
            continue;
        }
        double start, end;
        if (!SGLyricsNumber(row[apple ? @"timestamp" : @"start"], &start)) return nil;
        id until = row[apple ? @"endtime" : @"end"];
        BOOL hasEnd = until && until != NSNull.null;
        if (hasEnd && (!SGLyricsNumber(until, &end) || end < start)) return nil;
        SGKaraokeLine *line = !lineOnly && (apple || text.length) ? wordLine(pieces, text, apple) : nil;
        if (!line && text.length) {
            NSArray *starts = hasEnd ? @[@(llround(start)), @(llround(end))] : @[@(llround(start))];
            line = SGKaraokeEstimatedLines(starts, hasEnd ? @[text, @""] : @[text]).firstObject;
        }
        if (!line) {
            if (text) continue;
            return nil;
        }
        if (!lines.count && credit(SGKaraokeLineText(line))) continue;
        line.voice = voice;
        if (apple) line.backing = wordLine(row[@"backgroundText"], nil, YES);
        if ([row[apple ? @"background" : @"isBackground"] isEqual:@YES] && lines.count && !lines.lastObject.backing)
            lines.lastObject.backing = line;
        else [lines addObject:line];
    }
    if (plain) {
        SGLyricsResult *result = SGLyricsPlainTextResult([texts componentsJoinedByString:@"\n"], kProvider);
        [result.karaokeLines enumerateObjectsUsingBlock:^(SGKaraokeLine *line, NSUInteger i, BOOL *stop) {
            if ([voices[i] length]) line.voice = voices[i];
        }];
        SGLyricsApplyAgents(result.karaokeLines, agents);
        return result;
    }
    SGLyricsApplyAgents(lines, agents);
    return SGLyricsResultWithLines(lines, kProvider);
}

typedef NS_ENUM(NSUInteger, SGOpenEndpoint) { Liriqo, LrcMux, ITunes, AppleLyrics };
typedef NS_ENUM(NSUInteger, SGOpenMiss) { EmptySearch, RejectedCandidate };

static id decode(SGLyricsQuery *query, SGOpenEndpoint endpoint, NSDictionary *root, NSInteger status) {
    if (![root isKindOfClass:NSDictionary.class]) return nil;
    if (status == 404) {
        if (endpoint == LrcMux && [root[@"status"] isEqual:@404] && [root[@"detail"] isEqual:@"no lyrics found"])
            return @(EmptySearch);
        if (endpoint == AppleLyrics && [root[@"error"] isEqual:@YES] && [root[@"message"] isEqual:@"Lyrics not found"])
            return @(RejectedCandidate);
        return nil;
    }
    if (status != 200) return nil;
    if (endpoint == ITunes) {
        NSArray *items = root[@"results"];
        if (![items isKindOfClass:NSArray.class] || items.count > 100) return nil;
        if (!items.count) return @(EmptySearch);
        NSString *best = nil;
        double distance = DBL_MAX;
        for (NSDictionary *item in items) {
            NSString *title = SGLyricsString(SGLyricsField(item, @"trackName"), 1024);
            NSString *artist = SGLyricsString(SGLyricsField(item, @"artistName"), 1024);
            if (!artist.length || SGLyricsSongRank(query.title, query.artist, title, @[artist]) != 3 ||
                !matchesLength(query, item[@"trackTimeMillis"], YES)) continue;
            NSString *identifier = SGLyricsDecimalID(item[@"trackId"]);
            double delta = fabs([item[@"trackTimeMillis"] doubleValue] / 1000 - query.seconds);
            if (identifier && (!best || (query.seconds > 0 && delta < distance))) {
                best = identifier;
                distance = delta;
            }
        }
        return best ?: (id)@(RejectedCandidate);
    }
    id agents = SGLyricsField(root[@"metadata"], @"agents");
    if (endpoint == AppleLyrics) {
        id length = SGLyricsField(root[@"metadata"], @"duration");
        double duration;
        if (length && length != NSNull.null) {
            if (!SGLyricsNumber(length, &duration)) return nil;
            if (query.seconds > 0 && fabs(duration / 1000 - query.seconds) > kLengthSlackSeconds) return @(RejectedCandidate);
        }
        NSArray *ttml = SGTTMLLines(root[@"ttmlContent"]);
        if (ttml.count) {
            NSUInteger first = 0;
            while (first < ttml.count && credit(SGKaraokeLineText(ttml[first]))) first++;
            if (first < ttml.count) {
                if (first) ttml = [ttml subarrayWithRange:NSMakeRange(first, ttml.count - first)];
                if (first || agents) SGLyricsApplyAgents(ttml, agents);
                return SGLyricsResultWithLines(ttml, kProvider);
            }
        }
        return rowsResult(root[@"content"], SGLyricsString(root[@"type"], 32).lowercaseString, YES, agents)
            ?: plainResult(SGLyricsString(root[@"plain"], 262144));
    }
    BOOL primary = endpoint == Liriqo;
    if (primary && [root[@"count"] isEqual:@0] && [root[@"tracks"] isEqual:@[]] &&
        ![root[@"partial"] isEqual:@YES] && (!root[@"error"] || [root[@"error"] isEqual:@"No matching lyrics found"]))
        return @(EmptySearch);
    NSDictionary *track = root[primary ? @"primary" : @"track"];
    NSString *title = SGLyricsString(SGLyricsField(track, @"title"), 1024);
    NSString *artist = SGLyricsString(SGLyricsField(track, @"artist"), 1024);
    if (!title.length || !artist.length) return nil;
    if (!matchesLength(query, track[@"duration"], NO)) return @(RejectedCandidate);
    SGOpenCandidate *candidate = nil;
    if (SGLyricsSongRank(query.title, query.artist, title, @[artist]) != 3) {
        NSString *isrc = normalizedISRC(track[@"isrc"]);
        if (!isrc.length) return @(RejectedCandidate);
        candidate = SGOpenCandidate.new;
        candidate.isrc = isrc;
    }
    NSString *level = SGLyricsString(primary ? track[@"syncLevel"] : SGLyricsField(root[@"meta"], @"level"), 32);
    agents = SGLyricsField(track[@"metadata"], @"agents") ?: agents ?: SGLyricsField(root[@"meta"], @"agents");
    SGLyricsResult *result = rowsResult(primary ? track[@"timed"] : root[@"lines"], level.lowercaseString, NO, agents)
        ?: plainResult(SGLyricsString(primary ? track[@"plain"] : root[@"plain"], 262144));
    if (!candidate) return result;
    candidate.result = result;
    return candidate;
}

static void lookup(SGLyricsQuery *query, SGLyricsRequestContext *context, SGOpenEndpoint endpoint,
                   NSString *identifier, void (^done)(id)) {
    if (context.cancelled) return;
    NSURL *url;
    if (endpoint == AppleLyrics)
        url = SGLyricsURL(@"https://lyrics.paxsenix.org/apple-music/lyrics", @{@"id": identifier});
    else if (endpoint == ITunes)
        url = SGLyricsURL(@"https://itunes.apple.com/search", @{@"term": [NSString stringWithFormat:@"%@ %@", query.title,
            SGLyricsLeadArtist(query.artist)], @"entity": @"song", @"limit": @"10"});
    else {
        NSMutableDictionary *params = [@{@"title": query.title, @"artist": SGLyricsLeadArtist(query.artist)} mutableCopy];
        if (query.seconds > 0) params[@"duration"] = @(query.seconds).stringValue;
        if (query.album.length) params[@"album"] = query.album;
        url = SGLyricsURL(endpoint == Liriqo ? @"https://api.liriqo-alfarrizi.my.id/v1/lyrics" : @"https://api.lrcmux.dev/get", params);
    }
    SGLyricsSourceRequestIn(context, url, @{@"User-Agent": SGLyricsBrowserAgent}, nil, ^(NSData *data, NSInteger status) {
        SGLyricsTransform(^id {
            if (context.cancelled) return nil;
            id root = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            return decode(query, endpoint, root, status);
        }, ^(id value) {
            if (context.cancelled) return;
            if (endpoint == ITunes && [value isKindOfClass:NSString.class])
                lookup(query, context, AppleLyrics, value, done);
            else done(value);
        });
    });
}

static void searchCatalogs(SGLyricsQuery *query, NSString *trackID, NSTimeInterval deadline, void (^done)(SGLyricsResult *)) {
    SGLyricsRequestContext *parent = query.requestContext;
    if (parent.cancelled) return;
    NSTimeInterval remaining = deadline - NSProcessInfo.processInfo.systemUptime;
    if (remaining <= 0) { [parent noteFailure:YES]; done(nil); return; }
    SGLyricsQuery *captured = SGLyricsQuery.new;
    captured.title = query.title; captured.artist = query.artist;
    captured.album = query.album; captured.seconds = query.seconds;
    NSArray *endpoints = @[@(Liriqo), @(LrcMux), @(ITunes)];
    NSMutableSet<SGLyricsRequestContext *> *pending = [NSMutableSet set];
    __block SGLyricsResult *best;
    __block NSUInteger empty = 0, rejected = 0;
    __block NSTimeInterval retryAt = 0;
    __block BOOL finished = NO;
    __block NSString *spotifyISRC;
    __block NSMutableArray<SGOpenCandidate *> *waiting =
        parent.batch == SGLyricsBatchNone && SGLyricsIsSpotifyTrackID(trackID) ? [NSMutableArray array] : nil;
    __block dispatch_block_t cancelISRC;
    dispatch_block_t finish = ^{
        if (finished || parent.cancelled) return;
        finished = YES;
        if (cancelISRC) cancelISRC();
        for (SGLyricsRequestContext *child in pending) {
            retryAt = MAX(retryAt, child.rateLimitUntil);
            [child cancelRequests];
        }
        [pending removeAllObjects];
        if (!best) {
            if (empty == endpoints.count) {
                parent.emptyNameSearch = ^(SGLyricsQuery *again, void (^answer)(SGLyricsResult *)) {
                    searchCatalogs(again, nil, deadline, answer);
                };
            } else if (empty + rejected + waiting.count == endpoints.count) parent.definiteMiss = YES;
            else {
                [parent noteFailure:YES];
                parent.rateLimitUntil = MAX(parent.rateLimitUntil, retryAt);
            }
        }
        done(best);
    };
    __weak dispatch_block_t weakFinish = finish;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(remaining * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        dispatch_block_t expire = weakFinish;
        if (expire) expire();
    });
    void (^record)(id) = ^(id value) {
        if ([value isKindOfClass:SGOpenCandidate.class]) {
            SGOpenCandidate *candidate = value;
            value = [candidate.isrc isEqual:spotifyISRC] ? candidate.result : (id)@(RejectedCandidate);
        }
        if ([value isKindOfClass:SGLyricsResult.class]) {
            SGLyricsResult *candidate = value;
            if (!best || candidate.wordTimed || (candidate.synced && !best.synced)) best = candidate;
        } else if ([value isEqual:@(EmptySearch)]) empty++;
        else if ([value isEqual:@(RejectedCandidate)]) rejected++;
    };
    void (^resolveISRC)(NSString *, BOOL) = ^(NSString *isrc, BOOL failed) {
        if (finished || parent.cancelled) return;
        cancelISRC = nil;
        spotifyISRC = failed ? nil : normalizedISRC(isrc);
        for (SGOpenCandidate *candidate in waiting) {
            record(candidate);
            if (best.wordTimed) break;
        }
        waiting = nil;
        if (best.wordTimed || !pending.count) finish();
    };
    for (NSNumber *endpoint in endpoints) {
        SGLyricsRequestContext *child = [SGLyricsRequestContext childOf:parent];
        [pending addObject:child];
        [parent onCancel:^{ [child cancelRequests]; }];
        lookup(captured, child, endpoint.unsignedIntegerValue, nil, ^(id value) {
            [child finishRequests];
            if (finished || parent.cancelled) return;
            [pending removeObject:child];
            if (waiting && [value isKindOfClass:SGOpenCandidate.class]) {
                [waiting addObject:value];
                if (waiting.count > 1) return;
                if (SGLyricsHostCooldownActive(@"spclient.wg.spotify.com", parent.userInitiated)) {
                    resolveISRC(nil, NO);
                    return;
                }
                dispatch_block_t cancel = SGSpotifyISRCWithOutcome([@"spotify:track:" stringByAppendingString:trackID], 1, resolveISRC);
                // A cache hit resolves synchronously, before the cancellation block is returned.
                if (waiting) {
                    cancelISRC = cancel;
                    [parent onCancel:cancel];
                }
                return;
            }
            if (!value) retryAt = MAX(retryAt, child.rateLimitUntil);
            record(value);
            if (best.wordTimed || (!pending.count && !waiting.count)) finish();
        });
    }
}

SGLyricsAsk SGOpenLyricsAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ SGOpenLyricsAsk(query, done); }); return; }
    if (!SGLyricsMatchKey(query.title).length || !SGLyricsMatchKey(query.artist).length) { done(nil); return; }
    // Leave the walk one second to publish the best sheet before the adapter-wide cancellation.
    NSTimeInterval budget = SGLyricsRequestTimeoutSeconds - 1;
    searchCatalogs(query, query.trackID, NSProcessInfo.processInfo.systemUptime + budget, done);
};
