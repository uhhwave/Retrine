// NetEase Cloud Music censors swear words with asterisks.
#import "Core/SGCore.h"
#import "LyricsSources.h"
#import "LyricsHosts.h"

static const NSTimeInterval kTimeout = 3;
// A NetEase recording is only taken when its length is this close to the track's, so the words fall
// on the same beat.
static const NSInteger kLengthSlack = 3;
static const NSUInteger kTriedSongs = 3;

// `parse` reads the reply on the session's queue, nil for one that is no dictionary; `done` gets the root and parsed value on the main queue.
static void get(SGLyricsRequestContext *context, NSString *path, NSDictionary<NSString *, NSString *> *query,
                id (^parse)(NSDictionary *root),
                void (^done)(NSDictionary *root, id parsed, NSURLResponse *response, NSError *error)) {
    if (context.cancelled) return;
    NSURL *url = SGLyricsURL([@"https://music.163.com/api/" stringByAppendingString:path], query);
    if (SGLyricsRemotePathBlocked()) {
        [context noteFailure:YES];
        dispatch_async(dispatch_get_main_queue(), ^{ if (!context.cancelled) done(nil, nil, nil, nil); });
        return;
    }
    if (SGLyricsSkipRateLimitedHost(context, url)) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (!context.cancelled) done(nil, nil, nil, nil); });
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:kTimeout];
    SGLyricsMarkRequest(request);
    [request setValue:@"https://music.163.com" forHTTPHeaderField:@"Referer"];
    NSTimeInterval start = NSProcessInfo.processInfo.systemUptime;
    NSURLSessionDataTask *task = SGBoundedRequestTask(request, 0, ^(NSData *data, NSURLResponse *response, NSError *error) {
        [context noteResponse:response error:error URL:url elapsed:NSProcessInfo.processInfo.systemUptime - start];
        if (context.cancelled) return;
        SGLyricsNoteReply(response, error);
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id root = data && !error && status >= 200 && status < 300 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        id code = SGLyricsField(root, @"code");
        if (code && ![code isEqual:@200]) root = nil;
        if (error || !root) SGLog(@"netease: %@ failed: status %ld, error %ld", path, (long)[(NSHTTPURLResponse *)response statusCode], (long)error.code);
        NSDictionary *dict = [root isKindOfClass:NSDictionary.class] ? root : nil;
        id parsed = parse ? parse(dict) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!context.cancelled) done(dict, parsed, response, error);
        });
    });
    if (!context || [context trackTask:task]) [task resume];
}

// [43060,3600](43060,120,0)To (43180,330,0)seize (43510,420,0)everything …
// A line's start and length in ms, then each piece's start and length before its text. A piece not
// ending in a space runs on into the next one ("wanted" "…"), as in richsync. KuGou's KRC is written
// the same way, its pieces in <> and timed from the start of their line instead of the track's.
NSArray<SGKaraokeLine *> *SGLyricsPieceLines(NSString *body, BOOL krc) {
    static NSRegularExpression *header, *yrcPiece, *krcPiece;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        header = [NSRegularExpression regularExpressionWithPattern:@"^\\[(-?\\d+),(-?\\d+)\\]" options:0 error:nil];
        yrcPiece = [NSRegularExpression regularExpressionWithPattern:@"\\((-?\\d+),(-?\\d+),-?\\d+\\)" options:0 error:nil];
        krcPiece = [NSRegularExpression regularExpressionWithPattern:@"<(-?\\d+),(-?\\d+),-?\\d+>" options:0 error:nil];
    });
    NSRegularExpression *piece = krc ? krcPiece : yrcPiece;
    NSMutableArray<SGKaraokeLine *> *lines = [NSMutableArray array];
    for (NSString *row in [body componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSTextCheckingResult *head = [header firstMatchInString:row options:0 range:NSMakeRange(0, row.length)];
        if (!head) continue;
        NSArray<NSTextCheckingResult *> *pieces = [piece matchesInString:row options:0 range:NSMakeRange(NSMaxRange(head.range), row.length - NSMaxRange(head.range))];
        double startMs, durationMs;
        if (!SGLyricsNumber([row substringWithRange:[head rangeAtIndex:1]], &startMs) ||
            !SGLyricsNumber([row substringWithRange:[head rangeAtIndex:2]], &durationMs) ||
            startMs + durationMs > SGKaraokeMaxTimeMs) return nil;
        NSInteger lineStart = (NSInteger)startMs, lineEnd = lineStart + (NSInteger)durationMs;
        NSInteger previous = lineStart;
        NSMutableArray<SGKaraokePiece *> *timed = [NSMutableArray array];
        for (NSUInteger i = 0; i < pieces.count; i++) {
            NSUInteger from = NSMaxRange(pieces[i].range), to = i + 1 < pieces.count ? pieces[i + 1].range.location : row.length;
            NSString *raw = [row substringWithRange:NSMakeRange(from, to - from)];
            SGKaraokePiece *piece = [SGKaraokePiece new];
            piece.text = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            double atMs, lengthMs;
            if (!SGLyricsNumber([row substringWithRange:[pieces[i] rangeAtIndex:1]], &atMs) ||
                !SGLyricsNumber([row substringWithRange:[pieces[i] rangeAtIndex:2]], &lengthMs)) return nil;
            if (krc) atMs += lineStart;
            if (atMs < previous || atMs + MAX(lengthMs, 1) > SGKaraokeMaxTimeMs) return nil;
            piece.start = (NSInteger)atMs;
            // A piece of no length is still shown, for a moment.
            piece.end = piece.start + MAX((NSInteger)lengthMs, 1);
            previous = piece.start;
            // A space ends the word after the piece, even one in front of it.
            piece.spaceAfter = raw.length > piece.text.length;
            [timed addObject:piece];
        }
        SGKaraokeLine *line = SGKaraokePieceLine(timed, lineStart, lineEnd);
        if (line) [lines addObject:line];
    }
    return lines.count ? lines : nil;
}

NSArray<SGKaraokeLine *> *SGNetEaseLines(NSString *yrc, NSString *lrc) {
    NSArray<SGKaraokeLine *> *lines = SGLyricsPieceLines(yrc, NO);
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (NSString *row in [lrc componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        [texts addObject:[row stringByReplacingOccurrencesOfString:@"^(\\[[^\\]]*\\])+" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, row.length)]];
    }
    return SGKaraokeSpacedLines(lines, texts, NO) ?: lines;
}

static void tryLyrics(SGLyricsRequestContext *context, NSString *title, NSString *artist, NSArray<NSDictionary *> *songs, NSUInteger index,
                      SGLyricsResult *fallback, void (^done)(SGLyricsResult *)) {
    if (context.cancelled) return;
    if (index >= songs.count) {
        if (!fallback && !context.failed && !context.emptyNameSearch) context.definiteMiss = YES;
        done(fallback);
        return;
    }
    SGLyricsRequestContext *attempt = [SGLyricsRequestContext childOf:context];
    [context onCancel:^{ [attempt cancelRequests]; }];
    BOOL hasFallback = fallback != nil;
    __block BOOL malformedYrc = NO;
    get(attempt, @"song/lyric/v1", @{@"id": songs[index][@"id"], @"lv": @"1", @"yv": @"1", @"tv": @"-1"}, ^id(NSDictionary *root) {
        id yrc = [root[@"yrc"] isKindOfClass:NSDictionary.class] ? root[@"yrc"][@"lyric"] : nil;
        id lrcText = SGLyricsField(root[@"lrc"], @"lyric");
        NSArray<SGKaraokeLine *> *lines = [yrc isKindOfClass:NSString.class] ? SGNetEaseLines(yrc, [lrcText isKindOfClass:NSString.class] ? lrcText : nil) : nil;
        malformedYrc = yrc && yrc != NSNull.null && ![yrc isEqual:@""] && !lines;
        if (lines) {
            SGLyricsResult *result = [SGLyricsResult new];
            result.wordTimed = result.synced = YES;
            result.karaokeLines = lines;
            result = SGLyricsWithoutCredits(result, title, artist, NULL);
            if (result) return result;
        }
        if (hasFallback) return nil;
        SGLyricsResult *lrc = SGLyricsLRCResult(lrcText);
        return lrc.synced ? SGLyricsWithoutCredits(lrc, title, artist, NULL) : nil;
    }, ^(NSDictionary *root, SGLyricsResult *parsed, NSURLResponse *response, NSError *error) {
        [attempt finishRequests];
        if (attempt.rateLimitUntil) {
            context.rateLimitUntil = attempt.rateLimitUntil;
            if (!fallback) [context noteFailure:YES];
            done(fallback);
            return;
        }
        if (parsed.wordTimed) {
            SGLog(@"netease: %lu word timed lines", (unsigned long)parsed.karaokeLines.count);
            done(parsed);
        } else {
            SGLyricsResult *lrc = fallback ?: parsed;
            tryLyrics(context, title, artist, songs, index + 1, lrc.synced ? lrc : nil, ^(SGLyricsResult *result) {
                if (!result) {
                    [context noteFailure:attempt.failed || !root || malformedYrc];
                }
                done(result);
            });
        }
    });
}

// Every name NetEase has for the song: its own, and those it lists beside it (a translation, a romanised title).
static NSArray<NSString *> *titlesOf(NSDictionary *song) {
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    if ([song[@"name"] isKindOfClass:NSString.class]) [titles addObject:song[@"name"]];
    for (NSString *key in @[@"alias", @"alia", @"tns", @"transNames"]) {
        for (id name in [song[key] isKindOfClass:NSArray.class] ? song[key] : @[]) {
            if ([name isKindOfClass:NSString.class]) [titles addObject:name];
        }
    }
    return titles;
}

static NSArray<NSString *> *artistsOf(NSDictionary *song) {
    NSMutableArray<NSString *> *artists = [NSMutableArray array];
    id list = song[@"ar"] ?: song[@"artists"];
    for (NSDictionary *credited in [list isKindOfClass:NSArray.class] ? list : @[]) {
        if (![credited isKindOfClass:NSDictionary.class]) continue;
        for (NSString *key in @[@"name", @"alias", @"alia", @"tns", @"trans"]) {
            id value = credited[key];
            for (id name in [value isKindOfClass:NSArray.class] ? value : value ? @[value] : @[]) {
                if ([name isKindOfClass:NSString.class]) [artists addObject:name];
            }
        }
    }
    return artists;
}

SGLyricsAsk SGNetEaseAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ SGNetEaseAsk(query, done); }); return; }
    NSString *lead = SGLyricsLeadArtist(query.artist).lowercaseString;
    NSString *title = query.title;
    NSInteger seconds = query.seconds;
    if (!SGLyricsBareTitle(title).length || !lead.length || seconds <= 0) {
        done(nil);
        return;
    }
    get(query.requestContext, @"cloudsearch/pc", @{@"s": [NSString stringWithFormat:@"%@ %@", title, lead], @"type": @"1", @"limit": @"10"}, nil, ^(NSDictionary *root, id parsed, NSURLResponse *response, NSError *error) {
        [query.requestContext noteFailure:!root];
        id result = [root[@"result"] isKindOfClass:NSDictionary.class] ? root[@"result"] : nil;
        id songs = result[@"songs"];
        if (root && ![songs isKindOfClass:NSArray.class] && ![result[@"songCount"] isEqual:@0])
            [query.requestContext noteFailure:YES];
        if ([root[@"code"] isEqual:@200] && (([songs isKindOfClass:NSArray.class] && ![songs count])
            || (!songs && [result[@"songCount"] isEqual:@0])))
            query.requestContext.emptyNameSearch = SGNetEaseAsk;
        // The search also answers with the artist's other songs, some as long as the track to the second, so the title
        // counts as well. When a recording names the artist directly, drop unverified other-script-artist candidates.
        __block BOOL hasVerifiedArtist = NO;
        NSMapTable<NSDictionary *, NSNumber *> *fits = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:0];
        NSArray<NSDictionary *> *matched = SGLyricsBestFirst([songs isKindOfClass:NSArray.class] ? songs : @[], SGLyricsFitUnread, ^SGLyricsFit(NSDictionary *song) {
            if (![song isKindOfClass:NSDictionary.class] || !SGLyricsDecimalID(song[@"id"])) return SGLyricsFitNone;
            double duration;
            if (!SGLyricsNumber(song[@"dt"] ?: song[@"duration"], &duration)) return SGLyricsFitNone;
            if (duration <= 0 || fabs(duration - seconds * 1000.0) > kLengthSlack * 1000) return SGLyricsFitNone;
            NSArray<NSString *> *artists = artistsOf(song), *titles = titlesOf(song);
            if (!artists.count || !titles.count) return SGLyricsFitNone;
            // A primary title's recording edition (Live, Acoustic, Remix, Instrumental) governs even when a translated alias omits it.
            NSString *primary = [song[@"name"] isKindOfClass:NSString.class] ? song[@"name"] : nil;
            if (primary.length) {
                NSMutableSet *songVer = [SGLyricsTitleVersion(primary) mutableCopy];
                NSMutableSet *wantVer = [SGLyricsTitleVersion(title) mutableCopy];
                [songVer removeObject:@"cover"];
                [wantVer removeObject:@"cover"];
                if (![songVer isEqualToSet:wantVer]) return SGLyricsFitNone;
            }
            SGLyricsFit fit = SGLyricsRecordFit(titles, artists, title, lead);
            if (fit > SGLyricsFitRead) hasVerifiedArtist = YES;
            [fits setObject:@(fit) forKey:song];
            return fit;
        }, ^NSInteger(NSDictionary *song) {
            double duration = 0;
            SGLyricsNumber(song[@"dt"] ?: song[@"duration"], &duration);
            return (NSInteger)llround(fabs(duration - seconds * 1000.0));
        });
        NSMutableArray<NSDictionary *> *fitting = [NSMutableArray array];
        for (NSDictionary *song in matched) {
            if (hasVerifiedArtist && [fits objectForKey:song].integerValue <= SGLyricsFitRead) continue;
            NSString *identifier = SGLyricsDecimalID(song[@"id"]);
            if (identifier) [fitting addObject:@{@"id": identifier}];
        }
        if (!fitting.count) SGLog(@"netease: no matching recording");
        tryLyrics(query.requestContext, title, query.artist, [fitting subarrayWithRange:NSMakeRange(0, MIN(fitting.count, kTriedSongs))], 0, nil, done);
    });
};
