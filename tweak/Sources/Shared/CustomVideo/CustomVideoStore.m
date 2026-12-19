#import "CustomVideoStore.h"
#import "Core/SGDataRoot.h"
#import "Shared/AnimatedArtwork/SGCoverMedia.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import <unistd.h>

NSString *SGCustomVideoKey(NSString *uri) {
    if (![uri isKindOfClass:NSString.class]) return nil;
    NSString *prefix = @"spotify:track:";
    if ([uri hasPrefix:prefix]) return uri.length > prefix.length ? uri : nil;
    if (!SGLocalFileIs(uri)) return nil;
    NSRange hash = [uri rangeOfString:@"#" options:NSBackwardsSearch];
    if (hash.location != NSNotFound && NSMaxRange(hash) < uri.length) {
        NSString *suffix = [uri substringFromIndex:NSMaxRange(hash)];
        if ([suffix rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound)
            uri = [uri substringToIndex:hash.location];
    }
    return [uri componentsSeparatedByString:@":"].count == 6 ? uri : nil;
}

NSArray<NSString *> *SGCustomVideoExtensions(void) {
    return @[@"mp4", @"mov", @"m4v"];
}

static BOOL ownedName(NSString *name) {
    return [name isKindOfClass:NSString.class] && [name.lastPathComponent isEqual:name] &&
        [SGCustomVideoExtensions() containsObject:name.pathExtension] &&
        [[NSUUID alloc] initWithUUIDString:name.stringByDeletingPathExtension] != nil;
}

static BOOL discard(NSURL *file) {
    if (!file || !unlink(file.fileSystemRepresentation) || errno == ENOENT) return YES;
    NSLog(@"[spotifyglass] custom video: unlink failed: %s", strerror(errno));
    return NO;
}

@implementation SGCustomVideoStore {
    NSURL *_folder, *_manifest;
    NSDictionary<NSString *, NSString *> *_files;
    NSMutableDictionary<NSString *, NSUUID *> *_pending;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _folder = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"CustomVideo" isDirectory:YES];
    if (!_folder || ![NSFileManager.defaultManager createDirectoryAtURL:_folder withIntermediateDirectories:YES attributes:nil error:nil] ||
        ![_folder setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil]) return nil;
    _pending = [NSMutableDictionary dictionary];
    _manifest = [_folder URLByAppendingPathComponent:@"manifest.json" isDirectory:NO];
    NSError *error = nil;
    NSData *data = [NSData dataWithContentsOfURL:_manifest options:0 error:&error];
    if (!data && error.code != NSFileReadNoSuchFileError) return nil;
    id stored = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : @{};
    if (![stored isKindOfClass:NSDictionary.class]) return nil;
    _files = stored;
    NSMutableSet *referenced = [NSMutableSet set];
    for (NSString *key in _files) {
        NSString *name = _files[key];
        if (![SGCustomVideoKey(key) isEqual:key] || !ownedName(name) || [referenced containsObject:name]) return nil;
        [referenced addObject:name];
    }
    // A terminated import can leave a file on either side of the atomic manifest swap.
    for (NSURL *file in [NSFileManager.defaultManager contentsOfDirectoryAtURL:_folder includingPropertiesForKeys:nil options:0 error:nil]) {
        if (ownedName(file.lastPathComponent) && ![referenced containsObject:file.lastPathComponent]) discard(file);
    }
    return self;
}

- (NSURL *)fileForTrack:(NSString *)uri {
    if (!_files.count) return nil;
    NSString *key = SGCustomVideoKey(uri);
    NSString *name = key ? _files[key] : nil;
    return name ? [_folder URLByAppendingPathComponent:name isDirectory:NO] : nil;
}

- (BOOL)write:(NSDictionary *)files {
    NSData *data = [NSJSONSerialization dataWithJSONObject:files options:0 error:nil];
    if (![data writeToURL:_manifest options:NSDataWritingAtomic error:nil]) return NO;
    _files = files;
    return YES;
}

- (BOOL)commit:(NSURL *)file key:(NSString *)key {
    NSURL *old = [self fileForTrack:key];
    NSDictionary *previous = _files;
    NSMutableDictionary *next = [previous mutableCopy];
    next[key] = file.lastPathComponent;
    if (![self write:next]) return NO;
    if (!discard(old) && [self write:previous]) return NO;
    return YES;
}

- (SGCustomVideoImport)beginImportForTrack:(NSString *)uri completion:(void (^)(SGCustomVideoImportResult))completion {
    NSString *key = SGCustomVideoKey(uri);
    NSUUID *edit = NSUUID.UUID;
    if (key) _pending[key] = edit;
    return ^(NSURL *copy) {
        if (key && self->_pending[key] != edit) {
            discard(copy);
            completion(SGCustomVideoImportSuperseded);
            return;
        }
        NSString *ext = copy.pathExtension.lowercaseString;
        if (!key || ![SGCustomVideoExtensions() containsObject:ext]) {
            if (key) [self->_pending removeObjectForKey:key];
            discard(copy);
            completion(SGCustomVideoImportFailed);
            return;
        }
        NSString *name = [edit.UUIDString stringByAppendingPathExtension:ext];
        NSURL *file = [self->_folder URLByAppendingPathComponent:name isDirectory:NO];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            BOOL valid = SGCoverPlayable(copy) && [NSFileManager.defaultManager moveItemAtURL:copy toURL:file error:nil];
            if (!valid) discard(copy);
            dispatch_async(dispatch_get_main_queue(), ^{
                BOOL current = self->_pending[key] == edit;
                if (current) [self->_pending removeObjectForKey:key];
                BOOL saved = current && valid && [self commit:file key:key];
                if (!saved) discard(file);
                completion(!current ? SGCustomVideoImportSuperseded : saved ? SGCustomVideoImportSaved : SGCustomVideoImportFailed);
            });
        });
    };
}

- (BOOL)removeForTrack:(NSString *)uri {
    NSString *key = SGCustomVideoKey(uri);
    if (!key) return NO;
    [_pending removeObjectForKey:key];
    return !_files[key] || [self commit:nil key:key];
}
@end
