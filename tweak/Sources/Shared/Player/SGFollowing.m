#import "SGFollowing.h"

static const double kSongEndSeconds = 15, kSettledSeconds = 30;
static const NSUInteger kPlacesKept = 100;
static const double kPlaceLifetime = 42 * 86400;

@implementation SGMoment
@end

@implementation SGFollowing {
    double _heard, _since;
    BOOL _playing;
}

- (double)settledAt:(double)now {
    return _heard + (_playing ? now - _since : 0);
}

- (void)went:(SGMoment *)before to:(SGMoment *)after at:(double)now {
    _heard = [self settledAt:now];
    _since = now;
    _playing = after.playing;
    if (![before.context isEqual:after.context]) {
        _heard = 0;
        _inOrder = NO;
    } else if (![before.track isEqual:after.track]) {
        if (before.duration > 0 && before.duration - before.position <= kSongEndSeconds)
            _inOrder |= before.fromContext && after.fromContext;
        else _heard = 0;
    }
}
@end

BOOL SGWasSettled(SGMoment *moment, double settled) {
    return moment.playing && settled >= kSettledSeconds && moment.duration - moment.position > kSongEndSeconds;
}

BOOL SGIsStrayTap(SGMoment *after, BOOL oneSong, NSString *feature) {
    return oneSong && after.context.length && ![after.track hasPrefix:@"spotify:episode:"] &&
        ![after.track hasPrefix:@"spotify:ad:"] && ![after.context hasPrefix:@"spotify:track:"] &&
        ![feature hasPrefix:@"search"] && ![after.context hasPrefix:@"spotify:search"] &&
        ![after.context hasPrefix:@"spotify:internal:"];
}

static NSString *placeKey(NSString *account, NSString *album) {
    return [NSString stringWithFormat:@"%@ %@", account, album];
}

NSDictionary *SGAlbumPlacesLeft(NSDictionary *places, NSString *account, SGMoment *at, double unixNow) {
    if (!account || ![at.context hasPrefix:@"spotify:album:"] || at.shuffled || !at.track) return places;
    NSMutableDictionary *kept = [places ?: @{} mutableCopy];
    NSString *key = placeKey(account, at.context);
    if (!at.nextTrack) {
        [kept removeObjectForKey:key];
        return kept;
    }
    BOOL over = !at.fromContext || (at.duration > 0 && at.duration - at.position <= kSongEndSeconds);
    NSMutableDictionary *place = [NSMutableDictionary dictionary];
    place[@"track"] = over ? at.nextTrack : at.track;
    place[@"title"] = over ? at.nextTitle : at.title;
    place[@"seconds"] = @(over ? 0 : floor(MAX(0, at.position)));
    place[@"when"] = @(floor(unixNow));
    kept[key] = place;
    if (kept.count > kPlacesKept) {
        NSArray *oldest = [kept keysSortedByValueUsingComparator:^NSComparisonResult(id a, id b) { return [a[@"when"] compare:b[@"when"]]; }];
        [kept removeObjectsForKeys:[oldest subarrayWithRange:NSMakeRange(0, kept.count - kPlacesKept)]];
    }
    return kept;
}

NSDictionary *SGAlbumPlaceIn(NSDictionary *places, NSString *account, NSString *album, double unixNow) {
    if (!account || !album) return nil;
    NSDictionary *place = places[placeKey(account, album)];
    return place[@"title"] && unixNow - [place[@"when"] doubleValue] <= kPlaceLifetime ? place : nil;
}

NSString *SGPlaceTime(double seconds) {
    long all = (long)seconds;
    return all >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", all / 3600, all / 60 % 60, all % 60]
                       : [NSString stringWithFormat:@"%ld:%02ld", all / 60, all % 60];
}
