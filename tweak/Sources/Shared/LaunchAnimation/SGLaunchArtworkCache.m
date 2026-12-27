#import "SGLaunchAnimation.h"
#import "Core/SGCore.h"
#import "Shared/Player/SGPlayingArtwork.h"

static const CGFloat kSGLaunchArtworkMaxPixels = 256.0;
static const CGFloat kSGLaunchArtworkJPEGQuality = 0.85;
static NSString *const kSGLaunchArtworkFilename = @"RetrineLaunchArtwork.jpg";

static dispatch_queue_t sg_artworkQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0);
        queue = dispatch_queue_create("app.retrine.launchArtworkCache", attr);
    });
    return queue;
}

static NSString *sg_lastPersistedIdentity;
static UIImage *sg_memoryCachedImage;

NSURL *SGLaunchArtworkCacheURL(void) {
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    return [caches URLByAppendingPathComponent:kSGLaunchArtworkFilename];
}

static UIImage *downscaleArtwork(UIImage *image) {
    CGSize size = image.size;
    CGFloat scale = image.scale > 0 ? image.scale : 1.0;
    CGFloat pixelWidth = size.width * scale;
    CGFloat pixelHeight = size.height * scale;
    if (pixelWidth < 1.0 || pixelHeight < 1.0) return nil;

    CGFloat longest = MAX(pixelWidth, pixelHeight);
    CGFloat ratio = longest > kSGLaunchArtworkMaxPixels ? (kSGLaunchArtworkMaxPixels / longest) : 1.0;
    CGSize target = CGSizeMake(MAX(1.0, floor(pixelWidth * ratio + 0.5)),
                               MAX(1.0, floor(pixelHeight * ratio + 0.5)));

    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1.0;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:target format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.blackColor setFill];
        [context fillRect:CGRectMake(0, 0, target.width, target.height)];
        [image drawInRect:CGRectMake(0, 0, target.width, target.height)];
    }];
}

UIImage *SGLaunchArtworkLoadCachedImage(void) {
    NSURL *url = SGLaunchArtworkCacheURL();
    __block UIImage *cached = nil;
    dispatch_sync(sg_artworkQueue(), ^{
        if (!url.path.length || ![NSFileManager.defaultManager fileExistsAtPath:url.path]) {
            sg_memoryCachedImage = nil;
            sg_lastPersistedIdentity = nil;
            return;
        }
        if (sg_memoryCachedImage) {
            cached = sg_memoryCachedImage;
            return;
        }
        NSData *data = [NSData dataWithContentsOfURL:url];
        if (!data.length) return;
        UIImage *decoded = [UIImage imageWithData:data];
        if (decoded && decoded.size.width >= 1.0 && decoded.size.height >= 1.0) {
            sg_memoryCachedImage = decoded;
            cached = decoded;
        }
    });
    return cached;
}

void SGLaunchArtworkPersistImage(UIImage *image, NSString *identity, dispatch_block_t completion) {
    if (!image || image.size.width < 1.0 || image.size.height < 1.0) {
        if (completion) dispatch_async(dispatch_get_main_queue(), completion);
        return;
    }
    NSString *key = [identity copy];
    NSURL *url = SGLaunchArtworkCacheURL();
    dispatch_async(sg_artworkQueue(), ^{
        BOOL fileExists = url.path.length && [NSFileManager.defaultManager fileExistsAtPath:url.path];
        if (key.length && fileExists && [sg_lastPersistedIdentity isEqualToString:key]) {
            if (completion) dispatch_async(dispatch_get_main_queue(), completion);
            return;
        }
        @autoreleasepool {
            UIImage *thumbnail = downscaleArtwork(image);
            NSData *jpeg = thumbnail ? UIImageJPEGRepresentation(thumbnail, kSGLaunchArtworkJPEGQuality) : nil;
            if (jpeg.length && url) {
                NSURL *directory = [url URLByDeletingLastPathComponent];
                [NSFileManager.defaultManager createDirectoryAtURL:directory
                                       withIntermediateDirectories:YES
                                                        attributes:nil
                                                             error:nil];
                if ([jpeg writeToURL:url options:NSDataWritingAtomic error:nil]) {
                    sg_memoryCachedImage = thumbnail;
                    sg_lastPersistedIdentity = key;
                }
            }
        }
        if (completion) dispatch_async(dispatch_get_main_queue(), completion);
    });
}

void SGLaunchArtworkClearCache(void) {
    NSURL *url = SGLaunchArtworkCacheURL();
    dispatch_sync(sg_artworkQueue(), ^{
        sg_memoryCachedImage = nil;
        sg_lastPersistedIdentity = nil;
        if (url) [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    });
}

static void captureCurrentPlayingArtwork(void) {
    NSString *trackURI = nil;
    NSString *identity = nil;
    UIImage *image = SGDisplayedArtwork(&trackURI, &identity);
    if (!image) image = SGCurrentArtwork();
    if (!image) return;
    NSString *dedupeKey = identity.length ? identity : trackURI;
    SGLaunchArtworkPersistImage(image, dedupeKey, nil);
}

__attribute__((constructor)) static void sg_installLaunchArtworkObserver(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[SGCurrentArtworkDidChange, SGPlayingArtworkDidChange]) {
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (NSThread.isMainThread) captureCurrentPlayingArtwork();
            else dispatch_async(dispatch_get_main_queue(), ^{ captureCurrentPlayingArtwork(); });
        }];
    }
}
