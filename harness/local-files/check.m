// Checks LocalFiles.m as the tweak compiles it: a URI read back into names, an edit laid over them, the
// lyrics key an edit gives (a new one for a rename only), and a stored cover's address and its way back.
// Runs in its own defaults domain and Application Support, so nothing of the Mac's is touched. Exits
// non-zero on the first wrong answer.
#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>
#import "Core/SGLog.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "load.h"
#import "../harness-wait.h"
#include <dlfcn.h>
#include <spawn.h>
#include <sys/wait.h>
#import <objc/runtime.h>

#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAILED line %d: %s\n", __LINE__, #cond); exit(1); } } while (0)

NSData *UIImageJPEGRepresentation(UIImage *image, CGFloat quality) {
    CHECK(!NSThread.isMainThread);
    CHECK(CGImageGetWidth(image.CGImage) <= 1200 && CGImageGetHeight(image.CGImage) <= 1200);
    static NSData *(*encode)(UIImage *, CGFloat);
    static dispatch_once_t once;
    dispatch_once(&once, ^{ encode = dlsym(RTLD_NEXT, "UIImageJPEGRepresentation"); CHECK(encode); });
    return encode(image, quality);
}

static NSData *encoded(UIImage *image) {
    __block NSData *data;
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        data = SGLocalFileCoverData(SGLocalFileThumbnail(image));
    });
    CHECK(!dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC)));
    CHECK(data);
    return data;
}

static UIImage *square(void) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 4)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.redColor setFill];
        UIRectFill(CGRectMake(0, 0, 4, 4));
    }];
}

static NSString *const recoveryURI = @"spotify:local:Fixture:Album:Recovery:60";
static NSString *const legacyCoverName = @"11111111-1111-4111-8111-111111111111.jpg";

// Headless Catalyst fixtures supply the application's protected-data boundary. No UI is presented.
@interface CoverProtection : NSObject
@property(atomic, getter=isProtectedDataAvailable) BOOL protectedDataAvailable;
@end
@implementation CoverProtection
@synthesize protectedDataAvailable = _protectedDataAvailable;
- (BOOL)isProtectedDataAvailable {
    CHECK(NSThread.isMainThread);
    return _protectedDataAvailable;
}
- (void)setProtectedDataAvailable:(BOOL)available {
    _protectedDataAvailable = available;
}
@end
static CoverProtection *protection;
static IMP originalApplication;
static void installProtectionFixture(void) {
    protection = [CoverProtection new];
    protection.protectedDataAvailable = YES;
    Method method = class_getClassMethod(UIApplication.class, @selector(sharedApplication));
    originalApplication = method_setImplementation(method, imp_implementationWithBlock(^id(id cls) {
        CHECK(NSThread.isMainThread);
        return protection;
    }));
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidFinishLaunchingNotification object:nil];
}
static void removeProtectionFixture(void) {
    Method method = class_getClassMethod(UIApplication.class, @selector(sharedApplication));
    IMP replacement = method_setImplementation(method, originalApplication);
    imp_removeBlock(replacement);
    protection = nil;
}
static BOOL (*removeItem)(id, SEL, NSString *, NSError **);
static NSString *observedLegacy;
static BOOL publishedBeforeRemoval;
static BOOL createdDirectory, wroteJPEG;
static BOOL (*createDirectory)(id, SEL, NSString *, BOOL, NSDictionary *, NSError **);
static BOOL observeDirectory(id manager, SEL selector, NSString *path, BOOL intermediates, NSDictionary *attributes, NSError **error) {
    if ([path isEqual:observedLegacy.stringByDeletingLastPathComponent]) {
        CHECK(!NSThread.isMainThread);
        createdDirectory = YES;
    }
    return createDirectory(manager, selector, path, intermediates, attributes, error);
}
static BOOL (*writeData)(id, SEL, NSString *, NSDataWritingOptions, NSError **);
static BOOL observeWrite(id data, SEL selector, NSString *path, NSDataWritingOptions options, NSError **error) {
    if ([path.stringByDeletingLastPathComponent isEqual:observedLegacy.stringByDeletingLastPathComponent]) {
        CHECK(!NSThread.isMainThread && (options & NSDataWritingAtomic));
        wroteJPEG = YES;
    }
    return writeData(data, selector, path, options, error);
}
static BOOL observeRemoval(id manager, SEL selector, NSString *path, NSError **error) {
    if ([path isEqual:observedLegacy]) {
        CHECK(!NSThread.isMainThread);
        NSString *current = SGLocalFileCoverPath(SGLocalFileEditFor(recoveryURI));
        CHECK(current && ![current isEqual:path] && [NSFileManager.defaultManager fileExistsAtPath:current]);
        CHECK([[NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyLocalFileEdits][recoveryURI][@"cover"]
            isEqual:current.lastPathComponent]);
        publishedBeforeRemoval = YES;
    }
    return removeItem(manager, selector, path, error);
}

static void legacyCoverChecks(void) {
    // Seed the old on-disk format; no migration or rewrite is needed to load this UUID reference.
    NSString *directory = SGLocalFileCoversDirectory();
    CHECK([NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil]);
    CHECK([UIImagePNGRepresentation(square()) writeToFile:[directory stringByAppendingPathComponent:legacyCoverName] atomically:YES]);
    [NSUserDefaults.standardUserDefaults setObject:@{recoveryURI: @{@"title": @"Baseline", @"cover": legacyCoverName}}
                                           forKey:SGKeyLocalFileEdits];
    installProtectionFixture();
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSString *legacy = [directory stringByAppendingPathComponent:legacyCoverName];
    CHECK([SGLocalFileEditFor(recoveryURI)[@"cover"] isEqual:legacyCoverName]);
    removeProtectionFixture();
    CHECK(loadCoverAndWait(recoveryURI).CGImage);
    CHECK([NSFileManager.defaultManager fileExistsAtPath:legacy]);
    NSData *red = [encoded(square()) copy];
    UIImage *blue = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 4)]
        imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.blueColor setFill]; UIRectFill(CGRectMake(0, 0, 4, 4));
        }];
    NSData *last = encoded(blue);
    Method method = class_getInstanceMethod(NSFileManager.class, @selector(removeItemAtPath:error:));
    Method create = class_getInstanceMethod(NSFileManager.class, @selector(createDirectoryAtPath:withIntermediateDirectories:attributes:error:));
    Method write = class_getInstanceMethod(red.class, @selector(writeToFile:options:error:));
    observedLegacy = legacy;
    createDirectory = (void *)method_setImplementation(create, (IMP)observeDirectory);
    writeData = (void *)method_setImplementation(write, (IMP)observeWrite);
    removeItem = (void *)method_setImplementation(method, (IMP)observeRemoval);
    NSMutableArray *titles = [NSMutableArray array];
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGLocalFileEditsDidChangeNotification
        object:recoveryURI queue:nil usingBlock:^(NSNotification *note) {
            CHECK(NSThread.isMainThread);
            NSDictionary *edit = SGLocalFileEditFor(recoveryURI);
            CHECK([[store dictionaryForKey:SGKeyLocalFileEdits][recoveryURI] isEqual:edit]);
            [titles addObject:edit[@"title"]];
        }];
    __block NSString *first;
    __block BOOL finished = NO;
    SGLocalFileSaveEditAsync(recoveryURI, @{@"title": @"Resaved"}, red, YES, ^(BOOL saved) {
        CHECK(NSThread.isMainThread && saved);
        first = SGLocalFileCoverPath(SGLocalFileEditFor(recoveryURI));
        CHECK([[NSData dataWithContentsOfFile:first] isEqual:red]);
    });
    SGLocalFileSaveEditAsync(recoveryURI, @{@"title": @"Resaved again"}, last, YES, ^(BOOL saved) {
        CHECK(NSThread.isMainThread && saved && first);
        finished = YES;
    });
    HARNESS_AWAIT(finished);
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    method_setImplementation(method, (IMP)removeItem);
    method_setImplementation(create, (IMP)createDirectory);
    method_setImplementation(write, (IMP)writeData);
    CHECK(createdDirectory && wroteJPEG);
    CHECK(([titles isEqual:@[@"Resaved", @"Resaved again"]]));
    CHECK(publishedBeforeRemoval && ![NSFileManager.defaultManager fileExistsAtPath:legacy]);
    CHECK([[NSUUID alloc] initWithUUIDString:first.lastPathComponent.stringByDeletingPathExtension]);
    CHECK(![SGLocalFileCoverURL(first) isEqual:SGLocalFileCoverURL(legacy)]);
    NSString *second = SGLocalFileCoverPath(SGLocalFileEditFor(recoveryURI));
    CHECK([[NSData dataWithContentsOfFile:second] isEqual:last]);
    CHECK(![SGLocalFileCoverURL(first) isEqual:SGLocalFileCoverURL(second)]);
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:first] && [NSFileManager.defaultManager fileExistsAtPath:second]);
    // A cover that cannot be written changes nothing: not the names given with it, and the old cover stays.
    NSString *aside = [directory stringByAppendingString:@" aside"];
    NSDictionary *before = SGLocalFileEditFor(recoveryURI);
    CHECK([NSFileManager.defaultManager moveItemAtPath:directory toPath:aside error:nil]);
    CHECK([@"a file in its place" writeToFile:directory atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    BOOL blocked = saveAndWait(recoveryURI, @{@"title": @"Another"}, red, YES);
    [NSFileManager.defaultManager removeItemAtPath:directory error:nil];
    CHECK([NSFileManager.defaultManager moveItemAtPath:aside toPath:directory error:nil]);
    CHECK(!blocked && [SGLocalFileEditFor(recoveryURI) isEqualToDictionary:before] && [NSFileManager.defaultManager fileExistsAtPath:second]);
    NSSet *files = [NSSet setWithArray:[NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:nil]];
    Method persist = class_getInstanceMethod(store.class, @selector(setObject:forKey:));
    IMP original = method_getImplementation(persist);
    IMP reject = imp_implementationWithBlock(^(NSUserDefaults *defaults, id value, NSString *key) {
        if ([key isEqual:SGKeyLocalFileEdits]) {
            CHECK(NSThread.isMainThread && [NSFileManager.defaultManager fileExistsAtPath:SGLocalFileCoverPath(value[recoveryURI])]);
            return;
        }
        ((void (*)(id, SEL, id, id))original)(defaults, @selector(setObject:forKey:), value, key);
    });
    method_setImplementation(persist, reject);
    CHECK(!saveAndWait(recoveryURI, @{@"title": @"Not persisted"}, red, YES));
    method_setImplementation(persist, original);
    imp_removeBlock(reject);
    CHECK([SGLocalFileEditFor(recoveryURI) isEqual:before]);
    CHECK([files isEqual:[NSSet setWithArray:[NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:nil]]]);
    CHECK([store synchronize]);
    puts("covers: serialized worker writes and retirement, ordered publication, write and metadata failure rollback");
}

static void unavailableCache(NSString *mode) {
    installProtectionFixture();
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSDictionary *stored = [store dictionaryForKey:SGKeyLocalFileEdits];
    CHECK(stored[recoveryURI][@"cover"]);
    if ([mode isEqual:@"--mixed"]) {
        NSMutableDictionary *mixed = [stored mutableCopy];
        NSString *legacy = @"spotify:local:A:B:C:1";
        mixed[legacy] = @{@"title": @"Legacy"};
        NSArray *bad = @[@{@"album": @1}, @{@"artist": @[]}, @{@"title": @{}}, @{@"number": @"bad"},
                         @{@"cover": @"../bad.jpg"}, @{@"cover": @".."}, @{@"cover": @1}, @42];
        for (NSUInteger i = 0; i < bad.count; i++) mixed[[legacy stringByAppendingFormat:@"%lu", (unsigned long)i]] = bad[i];
        mixed[@"spotify:local:broken"] = @{@"title": @"bad"};
        [store setObject:mixed forKey:SGKeyLocalFileEdits];
        CHECK([SGLocalFileInfo(legacy)[@"title"] isEqual:@"Legacy"]);
        CHECK(SGLocalFileEditFor(recoveryURI)[@"cover"]);
        CHECK(!SGLocalFileEditFor(@"spotify:local:broken"));
        for (NSUInteger i = 0; i < bad.count; i++) CHECK(!SGLocalFileEditFor([legacy stringByAppendingFormat:@"%lu", (unsigned long)i]));
        CHECK([[store objectForKey:SGKeyLocalFileEdits] isEqual:mixed]);
        CHECK(saveAndWait(legacy, @{@"title": @"Legacy"}, encoded(square()), YES));
        CHECK([SGLocalFileLyricsKey(legacy) isEqual:legacy]);
        CHECK([store dictionaryForKey:SGKeyLocalFileEdits][recoveryURI][@"cover"]);
        CHECK(saveAndWait(legacy, @{}, nil, NO));
        removeProtectionFixture();
        puts("edits: mixed rows isolated; legacy cover-only save preserves lyrics key");
        return;
    }
    id invalid = [mode isEqual:@"--invalid-root"] ? (id)@[] :
                 [mode isEqual:@"--invalid-row"] ? (id)@{recoveryURI: @42} : nil;
    BOOL locked = [mode isEqual:@"--protected"];
    if (locked) {
        protection.protectedDataAvailable = NO;
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationProtectedDataWillBecomeUnavailable object:nil];
    }
    else if (invalid) [store setObject:invalid forKey:SGKeyLocalFileEdits];
    else [store removeObjectForKey:SGKeyLocalFileEdits];
    __block NSDictionary *first;
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        first = SGLocalFileEditFor(recoveryURI);
        dispatch_semaphore_signal(finished);
    });
    CHECK(!dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)));
    CHECK(!first);
    if (locked || invalid) {
        NSString *directory = SGLocalFileCoversDirectory();
        NSFileManager *files = NSFileManager.defaultManager;
        NSSet *before = [NSSet setWithArray:[files contentsOfDirectoryAtPath:directory error:nil]];
        __block BOOL notified = NO;
        id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGLocalFileEditsDidChangeNotification
            object:recoveryURI queue:nil usingBlock:^(NSNotification *notification) { notified = YES; }];
        CHECK(!saveAndWait(recoveryURI, @{@"title": @"Refused"}, encoded(square()), NO));
        [NSNotificationCenter.defaultCenter removeObserver:observer];
        CHECK(!notified && !SGLocalFileEditFor(recoveryURI));
        CHECK([[store objectForKey:SGKeyLocalFileEdits] isEqual:invalid ?: stored]);
        CHECK([before isEqual:[NSSet setWithArray:[files contentsOfDirectoryAtPath:directory error:nil]]]);
    }
    protection.protectedDataAvailable = YES;
    [store setObject:stored forKey:SGKeyLocalFileEdits];
    if (locked) {
        __block NSDictionary *recovered;
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        id observer = [center addObserverForName:SGLocalFileEditsDidChangeNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) {
                CHECK(NSThread.isMainThread);
                if (!note.object || [note.object isEqual:recoveryURI]) recovered = SGLocalFileEditFor(recoveryURI);
            }];
        [center postNotificationName:UIApplicationProtectedDataDidBecomeAvailable object:nil];
        HARNESS_AWAIT([recovered[@"cover"] isEqual:stored[recoveryURI][@"cover"]]);
        [center removeObserver:observer];
        puts("edits: unlock notification recovers the same URI without a save");
    }
    CHECK([SGLocalFileEditFor(recoveryURI)[@"cover"] isEqual:stored[recoveryURI][@"cover"]]);
    CHECK([store synchronize]);
    removeProtectionFixture();
    puts("edits cache: unavailable/invalid/protected initial reads recover on a later read");
}

static void recoveryChecks(void) {
    extern char **environ;
    for (NSString *mode in @[@"--legacy", @"--unavailable", @"--invalid-root",
                            @"--invalid-row", @"--protected", @"--mixed"]) {
        const char *executable = NSProcessInfo.processInfo.arguments.firstObject.fileSystemRepresentation;
        char *args[] = {(char *)executable, (char *)mode.UTF8String, NULL};
        pid_t child;
        CHECK(posix_spawn(&child, executable, NULL, NULL, args, environ) == 0);
        int status;
        CHECK(waitpid(child, &status, 0) == child && WIFEXITED(status) && WEXITSTATUS(status) == 0);
    }
}

static void coverImportChecks(void) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    UIImage *large = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(2400, 1200) format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.redColor setFill]; UIRectFill(CGRectMake(0, 0, 2400, 1200));
            [UIColor.blueColor setFill]; UIRectFill(CGRectMake(1200, 0, 1200, 1200));
        }];
    for (NSNumber *orientation in @[@(UIImageOrientationUp), @(UIImageOrientationUpMirrored),
                                    @(UIImageOrientationRight), @(UIImageOrientationLeft)]) {
        UIImage *original = [UIImage imageWithCGImage:large.CGImage scale:1 orientation:orientation.integerValue];
        __block UIImage *thumbnail;
        dispatch_sync(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            thumbnail = SGLocalFileThumbnail(original);
        });
        BOOL rotated = orientation.integerValue == UIImageOrientationRight || orientation.integerValue == UIImageOrientationLeft;
        CHECK(thumbnail && CGImageGetWidth(thumbnail.CGImage) == (rotated ? 600 : 1200));
        CHECK(CGImageGetHeight(thumbnail.CGImage) == (rotated ? 1200 : 600));
        CHECK(thumbnail.imageOrientation == UIImageOrientationUp);
        if (!rotated) {
            // Sample the left quarter in an explicitly RGBA bitmap: mirroring must change red to blue.
            uint8_t pixel[4] = {0};
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
            CHECK(context);
            CGContextDrawImage(context, CGRectMake(-300, -300, 1200, 600), thumbnail.CGImage);
            CGContextRelease(context);
            CGColorSpaceRelease(space);
            if (orientation.integerValue == UIImageOrientationUpMirrored) CHECK(pixel[0] == 0 && pixel[2] == 255);
            else CHECK(pixel[0] == 255 && pixel[2] == 0);
        }
    }
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"jpg"]]];
    CGImageDestinationRef destination = CGImageDestinationCreateWithURL((__bridge CFURLRef)url, CFSTR("public.jpeg"), 1, NULL);
    CHECK(destination);
    CGImageDestinationAddImage(destination, large.CGImage, (__bridge CFDictionaryRef)@{(id)kCGImagePropertyOrientation: @6});
    CHECK(CGImageDestinationFinalize(destination));
    CFRelease(destination);
    __block UIImage *preview;
    dispatch_sync(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ preview = SGLocalFileReadCover(url); });
    CHECK(preview && CGImageGetWidth(preview.CGImage) == 600 && CGImageGetHeight(preview.CGImage) == 1200);
    CHECK(preview.imageOrientation == UIImageOrientationUp);
    CHECK([@"not an image" writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    dispatch_sync(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ preview = SGLocalFileReadCover(url); });
    CHECK(!preview);
    CHECK([NSFileManager.defaultManager removeItemAtURL:url error:nil]);
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc == 2 && !strcmp(argv[1], "--legacy")) { legacyCoverChecks(); return 0; }
        if (argc == 2) { unavailableCache(@(argv[1])); return 0; }
        recoveryChecks();
        coverImportChecks();
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyLocalFileEdits];
        NSString *uri = @"spotify:local:Daft+Punk:Discovery:One+More+Time%3A+Remix:320";

        // The URI's own names, form decoded, and the bare URI as the key.
        NSDictionary *tags = SGLocalFileTags(uri);
        CHECK([tags[@"title"] isEqualToString:@"One More Time: Remix"] && [tags[@"artist"] isEqualToString:@"Daft Punk"]);
        CHECK([tags[@"seconds"] integerValue] == 320);
        CHECK([SGLocalFileLyricsKey(uri) isEqualToString:uri]);
        CHECK(!SGLocalFileLyricsKey(@"spotify:track:4uLU6hMCjMI75M1A2tKUQC"));

        // A cover alone keeps the key: no rename, so the lyrics stay where they are.
        CHECK(saveAndWait(uri, @{@"title": @"One More Time: Remix", @"artist": @"", @"album": @"Discovery"}, encoded(square()), YES));
        NSDictionary *edit = SGLocalFileEditFor(uri);
        CHECK(edit[@"cover"] && !edit[@"number"] && !edit[@"title"]);
        CHECK([SGLocalFileLyricsKey(uri) isEqualToString:uri]);
        NSString *cover = SGLocalFileCoverPath(edit);
        CHECK([NSFileManager.defaultManager fileExistsAtPath:cover]);
        CHECK([SGLocalFileCoverInURL(SGLocalFileCoverURL(cover)) isEqualToString:cover]);
        CHECK(![SGLocalFileCoverURL(cover) containsString:@"/"]);
        CHECK(!SGLocalFileCoverInURL(@"spotify:localfileimage:%2Fetc%2Fpasswd"));
        for (NSString *invalid in @[@".", @"..", @"../other.jpg", @"name\0.jpg"]) {
            CHECK(!SGLocalFileCoverPath(@{@"cover":invalid}));
            NSString *path = [NSString stringWithFormat:@"%@/%@", SGLocalFileCoversDirectory(), invalid];
            CHECK(!SGLocalFileCoverInURL(SGLocalFileCoverURL(path)));
        }
        CHECK([SGLogLine([NSString stringWithFormat:@"play %@#2", uri]) isEqual:@"play spotify:local:(file)"]);
        CHECK([SGLogLine(@"play spotify:track:4uLU6hMCjMI75M1A2tKUQC") isEqual:@"play spotify:track:4uLU6hMCjMI75M1A2tKUQC"]);

        // A rename gives a new key, and the names reach the sources through it.
        CHECK(saveAndWait(uri, @{@"title": @"One More Time", @"artist": @"Daft Punk"}, nil, YES));
        edit = SGLocalFileEditFor(uri);
        NSString *renamed = SGLocalFileLyricsKey(uri);
        CHECK(edit[@"number"] && edit[@"cover"] && [renamed hasPrefix:[uri stringByAppendingString:@"#"]]);
        CHECK([SGLocalFileInfo(renamed)[@"title"] isEqualToString:@"One More Time"]);
        CHECK([SGLocalFileInfo(renamed)[@"seconds"] integerValue] == 320);

        // The same names saved again, or a new cover with them, keep that key.
        [NSThread sleepForTimeInterval:0.01];
        CHECK(saveAndWait(uri, @{@"title": @"One More Time ", @"artist": @"Daft Punk"}, nil, YES));
        CHECK([SGLocalFileLyricsKey(uri) isEqualToString:renamed]);
        CHECK(saveAndWait(uri, @{@"title": @"One More Time"}, encoded(square()), YES));
        CHECK([SGLocalFileLyricsKey(uri) isEqualToString:renamed]);
        CHECK(![NSFileManager.defaultManager fileExistsAtPath:cover]);
        CHECK(![SGLocalFileCoverPath(SGLocalFileEditFor(uri)) isEqual:cover]);
        cover = SGLocalFileCoverPath(SGLocalFileEditFor(uri));

        // Another rename, another key.
        [NSThread sleepForTimeInterval:0.01];
        CHECK(saveAndWait(uri, @{@"title": @"One More Time (Live)"}, nil, YES));
        NSString *again = SGLocalFileLyricsKey(uri);
        CHECK(![again isEqualToString:renamed] && [again hasPrefix:uri]);

        // Back to the file's own names with the cover kept: the bare URI again.
        CHECK(saveAndWait(uri, @{@"title": @"One More Time: Remix"}, nil, YES));
        CHECK([SGLocalFileLyricsKey(uri) isEqualToString:uri] && SGLocalFileEditFor(uri)[@"cover"]);

        // Nothing left over: the edit and its cover go.
        CHECK(saveAndWait(uri, @{}, nil, NO));
        CHECK(!SGLocalFileEditFor(uri) && ![NSFileManager.defaultManager fileExistsAtPath:cover]);
        CHECK(!SGLocalFileInfo(@"spotify:local:too:few:parts"));
        printf("local files: all checks passed\n");
    }
    return 0;
}
