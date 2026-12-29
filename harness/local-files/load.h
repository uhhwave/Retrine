#import "Shared/LocalFiles/LocalFiles.h"
#import "../harness-wait.h"

static inline BOOL saveAndWait(NSString *uri, NSDictionary *names, NSData *cover, BOOL keepCover) {
    __block BOOL done = NO, saved = NO;
    SGLocalFileSaveEditAsync(uri, names, cover, keepCover, ^(BOOL success) {
        HARNESS_CHECK(NSThread.isMainThread);
        saved = success;
        done = YES;
    });
    HARNESS_AWAIT(done);
    return saved;
}

// Wait for worker reads while allowing main-thread publication to run.
static inline UIImage *loadCoverAndWait(NSString *uri) {
    __block BOOL done = NO;
    __block UIImage *cover;
    SGLocalFileLoadCover(uri, ^(UIImage *image) {
        if (!NSThread.isMainThread) { fprintf(stderr, "cover completion not on main\n"); exit(1); }
        cover = image; done = YES;
    });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!done && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    if (!done) { fprintf(stderr, "cover load timed out\n"); exit(1); }
    return cover;
}
