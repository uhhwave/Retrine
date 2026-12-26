// Remote videos kept as local files in Caches/Retrine/Motion, named by a hash of their address, and the
// videos the mod makes, named by a hash of their key. A video asked for again while it downloads joins the
// download in flight. Trimming keeps the newest clips within both budgets, except those still in use.
#import <AVFoundation/AVFoundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <objc/runtime.h>
#import <stdatomic.h>
#import <stdlib.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>
#import "Core/SGCore.h"
#import "Core/SGDataRoot.h"
#import "AnimatedArtwork.h"
#import "SGMotionTicket.h"

static const NSUInteger kFiles = 40;
static const uint64_t kStoreBytes = 300 * 1000 * 1000;
static NSString *const kCards = @"MotionCards";
static const NSUInteger kCardFiles = 8;
static const uint64_t kCardBytes = 30 * 1000 * 1000;
static NSCountedSet<NSString *> *sg_inUse; // store queue only; counts retained handoff URLs
static NSMutableSet<NSString *> *sg_pendingClear, *sg_trimPending;
static NSString *sg_activeStage;
// Bumped by each clear. A file the mod was asked to make before a clear is not made after it.
static _Atomic uint64_t sg_clearGeneration;
static uint64_t sg_clearedGeneration; // main queue: no inline hits while a clear drains the store
static void trim(NSURL *directory, BOOL launch);
static BOOL ownedClip(NSURL *file);
static void warmPoster(NSURL *file, uint64_t generation);
static void forgetPoster(NSString *name);

static NSURL *folder(BOOL cards) {
    return [SGDataRoot(NSCachesDirectory) URLByAppendingPathComponent:cards ? kCards : @"Motion" isDirectory:YES];
}

static BOOL removeOwned(NSURL *file) {
    if (!unlink(file.fileSystemRepresentation) || errno == ENOENT) return YES;
    SGLog(@"motion: cannot remove %@: %s", file.lastPathComponent, strerror(errno));
    return NO;
}

// An existing cache can be over budget even if artwork is never requested this launch.
__attribute__((constructor)) static void scheduleLaunchTrim(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), SGMotionStoreQueue(), ^{
        trim(folder(NO), YES);
        trim(folder(YES), YES);
    });
}

// The URL is the consumer's existing ownership handle. Its lease does not retain the
// URL, so dropping the last consumer releases the pin without a second lifecycle API.
@interface SGMotionFileLease : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) NSURL *remote;
@end
@implementation SGMotionFileLease
- (void)dealloc {
    NSString *path = _path;
    dispatch_async(SGMotionStoreQueue(), ^{
        [sg_inUse removeObject:path];
        if ([sg_inUse containsObject:path]) return;
        if ([sg_pendingClear containsObject:path]) {
            [sg_pendingClear removeObject:path];
            forgetPoster(path);
            NSURL *clip = [NSURL fileURLWithPath:path];
            removeOwned(clip);
            removeOwned([clip URLByAppendingPathExtension:@"jpg"]);
        }
        NSString *directory = path.stringByDeletingLastPathComponent;
        if ([sg_trimPending containsObject:directory.lastPathComponent])
            trim([NSURL fileURLWithPath:directory isDirectory:YES], NO);
    });
}
@end

static char leaseKey;
NSURL *SGMotionHandoffAddress(NSURL *file) {
    return ((SGMotionFileLease *)objc_getAssociatedObject(file, &leaseKey)).remote;
}
static void used(NSURL *file) {
    [NSFileManager.defaultManager setAttributes:@{NSFileModificationDate: NSDate.date} ofItemAtPath:file.path error:nil];
    [file removeCachedResourceValueForKey:NSURLContentModificationDateKey];
}
static BOOL handOff(NSURL *file, NSURL *remote, uint64_t generation) {
    if (generation != atomic_load(&sg_clearGeneration)) return NO;
    used(file);
    NSString *path = file.URLByResolvingSymlinksInPath.path;
    [sg_pendingClear removeObject:path];
    if (objc_getAssociatedObject(file, &leaseKey)) return YES;
    if (!sg_inUse) sg_inUse = [NSCountedSet set];
    SGMotionFileLease *lease = [SGMotionFileLease new];
    lease.remote = remote;
    // Directory enumeration resolves aliases (for example /tmp to /private/tmp).
    // Use the same physical identity for both handoffs and trimming.
    lease.path = path;
    [sg_inUse addObject:lease.path];
    objc_setAssociatedObject(file, &leaseKey, lease, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}
static NSURL *localFor(NSString *key, BOOL cards) {
    NSData *address = [key dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(address.bytes, (CC_LONG)address.length, digest);
    NSMutableString *name = [NSMutableString string];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) [name appendFormat:@"%02x", digest[i]];
    return [folder(cards) URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"mp4"]];
}

CGFloat SGMotionPixels(void) {
    return round(UIScreen.mainScreen.nativeBounds.size.width * 0.75);
}

NSURL *SGMotionMadeFile(NSString *key) {
    NSURL *file = localFor([@"made\n" stringByAppendingString:key], NO);
    if (file) dispatch_async(SGMotionStoreQueue(), ^{ used(file); });
    return file;
}

NSURL *SGMotionCardFile(NSString *key) {
    return localFor([@"card\n" stringByAppendingString:key], YES);
}

void SGMotionMakeFile(NSURL *file, BOOL warm, BOOL (^write)(NSURL *), void (^done)(BOOL)) {
    uint64_t generation = atomic_load(&sg_clearGeneration);
    dispatch_async(SGMotionStoreQueue(), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        NSURL *directory = file.URLByDeletingLastPathComponent;
        void (^deliver)(BOOL created) = ^(BOOL created) {
            if (!handOff(file, nil, generation)) { done(NO); return; }
            trim(directory, NO);
            if (created && warm) warmPoster(file, generation);
            done(YES);
        };
        BOOL (^needsWrite)(void) = ^BOOL {
            if (!file || generation != atomic_load(&sg_clearGeneration)) { done(NO); return NO; }
            if (![fm fileExistsAtPath:file.path]) return YES;
            deliver(NO);
            return NO;
        };
        if (!needsWrite()) return;
        static dispatch_queue_t encoder;
        if (!encoder) encoder = dispatch_queue_create("retrine.motion.encode", DISPATCH_QUEUE_SERIAL);
        dispatch_async(encoder, ^{
            __block NSURL *stage;
            // A preceding warm write may have published this key while we waited for the encoder.
            dispatch_sync(SGMotionStoreQueue(), ^{
                if (!needsWrite()) return;
                NSURL *destination = [file URLByAppendingPathExtension:@"stage"];
                if (![fm createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nil] ||
                    !removeOwned(destination)) { done(NO); return; }
                stage = destination;
                sg_activeStage = [directory.URLByResolvingSymlinksInPath.path stringByAppendingPathComponent:stage.lastPathComponent];
            });
            if (!stage) return;
            BOOL wrote = write(stage);
            dispatch_async(SGMotionStoreQueue(), ^{
                sg_activeStage = nil;
                if (!wrote || generation != atomic_load(&sg_clearGeneration) ||
                    ![fm moveItemAtURL:stage toURL:file error:nil]) {
                    removeOwned(stage);
                    removeOwned([stage URLByAppendingPathExtension:@"partial"]);
                    done(NO);
                    return;
                }
                deliver(YES);
            });
        });
    });
}

// Decimal MB, shared by every remote clip consumer. Reject advertised oversize
// bodies at the headers, and enforce the same ceiling for chunked/lying servers.
static const uint64_t kMaximumClipBytes = 30 * 1000 * 1000;
static const int64_t kFinishWithoutConsumerDivisor = 2;

@interface SGMotionWaiter : SGMotionTicket
@property (nonatomic, copy) void (^done)(NSURL *);
@end
@implementation SGMotionWaiter
- (void)cancel {
    self.done = nil;
    [super cancel];
}
@end

@interface SGMotionDownload : NSObject <NSURLSessionDataDelegate>
@property (nonatomic, strong) NSURL *remote, *local, *temporary;
@property (nonatomic, strong) NSFileHandle *output;
@property (nonatomic) NSUInteger retries;
@property (nonatomic) uint64_t generation;
@property (nonatomic) uint64_t received;
@property (nonatomic) NSInteger status;
@property (nonatomic) BOOL rejected;
@property (atomic) BOOL cancelled;
@property (nonatomic, strong) NSURLSessionDataTask *task;
@property (nonatomic, strong) NSMutableArray<SGMotionWaiter *> *waiters;
@end

static NSMutableDictionary<NSURL *, SGMotionDownload *> *sg_downloads; // main queue
static void download(SGMotionDownload *owner);

static BOOL wanted(SGMotionDownload *owner) {
    for (SGMotionWaiter *waiter in owner.waiters) if (!waiter.ahead) return YES;
    return NO;
}

static BOOL transientFailure(NSError *error, NSInteger status) {
    if (!error) return status == 0 || status == 408 || status == 429 || (status >= 500 && status < 600);
    if (![error.domain isEqual:NSURLErrorDomain]) return NO;
    switch (error.code) {
        case NSURLErrorTimedOut:
        case NSURLErrorCannotFindHost:
        case NSURLErrorCannotConnectToHost:
        case NSURLErrorNetworkConnectionLost:
        case NSURLErrorDNSLookupFailed:
        case NSURLErrorNotConnectedToInternet:
            return YES;
        default: return NO;
    }
}

@implementation SGMotionDownload
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
    didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    self.status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
    if (response.expectedContentLength > (int64_t)kMaximumClipBytes) {
        self.rejected = YES;
        completion(NSURLSessionResponseCancel);
        return;
    }
    if (self.status != 200) { completion(NSURLSessionResponseAllow); return; }
    // A unique partial outside the cache: trimming cannot remove an active write.
    NSString *pattern = [NSTemporaryDirectory() stringByAppendingPathComponent:@"retrine-motion-XXXXXX"];
    char *path = strdup(pattern.fileSystemRepresentation);
    int descriptor = mkstemp(path);
    if (descriptor >= 0) {
        self.temporary = [NSURL fileURLWithPath:@(path)];
        self.output = [[NSFileHandle alloc] initWithFileDescriptor:descriptor closeOnDealloc:YES];
    }
    free(path);
    if (!self.output) self.rejected = YES;
    completion(self.rejected ? NSURLSessionResponseCancel : NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (self.rejected) return;
    if (data.length > kMaximumClipBytes - self.received) {
        self.rejected = YES;
        [task cancel];
        return;
    }
    self.received += data.length;
    if (self.status != 200) return;
    NSError *error = nil;
    if (![self.output writeData:data error:&error]) {
        SGLog(@"motion: cannot write clip: %@", SGErrorCode(error));
        self.rejected = YES;
        [task cancel];
    }
}
static BOOL isISOBMFFTopLevelBox(const uint8_t type[4]) {
    static const char *const kBoxes[] = {"ftyp", "styp", "moov", "mdat", "free", "skip", "wide", "sidx", "moof"};
    for (size_t i = 0; i < sizeof(kBoxes) / sizeof(kBoxes[0]); i++)
        if (memcmp(type, kBoxes[i], 4) == 0) return YES;
    return NO;
}

static BOOL hasValidISOBMFFHeader(NSURL *file, uint64_t totalBytes) {
    if (!file || totalBytes < 8) return NO;
    NSFileHandle *reader = [NSFileHandle fileHandleForReadingFromURL:file error:nil];
    if (!reader) return NO;
    NSData *prefix = [reader readDataUpToLength:16 error:nil];
    [reader closeAndReturnError:nil];
    if (prefix.length < 8) return NO;
    const uint8_t *b = prefix.bytes;
    if (!isISOBMFFTopLevelBox(b + 4)) return NO;
    uint32_t size = ((uint32_t)b[0] << 24) | ((uint32_t)b[1] << 16) | ((uint32_t)b[2] << 8) | (uint32_t)b[3];
    uint64_t boxSize = size;
    if (size == 0) {
        boxSize = totalBytes;
    } else if (size == 1) {
        if (prefix.length < 16) return NO;
        boxSize = 0;
        for (int i = 8; i < 16; i++) boxSize = (boxSize << 8) | (uint64_t)b[i];
        if (boxSize < 16 || boxSize > totalBytes) return NO;
    } else if (size < 8 || boxSize > totalBytes) {
        return NO;
    }
    if ((memcmp(b + 4, "ftyp", 4) == 0 || memcmp(b + 4, "styp", 4) == 0) && boxSize < 12) return NO;
    return YES;
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    NSError *closeError = nil;
    BOOL closed = self.output && [self.output closeAndReturnError:&closeError];
    self.output = nil;
    BOOL validMedia = !self.rejected && !error && closed && self.status == 200 && self.received > 0 &&
                      hasValidISOBMFFHeader(self.temporary, self.received);
    BOOL invalidHeader = !self.rejected && !error && closed && self.status == 200 && self.received > 0 && !validMedia;
    if (invalidHeader) self.rejected = YES;
    __block BOOL kept = NO;
    if (validMedia) dispatch_sync(SGMotionStoreQueue(), ^{
        if (self.cancelled || self.generation != atomic_load(&sg_clearGeneration)) return;
        NSURL *directory = self.local.URLByDeletingLastPathComponent;
        if (![NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nil]) return;
        kept = [NSFileManager.defaultManager moveItemAtURL:self.temporary toURL:self.local error:nil];
        if (kept && handOff(self.local, self.remote, self.generation)) { trim(directory, NO); warmPoster(self.local, self.generation); }
    });
    if (!kept && self.temporary) {
        NSError *cleanup = nil;
        if (![NSFileManager.defaultManager removeItemAtURL:self.temporary error:&cleanup])
            SGLog(@"motion: cannot remove partial clip: %@", SGErrorCode(cleanup));
    }
    BOOL cancelled = [error.domain isEqual:NSURLErrorDomain] && error.code == NSURLErrorCancelled;
    NSNumber *reason = error.userInfo[NSURLErrorNetworkUnavailableReasonKey];
    BOOL refused = reason && reason.integerValue == NSURLErrorNetworkUnavailableReasonExpensive &&
        !task.originalRequest.allowsExpensiveNetworkAccess;
    BOOL again = !refused && !kept && !self.rejected && !cancelled && !self.cancelled && self.retries > 0 &&
        transientFailure(error, self.status);
    SGLog(@"motion: %@ %@ (%llu bytes, HTTP %ld)%@", self.remote.lastPathComponent, kept ? @"kept" : @"failed",
          (unsigned long long)self.received, (long)self.status,
          invalidHeader ? @", invalid media header" : self.rejected ? @", size or write rejected" : @"");
    [session finishTasksAndInvalidate];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (sg_downloads[self.remote] != self) return;
        if (!self.cancelled && self.waiters.count && (again || (refused && wanted(self)))) {
            if (!refused) self.retries--;
            download(self);
            return;
        }
        NSArray *waiting = [self.waiters copy];
        if (kept) [NSNotificationCenter.defaultCenter postNotificationName:SGMotionLocalAvailabilityChanged object:self.remote];
        [self.waiters removeAllObjects];
        [sg_downloads removeObjectForKey:self.remote];
        for (SGMotionWaiter *waiter in waiting) {
            waiter.onCancel = nil;
            void (^done)(NSURL *) = waiter.done;
            waiter.done = nil;
            if (done) done(kept ? self.local : nil);
        }
    });
}
@end

static void download(SGMotionDownload *owner) {
    owner.received = 0;
    owner.status = 0;
    owner.rejected = NO;
    owner.temporary = nil;
    NSOperationQueue *queue = [NSOperationQueue new];
    queue.maxConcurrentOperationCount = 1;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.defaultSessionConfiguration
                                                        delegate:owner delegateQueue:queue];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:owner.remote];
    request.allowsExpensiveNetworkAccess = wanted(owner);
    request.allowsConstrainedNetworkAccess = SGFlag(SGKeyMotionLowData, NO);
    owner.task = [session dataTaskWithRequest:request];
    [owner.task resume];
}

SGMotionTicket *SGMotionPeekFile(NSURL *remote, void (^done)(NSURL *file)) {
    SGMotionTicket *ticket = [SGMotionTicket new];
    uint64_t generation = atomic_load(&sg_clearGeneration);
    dispatch_block_t read = dispatch_block_create(0, ^{
        NSURL *local = remote ? localFor(remote.absoluteString, NO) : nil;
        BOOL exists = local && [NSFileManager.defaultManager fileExistsAtPath:local.path] && handOff(local, remote, generation);
        dispatch_async(dispatch_get_main_queue(), ^{
            ticket.onCancel = nil;
            if (!ticket.cancelled) done(exists && generation == atomic_load(&sg_clearGeneration) ? local : nil);
        });
    });
    ticket.onCancel = ^{ dispatch_block_cancel(read); };
    dispatch_async(SGMotionStoreQueue(), read);
    return ticket;
}

SGMotionTicket *SGMotionRequestFile(NSURL *remote, void (^done)(NSURL *file)) {
    SGMotionWaiter *ticket = [SGMotionWaiter new];
    if (!remote) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (!ticket.cancelled) done(nil); });
        return ticket;
    }
    if (!sg_downloads) sg_downloads = [NSMutableDictionary dictionary];
    SGMotionDownload *owner = sg_downloads[remote];
    BOOL joined = owner != nil;
    if (!owner) {
        owner = [SGMotionDownload new];
        owner.generation = atomic_load(&sg_clearGeneration);
        owner.remote = remote;
        owner.retries = 1;
        owner.waiters = [NSMutableArray array];
        sg_downloads[remote] = owner;
    }
    ticket.done = done;
    [owner.waiters addObject:ticket];
    __weak SGMotionWaiter *weakTicket = ticket;
    __weak SGMotionDownload *weakOwner = owner;
    ticket.onCancel = ^{
        SGMotionDownload *active = weakOwner;
        [active.waiters removeObjectIdenticalTo:weakTicket];
        if (!active || active.waiters.count || sg_downloads[remote] != active) return;
        int64_t expected = active.task.countOfBytesExpectedToReceive;
        int64_t received = active.task.countOfBytesReceived;
        if (expected > 0 && received > expected / kFinishWithoutConsumerDivisor) return;
        active.cancelled = YES;
        [sg_downloads removeObjectForKey:remote];
        [active.task cancel];
    };
    if (joined) return ticket;
    dispatch_async(SGMotionStoreQueue(), ^{
        NSURL *local = localFor(remote.absoluteString, NO);
        BOOL exists = [NSFileManager.defaultManager fileExistsAtPath:local.path];
        if (exists) handOff(local, remote, owner.generation);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (sg_downloads[remote] != owner) return;
            owner.local = local;
            if (local && !exists) { download(owner); return; }
            NSArray *waiting = [owner.waiters copy];
            [owner.waiters removeAllObjects];
            [sg_downloads removeObjectForKey:remote];
            for (SGMotionWaiter *waiter in waiting) {
                waiter.onCancel = nil;
                void (^completion)(NSURL *) = waiter.done;
                waiter.done = nil;
                if (completion) completion(local);
            }
        });
    });
    return ticket;
}

void SGMotionFile(NSURL *remote, void (^done)(NSURL *file)) {
    SGMotionRequestFile(remote, done);
}

#pragma mark - clearing

// The clips this store makes and nothing else in the folder: the hash of an address or key, then .mp4.
static BOOL ownedClip(NSURL *file) {
    NSString *name = file.lastPathComponent.stringByDeletingPathExtension;
    NSCharacterSet *notHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet;
    return [file.pathExtension isEqualToString:@"mp4"] && name.length == CC_SHA1_DIGEST_LENGTH * 2 &&
        [name rangeOfCharacterFromSet:notHex].location == NSNotFound;
}

static BOOL ownedPoster(NSURL *file) {
    return [file.pathExtension isEqual:@"jpg"] && ownedClip(file.URLByDeletingPathExtension);
}

// Store queue. A folder not yet made is empty; a listing or cleanup failure makes a clear incomplete.
static NSArray<NSURL *> *ownedFiles(NSURL *directory, BOOL cleanStages, BOOL *complete) {
    if (!directory) return @[];
    NSError *listing = nil;
    NSArray *keys = @[NSURLFileSizeKey, NSURLIsRegularFileKey, NSURLContentModificationDateKey];
    NSArray<NSURL *> *files = [NSFileManager.defaultManager contentsOfDirectoryAtURL:directory includingPropertiesForKeys:keys
                                                                             options:NSDirectoryEnumerationSkipsHiddenFiles error:&listing];
    if (!files) {
        if (![NSFileManager.defaultManager fileExistsAtPath:directory.path]) return @[];
        SGLog(@"motion: cannot list clips: %@", SGErrorCode(listing));
        if (complete) *complete = NO;
        return @[];
    }
    NSMutableArray<NSURL *> *owned = [NSMutableArray array];
    for (NSURL *file in files) {
        NSNumber *regular = nil;
        if (![file getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil] || !regular.boolValue) continue;
        if (ownedClip(file) || ownedPoster(file)) [owned addObject:file];
        else if (cleanStages) {
            // The shape and lyric encoders also use a private .partial beside their stage.
            NSURL *stage = [file.pathExtension isEqual:@"partial"] ? file.URLByDeletingPathExtension : file;
            BOOL staged = [stage.pathExtension isEqual:@"stage"] && ownedClip(stage.URLByDeletingPathExtension);
            if (!staged && !ownedClip(stage)) continue;
            NSString *path = [directory.URLByResolvingSymlinksInPath.path stringByAppendingPathComponent:stage.lastPathComponent];
            if (![sg_activeStage isEqual:path] && !removeOwned(file) && complete) *complete = NO;
        }
    }
    return owned;
}

static uint64_t clipBytes(NSURL *file) {
    NSNumber *size = nil;
    [file getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    return size.unsignedLongLongValue;
}

// Never key the cache by the handoff URL: retaining it pins the movie.
static NSCache<NSString *, UIImage *> *posters(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.totalCostLimit = 16 * 1024 * 1024;
    });
    return cache;
}

typedef void (^PosterReply)(UIImage *);
static NSMutableDictionary<NSString *, NSMutableArray<PosterReply> *> *posterJobs; // store queue

static void finishPoster(NSString *name, UIImage *image) {
    NSArray *replies = posterJobs[name];
    [posterJobs removeObjectForKey:name];
    if (image) {
        CGImageRef cg = image.CGImage;
        [posters() setObject:image forKey:name cost:CGImageGetBytesPerRow(cg) * CGImageGetHeight(cg)];
    }
    if (replies.count) dispatch_async(dispatch_get_main_queue(), ^{
        for (PosterReply reply in replies) reply(image);
    });
}

static void forgetPoster(NSString *name) {
    [posters() removeObjectForKey:name];
    finishPoster(name, nil);
}

static void trim(NSURL *directory, BOOL launch) {
    if (!directory) return;
    BOOL cards = [directory.lastPathComponent isEqual:kCards];
    NSUInteger maxFiles = cards ? kCardFiles : kFiles;
    uint64_t maxBytes = cards ? kCardBytes : kStoreBytes;
    NSMutableArray<NSURL *> *files = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSURL *> *companions = [NSMutableDictionary dictionary];
    uint64_t bytes = 0;
    for (NSURL *file in ownedFiles(directory, launch, NULL)) {
        if (ownedPoster(file)) {
            NSURL *clip = file.URLByDeletingPathExtension;
            if (![NSFileManager.defaultManager fileExistsAtPath:clip.path] &&
                removeOwned(file)) {
                forgetPoster(clip.URLByResolvingSymlinksInPath.path);
                continue;
            }
            companions[clip.lastPathComponent] = file;
        } else [files addObject:file];
        bytes += clipBytes(file);
    }
    NSUInteger count = files.count;
    [sg_trimPending removeObject:directory.lastPathComponent];
    // Card identifiers contain a session UUID, so previous launches cannot yield cache hits.
    BOOL sweepCards = launch && cards;
    if (!sweepCards && count <= maxFiles && bytes <= maxBytes) return;
    NSArray *oldestFirst = [files sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        NSDate *left = nil, *right = nil;
        [a getResourceValue:&left forKey:NSURLContentModificationDateKey error:nil];
        [b getResourceValue:&right forKey:NSURLContentModificationDateKey error:nil];
        return [left compare:right];
    }];
    for (NSURL *file in oldestFirst) {
        NSString *path = file.URLByResolvingSymlinksInPath.path;
        if ([sg_inUse containsObject:path]) continue;
        uint64_t size = clipBytes(file);
        if (!removeOwned(file)) continue;
        forgetPoster(path);
        NSURL *poster = companions[file.lastPathComponent];
        if (poster) {
            uint64_t posterSize = clipBytes(poster);
            if (removeOwned(poster)) bytes -= posterSize;
        }
        count--;
        bytes -= size;
        if (!sweepCards && count <= maxFiles && bytes <= maxBytes) return;
    }
    if (count <= maxFiles && bytes <= maxBytes) return;
    if (!sg_trimPending) sg_trimPending = [NSMutableSet set];
    [sg_trimPending addObject:directory.lastPathComponent];
}

void SGMotionStoreBytes(void (^done)(uint64_t bytes)) {
    dispatch_async(SGMotionStoreQueue(), ^{
        uint64_t total = 0;
        for (BOOL cards = NO; ; cards = YES) {
            for (NSURL *file in ownedFiles(folder(cards), NO, NULL)) total += clipBytes(file);
            if (cards) break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(total); });
    });
}

void SGMotionStoreClear(void (^done)(BOOL complete)) {
    uint64_t generation = atomic_fetch_add(&sg_clearGeneration, 1) + 1;
    dispatch_async(SGMotionStoreQueue(), ^{
        BOOL complete = YES;
        for (NSString *name in posterJobs.allKeys) finishPoster(name, nil);
        [posters() removeAllObjects];
        if (!sg_pendingClear) sg_pendingClear = [NSMutableSet set];
        for (BOOL cards = NO; ; cards = YES) {
            for (NSURL *file in ownedFiles(folder(cards), YES, &complete)) {
                NSString *path = file.URLByResolvingSymlinksInPath.path;
                if ([sg_inUse containsObject:path]) [sg_pendingClear addObject:path];
                else if (!removeOwned(file)) complete = NO;
            }
            if (cards) break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            sg_clearedGeneration = generation;
            done(complete);
        });
    });
    [NSNotificationCenter.defaultCenter postNotificationName:SGMotionLocalAvailabilityChanged object:nil];
    // A download from before the clear may not land afterwards, nor may a request after it join one:
    // its consumers get nothing and the next request fetches again.
    NSArray<SGMotionDownload *> *stale = sg_downloads.allValues;
    [sg_downloads removeAllObjects];
    for (SGMotionDownload *owner in stale) {
        owner.cancelled = YES;
        [owner.task cancel];
        NSArray *waiting = [owner.waiters copy];
        [owner.waiters removeAllObjects];
        for (SGMotionWaiter *waiter in waiting) {
            waiter.onCancel = nil;
            void (^completion)(NSURL *) = waiter.done;
            waiter.done = nil;
            if (completion) completion(nil);
        }
    }
}

static void extractPoster(NSURL *file, PosterReply done) {
    AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:[AVURLAsset assetWithURL:file]];
    generator.appliesPreferredTrackTransform = YES;
    [generator generateCGImageAsynchronouslyForTime:kCMTimeZero completionHandler:^(CGImageRef image, CMTime actual, NSError *error) {
        done(image ? [UIImage imageWithCGImage:image] : nil);
    }];
}

// Store queue. A write racing eviction or clear cannot publish into a later lifetime of this name.
static void generatePoster(NSURL *file, PosterReply reply) {
    NSString *name = file.URLByResolvingSymlinksInPath.path;
    NSMutableArray *job = posterJobs[name];
    if (job) {
        if (reply) [job addObject:reply];
        return;
    }
    if (!posterJobs) posterJobs = [NSMutableDictionary dictionary];
    job = [NSMutableArray array];
    if (reply) [job addObject:reply];
    posterJobs[name] = job;
    uint64_t generation = atomic_load(&sg_clearGeneration);
    NSURL *source = [NSURL fileURLWithPath:file.path];
    extractPoster(source, ^(UIImage *image) {
        NSData *jpeg = image ? UIImageJPEGRepresentation(image, 0.95) : nil;
        dispatch_async(SGMotionStoreQueue(), ^{
            if (generation != atomic_load(&sg_clearGeneration) || posterJobs[name] != job) return;
            if (![NSFileManager.defaultManager fileExistsAtPath:source.path]) {
                finishPoster(name, nil);
                return;
            }
            finishPoster(name, image);
            if ([jpeg writeToURL:[source URLByAppendingPathExtension:@"jpg"] atomically:YES])
                trim(source.URLByDeletingLastPathComponent, NO);
        });
    });
}

static void warmPoster(NSURL *file, uint64_t generation) {
    NSString *path = file.path;
    dispatch_async(SGMotionStoreQueue(), ^{
        if (generation == atomic_load(&sg_clearGeneration) && [NSFileManager.defaultManager fileExistsAtPath:path])
            generatePoster([NSURL fileURLWithPath:path], nil);
    });
}

static void readPoster(NSURL *file, BOOL opening, PosterReply done) {
    SGMotionFileLease *lease = objc_getAssociatedObject(file, &leaseKey);
    if (!lease) {
        if (opening) done(nil);
        else extractPoster(file, ^(UIImage *image) { dispatch_async(dispatch_get_main_queue(), ^{ done(image); }); });
        return;
    }
    NSString *name = lease.path;
    uint64_t generation = atomic_load(&sg_clearGeneration);
    if (opening && sg_clearedGeneration == generation) {
        UIImage *cached = [posters() objectForKey:name];
        if (cached) { done(cached); return; }
    }
    PosterReply deliver = ^(UIImage *image) {
        done(generation == atomic_load(&sg_clearGeneration) ? image : nil);
    };
    dispatch_async(SGMotionStoreQueue(), ^{
        if (generation != atomic_load(&sg_clearGeneration)) {
            dispatch_async(dispatch_get_main_queue(), ^{ deliver(nil); });
            return;
        }
        UIImage *image = [posters() objectForKey:name];
        if (!image && !posterJobs[name]) {
            NSData *jpeg = [NSData dataWithContentsOfURL:[file URLByAppendingPathExtension:@"jpg"]];
            if (jpeg) image = [[UIImage imageWithData:jpeg] imageByPreparingForDisplay];
            if (image) finishPoster(name, image);
        }
        if (image || opening) dispatch_async(dispatch_get_main_queue(), ^{ deliver(image); });
        if (!image) generatePoster(file, opening ? nil : deliver);
    });
}

void SGMotionPoster(NSURL *file, PosterReply done) {
    readPoster(file, NO, done);
}

void SGMotionOpeningPoster(NSURL *file, PosterReply done) {
    readPoster(file, YES, done);
}
