// AMLL TTML DB (amll-dev/amll-ttml-db, CC0) takes only the Spotify id.
#import "LyricsSources.h"

static const NSInteger kLengthSlackSeconds = 4;
static const NSTimeInterval kMissSeconds = 3600;

static NSCache<NSString *, NSDate *> *misses(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = NSCache.new;
        cache.countLimit = 200;
    });
    return cache;
}

void SGAMLLForget(NSString *trackID) {
    [misses() removeObjectForKey:trackID];
}

static SGLyricsResult *sheet(id root, NSInteger seconds) {
    id data = [root isKindOfClass:NSDictionary.class] ? root[@"data"] : nil;
    if (![data isKindOfClass:NSDictionary.class]) return nil;
    SGLyricsResult *result = SGTTMLResult(data[@"lyrics"], NO);
    if (!result) return nil;
    NSInteger end = [[result.karaokeLines valueForKeyPath:@"@max.end"] integerValue];
    if (seconds > 0 && seconds < SGKaraokeMaxTimeMs / 1000 && end > (seconds + kLengthSlackSeconds) * 1000) return nil;
    result.wordTimed = SGKaraokeLinesTiming(result.karaokeLines) == SGKaraokeTimingWords;
    return result;
}

SGLyricsAsk SGAMLLAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
    NSString *track = query.trackID;
    SGLyricsRequestContext *context = query.requestContext;
    if (!SGLyricsIsSpotifyTrackID(track) || (!context.userInitiated && [misses() objectForKey:track].timeIntervalSinceNow > 0)) {
        context.definiteMiss = YES;
        done(nil);
        return;
    }
    NSInteger seconds = query.seconds;
    NSURL *url = SGLyricsURL(@"https://api.amll.dev/v1/lyrics/get", @{@"spotifyId":track});
    SGLyricsGetJSONReplyIn(context, url, nil, ^(id root, NSHTTPURLResponse *reply) {
        SGLyricsTransform(^id {
            return reply.statusCode == 200 ? sheet(root, seconds) : nil;
        }, ^(SGLyricsResult *result) {
            if (context.cancelled) return;
            if (result) SGAMLLForget(track);
            else if (!context.failed && (reply.statusCode == 404 || (reply.statusCode == 200 && root))) {
                [misses() setObject:[NSDate dateWithTimeIntervalSinceNow:kMissSeconds] forKey:track];
                context.definiteMiss = YES;
            }
            done(result);
        });
    });
};
