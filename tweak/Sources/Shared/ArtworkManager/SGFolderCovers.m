#import "SGFolderCovers.h"
#import "Core/SGDataRoot.h"
#import "Shared/AnimatedArtwork/SGCoverMedia.h"
#import <ImageIO/ImageIO.h>
#import <dirent.h>
#import <fcntl.h>
#import <stdatomic.h>
#import <sys/stat.h>
#import <unistd.h>

static NSString *const manifest = @"choices.plist";
static int directory = -1;
static NSURL *root;
static NSData *snapshot;
static NSDictionary<NSString *, NSDictionary *> *choices;
static struct stat manifestID;

static BOOL same(struct stat a, struct stat b) {
    return a.st_dev == b.st_dev && a.st_ino == b.st_ino;
}

static BOOL anchored(void) {
    struct stat a, b;
    return !fstat(directory, &a) && !lstat(root.fileSystemRepresentation, &b) &&
        S_ISDIR(b.st_mode) && (b.st_mode & ALLPERMS) == 0700 && same(a, b);
}

static BOOL regular(NSString *name, struct stat *st) {
    return !fstatat(directory, name.fileSystemRepresentation, st, AT_SYMLINK_NOFOLLOW) &&
        S_ISREG(st->st_mode) && st->st_nlink == 1 && (st->st_mode & ALLPERMS) == 0600;
}

static NSData *readFile(NSString *name) {
    int fd = openat(directory, name.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) return nil;
    NSFileHandle *handle = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    struct stat a, b;
    if (fstat(fd, &a) || !regular(name, &b) || !same(a, b)) return nil;
    NSData *data = [handle readDataToEndOfFileAndReturnError:nil];
    return data.length == a.st_size ? data : nil;
}

static BOOL current(void) {
    if (!anchored()) return NO;
    struct stat st;
    if (!snapshot) return fstatat(directory, manifest.fileSystemRepresentation, &st, AT_SYMLINK_NOFOLLOW) && errno == ENOENT;
    if (!regular(manifest, &st)) return NO;
    if (same(st, manifestID) && st.st_ctimespec.tv_sec == manifestID.st_ctimespec.tv_sec &&
        st.st_ctimespec.tv_nsec == manifestID.st_ctimespec.tv_nsec) return YES;
    if (![snapshot isEqual:readFile(manifest)]) return NO;
    manifestID = st;
    return YES;
}

static BOOL publish(NSString *name, NSData *data) {
    NSString *partial = [name stringByAppendingPathExtension:@"partial"];
    const char *temp = partial.fileSystemRepresentation;
    int fd = openat(directory, temp, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0) return NO;
    size_t offset = 0;
    while (offset < data.length) {
        ssize_t n = write(fd, (const char *)data.bytes + offset, data.length - offset);
        if (n <= 0) break;
        offset += n;
    }
    struct stat a, b;
    BOOL ok = offset == data.length && data.length && !fstat(fd, &a) &&
        [data isEqual:readFile(partial)] && !fsync(fd) && regular(partial, &b) && same(a, b);
    if (close(fd)) ok = NO;
    if (ok && current() && !renameat(directory, temp, directory, name.fileSystemRepresentation)) return YES;
    unlinkat(directory, temp, 0);
    return NO;
}

static BOOL mediaName(NSString *name) {
    if (![name isKindOfClass:NSString.class] || ![name.pathExtension isEqual:@"jpg"]) return NO;
    NSString *stem = name.stringByDeletingPathExtension;
    return [[[[NSUUID alloc] initWithUUIDString:stem] UUIDString] isEqual:stem];
}

static void cleanup(void) {
    if (!current()) return;
    NSMutableSet *live = [NSMutableSet set];
    for (NSDictionary *row in choices.allValues) [live addObject:row[@"file"]];
    int listing = openat(directory, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    DIR *dir = listing < 0 ? NULL : fdopendir(listing);
    if (!dir) {
        if (listing >= 0) close(listing);
        NSLog(@"[Retrine] folder covers: cannot inspect orphan files");
        return;
    }
    struct dirent *item;
    while ((item = readdir(dir))) {
        NSString *name = [NSString stringWithUTF8String:item->d_name];
        if (!name || [live containsObject:name]) continue;
        NSString *base = [name.pathExtension isEqual:@"partial"] ? name.stringByDeletingPathExtension : name;
        if (!mediaName(base) && ![name isEqual:@"choices.plist.partial"]) continue;
        struct stat st;
        if (regular(name, &st) && unlinkat(directory, item->d_name, 0))
            NSLog(@"[Retrine] folder covers: orphan cleanup failed");
    }
    closedir(dir);
}

static BOOL openStore(void) {
    if (choices) return current();
    NSURL *support = SGDataRoot(NSApplicationSupportDirectory);
    if (!support || ![NSFileManager.defaultManager createDirectoryAtURL:support withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    int parent = open(support.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (parent < 0) return NO;
    root = [support URLByAppendingPathComponent:@"FolderCovers" isDirectory:NO];
    const char *name = root.lastPathComponent.fileSystemRepresentation;
    if (!mkdirat(parent, name, 0700) || errno == EEXIST)
        directory = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    close(parent);
    if (directory < 0) return NO;
    if (!fchmod(directory, 0700) && anchored() &&
        [root setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil] && anchored()) {
        if (fstatat(directory, manifest.fileSystemRepresentation, &manifestID, AT_SYMLINK_NOFOLLOW)) {
            if (errno == ENOENT) choices = @{};
        } else {
            NSData *data = readFile(manifest);
            NSPropertyListFormat format;
            NSDictionary *plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:&format error:nil] : nil;
            if ([plist isKindOfClass:NSDictionary.class] && format == NSPropertyListBinaryFormat_v1_0 &&
                plist.count == 2 && [plist[@"version"] isEqual:@1] && [plist[@"choices"] isKindOfClass:NSDictionary.class]) {
                choices = plist[@"choices"];
                NSMutableSet *files = [NSMutableSet set];
                for (NSString *uri in choices) {
                    NSDictionary *row = choices[uri];
                    if (!SGValidFolderURI(uri) || ![row isKindOfClass:NSDictionary.class] || row.count != 2 ||
                        ![row[@"title"] isKindOfClass:NSString.class] || !mediaName(row[@"file"]) ||
                        [files containsObject:row[@"file"]]) { choices = nil; break; }
                    [files addObject:row[@"file"]];
                }
                if (choices) snapshot = data;
            }
        }
    }
    if (!choices) { close(directory); directory = -1; return NO; }
    cleanup();
    return current();
}

static atomic_ulong generation;
static NSMutableDictionary<NSString *, NSString *> *observedRevisions;
static BOOL unavailable;

static void changed(void) {
    generation++;
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGFolderCoverChanged object:nil];
    });
}

static BOOL validateStore(void) {
    BOOL valid = openStore();
    if (unavailable != !valid) {
        unavailable = !valid;
        changed();
    }
    return valid;
}

static BOOL commit(NSDictionary *updated) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:@{@"version":@1, @"choices":updated}
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    if (!data || !publish(manifest, data)) return NO;
    snapshot = data;
    manifestID = (struct stat){0};
    choices = updated;
    [observedRevisions removeAllObjects];
    unavailable = NO;
    changed();
    return YES;
}

static UIImage *decode(NSData *data) {
    CGImageSourceRef source = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    if (!source) return nil;
    NSDictionary *opts = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (id)kCGImageSourceThumbnailMaxPixelSize:@(SGCoverStillMaxPixels), (id)kCGImageSourceShouldCacheImmediately:@YES};
    CGImageRef image = [(__bridge NSString *)CGImageSourceGetType(source) isEqual:UTTypeJPEG.identifier] ?
        CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)opts) : NULL;
    UIImage *result = image && CGImageSourceGetStatusAtIndex(source, 0) == kCGImageStatusComplete ?
        [UIImage imageWithCGImage:image] : nil;
    CGImageRelease(image);
    CFRelease(source);
    return result;
}

static NSMapTable<NSString *, SGFolderEdit *> *edits;

@implementation SGFolderCovers
+ (NSDictionary *)titles {
    @synchronized (self) {
        if (!validateStore()) return nil;
        NSMutableDictionary *titles = [NSMutableDictionary dictionary];
        for (NSString *uri in choices) titles[uri] = choices[uri][@"title"];
        return titles;
    }
}
+ (NSString *)revisionForURI:(NSString *)uri {
    if (!SGValidFolderURI(uri)) return nil;
    @synchronized (self) {
        if (!validateStore()) return nil;
        NSString *file = choices[uri][@"file"];
        if (!file) return nil;
        struct stat st;
        NSString *revision = regular(file, &st) ?
            [NSString stringWithFormat:@"%@:%llu:%ld:%ld", file, st.st_ino, st.st_ctimespec.tv_sec, st.st_ctimespec.tv_nsec] : @"";
        if (!observedRevisions) observedRevisions = [NSMutableDictionary dictionary];
        NSString *previous = observedRevisions[file];
        if (previous && ![previous isEqual:revision]) changed();
        observedRevisions[file] = revision;
        return revision.length ? revision : nil;
    }
}
+ (void)load:(NSString *)uri done:(void (^)(UIImage *))done {
    static NSCache *images;
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        images = [NSCache new];
        images.totalCostLimit = 16 * 1024 * 1024;
        images.countLimit = 64;
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) { [images removeAllObjects]; }];
        queue = dispatch_queue_create("app.retrine.folderCovers", DISPATCH_QUEUE_SERIAL);
    });
    dispatch_async(queue, ^{
        unsigned long validated;
        NSString *key;
        UIImage *image;
        NSData *data;
        @synchronized (self) {
            key = [self revisionForURI:uri];
            validated = generation;
            if (key) {
                image = [images objectForKey:key];
                if (!image) data = readFile(choices[uri][@"file"]);
            }
        }
        if (key && !image) {
            image = decode(data);
            @synchronized (self) {
                if (![key isEqual:[self revisionForURI:uri]]) image = nil;
                validated = generation;
            }
        }
        if (data && image) {
            CGImageRef bitmap = image.CGImage;
            [images setObject:image forKey:key cost:CGImageGetBytesPerRow(bitmap) * CGImageGetHeight(bitmap)];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(validated == generation ? image : nil); });
    });
}
+ (BOOL)remove:(NSSet<NSString *> *)uris error:(NSError **)error {
    @synchronized (self) {
        for (NSString *uri in uris) if (!SGValidFolderURI(uri)) {
            if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteInvalidFileNameError userInfo:nil];
            return NO;
        }
        if (uris.count && validateStore()) {
            NSMutableDictionary *updated = choices.mutableCopy;
            [updated removeObjectsForKeys:uris.allObjects];
            if (commit(updated)) {
                for (NSString *uri in uris) [edits removeObjectForKey:uri];
                cleanup();
                return YES;
            }
        }
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:nil];
        return NO;
    }
}
@end

@implementation SGFolderEdit {
    NSString *_uri;
}
+ (instancetype)begin:(NSString *)uri {
    if (!SGValidFolderURI(uri)) return nil;
    SGFolderEdit *edit = [self new];
    edit->_uri = uri.copy;
    @synchronized (SGFolderCovers.class) {
        if (!edits) edits = NSMapTable.strongToWeakObjectsMapTable;
        [edits setObject:edit forKey:edit->_uri];
    }
    return edit;
}
- (SGFolderEditResult)save:(NSURL *)photo title:(NSString *)title {
    NSData *jpeg = photo.isFileURL ? SGCoverProfileStill(photo, nil, nil) : nil;
    @synchronized (SGFolderCovers.class) {
        if ([edits objectForKey:_uri] != self) return SGFolderEditSuperseded;
        [edits removeObjectForKey:_uri];
        if (!jpeg || !validateStore()) return SGFolderEditFailed;
        NSString *file = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"jpg"];
        NSMutableDictionary *updated = choices.mutableCopy;
        updated[_uri] = @{@"title":title.length ? title : choices[_uri][@"title"] ?: @"", @"file":file};
        BOOL ok = publish(file, jpeg) && commit(updated);
        cleanup();
        return ok ? SGFolderEditCommitted : SGFolderEditFailed;
    }
}
- (SGFolderEditResult)remove {
    @synchronized (SGFolderCovers.class) {
        if ([edits objectForKey:_uri] != self) return SGFolderEditSuperseded;
        return [SGFolderCovers remove:[NSSet setWithObject:_uri] error:nil] ? SGFolderEditCommitted : SGFolderEditFailed;
    }
}
@end
