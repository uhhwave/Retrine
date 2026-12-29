#import "PartySync.h"
#import "PartyProtocol.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

static double median(NSArray<NSNumber *> *values) {
    NSArray<NSNumber *> *sorted = [values sortedArrayUsingSelector:@selector(compare:)];
    NSUInteger n = sorted.count;
    return n ? (sorted[(n - 1) / 2].doubleValue + sorted[n / 2].doubleValue) / 2 : 0;
}

@implementation SGPartyClock {
    NSMutableArray *_rtt, *_offset;
}
- (instancetype)init {
    if ((self = [super init])) {
        _rtt = [NSMutableArray array];
        _offset = [NSMutableArray array];
    }
    return self;
}
- (BOOL)calibrated { return _rtt.count != 0; }
- (double)rttMedianMs { return median(_rtt); }
- (double)serverOffsetMs { return median(_offset); }
- (void)sampleSentMs:(double)sent receivedMs:(double)received serverMs:(double)server {
    if (received < sent) return;
    const NSUInteger window = 7;
    if (_rtt.count == window) {
        [_rtt removeObjectAtIndex:0];
        [_offset removeObjectAtIndex:0];
    }
    double rtt = received - sent;
    [_rtt addObject:@(rtt)];
    [_offset addObject:@(server + rtt / 2 - received)];
}
@end

BOOL SGPartyNeedsNormalSpeed(BOOL active, double speed) {
    return active && (speed > 1.01 || speed < 0.99);
}

SGPartyStatusBadge SGPartyBadge(NSString *state) {
    if ([state isEqual:@"local_excluded"]) return SGPartyStatusBadgeLocalExcluded;
    if ([state isEqual:@"ad"]) return SGPartyStatusBadgeAd;
    if ([state isEqual:@"unavailable"]) return SGPartyStatusBadgeUnavailable;
    return SGPartyStatusBadgeNone;
}

static BOOL advert(SPTPlayerTrack *track, NSString *uri) {
    if ([uri hasPrefix:@"spotify:ad:"]) return YES;
    NSDictionary *metadata = track.metadata;
    return [@[@"ad", @"ads", @"advertisement"] containsObject:track.provider.lowercaseString]
        || [metadata[@"is_ad"] boolValue] || [metadata[@"is_advertisement"] boolValue] || [metadata[@"type"] isEqual:@"ad"];
}

static double heardMs(SPTPlayerState *state, SGPartyPositionReader position) {
    // Sing already corrects the frozen timestamp; only its running source is raw.
    double heard = state.isPaused || !state.isPlaying ? state.positionAsOfTimestamp :
        position.sourceSeconds(state) - position.leadSeconds(state);
    return fmax(0, heard) * 1000;
}

static NSString *displayText(NSString *text) {
    if (!text.length) return @"";
    uint8_t bytes[256];
    NSRange remaining;
    [text getBytes:bytes maxLength:sizeof(bytes) usedLength:NULL encoding:NSUTF8StringEncoding options:0
             range:NSMakeRange(0, text.length) remainingRange:&remaining];
    return [[[text substringToIndex:remaining.location] componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet]
            componentsJoinedByString:@""];
}

NSDictionary *SGPartyHostPlayback(SPTPlayerState *state, NSString *uri, SGPartyPositionReader position) {
    NSString *kind;
    if ([uri hasPrefix:@"spotify:local:"]) kind = @"local_excluded";
    else if (advert(state.track, uri) || (uri.length && ![uri hasPrefix:@"spotify:track:"])) kind = @"ad";
    else if (!uri.length) kind = @"idle";
    else if (!SGSpotifyValidURI(uri, @"track")) kind = @"unavailable";
    else kind = @"playable";
    BOOL playable = [kind isEqual:@"playable"];
    double speed = state.playbackSpeed;
    return @{@"trackState":kind, @"trackUri":playable ? uri : @"",
             @"trackTitle":playable ? displayText(state.track.trackTitle) : @"",
             @"artistName":playable ? displayText(state.track.artistName) : @"",
             @"positionMs":@(playable ? llround(heardMs(state, position)) : 0),
             @"durationMs":@(playable ? llround(fmax(0, state.duration) * 1000) : 0),
             @"isPlaying":playable && state.isPlaying && !state.isPaused && !state.isLoading ? @YES : @NO,
             @"playbackRate":@(playable && isfinite(speed) && speed > 0 ? speed : 1)};
}

static id<SGPlaybackCommand> play(id<SGContextPlayer> player, NSString *uri, double seconds) {
    Class cls = NSClassFromString(@"SPTPlayerTrack");
    if (![player respondsToSelector:@selector(playContext:options:)] ||
        ![cls instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)]) return nil;
    NSURL *url = [NSURL URLWithString:uri];
    SPTPlayerTrack *track = [[cls alloc] initWithURI:url albumURI:nil artistURI:nil andUID:nil];
    SPTPlayerContext *context = track ? SGTrackContext(@[track], url) : nil;
    SPTPlayOptions *options = SGTrackPlayOptions(url, nil, NO);
    if (!context || !options) return nil;
    if ([options respondsToSelector:@selector(setSeekTo:)]) options.seekTo = @(seconds);
    return [player playContext:context options:options];
}

@protocol SGPartyCommand <SGPlaybackCommand>
- (id)addCallback:(void (^)(id))callback on:(dispatch_queue_t)queue;
@end

@implementation SGPartySync {
    NSString *_target;
    BOOL _failed, _switching;
    NSUInteger _generation;
    double _nextSeekMs, _settleByMs;
}
- (void)resetForWelcome {
    _generation++;
    _target = nil;
    _switching = _failed = NO;
    _nextSeekMs = _settleByMs = 0;
    _badge = SGPartyStatusBadgeNone;
    _driftMs = nil;
}
- (void)switchCompleted:(NSUInteger)generation {
    if (generation != _generation || !_switching) return;
    // Command success may precede the player snapshot. Allow the normal seek cooldown.
    _settleByMs = _nextSeekMs;
}
- (void)switchFailed:(NSUInteger)generation {
    if (generation != _generation || !_switching) return;
    _switching = NO;
    _failed = YES;
    _badge = SGPartyStatusBadgeUnavailable;
}
- (void)follow:(NSDictionary *)playback clock:(SGPartyClock *)clock nowMs:(double)now
        player:(id<SGContextPlayer>)player state:(SPTPlayerState *)state uri:(NSString *)uri position:(SGPartyPositionReader)position {
    if (!SGPartyValidPlayback(playback)) return;
    NSString *target = playback[@"trackUri"];
    if (![_target isEqual:target]) {
        _target = target;
        _generation++;
        _switching = _failed = NO;
    }
    _driftMs = nil;
    _badge = SGPartyBadge(playback[@"trackState"]);
    BOOL arrived = [target isEqual:uri];
    if (arrived) _switching = _failed = NO;
    else if (_switching && now >= _settleByMs) [self switchFailed:_generation];
    if (advert(state.track, uri)) {
        _badge = SGPartyStatusBadgeAd;
        return;
    }
    BOOL playing = state.isPlaying && !state.isPaused;
    if (_failed) _badge = SGPartyStatusBadgeUnavailable;
    if (!target.length || _failed) {
        if (playing) [player pause:nil];
        return;
    }
    if (!player || state.isLoading || !clock.calibrated) return;
    BOOL running = [playback[@"isPlaying"] boolValue];
    double targetMs = [playback[@"positionMs"] doubleValue];
    if (running) {
        double elapsedMs = now + clock.serverOffsetMs - [playback[@"sentAtMs"] doubleValue];
        targetMs += fmax(0, elapsedMs) * [playback[@"playbackRate"] doubleValue];
    }
    double durationMs = [playback[@"durationMs"] doubleValue];
    if (durationMs > 0) targetMs = fmin(durationMs, targetMs);
    const double cooldownMs = 3000;
    if (!arrived) {
        if (_switching) return;
        _switching = YES;
        _nextSeekMs = now + cooldownMs;
        _settleByMs = _nextSeekMs + cooldownMs;
        NSUInteger generation = ++_generation;
        id<SGPartyCommand> command = (id)play(player, target, targetMs / 1000);
        if (!command) {
            [self switchFailed:generation];
            return;
        }
        __weak SGPartySync *weak = self;
        if ([command respondsToSelector:@selector(addCallback:on:)]) {
            [command addCallback:^(id value) {
                [weak switchCompleted:generation];
            } on:dispatch_get_main_queue()];
        }
        if ([command respondsToSelector:@selector(addErrorCallback:on:)]) {
            [command addErrorCallback:^(NSError *error) {
                [weak switchFailed:generation];
            } on:dispatch_get_main_queue()];
        }
        return;
    }
    if (running != playing) {
        if (running) [player resume:nil];
        else [player pause:nil];
    }
    double drift = targetMs - heardMs(state, position);
    _driftMs = @(drift);
    double distance = fabs(drift);
    if (distance <= 350 || (distance <= 1500 && now < _nextSeekMs)) return;
    // An absolute seek drops Sing's read-ahead before Spotify lands.
    double seconds = targetMs / 1000;
    double duration = state.duration > 0 ? state.duration : durationMs / 1000;
    _nextSeekMs = now + cooldownMs;
    [player seekTo:duration > 0 ? fmin(duration, seconds) : seconds];
}
@end
