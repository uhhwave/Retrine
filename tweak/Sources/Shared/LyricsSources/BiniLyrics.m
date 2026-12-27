// BiniLyrics, the widest of the sources that serve Apple Music's own TTML: over a million recordings,
// word timed, and no key to ask for. Ask lrc.red directly: cross-host redirects are not followed.
// It files each TTML under the
// recording's ISRC: with Spotify's ISRC for the track, that file is asked for first, the exact recording.
// Else, or when it has none, the search by title, artist and length, so it needs a source before it in
// the order — or the player — to have named the track. The search answers with metadata and a link; the
// TTML itself is a second request, to a plain file host.
#import "Core/SGCore.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Haptics/SGHapticTrack.h"
#import "LyricsSources.h"
#import "LyricsHosts.h"
#import "Shared/Lyrics/KaraokeTiming.h"

static NSString *const kAPI = @"https://lrc.red/api/v1";
static NSURL *recordingURL(NSString *isrc, NSString *suffix) {
    return [NSURL URLWithString:[NSString stringWithFormat:@"https://lrc.red/s/%@%@", isrc, suffix]];
}
// A recording is only taken when its length is this close to the track's, so the words fall on the
// same beat. The search is by name, and a live or sped up cut of the same song is a different take.
static const NSInteger kLengthSlack = 4;

// The best of what the search found that is not named as another song: the title's own first, then word timing, then the
// closest length.
static NSDictionary *bestOf(id results, SGLyricsQuery *query) {
    NSInteger seconds = query.seconds;
    NSInteger (^lengthOf)(NSDictionary *) = ^NSInteger(NSDictionary *found) {
        double duration;
        return SGLyricsNumber(found[@"duration"], &duration) ? (NSInteger)duration : 0;
    };
    NSArray<NSDictionary *> *fitting = SGLyricsBestFirst([results isKindOfClass:NSArray.class] ? results : @[], SGLyricsFitUnread, ^SGLyricsFit(NSDictionary *found) {
        if (![found isKindOfClass:NSDictionary.class] || ![found[@"lyricsUrl"] isKindOfClass:NSString.class]) return SGLyricsFitNone;
        NSString *title = found[@"track_name"] ?: found[@"track"] ?: found[@"trackName"] ?: found[@"title"];
        NSString *artist = found[@"artist_name"] ?: found[@"artist"] ?: found[@"artistName"];
        NSInteger length = lengthOf(found);
        if (query.omitDuration && (!length || !title || !artist)) return SGLyricsFitNone;
        if (seconds > 0 && length > 0 && labs(length - seconds) > kLengthSlack) return SGLyricsFitNone;
        return SGLyricsRecordFit([title isKindOfClass:NSString.class] ? @[title] : @[],
                                 [artist isKindOfClass:NSString.class] ? @[artist] : @[], query.title, query.artist);
    }, ^NSInteger(NSDictionary *found) {
        NSInteger length = lengthOf(found);
        NSInteger off = seconds > 0 ? (length > 0 ? labs(length - seconds) : 1000) : 0;
        return [found[@"timing_type"] isEqual:@"word"] ? off : 10000 + off;
    });
    return fitting.firstObject;
}

static void searchByName(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    if (!query.title.length || !query.artist.length) {
        SGLog(@"binilyrics: no names to search");
        done(nil);
        return;
    }
    NSMutableDictionary<NSString *, NSString *> *search = [NSMutableDictionary dictionaryWithDictionary:@{
        @"track": query.title,
        @"artist": query.artist,
    }];
    if (query.seconds > 0 && !query.omitDuration) search[@"duration"] = @(query.seconds).stringValue;
    if (query.album.length) search[@"album"] = query.album;
    SGLyricsGetJSONTransformIn(query.requestContext, SGLyricsURL(kAPI, search), nil, ^id(id root) {
        id results = [root isKindOfClass:NSArray.class] ? nil : ([root isKindOfClass:NSDictionary.class] ? root[@"results"] : nil);
        if (root && ![results isKindOfClass:NSArray.class]) [query.requestContext noteFailure:YES];
        if ([results isKindOfClass:NSArray.class] && ![results count])
            query.requestContext.emptyNameSearch = ^(SGLyricsQuery *again, void (^answer)(SGLyricsResult *)) { searchByName(again, answer); };
        NSDictionary *best = bestOf(results, query);
        if ([results isKindOfClass:NSArray.class] && [results count] && !best) query.requestContext.definiteMiss = YES;
        return best;
    }, ^(NSDictionary *found) {
        if (!found) {
            SGLog(@"binilyrics: no recording within %lds", (long)kLengthSlack);
            done(nil);
            return;
        }
        BOOL wordTimed = [found[@"timing_type"] isEqual:@"word"];
        NSURL *fileURL = [NSURL URLWithString:found[@"lyricsUrl"]];
        if (!SGLyricsBiniFileURLAllowed(fileURL)) {
            [query.requestContext noteFailure:YES];
            done(nil);
            return;
        }
        SGLyricsGetTextTransformIn(query.requestContext, fileURL, ^id(NSString *ttml) {
            SGLyricsResult *result = SGTTMLResult(ttml, wordTimed);
            if (ttml && !result) [query.requestContext noteFailure:YES];
            return result;
        }, ^(SGLyricsResult *result) {
            if (!result) SGLog(@"binilyrics: nothing the page could show");
            else SGLog(@"binilyrics: %lu %@ lines",
                       (unsigned long)result.karaokeLines.count, result.wordTimed ? @"word timed" : @"line timed");
            done(result);
        });
    });
}

static void recordingFile(SGLyricsRequestContext *context, NSString *isrc, BOOL lrc, void (^done)(SGLyricsResult *)) {
    NSURL *url = recordingURL(isrc, lrc ? @".lrc" : @".ttml");
    SGLyricsSourceRequestIn(context, url, nil, nil, ^(NSData *data, NSInteger status) {
        if (context.cancelled) return;
        if (!lrc && status == 404 && !context.failed) {
            recordingFile(context, isrc, YES, done);
            return;
        }
        SGLyricsTransform(^id {
            if (context.cancelled) return nil;
            NSString *text = status == 200 && data.length ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
            SGLyricsResult *result = lrc ? SGLyricsStrictLRCResult(text) : SGTTMLResult(text, [text containsString:@"timing=\"Word\""]);
            if (status != 404 && !result) [context noteFailure:YES];
            return result;
        }, done);
    });
}

static BOOL syncIdentity(NSDictionary *object, NSString *track, NSString *isrc) {
    for (NSString *key in @[@"isrc", @"ISRC"]) {
        if (object[key] && ![SGHapticISRC(object[key]) isEqual:isrc]) return NO;
    }
    for (NSString *key in @[@"trackId", @"trackID", @"spotifyId", @"spotifyTrackId"]) {
        if (object[key] && ![object[key] isEqual:track]) return NO;
    }
    return YES;
}

static NSInteger syncTime(id value, BOOL milliseconds) {
    if (!milliseconds) return SGLyricsSecondsToMs(value);
    double ms;
    return SGLyricsNumber(value, &ms) && floor(ms) == ms ? (NSInteger)ms : -1;
}

typedef NS_ENUM(NSUInteger, SGBiniClockUnit) { BiniImplicit, BiniSeconds, BiniMilliseconds };

static BOOL syncInterval(NSDictionary *object, SGBiniClockUnit unit, NSInteger *start, NSInteger *end) {
    // Units come from the field names or the envelope, never from the size of a timestamp.
    BOOL found = NO;
    for (NSArray *keys in @[@[@"startMs", @"endMs"], @[@"startTimeMs", @"endTimeMs"], @[@"start_ms", @"end_ms"],
                            @[@"start", @"end"], @[@"startTime", @"endTime"], @[@"time", @"duration"]]) {
        id from = object[keys[0]], to = object[keys[1]];
        if (!from && !to) continue;
        if (found) return NO;
        found = YES;
        BOOL duration = [keys[1] isEqual:@"duration"];
        BOOL ms = unit == BiniMilliseconds || (unit == BiniImplicit && duration) ||
            [keys[0] hasSuffix:@"Ms"] || [keys[0] hasSuffix:@"_ms"];
        *start = syncTime(from, ms);
        *end = syncTime(to, ms);
        if (!from || !to) return NO;
        if (duration && *start >= 0 && *end >= 0) *end += *start;
    }
    return found || (*start >= 0 && *end >= 0);
}

static SGKaraokeLine *syncLine(NSDictionary *row, SGBiniClockUnit unit) {
    if (![row isKindOfClass:NSDictionary.class]) return nil;
    BOOL syllables = row[@"syllables"] != nil;
    if (syllables && row[@"words"] && ![row[@"words"] isKindOfClass:NSString.class]) return nil;
    if (syllables && row[@"text"] && row[@"words"] && ![row[@"words"] isEqual:row[@"text"]]) return nil;
    NSArray *pieces = syllables ? row[@"syllables"] : row[@"words"];
    if (![pieces isKindOfClass:NSArray.class] || !pieces.count || pieces.count > 1000) return nil;
    id original = row[@"text"] ?: (syllables ? row[@"words"] : nil);
    NSString *text = SGLyricsString(original, 4096);
    if (original && !text.length) return nil;
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray arrayWithCapacity:pieces.count];
    NSUInteger cursor = 0;
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    BOOL separated = NO, wordTokens = !syllables && !text;
    for (NSDictionary *piece in pieces) {
        if (![piece isKindOfClass:NSDictionary.class]) return nil;
        NSString *raw = SGLyricsString(piece[@"text"] ?: piece[syllables ? @"syllable" : @"word"], 1024);
        NSString *token = [raw stringByTrimmingCharactersInSet:space];
        NSInteger start = -1, end = -1;
        if (!token.length || !syncInterval(piece, unit, &start, &end)) return nil;
        SGKaraokeWord *word = [SGKaraokeWord new];
        word.text = token;
        word.start = start;
        word.end = end;
        if (text) {
            word.joined = words.count && cursor < text.length && [text characterAtIndex:cursor] != ' ';
            cursor += token.length + (words.count && !word.joined ? 1 : 0);
        } else {
            word.joined = words.count && !separated && ![space characterIsMember:[raw characterAtIndex:0]];
            if (raw.length != token.length) wordTokens = NO;
            separated = [space characterIsMember:[raw characterAtIndex:raw.length - 1]];
        }
        [words addObject:word];
    }
    if (wordTokens) {
        for (NSUInteger i = 1; i < words.count; i++)
            words[i].joined = !SGKaraokeNeedsSpace(words[i - 1].text, words[i].text);
    }
    NSInteger start = words.firstObject.start, end = words.lastObject.end;
    if (!syncInterval(row, unit, &start, &end)) return nil;
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = words;
    line.start = start;
    line.end = end;
    line.timing = SGKaraokeTimingWords;
    if (text && ![SGKaraokeLineText(line) isEqualToString:SGKaraokeOrdinaryKanji(text)]) return nil;
    return line;
}

static BOOL validSyncLine(SGKaraokeLine *line, NSInteger earliest, NSInteger latest) {
    if (line.timing != SGKaraokeTimingWords || !line.words.count ||
        line.start < earliest || line.end > latest || line.end <= line.start) return NO;
    NSInteger cursor = line.start;
    for (SGKaraokeWord *word in line.words) {
        if (!word.text.length || word.start < cursor || word.end <= word.start || word.end > line.end) return NO;
        cursor = word.end;
    }
    return !line.backing || validSyncLine(line.backing, line.start, line.end);
}

static SGLyricsResult *generatedLyrics(NSData *data, NSString *track, NSString *isrc) {
    id payload = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingFragmentsAllowed error:nil];
    if (!payload) payload = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    SGBiniClockUnit unit = BiniImplicit;
    while ([payload isKindOfClass:NSDictionary.class]) {
        NSDictionary *object = payload;
        if (object[@"error"] || (object[@"success"] && ![object[@"success"] isEqual:@YES]) ||
            !syncIdentity(object, track, isrc)) return nil;
        for (NSString *key in @[@"track", @"metadata"]) {
            if ([object[key] isKindOfClass:NSDictionary.class] && !syncIdentity(object[key], track, isrc)) return nil;
        }
        id status = object[@"status"];
        if (status && ![@[@"ok", @"success", @"completed", @"ready", @200] containsObject:status]) return nil;
        id declared = object[@"timeUnit"] ?: object[@"unit"];
        if (declared) {
            if ([declared isEqual:@"ms"] || [declared isEqual:@"milliseconds"]) unit = BiniMilliseconds;
            else if ([declared isEqual:@"s"] || [declared isEqual:@"seconds"]) unit = BiniSeconds;
            else return nil;
        }
        if (object[@"ttml"] && ![object[@"ttml"] isKindOfClass:NSString.class]) return nil;
        if (object[@"lines"] && ![object[@"lines"] isKindOfClass:NSArray.class]) return nil;
        payload = object[@"ttml"] ?: object[@"lyrics"] ?: object[@"lines"] ?: object[@"data"] ?: object[@"result"];
    }
    NSArray<SGKaraokeLine *> *lines;
    if ([payload isKindOfClass:NSString.class]) {
        lines = SGTTMLLines(payload);
    } else {
        if (![payload isKindOfClass:NSArray.class] || [payload count] > 2000) return nil;
        NSMutableArray *parsed = [NSMutableArray array];
        for (NSDictionary *row in payload) {
            SGKaraokeLine *line = syncLine(row, unit);
            if (!line) return nil;
            [parsed addObject:line];
        }
        lines = parsed;
    }
    if (!SGKaraokeRepairClocks(lines, SGKaraokeMaxTimeMs)) return nil;
    NSInteger previousEnd = 0;
    for (SGKaraokeLine *line in lines) {
        if (!validSyncLine(line, previousEnd, SGKaraokeMaxTimeMs)) return nil;
        previousEnd = line.end;
    }
    return SGLyricsResultWithLines(lines, nil);
}

BOOL SGBiniRequestSync(NSString *track, NSString *isrc, void (^done)(SGLyricsResult *)) {
    static NSMutableDictionary<NSString *, NSNumber *> *nextSubmission;
    isrc = SGHapticISRC(isrc);
    if (!NSThread.isMainThread || !SGLyricsIsSpotifyTrackID(track) || !isrc ||
        nextSubmission[isrc].doubleValue > NSProcessInfo.processInfo.systemUptime || SGLyricsRemotePathBlocked()) return NO;
    NSURL *url = recordingURL(isrc, @"/sync");
    if (!SGLyricsBiniFileURLAllowed(url) || SGLyricsHostCooldownActive(url.host, NO)) return NO;
    if (!nextSubmission) nextSubmission = [NSMutableDictionary dictionary];
    nextSubmission[isrc] = @(DBL_MAX);
    SGLyricsRequestContext *context = [SGLyricsRequestContext new];
    context.generatingWordSync = YES;
    SGLyricsSourceRequestIn(context, url, @{@"Accept": @"application/json"}, NSData.data, ^(NSData *data, NSInteger status) {
        [context finishRequests];
        // An accepted job needs no polling: a later normal lookup can pick up its TTML.
        SGLyricsTransform(^id {
            return status == 200 && !context.failed && data.length ? generatedLyrics(data, track, isrc) : nil;
        }, ^(SGLyricsResult *result) {
            if (context.rateLimitUntil > 0) [nextSubmission removeObjectForKey:isrc];
            else if (!status || status == 408 || status == 429 || status >= 500 || (status == 200 && context.failed))
                nextSubmission[isrc] = @(NSProcessInfo.processInfo.systemUptime + SGLyricsRetryPauseMost);
            done(result);
        });
    });
    return YES;
}

SGLyricsAsk SGBiniLyricsAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ SGBiniLyricsAsk(query, done); }); return; }
    // ISRC lookup and its search fallback must describe the same recording even if the walk learns
    // new metadata while either request is outstanding.
    SGLyricsQuery *captured = [SGLyricsQuery new];
    captured.trackID = query.trackID; captured.title = query.title; captured.artist = query.artist;
    captured.album = query.album; captured.seconds = query.seconds;
    captured.requestContext = query.requestContext;
    query = captured;
    if (SGLyricsRemotePathBlocked()) {
        [query.requestContext noteFailure:YES];
        done(nil);
        return;
    }
    // The playback ISRC service logs the URI on failure. Bulk already has validated names.
    if (query.trackID.length != 22 || query.requestContext.batch != SGLyricsBatchNone) {
        searchByName(query, done);
        return;
    }
    if (SGLyricsHostCooldownActive(@"spclient.wg.spotify.com", query.requestContext.userInitiated)) {
        NSTimeInterval until = SGLyricsHostRateLimitUntil(@"spclient.wg.spotify.com");
        searchByName(query, ^(SGLyricsResult *result) {
            if (!result) {
                [query.requestContext noteFailure:YES];
                query.requestContext.rateLimitUntil = MAX(query.requestContext.rateLimitUntil, until);
            }
            done(result);
        });
        return;
    }
    // Asked once: the lyrics wait on it, and the search is there when Spotify does not answer.
    dispatch_block_t cancelMetadata = SGSpotifyISRCWithOutcome([@"spotify:track:" stringByAppendingString:query.trackID], 1, ^(NSString *isrc, BOOL failed) {
        if (query.requestContext.cancelled) return;
        [query.requestContext noteFailure:failed];
        if (!isrc) {
            searchByName(query, done);
            return;
        }
        query.requestContext.recordingISRC = isrc;
        SGLyricsRequestContext *fileContext = [SGLyricsRequestContext childOf:query.requestContext];
        [query.requestContext onCancel:^{ [fileContext cancelRequests]; }];
        recordingFile(fileContext, isrc, NO, ^(SGLyricsResult *result) {
            [fileContext finishRequests];
            if (query.requestContext.cancelled) return;
            if (result) { done(result); return; }
            searchByName(query, ^(SGLyricsResult *found) {
                if (!found) {
                    [query.requestContext noteFailure:fileContext.failed];
                    query.requestContext.rateLimitUntil = MAX(query.requestContext.rateLimitUntil, fileContext.rateLimitUntil);
                }
                done(found);
            });
        });
    });
    [query.requestContext onCancel:cancelMetadata];
};
