#import "RadioTransport.h"
#import "RadioDirectory.h"
#import "RadioHTTP.h"
#import <Network/Network.h>
#import <arpa/inet.h>

static const NSUInteger maxPlaylistBytes = 1024 * 1024;
static const NSUInteger maxPlaylistReferences = 2048;

@class SGRRadioPeer;
@interface SGRRadioTransport ()
- (NSString *)handle:(NSURL *)url playlist:(BOOL)playlist;
- (NSURL *)destination:(NSString *)path;
- (void)remove:(SGRRadioPeer *)peer;
- (void)reportTitle:(NSString *)title;
- (void)fail;
@end

static NSString *localReference(NSString *value, NSURL *base, BOOL playlist, SGRRadioTransport *relay) {
    if (!value.length || [value containsString:@"{$"]) return nil;
    NSURL *url = SGRRadioPublicURL([NSURL URLWithString:value relativeToURL:base].absoluteString);
    return url ? [relay handle:url playlist:playlist] : nil;
}

static NSString *attributes(NSString *line, NSString *tag, NSURL *base, SGRRadioTransport *relay) {
    BOOL playlist = [@[@"#EXT-X-MEDIA", @"#EXT-X-I-FRAME-STREAM-INF", @"#EXT-X-RENDITION-REPORT"] containsObject:tag];
    if (!playlist && ![@[@"#EXT-X-KEY", @"#EXT-X-MAP", @"#EXT-X-PART", @"#EXT-X-PRELOAD-HINT",
        @"#EXT-X-SESSION-DATA", @"#EXT-X-SESSION-KEY"] containsObject:tag]) return nil;
    static NSRegularExpression *attribute;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        attribute = [NSRegularExpression regularExpressionWithPattern:@"([A-Z0-9-]+)=(\"[^\"]*\"|[^\",]+)(,|$)" options:0 error:nil];
    });
    NSUInteger offset = tag.length + 1;
    NSString *rewritten = nil;
    while (offset < line.length) {
        NSTextCheckingResult *match = [attribute firstMatchInString:line options:NSMatchingAnchored range:NSMakeRange(offset, line.length-offset)];
        if (!match) return nil;
        NSString *key = [line substringWithRange:[match rangeAtIndex:1]];
        if ([key isEqual:@"URI"]) {
            NSRange range = [match rangeAtIndex:2];
            if (rewritten || range.length < 3 || [line characterAtIndex:range.location] != '"') return nil;
            range.location++;
            range.length -= 2;
            NSString *path = localReference([line substringWithRange:range], base, playlist, relay);
            if (!path) return nil;
            rewritten = [line stringByReplacingCharactersInRange:range withString:path];
        } else if ([key containsString:@"URI"] || [key containsString:@"URL"]) return nil;
        offset = NSMaxRange(match.range);
    }
    return rewritten;
}

static NSData *rewritePlaylist(NSData *data, NSURL *base, SGRRadioTransport *relay) {
    NSString *body = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (![body hasPrefix:@"#EXTM3U"]) return nil;
    NSMutableString *output = [NSMutableString string];
    BOOL variant = NO;
    NSUInteger references = 0;
    for (NSString *raw in [body componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!line.length) continue;
        if ([line rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].length) return nil;
        if (![line hasPrefix:@"#"]) {
            line = localReference(line, base, variant, relay);
            variant = NO;
            references++;
        } else if ([line hasPrefix:@"#EXT"]) {
            NSString *tag = [line componentsSeparatedByString:@":"].firstObject;
            if ([tag isEqual:@"#EXT-X-CONTENT-STEERING"] || [tag isEqual:@"#EXT-X-DEFINE"] || [line containsString:@"{$"]) return nil;
            if ([tag isEqual:@"#EXT-X-STREAM-INF"]) variant = YES;
            if ([line rangeOfString:@"(?i)(URI|URL)\\s*=" options:NSRegularExpressionSearch].length) {
                line = attributes(line, tag, base, relay);
                references++;
            } else if ([line containsString:@"://"]) return nil;
        } else continue;
        if (!line || references > maxPlaylistReferences) return nil;
        [output appendFormat:@"%@\n", line];
    }
    return variant ? nil : [output dataUsingEncoding:NSUTF8StringEncoding];
}

@interface SGRRadioPeer : NSObject
@property (nonatomic, weak) SGRRadioTransport *relay;
@property (nonatomic) nw_connection_t socket;
- (void)receive;
- (void)close;
@end

@implementation SGRRadioPeer {
    SGRRadioHTTP *_upstream;
    NSMutableData *_request, *_playlist, *_icy, *_prefix;
    NSHTTPURLResponse *_response;
    NSUInteger _interval, _audioLeft, _metadataLeft;
    BOOL _head;
}

- (void)close {
    [_upstream cancel];
    _upstream = nil;
    if (_socket) nw_connection_cancel(_socket);
    _socket = nil;
    [_relay remove:self];
}

- (void)reject {
    [_relay fail];
    [self close];
}

- (void)send:(NSData *)bytes next:(dispatch_block_t)next {
    if (!_socket) return;
    if (!bytes.length) { if (next) next(); else [self close]; return; }
    dispatch_data_t data = dispatch_data_create(bytes.bytes, bytes.length, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    nw_connection_send(_socket, data, next ? NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT : NW_CONNECTION_FINAL_MESSAGE_CONTEXT,
        true, ^(nw_error_t error) {
            if (!self.socket) return;
            if (error || !next) [self close];
            else next();
        });
}

- (NSData *)audio:(NSData *)data {
    if (!_interval) return data;
    NSMutableData *audio = [NSMutableData data];
    const uint8_t *bytes = data.bytes;
    for (NSUInteger i = 0; i < data.length;) {
        if (_audioLeft) {
            NSUInteger n = MIN(data.length-i, _audioLeft);
            [audio appendBytes:bytes+i length:n];
            _audioLeft -= n;
            i += n;
        } else if (!_metadataLeft) {
            _metadataLeft = bytes[i++] * 16;
            if (_metadataLeft) _icy = [NSMutableData data];
            else _audioLeft = _interval;
        } else {
            NSUInteger n = MIN(data.length-i, _metadataLeft);
            [_icy appendBytes:bytes+i length:n];
            _metadataLeft -= n;
            i += n;
            if (!_metadataLeft) {
                NSString *line = [[NSString alloc] initWithData:_icy encoding:NSUTF8StringEncoding];
                NSString *prefix = @"StreamTitle='";
                if ([line hasPrefix:prefix])
                    [_relay reportTitle:[[[line substringFromIndex:prefix.length] componentsSeparatedByString:@"';"] firstObject]];
                _audioLeft = _interval;
            }
        }
    }
    return audio;
}

- (void)headers:(NSHTTPURLResponse *)response next:(dispatch_block_t)next {
    _response = response;
    NSString *mime = response.MIMEType.lowercaseString;
    BOOL partial = response.statusCode == 206;
    if (_playlist || [mime containsString:@"mpegurl"] || [response.URL.pathExtension.lowercaseString isEqual:@"m3u8"]) {
        if (partial) { [self reject]; return; }
        _playlist = [NSMutableData data];
        next();
        return;
    }
    if (!_head && !partial) {
        _prefix = [NSMutableData data];
        next();
        return;
    }
    [self sendHeaders:next];
}

- (void)sendHeaders:(dispatch_block_t)next {
    NSHTTPURLResponse *response = _response;
    BOOL partial = response.statusCode == 206;
    NSInteger interval = [response valueForHTTPHeaderField:@"icy-metaint"].integerValue;
    if (interval < 0 || (interval && partial)) { [self reject]; return; }
    _interval = _audioLeft = interval;
    NSMutableString *header = [NSMutableString stringWithFormat:@"HTTP/1.1 %@\r\nConnection: close\r\nCache-Control: no-store\r\n",
        partial ? @"206 Partial Content" : @"200 OK"];
    for (NSString *key in @[@"Content-Type", @"Content-Length", @"Content-Range", @"Accept-Ranges"]) {
        if (interval && ![key isEqual:@"Content-Type"]) continue;
        NSString *value = [response valueForHTTPHeaderField:key];
        if (value) [header appendFormat:@"%@: %@\r\n", key, value];
    }
    [header appendString:@"\r\n"];
    [self send:[header dataUsingEncoding:NSISOLatin1StringEncoding] next:_head ? nil : next];
}

- (void)body:(NSData *)data next:(dispatch_block_t)next {
    if (_prefix) {
        // A mislabeled manifest must not reach AVPlayer as raw audio.
        [_prefix appendData:data];
        const char *marker = "#EXTM3U";
        NSUInteger count = strlen(marker);
        if (!memcmp(_prefix.bytes, marker, MIN(count, _prefix.length))) {
            if (_prefix.length < count) { next(); return; }
            _playlist = _prefix;
            _prefix = nil;
            next();
            return;
        }
        NSData *initial = _prefix;
        _prefix = nil;
        [self sendHeaders:^{ [self send:[self audio:initial] next:next]; }];
        return;
    }
    if (!_playlist) { [self send:[self audio:data] next:next]; return; }
    if (_playlist.length + data.length > maxPlaylistBytes) { [self reject]; return; }
    [_playlist appendData:data];
    next();
}

- (void)finish:(BOOL)success {
    if (!success) { [self reject]; return; }
    if (!_playlist) { [self close]; return; }
    NSData *body = rewritePlaylist(_playlist, _response.URL, _relay);
    if (!body) { [self reject]; return; }
    NSString *header = [NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nConnection: close\r\nCache-Control: no-store\r\n"
        "Content-Type: application/vnd.apple.mpegurl\r\nContent-Length: %lu\r\n\r\n", (unsigned long)body.length];
    NSMutableData *reply = [[header dataUsingEncoding:NSASCIIStringEncoding] mutableCopy];
    if (!_head) [reply appendData:body];
    [self send:reply next:nil];
}

- (void)serve:(NSString *)text {
    NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\r\n"];
    NSArray<NSString *> *parts = [lines.firstObject componentsSeparatedByString:@" "];
    _head = [parts.firstObject isEqual:@"HEAD"];
    NSURL *url = parts.count == 3 && (_head || [parts.firstObject isEqual:@"GET"]) ? [_relay destination:parts[1]] : nil;
    if (!url) {
        [self send:[@"HTTP/1.1 404 Not Found\r\nConnection: close\r\nContent-Length: 0\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding] next:nil];
        return;
    }
    NSString *range = nil;
    for (NSString *line in lines) {
        if (![line.lowercaseString hasPrefix:@"range:"]) continue;
        range = [[line substringFromIndex:6] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([range rangeOfString:@"^bytes=([0-9]+-[0-9]*|-[0-9]+)$" options:NSRegularExpressionSearch].length != range.length || !range.length) {
            [self close]; return;
        }
    }
    if ([parts[1] hasSuffix:@".m3u8"]) {
        _playlist = [NSMutableData data];
        range = nil;
    }
    _upstream = [SGRRadioHTTP new];
    __weak typeof(self) weak = self;
    _upstream.response = ^(NSHTTPURLResponse *response, dispatch_block_t next) { [weak headers:response next:next]; };
    _upstream.body = ^(NSData *data, dispatch_block_t next) { [weak body:data next:next]; };
    _upstream.done = ^(BOOL success) { [weak finish:success]; };
    [_upstream start:url media:YES range:range];
}

- (void)receive {
    const uint32_t maxRequestBytes = 16384;
    if (!_request) _request = [NSMutableData data];
    nw_connection_receive(_socket, 1, maxRequestBytes - (uint32_t)_request.length,
        ^(dispatch_data_t data, nw_content_context_t context, bool complete, nw_error_t error) {
            if (!self.socket) return;
            if (data) [self->_request appendData:(NSData *)data];
            NSData *delimiter = [@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];
            NSRange end = [self->_request rangeOfData:delimiter options:0 range:NSMakeRange(0, self->_request.length)];
            if (end.length) {
                NSString *text = [[NSString alloc] initWithBytes:self->_request.bytes length:end.location encoding:NSISOLatin1StringEncoding];
                [self serve:text];
            } else if (complete || error || self->_request.length >= maxRequestBytes) [self close];
            else [self receive];
        });
}
@end

@implementation SGRRadioTransport {
    NSURL *_source;
    BOOL _closed;
    nw_listener_t _listener;
    NSMutableSet<SGRRadioPeer *> *_peers;
    NSMutableDictionary<NSString *, NSURL *> *_routes;
    NSMutableDictionary<NSURL *, NSString *> *_paths;
    NSMutableOrderedSet<NSURL *> *_playlists, *_segments;
    NSString *_session;
}

- (instancetype)initWithURL:(NSURL *)url {
    if (!(self = [super init])) return nil;
    _source = SGRRadioPublicURL(url.absoluteString);
    if (!_source) return nil;
    _player = [AVPlayer new];
    _peers = [NSMutableSet set];
    _routes = [NSMutableDictionary dictionary];
    _paths = [NSMutableDictionary dictionary];
    _playlists = [NSMutableOrderedSet orderedSet];
    _segments = [NSMutableOrderedSet orderedSet];
    _session = NSUUID.UUID.UUIDString;
    return self;
}

- (void)remove:(SGRRadioPeer *)peer { [_peers removeObject:peer]; }
- (NSURL *)destination:(NSString *)path {
    NSURL *url = _routes[path];
    if (url && [_playlists containsObject:url]) {
        [_playlists removeObject:url];
        [_playlists addObject:url];
    }
    return url;
}

- (NSString *)handle:(NSURL *)url playlist:(BOOL)playlist {
    if (![url isEqual:_source]) {
        playlist = playlist || [_playlists containsObject:url];
        [_segments removeObject:url];
        if (playlist) [_playlists removeObject:url];
        NSMutableOrderedSet *recent = playlist ? _playlists : _segments;
        [recent addObject:url];
        // Keep a master playlist's worth of renditions independently of four rolling segment windows.
        NSUInteger limit = playlist ? maxPlaylistReferences : 4 * maxPlaylistReferences;
        if (recent.count > limit) {
            NSURL *expired = recent.firstObject;
            [recent removeObjectAtIndex:0];
            [_routes removeObjectForKey:_paths[expired]];
            [_paths removeObjectForKey:expired];
        }
    }
    if (!_paths[url]) {
        NSString *ext = playlist ? @"m3u8" : url.pathExtension.lowercaseString;
        NSString *path = [NSString stringWithFormat:@"/%@/%@", _session, NSUUID.UUID.UUIDString];
        if ([@[@"m3u8", @"mp3", @"aac", @"ts", @"m4s", @"mp4", @"m4a", @"vtt"] containsObject:ext])
            path = [path stringByAppendingPathExtension:ext];
        _paths[url] = path;
        _routes[path] = url;
    }
    return _paths[url];
}

- (void)reportTitle:(NSString *)title {
    dispatch_async(dispatch_get_main_queue(), ^{ if (self.metadata) self.metadata(title); });
}

- (void)fail {
    dispatch_async(dispatch_get_main_queue(), ^{
        void (^failed)(void) = self.failed;
        [self close];
        if (failed) failed();
    });
}

- (void)ready {
    NSString *entry = [NSString stringWithFormat:@"http://127.0.0.1:%u%@", nw_listener_get_port(_listener), [self handle:_source playlist:NO]];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_closed || self.player.currentItem) return;
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL URLWithString:entry] options:@{AVURLAssetReferenceRestrictionsKey:
            @(AVAssetReferenceRestrictionForbidCrossSiteReference | AVAssetReferenceRestrictionForbidRemoteReferenceToLocal)}];
        AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
        if (self.prepare) self.prepare(item);
        [self.player replaceCurrentItemWithPlayerItem:item];
        [self.player play];
    });
}

- (void)start {
    dispatch_async(SGRRadioNetworkQueue(), ^{
        struct sockaddr_in address = {.sin_len = sizeof(address), .sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
        nw_parameters_t params = nw_parameters_create_secure_tcp(NW_PARAMETERS_DISABLE_PROTOCOL, NW_PARAMETERS_DEFAULT_CONFIGURATION);
        nw_parameters_set_local_endpoint(params, nw_endpoint_create_address((const struct sockaddr *)&address));
        nw_parameters_set_required_interface_type(params, nw_interface_type_loopback);
        self->_listener = nw_listener_create(params);
        if (!self->_listener) { [self fail]; return; }
        nw_listener_set_queue(self->_listener, SGRRadioNetworkQueue());
        __weak typeof(self) weak = self;
        nw_listener_set_state_changed_handler(self->_listener, ^(nw_listener_state_t state, nw_error_t error) {
            SGRRadioTransport *relay = weak;
            if (!relay || !relay->_listener) return;
            if (state == nw_listener_state_ready) [relay ready];
            else if (state == nw_listener_state_failed || state == nw_listener_state_waiting) [relay fail];
        });
        nw_listener_set_new_connection_handler(self->_listener, ^(nw_connection_t connection) {
            SGRRadioTransport *relay = weak;
            const NSUInteger maxClients = 16;
            if (!relay || !relay->_listener || relay->_peers.count >= maxClients) { nw_connection_cancel(connection); return; }
            SGRRadioPeer *peer = [SGRRadioPeer new];
            peer.socket = connection;
            peer.relay = relay;
            [relay->_peers addObject:peer];
            nw_connection_set_queue(connection, SGRRadioNetworkQueue());
            nw_connection_start(connection);
            [peer receive];
        });
        nw_listener_start(self->_listener);
    });
}

- (void)close {
    if (_closed) return;
    _closed = YES;
    _failed = nil;
    _metadata = nil;
    _prepare = nil;
    [_player pause];
    dispatch_sync(SGRRadioNetworkQueue(), ^{
        if (self->_listener) nw_listener_cancel(self->_listener);
        self->_listener = nil;
        for (SGRRadioPeer *peer in self->_peers.copy) [peer close];
        [self->_routes removeAllObjects];
        [self->_paths removeAllObjects];
        [self->_playlists removeAllObjects];
        [self->_segments removeAllObjects];
    });
}
@end
