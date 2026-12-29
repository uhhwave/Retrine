// Bug-report screen recording trim UI: pure range math, interactive filmstrip trim bar,
// AVPlayer preview modal sheet, and atomic in-place AVAssetExportSession trimming.
#import "SGBugTrimPage.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <math.h>
#import <sys/stat.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"

NS_ASSUME_NONNULL_BEGIN

const NSTimeInterval SGBugTrimMinDuration = 0.5;
const NSTimeInterval SGBugTrimFullEpsilon = 0.05;

static const CGFloat kTrimHandleWidth = 14.0;
static const CGFloat kTrimHandleHitRadius = 22.0;
static const CGFloat kTrimBorderThickness = 3.0;
static const CGFloat kTrimTrackVerticalInset = 6.0;
static const NSUInteger kTrimThumbnailCount = 8;
static const NSTimeInterval kTrimAccessibilityStep = 0.5;
static NSString *const kTrimErrorDomain = @"app.retrine.bugtrim";

// ---- pure trim-range helpers ---------------------------------------------------------------------------

SGBugTrimRange SGBugTrimClampRange(NSTimeInterval start, NSTimeInterval end, NSTimeInterval duration) {
    if (!isfinite(duration) || duration <= 0.0) {
        return (SGBugTrimRange){0.0, 0.0};
    }
    NSTimeInterval s = isfinite(start) ? start : 0.0;
    NSTimeInterval e = isfinite(end) ? end : duration;
    if (s < 0.0) s = 0.0;
    if (s > duration) s = duration;
    if (e < 0.0) e = 0.0;
    if (e > duration) e = duration;
    if (s > e) {
        NSTimeInterval tmp = s;
        s = e;
        e = tmp;
    }
    NSTimeInterval minLen = MIN(SGBugTrimMinDuration, duration);
    if (e - s < minLen) {
        e = s + minLen;
        if (e > duration) {
            e = duration;
            s = MAX(0.0, duration - minLen);
        }
    }
    return (SGBugTrimRange){s, e};
}

SGBugTrimRange SGBugTrimApplyDrag(SGBugTrimRange current,
                                  SGBugTrimHandle handle,
                                  NSTimeInterval targetTime,
                                  NSTimeInterval duration,
                                  BOOL * _Nullable hitLimit) {
    if (hitLimit) *hitLimit = NO;
    SGBugTrimRange range = SGBugTrimClampRange(current.start, current.end, duration);
    if (!isfinite(duration) || duration <= 0.0 || !isfinite(targetTime)) {
        return range;
    }
    NSTimeInterval minLen = MIN(SGBugTrimMinDuration, duration);
    BOOL limited = NO;
    if (handle == SGBugTrimHandleLeading) {
        NSTimeInterval maxStart = MAX(0.0, range.end - minLen);
        NSTimeInterval clamped = targetTime;
        if (clamped <= 0.0) {
            clamped = 0.0;
            limited = YES;
        } else if (clamped >= maxStart) {
            clamped = maxStart;
            limited = YES;
        }
        range.start = clamped;
    } else if (handle == SGBugTrimHandleTrailing) {
        NSTimeInterval minEnd = MIN(duration, range.start + minLen);
        NSTimeInterval clamped = targetTime;
        if (clamped >= duration) {
            clamped = duration;
            limited = YES;
        } else if (clamped <= minEnd) {
            clamped = minEnd;
            limited = YES;
        }
        range.end = clamped;
    }
    if (hitLimit) *hitLimit = limited;
    return range;
}

NSTimeInterval SGBugTrimClampPlayhead(NSTimeInterval time, SGBugTrimRange range) {
    if (!isfinite(time)) return range.start;
    if (time < range.start) return range.start;
    if (time > range.end) return range.end;
    return time;
}

BOOL SGBugTrimRangeIsFull(SGBugTrimRange range, NSTimeInterval duration) {
    if (!isfinite(duration) || duration <= 0.0) return YES;
    return range.start <= SGBugTrimFullEpsilon && (duration - range.end) <= SGBugTrimFullEpsilon;
}

CGFloat SGBugTrimXForTime(NSTimeInterval time, NSTimeInterval duration, CGFloat trackX, CGFloat trackWidth) {
    if (!isfinite(duration) || duration <= 0.0 || !isfinite(trackWidth) || trackWidth <= 0.0) {
        return trackX;
    }
    NSTimeInterval clamped = isfinite(time) ? MAX(0.0, MIN(duration, time)) : 0.0;
    return trackX + (CGFloat)(clamped / duration) * trackWidth;
}

NSTimeInterval SGBugTrimTimeForX(CGFloat x, NSTimeInterval duration, CGFloat trackX, CGFloat trackWidth) {
    if (!isfinite(duration) || duration <= 0.0 || !isfinite(trackWidth) || trackWidth <= 0.0 || !isfinite(x)) {
        return 0.0;
    }
    CGFloat ratio = (x - trackX) / trackWidth;
    if (ratio < 0.0) ratio = 0.0;
    if (ratio > 1.0) ratio = 1.0;
    return (NSTimeInterval)ratio * duration;
}

SGBugTrimHandle SGBugTrimHitTest(CGPoint point,
                                 SGBugTrimRange range,
                                 NSTimeInterval playhead,
                                 NSTimeInterval duration,
                                 CGRect trackRect) {
    (void)playhead;
    if (!isfinite(duration) || duration <= 0.0 || CGRectGetWidth(trackRect) <= 0.0) {
        return SGBugTrimHandleNone;
    }
    CGRect verticalBounds = CGRectInset(trackRect, -kTrimHandleHitRadius, -16.0);
    if (!CGRectContainsPoint(verticalBounds, point)) {
        return SGBugTrimHandleNone;
    }
    CGFloat trackX = CGRectGetMinX(trackRect);
    CGFloat trackW = CGRectGetWidth(trackRect);
    CGFloat startX = SGBugTrimXForTime(range.start, duration, trackX, trackW);
    CGFloat endX = SGBugTrimXForTime(range.end, duration, trackX, trackW);
    CGFloat dStart = fabs(point.x - startX);
    CGFloat dEnd = fabs(point.x - endX);
    BOOL hitStart = dStart <= kTrimHandleHitRadius;
    BOOL hitEnd = dEnd <= kTrimHandleHitRadius;
    if (hitStart && hitEnd) {
        if (dStart < dEnd) return SGBugTrimHandleLeading;
        if (dEnd < dStart) return SGBugTrimHandleTrailing;
        return point.x < (startX + endX) * 0.5 ? SGBugTrimHandleLeading : SGBugTrimHandleTrailing;
    }
    if (hitStart) return SGBugTrimHandleLeading;
    if (hitEnd) return SGBugTrimHandleTrailing;
    if (point.x >= startX - 4.0 && point.x <= endX + 4.0) {
        return SGBugTrimHandlePlayhead;
    }
    return SGBugTrimHandleNone;
}

NSString *SGBugTrimFormatTime(NSTimeInterval seconds) {
    if (!isfinite(seconds) || seconds < 0.0) seconds = 0.0;
    long long totalTenths = llround(seconds * 10.0);
    long long tenths = totalTenths % 10;
    long long totalSeconds = totalTenths / 10;
    long long mins = totalSeconds / 60;
    long long secs = totalSeconds % 60;
    return [NSString stringWithFormat:@"%lld:%02lld.%lld", mins, secs, tenths];
}

NSString *SGBugTrimFormatElapsed(NSTimeInterval seconds) {
    if (!isfinite(seconds) || seconds < 0.0) seconds = 0.0;
    long long totalSeconds = (long long)floor(seconds);
    long long mins = totalSeconds / 60;
    long long secs = totalSeconds % 60;
    return [NSString stringWithFormat:@"%lld:%02lld", mins, secs];
}

static dispatch_queue_t mediaQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("app.retrine.report.media", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static NSTimeInterval inspectVideo(NSURL *url) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @YES}];
    if (!asset.isPlayable) return 0.0;
    if ([asset tracksWithMediaType:AVMediaTypeVideo].count == 0) return 0.0;
    CMTime cmDuration = asset.duration;
    if (!CMTIME_IS_NUMERIC(cmDuration)) return 0.0;
    NSTimeInterval seconds = CMTimeGetSeconds(cmDuration);
    return (isfinite(seconds) && seconds > 0.0) ? seconds : 0.0;
}

static NSArray * _Nullable recordingIdentity(NSURL *url) {
    struct stat info;
    if (stat(url.fileSystemRepresentation, &info) != 0 || !S_ISREG(info.st_mode)) return nil;
    return @[url.path, @(info.st_dev), @(info.st_ino), @(info.st_mtimespec.tv_sec), @(info.st_mtimespec.tv_nsec), @(info.st_size)];
}

static NSNumber * _Nullable recordingDuration(NSURL *url) {
    static NSCache<NSArray *, NSNumber *> *cache;
    if (!cache) cache = [NSCache new];
    NSArray *identity = recordingIdentity(url);
    if (!identity) return nil;
    NSNumber *cached = [cache objectForKey:identity];
    if (cached) return cached;
    NSNumber *duration = @(inspectVideo(url));
    if (![identity isEqual:recordingIdentity(url)]) return nil;
    if (duration.doubleValue > 0) [cache setObject:duration forKey:identity];
    return duration;
}

void SGBugTrimLoadDurations(NSArray<NSURL *> *urls, void (^completion)(NSDictionary<NSURL *, NSNumber *> *durations)) {
    dispatch_async(mediaQueue(), ^{
        NSMutableDictionary *durations = [NSMutableDictionary dictionary];
        for (NSURL *url in urls) durations[url] = recordingDuration(url);
        NSDictionary *snapshot = [durations copy];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(snapshot); });
    });
}

// ---- atomic export -------------------------------------------------------------------------------------

static NSError *trimError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:kTrimErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

static void exportWithPreset(AVURLAsset *asset,
                             NSString *preset,
                             NSString * _Nullable fallbackPreset,
                             NSURL *sourceURL,
                             CMTimeRange timeRange,
                             void (^completion)(BOOL didReplace, NSError * _Nullable error)) {
    NSURL *folder = sourceURL.URLByDeletingLastPathComponent;
    NSURL *tempURL = [folder URLByAppendingPathComponent:
                      [NSString stringWithFormat:@"recording-trim-%@.mov", NSUUID.UUID.UUIDString]];
    [NSFileManager.defaultManager removeItemAtURL:tempURL error:nil];

    AVAssetExportSession *session = [AVAssetExportSession exportSessionWithAsset:asset presetName:preset];
    AVFileType outputType = nil;
    if (session) {
        NSArray<AVFileType> *supported = session.supportedFileTypes;
        if ([supported containsObject:AVFileTypeQuickTimeMovie]) outputType = AVFileTypeQuickTimeMovie;
        else if ([supported containsObject:AVFileTypeMPEG4]) outputType = AVFileTypeMPEG4;
        else outputType = supported.firstObject;
    }
    if (!session || !outputType) {
        if (fallbackPreset) {
            exportWithPreset(asset, fallbackPreset, nil, sourceURL, timeRange, completion);
            return;
        }
        NSError *err = trimError(2, SGL(@"settings.report.trim.error.export", @"Could not trim this recording."));
        dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err); });
        return;
    }

    session.outputURL = tempURL;
    session.outputFileType = outputType;
    session.timeRange = timeRange;
    session.shouldOptimizeForNetworkUse = YES;

    [session exportAsynchronouslyWithCompletionHandler:^{
        if (session.status == AVAssetExportSessionStatusCompleted) {
            NSError *replaceError = nil;
            BOOL replaced = [NSFileManager.defaultManager replaceItemAtURL:sourceURL
                                                             withItemAtURL:tempURL
                                                            backupItemName:nil
                                                                   options:0
                                                          resultingItemURL:nil
                                                                     error:&replaceError];
            if (!replaced) {
                [NSFileManager.defaultManager removeItemAtURL:tempURL error:nil];
                NSError *err = replaceError ?: trimError(3, SGL(@"settings.report.trim.error.save", @"Could not save the trimmed recording."));
                dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err); });
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{ completion(YES, nil); });
            return;
        }

        [NSFileManager.defaultManager removeItemAtURL:tempURL error:nil];
        if (session.status != AVAssetExportSessionStatusCancelled && fallbackPreset) {
            exportWithPreset(asset, fallbackPreset, nil, sourceURL, timeRange, completion);
            return;
        }
        NSError *err = session.error ?: trimError(2, SGL(@"settings.report.trim.error.export", @"Could not trim this recording."));
        dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err); });
    }];
}

static void exportRecording(NSURL *sourceURL,
                            SGBugTrimRange range,
                            void (^completion)(BOOL didReplace, NSError * _Nullable error)) {
    NSTimeInterval duration = sourceURL ? recordingDuration(sourceURL).doubleValue : 0;
    if (duration <= 0.0) {
        NSError *err = trimError(1, SGL(@"settings.report.trim.error.invalid", @"Could not read this recording."));
        dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err); });
        return;
    }
    SGBugTrimRange clamped = SGBugTrimClampRange(range.start, range.end, duration);
    if (SGBugTrimRangeIsFull(clamped, duration)) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, nil); });
        return;
    }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:sourceURL options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @YES}];
    CMTime start = CMTimeMakeWithSeconds(clamped.start, 600);
    CMTime length = CMTimeMakeWithSeconds(MAX(0.01, clamped.end - clamped.start), 600);
    CMTimeRange timeRange = CMTimeRangeMake(start, length);
    exportWithPreset(asset,
                     AVAssetExportPresetPassthrough,
                     AVAssetExportPresetHighestQuality,
                     sourceURL,
                     timeRange,
                     completion);
}

void SGBugTrimExportInPlace(NSURL *sourceURL, SGBugTrimRange range,
                           void (^completion)(BOOL didReplace, NSError * _Nullable error)) {
    if (!completion) return;
    dispatch_async(mediaQueue(), ^{ exportRecording(sourceURL, range, completion); });
}

// ---- VoiceOver adjustable element for trim handles -----------------------------------------------------

@interface SGBugTrimAccessibilityElement : UIAccessibilityElement
@property (nonatomic, weak, nullable) SGBugTrimBar *bar;
@property (nonatomic) SGBugTrimHandle handle;
@end

@implementation SGBugTrimAccessibilityElement

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitAdjustable;
}

- (nullable NSString *)accessibilityValue {
    SGBugTrimBar *bar = self.bar;
    if (!bar) return nil;
    switch (self.handle) {
        case SGBugTrimHandleLeading: return SGBugTrimFormatTime(bar.startTime);
        case SGBugTrimHandleTrailing: return SGBugTrimFormatTime(bar.endTime);
        case SGBugTrimHandlePlayhead: return SGBugTrimFormatTime(bar.playheadTime);
        default: return nil;
    }
}

- (void)adjustBy:(NSTimeInterval)delta {
    SGBugTrimBar *bar = self.bar;
    if (!bar || bar.duration <= 0.0) return;
    if (self.handle == SGBugTrimHandleLeading || self.handle == SGBugTrimHandleTrailing) {
        NSTimeInterval current = self.handle == SGBugTrimHandleLeading ? bar.startTime : bar.endTime;
        SGBugTrimRange updated = SGBugTrimApplyDrag(bar.trimRange, self.handle, current + delta, bar.duration, nil);
        [bar setStartTime:updated.start endTime:updated.end];
        bar.playheadTime = self.handle == SGBugTrimHandleLeading ? updated.start : updated.end;
    } else if (self.handle == SGBugTrimHandlePlayhead) {
        bar.playheadTime = SGBugTrimClampPlayhead(bar.playheadTime + delta, bar.trimRange);
    }
    [bar sendActionsForControlEvents:UIControlEventValueChanged];
}

- (void)accessibilityIncrement { [self adjustBy:kTrimAccessibilityStep]; }
- (void)accessibilityDecrement { [self adjustBy:-kTrimAccessibilityStep]; }

@end

// ---- SGBugTrimBar --------------------------------------------------------------------------------------

@implementation SGBugTrimBar {
    NSTimeInterval _duration;
    NSTimeInterval _startTime;
    NSTimeInterval _endTime;
    NSTimeInterval _playheadTime;
    SGBugTrimHandle _activeHandle;
    BOOL _wasAtLimit;

    UIView *_trackContainer;
    NSMutableArray<UIImageView *> *_thumbViews;
    UIView *_leadingDim;
    UIView *_trailingDim;
    UIView *_topBorder;
    UIView *_bottomBorder;
    UIView *_leadingHandle;
    UIView *_trailingHandle;
    UIView *_leadingGrip;
    UIView *_trailingGrip;
    UIView *_playheadLine;

    AVAssetImageGenerator *_imageGenerator;
    NSUInteger _thumbnailToken;
    UISelectionFeedbackGenerator *_haptic;
    NSArray<SGBugTrimAccessibilityElement *> *_a11yElements;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.clipsToBounds = NO;
    self.exclusiveTouch = YES;

    _trackContainer = [UIView new];
    _trackContainer.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1.0];
    _trackContainer.layer.cornerRadius = 8.0;
    _trackContainer.layer.borderWidth = 1.0;
    _trackContainer.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
    _trackContainer.clipsToBounds = YES;
    _trackContainer.userInteractionEnabled = NO;
    [self addSubview:_trackContainer];

    _thumbViews = [NSMutableArray arrayWithCapacity:kTrimThumbnailCount];
    for (NSUInteger i = 0; i < kTrimThumbnailCount; i++) {
        UIImageView *iv = [UIImageView new];
        iv.contentMode = UIViewContentModeScaleAspectFill;
        iv.clipsToBounds = YES;
        iv.backgroundColor = UIColor.clearColor;
        [_trackContainer addSubview:iv];
        [_thumbViews addObject:iv];
    }

    UIColor *dimColor = [UIColor colorWithWhite:0.0 alpha:0.62];
    _leadingDim = [UIView new];
    _leadingDim.backgroundColor = dimColor;
    _leadingDim.userInteractionEnabled = NO;
    [_trackContainer addSubview:_leadingDim];

    _trailingDim = [UIView new];
    _trailingDim.backgroundColor = dimColor;
    _trailingDim.userInteractionEnabled = NO;
    [_trackContainer addSubview:_trailingDim];

    UIColor *accent = SGGreen();
    _topBorder = [UIView new];
    _topBorder.backgroundColor = accent;
    _topBorder.userInteractionEnabled = NO;
    [self addSubview:_topBorder];

    _bottomBorder = [UIView new];
    _bottomBorder.backgroundColor = accent;
    _bottomBorder.userInteractionEnabled = NO;
    [self addSubview:_bottomBorder];

    _leadingHandle = [UIView new];
    _leadingHandle.backgroundColor = accent;
    _leadingHandle.layer.cornerRadius = 6.0;
    _leadingHandle.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner;
    _leadingHandle.userInteractionEnabled = NO;
    [self addSubview:_leadingHandle];

    _leadingGrip = [UIView new];
    _leadingGrip.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
    _leadingGrip.layer.cornerRadius = 1.5;
    [_leadingHandle addSubview:_leadingGrip];

    _trailingHandle = [UIView new];
    _trailingHandle.backgroundColor = accent;
    _trailingHandle.layer.cornerRadius = 6.0;
    _trailingHandle.layer.maskedCorners = kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner;
    _trailingHandle.userInteractionEnabled = NO;
    [self addSubview:_trailingHandle];

    _trailingGrip = [UIView new];
    _trailingGrip.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
    _trailingGrip.layer.cornerRadius = 1.5;
    [_trailingHandle addSubview:_trailingGrip];

    _playheadLine = [UIView new];
    _playheadLine.backgroundColor = UIColor.whiteColor;
    _playheadLine.layer.cornerRadius = 1.5;
    _playheadLine.layer.shadowColor = UIColor.blackColor.CGColor;
    _playheadLine.layer.shadowOpacity = 0.7;
    _playheadLine.layer.shadowRadius = 2.0;
    _playheadLine.layer.shadowOffset = CGSizeZero;
    _playheadLine.userInteractionEnabled = NO;
    [self addSubview:_playheadLine];

    _haptic = [UISelectionFeedbackGenerator new];

    SGBugTrimAccessibilityElement *leadA11y = [[SGBugTrimAccessibilityElement alloc] initWithAccessibilityContainer:self];
    leadA11y.bar = self;
    leadA11y.handle = SGBugTrimHandleLeading;
    leadA11y.accessibilityLabel = SGL(@"settings.report.trim.handle.start", @"Trim start");

    SGBugTrimAccessibilityElement *trailA11y = [[SGBugTrimAccessibilityElement alloc] initWithAccessibilityContainer:self];
    trailA11y.bar = self;
    trailA11y.handle = SGBugTrimHandleTrailing;
    trailA11y.accessibilityLabel = SGL(@"settings.report.trim.handle.end", @"Trim end");

    SGBugTrimAccessibilityElement *playA11y = [[SGBugTrimAccessibilityElement alloc] initWithAccessibilityContainer:self];
    playA11y.bar = self;
    playA11y.handle = SGBugTrimHandlePlayhead;
    playA11y.accessibilityLabel = SGL(@"settings.report.trim.playhead", @"Playhead");

    _a11yElements = @[leadA11y, playA11y, trailA11y];
    self.isAccessibilityElement = NO;
    self.accessibilityElements = _a11yElements;
    return self;
}

- (void)dealloc {
    [_imageGenerator cancelAllCGImageGeneration];
    _imageGenerator = nil;
}

- (SGBugTrimRange)trimRange {
    return (SGBugTrimRange){_startTime, _endTime};
}

- (CGRect)trackRect {
    CGFloat w = MAX(0.0, CGRectGetWidth(self.bounds) - kTrimHandleWidth * 2.0);
    CGFloat h = MAX(0.0, CGRectGetHeight(self.bounds) - kTrimTrackVerticalInset * 2.0);
    return CGRectMake(kTrimHandleWidth, kTrimTrackVerticalInset, w, h);
}

- (void)configureWithDuration:(NSTimeInterval)duration assetURL:(nullable NSURL *)assetURL {
    [_imageGenerator cancelAllCGImageGeneration];
    _imageGenerator = nil;
    _thumbnailToken++;

    _assetURL = assetURL;
    _duration = (isfinite(duration) && duration > 0.0) ? duration : 0.0;
    _startTime = 0.0;
    _endTime = _duration;
    _playheadTime = 0.0;
    _activeHandle = SGBugTrimHandleNone;

    for (UIImageView *iv in _thumbViews) {
        iv.image = nil;
    }
    [self setNeedsLayout];
    if (assetURL && _duration > 0.0) {
        [self loadThumbnailsForAssetURL:assetURL duration:_duration token:_thumbnailToken];
    }
}

- (void)setStartTime:(NSTimeInterval)startTime {
    [self setStartTime:startTime endTime:_endTime];
}

- (void)setEndTime:(NSTimeInterval)endTime {
    [self setStartTime:_startTime endTime:endTime];
}

- (void)setStartTime:(NSTimeInterval)startTime endTime:(NSTimeInterval)endTime {
    SGBugTrimRange clamped = SGBugTrimClampRange(startTime, endTime, _duration);
    _startTime = clamped.start;
    _endTime = clamped.end;
    _playheadTime = SGBugTrimClampPlayhead(_playheadTime, clamped);
    [self setNeedsLayout];
}

- (void)setPlayheadTime:(NSTimeInterval)playheadTime {
    _playheadTime = SGBugTrimClampPlayhead(playheadTime, self.trimRange);
    [self setNeedsLayout];
}

- (void)resetRange {
    [self setStartTime:0.0 endTime:_duration];
    _playheadTime = _startTime;
    [self setNeedsLayout];
}

- (void)loadThumbnailsForAssetURL:(NSURL *)url duration:(NSTimeInterval)duration token:(NSUInteger)token {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
    generator.appliesPreferredTrackTransform = YES;
    generator.maximumSize = CGSizeMake(140.0, 140.0);
    generator.requestedTimeToleranceBefore = CMTimeMakeWithSeconds(0.2, 600);
    generator.requestedTimeToleranceAfter = CMTimeMakeWithSeconds(0.2, 600);
    _imageGenerator = generator;

    NSMutableArray<NSValue *> *times = [NSMutableArray arrayWithCapacity:kTrimThumbnailCount];
    for (NSUInteger i = 0; i < kTrimThumbnailCount; i++) {
        NSTimeInterval fraction = (kTrimThumbnailCount > 1) ? ((NSTimeInterval)i + 0.5) / (NSTimeInterval)kTrimThumbnailCount : 0.0;
        CMTime t = CMTimeMakeWithSeconds(duration * fraction, 600);
        [times addObject:[NSValue valueWithCMTime:t]];
    }

    __weak typeof(self) weakSelf = self;
    __block NSUInteger index = 0;
    [generator generateCGImagesAsynchronouslyForTimes:times
                                    completionHandler:^(CMTime requestedTime,
                                                        CGImageRef _Nullable image,
                                                        CMTime actualTime,
                                                        AVAssetImageGeneratorResult result,
                                                        NSError * _Nullable error) {
        (void)requestedTime;
        (void)actualTime;
        (void)error;
        NSUInteger slot = index++;
        if (result != AVAssetImageGeneratorSucceeded || !image) return;
        UIImage *uiImage = [UIImage imageWithCGImage:image];
        dispatch_async(dispatch_get_main_queue(), ^{
            SGBugTrimBar *strongSelf = weakSelf;
            if (!strongSelf || strongSelf->_thumbnailToken != token) return;
            if (slot < strongSelf->_thumbViews.count) {
                strongSelf->_thumbViews[slot].image = uiImage;
            }
        });
    }];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect track = [self trackRect];
    _trackContainer.frame = track;

    CGFloat trackW = CGRectGetWidth(track);
    CGFloat trackH = CGRectGetHeight(track);
    if (kTrimThumbnailCount > 0 && trackW > 0.0) {
        CGFloat slotW = trackW / (CGFloat)kTrimThumbnailCount;
        for (NSUInteger i = 0; i < _thumbViews.count; i++) {
            _thumbViews[i].frame = CGRectMake(slotW * (CGFloat)i, 0.0, ceil(slotW) + 0.5, trackH);
        }
    }

    CGFloat startX = SGBugTrimXForTime(_startTime, _duration, CGRectGetMinX(track), trackW);
    CGFloat endX = SGBugTrimXForTime(_endTime, _duration, CGRectGetMinX(track), trackW);
    CGFloat playX = SGBugTrimXForTime(_playheadTime, _duration, CGRectGetMinX(track), trackW);

    _leadingDim.frame = CGRectMake(0.0, 0.0, MAX(0.0, startX - CGRectGetMinX(track)), trackH);
    _trailingDim.frame = CGRectMake(MAX(0.0, endX - CGRectGetMinX(track)),
                                    0.0,
                                    MAX(0.0, CGRectGetMaxX(track) - endX),
                                    trackH);

    CGFloat selW = MAX(0.0, endX - startX);
    _topBorder.frame = CGRectMake(startX, CGRectGetMinY(track), selW, kTrimBorderThickness);
    _bottomBorder.frame = CGRectMake(startX, CGRectGetMaxY(track) - kTrimBorderThickness, selW, kTrimBorderThickness);

    _leadingHandle.frame = CGRectMake(startX - kTrimHandleWidth, CGRectGetMinY(track), kTrimHandleWidth, trackH);
    _trailingHandle.frame = CGRectMake(endX, CGRectGetMinY(track), kTrimHandleWidth, trackH);

    CGFloat gripH = MIN(20.0, MAX(8.0, trackH * 0.42));
    _leadingGrip.frame = CGRectMake((kTrimHandleWidth - 3.0) * 0.5, (trackH - gripH) * 0.5, 3.0, gripH);
    _trailingGrip.frame = CGRectMake((kTrimHandleWidth - 3.0) * 0.5, (trackH - gripH) * 0.5, 3.0, gripH);

    _playheadLine.frame = CGRectMake(playX - 1.5, CGRectGetMinY(track) - 3.0, 3.0, trackH + 6.0);

    if (_a11yElements.count == 3) {
        _a11yElements[0].accessibilityFrameInContainerSpace = CGRectInset(_leadingHandle.frame, -15.0, -6.0);
        _a11yElements[1].accessibilityFrameInContainerSpace = CGRectInset(_playheadLine.frame, -18.0, -6.0);
        _a11yElements[2].accessibilityFrameInContainerSpace = CGRectInset(_trailingHandle.frame, -15.0, -6.0);
    }
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(nullable UIEvent *)event {
    CGPoint pt = [touch locationInView:self];
    CGRect track = [self trackRect];
    SGBugTrimHandle handle = SGBugTrimHitTest(pt, self.trimRange, _playheadTime, _duration, track);
    if (handle == SGBugTrimHandleNone) return NO;
    _activeHandle = handle;
    _wasAtLimit = NO;
    [_haptic prepare];
    if (self.onScrubStateChanged) self.onScrubStateChanged(YES, handle);
    [self applyTouchAtPoint:pt];
    return YES;
}

- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(nullable UIEvent *)event {
    if (_activeHandle == SGBugTrimHandleNone) return NO;
    [self applyTouchAtPoint:[touch locationInView:self]];
    return YES;
}

- (void)endTrackingWithTouch:(nullable UITouch *)touch withEvent:(nullable UIEvent *)event {
    SGBugTrimHandle finished = _activeHandle;
    _activeHandle = SGBugTrimHandleNone;
    _wasAtLimit = NO;
    if (finished != SGBugTrimHandleNone && self.onScrubStateChanged) {
        self.onScrubStateChanged(NO, finished);
    }
}

- (void)cancelTrackingWithEvent:(nullable UIEvent *)event {
    SGBugTrimHandle finished = _activeHandle;
    _activeHandle = SGBugTrimHandleNone;
    _wasAtLimit = NO;
    if (finished != SGBugTrimHandleNone && self.onScrubStateChanged) {
        self.onScrubStateChanged(NO, finished);
    }
}

- (void)applyTouchAtPoint:(CGPoint)point {
    CGRect track = [self trackRect];
    NSTimeInterval target = SGBugTrimTimeForX(point.x, _duration, CGRectGetMinX(track), CGRectGetWidth(track));
    if (_activeHandle == SGBugTrimHandleLeading || _activeHandle == SGBugTrimHandleTrailing) {
        BOOL hitLimit = NO;
        SGBugTrimRange updated = SGBugTrimApplyDrag(self.trimRange, _activeHandle, target, _duration, &hitLimit);
        if (hitLimit && !_wasAtLimit) {
            [_haptic selectionChanged];
            [_haptic prepare];
        }
        _wasAtLimit = hitLimit;
        _startTime = updated.start;
        _endTime = updated.end;
        _playheadTime = _activeHandle == SGBugTrimHandleLeading ? updated.start : updated.end;
    } else if (_activeHandle == SGBugTrimHandlePlayhead) {
        _playheadTime = SGBugTrimClampPlayhead(target, self.trimRange);
    }
    [self setNeedsLayout];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

@end

// ---- SGBugTrimPage -------------------------------------------------------------------------------------

@implementation SGBugTrimPage {
    NSURL *_recordingURL;
    SGBugTrimBar *_trimBar;
    BOOL _exporting;

    UIView *_videoContainer;
    AVPlayer *_player;
    AVPlayerLayer *_playerLayer;
    id _timeObserver;
    id _endObserver;
    BOOL _isPlaying;
    BOOL _resumeAfterScrub;
    NSUInteger _loadToken;

    UIButton *_playButton;
    UILabel *_durationBadge;
    UIButton *_resetButton;
    UILabel *_startLabel;
    UILabel *_endLabel;
    UIBarButtonItem *_cancelItem;
    UIBarButtonItem *_saveItem;
    UIActivityIndicatorView *_spinner;
}

- (instancetype)initWithRecordingURL:(NSURL *)recordingURL {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _recordingURL = recordingURL;
    _trimBar = [SGBugTrimBar new];
    self.title = SGL(@"settings.report.trim.title", @"Trim recording");
    return self;
}

+ (UINavigationController *)presentFrom:(UIViewController *)presenter
                           recordingURL:(NSURL *)recordingURL
                             onComplete:(nullable void (^)(BOOL didTrim))onComplete {
    SGBugTrimPage *page = [[SGBugTrimPage alloc] initWithRecordingURL:recordingURL];
    page.onComplete = onComplete;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(nav);
    [presenter presentViewController:nav animated:YES completion:nil];
    return nav;
}

- (void)dealloc {
    [self teardownPlayer];
}

- (void)teardownPlayer {
    _loadToken++;
    [_player pause];
    if (_timeObserver && _player) {
        [_player removeTimeObserver:_timeObserver];
        _timeObserver = nil;
    }
    if (_endObserver) {
        [NSNotificationCenter.defaultCenter removeObserver:_endObserver];
        _endObserver = nil;
    }
    _playerLayer.player = nil;
    _player = nil;
    _isPlaying = NO;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;

    _cancelItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"common.cancel", @"Cancel")
                                                   style:UIBarButtonItemStylePlain
                                                  target:self
                                                  action:@selector(cancelTapped)];
    _saveItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"settings.report.trim.save", @"Save")
                                                 style:UIBarButtonItemStyleDone
                                                target:self
                                                action:@selector(saveTapped)];
    _saveItem.tintColor = SGGreen();
    self.navigationItem.leftBarButtonItem = _cancelItem;
    self.navigationItem.rightBarButtonItem = _saveItem;

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.color = UIColor.whiteColor;

    _videoContainer = [UIView new];
    _videoContainer.translatesAutoresizingMaskIntoConstraints = NO;
    _videoContainer.backgroundColor = [UIColor colorWithWhite:0.08 alpha:1.0];
    _videoContainer.layer.cornerRadius = 14.0;
    _videoContainer.layer.borderWidth = 1.0;
    _videoContainer.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
    _videoContainer.clipsToBounds = YES;
    [self.view addSubview:_videoContainer];

    _playerLayer = [AVPlayerLayer layer];
    _playerLayer.videoGravity = AVLayerVideoGravityResizeAspect;
    [_videoContainer.layer addSublayer:_playerLayer];

    _playButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _playButton.translatesAutoresizingMaskIntoConstraints = NO;
    _playButton.tintColor = UIColor.whiteColor;
    _playButton.backgroundColor = [UIColor colorWithWhite:0.16 alpha:1.0];
    _playButton.layer.cornerRadius = 22.0;
    [_playButton addTarget:self action:@selector(togglePlay) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_playButton];

    _durationBadge = [UILabel new];
    _durationBadge.translatesAutoresizingMaskIntoConstraints = NO;
    _durationBadge.font = [UIFont monospacedDigitSystemFontOfSize:13.0 weight:UIFontWeightSemibold];
    _durationBadge.textColor = SGPagePrimary();
    _durationBadge.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:_durationBadge];

    _resetButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _resetButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_resetButton setTitle:SGL(@"settings.report.trim.reset", @"Reset") forState:UIControlStateNormal];
    _resetButton.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    [_resetButton setTitleColor:SGGreen() forState:UIControlStateNormal];
    [_resetButton setTitleColor:SGGrey() forState:UIControlStateDisabled];
    [_resetButton addTarget:self action:@selector(resetTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_resetButton];

    _trimBar.translatesAutoresizingMaskIntoConstraints = NO;
    [_trimBar addTarget:self action:@selector(trimBarChanged) forControlEvents:UIControlEventValueChanged];
    __weak typeof(self) weakSelf = self;
    _trimBar.onScrubStateChanged = ^(BOOL scrubbing, SGBugTrimHandle handle) {
        (void)handle;
        [weakSelf handleScrubStateChanged:scrubbing];
    };
    [self.view addSubview:_trimBar];

    _startLabel = [UILabel new];
    _startLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _startLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.0 weight:UIFontWeightMedium];
    _startLabel.textColor = SGGrey();
    [self.view addSubview:_startLabel];

    _endLabel = [UILabel new];
    _endLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _endLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.0 weight:UIFontWeightMedium];
    _endLabel.textColor = SGGrey();
    _endLabel.textAlignment = NSTextAlignmentRight;
    [self.view addSubview:_endLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_videoContainer.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16.0],
        [_videoContainer.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16.0],
        [_videoContainer.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16.0],

        [_playButton.topAnchor constraintEqualToAnchor:_videoContainer.bottomAnchor constant:16.0],
        [_playButton.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16.0],
        [_playButton.widthAnchor constraintEqualToConstant:44.0],
        [_playButton.heightAnchor constraintEqualToConstant:44.0],

        [_resetButton.centerYAnchor constraintEqualToAnchor:_playButton.centerYAnchor],
        [_resetButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16.0],
        [_resetButton.heightAnchor constraintGreaterThanOrEqualToConstant:44.0],

        [_durationBadge.centerYAnchor constraintEqualToAnchor:_playButton.centerYAnchor],
        [_durationBadge.leadingAnchor constraintGreaterThanOrEqualToAnchor:_playButton.trailingAnchor constant:8.0],
        [_durationBadge.trailingAnchor constraintLessThanOrEqualToAnchor:_resetButton.leadingAnchor constant:-8.0],
        [_durationBadge.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],

        [_trimBar.topAnchor constraintEqualToAnchor:_playButton.bottomAnchor constant:14.0],
        [_trimBar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16.0],
        [_trimBar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16.0],
        [_trimBar.heightAnchor constraintEqualToConstant:64.0],

        [_startLabel.topAnchor constraintEqualToAnchor:_trimBar.bottomAnchor constant:6.0],
        [_startLabel.leadingAnchor constraintEqualToAnchor:_trimBar.leadingAnchor constant:kTrimHandleWidth],
        [_startLabel.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-16.0],

        [_endLabel.centerYAnchor constraintEqualToAnchor:_startLabel.centerYAnchor],
        [_endLabel.trailingAnchor constraintEqualToAnchor:_trimBar.trailingAnchor constant:-kTrimHandleWidth],
    ]];

    [self loadRecording];
    [self updatePlayButtonIcon];
    [self updateRangeLabels];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _playerLayer.frame = _videoContainer.bounds;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        [self teardownPlayer];
    } else {
        [_player pause];
        _isPlaying = NO;
        [self updatePlayButtonIcon];
    }
}

- (void)loadRecording {
    [self teardownPlayer];
    _playButton.enabled = NO;
    _saveItem.enabled = NO;
    NSUInteger token = _loadToken;
    NSURL *url = _recordingURL;
    __weak typeof(self) weakSelf = self;
    SGBugTrimLoadDurations(@[url], ^(NSDictionary<NSURL *, NSNumber *> *durations) {
        SGBugTrimPage *page = weakSelf;
        if (!page || page->_loadToken != token) return;
        [page configurePlayer:durations[url].doubleValue];
    });
}

- (void)configurePlayer:(NSTimeInterval)duration {
    [_trimBar configureWithDuration:duration assetURL:_recordingURL];
    if (duration <= 0.0) {
        _durationBadge.text = SGL(@"settings.report.trim.error.invalid", @"Could not read this recording.");
        return;
    }
    _playButton.enabled = YES;
    _saveItem.enabled = YES;
    [self updateRangeLabels];

    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:_recordingURL];
    _player = [AVPlayer playerWithPlayerItem:item];
    _player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
    _playerLayer.player = _player;

    __weak typeof(self) weakSelf = self;
    _timeObserver = [_player addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(1.0 / 30.0, NSEC_PER_SEC)
                                                          queue:dispatch_get_main_queue()
                                                     usingBlock:^(CMTime time) {
        [weakSelf playerTimeDidAdvance:time];
    }];
    _endObserver = [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
                                                                   object:item
                                                                    queue:NSOperationQueue.mainQueue
                                                               usingBlock:^(NSNotification *note) {
        (void)note;
        [weakSelf loopPlaybackToStart];
    }];
}

- (void)playerTimeDidAdvance:(CMTime)time {
    if (!CMTIME_IS_NUMERIC(time) || _trimBar.activeHandle != SGBugTrimHandleNone) return;
    NSTimeInterval seconds = CMTimeGetSeconds(time);
    if (!isfinite(seconds)) return;
    if (seconds >= _trimBar.endTime - 0.03) {
        [self loopPlaybackToStart];
        return;
    }
    _trimBar.playheadTime = seconds;
}

- (void)loopPlaybackToStart {
    CMTime start = CMTimeMakeWithSeconds(_trimBar.startTime, 600);
    _trimBar.playheadTime = _trimBar.startTime;
    [_player seekToTime:start toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
    if (_isPlaying) {
        [_player play];
    }
}

- (void)updatePlayButtonIcon {
    NSString *symbol = _isPlaying ? @"pause.fill" : @"play.fill";
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:17.0 weight:UIImageSymbolWeightSemibold];
    [_playButton setImage:[UIImage systemImageNamed:symbol withConfiguration:cfg] forState:UIControlStateNormal];
    _playButton.accessibilityLabel = _isPlaying
        ? SGL(@"settings.report.trim.pause", @"Pause")
        : SGL(@"settings.report.trim.play", @"Play");
}

- (void)updateRangeLabels {
    NSTimeInterval selected = MAX(0.0, _trimBar.endTime - _trimBar.startTime);
    NSString *selectedStr = SGBugTrimFormatTime(selected);
    NSString *totalStr = SGBugTrimFormatTime(_trimBar.duration);
    _durationBadge.text = [NSString stringWithFormat:SGL(@"settings.report.trim.duration_format", @"Trimmed: %@ / %@"),
                           selectedStr, totalStr];
    _startLabel.text = SGBugTrimFormatTime(_trimBar.startTime);
    _endLabel.text = SGBugTrimFormatTime(_trimBar.endTime);
    _resetButton.enabled = !_exporting && !SGBugTrimRangeIsFull(_trimBar.trimRange, _trimBar.duration);
}

- (void)togglePlay {
    if (_exporting || !_player) return;
    if (_isPlaying) {
        [_player pause];
        _isPlaying = NO;
    } else {
        if (_trimBar.playheadTime >= _trimBar.endTime - 0.05 || _trimBar.playheadTime < _trimBar.startTime) {
            CMTime start = CMTimeMakeWithSeconds(_trimBar.startTime, 600);
            _trimBar.playheadTime = _trimBar.startTime;
            [_player seekToTime:start toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
        }
        [_player play];
        _isPlaying = YES;
    }
    [self updatePlayButtonIcon];
}

- (void)handleScrubStateChanged:(BOOL)scrubbing {
    if (scrubbing) {
        _resumeAfterScrub = _isPlaying;
        if (_isPlaying) {
            [_player pause];
            _isPlaying = NO;
            [self updatePlayButtonIcon];
        }
    } else if (_resumeAfterScrub) {
        _resumeAfterScrub = NO;
        [_player play];
        _isPlaying = YES;
        [self updatePlayButtonIcon];
    }
}

- (void)trimBarChanged {
    [self updateRangeLabels];
    if (_player) {
        CMTime target = CMTimeMakeWithSeconds(_trimBar.playheadTime, 600);
        [_player seekToTime:target toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
    }
}

- (void)resetTapped {
    if (_exporting) return;
    [_trimBar resetRange];
    [self trimBarChanged];
}

- (void)setExportingState:(BOOL)exporting {
    _exporting = exporting;
    _cancelItem.enabled = !exporting;
    _playButton.enabled = !exporting;
    _trimBar.userInteractionEnabled = !exporting;
    _resetButton.enabled = !exporting && !SGBugTrimRangeIsFull(_trimBar.trimRange, _trimBar.duration);
    if (exporting) {
        [_spinner startAnimating];
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:_spinner];
    } else {
        [_spinner stopAnimating];
        self.navigationItem.rightBarButtonItem = _saveItem;
    }
}

- (void)cancelTapped {
    if (_exporting) return;
    [self teardownPlayer];
    void (^done)(BOOL) = self.onComplete;
    self.onComplete = nil;
    [self dismissViewControllerAnimated:YES completion:^{
        if (done) done(NO);
    }];
}

- (void)saveTapped {
    if (_exporting) return;
    [_player pause];
    _isPlaying = NO;
    [self updatePlayButtonIcon];

    SGBugTrimRange range = _trimBar.trimRange;
    if (SGBugTrimRangeIsFull(range, _trimBar.duration)) {
        [self teardownPlayer];
        void (^done)(BOOL) = self.onComplete;
        self.onComplete = nil;
        [self dismissViewControllerAnimated:YES completion:^{
            if (done) done(NO);
        }];
        return;
    }

    [self setExportingState:YES];
    __weak typeof(self) weakSelf = self;
    SGBugTrimExportInPlace(_recordingURL, range, ^(BOOL didReplace, NSError * _Nullable error) {
        SGBugTrimPage *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf setExportingState:NO];
        if (error) {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.report.trim.error.title", @"Could not trim recording")
                                                                           message:error.localizedDescription
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.report.action.ok", @"OK")
                                                      style:UIAlertActionStyleCancel
                                                    handler:nil]];
            SGPresentDark(alert);
            [strongSelf presentViewController:alert animated:YES completion:nil];
            return;
        }
        [strongSelf teardownPlayer];
        void (^done)(BOOL) = strongSelf.onComplete;
        strongSelf.onComplete = nil;
        [strongSelf dismissViewControllerAnimated:YES completion:^{
            if (done) done(didReplace);
        }];
    });
}

@end

NS_ASSUME_NONNULL_END
