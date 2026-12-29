#import "Core/SGCore.h"
#import "LyricsInvocation.h"
#import "LyricsHosts.h"
#import "Shared/LocalFiles/LocalLyrics.h"
#import <stdatomic.h>

static const NSTimeInterval kTimeout = SGLyricsRequestTimeoutSeconds;

static NSArray<SGLyricsQuery *> *nameRetries(NSString *key, SGLyricsQuery *strict) {
    static const NSUInteger maxFallbacks = 4;
    BOOL fullArtist = [@[@"lrclib", @"binilyrics", @"unison", @"musixmatch", @"genius", @"alsong"] containsObject:key ?: @""];
    BOOL albumFilter = [@[@"lrclib", @"binilyrics", @"unison", @"musixmatch", @"lyricsplus"] containsObject:key ?: @""];
    BOOL titleOnly = [key isEqual:@"qqmusic"] || [key isEqual:@"petitlyrics"];
    NSMutableArray *queries = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    void (^add)(NSString *, NSString *, NSString *, BOOL) = ^(NSString *title, NSString *artist, NSString *album, BOOL omitDuration) {
        if (!title.length || !artist.length || queries.count >= maxFallbacks) return;
        NSString *term = [key isEqual:@"genius"] ? SGLyricsBareTitle(title) :
            [key isEqual:@"kugou"] ? SGLyricsHansTitle(title) : title;
        NSString *credit = titleOnly ? @"" : fullArtist ? artist : SGLyricsLeadArtist(artist);
        NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
        NSArray *fields = @[[term.lowercaseString stringByTrimmingCharactersInSet:space],
                            [credit.lowercaseString stringByTrimmingCharactersInSet:space], album.lowercaseString ?: @"", @(omitDuration)];
        if ([seen containsObject:fields]) return;
        [seen addObject:fields];
        if (seen.count == 1) return;
        SGLyricsQuery *next = SGLyricsQuery.new;
        next.trackID = strict.trackID;
        next.title = title;
        next.artist = artist;
        next.album = album;
        next.seconds = strict.seconds;
        next.video = strict.video;
        next.clean = strict.clean;
        next.mark = strict.mark;
        next.omitDuration = omitDuration;
        next.requestContext = strict.requestContext;
        [queries addObject:next];
    };
    add(strict.title, strict.artist, strict.album, NO);
    NSString *title = SGLyricsBareTitleWithOptions(strict.title, YES);
    NSString *lead = SGLyricsLeadArtist(strict.artist);
    NSString *clean = SGLyricsWithoutGuests(title);
    NSString *bare = SGLyricsBareTitle(clean);
    if (SGLyricsSameTitle(clean, bare)) clean = bare;
    if (SGLyricsSameTitle(title, clean)) title = clean;
    add(title, lead, strict.album, NO);
    NSString *album = albumFilter ? nil : strict.album;
    add(title, lead, album, NO);
    // Catalog aliases must already be credited, not guessed from a phonetic approximation.
    NSString *(^alias)(NSString *) = ^NSString *(NSString *name) {
        NSRange range = [name rangeOfString:@"(?<=[(（\\[【])[^()（）\\[\\]【】]+(?=[)）\\]】])" options:NSRegularExpressionSearch];
        return range.location == NSNotFound ? nil : [name substringWithRange:range];
    };
    NSString *other = alias(strict.title), *credit = alias(lead);
    if (!SGLyricsSameTitle(strict.title, other)) other = title;
    if (!credit.length || !SGLyricsSameArtist(credit, lead)) credit = lead;
    add(other, credit, album, NO);
    add(SGLyricsHansTitle(title), SGLyricsHansTitle(lead), album, NO);
    if ([key isEqual:@"binilyrics"] && strict.seconds > 0) add(title, lead, album, YES);
    return queries;
}

SGLyricsResult *SGLyricsWithinRecording(SGLyricsResult *result, NSInteger seconds) {
    if (seconds <= 0 || seconds >= SGKaraokeMaxTimeMs / 1000) return result;
    // The longest accepted catalog delta plus the fraction lost to integer seconds.
    static const NSInteger catalogSlackSeconds = 8;
    NSInteger duration = seconds * 1000;
    NSInteger limit = MIN(SGKaraokeMaxTimeMs, duration + catalogSlackSeconds * 1000 + 999);
    NSMutableArray *detached = nil;
    for (SGKaraokeLine *line in result.karaokeLines) {
        if (line.fileOwned) return result;
        if (line.start < 0 || line.start >= limit || line.end > limit || line.words.lastObject.end > limit) {
            detached = [NSMutableArray arrayWithCapacity:result.karaokeLines.count];
            break;
        }
    }
    if (!detached) return result;
    for (SGKaraokeLine *line in result.karaokeLines) {
        SGKaraokeLine *copy = [line copy];
        NSMutableArray *words = [NSMutableArray arrayWithCapacity:line.words.count];
        for (SGKaraokeWord *word in line.words) {
            SGKaraokeWord *beat = SGKaraokeWord.new;
            beat.text = word.text; beat.joined = word.joined;
            beat.start = word.start; beat.end = word.end;
            beat.pieces = word.pieces;
            [words addObject:beat];
        }
        copy.words = words;
        [detached addObject:copy];
    }
    SGKaraokeLine *last = detached.lastObject;
    SGKaraokeWord *tail = last.words.lastObject;
    if (last.start < duration && tail.start < duration) {
        if (last.end > limit) last.end = duration;
        if (tail.end > limit) tail.end = MIN(duration, last.end);
    }
    if (!SGKaraokeRepairClocks(detached, limit)) return nil;
    SGLyricsResult *answer = SGLyricsSnapshot(result);
    answer.karaokeLines = detached;
    if (answer.texts.count) {
        NSArray *starts, *texts;
        SGLyricsPageLines(detached, &starts, &texts);
        answer.starts = starts;
        answer.texts = texts;
    }
    return answer;
}

static void askNames(SGLyricsAsk ask, NSString *key, SGLyricsQuery *query, NSArray<SGLyricsQuery *> *retries,
                     NSUInteger index, BOOL (^current)(void), void (^complete)(SGLyricsResult *, BOOL)) {
    SGLyricsRequestContext *context = query.requestContext;
    __block BOOL returned = NO;
    ask(query, ^(SGLyricsResult *result) {
        dispatch_block_t deliver = ^{
            if (returned || context.cancelled) return;
            returned = YES;
            SGLyricsAsk search = context.emptyNameSearch;
            if (!result && search && !context.failed && !context.credentialRejected && !context.originUnavailable &&
                !context.recoveryUnavailable && !context.rateLimitUntil && (!current || current()) && !SGLyricsRemotePathBlocked()) {
                NSArray *next = retries ?: nameRetries(key, query);
                if (index < next.count) {
                    context.emptyNameSearch = nil;
                    askNames(search, key, next[index], next, index + 1, current, complete);
                    return;
                }
            }
            if (query.video && [key isEqual:@"musixmatch"] && result.synced &&
                !SGKaraokeVideoKeepsTimes(query.seconds * 1000, result.seconds * 1000)) {
                SGLyricsResult *plain = SGLyricsSnapshot(result);
                plain.karaokeLines = SGKaraokeLinesUntimed(result.karaokeLines);
                NSMutableArray *starts = [NSMutableArray arrayWithCapacity:result.texts.count];
                for (NSUInteger i = 0; i < result.texts.count; i++) [starts addObject:@0];
                plain.starts = starts;
                plain.synced = plain.wordTimed = NO;
                complete(plain, context.failed);
                return;
            }
            SGLyricsResult *bounded = SGLyricsWithinRecording(result, query.seconds);
            if (result && !bounded) context.definiteMiss = YES;
            complete(bounded, context.failed);
        };
        if (NSThread.isMainThread) deliver();
        else dispatch_async(dispatch_get_main_queue(), deliver);
    });
}

static SGLyricsRequestContext *invoke(SGLyricsRequestContext *context, SGLyricsProvider *provider, SGLyricsQuery *query, BOOL (^current)(void), void (^done)(SGLyricsResult *, BOOL)) {
    SGLyricsQuery *invocation = [SGLyricsQuery new];
    invocation.trackID = query.trackID;
    invocation.title = query.title; invocation.artist = query.artist; invocation.album = query.album;
    invocation.seconds = query.seconds;
    invocation.video = query.video;
    invocation.clean = query.clean;
    invocation.mark = query.mark;
    invocation.preferWords = query.preferWords;
    invocation.soFar = query.soFar;
    invocation.requestContext = context;
    // One deadline covers the entire adapter, including token/ISRC/search/lyrics subrequests.
    // A late provider callback cannot re-enter the walk after it has fallen through.
    __block BOOL completed = NO;
    dispatch_source_t deadline = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    void (^complete)(SGLyricsResult *, BOOL) = ^(SGLyricsResult *result, BOOL failed) {
        if (completed) return;
        completed = YES;
        dispatch_source_cancel(deadline);
        dispatch_source_set_event_handler(deadline, nil);
        [context finishRequests];
        done(result, failed);
    };
    dispatch_source_set_timer(deadline, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kTimeout * NSEC_PER_SEC)),
                              DISPATCH_TIME_FOREVER, 0);
    dispatch_source_set_event_handler(deadline, ^{
        [context cancelRequests];
    });
    [context onCancel:^{
        if (NSThread.isMainThread) complete(nil, YES);
        else dispatch_async(dispatch_get_main_queue(), ^{ complete(nil, YES); });
    }];
    dispatch_resume(deadline);
    askNames(provider.ask, provider.key, invocation, nil, 0, current, complete);
    return context;
}

static BOOL providerConfirmedReply(SGLyricsProvider *provider, SGLyricsRequestContext *context, SGLyricsResult *result, BOOL failed) {
    if (failed || context.cancelled) return NO;
    if (result.karaokeLines.count || result.texts.count || result.instrumental) return YES;
    if ([provider.key isEqualToString:SGImportedLRCKey]) return YES;
    if (([provider.key isEqualToString:SGSpicyLyricsKey] && !SGSpicyLyricsKeySet()) ||
        ([provider.key isEqualToString:@"deezer"] && !SGDeezerARLSet())) return YES;
    return context.definiteMiss || context.emptyNameSearch != nil;
}

SGLyricsRequestContext *SGLyricsInvokeWalk(SGLyricsProvider *provider, SGLyricsQuery *query,
                                          BOOL (^current)(void), SGLyricsProviderReply done) {
    id cached = provider.key ? query.prefetchReplies[provider.key] : nil;
    if (cached) {
        done(cached == NSNull.null ? nil : cached, NO, YES);
        return SGLyricsRequestContext.new;
    }
    if (SGLyricsRemotePathBlocked() && ![provider.key isEqualToString:SGImportedLRCKey]) {
        SGLyricsRequestContext *context = SGLyricsRequestContext.new;
        [context noteFailure:YES];
        done(nil, YES, NO);
        return context;
    }
    SGLyricsRequestContext *context = SGLyricsRequestContext.new;
    context.userInitiated = query.userInitiated;
    return invoke(context, provider, query, current, ^(SGLyricsResult *result, BOOL failed) {
        if (failed && (context.cancelled || context.timedOut)) query.unanswered = YES;
        if (provider.key && context.recoveryUnavailable) [query.unavailable addObject:provider.key];
        if (context.recordingISRC && !context.cancelled) query.recordingISRC = context.recordingISRC;
        done(result, failed, providerConfirmedReply(provider, context, result, failed));
    });
}

SGLyricsRequestContext *SGLyricsInvoke(SGLyricsProvider *provider, SGLyricsQuery *query, BOOL (^current)(void), void (^done)(SGLyricsResult *, BOOL)) {
    return SGLyricsInvokeWalk(provider, query, current, ^(SGLyricsResult *result, BOOL failed, BOOL confirmedMiss) {
        done(result, failed);
    });
}

SGLyricsRequestContext *SGLyricsAskBatch(SGLyricsBatch batch, NSString *key, SGLyricsQuery *query,
    void (^done)(SGBulkReply, SGLyricsResult *, NSTimeInterval)) {
    SGLyricsProvider *provider = SGLyricsProviderFor(key);
    SGLyricsRequestContext *context = SGLyricsRequestContext.new;
    context.batch = batch;
    return invoke(context, provider, query, nil, ^(SGLyricsResult *result, BOOL failed) {
        SGBulkReply reply = SGBulkTemporary;
        if (result.doubtful) reply = SGBulkMiss;
        else if (result.karaokeLines.count) {
            SGLyricsTypes filter = SGLyricsSourceTypes(key);
            SGKaraokeTiming timing = SGKaraokeLinesTiming(result.karaokeLines);
            reply = ((filter == SGLyricsTypesWords && timing != SGKaraokeTimingWords) ||
                (filter == SGLyricsTypesSynced && timing == SGKaraokeTimingNone)) ? SGBulkFiltered : SGBulkFound;
            result = SGLyricsSnapshot(result);
            result.lineSource = key;
            if (!result.provider) result.provider = provider.name;
        } else if (context.credentialRejected) reply = SGBulkCredentialRejected;
        else if (context.rateLimitUntil > 0) reply = SGBulkRateLimited;
        else if (!failed && (context.definiteMiss || context.emptyNameSearch || result.instrumental)) reply = SGBulkMiss;
        done(reply, result, context.rateLimitUntil);
    });
}

SGLyricsRequestContext *SGLyricsInvokePin(NSNumber *pin, BOOL alsong, SGLyricsQuery *query,
                                         BOOL (^current)(void), SGLyricsProviderReply done) {
    SGLyricsProvider *provider = [SGLyricsProvider new];
    provider.ask = ^(SGLyricsQuery *invocation, void (^answer)(SGLyricsResult *)) {
        if (alsong) SGAlsongSheetIn(invocation.requestContext, pin.stringValue, answer);
        else SGLrcLibGetIDIn(invocation.requestContext, pin, answer);
    };
    return SGLyricsInvokeWalk(provider, query, current, done);
}

#import "Shared/LyricsSources/LyricsTransport.inc"
