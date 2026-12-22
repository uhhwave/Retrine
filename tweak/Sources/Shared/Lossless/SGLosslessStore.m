#import "SGLosslessStore.h"
#import "SGLosslessFileGeneration.h"
#import "SGLosslessFormat.h"
#import <errno.h>
#import <fcntl.h>
#import <stdatomic.h>
#import <unistd.h>

static NSString *const kIndex = @".index.plist";   // track URI -> file name

// Owned by the coordinator's serial store queue (sg_storeQueue).
static NSDictionary *sg_indexCache;
static NSArray<NSNumber *> *sg_indexGeneration;
static uint64_t sg_indexRevision;
static NSArray<NSString *> *sg_dirFiles;
static NSArray<NSNumber *> *sg_dirGeneration;
static uint64_t sg_dirRevision;

@interface SGLosslessTagSummary : NSObject
@property (nonatomic, strong) NSArray *generation;
@property (nonatomic, strong) NSString *foldedTitle;
@property (nonatomic) double duration;
@property (nonatomic) BOOL supported;
@end
@implementation SGLosslessTagSummary
@end
static NSMutableDictionary<NSString *, SGLosslessTagSummary *> *sg_summaries;

static void invalidateStoreCaches(void) {
    sg_indexCache = nil;
    sg_indexGeneration = nil;
    sg_dirFiles = nil;
    sg_dirGeneration = nil;
}

static NSArray<NSNumber *> *statGeneration(NSString *path, int *errOut) {
    struct stat info;
    if (stat(path.fileSystemRepresentation, &info) != 0) {
        if (errOut) *errOut = errno;
        return nil;
    }
    if (errOut) *errOut = 0;
    return @[@(info.st_dev), @(info.st_ino), @(info.st_size),
             @(info.st_mtimespec.tv_sec), @(info.st_mtimespec.tv_nsec),
             @(info.st_ctimespec.tv_sec), @(info.st_ctimespec.tv_nsec)];
}

static BOOL sg_created;
static NSString *directoryPath(void) {
    static NSString *directory;
    if (!directory) {
        NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        directory = [documents stringByAppendingPathComponent:@"Lossless"];
    }
    return directory;
}

NSString *SGLosslessStoreDirectory(void) {
    NSString *path = directoryPath();
    if (!sg_created) sg_created = [NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL];
    return path;
}

static dispatch_source_t sg_watch;
static BOOL sg_parent;
static _Atomic uint64_t sg_revision;
uint64_t SGLosslessStoreRevision(void) { return atomic_load(&sg_revision); }

BOOL SGLosslessStoreObserve(dispatch_queue_t queue, dispatch_block_t changed) {
    NSString *path = SGLosslessStoreDirectory();
    BOOL parent = !sg_created;
    if (sg_watch && sg_parent == parent) return YES;
    if (sg_watch) { dispatch_source_cancel(sg_watch); sg_watch = nil; }
    NSString *watched = parent ? path.stringByDeletingLastPathComponent : path;
    int fd = open(watched.fileSystemRepresentation, O_EVTONLY | O_DIRECTORY);
    if (fd < 0 && !parent) {
        sg_created = NO;
        parent = YES;
        fd = open(path.stringByDeletingLastPathComponent.fileSystemRepresentation, O_EVTONLY | O_DIRECTORY);
    }
    if (fd < 0) return NO;
    sg_parent = parent;
    dispatch_source_t watch = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, fd,
        DISPATCH_VNODE_WRITE | DISPATCH_VNODE_RENAME | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_REVOKE, queue);
    sg_watch = watch;
    dispatch_source_set_cancel_handler(watch, ^{ close(fd); });
    dispatch_source_set_event_handler(watch, ^{
        if (sg_watch != watch) return;
        if (parent || dispatch_source_get_data(watch) & (DISPATCH_VNODE_RENAME | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_REVOKE)) {
            dispatch_source_cancel(watch);
            sg_watch = nil;
            sg_created = NO;
            SGLosslessStoreObserve(queue, changed);
        }
        invalidateStoreCaches();
        atomic_fetch_add(&sg_revision, 1);
        dispatch_async(dispatch_get_main_queue(), changed);
    });
    dispatch_resume(watch);
    return YES;
}

static NSString *indexPath(void) {
    return [directoryPath() stringByAppendingPathComponent:kIndex];
}

static NSString *folded(NSString *text) {
    return [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]
        stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
}

// A file's title tag and length, read once per file and kept by name and modification date. Lossless.x
// looks things up on one serial queue, which is all that touches the cache.
static NSDictionary *tags(NSString *path, NSArray *generation) {
    static NSMutableDictionary<NSString *, NSDictionary *> *cache;
    if (!cache) cache = [NSMutableDictionary dictionary];
    if (!generation) { [cache removeObjectForKey:path]; return nil; }
    NSDictionary *entry = cache[path];
    if ([entry[@"generation"] isEqual:generation]) return entry[@"tags"];
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    AudioFileID file;
    if (AudioFileOpenURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], kAudioFileReadPermission, 0, &file) == noErr) {
        AudioStreamBasicDescription source = {0};
        UInt32 size = sizeof source;
        if (AudioFileGetProperty(file, kAudioFilePropertyDataFormat, &size, &source) == noErr && SGLosslessSupportsFormat(source))
            found[@"supported"] = @YES;
        CFDictionaryRef info = NULL;
        size = sizeof info;
        if (AudioFileGetProperty(file, kAudioFilePropertyInfoDictionary, &size, &info) == noErr && info) {
            NSDictionary *read = CFBridgingRelease(info);
            if (read[@kAFInfoDictionary_Title]) found[@"title"] = read[@kAFInfoDictionary_Title];
            if (read[@kAFInfoDictionary_ApproximateDurationInSeconds]) found[@"duration"] = @([read[@kAFInfoDictionary_ApproximateDurationInSeconds] doubleValue]);
        }
        AudioFileClose(file);
    }
    if (!entry && cache.count >= 256) [cache removeObjectForKey:cache.keyEnumerator.nextObject];
    cache[path] = @{@"generation":generation, @"tags":found};
    return found;
}

static SGLosslessTagSummary *summary(NSString *name, NSString *path) {
    NSArray *generation = SGLosslessFileGeneration(path);
    SGLosslessTagSummary *entry = sg_summaries[name];
    if ([generation isEqual:entry.generation]) return entry;
    NSDictionary *tag = tags(path, generation);
    if (!tag || ![generation isEqual:SGLosslessFileGeneration(path)]) {
        [sg_summaries removeObjectForKey:name];
        return nil;
    }
    entry = [SGLosslessTagSummary new];
    entry.generation = generation;
    entry.foldedTitle = tag[@"title"] ? folded(tag[@"title"]) : nil;
    entry.duration = [tag[@"duration"] doubleValue];
    entry.supported = [tag[@"supported"] boolValue];
    if (!sg_summaries) sg_summaries = [NSMutableDictionary dictionary];
    sg_summaries[name] = entry;
    return entry;
}

static NSDictionary *cachedIndex(void) {
    NSString *path = indexPath();
    int err = 0;
    NSArray<NSNumber *> *generation = statGeneration(path, &err);
    if (!generation) {
        sg_indexCache = nil;
        sg_indexGeneration = nil;
        return err == ENOENT ? nil : [NSDictionary dictionaryWithContentsOfFile:path];
    }
    uint64_t revision = atomic_load(&sg_revision);
    if (sg_indexCache && sg_indexRevision == revision && [sg_indexGeneration isEqual:generation]) {
        return sg_indexCache;
    }
    NSDictionary *loaded = [NSDictionary dictionaryWithContentsOfFile:path];
    NSArray<NSNumber *> *after = statGeneration(path, NULL);
    if (loaded && after && [after isEqual:generation] && atomic_load(&sg_revision) == revision) {
        sg_indexCache = loaded;
        sg_indexGeneration = after;
        sg_indexRevision = revision;
    } else {
        sg_indexCache = nil;
        sg_indexGeneration = nil;
    }
    return loaded;
}

static NSArray<NSString *> *audioFilesIn(NSString *directory) {
    NSArray<NSString *> *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:NULL];
    if (!names) return nil;
    NSMutableArray<NSString *> *audio = [NSMutableArray arrayWithCapacity:names.count];
    for (NSString *name in names) {
        NSString *extension = name.pathExtension.lowercaseString;
        if ([@[@"flac", @"m4a", @"caf"] containsObject:extension]) [audio addObject:name];
    }
    if (sg_summaries.count) {
        NSSet *members = [NSSet setWithArray:audio];
        for (NSString *name in sg_summaries.allKeys)
            if (![members containsObject:name]) [sg_summaries removeObjectForKey:name];
    }
    return audio;
}

static NSArray<NSString *> *cachedAudioFiles(NSString *directory) {
    int err = 0;
    NSArray<NSNumber *> *generation = statGeneration(directory, &err);
    if (!generation) {
        sg_dirFiles = nil;
        sg_dirGeneration = nil;
        if (err == ENOENT) sg_summaries = nil;
        return err == ENOENT ? nil : audioFilesIn(directory);
    }
    uint64_t revision = atomic_load(&sg_revision);
    if (sg_dirFiles && sg_dirRevision == revision && [sg_dirGeneration isEqual:generation]) {
        return sg_dirFiles;
    }
    NSArray<NSString *> *audio = audioFilesIn(directory);
    NSArray<NSNumber *> *after = statGeneration(directory, NULL);
    if (audio && after && [after isEqual:generation] && atomic_load(&sg_revision) == revision) {
        sg_dirFiles = audio;
        sg_dirGeneration = after;
        sg_dirRevision = revision;
    } else {
        sg_dirFiles = nil;
        sg_dirGeneration = nil;
    }
    return audio;
}

NSString *SGLosslessStoreFile(NSString *uri, NSString *title, double duration, NSArray **generation) {
    if (generation) *generation = nil;
    NSString *directory = directoryPath();
    NSDictionary *index = cachedIndex();
    NSString *known = index[uri];
    if (known) {
        NSString *path = [directory stringByAppendingPathComponent:known];
        SGLosslessTagSummary *entry = summary(known, path);
        if (entry.supported) {
            if (generation) *generation = entry.generation;
            return path;
        }
    }
    if (!title.length || !isfinite(duration) || duration <= 0) return nil;
    NSString *wanted = folded(title);
    for (NSString *name in cachedAudioFiles(directory)) {
        NSString *path = [directory stringByAppendingPathComponent:name];
        SGLosslessTagSummary *entry = summary(name, path);
        if (!entry.supported || !(fabs(entry.duration - duration) <= 2)) continue;
        BOOL titled = entry.foldedTitle ? [entry.foldedTitle isEqualToString:wanted]
                                        : [folded(name.stringByDeletingPathExtension) containsString:wanted];
        if (titled) {
            if (generation) *generation = entry.generation;
            return path;
        }
    }
    return nil;
}

BOOL SGLosslessStoreRemember(NSString *uri, NSString *path) {
    NSString *idxPath = indexPath();
    NSMutableDictionary *index = [NSMutableDictionary dictionaryWithContentsOfFile:idxPath] ?: [NSMutableDictionary dictionary];
    if ([index[uri] isEqualToString:path.lastPathComponent]) return YES;
    index[uri] = path.lastPathComponent;
    if (![index writeToFile:idxPath atomically:YES]) return NO;
    invalidateStoreCaches();
    return YES;
}
