#import "SongMenuAlbum.h"
#import "SongMenu.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

@implementation SGSongMenuAlbum {
    dispatch_block_t _cancel;
}

- (void)dealloc {
    [self cancel];
}

- (void)cancel {
    if (_cancel) _cancel();
    _cancel = nil;
}

- (void)load:(NSString *)uri completion:(void (^)(NSString *album))completion {
    [self cancel];
    __weak SGSongMenuAlbum *weak = self;
    _cancel = [SGSongMenuAlbum loadTrack:uri completion:^(NSString *album, NSString *title, NSString *artist) {
        SGSongMenuAlbum *live = weak;
        if (!live) return;
        live->_cancel = nil;
        if (album.length) completion(album);
    }];
}

+ (dispatch_block_t)loadTrack:(NSString *)uri completion:(void (^)(NSString *, NSString *, NSString *))completion {
    uri = SGSongMenuCanonicalURI(uri);
    if (!SGSpotifyValidURI(uri, @"track")) return nil;
    static NSCache<NSString *, NSArray<NSString *> *> *tracks;
    if (!tracks) {
        tracks = [NSCache new];
        tracks.countLimit = 128;
    }
    NSArray *cached = [tracks objectForKey:uri];
    if (cached) {
        completion(cached[0], cached[1], cached[2]);
        return nil;
    }
    NSData *body = SGSpotifyExtensionRequest(@[uri], @[@(SGSpotifyTrackV4)]);
    __block BOOL cancelled = NO;
    dispatch_block_t cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *error) {
        enum { kName = 2, kTrackAlbum = 3, kTrackArtist = 4 };
        NSArray *track = !error && status == 200 ? SGSpotifyTrackInReply(data, uri) : nil;
        NSString *album = SGSongMenuText(SGPBText(SGPBFirst(SGTrackMessage(track, kTrackAlbum), kName)));
        NSString *title = SGSongMenuText(SGPBText(SGPBFirst(track, kName)));
        NSString *artist = SGSongMenuText(SGPBText(SGPBFirst(SGTrackMessage(track, kTrackArtist), kName)));
        dispatch_async(dispatch_get_main_queue(), ^{
            if (cancelled) return;
            if (album) [tracks setObject:@[album, title ?: @"", artist ?: @""] forKey:uri];
            completion(album, title, artist);
        });
    });
    return ^{
        cancelled = YES;
        if (cancel) cancel();
    };
}
@end
