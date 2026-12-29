#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SponsorBlock/SponsorBlock.h"
#import "Shared/SponsorBlock/SGSponsorBlockContribute.h"
#import "Shared/SponsorBlock/SGSponsorBlockEditor.h"

static NSString *server, *playing;
static NSString *const episode = @"0123456789ABCDEFGHIJKL";

@interface FakeState : NSObject
@property (nonatomic) BOOL isPaused;
@property (nonatomic) double position, positionAsOfTimestamp;
@end
@implementation FakeState
- (double)duration { return 600; }
- (id)track { return self; }
- (NSString *)trackTitle { return playing; }
- (NSString *)URI { return playing ? [@"spotify:episode:" stringByAppendingString:playing] : @"spotify:track:other"; }
@end

static FakeState *state;
SPTPlayerState *SGPlayerState(void) { return (id)state; }
id SGPlayer(void) { return nil; }
NSString *SGURIString(id uri) { return uri; }
void SGSponsorBlockReload(NSString *key) {}
UIColor *SGSponsorBlockCategoryColor(NSString *category) { return UIColor.systemGreenColor; }
NSArray<NSString *> *SGSponsorBlockCategoryTitles(void) { return SGSponsorBlockCategories(); }
NSString *SGL(NSString *key, NSString *english) { return english; }
UIColor *SGGreen(void) { return UIColor.systemGreenColor; }
UIColor *SGAccentMark(void) { return UIColor.systemOrangeColor; }
BOOL SGAccessibilityTextSize(void) { return UIContentSizeCategoryIsAccessibilityCategory(UIApplication.sharedApplication.preferredContentSizeCategory); }
UIViewController *SGTopController(void) {
    UIViewController *top = UIApplication.sharedApplication.delegate.window.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    return top;
}
void SGPresentDark(UIViewController *controller) {}
UIVisualEffect *SGGlassEffect(void) { return [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]; }
void SGShapeGlass(UIView *glass, CGFloat radius, BOOL capsule) { glass.layer.cornerRadius = radius; }
void SGPresentAfterMenu(UIViewController *controller) { [SGTopController() presentViewController:controller animated:YES completion:nil]; }
void SGKeepGlassReadableThen(UIView *surface, UIVisualEffectView *glass, void (^turned)(UIView *surface, BOOL dimmed)) {}
void SGMeasureBehind(UIView *view, CGRect part) {}
void SGStopBehind(UIView *view) {}
CGRect SGMirrored(UIView *host, CGRect rect) { return rect; }

// The notice the editor finds by name; its last title is kept for the checks.
static NSString *noticed;
@interface SGGlassNotice : NSObject
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol;
@end
@implementation SGGlassNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol { noticed = title; }
@end

static void check(BOOL passed, NSString *what) {
    if (passed) return;
    fprintf(stderr, "FAIL %s\n", what.UTF8String);
    exit(1);
}

static void waitFor(NSString *what, BOOL (^ready)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!ready()) {
        check(limit.timeIntervalSinceNow > 0, what);
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
}

static id findView(UIView *root, BOOL (^is)(UIView *)) {
    if (is(root)) return root;
    for (UIView *sub in root.subviews) {
        id found = findView(sub, is);
        if (found) return found;
    }
    return nil;
}

static NSString *cellText(UITableViewCell *cell) {
    UIListContentConfiguration *content = (id)cell.contentConfiguration;
    return [NSString stringWithFormat:@"%@|%@", content.text, content.secondaryText ?: @""];
}

static UINavigationController *sheet(void) {
    UIViewController *top = UIApplication.sharedApplication.delegate.window.rootViewController.presentedViewController;
    return [top isKindOfClass:UINavigationController.class] ? (id)top : nil;
}

static UITableViewController *editor(void) { return (id)sheet().viewControllers.firstObject; }

static void openEditor(NSString *key) {
    UIViewController *root = UIApplication.sharedApplication.delegate.window.rootViewController;
    if (root.presentedViewController) [root dismissViewControllerAnimated:NO completion:nil];
    waitFor(@"dismissed", ^BOOL{ return !root.presentedViewController && !root.transitionCoordinator; });
    playing = key;
    SGSponsorBlockShowContribute();
    waitFor(@"editor presented", ^BOOL{ return editor().viewIfLoaded.window && !sheet().transitionCoordinator; });
    sheet().sheetPresentationController.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge;
    [editor().tableView layoutIfNeeded];
}

static void storeDraft(NSString *key, NSString *category, double start, double end) {
    SGSponsorBlockDraft *draft = [SGSponsorBlockDraft new];
    draft.category = category;
    draft.start = start;
    draft.end = end;
    SGSponsorBlockSaveDraft(draft, key);
}

static void tap(UITableViewController *page, NSInteger section, NSInteger row) {
    check(row < [page.tableView numberOfRowsInSection:section], @"row present");
    [page tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
}

static UITableViewController *review(void) {
    UITableViewController *page = editor();
    for (NSInteger row = 0; row < [page.tableView numberOfRowsInSection:1]; row++) {
        UITableViewCell *cell = [page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:1]];
        if ([cellText(cell) hasPrefix:@"Review and submit"]) {
            tap(page, 1, row);
            break;
        }
    }
    waitFor(@"review visible", ^BOOL{ return sheet().topViewController != page && sheet().topViewController.viewIfLoaded.window && !sheet().transitionCoordinator; });
    return (id)sheet().topViewController;
}

static UIButton *nowButton(void) {
    UITableView *table = editor().tableView;
    [table layoutIfNeeded];
    UITableViewCell *cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    return findView(cell.accessoryView ?: cell, ^BOOL(UIView *view) { return [view isKindOfClass:UIButton.class]; });
}

static NSDictionary *mockLast(void) {
    NSData *data = [NSData dataWithContentsOfURL:[NSURL URLWithString:[server stringByAppendingString:@"/_last"]]];
    check(data != nil, @"mock available");
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

static void waitForResult(NSString *title) {
    waitFor(title, ^BOOL{
        UIViewController *top = SGTopController();
        return [top isKindOfClass:UIAlertController.class] && [top.title isEqual:title] && !top.transitionCoordinator;
    });
    check(!sheet().modalInPresentation && sheet().interactivePopGestureRecognizer.enabled, @"sheet free after send");
}

static void checkNotLive(void) {
    storeDraft(episode, @"sponsor", 10, 20);
    state.position = 50;
    openEditor(episode);
    waitFor(@"Now enabled", ^BOOL{ return nowButton().enabled; });
    for (NSString *other in @[@"", @"1111111111111111111111"]) {
        UIButton *now = nowButton();
        playing = other.length ? other : nil;
        [now sendActionsForControlEvents:UIControlEventTouchUpInside];
        waitFor(@"Now disabled", ^BOOL{ return nowButton() && !nowButton().enabled; });
        check(SGSponsorBlockDrafts(episode).firstObject.start == 10, @"stale button cannot mark");
        playing = episode;
        waitFor(@"Now re-enabled", ^BOOL{ return nowButton().enabled; });
    }
    UITableViewController *confirm = review();
    playing = nil;
    tap(confirm, 1, 0);
    waitFor(@"stale confirmation closed", ^BOOL{ return sheet().topViewController == editor() && !sheet().transitionCoordinator; });
    check(!mockLast().count && !SGSponsorBlockUserID(server), @"no POST or identity before explicit current submission");
}

static void checkSending(void) {
    NSString *slow = @"slow000000000000000000";
    storeDraft(slow, @"sponsor", 10, 20);
    storeDraft(slow, @"intro", 30, 40);
    openEditor(slow);
    NSInteger before = [mockLast()[@"count"] integerValue];
    noticed = nil;
    UITableViewController *confirm = review();
    tap(confirm, 1, 0);
    tap(confirm, 1, 0);
    check(confirm.navigationItem.hidesBackButton && sheet().modalInPresentation && !sheet().interactivePopGestureRecognizer.enabled,
          @"while sending: no back button, back swipe or swipe down");
    [sheet() popViewControllerAnimated:NO];
    tap(editor(), 2, 0);
    tap(review(), 1, 0);
    [sheet() popViewControllerAnimated:NO];
    playing = episode;
    check([NSData dataWithContentsOfURL:[NSURL URLWithString:[server stringByAppendingString:@"/_release"]]] != nil, @"release response");
    waitFor(@"Segment submitted", ^BOOL{ return [noticed isEqualToString:@"Segment submitted"]; });
    check(!sheet().modalInPresentation && sheet().interactivePopGestureRecognizer.enabled, @"sheet free after send");
    NSDictionary *post = mockLast();
    check([post[@"count"] integerValue] == before + 1 && [post[@"body"][@"videoID"] isEqual:slow], @"only original episode sent once");
    check(SGSponsorBlockDrafts(slow).count == 1 && SGSponsorBlockDrafts(slow).firstObject.start == 10, @"only accepted draft deleted");
    check([editor().tableView numberOfRowsInSection:2] == 0, @"open editor dropped sent draft");
}

static void checkOutcomes(void) {
    for (NSArray *outcome in @[@[@"refuse4090000000000000", @"Submission Refused"], @[@"drop000000000000000000", @"Submission Not Confirmed"]]) {
        storeDraft(outcome[0], @"sponsor", 10, 20);
        openEditor(outcome[0]);
        NSInteger before = [mockLast()[@"count"] integerValue];
        tap(review(), 1, 0);
        waitForResult(outcome[1]);
        check(SGSponsorBlockDrafts(outcome[0]).count == 1, @"draft stays");
        check([mockLast()[@"count"] integerValue] == before + 1, @"no automatic retry");
    }
}

static void checkAccessibility(void) {
    openEditor(episode);
    check(editor().navigationItem.leftBarButtonItem.enabled, @"leading Close button");
    UILabel *clock = findView(editor().tableView.tableHeaderView, ^BOOL(UIView *view) { return [view isKindOfClass:UILabel.class]; });
    check(clock && clock.bounds.size.height >= floor(clock.font.lineHeight), @"clock not cut");
    for (NSArray *wanted in @[@[@2, @"Category"], @[@3, @"Action"]]) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:[wanted[0] integerValue] inSection:1];
        UIButton *button = (id)[editor() tableView:editor().tableView cellForRowAtIndexPath:path].accessoryView;
        check([button.accessibilityLabel isEqualToString:wanted[1]] && button.accessibilityValue.length, @"named menu button");
        check([button.tintColor isEqual:UIColor.systemOrangeColor], @"menu uses the active accent");
    }
}

static void checkToast(SGSponsorBlockSegment *segment) {
    NSString *message = @"Ein gesponserter Abschnitt in dieser Podcast-Folge wurde übersprungen.";
    __block BOOL undone = NO;
    UITraitCollection *large = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge];
    [large performAsCurrentTraitCollection:^{
        check(SGSponsorBlockShowToast(segment, message, @"Rückgängig", ^{ undone = YES; }), @"show translated toast");
    }];
    UIWindow *window = SGTopController().view.window;
    UILabel *label = findView(window, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqual:message];
    });
    UIButton *button = findView(window, ^BOOL(UIView *view) {
        return [view isKindOfClass:UIButton.class] && [((UIButton *)view).currentTitle isEqual:@"Rückgängig"];
    });
    check(label && button && label.superview == button.superview, @"toast message and action are visible together");
    CGRect needed = [label textRectForBounds:CGRectMake(0, 0, label.bounds.size.width, CGFLOAT_MAX) limitedToNumberOfLines:0];
    check(needed.size.height <= label.bounds.size.height && !CGRectIntersectsRect(label.frame, button.frame), @"full message fits beside action");
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    check(undone && !label.window, @"Undo acts and dismisses");
}

static void checkActions(void) {
    NSMutableArray *rows = [NSMutableArray array];
    UITableViewController *page = editor();
    waitFor(@"four submitted segments", ^BOOL{ return [page.tableView numberOfRowsInSection:3] == 4; });
    for (NSInteger row = 0; row < [page.tableView numberOfRowsInSection:3]; row++) {
        [rows addObject:cellText([page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:3]])];
    }
    NSString *all = [rows componentsJoinedByString:@"; "];
    check([all containsString:@"Mute · "] && [all containsString:@"Whole episode"] && [all containsString:@"Skip · "], @"all actions");
    __block NSArray *fetched;
    SGSponsorBlockFetchSegments(episode, [NSSet setWithArray:SGSponsorBlockCategories()], NO, ^(NSArray *segments) { fetched = segments; });
    waitFor(@"playback fetch", ^BOOL{ return fetched != nil; });
    check(fetched.count == 2 && [[fetched valueForKey:@"actionType"] isEqualToArray:@[@"skip", @"skip"]], @"playback gets Skip only");
    __block NSArray<SGSponsorBlockSegment *> *saved;
    SGSponsorBlockSavedSegments(episode, [NSSet setWithArray:SGSponsorBlockCategories()], ^(NSArray *segments) { saved = segments; });
    waitFor(@"saved playback answer", ^BOOL{ return saved != nil; });
    check(saved.count == 2 && saved.firstObject.start == 60 && saved.firstObject.end == 90 &&
          [saved.firstObject.uuid isEqual:@"mock-sponsor-skip"] && [saved.lastObject.category isEqual:@"selfpromo"], @"saved skip segments");
    saved = nil;
    SGSponsorBlockSavedSegments(episode, [NSSet setWithObject:@"intro"], ^(NSArray *segments) { saved = segments; });
    waitFor(@"other category selection", ^BOOL{ return saved != nil; });
    check(!saved.count, @"saved segments cannot cross category selections");
    checkToast(fetched.firstObject);
    UITableViewCell *row0 = [page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:3]];
    UIButton *menuButton = findView(row0, ^BOOL(UIView *view) { return [view isKindOfClass:UIButton.class]; });
    check(menuButton.menu.children.count > 0, @"segment row carries vote menu");
    check(!mockLast().count, @"opening a vote sends nothing");
}

static void voteWrong(NSString *kind, NSString *result, BOOL asNotice, NSInteger remaining) {
    openEditor(episode);
    UITableViewController *page = editor();
    waitFor(@"vote list loaded", ^BOOL { return [page.tableView numberOfRowsInSection:3] == 4; });
    NSInteger row = 0;
    for (; row < 4; row++) {
        NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:3];
        if ([cellText([page tableView:page.tableView cellForRowAtIndexPath:path]) containsString:kind]) break;
    }
    noticed = nil;
    UITableViewCell *cell = [page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:3]];
    UIButton *button = findView(cell, ^BOOL(UIView *view) { return [view isKindOfClass:UIButton.class]; });
    UIAction *wrong = nil;
    for (UIMenuElement *element in button.menu.children) {
        if ([element isKindOfClass:UIAction.class] && [element.title isEqualToString:@"This segment is wrong"]) wrong = (UIAction *)element;
    }
    check(wrong != nil, @"wrong vote available");
    UIControl *host = [UIControl new];
    [host addAction:wrong forControlEvents:UIControlEventPrimaryActionTriggered];
    [host sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    if (asNotice) waitFor(result, ^BOOL { return [noticed isEqualToString:result]; });
    else waitFor(result, ^BOOL { return [SGTopController().title isEqual:result]; });
    waitFor(@"server result reflected in open editor", ^BOOL { return [page.tableView numberOfRowsInSection:3] == remaining; });
}

static void checkID(void) {
    NSString *plus = [NSUUID.UUID.UUIDString stringByAppendingString:@"+"];
    check(SGSponsorBlockSetUserID(plus, server), @"pasted ID kept");
    check(![NSUserDefaults.standardUserDefaults.dictionaryRepresentation.description containsString:plus], @"not in preferences");
    check([SGSponsorBlockUserID(server) isEqualToString:plus], @"read back");
    __block BOOL done = NO;
    SGSponsorBlockSend(SGSponsorBlockVoteRequest(server, @"uuid", SGSponsorBlockVoteRight, nil, @"harness"), ^(NSString *problem, BOOL answered) {
        check(!problem && answered, @"vote accepted");
        done = YES;
    });
    waitFor(@"vote completion", ^BOOL{ return done; });
    check([mockLast()[@"query"][@"userID"] isEqualToString:plus], @"plus reaches server");
    SGSponsorBlockResetUserID(server);
    check(!SGSponsorBlockUserID(server), @"Reset ID removes it");
}

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    self.window.traitOverrides.displayScale = 2;
    [self.window makeKeyAndVisible];
    [NSNotificationCenter.defaultCenter addObserverForName:UISceneDidActivateNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        static BOOL started;
        if (started) return;
        started = YES;
        [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
            [defaults removePersistentDomainForName:NSBundle.mainBundle.bundleIdentifier];
            [defaults setObject:server forKey:SGKeySponsorBlockServer];
            check([server isEqual:SGSponsorBlockServer()], @"loopback mock only");
            check(SGSponsorBlockForgetUserIDs(), @"clean test Keychain");
            state = [FakeState new];
            playing = episode;
            [defaults setBool:YES forKey:SGKeySponsorBlock];
            SGPrefsChanged();
            check(!SGSponsorBlockContributeAvailable(), @"off by default");
            [defaults setBool:YES forKey:SGKeySponsorBlockContribute];
            SGPrefsChanged();
            checkNotLive();
            checkAccessibility();
            checkActions();
            checkID();
            checkOutcomes();
            checkSending();
            voteWrong(@"Mute · ", @"Vote Not Confirmed", NO, 4);
            voteWrong(@"Skip · ", @"Vote sent", YES, 3);
            check(SGSponsorBlockForgetUserIDs(), @"clear test Keychain");
            puts("PASS SponsorBlock editor");
            fflush(stdout);
            exit(0);
        }];
    }];
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        server = argc > 1 ? @(argv[1]) : @"";
        check([[NSURL URLWithString:server].host isEqual:@"127.0.0.1"], @"loopback only");
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
    }
}
