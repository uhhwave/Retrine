#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/Player/QueueToast.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "../harness-wait.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Native/Album/Album.h"

static BOOL still, solid;
static NSDictionary *prefs;
static NSTimeInterval delay;
NSInteger SGInt(NSString *key, NSInteger fallback) { return prefs[key] ? [prefs[key] integerValue] : fallback; }
BOOL SGFlag(NSString *key, BOOL fallback) { return prefs[key] ? [prefs[key] boolValue] : fallback; }

@implementation SGGlassNotice (NoticeClock)
- (void)performSelector:(SEL)selector withObject:(id)object afterDelay:(NSTimeInterval)interval inModes:(NSArray *)modes {
    if (selector == NSSelectorFromString(@"dismiss")) delay = interval;
    [super performSelector:selector withObject:object afterDelay:interval inModes:modes];
}
@end
BOOL HarnessReduceMotion(void) { return still; }
BOOL HarnessReduceTransparency(void) { return solid; }
BOOL SGRedesignAvailable(void) { return NSClassFromString(@"UIGlassEffect") != Nil; }
static NSString *albumURI;
BOOL SGRedesignedUI(void) { return !albumURI; }
BOOL SGHidden(NSString *key) { return SGFlag(key, NO); }
BOOL SGNativeUI(void) { return YES; }
static dispatch_block_t updatePreferences;
void SGObserveNativePreferences(dispatch_block_t refresh) {
    updatePreferences = refresh;
    refresh();
}
void SGArtistProfileMarkSource(UIView *view) {}
id SGPlayer(void) { return nil; }
void SGSpclientHeaders(void (^use)(NSDictionary *)) { HARNESS_FAIL(@"unexpected headers request"); }
NSURLSessionDataTask *SGBoundedRequestTask(NSURLRequest *request, NSTimeInterval timeout,
    void (^done)(NSData *, NSURLResponse *, NSError *)) { HARNESS_FAIL(@"unexpected network request"); }

@interface SGAlbumQueuePage : NSObject
@end
@implementation SGAlbumQueuePage
+ (NSString *)albumURI:(id)controller { return albumURI; }
@end

@interface _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView : UIView @end
@implementation _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView @end

static BOOL disabledDownload;
@interface _TtC24ContextMenu_InternalImpl25ContextMenuViewController : UITableViewController
@property (nonatomic, copy) NSString *nativeTitle;
@property (nonatomic, copy) dispatch_block_t dismissed;
@end
@implementation _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; }
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; }
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return 1; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [UITableViewCell new];
    cell.textLabel.text = self.nativeTitle;
    if ([self.nativeTitle isEqual:@"다운로드"]) {
        UIControl *action = [[UIControl alloc] initWithFrame:cell.contentView.bounds];
        action.accessibilityIdentifier = @"0";
        action.accessibilityLabel = @"다운로드, Premium";
        action.enabled = !disabledDownload;
        cell.textLabel.textColor = [UIColor colorWithWhite:1 alpha:disabledDownload ? 1 : 0.5];
        [cell.contentView addSubview:action];
    }
    return cell;
}
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(dispatch_block_t)completion {
    HARNESS_CHECK(!self.dismissed);
    self.dismissed = completion;
}
@end

static _TtC24ContextMenu_InternalImpl25ContextMenuViewController *openSheet(UIView *button, NSString *nativeTitle, UIView *footer) {
    SGAlbumQueueMarkSource(button);
    _TtC24ContextMenu_InternalImpl25ContextMenuViewController *sheet = [_TtC24ContextMenu_InternalImpl25ContextMenuViewController new];
    sheet.nativeTitle = nativeTitle;
    sheet.tableView.frame = CGRectMake(0, 0, 320, 400);
    sheet.tableView.tableFooterView = footer;
    [sheet.tableView reloadData];
    [sheet viewWillAppear:NO];
    [sheet viewDidLayoutSubviews];
    return sheet;
}

static UIControl *headerButton(UIStackView *stack, NSString *identifier) {
    UIView *wrapper = [UIView new];
    UIControl *button = [UIControl new];
    button.accessibilityIdentifier = identifier;
    [wrapper addSubview:button];
    [stack addArrangedSubview:wrapper];
    return button;
}

static void checkAlbumMenu(UIWindow *window) {
    albumURI = @"spotify:album:4eLPsYPBmXABThSJ821sqY";
    UIView *page = [_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView new];
    page.frame = window.bounds;
    page.accessibilityIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";
    [window.rootViewController.view addSubview:page];
    UIStackView *stack = [[UIStackView alloc] initWithFrame:CGRectMake(0, 0, 100, 48)];
    stack.distribution = UIStackViewDistributionFillEqually;
    stack.accessibilityIdentifier = @"CreativeWorkPlatform.Header";
    [page addSubview:stack];
    UIControl *source = headerButton(stack, @"DownloadButton.Granular.None");
    UIControl *more = headerButton(stack, @"Components.UI.ContextMenuButton-4eLPsYPBmXABThSJ821sqY");
    void (^layout)(void) = ^{
        updatePreferences();
        [stack setNeedsLayout];
        [stack layoutIfNeeded];
        [stack.superview layoutIfNeeded];
    };
    [page layoutIfNeeded];
    HARNESS_CHECK(!source.superview.hidden && more.superview.frame.size.width == 50);
    prefs = @{SGKeyAlbumDownloadMenu: @YES};
    updatePreferences();
    HARNESS_CHECK(source.superview.hidden && !more.superview.hidden && more.superview.frame.size.width == 100);
    prefs = @{SGKeyAlbumDownloadMenu: @NO};
    updatePreferences();
    HARNESS_CHECK(!source.superview.hidden && more.superview.frame.size.width == 50);
    HARNESS_CHECK(!openSheet(more, @"Share", nil).tableView.tableFooterView);
    prefs = @{SGKeyAlbumDownloadMenu: @YES};
    updatePreferences();
    HARNESS_CHECK(source.superview.hidden);
    HARNESS_CHECK(!openSheet(more, @"다운로드", nil).tableView.tableFooterView);
    [page layoutIfNeeded];
    HARNESS_CHECK(source.superview.hidden);
    disabledDownload = YES;
    HARNESS_CHECK(!openSheet(more, @"다운로드", nil).tableView.tableFooterView);
    [page layoutIfNeeded];
    HARNESS_CHECK(!source.superview.hidden);
    disabledDownload = NO;
    HARNESS_CHECK(!openSheet(more, @"다운로드", nil).tableView.tableFooterView);
    [page layoutIfNeeded];
    HARNESS_CHECK(source.superview.hidden);
    UIControl *track = [UIControl new];
    track.accessibilityIdentifier = @"Components.UI.ContextMenuButton-5673WA8EEUSPx1ir26lhGW";
    [page addSubview:track];
    HARNESS_CHECK(!openSheet(track, @"Share", nil).tableView.tableFooterView);
    __block NSUInteger fired = 0;
    __weak UIControl *weakSource = source;
    [source addAction:[UIAction actionWithHandler:^(UIAction *action) {
        HARNESS_CHECK(weakSource.superview.hidden);
        fired++;
    }] forControlEvents:UIControlEventTouchUpInside];
    _TtC24ContextMenu_InternalImpl25ContextMenuViewController *states = openSheet(more, @"Share", nil);
    NSArray *controls = states.tableView.tableFooterView.subviews;
    HARNESS_CHECK(controls.count == 1);
    UIControl *download = controls.firstObject;
    HARNESS_CHECK([download.accessibilityIdentifier isEqual:@"spotifyglass.albumDownload"]);
    HARNESS_CHECK([download.accessibilityLabel isEqual:@"다운로드"]);
    // Mount only the footer, so no layout callback on the sheet can supply the new state.
    UIView *liveFooter = states.tableView.tableFooterView;
    states.tableView.tableFooterView = nil;
    [page addSubview:liveFooter];
    for (NSArray *pair in @[@[@"Waiting", @"다운로드 취소"], @[@"Error", @"다운로드 다시 시도"],
                            @[@"Downloading", @"다운로드 취소"]]) {
        source.accessibilityIdentifier = [@"DownloadButton.Granular." stringByAppendingString:pair.firstObject];
        HARNESS_AWAIT([download.accessibilityLabel isEqual:pair.lastObject]);
    }
    source.accessibilityIdentifier = @"DownloadButton.Granular.Downloaded";
    [download sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(!states.dismissed && !fired);
    HARNESS_AWAIT([download.accessibilityLabel isEqual:@"다운로드 삭제"]);
    [liveFooter removeFromSuperview];

    source.accessibilityIdentifier = @"DownloadButton.Granular.Downloading";
    _TtC24ContextMenu_InternalImpl25ContextMenuViewController *finishing = openSheet(more, @"Share", nil);
    download = (id)finishing.tableView.tableFooterView.subviews.firstObject;
    HARNESS_CHECK([download.accessibilityLabel isEqual:@"다운로드 취소"]);
    [download sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(finishing.dismissed && !fired);
    source.accessibilityIdentifier = @"DownloadButton.Granular.Downloaded";
    finishing.dismissed();
    HARNESS_CHECK(!fired);
    prefs = @{SGKeyAlbumDownloadMenu: @YES, SGKeyFakePremium: @YES};
    _TtC24ContextMenu_InternalImpl25ContextMenuViewController *both = openSheet(more, @"Share", nil);
    controls = both.tableView.tableFooterView.subviews;
    HARNESS_CHECK(controls.count == 2 && [[controls.lastObject accessibilityIdentifier] isEqual:@"spotifyglass.albumQueue"]);
    download = controls.firstObject;
    [download sendActionsForControlEvents:UIControlEventTouchUpInside];
    [download sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(!fired && both.dismissed);
    both.dismissed();
    HARNESS_CHECK(fired == 1);
    controls = openSheet(more, @"다운로드", nil).tableView.tableFooterView.subviews;
    HARNESS_CHECK(controls.count == 1 && [[controls.firstObject accessibilityIdentifier] isEqual:@"spotifyglass.albumQueue"]);
    _TtC24ContextMenu_InternalImpl25ContextMenuViewController *changed = openSheet(more, @"Add to Queue", nil);
    controls = changed.tableView.tableFooterView.subviews;
    HARNESS_CHECK(controls.count == 1 && [[controls.firstObject accessibilityIdentifier] isEqual:@"spotifyglass.albumDownload"]);
    [controls.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
    albumURI = @"spotify:album:3OxfaVgvTxUTy7276t7SPU";
    HARNESS_CHECK(changed.dismissed);
    changed.dismissed();
    HARNESS_CHECK(fired == 1);
    albumURI = @"spotify:album:4eLPsYPBmXABThSJ821sqY";
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 42)];
    HARNESS_CHECK(openSheet(more, @"Share", footer).tableView.tableFooterView == footer);
    layout();
    HARNESS_CHECK(!source.superview.hidden);
    openSheet(more, @"Share", nil);
    layout();
    HARNESS_CHECK(source.superview.hidden);
    prefs = @{SGKeyAlbumDownloadMenu: @YES, SGHideAlbumMore: @YES, SGHideAlbumDownload: @YES};
    layout();
    HARNESS_CHECK(!source.superview.hidden && more.superview.hidden);
    [page removeFromSuperview];
    albumURI = nil;
    prefs = nil;
    updatePreferences();
    puts("Album menu: live Native toggle and spacing, Premium row enabled/disabled, live states, stale tap and dismissal guards, queue, duplicates, track, footer, conflicts and single deferred activation passed");
}

@interface SGAlbumQueueRow : UIControl
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, weak) UIViewController *menu;
@end

@interface PhoneWindow : UIWindow
@property (nonatomic, strong) UILayoutGuide *phoneSafeArea;
@end
@implementation PhoneWindow
- (UILayoutGuide *)safeAreaLayoutGuide { return self.phoneSafeArea ?: super.safeAreaLayoutGuide; }
@end

static UIView *find(UIView *root, Class type) {
    if ([root isKindOfClass:type]) return root;
    if ([root isKindOfClass:UIVisualEffectView.class]) return nil;
    for (UIView *child in root.subviews) {
        UIView *match = find(child, type);
        if (match) return match;
    }
    return nil;
}

static SGGlassNotice *show(UIWindow *window, NSString *title, NSString *detail) {
    [SGGlassNotice showIn:window title:title detail:detail symbol:@"checkmark.circle.fill"];
    [window layoutIfNeeded];
    SGGlassNotice *notice = nil;
    for (UIView *child in window.subviews) {
        if (![child isKindOfClass:SGGlassNotice.class]) continue;
        HARNESS_CHECK(!notice);
        notice = (SGGlassNotice *)child;
    }
    HARNESS_CHECK([notice.accessibilityLabel hasPrefix:title]);
    HARNESS_CHECK(CGRectContainsRect(CGRectInset(window.safeAreaLayoutGuide.layoutFrame, 0, 110), notice.frame));
    HARNESS_CHECK([window hitTest:notice.center withEvent:nil] == window.rootViewController.view);
    return notice;
}

static void checkText(SGGlassNotice *notice, BOOL rtl) {
    UILabel *label = (UILabel *)find(notice, UILabel.class);
    UIImageView *icon = (UIImageView *)find(notice, UIImageView.class);
    HARNESS_CHECK(icon.image.isSymbolImage);
    CGRect glyph = [icon convertRect:icon.bounds toView:notice];
    CGRect text = [label convertRect:label.bounds toView:notice];
    if (rtl ? CGRectGetMinX(glyph) <= CGRectGetMaxX(text) : CGRectGetMaxX(glyph) >= CGRectGetMinX(text))
        HARNESS_FAIL(@"RTL=%d glyph %@ text %@", rtl, NSStringFromCGRect(glyph), NSStringFromCGRect(text));
    HARNESS_CHECK(CGRectContainsRect(notice.bounds, text));
    HARNESS_CHECK(text.size.height > label.font.lineHeight);
    HARNESS_CHECK([label sizeThatFits:CGSizeMake(text.size.width, CGFLOAT_MAX)].height <= text.size.height);
}

static void checkSuccess(PhoneWindow *window) {
    prefs = @{SGKeyStock: @YES};
    SGShowQueueConfirmation(window, @"2 songs");
    SGGlassNotice *stock = (SGGlassNotice *)find(window, SGGlassNotice.class);
    HARNESS_CHECK(stock && !stock.userInteractionEnabled && delay == 2.5);
    CGSize size = stock.bounds.size;
    prefs = @{SGKeyQueueToastStyle: @1, SGKeyQueueToastSeconds: @3, SGKeyQueueToastSwipe: @YES};
    SGShowQueueConfirmation(window, @"2 songs");
    SGGlassNotice *compact = (SGGlassNotice *)find(window, SGGlassNotice.class);
    HARNESS_CHECK(compact.bounds.size.width < size.width && compact.bounds.size.height < size.height);
    HARNESS_CHECK(compact.userInteractionEnabled && delay == 3);
    UISwipeGestureRecognizer *down = (UISwipeGestureRecognizer *)compact.gestureRecognizers.firstObject;
    HARNESS_CHECK(down.direction == UISwipeGestureRecognizerDirectionDown);
    [NSObject cancelPreviousPerformRequestsWithTarget:compact selector:NSSelectorFromString(@"dismiss") object:nil];
    down.state = UIGestureRecognizerStateRecognized;
    HarnessWhen(@"queue swipe", ^BOOL{ return !compact.superview; }, ^{
        prefs = @{SGKeyQueueToastSeconds: @1};
        SGShowQueueConfirmation(window, nil);
        SGGlassNotice *liked = (SGGlassNotice *)find(window, SGGlassNotice.class);
        HARNESS_CHECK(liked && !liked.userInteractionEnabled && delay == 1);
        HarnessWhen(@"liked queue confirmation expires", ^BOOL{ return !liked.superview; }, ^{
            puts("Glass notice: stock, errors, queue suppression, compact, swipe and duration passed");
            exit(0);
        });
    });
}

static void checkNotice(PhoneWindow *window) {
    prefs = @{SGKeyQueueToastStyle: @2, SGKeyQueueToastSeconds: @1, SGKeyQueueToastSwipe: @YES};
    SGAlbumQueueRow *row = [[SGAlbumQueueRow alloc] initWithFrame:CGRectZero];
    row.menu = window.rootViewController;
    row.uri = @"spotify:album:4eLPsYPBmXABThSJ821sqY";
    [row sendActionsForControlEvents:UIControlEventTouchUpInside];
    SGGlassNotice *failure = (SGGlassNotice *)find(window, SGGlassNotice.class);
    UILabel *title = (UILabel *)find(failure, UILabel.class);
    UIImageView *symbol = (UIImageView *)find(failure, UIImageView.class);
    HARNESS_CHECK([title.text isEqual:@"Spotify 대기열이 아직 준비되지 않았어요."]);
    HARNESS_CHECK([symbol.image isEqual:[UIImage systemImageNamed:@"exclamationmark.circle"]]);
    HARNESS_CHECK(!failure.userInteractionEnabled && delay == 4);
    SGShowQueueConfirmation(window, nil);
    SGShowQueueConfirmation(window, @"2 songs");
    HARNESS_CHECK(find(window, SGGlassNotice.class) == failure);
    printf("Album queue failure: %s (exclamationmark.circle)\n", title.text.UTF8String);

    NSString *english = @"Couldn’t confirm the selection was queued. Check the queue before trying again.";
    SGGlassNotice *first = show(window, english, nil);
    checkText(first, NO);
    HARNESS_CHECK(show(window, english, nil) == first);
    window.traitOverrides.layoutDirection = UITraitEnvironmentLayoutDirectionRightToLeft;
    SGGlassNotice *second = show(window, @"대기열에 곡을 추가했는지 확인할 수 없어요. 다시 시도하기 전에 대기열을 확인해 주세요.", nil);
    HARNESS_CHECK(!first.superview);
    checkText(second, YES);
    UIVisualEffectView *glass = (UIVisualEffectView *)find(second, UIVisualEffectView.class);
    HARNESS_CHECK(glass.effect != nil);
    [CATransaction flush];
    HARNESS_CHECK([second.layer animationForKey:@"transform"] != nil);
    HarnessWhen(@"spring settles", ^BOOL{ return ![second.layer animationForKey:@"transform"]; }, ^{
        HARNESS_CHECK([second accessibilityActivate]);
        HARNESS_CHECK(second.superview && [second.layer animationForKey:@"transform"]);
        solid = YES;
        still = YES;
        SGGlassNotice *third = show(window, @"Added to Queue", @"2 songs");
        HARNESS_CHECK(!second.superview);
        HARNESS_CHECK([third.accessibilityLabel isEqual:@"Added to Queue, 2 songs"]);
        UIVisualEffectView *background = (UIVisualEffectView *)find(third, UIVisualEffectView.class);
        HARNESS_CHECK(!background.effect && CGColorGetAlpha(background.backgroundColor.CGColor) == 1);
        [CATransaction flush];
        UIView *content = find(third, UIStackView.class);
        HARNESS_CHECK([content.layer animationForKey:@"opacity"] && ![third.layer animationForKey:@"transform"]);
        HarnessWhen(@"crossfade settles", ^BOOL{ return ![content.layer animationForKey:@"opacity"]; }, ^{
            HARNESS_CHECK([third accessibilityActivate]);
            HARNESS_CHECK([content.layer animationForKey:@"opacity"] && ![third.layer animationForKey:@"transform"]);
            HarnessWhen(@"accessible dismissal", ^BOOL{ return !third.superview; }, ^{
                solid = NO;
                window.traitOverrides.accessibilityContrast = UIAccessibilityContrastHigh;
                SGGlassNotice *last = show(window, @"Added to Queue", @"1 song");
                UIVisualEffectView *surface = (UIVisualEffectView *)find(last, UIVisualEffectView.class);
                HARNESS_CHECK(!surface.effect && [surface.backgroundColor isEqual:UIColor.blackColor]);
                HarnessWhen(@"automatic dismissal", ^BOOL{ return !last.superview; }, ^{
                    puts("Glass notice: presentation, layout, RTL, passthrough, replacement, motion, contrast, transparency and dismissal passed");
                    checkSuccess(window);
                });
            });
        });
    });
}

@interface NoticeScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) PhoneWindow *window;
@end
@implementation NoticeScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    PhoneWindow *window = [[PhoneWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window = window;
    window.traitOverrides.displayScale = 2;
    window.traitOverrides.layoutDirection = UITraitEnvironmentLayoutDirectionLeftToRight;
    window.rootViewController = [UIViewController new];
    [window makeKeyAndVisible];
    UILayoutGuide *safe = [UILayoutGuide new];
    [window addLayoutGuide:safe];
    window.phoneSafeArea = safe;
    [NSLayoutConstraint activateConstraints:@[
        [safe.widthAnchor constraintEqualToConstant:320],
        [safe.centerXAnchor constraintEqualToAnchor:window.centerXAnchor],
        [safe.topAnchor constraintEqualToAnchor:window.topAnchor constant:59],
        [safe.bottomAnchor constraintEqualToAnchor:window.bottomAnchor constant:-34],
    ]];
    dispatch_async(dispatch_get_main_queue(), ^{ checkAlbumMenu(window); checkNotice(window); });
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
