// Mod > Report a problem: what went wrong, a screen recording of it happening and the diagnostics, kept
// in one folder on this phone — Application Support/Retrine/Reports/<uuid>/ with report.json,
// diagnostics.txt and its .mov recordings — since the mod has no server; Send hands them to the share
// sheet. The list of the reports kept so far opens each one to add more, refresh the diagnostics, send
// it again or delete it.
//
// The recording is ReplayKit's in-app recorder, microphone off, and its Stop button is a small window
// of the mod's at UIWindowLevelAlert + 1, so it floats over Spotify's player and everything else the
// user reaches while the problem is recorded.
#import <ReplayKit/ReplayKit.h>
#import "Core/SGCore.h"
#import "Core/SGDataRoot.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGModPage.h"
#import "About.h"
#import "ReportFolder.h"
#import "SGBugTrimPage.h"

static NSString *const kReportFile = @"report.json";
static NSString *const kDiagnosticsFile = @"diagnostics.txt";

// ---- storage -------------------------------------------------------------------------------------------

static NSURL *reportRoot(void) {
    return [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"Reports" isDirectory:YES];
}

static NSURL *reportFolder(NSString *identifier) {
    return [reportRoot() URLByAppendingPathComponent:identifier isDirectory:YES];
}

static NSString *isoNow(void) {
    static NSISO8601DateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ formatter = [NSISO8601DateFormatter new]; });
    return [formatter stringFromDate:NSDate.date];
}

static NSDate *dateFromISO(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    static NSISO8601DateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ formatter = [NSISO8601DateFormatter new]; });
    return [formatter dateFromString:value];
}

static NSString *dateText(id iso) {
    NSDate *date = dateFromISO(iso);
    if (!date) return @"";
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.dateStyle = NSDateFormatterMediumStyle;
        formatter.timeStyle = NSDateFormatterShortStyle;
    });
    return [formatter stringFromDate:date];
}

static dispatch_queue_t reportQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("app.retrine.report.storage", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static NSDictionary *readMeta(NSURL *folder) {
    NSData *data = [NSData dataWithContentsOfURL:[folder URLByAppendingPathComponent:kReportFile]];
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [json isKindOfClass:NSDictionary.class] ? json : nil;
}

static BOOL writeMeta(NSURL *folder, NSDictionary *meta) {
    // Updates never recreate a deleted report; only ensureReport creates a new folder.
    NSData *data = [NSJSONSerialization dataWithJSONObject:meta options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
    return [data writeToURL:[folder URLByAppendingPathComponent:kReportFile] atomically:YES];
}

static NSArray<NSString *> *recordingsIn(NSDictionary *meta) {
    NSArray *names = meta[@"recordings"];
    return [names isKindOfClass:NSArray.class] ? names : @[];
}

static BOOL appendRecording(NSString *identifier, NSString *name) {
    NSURL *folder = reportFolder(identifier);
    NSMutableDictionary *meta = [readMeta(folder) mutableCopy];
    if (!meta) return NO;
    NSMutableArray<NSString *> *recordings = [recordingsIn(meta) mutableCopy];
    if (![recordings containsObject:name]) [recordings addObject:name];
    meta[@"recordings"] = recordings;
    return writeMeta(folder, meta);
}

static void removeRecording(NSString *identifier, NSString *name) {
    NSURL *folder = reportFolder(identifier);
    [NSFileManager.defaultManager removeItemAtURL:[folder URLByAppendingPathComponent:name] error:nil];
    NSMutableDictionary *meta = [readMeta(folder) mutableCopy];
    if (!meta) return;
    NSMutableArray<NSString *> *recordings = [recordingsIn(meta) mutableCopy];
    [recordings removeObject:name];
    meta[@"recordings"] = recordings;
    writeMeta(folder, meta);
}

// Every report on the phone, newest first: report.json's created date is ISO 8601 in UTC, so the
// strings sort as the times do. A folder without a report.json is a recording that never finished.
static NSArray<NSDictionary *> *allReports(void) {
    NSArray<NSURL *> *folders = [NSFileManager.defaultManager contentsOfDirectoryAtURL:reportRoot()
                                                          includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                                             options:NSDirectoryEnumerationSkipsHiddenFiles
                                                                               error:nil];
    NSMutableArray<NSDictionary *> *reports = [NSMutableArray array];
    for (NSURL *folder in folders) {
        id directory = nil;
        [folder getResourceValue:&directory forKey:NSURLIsDirectoryKey error:nil];
        if (![directory boolValue]) continue;
        NSDictionary *meta = readMeta(folder);
        if (!meta) continue;
        [reports addObject:@{@"id": folder.lastPathComponent, @"meta": meta}];
    }
    [reports sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"meta"][@"created"] ?: @"" compare:a[@"meta"][@"created"] ?: @""];
    }];
    return reports;
}

static NSString *firstLine(NSString *text) {
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (trimmed.length) return trimmed;
    }
    return nil;
}

static void reportAlert(NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.report.action.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

// ---- the page ------------------------------------------------------------------------------------------

@class SGReportPage;

// The recording session is the file's to know, not the capsule window's: the window can be missing
// (Start succeeded with no foreground scene) while the recorder runs, and Stop must still own the file.
typedef NS_ENUM(NSInteger, SGReportRecordingState) {
    SGReportRecordingIdle,
    SGReportRecordingStarting,    // startRecordingWithHandler was asked; the recorder has not answered
    SGReportRecordingStopPending,
    SGReportRecordingRecording,
    SGReportRecordingStopping,    // Stop asked for the file; the completion handler keeps it
};
static SGReportRecordingState sg_recordingState = SGReportRecordingIdle;

BOOL SGReportRecordingActive(void) {
    return sg_recordingState != SGReportRecordingIdle;
}
static UIWindow *sg_capsuleWindow;
static UIButton *sg_capsuleStop;
static SGReportPage *sg_recordingPage;   // kept while a recording runs, so Stop can go back to it
static NSString *sg_recordingReport;
static NSString *sg_recordingName;
static NSTimer *sg_capsuleTimer;
static NSDate *sg_recordingStartedAt;

@interface SGReportPage : SGPage <UITextViewDelegate>
// nil opens a new report; an identifier opens one kept before, to add to it or send it again.
- (instancetype)initWithReport:(NSString *)identifier;
- (void)recordingSaved:(NSString *)name;
- (void)recordingNotAttached;
- (void)recordingFailed:(NSString *)message;
- (void)presentTrimForRecording:(NSString *)name;
- (void)deleteRecordingNamed:(NSString *)name;
@end

// A window this level covers Spotify's, so only the capsule under the finger takes the touch and
// everything else reaches the app as if the window were not there.
@interface SGReportCapsuleWindow : UIWindow
@end

@implementation SGReportCapsuleWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self.rootViewController.view ? nil : hit;
}

@end

static CAShapeLayer *reportRedSquare(UIButton *button) {
    CAShapeLayer *square = [CAShapeLayer layer];
    square.path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 10, 10) cornerRadius:2.5].CGPath;
    square.fillColor = UIColor.whiteColor.CGColor;
    square.frame = CGRectMake(0, 0, 10, 10);
    [button.layer addSublayer:square];
    return square;
}

static void stopReportRecording(void);
static void showCapsule(void);

static void updateCapsuleTitle(void) {
    if (!sg_capsuleStop) return;
    NSTimeInterval elapsed = sg_recordingStartedAt ? MAX(0.0, -[sg_recordingStartedAt timeIntervalSinceNow]) : 0.0;
    NSString *title = [NSString stringWithFormat:@"%@  %@",
                       SGL(@"settings.report.recording.stop", @"Stop"),
                       SGBugTrimFormatElapsed(elapsed)];
    UIButtonConfiguration *look = sg_capsuleStop.configuration;
    if (!look) return;
    look.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: UIColor.whiteColor,
    }];
    sg_capsuleStop.configuration = look;
}

static void hideCapsule(void) {
    [sg_capsuleTimer invalidate];
    sg_capsuleTimer = nil;
    UIWindow *window = sg_capsuleWindow;
    sg_capsuleWindow = nil;
    sg_capsuleStop = nil;
    window.hidden = YES;
    window.rootViewController = nil;
    // The key window is Spotify's again, or the keyboard and the text field stay without one.
    for (UIWindowScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *other in scene.windows) {
            if (other == window || other.hidden || other.windowLevel != UIWindowLevelNormal) continue;
            [other makeKeyWindow];
            break;
        }
    }
}

// The floating red Stop: small, above Spotify's chrome, read out as the one control that ends the
// recording. The square is drawn by hand so the label sits beside a mark, not a glyph.
// Start can succeed with no scene foreground-active (Spotify in the background at the wrong moment):
// the window cannot be made then, so it is made the moment a scene activates.
static void watchSceneActivation(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:UISceneDidActivateNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (sg_recordingState == SGReportRecordingStarting || sg_recordingState == SGReportRecordingRecording) showCapsule();
            });
        }];
    });
}

static void showCapsule(void) {
    if (sg_capsuleWindow) return;
    if (sg_recordingState != SGReportRecordingStarting && sg_recordingState != SGReportRecordingRecording) return;
    UIWindowScene *scene = nil;
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
        if (![candidate isKindOfClass:UIWindowScene.class] || candidate.activationState != UISceneActivationStateForegroundActive) continue;
        scene = (UIWindowScene *)candidate;
        break;
    }
    if (!scene) return;
    SGReportCapsuleWindow *window = [[SGReportCapsuleWindow alloc] initWithWindowScene:scene];
    window.windowLevel = UIWindowLevelAlert + 1;
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    window.backgroundColor = UIColor.clearColor;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.clearColor;
    UIButton *stop = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *look = [UIButtonConfiguration filledButtonConfiguration];
    look.baseBackgroundColor = SGRed();
    look.baseForegroundColor = UIColor.whiteColor;
    look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    look.contentInsets = NSDirectionalEdgeInsetsMake(0, 30, 0, 16);
    stop.configuration = look;
    stop.accessibilityLabel = SGL(@"settings.report.recording.stop.label", @"Stop recording");
    stop.accessibilityHint = SGL(@"settings.report.recording.stop.hint", @"Ends the recording and goes back to the report.");
    [stop addAction:[UIAction actionWithTitle:SGL(@"settings.report.recording.stop", @"Stop") image:nil identifier:nil
                                       handler:^(UIAction *action) { stopReportRecording(); }]
      forControlEvents:UIControlEventTouchUpInside];
    // The square sits in the leading padding, so the title clears it.
    [root.view addSubview:stop];
    stop.translatesAutoresizingMaskIntoConstraints = NO;
    UILayoutGuide *safe = root.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stop.centerXAnchor constraintEqualToAnchor:root.view.centerXAnchor],
        [stop.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [stop.heightAnchor constraintEqualToConstant:36],
    ]];
    CAShapeLayer *square = reportRedSquare(stop);
    square.position = CGPointMake(18, 18);
    window.rootViewController = root;
    window.hidden = NO;
    sg_capsuleWindow = window;
    sg_capsuleStop = stop;
    updateCapsuleTitle();
    sg_capsuleTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        updateCapsuleTitle();
    }];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, stop);
}

// ---- ReplayKit -----------------------------------------------------------------------------------------

@interface SGReportRecorder : NSObject <RPScreenRecorderDelegate>
@end

static SGReportRecorder *sg_session;

static void clearRecording(void) {
    sg_session = nil;
    sg_recordingState = SGReportRecordingIdle;
    sg_recordingReport = nil;
    sg_recordingName = nil;
    sg_recordingPage = nil;
    sg_recordingStartedAt = nil;
    hideCapsule();
}

@implementation SGReportRecorder

// The recorder ended on its own (an interruption, the screen locking): the file is not there to keep,
// and the capsule must not stay over Spotify for it.
- (void)screenRecorder:(RPScreenRecorder *)recorder didStopRecordingWithPreviewViewController:(RPPreviewViewController *)preview error:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        // Our own Stop asked for the file: the completion handler below is the one that keeps it.
        if (self != sg_session || sg_recordingState == SGReportRecordingStopping) return;
        SGReportPage *page = sg_recordingPage;
        clearRecording();
        [page recordingFailed:error.localizedDescription];
    });
}

@end

static void returnToReportPage(SGReportPage *page) {
    UINavigationController *nav = page.navigationController;
    if (nav && nav.viewControllers.count > 1 && nav.topViewController != page) {
        [nav popToViewController:page animated:YES];
        return;
    }
    // The page left the stack while the screen recorded (the tab bar was tapped away from its stack):
    // it comes back over whatever is on screen, rather than leaving the recording with nowhere to go.
    if (page.presentingViewController || page.view.window) return;
    UINavigationController *shown = [[UINavigationController alloc] initWithRootViewController:page];
    SGPresentDark(shown);
    [SGTopController() presentViewController:shown animated:YES completion:nil];
}

static void finishRecording(NSString *identifier, NSString *name, NSURL *url, NSError *error) {
    SGReportPage *page = sg_recordingPage;
    if (error) {
        clearRecording();
        [NSFileManager.defaultManager removeItemAtURL:url error:nil];
        [page recordingFailed:error.localizedDescription];
        returnToReportPage(page);
        return;
    }
    dispatch_async(reportQueue(), ^{
        BOOL saved = [NSFileManager.defaultManager fileExistsAtPath:url.path] && appendRecording(identifier, name);
        dispatch_async(dispatch_get_main_queue(), ^{
            clearRecording();
            returnToReportPage(page);
            if (saved) [page recordingSaved:name];
            else [page recordingNotAttached];
        });
    });
}

static void stopReportRecording(void) {
    // Stop can be pressed twice (a double tap, or the capsule and its button): the file is asked for once.
    if (sg_recordingState != SGReportRecordingStarting && sg_recordingState != SGReportRecordingRecording) return;
    RPScreenRecorder *recorder = RPScreenRecorder.sharedRecorder;
    sg_capsuleStop.enabled = NO;
    if (sg_recordingState == SGReportRecordingStarting && !recorder.isRecording) {
        sg_recordingState = SGReportRecordingStopPending;
        return;
    }
    SGReportRecorder *session = sg_session;
    NSString *identifier = sg_recordingReport;
    NSString *name = sg_recordingName;
    NSURL *url = [reportFolder(identifier) URLByAppendingPathComponent:name];
    // ReplayKit writes a new file there, so nothing may hold the name already.
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    sg_recordingState = SGReportRecordingStopping;
    [recorder stopRecordingWithOutputURL:url completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (session == sg_session) finishRecording(identifier, name, url, error);
        });
    }];
}

static RPScreenRecorder *readyRecorder(SGReportPage *page) {
    RPScreenRecorder *recorder = RPScreenRecorder.sharedRecorder;
    if (sg_recordingState != SGReportRecordingIdle) {
        [page recordingFailed:SGL(@"settings.report.recording.busy.message", @"A recording is already running.")];
        return nil;
    }
    if (!recorder.isAvailable) {
        [page recordingFailed:SGL(@"settings.report.recording.unavailable.message",
                                  @"This iPhone does not offer ReplayKit's recording, or screen recording is turned off in Settings.")];
        return nil;
    }
    if (recorder.isRecording) {
        [page recordingFailed:SGL(@"settings.report.recording.busy.message", @"A recording is already running.")];
        return nil;
    }
    return recorder;
}

static void startReportRecording(RPScreenRecorder *recorder, NSString *identifier, SGReportPage *page) {
    recorder.microphoneEnabled = NO;
    SGReportRecorder *session = [SGReportRecorder new];
    sg_session = session;
    recorder.delegate = session;
    sg_recordingState = SGReportRecordingStarting;
    sg_recordingReport = identifier;
    sg_recordingName = [NSString stringWithFormat:@"recording-%@.mov", NSUUID.UUID.UUIDString];
    sg_recordingPage = page;
    watchSceneActivation();
    [recorder startRecordingWithHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (session != sg_session || sg_recordingState == SGReportRecordingStopping) return;
            if (error) {
                clearRecording();
                [page recordingFailed:error.localizedDescription
                                 ?: SGL(@"settings.report.recording.unavailable.message",
                                        @"This iPhone does not offer ReplayKit's recording, or screen recording is turned off in Settings.")];
                return;
            }
            BOOL stopPending = sg_recordingState == SGReportRecordingStopPending;
            sg_recordingState = SGReportRecordingRecording;
            sg_recordingStartedAt = NSDate.date;
            if (stopPending) stopReportRecording();
            else showCapsule();
        });
    }];
}

// ---- the report page -----------------------------------------------------------------------------------

enum {
    SGReportSectionText,
    SGReportSectionActions,
    SGReportSectionRecordings,
    SGReportSectionList,
    SGReportSectionDelete,
    SGReportSectionCount
};

@implementation SGReportPage {
    NSString *_identifier;                 // nil until this report is first written to disk
    NSDictionary *_meta;
    NSUInteger _listGeneration;
    NSUInteger _trimRequest;
    NSArray<NSString *> *_recordingNames;
    NSDictionary<NSURL *, NSNumber *> *_durations;
    NSString *_pendingText;
    NSUInteger _saveGeneration;
    UITextView *_text;
    UILabel *_hint;
    NSString *_recordingStatus;            // the sentence under Record, until the page is left
    UIView *_shareFrom;                    // the cell the share sheet points its popover at
    BOOL _deleted;                         // the folder is gone; nothing may write it back
    NSArray<NSDictionary *> *_reports;     // the snapshot represented by the table's row indices
    BOOL _sending;
    BOOL _createdForRecording;
}

- (instancetype)initWithReport:(NSString *)identifier {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _identifier = [identifier copy];
    self.title = SGL(@"settings.report.title", @"Report a problem");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self reloadList];
    // An older report's diagnostics are brought up to this build whenever it is opened, so what Send
    // hands over never describes the build before.
    if (_identifier && !_deleted)
        SGExportDiagnosticsToURL([reportFolder(_identifier) URLByAppendingPathComponent:kDiagnosticsFile], nil);
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _trimRequest++;
    if (!self.isMovingFromParentViewController && !self.isBeingDismissed) return;
    [self saveText:nil];
}

// The report is made on disk the first time it has something to keep: its own text, a recording, or
// a send. Its identifier is a uuid, its created date the moment it was.
- (NSString *)ensureReport {
    if (_deleted) return nil;
    if (_identifier) return _identifier;
    NSURL *folder = SGCreateReportFolder(reportRoot());
    if (!folder) return nil;
    NSMutableDictionary *initial = [NSMutableDictionary dictionary];
    initial[@"created"] = isoNow();
    initial[@"mod"] = @(SG_VERSION);
    initial[@"spotify"] = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"unknown";
    initial[@"ios"] = UIDevice.currentDevice.systemVersion;
    initial[@"text"] = @"";
    initial[@"recordings"] = @[];
    if (!writeMeta(folder, initial)) {
        [NSFileManager.defaultManager removeItemAtURL:folder error:nil];
        return nil;
    }
    _identifier = folder.lastPathComponent;
    _meta = initial;
    return _identifier;
}

- (BOOL)hasTextEdits {
    return _text && ![(_text.text ?: @"") isEqualToString:_pendingText ?: _meta[@"text"] ?: @""];
}

- (void)applyMeta:(NSDictionary *)current {
    if (_text && !_pendingText && ![self hasTextEdits] && ![_text.text isEqualToString:current[@"text"] ?: @""]) {
        _text.text = current[@"text"] ?: @"";
        _hint.hidden = _text.text.length > 0;
    }
    _meta = current;
}

- (void)updateMeta:(NSDictionary *)changes completion:(void (^)(BOOL))completion {
    NSString *identifier = _identifier;
    dispatch_async(reportQueue(), ^{
        NSURL *folder = reportFolder(identifier);
        NSMutableDictionary *current = [readMeta(folder) mutableCopy];
        if (current && changes.count) {
            [current addEntriesFromDictionary:changes];
            if (!writeMeta(folder, current)) current = nil;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL valid = current && !self->_deleted && [identifier isEqual:self->_identifier];
            if (valid) [self applyMeta:current];
            completion(valid);
        });
    });
}

- (void)saveText:(void (^)(BOOL))completion {
    NSString *trimmed = [_text.text ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (_deleted || (!_identifier && !trimmed.length)) {
        if (completion) completion(!_deleted);
        return;
    }
    if (![self ensureReport]) {
        if (completion) completion(NO);
        return;
    }
    if ([self hasTextEdits]) _pendingText = [_text.text copy] ?: @"";
    NSUInteger generation = ++_saveGeneration;
    [self updateMeta:_pendingText ? @{@"text": _pendingText} : nil completion:^(BOOL saved) {
        if (generation == self->_saveGeneration) self->_pendingText = nil;
        if (completion) completion(saved);
    }];
}

- (void)recordingNotAttached {
    _createdForRecording = NO;
    _recordingStatus = SGL(@"settings.pixie.probe.report_save_failed", @"Could not save the report.");
    [self reloadList];
    if (SGDiagnosticsCanPresentFrom(self)) reportAlert(self.title, _recordingStatus);
}

- (void)recordingSaved:(NSString *)name {
    if (_deleted) return;
    _createdForRecording = NO;
    _recordingStatus = SGL(@"settings.report.recording.saved", @"Recording saved to this report.");
    [self reloadList];
    if (self.viewIfLoaded.window) [self requestTrim:name minimum:SGBugTrimMinDuration];
}

- (void)presentTrimForRecording:(NSString *)name {
    [self requestTrim:name minimum:0];
}

- (void)requestTrim:(NSString *)name minimum:(NSTimeInterval)minimum {
    if (_deleted || !_identifier || !name.length) return;
    NSURL *url = [reportFolder(_identifier) URLByAppendingPathComponent:name];
    NSUInteger request = ++_trimRequest;
    SGBugTrimLoadDurations(@[url], ^(NSDictionary<NSURL *, NSNumber *> *durations) {
        if (self->_deleted || request != self->_trimRequest || SGReportRecordingActive() || !SGDiagnosticsCanPresentFrom(self)) return;
        if (durations[url].doubleValue > minimum) [self showTrim:url];
        else if (!minimum) {
            [self reloadList];
            reportAlert(self.title, SGL(@"settings.report.trim.error.invalid", @"Could not read this recording."));
        }
    });
}

- (void)showTrim:(NSURL *)url {
    __weak SGReportPage *weakSelf = self;
    [SGBugTrimPage presentFrom:self recordingURL:url onComplete:^(BOOL didTrim) {
        if (!didTrim) return;
        SGReportPage *strongSelf = weakSelf;
        if (!strongSelf || strongSelf->_deleted) return;
        strongSelf->_recordingStatus = SGL(@"settings.report.trim.saved", @"Trimmed recording saved.");
        [strongSelf reloadList];
    }];
}

- (void)deleteRecordingNamed:(NSString *)name {
    if (_deleted || !_identifier || !name.length) return;
    _trimRequest++;
    NSString *identifier = _identifier;
    dispatch_async(reportQueue(), ^{ removeRecording(identifier, name); });
    [self reloadList];
}

- (void)recordingFailed:(NSString *)message {
    if (_deleted) return;
    if (_createdForRecording && !SGReportRecordingActive()) {
        _createdForRecording = NO;
        NSString *identifier = _identifier;
        NSUInteger generation = _saveGeneration;
        [self updateMeta:nil completion:^(BOOL valid) {
            if (!valid || generation != self->_saveGeneration || [sg_recordingReport isEqual:identifier] ||
                firstLine(self->_meta[@"text"]) || recordingsIn(self->_meta).count) return;
            if ([NSFileManager.defaultManager removeItemAtURL:reportFolder(identifier) error:nil]) {
                self->_identifier = nil;
                self->_meta = nil;
                [self reloadList];
            }
        }];
    }
    if (message.length) reportAlert(SGL(@"settings.report.recording.failed.title", @"Could not record the screen"), message);
    [self reloadList];
}

- (void)reloadList {
    NSUInteger generation = ++_listGeneration;
    NSString *identifier = _identifier;
    dispatch_async(reportQueue(), ^{
        NSArray *reports = allReports();
        NSDictionary *current = nil;
        for (NSDictionary *entry in reports) {
            if ([entry[@"id"] isEqual:identifier]) {
                current = entry[@"meta"];
                break;
            }
        }
        NSMutableArray *urls = [NSMutableArray array];
        for (NSString *name in recordingsIn(current)) {
            [urls addObject:[reportFolder(identifier) URLByAppendingPathComponent:name]];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_deleted || generation != self->_listGeneration || self->_identifier != identifier) return;
            self->_reports = reports;
            if (current) [self applyMeta:current];
            self->_recordingNames = recordingsIn(current);
            self->_durations = nil;
            [self.tableView reloadData];
            UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
            if (!urls.count) return;
            SGBugTrimLoadDurations(urls, ^(NSDictionary<NSURL *, NSNumber *> *durations) {
                if (self->_deleted || generation != self->_listGeneration || self->_identifier != identifier) return;
                self->_durations = durations;
                NSMutableArray *names = [NSMutableArray array];
                for (NSURL *url in urls) if (durations[url]) [names addObject:url.lastPathComponent];
                self->_recordingNames = names;
                [self.tableView reloadData];
            });
        });
    });
}

// ---- actions ----

- (void)record {
    if (_deleted) return;
    NSUInteger request = ++_trimRequest;
    [self saveText:^(BOOL saved) {
        if (!saved || self->_deleted || request != self->_trimRequest || self.isBeingDismissed) return;
        RPScreenRecorder *recorder = readyRecorder(self);
        if (!recorder) return;
        BOOL newReport = !self->_identifier;
        NSString *identifier = [self ensureReport];
        if (!identifier) return;
        self->_createdForRecording = newReport;
        [self reloadList];
        startReportRecording(recorder, identifier, self);
    }];
}

- (void)send {
    if (_deleted || _sending || !SGDiagnosticsCanPresentFrom(self)) return;
    _sending = YES;
    [self saveText:^(BOOL saved) {
        if (!saved || !SGDiagnosticsCanPresentFrom(self)) {
            self->_sending = NO;
            return;
        }
        [self exportReport];
    }];
}

- (void)exportReport {
    [self reloadList];
    // Nothing written and nothing recorded: there is no report to make on disk just to say so.
    if (!_identifier) {
        _sending = NO;
        reportAlert(SGL(@"settings.report.share.empty.title", @"Nothing to send yet"),
                    SGL(@"settings.report.share.empty.message", @"Write what went wrong, record the screen, or both."));
        return;
    }
    NSURL *folder = reportFolder(_identifier);
    SGExportDiagnosticsToURL([folder URLByAppendingPathComponent:kDiagnosticsFile], ^(NSError *error) {
        if (self->_deleted || !self->_identifier || !SGDiagnosticsCanPresentFrom(self) || error) {
            self->_sending = NO;
            if (error && !self->_deleted && SGDiagnosticsCanPresentFrom(self))
                reportAlert(SGL(@"settings.mod.share_diagnostics.title", @"Share diagnostics"), error.localizedDescription);
            return;
        }
        [self updateMeta:nil completion:^(BOOL valid) {
            self->_sending = NO;
            if (valid && SGDiagnosticsCanPresentFrom(self)) [self shareFolder:folder];
        }];
    });
}

- (void)shareFolder:(NSURL *)folder {
    NSString *text = _meta[@"text"] ?: @"";
    BOOL hasText = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0;
    NSMutableArray *items = [NSMutableArray array];
    if (hasText) [items addObject:text];
    NSURL *diagnostics = [folder URLByAppendingPathComponent:kDiagnosticsFile];
    if ([NSFileManager.defaultManager fileExistsAtPath:diagnostics.path]) [items addObject:diagnostics];
    for (NSString *name in recordingsIn(_meta)) {
        NSURL *url = [folder URLByAppendingPathComponent:name];
        if ([NSFileManager.defaultManager fileExistsAtPath:url.path]) [items addObject:url];
    }
    if (!items.count) {
        reportAlert(SGL(@"settings.report.share.empty.title", @"Nothing to send yet"),
                    SGL(@"settings.report.share.empty.message", @"Write what went wrong, record the screen, or both."));
        return;
    }
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
    UIPopoverPresentationController *popover = sheet.popoverPresentationController;
    if (popover) {
        // iPad needs a source; the row that was tapped, else the page's own view.
        popover.sourceView = _shareFrom ?: self.view;
        popover.sourceRect = _shareFrom ? _shareFrom.bounds : CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    }
    __weak SGReportPage *weakSelf = self;
    sheet.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *returned, NSError *error) {
        if (!completed) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGReportPage *page = weakSelf;
            if (!page || page->_deleted || !page->_identifier) return;
            [page updateMeta:@{@"shared": isoNow()} completion:^(BOOL saved) {
                if (saved) [page reloadList];
            }];
        });
    };
    SGPresentDark(sheet);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)closeReport {
    UINavigationController *nav = self.navigationController;
    if (nav.topViewController == self && [nav popViewControllerAnimated:YES]) return;
    UIViewController *presenter = nav ? nav.presentingViewController : self.presentingViewController;
    [presenter dismissViewControllerAnimated:YES completion:nil];
}

- (void)deleteReport {
    // A report not yet on disk has no folder of its own: reportFolder(nil) would name every report's.
    if (!_identifier.length) {
        [self closeReport];
        return;
    }
    // The recorder writes into this report's folder when it stops: deleting it now would leave it writing
    // into a folder that is gone, or the folder coming back with only a recording in it.
    NSString *recordingReport = sg_recordingReport;
    if (sg_recordingState != SGReportRecordingIdle && [recordingReport isEqualToString:_identifier]) {
        reportAlert(SGL(@"settings.report.delete.recording.title", @"Recording in progress"),
                    SGL(@"settings.report.delete.recording.message", @"Stop the recording, then delete the report."));
        return;
    }
    NSUInteger recordings = recordingsIn(_meta).count;
    NSString *message = recordings
        ? [NSString stringWithFormat:SGL(@"settings.report.delete.alert.message_recordings", @"Its text, diagnostics and %lu recording(s) are removed from this phone. This cannot be undone."), (unsigned long)recordings]
        : SGL(@"settings.report.delete.alert.message", @"Its text and diagnostics are removed from this phone. This cannot be undone.");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.report.delete.alert.title", @"Delete this report?")
                                                                  message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.report.delete.alert.action", @"Delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        // Set before the folder goes: viewWillDisappear: saves the text, and that save would make it again.
        self->_deleted = YES;
        [NSFileManager.defaultManager removeItemAtURL:reportFolder(self->_identifier) error:nil];
        [self closeReport];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)openReport:(NSDictionary *)entry {
    NSString *identifier = entry[@"id"];
    if ([identifier isEqualToString:_identifier]) return;
    [self saveText:nil];
    for (UIViewController *controller in self.navigationController.viewControllers) {
        if (![controller isKindOfClass:SGReportPage.class]) continue;
        SGReportPage *page = (SGReportPage *)controller;
        if (![page->_identifier isEqualToString:identifier]) continue;
        if (!page->_deleted) [self.navigationController popToViewController:page animated:YES];
        return;
    }
    SGReportPage *page = [[SGReportPage alloc] initWithReport:identifier];
    [page applyMeta:entry[@"meta"]];
    [self.navigationController pushViewController:page animated:YES];
}

// ---- the table ----

- (NSArray<NSString *> *)currentRecordings {
    return _recordingNames ?: @[];
}

- (NSDictionary *)metaForRow:(NSInteger)row {
    return row >= 0 && row < (NSInteger)_reports.count ? _reports[(NSUInteger)row] : nil;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return SGReportSectionCount;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case SGReportSectionText: return 1;
        case SGReportSectionActions: return 2;
        case SGReportSectionRecordings: return (NSInteger)[self currentRecordings].count;
        case SGReportSectionList: return (NSInteger)_reports.count;
        default: return _identifier ? 1 : 0;   // a report with nothing on disk yet cannot be deleted
    }
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case SGReportSectionText: return SGL(@"settings.report.what.title", @"What went wrong");
        case SGReportSectionRecordings:
            return [self currentRecordings].count ? SGL(@"settings.report.recordings.title", @"Recordings") : nil;
        case SGReportSectionList: return SGL(@"settings.report.list.title", @"Your reports");
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case SGReportSectionText: return SGL(@"settings.report.what.note", @"What you were doing, which song, and what the screen did. It stays on this phone until you send it.");
        case SGReportSectionRecordings:
            return [self currentRecordings].count ? SGL(@"settings.report.recordings.note", @"Tap a recording to preview or trim it. Swipe to remove.") : nil;
        case SGReportSectionList:
            return _reports.count ? nil : SGL(@"settings.report.list.empty", @"No reports on this phone yet.");
        default: return nil;
    }
}

- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    // The text view fills a card of its own; five lines is enough to read what was written and scrolls past.
    return path.section == SGReportSectionText ? 160 : UITableViewAutomaticDimension;
}

- (UITableViewCell *)styleTextCell:(UITableViewCell *)cell {
    cell.backgroundColor = SGCardBackground();
    _text.textColor = SGPagePrimary();
    _text.tintColor = SGGreen();
    _text.keyboardAppearance = SGPageKeyboard();
    _hint.textColor = SGGrey();
    return cell;
}

- (UITableViewCell *)textCell {
    static NSString *const identifier = @"report-text";
    UITableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell) return [self styleTextCell:cell];
    cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    NSString *text = _text.text ?: _meta[@"text"] ?: @"";
    _text = [UITextView new];
    _text.translatesAutoresizingMaskIntoConstraints = NO;
    _text.backgroundColor = UIColor.clearColor;
    _text.font = SGTitleFont();
    _text.textContainerInset = UIEdgeInsetsMake(8, 6, 8, 6);
    _text.text = text;
    _text.delegate = self;
    _text.accessibilityLabel = SGL(@"settings.report.what.title", @"What went wrong");
    [cell.contentView addSubview:_text];
    [NSLayoutConstraint activateConstraints:@[
        [_text.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:10],
        [_text.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-10],
        [_text.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:4],
        [_text.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-4],
    ]];
    _hint = [UILabel new];
    _hint.translatesAutoresizingMaskIntoConstraints = NO;
    _hint.text = SGL(@"settings.report.what.placeholder", @"What went wrong?");
    _hint.font = SGTitleFont();
    _hint.userInteractionEnabled = NO;
    _hint.hidden = _text.text.length > 0;
    [cell.contentView addSubview:_hint];
    [NSLayoutConstraint activateConstraints:@[
        [_hint.leadingAnchor constraintEqualToAnchor:_text.leadingAnchor constant:11],
        [_hint.topAnchor constraintEqualToAnchor:_text.topAnchor constant:8],
        [_hint.trailingAnchor constraintLessThanOrEqualToAnchor:_text.trailingAnchor],
    ]];
    return [self styleTextCell:cell];
}

- (UITableViewCell *)actionCellFor:(UITableView *)table at:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"report-action");
    BOOL record = path.row == 0;
    NSString *title = record ? SGL(@"settings.report.action.record.title", @"Record the screen")
                             : SGL(@"settings.report.action.send.title", @"Send");
    NSString *subtitle;
    if (record) subtitle = _recordingStatus ?: SGL(@"settings.report.action.record.subtitle",
                                                     @"A red Stop floats over Spotify while it records. The recording is saved into this report.");
    else subtitle = SGL(@"settings.report.action.send.subtitle", @"Share the text, the diagnostics and the recordings.");
    SGFillCell(cell, title, subtitle, nil, nil);
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.accessoryView = nil;
    return cell;
}

- (UITableViewCell *)recordingCellFor:(UITableView *)table at:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"report-recording");
    NSArray<NSString *> *recs = [self currentRecordings];
    if (path.row < 0 || path.row >= (NSInteger)recs.count) return cell;
    NSString *name = recs[(NSUInteger)path.row];
    NSURL *url = [reportFolder(_identifier) URLByAppendingPathComponent:name];
    NSTimeInterval duration = _durations[url].doubleValue;
    NSString *title = [NSString stringWithFormat:SGL(@"settings.report.recordings.row_format", @"Recording %lu"),
                       (unsigned long)(path.row + 1)];
    NSString *subtitle = duration > 0.0
        ? [NSString stringWithFormat:SGL(@"settings.report.recordings.detail_format", @"%@ · Tap to trim"), SGBugTrimFormatTime(duration)]
        : SGL(@"settings.report.recordings.tap_trim", @"Tap to trim");
    SGFillCell(cell, title, subtitle, nil, nil);
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.accessoryView = SGChevronView();
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == SGReportSectionText) return [self textCell];
    if (path.section == SGReportSectionActions) return [self actionCellFor:table at:path];
    if (path.section == SGReportSectionRecordings) return [self recordingCellFor:table at:path];
    if (path.section == SGReportSectionDelete) {
        UITableViewCell *cell = SGDequeueCell(table, @"report-delete");
        SGFillCell(cell, SGL(@"settings.report.delete.title", @"Delete report"), nil, SGRed(), nil);
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return cell;
    }
    NSDictionary *entry = [self metaForRow:path.row];
    if (!entry) return SGDequeueCell(table, @"report-row");
    NSDictionary *meta = entry[@"meta"];
    UITableViewCell *cell = SGDequeueCell(table, @"report-row");
    NSString *line = firstLine(meta[@"text"] ?: @"") ?: SGL(@"settings.report.list.none_title", @"(no text)");
    NSString *status = meta[@"shared"]
        ? [NSString stringWithFormat:SGL(@"settings.report.status.shared_format", @"Shared on %@"), dateText(meta[@"shared"])]
        : SGL(@"settings.report.status.saved", @"Saved on this phone");
    NSArray<NSString *> *recordings = recordingsIn(meta);
    NSString *detail = recordings.count
        ? [NSString stringWithFormat:SGL(@"settings.report.list.recordings_format", @"%@ · %lu recording(s)"), status, (unsigned long)recordings.count]
        : status;
    SGFillCell(cell, dateText(meta[@"created"]), [NSString stringWithFormat:@"%@\n%@", line, detail], nil, nil);
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.accessoryView = SGChevronView();
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    [self.view endEditing:YES];
    switch (path.section) {
        case SGReportSectionActions:
            _shareFrom = [table cellForRowAtIndexPath:path];
            if (path.row == 0) [self record]; else [self send];
            break;
        case SGReportSectionRecordings: {
            NSArray<NSString *> *recs = [self currentRecordings];
            if (path.row >= 0 && path.row < (NSInteger)recs.count) {
                [self presentTrimForRecording:recs[(NSUInteger)path.row]];
            }
            break;
        }
        case SGReportSectionList: {
            NSDictionary *entry = [self metaForRow:path.row];
            if (entry) [self openReport:entry];
            break;
        }
        case SGReportSectionDelete:
            [self deleteReport];
            break;
        default:
            break;
    }
}

- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path {
    return path.section == SGReportSectionRecordings;
}

- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete || path.section != SGReportSectionRecordings) return;
    NSArray<NSString *> *recs = [self currentRecordings];
    if (path.row >= 0 && path.row < (NSInteger)recs.count) {
        [self deleteRecordingNamed:recs[(NSUInteger)path.row]];
    }
}

- (void)textViewDidChange:(UITextView *)textView {
    _hint.hidden = textView.text.length > 0;
}

- (void)textViewDidEndEditing:(UITextView *)textView {
    [self saveText:nil];
    [self reloadList];
}

@end

UIViewController *SGReportListPage(void) {
    return [[SGReportPage alloc] initWithReport:nil];
}
