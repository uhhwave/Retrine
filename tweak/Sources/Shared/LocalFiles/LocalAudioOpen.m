#import "LocalAudioOpen.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "LocalAudioImport.h"
#import "LocalMusicStore.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Navigation/Links.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

static BOOL localFilePath(NSURL *url) {
    if (!url.isFileURL || url.hasDirectoryPath || (url.host.length && ![url.host.lowercaseString isEqual:@"localhost"])) return NO;
    NSString *path = url.path;
    return path.isAbsolutePath && ![path.pathComponents containsObject:@".."] &&
        [path rangeOfString:@"\0" options:NSLiteralSearch].location == NSNotFound;
}

BOOL SGLocalAudioCanOpenURL(NSURL *url) {
    if (!localFilePath(url)) return NO;
    NSString *ext = url.pathExtension.lowercaseString;
    if (!ext.length) return NO;
    if ([[UTType typeWithFilenameExtension:ext] conformsToType:UTTypeAudio]) return YES;
    return [@[@"mp3", @"m4a", @"aac", @"wav", @"aiff", @"aif", @"flac",
              @"m4b", @"alac", @"caf", @"ogg", @"opus"] containsObject:ext];
}

// Pin the directory for unlinkat; neither a redirected Inbox nor a replacement folder is a cleanup target.
static int openInbox(NSURL *url, NSURL *folder, struct stat *info) {
    if (!localFilePath(url) || !folder.isFileURL) return -1;
    NSURL *parent = url.URLByDeletingLastPathComponent;
    if (![parent.lastPathComponent isEqual:@"Inbox"]) return -1;
    NSURL *inbox = [folder.URLByResolvingSymlinksInPath URLByAppendingPathComponent:@"Inbox" isDirectory:YES];
    if (![parent.URLByResolvingSymlinksInPath.path isEqual:inbox.path]) return -1;
    int fd = open(inbox.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    if (fd < 0) return -1;
    if (fstatat(fd, url.lastPathComponent.fileSystemRepresentation, info, AT_SYMLINK_NOFOLLOW) == 0 && S_ISREG(info->st_mode)) return fd;
    close(fd);
    return -1;
}

BOOL SGLocalAudioIsInboxURL(NSURL *url, NSURL *documentsFolder) {
    struct stat info;
    int fd = openInbox(url, documentsFolder, &info);
    if (fd < 0) return NO;
    close(fd);
    return YES;
}

NSArray<NSString *> *SGLocalAudioImportExternalURLs(NSArray<NSURL *> *urls, NSURL *folder, NSUserDefaults *store, NSArray<NSString *> **failed) {
    NSMutableArray *imported = [NSMutableArray array], *refused = [NSMutableArray array];
    for (NSURL *url in urls) {
        if (!SGLocalAudioCanOpenURL(url)) continue;
        struct stat before, after;
        int fd = openInbox(url, folder, &before);
        // Failure names alone cannot distinguish two providers delivering the same filename.
        NSArray *failures;
        NSArray *names = SGLocalAudioImport(@[url], folder, store, &failures);
        [imported addObjectsFromArray:names];
        [refused addObjectsFromArray:failures];
        if (fd < 0) continue;
        const char *name = url.lastPathComponent.fileSystemRepresentation;
        if (names.count && fstatat(fd, name, &after, AT_SYMLINK_NOFOLLOW) == 0 &&
            before.st_dev == after.st_dev && before.st_ino == after.st_ino && before.st_size == after.st_size) {
            if (unlinkat(fd, name, 0) != 0) SGLog(@"local audio: Inbox cleanup failed (%d)", errno);
        }
        close(fd);
    }
    *failed = refused;
    return imported;
}

static BOOL mainReady, presenting;
static NSUInteger pendingCount;
static NSMutableArray<NSString *> *pendingFailures;

static void showResult(void) {
    if (!mainReady || presenting || (!pendingCount && !pendingFailures.count)) return;
    presenting = YES;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGLocalAudioImportTitle(pendingCount)
        message:SGLocalAudioImportMessage(pendingFailures) preferredStyle:UIAlertControllerStyleAlert];
    if (pendingCount) {
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.localfiles.import.open", @"Open Local Files")
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                SGOpenSpotifyURI([NSURL URLWithString:@"spotify:local-files"]);
                presenting = NO;
                showResult();
            }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.done", @"Done") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        presenting = NO;
        showResult();
    }]];
    pendingCount = 0;
    pendingFailures = nil;
    SGPresentAfterMenu(alert);
}

void SGLocalAudioSetReady(BOOL ready) {
    dispatch_async(dispatch_get_main_queue(), ^{
        mainReady = ready;
        showResult();
    });
}

void SGLocalAudioAcceptIncomingURLs(NSArray<NSURL *> *urls) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *failed;
        NSUInteger count = SGLocalAudioImportExternalURLs(urls, SGLocalAudioFolder(), NSUserDefaults.standardUserDefaults, &failed).count;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (count) [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicFilesDidChangeNotification object:nil];
            pendingCount += count;
            if (!pendingFailures) pendingFailures = [NSMutableArray array];
            [pendingFailures addObjectsFromArray:failed];
            showResult();
        });
    });
}
