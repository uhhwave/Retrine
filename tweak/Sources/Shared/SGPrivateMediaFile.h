#import <Foundation/Foundation.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>

static inline BOOL SGMediaSameFile(struct stat a, struct stat b) {
    return a.st_dev == b.st_dev && a.st_ino == b.st_ino;
}

static inline BOOL SGMediaPrivateFile(int directory, NSString *name, struct stat *st) {
    return !fstatat(directory, name.fileSystemRepresentation, st, AT_SYMLINK_NOFOLLOW) &&
        S_ISREG(st->st_mode) && st->st_nlink == 1 && (st->st_mode & ALLPERMS) == 0600;
}

static inline NSData *SGMediaReadFile(int directory, NSString *name) {
    int fd = openat(directory, name.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) return nil;
    NSFileHandle *handle = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    struct stat a, b;
    if (fstat(fd, &a) || !SGMediaPrivateFile(directory, name, &b) || !SGMediaSameFile(a, b)) return nil;
    NSData *data = [handle readDataToEndOfFileAndReturnError:nil];
    return data.length == a.st_size ? data : nil;
}

static inline BOOL SGMediaWriteFile(int fd, NSData *data) {
    size_t offset = 0;
    while (offset < data.length) {
        ssize_t n = write(fd, (const char *)data.bytes + offset, data.length - offset);
        if (n <= 0) return NO;
        offset += n;
    }
    return data.length != 0;
}
