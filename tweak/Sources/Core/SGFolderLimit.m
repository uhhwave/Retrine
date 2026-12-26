#import "SGFolderLimit.h"

static NSDate *lastUsed(NSURL *file) {
    NSDate *written = nil, *read = nil;
    [file getResourceValue:&written forKey:NSURLContentModificationDateKey error:nil];
    [file getResourceValue:&read forKey:NSURLContentAccessDateKey error:nil];
    return [written ?: NSDate.distantPast laterDate:read ?: NSDate.distantPast];
}

void SGFolderTrim(NSURL *folder, unsigned long long limit, BOOL (^spare)(NSURL *file)) {
    NSArray *keys = @[NSURLFileSizeKey, NSURLIsRegularFileKey, NSURLContentModificationDateKey, NSURLContentAccessDateKey];
    NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder includingPropertiesForKeys:keys
                                                                  options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    unsigned long long total = 0;
    NSMutableDictionary<NSURL *, NSNumber *> *sizes = [NSMutableDictionary dictionary];
    for (NSURL *file in files) {
        NSNumber *size = nil, *regular = nil;
        [file getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil];
        if (!regular.boolValue) continue;
        [file getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        sizes[file] = size;
        total += size.unsignedLongLongValue;
    }
    if (total <= limit) return;
    NSMutableDictionary<NSURL *, NSDate *> *used = [NSMutableDictionary dictionary];
    for (NSURL *file in sizes) used[file] = lastUsed(file);
    for (NSURL *file in [used keysSortedByValueUsingSelector:@selector(compare:)]) {
        if (total <= limit) return;
        if ((spare && spare(file)) || ![lastUsed([NSURL fileURLWithPath:file.path]) isEqualToDate:used[file]]) continue;
        if ([NSFileManager.defaultManager removeItemAtURL:file error:nil]) total -= sizes[file].unsignedLongLongValue;
    }
}

void SGFileUsed(NSURL *file) {
    [file setResourceValue:NSDate.date forKey:NSURLContentAccessDateKey error:nil];
}
