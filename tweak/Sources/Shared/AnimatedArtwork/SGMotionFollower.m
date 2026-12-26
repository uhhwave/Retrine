// SGMotionFollower (AnimatedArtwork.h): one track's walk of the sources at a time, for the lock screen
// (LockScreenMotion.x) and the redesign's player (Redesigned/Player/PlayerMotion.x) alike.
#import <objc/runtime.h>
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "Core/SGOptionalWork.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/TrackArtists.h"
#import "AnimatedArtwork.h"
#import "SGMotionClip.h"
#import "SGAlbumCovers.h"
#import "SGMotionTicket.h"

@interface SGMotionFollower () <SGPlayerStateObserver>
@end

@implementation SGMotionFollower {
    BOOL (^_begin)(NSString *, SPTPlayerState *);
    void (^_found)(NSString *, NSURL *);
    NSString *_track;    // the URI walked last
    NSString *_album;
    BOOL _walked;        // whether `begin` let it be walked
    NSURL *_canvas;      // the Canvas its metadata named as the walk began, nil for none
    NSString *_source;   // where the clip found came from, nil for none or not found yet
    NSUInteger _walk;    // counts the walks, so an overtaken one is told from the newest
    NSString *_ahead;    // the next track whose clip was fetched ahead
    NSString *_trackUID, *_aheadUID;
    NSUInteger _aheadGeneration;
    SGMotionTicket *_currentTicket, *_aheadTicket;
    atomic_bool _loadAhead, _defaultsPending;
}

static BOOL loadAheadStored(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id value = [defaults objectForKey:SGKeyLoadAhead];
    if ([value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSString.class]) return [value boolValue];
    id stock = [defaults objectForKey:SGKeyStock];
    return !([stock isKindOfClass:NSNumber.class] || [stock isKindOfClass:NSString.class]) || ![stock boolValue];
}

- (instancetype)initWithBegin:(BOOL (^)(NSString *, SPTPlayerState *))begin found:(void (^)(NSString *, NSURL *))found {
    if (!(self = [super init])) return nil;
    _begin = [begin copy];
    _found = [found copy];
    atomic_store(&_loadAhead, loadAheadStored());
    SGAddPlayerStateObserver(self);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(coverChanged:) name:SGAlbumCoverChanged object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(defaultsChanged:) name:NSUserDefaultsDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [_currentTicket cancel];
    [_aheadTicket cancel];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)defaultsChanged:(NSNotification *)note {
    if (loadAheadStored() == atomic_load(&_loadAhead)) return;
    if (atomic_exchange(&_defaultsPending, true)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        atomic_store(&self->_defaultsPending, false);
        BOOL loadAhead = loadAheadStored();
        if (loadAhead == atomic_load(&self->_loadAhead)) return;
        atomic_store(&self->_loadAhead, loadAhead);
        [self fetchAhead];
    });
}

- (void)coverChanged:(NSNotification *)note {
    if (!SGAlbumCoverMotionChanged(note)) return;
    SPTPlayerState *state = SGPlayerState();
    if (!note.object || [note.object isEqual:SGTrackAlbumURI(state.track)]) { [self restart]; return; }
    if ([note.object isEqual:SGTrackAlbumURI([self nextIn:state])]) {
        _ahead = nil;
        [self fetchAhead];
    }
}

- (BOOL)foundChosenCover { return [_source isEqual:SGAlbumCoverSource]; }
- (NSString *)foundSource { return _source; }

- (void)playerStateDidChange:(SPTPlayerState *)state {
    [self playerStateDidReport:state];
    [self fetchAhead];
}

- (void)playerUpNextDidChange:(SPTPlayerState *)state {
    [self fetchAhead];
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    NSString *uri = SGURIString(state.track.URI);
    if (!uri.length) {
        [_currentTicket cancel];
        _currentTicket = nil;
        _track = nil;
        _walked = NO;
        _walk++;
        [self fetchAhead];
        return;
    }
    NSString *uid = _foundAhead ? SGTrackUID(state.track) : nil;
    BOOL sameTrack = [uri isEqualToString:_track] && (!uid || !_trackUID || [uid isEqual:_trackUID]);
    if (!sameTrack || uid) _trackUID = uid;
    if (sameTrack && !_walked) return;
    NSURL *canvas = SGMotionCanvasIn(state.track.metadata);
    NSString *albumURI = SGTrackAlbumURI(state.track);
    if (sameTrack) {
        if (_foundAhead) {
            NSString *nextUID = SGTrackUID([self nextIn:state]);
            if (nextUID && ![nextUID isEqual:_aheadUID]) [self fetchAhead];
        }
        if (albumURI != _album && ![albumURI isEqual:_album] &&
            (SGAlbumCoverChoice(albumURI, nil) || SGAlbumCoverChoice(_album, nil))) {
            [self walk:state uri:uri canvas:canvas];
            return;
        }
        _album = albumURI;
        if (_currentTicket.selectedCover || _canvas || !canvas || !SGMotionCanvasOutranks(SGMotionSourceOrder(), _source)) return;
        SGLog(@"motion: the Canvas of %@ came after the track, asked again", uri);
    }
    [self walk:state uri:uri canvas:canvas];
}

- (void)walk:(SPTPlayerState *)state uri:(NSString *)uri canvas:(NSURL *)canvas {
    [_currentTicket cancel];
    _currentTicket = nil;
    _track = uri;
    _canvas = canvas;
    _source = nil;
    NSUInteger walk = ++_walk;
    _walked = _begin(uri, state);
    if (!_walked) { [self fetchAhead]; return; }
    NSDictionary *metadata = [state.track.metadata isKindOfClass:NSDictionary.class] ? state.track.metadata : nil;
    _album = metadata[@"album_uri"];
    __weak SGMotionFollower *weakSelf = self;
    __block BOOL ended = NO;
    _currentTicket = SGMotionRequestAlbumSongClip(uri, canvas, SGTrackArtists(state.track, metadata), metadata[@"album_title"], state.track.trackTitle, metadata[@"album_uri"], SGMotionPixels(), ^(NSURL *file, NSString *source) {
        SGMotionFollower *follower = weakSelf;
        if (!follower || walk != follower->_walk) return;
        ended = YES;
        follower->_source = source;
        follower->_found(uri, file);
        [follower fetchAhead];
    });
    if (!ended && walk == _walk && _waiting) _waiting(uri);
}

- (void)refreshAhead {
    [self fetchAhead];
}

- (SPTPlayerTrack *)nextIn:(SPTPlayerState *)state {
    SPTPlayerTrack *next = SGPlayerUpNextIn(state);
    if (next || !_foundAhead) return next;
    // UpNext excludes repeats by URI; two distinct queue entries can still be a blend.
    id future = [state respondsToSelector:@selector(future)] ? state.future : nil;
    id first = [future isKindOfClass:NSArray.class] ? [future firstObject] : nil;
    if (![first isKindOfClass:objc_getClass("SPTPlayerTrack")]) return nil;
    NSString *a = SGTrackUID(state.track), *b = SGTrackUID(first);
    return a && b && ![a isEqual:b] && [SGURIString([first URI]) isEqual:SGURIString(state.track.URI)] ? first : nil;
}

// The next track's clip, fetched into the store once, so a skip finds it there. Paused, none is started (one under
// way for the same track finishes); playing again looks once more (playerStateDidChange).
- (void)fetchAhead {
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *track = [self nextIn:state];
    NSString *uri = SGURIString(track.URI);
    NSString *uid = _foundAhead ? SGTrackUID(track) : nil;
    BOOL allowed = _walked && uri.length && SGOptionalWorkMayRun(NO) && (!_allowFetchAhead || _allowFetchAhead());
    if (allowed && [uri isEqualToString:_ahead] && (!uid || [uid isEqual:_aheadUID])) return;
    NSUInteger generation = ++_aheadGeneration;
    [_aheadTicket cancel];
    _aheadTicket = nil;
    _ahead = nil;
    if (_prepareAhead) _prepareAhead(allowed && !state.isPaused ? track : nil);
    if (!allowed || state.isPaused) return;
    _ahead = uri;
    _aheadUID = uid;
    __weak SGMotionFollower *weakSelf = self;
    NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
    _aheadTicket = SGMotionRequestAlbumSongClip(uri, SGMotionCanvasIn(metadata), SGTrackArtists(track, metadata), metadata[@"album_title"], track.trackTitle, metadata[@"album_uri"], SGMotionPixels(),
                    ^(NSURL *file, NSString *source) {
        SGMotionFollower *follower = weakSelf;
        if (!follower || generation != follower->_aheadGeneration) return;
        if (follower->_foundAhead) follower->_foundAhead(track, file);
        if (follower->_fetchedAhead) follower->_fetchedAhead(uri, file);
        SGLog(@"motion: the next track's clip fetched ahead: %@", file ? source : @"none");
    });
    _aheadTicket.ahead = YES;
}

- (void)suspend {
    _aheadGeneration++;
    _walk++;
    [_currentTicket cancel];
    [_aheadTicket cancel];
    _currentTicket = _aheadTicket = nil;
    _ahead = nil;
    _walked = NO;
}

- (void)restart {
    [self suspend];
    _track = nil;
    SPTPlayerState *state = SGPlayerState();
    if (state) [self playerStateDidChange:state];
}

@end
