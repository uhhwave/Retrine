#import <Foundation/Foundation.h>

enum {
    kSGSingMaskHop = 1024,
    kSGSingMaskBands = 592,
    kSGSingPrintBytes = 6,
    kSGSingNoPrint = 0xff,
    kSGSingMostRecordFrames = 128,
};

// Only masks and loudness fingerprints, not audio. The worker owns segments; main can query coverage and flush.
// Combined has two files for a song: its voice model's, and with the drums and the bass Combined's own,
// whose vocals are the same and count for the first too. The second model runs only while it is needed.
@interface SGSingSong : NSObject
@property (nonatomic, readonly) NSString *model;
@property (nonatomic, readonly) int stems, segmentCount;
@property (nonatomic, readonly) double savedSeconds;
- (double)gapAfter:(double)seconds;
- (void)flush;
- (double)startOf:(int)segment;
- (int)framesOf:(int)segment;
- (const uint8_t *)printsOf:(int)segment;
- (const uint8_t *)masksOf:(int)segment frame:(int)frame;
- (BOOL)has:(int)frame of:(int)segment;
- (int)addSegmentAt:(double)seconds;
// Whether the stretch takes frames: not one read from the file of `fuller`.
- (BOOL)takes:(int)segment;
- (void)addFrames:(int)count from:(int)first to:(int)segment prints:(const uint8_t *)prints masks:(const uint8_t *)masks;
@end

// Metadata for a locally cached .sing mask file, stored in manifest.json.
@interface SGSingMaskManifestEntry : NSObject
@property (nonatomic, copy, readonly) NSString *filename;
@property (nonatomic, copy, readonly) NSString *track;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *artist;
@property (nonatomic, copy, readonly) NSString *model;
@property (nonatomic, readonly) int stems;
@property (nonatomic, readonly) double savedSeconds;
@property (nonatomic, readonly) long long bytes;
@property (nonatomic, readonly) NSTimeInterval lastAccessed;
@end

// What is kept of `track` under `model`, or an empty one to fill; `done` on the main thread. `fuller`, nil for none,
// is a model with the same vocals that gives the drums and the bass too: for a song of the vocals alone, what is kept
// under it now counts as well. It is only read.
void SGSingCacheOpen(NSString *track, NSString *model, int stems, NSString *fuller, void (^done)(SGSingSong *song));
void SGSingCacheOpenWithMetadata(NSString *track, NSString *title, NSString *artist, NSString *model, NSString *modelName,
                                 int stems, NSString *fuller, BOOL allowRead, BOOL allowWrite, void (^done)(SGSingSong *song));
// The next opening of it reads its files again, with what `fuller` has by then. Nothing may be added to it any more.
void SGSingCacheReopen(SGSingSong *song);
void SGSingCacheDelete(void);
void SGSingCacheDeleteEntry(NSString *filename, dispatch_block_t done);
NSArray<SGSingMaskManifestEntry *> *SGSingCacheEntries(void);
void SGSingCacheSetLimitMB(NSInteger limitMB);
NSString *SGSingCacheSummary(void);
void SGSingCacheWait(void);
void SGSingCacheUse(NSURL *folder, long long limit);
