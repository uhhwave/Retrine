#import "SGModelStore.h"
#import <CommonCrypto/CommonDigest.h>
#import <Network/Network.h>
#import "Core/SGCore.h"
#import "Core/SGDataRoot.h"

static const int kRetries = 3;
static const long long kSpareSpace = 64ll * 1000 * 1000;

static long long totalBytes(const SGModelFiles *model) {
    long long total = 0;
    for (int i = 0; i < model->count; i++) total += model->files[i].size;
    return total;
}

static long long sizeOf(NSURL *url) {
    return [[NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil][NSFileSize] longLongValue];
}

NSString *SGModelBytes(long long bytes) {
    return [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile];
}

// By size only: the hashes were checked as each came in.
BOOL SGModelFilesIn(NSURL *folder, const SGModelFile *files, int count) {
    for (int i = 0; i < count; i++) {
        if (sizeOf([folder URLByAppendingPathComponent:files[i].path]) != files[i].size) return NO;
    }
    return YES;
}

static long long bytesIn(NSURL *url) {
    long long bytes = sizeOf(url);
    for (NSURL *file in [NSFileManager.defaultManager enumeratorAtURL:url includingPropertiesForKeys:@[NSURLFileSizeKey] options:0 errorHandler:nil]) bytes += sizeOf(file);
    return bytes;
}

BOOL SGModelRemoveFiles(NSArray<NSURL *> *urls, long long *freed) {
    NSFileManager *files = NSFileManager.defaultManager;
    BOOL found = NO;
    for (NSURL *url in urls) {
        if (![files fileExistsAtPath:url.path]) continue;
        found = YES;
        *freed += bytesIn(url);
        [files removeItemAtURL:url error:nil];
    }
    return found;
}

static NSString *sha256Of(NSURL *url) {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:url error:nil];
    if (!handle) return nil;
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    for (;;) {
        @autoreleasepool {
            NSData *chunk = [handle readDataUpToLength:1 << 20 error:nil];
            if (!chunk.length) break;
            CC_SHA256_Update(&context, chunk.bytes, (CC_LONG)chunk.length);
        }
    }
    [handle closeFile];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &context);
    NSMutableString *hex = [NSMutableString stringWithCapacity:2 * CC_SHA256_DIGEST_LENGTH];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

BOOL SGModelInBackground;
typedef SGModelStore *(*StoreMaker)(void);
static NSMutableDictionary<NSString *, NSValue *> *registered;

void SGModelRegister(NSString *folder, StoreMaker store) {
    if (!registered) registered = [NSMutableDictionary dictionary];
    registered[folder] = [NSValue valueWithPointer:store];
}

static NSString *sessionPrefix(void) {
    return [NSString stringWithFormat:@"%@.retrine.models.", NSBundle.mainBundle.bundleIdentifier];
}

static NSURL *noteIn(NSURL *folder) { return [folder URLByAppendingPathComponent:@"downloading.plist"]; }

@interface SGModelPiece : NSObject
@property (nonatomic) NSInteger model;
@property (nonatomic) SGModelFile file;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) NSURL *staged, *resume;
@property (nonatomic, strong) NSURLSessionDownloadTask *task;
@property (nonatomic) long long received;
@property (nonatomic) BOOL here, resumed, restart, verified;
@property (nonatomic) int attempts;
@property (nonatomic, copy) NSString *error;
- (BOOL)matchesTask:(NSURLSessionTask *)task restoring:(BOOL)restoring;
@end
@implementation SGModelPiece
- (BOOL)matchesTask:(NSURLSessionTask *)task restoring:(BOOL)restoring {
    if (_here) return NO;
    if (!_task && restoring) {
        _task = (NSURLSessionDownloadTask *)task;
        _resumed = YES;
    }
    return _task && _task.taskIdentifier == task.taskIdentifier;
}
@end

@interface SGModelSession : NSObject <NSURLSessionDownloadDelegate>
@property (nonatomic, weak) SGModelStore *store;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) dispatch_group_t recovery;
@property (nonatomic, copy) void (^eventsDone)(void);
@end

@interface SGModelStore ()
- (SGModelPiece *)pieceFor:(NSURLSessionTask *)task;
- (void)report;
- (void)completed:(NSURLSessionTask *)task error:(NSError *)error;
@property (nonatomic) BOOL checking, waiting;
@end

// Only the checksum runs off main. The delegate's serial queue must not return the temporary file
// until the store has accepted it, and all commits must precede iOS's completion.
@implementation SGModelSession
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didWriteData:(int64_t)written
 totalBytesWritten:(int64_t)totalWritten totalBytesExpectedToWrite:(int64_t)expected {
    dispatch_async(dispatch_get_main_queue(), ^{
        SGModelPiece *piece = [self.store pieceFor:task];
        if (!piece) return;
        piece.received = MIN(totalWritten, piece.file.size);
        self.store.waiting = NO;
        [self.store report];
    });
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didFinishDownloadingToURL:(NSURL *)location {
    __block SGModelPiece *piece;
    dispatch_sync(dispatch_get_main_queue(), ^{
        piece = [self.store pieceFor:task];
        if (piece && piece.file.size > 1000 * 1000) self.store.checking = YES;
    });
    if (!piece) return;
    SGModelFile file = piece.file;
    NSInteger status = [task.response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)task.response).statusCode : 0;
    BOOL answered = status == 200 || status == 206;
    long long size = sizeOf(location);
    NSString *hash = size == file.size ? sha256Of(location) : nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        SGModelStore *store = self.store;
        if ([store pieceFor:task] != piece) return;
        store.checking = NO;
        if ([store pieceFor:task] != piece) return;
        if (!answered && piece.resumed) {
            piece.restart = YES;
            return;
        }
        if (!answered || size != file.size || ![hash isEqualToString:@(file.sha256)]) {
            piece.error = !answered ? [NSString stringWithFormat:SGL(@"settings.dj.model.status", @"The server answered %ld for %@"), (long)status, file.path]
                                    : [NSString stringWithFormat:SGL(@"settings.dj.model.wrong_file", @"%@ is not the file %@ expects (%lld bytes%@)"), file.path, store.owner, size, hash ? SGL(@"settings.dj.model.checksum", @", another checksum") : @""];
            return;
        }
        NSFileManager *files = NSFileManager.defaultManager;
        [files createDirectoryAtURL:piece.staged.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        [files removeItemAtURL:piece.staged error:nil];
        NSError *error;
        if (![files moveItemAtURL:location toURL:piece.staged error:&error])
            piece.error = [NSString stringWithFormat:SGL(@"settings.dj.model.keep_error", @"%@ could not be kept (%@)"), file.path, error.localizedDescription];
        else piece.verified = YES;
    });
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{ [self.store completed:task error:error]; });
}

- (void)URLSessionDidFinishEventsForBackgroundURLSession:(NSURLSession *)session {
    dispatch_async(dispatch_get_main_queue(), ^{
        void (^done)(void) = self.eventsDone;
        self.eventsDone = nil;
        if (done) dispatch_group_notify(self.recovery, dispatch_get_main_queue(), done);
    });
}
@end

@implementation SGModelStore {
    const SGModelFiles *_models;
    NSString *_key, *_error, *_repo;
    NSMutableDictionary<NSURL *, SGModelPiece *> *_cancelling;
    NSArray<NSURL *> *_urls;
    NSArray<NSNumber *> *_missing;
    NSMutableSet<NSURL *> *_devTold;
    NSUInteger _knownGeneration;
    NSInteger _knownModel;
    NSInteger _cellularModel;
    SGModelSession *_sessions[2], *_running;
    NSMutableDictionary<NSString *, SGModelPiece *> *_pieces;
    NSString *_runID;
    long long _runBytes;
    double _progressNow;
    CFAbsoluteTime _reported;
    nw_path_monitor_t _monitor;
    BOOL _restoring, _oldPermission;
}

- (instancetype)initWithModels:(const SGModelFiles *)models count:(NSInteger)count repo:(NSString *)repo folder:(NSString *)folder key:(NSString *)key {
    if (!(self = [super init])) return nil;
    _models = models;
    _count = count;
    _repo = [repo copy];
    _key = [key copy];
    _folder = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:folder isDirectory:YES];
    if (!_folder) return nil;
    _cancelling = [NSMutableDictionary dictionary];
    _knownModel = NSNotFound;
    _cellularModel = NSNotFound;
    _devTold = [NSMutableSet set];
    return self;
}

- (void)dealloc {
    for (int i = 0; i < 2; i++) [_sessions[i].session invalidateAndCancel];
    if (_monitor) nw_path_monitor_cancel(_monitor);
}

- (NSArray<NSNumber *> *)partsOf:(NSInteger)model {
    const SGModelFiles *choice = &_models[model];
    if (!choice->partCount) return @[@(model)];
    NSMutableArray<NSNumber *> *parts = [NSMutableArray array];
    for (int i = 0; i < choice->partCount; i++) [parts addObject:@(choice->parts[i])];
    return parts;
}

- (long long)bytesOf:(NSArray<NSNumber *> *)parts {
    long long bytes = 0;
    for (NSNumber *part in parts) bytes += totalBytes(&_models[part.integerValue]);
    return bytes;
}

- (NSURL *)modelFolder:(const SGModelFiles *)model {
    return [_folder URLByAppendingPathComponent:model->folder isDirectory:YES];
}

- (NSURL *)devFolder:(const SGModelFiles *)model {
    return [[_folder URLByAppendingPathComponent:@"dev" isDirectory:YES] URLByAppendingPathComponent:model->folder isDirectory:YES];
}

- (NSURL *)stagingFolder:(const SGModelFiles *)model {
    return [_folder URLByAppendingPathComponent:model->staging isDirectory:YES];
}

- (NSURL *)resumeFile:(int)index of:(const SGModelFiles *)model {
    return [_folder URLByAppendingPathComponent:[NSString stringWithFormat:@"%@-%d.resume", model->staging, index]];
}

- (void)announce {
    [NSNotificationCenter.defaultCenter postNotificationName:self.notification object:nil];
}

- (NSInteger)chosen {
    NSInteger model = [NSUserDefaults.standardUserDefaults integerForKey:_key];
    return model > 0 && model < _count ? model : 0;
}

- (void)setChosen:(NSInteger)model {
    if (model == self.chosen) return;
    if (_running) [self cancel];
    [NSUserDefaults.standardUserDefaults setInteger:model forKey:_key];
    _error = nil;
    _generation++;
    SGLog(@"%@: %@ is now %@ (%@)", self.tag, self.noun, _models[model].folder,
          self.url ? @"on the iPhone" : self.missing.count < [self partsOf:model].count ? @"partly on the iPhone" : @"not downloaded");
    [self announce];
}

- (BOOL)isComplete:(NSInteger)model {
    for (NSNumber *part in [self partsOf:model]) {
        const SGModelFiles *files = &_models[part.integerValue];
        if (!SGModelFilesIn([self modelFolder:files], files->files, files->count)) return NO;
    }
    return YES;
}

- (NSURL *)folderOf:(NSInteger)index {
    const SGModelFiles *model = &_models[index];
    // Core ML can crash on a partially copied compiled model, even on a FLEX build.
    NSURL *folder = [self devFolder:model];
    int present = 0;
    for (int i = 0; i < model->count; i++) present += sizeOf([folder URLByAppendingPathComponent:model->files[i].path]) > 0;
    BOOL there = present == model->count, flex = NSClassFromString(@"FLEXManager") != nil;
    if (there && flex && ![_devTold containsObject:folder]) SGLog(@"%@: DEV MODEL: %@ is an unchecked local copy, not a download (a FLEX build)", self.tag, self.noun);
    if (there && !flex) SGLog(@"%@: only a FLEX build loads a dev model", self.tag);
    if (present && !there) SGLog(@"%@: the dev model has %d of its %d files, so it is not loaded", self.tag, present, model->count);
    if (there && flex) {
        [_devTold addObject:folder];
        return folder;
    }
    [_devTold removeObject:folder];
    return [self isComplete:index] ? [self modelFolder:model] : nil;
}

- (void)look {
    NSInteger index = self.chosen;
    if (_knownGeneration == _generation && _knownModel == index) return;
    _knownGeneration = _generation;
    _knownModel = index;
    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    NSMutableArray<NSNumber *> *missing = [NSMutableArray array];
    for (NSNumber *part in [self partsOf:index]) {
        NSURL *url = [self folderOf:part.integerValue];
        if (url) [urls addObject:url];
        else [missing addObject:part];
    }
    _urls = urls;
    _missing = missing;
}

- (NSArray<NSURL *> *)urls {
    [self look];
    return _missing.count ? nil : _urls;
}

- (NSArray<NSNumber *> *)missing {
    [self look];
    return _missing;
}

- (NSURL *)url { return self.urls.firstObject; }
- (SGModelState)state { return _running ? SGModelDownloading : self.url ? SGModelReady : SGModelMissing; }
- (BOOL)downloading { return _running != nil; }
- (double)progress { return _running ? _progressNow : self.url ? 1 : 0; }
- (BOOL)overCellular { return _cellularModel == self.chosen; }
- (NSString *)error { return _error; }
- (NSString *)sizeText { return [self sizeTextOf:self.chosen]; }
- (NSString *)sizeTextOf:(NSInteger)model { return SGModelBytes([self bytesOf:[self partsOf:model]]); }
- (NSString *)downloadText { return _running ? SGModelBytes(_runBytes) : self.url ? self.sizeText : SGModelBytes([self bytesOf:self.missing]); }

- (void)setChecking:(BOOL)checking {
    if (_checking == checking) return;
    _checking = checking;
    [self announce];
}

- (long long)pausedBytes {
    if (_running) return 0;
    long long bytes = 0;
    for (NSNumber *part in self.missing) bytes += [NSUserDefaults.standardUserDefaults integerForKey:_models[part.integerValue].pausedKey];
    return bytes;
}

- (long long)bytesToCome {
    long long left = 0;
    for (NSNumber *part in self.missing) {
        const SGModelFiles *model = &_models[part.integerValue];
        for (int i = 0; i < model->count; i++) {
            if (sizeOf([[self stagingFolder:model] URLByAppendingPathComponent:model->files[i].path]) != model->files[i].size) left += model->files[i].size;
        }
    }
    return left;
}

- (SGModelSession *)sessionOverCellular:(BOOL)cellular {
    if (_sessions[cellular]) return _sessions[cellular];
    NSString *folder = _folder.lastPathComponent;
    NSString *identifier = [NSString stringWithFormat:@"%@%@.%@", sessionPrefix(), folder, cellular ? @"any" : @"wifi"];
    NSURLSessionConfiguration *config = SGModelInBackground && registered[folder]
        ? [NSURLSessionConfiguration backgroundSessionConfigurationWithIdentifier:identifier]
        : NSURLSessionConfiguration.defaultSessionConfiguration;
    config.timeoutIntervalForRequest = 60;
    config.waitsForConnectivity = YES;
    config.allowsExpensiveNetworkAccess = cellular;
    config.allowsConstrainedNetworkAccess = cellular;
    NSOperationQueue *queue = [NSOperationQueue new];
    queue.maxConcurrentOperationCount = 1;
    SGModelSession *session = _sessions[cellular] = [SGModelSession new];
    session.recovery = dispatch_group_create();
    session.store = self;
    session.session = [NSURLSession sessionWithConfiguration:config delegate:session delegateQueue:queue];
    return session;
}

- (void)watchNetwork {
    _monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(_monitor, dispatch_get_main_queue());
    BOOL cellular = self.overCellular;
    __weak SGModelStore *weak = self;
    NSString *run = _runID;
    nw_path_monitor_set_update_handler(_monitor, ^(nw_path_t path) {
        SGModelStore *store = weak;
        if (!store || store->_runID != run) return;
        BOOL waiting = nw_path_get_status(path) != nw_path_status_satisfied || (!cellular && (nw_path_is_expensive(path) || nw_path_is_constrained(path)));
        if (waiting == store.waiting) return;
        store.waiting = waiting;
        [store announce];
    });
    nw_path_monitor_start(_monitor);
}

- (void)ask:(SGModelPiece *)piece resumeData:(NSData *)resume {
    piece.resumed = resume != nil;
    NSURL *url = [NSURL URLWithString:[_repo stringByAppendingString:piece.name]];
    NSURLSessionDownloadTask *task = resume ? [_running.session downloadTaskWithResumeData:resume] : [_running.session downloadTaskWithURL:url];
    task.taskDescription = [_runID stringByAppendingString:piece.name];
    piece.task = task;
    [task resume];
}

- (SGModelPiece *)pieceFor:(NSURLSessionTask *)task {
    SGModelPiece *piece = _pieces[task.taskDescription];
    return [piece matchesTask:task restoring:_restoring] ? piece : nil;
}

- (long long)bytesInModel:(NSInteger)model {
    long long bytes = 0;
    for (SGModelPiece *piece in _pieces.allValues) if (model == NSNotFound || piece.model == model) bytes += piece.received;
    return bytes;
}

- (void)report {
    if (!_running) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    _progressNow = (double)[self bytesInModel:NSNotFound] / _runBytes;
    if (now - _reported < 0.25 && _progressNow < 1) return;
    _reported = now;
    [self announce];
}

- (void)endRun {
    if (_oldPermission) _cellularModel = NSNotFound;
    _oldPermission = _restoring = _checking = _waiting = NO;
    _running = nil;
    _runID = nil;
    _pieces = nil;
    if (_monitor) nw_path_monitor_cancel(_monitor);
    _monitor = nil;
    [NSFileManager.defaultManager removeItemAtURL:noteIn(_folder) error:nil];
}

- (void)installIfReady:(NSInteger)index {
    const SGModelFiles *model = &_models[index];
    if ([self isComplete:index]) return;
    for (SGModelPiece *piece in _pieces.allValues) if (piece.model == index && !piece.here) return;
    NSFileManager *files = NSFileManager.defaultManager;
    for (int i = 0; i < model->count; i++) [files removeItemAtURL:[self resumeFile:i of:model] error:nil];
    [files removeItemAtURL:[self modelFolder:model] error:nil];
    NSError *error;
    if (![files moveItemAtURL:[self stagingFolder:model] toURL:[self modelFolder:model] error:&error]) {
        _error = [NSString stringWithFormat:SGL(@"settings.dj.model.move_error", @"The download could not be put in place (%@)"), error.localizedDescription];
        [self cancel];
        return;
    }
    [NSUserDefaults.standardUserDefaults removeObjectForKey:model->pausedKey];
    _generation++;
    if (self.installed) self.installed();
    for (SGModelPiece *piece in _pieces.allValues) {
        if (![self isComplete:piece.model]) {
            [self announce];
            return;
        }
    }
    [self endRun];
    [self announce];
}

- (void)accept:(SGModelPiece *)piece {
    piece.here = YES;
    piece.received = piece.file.size;
    NSString *run = _runID;
    [self report];
    if (_runID == run) [self installIfReady:piece.model];
}

- (void)request:(SGModelPiece *)piece {
    NSData *resume = [NSData dataWithContentsOfURL:piece.resume];
    [NSFileManager.defaultManager removeItemAtURL:piece.resume error:nil];
    [self ask:piece resumeData:resume];
}

- (void)recoverOrRequest:(SGModelPiece *)piece {
    if (sizeOf(piece.staged) != piece.file.size) {
        [self request:piece];
        return;
    }
    NSString *run = _runID;
    dispatch_group_t recovery = _running.recovery;
    dispatch_group_enter(recovery);
    [_running.session.delegateQueue addOperationWithBlock:^{
        BOOL valid = [sha256Of(piece.staged) isEqualToString:@(piece.file.sha256)];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_runID == run) {
                if (valid) [self accept:piece];
                else {
                    [NSFileManager.defaultManager removeItemAtURL:piece.staged error:nil];
                    [self request:piece];
                }
            }
            dispatch_group_leave(recovery);
        });
    }];
}

- (void)completed:(NSURLSessionTask *)task error:(NSError *)error {
    SGModelPiece *piece = [self pieceFor:task];
    if (!piece) return;
    if (piece.restart) {
        piece.restart = NO;
        [self ask:piece resumeData:nil];
        return;
    }
    if (piece.error) {
        piece.received = 0;
        _error = piece.error;
        [self cancel];
    } else if (!error && sizeOf(piece.staged) == piece.file.size) {
        if (piece.verified) [self accept:piece];
        else [self recoverOrRequest:piece];
    } else {
        NSData *resume = error.userInfo[NSURLSessionDownloadTaskResumeData];
        if (++piece.attempts <= kRetries) [self ask:piece resumeData:resume];
        else {
            if (resume) [resume writeToURL:piece.resume atomically:YES];
            _error = error.localizedDescription ?: [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotCreateFile userInfo:nil].localizedDescription;
            [self cancel];
        }
    }
}

- (void)requestMissing:(NSArray<NSNumber *> *)models {
    NSString *run = _runID;
    for (SGModelPiece *piece in _pieces.allValues) {
        if (piece.here || piece.task || _cancelling[piece.resume]) continue;
        [self recoverOrRequest:piece];
    }
    [self report];
    for (NSNumber *model in models) if (_runID == run) [self installIfReady:model.integerValue];
}

- (void)finishCancellation:(SGModelPiece *)piece data:(NSData *)data {
    if (_cancelling[piece.resume] != piece) return;
    [_cancelling removeObjectForKey:piece.resume];
    if ([self isComplete:piece.model]) return;
    if (data) [data writeToURL:piece.resume atomically:YES];
    SGModelPiece *next = _pieces[[_runID stringByAppendingString:piece.name]];
    if (next && !next.here && !next.task && !_restoring) [self recoverOrRequest:next];
}

- (void)cancelPiece:(SGModelPiece *)piece recovery:(dispatch_group_t)recovery {
    NSURLSessionDownloadTask *task = piece.task;
    if (!task || task.state == NSURLSessionTaskStateCompleted) {
        [self finishCancellation:piece data:nil];
        return;
    }
    if (_cancelling[piece.resume] != piece) {
        [task cancel];
        return;
    }
    dispatch_group_enter(recovery);
    [task cancelByProducingResumeData:^(NSData *data) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finishCancellation:piece data:data];
            dispatch_group_leave(recovery);
        });
    }];
}

- (void)start:(NSArray<NSNumber *> *)models restoring:(NSString *)identifier {
    _error = nil;
    _runID = identifier ?: NSUUID.UUID.UUIDString;
    _restoring = identifier != nil;
    _reported = _progressNow = 0;
    _runBytes = [self bytesOf:models];
    _pieces = [NSMutableDictionary dictionary];
    NSMutableArray *folders = [NSMutableArray array];
    for (NSNumber *index in models) {
        const SGModelFiles *model = &_models[index.integerValue];
        [folders addObject:model->folder];
        NSURL *stage = [self stagingFolder:model];
        [NSFileManager.defaultManager createDirectoryAtURL:stage withIntermediateDirectories:YES attributes:nil error:nil];
        for (int i = 0; i < model->count; i++) {
            SGModelPiece *piece = [SGModelPiece new];
            piece.model = index.integerValue;
            piece.file = model->files[i];
            piece.name = [NSString stringWithFormat:@"%@/%@", model->folder, piece.file.path];
            piece.staged = [stage URLByAppendingPathComponent:piece.file.path];
            piece.resume = [self resumeFile:i of:model];
            _pieces[[_runID stringByAppendingString:piece.name]] = piece;
        }
    }
    [_folder setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    if (registered[_folder.lastPathComponent]) {
        NSError *error;
        if (![@{@"models": folders, @"cellular": @(self.overCellular), @"run": _runID} writeToURL:noteIn(_folder) error:&error]) {
            _error = error.localizedDescription;
            [self endRun];
            [self announce];
            return;
        }
    }
    _running = [self sessionOverCellular:self.overCellular];
    [self watchNetwork];
    NSString *run = _runID;
    if (!_restoring) {
        [self announce];
        if (_runID == run) [self requestMissing:models];
        return;
    }
    NSDictionary<NSString *, SGModelPiece *> *restored = _pieces;
    dispatch_group_t recovery = _running.recovery;
    dispatch_group_enter(recovery);
    [_running.session getAllTasksWithCompletionHandler:^(NSArray<NSURLSessionTask *> *tasks) {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (NSURLSessionTask *task in tasks) {
                if (![task.taskDescription hasPrefix:run]) continue;
                SGModelPiece *piece = restored[task.taskDescription];
                if (![piece matchesTask:task restoring:YES]) [task cancel];
                else piece.received = MIN(task.countOfBytesReceived, piece.file.size);
            }
            if (self->_runID == run) {
                self->_restoring = NO;
                [self requestMissing:models];
            } else {
                for (SGModelPiece *piece in restored.allValues)
                    if (!piece.here) [self cancelPiece:piece recovery:recovery];
            }
            dispatch_group_leave(recovery);
        });
    }];
    [self announce];
}

- (void)carryOn {
    if (_running) return;
    NSDictionary *note = [NSDictionary dictionaryWithContentsOfURL:noteIn(_folder) error:nil];
    NSString *run = note[@"run"];
    if (![run isKindOfClass:NSString.class] || ![note[@"models"] isKindOfClass:NSArray.class]) return;
    BOOL cellular = [note[@"cellular"] isEqual:@YES];
    NSMutableArray *models = [NSMutableArray array];
    for (NSNumber *model in self.missing) if ([note[@"models"] containsObject:_models[model.integerValue].folder]) [models addObject:model];
    if (!models.count) {
        [[self sessionOverCellular:cellular].session getAllTasksWithCompletionHandler:^(NSArray<NSURLSessionTask *> *tasks) {
            for (NSURLSessionTask *task in tasks) if ([task.taskDescription hasPrefix:run]) [task cancel];
        }];
        [self endRun];
        return;
    }
    _oldPermission = cellular && !self.overCellular;
    if (cellular) _cellularModel = self.chosen;
    [self start:models restoring:run];
}

- (void)download {
    if (_running || self.url) return;
    NSURL *support = _folder.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent;
    NSNumber *free = [support resourceValuesForKeys:@[NSURLVolumeAvailableCapacityForImportantUsageKey] error:nil][NSURLVolumeAvailableCapacityForImportantUsageKey];
    long long wanted = [self bytesToCome] + kSpareSpace;
    if (free && free.longLongValue < wanted) {
        _error = [NSString stringWithFormat:SGL(@"settings.dj.model.no_space", @"The iPhone has %@ free, and %@ needs %@ more."), SGModelBytes(free.longLongValue), self.noun, SGModelBytes(wanted - free.longLongValue)];
        SGLog(@"%@: the download does not start: %@", self.tag, _error);
        [self announce];
        return;
    }
    [self start:self.missing restoring:nil];
}

- (void)downloadOverCellular {
    if (!_running) {
        _cellularModel = self.chosen;
        [self download];
        return;
    }
    if (self.overCellular) return;
    NSInteger model = self.chosen;
    [self cancel];
    if (self.chosen != model || self.downloading) return;
    _cellularModel = model;
    [self download];
}

- (void)cancel {
    for (SGModelPiece *piece in _pieces.allValues) {
        if (piece.here || (!_restoring && (!piece.task || piece.task.state == NSURLSessionTaskStateCompleted))) continue;
        // Discovery owns the restored tasks until it can account for every piece, including absent ones.
        _cancelling[piece.resume] = piece;
        if (!_restoring) [self cancelPiece:piece recovery:_running.recovery];
    }
    if (_running) for (NSNumber *part in self.missing) {
        [NSUserDefaults.standardUserDefaults setInteger:(NSInteger)[self bytesInModel:part.integerValue] forKey:_models[part.integerValue].pausedKey];
    }
    [self endRun];
    _generation++;
    [self announce];
}

- (NSArray<NSURL *> *)filesOf:(NSInteger)index {
    const SGModelFiles *model = &_models[index];
    NSMutableArray<NSURL *> *urls = [NSMutableArray arrayWithObjects:[self modelFolder:model], [self stagingFolder:model], [self devFolder:model], nil];
    for (int i = 0; i < model->count; i++) [urls addObject:[self resumeFile:i of:model]];
    if (self.more) [urls addObjectsFromArray:self.more(index)];
    return urls;
}

- (void)removeModel:(NSInteger)index {
    const SGModelFiles *model = &_models[index];
    for (int i = 0; i < model->count; i++) [_cancelling removeObjectForKey:[self resumeFile:i of:model]];
    long long freed = 0;
    SGModelRemoveFiles([self filesOf:index], &freed);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:_models[index].pausedKey];
    SGLog(@"%@: %@ is removed, %@ freed", self.tag, _models[index].folder, SGModelBytes(freed));
    _generation++;
    [self announce];
}

- (void)remove {
    [self cancel];
    for (NSNumber *part in self.url ? [self partsOf:self.chosen] : self.missing) [self removeModel:part.integerValue];
}

- (NSArray<NSNumber *> *)others {
    NSArray<NSNumber *> *used = [self partsOf:self.chosen];
    NSMutableArray<NSNumber *> *others = [NSMutableArray array];
    for (NSInteger i = 0; i < _count; i++) if (!_models[i].partCount && ![used containsObject:@(i)]) [others addObject:@(i)];
    return others;
}

- (long long)otherBytes {
    long long bytes = 0;
    for (NSNumber *other in self.others) {
        for (NSURL *url in [self filesOf:other.integerValue]) {
            if ([NSFileManager.defaultManager fileExistsAtPath:url.path]) bytes += bytesIn(url);
        }
    }
    return bytes;
}

- (void)removeOthers {
    for (NSNumber *other in self.others) [self removeModel:other.integerValue];
}

@end

void SGModelCarryOn(void) {
    NSURL *root = SGDataRoot(NSApplicationSupportDirectory);
    for (NSString *folder in registered) {
        if (![NSFileManager.defaultManager fileExistsAtPath:noteIn([root URLByAppendingPathComponent:folder]).path]) continue;
        [((StoreMaker)registered[folder].pointerValue)() carryOn];
    }
}

BOOL SGModelBackgroundEvents(NSString *identifier, void (^done)(void)) {
    if (![identifier hasPrefix:sessionPrefix()]) return NO;
    NSString *name = [identifier substringFromIndex:sessionPrefix().length];
    NSValue *maker = registered[name.stringByDeletingPathExtension];
    if (!maker) {
        done();
        return YES;
    }
    SGModelStore *store = ((StoreMaker)maker.pointerValue)();
    if (!store) {
        done();
        return YES;
    }
    SGModelSession *session = [store sessionOverCellular:[name.pathExtension isEqualToString:@"any"]];
    session.eventsDone = done;
    [store carryOn];
    return YES;
}
