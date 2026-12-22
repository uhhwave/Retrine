#import <UIKit/UIKit.h>
#import <stdatomic.h>
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Shared/LocalFiles/LocalMusicStore.h"
#import "../harness-fail.h"

NSNotificationName const SGLocalMusicFilesDidChangeNotification = @"spotifyglass.localFiles.importsDidChange";
atomic_uint playbackReads;
BOOL holdPlaybackResult;
dispatch_block_t heldPlaybackResult;

static NSArray *validatedNames(NSURL *folder, NSUserDefaults *store) {
    HARNESS_CHECK(!NSThread.isMainThread);
    playbackReads++;
    return SGLocalAudioImportedNames(folder, store);
}

// Deliver an old validation after the newer result without blocking either worker.
static void schedule(dispatch_queue_t queue, dispatch_block_t work) {
    if (queue != dispatch_get_main_queue()) {
        dispatch_async(queue, work);
        return;
    }
    dispatch_async(queue, ^{
        if (holdPlaybackResult) heldPlaybackResult = work;
        else work();
    });
}

#define SGLocalAudioImportedNames validatedNames
#define dispatch_async schedule
#import "App/Pages.m"
