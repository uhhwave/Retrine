#import "SGPlace.h"
#import "TrackPlayback.h"

@implementation SGPlace {
    NSString *_uid;
    NSNumber *_repeatingContext, *_repeatingTrack;
    NSDictionary *_modes;
}

static BOOL startsAgain(NSString *context) {
    for (NSString *kind in @[@"album", @"playlist", @"artist", @"show", @"collection", @"list"])
        if ([context hasPrefix:[NSString stringWithFormat:@"spotify:%@:", kind]]) return YES;
    return [context hasPrefix:@"spotify:user:"] && [context containsString:@":collection"];
}

+ (instancetype)placeInContext:(NSString *)context track:(NSString *)track title:(NSString *)title seconds:(double)seconds {
    SGPlace *place = [self new];
    place->_context = [context copy];
    place->_track = [track copy];
    place->_title = [title copy];
    place->_seconds = MAX(0, seconds);
    return place;
}

+ (instancetype)placeIn:(SPTPlayerState *)state {
    NSString *context = SGURIString(state.contextURI), *track = SGURIString(state.track.URI);
    if (!startsAgain(context) || !track || [track hasPrefix:@"spotify:ad:"] || ![state.track.provider isEqual:@"context"]) return nil;
    SGPlace *place = [self placeInContext:context track:track title:state.track.trackTitle seconds:state.position];
    place->_uid = [SGTrackUID(state.track) copy];
    place->_shuffled = state.options.shufflingContext;
    place->_repeatingContext = @(state.options.repeatingContext);
    place->_repeatingTrack = @(state.options.repeatingTrack);
    place->_modes = [state.options.modes copy];
    return place;
}

- (BOOL)play {
    id<SGContextPlayer> player = SGPlayer();
    Class cls = NSClassFromString(@"SPTPlayerContext");
    if (![player respondsToSelector:@selector(playContext:options:)] || ![cls respondsToSelector:@selector(contextForURI:)]) return NO;
    SPTPlayerContext *context = [cls contextForURI:[NSURL URLWithString:_context]];
    SPTPlayOptions *options = SGTrackPlayOptions([NSURL URLWithString:_track], nil, _shuffled);
    if (!context || !options) return NO;
    options.skipTo.trackUid = _uid;
    options.seekTo = @(_seconds);
    SPTPlayerOptionOverrides *overrides = options.playerOptionsOverride;
    overrides.repeatingContext = _repeatingContext;
    overrides.repeatingTrack = _repeatingTrack;
    overrides.modes = _modes;
    options.playerOptionsOverride = overrides;
    [player playContext:context options:options];
    return YES;
}
@end
