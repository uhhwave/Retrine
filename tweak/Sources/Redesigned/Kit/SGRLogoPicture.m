#import "SGRLogoPicture.h"
#import "Core/SGDataRoot.h"
#import "Shared/AnimatedArtwork/SGArtistLogoMedia.h"
#import <ImageIO/ImageIO.h>
#import <sys/stat.h>

static const NSUInteger kMaxFrames = 300, kFrameSide = 720;
static const NSUInteger kMaxFramePixels = 20000000, kMaxTotalPixels = 800000000;
static const NSUInteger kMaxMovingBytes = 40 << 20;
static const NSTimeInterval kShortestFrame = 1.0 / 30, kDefaultDelay = 0.1;
static const CGRect kWhole = {{0, 0}, {1, 1}};

static NSURL *looksRoot(void) {
    return [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"LogoLooks" isDirectory:YES];
}

static BOOL privateFolder(NSURL *folder) {
    struct stat statbuf;
    return folder && !lstat(folder.fileSystemRepresentation, &statbuf) && S_ISDIR(statbuf.st_mode);
}

static NSTimeInterval delayOf(NSDictionary *properties) {
    NSArray<NSArray *> *kinds = @[
        @[(id)kCGImagePropertyGIFDictionary, (id)kCGImagePropertyGIFUnclampedDelayTime, (id)kCGImagePropertyGIFDelayTime],
        @[(id)kCGImagePropertyPNGDictionary, (id)kCGImagePropertyAPNGUnclampedDelayTime, (id)kCGImagePropertyAPNGDelayTime],
        @[(id)kCGImagePropertyWebPDictionary, (id)kCGImagePropertyWebPUnclampedDelayTime, (id)kCGImagePropertyWebPDelayTime],
        @[(id)kCGImagePropertyHEICSDictionary, (id)kCGImagePropertyHEICSUnclampedDelayTime, (id)kCGImagePropertyHEICSDelayTime],
    ];
    for (NSArray *kind in kinds) {
        NSDictionary *own = properties[kind[0]];
        NSNumber *delay = own[kind[1]] ?: own[kind[2]];
        if (!delay) continue;
        // Browsers hold frames with no useful delay for a tenth of a second.
        return delay.doubleValue <= 0.011 ? kDefaultDelay : delay.doubleValue;
    }
    return 0;
}

UIImage *SGRLogoCrop(UIImage *image, CGRect trim, UIColor *color) {
    if (!image || (CGRectEqualToRect(trim, kWhole) && !color)) return image;
    CGImageRef pixels = image.CGImage;
    CGRect area = CGRectApplyAffineTransform(trim, CGAffineTransformMakeScale(CGImageGetWidth(pixels), CGImageGetHeight(pixels)));
    CGImageRef cropped = CGImageCreateWithImageInRect(pixels, CGRectIntegral(area));
    if (!cropped) return nil;
    if (color) {
        // UIImage's deferred tint leaves the CGImage used by the header and effects unchanged.
        size_t width = CGImageGetWidth(cropped), height = CGImageGetHeight(cropped);
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
            (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
        CGColorSpaceRelease(space);
        if (!context) { CGImageRelease(cropped); return nil; }
        CGRect bounds = CGRectMake(0, 0, width, height);
        CGContextDrawImage(context, bounds, cropped);
        CGImageRelease(cropped);
        CGContextSetBlendMode(context, kCGBlendModeSourceIn);
        CGContextSetFillColorWithColor(context, color.CGColor);
        CGContextFillRect(context, bounds);
        cropped = CGBitmapContextCreateImage(context);
        CGContextRelease(context);
        if (!cropped) return nil;
    }
    UIImage *result = [UIImage imageWithCGImage:cropped];
    CGImageRelease(cropped);
    return result;
}

typedef struct {
    CGRect box;
    NSUInteger drawn;
    BOOL clear;
} Scan;

static BOOL differs(const uint8_t *a, const uint8_t *b, int by) {
    return abs(a[0] - b[0]) > by || abs(a[1] - b[1]) > by || abs(a[2] - b[2]) > by;
}

static Scan scan(UIImage *image) {
    CGImageRef picture = image.CGImage;
    size_t width = CGImageGetWidth(picture), height = CGImageGetHeight(picture), count = width * height;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, width * 4, space,
        (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    Scan found = {CGRectNull, 0, NO};
    if (!context) return found;
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), picture);
    const uint8_t *bytes = CGBitmapContextGetData(context);
    for (size_t i = 0; i < count; i++) found.drawn += bytes[i * 4 + 3] > 0;
    found.clear = found.drawn < count;
    // Flat opaque borders are trim candidates, not transparent ink to recolor.
    const int cornerTolerance = 12, borderTolerance = 32;
    if (!found.clear && (differs(bytes, bytes + (width - 1) * 4, cornerTolerance) ||
                         differs(bytes, bytes + (count - width) * 4, cornerTolerance) ||
                         differs(bytes, bytes + (count - 1) * 4, cornerTolerance))) {
        found.box = kWhole;
    } else {
        size_t left = width, right = 0, top = height, bottom = 0;
        for (size_t y = 0; y < height; y++) {
            for (size_t x = 0; x < width; x++) {
                const uint8_t *pixel = bytes + (y * width + x) * 4;
                if (found.clear ? !pixel[3] : !differs(pixel, bytes, borderTolerance)) continue;
                left = MIN(left, x); right = MAX(right, x); top = MIN(top, y); bottom = MAX(bottom, y);
            }
        }
        if (left <= right) found.box = CGRectMake((double)left / width, (double)top / height,
            (double)(right - left + 1) / width, (double)(bottom - top + 1) / height);
    }
    CGContextRelease(context);
    return found;
}

BOOL SGRLogoHasTransparency(UIImage *image) {
    return scan(image).clear;
}

static id failed(NSError **error, NSInteger code) {
    if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:nil];
    return nil;
}

@interface SGRLogoFrames ()
- (BOOL)writeTo:(NSURL *)folder error:(NSError **)error;
+ (instancetype)readAt:(NSURL *)folder;
@end

@implementation SGRLogoFrames {
    NSURL *_folder;
    NSUInteger _posterIndex;
    BOOL _temporary;
}

- (NSURL *)fileAt:(NSUInteger)index {
    return [_folder URLByAppendingPathComponent:[NSString stringWithFormat:@"%lu.png", (unsigned long)index]];
}

- (UIImage *)frameAt:(NSUInteger)index {
    if (index >= _delays.count || !privateFolder(_folder)) return nil;
    NSURL *file = [self fileAt:index];
    struct stat st;
    if (lstat(file.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode) || st.st_size <= 0 ||
        (uint64_t)st.st_size > kMaxMovingBytes) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)file, NULL);
    if (!source) return nil;
    NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
    NSUInteger width = [properties[(id)kCGImagePropertyPixelWidth] unsignedIntegerValue];
    NSUInteger height = [properties[(id)kCGImagePropertyPixelHeight] unsignedIntegerValue];
    CGImageRef frame = NULL;
    if (width && height && MAX(width, height) <= kFrameSide && CGImageSourceGetCount(source) == 1) {
        NSDictionary *decode = @{(id)kCGImageSourceShouldCacheImmediately:@YES};
        frame = CGImageSourceCreateImageAtIndex(source, 0, (__bridge CFDictionaryRef)decode);
    }
    CFRelease(source);
    if (!frame) return nil;
    UIImage *image = [UIImage imageWithCGImage:frame];
    CGImageRelease(frame);
    return image;
}

- (UIImage *)poster {
    return [self frameAt:_posterIndex];
}

- (void)dealloc {
    if (!_temporary) return;
    NSURL *folder = _folder;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [NSFileManager.defaultManager removeItemAtURL:folder error:nil];
    });
}

+ (instancetype)readPick:(NSURL *)file progress:(NSProgress *)progress error:(NSError **)error {
    __attribute__((objc_precise_lifetime)) id handle = CFBridgingRelease(CGImageSourceCreateWithURL((__bridge CFURLRef)file, NULL));
    CGImageSourceRef source = (__bridge CGImageSourceRef)handle;
    size_t count = source ? CGImageSourceGetCount(source) : 0;
    if (count < 2) return nil;
    SGRLogoFrames *frames = [self new];
    NSMutableArray<NSNumber *> *delays = [NSMutableArray array];
    CGRect box = CGRectNull;
    NSUInteger most = 0, bytes = 0, pixels = 0;
    // The caller's autoreleasing error slot must outlive the per-frame pool.
    NSError *fileError = nil;
    NSInteger reason = 0;
    for (size_t i = 0; i < count; i++) @autoreleasepool {
        if (progress.cancelled) { reason = NSUserCancelledError; break; }
        NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, i, NULL));
        NSTimeInterval delay = delayOf(properties);
        if (!i && !delay) return nil;
        if (!delay) delay = kDefaultDelay;
        if (!isfinite(delay) || delay >= (double)INT64_MAX / NSEC_PER_SEC) { reason = NSFileReadCorruptFileError; break; }
        NSUInteger width = [properties[(id)kCGImagePropertyPixelWidth] unsignedIntegerValue];
        NSUInteger height = [properties[(id)kCGImagePropertyPixelHeight] unsignedIntegerValue];
        if (!width || !height) { reason = NSFileReadCorruptFileError; break; }
        if (width > kMaxFramePixels / height || (pixels += width * height) > kMaxTotalPixels) {
            reason = NSFileReadTooLargeError;
            break;
        }
        if (delays.count && delays.lastObject.doubleValue < kShortestFrame) {
            delays[delays.count - 1] = @(delays.lastObject.doubleValue + delay);
            continue;
        }
        if (delays.count >= kMaxFrames) { reason = NSFileReadTooLargeError; break; }
        if (!i) {
            frames->_folder = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
            if (![NSFileManager.defaultManager createDirectoryAtURL:frames->_folder withIntermediateDirectories:NO attributes:nil error:&fileError]) break;
            frames->_temporary = YES;
        }
        NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
            (id)kCGImageSourceCreateThumbnailWithTransform:@YES, (id)kCGImageSourceThumbnailMaxPixelSize:@(MIN(kFrameSide, MAX(width, height))),
            (id)kCGImageSourceShouldCache:@NO};
        CGImageRef frame = CGImageSourceCreateThumbnailAtIndex(source, i, (__bridge CFDictionaryRef)options);
        if (!frame) { reason = NSFileReadCorruptFileError; break; }
        UIImage *image = [UIImage imageWithCGImage:frame];
        CGImageRelease(frame);
        Scan found = scan(image);
        frames->_clear |= found.clear;
        if (!CGRectIsNull(found.box)) box = CGRectUnion(box, found.box);
        if (found.drawn > most) {
            most = found.drawn;
            frames->_posterIndex = delays.count;
        }
        NSData *data = UIImagePNGRepresentation(image);
        if (!data) { reason = NSFileReadCorruptFileError; break; }
        if ((bytes += data.length) > kMaxMovingBytes) { reason = NSFileReadTooLargeError; break; }
        if (![data writeToURL:[frames fileAt:delays.count] options:NSDataWritingWithoutOverwriting error:&fileError]) break;
        [delays addObject:@(delay)];
    }
    if (fileError) { if (error) *error = fileError; return nil; }
    if (reason) return failed(error, reason);
    if (!most) return failed(error, NSFileReadCorruptFileError);
    if (delays.lastObject.doubleValue < kShortestFrame) delays[delays.count - 1] = @(kShortestFrame);
    frames->_ink = CGRectIsNull(box) ? kWhole : box;
    frames->_delays = delays.copy;
    return frames;
}

- (BOOL)writeTo:(NSURL *)folder error:(NSError **)error {
    if (![NSFileManager.defaultManager copyItemAtURL:_folder toURL:folder error:error]) return NO;
    if (!_temporary) return YES;
    NSDictionary *index = @{@"delays":_delays, @"poster":@(_posterIndex), @"ink":NSStringFromCGRect(_ink), @"clear":@(_clear)};
    return [index writeToURL:[folder URLByAppendingPathComponent:@"frames.plist"] error:error];
}

+ (instancetype)readAt:(NSURL *)folder {
    NSDictionary *index = [NSDictionary dictionaryWithContentsOfURL:[folder URLByAppendingPathComponent:@"frames.plist"] error:nil];
    NSArray *delays = index[@"delays"];
    if (![delays isKindOfClass:NSArray.class] || !delays.count || delays.count > kMaxFrames ||
        ![index[@"poster"] isKindOfClass:NSNumber.class] || [index[@"poster"] unsignedIntegerValue] >= delays.count ||
        ![index[@"ink"] isKindOfClass:NSString.class] || ![index[@"clear"] isKindOfClass:NSNumber.class]) return nil;
    for (NSNumber *delay in delays) {
        if (![delay isKindOfClass:NSNumber.class] || !isfinite(delay.doubleValue) || delay.doubleValue <= 0 ||
            delay.doubleValue >= (double)INT64_MAX / NSEC_PER_SEC) return nil;
    }
    CGRect ink = CGRectFromString(index[@"ink"]);
    if (CGRectIsEmpty(ink) || !CGRectContainsRect(kWhole, ink)) return nil;
    SGRLogoFrames *frames = [self new];
    frames->_folder = folder;
    frames->_delays = delays;
    frames->_posterIndex = [index[@"poster"] unsignedIntegerValue];
    frames->_ink = ink;
    frames->_clear = [index[@"clear"] boolValue];
    return frames;
}
@end

@implementation SGRLogoLook
- (instancetype)init {
    if ((self = [super init])) {
        _trim = kWhole;
        _size = 1;
    }
    return self;
}

- (BOOL)active {
    return _frames || !CGRectEqualToRect(_trim, kWhole) || _color || _place != 0 || _size != 1;
}

- (BOOL)writeTo:(NSURL *)folder error:(NSError **)error {
    NSFileManager *manager = NSFileManager.defaultManager;
    NSURL *root = folder.URLByDeletingLastPathComponent;
    NSDictionary *permissions = @{NSFilePosixPermissions:@0700};
    if (![manager createDirectoryAtURL:root withIntermediateDirectories:YES attributes:permissions error:error] ||
        !privateFolder(root) || ![root setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:error] ||
        ![manager createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:permissions error:error]) return NO;
    NSMutableDictionary *row = [@{@"trim":NSStringFromCGRect(_trim), @"place":@(_place), @"size":@(_size)} mutableCopy];
    if (_color) {
        CGFloat r, g, b;
        if (![_color getRed:&r green:&g blue:&b alpha:NULL]) return NO;
        row[@"color"] = @[@(r), @(g), @(b)];
    }
    if (_frames) {
        row[@"moving"] = @YES;
        NSURL *files = [folder URLByAppendingPathComponent:@"frames" isDirectory:YES];
        if (![_frames writeTo:files error:error]) return NO;
    }
    return [row writeToURL:[folder URLByAppendingPathComponent:@"look.plist"] error:error];
}

+ (instancetype)readAt:(NSURL *)folder {
    if (!privateFolder(folder.URLByDeletingLastPathComponent) || !privateFolder(folder)) return nil;
    NSDictionary *row = [NSDictionary dictionaryWithContentsOfURL:[folder URLByAppendingPathComponent:@"look.plist"] error:nil];
    if (![row[@"trim"] isKindOfClass:NSString.class] || ![row[@"place"] isKindOfClass:NSNumber.class] ||
        ![row[@"size"] isKindOfClass:NSNumber.class]) return nil;
    SGRLogoLook *look = [self new];
    look.trim = CGRectFromString(row[@"trim"]);
    look.place = [row[@"place"] doubleValue];
    look.size = [row[@"size"] doubleValue];
    if (CGRectIsEmpty(look.trim) || !CGRectContainsRect(kWhole, look.trim) || !(fabs(look.place) <= 1) ||
        !(look.size >= SGArtworkMinScale && look.size <= SGArtworkMaxScale)) return nil;
    NSArray *color = row[@"color"];
    if (color) {
        if (![color isKindOfClass:NSArray.class] || color.count != 3) return nil;
        for (NSNumber *component in color)
            if (![component isKindOfClass:NSNumber.class] || !isfinite(component.doubleValue)) return nil;
        look.color = [UIColor colorWithRed:[color[0] doubleValue] green:[color[1] doubleValue] blue:[color[2] doubleValue] alpha:1];
    }
    if ([row[@"moving"] isEqual:@YES]) {
        look.frames = [SGRLogoFrames readAt:[folder URLByAppendingPathComponent:@"frames" isDirectory:YES]];
        if (!look.frames) return nil;
    }
    return look;
}
@end

NSURL *SGRLogoFolder(NSString *revision) {
    if (!revision) return nil;
    return [looksRoot() URLByAppendingPathComponent:revision isDirectory:YES];
}

static NSURL *albumIndex(void) {
    return [looksRoot() URLByAppendingPathComponent:@"albums.plist"];
}

static BOOL isRevision(id value) {
    return [value isKindOfClass:NSString.class] && [[[[NSUUID alloc] initWithUUIDString:value] UUIDString] isEqual:value];
}

static NSDictionary *albumLinks(NSError **error) {
    NSURL *file = albumIndex();
    struct stat st;
    if (!file || lstat(file.fileSystemRepresentation, &st)) {
        if (file && errno == ENOENT) return @{};
        return failed(error, NSFileReadUnknownError);
    }
    if (!S_ISREG(st.st_mode) || !privateFolder(file.URLByDeletingLastPathComponent))
        return failed(error, NSFileReadCorruptFileError);
    NSDictionary *links = [NSDictionary dictionaryWithContentsOfURL:file error:error];
    for (NSString *uri in links) {
        NSDictionary *row = links[uri];
        if (![row isKindOfClass:NSDictionary.class] || (row[@"master"] && !isRevision(row[@"master"])) ||
            (row[@"look"] && !isRevision(row[@"look"])) || (row[@"next"] && !isRevision(row[@"next"])))
            return failed(error, NSFileReadCorruptFileError);
    }
    return links;
}

static NSString *selectedLook(NSDictionary *row, NSString *master) {
    if (!master || !row) return master;
    return [master isEqual:row[@"master"]] ? row[@"look"] : row[@"next"];
}

NSString *SGRAlbumLogoLookID(NSString *uri, NSString *master) {
    if (!master) return nil;
    return selectedLook(albumLinks(nil)[uri], master);
}

static BOOL writeLinks(NSDictionary *links, NSError **error) {
    NSData *bytes = [NSPropertyListSerialization dataWithPropertyList:links format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    return bytes && [bytes writeToURL:albumIndex() options:NSDataWritingAtomic error:error];
}

BOOL SGRSaveAlbumLogo(NSString *uri, NSString *expectedMaster, NSString *title, NSString *artist,
                      SGArtworkDesign design, NSData *png, NSString *lookID, NSError **error) {
    NSDictionary *albums = SGAlbumLogoRevisions(error);
    if (!albums) return NO;
    NSString *master = albums[uri];
    if (master != expectedMaster && ![master isEqual:expectedMaster]) {
        failed(error, NSUserCancelledError);
        return NO;
    }
    if (png) {
        NSMutableDictionary *links = [albumLinks(error) mutableCopy];
        if (!links) return NO;
        if (lookID || links[uri]) {
            // The Studio manifest rename is the sole commit point. Keep both alternatives
            // readable across interruption, including a new master with identical pixels.
            NSMutableDictionary *row = [NSMutableDictionary dictionary];
            row[@"master"] = master;
            row[@"look"] = selectedLook(links[uri], master);
            row[@"next"] = lookID;
            links[uri] = row;
            if (!writeLinks(links, error)) return NO;
        }
    }
    NSError *why = nil;
    if (SGArtworkSave(SGArtworkAlbumLogo, uri, title, artist, design, png, &why)) return YES;
    // Studio can report a cleanup error after committing the replacement.
    NSString *installed = SGAlbumLogoRevisions(nil)[uri];
    if (png && installed && ![installed isEqual:master]) {
        NSLog(@"[Retrine] album logo cleanup: %@", why);
        return YES;
    }
    if (error) *error = why;
    return NO;
}

// A choice is published by the existing Studio/artist transaction. Keep in-flight revisions
// out of the orphan set even if a different page deletes its logo during that transaction.
static NSMutableSet<NSString *> *reserved;
void SGRReserveLogoRevision(NSString *revision) {
    if (!reserved) reserved = [NSMutableSet set];
    [reserved addObject:revision];
}

static void discardRevision(NSString *revision) {
    NSURL *folder = SGRLogoFolder(revision);
    if (!privateFolder(folder.URLByDeletingLastPathComponent) || !privateFolder(folder)) return;
    NSError *why = nil;
    if (![NSFileManager.defaultManager removeItemAtURL:folder error:&why])
        NSLog(@"[Retrine] logo cleanup: %@", why);
}

void SGRFinishLogoRevision(NSString *revision, BOOL committed) {
    [reserved removeObject:revision];
    if (!committed) SGArtistLogoPerformMedia(^{ discardRevision(revision); });
}

static void reclaimLooks(void) {
    SGArtistLogoPerformMedia(^{
        NSURL *root = looksRoot();
        if (!privateFolder(root)) return;
        NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:root.path error:nil];
        if (!files.count) return;
        NSMutableSet *obsolete = [NSMutableSet set];
        for (NSString *name in files) {
            if (isRevision(name)) [obsolete addObject:name];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            NSDictionary *albums = SGAlbumLogoRevisions(nil);
            if (!albums) return;
            NSDictionary *links = albumLinks(nil);
            if (!links) return;
            NSMutableDictionary *settled = [NSMutableDictionary dictionary];
            for (NSString *uri in albums) {
                NSString *look = selectedLook(links[uri], albums[uri]);
                if (!look) continue;
                [obsolete removeObject:look];
                if (![look isEqual:albums[uri]]) settled[uri] = @{@"master":albums[uri], @"look":look};
            }
            if (![links isEqual:settled]) {
                NSError *why = nil;
                if (!writeLinks(settled, &why)) NSLog(@"[Retrine] logo index cleanup: %@", why);
            }
            if (reserved) [obsolete minusSet:reserved];
            if (!obsolete.count) return;
            SGArtistLogoPerformMedia(^{
                NSArray *artists = SGArtistLogoURIs(nil);
                if (!artists) return;
                for (NSString *uri in artists) {
                    SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:uri error:nil];
                    if (!edit) return;
                    if (edit.revisionID) [obsolete removeObject:edit.revisionID];
                }
                for (NSString *old in obsolete) discardRevision(old);
            });
        });
    });
}

void SGRWatchLogoRemovals(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSNotificationName name in @[SGArtistLogosDidChangeNotification, SGArtworkStudioChanged]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                reclaimLooks();
            }];
        }
        reclaimLooks();
    });
}

UIImage *SGRLogoRender(UIImage *master, SGRLogoLook *look, SGArtworkDesign design, CGRect *ink,
                       SGArtistLogoAdjustments *adjustments, UIColor *accent) {
    if (look) {
        UIImage *image = SGRLogoCrop(master, look.trim, look.color);
        if (!image) return nil;
        if (look.frames || !CGRectEqualToRect(look.trim, kWhole)) {
            *ink = look.frames ? kWhole : SGArtistLogoMeasureInk(image);
            adjustments->trim = NO;
        }
        master = image;
    }
    return SGArtworkRenderLogo(master, design, ink, adjustments, accent, 0);
}
