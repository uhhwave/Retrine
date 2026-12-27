#import "RadioHTTP.h"
#import "RadioDirectory.h"
#import <Network/Network.h>
#import <Security/Security.h>
#import <arpa/inet.h>
#import <netdb.h>

dispatch_queue_t SGRRadioNetworkQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("app.retrine.radio", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static BOOL publicIPv4(const uint8_t *bytes) {
    uint32_t value;
    memcpy(&value, bytes, sizeof(value));
    uint32_t ip = ntohl(value);
    static const struct { uint32_t network; unsigned prefix; } reserved[] = {
        {0x00000000,8}, {0x0a000000,8}, {0x64400000,10}, {0x7f000000,8}, {0xa9fe0000,16},
        {0xac100000,12}, {0xc0000000,24}, {0xc0000200,24}, {0xc01fc400,24}, {0xc034c100,24},
        {0xc0586300,24}, {0xc0a80000,16}, {0xc0af3000,24}, {0xc6120000,15}, {0xc6336400,24},
        {0xcb007100,24}, {0xe0000000,3}
    };
    for (NSUInteger i = 0; i < sizeof(reserved) / sizeof(reserved[0]); i++)
        if ((ip >> (32 - reserved[i].prefix)) == (reserved[i].network >> (32 - reserved[i].prefix))) return NO;
    return YES;
}

static BOOL publicAddress(const struct sockaddr *address, socklen_t length) {
    if (address->sa_family == AF_INET && length == sizeof(struct sockaddr_in))
        return publicIPv4((const uint8_t *)&((const struct sockaddr_in *)address)->sin_addr);
    if (address->sa_family != AF_INET6 || length != sizeof(struct sockaddr_in6)) return NO;
    const struct sockaddr_in6 *v6 = (const struct sockaddr_in6 *)address;
    const uint8_t *p = v6->sin6_addr.s6_addr;
    if (v6->sin6_scope_id) return NO;
    if (IN6_IS_ADDR_V4MAPPED(&v6->sin6_addr)) return publicIPv4(p + 12);
    // Only global unicast 2000::/3, excluding protocol assignments,
    // documentation, 6to4 and AS112. This also excludes NAT64 and ULA.
    if ((p[0] & 0xe0) != 0x20 || (p[0] == 0x20 && p[1] == 2) ||
        (p[0] == 0x20 && p[1] == 1 && (p[2] < 2 || (p[2] == 0x0d && p[3] == 0xb8))) ||
        (p[0] == 0x3f && p[1] == 0xff && p[2] < 0x10) ||
        !memcmp(p, "\x26\x20\x00\x4f\x80\x00", 6)) return NO;
    // ISATAP embeds an IPv4 destination in its interface identifier.
    if ((!(p[8] & ~2) && !p[9] && p[10] == 0x5e && p[11] == 0xfe) ||
        (p[10] == 0xff && p[11] == 0xff)) return publicIPv4(p + 12);
    return YES;
}

static NSData *resolve(NSString *host, NSString *port) {
    struct addrinfo hints = {.ai_flags = AI_NUMERICSERV, .ai_socktype = SOCK_STREAM, .ai_protocol = IPPROTO_TCP};
    struct addrinfo *results = NULL;
    if (getaddrinfo(host.UTF8String, port.UTF8String, &hints, &results)) return nil;
    NSData *address = nil;
    for (struct addrinfo *it = results; it; it = it->ai_next) {
        if (!publicAddress(it->ai_addr, it->ai_addrlen)) continue;
        address = [NSData dataWithBytes:it->ai_addr length:it->ai_addrlen];
        break;
    }
    freeaddrinfo(results);
    return address;
}

static nw_connection_t dial(NSData *address, NSString *host) {
    nw_endpoint_t endpoint = nw_endpoint_create_address(address.bytes);
    nw_parameters_t parameters = nw_parameters_create_secure_tcp(^(nw_protocol_options_t tls) {
        sec_protocol_options_t options = nw_tls_copy_sec_protocol_options(tls);
        sec_protocol_options_set_tls_server_name(options, host.UTF8String);
        sec_protocol_options_add_tls_application_protocol(options, "http/1.1");
    }, NW_PARAMETERS_DEFAULT_CONFIGURATION);
    return endpoint && parameters ? nw_connection_create(endpoint, parameters) : nil;
}

static BOOL number(NSString *text, int base, uint64_t *result) {
    const char *start = text.UTF8String;
    if (!start || !isxdigit((unsigned char)*start)) return NO;
    errno = 0;
    char *end = NULL;
    unsigned long long value = strtoull(start, &end, base);
    if (errno || *end || value > LLONG_MAX) return NO;
    *result = value;
    return YES;
}

@implementation SGRRadioHTTP {
    nw_connection_t _connection;
    dispatch_source_t _deadline;
    NSURL *_url;
    NSString *_range;
    NSMutableData *_pending;
    NSUInteger _redirects;
    BOOL _media, _headers, _chunked, _chunkEnd, _eof;
    uint64_t _remaining;
}

- (void)cancel {
    if (_connection) nw_connection_force_cancel(_connection);
    _connection = nil;
    if (_deadline) dispatch_source_cancel(_deadline);
    _deadline = nil;
    _response = nil;
    _body = nil;
    _done = nil;
}

- (void)finish:(BOOL)success {
    __attribute__((objc_precise_lifetime)) typeof(_done) done = _done;
    [self cancel];
    if (done) done(success);
}

- (void)armDeadline {
    const int64_t seconds = _media ? 20 : 8;
    dispatch_source_set_timer(_deadline, dispatch_time(DISPATCH_TIME_NOW, seconds * NSEC_PER_SEC), DISPATCH_TIME_FOREVER, 0);
}

- (void)start:(NSURL *)url media:(BOOL)media range:(NSString *)range {
    _media = media;
    _range = range;
    _deadline = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, SGRRadioNetworkQueue());
    dispatch_source_set_event_handler(_deadline, ^{ [self finish:NO]; });
    [self armDeadline];
    dispatch_resume(_deadline);
    [self connect:url];
}

- (void)connect:(NSURL *)url {
    _url = SGRRadioPublicURL(url.absoluteString);
    if (!_url) { [self finish:NO]; return; }
    NSURLComponents *parts = [NSURLComponents componentsWithURL:_url resolvingAgainstBaseURL:NO];
    NSString *host = parts.host, *port = parts.port.stringValue ?: @"443";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSData *address = resolve(host, port);
        dispatch_async(SGRRadioNetworkQueue(), ^{
            if (!self->_done) return;
            nw_connection_t connection = address ? dial(address, host) : nil;
            if (!connection) { [self finish:NO]; return; }
            self->_connection = connection;
            self->_pending = [NSMutableData data];
            self->_eof = NO;
            NSString *authority = [port isEqual:@"443"] ? host : [NSString stringWithFormat:@"%@:%@", host, port];
            NSString *path = parts.percentEncodedPath.length ? parts.percentEncodedPath : @"/";
            if (parts.percentEncodedQuery) path = [path stringByAppendingFormat:@"?%@", parts.percentEncodedQuery];
            NSMutableString *header = [NSMutableString stringWithFormat:@"GET %@ HTTP/1.1\r\nHost: %@\r\n"
                "User-Agent: Retrine/1.0 (iOS; Live Radio)\r\nAccept-Encoding: identity\r\nConnection: close\r\n", path, authority];
            if (self->_media) [header appendString:@"Icy-MetaData: 1\r\n"];
            if (self->_range) [header appendFormat:@"Range: %@\r\n", self->_range];
            [header appendString:@"\r\n"];
            NSData *wire = [header dataUsingEncoding:NSUTF8StringEncoding];
            nw_connection_set_queue(connection, SGRRadioNetworkQueue());
            nw_connection_start(connection);
            dispatch_data_t data = dispatch_data_create(wire.bytes, wire.length, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
            nw_connection_send(connection, data, NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT, true, ^(nw_error_t error) {
                if (connection != self->_connection) return;
                if (error) [self finish:NO];
                else [self read];
            });
        });
    });
}

- (void)read {
    if (_eof) { [self finish:_headers && !_chunked && _remaining == UINT64_MAX]; return; }
    nw_connection_t connection = _connection;
    if (_media) [self armDeadline];
    nw_connection_receive(connection, 1, 32768, ^(dispatch_data_t data, nw_content_context_t context, bool complete, nw_error_t error) {
        if (connection != self->_connection) return;
        if (error) { [self finish:NO]; return; }
        if (data) [self->_pending appendData:(NSData *)data];
        self->_eof = complete;
        [self pump];
    });
}

- (void)header:(NSString *)text {
    NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\r\n"];
    NSArray *status = [lines.firstObject componentsSeparatedByString:@" "];
    if (status.count < 2 || ![@[@"HTTP/1.1", @"HTTP/1.0", @"ICY"] containsObject:status[0]]) { [self finish:NO]; return; }
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *line = lines[i];
        NSRange colon = [line rangeOfString:@":"];
        if (!colon.length || !colon.location || [line rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].length) {
            [self finish:NO]; return;
        }
        NSString *key = [line substringToIndex:colon.location].lowercaseString;
        if (fields[key] && [@[@"content-length", @"transfer-encoding", @"location"] containsObject:key]) { [self finish:NO]; return; }
        fields[key] = [[line substringFromIndex:NSMaxRange(colon)] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    }
    NSInteger code = [status[1] integerValue];
    const NSUInteger maxRedirects = 5;
    if (_media && [@[@301,@302,@303,@307,@308] containsObject:@(code)] && [fields[@"location"] length] && _redirects < maxRedirects) {
        _redirects++;
        nw_connection_cancel(_connection);
        _connection = nil;
        [self connect:[NSURL URLWithString:fields[@"location"] relativeToURL:_url].absoluteURL];
        return;
    }
    NSString *encoding = [fields[@"content-encoding"] lowercaseString];
    NSString *transfer = [fields[@"transfer-encoding"] lowercaseString];
    NSString *length = fields[@"content-length"];
    _chunked = [transfer isEqual:@"chunked"];
    _remaining = _chunked ? 0 : UINT64_MAX;
    if ((code != 200 && !(code == 206 && _range && fields[@"content-range"])) ||
        (encoding && ![encoding isEqual:@"identity"]) || (transfer && (!_chunked || length)) ||
        (length && !number(length, 10, &_remaining))) { [self finish:NO]; return; }
    _headers = YES;
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:_url statusCode:code HTTPVersion:@"HTTP/1.1" headerFields:fields];
    __attribute__((objc_precise_lifetime)) typeof(_response) respond = _response;
    if (respond) respond(response, ^{ [self pump]; });
    else [self pump];
}

- (void)pump {
    if (!_done) return;
    if (!_headers || (_chunked && !_remaining)) {
        NSString *delimiter = _headers ? @"\r\n" : @"\r\n\r\n";
        NSRange end = [_pending rangeOfData:[delimiter dataUsingEncoding:NSASCIIStringEncoding] options:0 range:NSMakeRange(0, _pending.length)];
        const NSUInteger maxHeaderBytes = 32768;
        if ((end.length ? end.location : _pending.length) > maxHeaderBytes) { [self finish:NO]; return; }
        if (!end.length) { [self read]; return; }
        NSString *line = [[NSString alloc] initWithBytes:_pending.bytes length:end.location encoding:NSISOLatin1StringEncoding];
        [_pending replaceBytesInRange:NSMakeRange(0, NSMaxRange(end)) withBytes:NULL length:0];
        if (!_headers) { [self header:line]; return; }
        if (_chunkEnd) {
            if (line.length) { [self finish:NO]; return; }
            _chunkEnd = NO;
            [self pump];
            return;
        }
        if (!number([line componentsSeparatedByString:@";"].firstObject, 16, &_remaining)) { [self finish:NO]; return; }
        _chunkEnd = YES;
    }
    if (!_remaining) { [self finish:YES]; return; }
    if (!_pending.length) { [self read]; return; }
    NSRange bytes = NSMakeRange(0, MIN(_pending.length, _remaining));
    NSData *data = [_pending subdataWithRange:bytes];
    [_pending replaceBytesInRange:bytes withBytes:NULL length:0];
    if (_remaining != UINT64_MAX) _remaining -= bytes.length;
    __attribute__((objc_precise_lifetime)) typeof(_body) body = _body;
    body(data, ^{ dispatch_async(SGRRadioNetworkQueue(), ^{ [self pump]; }); });
}
@end
