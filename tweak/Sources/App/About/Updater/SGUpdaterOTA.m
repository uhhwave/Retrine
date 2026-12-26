#import "SGUpdaterOTA.h"
#import "SGUpdaterAccess.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import <Network/Network.h>
#import <Security/Security.h>
#import <arpa/inet.h>

static NSString *const host = @"127.0.0.1";

// X.509 DER for one P-256 CA and one TLS server certificate. Security signs
// the encoded TBS directly; the issuing key never leaves this invocation.
static NSData *join(NSArray<NSData *> *fields) {
    NSMutableData *data = [NSMutableData data];
    for (NSData *field in fields) [data appendData:field];
    return data;
}

static NSData *der(uint8_t tag, NSData *value) {
    NSUInteger n = value.length;
    uint8_t header[] = {tag, n < 128 ? n : n < 256 ? 0x81 : 0x82, n < 256 ? n : n >> 8, n};
    return join(@[[NSData dataWithBytes:header length:n < 128 ? 2 : n < 256 ? 3 : 4], value]);
}

#define DER_BYTES(s) [NSData dataWithBytes:(s) length:sizeof(s) - 1]
#define SEQ(...) der(0x30, join(@[__VA_ARGS__]))

static NSData *nameField(NSString *name) {
    return SEQ(der(0x31, SEQ(DER_BYTES("\x06\x03\x55\x04\x03"), der(0x0c, [name dataUsingEncoding:NSUTF8StringEncoding]))));
}

static NSData *certificate(SecKeyRef subject, SecKeyRef issuer, NSString *authority, NSDate *expires) {
    BOOL ca = subject == issuer;
    id publicKey = CFBridgingRelease(SecKeyCopyPublicKey(subject));
    if (!publicKey) return nil;
    NSData *point = CFBridgingRelease(SecKeyCopyExternalRepresentation((__bridge SecKeyRef)publicKey, NULL));
    if (!point) return nil;
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    format.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    format.dateFormat = @"yyMMddHHmmss'Z'";
    NSData *(^utc)(NSDate *) = ^NSData *(NSDate *date) {
        return der(0x17, [[format stringFromDate:date] dataUsingEncoding:NSASCIIStringEncoding]);
    };
    NSData *algorithm = SEQ(DER_BYTES("\x06\x08\x2a\x86\x48\xce\x3d\x04\x03\x02"));
    NSData *spki = SEQ(SEQ(DER_BYTES("\x06\x07\x2a\x86\x48\xce\x3d\x02\x01\x06\x08\x2a\x86\x48\xce\x3d\x03\x01\x07")),
                       der(3, join(@[DER_BYTES("\0"), point])));
    NSData *critical = DER_BYTES("\x01\x01\xff");
    NSData *constraints = ca ? DER_BYTES("\x30\x06\x01\x01\xff\x02\x01\x00") : DER_BYTES("\x30\x00");
    NSData *usage = ca ? DER_BYTES("\x03\x02\x02\x04") : DER_BYTES("\x03\x02\x07\x80");
    NSMutableArray *extensions = [NSMutableArray arrayWithObjects:
        SEQ(DER_BYTES("\x06\x03\x55\x1d\x13"), critical, der(4, constraints)),
        SEQ(DER_BYTES("\x06\x03\x55\x1d\x0f"), critical, der(4, usage)), nil];
    if (!ca) {
        struct in_addr address;
        if (inet_pton(AF_INET, host.UTF8String, &address) != 1) return nil;
        NSData *ip = [NSData dataWithBytes:&address length:sizeof(address)];
        [extensions addObject:SEQ(DER_BYTES("\x06\x03\x55\x1d\x11"), der(4, SEQ(der(0x87, ip))))];
        [extensions addObject:SEQ(DER_BYTES("\x06\x03\x55\x1d\x25"), der(4, SEQ(DER_BYTES("\x06\x08\x2b\x06\x01\x05\x05\x07\x03\x01"))))];
    }
    uuid_t serial;
    [NSUUID.UUID getUUIDBytes:serial];
    serial[0] = (serial[0] & 0x7f) | 1;
    NSData *tbs = SEQ(DER_BYTES("\xa0\x03\x02\x01\x02"), der(2, [NSData dataWithBytes:serial length:sizeof(serial)]),
                      algorithm, nameField(authority), SEQ(utc([NSDate dateWithTimeIntervalSinceNow:-300]), utc(expires)),
                      nameField(ca ? authority : host), spki, der(0xa3, der(0x30, join(extensions))));
    NSData *signature = CFBridgingRelease(SecKeyCreateSignature(issuer, kSecKeyAlgorithmECDSASignatureMessageX962SHA256,
                                                                (__bridge CFDataRef)tbs, NULL));
    return signature ? SEQ(tbs, algorithm, der(3, join(@[DER_BYTES("\0"), signature]))) : nil;
}

#undef DER_BYTES
#undef SEQ

static NSData *xml(NSDictionary *plist) {
    return [NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
}

static NSDictionary *keyAttributes(void) {
    return @{(__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeECSECPrimeRandom,
             (__bridge id)kSecAttrKeySizeInBits: @256, (__bridge id)kSecAttrKeyClass: (__bridge id)kSecAttrKeyClassPrivate};
}

static NSDictionary *issue(void) {
    id issuer = CFBridgingRelease(SecKeyCreateRandomKey((__bridge CFDictionaryRef)keyAttributes(), NULL));
    id server = CFBridgingRelease(SecKeyCreateRandomKey((__bridge CFDictionaryRef)keyAttributes(), NULL));
    if (!issuer || !server) return nil;
    NSString *name = [@"Retrine Local " stringByAppendingString:[NSUUID.UUID.UUIDString substringToIndex:8]];
    NSDate *expires = [NSDate dateWithTimeIntervalSinceNow:365 * 86400];
    NSData *root = certificate((__bridge SecKeyRef)issuer, (__bridge SecKeyRef)issuer, name, expires);
    NSData *leaf = certificate((__bridge SecKeyRef)server, (__bridge SecKeyRef)issuer, name, expires);
    NSData *key = CFBridgingRelease(SecKeyCopyExternalRepresentation((__bridge SecKeyRef)server, NULL));
    if (!root || !leaf || !key) return nil;
    return @{@"name":name, @"root":root, @"leaf":leaf, @"key":key, @"expires":expires};
}

static NSDictionary *credentials(BOOL allowCreation) {
    NSString *group = SGUpdaterAccessGroup();
    if (!group.length) return nil;
    NSMutableDictionary *query = [@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
                                    (__bridge id)kSecAttrAccessGroup:group,
                                    (__bridge id)kSecAttrSynchronizable:@NO,
                                    (__bridge id)kSecAttrService:@"app.retrine.local-install",
                                    (__bridge id)kSecAttrAccount:NSBundle.mainBundle.bundleIdentifier,
                                    (__bridge id)kSecReturnData:@YES} mutableCopy];
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status != errSecSuccess && status != errSecItemNotFound) return nil;
    if (result) {
        NSDictionary *saved = [NSPropertyListSerialization propertyListWithData:CFBridgingRelease(result)
                                                                        options:0 format:NULL error:nil];
        if ([saved[@"expires"] timeIntervalSinceNow] > 0) return saved;
    }
    if (!allowCreation) return nil;
    NSDictionary *fresh = issue();
    if (!fresh) return nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:fresh format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    if (!data) return nil;
    [query removeObjectForKey:(__bridge id)kSecReturnData];
    NSDictionary *values = @{(__bridge id)kSecValueData:data,
                             (__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly};
    if (status == errSecItemNotFound) {
        [query addEntriesFromDictionary:values];
        status = SecItemAdd((__bridge CFDictionaryRef)query, NULL);
    } else {
        status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)values);
    }
    return status == errSecSuccess ? fresh : nil;
}

static NSData *profile(NSDictionary *pair) {
    NSString *identifier = @"app.retrine.local-install";
    return xml(@{@"PayloadType":@"Configuration", @"PayloadVersion":@1, @"PayloadIdentifier":identifier,
                 @"PayloadUUID":NSUUID.UUID.UUIDString, @"PayloadDisplayName":pair[@"name"],
                 @"PayloadContent":@[@{@"PayloadType":@"com.apple.security.root", @"PayloadVersion":@1,
                                        @"PayloadIdentifier":[identifier stringByAppendingString:@".root"],
                                        @"PayloadUUID":NSUUID.UUID.UUIDString, @"PayloadDisplayName":pair[@"name"],
                                        @"PayloadCertificateFileName":@"Retrine.cer", @"PayloadContent":pair[@"root"]}]});
}

static sec_identity_t trustedIdentity(NSDictionary *pair) {
    if (!pair) return nil;
    id leaf = CFBridgingRelease(SecCertificateCreateWithData(NULL, (__bridge CFDataRef)pair[@"leaf"]));
    id root = CFBridgingRelease(SecCertificateCreateWithData(NULL, (__bridge CFDataRef)pair[@"root"]));
    id policy = CFBridgingRelease(SecPolicyCreateSSL(true, (__bridge CFStringRef)host));
    SecTrustRef trust = NULL;
    if (!leaf || !root || !policy ||
        SecTrustCreateWithCertificates((__bridge CFArrayRef)@[leaf,root], (__bridge SecPolicyRef)policy, &trust)) return nil;
    BOOL trusted = !SecTrustSetNetworkFetchAllowed(trust, false) && SecTrustEvaluateWithError(trust, NULL);
    CFRelease(trust);
    if (!trusted) return nil;
    id key = CFBridgingRelease(SecKeyCreateWithData((__bridge CFDataRef)pair[@"key"], (__bridge CFDictionaryRef)keyAttributes(), NULL));
    if (!key) return nil;
    id identity = CFBridgingRelease(SecIdentityCreate(NULL, (__bridge SecCertificateRef)leaf, (__bridge SecKeyRef)key));
    return identity ? sec_identity_create((__bridge SecIdentityRef)identity) : nil;
}

@interface SGOTAResponse : NSObject
@property NSData *header;
@property NSData *body;
@property NSFileHandle *file;
@property NSUInteger remaining;
@end
@implementation SGOTAResponse
@end

@interface SGOTARoutes : NSObject
@property NSURL *install;
@property NSString *manifestPath;
@property NSString *payloadPath;
@property NSData *manifest;
@property NSURL *ipa;
@end

static BOOL byteIndex(NSString *text, NSUInteger *index) {
    NSScanner *scanner = [NSScanner scannerWithString:text];
    scanner.charactersToBeSkipped = nil;
    unsigned long long number;
    if (![scanner scanUnsignedLongLong:&number] || !scanner.isAtEnd || [text hasPrefix:@"-"]) return NO;
    *index = number;
    return YES;
}

static NSRange byteRange(NSString *value, NSUInteger size) {
    if (!value) return NSMakeRange(0, size);
    if (![value hasPrefix:@"bytes="]) return NSMakeRange(0, 0);
    NSArray<NSString *> *parts = [[value substringFromIndex:6] componentsSeparatedByString:@"-"];
    if (parts.count != 2) return NSMakeRange(0, 0);
    NSUInteger first = 0, last = size - 1;
    if (!parts.firstObject.length) {
        NSUInteger suffix;
        if (!byteIndex(parts.lastObject, &suffix)) return NSMakeRange(0, 0);
        first = size - MIN(suffix, size);
    } else if (!byteIndex(parts.firstObject, &first) ||
               (parts.lastObject.length && !byteIndex(parts.lastObject, &last))) {
        return NSMakeRange(0, 0);
    }
    last = MIN(last, size - 1);
    return first > last ? NSMakeRange(0, 0) : NSMakeRange(first, last - first + 1);
}

@implementation SGOTARoutes
- (instancetype)initWithPort:(uint16_t)port app:(NSURL *)app ipa:(NSURL *)ipa {
    if (!(self = [super init])) return nil;
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfURL:[app URLByAppendingPathComponent:@"Info.plist"] error:nil];
    NSString *bundle = info[@"CFBundleIdentifier"], *version = info[@"CFBundleVersion"];
    if (!port || ![bundle isKindOfClass:NSString.class] || !bundle.length ||
        ![version isKindOfClass:NSString.class] || !version.length || !ipa.isFileURL) return nil;
    _ipa = ipa;
    NSString *base = [NSString stringWithFormat:@"https://%@:%u", host, port];
    NSString *prefix = [@"/" stringByAppendingString:NSUUID.UUID.UUIDString];
    _manifestPath = [prefix stringByAppendingString:@"/manifest.plist"];
    _payloadPath = [prefix stringByAppendingString:@"/signed.ipa"];
    NSString *url = [[base stringByAppendingString:_manifestPath] stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
    _install = [NSURL URLWithString:[@"itms-services://?action=download-manifest&url=" stringByAppendingString:url]];
    NSDictionary *asset = @{@"kind":@"software-package", @"url":[base stringByAppendingString:_payloadPath]};
    NSDictionary *meta = @{@"kind":@"software", @"bundle-identifier":bundle, @"bundle-version":version,
                           @"title":info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: bundle};
    _manifest = xml(@{@"items":@[@{@"assets":@[asset], @"metadata":meta}]});
    return _install && _manifest ? self : nil;
}

- (SGOTAResponse *)response:(NSString *)request {
    NSArray<NSString *> *lines = [request componentsSeparatedByString:@"\r\n"];
    NSArray<NSString *> *parts = [lines.firstObject componentsSeparatedByString:@" "];
    BOOL head = [parts.firstObject isEqual:@"HEAD"];
    if (parts.count != 3 || (!head && ![parts.firstObject isEqual:@"GET"])) return nil;
    SGOTAResponse *response = [SGOTAResponse new];
    NSString *status = @"200 OK", *extra = @"", *type;
    NSUInteger length;
    if ([parts[1] isEqual:_manifestPath]) {
        type = @"text/xml";
        length = _manifest.length;
        if (!head) response.body = _manifest;
    } else if ([parts[1] isEqual:_payloadPath]) {
        type = @"application/octet-stream";
        NSFileHandle *file = [NSFileHandle fileHandleForReadingFromURL:_ipa error:nil];
        unsigned long long size;
        if (![file seekToEndReturningOffset:&size error:nil] || !size) return nil;
        NSString *range;
        for (NSString *line in lines) {
            if (!line.length) break;
            if ([line.lowercaseString hasPrefix:@"range:"]) {
                range = [[line substringFromIndex:6] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                break;
            }
        }
        NSRange bytes = byteRange(range, size);
        length = bytes.length;
        extra = @"Accept-Ranges: bytes\r\n";
        if (!length) {
            status = @"416 Range Not Satisfiable";
            extra = [extra stringByAppendingFormat:@"Content-Range: bytes */%llu\r\n", size];
        } else {
            if (range) {
                status = @"206 Partial Content";
                extra = [extra stringByAppendingFormat:@"Content-Range: bytes %lu-%lu/%llu\r\n",
                         (unsigned long)bytes.location, (unsigned long)NSMaxRange(bytes) - 1, size];
            }
            if (!head) {
                if (![file seekToOffset:bytes.location error:nil]) return nil;
                response.file = file;
                response.remaining = length;
            }
        }
    } else return nil;
    NSString *header = [NSString stringWithFormat:@"HTTP/1.1 %@\r\nContent-Type: %@\r\nContent-Length: %lu\r\n%@Cache-Control: no-store\r\nConnection: close\r\n\r\n",
                        status, type, (unsigned long)length, extra];
    response.header = [header dataUsingEncoding:NSASCIIStringEncoding];
    return response;
}
@end

@interface SGOTAServer : NSObject
@property dispatch_queue_t queue;
@property nw_listener_t listener;
@property NSMutableSet<nw_connection_t> *connections;
@property SGOTARoutes *routes;
@end

@implementation SGOTAServer
- (instancetype)initWithQueue:(dispatch_queue_t)queue {
    if ((self = [super init])) {
        _queue = queue;
        _connections = [NSMutableSet set];
    }
    return self;
}

- (void)close:(nw_connection_t)connection {
    nw_connection_cancel(connection);
    [_connections removeObject:connection];
}

- (void)stop {
    dispatch_async(_queue, ^{
        if (self.listener) nw_listener_cancel(self.listener);
        self.listener = nil;
        self.routes = nil;
        for (nw_connection_t connection in self.connections) nw_connection_cancel(connection);
        [self.connections removeAllObjects];
    });
}

- (void)send:(SGOTAResponse *)response to:(nw_connection_t)connection {
    if (![_connections containsObject:connection]) return;
    NSData *data;
    if (response.header) {
        data = response.header;
        response.header = nil;
    } else if (response.body) {
        data = response.body;
        response.body = nil;
    } else if (response.remaining) {
        const NSUInteger chunkBytes = 256 * 1024;
        data = [response.file readDataUpToLength:MIN(chunkBytes, response.remaining) error:nil];
        response.remaining -= data.length;
    }
    if (!data.length) {
        [self close:connection];
        return;
    }
    BOOL final = !response.body && !response.remaining;
    dispatch_data_t chunk = dispatch_data_create(data.bytes, data.length, _queue, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    nw_connection_send(connection, chunk, final ? NW_CONNECTION_FINAL_MESSAGE_CONTEXT : NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT,
                       true, ^(nw_error_t error) {
        if (error || final) [self close:connection];
        else [self send:response to:connection];
    });
}

- (void)receive:(NSMutableData *)request from:(nw_connection_t)connection {
    const uint32_t maxHeaderBytes = 16384;
    nw_connection_receive(connection, 1, maxHeaderBytes - (uint32_t)request.length,
                          ^(dispatch_data_t data, nw_content_context_t context, bool complete, nw_error_t error) {
        if (![self.connections containsObject:connection]) return;
        if (data) [request appendData:(NSData *)data];
        NSData *delimiter = [@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];
        if ([request rangeOfData:delimiter options:0 range:NSMakeRange(0, request.length)].location != NSNotFound) {
            NSString *text = [[NSString alloc] initWithData:request encoding:NSISOLatin1StringEncoding];
            [self send:[self.routes response:text] to:connection];
        } else if (error || complete || request.length >= maxHeaderBytes) {
            [self close:connection];
        } else {
            [self receive:request from:connection];
        }
    });
}

- (void)start:(sec_identity_t)identity app:(NSURL *)app ipa:(NSURL *)ipa ready:(void (^)(NSURL *))ready {
    dispatch_async(_queue, ^{
        nw_parameters_t parameters = nw_parameters_create_secure_tcp(^(nw_protocol_options_t tls) {
            sec_protocol_options_set_local_identity(nw_tls_copy_sec_protocol_options(tls), identity);
        }, NW_PARAMETERS_DEFAULT_CONFIGURATION);
        nw_endpoint_t endpoint = nw_endpoint_create_host(host.UTF8String, "0");
        if (parameters && endpoint) {
            nw_parameters_set_local_endpoint(parameters, endpoint);
            nw_parameters_set_required_interface_type(parameters, nw_interface_type_loopback);
            self.listener = nw_listener_create(parameters);
        }
        if (!self.listener) {
            dispatch_async(dispatch_get_main_queue(), ^{ ready(nil); });
            return;
        }
        nw_listener_set_queue(self.listener, self.queue);
        __weak SGOTAServer *weak = self;
        nw_listener_set_new_connection_handler(self.listener, ^(nw_connection_t connection) {
            SGOTAServer *server = weak;
            // Bound outstanding TLS handshakes from unrelated local clients.
            const NSUInteger maxConnections = 8;
            if (!server.routes || server.connections.count >= maxConnections) {
                nw_connection_cancel(connection);
                return;
            }
            [server.connections addObject:connection];
            nw_connection_set_queue(connection, server.queue);
            nw_connection_start(connection);
            [server receive:[NSMutableData data] from:connection];
        });
        nw_listener_set_state_changed_handler(self.listener, ^(nw_listener_state_t state, nw_error_t error) {
            SGOTAServer *server = weak;
            if (!server.listener) return;
            if (state == nw_listener_state_ready) {
                if (server.routes) return;
                server.routes = [[SGOTARoutes alloc] initWithPort:nw_listener_get_port(server.listener) app:app ipa:ipa];
            } else if (state != nw_listener_state_failed && state != nw_listener_state_waiting) return;
            NSURL *url = state == nw_listener_state_ready ? server.routes.install : nil;
            dispatch_async(dispatch_get_main_queue(), ^{ ready(url); });
        });
        nw_listener_start(self.listener);
    });
}
@end

@interface SGOTAHandoff : UIViewController
@property NSURL *app;
@property NSURL *ipa;
@property (copy) void (^finished)(void);
@property dispatch_queue_t queue;
@property SGOTAServer *server;
@property UIBackgroundTaskIdentifier task;
@property UILabel *message;
@property UIButton *setup;
@property UIButton *install;
@property UIButton *share;
@property UIButton *done;
@end

@implementation SGOTAHandoff
- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithConfiguration:UIButtonConfiguration.tintedButtonConfiguration primaryAction:nil];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.numberOfLines = 0;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _task = UIBackgroundTaskInvalid;
    _queue = dispatch_queue_create("app.retrine.local-install", DISPATCH_QUEUE_SERIAL);
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    _message = [UILabel new];
    _message.numberOfLines = 0;
    _message.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _message.adjustsFontForContentSizeCategory = YES;
    _setup = [self button:SGL(@"update.ota.setup", @"Save trust profile") action:@selector(saveProfile)];
    _install = [self button:SGL(@"update.ota.install", @"Check trust and request installation") action:@selector(requestInstall)];
    _share = [self button:SGL(@"update.ota.share", @"Share signed IPA") action:@selector(exportIPA)];
    _done = [self button:SGL(@"common.done", @"Done") action:@selector(finish)];
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_message,_install,_setup,_share,_done]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40],
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:32],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-32]
    ]];
    _setup.hidden = YES;
    _message.text = SGL(@"update.ota.ready", @"Your IPA is signed. Request installation through a temporary HTTPS server on this device, or share the file.");
}

- (void)stop {
    [_server stop];
    _server = nil;
    if (_task != UIBackgroundTaskInvalid) {
        [UIApplication.sharedApplication endBackgroundTask:_task];
        _task = UIBackgroundTaskInvalid;
    }
}

- (void)cleanup {
    if (!_finished) return;
    void (^callback)(void) = _finished;
    _finished = nil;
    if (!_queue) {
        dispatch_async(dispatch_get_main_queue(), callback);
        return;
    }
    [self stop];
    dispatch_async(_queue, ^{ dispatch_async(dispatch_get_main_queue(), callback); });
}

- (void)dealloc {
    [self cleanup];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed || !self.presentingViewController) [self cleanup];
}

- (void)finish {
    [self stop];
    [self dismissViewControllerAnimated:YES completion:^{ [self cleanup]; }];
}

- (void)shareURL:(NSURL *)url from:(UIButton *)button {
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = button;
    sheet.popoverPresentationController.sourceRect = button.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)exportIPA {
    [self shareURL:_ipa from:_share];
}

- (void)unavailable {
    [self stop];
    _install.enabled = YES;
    _message.text = SGL(@"update.ota.unavailable", @"Local installation is unavailable or the request expired. Check the Home Screen before retrying, or share the signed IPA.");
}

- (void)saveProfile {
    _setup.enabled = _install.enabled = _share.enabled = NO;
    dispatch_async(_queue, ^{
        NSDictionary *pair = credentials(YES);
        NSURL *file = [self.ipa.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"Retrine.mobileconfig"];
        BOOL saved = pair && [profile(pair) writeToURL:file atomically:YES];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self.finished || self.isBeingDismissed) return;
            self.setup.enabled = self.install.enabled = self.share.enabled = YES;
            if (!saved) {
                [self unavailable];
                return;
            }
            self.message.text = [NSString stringWithFormat:SGL(@"update.ota.guide", @"Save to Files, then open the profile there. In Settings → General → VPN & Device Management, install only “%@”. In General → About → Certificate Trust Settings, enable full trust for that name. Return here and check trust. Remove the profile when no longer needed."), pair[@"name"]];
            [self shareURL:file from:self.setup];
        });
    });
}

- (void)serve:(sec_identity_t)identity {
    _setup.hidden = YES;
    _server = [[SGOTAServer alloc] initWithQueue:_queue];
    __weak SGOTAServer *session = _server;
    __weak SGOTAHandoff *weak = self;
    void (^expire)(void) = ^{
        SGOTAHandoff *owner = weak;
        if (owner.server && owner.server == session) [owner unavailable];
    };
    _task = [UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:expire];
    const int64_t lifetimeSeconds = 120;
    dispatch_after(dispatch_walltime(NULL, lifetimeSeconds * NSEC_PER_SEC), dispatch_get_main_queue(), expire);
    [_server start:identity app:_app ipa:_ipa ready:^(NSURL *url) {
        SGOTAHandoff *owner = weak;
        if (!owner.server || owner.server != session) return;
        if (!url) {
            expire();
            return;
        }
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL accepted) {
            if (!owner.server || owner.server != session) return;
            if (!accepted) {
                expire();
                return;
            }
            owner.message.text = SGL(@"update.ota.requested", @"Request sent, not confirmed. Keep this screen open during transfer. Check the Home Screen for installation. Done stops sharing locally.");
        }];
    }];
}

- (void)requestInstall {
    _install.enabled = _setup.enabled = NO;
    dispatch_async(_queue, ^{
        sec_identity_t identity = trustedIdentity(credentials(NO));
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self.finished || self.isBeingDismissed) return;
            self.setup.enabled = YES;
            if (!identity) {
                self.install.enabled = YES;
                self.setup.hidden = NO;
                self.message.text = SGL(@"update.ota.consent", @"Local installation needs a trusted root certificate. Saving a profile creates a certificate on this device for local HTTPS. Full trust affects the whole device. Only continue if you understand this change. To skip setup, share the signed IPA instead.");
                return;
            }
            [self serve:identity];
        });
    });
}
@end

void SGUpdaterDeliver(UIViewController *presenter, NSURL *ipa, NSURL *app, void (^finished)(void)) {
    SGOTAHandoff *handoff = [SGOTAHandoff new];
    handoff.app = app;
    handoff.ipa = ipa;
    handoff.finished = finished;
    handoff.modalInPresentation = YES;
    SGPresentDark(handoff);
    [presenter presentViewController:handoff animated:YES completion:nil];
}
