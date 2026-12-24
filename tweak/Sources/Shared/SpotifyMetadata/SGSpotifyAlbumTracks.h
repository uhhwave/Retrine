#import "SGSpotifyAlbumIdentity.h"
#import "SGSpotifyMetadata.h"

// Preserve disc order and repeated tracks. A missing or contradictory identity invalidates the list.
static inline NSDictionary *SGSpotifyVisitAlbum(NSData *json, BOOL (^visit)(NSString *, NSString *, NSUInteger)) {
    if (!json.length || json.length > SGSpotifyMetadataMaxResponseBytes) return nil;
    id album = [NSJSONSerialization JSONObjectWithData:json options:0 error:nil];
    if (![album isKindOfClass:NSDictionary.class] || ![album[@"disc"] isKindOfClass:NSArray.class]) return nil;
    for (id disc in album[@"disc"]) {
        if (![disc isKindOfClass:NSDictionary.class] || ![disc[@"track"] isKindOfClass:NSArray.class]) return nil;
        NSUInteger position = 0;
        for (id track in disc[@"track"]) {
            if (![track isKindOfClass:NSDictionary.class]) return nil;
            NSString *uri = track[@"uri"], *gidURI = SGSpotifyTrackURIFromGID(track[@"gid"]);
            if (!SGSpotifyValidURI(uri, @"track")) uri = gidURI;
            if (!uri || (gidURI && ![uri isEqual:gidURI])) return nil;
            NSString *name = track[@"name"];
            if (!visit(uri, [name isKindOfClass:NSString.class] ? name : nil, ++position)) return nil;
        }
    }
    return album;
}

static inline dispatch_block_t SGSpotifyLoadAlbumTracks(NSString *path, void (^done)(NSArray *, NSDictionary *)) {
    return SGSpotifyMetadataRequest(path, nil, ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableArray *tracks = [NSMutableArray array];
        NSMutableDictionary *metadata = [NSMutableDictionary dictionary];
        BOOL valid = !error && status == 200 && SGSpotifyVisitAlbum(data, ^BOOL(NSString *uri, NSString *title, NSUInteger number) {
            [tracks addObject:uri];
            if (title.length) metadata[uri] = @[title, @""];
            return YES;
        });
        dispatch_async(dispatch_get_main_queue(), ^{ done(valid ? tracks : nil, metadata); });
    });
}
