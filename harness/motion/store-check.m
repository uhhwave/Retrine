// Production motion store. Filesystem boundaries reject main-thread work; no network is used.
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <CommonCrypto/CommonDigest.h>
#import <unistd.h>
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGMotionTicket.h"
#import "../harness-fail.h"

#define CHECK(value) do { if (!(value)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #value); exit(1); } } while (0)
static NSURL *root;
static NSData *video;
static dispatch_semaphore_t missingRootTrim;
static dispatch_block_t duringTrim;
static BOOL watch;
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
static void offMain(NSString *path) {
    if (watch && [path hasPrefix:root.path] && NSThread.isMainThread) {
        fprintf(stderr, "main-thread filesystem access: %s\n%s\n", path.UTF8String,
                [NSThread.callStackSymbols componentsJoinedByString:@"\n"].UTF8String);
        CHECK(NO);
    }
}

@interface NSFileManager (StoreCheck)
- (NSArray *)testURLsForDirectory:(NSSearchPathDirectory)directory inDomains:(NSSearchPathDomainMask)domains;
- (BOOL)testExists:(NSString *)path;
- (BOOL)testCreate:(NSURL *)url withIntermediateDirectories:(BOOL)parents attributes:(NSDictionary *)attributes error:(NSError **)error;
- (NSArray *)testContents:(NSURL *)url includingPropertiesForKeys:(NSArray *)keys options:(NSDirectoryEnumerationOptions)options error:(NSError **)error;
@end
@implementation NSFileManager (StoreCheck)
- (NSArray *)testURLsForDirectory:(NSSearchPathDirectory)directory inDomains:(NSSearchPathDomainMask)domains {
    if (directory == NSCachesDirectory && missingRootTrim) {
        // The launch trim is resolving its folder. Queue a completion behind it.
        SGMotionMakeFile(nil, NO, ^BOOL(NSURL *stage) { CHECK(NO); return NO; }, ^(BOOL ok) {
            CHECK(!ok);
            dispatch_semaphore_signal(missingRootTrim);
        });
        return @[];
    }
    return directory == NSCachesDirectory ? @[root] : [self testURLsForDirectory:directory inDomains:domains];
}
- (BOOL)testExists:(NSString *)path { offMain(path); return [self testExists:path]; }
- (BOOL)testCreate:(NSURL *)url withIntermediateDirectories:(BOOL)parents attributes:(NSDictionary *)attributes error:(NSError **)error {
    offMain(url.path); return [self testCreate:url withIntermediateDirectories:parents attributes:attributes error:error];
}
- (NSArray *)testContents:(NSURL *)url includingPropertiesForKeys:(NSArray *)keys options:(NSDirectoryEnumerationOptions)options error:(NSError **)error {
    CHECK(url != nil);
    if (duringTrim && [url.lastPathComponent isEqual:@"Motion"]) {
        dispatch_block_t action = duringTrim;
        duringTrim = nil;
        action();
    }
    offMain(url.path); return [self testContents:url includingPropertiesForKeys:keys options:options error:error];
}
@end
static void exchange(SEL original, SEL replacement) {
    method_exchangeImplementations(class_getInstanceMethod(NSFileManager.class, original),
                                   class_getInstanceMethod(NSFileManager.class, replacement));
}
static void waitFor(BOOL (^ready)(void)) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:45];
    while (!ready() && until.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.001]];
    CHECK(ready());
}
static void writeFile(NSURL *file) {
    __block BOOL done = NO;
    SGMotionMakeFile(file, YES, ^BOOL(NSURL *stage) {
        CHECK(!NSThread.isMainThread);
        return [@"clip" writeToURL:stage atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }, ^(BOOL ok) { CHECK(ok); dispatch_async(dispatch_get_main_queue(), ^{ done = YES; }); });
    waitFor(^BOOL { return done; });
}

static void checkByteTrim(NSURL *pinned) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray<NSURL *> *clips = [NSMutableArray arrayWithObject:pinned];
    for (NSUInteger i = 1; i < 12; i++)
        [clips addObject:SGMotionMadeFile([NSString stringWithFormat:@"byte-%lu", (unsigned long)i])];
    NSURL *foreign = [pinned.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"other.mp4"];
    [clips addObject:foreign];
    for (NSUInteger i = 0; i < clips.count; i++) {
        NSURL *clip = clips[i];
        if (i) CHECK([fm createFileAtPath:clip.path contents:nil attributes:nil]);
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingToURL:clip error:nil];
        CHECK([handle truncateAtOffset:30000000 error:nil] && [handle closeAndReturnError:nil]);
        CHECK([fm setAttributes:@{NSFileModificationDate:[NSDate dateWithTimeIntervalSince1970:i+1]}
                   ofItemAtPath:clip.path error:nil]);
    }
    NSURL *poster = [clips[1] URLByAppendingPathExtension:@"jpg"];
    CHECK([fm createFileAtPath:poster.path contents:[NSData dataWithBytes:"X" length:1] attributes:nil]);
    // Handoff of an existing (newest) clip triggers trim without adding any bytes.
    writeFile(clips[11]);
    watch = NO;
    CHECK(![fm fileExistsAtPath:clips[1].path] && ![fm fileExistsAtPath:clips[2].path]);
    CHECK(![fm fileExistsAtPath:poster.path]);
    CHECK([fm fileExistsAtPath:pinned.path]);
    for (NSUInteger i = 3; i < clips.count; i++) CHECK([fm fileExistsAtPath:clips[i].path]);
    for (NSURL *clip in [clips subarrayWithRange:NSMakeRange(3, clips.count - 3)]) CHECK([fm removeItemAtURL:clip error:nil]);
    watch = YES;
}

// Motion remains idle while a card encoder holds an active stage during launch cleanup.
static void checkIdleLaunchTrim(NSURL *folder) {
    NSFileManager *fm = NSFileManager.defaultManager;
    CHECK([fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]);
    NSURL *abandoned = [SGMotionMadeFile(@"interrupted") URLByAppendingPathExtension:@"partial"];
    NSURL *foreign = [folder URLByAppendingPathComponent:@"foreign.mp4.partial"];
    CHECK([fm createFileAtPath:abandoned.path contents:nil attributes:nil]);
    CHECK([fm createFileAtPath:foreign.path contents:nil attributes:nil]);
    NSMutableArray<NSURL *> *clips = [NSMutableArray array];
    for (unsigned i = 0; i < 11; i++) {
        NSURL *clip = [folder URLByAppendingPathComponent:[NSString stringWithFormat:@"%040x.mp4", i]];
        [clips addObject:clip];
        CHECK([fm createFileAtPath:clip.path contents:nil attributes:nil]);
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingToURL:clip error:nil];
        CHECK([handle truncateAtOffset:30000000 error:nil] && [handle closeAndReturnError:nil]);
        CHECK([fm setAttributes:@{NSFileModificationDate:[NSDate dateWithTimeIntervalSince1970:i+1]}
                   ofItemAtPath:clip.path error:nil]);
    }
    NSURL *card = SGMotionCardFile(@"launch");
    NSURL *leased = SGMotionCardFile(@"leased card");
    NSURL *orphan = SGMotionCardFile(@"prior launch");
    NSURL *poster = [orphan URLByAppendingPathExtension:@"jpg"];
    NSURL *foreignCard = [card.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"unrelated.mp4"];
    CHECK([fm createDirectoryAtURL:card.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]);
    for (NSURL *file in @[leased, orphan, poster, foreignCard])
        CHECK([@"card" writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    writeFile(leased);
    CHECK([fm fileExistsAtPath:orphan.path]);
    NSURL *stale = [SGMotionCardFile(@"abandoned") URLByAppendingPathExtension:@"stage.partial"];
    dispatch_semaphore_t release = dispatch_semaphore_create(0);
    __block BOOL started = NO, finished = NO;
    __block NSURL *output;
    SGMotionMakeFile(card, NO, ^BOOL(NSURL *stage) {
        output = stage;
        CHECK([fm createFileAtPath:stale.path contents:nil attributes:nil]);
        CHECK([fm createFileAtPath:stage.path contents:nil attributes:nil]);
        CHECK([fm createFileAtPath:[stage URLByAppendingPathExtension:@"partial"].path contents:nil attributes:nil]);
        dispatch_async(dispatch_get_main_queue(), ^{ started = YES; });
        CHECK(!dispatch_semaphore_wait(release, dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_SEC)));
        return NO;
    }, ^(BOOL ok) { CHECK(!ok); dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; }); });
    waitFor(^BOOL { return started; });
    watch = YES;
    waitFor(^BOOL { return access(clips.firstObject.fileSystemRepresentation, F_OK) == -1 && errno == ENOENT; });
    dispatch_sync(SGMotionStoreQueue(), ^{});
    watch = NO;
    NSURL *partial = [output URLByAppendingPathExtension:@"partial"];
    CHECK(![fm fileExistsAtPath:orphan.path] && ![fm fileExistsAtPath:poster.path]);
    CHECK([fm fileExistsAtPath:leased.path] && [fm fileExistsAtPath:foreignCard.path]);
    CHECK([fm removeItemAtURL:foreignCard error:nil]);
    CHECK(![fm fileExistsAtPath:stale.path] && [fm fileExistsAtPath:output.path] && [fm fileExistsAtPath:partial.path]);
    dispatch_semaphore_signal(release);
    waitFor(^BOOL { return finished; });
    CHECK(![fm fileExistsAtPath:card.path] && ![fm fileExistsAtPath:output.path] && ![fm fileExistsAtPath:partial.path]);
    CHECK(![fm fileExistsAtPath:abandoned.path] && [fm fileExistsAtPath:foreign.path]);
    CHECK([fm removeItemAtURL:foreign error:nil]);
    for (NSUInteger i = 1; i < clips.count; i++) CHECK([fm removeItemAtURL:clips[i] error:nil]);
}

// Controlled NSURLSession boundary: progress, cancellation, stale completion and retry.
@interface StoreTask : NSObject
@property (nonatomic, copy) NSURLRequest *originalRequest;
@property (nonatomic) int64_t countOfBytesExpectedToReceive, countOfBytesReceived;
@property (nonatomic) BOOL cancelled;
- (void)resume;
- (void)cancel;
@end
@implementation StoreTask
- (void)resume {}
- (void)cancel { self.cancelled = YES; }
@end
static NSData *fakeMP4Bytes(NSUInteger bytes) {
    static const uint8_t kHeader[16] = {
        0x00, 0x00, 0x00, 0x10, 'f', 't', 'y', 'p', 'i', 's', 'o', 'm', 0x00, 0x00, 0x00, 0x00
    };
    NSMutableData *data = [NSMutableData dataWithLength:bytes];
    if (bytes >= sizeof(kHeader)) [data replaceBytesInRange:NSMakeRange(0, sizeof(kHeader)) withBytes:kHeader];
    return data;
}

@interface StoreSession : NSObject
@property (nonatomic, strong) id<NSURLSessionDataDelegate> delegate;
@property (nonatomic, strong) StoreTask *task;
@property (nonatomic, strong) NSURL *url;
- (id)dataTaskWithRequest:(NSURLRequest *)request;
- (void)finishTasksAndInvalidate;
- (void)receive:(NSUInteger)bytes expected:(int64_t)expected;
- (void)receiveData:(NSData *)data expected:(int64_t)expected;
- (void)finish:(NSError *)error;
@end
static NSMutableArray<StoreSession *> *sessions;
@implementation StoreSession
- (id)dataTaskWithRequest:(NSURLRequest *)request {
    self.url = request.URL;
    self.task = [StoreTask new];
    self.task.originalRequest = request;
    self.task.countOfBytesExpectedToReceive = -1;
    return self.task;
}
- (void)finishTasksAndInvalidate {}
- (void)receiveData:(NSData *)data expected:(int64_t)expected {
    self.task.countOfBytesExpectedToReceive = expected;
    NSDictionary *headers = expected >= 0 ? @{@"Content-Length": [@(expected) stringValue]} : @{};
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.url statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:headers];
    [self.delegate URLSession:(id)self dataTask:(id)self.task didReceiveResponse:response
        completionHandler:^(NSURLSessionResponseDisposition disposition) {}];
    if (data.length) [self.delegate URLSession:(id)self dataTask:(id)self.task didReceiveData:data];
    self.task.countOfBytesReceived = data.length;
}
- (void)receive:(NSUInteger)bytes expected:(int64_t)expected {
    [self receiveData:bytes ? video : [NSData data] expected:expected];
    self.task.countOfBytesReceived = bytes;
}
- (void)finish:(NSError *)error {
    // NSURLSession invokes delegates off-main; dispatch_sync to the store may run inline
    // on its caller, so a main-thread fake would violate the real transport contract.
    // Drain its main-queue delivery before returning: tests choose the completion order,
    // including stale-before-replacement, rather than racing independent background tasks.
    __block BOOL finished = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [self.delegate URLSession:(id)self task:(id)self.task didCompleteWithError:error];
        dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; });
    });
    waitFor(^BOOL { return finished; });
}
@end
static id sessionFactory(id self, SEL cmd, id configuration, id delegate, id queue) {
    StoreSession *session = [StoreSession new];
    session.delegate = delegate;
    [sessions addObject:session];
    return session;
}
static NSError *cancelError(void) {
    return [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil];
}
static StoreSession *latestAfter(NSUInteger count) {
    waitFor(^BOOL { return sessions.count > count; });
    return sessions.lastObject;
}
typedef void (^FrameReply)(CGImageRef, CMTime, NSError *);
static FrameReply frameReply;
static void holdFrame(id generator, SEL selector, CMTime time, FrameReply reply) {
    dispatch_async(dispatch_get_main_queue(), ^{ frameReply = reply; });
}

static uint64_t storeBytes(void) {
    __block uint64_t bytes = UINT64_MAX;
    SGMotionStoreBytes(^(uint64_t total) { bytes = total; });
    waitFor(^BOOL { return bytes != UINT64_MAX; });
    return bytes;
}

static void checkCards(NSURL *motion, void (^clear)(void)) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSURL *> *reusable = [fm contentsOfDirectoryAtURL:motion includingPropertiesForKeys:nil options:0 error:nil];
    CHECK(reusable.count == 40);
    NSURL *cards = SGMotionCardFile(@"cue").URLByDeletingLastPathComponent;
    CHECK(![motion isEqual:cards]);
    NSURL *foreign = [cards URLByAppendingPathComponent:@"other.mp4"];
    CHECK([fm createFileAtPath:foreign.path contents:[NSData dataWithBytes:"other" length:5] attributes:nil]);
    uint64_t before = storeBytes();
    Method method = class_getInstanceMethod(AVAssetImageGenerator.class, @selector(generateCGImageAsynchronouslyForTime:completionHandler:));
    IMP original = method_setImplementation(method, (IMP)holdFrame);
    @autoreleasepool {
        NSMutableArray<NSURL *> *retained = [NSMutableArray array];
        for (int i = 0; i < 48; i++) @autoreleasepool {
            NSURL *file = SGMotionCardFile(@(i).stringValue);
            if (i < 10) [retained addObject:file];
            __block BOOL made = NO;
            SGMotionMakeFile(file, NO, ^BOOL(NSURL *stage) {
                return [@"card" writeToURL:stage atomically:YES encoding:NSUTF8StringEncoding error:nil];
            }, ^(BOOL ok) { CHECK(ok); dispatch_async(dispatch_get_main_queue(), ^{ made = YES; }); });
            waitFor(^BOOL { return made; });
        }
        for (NSURL *file in retained) CHECK([fm fileExistsAtPath:file.path]);
        CHECK(storeBytes() >= before + 40 && !frameReply);
    }
    uint64_t bytes = storeBytes();
    method_setImplementation(method, original);
    NSUInteger count = [fm contentsOfDirectoryAtPath:cards.path error:nil].count - 1;
    CHECK(count > 0 && count <= 8 && bytes == before + count * 4);
    for (NSURL *file in reusable) CHECK([fm fileExistsAtPath:file.path]);
    clear();
    CHECK([fm fileExistsAtPath:foreign.path] && [fm contentsOfDirectoryAtPath:cards.path error:nil].count == 1);
}

static void checkEncoder(NSURL *cached, NSData *jpeg, void (^clear)(void)) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *movie = SGMotionMadeFile(@"warm");
    dispatch_semaphore_t release = dispatch_semaphore_create(0);
    __block NSURL *output;
    __block BOOL started = NO, warm = NO, joined = NO;
    uint64_t before = storeBytes();
    SGMotionMakeFile(movie, NO, ^BOOL(NSURL *stage) {
        output = stage;
        CHECK([jpeg writeToURL:stage atomically:YES]);
        dispatch_async(dispatch_get_main_queue(), ^{ started = YES; });
        CHECK(!dispatch_semaphore_wait(release, dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_SEC)));
        return YES;
    }, ^(BOOL ok) { CHECK(ok); warm = YES; });
    waitFor(^BOOL { return started; });
    CHECK(![fm fileExistsAtPath:movie.path]);
    SGMotionMakeFile(SGMotionMadeFile(@"warm"), NO, ^BOOL(NSURL *stage) {
        CHECK(NO);
        return NO;
    }, ^(BOOL ok) { CHECK(ok && warm); dispatch_async(dispatch_get_main_queue(), ^{ joined = YES; }); });
    writeFile(cached);
    __block BOOL read = NO;
    SGMotionPoster(cached, ^(UIImage *image) { CHECK(image); read = YES; });
    waitFor(^BOOL { return read; });
    CHECK(storeBytes() == before && !joined);
    dispatch_semaphore_signal(release);
    waitFor(^BOOL { return joined; });
    CHECK([[NSData dataWithContentsOfURL:movie] isEqual:jpeg] && ![fm fileExistsAtPath:output.path]);

    NSURL *stale = SGMotionMadeFile(@"stale");
    started = NO;
    __block BOOL finished = NO;
    SGMotionMakeFile(stale, NO, ^BOOL(NSURL *stage) {
        output = stage;
        CHECK([jpeg writeToURL:stage atomically:YES]);
        dispatch_async(dispatch_get_main_queue(), ^{ started = YES; });
        CHECK(!dispatch_semaphore_wait(release, dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_SEC)));
        return YES;
    }, ^(BOOL ok) { CHECK(!ok); dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; }); });
    waitFor(^BOOL { return started; });
    clear();
    CHECK([fm fileExistsAtPath:output.path]);
    dispatch_semaphore_signal(release);
    waitFor(^BOOL { return finished; });
    CHECK(![fm fileExistsAtPath:stale.path] && ![fm fileExistsAtPath:output.path]);
}

static void checkDeferredClear(void (^clear)(void), UIImage *frame) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *path = SGMotionMadeFile(@"overlap");
    NSURL *poster = [path URLByAppendingPathExtension:@"jpg"];
    @autoreleasepool {
        __attribute__((objc_precise_lifetime)) NSURL *first = SGMotionMadeFile(@"overlap");
        @autoreleasepool {
            NSURL *second = SGMotionMadeFile(@"overlap");
            CHECK(first != second);
            writeFile(first);
            writeFile(second);
            writeFile(second);
            clear();
            CHECK([fm fileExistsAtPath:second.path]);
        }
        dispatch_sync(SGMotionStoreQueue(), ^{});
        CHECK([fm fileExistsAtPath:first.path]);
        frameReply = nil;
        __block BOOL delivered = NO;
        SGMotionPoster(first, ^(UIImage *image) { CHECK(image); delivered = YES; });
        waitFor(^BOOL { return frameReply != nil; });
        frameReply(frame.CGImage, kCMTimeZero, nil);
        frameReply = nil;
        waitFor(^BOOL { return delivered; });
        // Image delivery can precede the sidecar write on the store queue.
        dispatch_sync(SGMotionStoreQueue(), ^{});
        CHECK([fm fileExistsAtPath:poster.path]);
    }
    dispatch_sync(SGMotionStoreQueue(), ^{});
    CHECK(![fm fileExistsAtPath:path.path] && ![fm fileExistsAtPath:poster.path]);
    @autoreleasepool {
        NSURL *renewed = SGMotionMadeFile(@"overlap");
        writeFile(renewed);
        clear();
        clear();
        writeFile(renewed);
    }
    dispatch_sync(SGMotionStoreQueue(), ^{});
    CHECK([fm fileExistsAtPath:path.path]);
}

static void checkClearDuringHandoff(UIImage *frame) {
    NSURL *clip = SGMotionMadeFile(@"clear after handoff");
    __block BOOL cleared = NO, made = NO;
    SGMotionMakeFile(clip, YES, ^BOOL(NSURL *stage) {
        if (![@"leased" writeToURL:stage atomically:YES encoding:NSUTF8StringEncoding error:nil]) return NO;
        // The next directory listing is the trim after the lease has been attached.
        duringTrim = ^{
            dispatch_sync(dispatch_get_main_queue(), ^{
                SGMotionStoreClear(^(BOOL ok) { CHECK(ok); cleared = YES; });
            });
        };
        return YES;
    }, ^(BOOL ok) { CHECK(ok); dispatch_async(dispatch_get_main_queue(), ^{ made = YES; }); });
    waitFor(^BOOL { return made && cleared; });
    storeBytes();
    if (frameReply) {
        frameReply(frame.CGImage, kCMTimeZero, nil);
        frameReply = nil;
        storeBytes();
    }
    CHECK([[NSString stringWithContentsOfURL:clip encoding:NSUTF8StringEncoding error:nil] isEqual:@"leased"]);
    CHECK(![NSData dataWithContentsOfURL:[clip URLByAppendingPathExtension:@"jpg"]]);
    __block BOOL missed = NO;
    SGMotionOpeningPoster(clip, ^(UIImage *image) { CHECK(!image); missed = YES; });
    waitFor(^BOOL { return missed && frameReply; });
    frameReply(NULL, kCMTimeZero, nil);
    frameReply = nil;
}

static void checkPosters(void (^clear)(void)) {
    Method method = class_getInstanceMethod(AVAssetImageGenerator.class, @selector(generateCGImageAsynchronouslyForTime:completionHandler:));
    IMP original = method_setImplementation(method, (IMP)holdFrame);
    NSURL *clip = SGMotionMadeFile(@"opening");
    NSURL *poster = [clip URLByAppendingPathExtension:@"jpg"];
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIImage *frame = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(12, 16) format:format] imageWithActions:^(UIGraphicsImageRendererContext *renderer) {
        [UIColor.redColor setFill];
        [renderer fillRect:CGRectMake(0, 0, 12, 16)];
    }];
    watch = YES;
    writeFile(clip);
    waitFor(^BOOL { return frameReply != nil; });
    __block BOOL missed = NO;
    SGMotionOpeningPoster(clip, ^(UIImage *image) { CHECK(!image); missed = YES; });
    waitFor(^BOOL { return missed; });
    uint64_t before = storeBytes();
    frameReply(frame.CGImage, kCMTimeZero, nil);
    frameReply = nil;
    uint64_t after = storeBytes();
    NSData *jpeg = [NSData dataWithContentsOfURL:poster];
    CHECK([UIImage imageWithData:jpeg] && after == before + jpeg.length);
    __block UIImage *hit = nil;
    SGMotionOpeningPoster(clip, ^(UIImage *image) { hit = image; });
    CHECK(hit && hit.size.width * 4 == hit.size.height * 3);
    NSURL *foreign = [poster.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"other.mp4.jpg"];
    CHECK([jpeg writeToURL:foreign atomically:YES]);
    clear();
    CHECK(![NSData dataWithContentsOfURL:poster] && [[NSData dataWithContentsOfURL:foreign] isEqual:jpeg]);
    CHECK([NSFileManager.defaultManager removeItemAtURL:foreign error:nil]);
    missed = NO;
    SGMotionOpeningPoster(clip, ^(UIImage *image) { CHECK(!image); missed = YES; });
    waitFor(^BOOL { return missed && frameReply; });
    clear();
    frameReply(frame.CGImage, kCMTimeZero, nil);
    frameReply = nil;
    CHECK(storeBytes() == before && ![NSData dataWithContentsOfURL:poster]);
    CHECK([jpeg writeToURL:poster atomically:YES]);
    hit = nil;
    SGMotionOpeningPoster(clip, ^(UIImage *image) { CHECK(image); hit = image; });
    waitFor(^BOOL { return hit != nil; });
    CHECK(hit.size.width * 4 == hit.size.height * 3);
    watch = NO;
    checkEncoder(clip, jpeg, clear);
    checkDeferredClear(clear, frame);
    checkClearDuringHandoff(frame);
    method_setImplementation(method, original);
    watch = NO;
}

static void checkCancellation(void) {
    sessions = [NSMutableArray array];
    __block BOOL delivered = NO;
    Method method = class_getClassMethod(NSURLSession.class, @selector(sessionWithConfiguration:delegate:delegateQueue:));
    IMP original = method_setImplementation(method, (IMP)sessionFactory);
    __block BOOL miss = NO;
    SGMotionPeekFile([NSURL URLWithString:@"https://fixture.invalid/not-kept"], ^(NSURL *file) {
        HARNESS_CHECK(!file);
        miss = YES;
    });
    waitFor(^BOOL { return miss || sessions.count; });
    HARNESS_CHECK(miss && sessions.count == 0);
    NSURL *url = [NSURL URLWithString:@"https://fixture.invalid/shared.mp4"];
    __block NSURL *retainedFile;
    SGMotionTicket *first = SGMotionRequestFile(url, ^(NSURL *file) { CHECK(NO); });
    SGMotionRequestFile(url, ^(NSURL *file) { retainedFile = file; });
    StoreSession *shared = latestAfter(0);
    [shared receive:49 expected:100];
    [first cancel];
    CHECK(!shared.task.cancelled);
    [shared finish:nil];
    waitFor(^BOOL { return retainedFile != nil; });
    // The remaining consumer's lease survives pressure after the cancelled peer is gone.
    for (NSUInteger i = 0; i < 41; i++)
        @autoreleasepool { writeFile(SGMotionMadeFile([NSString stringWithFormat:@"lease-%lu", (unsigned long)i])); }
    watch = NO;
    CHECK([NSFileManager.defaultManager fileExistsAtPath:retainedFile.path]);
    watch = YES;

    // Both waiters have already been captured for delivery when the first callback cancels
    // the second. Removing it from the transfer's original array alone cannot suppress it.
    NSUInteger deliveryCount = sessions.count;
    __block BOOL firstDelivered = NO, secondDelivered = NO;
    __block SGMotionTicket *second;
    NSURL *deliveryURL = [NSURL URLWithString:@"https://fixture.invalid/cancel-during-delivery.mp4"];
    SGMotionRequestFile(deliveryURL, ^(NSURL *file) {
        CHECK(file);
        [second cancel];
        firstDelivered = YES;
    });
    second = SGMotionRequestFile(deliveryURL, ^(NSURL *file) { secondDelivered = YES; });
    StoreSession *delivery = latestAfter(deliveryCount);
    [delivery receive:100 expected:100];
    [delivery finish:nil];
    CHECK(firstDelivered && !secondDelivered);

    for (NSNumber *progress in @[@49, @50, @51, @(-1), @0]) {
        NSString *address = [NSString stringWithFormat:@"https://fixture.invalid/progress-%@.mp4", progress];
        NSURL *remote = [NSURL URLWithString:address];
        NSUInteger count = sessions.count;
        SGMotionTicket *ticket = SGMotionRequestFile(remote, ^(NSURL *file) { CHECK(NO); });
        StoreSession *old = latestAfter(count);
        [old receive:progress.intValue <= 0 ? 0 : progress.unsignedIntegerValue expected:progress.intValue <= 0 ? progress.intValue : 100];
        [ticket cancel];
        CHECK(old.task.cancelled == (progress.intValue != 51));
        __block NSURL *replacementFile;
        SGMotionRequestFile(remote, ^(NSURL *file) { CHECK(file); replacementFile = file; });
        if (progress.intValue == 51) {
            CHECK(sessions.count == count + 1);
            [old finish:nil];
        } else {
            StoreSession *replacement = latestAfter(count + 1);
            // Intentionally cancelled requests must not retry, even if a timeout races cancel.
            [old finish:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]];
            CHECK(replacementFile == nil);
            [replacement receive:100 expected:100];
            [replacement finish:nil];
        }
        CHECK(replacementFile != nil);
        CHECK(sessions.count == count + (progress.intValue == 51 ? 1 : 2));
    }
    // A stale completion must leave the replacement joinable. Without that ownership
    // guard, each orphaned transfer can still deliver its own waiters, hiding the defect
    // until a later consumer asks for the same remote.
    NSUInteger staleCount = sessions.count;
    NSURL *staleURL = [NSURL URLWithString:@"https://fixture.invalid/stale-before-join.mp4"];
    SGMotionTicket *staleTicket = SGMotionRequestFile(staleURL, ^(NSURL *file) { CHECK(NO); });
    StoreSession *stale = latestAfter(staleCount);
    [staleTicket cancel];
    __block BOOL replacementDelivered = NO, joinedDelivered = NO;
    SGMotionRequestFile(staleURL, ^(NSURL *file) { CHECK(!file); replacementDelivered = YES; });
    StoreSession *replacement = latestAfter(staleCount + 1);
    [stale finish:cancelError()];
    SGMotionRequestFile(staleURL, ^(NSURL *file) { CHECK(!file); joinedDelivered = YES; });
    // An error leaves no cache file that could accidentally satisfy an orphaned joiner.
    [replacement finish:cancelError()];
    CHECK(replacementDelivered && joinedDelivered);
    CHECK(sessions.count == staleCount + 2);

    // An abandoned >half transfer finishes into cache without any completion.
    NSUInteger count = sessions.count;
    NSURL *cacheURL = [NSURL URLWithString:@"https://fixture.invalid/finish-to-cache.mp4"];
    SGMotionTicket *ticket = SGMotionRequestFile(cacheURL, ^(NSURL *file) { CHECK(NO); });
    StoreSession *cacheSession = latestAfter(count);
    [cacheSession receive:51 expected:100]; [ticket cancel]; [cacheSession finish:nil];
    __block NSURL *cached;
    dispatch_async(dispatch_get_main_queue(), ^{ SGMotionFile(cacheURL, ^(NSURL *file) { cached = file; }); });
    waitFor(^BOOL { return cached != nil; });
    CHECK(sessions.count == count + 1);
    count = sessions.count; delivered = NO;
    SGMotionRequestFile([NSURL URLWithString:@"https://fixture.invalid/certificate.mp4"], ^(NSURL *file) { CHECK(!file); delivered = YES; });
    StoreSession *permanent = latestAfter(count);
    [permanent finish:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorServerCertificateUntrusted userInfo:nil]];
    waitFor(^BOOL { return delivered; });
    CHECK(sessions.count == count + 1);
    NSURL *nextURL = [NSURL URLWithString:@"https://fixture.invalid/next.mp4"];
    SGMotionTicket *walk = [SGMotionTicket new];
    walk.ahead = YES;
    walk.child = SGMotionRequestFile(nextURL, ^(NSURL *file) { CHECK(file); });
    StoreSession *ahead = latestAfter(sessions.count);
    CHECK(!ahead.task.originalRequest.allowsExpensiveNetworkAccess);
    delivered = NO;
    SGMotionRequestFile(nextURL, ^(NSURL *file) { CHECK(file); delivered = YES; });
    count = sessions.count;
    [ahead finish:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet
        userInfo:@{NSURLErrorNetworkUnavailableReasonKey:@(NSURLErrorNetworkUnavailableReasonExpensive)}]];
    StoreSession *playing = latestAfter(count);
    CHECK(playing.task.originalRequest.allowsExpensiveNetworkAccess);
    [playing receive:100 expected:100];
    [playing finish:nil];
    CHECK(delivered);
    // Two transient failures terminate the request; there must be no third transfer.
    count = sessions.count; delivered = NO;
    SGMotionRequestFile([NSURL URLWithString:@"https://fixture.invalid/retry.mp4"], ^(NSURL *file) {
        CHECK(!file && !delivered);
        delivered = YES;
    });
    StoreSession *attempt = latestAfter(count);
    [attempt finish:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]];
    StoreSession *retry = latestAfter(count + 1);
    [retry finish:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]];
    CHECK(sessions.count == count + 2);
    CHECK(delivered);
    // The header ceiling still applies after introducing consumer tickets.
    count = sessions.count; delivered = NO;
    SGMotionRequestFile([NSURL URLWithString:@"https://fixture.invalid/oversize.mp4"], ^(NSURL *file) { CHECK(!file); delivered = YES; });
    StoreSession *oversize = latestAfter(count);
    [oversize receive:0 expected:30000001]; [oversize finish:cancelError()];
    waitFor(^BOOL { return delivered; });
    CHECK(sessions.count == count + 1);

    // An HTTP 200 HTML error page or non-ISO-BMFF garbage must not be promoted into the cache,
    // and must leave the URL clean so a subsequent valid MP4 download succeeds.
    NSURL *htmlURL = [NSURL URLWithString:@"https://fixture.invalid/html-200.mp4"];
    count = sessions.count; delivered = NO;
    SGMotionRequestFile(htmlURL, ^(NSURL *file) { CHECK(!file); delivered = YES; });
    StoreSession *htmlAttempt = latestAfter(count);
    NSData *html = [@"<!DOCTYPE html><html><body>Access Denied</body></html>" dataUsingEncoding:NSUTF8StringEncoding];
    [htmlAttempt receiveData:html expected:(int64_t)html.length];
    [htmlAttempt finish:nil];
    waitFor(^BOOL { return delivered; });
    CHECK(sessions.count == count + 1);
    __block BOOL peekDone = NO;
    SGMotionPeekFile(htmlURL, ^(NSURL *file) { CHECK(!file); peekDone = YES; });
    waitFor(^BOOL { return peekDone; });

    count = sessions.count; delivered = NO;
    SGMotionRequestFile(htmlURL, ^(NSURL *file) { CHECK(!file); delivered = YES; });
    StoreSession *zeroAttempt = latestAfter(count);
    [zeroAttempt receiveData:[NSMutableData dataWithLength:64] expected:64];
    [zeroAttempt finish:nil];
    waitFor(^BOOL { return delivered; });
    CHECK(sessions.count == count + 1);

    count = sessions.count; delivered = NO;
    SGMotionRequestFile(htmlURL, ^(NSURL *file) { CHECK(!file); delivered = YES; });
    StoreSession *truncated = latestAfter(count);
    [truncated receiveData:fakeMP4Bytes(64) expected:64];
    [truncated finish:nil];
    CHECK(delivered && sessions.count == count + 1);

    count = sessions.count;
    __block NSURL *validRecovered = nil;
    SGMotionRequestFile(htmlURL, ^(NSURL *file) { CHECK(file != nil); validRecovered = file; });
    StoreSession *validAttempt = latestAfter(count);
    [validAttempt receive:64 expected:64];
    [validAttempt finish:nil];
    waitFor(^BOOL { return validRecovered != nil; });
    CHECK(sessions.count == count + 1);

    method_setImplementation(method, original);
    sessions = nil;
}
int main(int argc, const char **argv) {
    @autoreleasepool {
        CHECK(argc == 2 || argc == 3);
        root = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        exchange(@selector(URLsForDirectory:inDomains:), @selector(testURLsForDirectory:inDomains:));
        exchange(@selector(fileExistsAtPath:), @selector(testExists:));
        exchange(@selector(createDirectoryAtURL:withIntermediateDirectories:attributes:error:), @selector(testCreate:withIntermediateDirectories:attributes:error:));
        exchange(@selector(contentsOfDirectoryAtURL:includingPropertiesForKeys:options:error:), @selector(testContents:includingPropertiesForKeys:options:error:));
        if (strcmp(argv[1], "missing-root") == 0) {
            missingRootTrim = dispatch_semaphore_create(0);
            CHECK(!dispatch_semaphore_wait(missingRootTrim, dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_SEC)));
            return 0;
        }
        CHECK(argc == 3);
        video = [NSData dataWithContentsOfFile:@(argv[2])];
        CHECK(video.length);
        watch = YES;
        NSURL *made = SGMotionMadeFile(@"a generated clip");
        CHECK(made.lastPathComponent.length == 44);
        watch = NO;
        CHECK(![NSFileManager.defaultManager fileExistsAtPath:root.path]);
        @autoreleasepool { checkIdleLaunchTrim(made.URLByDeletingLastPathComponent); }
        dispatch_sync(SGMotionStoreQueue(), ^{});
        CHECK([NSFileManager.defaultManager removeItemAtURL:SGMotionCardFile(@"leased card") error:nil]);
        watch = YES;
        writeFile(made);
        @autoreleasepool { checkByteTrim(made); }
        for (NSUInteger i = 0; i < 41; i++) {
            @autoreleasepool { writeFile(SGMotionMadeFile([NSString stringWithFormat:@"clip-%lu", (unsigned long)i])); }
        }
        watch = NO;
        __block BOOL cleared = NO;
        void (^clear)(void) = ^{
            cleared = NO;
            SGMotionStoreClear(^(BOOL ok) { HARNESS_CHECK(ok); cleared = YES; });
            waitFor(^BOOL { return cleared; });
        };
        checkCards(made.URLByDeletingLastPathComponent, clear);
        // Seed the documented address-hashed cache, then ask through the public remote entrypoint.
        NSURL *remote = [NSURL URLWithString:@"https://fixture.invalid/clip.mp4"];
        NSData *address = [remote.absoluteString dataUsingEncoding:NSUTF8StringEncoding];
        unsigned char digest[CC_SHA1_DIGEST_LENGTH]; CC_SHA1(address.bytes, (CC_LONG)address.length, digest);
        NSMutableString *name = [NSMutableString string];
        for (NSUInteger i = 0; i < sizeof(digest); i++) [name appendFormat:@"%02x", digest[i]];
        NSURL *cached = [made.URLByDeletingLastPathComponent URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"mp4"]];
        CHECK([fakeMP4Bytes(64) writeToURL:cached atomically:YES]);
        __block BOOL evicted = NO;
        SGMotionPeekFile(remote, ^(NSURL *file) { CHECK(!file); evicted = YES; });
        waitFor(^BOOL { return evicted; });
        CHECK(![NSFileManager.defaultManager fileExistsAtPath:cached.path]);
        CHECK([video writeToURL:cached atomically:YES]);
        CHECK([NSFileManager.defaultManager setAttributes:@{NSFileModificationDate: [NSDate dateWithTimeIntervalSince1970:1]}
            ofItemAtPath:cached.path error:nil]);
        watch = YES;
        __block NSUInteger replies = 0;
        void (^read)(NSURL *) = ^(NSURL *file) {
            CHECK(NSThread.isMainThread && [file isEqual:cached]);
            CHECK([[NSData dataWithContentsOfURL:file] isEqual:video]);
            NSDate *modified = [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil][NSFileModificationDate];
            CHECK([modified timeIntervalSince1970] > 1);
            replies++;
        };
        SGMotionFile(remote, read);
        SGMotionPeekFile(remote, read);
        // Main stays held: the hit has queued its delivery, then more than one cache's
        // worth of writes trims before the consumer can even receive the handoff.
        dispatch_semaphore_t written = dispatch_semaphore_create(0);
        for (NSUInteger i = 0; i < 41; i++) {
            @autoreleasepool {
                NSURL *next = SGMotionMadeFile([NSString stringWithFormat:@"after-hit-%lu", (unsigned long)i]);
                SGMotionMakeFile(next, YES, ^BOOL(NSURL *stage) {
                    return [@"later" writeToURL:stage atomically:YES encoding:NSUTF8StringEncoding error:nil];
                }, ^(BOOL ok) { CHECK(ok); if (i == 40) dispatch_semaphore_signal(written); });
            }
        }
        CHECK(dispatch_semaphore_wait(written, dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_SEC)) == 0);
        waitFor(^BOOL { return replies == 2; });
        checkCancellation();
        watch = NO;
        clear();
        HARNESS_CHECK([video writeToURL:cached atomically:YES]);
        @autoreleasepool {
            __block NSURL *lease;
            SGMotionPeekFile(remote, ^(NSURL *file) { lease = file; });
            waitFor(^BOOL { return lease != nil; });
            __block BOOL invalidated = NO;
            SGMotionPeekFile(remote, ^(NSURL *file) { HARNESS_CHECK(!file); invalidated = YES; });
            clear();
            waitFor(^BOOL { return invalidated; });
            HARNESS_CHECK([[NSData dataWithContentsOfURL:lease] isEqual:video]);
            lease = nil;
        }
        dispatch_sync(SGMotionStoreQueue(), ^{});
        HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:cached.path]);
        checkPosters(clear);
        CHECK([NSFileManager.defaultManager removeItemAtURL:root error:nil]);
        puts("motion store: pure names, background creation/trim and asynchronous cached lookup passed");
        return 0;
    }
}
