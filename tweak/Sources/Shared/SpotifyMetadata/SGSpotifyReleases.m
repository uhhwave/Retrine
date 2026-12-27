#import "SGSpotifyReleases.h"
#import "SGSpotifyDiscography.h"
#import "Core/SGLog.h"

static const NSUInteger artistBatchSize = 4;
static const NSUInteger followingArtistTransfers = 2;
static const NSUInteger discographyAlbumTransfers = 6;

@implementation SGSpotifyCredit
- (void)readArtists:(NSArray *)fields {
    NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSet];
    NSMutableSet *ids = [NSMutableSet set];
    for (SGPBField *entry in fields) {
        NSArray *artist = SGPBParse(entry.payload);
        NSString *name = SGPBText(SGPBFirst(artist, 2));
        NSString *uri = SGSpotifyEntityURI(artist, @"artist");
        if (name.length) [names addObject:name];
        if (uri) [ids addObject:uri];
    }
    self.artists = [names.array componentsJoinedByString:@", "];
    self.artistIDs = ids;
}
@end

@interface SGSpotifyRelease ()
@property (nonatomic) BOOL searchOnly;
@end

@implementation SGSpotifyRelease
- (BOOL)hiddenBy:(NSSet<NSString *> *)hidden {
    return [hidden containsObject:self.uri] || (self.editions && [hidden intersectsSet:self.editions]);
}
- (void)mergeAlbum:(SGSpotifyRelease *)details creditsOnly:(BOOL)creditsOnly {
    if (!creditsOnly) {
        if (details.kind) {
            self.kind = details.kind;
            self.ep = details.ep;
        }
        if (details.title.length) self.title = details.title;
        if (details.image) self.image = details.image;
        if (details.date.length >= self.date.length) self.date = details.date;
        if (details.upc.length) self.upc = details.upc;
    }
    if (details.tracks.count) self.tracks = details.tracks;
    if (details.artists.length) self.artists = details.artists;
    if (details.artistIDs) self.artistIDs = [details.artistIDs setByAddingObjectsFromSet:self.artistIDs ?: [NSSet set]];
    self.hydrated = YES;
}
@end

static NSString *releaseDate(NSArray *fields) {
    uint64_t year = SGPBFirst(fields, 1).varint, month = SGPBFirst(fields, 2).varint, day = SGPBFirst(fields, 3).varint;
    if (((year | month | day) & 1) || !year || year / 2 > 9999 || month / 2 > 12 || day / 2 > 31) return nil;
    if (!month && !day) return [NSString stringWithFormat:@"%04llu", year / 2];
    if (!day) return [NSString stringWithFormat:@"%04llu-%02llu", year / 2, month / 2];
    if (!SGSpotifyReleaseDayValid(year / 2, month / 2, day / 2)) return nil;
    return [NSString stringWithFormat:@"%04llu-%02llu-%02llu", year / 2, month / 2, day / 2];
}

static NSString *dateBound(SGSpotifyRelease *item) {
    if (item.featured || item.date.length == 10) return item.date ?: @"";
    if (!item.date.length) return @"9999-12-31";
    return [item.date stringByAppendingString:item.date.length == 4 ? @"-12-31" : @"-31"];
}

NSArray<SGSpotifyRelease *> *SGSpotifyLatestReleases(NSArray<SGSpotifyRelease *> *records) {
    return [records sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(SGSpotifyRelease *a, SGSpotifyRelease *b) {
        NSComparisonResult order = [dateBound(b) compare:dateBound(a)];
        if (order != NSOrderedSame || a.featured == b.featured) return order;
        return a.featured ? NSOrderedDescending : NSOrderedAscending;
    }];
}

static SGSpotifyRelease *record(NSArray *fields, SGReleaseKind group, BOOL includeTracks) {
    NSString *uri = SGSpotifyEntityURI(fields, @"album");
    if (!uri) return nil;
    SGSpotifyRelease *release = [SGSpotifyRelease new];
    switch (SGPBFirst(fields, 4).varint) {
        case 0: release.kind = group == SGAppearsOn ? 0 : group; break;
        case 1: release.kind = SGAlbums; break;
        case 2: release.kind = SGSingles; break;
        case 4: release.kind = SGSingles; release.ep = YES; break;
        case 3: release.kind = SGCompilations; break;
        default: return nil;
    }
    release.uri = uri;
    release.featured = group == SGAppearsOn;
    release.title = SGPBText(SGPBFirst(fields, 2));
    release.image = SGSpotifyAlbumCover(fields);
    release.date = releaseDate(SGTrackMessage(fields, 6));
    for (SGPBField *entry in SGTrackFields(fields, 10, 2)) {
        NSArray *external = SGPBParse(entry.payload);
        if ([SGPBText(SGPBFirst(external, 1)).lowercaseString isEqual:@"upc"])
            release.upc = SGPBText(SGPBFirst(external, 2));
    }
    if (includeTracks) {
        [release readArtists:SGTrackFields(fields, 3, 2)];
        NSMutableOrderedSet *tracks = [NSMutableOrderedSet orderedSet];
        for (SGPBField *disc in SGTrackFields(fields, 11, 2)) {
            for (SGPBField *track in SGTrackFields(SGPBParse(disc.payload), 3, 2)) {
                NSString *trackURI = SGSpotifyEntityURI(SGPBParse(track.payload), @"track");
                if (trackURI) [tracks addObject:trackURI];
            }
        }
        release.tracks = tracks.array;
    }
    return release;
}

NSDictionary *SGSpotifyReleaseAlbums(NSData *data, NSSet *wanted, BOOL includeTracks) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    SGSpotifyVisitEntities(data, wanted, SGSpotifyAlbumV4, @"Album", ^BOOL(NSString *uri, NSArray *fields) {
        SGSpotifyRelease *album = record(fields, 0, includeTracks);
        if ([album.uri isEqual:uri]) result[uri] = album;
        return NO;
    });
    return result;
}

static BOOL complete(SGSpotifyRelease *item) {
    return item.kind && item.title.length && item.image;
}

static NSArray *uniqueReleases(NSArray *items, NSSet *required, BOOL *limited) {
    NSMutableSet *seen = [NSMutableSet set], *codes = [NSMutableSet set];
    NSMutableArray *result = [NSMutableArray array];
    NSUInteger counts[3] = {};
    for (NSUInteger featured = 0; featured < 2; featured++) {
        for (SGSpotifyRelease *item in items) {
            if (item.featured != featured) continue;
            if (!complete(item) && !(featured && required)) {
                if (limited) *limited = YES;
                continue;
            }
            BOOL pinned = [required containsObject:item.uri];
            if (!pinned && ([seen intersectsSet:item.editions] || (item.upc.length && [codes containsObject:item.upc]))) continue;
            [seen unionSet:item.editions];
            if (item.upc.length) [codes addObject:item.upc];
            if (required && !featured && counts[item.kind - SGAlbums]++ >= SGReleaseShelfLimit && !pinned) {
                *limited = YES;
                continue;
            }
            [result addObject:item];
        }
    }
    return result;
}

NSArray *SGSpotifyFollowingReleases(NSArray *records, NSString *today) {
    NSMutableArray *dated = [NSMutableArray array];
    for (SGSpotifyRelease *item in uniqueReleases(records, nil, NULL)) {
        if (item.date.length == 10 && [item.date compare:today] != NSOrderedDescending) [dated addObject:item];
    }
    return SGSpotifyLatestReleases(dated);
}

NSArray *SGSpotifyVisibleFollowing(NSArray<SGSpotifyRelease *> *items, BOOL releasesOnly, NSDictionary *hidden,
                                    NSDictionary<NSString *, NSDictionary *> *artistHidden) {
    if (!releasesOnly && !hidden.count) return items;
    NSMutableSet *omitted = [NSMutableSet setWithArray:hidden.allKeys];
    if (releasesOnly) for (NSDictionary *albums in artistHidden.allValues) [omitted addObjectsFromArray:albums.allKeys];
    NSMutableArray *visible = [NSMutableArray array];
    for (SGSpotifyRelease *item in items) {
        if ([item hiddenBy:omitted]) continue;
        if (releasesOnly && (item.kind == SGCompilations || !SGSpotifyValidURI(item.uri, @"album") ||
            (item.title.length && [item.title rangeOfString:@"(?i)[(\\[](?:audio commentary|artist interview|podcast episode)[)\\]]\\s*$"
                options:NSRegularExpressionSearch].location != NSNotFound))) continue;
        [visible addObject:item];
    }
    return visible;
}

static NSArray *selectGroups(NSArray *fields, NSArray *rows, BOOL full, BOOL *limited) {
    NSMutableOrderedSet *order = [NSMutableOrderedSet orderedSetWithArray:rows ?: @[]];
    NSMutableDictionary *records = [NSMutableDictionary dictionary];
    NSMutableSet *aliases = [NSMutableSet set];
    NSMutableArray *searchOnly = [NSMutableArray array];
    NSMutableArray *optional[] = {[NSMutableArray array], [NSMutableArray array], [NSMutableArray array], [NSMutableArray array]};
    NSUInteger reserved[4] = {};
    // Following samples the head of each newest-first group, not every album in each catalogue.
    NSUInteger limits[] = {1, 2, 1, 2};
    NSString *name = SGPBText(SGPBFirst(fields, 2));
    for (SGPBField *group in fields) {
        if (group.wire != 2 || group.number < SGAlbums || group.number > SGAppearsOn) continue;
        NSUInteger index = group.number - SGAlbums;
        if (!rows && optional[index].count >= limits[index]) continue;
        SGSpotifyRelease *chosen = nil;
        NSMutableSet *editions = [NSMutableSet set];
        for (SGPBField *edition in SGTrackFields(SGPBParse(group.payload), 1, 2)) {
            NSArray *album = SGPBParse(edition.payload);
            NSString *uri = SGSpotifyEntityURI(album, @"album");
            if (!uri) continue;
            [editions addObject:uri];
            if (chosen && ([order containsObject:chosen.uri] || (chosen.title.length && ![order containsObject:uri]))) continue;
            SGSpotifyRelease *item = record(album, group.number, rows != nil && !full);
            if (item && (!chosen || [order containsObject:uri] || item.title.length)) chosen = item;
        }
        if (!chosen || (chosen.featured && [order containsObject:chosen.uri] != full)) continue;
        SGSpotifyRelease *prior = records[chosen.uri];
        if (prior && (!prior.featured || chosen.featured)) continue;
        chosen.editions = editions;
        chosen.artist = name;
        if (full) [order addObject:chosen.uri];
        else if ([order containsObject:chosen.uri]) reserved[index]++;
        else if (optional[index].count < SGReleaseShelfLimit) [optional[index] addObject:chosen.uri];
        else if (rows && chosen.featured) {
            chosen.searchOnly = YES;
            [searchOnly addObject:chosen.uri];
        }
        else { *limited = YES; continue; }
        records[chosen.uri] = chosen;
        if (full || (rows && !chosen.featured)) [aliases unionSet:editions];
    }
    for (NSUInteger position = 0; position < SGReleaseShelfLimit; position++)
        for (NSUInteger index = 0; index < 4; index++) {
            if (position >= optional[index].count) continue;
            if (position + reserved[index] >= SGReleaseShelfLimit) *limited = YES;
            else [order addObject:optional[index][position]];
        }
    [order addObjectsFromArray:searchOnly];
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *uri in order) {
        SGSpotifyRelease *item = records[uri];
        if (!item) {
            if ([aliases containsObject:uri]) continue;
            item = [SGSpotifyRelease new];
            item.uri = uri;
            item.editions = [NSSet setWithObject:uri];
        }
        [result addObject:item];
    }
    return result;
}

NSMutableArray *SGSpotifyReleaseBatches(NSArray *uris, NSUInteger size) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSUInteger i = 0; i < uris.count; i += size)
        [result addObject:[uris subarrayWithRange:NSMakeRange(i, MIN(size, uris.count - i))]];
    return result;
}

BOOL SGSpotifySplitReleaseBatch(NSMutableArray *pending, NSArray *batch, NSError *error) {
    if (![error.domain isEqual:@"Retrine.SpotifyMetadata"] || error.code != 4 || batch.count < 2) return NO;
    NSUInteger half = batch.count / 2;
    [pending insertObject:[batch subarrayWithRange:NSMakeRange(half, batch.count - half)] atIndex:0];
    [pending insertObject:[batch subarrayWithRange:NSMakeRange(0, half)] atIndex:0];
    return YES;
}

@implementation SGSpotifyReleaseLoad {
    NSMutableDictionary<NSArray *, dispatch_block_t> *_transfers;
    NSMutableDictionary *_catalogs;
    NSArray *_artists;
    NSMutableArray *_batches, *_items;
    NSArray *_rows;
    BOOL _include, _full;
    void (^_finished)(NSArray *);
}
- (void)dealloc {
    [self cancelTransfers];
}
- (void)cancelTransfers {
    for (dispatch_block_t cancel in _transfers.allValues) cancel();
    [_transfers removeAllObjects];
}
- (void)profile:(NSString *)artist rows:(NSArray *)rows includeFeatured:(BOOL)include finished:(void (^)(NSArray<SGSpotifyRelease *> *))finished {
    _rows = rows;
    _include = include;
    [self begin:@[artist] finished:finished];
}
- (void)discography:(NSString *)artist rows:(NSArray *)rows finished:(void (^)(NSArray<SGSpotifyRelease *> *))finished {
    _full = YES;
    _rows = rows;
    [self begin:@[artist] finished:finished];
}
- (void)following:(NSArray *)artists finished:(void (^)(NSArray<SGSpotifyRelease *> *))finished {
    _include = YES;
    [self begin:artists finished:finished];
}
- (void)begin:(NSArray *)artists finished:(void (^)(NSArray *))finished {
    _finished = finished;
    _artists = artists;
    _catalogs = [NSMutableDictionary dictionary];
    _transfers = [NSMutableDictionary dictionary];
    _items = [NSMutableArray array];
    _batches = SGSpotifyReleaseBatches(artists, artistBatchSize);
    [self advance:SGSpotifyArtistV4];
}
- (void)advance:(NSUInteger)kind {
    NSUInteger capacity = !_rows && kind == SGSpotifyArtistV4 ? followingArtistTransfers : 1;
    if (_full && kind == SGSpotifyAlbumV4) capacity = discographyAlbumTransfers;
    while (_batches.count && _transfers.count < capacity) {
        NSArray *batch = _batches.firstObject;
        [_batches removeObjectAtIndex:0];
        [self requestBatch:batch kind:kind];
    }
    if (_transfers.count) return;
    if (kind == SGSpotifyArtistV4) {
        for (NSString *uri in _artists) [_items addObjectsFromArray:_catalogs[uri] ?: @[]];
        _catalogs = nil;
        NSMutableOrderedSet *needed = [NSMutableOrderedSet orderedSet];
        for (SGSpotifyRelease *item in _items) {
            if (item.searchOnly || (item.featured && !_include && !_full)) continue;
            if (!complete(item) || (_include && item.date.length < 10) || (_full && !item.date.length)) [needed addObject:item.uri];
        }
        _batches = SGSpotifyReleaseBatches(needed.array, SGSpotifyAlbumBatchSize);
        [self advance:SGSpotifyAlbumV4];
        return;
    }
    [self finish];
}
- (void)requestBatch:(NSArray *)batch kind:(NSUInteger)kind {
    __weak SGSpotifyReleaseLoad *weakSelf = self;
    NSArray *rows = _rows;
    BOOL full = _full;
    _transfers[batch] = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, SGSpotifyExtensionRequest(batch, @[@(kind)]),
        ^(NSData *data, NSInteger status, NSError *error) {
        BOOL artist = kind == SGSpotifyArtistV4;
        __block BOOL limited = NO;
        NSDictionary *found = nil;
        if (!error && status == 200) {
            NSSet *wanted = [NSSet setWithArray:batch];
            if (artist) {
                NSMutableDictionary *catalogs = [NSMutableDictionary dictionary];
                SGSpotifyVisitEntities(data, wanted, kind, @"Artist", ^BOOL(NSString *uri, NSArray *fields) {
                    if ([SGSpotifyEntityURI(fields, @"artist") isEqual:uri]) catalogs[uri] = selectGroups(fields, rows, full, &limited);
                    return NO;
                });
                found = catalogs;
            } else found = SGSpotifyReleaseAlbums(data, wanted, rows != nil && !full);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            SGSpotifyReleaseLoad *load = weakSelf;
            if (!load || !load->_transfers[batch]) return;
            [load->_transfers removeObjectForKey:batch];
            load->_limited |= limited;
            BOOL split = SGSpotifySplitReleaseBatch(load->_batches, batch, error);
            SGLog(@"artist disc: %@V4 status=%ld requested=%lu decoded=%lu split=%d", artist ? @"Artist" : @"Album",
                (long)status, (unsigned long)batch.count, (unsigned long)found.count, split);
            if (split) {
                [load advance:kind];
                return;
            } else if (!rows && (error || status != 200)) {
                [load cancelTransfers];
                load->_finished(nil);
                return;
            } else if (artist) {
                if (found) [load->_catalogs addEntriesFromDictionary:found];
            } else {
                for (SGSpotifyRelease *item in load->_items) {
                    SGSpotifyRelease *details = found[item.uri];
                    if (!details) continue;
                    [item mergeAlbum:details creditsOnly:NO];
                }
            }
            [load advance:kind];
        });
    });
}
- (void)finish {
    if (!_rows) {
        _finished(_items);
        return;
    }
    NSSet *required = [NSSet setWithArray:_rows];
    if (_full) {
        NSMutableArray *releases = [NSMutableArray array];
        NSMutableSet *available = [NSMutableSet set];
        for (SGSpotifyRelease *item in _items) {
            if ((!item.kind && !item.featured) || !item.title.length) continue;
            [releases addObject:item];
            [available unionSet:item.editions];
        }
        BOOL ready = required.count && [required isSubsetOfSet:available];
        _albums = ready ? available : [NSSet set];
        _finished(ready ? releases : nil);
        return;
    }
    NSArray *result = uniqueReleases(_items, required, &_limited);
    NSMutableSet *available = [NSMutableSet set];
    for (SGSpotifyRelease *item in result)
        if (!item.featured || (!item.searchOnly && _include && complete(item) && item.date.length)) [available unionSet:item.editions];
    BOOL ready = [required isSubsetOfSet:available];
    _albums = ready ? available : [NSSet set];
    _finished(ready ? result : nil);
}
@end
