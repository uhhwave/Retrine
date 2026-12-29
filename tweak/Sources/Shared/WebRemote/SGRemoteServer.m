#import "SGRemoteServer.h"
#import "SGRemoteHTTP.h"
#import <arpa/inet.h>
#import <fcntl.h>
#import <ifaddrs.h>
#import <net/if.h>
#import <sys/socket.h>
#import <unistd.h>

static const NSUInteger maxClients = 8, maxStreams = 4, maxPendingBytes = 2 * 1024 * 1024;
static const uint64_t timeout = 8 * NSEC_PER_SEC, heartbeat = 15 * NSEC_PER_SEC;
static dispatch_queue_t io;
static dispatch_group_t listenerClosed;

static NSString *ipString(struct sockaddr_in *addr) {
    char text[INET_ADDRSTRLEN];
    return inet_ntop(AF_INET, &addr->sin_addr, text, sizeof(text)) ? @(text) : nil;
}

static NSString *lanAddress(unsigned *index) {
#if SG_REMOTE_LOOPBACK
    *index = if_nametoindex("lo0");
    return @"127.0.0.1";
#else
    struct ifaddrs *list = NULL;
    if (getifaddrs(&list)) return nil;
    NSString *selected = nil;
    for (struct ifaddrs *i = list; i; i = i->ifa_next) {
        unsigned required = IFF_UP | IFF_RUNNING;
        if ((i->ifa_flags & required) != required || !i->ifa_addr || i->ifa_addr->sa_family != AF_INET) continue;
        NSString *ip = ipString((struct sockaddr_in *)i->ifa_addr);
        if (!SGRemoteInterface(@(i->ifa_name), ip)) continue;
        *index = if_nametoindex(i->ifa_name);
        if (*index) { selected = ip; break; }
    }
    freeifaddrs(list);
    return selected;
#endif
}

static BOOL configure(int fd) {
    int one = 1;
    return !fcntl(fd, F_SETFL, O_NONBLOCK) && !fcntl(fd, F_SETFD, FD_CLOEXEC) &&
        !setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
}

@interface SGRemoteClient : NSObject
@property (nonatomic) int fd;
@property (nonatomic) NSString *peer;
@property (nonatomic) dispatch_source_t reader, writer, deadline;
@property (nonatomic) dispatch_group_t detached;
@property (nonatomic) SGRemoteRequest *request;
@property (nonatomic) NSMutableData *input, *output;
@property (nonatomic) BOOL stream;
@end
@implementation SGRemoteClient
@end

@interface SGRemoteRun : NSObject
@property (atomic) BOOL stopped;
@property (nonatomic) SGRemoteState state;
@property (nonatomic) SGRemoteControl control;
@property (nonatomic) SGRemoteViewers viewers;
@property (nonatomic) BOOL viewing;
@property (nonatomic) NSURL *resources;
@property (nonatomic) SGRemoteAuth *auth;
@property (nonatomic) NSString *ip, *host;
@property (nonatomic) dispatch_source_t listener, timer;
@property (nonatomic) NSMutableSet<SGRemoteClient *> *clients;
@property (nonatomic) BOOL publishing, dirty;
- (NSArray<SGRemoteClient *> *)streams;
@end

@implementation SGRemoteRun

- (void)drop:(SGRemoteClient *)client {
    if (![_clients containsObject:client]) return;
    [_clients removeObject:client];
    if (client.stream && !self.streams.count) [self setHeartbeat:NO];
    int fd = client.fd;
    shutdown(fd, SHUT_RDWR);
    dispatch_source_cancel(client.reader);
    if (client.writer) dispatch_source_cancel(client.writer);
    dispatch_source_cancel(client.deadline);
    dispatch_group_notify(client.detached, io, ^{ close(fd); });
}

- (void)stop {
    self.stopped = YES;
    if (_viewing) _viewers(NO);
    dispatch_async(io, ^{
        if (self.listener) {
            shutdown((int)dispatch_source_get_handle(self.listener), SHUT_RDWR);
            dispatch_source_cancel(self.listener);
            self.listener = nil;
        }
        for (SGRemoteClient *client in self.clients.allObjects) [self drop:client];
        self.auth = nil;
    });
}

- (dispatch_source_t)source:(dispatch_source_type_t)type client:(SGRemoteClient *)client event:(dispatch_block_t)event {
    dispatch_source_t source = dispatch_source_create(type, client.fd, 0, io);
    dispatch_group_t group = client.detached;
    dispatch_group_enter(group);
    dispatch_source_set_cancel_handler(source, ^{ dispatch_group_leave(group); });
    dispatch_source_set_event_handler(source, ^{
        if (!self.stopped && [self.clients containsObject:client]) event();
    });
    dispatch_resume(source);
    return source;
}

- (void)flush:(SGRemoteClient *)client {
    NSMutableData *data = client.output;
    while (data.length) {
        ssize_t n = send(client.fd, data.bytes, data.length, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && errno == EAGAIN) {
            if (!client.writer) {
                client.writer = [self source:DISPATCH_SOURCE_TYPE_WRITE client:client event:^{ [self flush:client]; }];
            }
            return;
        }
        if (n <= 0) { [self drop:client]; return; }
        [data replaceBytesInRange:NSMakeRange(0, n) withBytes:NULL length:0];
    }
    if (!client.stream) { [self drop:client]; return; }
    if (client.writer) {
        dispatch_source_cancel(client.writer);
        client.writer = nil;
    }
    dispatch_source_set_timer(client.deadline, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
}

- (void)send:(NSData *)data to:(SGRemoteClient *)client {
    if (!data || data.length + client.output.length > maxPendingBytes) { [self drop:client]; return; }
    if (!client.output.length)
        dispatch_source_set_timer(client.deadline, dispatch_time(DISPATCH_TIME_NOW, timeout), DISPATCH_TIME_FOREVER, 0);
    [client.output appendData:data];
    [self flush:client];
}

- (void)reply:(NSInteger)code to:(SGRemoteClient *)client {
    NSString *headers = code == 429 ? @"Retry-After: 60\r\n" : nil;
    [self send:SGRemoteResponse(code, nil, headers, nil) to:client];
}

- (NSArray<SGRemoteClient *> *)streams {
    NSMutableArray *active = [NSMutableArray array];
    for (SGRemoteClient *client in _clients) if (client.stream) [active addObject:client];
    return active;
}

- (void)setHeartbeat:(BOOL)active {
    if (active) {
        _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, io);
        dispatch_source_set_timer(_timer, dispatch_time(DISPATCH_TIME_NOW, heartbeat), heartbeat, NSEC_PER_SEC);
        dispatch_source_set_event_handler(_timer, ^{
            for (SGRemoteClient *client in self.streams)
                [self send:[@": heartbeat\n\n" dataUsingEncoding:NSUTF8StringEncoding] to:client];
        });
        dispatch_resume(_timer);
    } else {
        dispatch_source_cancel(_timer);
        _timer = nil;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.stopped) return;
        self.viewing = active;
        self.viewers(active);
    });
}

- (NSData *)encode:(NSDictionary *)state {
    NSMutableDictionary *payload = [state mutableCopy];
    payload[@"requiresPasscode"] = @(_auth.required);
    return SGRemoteJSON(payload);
}

- (void)publish {
    if (self.stopped || !self.streams.count) return;
    if (_publishing) { _dirty = YES; return; }
    _publishing = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.stopped) return;
        NSDictionary *state = self.state();
        dispatch_async(io, ^{
            if (self.stopped) return;
            NSData *event = SGRemoteEvent([self encode:state]);
            for (SGRemoteClient *client in self.streams) [self send:event to:client];
            self.publishing = NO;
            if (self.dirty) { self.dirty = NO; [self publish]; }
        });
    });
}

- (void)handle:(SGRemoteClient *)client {
    SGRemoteRequest *request = client.request;
    NSString *path = request.path;
    NSDictionary *types = @{@"/":@"text/html; charset=utf-8", @"/app.js":@"text/javascript; charset=utf-8",
                            @"/app.css":@"text/css; charset=utf-8"};
    if (types[path]) {
        NSString *name = [path isEqual:@"/"] ? @"index.html" : path.lastPathComponent;
        NSData *content = [NSData dataWithContentsOfURL:[_resources URLByAppendingPathComponent:name]];
        if (content) [self send:SGRemoteResponse(200, types[path], nil, content) to:client];
        else [self reply:404 to:client];
        return;
    }
    NSInteger code = [_auth authorize:request peer:client.peer];
    if (code != 200) { [self reply:code to:client]; return; }
    if ([path isEqual:@"/api/auth"] || [path isEqual:@"/api/logout"]) {
        BOOL login = [path isEqual:@"/api/auth"];
        NSString *token = login ? [_auth issue] : @"";
        if (!token) { [self reply:500 to:client]; return; }
        if (!login) [_auth revoke:request.bearer ?: request.cookie];
        for (SGRemoteClient *stream in self.streams)
            if ([_auth authorize:stream.request peer:stream.peer] != 200) [self drop:stream];
        NSString *header = [NSString stringWithFormat:@"Set-Cookie: retrine_remote_session=%@; HttpOnly; SameSite=Strict; Path=/%@\r\n",
                            token, login ? @"" : @"; Max-Age=0"];
        [self send:SGRemoteResponse(204, nil, header, nil) to:client];
        return;
    }
    if ([path isEqual:@"/api/events"]) {
        if (self.streams.count >= maxStreams) { [self reply:503 to:client]; return; }
        client.stream = YES;
        if (!_timer) [self setHeartbeat:YES];
        [self send:SGRemoteResponse(200, @"text/event-stream", nil, nil) to:client];
        [self publish];
        return;
    }
    BOOL control = [path isEqual:@"/api/control"], artwork = [path isEqual:@"/api/artwork"];
    if (!control && !artwork && ![path isEqual:@"/api/state"]) { [self reply:404 to:client]; return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.stopped) return;
        BOOL accepted = !control || self.control(request.body);
        NSDictionary *state = control ? nil : self.state();
        dispatch_async(io, ^{
            if (self.stopped || ![self.clients containsObject:client]) return;
            if (control) {
                [self reply:accepted ? 204 : 409 to:client];
                if (accepted) [self publish];
            } else if (artwork) {
                NSString *url = SGRemoteArtwork([NSURL URLWithString:state[@"track"][@"artwork"]]);
                if (!url.length) { [self reply:404 to:client]; return; }
                [self send:SGRemoteResponse(302, nil, [NSString stringWithFormat:@"Location: %@\r\n", url], nil) to:client];
            } else {
                NSData *json = [self encode:state];
                [self send:SGRemoteResponse(json ? 200 : 500, nil, nil, json) to:client];
            }
        });
    });
}

- (void)read:(SGRemoteClient *)client {
    uint8_t bytes[4096];
    ssize_t n = recv(client.fd, bytes, sizeof(bytes), 0);
    if (n < 0 && (errno == EAGAIN || errno == EINTR)) return;
    if (n <= 0 || !client.input) { [self drop:client]; return; }
    [client.input appendBytes:bytes length:n];
    NSInteger status = [client.request parse:client.input host:_host];
    if (!status) return;
    client.input = nil;
    if (status == 200) [self handle:client];
    else [self reply:status to:client];
}

- (void)accept {
    struct sockaddr_in addr;
    socklen_t size = sizeof(addr);
    int fd = accept((int)dispatch_source_get_handle(_listener), (struct sockaddr *)&addr, &size);
    if (fd < 0) return;
    NSString *peer = ipString(&addr);
    if (!SGRemotePeer(_ip, peer) || _clients.count >= maxClients || !configure(fd)) { close(fd); return; }
    SGRemoteClient *client = [SGRemoteClient new];
    client.fd = fd;
    client.peer = peer;
    client.detached = dispatch_group_create();
    client.input = [NSMutableData data];
    client.output = [NSMutableData data];
    client.request = [SGRemoteRequest new];
    [_clients addObject:client];
    client.reader = [self source:DISPATCH_SOURCE_TYPE_READ client:client event:^{ [self read:client]; }];
    client.deadline = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, io);
    dispatch_source_set_timer(client.deadline, dispatch_time(DISPATCH_TIME_NOW, timeout), DISPATCH_TIME_FOREVER, 0);
    dispatch_source_set_event_handler(client.deadline, ^{ [self drop:client]; });
    dispatch_resume(client.deadline);
}

- (int)listen:(uint16_t)port {
    unsigned index = 0;
    _ip = lanAddress(&index);
    if (!_ip || !index) return ENETDOWN;
    struct sockaddr_in address = {.sin_len = sizeof(address), .sin_family = AF_INET, .sin_port = htons(port)};
    if (inet_pton(AF_INET, _ip.UTF8String, &address.sin_addr) != 1) return EINVAL;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return errno;
    socklen_t size = sizeof(address);
    int one = 1;
    if (!configure(fd) || setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one)) ||
        setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, sizeof(index)) ||
        bind(fd, (struct sockaddr *)&address, size) || listen(fd, maxClients) ||
        getsockname(fd, (struct sockaddr *)&address, &size)) {
        int error = errno;
        close(fd);
        return error;
    }
    _host = [NSString stringWithFormat:@"%@:%u", _ip, ntohs(address.sin_port)];
    _clients = [NSMutableSet set];
    _listener = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, fd, 0, io);
    dispatch_source_set_event_handler(_listener, ^{ if (!self.stopped) [self accept]; });
    dispatch_group_enter(listenerClosed);
    dispatch_source_set_cancel_handler(_listener, ^{ close(fd); dispatch_group_leave(listenerClosed); });
    dispatch_resume(_listener);
    return 0;
}
@end

@implementation SGRemoteServer {
    SGRemoteRun *_run;
    NSURL *_resources;
    SGRemoteState _state;
    SGRemoteControl _control;
    SGRemoteViewers _viewers;
}

- (instancetype)initWithResources:(NSURL *)resources state:(SGRemoteState)state control:(SGRemoteControl)control
                          viewers:(SGRemoteViewers)viewers {
    if ((self = [super init])) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            io = dispatch_queue_create("app.retrine.webremote", DISPATCH_QUEUE_SERIAL_WITH_AUTORELEASE_POOL);
            listenerClosed = dispatch_group_create();
        });
        _resources = resources;
        _state = [state copy];
        _control = [control copy];
        _viewers = [viewers copy];
    }
    return self;
}

- (void)start:(uint16_t)port passcode:(NSString *)passcode status:(SGRemoteStatus)status {
    [self stop];
    SGRemoteRun *run = _run = [SGRemoteRun new];
    run.resources = _resources;
    run.state = _state;
    run.control = _control;
    run.viewers = _viewers;
    run.auth = [[SGRemoteAuth alloc] initWithPasscode:passcode];
    dispatch_async(io, ^{
        dispatch_group_notify(listenerClosed, io, ^{
            if (run.stopped) return;
            int error = [run listen:port];
            NSString *url = error ? nil : [@"http://" stringByAppendingString:run.host];
            dispatch_async(dispatch_get_main_queue(), ^{ if (!run.stopped) status(url, error); });
        });
    });
}

- (void)stateChanged {
    SGRemoteRun *run = _run;
    if (run) dispatch_async(io, ^{ [run publish]; });
}

- (void)stop { [_run stop]; _run = nil; }
- (void)dealloc { [_run stop]; }
@end
