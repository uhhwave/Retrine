#import "../harness-fail.h"
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Podcast.h"
#import "Episode.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/LyricsSources/SGBoundedRequest.h"

static NSString *const show = @"spotify:show:0sf12qNH5qcw8qpgymFOqD";
static NSString *const episode = @"spotify:episode:1234567890123456789012";
static NSString *const music = @"spotify:track:1234567890123456789012";
BOOL (*SGRPodcastPresent)(UIView *);
SGRThemePalette *(*SGRThemeForView)(UIView *);
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRedesignAvailable(void) { return NO; }
BOOL SGEnabled(NSString *key) { return YES; }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return fallback; }
BOOL SGRReduceMotion(void) { return YES; }
BOOL SGRReduceTransparency(void) { return NO; }
UIColor *SGRAccent(void) { return UIColor.systemGreenColor; }
UIColor *SGRSolidGlassFill(void) { return UIColor.darkGrayColor; }
UIColor *SGRFlatControlFill(void) { return UIColor.darkGrayColor; }
NSString *SGL(NSString *key, NSString *english) { return english; }
BOOL SGRPlayerLandscapeCovers(UIWindow *window) { return NO; }
BOOL SGOpenSpotifyURI(NSURL *uri) { return YES; }
NSString *SGURIString(id uri) { return [uri isKindOfClass:NSURL.class] ? [uri absoluteString] : uri; }

@interface TestSnapshot : NSObject
@property id URI;
@property double position, duration, playbackSpeed;
@end
@implementation TestSnapshot
- (id)track { return self; }
@end
@interface SPTPlayerOptionOverrides ()
@property NSNumber *playbackSpeed;
@end
@implementation SPTPlayerOptionOverrides
@end
@interface TestPlayer : NSObject
@property TestSnapshot *state;
@property double sought;
@property NSNumber *requested;
@end
@implementation TestPlayer
- (void)seekTo:(double)value { self.sought = value; }
- (id)setOptions:(SPTPlayerOptionOverrides *)options loggingParams:(id)logging {
    self.requested = options.playbackSpeed;
    return nil;
}
@end
static TestPlayer *player;
static TestSnapshot *snapshot;
static NSHashTable *observers;
id SGPlayer(void) { return player; }
SPTPlayerState *SGPlayerState(void) { return (id)snapshot; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) { [observers addObject:observer]; }
static void publish(void) {
    for (id<SGPlayerStateObserver> observer in observers.allObjects) {
        if ([observer respondsToSelector:@selector(playerStateDidReport:)]) [observer playerStateDidReport:SGPlayerState()];
        [observer playerStateDidChange:SGPlayerState()];
    }
}

static BOOL missing;
NSDictionary *SGSpclientCurrentHeaders(void) { return missing ? nil : @{@"Accept":@"application/json"}; }
NSURLSessionDataTask *SGBoundedRequestTask(NSURLRequest *request, NSTimeInterval timeout,
                                           void (^reply)(NSData *, NSURLResponse *, NSError *)) {
    HARNESS_CHECK([request.URL.absoluteString isEqual:@"https://spclient.wg.spotify.com/transcript-read-along/v2/episode/1234567890123456789012?format=json"]);
    NSDictionary *fixture = @{@"section":@[
        @{@"startMs":@30000, @"title":@{@"title":@"Finale"}},
        @{@"startMs":@0, @"title":@{@"title":@"Intro"}},
        @{@"startMs":@0, @"text":@{@"sentence":@{@"text":@"Hello"}}},
        @{@"startMs":@"14500", @"text":@{@"sentence":@{@"text":@"Second line"}}},
        @{@"startMs":@23000, @"text":@{@"sentence":@{@"text":@"Goodbye"}}},
        @{@"startMs":@-1, @"title":@{@"title":@"Invalid"}},
        @{@"startMs":@"bad", @"text":@{@"sentence":@{@"text":@"Invalid"}}},
        NSNull.null, @{@"text":NSNull.null}
    ]};
    reply([NSJSONSerialization dataWithJSONObject:fixture options:0 error:nil],
          [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:200 HTTPVersion:nil headerFields:nil], nil);
    return nil;
}

@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
@implementation _TtC12Element_List18CollectionViewCell @end
@interface _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView : UIView @end
@implementation _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView @end
@interface RetrievalListStructuredData : UIView @end
@implementation RetrievalListStructuredData @end
@interface ExpandableTextView : UIView @end
@implementation ExpandableTextView @end
@interface PodcastPage : UIViewController
@property NSURL *spt_pageURI;
@property UINavigationController *sheet;
@end
@implementation PodcastPage
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(void (^)(void))done {
    self.sheet = (id)vc;
    vc.view.frame = self.view.bounds;
    [vc.view layoutIfNeeded];
    [self.sheet.topViewController loadViewIfNeeded];
    if (done) done();
}
@end
UIView *SGRAlbumPageOf(UIView *cell) {
    for (UIView *v = cell.superview; v; v = v.superview)
        if ([v.accessibilityIdentifier isEqual:@"CreativeWorkPlatform.CreativeWorkTemplateView"]) return v;
    return nil;
}
static UIView *find(UIView *root, NSString *identifier) {
    return SGFirstView(root, ^BOOL(UIView *view) { return [view.accessibilityIdentifier isEqual:identifier]; });
}
static id kind(UIView *root, Class cls) {
    return SGFirstView(root, ^BOOL(UIView *view) { return [view isKindOfClass:cls]; });
}
static void tap(UIView *view) {
    UIView *hit = [view.window hitTest:[view convertPoint:CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds))
                                                   toView:view.window] withEvent:nil];
    HARNESS_CHECK([hit isDescendantOfView:view]);
    [(UIControl *)view sendActionsForControlEvents:UIControlEventTouchUpInside];
}
static void pages(PodcastPage *page) {
    page.spt_pageURI = [NSURL URLWithString:show];
    page.view.accessibilityIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:page.view.bounds];
    [page.view addSubview:scroll];
    scroll.contentSize = CGSizeMake(390, 1600);
    scroll.contentOffset = CGPointMake(0, 160);
    UICollectionViewCell *cell = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:CGRectMake(0, 300, 390, 132)];
    UIView *row = [[RetrievalListStructuredData alloc] initWithFrame:cell.bounds];
    [cell.contentView addSubview:row];
    UIButton *play = [[UIButton alloc] initWithFrame:CGRectMake(322, 78, 48, 48)];
    play.accessibilityIdentifier = @"header-play-button";
    [row addSubview:play];
    UIView *menu = [UIView new];
    menu.accessibilityIdentifier = @"Components.UI.ContextMenuButton-1234567890123456789012";
    [row addSubview:menu];
    UIImageView *image = [[UIImageView alloc] initWithFrame:CGRectMake(16, 8, 112, 64)];
    [row addSubview:image];
    UIButton *link = [[UIButton alloc] initWithFrame:CGRectMake(144, 8, 190, 44)];
    [row addSubview:link];
    __weak PodcastPage *owner = page;
    [link addAction:[UIAction actionWithHandler:^(UIAction *action) {
        owner.spt_pageURI = [NSURL URLWithString:[owner.spt_pageURI.absoluteString isEqual:show] ? episode : show];
    }] forControlEvents:UIControlEventTouchUpInside];
    [scroll addSubview:cell];
    [cell layoutIfNeeded];
    UIView *card = find(cell, @"podcast.card");
    HARNESS_CHECK(card && card.layer.cornerRadius > 0 && !card.userInteractionEnabled);
    HARNESS_CHECK(!CGRectIntersectsRect(image.frame, link.frame) && !play.hidden && !play.layer.mask);
    tap(play);
    UIProgressView *progress = kind(card, UIProgressView.class);
    UILabel *status = kind(card, UILabel.class);
    HARNESS_CHECK([status.text isEqual:@"2:00"] && !status.hidden);
    snapshot.position = 30;
    publish();
    HARNESS_CHECK([status.text isEqual:@"1:30 left"] && !status.hidden && progress.progress == .25);
    snapshot.position = 120;
    publish();
    HARNESS_CHECK([status.text isEqual:@"Played"] && progress.progress == 1);
    tap(link);
    HARNESS_CHECK([page.spt_pageURI.absoluteString isEqual:episode]);
    [cell setNeedsLayout]; [cell layoutIfNeeded];
    HARNESS_CHECK(find(cell, @"podcast.card") && !cell.clipsToBounds);

    UICollectionViewCell *detail = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:CGRectMake(0, 450, 390, 80)];
    UIView *text = [[ExpandableTextView alloc] initWithFrame:detail.bounds];
    [detail.contentView addSubview:text];
    UIButton *expand = [[UIButton alloc] initWithFrame:CGRectMake(240, 30, 120, 40)];
    [text addSubview:expand];
    __weak UIView *target = detail;
    [expand addAction:[UIAction actionWithHandler:^(UIAction *action) {
        CGRect frame = target.frame;
        frame.size.height = frame.size.height == 80 ? 220 : 80;
        target.frame = frame;
        [target layoutIfNeeded];
    }] forControlEvents:UIControlEventTouchUpInside];
    [scroll addSubview:detail];
    [detail layoutIfNeeded];
    tap(expand);
    HARNESS_CHECK(find(detail, @"podcast.card").frame.size.height == 216 && !text.clipsToBounds);
    tap(expand);
    HARNESS_CHECK(find(detail, @"podcast.card").frame.size.height == 76);
    tap(link);
    HARNESS_CHECK([page.spt_pageURI.absoluteString isEqual:show] && scroll.contentOffset.y == 160);
    [detail setNeedsLayout]; [detail layoutIfNeeded];
    HARNESS_CHECK(find(detail, @"podcast.card") && !find(detail, @"podcast.card").userInteractionEnabled);
    page.spt_pageURI = [NSURL URLWithString:@"spotify:album:1234567890123456789012"];
    [cell setNeedsLayout]; [cell layoutIfNeeded];
    HARNESS_CHECK(!find(cell, @"podcast.card"));
    [scroll removeFromSuperview];
}

static unsigned char alphaAt(UIView *root, CGFloat x, CGFloat y) {
    unsigned char pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    CGContextScaleCTM(context, 2, 2);
    CGContextTranslateCTM(context, -x, -y);
    [root.layer renderInContext:context];
    CGContextRelease(context);
    return pixel[3];
}

static void collapsedShow(PodcastPage *owner) {
    owner.spt_pageURI = [NSURL URLWithString:show];
    UIView *page = [[_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView alloc] initWithFrame:owner.view.bounds];
    page.accessibilityIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";
    UIView *tab = [[UIView alloc] initWithFrame:page.bounds];
    tab.accessibilityIdentifier = @"CreativeWorkPlatform.Tab";
    [page addSubview:tab];
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:tab.bounds];
    list.accessibilityIdentifier = @"PCFFTabLayoutViewController.containerScrollView";
    UIScrollView *overlay = [[UIScrollView alloc] initWithFrame:tab.bounds];
    overlay.accessibilityIdentifier = @"PCFFTabLayoutViewController.overlayScrollView";
    overlay.userInteractionEnabled = NO;
    for (UIScrollView *scroll in @[list, overlay]) {
        scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        scroll.contentSize = CGSizeMake(390, 1800);
        if (@available(macCatalyst 26.0, *)) scroll.topEdgeEffect.hidden = YES;
        [tab addSubview:scroll];
    }
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 91)];
    bar.accessibilityIdentifier = @"CreativeWorkPlatform.HeaderNavigationBar";
    [page addSubview:bar];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(100, 47, 190, 44)];
    title.text = @"Morning Brew Daily";
    [bar addSubview:title];
    UIButton *tabs = [[UIButton alloc] initWithFrame:CGRectMake(0, 91, 100, 44)];
    [tabs setTitle:@"Episodes" forState:UIControlStateNormal];
    tabs.backgroundColor = UIColor.blueColor;
    [tab addSubview:tabs];
    [owner.view addSubview:page];
    for (NSInteger i = 0; i < 2; ++i) {
        UICollectionViewCell *cell = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:CGRectMake(0, 300 + i * 150, 390, 140)];
        UIView *content = i ? [[RetrievalListStructuredData alloc] initWithFrame:cell.bounds] : [[UIView alloc] initWithFrame:cell.bounds];
        UILabel *row = [[UILabel alloc] initWithFrame:CGRectMake(100, 0, 250, 60)];
        row.text = i ? @"Morning episode" : @"Introducing Morning Brew Daily";
        row.backgroundColor = UIColor.redColor;
        [content addSubview:row];
        [cell.contentView addSubview:content];
        [list addSubview:cell];
        [cell layoutIfNeeded];
        if (i) HARNESS_CHECK(find(cell, @"podcast.card"));
    }
    CALayer *original = [CALayer layer];
    original.frame = tab.bounds;
    original.backgroundColor = UIColor.blackColor.CGColor;
    tab.layer.mask = original;
    [page setNeedsLayout];
    [page layoutIfNeeded];
    HARNESS_CHECK(tab.layer.mask == original && alphaAt(page, 194, 330) == 255);
    for (NSNumber *offset in @[@261, @411]) {
        list.contentOffset = CGPointMake(0, offset.doubleValue);
        overlay.contentOffset = list.contentOffset;
        [page layoutIfNeeded];
        HARNESS_CHECK(CGRectGetMidY(title.frame) == 69 && !title.hidden);
        HARNESS_CHECK(alphaAt(page, 330, 69) == 0 && alphaAt(page, 330, 90) == 0);
        HARNESS_CHECK(alphaAt(page, 330, 91) == 255 && alphaAt(page, 24, 91) == 255);
        tap(tabs);
        if (@available(macCatalyst 26.0, *)) HARNESS_CHECK(overlay.topEdgeEffect.hidden && list.topEdgeEffect.hidden);
    }
    overlay.contentOffset = list.contentOffset = CGPointZero;
    HARNESS_CHECK(tab.layer.mask == original);
    overlay.contentOffset = list.contentOffset = CGPointMake(0, 261);
    owner.spt_pageURI = [NSURL URLWithString:episode];
    [page setNeedsLayout]; [page layoutIfNeeded];
    HARNESS_CHECK(tab.layer.mask == original);
    overlay.contentOffset = CGPointMake(0, 411);
    HARNESS_CHECK(tab.layer.mask == original);
    owner.spt_pageURI = [NSURL URLWithString:show];
    [page setNeedsLayout]; [page layoutIfNeeded];
    HARNESS_CHECK(tab.layer.mask != original);
    [page removeFromSuperview];
    HARNESS_CHECK(tab.layer.mask == original);
}

static void transport(void) {
    SGREpisode *session = SGREpisode.current;
    double cases[][3] = {{0,0,15}, {4,0,19}, {42,27,57}, {115,100,120}, {-9,0,15}, {130,105,120}};
    for (NSUInteger i = 0; i < sizeof(cases)/sizeof(cases[0]); ++i) {
        snapshot.position = cases[i][0];
        [session skipForward:NO];
        HARNESS_CHECK(player.sought == cases[i][1]);
        [session skipForward:YES];
        HARNESS_CHECK(player.sought == cases[i][2]);
    }
    player.sought = -1;
    snapshot.position = NAN;
    [session skipForward:YES];
    snapshot.position = 30;
    for (NSNumber *duration in @[@0, @(-4), @(NAN), @(INFINITY)]) {
        snapshot.duration = duration.doubleValue;
        [session skipForward:NO];
    }
    HARNESS_CHECK(player.sought == -1);
    snapshot.duration = 120;
    HARNESS_CHECK(([session.speeds isEqual:@[@0.5,@0.75,@1,@1.25,@1.5,@1.75,@2,@2.5,@3]]));
    for (NSNumber *speed in session.speeds) {
        [session selectSpeed:speed];
        HARNESS_CHECK([player.requested isEqual:speed]);
    }
    [session selectSpeed:@4];
    HARNESS_CHECK([player.requested isEqual:@3]);
    player.requested = nil;
    player.state = [TestSnapshot new];
    player.state.URI = music;
    player.state.duration = 240;
    [session selectSpeed:@1];
    [session skipForward:YES];
    HARNESS_CHECK(!SGREpisode.current && !player.requested && player.sought == -1);
    player.state = snapshot;
}

static UITableViewCell *cellAt(UITableView *table, NSInteger row) {
    [table layoutIfNeeded];
    UITableViewCell *cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]];
    HARNESS_CHECK(cell);
    return cell;
}
static UIButton *speedButton(UIViewController *sheet) {
    return (id)SGFirstView(sheet.view, ^BOOL(UIView *view) {
        return [view isKindOfClass:UIButton.class] && ((UIButton *)view).menu.children.count;
    });
}

static UIAction *preset(UIButton *button, NSString *title) {
    for (UIAction *item in button.menu.children)
        if ([item.title isEqual:title]) return item;
    HARNESS_FAIL(@"Missing speed %@", title);
}

static NSTimer *sheetClock(UIViewController *sheet) {
    return [sheet valueForKey:@"clock"];
}

static void checkClock(UIViewController *sheet, UITableView *list) {
    [sheet viewDidAppear:NO];
    NSTimer *first = sheetClock(sheet);
    HARNESS_CHECK(first.valid && first.timeInterval == 0.25);
    [sheet viewDidAppear:NO];
    NSTimer *second = sheetClock(sheet);
    HARNESS_CHECK(!first.valid && second.valid);

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    UIApplication *app = UIApplication.sharedApplication;
    UIScene *scene = sheet.view.window.windowScene;
    [center postNotificationName:UIApplicationWillResignActiveNotification object:app];
    HARNESS_CHECK(!second.valid && !sheetClock(sheet));
    snapshot.position = 0;
    [second fire];
    publish();
    HARNESS_CHECK(cellAt(list, 1).accessibilityTraits & UIAccessibilityTraitSelected);
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:app];
    NSTimer *resumed = sheetClock(sheet);
    HARNESS_CHECK(resumed.valid && (cellAt(list, 0).accessibilityTraits & UIAccessibilityTraitSelected));
    snapshot.position = 14.5;
    [resumed fire];
    HARNESS_CHECK(cellAt(list, 1).accessibilityTraits & UIAccessibilityTraitSelected);

    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:app];
    HARNESS_CHECK(!resumed.valid && !sheetClock(sheet));
    [sheet viewDidAppear:NO];
    HARNESS_CHECK(!sheetClock(sheet));
    snapshot.position = 0;
    sheet.view.hidden = YES;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:app];
    HARNESS_CHECK(!sheetClock(sheet) && (cellAt(list, 1).accessibilityTraits & UIAccessibilityTraitSelected));
    sheet.view.hidden = NO;
    [sheet viewDidAppear:NO];
    NSTimer *visible = sheetClock(sheet);
    HARNESS_CHECK(visible.valid);
    [center postNotificationName:UISceneWillDeactivateNotification object:scene];
    HARNESS_CHECK(!visible.valid && !sheetClock(sheet));
    snapshot.position = 14.5;
    [center postNotificationName:UIApplicationWillResignActiveNotification object:app];
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:app];
    HARNESS_CHECK(!sheetClock(sheet));
    [center postNotificationName:UISceneDidActivateNotification object:scene];
    NSTimer *activated = sheetClock(sheet);
    HARNESS_CHECK(activated.valid && (cellAt(list, 1).accessibilityTraits & UIAccessibilityTraitSelected));
    [sheet viewDidDisappear:NO];
    HARNESS_CHECK(!activated.valid && !sheetClock(sheet));
    snapshot.position = 0;
    [center postNotificationName:UIApplicationWillResignActiveNotification object:app];
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:app];
    HARNESS_CHECK(!sheetClock(sheet) && (cellAt(list, 1).accessibilityTraits & UIAccessibilityTraitSelected));
    snapshot.position = 14.5;
    [sheet viewDidAppear:NO];
}

// UIKit can retain the controller in deferred appearance blocks past CATransaction completion.
@interface SheetRelease : NSObject
@property (copy) dispatch_block_t completion;
@end
@implementation SheetRelease
- (void)dealloc {
    dispatch_async(dispatch_get_main_queue(), _completion);
}
@end

static void checkClockRelease(UIView *host, Class sheetClass) {
    UIViewController *sheet = [sheetClass new];
    [sheet setValue:SGREpisode.current forKey:@"episode"];
    __weak UIViewController *released = sheet;
    [host addSubview:sheet.view];
    [sheet viewDidAppear:NO];
    NSTimer *timer = sheetClock(sheet);
    HARNESS_CHECK(timer.valid);
    SheetRelease *release = [SheetRelease new];
    // Removing the view first would let viewDidDisappear invalidate the clock before dealloc.
    UIView *view = sheet.view;
    release.completion = ^{
        HARNESS_CHECK(!released && !timer.valid);
        [view removeFromSuperview];
        puts("Podcast checks: PASS");
        fflush(stdout);
        exit(0);
    };
    static char releaseKey;
    objc_setAssociatedObject(sheet, &releaseKey, release, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void checkSheet(PodcastPage *owner) {
    UIViewController *sheet = owner.sheet.topViewController;
    [sheet.view layoutIfNeeded];
    UITableView *list = kind(sheet.view, UITableView.class);
    HARNESS_CHECK([list numberOfRowsInSection:0] == 3);
    UITableViewCell *cue = [list.dataSource tableView:list cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    HARNESS_CHECK(cue.accessibilityTraits & UIAccessibilityTraitSelected);
    UIButton *speed = speedButton(sheet);
    HARNESS_CHECK(snapshot.playbackSpeed == 1.25 && [speed.currentTitle isEqual:@"1×"] && !player.requested);
    HARNESS_CHECK(preset(speed, @"1×").state == UIMenuElementStateOn && preset(speed, @"1.25×").state == UIMenuElementStateOff);
    HARNESS_CHECK(!sheetClock(sheet));
    [owner.view addSubview:owner.sheet.view];
    [owner.sheet.view layoutIfNeeded];
    HARNESS_CHECK([((UIListContentConfiguration *)cellAt(list, 0).contentConfiguration).text isEqual:@"Hello"]);
    HARNESS_CHECK(cellAt(list, 1).accessibilityTraits & UIAccessibilityTraitSelected);
    checkClock(sheet, list);
    UISearchBar *search = kind(sheet.view, UISearchBar.class);
    search.text = @"SECOND";
    [search.delegate searchBar:search textDidChange:search.text];
    HARNESS_CHECK([list numberOfRowsInSection:0] == 1);
    [list.delegate tableView:list didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    HARNESS_CHECK(player.sought == 14.5);
    snapshot.position = 40;
    publish();
    HARNESS_CHECK(!(cellAt(list, 0).accessibilityTraits & UIAccessibilityTraitSelected));
    search.text = @"";
    [search.delegate searchBar:search textDidChange:search.text];
    UISegmentedControl *sections = (id)sheet.navigationItem.titleView;
    sections.selectedSegmentIndex = 1;
    [sections sendActionsForControlEvents:UIControlEventValueChanged];
    HARNESS_CHECK([list numberOfRowsInSection:0] == 2 && (cellAt(list, 1).accessibilityTraits & UIAccessibilityTraitSelected));
    HARNESS_CHECK([((UIListContentConfiguration *)cellAt(list, 1).contentConfiguration).text isEqual:@"Finale"]);
    [list.delegate tableView:list didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    HARNESS_CHECK(player.sought == 30);
    UIButton *back = (id)find(sheet.view, @"gobackward.15");
    [back sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(player.sought == 25);
    [preset(speed, @"1.5×") performWithSender:speed target:nil];
    HARNESS_CHECK([player.requested isEqual:@1.5]);
    snapshot.playbackSpeed = player.requested.doubleValue;
    player.requested = nil;
    publish();
    HARNESS_CHECK(snapshot.playbackSpeed == 1.875 && [speed.currentTitle isEqual:@"1.5×"]);
    snapshot.playbackSpeed = 1.6500000000000001;
    publish();
    HARNESS_CHECK([speed.currentTitle isEqual:@"1.65×"]);
    snapshot.playbackSpeed = nextafter(1.75, 2);
    publish();
    HARNESS_CHECK([speed.currentTitle isEqual:@"1.75×"] && preset(speed, @"1.75×").state == UIMenuElementStateOn);
    snapshot.playbackSpeed = 0;
    publish();
    HARNESS_CHECK([speed.currentTitle isEqual:@"1.75×"] && speed.enabled && !player.requested);
    NSTimer *playing = sheetClock(sheet);
    HARNESS_CHECK(playing.valid);
    snapshot.URI = music;
    publish();
    HARNESS_CHECK(sheet.view.hidden && !SGRPodcastPresent(owner.view));
    HARNESS_CHECK(!playing.valid && !sheetClock(sheet));
    sheet.view.hidden = NO;
    [sheet viewDidAppear:NO];
    HARNESS_CHECK(sheet.view.hidden && !sheetClock(sheet));
    [back sendActionsForControlEvents:UIControlEventTouchUpInside];
    [list.delegate tableView:list didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    HARNESS_CHECK(player.sought == 25 && !player.requested);
    [owner.sheet.view removeFromSuperview];
    owner.sheet = nil;
    for (NSString *uri in @[show, @"spotify:episode:", @"spotify:local:123", @"spotify:episode:123456789012345678901/"]) {
        snapshot.URI = uri;
        HARNESS_CHECK(!SGRPodcastPresent(owner.view));
    }
    snapshot.URI = episode;
    missing = YES;
    HARNESS_CHECK(SGRPodcastPresent(owner.view));
    UIButton *paused = speedButton(owner.sheet.topViewController);
    HARNESS_CHECK([paused.currentTitle isEqual:@"1×"] && paused.enabled && paused.menu.children.count);
    HARNESS_CHECK(!sheetClock(owner.sheet.topViewController));
    [preset(paused, @"0.75×") performWithSender:paused target:nil];
    HARNESS_CHECK([player.requested isEqual:@0.75]);
    UITableView *empty = kind(owner.sheet.topViewController.view, UITableView.class);
    HARNESS_CHECK([((UILabel *)empty.backgroundView).text isEqual:@"No transcript is available for this episode."]);
    checkClockRelease(owner.view, sheet.class);
}

@interface PodcastScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation PodcastScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [PodcastPage new];
    [self.window makeKeyAndVisible];
}
- (void)sceneDidBecomeActive:(UIScene *)scene {
    self.window.bounds = CGRectMake(0, 0, 390, 844);
    self.window.traitOverrides.displayScale = 2;
    PodcastPage *owner = (id)self.window.rootViewController;
    owner.view.frame = self.window.bounds;
    observers = [NSHashTable weakObjectsHashTable];
    snapshot = [TestSnapshot new];
    player = [TestPlayer new];
    player.state = snapshot;
    snapshot.URI = [NSURL URLWithString:episode];
    snapshot.duration = 120;
    snapshot.playbackSpeed = 1;
    pages(owner);
    collapsedShow(owner);
    transport();
    snapshot.position = 14.5;
    HARNESS_CHECK(SGRPodcastPresent(owner.view));
    dispatch_async(dispatch_get_main_queue(), ^{ checkSheet(owner); });
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
