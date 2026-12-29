#import "Shared/Player/PlayerState.h"

static inline BOOL SGTransitionMatches(SPTPlayerTrack *track, NSString *uri, NSString *uid) {
    return uri && [track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")] &&
        [SGURIString(track.URI) isEqual:uri] && (!uid || [SGTrackUID(track) isEqual:uid]);
}

// SGPlayerUpNextIn excludes repeated URIs, even when the queue distinguishes them.
static inline SPTPlayerTrack *SGTransitionNext(SPTPlayerState *state) {
    id first = [state.future isKindOfClass:NSArray.class] ? state.future.firstObject : nil;
    if (![first isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return nil;
    NSString *uri = SGURIString([first URI]);
    if (!uri.length) return nil;
    if ([uri isEqual:SGURIString(state.track.URI)]) {
        NSString *from = SGTrackUID(state.track), *to = SGTrackUID(first);
        if (!from || !to || [from isEqual:to]) return nil;
    }
    return first;
}

// Lifecycle only, not a second facts API. All calls on main.
void SGAutoMixStartTransitionObserver(void);
void SGAutoMixRefreshTransition(void);
void SGAutoMixSetLocalPlan(SPTPlayerState *state, double exit, double entry, double seconds);
