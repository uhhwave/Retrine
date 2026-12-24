#import "ArtistList.h"
#import "Shared/Player/PlayerState.h"
#import <objc/runtime.h>

static char queueKey;

@implementation SGArtistQueue {
    NSString *_context;
    NSArray<NSString *> *_uris;
}
- (instancetype)initWithContext:(NSURL *)context items:(NSArray<id<SGArtistTrack>> *)items {
    if (!(self = [super init])) return nil;
    _context = context.absoluteString;
    NSMutableArray *uris = [NSMutableArray array];
    for (id<SGArtistTrack> item in items) {
        if (item.isPlayStatePlayable && item.URL) [uris addObject:item.URL.absoluteString];
    }
    _uris = uris.copy;
    return self;
}
- (SGArtistCommand)headerCommandFor:(id)player state:(SPTPlayerState *)state {
    if (!(state.isPlaying || state.isPaused) || ![_context isEqual:SGURIString(state.contextURI)]) return SGArtistPlay;
    SGArtistQueue *active = objc_getAssociatedObject(player, &queueKey);
    if (active && [_context isEqual:active->_context]) {
        if (![_uris isEqualToArray:active->_uris]) return SGArtistPlay;
    } else {
        // A restored player can predate this page and its first explicit play command.
        NSMutableArray *reported = [NSMutableArray arrayWithArray:state.reverse];
        if (!state.track) return SGArtistPlay;
        [reported addObject:state.track];
        [reported addObjectsFromArray:state.future];
        if (_uris.count != reported.count) return SGArtistPlay;
        for (NSUInteger i = 0; i < reported.count; i++) {
            SPTPlayerTrack *track = reported[i];
            if (![track respondsToSelector:@selector(URI)] || ![_uris[i] isEqual:SGURIString(track.URI)]) return SGArtistPlay;
        }
    }
    return state.isPaused ? SGArtistResume : SGArtistPause;
}
- (void)submittedTo:(id)player {
    objc_setAssociatedObject(player, &queueKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)rejectedBy:(id)player {
    if (objc_getAssociatedObject(player, &queueKey) == self)
        objc_setAssociatedObject(player, &queueKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

NSString *SGLikedNormalized(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return @"";
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [trimmed.precomposedStringWithCanonicalMapping stringByFoldingWithOptions:
        NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
}

NSComparisonResult SGCompareSongNames(NSString *left, NSString *right) {
    if (!left.length || !right.length) return [@(!left.length) compare:@(!right.length)];
    return [left localizedStandardCompare:right];
}

static NSString *nameOf(id<SGArtistTrack> item) {
    NSString *name = [item respondsToSelector:@selector(name)] ? SGLikedNormalized(item.name) : @"";
    if (!name.length && [item respondsToSelector:@selector(title)]) return SGLikedNormalized(item.title);
    return name;
}

@implementation SGArtistList
- (instancetype)init {
    if (!(self = [super init])) return nil;
    [self reloadOrder];
    return self;
}

- (BOOL)reloadOrder {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyArtistOrder];
    SGArtistOrder order = SGArtistOrderValid(value) ? [value integerValue] : SGArtistRecent;
    if (_order == order) return NO;
    _order = order;
    return YES;
}

- (void)setOrder:(SGArtistOrder)order {
    _order = order;
    [NSUserDefaults.standardUserDefaults setInteger:order forKey:SGKeyArtistOrder];
}

- (NSArray<id<SGArtistTrack>> *)displayed {
    return [SGArtistList displayedFrom:self.source query:self.query order:self.order];
}

+ (NSArray<id<SGArtistTrack>> *)displayedFrom:(NSArray<id<SGArtistTrack>> *)source query:(NSString *)query order:(SGArtistOrder)order {
    NSString *needle = SGLikedNormalized(query);
    if (!needle.length && order == SGArtistRecent) return source;
    NSMutableArray *tracks = [NSMutableArray array];
    NSMutableArray<NSArray *> *rows = [NSMutableArray array];
    for (id<SGArtistTrack> track in source) {
        NSString *title = nameOf(track);
        NSString *album = [track respondsToSelector:@selector(albumName)] ? SGLikedNormalized(track.albumName) : @"";
        NSMutableArray *artists = [NSMutableArray array];
        for (id<SGArtistTrack> credit in track.artists) {
            NSString *name = nameOf(credit);
            if (name.length) [artists addObject:name];
        }
        NSString *artist = [artists componentsJoinedByString:@" "];
        if (needle.length && ![title containsString:needle] && ![album containsString:needle] &&
            ![artist containsString:needle]) continue;
        if (order == SGArtistRecent) [tracks addObject:track];
        else [rows addObject:@[order == SGArtistAlbum ? album : order == SGArtistName ? artist : title, track]];
    }
    if (order == SGArtistRecent) return tracks;
    // Keep the feed order for equal keys, including unavailable fields.
    [rows sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
        return SGCompareSongNames(a[0], b[0]);
    }];
    for (NSArray *row in rows) [tracks addObject:row[1]];
    return tracks;
}
@end
