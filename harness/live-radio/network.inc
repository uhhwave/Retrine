#import <Network/Network.h>
#import <Security/Security.h>
#import <arpa/inet.h>
#import <netdb.h>
#import <zlib.h>

static nw_listener_t origin;
static char networkQueueKey;
static uint16_t originPort;
static BOOL rejectDirectory;
static NSString *directoryName;
static NSMutableSet<nw_connection_t> *openStreams;
static NSData *tone;

static int fixtureResolve(const char *hostname, const char *service, const struct addrinfo *hints, struct addrinfo **addresses) {
    NSString *host = @(hostname);
    NSDictionary *aliases = @{@"private.example.org":@"10.5.4.3", @"mapped.example.org":@"::ffff:192.168.11.2",
        @"local.example.org":@"127.0.0.1", @"carrier.example.org":@"100.65.1.1",
        @"ula.example.org":@"fd12::5", @"translation.example.org":@"64:ff9b::a00:1",
        @"six.example.org":@"2002:7f00:1::", @"teredo.example.org":@"2001::7f00:1",
        @"v6.example.org":@"2606:4700:4700::1111", @"radio.example.org":@"8.8.8.8"};
    NSString *ip = aliases[host];
    if ([host hasSuffix:@".api.radio-browser.info"]) {
        @synchronized (openStreams) { ip = rejectDirectory ? @"192.168.1.1" : @"8.8.8.8"; }
    }
    HARNESS_CHECK(ip);
    struct addrinfo numeric = *hints;
    numeric.ai_flags |= AI_NUMERICHOST;
    return getaddrinfo(ip.UTF8String, service, &numeric, addresses);
}

static nw_connection_t fixtureDial(nw_endpoint_t endpoint, nw_parameters_t parameters) {
    HARNESS_CHECK(nw_endpoint_get_type(endpoint) == nw_endpoint_type_address);
    const struct sockaddr *address = nw_endpoint_get_address(endpoint);
    if (address->sa_family == AF_INET) {
        const struct sockaddr_in *v4 = (const struct sockaddr_in *)address;
        HARNESS_CHECK(v4->sin_addr.s_addr == inet_addr("8.8.8.8") && ntohs(v4->sin_port) == 443);
    } else {
        struct in6_addr expected;
        inet_pton(AF_INET6, "2606:4700:4700::1111", &expected);
        const struct sockaddr_in6 *v6 = (const struct sockaddr_in6 *)address;
        HARNESS_CHECK(IN6_ARE_ADDR_EQUAL(&v6->sin6_addr, &expected) && ntohs(v6->sin6_port) == 8443);
    }
    struct sockaddr_in local = {.sin_len=sizeof(local), .sin_family=AF_INET, .sin_addr.s_addr=htonl(INADDR_LOOPBACK), .sin_port=htons(originPort)};
    return nw_connection_create(nw_endpoint_create_address((const struct sockaddr *)&local),
        nw_parameters_create_secure_tcp(NW_PARAMETERS_DISABLE_PROTOCOL, NW_PARAMETERS_DEFAULT_CONFIGURATION));
}

#define getaddrinfo fixtureResolve
#define nw_connection_create fixtureDial
#import "Redesigned/Radio/RadioHTTP.m"
#undef nw_connection_create
#undef getaddrinfo

static NSData *utf8(NSString *text) { return [text dataUsingEncoding:NSUTF8StringEncoding]; }

static void sendFixture(nw_connection_t connection, NSData *bytes, BOOL stream) {
    if (stream) {
        [openStreams addObject:connection];
        nw_connection_receive(connection, 1, 1, ^(dispatch_data_t data, nw_content_context_t context, bool complete, nw_error_t error) {
            [openStreams removeObject:connection];
            nw_connection_cancel(connection);
        });
    }
    dispatch_data_t data = dispatch_data_create(bytes.bytes, bytes.length, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    nw_connection_send(connection, data, stream ? NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT : NW_CONNECTION_FINAL_MESSAGE_CONTEXT, true, ^(nw_error_t error) {
        if (error || !stream) nw_connection_cancel(connection);
    });
}

static void originResponse(nw_connection_t connection, NSString *request) {
    NSString *path = [request componentsSeparatedByString:@" "][1];
    HARNESS_CHECK([request containsString:@"User-Agent: Retrine/"]);
    NSString *body = nil, *type = @"application/vnd.apple.mpegurl", *redirect = nil;
    if ([path hasPrefix:@"/json/"]) {
        HARNESS_CHECK([path containsString:@"hidebroken=true"]);
        type = @"application/json";
        body = [NSString stringWithFormat:@"[{\"name\":\"%@\",\"stationuuid\":\"s\",\"countrycode\":\"KR\",\"languagecodes\":\"ko\",\"url\":\"https://radio.example.org/onair\"}]", directoryName];
    } else if ([path isEqual:@"/oversized"]) {
        const NSUInteger payloadBytes = 2 * 1024 * 1024 + 1;
        NSString *header = [NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: %lu\r\n\r\n", (unsigned long)payloadBytes];
        NSMutableData *reply = [utf8(header) mutableCopy];
        [reply increaseLengthBy:payloadBytes];
        sendFixture(connection, reply, YES);
        return;
    } else if ([path isEqual:@"/icon"]) {
        HARNESS_CHECK([request containsString:@"Host: v6.example.org:8443\r\n"]);
        type = @"image/png";
        body = @"logo";
    } else if ([path isEqual:@"/downgrade"]) redirect = @"http://radio.example.org/live";
    else if ([path isEqual:@"/local"]) redirect = @"https://local.example.org/live";
    else if ([path isEqual:@"/cycle"]) redirect = @"/cycle";
    else if ([path isEqual:@"/cdn.mp3"]) redirect = @"/live.mp3";
    else if ([path isEqual:@"/live.mp3"]) {
        HARNESS_CHECK([request containsString:@"Icy-MetaData: 1"]);
        NSMutableData *wire = [utf8(@"HTTP/1.1 200 OK\r\nContent-Type: audio/mpeg\r\nTransfer-Encoding: chunked\r\nicy-metaint: 4096\r\n\r\n") mutableCopy];
        const NSUInteger interval = 4096;
        for (NSUInteger i = 0; i < tone.length; i += interval) {
            NSUInteger n = MIN(interval, tone.length - i);
            [wire appendData:utf8([NSString stringWithFormat:@"%lx\r\n", (unsigned long)n])];
            [wire appendData:[tone subdataWithRange:NSMakeRange(i, n)]];
            [wire appendData:utf8(@"\r\n")];
            if (n == interval) {
                [wire appendData:utf8(@"1\r\n\002\r\n20\r\n")];
                NSMutableData *metadata = [utf8(@"StreamTitle='Fixture tone';") mutableCopy];
                metadata.length = 32;
                [wire appendData:metadata];
                [wire appendData:utf8(@"\r\n")];
            }
        }
        sendFixture(connection, wire, YES);
        return;
    } else if ([path isEqual:@"/master.m3u8"]) redirect = @"/live/master.m3u8";
    else if ([path isEqual:@"/live/master.m3u8"]) body = @"#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"audio\",NAME=\"a,b\",URI=\"sound.m3u8\"\n#EXT-X-STREAM-INF:BANDWIDTH=128000,AUDIO=\"audio\"\nvariant.m3u8\n";
    else if ([path isEqual:@"/live/variant.m3u8"] || [path isEqual:@"/live/sound.m3u8"]) body = @"#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MAP:URI=\"init.mp4\"\n#EXTINF:4,\npart.m4s\n#EXT-X-ENDLIST\n";
    else if ([path isEqual:@"/live/init.mp4"] || [path isEqual:@"/live/part.m4s"]) {
        if ([request containsString:@"Range: bytes=1-3\r\n"])
            sendFixture(connection, utf8(@"HTTP/1.1 206 Partial Content\r\nContent-Range: bytes 1-3/5\r\nContent-Length: 3\r\nContent-Type: audio/mp4\r\nX-Private: hidden\r\n\r\nbcd"), NO);
        else sendFixture(connection, utf8(@"HTTP/1.1 200 OK\r\nContent-Length: 5\r\nContent-Type: audio/mp4\r\n\r\nabcde"), NO);
        return;
    } else if ([path isEqual:@"/unsafe.m3u8"]) body = @"#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI=\"http://radio.example.org/key\"\n";
    else if ([path isEqual:@"/private.m3u8"]) body = @"#EXTM3U\n#EXT-X-TARGETDURATION:5\n#EXTINF:5,\nhttps://ula.example.org/clip.aac\n#EXT-X-ENDLIST\n";
    else HARNESS_FAIL(@"Unexpected upstream request");
    if (redirect) {
        sendFixture(connection, utf8([NSString stringWithFormat:@"HTTP/1.1 302 Found\r\nLocation: %@\r\nContent-Length: 0\r\n\r\n", redirect]), NO);
    } else {
        NSData *bytes = utf8(body);
        NSMutableData *reply = [utf8([NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Type: %@\r\nContent-Length: %lu\r\n\r\n", type, (unsigned long)bytes.length]) mutableCopy];
        [reply appendData:bytes];
        sendFixture(connection, reply, NO);
    }
}

static void originRead(nw_connection_t connection, NSMutableData *pending) {
    nw_connection_receive(connection, 1, 16384, ^(dispatch_data_t data, nw_content_context_t context, bool complete, nw_error_t error) {
        if (data) [pending appendData:(NSData *)data];
        NSString *text = [[NSString alloc] initWithData:pending encoding:NSASCIIStringEncoding];
        if ([text containsString:@"\r\n\r\n"]) originResponse(connection, text);
        else if (complete || error) nw_connection_cancel(connection);
        else originRead(connection, pending);
    });
}

static void startFixture(void) {
    openStreams = [NSMutableSet set];
    nw_parameters_t params = nw_parameters_create_secure_tcp(NW_PARAMETERS_DISABLE_PROTOCOL, NW_PARAMETERS_DEFAULT_CONFIGURATION);
    nw_parameters_set_required_interface_type(params, nw_interface_type_loopback);
    nw_parameters_set_local_endpoint(params, nw_endpoint_create_host("127.0.0.1", "0"));
    origin = nw_listener_create(params);
    nw_listener_set_queue(origin, dispatch_get_main_queue());
    nw_listener_set_new_connection_handler(origin, ^(nw_connection_t connection) {
        nw_connection_set_queue(connection, dispatch_get_main_queue());
        nw_connection_start(connection);
        originRead(connection, [NSMutableData data]);
    });
    nw_listener_set_state_changed_handler(origin, ^(nw_listener_state_t state, nw_error_t error) {
        HARNESS_CHECK(state != nw_listener_state_failed);
        if (state == nw_listener_state_ready) originPort = nw_listener_get_port(origin);
    });
    nw_listener_start(origin);
    HARNESS_AWAIT(originPort);
}

static void closeFixture(void) { nw_listener_cancel(origin); }

static NSData *download(NSString *url) {
    __block BOOL finished = NO;
    __block NSData *data = nil;
    SGRRadioDownload([NSURL URLWithString:url], ^(NSData *bytes) {
        HARNESS_CHECK(!NSThread.isMainThread && !dispatch_get_specific(&networkQueueKey));
        dispatch_async(dispatch_get_main_queue(), ^{ data = bytes; finished = YES; });
    });
    HARNESS_AWAIT(finished);
    return data;
}

static void oversizedDownload(void) {
    __block NSUInteger completions = 0;
    SGRRadioDownload([NSURL URLWithString:@"https://radio.example.org/oversized"], ^(NSData *bytes) {
        HARNESS_CHECK(!bytes);
        dispatch_async(dispatch_get_main_queue(), ^{
            completions++;
            HARNESS_CHECK(completions == 1);
        });
    });
    HARNESS_AWAIT(completions && !openStreams.count);
    puts("PASS oversized download closes upstream and completes once with nil");
}

static void playbackDestinations(void) {
    startFixture();
    dispatch_queue_set_specific(SGRRadioNetworkQueue(), &networkQueueKey, &networkQueueKey, NULL);
    oversizedDownload();
    for (NSString *url in @[@"http://radio.example.org/live", @"https://10.0.0.2/live", @"https://server.local/live"])
        HARNESS_CHECK(![[SGRRadioTransport alloc] initWithURL:[NSURL URLWithString:url]]);
    for (NSString *alias in @[@"private",@"local",@"mapped",@"carrier",@"ula",@"translation",@"six",@"teredo"])
        HARNESS_CHECK(!download([NSString stringWithFormat:@"https://%@.example.org/icon", alias]));
    HARNESS_CHECK([download(@"https://v6.example.org:8443/icon") isEqual:utf8(@"logo")]);
    HARNESS_CHECK(download(@"https://de1.api.radio-browser.info/json/stations/search?hidebroken=true").length);
    for (NSString *url in @[@"https://carrier.example.org/initial.mp3", @"https://radio.example.org/downgrade",
                @"https://radio.example.org/local", @"https://radio.example.org/cycle",
                @"https://radio.example.org/unsafe.m3u8", @"https://radio.example.org/private.m3u8"]) {
        SGRRadioTransport *transport = [[SGRRadioTransport alloc] initWithURL:[NSURL URLWithString:url]];
        __block BOOL failed = NO;
        transport.failed = ^{ failed = YES; };
        transport.player.muted = YES;
        [transport start];
        HARNESS_AWAIT(failed);
        [transport close];
    }
    puts("PASS public IP pinning for artwork, stream, redirect and HLS segment");
}

static NSArray<SGRStation *> *lookup(void) {
    __block NSArray *result = nil;
    SGRRadioDiscover(@"KR", ^(NSArray *catalog) {
        HARNESS_CHECK(NSThread.isMainThread);
        result = catalog;
    });
    HARNESS_AWAIT(result);
    return result;
}

static void discoveryFreshness(void) {
    NSFileManager *manager = NSFileManager.defaultManager;
    NSURL *cache = [manager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSString *home = NSProcessInfo.processInfo.environment[@"CFFIXED_USER_HOME"];
    HARNESS_CHECK([cache.path.stringByResolvingSymlinksInPath hasPrefix:home.stringByResolvingSymlinksInPath]);
    HARNESS_CHECK([manager createDirectoryAtURL:cache withIntermediateDirectories:YES attributes:nil error:nil]);
    @synchronized (openStreams) { rejectDirectory = YES; }
    HARNESS_CHECK([lookup() isEqual:SGRStations(SGRRadioAll)]);
    @synchronized (openStreams) { rejectDirectory = NO; }
    directoryName = @"Seoul One";
    HARNESS_CHECK([lookup().lastObject.name isEqual:@"Seoul One"]);
    directoryName = @"Seoul Two";
    HARNESS_CHECK([lookup().lastObject.name isEqual:@"Seoul One"]);
    NSURL *file = [cache URLByAppendingPathComponent:@"retrine-radio-KR.json"];
    HARNESS_CHECK([manager setAttributes:@{NSFileModificationDate:[NSDate dateWithTimeIntervalSinceNow:-90000]} ofItemAtPath:file.path error:nil]);
    HARNESS_CHECK([lookup().lastObject.name isEqual:@"Seoul Two"]);
    puts("PASS private DNS discovery fallback, recovery, fresh cache and 24-hour expiry");
}

static NSURL *entry(AVPlayer *player) {
    return ((AVURLAsset *)player.currentItem.asset).URL;
}

static void continuousPlayback(void) {
    // A synthesized 1 kHz tone, libmp3lame 48 kHz stereo, 64 kb/s with reservoir.
    // Seven priming frames followed by the first byte-identical steady-state frame.
    NSString *encoded = @"eNr7/zskhYGBMZLz8lQDBR4GBl6FBQyMXBYLzSRPMACBSTOQkF7K+vr6+rj9n6ZbCxyYIcz8KPL3AxZG"
        "Bmc9/lcsstPtT9TFnyt6f0ni6R/D041ObKL8eekvfCaFMX242LH6ocPM5GNZRg8nHDmaais65Q/rBrbQ"
        "gxsWWfHP/vCjXSVmf9eVdr6C58L2P0WVlrk+yjj+//TSy0ofK0T/CbE1Bkz/YaJq9TN0tVMDW4IAg5oE"
        "Q1lihLSaYINSQoT8MzfXcymNP9L+A93P3//J2exoe+UCBpD7HzAwsuRyM3E3xoDc38DAwLLwGUNKnPQx"
        "Bge3BAP2NHYHJiaGBN4Lsgdf/v+3////V/n//7/9///X+fpP8RwNYTw83odsrZt5Nv5//3+a/////7zk"
        "/jue////SMHv//8/VhT9cGHakJAUJ/jyjkRq///6P5vq////FPD9F1/9/3/K7ff//+8+PJ8EY0DuV+//"
        "KO10oOlBONj9DBjup5JVNDEG5P4gfvzuHygX+zj6uproGa7CB0DuryEQ/quIBnR0OJL7l/MPbfdfHOLh"
        "f3UIhz8AL1E08g==";
    NSData *packed = [[NSData alloc] initWithBase64EncodedString:encoded options:0];
    enum { frameBytes = 192 };
    uint8_t frames[8 * frameBytes];
    uLongf size = sizeof(frames);
    HARNESS_CHECK(uncompress(frames, &size, packed.bytes, packed.length) == Z_OK && size == sizeof(frames));
    NSMutableData *audio = [NSMutableData dataWithBytes:frames length:size];
    for (NSUInteger i = 8; i < 500; i++) [audio appendBytes:frames + 7 * frameBytes length:frameBytes];
    tone = audio;
    const uint8_t *bytes = tone.bytes;
    HARNESS_CHECK(bytes[frameBytes * 96 + 4] || (bytes[frameBytes * 96 + 5] & 0x80));
    SGRRadioTransport *live = [[SGRRadioTransport alloc] initWithURL:[NSURL URLWithString:@"https://radio.example.org/cdn.mp3"]];
    live.player.muted = YES;
    __block NSString *title;
    live.metadata = ^(NSString *value) { title = value; };
    live.failed = ^{ HARNESS_FAIL(@"public audio rejected"); };
    [live start];
    HARNESS_AWAIT(live.player.currentItem);
    AVPlayerItem *first = live.player.currentItem;
    NSURL *url = entry(live.player);
    HARNESS_CHECK([url.host isEqual:@"127.0.0.1"] && ![url.path containsString:@"cdn"]);
    __block BOOL closed = NO;
    __block NSData *received = nil;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            received = data;
            closed = YES;
        });
    }] resume];
    HARNESS_AWAIT(first.status == AVPlayerItemStatusFailed || (live.player.timeControlStatus == AVPlayerTimeControlStatusPlaying && CMTIME_IS_NUMERIC(first.currentTime)));
    if (first.status == AVPlayerItemStatusFailed) HARNESS_FAIL(@"MP3: %@", first.error);
    CMTime start = first.currentTime;
    HARNESS_AWAIT(CMTimeGetSeconds(CMTimeSubtract(first.currentTime, start)) > 5);
    HARNESS_CHECK(first == live.player.currentItem && [title isEqual:@"Fixture tone"] && openStreams.count >= 2 && !closed);
    [live close];
    HARNESS_AWAIT(closed && !openStreams.count);
    HARNESS_CHECK([received isEqual:tone]);
    puts("PASS continuous bit-reservoir MP3 and ICY title on one AVPlayerItem, upstream teardown");
}

static NSData *localGet(NSURL *url, NSString *range, NSInteger expected) {
    HARNESS_CHECK([url.host isEqual:@"127.0.0.1"]);
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:5];
    if (range) [request setValue:range forHTTPHeaderField:@"Range"];
    __block BOOL finished = NO;
    __block NSData *response = nil;
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *bytes, NSURLResponse *reply, NSError *error) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)reply;
        HARNESS_CHECK(http.statusCode == expected && ![http valueForHTTPHeaderField:@"X-Private"]);
        if (range) HARNESS_CHECK([[http valueForHTTPHeaderField:@"Content-Range"] isEqual:@"bytes 1-3/5"]);
        dispatch_async(dispatch_get_main_queue(), ^{ response = bytes; finished = YES; });
    }] resume];
    HARNESS_AWAIT(finished);
    return response;
}

@interface SGRRadioTransport (RouteChecks)
- (NSString *)handle:(NSURL *)url playlist:(BOOL)playlist;
- (NSURL *)destination:(NSString *)path;
@end

static void playlistRelay(void) {
    SGRRadioTransport *live = [[SGRRadioTransport alloc] initWithURL:[NSURL URLWithString:@"https://radio.example.org/master.m3u8"]];
    live.failed = ^{ HARNESS_FAIL(@"playlist relay failed"); };
    live.player.muted = YES;
    [live start];
    HARNESS_AWAIT(live.player.currentItem);
    NSURL *root = entry(live.player);
    localGet([NSURL URLWithString:@"/guess?url=https://radio.example.org" relativeToURL:root].absoluteURL, nil, 404);
    NSString *master = [[NSString alloc] initWithData:localGet(root, nil, 200) encoding:NSUTF8StringEncoding];
    HARNESS_CHECK([master containsString:@"#EXT-X-MEDIA:"] && ![master containsString:@"sound"] && ![master containsString:@"variant"]);
    NSString *variant = [master componentsSeparatedByString:@"\n"][3];
    NSString *media = [master componentsSeparatedByString:@"URI=\""][1];
    NSURL *sound = [NSURL URLWithString:[media componentsSeparatedByString:@"\""].firstObject relativeToURL:root].absoluteURL;
    NSURL *list = [NSURL URLWithString:variant relativeToURL:root].absoluteURL;
    NSData *playlist = localGet(list, nil, 200);
    HARNESS_CHECK([playlist isEqual:localGet(sound, nil, 200)]);
    NSString *text = [[NSString alloc] initWithData:playlist encoding:NSUTF8StringEncoding];
    HARNESS_CHECK(![text containsString:@"init"] && ![text containsString:@"part"]);
    NSString *map = [text componentsSeparatedByString:@"URI=\""][1];
    NSURL *init = [NSURL URLWithString:[map componentsSeparatedByString:@"\""].firstObject relativeToURL:root].absoluteURL;
    NSURL *segment = [NSURL URLWithString:[text componentsSeparatedByString:@"\n"][4] relativeToURL:root].absoluteURL;
    HARNESS_CHECK([localGet(init, nil, 200) isEqual:utf8(@"abcde")]);
    HARNESS_CHECK([localGet(segment, @"bytes=1-3", 206) isEqual:utf8(@"bcd")]);
    __block NSString *newest;
    dispatch_sync(SGRRadioNetworkQueue(), ^{
        for (NSUInteger i = 0; i < 8200; i++) {
            NSString *url = [NSString stringWithFormat:@"https://radio.example.org/live/%lu.m4s", (unsigned long)i];
            newest = [live handle:[NSURL URLWithString:url] playlist:NO];
        }
        HARNESS_CHECK([live destination:newest]);
    });
    localGet(segment, nil, 404);
    localGet(list, nil, 200);
    localGet(sound, nil, 200);
    [live close];
    dispatch_sync(SGRRadioNetworkQueue(), ^{
        HARNESS_CHECK(![live destination:root.path] && ![live destination:list.path] && ![live destination:newest]);
    });
    localGet(root, nil, 0);
    puts("PASS opaque HLS master, media, map, segment, range and listener teardown");
}
