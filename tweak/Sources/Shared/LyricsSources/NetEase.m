// NetEase Cloud Music censors swear words with asterisks.
#import "Core/SGCore.h"
#import "LyricsSources.h"
#import "LyricsHosts.h"

static const NSTimeInterval kTimeout = 3;
// A NetEase recording is only taken when its length is this close to the track's, so the words fall
// on the same beat.
static const NSInteger kLengthSlack = 3;
static const NSUInteger kTriedSongs = 3;

static void get(SGLyricsRequestContext *context, NSString *path, NSDictionary<NSString *, NSString *> *query,
                void (^done)(NSDictionary *root, NSURLResponse *response, NSError *error)) {
    NSURL *url = SGLyricsURL([@"https://music.163.com/api/" stringByAppendingString:path], query);
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:kTimeout];
    SGLyricsMarkRequest(request);
    [request setValue:@"https://music.163.com" forHTTPHeaderField:@"Referer"];
    NSURLSessionDataTask *task = SGBoundedRequestTask(request, 0, ^(NSData *data, NSURLResponse *response, NSError *error) {
        SGLyricsNoteReply(response, error);
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id root = data && !error && status >= 200 && status < 300 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        id code = SGLyricsField(root, @"code");
        if (code && ![code isEqual:@200]) root = nil;
        if (error || !root) SGLog(@"netease: %@ failed: status %ld, error %ld", path, (long)[(NSHTTPURLResponse *)response statusCode], (long)error.code);
        dispatch_async(dispatch_get_main_queue(), ^{ done([root isKindOfClass:NSDictionary.class] ? root : nil, response, error); });
    });
    [context trackTask:task];
    [task resume];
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

static void tryLyrics(SGLyricsRequestContext *context, NSArray<NSString *> *songs, NSUInteger index,
                      SGLyricsResult *fallback, void (^done)(SGLyricsResult *)) {
    if (index >= songs.count) {
        done(fallback);
        return;
    }
    get(context, @"song/lyric/v1", @{@"id": songs[index], @"lv": @"1", @"yv": @"1", @"tv": @"-1"}, ^(NSDictionary *root, NSURLResponse *response, NSError *error) {
        if ([(NSHTTPURLResponse *)response statusCode] == 429) {
            SGLyricsRequestContext *attempt = fallback ? [SGLyricsRequestContext new] : context;
            [attempt noteResponse:response error:error];
            context.rateLimitUntil = attempt.rateLimitUntil;
            done(fallback);
            return;
        }
        id yrc = [root[@"yrc"] isKindOfClass:NSDictionary.class] ? root[@"yrc"][@"lyric"] : nil;
        NSArray<SGKaraokeLine *> *lines = [yrc isKindOfClass:NSString.class] ? SGLyricsPieceLines(yrc, NO) : nil;
        if (lines) {
            SGLog(@"netease: %lu word timed lines", (unsigned long)lines.count);
            SGLyricsResult *result = [SGLyricsResult new];
            result.wordTimed = result.synced = YES;
            result.karaokeLines = lines;
            done(result);
        } else {
            SGLyricsResult *lrc = fallback ?: SGLyricsLRCResult(SGLyricsField(root[@"lrc"], @"lyric"));
            tryLyrics(context, songs, index + 1, lrc.synced ? lrc : nil, ^(SGLyricsResult *result) {
                if (!result) {
                    [context noteResponse:response error:error];
                    [context noteFailure:!root || (yrc && yrc != NSNull.null && ![yrc isEqual:@""])];
                }
                done(result);
            });
        }
    });
}

static BOOL creditedArtist(id artist, NSString *lead) {
    for (NSString *key in @[@"name", @"alias", @"alia", @"tns", @"trans"]) {
        id value = SGLyricsField(artist, key);
        if ([value isKindOfClass:NSArray.class]) {
            for (id name in value) if (SGLyricsSameArtist(name, lead)) return YES;
        } else if (SGLyricsSameArtist(value, lead)) return YES;
    }
    return NO;
}

SGLyricsAsk SGNetEaseAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    NSString *lead = [query.artist componentsSeparatedByString:@" feat"].firstObject.lowercaseString;
    NSString *title = query.title;
    NSInteger seconds = query.seconds;
    if (!title.length || !lead.length || seconds <= 0) {
        done(nil);
        return;
    }
    get(query.requestContext, @"cloudsearch/pc", @{@"s": [NSString stringWithFormat:@"%@ %@", title, lead], @"type": @"1", @"limit": @"10"}, ^(NSDictionary *root, NSURLResponse *response, NSError *error) {
        [query.requestContext noteResponse:response error:error];
        [query.requestContext noteFailure:!root];
        id result = [root[@"result"] isKindOfClass:NSDictionary.class] ? root[@"result"] : nil;
        id songs = result[@"songs"];
        if (root && ![songs isKindOfClass:NSArray.class] && ![result[@"songCount"] isEqual:@0])
            [query.requestContext noteFailure:YES];
        if ([root[@"code"] isEqual:@200] && (([songs isKindOfClass:NSArray.class] && ![songs count])
            || (!songs && [result[@"songCount"] isEqual:@0])))
            query.requestContext.emptyNameSearch = SGNetEaseAsk;
        NSMutableArray<NSDictionary *> *fitting = [NSMutableArray array];
        for (NSDictionary *song in [songs isKindOfClass:NSArray.class] ? songs : @[]) {
            if (![song isKindOfClass:NSDictionary.class]) continue;
            if (![SGLyricsMatchKey(song[@"name"]) isEqualToString:SGLyricsMatchKey(title)]) continue;
            NSString *identifier = SGLyricsDecimalID(song[@"id"]);
            double duration;
            if (!identifier || !SGLyricsNumber(song[@"dt"] ?: song[@"duration"], &duration)) continue;
            double distanceMs = fabs(duration - seconds * 1000.0);
            if (distanceMs > kLengthSlack * 1000) continue;
            id artists = song[@"ar"] ?: song[@"artists"];
            for (NSDictionary *credited in [artists isKindOfClass:NSArray.class] ? artists : @[]) {
                if (creditedArtist(credited, lead)) {
                    [fitting addObject:@{@"id": identifier, @"distanceMs": @(distanceMs)}];
                    break;
                }
            }
        }
        [fitting sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"distanceMs"] compare:b[@"distanceMs"]];
        }];
        NSArray *ids = [[fitting valueForKey:@"id"] subarrayWithRange:NSMakeRange(0, MIN(fitting.count, kTriedSongs))];
        if (!ids.count) SGLog(@"netease: no matching recording");
        tryLyrics(query.requestContext, ids, 0, nil, done);
    });
};
