#import "BulkSession.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/LyricsSources/LyricsWordMatch.h"
#import "Core/SGPrefs.h"
#import "Shared/Lyrics/LyricsStore.h"

NSURLRequest *SGRBulkSpotifyRequest(NSURL *url) {
    NSDictionary *headers = SGSpclientCurrentHeaders();
    if (!url || !headers.count) return nil;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.timeoutInterval = 15;
    request.allHTTPHeaderFields = headers;
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [NSURLProtocol setProperty:@YES forKey:SGLyricsOwnRequestKey inRequest:request];
    return request;
}

typedef void (^SGRBulkLines)(NSArray<SGKaraokeLine *> *, BOOL);

static void spotifyLyrics(SGRBulkSession *session, SGRBulkLines done) {
    if (SGLyricsStandAsideForEevee()) { done(nil, NO); return; }
    NSString *path = [NSString stringWithFormat:SGLyricsColorLyricsPath @"%@?format=json&vocalRemoval=false&market=from_token", session.track.trackID];
    [session send:SGRBulkSpotifyRequest(SGRBulkSpotifyURL(path)) translating:NO done:^(NSData *data, NSInteger status, NSError *error) {
        if (error || status != 200) { done(nil, error || (status != 404 && status != 204)); return; }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSArray *lines = SGKaraokeLinesFromBody(data);
            dispatch_async(dispatch_get_main_queue(), ^{ if (session.active) done(lines, NO); });
        });
    }];
}

static void ask(SGRBulkSession *session, SGLyricsQuery *query, NSArray<NSString *> *order, NSUInteger index, NSArray *winner, SGRBulkLines done) {
    if (winner && (!SGEnabled(SGKeyLyricsFillWords) || !SGLyricsStarred(winner, nil) || SGLyricsStandAsideForEevee())) {
        done(winner, NO);
        return;
    }
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    while (index < order.count) {
        NSString *source = order[index];
        if (session.sourceRetryAt[source].doubleValue <= now &&
            (!SGLyricsProviderFor(source).needsName || (query.title.length && query.artist.length))) break;
        index++;
    }
    if (index == order.count) {
        if (winner) done(winner, NO);
        else spotifyLyrics(session, done);
        return;
    }
    NSUInteger position = index;
    NSString *key = order[position];
    [session wait:0.25 then:^{
        if (winner && (!SGEnabled(SGKeyLyricsFillWords) || ![SGLyricsOrder() containsObject:key])) {
            done(winner, NO);
            return;
        }
        SGLyricsRequestContext *request = SGLyricsAskBatch(SGLyricsBatchTranslation, key, query, ^(SGBulkReply reply, SGLyricsResult *result, NSTimeInterval retryAt) {
            // A source can answer synchronously before its cancellation handle is installed.
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!session.active) return;
                session.cancelWork = nil;
                if (retryAt > 0) session.sourceRetryAt[key] = @(retryAt);
                if (!winner && result.instrumental && !result.doubtful) { done(nil, NO); return; }
                if (reply == SGBulkFound && winner) {
                    SGLyricsMatchWords(winner, result.karaokeLines, nil, nil, ^(NSArray *filled, NSArray *page) {
                        if (session.active) ask(session, query, order, position + 1, filled, done);
                    });
                    return;
                }
                if (!query.title.length) query.title = result.title;
                if (!query.artist.length) query.artist = result.artist;
                if (!query.album.length) query.album = result.album;
                if (!query.seconds) query.seconds = result.seconds;
                ask(session, query, order, position + 1, reply == SGBulkFound ? result.karaokeLines : winner, done);
            });
        });
        session.cancelWork = ^{ [request cancelRequests]; };
    }];
}

static void sources(SGRBulkSession *session, SGRBulkLines done) {
    SGRBulkTrack *track = session.track;
    SGLyricsQuery *query = SGLyricsQueryFor(track.trackID);
    if (!query.title.length) query.title = track.title;
    if (!query.artist.length) query.artist = track.artist;
    if (!query.album.length) query.album = track.album;
    if (!query.seconds) query.seconds = track.seconds;
    NSMutableArray *order = [SGLyricsOrder() mutableCopy];
    NSString *chosen = SGLyricsChosenSource(track.trackID);
    if (chosen && [order containsObject:chosen]) {
        [order removeObject:chosen];
        [order insertObject:chosen atIndex:0];
    }
    ask(session, query, order, 0, nil, done);
}

void SGRBulkLyrics(SGRBulkSession *session, SGRBulkLines receive) {
    SGRBulkLines done = ^(NSArray *lines, BOOL failed) {
        NSMutableArray *missing = [NSMutableArray array];
        NSArray *shown = SGLyricsSelectWords(lines, SGEnabled(SGKeyLyricsFillWords));
        for (SGKaraokeLine *line in SGLyricsProviderTranslationsForLanguage(shown, session.language)) {
            if (line.translation.length && !line.translationMade) continue;
            SGKaraokeLine *copy = [line copy];
            copy.translation = nil;
            copy.translationMade = NO;
            [missing addObject:copy];
        }
        receive(missing, failed);
    };
    SGRBulkTrack *track = session.track;
    NSString *key = track.trackID;
    id cached = SGLyricsKeptAnswer(key);
    BOOL provisional = [cached isKindOfClass:SGLyricsResult.class] && ((SGLyricsResult *)cached).provisional;
    BOOL fetching = SGLyricsFetching(key);
    // While the sources are asked, the kept lines can be provisional and better ones take their place.
    NSArray *live = SGKaraokeLinesForTrack(key);
    if (live.count && !fetching && !provisional) { done(live, NO); return; }
    if ([cached isKindOfClass:SGLyricsResult.class]) {
        SGLyricsResult *result = cached;
        if (result.instrumental) { done(nil, NO); return; }
        if (result.karaokeLines.count && !result.doubtful && !provisional && !fetching) { done(result.karaokeLines, NO); return; }
    }
    SGLyricsStoreLoad(key, ^(NSArray *lines, NSString *credit, SGLyricsResult *metadata) {
        if (!session.active) return;
        if (lines.count) { done(lines, NO); return; }
        NSString *uri = [@"spotify:track:" stringByAppendingString:key];
        NSString *path = SGSpotifyMetadataPath(uri, @"track");
        if (!path || !SGLyricsOrder().count || (track.title && track.artist && track.album && track.seconds)) {
            sources(session, done);
            return;
        }
        [session send:SGRBulkSpotifyRequest(SGRBulkSpotifyURL(path)) translating:NO done:^(NSData *data, NSInteger status, NSError *error) {
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                NSDictionary *row = !error && status == 200 && data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
                BOOL valid = [row isKindOfClass:NSDictionary.class] && (!row[@"gid"] || [SGSpotifyTrackURIFromGID(row[@"gid"]) isEqual:uri]);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!session.active) return;
                    if (valid) { [track addMetadata:row]; session.changed(); }
                    sources(session, done);
                });
            });
        }];
    });
}
