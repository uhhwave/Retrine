// Bug-report screen recording trim UI and pure trim-range math helpers.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

extern const NSTimeInterval SGBugTrimMinDuration;
extern const NSTimeInterval SGBugTrimFullEpsilon;

typedef struct {
    NSTimeInterval start;
    NSTimeInterval end;
} SGBugTrimRange;

typedef NS_ENUM(NSInteger, SGBugTrimHandle) {
    SGBugTrimHandleNone = 0,
    SGBugTrimHandleLeading,
    SGBugTrimHandleTrailing,
    SGBugTrimHandlePlayhead,
};

SGBugTrimRange SGBugTrimClampRange(NSTimeInterval start, NSTimeInterval end, NSTimeInterval duration);
SGBugTrimRange SGBugTrimApplyDrag(SGBugTrimRange current,
                                  SGBugTrimHandle handle,
                                  NSTimeInterval targetTime,
                                  NSTimeInterval duration,
                                  BOOL * _Nullable hitLimit);
NSTimeInterval SGBugTrimClampPlayhead(NSTimeInterval time, SGBugTrimRange range);
BOOL SGBugTrimRangeIsFull(SGBugTrimRange range, NSTimeInterval duration);

CGFloat SGBugTrimXForTime(NSTimeInterval time, NSTimeInterval duration, CGFloat trackX, CGFloat trackWidth);
NSTimeInterval SGBugTrimTimeForX(CGFloat x, NSTimeInterval duration, CGFloat trackX, CGFloat trackWidth);
SGBugTrimHandle SGBugTrimHitTest(CGPoint point,
                                 SGBugTrimRange range,
                                 NSTimeInterval playhead,
                                 NSTimeInterval duration,
                                 CGRect trackRect);

NSString *SGBugTrimFormatTime(NSTimeInterval seconds);
NSString *SGBugTrimFormatElapsed(NSTimeInterval seconds);
void SGBugTrimLoadDurations(NSArray<NSURL *> *urls, void (^completion)(NSDictionary<NSURL *, NSNumber *> *durations));

void SGBugTrimExportInPlace(NSURL *sourceURL,
                            SGBugTrimRange range,
                            void (^completion)(BOOL didReplace, NSError * _Nullable error));

@interface SGBugTrimBar : UIControl
@property (nonatomic, strong, nullable) NSURL *assetURL;
@property (nonatomic, readonly) NSTimeInterval duration;
@property (nonatomic) NSTimeInterval startTime;
@property (nonatomic) NSTimeInterval endTime;
@property (nonatomic) NSTimeInterval playheadTime;
@property (nonatomic, readonly) SGBugTrimRange trimRange;
@property (nonatomic, readonly) SGBugTrimHandle activeHandle;
@property (nonatomic, copy, nullable) void (^onScrubStateChanged)(BOOL scrubbing, SGBugTrimHandle handle);

- (void)configureWithDuration:(NSTimeInterval)duration assetURL:(nullable NSURL *)assetURL;
- (void)setStartTime:(NSTimeInterval)startTime endTime:(NSTimeInterval)endTime;
- (void)resetRange;
@end

@interface SGBugTrimPage : UIViewController
@property (nonatomic, readonly) NSURL *recordingURL;
@property (nonatomic, readonly) SGBugTrimBar *trimBar;
@property (nonatomic, readonly) BOOL exporting;
@property (nonatomic, copy, nullable) void (^onComplete)(BOOL didTrim);

- (instancetype)initWithRecordingURL:(NSURL *)recordingURL;
+ (UINavigationController *)presentFrom:(UIViewController *)presenter
                           recordingURL:(NSURL *)recordingURL
                             onComplete:(nullable void (^)(BOOL didTrim))onComplete;
@end

NS_ASSUME_NONNULL_END
