#import "PartyClient.h"
#import "PartyProtocol.h"
#import "Core/SGPrefs.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Sing/Sing.h"

NSNotificationName const SGPartyDidChange = @"SGPartyDidChange";
static const double pingIntervalMs = 5000, sendSpacingMs = 250, syncIntervalMs = 2000;
static double nowMs(void) { return CACurrentMediaTime() * 1000; }

static const SGPartyPositionReader position = {SGSingSourcePosition, SGSingLeadOf};

@interface SGPartyClient () <SGPlayerStateObserver, NSURLSessionWebSocketDelegate>
@end

@implementation SGPartyClient {
    NSURL *_endpoint;
    NSURLSession *_session;
    NSURLSessionWebSocketTask *_socket;
    NSDictionary *_entry, *_credentials;
    SGPartyClock *_clock;
    SGPartySync *_sync;
    NSTimer *_timer;
    NSUInteger _seq, _retries, _burst;
    NSMutableDictionary<NSNumber *, NSNumber *> *_pings;
    double _lastSend, _lastPing, _lastResponse, _lastSync;
    BOOL _dirty;
}

+ (instancetype)shared {
    static SGPartyClient *client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ client = [SGPartyClient new]; });
    return client;
}

- (instancetype)init {
    if ((self = [super init])) {
        SGAddPlayerStateObserver(self);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserver:self selector:@selector(speedChanged:) name:SGPlayerSpeedDidChangeNotification object:nil];
        [center addObserver:self selector:@selector(terminate:) name:UIApplicationWillTerminateNotification object:nil];
        [center addObserver:self selector:@selector(terminate:) name:SGWillRestartNotification object:nil];
    }
    return self;
}

- (void)changed { [NSNotificationCenter.defaultCenter postNotificationName:SGPartyDidChange object:self]; }
- (void)speedChanged:(NSNotification *)note {
    if (!_active) return;
    _dirty = YES;
    [self changed];
}
- (BOOL)needsNormalSpeedGuidance { return SGPartyNeedsNormalSpeed(_active, SGPlayerSpeed()); }
- (void)resetSpeed { if (_active) SGPlayerEditSpeed(1); }
- (NSNumber *)rttMs { return _clock.calibrated ? @(_clock.rttMedianMs) : nil; }
- (NSNumber *)driftMs { return _sync.driftMs; }
- (SGPartyStatusBadge)badge { return _host ? SGPartyBadge(_playback[@"trackState"]) : _sync.badge; }
- (void)playerStateDidChange:(SPTPlayerState *)state { _dirty = YES; }

- (void)startWithNickname:(NSString *)nickname code:(NSString *)code limit:(NSUInteger)limit {
    if (_active) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    _endpoint = SGPartyEndpoint(nil);
    if (!_endpoint) { [self stop:@"endpoint"]; return; }
    nickname = [nickname stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!SGPartyValidNickname(nickname)) {
        [self stop:@"nickname"];
        return;
    }
    if (code) {
        code = SGPartyFormatCode(code);
        if (!SGPartyValidCode(code)) { [self stop:@"code"]; return; }
        _entry = @{@"type":@"join", @"nickname":nickname, @"code":code};
    } else {
        if (limit < 16 || limit > 32) { [self stop:@"invalid_message"]; return; }
        _entry = @{@"type":@"create", @"nickname":nickname, @"maxMembers":@(limit)};
    }
    [defaults setObject:nickname forKey:SGKeyPartyNickname];
    _errorCode = nil;
    _active = YES;
    _sync = [SGPartySync new];
    [self connect];
    [self changed];
}

- (void)connect {
    _clock = [SGPartyClock new];
    _pings = [NSMutableDictionary dictionary];
    _session = SGPartySession(self);
    _socket = [_session webSocketTaskWithURL:_endpoint];
    if (!_socket) { [self dropped]; return; }
    _socket.maximumMessageSize = SGPartyInboundBytes;
    _lastResponse = nowMs();
    [_socket resume];
    [self receive:_socket];
    _timer = [NSTimer timerWithTimeInterval:sendSpacingMs / 1000 repeats:YES block:^(NSTimer *timer) {
        [self tick];
    }];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)disconnect {
    [_timer invalidate];
    _timer = nil;
    [_session invalidateAndCancel];
    _socket = nil;
    _session = nil;
    _clock = nil;
    _connected = NO;
}

- (void)dropped {
    [self disconnect];
    if (!_credentials) { [self stop:@"connection"]; return; }
    double delay = (1 << MIN(_retries, 5U)) + arc4random_uniform(1000) / 1000.0;
    _retries++;
    _timer = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) {
        [self connect];
    }];
    [self changed];
}

- (void)stop:(NSString *)error {
    [self disconnect];
    _credentials = _entry = nil;
    _active = _host = NO;
    _errorCode = error;
    _roomCode = nil;
    _members = nil;
    _playback = nil;
    _sync = nil;
    _maxMembers = _retries = _seq = 0;
    [self changed];
}

- (NSDictionary *)authenticated:(NSString *)type {
    return @{@"type":type, @"roomToken":_credentials[@"roomToken"], @"memberToken":_credentials[@"memberToken"]};
}

- (void)terminate:(NSNotification *)note { [self leave]; }
- (void)leave {
    if (_connected) {
        NSURLSessionWebSocketTask *socket = _socket;
        NSString *text = SGPartyEncode([self authenticated:@"leave"]);
        [socket sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:text] completionHandler:^(NSError *error) {
            [socket cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
        }];
        [_session finishTasksAndInvalidate];
        _session = nil;
    }
    [self stop:nil];
}

- (void)send:(NSDictionary *)message {
    NSString *text = SGPartyEncode(message);
    if (!text) { [self stop:@"invalid_message"]; return; }
    _lastSend = nowMs();
    NSURLSessionWebSocketTask *socket = _socket;
    [socket sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:text] completionHandler:^(NSError *error) {
        if (error) dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_socket == socket) [self dropped];
        });
    }];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
     willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
             completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
}
- (void)URLSession:(NSURLSession *)session webSocketTask:(NSURLSessionWebSocketTask *)socket
        didOpenWithProtocol:(NSString *)protocol {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_socket == socket)
            [self send:self->_credentials ? [self authenticated:@"resume"] : self->_entry];
    });
}
- (void)URLSession:(NSURLSession *)session webSocketTask:(NSURLSessionWebSocketTask *)socket
        didCloseWithCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_socket == socket) [self dropped];
    });
}

- (void)receive:(NSURLSessionWebSocketTask *)socket {
    [socket receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (socket != self->_socket) return;
            if (error) { [self dropped]; return; }
            NSData *data = message.data ?: [message.string dataUsingEncoding:NSUTF8StringEncoding];
            NSDictionary *packet = SGPartyDecode(data);
            if (!packet) { [self stop:@"invalid_message"]; return; }
            [self handle:packet];
            if (socket == self->_socket) [self receive:socket];
        });
    }];
}

- (void)handle:(NSDictionary *)packet {
    NSString *type = packet[@"type"];
    if ([type isEqual:@"error"]) { [self stop:packet[@"code"]]; return; }
    if ([type isEqual:@"closed"]) { [self stop:packet[@"reason"]]; return; }
    if ([type isEqual:@"welcome"] && !_connected) {
        [_sync resetForWelcome];
        _credentials = @{@"roomToken":packet[@"roomToken"], @"memberToken":packet[@"memberToken"]};
        _entry = nil;
        _roomCode = packet[@"roomCode"];
        _maxMembers = [packet[@"maxMembers"] unsignedIntegerValue];
        _host = [packet[@"role"] isEqual:@"host"];
        _connected = _dirty = YES;
        _burst = 3;
        _retries = 0;
        _lastResponse = nowMs();
    } else if (!_connected) return;
    if ([type isEqual:@"pong"]) {
        NSNumber *sent = _pings[packet[@"seq"]];
        if (![sent isEqual:packet[@"clientTimeMs"]]) return;
        [_pings removeObjectForKey:packet[@"seq"]];
        _lastResponse = nowMs();
        [_clock sampleSentMs:sent.doubleValue receivedMs:_lastResponse serverMs:[packet[@"serverTimeMs"] doubleValue]];
        if (!_host) _dirty = YES;
    } else {
        if (packet[@"roomCode"] && ![packet[@"roomCode"] isEqual:_roomCode]) return;
        _members = packet[@"members"];
        if (packet[@"playback"]) {
            _playback = packet[@"playback"] == NSNull.null ? nil : packet[@"playback"];
            if (!_host) [self follow];
        }
    }
    [self changed];
}

- (void)follow {
    if (!_playback) return;
    SPTPlayerState *state = SGPlayerState();
    [_sync follow:_playback clock:_clock nowMs:nowMs() player:SGPlayerInstance() state:state
              uri:SGURIString(state.track.URI) position:position];
}

- (void)tick {
    double now = nowMs();
    if (now - _lastResponse >= 3 * pingIntervalMs) { [self dropped]; return; }
    if (!_connected) return;
    if (!_host && (_dirty || now - _lastSync >= syncIntervalMs)) {
        _lastSync = now;
        _dirty = NO;
        [self follow];
        [self changed];
    }
    if (now - _lastSend < sendSpacingMs) return;
    if (_burst || now - _lastPing >= pingIntervalMs) {
        if (_burst) _burst--;
        _lastPing = now;
        NSNumber *seq = @(++_seq);
        _pings[seq] = @(llround(now));
        [self send:@{@"type":@"ping", @"seq":seq, @"clientTimeMs":_pings[seq]}];
    } else if (_host && _clock.calibrated && (_dirty || now - _lastSync >= syncIntervalMs)) {
        _dirty = NO;
        _lastSync = now;
        SPTPlayerState *state = SGPlayerState();
        NSMutableDictionary *message = [[self authenticated:@"sync"] mutableCopy];
        [message addEntriesFromDictionary:SGPartyHostPlayback(state, SGURIString(state.track.URI), position)];
        message[@"sentAtMs"] = @(llround(now + _clock.serverOffsetMs));
        message[@"seq"] = @(++_seq);
        [self send:message];
    }
}
@end
