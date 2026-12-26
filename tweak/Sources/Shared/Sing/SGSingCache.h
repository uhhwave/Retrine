#import <Foundation/Foundation.h>

enum {
    kSGSingMaskHop = 1024,
    kSGSingMaskBands = 592,
    kSGSingPrintBytes = 6,
    kSGSingNoPrint = 0xff,
    kSGSingMostRecordFrames = 128,
};

// Only masks and loudness fingerprints, not audio. The worker owns segments; main can query coverage and flush.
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
- (void)addFrames:(int)count from:(int)first to:(int)segment prints:(const uint8_t *)prints masks:(const uint8_t *)masks;
@end

void SGSingCacheOpen(NSString *track, NSString *model, int stems, void (^done)(SGSingSong *song));
void SGSingCacheDelete(void);
NSString *SGSingCacheSummary(void);
void SGSingCacheWait(void);
void SGSingCacheUse(NSURL *folder, long long limit);
