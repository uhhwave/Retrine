#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SpeedPitchSongs.h"
#import "Shared/VitrineDJ/VitrineDJ.h"
#import "AudioEffectsPresets.h"

@interface SGDSPTrackObserver : NSObject <SGPlayerStateObserver>
@end

@implementation SGDSPTrackObserver {
    NSString *_uri, *_title, *_artist;
    NSDictionary *_metadata, *_context;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(genreChanged:) name:SGDJCachedGenreDidChange object:nil];
    return self;
}

- (void)evaluate {
    NSDictionary *metadata = _metadata;
    if (!metadata[@"genre"] && !metadata[@"genres"]) {
        NSString *cached = SGDJCachedGenre(_uri);
        if (cached) {
            NSMutableDictionary *enriched = [metadata mutableCopy] ?: [NSMutableDictionary dictionary];
            enriched[@"genre"] = cached;
            metadata = enriched;
        }
    }
    SGDSPTrackChanged(_uri, _title, _artist, metadata, _context);
}

- (void)genreChanged:(NSNotification *)note {
    if ([_uri isEqual:note.object]) [self evaluate];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    SPTPlayerTrack *track = state.track;
    NSString *uri = SGURIString(track.URI);
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    if (![metadata isKindOfClass:NSDictionary.class]) metadata = nil;
    NSDictionary *context = [state respondsToSelector:@selector(contextMetadata)] ? state.contextMetadata : nil;
    NSString *title = track.trackTitle, *artist = track.artistName;
    if ([_uri isEqual:uri] && (_metadata == metadata || [_metadata isEqual:metadata]) &&
        (_context == context || [_context isEqual:context]) && (_title == title || [_title isEqual:title]) &&
        (_artist == artist || [_artist isEqual:artist])) return;
    _uri = [uri copy];
    _title = [title copy];
    _artist = [artist copy];
    _metadata = [metadata copy];
    _context = [context copy];
    [self evaluate];
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    // New identities wait for the change phase, after Speed/Pitch has applied kept reverb.
    if ([_uri isEqual:SGURIString(state.track.URI)]) [self playerStateDidChange:state];
}
@end

%ctor {
    dispatch_async(dispatch_get_main_queue(), ^{
        // The first snapshot must have the same ordering as subsequent player reports.
        SGSpeedPitchSongsStart();
        static SGDSPTrackObserver *observer;
        observer = [SGDSPTrackObserver new];
        SGAddPlayerStateObserver(observer);
        SPTPlayerState *state = SGPlayerState();
        if (state) [observer playerStateDidChange:state];
    });
}
