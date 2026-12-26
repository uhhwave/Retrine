#import "PlaylistCover.h"
#import "Core/SGCore.h"
#import "Core/SGDataRoot.h"
#import "Settings/SGPageStyle.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGCoverMedia.h"
#import <AVFoundation/AVFoundation.h>
#import <PhotosUI/PhotosUI.h>
#import <objc/runtime.h>
#import <sys/stat.h>
#import <unistd.h>

NSNotificationName const SGRPlaylistCoverChanged = @"SGRPlaylistCoverChanged";

static NSURL *root, *manifest;
static NSDictionary<NSString *, NSString *> *choices;
static NSMutableDictionary<NSString *, NSProgress *> *imports;

static NSError *failure(NSInteger code) {
    return [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:nil];
}

static BOOL validRevision(NSString *revision) {
    return [revision isKindOfClass:NSString.class] && [[NSUUID alloc] initWithUUIDString:revision] != nil;
}

static NSURL *movie(NSString *revision) {
    return [[root URLByAppendingPathComponent:revision] URLByAppendingPathExtension:@"mp4"];
}

static NSURL *stillPath(NSURL *file) {
    return [file.URLByDeletingPathExtension URLByAppendingPathExtension:@"jpg"];
}

static NSURL *regularFile(NSURL *file) {
    struct stat st;
    return file && !lstat(file.fileSystemRepresentation, &st) && S_ISREG(st.st_mode) ? file : nil;
}

NSURL *SGRPlaylistCoverStill(NSURL *file) {
    return regularFile(stillPath(file));
}

static void discard(NSURL *url) {
    if (unlink(url.fileSystemRepresentation) && errno != ENOENT) SGLog(@"playlist cover cleanup: %d", errno);
}

static void retire(NSString *revision) {
    if (!revision || [choices.allValues containsObject:revision]) return;
    discard(movie(revision));
    discard(stillPath(movie(revision)));
}

static BOOL loadChoices(NSError **error) {
    if (choices) return YES;
    NSFileManager *fm = NSFileManager.defaultManager;
    root = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"PlaylistCovers" isDirectory:YES];
    if (!root) { *error = failure(NSFileReadUnknownError); return NO; }
    if (![fm createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    struct stat st;
    if (lstat(root.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode)) {
        *error = failure(NSFileReadInvalidFileNameError);
        return NO;
    }
    if (![root setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:error]) return NO;
    NSArray *files = [fm contentsOfDirectoryAtURL:root includingPropertiesForKeys:nil options:0 error:error];
    if (!files) return NO;
    manifest = [root URLByAppendingPathComponent:@"choices.plist"];
    NSDictionary *snapshot = @{};
    if (!lstat(manifest.fileSystemRepresentation, &st)) {
        if (!S_ISREG(st.st_mode)) { *error = failure(NSFileReadCorruptFileError); return NO; }
        snapshot = [NSDictionary dictionaryWithContentsOfURL:manifest error:error];
        if (!snapshot) return NO;
    } else if (errno != ENOENT) {
        *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
        return NO;
    }
    for (NSString *key in snapshot) {
        if (!SGSpotifyValidURI(key, @"playlist") || !validRevision(snapshot[key])) {
            *error = failure(NSFileReadCorruptFileError);
            return NO;
        }
    }
    NSSet *live = [NSSet setWithArray:snapshot.allValues];
    for (NSURL *file in files) {
        NSArray *parts = [file.lastPathComponent componentsSeparatedByString:@"."];
        if (!validRevision(parts.firstObject)) continue;
        if ((parts.count == 2 && [@[@"mp4", @"jpg"] containsObject:parts[1]] && ![live containsObject:parts.firstObject]) ||
            (parts.count == 3 && [parts[1] isEqual:@"jpg"] && [parts[2] isEqual:@"partial"])) discard(file);
    }
    choices = snapshot;
    imports = [NSMutableDictionary dictionary];
    return YES;
}

NSURL *SGRPlaylistCoverFile(NSString *uri) {
    if (!SGSpotifyValidURI(uri, @"playlist")) return nil;
    NSError *error = nil;
    if (!loadChoices(&error)) { SGLog(@"playlist covers: %@", SGErrorCode(error)); return nil; }
    NSString *revision = choices[uri];
    if (!revision) return nil;
    return regularFile(movie(revision));
}

static BOOL commit(NSString *uri, NSString *revision, NSError **error) {
    NSString *previous = choices[uri];
    NSMutableDictionary *next = choices.mutableCopy;
    next[uri] = revision;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if (![data writeToURL:manifest options:NSDataWritingAtomic error:error]) return NO;
    choices = next;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlaylistCoverChanged object:uri];
    retire(previous);
    return YES;
}

BOOL SGRPlaylistRemoveCover(NSString *uri, NSError **error) {
    NSError *reason = nil;
    if (!SGSpotifyValidURI(uri, @"playlist")) reason = failure(NSFileReadInvalidFileNameError);
    else if (loadChoices(&reason)) {
        [imports[uri] cancel];
        [imports removeObjectForKey:uri];
        return !choices[uri] || commit(uri, nil, error);
    }
    if (error) *error = reason;
    return NO;
}

static BOOL writeOpeningFrame(NSURL *movie, NSURL *still, NSError **error) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:movie options:nil];
    CGSize size = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject.naturalSize;
    // SGCoverEncode normalizes rotation. SGCoverWriteStill crops to a square, which would
    // give a rectangular hero a different aspect-fill crop from its first video frame.
    if (size.width == size.height) return SGCoverWriteStill(nil, movie, still, error);
    AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
    generator.requestedTimeToleranceBefore = generator.requestedTimeToleranceAfter = kCMTimeZero;
    CGImageRef frame = [generator copyCGImageAtTime:kCMTimeZero actualTime:NULL error:error];
    if (!frame) return NO;
    NSData *jpeg = UIImageJPEGRepresentation([UIImage imageWithCGImage:frame], 0.95);
    CGImageRelease(frame);
    UIImage *poster = [UIImage imageWithData:jpeg];
    if (!poster.CGImage || !CGSizeEqualToSize(poster.size, size)) {
        *error = failure(NSFileWriteUnknownError);
        return NO;
    }
    return [jpeg writeToURL:still options:NSDataWritingWithoutOverwriting error:error];
}

void SGRPlaylistImportCover(NSString *uri, NSItemProvider *provider, void (^done)(NSError *)) {
    if (!SGSpotifyValidURI(uri, @"playlist")) { done(failure(NSFileReadInvalidFileNameError)); return; }
    UTType *type = nil;
    for (NSString *identifier in provider.registeredTypeIdentifiers) {
        UTType *candidate = [UTType typeWithIdentifier:identifier];
        if ([candidate conformsToType:UTTypeMovie] || [candidate conformsToType:UTTypeImage]) { type = candidate; break; }
    }
    if (!type) { done(failure(NSFeatureUnsupportedError)); return; }
    NSError *error = nil;
    if (!loadChoices(&error)) { done(error); return; }
    [imports[uri] cancel];
    NSProgress *operation = [NSProgress discreteProgressWithTotalUnitCount:2];
    NSProgress *progress = [NSProgress discreteProgressWithTotalUnitCount:100];
    [operation addChild:progress withPendingUnitCount:1];
    imports[uri] = operation;
    NSString *revision = NSUUID.UUID.UUIDString;
    NSURL *output = movie(revision);
    NSURL *still = stillPath(output);
    CGFloat pixels = SGMotionPixels();
    NSProgress *transfer = [provider loadFileRepresentationForTypeIdentifier:type.identifier completionHandler:^(NSURL *url, NSError *problem) {
        NSError *reason = problem;
        // The provider owns the input until this callback returns. Encode validates playability.
        BOOL ok = !reason && url.isFileURL && SGCoverEncode(url, type, output, pixels, progress, &reason) &&
            writeOpeningFrame(output, still, &reason);
        dispatch_async(dispatch_get_main_queue(), ^{
            NSError *issue = nil;
            if (imports[uri] != operation) issue = failure(NSUserCancelledError);
            else {
                [imports removeObjectForKey:uri];
                if (!ok) issue = reason ?: failure(NSFileReadCorruptFileError);
                else commit(uri, revision, &issue);
            }
            if (issue) retire(revision);
            done(issue);
        });
    }];
    [operation addChild:transfer withPendingUnitCount:1];
}

static void report(NSError *error) {
    if (!error || ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSUserCancelledError)) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.album.cover_choice.failed", @"Cover not changed")
        message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

@interface SGRPlaylistPicker : NSObject <PHPickerViewControllerDelegate>
@property (nonatomic, copy) NSString *uri;
@end

@implementation SGRPlaylistPicker
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSItemProvider *provider = results.firstObject.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (provider) SGRPlaylistImportCover(self.uri, provider, ^(NSError *error) { report(error); });
    }];
}
@end

BOOL SGRPlaylistCoverMenu(UIView *hero, NSString *uri) {
    UIViewController *top = SGTopController();
    if (!hero.window || !top || !SGSpotifyValidURI(uri, @"playlist")) return NO;
    NSError *error = nil;
    if (!loadChoices(&error)) { report(error); return NO; }
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:SGL(@"settings.playlist.cover_viewer.cover", @"Playlist cover")
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    void (^reset)(UIAlertAction *) = ^(UIAlertAction *action) {
        NSError *reason = nil;
        if (!SGRPlaylistRemoveCover(uri, &reason)) report(reason);
    };
    [menu addAction:[UIAlertAction actionWithTitle:SGL(@"settings.album.cover_choice.automatic", @"Automatic")
        style:UIAlertActionStyleDefault handler:reset]];
    [menu addAction:[UIAlertAction actionWithTitle:SGL(@"settings.album.cover_choice.photos", @"Choose from Photos…")
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            PHPickerConfiguration *config = [PHPickerConfiguration new];
            config.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter, PHPickerFilter.videosFilter]];
            config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
            PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
            SGRPlaylistPicker *delegate = [SGRPlaylistPicker new];
            delegate.uri = uri;
            picker.delegate = delegate;
            objc_setAssociatedObject(picker, @selector(picker:didFinishPicking:), delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SGPresentDark(picker);
            [SGTopController() presentViewController:picker animated:YES completion:nil];
        }]];
    if (choices[uri]) [menu addAction:[UIAlertAction actionWithTitle:SGL(@"settings.album.cover_choice.remove", @"Remove my choice")
        style:UIAlertActionStyleDestructive handler:reset]];
    [menu addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    menu.popoverPresentationController.sourceView = hero;
    menu.popoverPresentationController.sourceRect = hero.bounds;
    SGPresentDark(menu);
    [top presentViewController:menu animated:YES completion:nil];
    return YES;
}
