#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRAnimatedCovers.h"
#import "Redesigned/Kit/SGRMovingCover.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/Player/PlayerEvents.h"
#import "Shared/Player/PlayerState.h"
#import "BarSwipe.h"
#import "NowPlayingBar.h"

static const NSTimeInterval kAlbumStandSeconds = 1;

@interface SGRBarMotion : NSObject <SGPlayerStateObserver>
@end

@implementation SGRBarMotion {
    NSString *_album;
    BOOL _owed, _awaitingMetadata;
    dispatch_block_t _standing;
    SGMotionTicket *_ticket;
    __weak SGRMovingCover *_cover;
}

- (void)stop {
    if (_standing) dispatch_block_cancel(_standing);
    _standing = nil;
    [_ticket cancel];
    _ticket = nil;
    [_cover leaveOver:0];
    _cover = nil;
}

- (BOOL)enabled {
    // The listener's existing local-only mode plays its own covers without fetching anything.
    return SGEnabled(SGRKeyBarMotion) && !SGFlag(SGRKeyAnimatedCoversEverywhere, NO) && SGMotionAppleMusicOn();
}

- (UIView *)host {
    SPTPlayerState *state = SGPlayerState();
    UIView *artwork = SGRNowPlayingArtworkView();
    if (state.isPaused || ![SGTrackAlbumURI(state.track) isEqual:_album] || ![self enabled] ||
        ![SGRMovingCover mayPlayIn:artwork] || SGAlbumCoverPeekRecord(_album) ||
        [SGRExtraCovers() hasOtherVideo:artwork.layer]) return nil;
    return artwork;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    SPTPlayerTrack *track = state.track;
    BOOL song = [SGURIString(track.URI) hasPrefix:@"spotify:track:"];
    NSString *album = song ? SGTrackAlbumURI(track) : nil;
    NSString *title = album.length ? track.metadata[@"album_title"] : nil;
    _awaitingMetadata = song && (!album.length || ![title isKindOfClass:NSString.class] || !title.length || !track.artistName.length);
    if (!song || _awaitingMetadata) {
        [self stop];
        return;
    }
    if (![album isEqual:_album]) {
        [self stop];
        _album = album.copy;
        _owed = YES;
    }
    if (state.isPaused) { [self stop]; return; }
    if (!_owed || _standing) return;
    if (![self enabled]) return;
    if (SGPlayerIsOpen() || SGPlayerTransitionEnds()) { _owed = NO; return; }
    NSString *artist = track.artistName;
    __weak typeof(self) weak = self;
    _standing = dispatch_block_create(0, ^{
        SGRBarMotion *motion = weak;
        if (!motion) return;
        motion->_standing = nil;
        motion->_owed = NO;
        if (![motion host]) return;
        motion->_ticket = SGMotionSmallCover(artist, title, ^(NSURL *file, BOOL answered) {
            motion->_ticket = nil;
            UIView *host = file ? [motion host] : nil;
            if (host) motion->_cover = [SGRMovingCover play:file over:host];
        });
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kAlbumStandSeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), _standing);
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (_awaitingMetadata) [self playerStateDidChange:state];
}

- (void)selectionChanged {
    if (_album && SGAlbumCoverPeekRecord(_album)) [self stop];
}
@end

static SGRBarMotion *sg_motion;

void SGRBarMotionStop(void) { [sg_motion stop]; }

__attribute__((constructor)) static void startBarMotion(void) {
    if (!SGRedesignedUI()) return;
    sg_motion = [SGRBarMotion new];
    SGAddPlayerStateObserver(sg_motion);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:sg_motion selector:@selector(selectionChanged) name:SGAlbumCoverChanged object:nil];
    for (NSString *name in @[SGPlayerTransitionNotification, UIApplicationWillResignActiveNotification])
        [center addObserver:sg_motion selector:@selector(stop) name:name object:nil];
    [center addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                   usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (![sg_motion enabled]) [sg_motion stop]; });
    }];
    for (NSString *name in @[SGRKeyBarMotion, SGRExtraCoverPreferencesChanged])
        [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if (![sg_motion enabled]) [sg_motion stop];
            else [sg_motion playerStateDidChange:SGPlayerState()];
        }];
}
