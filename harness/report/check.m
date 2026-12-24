#import <ReplayKit/ReplayKit.h>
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

#define sharedRecorder testRecorder
#define UIActivityViewController Sheet
#import "App/About/Report.m"
#undef UIActivityViewController
#undef sharedRecorder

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
void SGFillCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbol) {}
UITableViewCell *SGDequeueCell(UITableView *table, NSString *identifier) { return [UITableViewCell new]; }
UIViewController *SGTopController(void) { return nil; }
void SGPresentDark(UIViewController *controller) {}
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

static void failedDraftWrite(void) {
    Page *page = [[Page alloc] initWithReport:nil];
    UITextView *editor = page.editor;
    editor.text = @"saved";
    HARNESS_CHECK([page saveText]);
    NSURL *folder = reportFolder([page ensureReport]);
    NSFileManager *fm = NSFileManager.defaultManager;
    NSNumber *mode = [fm attributesOfItemAtPath:folder.path error:nil][NSFilePosixPermissions];
    HARNESS_CHECK(mode && [fm setAttributes:@{NSFilePosixPermissions: @0500} ofItemAtPath:folder.path error:nil]);
    editor.text = @"unsaved draft";
    [page textViewDidEndEditing:editor];
    [page send];
    BOOL restored = [fm setAttributes:@{NSFilePosixPermissions: mode} ofItemAtPath:folder.path error:nil];
    HARNESS_CHECK(restored && [readMeta(folder)[@"text"] isEqual:@"saved"]);
    HARNESS_CHECK(!exported && !page.sheet && [editor.text isEqual:@"unsaved draft"]);
    [page send];
    HARNESS_CHECK(exported && [readMeta(folder)[@"text"] isEqual:@"unsaved draft"]);
    exported(nil);
    HARNESS_CHECK([page.sheet.items containsObject:@"unsaved draft"]);
    exported = nil;
}

static void metadata(void) {
    Page *a = [[Page alloc] initWithReport:nil];
    UITextView *first = a.editor;
    NSUInteger count = allReports().count;
    [a viewWillDisappear:NO];
    HARNESS_CHECK(allReports().count == count);
    first.text = @"original";
    [a saveText];
    NSString *identifier = [a ensureReport];
    NSURL *folder = reportFolder(identifier);
    NSURL *file = [folder URLByAppendingPathComponent:@"report.json"];
    Page *b = [[Page alloc] initWithReport:identifier];
    UITextView *second = b.editor;
    NSMutableDictionary *expected = [readMeta(folder) mutableCopy];
    HARNESS_CHECK(expected[@"created"] && expected[@"mod"] && expected[@"spotify"] && expected[@"ios"]);
    expected[@"unknown"] = @[@42];
    writeMeta(folder, expected);
    [a send];
    HARNESS_CHECK(exported);
    NSURL *movie = [folder URLByAppendingPathComponent:@"one.mov"];
    HARNESS_CHECK([@"one" writeToURL:movie atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    appendRecording(identifier, @"one.mov");
    [b recordingSaved:@"one.mov"];
    second.text = @"newer";
    [b saveText];
    exported(nil);
    HARNESS_CHECK([a.sheet.items containsObject:movie] && [a.sheet.items containsObject:@"newer"]);
    first.text = @"draft";
    second.text = @"latest";
    [b saveText];
    appendRecording(identifier, @"two.mov");
    a.sheet.completionWithItemsHandler(nil, YES, nil, nil);
    dispatch_async(dispatch_get_main_queue(), ^{
        NSDictionary *disk = readMeta(folder);
        HARNESS_CHECK([disk[@"shared"] length] && [first.text isEqual:@"draft"]);
        expected[@"shared"] = disk[@"shared"];
        expected[@"recordings"] = @[@"one.mov", @"two.mov"];
        expected[@"text"] = @"latest";
        HARNESS_CHECK([disk isEqual:expected]);
        [a saveText];
        [b viewWillDisappear:NO];
        expected[@"text"] = @"draft";
        HARNESS_CHECK([readMeta(folder) isEqual:expected]);
        NSData *bad = [@"broken" dataUsingEncoding:NSUTF8StringEncoding];
        HARNESS_CHECK([bad writeToURL:file atomically:YES]);
        second.text = @"ignore";
        [b saveText];
        appendRecording(identifier, @"bad.mov");
        HARNESS_CHECK([[NSData dataWithContentsOfURL:file] isEqual:bad]);
        NSFileManager *fm = NSFileManager.defaultManager;
        HARNESS_CHECK([fm removeItemAtURL:file error:nil]);
        [b saveText];
        HARNESS_CHECK(![fm fileExistsAtPath:file.path]);
        HARNESS_CHECK([fm removeItemAtURL:folder error:nil]);
        [b viewWillDisappear:NO];
        HARNESS_CHECK(![fm fileExistsAtPath:folder.path]);
        puts("report: ok");
        exit(0);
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
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(!SGReportRecordingActive());
        HARNESS_CHECK([readMeta(fake.output.URLByDeletingLastPathComponent)[@"recordings"] isEqual:@[fake.output.lastPathComponent]]);
        fake.start(nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(!SGReportRecordingActive() && fake.stops == 1);
            failedDraftWrite();
            metadata();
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
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(!SGReportRecordingActive() && !fake.stops);
        [page record];
        stopReportRecording();
        old(nil);
        [delegate screenRecorder:(RPScreenRecorder *)fake didStopRecordingWithPreviewViewController:nil error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(SGReportRecordingActive() && !fake.stops);
            fake.start([NSError errorWithDomain:@"test" code:1 userInfo:nil]);
            dispatch_async(dispatch_get_main_queue(), ^{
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
        dispatch_async(dispatch_get_main_queue(), ^{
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
