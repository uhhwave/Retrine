#import "SGRemoteHTTP.h"
#import <arpa/inet.h>
#import <Security/Security.h>

static BOOL privateIP(NSString *address) {
    struct in_addr ip;
    if (!address || inet_pton(AF_INET, address.UTF8String, &ip) != 1) return NO;
    uint32_t value = ntohl(ip.s_addr);
    return value >> 24 == 10 || value >> 20 == 0xac1 || value >> 16 == 0xc0a8;
}

BOOL SGRemoteInterface(NSString *name, NSString *address) {
    return [name hasPrefix:@"en"] && privateIP(address);
}

BOOL SGRemotePeer(NSString *bound, NSString *address) {
    return [bound isEqual:@"127.0.0.1"] ? [address isEqual:bound] : privateIP(bound) && privateIP(address);
}

NSString *SGRemoteRandom(NSUInteger bytes) {
    NSMutableData *data = [NSMutableData dataWithLength:bytes];
    if (SecRandomCopyBytes(kSecRandomDefault, bytes, data.mutableBytes) != errSecSuccess) return nil;
    return [[[data base64EncodedStringWithOptions:0] stringByReplacingOccurrencesOfString:@"+" withString:@"-"]
            stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
}

BOOL SGRemoteEqual(NSString *candidate, NSString *expected) {
    NSData *a = [candidate dataUsingEncoding:NSUTF8StringEncoding];
    NSData *b = [expected dataUsingEncoding:NSUTF8StringEncoding];
    const uint8_t *left = a.bytes, *right = b.bytes;
    NSUInteger length = a.length, count = b.length;
    volatile NSUInteger difference = length ^ count;
    for (NSUInteger i = 0; i < count; i++) difference |= right[i] ^ (i < length ? left[i] : 0);
    return difference == 0 && count != 0;
}

static NSArray<NSString *> *imageHosts(void) {
    return @[@"i.scdn.co", @"mosaic.scdn.co", @"image-cdn-ak.spotifycdn.com", @"image-cdn-fa.spotifycdn.com"];
}

NSString *SGRemoteArtwork(NSURL *url) {
    if (![url.scheme isEqual:@"https"] || url.user || url.password || url.port || ![imageHosts() containsObject:url.host]) return @"";
    return url.absoluteString;
}

NSData *SGRemoteJSON(id object) {
    return [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
}

static NSData *utf8(NSString *value) {
    return [value dataUsingEncoding:NSUTF8StringEncoding];
}

NSData *SGRemoteEvent(NSData *json) {
    // The event name is fixed. Compact JSON escapes newlines inside strings.
    if (!json || [json rangeOfData:utf8(@"\r") options:0 range:NSMakeRange(0, json.length)].location != NSNotFound ||
        [json rangeOfData:utf8(@"\n") options:0 range:NSMakeRange(0, json.length)].location != NSNotFound) return nil;
    NSMutableData *event = [utf8(@"event: state\ndata: ") mutableCopy];
    [event appendData:json];
    [event appendData:utf8(@"\n\n")];
    return event;
}

NSData *SGRemoteResponse(NSInteger status, NSString *type, NSString *headers, NSData *body) {
    NSDictionary *reasons = @{@200:@"OK", @204:@"No Content", @302:@"Found", @400:@"Bad Request",
        @401:@"Unauthorized", @403:@"Forbidden", @404:@"Not Found", @405:@"Method Not Allowed",
        @409:@"Conflict", @413:@"Payload Too Large", @415:@"Unsupported Media Type", @429:@"Too Many Requests",
        @431:@"Request Header Fields Too Large", @500:@"Internal Server Error", @503:@"Service Unavailable"};
    BOOL stream = [type isEqual:@"text/event-stream"];
    NSMutableString *head = [NSMutableString stringWithFormat:
        @"HTTP/1.1 %ld %@\r\nConnection: %@\r\nContent-Type: %@\r\nCache-Control: no-store\r\n"
        "X-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\nReferrer-Policy: no-referrer\r\n"
        "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' https://%@; "
        "connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'\r\n",
        (long)status, reasons[@(status)], stream ? @"keep-alive" : @"close", type ?: @"application/json",
        [imageHosts() componentsJoinedByString:@" https://"]];
    if (!stream && status != 204) [head appendFormat:@"Content-Length: %lu\r\n", (unsigned long)body.length];
    if (headers) [head appendString:headers];
    [head appendString:@"\r\n"];
    NSMutableData *result = [utf8(head) mutableCopy];
    if (body) [result appendData:body];
    return result;
}

static const NSUInteger headerLimit = 8192, bodyLimit = 4096;
static NSString *const cookieName = @"retrine_remote_session=";

@implementation SGRemoteRequest {
    NSUInteger _headerLength, _bodyLength;
}

- (NSInteger)parseHeaders:(NSString *)head host:(NSString *)host {
    NSArray *lines = [head componentsSeparatedByString:@"\r\n"];
    NSArray *route = [lines.firstObject componentsSeparatedByString:@" "];
    if (route.count != 3 || ![route.lastObject isEqual:@"HTTP/1.1"]) return 400;
    _path = route[1];
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    NSCharacterSet *space = [NSCharacterSet characterSetWithCharactersInString:@" \t"];
    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyz0123456789!#$%&'*+-.^_`|~"] invertedSet];
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *line = lines[i];
        NSRange colon = [line rangeOfString:@":"];
        if (!colon.length || !colon.location) return 403;
        NSString *name = [[line substringToIndex:colon.location] lowercaseString];
        NSString *value = [[line substringFromIndex:NSMaxRange(colon)] stringByTrimmingCharactersInSet:space];
        if ([name rangeOfCharacterFromSet:invalid].length || fields[name] ||
            [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].length) return 403;
        fields[name] = value;
    }
    NSString *authority = fields[@"host"];
    if (![authority isEqual:host] && !([host hasPrefix:@"127.0.0.1:"] &&
        [authority isEqual:[host stringByReplacingOccurrencesOfString:@"127.0.0.1" withString:@"localhost"]])) return 403;
    if (fields[@"origin"] && ![fields[@"origin"] isEqual:[@"http://" stringByAppendingString:host]]) return 403;
    if (fields[@"sec-fetch-site"] && ![fields[@"sec-fetch-site"] isEqual:@"same-origin"] &&
        !([_path isEqual:@"/"] && [fields[@"sec-fetch-site"] isEqual:@"none"])) return 403;
    if (fields[@"transfer-encoding"]) return 400;
    NSString *length = fields[@"content-length"];
    if (length && (!length.length || [length rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].length)) return 400;
    if (length.longLongValue > bodyLimit) return 413;
    _bodyLength = length.integerValue;
    BOOL mutation = [@[@"/api/auth", @"/api/control", @"/api/logout"] containsObject:_path];
    if (![route.firstObject isEqual:(mutation ? @"POST" : @"GET")]) return 405;
    if (mutation) {
        if (![fields[@"x-retrine-remote"] isEqual:@"1"]) return 403;
        if (![[fields[@"content-type"] lowercaseString] isEqual:@"application/json"]) return 415;
        if (!_bodyLength) return 400;
    } else if (_bodyLength) return 400;
    NSString *authorization = fields[@"authorization"];
    if ([authorization hasPrefix:@"Bearer "]) _bearer = [authorization substringFromIndex:@"Bearer ".length];
    for (NSString *pair in [fields[@"cookie"] componentsSeparatedByString:@";"]) {
        NSString *entry = [pair stringByTrimmingCharactersInSet:space];
        if ([entry hasPrefix:cookieName]) _cookie = [entry substringFromIndex:cookieName.length];
    }
    return 200;
}

- (NSInteger)parse:(NSData *)data host:(NSString *)host {
    if (!_headerLength) {
        NSRange end = [data rangeOfData:utf8(@"\r\n\r\n") options:0 range:NSMakeRange(0, MIN(data.length, headerLimit))];
        if (!end.length) return data.length >= headerLimit ? 431 : 0;
        _headerLength = NSMaxRange(end);
        NSString *head = [[NSString alloc] initWithBytes:data.bytes length:end.location encoding:NSUTF8StringEncoding];
        NSInteger status = [self parseHeaders:head host:host];
        if (status != 200) return status;
    }
    if (data.length < _headerLength + _bodyLength) return 0;
    if (data.length != _headerLength + _bodyLength) return 400;
    if (_bodyLength) {
        _body = [NSJSONSerialization JSONObjectWithData:[data subdataWithRange:NSMakeRange(_headerLength, _bodyLength)] options:0 error:nil];
        if (![_body isKindOfClass:NSDictionary.class]) return 400;
    }
    return 200;
}
@end

static const NSUInteger maxFailures = 5, maxPeers = 128, maxSessions = 16;
static const NSTimeInterval windowSeconds = 60;

@implementation SGRemoteAuth {
    NSString *_passcode;
    NSMutableOrderedSet<NSString *> *_sessions;
    NSMutableDictionary<NSString *, NSMutableArray<NSNumber *> *> *_failures;
}

- (instancetype)initWithPasscode:(NSString *)passcode {
    if ((self = [super init])) {
        _passcode = [passcode copy];
        _sessions = [NSMutableOrderedSet orderedSet];
        _failures = [NSMutableDictionary dictionary];
    }
    return self;
}

- (BOOL)required { return _passcode != nil; }

- (NSInteger)authorize:(SGRemoteRequest *)request peer:(NSString *)peer {
    if (!self.required) return 200;
    BOOL login = [request.path isEqual:@"/api/auth"];
    if (!login) {
        NSString *token = request.bearer ?: request.cookie;
        BOOL valid = NO;
        for (NSString *session in _sessions) valid |= SGRemoteEqual(token, session);
        if (valid) return 200;
        if (!request.bearer) return 401;
    }
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    for (NSString *address in _failures.allKeys) {
        NSMutableArray<NSNumber *> *times = _failures[address];
        while (times.count && now - times.firstObject.doubleValue >= windowSeconds) [times removeObjectAtIndex:0];
        if (!times.count) [_failures removeObjectForKey:address];
    }
    NSMutableArray *attempts = _failures[peer];
    if (attempts.count >= maxFailures || (!attempts && _failures.count >= maxPeers)) return 429;
    id input = login ? request.body[@"passcode"] : request.bearer;
    if ([input isKindOfClass:NSString.class] && SGRemoteEqual(input, _passcode)) return 200;
    if (!attempts) _failures[peer] = attempts = [NSMutableArray array];
    [attempts addObject:@(now)];
    return 401;
}

- (NSString *)issue {
    NSString *token = SGRemoteRandom(24);
    if (!token) return nil;
    if (_sessions.count >= maxSessions) [_sessions removeObjectAtIndex:0];
    [_sessions addObject:token];
    return token;
}

- (void)revoke:(NSString *)token {
    if (token) [_sessions removeObject:token];
}
@end
