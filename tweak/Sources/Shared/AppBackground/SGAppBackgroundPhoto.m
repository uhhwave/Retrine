#import "SGAppBackgroundPhoto.h"
#import "SGAppBackgroundStore.h"
#import "Core/SGDataRoot.h"
#import "Shared/SGPrivateMediaFile.h"
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *const filename = @"background.jpg";
static UIImage *photo;
static NSUInteger request;
static BOOL loaded;
static NSProgress *progress;

static dispatch_queue_t photoQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("app.background.photo", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static NSURL *directoryURL(void) {
    return [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"Background" isDirectory:NO];
}

static BOOL anchored(int fd, NSURL *url) {
    struct stat a, b;
    return !fstat(fd, &a) && !lstat(url.fileSystemRepresentation, &b) && S_ISDIR(b.st_mode) &&
        (a.st_mode & ALLPERMS) == 0700 && SGMediaSameFile(a, b);
}

static int directory(BOOL create) {
    NSURL *url = directoryURL();
    NSURL *root = url.URLByDeletingLastPathComponent;
    if (!root || (create && ![NSFileManager.defaultManager createDirectoryAtURL:root
        withIntermediateDirectories:YES attributes:nil error:nil])) return -1;
    int parent = open(root.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (parent < 0) return -1;
    const char *name = url.lastPathComponent.fileSystemRepresentation;
    BOOL exists = !create || !mkdirat(parent, name, 0700) || errno == EEXIST;
    int fd = exists ? openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) : -1;
    close(parent);
    if (fd < 0) return -1;
    if (anchored(fd, url) && (!create || ([url setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil]
        && anchored(fd, url)))) return fd;
    close(fd);
    return -1;
}

static UIImage *thumbnail(NSData *data) {
    if (!data.length) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return nil;
    NSDictionary *options = @{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (__bridge id)kCGImageSourceCreateThumbnailWithTransform:@YES,
        (__bridge id)kCGImageSourceShouldCacheImmediately:@YES,
        (__bridge id)kCGImageSourceThumbnailMaxPixelSize:@2048};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!image) return nil;
    UIImage *result = [UIImage imageWithCGImage:image];
    CGImageRelease(image);
    return result;
}

UIImage *SGBackgroundPhotoImage(void) {
    return photo;
}

void SGBackgroundLoadPhoto(void) {
    if (loaded) return;
    loaded = YES;
    dispatch_async(photoQueue(), ^{
        int fd = directory(NO);
        if (fd < 0) return;
        UIImage *image = thumbnail(SGMediaReadFile(fd, filename));
        close(fd);
        if (image) dispatch_async(dispatch_get_main_queue(), ^{
            if (photo) return;
            photo = image;
            SGBackgroundReload();
        });
    });
}

NSUInteger SGBackgroundCancelImport(void) {
    ++request;
    [progress cancel];
    progress = nil;
    return request;
}

static BOOL stage(int directory, NSString *partial, NSData *data) {
    int fd = openat(directory, partial.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) return NO;
    struct stat a, b;
    BOOL ok = SGMediaWriteFile(fd, data) && !fstat(fd, &a) && a.st_size == data.length &&
        SGMediaPrivateFile(directory, partial, &b) && SGMediaSameFile(a, b) && !fsync(fd);
    if (close(fd)) ok = NO;
    if (!ok) unlinkat(directory, partial.fileSystemRepresentation, 0);
    return ok;
}

void SGBackgroundImportPhoto(NSUInteger ticket, NSItemProvider *provider, void (^finished)(BOOL)) {
    if (ticket != request) return;
    progress = [provider loadFileRepresentationForTypeIdentifier:UTTypeImage.identifier
        completionHandler:^(NSURL *url, NSError *error) {
        NSData *input = url.isFileURL && !error ? [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:nil] : nil;
        dispatch_async(photoQueue(), ^{
            UIImage *image = thumbnail(input);
            NSData *jpeg = image ? UIImageJPEGRepresentation(image, 0.9) : nil;
            NSString *partial = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"partial"];
            int fd = jpeg ? directory(YES) : -1;
            BOOL ready = fd >= 0 && stage(fd, partial, jpeg);
            // Only the final rename is serialized with selections and removal on main.
            dispatch_async(dispatch_get_main_queue(), ^{
                BOOL current = ticket == request;
                BOOL ok = ready && current && anchored(fd, directoryURL()) &&
                    !renameat(fd, partial.fileSystemRepresentation, fd, filename.fileSystemRepresentation);
                if (!ok && ready) unlinkat(fd, partial.fileSystemRepresentation, 0);
                if (fd >= 0) close(fd);
                if (!current) return;
                progress = nil;
                if (ok) {
                    loaded = YES;
                    photo = image;
                    SGBackgroundSelect(SGBackgroundPhoto);
                }
                finished(ok);
            });
        });
    }];
}

BOOL SGBackgroundRemovePhoto(void) {
    SGBackgroundCancelImport();
    int fd = directory(NO);
    if (fd < 0) return NO;
    BOOL removed = !unlinkat(fd, filename.fileSystemRepresentation, 0) || errno == ENOENT;
    close(fd);
    if (!removed) return NO;
    BOOL active = SGBackgroundEffectiveMode() == SGBackgroundPhoto;
    photo = nil;
    if (active) SGBackgroundSelect(SGBackgroundDefault);
    else SGBackgroundReload();
    return YES;
}
