#import "../harness-fail.h"
#import "Shared/ListeningParty/PartyProtocol.h"
#import "Shared/ListeningParty/PartySync.h"
#import "Shared/WireGuard/SGWGCore.h"

static BOOL tunnel;
static BOOL tunnelReady;
static NSURLSession *proxied;
BOOL SGWGActiveThisLaunch(void) { return tunnel; }
NSURLSession *SGWGTunnelSessionWithConfiguration(NSURLSessionConfiguration *config, id<NSURLSessionDelegate> delegate) {
    if (!tunnelReady) return nil;
    proxied = [NSURLSession sessionWithConfiguration:config delegate:delegate delegateQueue:nil];
    return proxied;
}

static void transport(void) {
    HARNESS_CHECK([SGPartyEndpoint(nil).absoluteString isEqual:@"wss://party.retrine.app/ws"]);
    HARNESS_CHECK(SGPartyEndpoint(@"wss://party.retrine.app/ws"));
    for (NSString *address in @[@"wss://example.org/ws", @"wss://rootios.com/ws", @"ws://party.retrine.app/ws",
                               @"ws://127.0.0.1:8742/ws", @"ws://[::1]/ws", @"wss://party.retrine.app/other",
                               @"wss://party.retrine.app/ws?redirect=1", @"wss://party.retrine.app@example.org/ws"]) {
        HARNESS_CHECK(!SGPartyEndpoint(address));
    }
    NSURLSession *ordinary = SGPartySession(nil);
    HARNESS_CHECK(ordinary && !ordinary.configuration.URLCache && ordinary.configuration.timeoutIntervalForResource >= 3600);
    [ordinary invalidateAndCancel];
    tunnel = YES;
    HARNESS_CHECK(!SGPartySession(nil));
    tunnelReady = YES;
    NSURLSession *routed = SGPartySession(nil);
    HARNESS_CHECK(routed && routed == proxied && !routed.configuration.URLCache);
    HARNESS_CHECK(routed.configuration.timeoutIntervalForResource >= 3600);
    [proxied invalidateAndCancel];
}

static NSString *const song = @"spotify:track:aBc0123456789Zabcdefgh";
static NSDictionary *playback(void) {
    return @{@"type":@"sync", @"seq":@42, @"trackUri":song, @"trackTitle":@"Test", @"artistName":@"Artist",
             @"trackState":@"playable", @"positionMs":@10000, @"durationMs":@210000,
             @"isPlaying":@YES, @"playbackRate":@1, @"sentAtMs":@12000};
}

static void protocol(void) {
    HARNESS_CHECK([SGPartyFormatCode(@"abcd2345") isEqual:@"ABCD-2345"]);
    HARNESS_CHECK(!SGPartyValidCode(@"ABCD-2345\n"));
    HARNESS_CHECK(!SGPartyValidNickname(@"") && !SGPartyValidNickname(@"Bob\nEve"));
    HARNESS_CHECK(SGPartyValidNickname(@"유진"));
    NSMutableDictionary *sync = playback().mutableCopy;
    NSDictionary *packet = @{@"type":@"state", @"roomCode":@"ABCD-2345", @"members":@[],
                             @"serverTimeMs":@12000, @"playback":sync};
    HARNESS_CHECK(SGPartyDecode([NSJSONSerialization dataWithJSONObject:packet options:0 error:nil]));
    for (NSString *bad in @[@"spotify:track:1", @"spotify:local:A:B:C", @"spotify:ad:abc",
                            @"spotify:track:012345678901234567890!",
                            @"spotify:track:012345678901234567890한",
                            [song stringByAppendingString:@"0"], [song stringByAppendingString:@"\n"]]) {
        sync[@"trackUri"] = bad;
        HARNESS_CHECK(!SGPartyEncode(sync));
        HARNESS_CHECK(!SGPartyDecode([NSJSONSerialization dataWithJSONObject:packet options:0 error:nil]));
    }
    NSMutableDictionary *message = [@{@"type":@"error", @"code":@"room_full", @"message":@""} mutableCopy];
    NSString *empty = SGPartyEncode(message);
    message[@"message"] = [@"" stringByPaddingToLength:2048 - empty.length withString:@"x" startingAtIndex:0];
    NSData *bytes = [SGPartyEncode(message) dataUsingEncoding:NSUTF8StringEncoding];
    HARNESS_CHECK(bytes.length == 2048 && SGPartyDecode(bytes));
    message[@"message"] = [message[@"message"] stringByAppendingString:@"한"];
    HARNESS_CHECK(!SGPartyEncode(message));
    message[@"message"] = [@"" stringByPaddingToLength:16384 - empty.length withString:@"x" startingAtIndex:0];
    HARNESS_CHECK(SGPartyDecode([NSJSONSerialization dataWithJSONObject:message options:0 error:nil]));
    message[@"message"] = [message[@"message"] stringByAppendingString:@"x"];
    HARNESS_CHECK(!SGPartyDecode([NSJSONSerialization dataWithJSONObject:message options:0 error:nil]));
    HARNESS_CHECK(!SGPartyDecode([@"[]" dataUsingEncoding:NSUTF8StringEncoding]));

    NSMutableArray *members = [NSMutableArray array];
    for (unsigned i = 0; i < 32; i++) {
        [members addObject:@{@"id":[NSString stringWithFormat:@"%016x", i], @"role":i ? @"guest" : @"host",
                             @"nickname":[NSString stringWithFormat:@"Listening together %u", i]}];
    }
    NSData *roster = [NSJSONSerialization dataWithJSONObject:@{@"type":@"members", @"members":members} options:0 error:nil];
    HARNESS_CHECK(roster.length > 2048 && roster.length <= 16384);
    HARNESS_CHECK([SGPartyDecode(roster)[@"members"] isEqual:members]);
}

@implementation SPTPlayerTrack
- (instancetype)initWithURI:(NSURL *)uri albumURI:(NSURL *)album artistURI:(NSURL *)artist andUID:(NSString *)uid {
    if ((self = [super init])) _URI = uri;
    return self;
}
@end
@implementation SPTPlayerState
@end
@implementation SPTPlayerContext
+ (instancetype)contextForURI:(NSURL *)url { HARNESS_FAIL(@"expected the one-track context"); }
+ (instancetype)contextWithTracks:(NSArray *)tracks {
    HARNESS_CHECK(tracks.count == 1 && [[(SPTPlayerTrack *)tracks[0] URI] isEqual:[NSURL URLWithString:song]]);
    return [self new];
}
@end
@implementation SPTPlayerOptionOverrides
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
@implementation SPTPlayOptions
@end
@implementation SPTSkipToTrack
- (id)copyWithZone:(NSZone *)zone { return self; }
- (instancetype)initWithTrackURI:(NSURL *)uri { return [super init]; }
- (instancetype)initWithTrackIndex:(NSNumber *)index { HARNESS_FAIL(@"no index for single track"); }
@end

@interface Sample : SPTPlayerState
@property (nonatomic) double lead;
@end
@implementation Sample
@end

static double sourceSeconds(SPTPlayerState *state) { return state.position; }
static double leadSeconds(SPTPlayerState *state) { return ((Sample *)state).lead; }
static const SGPartyPositionReader position = {sourceSeconds, leadSeconds};

@interface Player : NSObject <SGPlaybackCommand>
@property (nonatomic) BOOL paused;
@property (nonatomic) double seek;
@property (nonatomic, strong) Sample *state;
@property (nonatomic, strong) SPTPlayOptions *options;
@property (nonatomic, copy) void (^completion)(id);
@property (nonatomic, copy) void (^failure)(NSError *);
@end
@implementation Player
- (void)seekTo:(double)seconds {
    _seek = seconds;
    _state.lead = 0;
    [_state setValue:@(seconds) forKey:@"position"];
    [_state setValue:@(seconds) forKey:@"positionAsOfTimestamp"];
}
- (id)pause:(id)options { _paused = YES; return nil; }
- (id)resume:(id)options { _paused = NO; return nil; }
- (id)playContext:(SPTPlayerContext *)context options:(SPTPlayOptions *)options {
    _options = options;
    return self;
}
- (id)addCallback:(void (^)(id))callback on:(dispatch_queue_t)queue {
    _completion = callback;
    return self;
}
- (id)addErrorCallback:(void (^)(NSError *))callback on:(dispatch_queue_t)queue {
    _failure = callback;
    return self;
}
@end

static Sample *fixture(void) {
    Sample *state = [Sample new];
    SPTPlayerTrack *track = [SPTPlayerTrack new];
    [track setValue:@"Private local title" forKey:@"trackTitle"];
    [track setValue:@"Private artist" forKey:@"artistName"];
    [state setValue:track forKey:@"track"];
    [state setValue:@YES forKey:@"isPlaying"];
    [state setValue:@210 forKey:@"duration"];
    return state;
}

static NSDictionary *hostFrame(Sample *state, NSString *uri, BOOL playing) {
    NSString *token = [NSUUID.UUID.UUIDString.lowercaseString stringByReplacingOccurrencesOfString:@"-" withString:@""];
    NSMutableDictionary *sync = [@{@"type":@"sync", @"roomToken":token, @"memberToken":token,
                                  @"seq":@42, @"sentAtMs":@12000} mutableCopy];
    [sync addEntriesFromDictionary:SGPartyHostPlayback(state, uri, position)];
    NSString *text = SGPartyEncode(sync);
    HARNESS_CHECK(text);
    NSDictionary *frame = [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding]
                                                          options:0 error:nil];
    HARNESS_CHECK(SGPartyValidPlayback(frame) && frame[@"isPlaying"] == (playing ? @YES : @NO));
    return frame;
}

static void host(void) {
    Sample *state = fixture();
    [state setValue:@12.5 forKey:@"position"];
    state.lead = 1.25;
    NSDictionary *local = hostFrame(state, @"spotify:local:Private", NO);
    HARNESS_CHECK([local[@"trackState"] isEqual:@"local_excluded"]);
    HARNESS_CHECK([local[@"trackUri"] isEqual:@""] && [local[@"trackTitle"] isEqual:@""] && [local[@"artistName"] isEqual:@""]);
    for (NSString *uri in @[@"spotify:episode:abc", @"spotify:ad:test"]) {
        NSDictionary *ad = hostFrame(state, uri, NO);
        HARNESS_CHECK([ad[@"trackState"] isEqual:@"ad"] && [ad[@"trackUri"] isEqual:@""]);
    }
    HARNESS_CHECK([hostFrame(state, @"spotify:track:bad", NO)[@"trackState"] isEqual:@"unavailable"]);
    HARNESS_CHECK([hostFrame(state, nil, NO)[@"trackState"] isEqual:@"idle"]);
    HARNESS_CHECK([hostFrame(state, song, YES)[@"positionMs"] isEqual:@11250]);
    [state setValue:@0.5 forKey:@"position"];
    HARNESS_CHECK([SGPartyHostPlayback(state, song, position)[@"positionMs"] isEqual:@0]);
    [state.track setValue:@"ad" forKey:@"provider"];
    HARNESS_CHECK([SGPartyHostPlayback(state, song, position)[@"trackState"] isEqual:@"ad"]);
    HARNESS_CHECK(SGPartyNeedsNormalSpeed(YES, 1.2) && SGPartyNeedsNormalSpeed(YES, 0.8));
    HARNESS_CHECK(!SGPartyNeedsNormalSpeed(YES, 1.01) && !SGPartyNeedsNormalSpeed(NO, 1.2));
}

static SGPartyClock *clockSamples(void) {
    SGPartyClock *clock = [SGPartyClock new];
    [clock sampleSentMs:0 receivedMs:60 serverMs:10030];
    [clock sampleSentMs:100 receivedMs:200 serverMs:10150];
    [clock sampleSentMs:200 receivedMs:1200 serverMs:13000];
    HARNESS_CHECK(clock.rttMedianMs == 100 && clock.serverOffsetMs == 10000);
    return clock;
}

static void drift(void) {
    SGPartyClock *clock = clockSamples();
    SGPartySync *sync = [SGPartySync new];
    Player *player = [Player new];
    Sample *state = fixture();
    state.lead = 1;
    NSMutableDictionary *frame = playback().mutableCopy;
    void (^follow)(double, double) = ^(double now, double raw) {
        [state setValue:@(raw) forKey:@"position"];
        [sync follow:frame clock:clock nowMs:now player:(id)player state:state uri:song position:position];
    };
    follow(2050, 11.4);
    HARNESS_CHECK(!player.seek && sync.driftMs.doubleValue == -350);
    follow(2050, 10.699);
    HARNESS_CHECK(player.seek == 10.05);
    player.seek = 0;
    follow(2050, 12.55);
    HARNESS_CHECK(!player.seek);
    follow(2050, 12.551);
    HARNESS_CHECK(player.seek == 10.05);
    player.seek = 0;
    follow(5050, 15.55);
    HARNESS_CHECK(player.seek == 13.05);
    frame[@"isPlaying"] = @NO;
    follow(6000, 16);
    HARNESS_CHECK(player.paused && player.seek == 10);
    [state setValue:@YES forKey:@"isPaused"];
    frame[@"isPlaying"] = @YES;
    frame[@"positionMs"] = @209000;
    follow(6050, 12);
    HARNESS_CHECK(!player.paused && player.seek == 210);
    [state setValue:@YES forKey:@"isLoading"];
    player.seek = 0;
    follow(7000, 14);
    HARNESS_CHECK(!player.seek);
}

static void seekFlushesLead(void) {
    SGPartyClock *clock = clockSamples();
    SGPartySync *sync = [SGPartySync new];
    Player *player = [Player new];
    Sample *state = player.state = fixture();
    state.lead = 2;
    [state setValue:@10 forKey:@"position"];
    [sync follow:playback() clock:clock nowMs:2000 player:(id)player state:state uri:song position:position];
    HARNESS_CHECK(player.seek == 10 && state.lead == 0 && state.position == 10);
    player.seek = 0;
    [sync follow:playback() clock:clock nowMs:2000 player:(id)player state:state uri:song position:position];
    HARNESS_CHECK(sync.driftMs && sync.driftMs.doubleValue == 0 && !player.seek);
}

static void paused(void) {
    SGPartyClock *clock = clockSamples();
    SGPartySync *sync = [SGPartySync new];
    Player *player = [Player new];
    Sample *host = fixture(), *guest = fixture();
    [host setValue:@YES forKey:@"isPaused"];
    [guest setValue:@NO forKey:@"isPlaying"];
    for (Sample *state in @[host, guest]) {
        state.lead = 1;
        [state setValue:@10 forKey:@"positionAsOfTimestamp"];
    }
    [sync follow:hostFrame(host, song, NO) clock:clock nowMs:2000 player:(id)player state:nil uri:nil position:position];
    HARNESS_CHECK(player.options.seekTo.doubleValue == 10);
    for (NSNumber *value in @[@20, @40]) {
        [host setValue:value forKey:@"position"];
        [guest setValue:@(value.doubleValue + 5) forKey:@"position"];
        NSDictionary *frame = hostFrame(host, song, NO);
        HARNESS_CHECK([frame[@"positionMs"] isEqual:@10000]);
        [sync follow:frame clock:clock nowMs:value.doubleValue * 1000 player:(id)player state:guest uri:song position:position];
        HARNESS_CHECK(sync.driftMs && sync.driftMs.doubleValue == 0 && !player.seek);
    }
}

static void interruptions(void) {
    SGPartyClock *clock = clockSamples();
    SGPartySync *sync = [SGPartySync new];
    Player *player = [Player new];
    SPTPlayerState *state = fixture();
    NSMutableDictionary *frame = playback().mutableCopy;
    void (^follow)(NSString *) = ^(NSString *uri) {
        [sync follow:frame clock:clock nowMs:2100 player:(id)player state:state uri:uri position:position];
    };
    frame[@"trackUri"] = @"";
    frame[@"trackState"] = @"local_excluded";
    frame[@"isPlaying"] = @NO;
    follow(song);
    HARNESS_CHECK(player.paused && sync.badge == SGPartyStatusBadgeLocalExcluded);
    frame[@"trackState"] = @"ad";
    follow(song);
    HARNESS_CHECK(sync.badge == SGPartyStatusBadgeAd);
    frame[@"trackState"] = @"unavailable";
    follow(song);
    HARNESS_CHECK(sync.badge == SGPartyStatusBadgeUnavailable);
    [frame addEntriesFromDictionary:playback()];
    follow(@"spotify:ad:1");
    HARNESS_CHECK(sync.badge == SGPartyStatusBadgeAd && !player.options);
    follow(nil);
    HARNESS_CHECK(player.options.seekTo.doubleValue == 10.1 && player.failure);
    player.options = nil;
    follow(nil);
    HARNESS_CHECK(!player.options && !player.seek);
    player.failure([NSError errorWithDomain:@"fixture" code:1 userInfo:nil]);
    follow(nil);
    HARNESS_CHECK(!player.options && sync.badge == SGPartyStatusBadgeUnavailable);
    [state setValue:@YES forKey:@"isPaused"];
    follow(song);
    HARNESS_CHECK(!player.paused && sync.badge == SGPartyStatusBadgeNone && sync.driftMs);
}

static void settlement(void) {
    SGPartyClock *clock = clockSamples();
    SGPartySync *sync = [SGPartySync new];
    Player *player = [Player new];
    Sample *state = fixture();
    void (^follow)(double) = ^(double now) {
        [sync follow:playback() clock:clock nowMs:now player:(id)player state:state uri:nil position:position];
    };
    follow(2000);
    HARNESS_CHECK(player.completion && player.failure);
    void (^oldFailure)(NSError *) = player.failure;
    player.options = nil;
    [sync resetForWelcome];
    follow(2100);
    HARNESS_CHECK(player.options.seekTo.doubleValue == 10.1);
    oldFailure([NSError errorWithDomain:@"old" code:1 userInfo:nil]);
    player.completion(nil);
    player.options = nil;
    follow(2200);
    HARNESS_CHECK(!player.options && !player.paused && sync.badge == SGPartyStatusBadgeNone);
    follow(5100);
    HARNESS_CHECK(player.paused && sync.badge == SGPartyStatusBadgeUnavailable);

    [sync resetForWelcome];
    HARNESS_CHECK(sync.badge == SGPartyStatusBadgeNone);
    player.paused = NO;
    follow(6000);
    HARNESS_CHECK(player.options.seekTo.doubleValue == 14);
    player.options = nil;
    follow(9000);
    HARNESS_CHECK(!player.options && !player.paused);
    follow(12000);
    HARNESS_CHECK(player.paused && sync.badge == SGPartyStatusBadgeUnavailable);
}

int main(void) {
    @autoreleasepool {
        protocol();
        transport();
        host();
        drift();
        seekFlushesLead();
        paused();
        interruptions();
        settlement();
        puts("Listening party: protocol, transport, host, drift and interruption checks passed");
    }
}
