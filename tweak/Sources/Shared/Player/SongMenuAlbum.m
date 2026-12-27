#import "SongMenuAlbum.h"
#import "SongMenu.h"
#import "Shared/SpotifyMetadata/SGSpotifyDiscography.h"

@implementation SGSongMenuRecord
@end

enum { kName = 2, kTrackAlbum = 3, kTrackArtist = 4, kAlbumArtist = 3 };

static NSString *artists(NSArray *fields, uint32_t number) {
    NSMutableArray *names = [NSMutableArray array];
    for (SGPBField *field in SGTrackFields(fields, number, 2)) {
        NSString *name = SGSongMenuText(SGPBText(SGPBFirst(SGPBParse(field.payload), kName)));
        if (name) [names addObject:name];
    }
    return names.count ? [names componentsJoinedByString:@", "] : nil;
}

static dispatch_block_t request(NSString *uri, uint64_t kind, NSString *type, void (^completion)(NSArray *)) {
    NSData *body = SGSpotifyExtensionRequest(@[uri], @[@(kind)]);
    __block BOOL cancelled = NO;
    dispatch_block_t cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *error) {
        __block NSArray *entity = nil;
        if (!error && status == 200)
            SGSpotifyVisitEntities(data, [NSSet setWithObject:uri], kind, type, ^BOOL(NSString *key, NSArray *fields) {
                entity = fields;
                return YES;
            });
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!cancelled) completion(entity);
        });
    });
    return ^{
        cancelled = YES;
        if (cancel) cancel();
    };
}

@implementation SGSongMenuAlbum {
    dispatch_block_t _cancel;
}

- (BOOL)loading {
    return _cancel != nil;
}

- (void)dealloc {
    [self cancel];
}

- (void)cancel {
    if (_cancel) _cancel();
    _cancel = nil;
}

- (void)load:(NSString *)uri completion:(void (^)(SGSongMenuRecord *))completion {
    [self cancel];
    __weak SGSongMenuAlbum *weak = self;
    dispatch_block_t cancel = [SGSongMenuAlbum loadTrack:uri completion:^(SGSongMenuRecord *record) {
        SGSongMenuAlbum *live = weak;
        if (!live) return;
        live->_cancel = nil;
        if (record.albumURI && !record.albumArtist) {
            live->_cancel = request(record.albumURI, SGSpotifyAlbumV4, @"Album", ^(NSArray *album) {
                SGSongMenuAlbum *owner = weak;
                if (!owner) return;
                owner->_cancel = nil;
                NSString *name = SGSongMenuText(SGPBText(SGPBFirst(album, kName)));
                NSString *credit = artists(album, kAlbumArtist);
                if (!credit && (record.album || !name)) return;
                if (!record.album) record.album = name;
                if (!record.albumArtist) record.albumArtist = credit;
                completion(record);
            });
        }
        if (record.album || record.trackArtist || record.albumArtist) completion(record);
    }];
    if (cancel) _cancel = cancel;
}

+ (dispatch_block_t)loadTrack:(NSString *)uri completion:(void (^)(SGSongMenuRecord *))completion {
    uri = SGSongMenuCanonicalURI(uri);
    if (!SGSpotifyValidURI(uri, @"track")) return nil;
    static NSCache<NSString *, SGSongMenuRecord *> *tracks;
    if (!tracks) {
        tracks = [NSCache new];
        tracks.countLimit = 128;
    }
    SGSongMenuRecord *cached = [tracks objectForKey:uri];
    if (cached) {
        completion(cached);
        return nil;
    }
    return request(uri, SGSpotifyTrackV4, @"Track", ^(NSArray *track) {
        NSArray *album = SGTrackMessage(track, kTrackAlbum);
        SGSongMenuRecord *record = [SGSongMenuRecord new];
        record.album = SGSongMenuText(SGPBText(SGPBFirst(album, kName)));
        record.albumURI = SGSpotifyEntityURI(album, @"album");
        record.albumArtist = artists(album, kAlbumArtist);
        record.title = SGSongMenuText(SGPBText(SGPBFirst(track, kName)));
        record.trackArtist = artists(track, kTrackArtist);
        if (record.album) [tracks setObject:record forKey:uri];
        completion(record);
    });
}
@end
