#import "SGArtistProfileStore.h"
#import "Core/SGDataRoot.h"
#import "Core/SGLog.h"
#import "Shared/AnimatedArtwork/SGCoverMedia.h"
#import "Shared/SGPrivateMediaFile.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import <dirent.h>
#import <ImageIO/ImageIO.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>

NSNotificationName const SGArtistProfileDidChange = @"SGArtistProfileDidChange";
static NSString *const manifest = @"choices.plist";

static BOOL anchored(int fd, NSURL *url) {
    struct stat a, b;
    return !fstat(fd, &a) && !lstat(url.fileSystemRepresentation, &b) && S_ISDIR(b.st_mode) &&
        SGMediaSameFile(a, b);
}

static int directory(int parent, NSURL *url) {
    NSString *component = url.lastPathComponent;
    const char *name = component.fileSystemRepresentation;
    if (mkdirat(parent, name, 0700) && errno != EEXIST) return -1;
    int fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return -1;
    if (!fchmod(fd, 0700) && anchored(fd, url) &&
        [url setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil] && anchored(fd, url)) return fd;
    close(fd);
    return -1;
}

static NSString *partialName(NSString *name) {
    return [name stringByAppendingPathExtension:@"partial"];
}

@interface SGProfileStage : NSObject
- (instancetype)initWithDirectory:(int)fd name:(NSString *)name;
- (BOOL)write:(NSData *)data;
- (BOOL)publish;
- (void)discard;
@end

@implementation SGProfileStage {
    int _fd;
    NSString *_name, *_owned;
    struct stat _identity;
}
- (instancetype)initWithDirectory:(int)fd name:(NSString *)name {
    if (!(self = [super init])) return nil;
    _fd = fd;
    _name = name;
    return self;
}
- (BOOL)write:(NSData *)data {
    NSString *partial = partialName(_name);
    int file = openat(_fd, partial.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (file < 0) return NO;
    _owned = partial;
    struct stat st;
    BOOL ok = SGMediaWriteFile(file, data);
    if (fstat(file, &_identity)) ok = NO;
    ok = ok && _identity.st_size == data.length && SGMediaPrivateFile(_fd, partial, &st) &&
        SGMediaSameFile(_identity, st) && !fsync(file);
    if (close(file)) ok = NO;
    return ok;
}
- (BOOL)publish {
    struct stat st;
    if (!SGMediaPrivateFile(_fd, _owned, &st) || !SGMediaSameFile(st, _identity) || st.st_size != _identity.st_size ||
        renameatx_np(_fd, _owned.fileSystemRepresentation, _fd, _name.fileSystemRepresentation,
                     [_name isEqual:manifest] ? 0 : RENAME_EXCL)) return NO;
    _owned = _name;
    return YES;
}
- (void)discard {
    struct stat st;
    if (_owned && SGMediaPrivateFile(_fd, _owned, &st) && SGMediaSameFile(st, _identity) &&
        unlinkat(_fd, _owned.fileSystemRepresentation, 0)) SGLog(@"artist profiles: stage cleanup failed");
}
@end

static UIImage *preparedPoster(NSData *data) {
    CGImageSourceRef source = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    if (!source) return nil;
    NSDictionary *options = @{(id)kCGImageSourceShouldCacheImmediately:@YES};
    CGImageRef pixels = CGImageSourceCreateImageAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    UIImage *image = pixels && CGImageSourceGetStatusAtIndex(source, 0) == kCGImageStatusComplete ?
        [UIImage imageWithCGImage:pixels] : nil;
    CGImageRelease(pixels);
    CFRelease(source);
    return image;
}

static BOOL uuid(id value) {
    return [value isKindOfClass:NSString.class] && [value length] == 36 && [[NSUUID alloc] initWithUUIDString:value] != nil;
}

static NSDictionary *record(NSString *revision, BOOL movie) {
    NSMutableDictionary *row = [@{@"kind":movie ? @"video" : @"photo", @"revision":revision,
        @"still":[revision stringByAppendingString:@".still.jpg"]} mutableCopy];
    if (movie) row[@"video"] = [revision stringByAppendingString:@".mp4"];
    return row;
}

static BOOL mediaName(NSString *name) {
    if ([name.pathExtension isEqual:@"partial"]) name = name.stringByDeletingPathExtension;
    if ([name hasSuffix:@".still.jpg"]) name = name.stringByDeletingPathExtension;
    else if (![name.pathExtension isEqual:@"mp4"]) return NO;
    return uuid(name.stringByDeletingPathExtension);
}

@interface SGArtistProfile ()
@property (nonatomic, copy) dispatch_block_t retire;
@end

@interface SGProfileLibrary : NSObject {
@public
    int fd;
    NSURL *url;
    SGAccountScope *account;
    NSDictionary *choices;
    NSMutableDictionary *edits;
}
@end

// The library lock serializes manifest swaps and leases, never media encoding.
static NSMapTable<NSURL *, SGArtistProfile *> *leases;
static NSMutableSet<NSURL *> *activePartials;
static NSCache<NSURL *, UIImage *> *posters;
@implementation SGProfileLibrary {
    NSData *_manifestData;
}
- (void)dealloc {
    if (fd >= 0) close(fd);
}

- (BOOL)scan:(uint64_t *)bytes {
    if (!anchored(fd, url)) return NO;
    NSMutableSet *live = [NSMutableSet set];
    for (NSDictionary *row in choices.allValues) {
        [live addObject:row[@"still"]];
        if (row[@"video"]) [live addObject:row[@"video"]];
    }
    int listing = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (listing < 0) return NO;
    DIR *dir = fdopendir(listing);
    if (!dir) { close(listing); return NO; }
    BOOL ok = YES;
    for (;;) {
        errno = 0;
        struct dirent *item = readdir(dir);
        if (!item) { if (errno) ok = NO; break; }
        NSString *name = [NSString stringWithUTF8String:item->d_name];
        if (!mediaName(name) && ![name isEqual:@"choices.plist.partial"]) continue;
        if (!bytes && [activePartials containsObject:[url URLByAppendingPathComponent:name]]) continue;
        struct stat st;
        if (!SGMediaPrivateFile(fd, name, &st)) { ok = NO; continue; }
        if (bytes) { *bytes += st.st_size; continue; }
        if ([live containsObject:name]) continue;
        SGArtistProfile *held = [leases objectForKey:[url URLByAppendingPathComponent:name]];
        if (held) {
            held.retire = ^{
                if (unlinkat(self->fd, name.fileSystemRepresentation, 0)) SGLog(@"artist profiles: deferred cleanup failed");
            };
        } else if (unlinkat(fd, item->d_name, 0)) ok = NO;
    }
    closedir(dir);
    return ok;
}

- (instancetype)initWithAccount:(SGAccountScope *)scope {
    if (!(self = [super init])) return nil;
    fd = -1;
    account = scope;
    NSURL *support = SGDataRoot(NSApplicationSupportDirectory);
    if (!support || ![NSFileManager.defaultManager createDirectoryAtURL:support withIntermediateDirectories:YES attributes:nil error:nil]) return nil;
    int base = open(support.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (base < 0) return nil;
    NSURL *root = [support URLByAppendingPathComponent:@"ArtistProfiles" isDirectory:NO];
    int parent = directory(base, root);
    close(base);
    if (parent < 0) return nil;
    url = [root URLByAppendingPathComponent:scope.key isDirectory:NO];
    fd = directory(parent, url);
    close(parent);
    if (fd < 0) return nil;
    edits = [NSMutableDictionary dictionary];
    struct stat st;
    if (fstatat(fd, manifest.fileSystemRepresentation, &st, AT_SYMLINK_NOFOLLOW)) {
        if (errno != ENOENT) return nil;
        choices = @{};
    } else {
        _manifestData = SGMediaReadFile(fd, manifest);
        if (!_manifestData) return nil;
        NSDictionary *plist = [NSPropertyListSerialization propertyListWithData:_manifestData options:0 format:NULL error:nil];
        if (![plist isKindOfClass:NSDictionary.class] || ![plist[@"version"] isEqual:@1] ||
            ![plist[@"choices"] isKindOfClass:NSDictionary.class]) return nil;
        choices = plist[@"choices"];
        for (NSString *uri in choices) {
            NSDictionary *row = choices[uri];
            if (!SGSpotifyValidURI(uri, @"artist") || ![row isKindOfClass:NSDictionary.class] ||
                !uuid(row[@"revision"]) || ![row isEqual:record(row[@"revision"], row[@"video"] != nil)]) return nil;
        }
    }
    if (![self scan:NULL]) SGLog(@"artist profiles: orphan cleanup incomplete");
    return self;
}

+ (instancetype)library:(SGAccountScope *)scope {
    static SGProfileLibrary *library;
    if (!scope || scope != SGAccountScope.current) return nil;
    if (!leases) {
        leases = [NSMapTable strongToWeakObjectsMapTable];
        activePartials = [NSMutableSet set];
        posters = [NSCache new];
        posters.totalCostLimit = 2 * SGCoverStillMaxPixels * 2 * SGCoverStillMaxPixels * 4;
    }
    if (!library || library->account != scope) library = [[self alloc] initWithAccount:scope];
    return library;
}

- (BOOL)valid {
    if (!anchored(fd, url) || account != SGAccountScope.current) return NO;
    if (_manifestData) return [_manifestData isEqual:SGMediaReadFile(fd, manifest)];
    struct stat st;
    return fstatat(fd, manifest.fileSystemRepresentation, &st, AT_SYMLINK_NOFOLLOW) && errno == ENOENT;
}

- (BOOL)commit:(NSDictionary *)updated artist:(NSString *)uri {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:@{@"version":@1, @"choices":updated}
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    @synchronized (SGAccountScope.class) {
        if (!data || ![self valid]) return NO;
        SGProfileStage *stage = [[SGProfileStage alloc] initWithDirectory:fd name:manifest];
        if (![stage write:data] || ![self valid] || ![stage publish]) {
            [stage discard];
            return NO;
        }
        _manifestData = data;
        choices = updated;
    }
    SGAccountScope *scope = account;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (scope == SGAccountScope.current)
            [NSNotificationCenter.defaultCenter postNotificationName:SGArtistProfileDidChange object:scope
                userInfo:uri ? @{@"artist":uri} : nil];
    });
    return YES;
}
@end

@implementation SGArtistProfile
+ (NSArray<NSString *> *)artistsForAccount:(SGAccountScope *)scope {
    @synchronized (SGProfileLibrary.class) {
        SGProfileLibrary *library = [SGProfileLibrary library:scope];
        return [library valid] ? library->choices.allKeys : nil;
    }
}
+ (UIImage *)avatarForArtist:(NSString *)uri account:(SGAccountScope *)scope {
    NSData *data;
    @synchronized (SGProfileLibrary.class) {
        SGProfileLibrary *library = [SGProfileLibrary library:scope];
        NSString *still = library ? library->choices[uri][@"still"] : nil;
        if (!still || ![library valid]) return nil;
        data = SGMediaReadFile(library->fd, still);
    }
    if (!data || scope != SGAccountScope.current) return nil;
    UIImage *image = [[UIImage imageWithData:data] imageByPreparingThumbnailOfSize:
        CGSizeMake(SGCoverStillMaxPixels, SGCoverStillMaxPixels)];
    return scope == SGAccountScope.current ? image : nil;
}
- (void)dealloc {
    if (_retire) _retire();
}
+ (instancetype)forArtist:(NSString *)uri {
    if (!SGSpotifyValidURI(uri, @"artist")) return nil;
    @synchronized (SGProfileLibrary.class) {
        SGProfileLibrary *library = [SGProfileLibrary library:SGAccountScope.current];
        NSDictionary *row = library ? library->choices[uri] : nil;
        if (!row) return nil;
        NSURL *video = row[@"video"] ? [library->url URLByAppendingPathComponent:row[@"video"]] : nil;
        NSURL *key = video ?: [library->url URLByAppendingPathComponent:row[@"still"]];
        SGArtistProfile *profile = [leases objectForKey:key];
        if (!profile) {
            if (![library valid]) return nil;
            struct stat st;
            if (video && !SGMediaPrivateFile(library->fd, row[@"video"], &st)) return nil;
            NSURL *still = [library->url URLByAppendingPathComponent:row[@"still"]];
            if (!SGMediaPrivateFile(library->fd, row[@"still"], &st)) return nil;
            UIImage *poster = [posters objectForKey:still];
            if (!poster) {
                poster = preparedPoster(SGMediaReadFile(library->fd, row[@"still"]));
                if (!poster) return nil;
                [posters setObject:poster forKey:still cost:CGImageGetBytesPerRow(poster.CGImage) * CGImageGetHeight(poster.CGImage)];
            }
            profile = [self new];
            profile->_poster = poster;
            profile->_video = video;
            [leases setObject:profile forKey:key];
        }
        return library->account == SGAccountScope.current ? profile : nil;
    }
}
@end

@implementation SGArtistProfileEdit {
    SGProfileLibrary *_library;
    NSString *_uri, *_revision;
    BOOL _consumed;
}
+ (instancetype)begin:(NSString *)uri account:(SGAccountScope *)account {
    if (!SGSpotifyValidURI(uri, @"artist")) return nil;
    @synchronized (SGProfileLibrary.class) {
        SGProfileLibrary *library = [SGProfileLibrary library:account];
        if (![library valid]) return nil;
        SGArtistProfileEdit *edit = [self new];
        edit->_library = library;
        edit->_uri = uri.copy;
        edit->_revision = NSUUID.UUID.UUIDString;
        library->edits[uri] = edit->_revision;
        return edit;
    }
}
- (void)dealloc {
    @synchronized (SGProfileLibrary.class) {
        if (_library && [_library->edits[_uri] isEqual:_revision]) [_library->edits removeObjectForKey:_uri];
    }
}
- (BOOL)replace:(NSData *)still movie:(NSData *)movie {
    NSDictionary *row = still ? record(_revision, movie != nil) : nil;
    NSMutableArray<NSURL *> *partials = [NSMutableArray array];
    NSMutableArray<SGProfileStage *> *stages = [NSMutableArray array];
    @synchronized (SGProfileLibrary.class) {
        if (_consumed || !_library || ![_library->edits[_uri] isEqual:_revision] || ![_library valid]) return NO;
        _consumed = YES;
        for (NSString *key in @[@"still", @"video"]) {
            NSString *name = row[key];
            if (!name) continue;
            NSURL *partial = [_library->url URLByAppendingPathComponent:partialName(name)];
            [partials addObject:partial];
            [stages addObject:[[SGProfileStage alloc] initWithDirectory:_library->fd name:name]];
        }
        [activePartials addObjectsFromArray:partials];
    }
    UIImage *poster = still ? preparedPoster(still) : nil;
    BOOL ok = !still || (poster && [stages.firstObject write:still] && (!movie || [stages.lastObject write:movie]));
    @synchronized (SGProfileLibrary.class) {
        for (NSURL *partial in partials) [activePartials removeObject:partial];
        BOOL current = [_library->edits[_uri] isEqual:_revision];
        if (current) [_library->edits removeObjectForKey:_uri];
        ok = ok && current && [_library valid];
        for (SGProfileStage *stage in stages) ok = ok && [stage publish];
        if (ok) {
            NSMutableDictionary *updated = _library->choices.mutableCopy;
            updated[_uri] = row;
            ok = [_library commit:updated artist:_uri];
        }
        if (!ok) {
            for (SGProfileStage *stage in stages) [stage discard];
            return NO;
        }
        if (poster) [posters setObject:poster forKey:[_library->url URLByAppendingPathComponent:row[@"still"]]
            cost:CGImageGetBytesPerRow(poster.CGImage) * CGImageGetHeight(poster.CGImage)];
        if (![_library valid] || ![_library scan:NULL]) SGLog(@"artist profiles: replacement cleanup incomplete");
        return ok;
    }
}
- (BOOL)importFile:(NSURL *)file type:(UTType *)type {
    if (!file.isFileURL) return NO;
    if ([type conformsToType:UTTypeImage]) {
        NSData *still = SGCoverProfileStill(file, nil, nil);
        return still && [self replace:still movie:nil];
    }
    if (![type conformsToType:UTTypeMovie]) return NO;
    NSURL *temp = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"mp4"]];
    BOOL ok = SGCoverEncode(file, type, temp, 2 * SGCoverStillMaxPixels, [NSProgress progressWithTotalUnitCount:100], nil);
    if (ok) {
        NSData *poster = SGCoverProfileStill(nil, temp, nil);
        NSData *movie = [NSData dataWithContentsOfURL:temp options:NSDataReadingMappedIfSafe error:nil];
        ok = poster && movie && [self replace:poster movie:movie];
    }
    [NSFileManager.defaultManager removeItemAtURL:temp error:nil];
    return ok;
}
- (BOOL)remove {
    return [self replace:nil movie:nil];
}
@end

BOOL SGArtistProfileUsage(SGAccountScope *account, NSUInteger *count, uint64_t *bytes) {
    @synchronized (SGProfileLibrary.class) {
        SGProfileLibrary *library = [SGProfileLibrary library:account];
        uint64_t size = 0;
        if (![library valid] || ![library scan:&size]) return NO;
        *count = library->choices.count;
        *bytes = size;
        return YES;
    }
}

SGProfileClearResult SGArtistProfilesClear(SGAccountScope *account) {
    @synchronized (SGProfileLibrary.class) {
        SGProfileLibrary *library = [SGProfileLibrary library:account];
        if (![library commit:@{} artist:nil]) return SGProfileClearFailed;
        [library->edits removeAllObjects];
        return [library scan:NULL] ? SGProfileClearComplete : SGProfileClearIncomplete;
    }
}
