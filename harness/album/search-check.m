#import "Core/SGCore.h"
#import "../harness-fail.h"
#import "Shared/LikedSongs/LikedMarks.h"
#import "Shared/LikedSongs/ArtistControls.h"

@interface _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView : UIView @end
@implementation _TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView @end
@interface _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView : UIView @end
@implementation _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView @end

@interface Touch : NSObject
@property (nonatomic, weak) UIView *view;
@end
@implementation Touch @end

#define AlbumList _TtC32CreativeWorkPlatform_TemplateKitP33_5F894CA2C02A3F3767683E90D6AA015014CollectionView
@interface AlbumList : UICollectionView
@property (nonatomic, strong) NSArray<UICollectionViewCell *> *rows;
@end
@implementation AlbumList
- (NSArray *)visibleCells { return self.rows ?: super.visibleCells; }
@end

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
SGArtistControls *SGArtistSearch(UITableView *list, SGArtistControls *controls) { HARNESS_FAIL(@"artist search"); }
BOOL SGArtistSearchBound(UITableView *list, SGArtistControls *controls) { HARNESS_FAIL(@"artist table"); }
BOOL SGAddLikedTracks(NSArray *urls, void (^done)(BOOL)) { HARNESS_FAIL(@"unexpected bulk like"); }
BOOL SGRemoveLikedTracks(NSArray *urls, void (^done)(BOOL)) { HARNESS_FAIL(@"unexpected removal"); }
void SGPresentDark(UIViewController *page) { HARNESS_FAIL(@"unexpected sheet"); }
UIColor *SGGreen(void) { return UIColor.greenColor; }
UIColor *SGColorRGB(NSInteger rgb) { HARNESS_FAIL(@"unexpected custom color"); }
NSString *SGURIString(id value) { HARNESS_FAIL(@"read player queue"); }
NSString *SGL(NSString *key, NSString *english) { return english; }
static BOOL available, confirmed;
static NSString *liked, *playlist;
static NSArray *queued;
BOOL SGOpenSpotifyURI(NSURL *url) {
    HARNESS_CHECK([url.absoluteString hasPrefix:@"spotify:add-to-playlist?entities="]);
    playlist = url.absoluteString;
    return available;
}
BOOL SGLikeTrackURI(NSString *uri) {
    liked = uri;
    return available;
}
void SGQueueTrackURIs(NSArray *uris, void (^done)(BOOL)) {
    queued = uris;
    done(available);
}
void SGShowQueueConfirmation(UIWindow *window, NSString *detail) {
    HARNESS_CHECK(window);
    confirmed = YES;
}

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
+ (instancetype)contextForURI:(NSURL *)uri {
    SPTPlayerContext *context = [self new];
    context.URI = uri;
    return context;
}
+ (instancetype)contextWithTracks:(NSArray *)tracks {
    SPTPlayerContext *context = [self new];
    context.tracks = tracks;
    return context;
}
@end
@interface SPTSkipToTrack ()
@property (nonatomic, strong) NSURL *target;
@property (nonatomic, strong) NSNumber *index;
@end
@implementation SPTSkipToTrack
- (instancetype)initWithTrackURI:(NSURL *)uri {
    if ((self = [super init])) _target = uri;
    return self;
}
- (instancetype)initWithTrackIndex:(NSNumber *)index {
    if ((self = [super init])) _index = index;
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
static NSNumber *selectedIndex;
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
    selectedIndex = options.skipTo.index;
    return [NSObject new];
}
@end
static Player *player;
id SGPlayer(void) { return player; }

static SGSpotifyMetadataReply albumReply;
static BOOL failBatch;
static NSString *const guestTrack = @"spotify:track:0000000000000000000001";

dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply reply) {
    if (!body) {
        HARNESS_CHECK([path isEqual:@"/metadata/4/album/00000000000000000000000000000002?market=from_token"]);
        albumReply = reply;
        return ^{ albumReply = nil; };
    }
    HARNESS_CHECK([path isEqual:@"/extended-metadata/v0/extended-metadata"]);
    if (failBatch) {
        failBatch = NO;
        reply(nil, 500, nil);
        return ^{};
    }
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

static CGFloat top(UIView *view) {
    return CGRectGetMinY([view convertRect:view.bounds toView:view.window]);
}

static UIButton *trackOptions(UITableView *table) {
    [table.window layoutIfNeeded];
    [table layoutIfNeeded];
    UITableViewCell *cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    UIButton *button = (id)cell.accessoryView;
    HARNESS_CHECK([button isKindOfClass:UIButton.class] && button.currentImage &&
                  [button.accessibilityLabel isEqual:@"More options"] && neutralTint(button));
    HARNESS_CHECK(button.bounds.size.width >= 44 && button.bounds.size.height >= 44);
    CGPoint center = [button convertPoint:CGPointMake(CGRectGetMidX(button.bounds), CGRectGetMidY(button.bounds)) toView:table.window];
    await(^BOOL{ return [table.window hitTest:center withEvent:nil] == button; }, @"track options hit target");
    return button;
}

static NSDictionary<NSString *, UIAction *> *actionsIn(UIMenu *menu) {
    HARNESS_CHECK(menu.children.count == 1);
    UIDeferredMenuElement *deferred = (id)menu.children.firstObject;
    HARNESS_CHECK([deferred isKindOfClass:UIDeferredMenuElement.class]);
    Ivar holder = class_getInstanceVariable(UIDeferredMenuElement.class, "_elementProvider");
    HARNESS_CHECK(holder);
    id provider = object_getIvar(deferred, holder);
    unsigned count;
    Ivar *ivars = class_copyIvarList([provider class], &count);
    void (^load)(void (^)(NSArray *)) = nil;
    for (unsigned i = 0; i < count; ++i)
        if (!strcmp(ivar_getTypeEncoding(ivars[i]), "@?")) load = object_getIvar(provider, ivars[i]);
    free(ivars);
    HARNESS_CHECK(load);
    NSMutableDictionary *items = [NSMutableDictionary dictionary];
    load(^(NSArray *children) {
        for (UIAction *item in children) items[item.title] = item;
    });
    return items;
}

static NSDictionary<NSString *, UIAction *> *menuItems(UIButton *button) {
    HARNESS_CHECK(button.showsMenuAsPrimaryAction);
    return actionsIn(button.menu);
}

static UIBarButtonItem *barItem(UIViewController *page, NSString *identifier) {
    for (UIBarButtonItem *item in page.navigationItem.leftBarButtonItems)
        if ([item.accessibilityIdentifier isEqual:identifier]) return item;
    return nil;
}

static void tapItem(UIViewController *page, NSString *identifier) {
    UIBarButtonItem *item = barItem(page, identifier);
    HARNESS_CHECK(item && [UIApplication.sharedApplication sendAction:item.action to:item.target from:item forEvent:nil]);
}

static void sortBy(UIButton *sort, NSString *title) {
    for (UIAction *action in sort.menu.children) {
        if (![action.title isEqual:title]) continue;
        [sort sendAction:action];
        return;
    }
    HARNESS_FAIL(@"missing order %@", title);
}

static void exerciseActions(UITableView *table, BOOL visible) {
    UIButton *button = trackOptions(table);
    NSDictionary *items = menuItems(button);
    HARNESS_CHECK((items[@"More options"] != nil) == visible);
    UIAction *like = items[@"Add to Liked Songs"], *queue = items[@"Add to Queue"], *add = items[@"Add to Playlist"];
    HARNESS_CHECK(like && queue && add);
    available = NO;
    for (UIAction *action in @[like, queue, add]) {
        [button sendAction:action];
        HARNESS_CHECK(notice.length && !played && table.window && !confirmed);
        notice = nil;
    }
    available = YES;
    liked = playlist = nil;
    queued = nil;
    [button sendAction:like];
    HARNESS_CHECK([liked isEqual:guestTrack] && !notice && !played && table.window);
    [button sendAction:queue];
    HARNESS_CHECK([queued isEqual:@[guestTrack]] && confirmed && !notice && !played && table.window);
    confirmed = NO;
    [button sendAction:add];
    HARNESS_CHECK([playlist isEqual:@"spotify:add-to-playlist?entities=spotify:track:0000000000000000000001"] && !played);
    HARNESS_CHECK(table.window && table.superview.userInteractionEnabled);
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

static void reverseScroll(UIScrollView *scroll, UISearchTextField *field, BOOL pinned) {
    UIWindow *window = field.window;
    [window layoutIfNeeded];
    CGFloat start = top(field);
    scroll.contentOffset = CGPointZero;
    scroll.contentOffset = CGPointMake(0, -100);
    scroll.contentOffset = CGPointZero;
    [window layoutIfNeeded];
    HARNESS_CHECK(field.superview.userInteractionEnabled && top(field) == start);
    scroll.contentOffset = CGPointMake(0, 26);
    [window layoutIfNeeded];
    HARNESS_CHECK(top(field) == start - (pinned ? 0 : 26));
    scroll.contentOffset = CGPointMake(0, 120);
    if (pinned) HARNESS_CHECK(field.window && field.superview.userInteractionEnabled && top(field) == start);
    else await(^BOOL{ return !field.window; }, @"forward scroll from reversal dismisses collapsed panel");
}

static void checkAlbumControls(UIViewController *controller, AlbumList *list, UIScrollView *overlay,
                               NSDictionary *single, NSArray *firstDisc) {
    UIView *page = controller.view;
    NSString *search = @"Retrine.Album.Search", *select = @"Retrine.Tracks.Select";
    NSString *cancel = @"Retrine.Tracks.Cancel", *actions = @"Retrine.Tracks.Actions";
    HARNESS_CHECK(!barItem(controller, search) && barItem(controller, select));
    SGSetEnabled(SGKeyAlbumPullSearch, NO);
    SGSetEnabled(SGKeyAlbumSearchButton, YES);
    await(^BOOL{ return !trigger(page) && barItem(controller, search); }, @"button without pull");
    HARNESS_CHECK(controller.navigationItem.leftItemsSupplementBackButton);
    for (NSNumber *pin in @[@YES, @NO]) {
        SGSetEnabled(SGKeyArtistSearchPinned, pin.boolValue);
        overlay.contentOffset = CGPointMake(0, 180);
        tapItem(controller, search);
        UISearchTextField *opened = (id)SGFirstView(page.window, ^BOOL(UIView *v) { return [v isKindOfClass:UISearchTextField.class]; });
        HARNESS_CHECK(opened.isFirstResponder);
        reverseScroll(overlay, opened, pin.boolValue);
        if (pin.boolValue) {
            type(opened, @"guest");
            overlay.contentOffset = CGPointMake(0, 180);
            type(opened, @"");
            reverseScroll(overlay, opened, YES);
            [(SGTrackSearchResults *)opened.superview dismiss];
            await(^BOOL{ return !opened.window; }, @"close pinned panel");
        }
    }
    overlay.contentOffset = CGPointMake(0, 180);
    tapItem(controller, search);
    UISearchTextField *field = (id)SGFirstView(page.window, ^BOOL(UIView *v) { return [v isKindOfClass:UISearchTextField.class]; });
    HARNESS_CHECK(field.isFirstResponder);
    overlay.contentOffset = CGPointMake(0, 181);
    HARNESS_CHECK(field.superview.userInteractionEnabled);
    UITableView *table = SGTableIn(field.superview, 4);
    UIButton *sort = (id)SGFirstView(field.superview, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqual:@"Retrine.Album.Search.Sort"];
    });
    UIButton *pick = (id)SGFirstView(field.superview, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqual:@"Retrine.Album.Search.Select"];
    });
    HARNESS_CHECK([sort.accessibilityValue isEqual:@"Track order"] && pick && neutralTint(sort));
    sortBy(sort, @"Artist");
    failBatch = YES;
    respond(@[@{@"track":[firstDisc subarrayWithRange:NSMakeRange(0, 100)]}, single]);
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:0];
    await(^BOOL{
        return [table numberOfRowsInSection:0] == 101 &&
            [[[table.dataSource tableView:table cellForRowAtIndexPath:first] detailTextLabel].text isEqual:@"Lead, Zoë 하늘"];
    }, @"artist sort continues after a failed batch and puts unknown credits last");
    HARNESS_CHECK([[table.dataSource tableView:table titleForFooterInSection:0] isEqual:@"Some songs couldn’t be searched."]);
    type(field, @"Zoë");
    [pick sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(!barItem(controller, search) && barItem(controller, cancel));
    [page.window layoutIfNeeded];
    [table layoutIfNeeded];
    SGLikedMark *match = (id)SGFirstView([table cellForRowAtIndexPath:first], ^BOOL(UIView *v) {
        return [v isKindOfClass:SGLikedMark.class];
    });
    HARNESS_CHECK([match.uri isEqual:guestTrack]);
    CGRect circle = [match.indicator convertRect:match.indicator.bounds toView:page.window];
    CGPoint center = CGPointMake(CGRectGetMidX(circle), CGRectGetMidY(circle));
    await(^BOOL{ return [page.window hitTest:center withEvent:nil] == match; }, @"filtered album selection circle hit target");
    [match sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(match.selected && [barItem(controller, actions).accessibilityLabel isEqual:@"Selected: 1"]);
    [match sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(!match.selected && [barItem(controller, actions).accessibilityLabel isEqual:@"Selected: 0"]);
    [pick sendAction:menuItems(pick)[@"Select All"]];
    HARNESS_CHECK([barItem(controller, actions).accessibilityLabel isEqual:@"Selected: 1"]);
    list.contentOffset = CGPointMake(0, 180);
    type(field, @"");
    HARNESS_CHECK(field.isFirstResponder && table.hidden && barItem(controller, search));
    reverseScroll(list, field, NO);
    list.contentOffset = CGPointZero;
    overlay.contentOffset = CGPointZero;
    SGSetEnabled(SGKeyAlbumPullSearch, YES);
    await(^BOOL{ return trigger(page) && barItem(controller, search); }, @"both triggers enabled");
    tapItem(controller, search);
    UISearchTextField *second = (id)SGFirstView(page.window, ^BOOL(UIView *v) { return [v isKindOfClass:UISearchTextField.class]; });
    UITableView *results = SGTableIn(second.superview, 4);
    UIButton *order = (id)SGFirstView(second.superview, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqual:@"Retrine.Album.Search.Sort"];
    });
    HARNESS_CHECK([order.accessibilityValue isEqual:@"Track order"]);
    sortBy(order, @"Title");
    NSDictionary *other = @{@"track":@[firstDisc.firstObject]};
    respond(@[single, other, single]);
    await(^BOOL{ return [results numberOfRowsInSection:0] == 3 &&
        ![results.dataSource tableView:results titleForFooterInSection:0]; }, @"all tracks sorted without a query");
    HARNESS_CHECK([[[results.dataSource tableView:results cellForRowAtIndexPath:first] textLabel].text isEqual:@"Été 서울"]);
    tapItem(controller, select);
    [page.window layoutIfNeeded];
    [results layoutIfNeeded];
    SGLikedMark *mark = (id)SGFirstView([results cellForRowAtIndexPath:first], ^BOOL(UIView *v) {
        return [v isKindOfClass:SGLikedMark.class];
    });
    HARNESS_CHECK(mark && [mark.uri isEqual:guestTrack]);
    [mark sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(mark.selected && [barItem(controller, actions).accessibilityLabel isEqual:@"Selected: 1"]);
    sortBy(order, @"Artist");
    HARNESS_CHECK([[[results.dataSource tableView:results cellForRowAtIndexPath:first] textLabel].text isEqual:@"Prelude"]);
    type(second, @"Prelude");
    HARNESS_CHECK([barItem(controller, actions).accessibilityLabel isEqual:@"Selected: 0"]);
    type(second, @"Zoë");
    tapItem(controller, cancel);
    [results.delegate tableView:results didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    HARNESS_CHECK([selectedIndex isEqual:@2] && played.tracks.count == 3 &&
        [[played.tracks[0].URI absoluteString] isEqual:@"spotify:track:0000000000000000000002"] &&
        [[played.tracks[1].URI absoluteString] isEqual:guestTrack] && [[played.tracks[2].URI absoluteString] isEqual:guestTrack]);
    await(^BOOL{ return !results.window; }, @"sorted filtered duplicate playback");
    SGSetEnabled(SGKeyAlbumPullSearch, NO);
    await(^BOOL{ return !trigger(page); }, @"pull disabled before selecting");
    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 320, 60)];
    UIView *row = [UIView new], *more = [UIView new];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI";
    more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0000000000000000000001";
    [row addSubview:more];
    [cell.contentView addSubview:row];
    [list addSubview:cell];
    list.rows = @[cell];
    tapItem(controller, select);
    HARNESS_CHECK(!barItem(controller, search));
    SGLikedMark *albumMark = (id)SGFirstView(cell, ^BOOL(UIView *v) { return [v isKindOfClass:SGLikedMark.class]; });
    HARNESS_CHECK([albumMark.uri isEqual:guestTrack]);
    [albumMark sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(albumMark.selected);
    [albumMark sendAction:actionsIn(barItem(controller, actions).menu)[@"Select All"]];
    respond(@[other, single]);
    await(^BOOL{ return [barItem(controller, actions).accessibilityLabel isEqual:@"Selected: 2"]; }, @"select unloaded album tracks");
    UIViewController *sheet = [UIViewController new];
    sheet.modalPresentationStyle = UIModalPresentationFullScreen;
    [controller presentViewController:sheet animated:NO completion:nil];
    await(^BOOL{ return sheet.view.window && !page.window; }, @"sheet covers album selection");
    [sheet dismissViewControllerAnimated:NO completion:nil];
    await(^BOOL{ return page.window && albumMark.selected; }, @"sheet preserves album selection");
    [albumMark sendAction:actionsIn(barItem(controller, actions).menu)[@"Add to Queue"]];
    HARNESS_CHECK(queued.count == 2 && confirmed && !albumMark.superview && barItem(controller, search));
    [cell removeFromSuperview];
    list.rows = nil;
    SGSetEnabled(SGKeyAlbumSearchButton, NO);
    SGSetEnabled(SGKeyAlbumPullSearch, YES);
    await(^BOOL{ return trigger(page) && !barItem(controller, search); }, @"disable only the search button");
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
    page.accessibilityIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";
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
    AlbumList *list = [[AlbumList alloc] initWithFrame:wrapper.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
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
    HARNESS_CHECK(!barItem(controller, @"Retrine.Tracks.Select"));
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
    CGFloat initialFieldTop = top(field);
    overlay.contentOffset = CGPointMake(0, 26);
    [window layoutIfNeeded];
    HARNESS_CHECK(top(panel) == panelTop && top(field) == initialFieldTop - 26);
    overlay.contentOffset = CGPointZero;
    [window layoutIfNeeded];
    HARNESS_CHECK(top(field) == initialFieldTop);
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
    CGFloat fieldTop = top(field);
    CGFloat closeTop = top(close);
    overlay.contentOffset = CGPointMake(0, 12);
    HARNESS_CHECK(top(field) == fieldTop && panel.userInteractionEnabled);
    overlay.contentOffset = CGPointZero;
    table.contentOffset = CGPointMake(0, 150);
    HARNESS_CHECK(top(field) == fieldTop - 150 && top(close) == closeTop - 150);
    type(field, @"ZOE");
    [window layoutIfNeeded];
    HARNESS_CHECK(top(field) == fieldTop && top(close) == closeTop && [table numberOfRowsInSection:0] == 1);
    type(field, @"Lead");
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
    type(field, @"L");
    [field deleteBackward];
    [window layoutIfNeeded];
    HARNESS_CHECK(!field.text.length && field.isFirstResponder && table.hidden && panel.userInteractionEnabled);
    [field insertText:@"ZOE"];
    HARNESS_CHECK(!table.hidden && [onlyResult(table).textLabel.text isEqual:@"Été 서울"]);
    [window layoutIfNeeded];
    CGRect clearRect = [field clearButtonRectForBounds:field.bounds];
    UIButton *clear = (id)[field hitTest:CGPointMake(CGRectGetMidX(clearRect), CGRectGetMidY(clearRect)) withEvent:nil];
    HARNESS_CHECK([clear isKindOfClass:UIButton.class]);
    [clear sendActionsForControlEvents:UIControlEventTouchUpInside];
    [window layoutIfNeeded];
    HARNESS_CHECK(!field.text.length && field.isFirstResponder && table.hidden && ![table numberOfRowsInSection:0]);
    HARNESS_CHECK(top(field) == initialFieldTop && greenAt(window, point) && [window hitTest:point withEvent:nil] == play);
    [close sendActionsForControlEvents:UIControlEventTouchUpInside];
    await(^BOOL{ return !table.window; }, @"outer close after clearing");
    HARNESS_CHECK(!field.isFirstResponder);
    HARNESS_CHECK(greenAt(window, point) && [window hitTest:point withEvent:nil] == play && play.enabled);
    HARNESS_CHECK(!played && [page.subviews isEqual:original] && CGRectEqualToRect(frame, list.frame) &&
                  CGPointEqualToPoint(offset, list.contentOffset) && UIEdgeInsetsEqualToEdgeInsets(inset, list.contentInset));
    SGSetEnabled(SGKeyArtistSearchPinned, YES);
    field = activate(page, list);
    type(field, @"Lead");
    UITableView *pinned = SGTableIn(field.superview, 4);
    respond(@[@{@"track":firstDisc}, single]);
    await(^BOOL{ return [pinned numberOfRowsInSection:0] == 502; }, @"pinned results");
    [window layoutIfNeeded];
    overlay.contentOffset = CGPointMake(0, 150);
    pinned.contentOffset = CGPointMake(0, 150);
    HARNESS_CHECK(top(field) == fieldTop);
    overlay.contentOffset = CGPointZero;
    UIButton *cancel = (id)SGFirstView(field.superview, ^BOOL(UIView *v) { return [v.accessibilityLabel isEqual:@"Cancel"]; });
    [cancel sendActionsForControlEvents:UIControlEventTouchUpInside];
    UISearchTextField *cancelled = field;
    await(^BOOL{ return !cancelled.window; }, @"cancel");
    HARNESS_CHECK(greenAt(window, point) && [window hitTest:point withEvent:nil] == play && play.enabled);
    HARNESS_CHECK(!albumReply && !played);
    SGSetEnabled(SGKeyArtistSearchPinned, NO);
    UISearchTextField *collapsed = activate(page, list);
    type(collapsed, @"L");
    [collapsed deleteBackward];
    [window layoutIfNeeded];
    UIView *barPanel = collapsed.superview;
    CGFloat fullHeight = barPanel.bounds.size.height;
    overlay.contentOffset = CGPointMake(0, fullHeight / 2);
    [window layoutIfNeeded];
    CGPoint inside = [barPanel convertPoint:CGPointMake(CGRectGetMidX(barPanel.bounds), 6) toView:window];
    play.center = [window convertPoint:inside toView:page];
    await(^BOOL{ return [[window hitTest:inside withEvent:nil] isDescendantOfView:collapsed]; }, @"visible field remains interactive");
    HARNESS_CHECK(!greenAt(window, inside));
    HARNESS_CHECK(top(barPanel) >= barBottom && barPanel.bounds.size.height == fullHeight / 2);
    UIView *blur = SGFirstView(barPanel, ^BOOL(UIView *v) { return [v isKindOfClass:UIVisualEffectView.class] && !v.hidden; });
    HARNESS_CHECK(blur && ((UIVisualEffectView *)blur).effect);
    for (UIView *ancestor = blur.superview; ancestor; ancestor = ancestor.superview)
        HARNESS_CHECK(!ancestor.maskView && !ancestor.layer.mask);
    CGPoint above = CGPointMake(inside.x, barBottom - 1);
    HARNESS_CHECK(![[window hitTest:above withEvent:nil] isDescendantOfView:barPanel]);
    overlay.contentOffset = CGPointMake(0, fullHeight);
    await(^BOOL{ return !collapsed.window && !albumReply; }, @"fully scrolled away");
    HARNESS_CHECK(greenAt(window, inside));
    overlay.contentOffset = CGPointZero;
    SGTrackSearchResults *removed = (id)activate(page, cover).superview;
    [removed removeFromSuperview];
    overlay.contentOffset = CGPointMake(0, fullHeight + 1);
    HARNESS_CHECK(!removed.hidden && removed.userInteractionEnabled);
    [removed dismiss];
    overlay.contentOffset = CGPointZero;
    player = [Player new];
    field = activate(page, list);
    type(field, @"ZOE");
    respond(@[@{@"track":@[firstDisc.firstObject]}, single]);
    UITableView *more = SGTableIn(field.superview, 4);
    await(^BOOL{ return [more numberOfRowsInSection:0] == 1; }, @"guest track action");
    UICollectionViewCell *row = [UICollectionViewCell new];
    __block BOOL opened = NO;
    UIButton *native = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:[UIAction actionWithHandler:^(UIAction *action) {
        opened = YES;
    }]];
    native.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0000000000000000000002";
    [row.contentView addSubview:native];
    list.rows = @[row];
    exerciseActions(more, NO);
    HARNESS_CHECK(!opened && !field.isFirstResponder);
    UIViewController *playlistPicker = [UIViewController new];
    playlistPicker.modalPresentationStyle = UIModalPresentationFullScreen;
    [controller presentViewController:playlistPicker animated:NO completion:nil];
    await(^BOOL{ return playlistPicker.view.window && !page.window; }, @"playlist presentation covers album");
    HARNESS_CHECK(!more.window);
    [playlistPicker dismissViewControllerAnimated:NO completion:nil];
    await(^BOOL{ return page.window != nil; }, @"return from playlist picker");
    HARNESS_CHECK(field.window && [field.text isEqual:@"ZOE"] && !more.hidden &&
                  [onlyResult(more).textLabel.text isEqual:@"Été 서울"]);
    native.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0000000000000000000001";
    exerciseActions(more, YES);
    UIButton *options = trackOptions(more);
    UIAction *nativeAction = menuItems(options)[@"More options"];
    HARNESS_CHECK(nativeAction && !field.isFirstResponder);
    list.rows = nil;
    [options sendAction:nativeAction];
    HARNESS_CHECK(!opened && !played && notice.length && more.window);
    notice = nil;
    list.rows = @[row];
    [options sendAction:menuItems(options)[@"More options"]];
    HARNESS_CHECK(opened && !played && !notice);
    HARNESS_CHECK(more.window && more.superview.userInteractionEnabled && [field.text isEqual:@"ZOE"] &&
                  [onlyResult(more).textLabel.text isEqual:@"Été 서울"]);
    [navigation setViewControllers:@[[UIViewController new], controller] animated:NO];
    [navigation popViewControllerAnimated:NO];
    await(^BOOL{ return !trigger(page) && !more.superview.superview; }, @"pop removes search");
    [navigation pushViewController:controller animated:NO];
    await(^BOOL{ return trigger(page) != nil; }, @"reopen album");
    list.rows = nil;
    player = nil;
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
    UIButton *dismiss = (id)SGFirstView(field.superview, ^BOOL(UIView *v) { return [v.accessibilityLabel isEqual:@"Cancel"]; });
    [dismiss sendActionsForControlEvents:UIControlEventTouchUpInside];
    await(^BOOL{ return !shortList.window; }, @"cancel after player unavailable");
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
    checkAlbumControls(controller, list, overlay, single, firstDisc);
    field = activate(page, list);
    window.rootViewController = nil;
    HARNESS_CHECK(!trigger(page) && !albumReply && !field.superview.superview);
    [defaults setPersistentDomain:saved ?: @{} forName:domain];
}

@interface AlbumSearchScene : UIResponder <UIWindowSceneDelegate> @end
@implementation AlbumSearchScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    checks((UIWindowScene *)scene);
    puts("Album track search: cover/row pulls, gentle/mid-list/shelf rejection, neutral tint under green appearance, placement under the top bar, scrolling and pinned search, native track options and unavailable row, 502 tracks, credits, Unicode, IME, no matches, floating Play pixels and hit testing, clear/cancel, toggle, single, unavailable player, in-album playback and teardown passed");
    exit(0);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
