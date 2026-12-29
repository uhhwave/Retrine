#import "SGOtherPlays.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

static const int64_t kClockSkewSeconds = 3, kMatchSeconds = 90, kWholeSlackMs = 5000;
static const int64_t kSpotifyEpoch = 1199145600, kClockAheadSeconds = 86400;

SGRecentTimes *SGListedPlaysIn(NSData *reply, int64_t now) {
    NSMutableDictionary *listed = [NSMutableDictionary dictionary];
    for (SGPBField *row in SGTrackFields(SGTrackMessage(SGPBParse(reply), 5), 3, 2)) {
        NSArray *fields = SGPBParse(row.payload);
        NSString *uri = SGPBText(SGPBFirst(fields, 1));
        if (![uri hasPrefix:@"spotify:track:"] && ![uri hasPrefix:@"spotify:episode:"]) continue;
        if ([uri rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) continue;
        NSArray *attrs = SGTrackMessage(fields, 2);
        int64_t at = (int64_t)(SGPBFirst(attrs, 2).varint / 1000);
        if (at < kSpotifyEpoch || at > now + kClockAheadSeconds) continue;
        for (SGPBField *format in SGTrackFields(attrs, 11, 2)) {
            if (![SGPBText(SGPBFirst(SGPBParse(format.payload), 1)) isEqual:@"recent_type_played"]) continue;
            listed[[NSString stringWithFormat:@"%lld %@", at, uri]] = @(at);
            break;
        }
    }
    return listed.count ? listed : nil;
}

SGRecentSongs *SGSongNamesIn(NSData *reply, NSArray<NSString *> *wanted) {
    NSMutableDictionary *songs = [NSMutableDictionary dictionary];
    SGSpotifyVisitEntityPage(reply, [NSSet setWithArray:wanted], SGSpotifyTrackV4, @"Track", YES, ^BOOL(NSString *uri, NSArray *track) {
        NSString *title = SGPBText(SGPBFirst(track, 2));
        NSString *artist = SGPBText(SGPBFirst(SGTrackMessage(track, 4), 2));
        NSString *album = SGPBText(SGPBFirst(SGTrackMessage(track, 3), 2));
        uint64_t duration = SGPBFirst(track, 7).varint;
        if (title.length && artist.length)
            songs[uri] = @[title, artist, album ?: @"", @(duration & 1 ? 0 : duration >> 1)];
        return NO;
    });
    return songs;
}

static BOOL between(NSArray<NSNumber *> *times, int64_t from, int64_t to) {
    NSUInteger i = [times indexOfObject:@(from) inSortedRange:NSMakeRange(0, times.count)
                                options:NSBinarySearchingInsertionIndex | NSBinarySearchingFirstEqual
                        usingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) { return [a compare:b]; }];
    return i < times.count && times[i].longLongValue <= to;
}

@implementation SGOtherPlays {
    NSURL *_file;
    NSMutableDictionary *_data;
    BOOL _erasePending;
}

- (instancetype)initWithURL:(NSURL *)file {
    if ((self = [super init])) _file = file;
    return self;
}

- (BOOL)load {
    if (_erasePending) [self save];
    if (_data) return YES;
    NSError *error;
    NSData *bytes = [NSData dataWithContentsOfURL:_file options:0 error:&error];
    if (bytes) _data = [NSPropertyListSerialization propertyListWithData:bytes options:NSPropertyListMutableContainers format:nil error:&error];
    else if (error.code == NSFileReadNoSuchFileError) _data = [NSMutableDictionary dictionary];
    if (!_data) NSLog(@"[Retrine] could not read other plays: %ld", (long)error.code);
    return _data != nil;
}

- (BOOL)save {
    NSError *error;
    NSData *bytes = [NSPropertyListSerialization dataWithPropertyList:_data format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    if (bytes && [NSFileManager.defaultManager createDirectoryAtURL:_file.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&error]
        && [bytes writeToURL:_file options:NSDataWritingAtomic error:&error]) {
        _erasePending = NO;
        return YES;
    }
    NSLog(@"[Retrine] could not save other plays: %ld", (long)error.code);
    if (!_erasePending) _data = nil;
    return NO;
}

- (void)leftAt:(int64_t)at {
    if (![self load]) return;
    if (!_data[@"left"]) _data[@"left"] = [NSMutableArray array];
    [_data[@"left"] addObject:@(at)];
    [self save];
}

- (void)recording:(BOOL)on at:(int64_t)at {
    if (![self load]) return;
    if (!_data[@"off"]) _data[@"off"] = [NSMutableArray array];
    NSMutableArray *edges = _data[@"off"];
    if (on != (edges.count % 2 == 1)) return;
    [edges addObject:@(at)];
    [self save];
}

- (BOOL)excluded:(int64_t)at {
    if (at <= [_data[@"erased"] longLongValue]) return YES;
    NSArray<NSNumber *> *edges = _data[@"off"];
    for (NSUInteger i = 0; i < edges.count; i += 2)
        if (at >= edges[i].longLongValue && (i + 1 == edges.count || at <= edges[i+1].longLongValue)) return YES;
    return NO;
}

- (void)eraseAt:(int64_t)at {
    [self load];
    BOOL off = [_data[@"off"] count] % 2 == 1;
    _data = [@{@"erased":@(at)} mutableCopy];
    if (off) _data[@"off"] = [NSMutableArray arrayWithObject:@(at)];
    _erasePending = YES;
    [self save];
}

- (BOOL)take:(SGRecentTimes *)items account:(NSString *)key {
    if (![self load]) return NO;
    if (!_data[key]) _data[key] = [@{@"times":[NSMutableDictionary dictionary], @"songs":[NSMutableDictionary dictionary]} mutableCopy];
    NSMutableDictionary *times = _data[key][@"times"];
    NSUInteger before = times.count;
    for (NSString *row in items) {
        if (![self excluded:items[row].longLongValue]) times[row] = items[row];
    }
    return before != times.count && [self save];
}

- (void)visit:(NSString *)key song:(void (^)(NSString *, int64_t, int64_t, NSArray *))visit {
    SGRecentTimes *times = _data[key][@"times"];
    NSArray *rows = [times keysSortedByValueUsingSelector:@selector(compare:)];
    int64_t previous = 0;
    for (NSString *row in rows) {
        int64_t at = times[row].longLongValue, gap = previous ? at - previous : -1;
        previous = at;
        NSString *uri = [row substringFromIndex:[row rangeOfString:@" "].location + 1];
        if (![uri hasPrefix:@"spotify:track:"] || (gap >= 0 && gap * 1000 < SGPlayMinimumMs) || [self excluded:at]) continue;
        visit(uri, at, gap, _data[key][@"songs"][uri]);
    }
}

- (NSArray<NSString *> *)unnamed:(NSString *)key {
    if (![self load]) return nil;
    NSMutableOrderedSet *needed = [NSMutableOrderedSet orderedSet];
    [self visit:key song:^(NSString *uri, int64_t at, int64_t gap, NSArray *song) {
        if (!song) [needed addObject:uri];
    }];
    return needed.array;
}

- (BOOL)name:(SGRecentSongs *)songs account:(NSString *)key {
    if (![self load]) return NO;
    NSMutableDictionary *names = _data[key][@"songs"];
    NSUInteger before = names.count;
    for (NSString *uri in [self unnamed:key]) if (songs[uri]) names[uri] = songs[uri];
    return before != names.count && [self save];
}

- (NSArray<SGPlay *> *)playsBeside:(NSArray<SGPlay *> *)own account:(NSString *)key {
    if (![self load] || ![_data[key][@"times"] count]) return @[];
    NSArray *left = [_data[@"left"] sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray *ends = [NSMutableArray array];
    NSMutableDictionary *bySong = [NSMutableDictionary dictionary];
    int64_t from = INT64_MAX, to = INT64_MIN;
    NSNumber *first = [[_data[key][@"times"] allValues] valueForKeyPath:@"@min.self"];
    int64_t oldest = first.longLongValue - kMatchSeconds;
    for (SGPlay *play in own) @autoreleasepool {
        if (play.fromSpotify || (!play.uri.length && play.end % 60 == 0)) {
            from = MIN(from, play.end);
            to = MAX(to, play.end);
        }
        if (play.end < oldest) continue;
        [ends addObject:@(play.end)];
        for (NSString *name in @[play.uri, play.title.lowercaseString]) {
            if (!name.length) continue;
            if (!bySong[name]) bySong[name] = [NSMutableArray array];
            [bySong[name] addObject:@(play.end)];
        }
    }
    [ends sortUsingSelector:@selector(compare:)];
    for (NSMutableArray *times in bySong.allValues) [times sortUsingSelector:@selector(compare:)];
    NSMutableArray *others = [NSMutableArray array];
    [self visit:key song:^(NSString *uri, int64_t at, int64_t gap, NSArray *song) {
        if (!song || (at >= from && at <= to)) return;
        if (between(left, at - kClockSkewSeconds, at + kClockSkewSeconds) || between(ends, at - kClockSkewSeconds, at + kClockSkewSeconds)) return;
        int64_t ms = [song[3] longLongValue];
        int64_t since = MIN(at - kMatchSeconds, at - gap - kClockSkewSeconds), until = at + MAX(kMatchSeconds, ms / 1000);
        if (between(bySong[uri], since, until) || between(bySong[[song[0] lowercaseString]], since, until)) return;
        SGPlay *play = [SGPlay new];
        play.uri = uri;
        play.title = song[0];
        play.artist = song[1];
        play.album = song[2];
        play.end = at;
        if (gap >= 0 && ms > 0) {
            if (llabs(gap * 1000 - ms) <= kWholeSlackMs) play.ms = ms;
            else if (gap * 1000 > ms) play.end = at - gap + ms / 1000;
        }
        [others addObject:play];
    }];
    return others;
}
@end
