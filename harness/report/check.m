#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <ReplayKit/ReplayKit.h>
#import <math.h>
#import "../harness-fail.h"
typedef void (^Completion)(NSError *);

@interface Recorder : NSObject
@property(nonatomic, weak) id<RPScreenRecorderDelegate> delegate;
@property(nonatomic) BOOL isRecording, microphoneEnabled, unavailable;
@property(nonatomic, copy) Completion start, stop;
@property(nonatomic, strong) NSURL *output;
@property(nonatomic) NSUInteger stops;
@end

static Recorder *fake;
@implementation Recorder
- (BOOL)isAvailable { return !self.unavailable; }
- (void)startRecordingWithHandler:(Completion)handler { self.start = handler; }
- (void)stopRecordingWithOutputURL:(NSURL *)url completionHandler:(Completion)handler {
    self.stops++;
    self.output = url;
    self.stop = handler;
}
- (void)finish {
    HARNESS_CHECK(self.stops == 1 && self.stop);
    HARNESS_CHECK([@"movie" writeToURL:self.output atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    self.isRecording = NO;
    self.stop(nil);
}
@end

@implementation RPScreenRecorder (ReportCheck)
+ (RPScreenRecorder *)testRecorder { return (RPScreenRecorder *)fake; }
@end

@interface Sheet : UIViewController
@property(nonatomic, copy) NSArray *items;
@property(nonatomic, copy) UIActivityViewControllerCompletionWithItemsHandler completionWithItemsHandler;
@end
@implementation Sheet
- (instancetype)initWithActivityItems:(NSArray *)items applicationActivities:(NSArray *)activities {
    if ((self = [super init])) _items = items;
    return self;
}
@end

static BOOL checkingSnapshots;
static BOOL expectCacheHit;
@implementation NSJSONSerialization (ReportCheck)
+ (id)reportJSON:(NSData *)data options:(NSJSONReadingOptions)options error:(NSError **)error {
    HARNESS_CHECK(!NSThread.isMainThread || !checkingSnapshots);
    return [self JSONObjectWithData:data options:options error:error];
}
@end

@implementation NSFileManager (ReportCheck)
- (NSArray *)reportFolders:(NSURL *)url includingPropertiesForKeys:(NSArray *)keys
                   options:(NSDirectoryEnumerationOptions)options error:(NSError **)error {
    HARNESS_CHECK(!NSThread.isMainThread || !checkingSnapshots);
    return [self contentsOfDirectoryAtURL:url includingPropertiesForKeys:keys options:options error:error];
}
@end

@implementation AVURLAsset (ReportCheck)
+ (instancetype)reportAsset:(NSURL *)url options:(NSDictionary *)options {
    if (options[AVURLAssetPreferPreciseDurationAndTimingKey]) {
        HARNESS_CHECK(!NSThread.isMainThread && !expectCacheHit);
    }
    return [self URLAssetWithURL:url options:options];
}
@end

#define URLAssetWithURL reportAsset
#import "App/About/SGBugTrimPage.m"
#undef URLAssetWithURL
#define contentsOfDirectoryAtURL reportFolders
#define JSONObjectWithData reportJSON
#define sharedRecorder testRecorder
#define UIActivityViewController Sheet
#import "App/About/Report.m"
#undef UIActivityViewController
#undef sharedRecorder
#undef JSONObjectWithData
#undef contentsOfDirectoryAtURL

static void afterStorage(dispatch_block_t done) {
    dispatch_async(reportQueue(), ^{ dispatch_async(dispatch_get_main_queue(), done); });
}

static void afterCallbackStorage(dispatch_block_t done) {
    dispatch_async(dispatch_get_main_queue(), ^{ afterStorage(done); });
}

static void afterMedia(dispatch_block_t done) {
    dispatch_async(mediaQueue(), ^{ dispatch_async(dispatch_get_main_queue(), done); });
}

@implementation SGPage
@end
id<SGPageTheme> SGPageColors;
NSURL *SGDataRoot(NSSearchPathDirectory dir) {
    return [NSURL fileURLWithPath:NSProcessInfo.processInfo.environment[@"TMPDIR"] isDirectory:YES];
}
NSString *SGL(NSString *key, NSString *english) { return english; }
UIColor *SGGrey(void) { return UIColor.grayColor; }
UIColor *SGGreen(void) { return UIColor.greenColor; }
UIColor *SGRed(void) { return UIColor.redColor; }
UIColor *SGCardBackground(void) { return UIColor.blackColor; }
UIFont *SGTitleFont(void) { return [UIFont preferredFontForTextStyle:UIFontTextStyleBody]; }
UIImageView *SGChevronView(void) { return nil; }
void SGInsetForBars(UITableView *table) {}
void SGFillCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbol) {
    cell.accessibilityValue = subtitle;
}
UITableViewCell *SGDequeueCell(UITableView *table, NSString *identifier) { return [UITableViewCell new]; }
UIViewController *SGTopController(void) { return nil; }
static UIAlertController *lastAlert;
void SGPresentDark(UIViewController *controller) {
    if ([controller isKindOfClass:UIAlertController.class]) lastAlert = (UIAlertController *)controller;
}
BOOL SGDiagnosticsCanPresentFrom(UIViewController *page) { return YES; }
static Completion exported;
void SGExportDiagnosticsToURL(NSURL *url, Completion completion) { exported = completion; }

@interface Page : SGReportPage
@property(nonatomic, strong) Sheet *sheet;
@end
@implementation Page
- (BOOL)isMovingFromParentViewController { return YES; }
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    HARNESS_CHECK([controller isKindOfClass:Sheet.class]);
    self.sheet = (Sheet *)controller;
}
- (UITextView *)editor {
    [self textCell];
    return [self valueForKey:@"text"];
}
@end

@interface Presenter : UIViewController
@property(nonatomic) BOOL dismissed;
@end
@implementation Presenter
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(dispatch_block_t)completion {
    self.dismissed = YES;
}
@end

@interface ReportNav : UINavigationController
@property(nonatomic, strong) Presenter *presenter;
@end
@implementation ReportNav
- (UIViewController *)presentingViewController { return self.presenter; }
@end


static void trimRangeMath(void);
static void trimBarAndPageState(void);
static void trimExportAndRecordings(void);

static NSURL *writeSampleMovie(NSURL *url, NSUInteger frameCount, int32_t fps) {
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    NSError *err = nil;
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeQuickTimeMovie error:&err];
    HARNESS_CHECK(writer && !err);
    NSDictionary *settings = @{
        AVVideoCodecKey: AVVideoCodecTypeH264,
        AVVideoWidthKey: @64,
        AVVideoHeightKey: @64,
    };
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:settings];
    input.expectsMediaDataInRealTime = NO;
    NSDictionary *attrs = @{
        (NSString *)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
        (NSString *)kCVPixelBufferWidthKey: @64,
        (NSString *)kCVPixelBufferHeightKey: @64,
    };
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:attrs];
    HARNESS_CHECK([writer canAddInput:input]);
    [writer addInput:input];
    HARNESS_CHECK([writer startWriting]);
    [writer startSessionAtSourceTime:kCMTimeZero];

    for (NSUInteger i = 0; i < frameCount; i++) {
        while (!input.isReadyForMoreMediaData) {
            [NSThread sleepForTimeInterval:0.002];
        }
        CVPixelBufferRef pb = NULL;
        CVReturn status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, adaptor.pixelBufferPool, &pb);
        HARNESS_CHECK(status == kCVReturnSuccess && pb != NULL);
        CVPixelBufferLockBaseAddress(pb, 0);
        memset(CVPixelBufferGetBaseAddress(pb), (int)(i * 7 % 255), CVPixelBufferGetDataSize(pb));
        CVPixelBufferUnlockBaseAddress(pb, 0);
        CMTime pts = CMTimeMake((int64_t)i, fps);
        HARNESS_CHECK([adaptor appendPixelBuffer:pb withPresentationTime:pts]);
        CVPixelBufferRelease(pb);
    }
    [input markAsFinished];
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(sem); }];
    HARNESS_CHECK(dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0);
    HARNESS_CHECK(writer.status == AVAssetWriterStatusCompleted);
    return url;
}

static void trimRangeMath(void) {
    // Zero, negative, NaN durations.
    SGBugTrimRange z = SGBugTrimClampRange(1.0, 2.0, 0.0);
    HARNESS_CHECK(z.start == 0.0 && z.end == 0.0);
    SGBugTrimRange neg = SGBugTrimClampRange(-2.0, 5.0, -3.0);
    HARNESS_CHECK(neg.start == 0.0 && neg.end == 0.0);
    SGBugTrimRange nanDur = SGBugTrimClampRange(0.0, 1.0, NAN);
    HARNESS_CHECK(nanDur.start == 0.0 && nanDur.end == 0.0);

    // Short duration (< 0.5s) spans full clip.
    SGBugTrimRange shortClip = SGBugTrimClampRange(0.1, 0.2, 0.3);
    HARNESS_CHECK(fabs(shortClip.start - 0.0) < 1e-6 && fabs(shortClip.end - 0.3) < 1e-6);

    // Inverted bounds swap cleanly; NaN/negative inputs clamp.
    SGBugTrimRange inv = SGBugTrimClampRange(8.0, 2.0, 10.0);
    HARNESS_CHECK(fabs(inv.start - 2.0) < 1e-6 && fabs(inv.end - 8.0) < 1e-6);
    SGBugTrimRange nanBounds = SGBugTrimClampRange(NAN, NAN, 10.0);
    HARNESS_CHECK(fabs(nanBounds.start - 0.0) < 1e-6 && fabs(nanBounds.end - 10.0) < 1e-6);
    SGBugTrimRange oob = SGBugTrimClampRange(-5.0, 25.0, 10.0);
    HARNESS_CHECK(fabs(oob.start - 0.0) < 1e-6 && fabs(oob.end - 10.0) < 1e-6);

    // Minimum clip length (0.5s) enforced in middle and at tail.
    SGBugTrimRange narrow = SGBugTrimClampRange(4.0, 4.1, 10.0);
    HARNESS_CHECK(fabs(narrow.start - 4.0) < 1e-6 && fabs(narrow.end - 4.5) < 1e-6);
    SGBugTrimRange tail = SGBugTrimClampRange(9.8, 10.0, 10.0);
    HARNESS_CHECK(fabs(tail.start - 9.5) < 1e-6 && fabs(tail.end - 10.0) < 1e-6);

    // Drag collision clamping and hitLimit feedback.
    BOOL hit = NO;
    SGBugTrimRange base = {2.0, 6.0};
    SGBugTrimRange leadCollide = SGBugTrimApplyDrag(base, SGBugTrimHandleLeading, 5.9, 10.0, &hit);
    HARNESS_CHECK(hit && fabs(leadCollide.start - 5.5) < 1e-6 && fabs(leadCollide.end - 6.0) < 1e-6);
    SGBugTrimRange leadZero = SGBugTrimApplyDrag(base, SGBugTrimHandleLeading, -1.0, 10.0, &hit);
    HARNESS_CHECK(hit && fabs(leadZero.start - 0.0) < 1e-6 && fabs(leadZero.end - 6.0) < 1e-6);
    SGBugTrimRange leadMid = SGBugTrimApplyDrag(base, SGBugTrimHandleLeading, 3.5, 10.0, &hit);
    HARNESS_CHECK(!hit && fabs(leadMid.start - 3.5) < 1e-6 && fabs(leadMid.end - 6.0) < 1e-6);

    SGBugTrimRange trailCollide = SGBugTrimApplyDrag(base, SGBugTrimHandleTrailing, 2.1, 10.0, &hit);
    HARNESS_CHECK(hit && fabs(trailCollide.start - 2.0) < 1e-6 && fabs(trailCollide.end - 2.5) < 1e-6);
    SGBugTrimRange trailEnd = SGBugTrimApplyDrag(base, SGBugTrimHandleTrailing, 12.0, 10.0, &hit);
    HARNESS_CHECK(hit && fabs(trailEnd.start - 2.0) < 1e-6 && fabs(trailEnd.end - 10.0) < 1e-6);
    SGBugTrimRange nanDrag = SGBugTrimApplyDrag(base, SGBugTrimHandleTrailing, NAN, 10.0, &hit);
    HARNESS_CHECK(!hit && fabs(nanDrag.start - 2.0) < 1e-6 && fabs(nanDrag.end - 6.0) < 1e-6);

    // Playhead clamping & full-range detection.
    HARNESS_CHECK(fabs(SGBugTrimClampPlayhead(1.0, base) - 2.0) < 1e-6);
    HARNESS_CHECK(fabs(SGBugTrimClampPlayhead(9.0, base) - 6.0) < 1e-6);
    HARNESS_CHECK(fabs(SGBugTrimClampPlayhead(4.0, base) - 4.0) < 1e-6);
    HARNESS_CHECK(fabs(SGBugTrimClampPlayhead(NAN, base) - 2.0) < 1e-6);
    HARNESS_CHECK(SGBugTrimRangeIsFull((SGBugTrimRange){0.0, 10.0}, 10.0));
    HARNESS_CHECK(SGBugTrimRangeIsFull((SGBugTrimRange){0.02, 9.98}, 10.0));
    HARNESS_CHECK(!SGBugTrimRangeIsFull((SGBugTrimRange){0.5, 10.0}, 10.0));
    HARNESS_CHECK(!SGBugTrimRangeIsFull((SGBugTrimRange){0.0, 9.0}, 10.0));

    // Coordinate conversion & hit testing.
    CGRect track = CGRectMake(14.0, 6.0, 200.0, 52.0);
    CGFloat xMid = SGBugTrimXForTime(5.0, 10.0, 14.0, 200.0);
    HARNESS_CHECK(fabs(xMid - 114.0) < 1e-4);
    HARNESS_CHECK(fabs(SGBugTrimTimeForX(114.0, 10.0, 14.0, 200.0) - 5.0) < 1e-4);
    HARNESS_CHECK(fabs(SGBugTrimTimeForX(-100.0, 10.0, 14.0, 200.0) - 0.0) < 1e-4);
    HARNESS_CHECK(fabs(SGBugTrimTimeForX(500.0, 10.0, 14.0, 200.0) - 10.0) < 1e-4);

    SGBugTrimRange sel = {2.0, 8.0}; // startX=54, endX=174
    HARNESS_CHECK(SGBugTrimHitTest(CGPointMake(50.0, 30.0), sel, 5.0, 10.0, track) == SGBugTrimHandleLeading);
    HARNESS_CHECK(SGBugTrimHitTest(CGPointMake(178.0, 30.0), sel, 5.0, 10.0, track) == SGBugTrimHandleTrailing);
    HARNESS_CHECK(SGBugTrimHitTest(CGPointMake(114.0, 30.0), sel, 5.0, 10.0, track) == SGBugTrimHandlePlayhead);
    HARNESS_CHECK(SGBugTrimHitTest(CGPointMake(114.0, 200.0), sel, 5.0, 10.0, track) == SGBugTrimHandleNone);

    // Formatting.
    HARNESS_CHECK([SGBugTrimFormatTime(0.0) isEqual:@"0:00.0"]);
    HARNESS_CHECK([SGBugTrimFormatTime(4.2) isEqual:@"0:04.2"]);
    HARNESS_CHECK([SGBugTrimFormatTime(65.96) isEqual:@"1:06.0"]);
    HARNESS_CHECK([SGBugTrimFormatTime(-1.0) isEqual:@"0:00.0"]);
    HARNESS_CHECK([SGBugTrimFormatTime(NAN) isEqual:@"0:00.0"]);
    HARNESS_CHECK([SGBugTrimFormatElapsed(0.0) isEqual:@"0:00"]);
    HARNESS_CHECK([SGBugTrimFormatElapsed(5.9) isEqual:@"0:05"]);
    HARNESS_CHECK([SGBugTrimFormatElapsed(125.4) isEqual:@"2:05"]);
    HARNESS_CHECK([SGBugTrimFormatElapsed(-3.0) isEqual:@"0:00"]);
    HARNESS_CHECK([SGBugTrimFormatElapsed(NAN) isEqual:@"0:00"]);
}

static void trimBarAndPageState(void) {
    SGBugTrimBar *bar = [[SGBugTrimBar alloc] initWithFrame:CGRectMake(0, 0, 300, 64)];
    [bar configureWithDuration:10.0 assetURL:nil];
    HARNESS_CHECK(fabs(bar.duration - 10.0) < 1e-6);
    HARNESS_CHECK(fabs(bar.startTime - 0.0) < 1e-6 && fabs(bar.endTime - 10.0) < 1e-6);
    [bar setStartTime:3.0 endTime:3.1];
    HARNESS_CHECK(fabs(bar.startTime - 3.0) < 1e-6 && fabs(bar.endTime - 3.5) < 1e-6);
    bar.playheadTime = 1.0;
    HARNESS_CHECK(fabs(bar.playheadTime - 3.0) < 1e-6);
    bar.playheadTime = 9.0;
    HARNESS_CHECK(fabs(bar.playheadTime - 3.5) < 1e-6);
    [bar resetRange];
    HARNESS_CHECK(fabs(bar.startTime - 0.0) < 1e-6 && fabs(bar.endTime - 10.0) < 1e-6);
    [bar layoutSubviews];
    HARNESS_CHECK(bar.accessibilityElements.count == 3);

    // Invalid recording URL degrades cleanly on SGBugTrimPage without crashing.
    NSURL *missing = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"missing-trim.mov"]];
    SGBugTrimPage *page = [[SGBugTrimPage alloc] initWithRecordingURL:missing];
    [page loadViewIfNeeded];
    afterMedia(^{
        HARNESS_CHECK(!page.exporting && page.trimBar.duration == 0.0);
        HARNESS_CHECK(![[page valueForKey:@"saveItem"] isEnabled]);
        UILabel *badge = [page valueForKey:@"durationBadge"];
        HARNESS_CHECK([badge.text isEqual:@"Could not read this recording."]);
    });
}

static void checkCache(NSURL *url, dispatch_block_t done) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:1700000000];
    NSData *movie = [NSData dataWithContentsOfURL:url];
    NSData *bad = [NSMutableData dataWithLength:movie.length];
    HARNESS_CHECK([fm setAttributes:@{NSFileModificationDate:date} ofItemAtPath:url.path error:nil]);
    SGBugTrimLoadDurations(@[url], ^(NSDictionary *first) {
        HARNESS_CHECK(NSThread.isMainThread && [first[url] doubleValue] > 0);
        expectCacheHit = YES;
        SGBugTrimLoadDurations(@[url], ^(NSDictionary *same) {
            expectCacheHit = NO;
            HARNESS_CHECK([same isEqual:first]);
            HARNESS_CHECK([bad writeToURL:url atomically:YES]);
            HARNESS_CHECK([fm setAttributes:@{NSFileModificationDate:date} ofItemAtPath:url.path error:nil]);
            SGBugTrimLoadDurations(@[url], ^(NSDictionary *replaced) {
                HARNESS_CHECK([replaced[url] isEqual:@0]);
                HARNESS_CHECK([movie writeToURL:url atomically:NO]);
                SGBugTrimLoadDurations(@[url], ^(NSDictionary *restored) {
                    HARNESS_CHECK([restored isEqual:first]);
                    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:url.path];
                    HARNESS_CHECK([file writeData:bad error:nil] && [file closeAndReturnError:nil]);
                    HARNESS_CHECK([fm setAttributes:@{NSFileModificationDate:date} ofItemAtPath:url.path error:nil]);
                    SGBugTrimLoadDurations(@[url], ^(NSDictionary *modified) {
                        HARNESS_CHECK([modified[url] isEqual:@0]);
                        HARNESS_CHECK([movie writeToURL:url atomically:YES]);
                        done();
                    });
                });
            });
        });
    });
}

static void trimExports(Page *page, NSURL *movieURL, NSIndexPath *recPath, NSTimeInterval originalDuration);

static void trimExportAndRecordings(void) {
    // 1. Report recordings section + swipe-to-delete removes both file and report.json entry.
    Page *page = [[Page alloc] initWithReport:nil];
    NSString *identifier = [page ensureReport];
    HARNESS_CHECK(identifier.length > 0);
    NSURL *folder = reportFolder(identifier);
    NSURL *movieURL = [folder URLByAppendingPathComponent:@"recording-sample.mov"];
    writeSampleMovie(movieURL, 60, 30); // 2.0s video
    HARNESS_CHECK(appendRecording(identifier, movieURL.lastPathComponent));
    checkingSnapshots = YES;
    [page recordingSaved:movieURL.lastPathComponent];
    HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:SGReportSectionRecordings] == 0);
    NSIndexPath *recPath = [NSIndexPath indexPathForRow:0 inSection:SGReportSectionRecordings];
    HARNESS_CHECK([page tableView:page.tableView canEditRowAtIndexPath:recPath]);
    HARNESS_CHECK(![page tableView:page.tableView canEditRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:SGReportSectionActions]]);

    // 2. SGBugTrimPage loads the valid recording cleanly.
    SGBugTrimPage *trimPage = [[SGBugTrimPage alloc] initWithRecordingURL:movieURL];
    [trimPage loadViewIfNeeded];
    HARNESS_CHECK(trimPage.trimBar.duration == 0);
    afterStorage(^{
        afterMedia(^{
            NSTimeInterval duration = trimPage.trimBar.duration;
            HARNESS_CHECK(duration >= 1.8 && duration <= 2.2);
            HARNESS_CHECK(!trimPage.exporting);
            HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:SGReportSectionRecordings] == 1);
            HARNESS_CHECK([page tableView:page.tableView titleForHeaderInSection:SGReportSectionRecordings] != nil);
            UITableViewCell *cell = [page tableView:page.tableView cellForRowAtIndexPath:recPath];
            HARNESS_CHECK([cell.accessibilityValue containsString:@"0:0"]);
            checkCache(movieURL, ^{ trimExports(page, movieURL, recPath, duration); });
        });
    });
}

static void trimExports(Page *page, NSURL *movieURL, NSIndexPath *recPath, NSTimeInterval originalDuration) {
    NSURL *folder = movieURL.URLByDeletingLastPathComponent;

    // 3. Full-range export is a no-op (didReplace == NO, no error, file intact).
    NSData *originalBytes = [NSData dataWithContentsOfURL:movieURL];
    HARNESS_CHECK(originalBytes.length > 0);
    SGBugTrimExportInPlace(movieURL, (SGBugTrimRange){0.0, originalDuration}, ^(BOOL didReplace, NSError *error) {
        HARNESS_CHECK(!didReplace && !error);
        HARNESS_CHECK([[NSData dataWithContentsOfURL:movieURL] isEqual:originalBytes]);

        // 4. Trimmed export atomically replaces the file and leaves no temp files behind.
        SGBugTrimExportInPlace(movieURL, (SGBugTrimRange){0.4, 1.4}, ^(BOOL didTrim, NSError *trimErr) {
            HARNESS_CHECK(didTrim && !trimErr);
            SGBugTrimLoadDurations(@[movieURL], ^(NSDictionary *durations) {
                NSTimeInterval trimmedDuration = [durations[movieURL] doubleValue];
                HARNESS_CHECK(trimmedDuration >= 0.6 && trimmedDuration <= 1.5);
            });
            NSArray<NSString *> *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder.path error:nil];
            for (NSString *f in files) {
                HARNESS_CHECK(![f hasPrefix:@"recording-trim-"]);
            }

            // 5. Failure on corrupt video preserves original bytes and cleans up temp files.
            NSURL *corruptURL = [folder URLByAppendingPathComponent:@"recording-corrupt.mov"];
            NSData *corruptBytes = [@"not-a-valid-video" dataUsingEncoding:NSUTF8StringEncoding];
            HARNESS_CHECK([corruptBytes writeToURL:corruptURL atomically:YES]);
            SGBugTrimExportInPlace(corruptURL, (SGBugTrimRange){0.1, 0.8}, ^(BOOL replacedBad, NSError *badErr) {
                HARNESS_CHECK(!replacedBad && badErr != nil);
                HARNESS_CHECK([[NSData dataWithContentsOfURL:corruptURL] isEqual:corruptBytes]);

                // 6. Swipe-to-delete removes both the file on disk and report.json entry.
                [page reloadList];
                [page tableView:page.tableView commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:recPath];
                afterStorage(^{
                    afterMedia(^{
                        checkingSnapshots = NO;
                        HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:movieURL.path]);
                        HARNESS_CHECK(recordingsIn(readMeta(folder)).count == 0);
                        HARNESS_CHECK([page tableView:page.tableView numberOfRowsInSection:SGReportSectionRecordings] == 0);
                        puts("report: ok");
                        exit(0);
                    });
                });
            });
        });
    });
}
static void deleteNavigation(void) {
    Page *root = [[Page alloc] initWithReport:nil];
    ReportNav *nav = [[ReportNav alloc] initWithRootViewController:root];
    nav.presenter = [Presenter new];
    Page *child = [[Page alloc] initWithReport:nil];
    [nav pushViewController:child animated:NO];
    [child deleteReport];
    HARNESS_CHECK(nav.topViewController == root && !nav.presenter.dismissed);
    [root deleteReport];
    HARNESS_CHECK(nav.presenter.dismissed);
}

static void failedDraftWrite(dispatch_block_t done) {
    Page *page = [[Page alloc] initWithReport:nil];
    UITextView *editor = page.editor;
    editor.text = @"saved";
    [page saveText:^(BOOL saved) {
        HARNESS_CHECK(saved);
        NSURL *folder = reportFolder([page ensureReport]);
        NSFileManager *fm = NSFileManager.defaultManager;
        NSNumber *mode = [fm attributesOfItemAtPath:folder.path error:nil][NSFilePosixPermissions];
        HARNESS_CHECK(mode && [fm setAttributes:@{NSFilePosixPermissions: @0500} ofItemAtPath:folder.path error:nil]);
        editor.text = @"unsaved draft";
        [page textViewDidEndEditing:editor];
        [page send];
        afterStorage(^{
            BOOL restored = [fm setAttributes:@{NSFilePosixPermissions: mode} ofItemAtPath:folder.path error:nil];
            HARNESS_CHECK(restored && [readMeta(folder)[@"text"] isEqual:@"saved"]);
            HARNESS_CHECK(!exported && !page.sheet && [editor.text isEqual:@"unsaved draft"]);
            [page send];
            afterStorage(^{
                HARNESS_CHECK(exported && [readMeta(folder)[@"text"] isEqual:@"unsaved draft"]);
                exported(nil);
                afterStorage(^{
                    HARNESS_CHECK([page.sheet.items containsObject:@"unsaved draft"]);
                    exported = nil;
                    done();
                });
            });
        });
    }];
}

static void brokenMetadata(Page *b, NSURL *folder) {
    NSURL *file = [folder URLByAppendingPathComponent:@"report.json"];
    NSData *bad = [@"broken" dataUsingEncoding:NSUTF8StringEncoding];
    HARNESS_CHECK([bad writeToURL:file atomically:YES]);
    b.editor.text = @"ignore";
    [b saveText:^(BOOL saved) {
        HARNESS_CHECK(!saved && !appendRecording(folder.lastPathComponent, @"bad.mov"));
        HARNESS_CHECK([[NSData dataWithContentsOfURL:file] isEqual:bad]);
        NSFileManager *fm = NSFileManager.defaultManager;
        HARNESS_CHECK([fm removeItemAtURL:file error:nil]);
        [b saveText:^(BOOL written) {
            HARNESS_CHECK(!written && ![fm fileExistsAtPath:file.path]);
            HARNESS_CHECK([fm removeItemAtURL:folder error:nil]);
            [b viewWillDisappear:NO];
            afterStorage(^{
                HARNESS_CHECK(![fm fileExistsAtPath:folder.path]);
                trimRangeMath();
                trimBarAndPageState();
                trimExportAndRecordings();
            });
        }];
    }];
}

static void sharedMetadata(Page *a, Page *b, NSURL *folder, NSMutableDictionary *expected) {
    UITextView *first = [a valueForKey:@"text"];
    first.text = @"draft";
    UITextView *second = [b valueForKey:@"text"];
    second.text = @"latest";
    [b saveText:^(BOOL saved) {
        HARNESS_CHECK(saved && appendRecording(folder.lastPathComponent, @"two.mov"));
        a.sheet.completionWithItemsHandler(nil, YES, nil, nil);
        afterCallbackStorage(^{
            NSDictionary *disk = readMeta(folder);
            HARNESS_CHECK([disk[@"shared"] length] && [first.text isEqual:@"draft"]);
            expected[@"shared"] = disk[@"shared"];
            expected[@"recordings"] = @[@"one.mov", @"two.mov"];
            expected[@"text"] = @"latest";
            HARNESS_CHECK([disk isEqual:expected]);
            [a saveText:nil];
            [b viewWillDisappear:NO];
            expected[@"text"] = @"draft";
            afterStorage(^{
                HARNESS_CHECK([readMeta(folder) isEqual:expected]);
                brokenMetadata(b, folder);
            });
        });
    }];
}

static void metadata(void) {
    Page *a = [[Page alloc] initWithReport:nil];
    UITextView *first = a.editor;
    NSUInteger count = allReports().count;
    [a viewWillDisappear:NO];
    HARNESS_CHECK(allReports().count == count);
    first.text = @"original";
    [a saveText:^(BOOL saved) {
        HARNESS_CHECK(saved);
        NSString *identifier = [a ensureReport];
        NSURL *folder = reportFolder(identifier);
        Page *b = [[Page alloc] initWithReport:identifier];
        UITextView *second = b.editor;
        NSMutableDictionary *expected = [readMeta(folder) mutableCopy];
        HARNESS_CHECK(expected[@"created"] && expected[@"mod"] && expected[@"spotify"] && expected[@"ios"]);
        expected[@"unknown"] = @[@42];
        HARNESS_CHECK(writeMeta(folder, expected));
        [a send];
        afterStorage(^{
            HARNESS_CHECK(exported);
            NSURL *movie = [folder URLByAppendingPathComponent:@"one.mov"];
            HARNESS_CHECK([@"one" writeToURL:movie atomically:YES encoding:NSUTF8StringEncoding error:nil]);
            HARNESS_CHECK(appendRecording(identifier, @"one.mov"));
            [b recordingSaved:@"one.mov"];
            second.text = @"newer";
            [b saveText:nil];
            exported(nil);
            afterStorage(^{
                HARNESS_CHECK([a.sheet.items containsObject:movie] && [a.sheet.items containsObject:@"newer"]);
                sharedMetadata(a, b, folder, expected);
            });
        });
    }];
}

static void failedAttachment(void) {
    fake = [Recorder new];
    Page *page = [[Page alloc] initWithReport:nil];
    [page record];
    fake.isRecording = YES;
    stopReportRecording();
    [fake finish];
    NSURL *folder = fake.output.URLByDeletingLastPathComponent;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSNumber *mode = [fm attributesOfItemAtPath:folder.path error:nil][NSFilePosixPermissions];
    HARNESS_CHECK(mode && [fm setAttributes:@{NSFilePosixPermissions:@0500} ofItemAtPath:folder.path error:nil]);
    lastAlert = nil;
    afterCallbackStorage(^{
        HARNESS_CHECK([fm setAttributes:@{NSFilePosixPermissions:mode} ofItemAtPath:folder.path error:nil]);
        HARNESS_CHECK(!SGReportRecordingActive() && lastAlert.message.length);
        HARNESS_CHECK([[page valueForKey:@"recordingStatus"] isEqual:lastAlert.message]);
        HARNESS_CHECK([lastAlert.message isEqual:@"Could not save the report."]);
        HARNESS_CHECK(!recordingsIn(readMeta(folder)).count);
        HARNESS_CHECK([[NSString stringWithContentsOfURL:fake.output encoding:NSUTF8StringEncoding error:nil] isEqual:@"movie"]);
        failedDraftWrite(^{ metadata(); });
    });
}

static void earlyRecording(void) {
    fake = [Recorder new];
    Page *page = [[Page alloc] initWithReport:nil];
    [page record];
    fake.isRecording = YES;
    stopReportRecording();
    stopReportRecording();
    [fake finish];
    afterCallbackStorage(^{
        HARNESS_CHECK(!SGReportRecordingActive());
        HARNESS_CHECK([readMeta(fake.output.URLByDeletingLastPathComponent)[@"recordings"] isEqual:@[fake.output.lastPathComponent]]);
        fake.start(nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(!SGReportRecordingActive() && fake.stops == 1);
            failedAttachment();
        });
    });
}

static void interrupted(void) {
    fake = [Recorder new];
    Page *page = [[Page alloc] initWithReport:nil];
    NSUInteger count = allReports().count;
    fake.unavailable = YES;
    [page record];
    HARNESS_CHECK(!fake.start && allReports().count == count);
    fake.unavailable = NO;
    fake.isRecording = YES;
    [page record];
    HARNESS_CHECK(!fake.start && allReports().count == count);
    fake.isRecording = NO;
    [page record];
    [[[Page alloc] initWithReport:nil] record];
    HARNESS_CHECK(allReports().count == count + 1);
    stopReportRecording();
    Completion old = fake.start;
    id<RPScreenRecorderDelegate> delegate = fake.delegate;
    [delegate screenRecorder:(RPScreenRecorder *)fake didStopRecordingWithPreviewViewController:nil error:nil];
    afterCallbackStorage(^{
        HARNESS_CHECK(!SGReportRecordingActive() && !fake.stops);
        [page record];
        stopReportRecording();
        old(nil);
        [delegate screenRecorder:(RPScreenRecorder *)fake didStopRecordingWithPreviewViewController:nil error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(SGReportRecordingActive() && !fake.stops);
            fake.start([NSError errorWithDomain:@"test" code:1 userInfo:nil]);
            afterCallbackStorage(^{
                HARNESS_CHECK(!SGReportRecordingActive() && !fake.stops);
                [page send];
                HARNESS_CHECK(!exported && allReports().count == count);
                earlyRecording();
            });
        });
    });
}

static void pending(void) {
    fake = [Recorder new];
    Page *page = [[Page alloc] initWithReport:nil];
    [page record];
    NSURL *folder = reportFolder([page ensureReport]);
    sg_capsuleStop = [UIButton new];
    stopReportRecording();
    stopReportRecording();
    HARNESS_CHECK(SGReportRecordingActive() && !sg_capsuleStop.enabled && !fake.stops);
    [page deleteReport];
    fake.isRecording = YES;
    fake.start(nil);
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(SGReportRecordingActive() && [fake.output.URLByDeletingLastPathComponent.path isEqual:folder.path]);
        [fake finish];
        afterCallbackStorage(^{
            HARNESS_CHECK(!SGReportRecordingActive() && fake.stops == 1);
            HARNESS_CHECK([readMeta(folder)[@"recordings"] isEqual:@[fake.output.lastPathComponent]]);
            interrupted();
        });
    });
}

@interface ReportScene : UIResponder <UIWindowSceneDelegate>
@end
@implementation ReportScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    dispatch_async(dispatch_get_main_queue(), ^{
        deleteNavigation();
        pending();
    });
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
