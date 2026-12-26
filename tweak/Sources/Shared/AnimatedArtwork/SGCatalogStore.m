#import <CommonCrypto/CommonDigest.h>
#import "Core/SGDataRoot.h"
#import "Core/SGFolderLimit.h"
#import "SGCatalogStore.h"

static const unsigned long long kBytes = 20 * 1000 * 1000;
static const NSTimeInterval kNoneLife = 7 * 24 * 3600;
static NSString *const kArtworkPrefix = @"art-";

static NSURL *folder(void) {
#ifdef SG_MOTION_TEST_STORE
    extern NSURL *SGMotionTestAlbumAnswersFile(void);
    return [SGMotionTestAlbumAnswersFile().URLByDeletingLastPathComponent URLByAppendingPathComponent:@"Catalog" isDirectory:YES];
#else
    return [SGDataRoot(NSCachesDirectory) URLByAppendingPathComponent:@"Catalog" isDirectory:YES];
#endif
}

static NSURL *fileFor(NSString *key) {
    NSData *text = [key dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(text.bytes, (CC_LONG)text.length, digest);
    NSMutableString *name = [NSMutableString string];
    if ([key hasPrefix:@"logo\n"]) [name appendString:kArtworkPrefix];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [name appendFormat:@"%02x", digest[i]];
    return [folder() URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"plist"]];
}

static dispatch_queue_t queue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("spotifyglass.motion.catalog", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

void SGCatalogSave(NSString *key, id value) {
    NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithObject:key forKey:@"key"];
    answer[@"value"] = value;
    dispatch_async(queue(), ^{
        NSURL *directory = folder();
        if (!directory) return;
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:answer format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
        [NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nil];
        if ([data writeToURL:fileFor(key) atomically:YES]) SGFolderTrim(directory, kBytes, nil);
    });
}

void SGCatalogRead(NSString *key, NSTimeInterval life, id (^parse)(id value), void (^done)(id value, BOOL found)) {
    dispatch_async(queue(), ^{
        NSURL *file = fileFor(key);
        NSData *data = file ? [NSData dataWithContentsOfURL:file] : nil;
        NSDictionary *answer = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil] : nil;
        BOOL whole = [answer isKindOfClass:NSDictionary.class] && [key isEqual:answer[@"key"]];
        id saved = whole ? answer[@"value"] : nil;
        NSDate *written = nil;
        [file getResourceValue:&written forKey:NSURLContentModificationDateKey error:nil];
        BOOL fresh = whole && written && fabs(written.timeIntervalSinceNow) <= (saved ? life : kNoneLife);
        id value = fresh && saved ? parse(saved) : nil;
        BOOL found = fresh && (value || !saved);
        if (found) SGFileUsed(file);
        else if (data) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{ done(value, found); });
    });
}

void SGCatalogArtworkFiles(BOOL clear, void (^done)(uint64_t bytes, BOOL complete)) {
    dispatch_async(queue(), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        NSURL *directory = folder();
        NSError *error = nil;
        NSArray *files = directory ? [fm contentsOfDirectoryAtURL:directory includingPropertiesForKeys:@[NSURLFileSizeKey]
                                                           options:0 error:&error] : nil;
        BOOL complete = files || ([error.domain isEqual:NSCocoaErrorDomain] &&
                                  (error.code == NSFileReadNoSuchFileError || error.code == NSFileNoSuchFileError));
        uint64_t bytes = 0;
        for (NSURL *file in files) {
            if (![file.lastPathComponent hasPrefix:kArtworkPrefix]) continue;
            NSNumber *size = nil;
            [file getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
            bytes += size.unsignedLongLongValue;
            if (clear && ![fm removeItemAtURL:file error:nil]) complete = NO;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(bytes, complete); });
    });
}
