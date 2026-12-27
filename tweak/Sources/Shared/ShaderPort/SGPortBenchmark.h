#import "SGPortPerformance.h"

@interface SGPortBenchmarkResult : NSObject
@property (nonatomic, readonly) double averageMs;
@property (nonatomic, readonly) double p95Ms;
@property (nonatomic, readonly) double sustainedFPS;
@property (nonatomic, readonly) SGPerformanceMode recommendedMode;
@property (nonatomic, readonly) NSTimeInterval timestamp;
@property (nonatomic, readonly) NSUInteger sampleCount;
@property (nonatomic, readonly, copy) NSString *deviceName;

- (instancetype)initWithAverageMs:(double)averageMs
                            p95Ms:(double)p95Ms
                     sustainedFPS:(double)sustainedFPS
                  recommendedMode:(SGPerformanceMode)recommendedMode
                      sampleCount:(NSUInteger)sampleCount
                       deviceName:(NSString *)deviceName
                        timestamp:(NSTimeInterval)timestamp;
- (NSDictionary *)dictionaryRepresentation;
+ (instancetype)resultFromDictionary:(NSDictionary *)dict;
+ (instancetype)lastSavedResult;
- (void)save;
@end

SGPerformanceMode SGPortBenchmarkRecommendation(double averageMs, double p95Ms);
NSString *SGPortPerformanceModeName(SGPerformanceMode mode);

// Runs a real local offscreen Metal fragment benchmark on a background queue.
// Returns an NSProgress token that can be cancelled. Calls progress/completion on main.
NSProgress *SGPortRunBenchmark(NSUInteger frameCount,
                               void (^progress)(float fraction),
                               void (^completion)(SGPortBenchmarkResult *result, NSString *error));

@interface SGPortBenchmarkController : UIViewController
@property (nonatomic, copy) void (^onApply)(SGPerformanceMode mode);
@end
