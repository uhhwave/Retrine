// Production Objective-C event/admission owner; Go and Spotify import admission are boundaries.
#import <unistd.h>
#import <errno.h>
#import <stdlib.h>
#import <Network/Network.h>
#import <Foundation/Foundation.h>
#import <Security/Security.h>
static BOOL keychainUnlocked;
static NSData *savedItem;
static NSMutableDictionary<NSString *, NSData *> *importFixtureStore;
static BOOL useMockKeychain;
static OSStatus mockWriteStatus = errSecSuccess;
static OSStatus mockReadStatus = errSecSuccess;
static BOOL mockCorruptNextReadAfterWrite;
static BOOL mockReadCorruptAfterWrite;
static OSStatus mockReadStatusAfterWrite = errSecSuccess;
static BOOL mockFailNextReadAfterWrite;
static OSStatus mockWriteStatusAfterFirstWrite = errSecSuccess;
static NSString *mockFaultAccount;
static dispatch_semaphore_t mockMidImportEntered, mockMidImportContinue;
static unsigned mockDeletes;
static NSMutableDictionary<NSString *, NSData *> *mockStore;
static OSStatus fixtureUpdate(CFDictionaryRef query, CFDictionaryRef attributes) {
    if (useMockKeychain) {
        if (mockWriteStatus != errSecSuccess) return mockWriteStatus;
        NSString *acct = [(__bridge NSDictionary *)query objectForKey:(__bridge id)kSecAttrAccount];
        NSData *val = [(__bridge NSDictionary *)attributes objectForKey:(__bridge id)kSecValueData];
        if (!acct || !val) return errSecParam;
        if (!mockStore || !mockStore[acct]) return errSecItemNotFound;
        mockStore[acct] = val;
        if (mockMidImportEntered && [acct isEqualToString:@"profile"]) {
            dispatch_semaphore_t entered = mockMidImportEntered;
            dispatch_semaphore_t cont = mockMidImportContinue;
            mockMidImportEntered = nil;
            mockMidImportContinue = nil;
            dispatch_semaphore_signal(entered);
            dispatch_semaphore_wait(cont, DISPATCH_TIME_FOREVER);
        }
        if (!mockFaultAccount || [acct isEqualToString:mockFaultAccount]) {
            if (mockReadStatusAfterWrite != errSecSuccess) mockFailNextReadAfterWrite = YES;
            if (mockReadCorruptAfterWrite) mockCorruptNextReadAfterWrite = YES;
            if (mockWriteStatusAfterFirstWrite != errSecSuccess) {
                mockWriteStatus = mockWriteStatusAfterFirstWrite;
                mockWriteStatusAfterFirstWrite = errSecSuccess;
            }
        }
        return errSecSuccess;
    }
    if (getenv("SGWG_TEST_IMPORT_PROFILE")) {
        NSString *acct = [(__bridge NSDictionary *)query objectForKey:(__bridge id)kSecAttrAccount];
        NSData *val = [(__bridge NSDictionary *)attributes objectForKey:(__bridge id)kSecValueData];
        if (!acct || !val) return errSecParam;
        if (!importFixtureStore) importFixtureStore = [@{@"profile": [@"offline" dataUsingEncoding:NSUTF8StringEncoding]} mutableCopy];
        if (!importFixtureStore[acct]) return errSecItemNotFound;
        importFixtureStore[acct] = val;
        return errSecSuccess;
    }
    if (!getenv("SGWG_TEST_SAVE_PASSWORD")) return errSecParam;
    savedItem = [(__bridge NSDictionary *)attributes objectForKey:(__bridge id)kSecValueData];
    return errSecSuccess;
}
static OSStatus fixtureAdd(CFDictionaryRef query, CFTypeRef *result) {
    if (useMockKeychain) {
        if (mockWriteStatus != errSecSuccess) return mockWriteStatus;
        NSString *acct = [(__bridge NSDictionary *)query objectForKey:(__bridge id)kSecAttrAccount];
        NSData *val = [(__bridge NSDictionary *)query objectForKey:(__bridge id)kSecValueData];
        if (!acct || !val) return errSecParam;
        if (!mockStore) mockStore = [NSMutableDictionary dictionary];
        mockStore[acct] = val;
        if (!mockFaultAccount || [acct isEqualToString:mockFaultAccount]) {
            if (mockReadStatusAfterWrite != errSecSuccess) mockFailNextReadAfterWrite = YES;
            if (mockReadCorruptAfterWrite) mockCorruptNextReadAfterWrite = YES;
            if (mockWriteStatusAfterFirstWrite != errSecSuccess) {
                mockWriteStatus = mockWriteStatusAfterFirstWrite;
                mockWriteStatusAfterFirstWrite = errSecSuccess;
            }
        }
        return errSecSuccess;
    }
    if (getenv("SGWG_TEST_IMPORT_PROFILE")) {
        NSString *acct = [(__bridge NSDictionary *)query objectForKey:(__bridge id)kSecAttrAccount];
        NSData *val = [(__bridge NSDictionary *)query objectForKey:(__bridge id)kSecValueData];
        if (!acct || !val) return errSecParam;
        if (!importFixtureStore) importFixtureStore = [@{@"profile": [@"offline" dataUsingEncoding:NSUTF8StringEncoding]} mutableCopy];
        importFixtureStore[acct] = val;
        return errSecSuccess;
    }
    return SecItemAdd(query, result);
}
static OSStatus fixtureItem(CFDictionaryRef query, CFTypeRef *result) {
    if (useMockKeychain) {
        if (mockFailNextReadAfterWrite) {
            mockFailNextReadAfterWrite = NO;
            return mockReadStatusAfterWrite;
        }
        if (mockReadStatus != errSecSuccess) return mockReadStatus;
        NSString *acct = [(__bridge NSDictionary *)query objectForKey:(__bridge id)kSecAttrAccount];
        NSData *val = mockStore[acct];
        if (!val) return errSecItemNotFound;
        if (mockCorruptNextReadAfterWrite) {
            mockCorruptNextReadAfterWrite = NO;
            val = [@"corrupted-profile" dataUsingEncoding:NSUTF8StringEncoding];
        }
        *result = CFBridgingRetain(val);
        return errSecSuccess;
    }
    if (getenv("SGWG_TEST_IMPORT_PROFILE")) {
        NSString *acct = [(__bridge NSDictionary *)query objectForKey:(__bridge id)kSecAttrAccount];
        if (!importFixtureStore) importFixtureStore = [@{@"profile": [@"offline" dataUsingEncoding:NSUTF8StringEncoding]} mutableCopy];
        NSData *data = importFixtureStore[acct];
        if (!data) return errSecItemNotFound;
        *result = CFBridgingRetain(data);
        return errSecSuccess;
    }
    if (getenv("SGWG_TEST_SAVE_PASSWORD")) {
        NSData *data = savedItem;
        if (!data) return errSecItemNotFound;
        *result = CFBridgingRetain(data);
        return errSecSuccess;
    }
    if (!getenv("SGWG_TEST_LOCKED_PROXY")) return SecItemCopyMatching(query, result);
    NSDictionary *attributes = (__bridge NSDictionary *)query;
    if (![attributes[(__bridge id)kSecAttrAccount] isEqual:@"proxy-password"]) return errSecItemNotFound;
    if (!keychainUnlocked) return errSecInteractionNotAllowed;
    NSDictionary *entry = @{@"identity": @[NSProcessInfo.processInfo.environment[@"SGWG_TEST_KIND"], @"127.0.0.1", @"1080", @"fixture"], @"password": @"unlock-test"};
    *result = CFBridgingRetain([NSJSONSerialization dataWithJSONObject:entry options:0 error:nil]);
    return errSecSuccess;
}
#define SecItemCopyMatching fixtureItem
#define SecItemUpdate fixtureUpdate
#define SecItemAdd fixtureAdd
static BOOL clearedService;
static OSStatus fixtureDelete(CFDictionaryRef raw) {
    NSDictionary *query = (__bridge NSDictionary *)raw;
    if (![query[(__bridge id)kSecClass] isEqual:(__bridge id)kSecClassGenericPassword] ||
        ![query[(__bridge id)kSecAttrService] isEqual:@"Vitrine.WireGuard"]) return errSecParam;
    if (useMockKeychain) {
        mockDeletes++;
        NSString *acct = query[(__bridge id)kSecAttrAccount];
        if (acct) [mockStore removeObjectForKey:acct];
        else [mockStore removeAllObjects];
        return errSecSuccess;
    }
    if (getenv("SGWG_TEST_IMPORT_PROFILE") && importFixtureStore) {
        NSString *acct = query[(__bridge id)kSecAttrAccount];
        if (acct) [importFixtureStore removeObjectForKey:acct];
        else [importFixtureStore removeAllObjects];
    }
    if (!query[(__bridge id)kSecAttrAccount]) clearedService = YES;
    return errSecSuccess;
}
#define SecItemDelete fixtureDelete
static dispatch_source_t recoveryTimer, pauseDebounceTimer;
static dispatch_queue_t gQueue;
static dispatch_block_t tick, pauseDebounceTick;
static dispatch_time_t nextFire = DISPATCH_TIME_FOREVER;
static dispatch_time_t pauseDebounceFire = DISPATCH_TIME_FOREVER;
static uint64_t repeat;
static dispatch_source_t fixtureSource(dispatch_source_type_t type, uintptr_t handle, unsigned long mask, dispatch_queue_t queue) {
    dispatch_source_t source = dispatch_source_create(type, handle, mask, queue);
    if (type == DISPATCH_SOURCE_TYPE_TIMER && queue == gQueue) {
        if (!recoveryTimer) recoveryTimer = source;
        else if (!pauseDebounceTimer) pauseDebounceTimer = source;
    }
    return source;
}
static void fixtureTimer(dispatch_source_t source, dispatch_time_t first, uint64_t interval, uint64_t leeway) {
    if (source == recoveryTimer) {
        nextFire = first;
        repeat = interval;
        return;
    }
    if (source == pauseDebounceTimer) {
        pauseDebounceFire = first;
        return;
    }
    dispatch_source_set_timer(source, first, interval, leeway);
}
// Advance to the next scheduled deadline without waiting for wall time.
static unsigned fireRecovery(void) {
    if (!tick || nextFire == DISPATCH_TIME_FOREVER) return 0;
    if (repeat == DISPATCH_TIME_FOREVER) nextFire = DISPATCH_TIME_FOREVER;
    tick();
    return 1;
}
static unsigned firePauseDebounce(void) {
    if (!pauseDebounceTick || pauseDebounceFire == DISPATCH_TIME_FOREVER) return 0;
    pauseDebounceFire = DISPATCH_TIME_FOREVER;
    pauseDebounceTick();
    return 1;
}
static void fixtureHandler(dispatch_source_t source, dispatch_block_t handler) {
    if (source == recoveryTimer) tick = [handler copy];
    else if (source == pauseDebounceTimer) pauseDebounceTick = [handler copy];
    else dispatch_source_set_event_handler(source, handler);
}
#define dispatch_source_set_timer fixtureTimer
#define dispatch_source_create fixtureSource
#define dispatch_source_set_event_handler fixtureHandler
static int fixtureDup(int fd) {
    static int failed;
    if (getenv("SGWG_TEST_FD_LIMIT") && !failed++) { errno = EMFILE; return -1; }
    return dup(fd);
}
#define dup fixtureDup
// Path delivery is driven by the fixture, never by the Mac's actual Wi-Fi.
static dispatch_queue_t fixtureMonitorQueue;
static nw_path_monitor_update_handler_t fixtureMonitorHandler;
static BOOL fixtureMonitorStarted;
static void fixtureMonitorSetQueue(nw_path_monitor_t monitor, dispatch_queue_t queue) {
    fixtureMonitorQueue = queue;
    nw_path_monitor_set_queue(monitor, queue);
}
static void fixtureMonitorSetHandler(nw_path_monitor_t monitor, nw_path_monitor_update_handler_t handler) {
    fixtureMonitorHandler = [handler copy];
    nw_path_monitor_set_update_handler(monitor, handler);
}
static void fixtureMonitorStart(nw_path_monitor_t monitor) {
    (void)monitor;
    fixtureMonitorStarted = YES;
}
#define nw_path_monitor_set_queue fixtureMonitorSetQueue
#define nw_path_monitor_set_update_handler fixtureMonitorSetHandler
#define nw_path_monitor_start fixtureMonitorStart
#import <mach-o/dyld.h>
#import <stdatomic.h>
static atomic_uint nativeScans;
static unsigned scansAtRegistration;
static void (*registeredAdd)(const struct mach_header *, intptr_t);
static void (*registeredRemove)(const struct mach_header *, intptr_t);
static void registerImages(void (*callback)(const struct mach_header *, intptr_t)) {
    if (getenv("SGWG_TEST_REPLAY")) {
        registeredAdd = callback;
        scansAtRegistration = nativeScans;
        for (int i = 0; i < 600; i++) callback(NULL, 0);
    } else _dyld_register_func_for_add_image(callback);
}
#define _dyld_register_func_for_add_image registerImages
static void registerRemovals(void (*callback)(const struct mach_header *, intptr_t)) {
    if (getenv("SGWG_TEST_REPLAY")) registeredRemove = callback;
    else _dyld_register_func_for_remove_image(callback);
}
#define _dyld_register_func_for_remove_image registerRemovals
#import "Shared/WireGuard/SGWGCredentials.h"
__attribute__((constructor)) static void seedProxyFixture(void) {
    if (!getenv("SGWG_TEST_LOCKED_PROXY")) return;
    @autoreleasepool {
        keychainUnlocked = getenv("SGWG_TEST_UNLOCKED") != NULL;
        [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGWGDefaultsKey:
            @{@"host": @"127.0.0.1", @"port": @"1080", @"username": @"fixture"}} forName:NSArgumentDomain];
    }
}
#import "Shared/WireGuard/SGWGCore.m"
#undef nw_path_monitor_set_queue
#undef nw_path_monitor_set_update_handler
#undef nw_path_monitor_start
#undef dispatch_source_set_timer
#undef dispatch_source_create
#undef dispatch_source_set_event_handler
#undef dup
#undef SecItemCopyMatching
#undef SecItemUpdate
#undef SecItemAdd
#undef SecItemDelete

static unsigned notices, rebinds, pauseCalls, resumeCalls;
static int lastPausedArg = -1;
static BOOL offlineAutoStartResultSet;
static BOOL offlineStartAvailableFirst;
static enum SGWGStartResult offlineAutoStartResult = SGWGStarted;
static dispatch_semaphore_t offlineStartEntered, offlineStartContinue;
static const char *offlineStatusJSON = "{\"running\":false}";
static BOOL presenterAvailable;
static dispatch_block_t presentedNotice;
static BOOL admitted = YES, patches = YES;
static atomic_bool sharedImageLoaded;
static atomic_uint starts, stops, transports, admissions;
static dispatch_semaphore_t handoff, releaseHandoff;
static dispatch_semaphore_t oldProfileRead, finishOldAttempt;
static int sessionPort;
static CreateSocksFn realCreateSocks;
static CreateHTTPConnectFn realCreateHTTP;
static SetUserPassFn realSetUserPass;
static BOOL usedHTTP, usedTLS, usedCredentials;
static NSURLSessionConfiguration *earlyConfiguration;
static NSURLSession *earlySession;
static void *recordSocksEndpoint(void *endpoint) {
    sessionPort = nw_endpoint_get_port((__bridge nw_endpoint_t)endpoint);
    usedHTTP = usedTLS = usedCredentials = NO;
    return realCreateSocks(endpoint);
}
static void *recordHTTPEndpoint(void *endpoint, void *tls) {
    sessionPort = nw_endpoint_get_port((__bridge nw_endpoint_t)endpoint);
    usedHTTP = YES;
    usedTLS = tls != NULL;
    usedCredentials = NO;
    return realCreateHTTP(endpoint, tls);
}
static void recordUserPass(void *config, const char *user, const char *pass) {
    usedCredentials = user && *user && pass && *pass;
    realSetUserPass(config, user, pass);
}
static dispatch_semaphore_t admissionEntered, admissionContinue;
#define CHECK(value) do { if (!(value)) { fprintf(stderr, "FAIL readiness:%d %s\n", __LINE__, #value); exit(1); } } while (0)

static void checkExternalRoute(NSURLSessionConfiguration *configuration, BOOL blocked) {
    NSArray *proxies = [configuration valueForKey:@"proxyConfigurations"];
    CHECK(proxies.count == 1 && !pGetFailover((__bridge void *)proxies.firstObject));
    CHECK(sessionPort == (blocked ? 1 : 1080));
    CHECK(usedHTTP == (!blocked && ![gKind isEqual:SGWGKindSOCKS5]));
    CHECK(usedTLS == (!blocked && [gKind isEqual:SGWGKindHTTPS]));
    CHECK(usedCredentials == (!blocked && (getenv("SGWG_TEST_LOCKED_PROXY") || getenv("SGWG_TEST_SAVE_PASSWORD"))));
}

BOOL SGWGInstallNativePatches(void) {
    if (++nativeScans == 1 && getenv("SGWG_TEST_EARLY")) {
        CHECK(!SGWGReady() && !SGWGCreateNativeProxyConfig());
        realCreateSocks = pCreateSocks;
        realCreateHTTP = pCreateHTTPConnect;
        realSetUserPass = pSetUserPass;
        pCreateSocks = recordSocksEndpoint;
        pCreateHTTPConnect = recordHTTPEndpoint;
        pSetUserPass = recordUserPass;
        earlyConfiguration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        BOOL blocked = getenv("SGWG_TEST_DELAY_ADMISSION") || getenv("SGWG_TEST_REFUSED") ||
            (getenv("SGWG_TEST_LOCKED_PROXY") && !keychainUnlocked);
        checkExternalRoute(earlyConfiguration, blocked);
        NSString *mode = TestEnv(@"SGWG_TEST_EARLY");
        if ([mode isEqual:@"shared"]) earlySession = NSURLSession.sharedSession;
        else if ([mode isEqual:@"session"])
            earlySession = [NSURLSession sessionWithConfiguration:earlyConfiguration delegate:nil delegateQueue:nil];
        else CHECK([mode isEqual:@"config"]);
        if (earlySession) checkExternalRoute(earlySession.configuration, blocked);
    }
    return patches;
}
BOOL SGWGIsSupportedVersion(void) { return admitted; }
BOOL SGWGCheckAdmission(BOOL *pendingImages) {
    ++admissions;
    BOOL ready = SGWGAdmissionReady();
    if (pendingImages) *pendingImages = !ready && !sharedImageLoaded && getenv("SGWG_TEST_DELAY_ADMISSION") != NULL;
    return ready;
}
SGWGAdmissionStatus SGWGInspectAdmission(void) {
    BOOL pending = NO;
    if (SGWGCheckAdmission(&pending)) return SGWGAdmissionOK;
    return pending ? SGWGAdmissionPendingImages : SGWGAdmissionImageUUIDMismatch;
}
BOOL SGWGAdmissionReady(void) {
    BOOL result = admitted && !getenv("SGWG_TEST_REFUSED") && (!getenv("SGWG_TEST_DELAY_ADMISSION") || sharedImageLoaded);
    if (admissionEntered) {
        dispatch_semaphore_signal(admissionEntered);
        dispatch_semaphore_wait(admissionContinue, DISPATCH_TIME_FOREVER);
    }
    return result;
}
void SGWGInstallTransportPatches(void) { ++transports; }
NSArray *SGWGNativeReportLines(void) { return @[]; }
NSArray *SGWGTransportReportLines(void) { return @[]; }
NSArray *SGWGScanTransportClasses(void) { return @[]; }
NSArray *SGWGAdmissionReportLines(void) { return @[]; }
void SGWGNotifyRecovery(void) {
    notices++;
    BOOL restart;
    dispatch_block_t completion = SGWGRecoveryPresentationCompletion(&restart);
    CHECK(restart == SGWGReady());
    if (presenterAvailable) {
        presentedNotice = completion;
        CHECK(presentedNotice);
        presentedNotice();
    }
}
int SGWGRebind(void) { rebinds++; return 0; }
int SGWGSetPaused(int paused) {
    lastPausedArg = paused;
    if (paused) pauseCalls++;
    else resumeCalls++;
    return 0;
}
static void unexpected(void) { fputs("FAIL unexpected profile/Go status access\n", stderr); exit(1); }
char *SGWGInspect(char *text) {
    if (useMockKeychain) {
        if (!strcmp(text, "working") || !strcmp(text, "profile-a") || !strcmp(text, "profile-b"))
            return strdup("{\"ok\":true}");
        return strdup("{\"ok\":false,\"error\":\"invalid profile\"}");
    }
    if (getenv("SGWG_TEST_IMPORT_PROFILE") && !strcmp(text, "working")) return strdup("{\"ok\":true}");
    unexpected(); return NULL;
}
enum SGWGStartResult SGWGStart(char *text, char *user, char *pass, int fd) {
    if (!getenv("SGWG_TEST_DELAY_ADMISSION")) unexpected();
    struct sockaddr_in address;
    socklen_t size = sizeof(address);
    CHECK(getsockname(fd, (struct sockaddr *)&address, &size) == 0);
    if (sessionPort > 0) CHECK(ntohs(address.sin_port) == sessionPort);
    CHECK(fd != gListenerFD);
    unsigned attempt = ++starts;
    if (getenv("SGWG_TEST_OFFLINE_PAUSE")) {
        CHECK(!ProxyAdmitted());
        enum SGWGStartResult res = offlineAutoStartResultSet ? offlineAutoStartResult : SGWGStarted;
        BOOL availableFirst = offlineStartAvailableFirst;
        offlineStartAvailableFirst = NO;
        if (availableFirst && res == SGWGStarted) {
            CHECK(listen(fd, 1) == 0);
            close(fd);
            EngineChanged(SGWGEngineAvailable);
        }
        if (offlineStartEntered) {
            dispatch_semaphore_t entered = offlineStartEntered;
            dispatch_semaphore_t cont = offlineStartContinue;
            offlineStartEntered = nil;
            offlineStartContinue = nil;
            dispatch_semaphore_signal(entered);
            dispatch_semaphore_wait(cont, DISPATCH_TIME_FOREVER);
        }
        if (availableFirst && res == SGWGStarted) {
            return SGWGStarted;
        }
        if (res != SGWGStarted) {
            close(fd);
            return res;
        }
        CHECK(listen(fd, 1) == 0);
        close(fd);
        EngineChanged(SGWGEngineAvailable);
        return SGWGStarted;
    }
    if (getenv("SGWG_TEST_IMPORT_PROFILE"))
        CHECK(!strcmp(text, attempt == 1 ? "offline" : "working"));
    CHECK(!ProxyAdmitted());
    if (attempt == 1 && oldProfileRead) {
        dispatch_semaphore_signal(oldProfileRead);
        dispatch_semaphore_wait(finishOldAttempt, DISPATCH_TIME_FOREVER);
    }
    if ((attempt == 1 && !getenv("SGWG_TEST_FD_LIMIT") && !getenv("SGWG_TEST_OLD_SUCCEEDS")) || getenv("SGWG_TEST_INVALID")) {
        close(fd);
        return getenv("SGWG_TEST_INVALID") ? SGWGStartRefused : SGWGStartNetworkUnavailable;
    }
    CHECK(listen(fd, 1) == 0);
    close(fd);
    EngineChanged(SGWGEngineAvailable);
    dispatch_semaphore_signal(handoff);
    dispatch_semaphore_wait(releaseHandoff, DISPATCH_TIME_FOREVER);
    return SGWGStarted;
}
void SGWGStop(void) { ++stops; }
char *SGWGStatus(void) {
    if (getenv("SGWG_TEST_OFFLINE_PAUSE")) return strdup(offlineStatusJSON);
    unexpected(); return NULL;
}
char *SGWGLookup(char *host) { unexpected(); return NULL; }
char *SGWGResolve(char *host) { unexpected(); return NULL; }
char *SGWGRedact(char *text) {
    if (getenv("SGWG_TEST_OFFLINE_PAUSE")) return strdup(text ?: "");
    unexpected(); return NULL;
}
void SGWGFree(char *text) { free(text); }
void SGWGSetStateCallback(uintptr_t callback, uintptr_t gate) { if (!getenv("SGWG_TEST_DELAY_ADMISSION") || !gate) unexpected(); }

static void drain(void) { dispatch_sync(gQueue, ^{}); }

static void imageBurst(void) {
    for (int i = 0; i < 100; ++i) {
        registeredRemove(NULL, 0);
        registeredAdd(NULL, 0);
    }
}

static void checkImageBursts(void) {
    drain();
    CHECK(registeredAdd && registeredRemove && scansAtRegistration > 0);
    CHECK(!SGWGReady() && gAdmissionPending && !gBlockAll);
    sharedImageLoaded = true;
    registeredAdd(NULL, 0);
    dispatch_sync(gQueue, ^{
        CHECK(!SGWGReady() && !gAdmissionPending && !gBlockAll);
        CHECK(fireRecovery() == 1 && SGWGReady()); // start still pending, even without a rescan
    });

    unsigned before = nativeScans;
    dispatch_sync(gQueue, ^{
        registeredRemove(NULL, 0);
        CHECK(!SGWGReady());
        SGWGRefreshReadiness(); // independent refresh with an image worker already queued
        CHECK(SGWGReady());
        registeredAdd(NULL, 0);
        CHECK(!SGWGReady());
        imageBurst();
    });
    drain();
    CHECK(nativeScans == before + 2 && SGWGReady()); // one direct pass, one image pass

    before = nativeScans;
    admissionEntered = dispatch_semaphore_create(0);
    admissionContinue = dispatch_semaphore_create(0);
    dispatch_sync(gQueue, ^{ imageBurst(); CHECK(!SGWGReady()); });
    CHECK(!dispatch_semaphore_wait(admissionEntered, dispatch_time(DISPATCH_TIME_NOW, 3*NSEC_PER_SEC)));
    // Queue this observation ahead of any successor. Admission has already
    // sampled "present", but its generation is about to become stale.
    dispatch_async(gQueue, ^{
        CHECK(!SGWGReady() && nativeScans == before + 1);
        admissionEntered = admissionContinue = nil;
    });
    sharedImageLoaded = false;
    imageBurst();
    registeredRemove(NULL, 0);
    dispatch_semaphore_signal(admissionContinue);
    drain();
    CHECK(nativeScans == before + 2 && !SGWGReady() && gAdmissionPending && !gBlockAll);
    sharedImageLoaded = true;
    registeredAdd(NULL, 0);
    drain();
    CHECK(SGWGReady());
    admitted = NO;
    registeredAdd(NULL, 0);
    drain();
    CHECK(!SGWGReady() && gBlockAll && !gAdmissionPending);
    puts("PASS image bursts coalesce, stale pass cannot publish, missing target recovers, mismatch refuses");
}
static void checkPublishedSink(void) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in addr = {.sin_len = sizeof(addr), .sin_family = AF_INET,
        .sin_port = htons(sessionPort), .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    CHECK(fd >= 0 && bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0 && errno == EADDRINUSE);
    struct timeval timeout = {.tv_sec = 2};
    CHECK(!setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout)));
    CHECK(!connect(fd, (struct sockaddr *)&addr, sizeof(addr)));
    char b;
    CHECK(read(fd, &b, 1) == 0);
    close(fd);
}
static void waitFor(BOOL (^predicate)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (deadline.timeIntervalSinceNow > 0) {
        __block BOOL ok;
        dispatch_sync(gQueue, ^{ ok = predicate(); });
        if (ok) return;
        usleep(1000);
    }
    CHECK(NO);
}

static void checkLyricsRouting(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id saved = [defaults objectForKey:@"spotifyglass.wireguard"];
    NSArray *genius = @[@"https://genius.com/api/search/song?q=test", @"https://genius.com/songs/123/embed.js"];
    NSArray *other = @[@"https://lrclib.net/api/get", @"https://pipe.deezer.com/api",
        @"https://lrc.red/s/test.ttml", @"https://m.bugs.co.kr/api/getSearchList",
        @"https://lyrics-api.binimum.org/", @"https://music.bugs.co.kr/player/lyrics/T/123",
        @"https://auth.deezer.com/login/arl", @"https://api.deezer.com/search",
        @"https://www.genie.co.kr/search/searchMain", @"https://dn.genie.co.kr/app/purchase/get_msl.asp",
        @"https://krcs.kugou.com/search", @"https://lyrics.kugou.com/download",
        @"https://lyricsplus.binimum.org/v2/lyrics/get", @"https://api.liriqo-alfarrizi.my.id/v1/lyrics",
        @"https://api.lrcmux.dev/get", @"https://itunes.apple.com/search", @"https://lyrics.paxsenix.org/apple-music/lyrics",
        @"https://apic-appmobile.musixmatch.com/ws/1.1/", @"https://music.163.com/api/",
        @"https://p1.petitlyrics.com/api/GetPetitLyricsData.php", @"https://u.y.qq.com/cgi-bin/musicu.fcg",
        @"https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg",
        @"https://api.spicylyrics.org/v1/lyrics/", @"https://unison.boidu.dev/lyrics"];
    NSArray *protected = @[@"https://spclient.wg.spotify.com/color-lyrics/v2/track/123",
        @"https://api.spotify.com/", @"https://example.com/", @"https://genius.com.evil.tld/",
        @"https://xgenius.com/", @"https://www.genius.com/", @"https://genius.com./",
        @"http://genius.com/api/search/song", @"https://127.0.0.1/", @"https://localhost/",
        @"https://developers.spicylyrics.org/dashboard", @"https://y.qq.com/",
        @"https://unknown-lyrics-files.example/song.ttml", @"https://user:pass@genius.com/",
        @"https://genius.com:444/", @"http://c.y.qq.com/", @"https://c.y.qq.com:444/"];
    Class direct = NSClassFromString(@"SGWGLyricsDirectProtocol");
    for (NSInteger mode = 0; mode <= 2; mode++) {
        [defaults setObject:@{@"lyricsRoute": @(mode)} forKey:@"spotifyglass.wireguard"];
        for (NSNumber *ready in @[@NO, @YES]) {
            gReady = ready.boolValue; gEngineReady = ready.boolValue;
            for (NSString *url in [genius arrayByAddingObjectsFromArray:[other arrayByAddingObjectsFromArray:protected]]) {
                NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
                CHECK(![direct canInitWithRequest:request]);
                CHECK([SGWGUnavailableProtocol canInitWithRequest:request] == !ready.boolValue);
                SGLyricsMarkRequest(request);
                BOOL expected = (mode == 1 && [genius containsObject:url]) ||
                                (mode == 2 && ![protected containsObject:url]);
                CHECK([direct canInitWithRequest:request] == expected);
                CHECK([SGWGUnavailableProtocol canInitWithRequest:request] == (!ready.boolValue && !expected));
                CHECK([SGWGBlockedURLProtocol canInitWithRequest:request] == !expected);
            }
        }
    }
    CHECK(SGLyricsBiniFileURLAllowed([NSURL URLWithString:@"https://lrc.red/s/test.ttml"]));
    CHECK(!SGLyricsBiniFileURLAllowed([NSURL URLWithString:@"https://api.deezer.com/test.ttml"]));
    CHECK(!SGLyricsBiniFileURLAllowed([NSURL URLWithString:@"https://lrc.red.evil.tld/test.ttml"]));
    NSMutableURLRequest *changed = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://genius.com/api/search/song"]];
    SGLyricsMarkRequest(changed);
    changed.URL = [NSURL URLWithString:@"https://api.deezer.com/search"];
    CHECK(![direct canInitWithRequest:changed]);
    if (saved) [defaults setObject:saved forKey:@"spotifyglass.wireguard"];
    else [defaults removeObjectForKey:@"spotifyglass.wireguard"];
    puts("PASS lyrics modes, exact HTTPS hosts, lookalikes, Spotify isolation and unavailable guards");
}

@interface LyricsOriginFixture : NSURLProtocol
@end
@implementation LyricsOriginFixture
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    if ([self.request.URL.path isEqualToString:@"/redirect"]) {
        NSURLRequest *next = [NSURLRequest requestWithURL:[NSURL URLWithString:@"https://api.spotify.com/redirect-target"]];
        NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:302 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Location": next.URL.absoluteString}];
        [self.client URLProtocol:self wasRedirectedToRequest:next redirectResponse:response];
    } else {
        NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{}];
        [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        [self.client URLProtocol:self didLoadData:[@"direct origin" dataUsingEncoding:NSUTF8StringEncoding]];
        [self.client URLProtocolDidFinishLoading:self];
    }
}
- (void)stopLoading {}
@end

static id (*fixtureSessionPredecessor)(id, SEL, id, id, id);
static unsigned directSessions;
static id fixtureSession(id receiver, SEL selector, NSURLSessionConfiguration *config, id delegate, id queue) {
    if (objc_getAssociatedObject(config, &kLyricsDirectConfiguration)) {
        directSessions++;
        CHECK(!config.URLCache && !config.HTTPCookieStorage && !config.URLCredentialStorage && !config.HTTPShouldSetCookies);
        CHECK(config.connectionProxyDictionary.count == 0);
        CHECK([((id (*)(id, SEL))objc_msgSend)(config, sProxyConfigurations) count] == 0);
        config.protocolClasses = @[LyricsOriginFixture.class];
    }
    return fixtureSessionPredecessor(receiver, selector, config, delegate, queue);
}

static void checkLyricsSessions(void) {
    CHECK(InstallSessionHooks());
    fixtureSessionPredecessor = origSessionDelegate;
    origSessionDelegate = fixtureSession;
    gBlockAll = YES; gReady = NO; gEngineReady = NO;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id saved = [defaults objectForKey:@"spotifyglass.wireguard"];
    NSURLSession *session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
    // One existing session, changed preferences: test selection and forwarding,
    // not just the matcher. Only the external origin is replaced.
    for (NSArray *example in @[
        @[@0, @"https://genius.com/api/search/song", @NO],
        @[@1, @"https://genius.com/api/search/song", @YES],
        @[@1, @"https://genius.com/songs/123/embed.js", @YES],
        @[@1, @"https://lrclib.net/api/get", @NO],
        @[@2, @"https://lrclib.net/api/get", @YES],
        @[@2, @"https://api.spotify.com/", @NO],
        @[@2, @"https://genius.com.evil.tld/", @NO],
        @[@1, @"https://genius.com/redirect", @NO],
        @[@0, @"https://genius.com/api/search/song", @NO],
    ]) {
        SGWGSetSettingLyricsRoute([example[0] integerValue]);
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block NSData *body; __block NSError *failure;
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:example[1]] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:5];
        SGLyricsMarkRequest(request);
        [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            body = data; failure = error; dispatch_semaphore_signal(done);
        }] resume];
        CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
        if ([example[2] boolValue]) {
            CHECK(!failure && [[[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding] isEqualToString:@"direct origin"]);
        } else {
            CHECK(failure.code == NSURLErrorNotConnectedToInternet && body.length == 0);
        }
    }
    [session invalidateAndCancel];
    CHECK(directSessions == 1);
    origSessionDelegate = fixtureSessionPredecessor;
    if (saved) [defaults setObject:saved forKey:@"spotifyglass.wireguard"];
    else [defaults removeObjectForKey:@"spotifyglass.wireguard"];
    puts("PASS existing session switches routes live; unavailable direct forwarding; redirected Spotify remains blocked");
}

static void checkStaleRefresh(void) {
    for (NSNumber *event in @[@1, @2, @0]) {
        patches = YES;
        gHandedOff = true;
        EngineChanged(1);
        drain();
        CHECK(SGWGReady());
        admissionEntered = dispatch_semaphore_create(0);
        admissionContinue = dispatch_semaphore_create(0);
        dispatch_semaphore_t refreshed = dispatch_semaphore_create(0);
        dispatch_semaphore_t finish = dispatch_semaphore_create(0);
        dispatch_async(gQueue, ^{
            SGWGRefreshReadiness();
            dispatch_semaphore_signal(refreshed);
            // Inspect the old publication before any queued recovery can overwrite it.
            dispatch_semaphore_wait(finish, DISPATCH_TIME_FOREVER);
        });
        dispatch_semaphore_wait(admissionEntered, DISPATCH_TIME_FOREVER);
        EngineChanged(2);
        patches = NO;
        ImageChanged(NULL, 0);
        if (event.intValue != 2) EngineChanged(event.intValue);
        CHECK(!SGWGReady());
        dispatch_semaphore_signal(admissionContinue);
        dispatch_semaphore_wait(refreshed, DISPATCH_TIME_FOREVER);
        CHECK(!SGWGReady());
        admissionEntered = admissionContinue = nil;
        dispatch_semaphore_signal(finish);
        drain();
        CHECK(!SGWGReady());
        patches = YES;
        ImageChanged(NULL, 0);
        gHandedOff = true;
        EngineChanged(1);
        drain();
        CHECK(SGWGReady());
    }
    puts("PASS in-flight guard validation cannot restore readiness across recovery, unavailable or stopped events");
}

static void checkOfflinePauseLifecycle(void) {
    drain();
    CHECK(!SGWGAdmissionReady() && !SGWGReady());
    realCreateSocks = pCreateSocks;
    pCreateSocks = recordSocksEndpoint;
    NSURLSession *early = NSURLSession.sharedSession;
    CHECK([[early.configuration valueForKey:@"proxyConfigurations"] count] == 1 && sessionPort > 1);

    // 1. Unknown -> offline before startup defers bootstrap AFTER admission & profile validation.
    dispatch_sync(gQueue, ^{ PathUpdated(@"offline", NO); });
    CHECK(starts == 0 && !SGWGHealthy() && SGWGCurrentState() == SGWGStateBlocked);
    sharedImageLoaded = true;
    ImageChanged(NULL, 0);
    dispatch_sync(gQueue, ^{ CHECK(fireRecovery() == 1); });
    drain();
    CHECK(starts == 0 && !SGWGReady() && SGWGHealthy());
    CHECK(SGWGCurrentState() == SGWGStatePaused && SGWGCurrentFailureReason() == SGWGFailureNone);
    CHECK(SGWGRecoveryPresentationCompletion(NULL) == nil && notices == 0);
    dispatch_sync(gQueue, ^{ CHECK(fireRecovery() == 0); });
    NSString *deferredReport = SGWGDiagnosticsReport(nil);
    CHECK([deferredReport containsString:@"state: paused (offline)"]);
    CHECK([deferredReport containsString:@"engine: paused (offline; not started until network returns)"]);

    // Foreground & manual rebind are suppressed while offline.
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationWillEnterForegroundNotification" object:nil];
    SGWGRequestRebind(@"manual");
    drain();
    CHECK(starts == 0 && rebinds == 0 && resumeCalls == 0);

    // 2. Coming online starts the deferred engine on the reserved port.
    offlineAutoStartResultSet = YES;
    offlineAutoStartResult = SGWGStarted;
    dispatch_sync(gQueue, ^{ PathUpdated(@"wifi", YES); });
    waitFor(^BOOL{ return !gStarting && SGWGReady(); });
    CHECK(starts == 1 && SGWGCurrentState() == SGWGStateRunning && SGWGCurrentFailureReason() == SGWGFailureNone);
    CHECK(notices == 0 && gListenerFD >= 0 && !gBlockAll);

    // 3. Online -> offline arms 2s debounce without pausing; Wi-Fi <-> cellular handoff cancels debounce and rebinds.
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(gPauseDebounceArmed && pauseDebounceFire != DISPATCH_TIME_FOREVER);
        CHECK(SGWGReady() && SGWGCurrentState() == SGWGStateRunning && pauseCalls == 0);
        // Repeated offline updates do not collapse debounce into immediate pause.
        PathUpdated(@"offline", NO);
        CHECK(gPauseDebounceArmed && SGWGReady() && pauseCalls == 0);
        PathUpdated(@"cell", YES);
        CHECK(!gPauseDebounceArmed && pauseDebounceFire == DISPATCH_TIME_FOREVER);
    });
    drain();
    CHECK(pauseCalls == 0 && rebinds == 1 && SGWGReady() && SGWGCurrentState() == SGWGStateRunning);

    // Brief drop returning to the SAME interface before debounce cancels debounce and still rebinds.
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(gPauseDebounceArmed);
        PathUpdated(@"cell", YES);
        CHECK(!gPauseDebounceArmed);
    });
    drain();
    CHECK(pauseCalls == 0 && rebinds == 2 && SGWGReady());

    // 4. Confirmed offline pause when debounce fires: fail-closed, healthy, no recovery timer/alerts, port kept.
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(gPauseDebounceArmed);
        CHECK(firePauseDebounce() == 1);
        CHECK(!gPauseDebounceArmed && gOfflinePaused);
        CHECK(fireRecovery() == 0);
    });
    CHECK(!SGWGReady() && SGWGHealthy() && SGWGCurrentState() == SGWGStatePaused);
    CHECK(SGWGCurrentFailureReason() == SGWGFailureNone && pauseCalls == 1 && lastPausedArg == 1);
    CHECK(notices == 0 && SGWGRecoveryPresentationCompletion(NULL) == nil && gListenerFD >= 0 && !gBlockAll);
    offlineStatusJSON = "{\"running\":true,\"paused\":true,\"handshakeAgeSec\":999,\"wgRxBytes\":10,\"wgTxBytes\":20,\"uptimeSec\":30}";
    NSString *pausedReport = SGWGDiagnosticsReport(nil);
    CHECK([pausedReport containsString:@"wireguard.handshake: paused (offline)"]);
    CHECK(![pausedReport containsString:@"999 s ago"]);

    // Foreground/manual rebind stay suppressed while paused.
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationWillEnterForegroundNotification" object:nil];
    SGWGRequestRebind(@"foreground");
    drain();
    CHECK(rebinds == 2 && resumeCalls == 0 && !SGWGReady() && SGWGCurrentState() == SGWGStatePaused);

    // 5. Resume requires positive Go availability ack (even if Go never published SGWGEnginePaused!).
    dispatch_sync(gQueue, ^{ PathUpdated(@"cell", YES); });
    drain();
    CHECK(resumeCalls == 1 && lastPausedArg == 0 && SGWGCurrentState() == SGWGStateStarting);
    CHECK(!SGWGReady() && !SGWGHealthy());
    // An extra refresh or stale SGWGEnginePaused cannot reopen readiness or revert state to Paused.
    dispatch_sync(gQueue, ^{ SGWGRefreshReadiness(); });
    CHECK(!SGWGReady() && SGWGCurrentState() == SGWGStateStarting);
    EngineChanged(SGWGEnginePaused);
    drain();
    CHECK(!SGWGReady() && SGWGCurrentState() == SGWGStateStarting);
    EngineChanged(SGWGEngineAvailable);
    drain();
    CHECK(SGWGReady() && SGWGHealthy() && SGWGCurrentState() == SGWGStateRunning && notices == 0);

    // 6. Real structural failure during pause overrides healthy pause, and recovery invalidates stale UIKit completion.
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(firePauseDebounce() == 1);
    });
    EngineChanged(SGWGEnginePaused);
    drain();
    CHECK(SGWGCurrentState() == SGWGStatePaused && SGWGHealthy() && notices == 0);
    EngineChanged(SGWGEngineUnavailable);
    drain();
    CHECK(SGWGCurrentState() == SGWGStateFailed && !SGWGHealthy());
    CHECK(SGWGCurrentFailureReason() == SGWGFailureEngineRuntimeUnavailable && notices == 1);
    dispatch_block_t staleCompletion = SGWGRecoveryPresentationCompletion(NULL);
    CHECK(staleCompletion != nil);
    EngineChanged(SGWGEnginePaused);
    drain();
    CHECK(SGWGCurrentState() == SGWGStatePaused && SGWGHealthy() && SGWGCurrentFailureReason() == SGWGFailureNone);
    dispatch_sync(gQueue, ^{ CHECK(fireRecovery() == 0); });
    staleCompletion(); // stale UIKit completion from resolved outage must be ignored
    drain();
    EngineChanged(SGWGEngineUnavailable);
    drain();
    CHECK(notices == 2 && SGWGRecoveryPresentationCompletion(NULL) != nil);
    puts("PASS offline pause/resume: deferred startup, 2s handoff debounce, positive ack, structural failure precedence");
}

static void checkOfflineStartRaces(void) {
    drain();
    sharedImageLoaded = true;
    offlineAutoStartResultSet = YES;

    // A. In-flight start racing with offline pause -> stays healthy paused even BEFORE endpoint DNS completes,
    // suppressing recovery alerts through a recovery deadline, then enters deferred pause on SGWGStartNetworkUnavailable.
    dispatch_semaphore_t entered = dispatch_semaphore_create(0);
    dispatch_semaphore_t cont = dispatch_semaphore_create(0);
    offlineStartEntered = entered;
    offlineStartContinue = cont;
    offlineAutoStartResult = SGWGStartNetworkUnavailable;
    dispatch_sync(gQueue, ^{ PathUpdated(@"wifi", YES); });
    dispatch_async(gQueue, ^{ StartEngine(); });
    CHECK(!dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(firePauseDebounce() == 1);
        CHECK(gOfflinePaused && SGWGHealthy() && SGWGCurrentState() == SGWGStatePaused);
        CHECK(fireRecovery() == 0 && notices == 0);
    });
    dispatch_semaphore_signal(cont);
    waitFor(^BOOL{ return !gStarting && SGWGCurrentState() == SGWGStatePaused; });
    CHECK(!SGWGReady() && SGWGHealthy() && SGWGCurrentFailureReason() == SGWGFailureNone && gRetryStart && notices == 0);
    dispatch_sync(gQueue, ^{ CHECK(fireRecovery() == 0); });

    // B. Online network failure parked cleanly when offline debounce commits.
    dispatch_sync(gQueue, ^{ PathUpdated(@"wifi", YES); });
    waitFor(^BOOL{ return !gStarting && SGWGCurrentState() == SGWGStateFailed; });
    CHECK(SGWGCurrentFailureReason() == SGWGFailureEngineStartNetwork && gRetryStart && !SGWGHealthy());
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(firePauseDebounce() == 1);
    });
    CHECK(SGWGCurrentState() == SGWGStatePaused && SGWGHealthy() && SGWGCurrentFailureReason() == SGWGFailureNone);
    dispatch_sync(gQueue, ^{ CHECK(fireRecovery() == 0); });

    // C. Local resource failure (SGWGStartResourceUnavailable) is NEVER masked as healthy offline pause,
    // including across the scheduled retry timer while staying offline.
    entered = dispatch_semaphore_create(0);
    cont = dispatch_semaphore_create(0);
    offlineStartEntered = entered;
    offlineStartContinue = cont;
    offlineAutoStartResult = SGWGStartResourceUnavailable;
    dispatch_sync(gQueue, ^{ PathUpdated(@"wifi", YES); });
    CHECK(!dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(firePauseDebounce() == 1);
    });
    dispatch_semaphore_signal(cont);
    waitFor(^BOOL{ return !gStarting && SGWGCurrentState() == SGWGStateFailed; });
    CHECK(!SGWGHealthy() && !SGWGReady() && gLastStartResourceFailure);
    CHECK(SGWGCurrentFailureReason() == SGWGFailureEngineStartNetwork);
    // Remain offline through the 1s scheduled retry timer: failure visibility & recovery scheduling must persist.
    usleep(1200000);
    drain();
    CHECK(!SGWGHealthy() && !SGWGReady() && SGWGCurrentState() == SGWGStateFailed);
    CHECK(SGWGCurrentFailureReason() == SGWGFailureEngineStartNetwork && gLastStartResourceFailure);
    dispatch_sync(gQueue, ^{ CHECK(fireRecovery() == 1); });
    // Even if connectivity briefly returns (failing again with resource error) and drops back offline,
    // resource failure still stays visible.
    dispatch_sync(gQueue, ^{ PathUpdated(@"wifi", YES); });
    waitFor(^BOOL{ return !gStarting && SGWGCurrentState() == SGWGStateFailed; });
    CHECK(!SGWGHealthy() && gLastStartResourceFailure);
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(firePauseDebounce() == 1);
    });
    CHECK(!SGWGHealthy() && SGWGCurrentState() == SGWGStateFailed);
    CHECK(SGWGCurrentFailureReason() == SGWGFailureEngineStartNetwork && gLastStartResourceFailure);

    // D. In-flight SGWGStartNetworkUnavailable that raced with coming back online retries immediately.
    entered = dispatch_semaphore_create(0);
    cont = dispatch_semaphore_create(0);
    offlineStartEntered = entered;
    offlineStartContinue = cont;
    offlineAutoStartResult = SGWGStartNetworkUnavailable;
    unsigned startsBefore = starts;
    dispatch_sync(gQueue, ^{ PathUpdated(@"wifi", YES); });
    CHECK(!dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(firePauseDebounce() == 1);
        PathUpdated(@"wifi", YES);
    });
    dispatch_semaphore_signal(cont);
    // Verify the immediate retry runs right away without waiting for the 1s backoff timer.
    waitFor(^BOOL{ return !gStarting && starts >= startsBefore + 2; });
    CHECK(starts == startsBefore + 2);

    // E. In-flight SGWGStarted racing with confirmed offline commits handoff WITHOUT reopening SGWGReady and pauses immediately.
    entered = dispatch_semaphore_create(0);
    cont = dispatch_semaphore_create(0);
    offlineStartEntered = entered;
    offlineStartContinue = cont;
    offlineAutoStartResult = SGWGStarted;
    unsigned pausesBefore = pauseCalls;
    dispatch_sync(gQueue, ^{ PathUpdated(@"wifi", YES); });
    CHECK(!dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(firePauseDebounce() == 1);
    });
    dispatch_semaphore_signal(cont);
    waitFor(^BOOL{ return !gStarting && gHandedOff; });
    drain();
    CHECK(!SGWGReady() && SGWGHealthy() && SGWGCurrentState() == SGWGStatePaused);
    CHECK(pauseCalls == pausesBefore + 1 && lastPausedArg == 1);
    puts("PASS offline start races: deferred network error, parked retry, persistent offline resource error, immediate pause on handoff");
}

static void checkOfflineMonitorOrder(void) {
    drain();
    // Monitor must already be started during SGWGInit even while admission is pending.
    CHECK(fixtureMonitorStarted && fixtureMonitorQueue == gQueue && fixtureMonitorHandler != nil);
    CHECK(!SGWGAdmissionReady() && starts == 0 && notices == 0);

    // Admit and invoke StartEngine() BEFORE the monitor's initial offline callback executes on gQueue.
    sharedImageLoaded = true;
    ImageChanged(NULL, 0);
    dispatch_sync(gQueue, ^{
        CHECK(fireRecovery() == 1);
        CHECK(gAwaitingInitialPath && starts == 0 && notices == 0);
    });
    // Delay initial offline delivery beyond any short timeout (250ms) and across a recovery deadline:
    // Go must still not start prematurely and zero recovery notices may fire.
    usleep(250000);
    drain();
    dispatch_sync(gQueue, ^{
        CHECK(gAwaitingInitialPath && starts == 0 && notices == 0);
        CHECK(fireRecovery() == 1);
        CHECK(gAwaitingInitialPath && starts == 0 && notices == 0);
        // Deliver initial offline path through the monitor's actual queue ordering.
        dispatch_async(fixtureMonitorQueue, ^{ PathUpdated(@"offline", NO); });
    });
    drain();
    CHECK(!gAwaitingInitialPath && gPathKnown && !gPathSatisfied && gOfflinePaused);
    CHECK(starts == 0 && notices == 0 && !SGWGReady() && SGWGHealthy());
    CHECK(SGWGCurrentState() == SGWGStatePaused && SGWGCurrentFailureReason() == SGWGFailureNone);
    dispatch_sync(gQueue, ^{ CHECK(fireRecovery() == 0); });

    // Deliver online callback on the monitor queue: deferred engine now starts cleanly.
    offlineAutoStartResultSet = YES;
    offlineAutoStartResult = SGWGStarted;
    dispatch_async(fixtureMonitorQueue, ^{ PathUpdated(@"wifi", YES); });
    waitFor(^BOOL{ return !gStarting && SGWGReady(); });
    CHECK(starts == 1 && notices == 0 && SGWGCurrentState() == SGWGStateRunning);
    puts("PASS offline monitor ordering: delayed initial path waits past recovery deadlines and defers start with zero notices");
}

static void checkOfflineResumeDuringStartAvailability(void) {
    drain();
    sharedImageLoaded = true;
    offlineAutoStartResultSet = YES;
    offlineAutoStartResult = SGWGStarted;
    dispatch_sync(gQueue, ^{ PathUpdated(@"wifi", YES); });
    // Clear initial start? No: admission wasn't refreshed yet so starts is still 0.
    CHECK(starts == 0);
    ImageChanged(NULL, 0);

    dispatch_semaphore_t entered = dispatch_semaphore_create(0);
    dispatch_semaphore_t cont = dispatch_semaphore_create(0);
    offlineStartAvailableFirst = YES;
    offlineStartEntered = entered;
    offlineStartContinue = cont;
    dispatch_async(gQueue, ^{ StartEngine(); });
    // Wait until Go has ALREADY emitted SGWGEngineAvailable, while FinishStart has not run yet.
    CHECK(!dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
    drain();
    CHECK(gStarting && !gHandedOff);

    // Offline commits and then connectivity returns BEFORE FinishStart(SGWGStarted) executes.
    unsigned rebindsBefore = rebinds;
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(firePauseDebounce() == 1);
        CHECK(gOfflinePaused);
        PathUpdated(@"wifi", YES);
        CHECK(!gOfflinePaused);
    });
    dispatch_semaphore_signal(cont);
    waitFor(^BOOL{ return !gStarting && gHandedOff; });
    drain();
    CHECK(SGWGReady() && SGWGHealthy() && SGWGCurrentState() == SGWGStateRunning);
    CHECK(SGWGCurrentFailureReason() == SGWGFailureNone && notices == 0);
    CHECK(rebinds == rebindsBefore + 1);
    puts("PASS resume during in-flight startup preserves startup availability and triggers rebind without failure");
}

static void checkOfflineRefusedDuringStart(void) {
    drain();
    sharedImageLoaded = true;
    offlineAutoStartResultSet = YES;
    offlineAutoStartResult = SGWGStartRefused;
    dispatch_sync(gQueue, ^{ PathUpdated(@"wifi", YES); });
    ImageChanged(NULL, 0);

    dispatch_semaphore_t entered = dispatch_semaphore_create(0);
    dispatch_semaphore_t cont = dispatch_semaphore_create(0);
    offlineStartEntered = entered;
    offlineStartContinue = cont;
    dispatch_async(gQueue, ^{ StartEngine(); });
    CHECK(!dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));

    // Commit offline pause while startup is in flight: recovery timer must disarm.
    dispatch_sync(gQueue, ^{
        PathUpdated(@"offline", NO);
        CHECK(firePauseDebounce() == 1);
        CHECK(gOfflinePaused && SGWGHealthy() && SGWGCurrentState() == SGWGStatePaused);
        CHECK(fireRecovery() == 0 && notices == 0);
    });

    dispatch_semaphore_signal(cont);
    waitFor(^BOOL{ return !gStarting && gBlockAll; });
    drain();
    CHECK(SGWGCurrentState() == SGWGStateBlocked && !SGWGHealthy() && !SGWGReady());
    CHECK(SGWGCurrentFailureReason() == SGWGFailureEngineStartRefused);
    CHECK(notices == 1);
    dispatch_sync(gQueue, ^{ CHECK(!fireRecovery()); });
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidBecomeActiveNotification" object:nil];
    dispatch_sync(gQueue, ^{
        CHECK(fireRecovery() && notices == 2);
        presenterAvailable = YES;
        CHECK(fireRecovery() && notices == 3 && presentedNotice);
        CHECK(!fireRecovery() && !SGWGRecoveryPresentationCompletion(NULL));
    });
    puts("PASS permanent startup refusal stops repairs but retries foreground notice until shown");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        CHECK(SGWGIsSupportedOS());
        if (argc == 2 && !strcmp(argv[1], "--offline-pause")) {
            checkOfflinePauseLifecycle();
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--offline-start-races")) {
            checkOfflineStartRaces();
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--offline-monitor-order")) {
            checkOfflineMonitorOrder();
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--offline-resume-during-start")) {
            checkOfflineResumeDuringStartAvailability();
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--offline-refused-during-start")) {
            checkOfflineRefusedDuringStart();
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--image-bursts")) {
            checkImageBursts();
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--persistence-checks")) {
            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
            id saved = [defaults objectForKey:kDefaultsKey];
            [defaults removeObjectForKey:kDefaultsKey];
            useMockKeychain = YES;
            mockStore = [NSMutableDictionary dictionary];
            mockWriteStatus = errSecSuccess;
            mockReadStatus = errSecSuccess;
            mockReadCorruptAfterWrite = NO;
            mockCorruptNextReadAfterWrite = NO;
            mockReadStatusAfterWrite = errSecSuccess;
            mockFailNextReadAfterWrite = NO;
            mockDeletes = 0;

            // 1. Keychain write error propagates exact OSStatus.
            NSString *reason = nil;
            mockWriteStatus = errSecMissingEntitlement;
            CHECK(!SGWGImportProfile(@"working", &reason) && [reason isEqualToString:@"Keychain error -34018"]);

            // 2. Read-back verification catches unreadable or corrupted Keychain writes and rolls back cleanly.
            mockWriteStatus = errSecSuccess;
            mockReadStatus = errSecInteractionNotAllowed;
            CHECK(!SGWGImportProfile(@"working", &reason) && [reason isEqualToString:@"Keychain error -25308"]);
            CHECK(mockStore[kKeychainAccount] == nil);
            mockReadStatus = errSecSuccess;
            mockReadCorruptAfterWrite = YES;
            CHECK(!SGWGImportProfile(@"working", &reason) && [reason hasPrefix:@"Keychain error "]);
            // Failed initial import rolls back so no corrupt entry remains.
            CHECK(mockStore[kKeychainAccount] == nil);
            mockReadCorruptAfterWrite = NO;
            mockCorruptNextReadAfterWrite = NO;
            CHECK(SGWGImportProfile(@"profile-a", &reason));
            // Failed replacement under read-back mismatch rolls back to profile-a.
            mockReadCorruptAfterWrite = YES;
            CHECK(!SGWGImportProfile(@"profile-b", &reason) && [reason hasPrefix:@"Keychain error "]);
            mockReadCorruptAfterWrite = NO;
            mockCorruptNextReadAfterWrite = NO;
            CHECK([[[NSString alloc] initWithData:mockStore[kKeychainAccount] encoding:NSUTF8StringEncoding] isEqualToString:@"profile-a"]);
            // Failed replacement under sustained Keychain lock during backup leaves profile-a completely untouched.
            mockFaultAccount = kKeychainProfileBackupAccount;
            mockReadStatusAfterWrite = errSecInteractionNotAllowed;
            mockWriteStatusAfterFirstWrite = errSecInteractionNotAllowed;
            CHECK(!SGWGImportProfile(@"profile-b", &reason) && [reason isEqualToString:@"Keychain error -25308"]);
            mockFaultAccount = nil;
            mockReadStatusAfterWrite = errSecSuccess;
            mockFailNextReadAfterWrite = NO;
            mockWriteStatus = errSecSuccess;
            mockWriteStatusAfterFirstWrite = errSecSuccess;
            CHECK([[[NSString alloc] initWithData:mockStore[kKeychainAccount] encoding:NSUTF8StringEncoding] isEqualToString:@"profile-a"]);
            // Failed live verification with successful rollback restores profile-a and cleans backup.
            mockFaultAccount = kKeychainAccount;
            mockReadStatusAfterWrite = errSecInteractionNotAllowed;
            CHECK(!SGWGImportProfile(@"profile-b", &reason) && [reason isEqualToString:@"Keychain error -25308"]);
            mockReadStatusAfterWrite = errSecSuccess;
            mockFailNextReadAfterWrite = NO;
            CHECK([[[NSString alloc] initWithData:mockStore[kKeychainAccount] encoding:NSUTF8StringEncoding] isEqualToString:@"profile-a"]);
            CHECK(mockStore[kKeychainProfileBackupAccount] == nil);
            // Failed live verification when rollback ALSO fails must surface an explicit rollback error
            // AND preserve profile-a in backup so ReadProfile recovers profile-a automatically once Keychain unlocks.
            mockReadStatusAfterWrite = errSecInteractionNotAllowed;
            mockWriteStatusAfterFirstWrite = errSecInteractionNotAllowed;
            CHECK(!SGWGImportProfile(@"profile-b", &reason) && [reason isEqualToString:@"Keychain rollback error -25308"]);
            CHECK(mockStore[kKeychainProfileBackupAccount] != nil);
            mockFaultAccount = nil;
            mockReadStatusAfterWrite = errSecSuccess;
            mockFailNextReadAfterWrite = NO;
            mockWriteStatus = errSecSuccess;
            mockWriteStatusAfterFirstWrite = errSecSuccess;
            OSStatus recoveredStatus = errSecSuccess;
            NSString *recovered = ReadProfile(&recoveredStatus);
            CHECK(recoveredStatus == errSecSuccess && [recovered isEqualToString:@"profile-a"]);
            CHECK([[[NSString alloc] initWithData:mockStore[kKeychainAccount] encoding:NSUTF8StringEncoding] isEqualToString:@"profile-a"]);
            CHECK(mockStore[kKeychainProfileBackupAccount] == nil);
            CHECK(SGWGImportProfile(@"working", &reason));
            CHECK(mockStore[kKeychainProfileBackupAccount] == nil);
            // Concurrent ReadProfile on gQueue during profile replacement (while profile-backup exists)
            // must wait for replacement to finish and read profile-b without restoring working over profile-b.
            mockMidImportEntered = dispatch_semaphore_create(0);
            mockMidImportContinue = dispatch_semaphore_create(0);
            dispatch_semaphore_t entered = mockMidImportEntered;
            dispatch_semaphore_t cont = mockMidImportContinue;
            dispatch_semaphore_t importDone = dispatch_semaphore_create(0);
            dispatch_semaphore_t readStarted = dispatch_semaphore_create(0);
            dispatch_semaphore_t readDone = dispatch_semaphore_create(0);
            __block BOOL importOK = NO;
            __block NSString *concurrentRead = nil;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                importOK = SGWGImportProfile(@"profile-b", nil);
                dispatch_semaphore_signal(importDone);
            });
            CHECK(dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
            // Import is now paused with profile-backup == "working" and live profile == "profile-b".
            dispatch_async(gQueue, ^{
                dispatch_semaphore_signal(readStarted);
                concurrentRead = ReadProfile(NULL);
                dispatch_semaphore_signal(readDone);
            });
            CHECK(dispatch_semaphore_wait(readStarted, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
            // Verify ReadProfile on gQueue cannot finish while replacement holds gProfileStoreLock.
            CHECK(dispatch_semaphore_wait(readDone, dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC)) != 0);
            dispatch_semaphore_signal(cont);
            CHECK(dispatch_semaphore_wait(importDone, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
            CHECK(dispatch_semaphore_wait(readDone, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
            CHECK(importOK && [concurrentRead isEqualToString:@"profile-b"]);
            CHECK([[[NSString alloc] initWithData:mockStore[kKeychainAccount] encoding:NSUTF8StringEncoding] isEqualToString:@"profile-b"]);
            CHECK(mockStore[kKeychainProfileBackupAccount] == nil);
            NSData *profileIdentity = SGWGConnectionIdentity();
            CHECK(SGWGImportProfile(@"working", &reason));
            CHECK(![profileIdentity isEqual:SGWGConnectionIdentity()]);
            CHECK(SGWGImportProfile(@"profile-b", &reason) && [profileIdentity isEqual:SGWGConnectionIdentity()]);
            CHECK(SGWGImportProfile(@"working", &reason));

            // 3. Preflight reports exact Keychain and admission failure reasons.
            OSStatus credStatus = errSecSuccess;
            BOOL stored;
            NSDictionary *summary;
            CHECK(SGWGReadSettingsSnapshot(SGWGKindWireGuard, &credStatus, &stored, &summary) == SGWGFailureNone);
            CHECK(stored && [summary[@"ok"] boolValue]);
            CHECK(SGWGPreflightFailureReason(SGWGKindWireGuard, &credStatus) == SGWGFailureNone && credStatus == errSecSuccess);
            mockReadStatus = errSecMissingEntitlement;
            CHECK(SGWGPreflightFailureReason(SGWGKindWireGuard, &credStatus) == SGWGFailureKeychainMissingEntitlement && credStatus == errSecMissingEntitlement);
            CHECK(!SGWGSaveConnection(SGWGKindWireGuard, nil, nil, nil, nil, &reason) && [reason isEqualToString:@"Keychain error -34018"]);
            mockReadStatus = errSecInteractionNotAllowed;
            CHECK(SGWGPreflightFailureReason(SGWGKindWireGuard, &credStatus) == SGWGFailureKeychainLocked && credStatus == errSecInteractionNotAllowed);
            mockReadStatus = errSecSuccess;
            [mockStore removeObjectForKey:kKeychainAccount];
            CHECK(SGWGPreflightFailureReason(SGWGKindWireGuard, &credStatus) == SGWGFailureProfileMissing && credStatus == errSecItemNotFound);
            admitted = NO;
            CHECK(SGWGPreflightFailureReason(SGWGKindWireGuard, &credStatus) == SGWGFailureImageUUIDMismatch);
            admitted = YES;

            // 4. External proxy save rejects missing password and preserves existing password on failure.
            CHECK(!SGWGSaveConnection(SGWGKindSOCKS5, @"proxy.example", @"1080", @"alice", @"", &reason) &&
                  [reason isEqualToString:@"enter a password for this proxy user name"]);
            CHECK(!SGWGSaveConnection(SGWGKindSOCKS5, @"proxy.example", @"1080", @"alice", nil, &reason) &&
                  [reason isEqualToString:@"enter a password for this proxy user name"]);
            NSString *initialPassword = NSUUID.UUID.UUIDString;
            CHECK(SGWGSaveConnection(SGWGKindSOCKS5, @"proxy.example", @"1080", @"alice", initialPassword, &reason));
            NSData *proxyIdentity = SGWGConnectionIdentity();
            CHECK(SGWGSaveConnection(SGWGKindSOCKS5, @"PROXY.example", @"1080", @"alice", nil, &reason));
            CHECK([proxyIdentity isEqual:SGWGConnectionIdentity()]);
            NSString *replacement = NSUUID.UUID.UUIDString;
            CHECK(SGWGSaveConnection(SGWGKindSOCKS5, @"proxy.example", @"1080", @"alice", replacement, &reason));
            CHECK(![proxyIdentity isEqual:SGWGConnectionIdentity()]);
            CHECK(SGWGSaveConnection(SGWGKindSOCKS5, @"proxy.example", @"1080", @"alice", initialPassword, &reason));
            CHECK([proxyIdentity isEqual:SGWGConnectionIdentity()]);
            CHECK(SGWGPreflightFailureReason(SGWGKindSOCKS5, &credStatus) == SGWGFailureNone);
            CHECK(SGWGReadSettingsSnapshot(SGWGKindSOCKS5, &credStatus, &stored, &summary) == SGWGFailureNone);
            CHECK(stored && !summary);
            CHECK(SGWGReadSettingsSnapshot(SGWGKindHTTP, &credStatus, &stored, &summary) == SGWGFailureProxyPasswordMissing);
            CHECK(!stored && !summary);
            NSData *originalPass = [mockStore[kKeychainProxyAccount] copy];
            unsigned deletesBefore = mockDeletes;
            // Changing identity without supplying a new password must fail without deleting previous secret.
            CHECK(!SGWGSaveConnection(SGWGKindSOCKS5, @"proxy.example", @"1080", @"bob", nil, &reason));
            CHECK(mockDeletes == deletesBefore && [mockStore[kKeychainProxyAccount] isEqual:originalPass]);
            // Failed Keychain write on identity change must also preserve previous secret.
            mockWriteStatus = errSecMissingEntitlement;
            CHECK(!SGWGSaveConnection(SGWGKindSOCKS5, @"proxy.example", @"1080", @"bob", @"secret2", &reason) &&
                  [reason isEqualToString:@"Keychain error -34018"]);
            CHECK(mockDeletes == deletesBefore && [mockStore[kKeychainProxyAccount] isEqual:originalPass]);
            // B2: Switching from an enabled external proxy to WireGuard must fail and keep proxy credentials when
            // engine load is blocked, admission fails, or the stored WireGuard profile is unparseable.
            mockWriteStatus = errSecSuccess;
            SGWGSetSettingEnabled(YES);
            mockStore[kKeychainAccount] = [@"working" dataUsingEncoding:NSUTF8StringEncoding];
            atomic_store(&gEngineLoadStatus, SGWGEngineLoadMissingLibrary);
            CHECK(!SGWGSaveConnection(SGWGKindWireGuard, nil, nil, nil, nil, &reason) && [reason isEqualToString:@"WireGuard engine unavailable"]);
            CHECK([SGWGSettingKind() isEqualToString:SGWGKindSOCKS5] && [mockStore[kKeychainProxyAccount] isEqual:originalPass]);
            atomic_store(&gEngineLoadStatus, SGWGEngineLoadProcessOverride);
            CHECK(!SGWGSaveConnection(SGWGKindWireGuard, nil, nil, nil, nil, &reason) && [reason isEqualToString:@"WireGuard engine blocked: loader path override"]);
            CHECK([SGWGSettingKind() isEqualToString:SGWGKindSOCKS5] && [mockStore[kKeychainProxyAccount] isEqual:originalPass]);
            atomic_store(&gEngineLoadStatus, SGWGEngineLoadNotAttempted);
            admitted = NO;
            CHECK(!SGWGSaveConnection(SGWGKindWireGuard, nil, nil, nil, nil, &reason) && [reason isEqualToString:@"image-uuid-mismatch"]);
            CHECK([SGWGSettingKind() isEqualToString:SGWGKindSOCKS5] && [mockStore[kKeychainProxyAccount] isEqual:originalPass]);
            admitted = YES;
            mockStore[kKeychainAccount] = [@"corrupt-wg-profile" dataUsingEncoding:NSUTF8StringEncoding];
            CHECK(!SGWGSaveConnection(SGWGKindWireGuard, nil, nil, nil, nil, &reason));
            CHECK([SGWGSettingKind() isEqualToString:SGWGKindSOCKS5] && [mockStore[kKeychainProxyAccount] isEqual:originalPass]);
            SGWGSetSettingEnabled(NO);
            // B3: Recovery of an HTTP launch waiting on Keychain must NEVER activate newly saved HTTPS credentials over HTTP.
            CHECK(SGWGSaveConnection(SGWGKindHTTP, @"proxy.example", @"8080", @"httpuser", @"httppass", &reason));
            gActive = YES;
            gKind = SGWGKindHTTP;
            gBlockAll = NO;
            gSessionGuards = YES;
            atomic_store(&gState, SGWGStateWaitingProfile);
            atomic_store(&gFailureReason, SGWGFailureKeychainLocked);
            CHECK(SGWGSaveConnection(SGWGKindHTTPS, @"secure.example", @"443", @"httpsuser", @"httpspass", &reason));
            dispatch_sync(gQueue, ^{ RetryPendingStart(NO); });
            CHECK(SGWGCurrentState() == SGWGStateBlocked && SGWGCurrentFailureReason() == SGWGFailureKindChangedRestartRequired &&
                  !SGWGReady() && gBlockAll && !gExternalRoute);
            gActive = NO;
            gBlockAll = NO;
            atomic_store(&gState, SGWGStateOff);
            atomic_store(&gFailureReason, SGWGFailureNone);
            // Deleting password externally is caught by preflight.
            CHECK(SGWGSaveConnection(SGWGKindSOCKS5, @"proxy.example", @"1080", @"alice", @"secret1", &reason));
            [mockStore removeObjectForKey:kKeychainProxyAccount];
            CHECK(SGWGPreflightFailureReason(SGWGKindSOCKS5, &credStatus) == SGWGFailureProxyPasswordMissing);

            useMockKeychain = NO;
            if (saved) [defaults setObject:saved forKey:kDefaultsKey];
            else [defaults removeObjectForKey:kDefaultsKey];
            puts("PASS Keychain read-back verification, atomic proxy save, and preflight failure reasons");
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--clear-credentials")) {
            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
            id previous = [defaults objectForKey:kDefaultsKey];
            [defaults setObject:@{@"enabled":@YES, @"kind":@"socks5", @"host":@"example.test"} forKey:kDefaultsKey];
            BOOL reset = SGWGSettingEnabled() && SGWGForgetAllCredentials() && clearedService && ![defaults objectForKey:kDefaultsKey] &&
                [SGWGSettingKind() isEqual:SGWGKindWireGuard] && !SGWGSettingEnabled();
            if (previous) [defaults setObject:previous forKey:kDefaultsKey];
            else [defaults removeObjectForKey:kDefaultsKey];
            CHECK(reset);
            puts("PASS service-wide credential deletion and unconfigured defaults");
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--delayed-admission")) {
            CHECK(!SGWGAdmissionReady() && !SGWGReady());
            realCreateSocks = pCreateSocks;
            pCreateSocks = recordSocksEndpoint;
            NSURLSession *early = NSURLSession.sharedSession;
            CHECK([[early.configuration valueForKey:@"proxyConfigurations"] count] == 1);
            CHECK(sessionPort > 1);
            handoff = dispatch_semaphore_create(0);
            releaseHandoff = dispatch_semaphore_create(0);
            if (getenv("SGWG_TEST_INFLIGHT_IMPORT")) {
                oldProfileRead = dispatch_semaphore_create(0);
                finishOldAttempt = dispatch_semaphore_create(0);
            }
            sharedImageLoaded = true;
            dispatch_async(gQueue, ^{
                PathUpdated(@"wifi", YES);
                // Exhaust fast retries so only the selected recovery trigger can restart.
                gStartRetries = MaxStartRetries;
                StartEngine();
            });
            if (oldProfileRead) {
                CHECK(!dispatch_semaphore_wait(oldProfileRead, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
                // B4: Once delayed admission and profile read succeeded and engine startup is in flight,
                // stale ImagesPending/KeychainLocked reasons must already be cleared.
                CHECK(SGWGCurrentState() == SGWGStateStarting && SGWGCurrentFailureReason() == SGWGFailureNone);
                CHECK(SGWGImportProfile(@"working", nil));
                drain();
                CHECK(gStarting && starts == 1);
                dispatch_semaphore_signal(finishOldAttempt);
            } else waitFor(^BOOL{ return !gStarting; });
            if (getenv("SGWG_TEST_INVALID")) {
                SGWGRequestRebind(@"fixture path");
                drain();
                CHECK(starts == 1 && gBlockAll && !SGWGReady());
                CHECK(SGWGCurrentFailureReason() == SGWGFailureEngineStartRefused);
                checkPublishedSink();
                puts("PASS invalid profile refuses existing configurations and never retries");
                return 0;
            }
            if (!oldProfileRead) {
                CHECK(gRetryStart && !SGWGReady() && gListenerFD >= 0);
                if (getenv("SGWG_TEST_IMPORT_PROFILE")) {
                    CHECK(SGWGCurrentState() == SGWGStateFailed);
                    CHECK(SGWGCurrentFailureReason() == SGWGFailureEngineStartNetwork);
                    CHECK(SGWGImportProfile(@"working", nil));
                } else if (getenv("SGWG_TEST_SAME_PATH")) {
                    dispatch_async(gQueue, ^{ PathUpdated(@"wifi", YES); });
                } else if (getenv("SGWG_TEST_TIMER_RETRY")) {
                    dispatch_sync(gQueue, ^{ CHECK(fireRecovery() == 1); });
                } else {
                    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationWillEnterForegroundNotification" object:nil];
                }
            }
            CHECK(!dispatch_semaphore_wait(handoff, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
            drain();
            CHECK(!SGWGReady());
            if (getenv("SGWG_TEST_REFUSE_HANDOFF")) {
                admitted = NO;
                ImageChanged(NULL, 0);
                drain();
                CHECK(gBlockAll);
                checkPublishedSink();
            }
            dispatch_semaphore_signal(releaseHandoff);
            waitFor(^BOOL{ return !gStarting && (!gBlockAll || stops != 0); });
            CHECK(starts == ((getenv("SGWG_TEST_FD_LIMIT") || getenv("SGWG_TEST_OLD_SUCCEEDS")) ? 1 : 2) && NSURLSession.sharedSession == early);
            CHECK(SGWGReady() == admitted);
            if (admitted) {
                dispatch_sync(gQueue, ^{ CHECK(fireRecovery() == 0); });
                EngineChanged(SGWGEngineUnavailable);
                dispatch_sync(gQueue, ^{ CHECK(!SGWGReady() && fireRecovery() == 1); });
                EngineChanged(SGWGEngineAvailable);
                dispatch_sync(gQueue, ^{ CHECK(SGWGReady() && fireRecovery() == 0); });
                dispatch_sync(gQueue, ^{ RefuseListener(); });
                waitFor(^BOOL{ return stops != 0; });
            }
            checkPublishedSink();
            puts("PASS offline retry and delayed handoff respect current admission");
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--external-proxy")) {
            CHECK([gKind isEqualToString:TestEnv(@"SGWG_TEST_KIND")]);
            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
            id previousSettings = [defaults objectForKey:kDefaultsKey];
            if (getenv("SGWG_TEST_DELAY_ADMISSION")) {
                CHECK(!SGWGReady() && !transports);
                if (getenv("SGWG_TEST_SAVE_PASSWORD")) {
                    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{kDefaultsKey:
                        @{@"host": @"127.0.0.1", @"port": @"1080", @"username": @"fixture"}} forName:NSArgumentDomain];
                }
                sharedImageLoaded = true;
                dispatch_sync(gQueue, ^{ CHECK(fireRecovery() == 1); });
            }
            if (getenv("SGWG_TEST_REFUSED")) {
                drain();
                if (getenv("SGWG_TEST_REPLAY") && !getenv("SGWG_TEST_DELAY_ADMISSION")) {
                    CHECK(registeredAdd && scansAtRegistration > 0);
                    CHECK(nativeScans == scansAtRegistration + 1);
                }
                CHECK(SGWGActiveThisLaunch() && SGWGGuardsInstalled() && !SGWGReady());
                unsigned scans = nativeScans, checks = admissions;
                dispatch_sync(gQueue, ^{ CHECK(!fireRecovery()); });
                CHECK(nativeScans == scans && admissions == checks && !transports);
                CHECK(SGWGCurrentState() == SGWGStateBlocked);
                CHECK(SGWGCurrentFailureReason() == SGWGFailureImageUUIDMismatch);
                BOOL restart;
                CHECK(!SGWGExternalRoutePending(gKind));
                CHECK(SGWGRecoveryPresentationCompletion(&restart) && !restart);
                CHECK(earlySession == NSURLSession.sharedSession);
                checkExternalRoute([NSURLSession sessionWithConfiguration:earlyConfiguration].configuration, YES);
                puts("PASS refused proxy stays guarded without periodic image scans");
                return 0;
            }
            if (getenv("SGWG_TEST_SAVE_PASSWORD") || (getenv("SGWG_TEST_LOCKED_PROXY") && !keychainUnlocked)) {
                BOOL restart;
                CHECK(SGWGExternalRoutePending(gKind));
                CHECK(SGWGRecoveryPresentationCompletion(&restart) && !restart);
                if (earlySession) checkExternalRoute([NSURLSession sessionWithConfiguration:earlyConfiguration].configuration, YES);
            }
            if (getenv("SGWG_TEST_SAVE_PASSWORD")) {
                CHECK(SGWGCurrentState() == SGWGStateBlocked && !gBlockAll && gCredentialStatus == errSecItemNotFound);
                dispatch_sync(gQueue, ^{ CHECK(!fireRecovery()); });
                CHECK(SGWGCurrentFailureReason() == SGWGFailureProxyPasswordMissing);
                CHECK(!SGWGSaveConnection(gKind, @"127.0.0.1", @"1080", @"fixture", @"not\nvalid", nil));
                CHECK(!SGWGSaveConnection(gKind, @"127.0.0.1", @"1080", @"fixture",
                      [@"" stringByPaddingToLength:100 withString:@"한" startingAtIndex:0], nil));
                CHECK(SGWGSaveConnection(gKind, @"127.0.0.1", @"1080", @"fixture", @"replacement", nil));
                drain();
                if (previousSettings) [defaults setObject:previousSettings forKey:kDefaultsKey];
                else [defaults removeObjectForKey:kDefaultsKey];
                CHECK(SGWGReady() && SGWGCurrentFailureReason() == SGWGFailureNone && gCredentialStatus == errSecSuccess);
                CHECK([ExternalRoute()[@"password"] isEqual:@"replacement"]);
            } else if (getenv("SGWG_TEST_LOCKED_PROXY") && !keychainUnlocked) {
                CHECK(SGWGCurrentState() == SGWGStateWaitingProfile && !SGWGReady() && !ExternalRoute());
                CHECK(gCredentialStatus == errSecInteractionNotAllowed && SGWGFailedCredentialStatus() == errSecInteractionNotAllowed);
                CHECK(SGWGCurrentFailureReason() == SGWGFailureKeychainLocked);
                keychainUnlocked = YES;
                if (getenv("SGWG_TEST_TIMER_UNLOCK"))
                    dispatch_sync(gQueue, ^{ CHECK(fireRecovery() == 1); });
                else
                    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationProtectedDataDidBecomeAvailable" object:nil];
                drain();
                CHECK(gCredentialStatus == errSecSuccess && SGWGCurrentFailureReason() == SGWGFailureNone);
                CHECK([ExternalRoute()[@"username"] isEqual:@"fixture"] && [ExternalRoute()[@"password"] isEqual:@"unlock-test"]);
            }
            CHECK(gListenerFD == -1 && SGWGReady() && SGWGCurrentState() == SGWGStateExternalProxy && transports == 1);
            CHECK(!SGWGExternalRoutePending(gKind));
            if (earlyConfiguration) {
                NSURLSession *fresh = [NSURLSession sessionWithConfiguration:earlyConfiguration];
                checkExternalRoute(fresh.configuration, NO);
                if ([TestEnv(@"SGWG_TEST_EARLY") isEqual:@"shared"]) CHECK(earlySession == NSURLSession.sharedSession);
                // First session construction can load CFNetwork images and queue a guard refresh.
                drain();
                CHECK(SGWGReady());
                BOOL affected = earlySession && (getenv("SGWG_TEST_DELAY_ADMISSION") ||
                    (getenv("SGWG_TEST_LOCKED_PROXY") && !getenv("SGWG_TEST_UNLOCKED")));
                BOOL restart;
                dispatch_block_t completion = SGWGRecoveryPresentationCompletion(&restart);
                CHECK(restart == affected);
                CHECK((completion != nil) == affected);
                if (affected) {
                    CHECK(notices > 0);
                    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidBecomeActiveNotification" object:nil];
                    dispatch_sync(gQueue, ^{
                        unsigned before = notices;
                        CHECK(fireRecovery() && notices > before);
                    });
                    completion();
                    drain();
                    CHECK(!SGWGRecoveryPresentationCompletion(NULL));
                }
                [fresh invalidateAndCancel];
                printf("PASS %s early %s, recovered restart guidance: %s\n", gKind.UTF8String, getenv("SGWG_TEST_EARLY"), affected ? "yes" : "no");
            }
            if (getenv("SGWG_TEST_REPLAY")) {
                CHECK(registeredAdd && scansAtRegistration > 0);
                dispatch_sync(gQueue, ^{
                    registeredAdd(NULL, 0);
                    CHECK(!SGWGReady()); // refresh is queued behind this block
                });
                drain();
                CHECK(SGWGReady());
            }
            if (getenv("SGWG_TEST_ACTIVE_NOTICE")) {
                patches = NO;
                ImageChanged(NULL, 0);
                dispatch_sync(gQueue, ^{ for (unsigned i = 0; i < 4; i++) CHECK(fireRecovery()); });
                [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidBecomeActiveNotification" object:nil];
                dispatch_sync(gQueue, ^{
                    for (unsigned i = 0; i < 2; i++) {
                        presenterAvailable = i == 1;
                        unsigned before = notices;
                        CHECK(nextFire <= dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
                        CHECK(fireRecovery() && notices == before + 1);
                    }
                    CHECK(presentedNotice);
                    unsigned shown = notices;
                    for (unsigned i = 0; i < 2; i++) {
                        CHECK(nextFire > dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
                        CHECK(fireRecovery() && notices == shown); // repair only
                    }
                    patches = YES;
                    SGWGRefreshReadiness();
                    CHECK(SGWGReady() && !fireRecovery());
                    patches = NO;
                    SGWGRefreshReadiness();
                    presentedNotice(); // late completion from the previous outage
                    CHECK(nextFire <= dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
                    CHECK(fireRecovery() && notices == shown + 1);
                    patches = YES;
                    SGWGRefreshReadiness();
                });
                puts("PASS presentation failure retries, shown outage has no notice wakes, new outage re-arms");
            }
            [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationWillResignActiveNotification" object:nil];
            dispatch_sync(gQueue, ^{
                CHECK(fireRecovery() == 0);
                // A Foundation ABI mismatch cannot be repaired by native slot scans.
                gSessionGuards = NO;
                patches = NO;
                SGWGRefreshReadiness();
                patches = YES;
                unsigned scans = nativeScans;
                CHECK(fireRecovery() == 1);
                CHECK(nativeScans > scans && !SGWGGuardsInstalled());
                scans = nativeScans;
                CHECK(!fireRecovery());
                CHECK(nativeScans == scans && !SGWGReady());
            });
            puts("PASS external proxy start; periodic scans limited to incomplete native slots");
            return 0;
        }
        gActive = YES;
        CHECK(ReserveListener());
        RefuseListener();
        CHECK(gListenerFD < 0);
        gBlockAll = NO;
        gKind = SGWGKindWireGuard;
        gSessionGuards = YES;
        gHandedOff = true;
        EngineChanged(1);
        drain();
        CHECK(SGWGReady() && SGWGCurrentState() == SGWGStateRunning);
        EngineChanged(3);
        drain();
        CHECK(SGWGReady() && notices == 0);

        // A blocked Go rebind must not delay revocation or the failure notice behind gQueue.
        dispatch_suspend(gQueue);
        EngineChanged(2);
        CHECK(!SGWGReady() && SGWGCurrentState() == SGWGStateFailed && notices == 1);
        dispatch_resume(gQueue);
        drain();
        SGWGRequestRebind(@"fixture recovery");
        drain();
        CHECK(rebinds == 1);
        EngineChanged(3);
        drain();
        CHECK(!SGWGReady() && notices == 1);
        EngineChanged(1);
        drain();
        CHECK(SGWGReady() && SGWGCurrentState() == SGWGStateRunning);
        patches = NO;
        EngineChanged(1);
        drain();
        CHECK(!SGWGReady());
        EngineChanged(0);
        drain();
        SGWGRequestRebind(@"stopped is not recoverable");
        drain();
        CHECK(!SGWGReady() && rebinds == 1);
        checkStaleRefresh();
        checkLyricsRouting();
        checkLyricsSessions();
        puts("PASS structural failure revokes readiness immediately, recovery restores guards, destination failure is informational");
    }
}
