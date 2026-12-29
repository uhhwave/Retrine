#import "SGTimes.h"

@implementation SGTimes
@end
@implementation SGOneStats
@end

static NSDate *dateOf(int64_t at) { return [NSDate dateWithTimeIntervalSince1970:at]; }
static int64_t secondsOf(NSDate *date) { return (int64_t)floor(date.timeIntervalSince1970); }

static int64_t midnight(int64_t at, NSInteger shift, NSCalendar *calendar) {
    NSDate *date = [calendar dateByAddingUnit:NSCalendarUnitDay value:shift toDate:dateOf(at) options:0];
    return secondsOf([calendar startOfDayForDate:date]);
}

SGSpan SGSpanOfPastDays(NSInteger days, int64_t now, NSCalendar *calendar) {
    return (SGSpan){days ? midnight(now, 1 - days, calendar) : INT64_MIN, INT64_MAX};
}

SGSpan SGSpanOfDays(int64_t first, int64_t last, NSCalendar *calendar) {
    return (SGSpan){midnight(first, 0, calendar), midnight(last, 1, calendar)};
}

static NSInteger dayCount(int64_t from, int64_t through, NSCalendar *calendar) {
    NSDate *first = [calendar startOfDayForDate:dateOf(from)];
    NSDate *last = [calendar startOfDayForDate:dateOf(through)];
    return [calendar components:NSCalendarUnitDay fromDate:first toDate:last options:0].day + 1;
}

SGSpan SGSpanBefore(SGSpan span, int64_t now, NSCalendar *calendar) {
    NSInteger days = dayCount(span.from, MAX(span.from, MIN(span.to - 1, now)), calendar);
    int64_t end = span.to <= now ? span.from :
        secondsOf([calendar dateByAddingUnit:NSCalendarUnitDay value:-days toDate:dateOf(now) options:0]);
    return (SGSpan){midnight(span.from, -days, calendar), end};
}

static NSArray<SGStatBucket *> *buckets(int64_t first, int64_t end, NSCalendar *calendar, NSCalendarUnit *unit) {
    enum { maxDays = 45, maxMonths = 24 };
    while (YES) {
        NSMutableArray *parts = [NSMutableArray array];
        NSUInteger max = *unit == NSCalendarUnitDay ? maxDays : *unit == NSCalendarUnitMonth ? maxMonths : NSUIntegerMax;
        for (int64_t at = first; at <= end && parts.count <= max;) {
            NSDate *start;
            NSTimeInterval duration;
            if (![calendar rangeOfUnit:*unit startDate:&start interval:&duration forDate:dateOf(at)]) break;
            SGStatBucket *part = [SGStatBucket new];
            part.start = at;
            part.end = secondsOf([start dateByAddingTimeInterval:duration]);
            if (part.end <= at) break;
            [parts addObject:part];
            at = part.end;
        }
        if (parts.count <= max) return parts;
        *unit = *unit == NSCalendarUnitDay ? NSCalendarUnitMonth : NSCalendarUnitYear;
    }
}

static void add(NSArray<SGStatBucket *> *parts, SGPlay *play) {
    NSUInteger low = 0, high = parts.count;
    if (!high) return;
    while (high - low > 1) {
        NSUInteger mid = (low + high) / 2;
        if (parts[mid].start <= play.end) low = mid; else high = mid;
    }
    parts[low].plays++;
    parts[low].ms += play.ms;
}

SGTimes *SGTimesOver(NSArray<SGPlay *> *plays, SGSpan span, int64_t now, NSCalendar *calendar) {
    SGTimes *times = [SGTimes new];
    int64_t oldest = INT64_MAX;
    for (SGPlay *play in plays) oldest = MIN(oldest, play.end);
    BOOL all = span.from == INT64_MIN;
    if (all && !plays.count) return times;
    SGSpan before = all ? (SGSpan){0,0} : SGSpanBefore(span, now, calendar);
    times.compared = !all && oldest <= before.from;
    int64_t first = all ? oldest : span.from;
    int64_t end = MAX(first, MIN(now, span.to - 1));
    NSCalendarUnit unit = NSCalendarUnitDay;
    times.parts = buckets(first, end, calendar, &unit);
    times.unit = unit;
    int64_t hours[24] = {0}, weekdays[7] = {0};
    for (SGPlay *play in plays) @autoreleasepool {
        if (play.end >= before.from && play.end < before.to) {
            times.playsBefore++;
            times.msBefore += play.ms;
        }
        if (play.end < span.from || play.end >= span.to) continue;
        NSDateComponents *local = [calendar components:NSCalendarUnitHour | NSCalendarUnitWeekday fromDate:dateOf(play.end)];
        if (local.hour >= 0 && local.hour < 24) hours[local.hour] += play.ms;
        if (local.weekday >= 1 && local.weekday <= 7) weekdays[local.weekday - 1] += play.ms;
        add(times.parts, play);
    }
    NSMutableArray *hourly = [NSMutableArray array], *daily = [NSMutableArray array];
    for (int i = 0; i < 24; i++) [hourly addObject:@(hours[i])];
    int64_t begin = MIN(end, MAX(first, oldest));
    NSInteger weekday = [calendar component:NSCalendarUnitWeekday fromDate:dateOf(begin)] - 1;
    NSInteger days = dayCount(begin, end, calendar);
    for (NSInteger i = 0; i < 7; i++) {
        NSInteger count = days / 7 + ((i + 7 - weekday) % 7 < days % 7);
        [daily addObject:@(count ? weekdays[i] / count : 0)];
    }
    times.hours = hourly;
    times.weekdays = daily;
    return times;
}

SGOneStats *SGStatsOfOne(NSArray<SGPlay *> *plays, SGChartKind kind, NSString *uri, NSString *name,
                         NSString *artist, int64_t now, NSCalendar *calendar) {
    SGPlay *known = nil;
    if (uri.length && kind == SGChartKindSongs) {
        for (SGPlay *play in plays) if ((!known || play.end > known.end) && [uri isEqual:play.uri]) known = play;
    }
    if (kind == SGChartKindArtists) artist = name;
    else if (known) { name = known.title; artist = known.artist; }
    else if (uri.length) {
        artist = [artist componentsSeparatedByString:@" • "].lastObject;
        if ([artist containsString:@", "]) {
            NSString *credit = [artist.lowercaseString stringByAppendingString:@", "], *found = nil;
            for (SGPlay *play in plays) @autoreleasepool {
                if (play.artist.length > found.length && [credit hasPrefix:[play.artist.lowercaseString stringByAppendingString:@", "]])
                    found = play.artist;
            }
            artist = found ?: artist;
        }
    }
    SGOneStats *one = [SGOneStats new];
    one.name = name;
    one.detail = kind == SGChartKindArtists ? nil : artist;
    NSString *by = artist.lowercaseString, *title = name.lowercaseString;
    NSMutableArray *matches = [NSMutableArray array];
    int64_t first = INT64_MAX, last = INT64_MIN, since = INT64_MAX;
    for (SGPlay *play in plays) @autoreleasepool {
        since = MIN(since, play.end);
        if (![play.artist.lowercaseString isEqual:by]) continue;
        if (kind == SGChartKindSongs && ![play.title.lowercaseString isEqual:title]) continue;
        if (kind == SGChartKindAlbums && ![play.album.lowercaseString isEqual:title]) continue;
        [matches addObject:play];
        one.ms += play.ms;
        first = MIN(first, play.end);
        last = MAX(last, play.end);
    }
    one.since = plays.count ? since : 0;
    one.plays = matches.count;
    if (!one.plays) return one;
    one.first = first;
    one.last = last;
    NSCalendarUnit unit = NSCalendarUnitMonth;
    one.parts = buckets(first, MAX(last, now), calendar, &unit);
    one.unit = unit;
    for (SGPlay *play in matches) add(one.parts, play);
    if (kind != SGChartKindSongs) one.tracks = SGStatsSince(matches, INT64_MIN, kind == SGChartKindArtists ? 10 : NSUIntegerMax).tracks;
    return one;
}

#pragma mark - the plays day by day

@implementation SGPlayDay
@end

NSArray<SGPlayDay *> *SGPlaysByDay(NSArray<SGPlay *> *plays, NSCalendar *calendar) {
    NSCalendar *cal = [calendar copy];
    // Turned around first, so that of two plays of one second, or of one minute of the basic export, the later in the log leads.
    NSArray<SGPlay *> *newest = [plays.reverseObjectEnumerator.allObjects sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(SGPlay *a, SGPlay *b) {
        return a.end > b.end ? NSOrderedAscending : a.end < b.end ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableArray<SGPlayDay *> *days = [NSMutableArray array];
    for (NSUInteger from = 0; from < newest.count;) {
        SGPlayDay *day = [SGPlayDay new];
        day.start = midnight(newest[from].end, 0, cal);
        NSUInteger to = from + 1;
        while (to < newest.count && newest[to].end >= day.start) to++;
        day.plays = [newest subarrayWithRange:NSMakeRange(from, to - from)];
        [days addObject:day];
        from = to;
    }
    return days;
}

NSString *SGSongKey(SGPlay *play) {
    return [NSString stringWithFormat:@"%@\t%@", play.title ?: @"", play.artist ?: @""].lowercaseString;
}

NSDictionary<NSString *, NSString *> *SGSongAddresses(NSArray<SGPlay *> *plays) {
    NSMutableDictionary<NSString *, NSString *> *addresses = [NSMutableDictionary dictionary];
    for (SGPlay *play in plays) if (play.uri.length) addresses[SGSongKey(play)] = play.uri;
    return addresses;
}
