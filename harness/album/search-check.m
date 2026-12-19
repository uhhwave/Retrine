#import "Core/SGCore.h"
#import "../harness-fail.h"

@interface _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView : UIView @end
@implementation _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView @end
@interface _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView : UIView @end
@implementation _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView @end

@interface Touch : NSObject
@property (nonatomic, weak) UIView *view;
@end
@implementation Touch @end

@interface Pull : UIPanGestureRecognizer
@property (nonatomic, weak) id receiver;
@property (nonatomic) SEL action;
@property (nonatomic) CGFloat distance;
@end
@implementation Pull
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if ((self = [super initWithTarget:target action:action])) { _receiver = target; _action = action; }
    return self;
}
- (UIGestureRecognizerState)state { return UIGestureRecognizerStateEnded; }
- (CGPoint)velocityInView:(UIView *)view { return CGPointMake(0, 240); }
- (CGPoint)translationInView:(UIView *)view { return CGPointMake(0, self.distance); }
@end

#define UIPanGestureRecognizer Pull
#import "AlbumSearch.inc"
#undef UIPanGestureRecognizer

@implementation SGAlbumQueuePage
+ (NSString *)albumURI:(UIViewController *)controller { return controller.restorationIdentifier; }
@end
@interface SGLikedTracks : NSObject @end
@implementation SGLikedTracks @end
NSArray *SGLikedPlaylistURIs(UICollectionView *list, id page, NSArray *visible) { HARNESS_FAIL(@"requested playlist"); }
NSString *SGURIString(id value) { HARNESS_FAIL(@"read player queue"); }
NSString *SGL(NSString *key, NSString *english) { return english; }
BOOL SGOpenSpotifyURI(NSURL *url) { HARNESS_FAIL(@"album selection navigated to %@", url); }

@implementation SPTPlayerTrack
- (instancetype)initWithURI:(NSURL *)uri albumURI:(NSURL *)album artistURI:(NSURL *)artist andUID:(NSString *)uid {
    if ((self = [super init])) _URI = uri;
    return self;
}
@end
@interface SPTPlayerContext ()
@property (nonatomic, copy) NSArray<SPTPlayerTrack *> *tracks;
@end
@implementation SPTPlayerContext
+ (instancetype)contextWithTracks:(NSArray *)tracks {
    SPTPlayerContext *context = [self new];
    context.tracks = tracks;
    return context;
}
@end
@interface SPTSkipToTrack ()
@property (nonatomic, strong) NSURL *target;
@end
@implementation SPTSkipToTrack
- (instancetype)initWithTrackURI:(NSURL *)uri {
    if ((self = [super init])) _target = uri;
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
@implementation SPTPlayerOptionOverrides
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
@implementation SPTPlayOptions @end

static SPTPlayerContext *played;
static NSURL *selected;
static NSString *notice;
@implementation SGGlassNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {
    notice = title;
}
@end
@interface Player : NSObject @end
@implementation Player
- (id)playContext:(SPTPlayerContext *)context options:(SPTPlayOptions *)options {
    played = context;
    selected = options.skipTo.target;
    return [NSObject new];
}
@end
static Player *player;
id SGPlayer(void) { return player; }

static SGSpotifyMetadataReply albumReply;
static NSString *const guestTrack = @"spotify:track:0000000000000000000001";

dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply reply) {
    if (!body) {
        HARNESS_CHECK([path isEqual:@"/metadata/4/album/00000000000000000000000000000002?market=from_token"]);
        albumReply = reply;
        return ^{ albumReply = nil; };
    }
    HARNESS_CHECK([path isEqual:@"/extended-metadata/v0/extended-metadata"]);
    NSMutableArray *entries = [NSMutableArray arrayWithObject:SGPBVarint(2, 10)];
    for (SGPBField *entity in SGPBParse(body)) {
        NSArray *fields = SGPBParse(entity.payload);
        NSString *uri = SGPBText(SGPBFirst(fields, 1));
        HARNESS_CHECK(SGPBFirst(SGPBParse(SGPBFirst(fields, 2).payload), 1).varint == 10);
        BOOL guest = [uri isEqual:guestTrack];
        NSMutableArray *track = [NSMutableArray arrayWithArray:@[
            SGPBString(2, guest ? @"Été 서울" : @"Prelude"),
            SGPBBytes(3, SGPBSerialize(@[SGPBString(2, @"Deluxe Collection")])),
            SGPBBytes(4, SGPBSerialize(@[SGPBString(2, @"Lead")]))]];
        if (guest) [track addObject:SGPBBytes(4, SGPBSerialize(@[SGPBString(2, @"Zoë 하늘")]))];
        NSData *payload = SGPBSerialize(@[SGPBString(1, @"type.googleapis.com/spotify.metadata.Track"),
                                         SGPBBytes(2, SGPBSerialize(track))]);
        NSData *entry = SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 200)])),
                                        SGPBString(2, uri), SGPBBytes(3, payload)]);
        [entries addObject:SGPBBytes(3, entry)];
    }
    reply(SGPBSerialize(@[SGPBBytes(2, SGPBSerialize(entries))]), 200, nil);
    return ^{};
}

static void respond(NSArray *discs) {
    SGSpotifyMetadataReply reply = albumReply;
    HARNESS_CHECK(reply);
    albumReply = nil;
    reply([NSJSONSerialization dataWithJSONObject:@{@"disc":discs, @"artist":@[@{@"name":@"Album Artist"}]}
                                         options:0 error:nil], 200, nil);
}

static void await(BOOL (^condition)(void), NSString *reason) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (!condition() && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
    if (!condition()) HARNESS_FAIL(@"%@", reason);
}

static Pull *trigger(UIView *page) {
    for (UIGestureRecognizer *gesture in page.gestureRecognizers)
        if ([gesture isKindOfClass:Pull.class]) return (id)gesture;
    return nil;
}

static UISearchTextField *drag(UIView *page, UIView *origin, CGFloat distance) {
    Pull *pull = trigger(page);
    Touch *touch = [Touch new];
    touch.view = origin;
    pull.distance = distance;
    if (![pull.delegate gestureRecognizer:pull shouldReceiveTouch:(id)touch] ||
        ![pull.delegate gestureRecognizerShouldBegin:pull]) return nil;
    [UIApplication.sharedApplication sendAction:pull.action to:pull.receiver from:pull forEvent:nil];
    return (id)SGFirstView(page.window, ^BOOL(UIView *v) { return [v isKindOfClass:UISearchTextField.class]; });
}

static UISearchTextField *activate(UIView *page, UIView *origin) {
    UISearchTextField *field = drag(page, origin, 175);
    HARNESS_CHECK(field.isFirstResponder);
    return field;
}

static void type(UISearchTextField *field, NSString *text) {
    field.text = text;
    [field sendActionsForControlEvents:UIControlEventEditingChanged];
}

static UITableViewCell *onlyResult(UITableView *table) {
    HARNESS_CHECK([table numberOfRowsInSection:0] == 1);
    return [table.dataSource tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
}

static BOOL neutralTint(UIView *view) {
    CGFloat r, g, b, a;
    UIColor *tint = [view.tintColor resolvedColorWithTraitCollection:view.traitCollection];
    return [tint getRed:&r green:&g blue:&b alpha:&a] && MAX(r, MAX(g, b)) - MIN(r, MIN(g, b)) < 0.02;
}

static BOOL greenAt(UIWindow *window, CGPoint point) {
    uint8_t pixel[4] = {0};
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, sizeof(pixel), rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    CGContextTranslateCTM(context, -point.x, -point.y);
    [window.layer renderInContext:context];
    CGContextRelease(context);
    return pixel[0] == 0 && pixel[1] == 255 && pixel[2] == 0 && pixel[3] == 255;
}

static void checks(UIWindowScene *scene) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *domain = NSBundle.mainBundle.bundleIdentifier;
    NSDictionary *saved = [defaults persistentDomainForName:domain];
    [defaults removePersistentDomainForName:domain];
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.traitOverrides.displayScale = 2;
    window.tintColor = UIColor.greenColor;
    [UIButton appearance].tintColor = UIColor.greenColor;
    [UISearchTextField appearance].tintColor = UIColor.greenColor;
    UIViewController *controller = [UIViewController new];
    UIView *page = [[_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView alloc] initWithFrame:window.bounds];
    controller.view = page;
    UIScrollView *overlay = [[UIScrollView alloc] initWithFrame:page.bounds];
    overlay.accessibilityIdentifier = @"PCFFTabLayoutViewController.overlayScrollView";
    overlay.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    overlay.contentSize = CGSizeMake(390, 2200);
    [page addSubview:overlay];
    UIScrollView *container = [[UIScrollView alloc] initWithFrame:page.bounds];
    container.accessibilityIdentifier = @"PCFFTabLayoutViewController.containerScrollView";
    [page addSubview:container];
    UIView *header = [UIView new], *cover = [UIView new];
    header.accessibilityIdentifier = @"CreativeWorkPlatform.Header";
    [container addSubview:header];
    [header addSubview:cover];
    UIView *wrapper = [[_TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView alloc] initWithFrame:page.bounds];
    [container addSubview:wrapper];
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:wrapper.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.bounces = NO;
    [wrapper addSubview:list];
    UICollectionView *shelf = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[UICollectionViewFlowLayout new]];
    [list addSubview:shelf];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:controller];
    window.rootViewController = navigation;
    [window makeKeyAndVisible];
    [window layoutIfNeeded];
    Pull *pull = trigger(page);
    HARNESS_CHECK(pull && ![pull.delegate gestureRecognizerShouldBegin:pull]);
    controller.restorationIdentifier = @"spotify:album:0000000000000000000002";
    HARNESS_CHECK(!drag(page, cover, 38));
    HARNESS_CHECK(!drag(page, shelf, 175));
    overlay.contentOffset = CGPointMake(0, 120);
    HARNESS_CHECK(!drag(page, list, 175) && !drag(page, cover, 175));
    overlay.contentOffset = CGPointZero;
    HARNESS_CHECK(!albumReply);
    UIControl *play = [[UIControl alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    play.accessibilityIdentifier = @"header-play-button";
    play.backgroundColor = UIColor.greenColor;
    [page addSubview:play];
    NSArray *original = page.subviews;
    CGRect frame = list.frame;
    CGPoint offset = list.contentOffset;
    UIEdgeInsets inset = list.contentInset;
    NSDictionary *single = @{@"track":@[@{@"gid":@"00000000000000000000000000000001"}]};
    UISearchTextField *field = activate(page, cover);
    [window layoutIfNeeded];
    UIView *panel = field.superview;
    UIButton *close = (id)SGFirstView(panel, ^BOOL(UIView *v) { return [v.accessibilityLabel isEqual:@"Cancel"]; });
    HARNESS_CHECK(close && neutralTint(field) && neutralTint(close));
    UINavigationBar *bar = navigation.navigationBar;
    CGFloat barBottom = CGRectGetMaxY([bar convertRect:bar.bounds toView:window]);
    CGFloat panelTop = CGRectGetMinY([panel convertRect:panel.bounds toView:window]);
    HARNESS_CHECK(!bar.hidden && barBottom > 0 && panelTop >= barBottom && panelTop - barBottom <= 16);
    HARNESS_CHECK((!panel.backgroundColor || CGColorGetAlpha(panel.backgroundColor.CGColor) < 1) &&
                  panel.bounds.size.height > 0 && panel.layer.cornerRadius == panel.bounds.size.height / 2);
    HARNESS_CHECK(SGFirstView(panel, ^BOOL(UIView *v) { return [v isKindOfClass:UIVisualEffectView.class] && !v.hidden; }));
    UITableView *table = SGTableIn(field.superview, 4);
    type(field, @"ZOE");
    NSMutableArray *firstDisc = [NSMutableArray array];
    for (unsigned i = 2; i <= 502; i++)
        [firstDisc addObject:@{@"uri":[NSString stringWithFormat:@"spotify:track:%022u", i]}];
    respond(@[@{@"track":firstDisc}, single]);
    await(^BOOL{ return [table numberOfRowsInSection:0] == 1; }, @"second disc guest beyond visible rows");
    HARNESS_CHECK([onlyResult(table).detailTextLabel.text isEqual:@"Lead, Zoë 하늘"]);
    for (NSString *text in @[@"ETE", @"서울", @"하늘"]) {
        type(field, text);
        HARNESS_CHECK([onlyResult(table).textLabel.text isEqual:@"Été 서울"]);
    }
    [field setMarkedText:@"ㅂ" selectedRange:NSMakeRange(1, 0)];
    [field sendActionsForControlEvents:UIControlEventEditingChanged];
    HARNESS_CHECK(field.markedTextRange && [onlyResult(table).textLabel.text isEqual:@"Été 서울"]);
    [field unmarkText];
    type(field, @"Lead");
    HARNESS_CHECK([table numberOfRowsInSection:0] == 502);
    [window layoutIfNeeded];
    CGPoint point = [table convertPoint:CGPointMake(CGRectGetMaxX(table.bounds) - 32, CGRectGetMidY(table.bounds)) toView:window];
    play.center = [window convertPoint:point toView:page];
    [page bringSubviewToFront:play];
    await(^BOOL{ return [[window hitTest:point withEvent:nil] isDescendantOfView:table]; }, @"results must receive touches above Play");
    HARNESS_CHECK(!greenAt(window, point));
    for (NSString *term in @[@"Deluxe", @"Album Artist"]) {
        type(field, term);
        HARNESS_CHECK(![table numberOfRowsInSection:0]);
        HARNESS_CHECK([[table.dataSource tableView:table titleForFooterInSection:0] isEqual:@"No matching tracks."]);
    }
    type(field, @"");
    await(^BOOL{ return !table.window; }, @"clear");
    HARNESS_CHECK(greenAt(window, point) && [window hitTest:point withEvent:nil] == play && play.enabled);
    HARNESS_CHECK(!played && [page.subviews isEqual:original] && CGRectEqualToRect(frame, list.frame) &&
                  CGPointEqualToPoint(offset, list.contentOffset) && UIEdgeInsetsEqualToEdgeInsets(inset, list.contentInset));
    field = activate(page, list);
    type(field, @"Lead");
    UIButton *cancel = (id)SGFirstView(field.superview, ^BOOL(UIView *v) { return [v.accessibilityLabel isEqual:@"Cancel"]; });
    [cancel sendActionsForControlEvents:UIControlEventTouchUpInside];
    UISearchTextField *cancelled = field;
    await(^BOOL{ return !cancelled.window; }, @"cancel");
    HARNESS_CHECK(greenAt(window, point) && [window hitTest:point withEvent:nil] == play && play.enabled);
    HARNESS_CHECK(!albumReply && !played);
    field = activate(page, list);
    SGSetEnabled(SGKeyAlbumPullSearch, NO);
    UISearchTextField *disabled = field;
    await(^BOOL{ return !trigger(page) && !albumReply && !disabled.window; }, @"switch off while loading");
    SGSetEnabled(SGKeyAlbumPullSearch, YES);
    await(^BOOL{ return trigger(page) != nil; }, @"switch on");
    field = activate(page, list);
    type(field, @"서울");
    respond(@[single]);
    UITableView *shortList = SGTableIn(field.superview, 4);
    await(^BOOL{ return [shortList numberOfRowsInSection:0] == 1; }, @"non-bouncing single");
    [shortList.delegate tableView:shortList didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    HARNESS_CHECK(notice.length && !played && shortList.window);
    type(field, @"");
    await(^BOOL{ return !shortList.window; }, @"clear after player unavailable");
    player = [Player new];
    field = activate(page, header);
    type(field, @"ZOE");
    respond(@[@{@"track":@[firstDisc.firstObject]}, single]);
    UITableView *filtered = SGTableIn(field.superview, 4);
    await(^BOOL{ return [filtered numberOfRowsInSection:0] == 1; }, @"filtered guest");
    [filtered.delegate tableView:filtered didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    HARNESS_CHECK([played.URI.absoluteString isEqual:@"spotify:album:0000000000000000000002"]);
    HARNESS_CHECK(played.tracks.count == 2 &&
                  [[played.tracks.firstObject.URI absoluteString] isEqual:@"spotify:track:0000000000000000000002"] &&
                  [[played.tracks.lastObject.URI absoluteString] isEqual:guestTrack]);
    HARNESS_CHECK([selected.absoluteString isEqual:guestTrack]);
    await(^BOOL{ return !filtered.window; }, @"album playback dismissed search");
    field = activate(page, list);
    window.rootViewController = nil;
    HARNESS_CHECK(!trigger(page) && !albumReply && !field.superview.superview);
    [defaults setPersistentDomain:saved ?: @{} forName:domain];
}

@interface AlbumSearchScene : UIResponder <UIWindowSceneDelegate> @end
@implementation AlbumSearchScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    checks((UIWindowScene *)scene);
    puts("Album track search: cover/row pulls, gentle/mid-list/shelf rejection, neutral tint under green appearance, placement under the top bar, 502 tracks, credits, Unicode, IME, no matches, floating Play pixels and hit testing, clear/cancel, toggle, single, unavailable player, in-album playback and teardown passed");
    exit(0);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
