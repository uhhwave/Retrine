// LocalFiles.h says what is kept and why the file is not written.
//
// Threading: the edits are read on whatever thread Spotify reads a track's metadata on, so the table is
// swapped whole under a lock; they are written on the main thread.
#import <os/lock.h>
#import <stdatomic.h>
#import <ImageIO/ImageIO.h>
#import "Core/SGCore.h"
#import "Core/SGDataRoot.h"
#import "Core/SGFileName.h"
#import "LocalFiles.h"

static NSString *const kLocalPrefix = @"spotify:local:";
// A cover is kept no larger than this on its longer side; the player draws it at under half that.
static const CGFloat kCoverSide = 1200;

NSNotificationName const SGLocalFileEditsDidChangeNotification = @"spotifyglass.localFiles.editsDidChange";

static NSDictionary<NSString *, NSDictionary *> *sg_edits;
static os_unfair_lock sg_lock = OS_UNFAIR_LOCK_INIT;

static _Atomic(NSUInteger) protectionGeneration;
static void checkAvailability(void);

NSUInteger SGLocalProtectedDataGeneration(void) {
    NSUInteger generation = atomic_load(&protectionGeneration);
    // A delegate can start an import before DidFinishLaunching is posted.
    if (!generation && NSThread.isMainThread) {
        checkAvailability();
        generation = atomic_load(&protectionGeneration);
    }
    return generation & 1 ? generation : 0;
}

static void setAvailable(BOOL available) {
    NSUInteger previous = atomic_load(&protectionGeneration);
    if (previous && !!(previous & 1) == available) return;
    // Zero is unknown; a known lock must not be resampled during WillBecomeUnavailable.
    NSUInteger generation = previous ? previous + 1 : available ? 1 : 2;
    atomic_store(&protectionGeneration, generation);
    if (available) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation == SGLocalProtectedDataGeneration())
                [NSNotificationCenter.defaultCenter postNotificationName:SGLocalFileEditsDidChangeNotification object:nil];
        });
    }
}

static void checkAvailability(void) {
    UIApplication *app = UIApplication.sharedApplication;
#if TARGET_OS_MACCATALYST
    // Headless Mac tools have no UIApplication or iOS file protection.
    if (!app) { setAvailable(YES); return; }
#endif
    if (app) setAvailable(app.isProtectedDataAvailable);
}

__attribute__((constructor)) static void observeProtection(void) {
    void (^setup)(void) = ^{
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) { checkAvailability(); }];
        [center addObserverForName:UIApplicationProtectedDataDidBecomeAvailable object:nil queue:nil
            usingBlock:^(NSNotification *note) { setAvailable(YES); }];
        [center addObserverForName:UIApplicationProtectedDataWillBecomeUnavailable object:nil queue:nil
            usingBlock:^(NSNotification *note) { setAvailable(NO); }];
        checkAvailability();
    };
    if (NSThread.isMainThread) setup();
    else dispatch_async(dispatch_get_main_queue(), setup);
}

BOOL SGLocalFileIs(NSString *uri) {
    return [uri isKindOfClass:NSString.class] && [uri hasPrefix:kLocalPrefix];
}

static BOOL validEdit(NSString *uri, NSDictionary *edit) {
    if (!SGLocalFileTags(uri) || [uri containsString:@"#"] || ![edit isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *field in @[@"title", @"artist", @"album"]) {
        if (edit[field] && ![edit[field] isKindOfClass:NSString.class]) return NO;
    }
    if (edit[@"number"] && ![edit[@"number"] isKindOfClass:NSNumber.class]) return NO;
    NSString *cover = edit[@"cover"];
    return !cover || SGIsFileName(cover);
}

static NSDictionary *readStoredEdits(NSUInteger generation) {
    if (!generation) return nil;
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyLocalFileEdits];
    if (stored && ![stored isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary *valid = [NSMutableDictionary dictionary];
    for (NSString *uri in stored) {
        if (validEdit(uri, stored[uri])) valid[uri] = stored[uri];
    }
    if (([stored count] && !valid.count) || generation != SGLocalProtectedDataGeneration()) return nil;
    return [valid copy];
}

static NSDictionary<NSString *, NSDictionary *> *allEdits(void) {
    os_unfair_lock_lock(&sg_lock);
    NSDictionary *edits = sg_edits;
    os_unfair_lock_unlock(&sg_lock);
    if (edits) return edits;
    NSUInteger generation = SGLocalProtectedDataGeneration();
    NSDictionary *stored = readStoredEdits(generation);
    os_unfair_lock_lock(&sg_lock);
    if (!sg_edits && stored.count && generation == SGLocalProtectedDataGeneration()) sg_edits = stored;
    edits = sg_edits;
    os_unfair_lock_unlock(&sg_lock);
    return edits;
}

static BOOL storeEdits(NSDictionary<NSString *, NSDictionary *> *edits) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    if (edits.count) [store setObject:edits forKey:SGKeyLocalFileEdits];
    else [store removeObjectForKey:SGKeyLocalFileEdits];
    id stored = [store objectForKey:SGKeyLocalFileEdits];
    if (edits.count ? ![edits isEqual:stored] : stored != nil) return NO;
    os_unfair_lock_lock(&sg_lock);
    sg_edits = [edits copy];
    os_unfair_lock_unlock(&sg_lock);
    return YES;
}

NSDictionary<NSString *, id> *SGLocalFileEditFor(NSString *uri) {
    if (!SGLocalFileIs(uri)) return nil;
    id edit = allEdits()[uri];
    return [edit isKindOfClass:NSDictionary.class] ? edit : nil;
}

NSString *SGLocalFileLyricsKey(NSString *uri) {
    if (!SGLocalFileIs(uri)) return nil;
    id number = SGLocalFileEditFor(uri)[@"number"];
    return number ? [NSString stringWithFormat:@"%@#%@", uri, number] : uri;
}

#pragma mark - the URI's own names

// Form encoded: "+" is a space and the rest percent escapes, so a part never holds a raw ":".
static NSString *decoded(NSString *part) {
    NSString *spaced = [part stringByReplacingOccurrencesOfString:@"+" withString:@" "];
    return spaced.stringByRemovingPercentEncoding ?: spaced;
}

NSDictionary<NSString *, id> *SGLocalFileTags(NSString *uri) {
    if (!SGLocalFileIs(uri)) return nil;
    NSArray<NSString *> *parts = [[uri substringFromIndex:kLocalPrefix.length] componentsSeparatedByString:@":"];
    if (parts.count != 4) return nil;
    NSMutableDictionary<NSString *, id> *tags = [NSMutableDictionary dictionary];
    NSString *artist = decoded(parts[0]), *album = decoded(parts[1]), *title = decoded(parts[2]);
    if (title.length) tags[@"title"] = title;
    if (artist.length) tags[@"artist"] = artist;
    if (album.length) tags[@"album"] = album;
    // A lyrics key carries "#<number>" after the seconds, which integerValue stops at.
    tags[@"seconds"] = @(MAX(parts[3].integerValue, 0));
    return tags;
}

NSDictionary<NSString *, id> *SGLocalFileInfo(NSString *uri) {
    NSDictionary *tags = SGLocalFileTags(uri);
    if (!tags) return nil;
    NSRange mark = [uri rangeOfString:@"#" options:NSBackwardsSearch];
    NSDictionary *edit = SGLocalFileEditFor(mark.location == NSNotFound ? uri : [uri substringToIndex:mark.location]);
    if (!edit) return tags;
    NSMutableDictionary<NSString *, id> *info = [tags mutableCopy];
    for (NSString *field in @[@"title", @"artist", @"album"]) {
        if ([edit[field] length]) info[field] = edit[field];
    }
    return info;
}

#pragma mark - storing an edit

NSString *SGLocalFileCoversDirectory(void) {
    return [SGDataRoot(NSApplicationSupportDirectory).path stringByAppendingPathComponent:@"Local file covers"];
}

NSString *SGLocalFileCoverPath(NSDictionary<NSString *, id> *edit) {
    NSString *name = edit[@"cover"];
    return SGIsFileName(name) ? [SGLocalFileCoversDirectory() stringByAppendingPathComponent:name] : nil;
}

static NSString *const kImagePrefix = @"spotify:localfileimage:";

NSString *SGLocalFileCoverURL(NSString *path) {
    static NSCharacterSet *allowed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSCharacterSet.URLPathAllowedCharacterSet mutableCopy];
        // -[NSURL spotifyURIComponents] splits the address on ":"; "/" goes too, so the path is one plain part.
        [set removeCharactersInString:@":/"];
        allowed = set;
    });
    NSString *escaped = [path stringByAddingPercentEncodingWithAllowedCharacters:allowed];
    return escaped ? [kImagePrefix stringByAppendingString:escaped] : nil;
}

NSString *SGLocalFileCoverInURL(NSString *url) {
    if (![url isKindOfClass:NSString.class] || ![url hasPrefix:kImagePrefix]) return nil;
    NSString *path = [url substringFromIndex:kImagePrefix.length].stringByRemovingPercentEncoding;
    NSString *directory = [SGLocalFileCoversDirectory() stringByAppendingString:@"/"];
    // Only a file of the covers' own, by its name alone, so no address reaches anything else.
    if (!directory || ![path hasPrefix:directory] || !SGIsFileName([path substringFromIndex:directory.length])) return nil;
    return path;
}

static UIImage *readCoverSource(CGImageSourceRef source) {
        if (!source) return nil;
        CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{
            (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
            (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
            (id)kCGImageSourceThumbnailMaxPixelSize: @(kCoverSide),
            (id)kCGImageSourceShouldCacheImmediately: @YES,
        });
        CFRelease(source);
        if (!thumbnail) return nil;
        UIImage *image = [UIImage imageWithCGImage:thumbnail];
        CGImageRelease(thumbnail);
        return image;
}

UIImage *SGLocalFileReadCoverData(NSData *data) {
    if (!data.length) return nil;
    return readCoverSource(CGImageSourceCreateWithData((__bridge CFDataRef)data,
        (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache: @NO}));
}

UIImage *SGLocalFileReadCover(NSURL *url) {
    if (!url) return nil;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    @try {
        return readCoverSource(CGImageSourceCreateWithURL((__bridge CFURLRef)url,
            (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache: @NO}));
    } @finally {
        if (scoped) [url stopAccessingSecurityScopedResource];
    }
}

UIImage *SGLocalFileThumbnail(UIImage *image) {
    if (!image || image.size.width <= 0 || image.size.height <= 0) return nil;
    CGFloat scale = MIN(1, kCoverSide / MAX(image.size.width, image.size.height));
    CGSize size = CGSizeMake(round(image.size.width * scale), round(image.size.height * scale));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:(CGRect){CGPointZero, size}];
    }];
}

static dispatch_queue_t coverQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("spotifyglass.localFiles.covers", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

void SGLocalFileLoadCover(NSString *uri, void (^completion)(UIImage *)) {
    NSString *path = SGLocalFileCoverPath(SGLocalFileEditFor(uri));
    dispatch_async(coverQueue(), ^{
        UIImage *image = path ? SGLocalFileReadCover([NSURL fileURLWithPath:path]) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *current = SGLocalFileCoverPath(SGLocalFileEditFor(uri));
            completion([path isEqualToString:current] ? image : nil);
        });
    });
}

NSData *SGLocalFileCoverData(UIImage *thumbnail) {
    return thumbnail ? UIImageJPEGRepresentation(thumbnail, 0.9) : nil;
}

static NSString *writeCover(NSData *data, NSString *directory) {
    NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"jpg"];
    NSError *error = nil;
    if (![NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:&error] ||
        ![data writeToFile:[directory stringByAppendingPathComponent:name] options:NSDataWritingAtomic error:&error]) {
        SGLog(@"local files: the cover was not written: %@", SGErrorCode(error));
        return nil;
    }
    return name;
}

static void changed(NSString *uri) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGLocalFileEditsDidChangeNotification object:uri];
}

static BOOL commitEdit(NSString *uri, NSDictionary *names, NSString *newCover, BOOL keepCover,
                       NSUInteger generation, NSString **retired) {
    NSDictionary *tags = SGLocalFileTags(uri);
    NSDictionary *snapshot = readStoredEdits(generation);
    if (!tags || !snapshot) return NO;
    NSDictionary *old = snapshot[uri];
    NSMutableDictionary<NSString *, id> *edit = [NSMutableDictionary dictionary];
    for (NSString *field in @[@"title", @"artist", @"album"]) {
        NSString *name = [names[field] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (name.length && ![name isEqualToString:tags[field]]) edit[field] = name;
    }
    NSString *oldCover = SGLocalFileCoverPath(old);
    if (newCover) edit[@"cover"] = newCover;
    else if (keepCover && oldCover) edit[@"cover"] = old[@"cover"];

    // The lyrics key changes with the names only: a cover alone leaves the lyrics where they are, and the
    // file's own names go back to the bare URI, whose lyrics may still be kept.
    BOOL named = NO, renamed = NO;
    for (NSString *field in @[@"title", @"artist", @"album"]) {
        named = named || edit[field];
        renamed = renamed || !(edit[field] == old[field] || [edit[field] isEqual:old[field]]);
    }
    // Milliseconds, so no two renames of a track share a lyrics key, a reset in between or not.
    if (named) edit[@"number"] = renamed ? @((long long)(NSDate.date.timeIntervalSince1970 * 1000)) : old[@"number"];

    NSMutableDictionary *edits = [snapshot mutableCopy];
    if (edit.count) {
        edits[uri] = edit;
    } else {
        [edits removeObjectForKey:uri];
    }
    if (!validEdit(uri, edit) || generation != SGLocalProtectedDataGeneration() || !storeEdits(edits)) return NO;
    if (oldCover && ![edit[@"cover"] isEqual:old[@"cover"]]) {
        *retired = oldCover;
        for (NSDictionary *row in edits.allValues) {
            if ([row[@"cover"] isEqual:old[@"cover"]]) { *retired = nil; break; }
        }
    }
    SGLog(@"local files: a track %@", edit.count ? named ? @"has custom tags" : @"has a custom cover" : @"back to its own tags");
    changed(uri);
    return YES;
}

void SGLocalFileSaveEditAsync(NSString *uri, NSDictionary<NSString *, NSString *> *names, NSData *cover,
                              BOOL keepCover, void (^completion)(BOOL)) {
    NSUInteger generation = SGLocalProtectedDataGeneration();
    uri = [uri copy];
    names = [[NSDictionary alloc] initWithDictionary:names copyItems:YES];
    cover = [cover copy];
    dispatch_async(coverQueue(), ^{
        NSString *directory = SGLocalFileCoversDirectory();
        __block BOOL saved = NO;
        __block NSString *retired = nil;
        if (directory && generation && generation == SGLocalProtectedDataGeneration()) {
            NSString *name = cover ? writeCover(cover, directory) : nil;
            if (!cover || name) {
                // Hold the serial queue through publication so the next save reads this commit.
                dispatch_sync(dispatch_get_main_queue(), ^{
                    saved = commitEdit(uri, names, name, keepCover, generation, &retired);
                });
                if (!saved && name) retired = [directory stringByAppendingPathComponent:name];
            }
        }
        if (retired) {
            NSError *error = nil;
            if (![NSFileManager.defaultManager removeItemAtPath:retired error:&error])
                SGLog(@"local files: the obsolete cover was not removed: %@", SGErrorCode(error));
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(saved); });
    });
}
