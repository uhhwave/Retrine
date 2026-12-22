#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Documents/Lossless: FLAC and ALAC files, put there by the user or downloaded. A file goes with the Spotify track
// it was proven against (SGLosslessStoreRemember); until then a file is a candidate when its title tag (or its
// name) is the track's title and its length is within 2 s of the track's. Artists are not compared: a tag can
// name the composer where Spotify names the performer.
// All store I/O runs on the coordinator's serial store queue, never main.
NSString *SGLosslessStoreDirectory(void);
// YES when the target directory or its parent is being observed.
BOOL SGLosslessStoreObserve(dispatch_queue_t queue, dispatch_block_t changed);
uint64_t SGLosslessStoreRevision(void);
// A supported file and the generation whose format was checked. Unknown duration requires the URI index.
NSString *_Nullable SGLosslessStoreFile(NSString *uri, NSString *title, double duration, NSArray *_Nullable *_Nullable generation);
// YES if the index already held the mapping or the atomic write succeeded.
BOOL SGLosslessStoreRemember(NSString *uri, NSString *path);
NS_ASSUME_NONNULL_END
