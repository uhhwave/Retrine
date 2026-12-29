#import "ArtistList.h"
#import "ArtistControls.h"
#import "LikedMarks.h"
#import "Settings/SGLikedColor.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Core/SGTopController.h"
#import "../harness-fail.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "LikedSelection.inc"
#import "BulkLike.inc"

__attribute__((objc_runtime_name("_TtC27CollectionArtist_ArtistImpl31CollectionArtistTableViewBinder")))
@interface LikedFixture : NSObject
- (instancetype)initWithURLs:(NSArray *)urls;
@end
@interface SectionFixture : NSObject
- (instancetype)initWithURLs:(NSArray *)urls;
@end
@interface PlaylistPageFixture : UIViewController
@property (nonatomic, strong) UITextField *searchTextField;
- (instancetype)initWithModel:(NSObject *)model urls:(NSArray *)urls;
- (NSObject *)dataSourceFor:(UICollectionView *)list;
@end
#import "ArtistTracks.inc"

@implementation SPTLikedSongsPlaylistValidator
+ (BOOL)isLikedSongsPlaylistWithUrl:(NSURL *)url formatListType:(NSString *)type {
    return [url.absoluteString isEqual:@"spotify:collection:tracks"] && [type isEqual:@"liked"];
}
@end
static NSString *notice;
@implementation SGGlassNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {
    HARNESS_CHECK(!notice && window);
    notice = title;
}
@end
@interface CollectionFixture : NSObject
@property (nonatomic, copy) NSArray *added;
@property (nonatomic) BOOL succeed;
@end
@implementation CollectionFixture
- (void)addURLs:(NSArray *)urls showUIConfirmation:(BOOL)show completion:(void (^)(BOOL))completion {
    HARNESS_CHECK(!self.added && !show);
    self.added = urls;
    completion(self.succeed);
}
@end
static NSArray *queued, *removedURLs;
static void (^finishRemoval)(BOOL);
void SGShowQueueConfirmation(UIWindow *window, NSString *detail) { HARNESS_CHECK(window && queued); }
void SGQueueTrackURIs(NSArray *uris, void (^done)(BOOL)) { HARNESS_CHECK(!queued); queued = uris; done(YES); }
void SGPresentDark(UIViewController *page) { HARNESS_CHECK([page isKindOfClass:UIAlertController.class]); }
BOOL SGRemoveLikedTracks(NSArray *urls, void (^done)(BOOL)) {
    HARNESS_CHECK(!removedURLs);
    removedURLs = urls;
    finishRemoval = done;
    return YES;
}
static BOOL pullEnabled = YES;
BOOL SGEnabled(NSString *key) { return [key isEqual:@"spotifyglass.likedSongs.pullSearch"] && pullEnabled; }
static NSURL *opened;
BOOL SGOpenSpotifyURI(NSURL *uri) { opened = uri; return YES; }
static SGSpotifyMetadataReply pending;
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    pending = done;
    return ^{ pending = nil; };
}

static NSInteger custom = -1;
NSString *SGL(NSString *key, NSString *english) { return english; }
static UIViewController *front;
BOOL SGRedesignedUI(void) { return front != nil; }
NSInteger SGInt(NSString *key, NSInteger fallback) {
    if ([key isEqual:SGKeyLikedColor]) return custom;
    if ([key isEqual:SGRKeyAccent]) return 0xFF0000;
    if ([key isEqual:@"spotifyglass.accent"]) return 0xFF8800;
    return fallback;
}
BOOL SGFlag(NSString *key, BOOL fallback) {
    NSNumber *value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return [key isEqual:SGRKeyAccentAuto] || (value ? value.boolValue : fallback);
}
void SGPrefsChanged(void) {}
NSString *SGURIString(id uri) { return [uri isKindOfClass:NSURL.class] ? [uri absoluteString] : uri; }
UIWindow *SGAppWindow(void) { return nil; }
UIViewController *SGTopControllerInWindow(UIWindow *window, NSMutableArray *path, NSMutableArray *presented) { return front; }
NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"fixture.artwork";
NSNotificationName const SGRFieldColorDidChangeNotification = @"fixture.field";
UIImage *SGRNowPlayingArtwork(NSString **track, NSString **identity) { return nil; }
@implementation SGRPalette
+ (void)paletteForImage:(UIImage *)image request:(SGRPaletteRequest)request completion:(void (^)(SGRPalette *))completion { HARNESS_FAIL(@"unexpected palette request"); }
+ (void)tintForImage:(UIImage *)image surface:(UIColor *)surface strong:(BOOL)strong completion:(void (^)(UIColor *))completion { HARNESS_FAIL(@"unexpected tint request"); }
@end
UIColor *SGColorRGB(NSInteger rgb) {
    return [UIColor colorWithRed:(rgb >> 16) / 255.0 green:(rgb >> 8 & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

static int checks;
static void expect(BOOL condition, NSString *reason) {
    if (!condition) { fprintf(stderr, "FAIL: %s\n", reason.UTF8String); exit(1); }
    checks++;
}

@interface Track : NSObject <SGArtistTrack>
@property (nonatomic, strong) NSURL *URL, *albumURL;
@property (nonatomic, strong) NSString *name, *albumName;
@property (nonatomic, strong) NSArray *artists;
@property (nonatomic) BOOL isPlayStatePlayable;
@end
@implementation Track
@end

static Track *song(NSString *uri, NSString *name, NSString *artist, NSString *album) {
    Track *item = [Track new], *credit = [Track new];
    item.URL = [NSURL URLWithString:uri];
    item.name = name;
    item.albumName = album;
    credit.name = artist;
    item.artists = @[credit];
    return item;
}

static void checkList(void) {
    Track *a = song(@"spotify:track:a", @"Zéro", @"A", @"Rêve");
    Track *b = song(@"spotify:track:b", @"Alpha", @"B", @"Reve");
    Track *c = song(@"spotify:track:c", @"alpha", @"Café", @"Ballads");
    Track *d = song(@"spotify:track:d", nil, nil, nil);
    Track *guest = [Track new];
    guest.name = [@"한글" decomposedStringWithCanonicalMapping];
    a.artists = [a.artists arrayByAddingObject:guest];
    SGArtistList *list = [SGArtistList new];
    list.source = @[d, a, b, c];
    list.order = SGArtistTitle;
    expect([list.displayed isEqual:@[b, c, a, d]], @"title ties stable and missing last");
    list.order = SGArtistName;
    expect([list.displayed isEqual:@[a, b, c, d]], @"artist order");
    list.order = SGArtistAlbum;
    expect([list.displayed isEqual:@[c, a, b, d]], @"album order and stable tie");
    list.query = @"  한글\n";
    expect([list.displayed isEqual:@[a]], @"NFC query on decomposed Hangul guest");
    list.query = @"CAFE";
    expect([list.displayed isEqual:@[c]], @"accent insensitive artist");
    list.query = @"ze\u0301RO";
    expect([list.displayed isEqual:@[a]], @"decomposed case folded title");
    list.query = @"  rEVE ";
    list.order = SGArtistTitle;
    NSArray *shown = list.displayed;
    expect([shown isEqual:@[b, a]], @"filter album and sort by title");
    LikedFixture *binder = [[LikedFixture alloc] initWithURLs:[shown valueForKey:@"URL"]];
    BOOL shuffle = YES;
    expect([[[SGLikedTracks playbackContextIn:binder shuffling:&shuffle] absoluteString] isEqual:@"spotify:artist:fixture"] &&
           !shuffle, @"header playback context");
    expect([[SGLikedTracks artistTrackIn:binder row:0 disabled:NULL] isEqual:b.URL] &&
           [SGLikedTracks artistTrackIn:binder row:2 disabled:NULL] == nil, @"row playback follows filtered order");
    expect([[SGLikedTracks artistRowsIn:binder] isEqual:@[b.URL, a.URL]], @"selection in displayed order");
    list.source = @[a, c, b];
    expect([list.displayed isEqual:@[b, a]] && list.source.count == 3, @"snapshot preserves query and order");
    list.order = SGArtistRecent;
    list.query = @" \n";
    expect([list.displayed isEqual:@[a, c, b]], @"whitespace restores latest feed");
    list.query = @"";
    expect(list.displayed.count == 3, @"empty query");
}

@interface Playback : NSObject
@property (nonatomic, strong) NSURL *contextURI;
@property (nonatomic) BOOL isPlaying, isPaused;
@end
@implementation Playback
@end

static void checkPlayback(void) {
    NSObject *player = [NSObject new];
    Playback *state = [Playback new];
    state.contextURI = [NSURL URLWithString:@"spotify:artist:fixture"];
    Track *a = song(@"spotify:track:a", @"Zulu", nil, nil);
    Track *b = song(@"spotify:track:b", @"Alpha", nil, nil);
    a.isPlayStatePlayable = b.isPlayStatePlayable = YES;
    SGArtistList *list = [SGArtistList new];
    list.source = @[a, song(@"spotify:track:blocked", @"Unavailable", nil, nil), b];
    SGArtistQueue *(^queue)(SGArtistList *) = ^(SGArtistList *page) {
        return [[SGArtistQueue alloc] initWithContext:state.contextURI items:page.displayed];
    };
    [queue(list) submittedTo:player];
    state.isPlaying = YES;
    list.query = @"zulu";
    expect([queue(list) headerCommandFor:player state:(id)state] == SGArtistPlay, @"filter changes playable queue");
    list.query = @"";
    expect([queue(list) headerCommandFor:player state:(id)state] == SGArtistPause, @"restoring results pauses instead of starting over");
    list.order = SGArtistTitle;
    expect([queue(list) headerCommandFor:player state:(id)state] == SGArtistPlay, @"resort changes track order");
    SGArtistList *reopened = [SGArtistList new];
    reopened.source = @[a, b];
    state.isPlaying = NO;
    state.isPaused = YES;
    expect([queue(reopened) headerCommandFor:player state:(id)state] == SGArtistPlay, @"reopened sorted page differs from original playback");
    [queue(list) submittedTo:player];
    expect([queue(reopened) headerCommandFor:player state:(id)state] == SGArtistResume, @"reopened page resumes matching sorted playback");
    reopened.order = SGArtistRecent;
}

@interface Playlist : UICollectionView
@end
@implementation Playlist
- (NSInteger)numberOfSections { return 3; }
- (NSInteger)numberOfItemsInSection:(NSInteger)section { return section == 0 ? 1 : section == 1 ? 2 : 4; }
@end

static void checkPlaylist(void) {
    Playlist *list = [[Playlist alloc] initWithFrame:CGRectMake(0, 0, 320, 88) collectionViewLayout:[UICollectionViewFlowLayout new]];
    list.traitOverrides.displayScale = 2;
    NSArray *expected = @[@"spotify:track:1111111111111111111111", @"spotify:track:2222222222222222222222",
                          @"spotify:track:3333333333333333333333", @"spotify:track:4444444444444444444444"];
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *uri in expected) [urls addObject:[NSURL URLWithString:uri]];
    id sectioned = [[PlaylistPageFixture alloc] initWithModel:[[SectionFixture alloc] initWithURLs:urls] urls:@[]];
    NSArray *all = SGLikedPlaylistURIs(list, sectioned, @[expected[1], expected[0]]);
    expect([all isEqual:expected], @"all sections including offscreen tracks, excluding separator, header and recommendation");
    id flat = [[PlaylistPageFixture alloc] initWithModel:[[LikedFixture alloc] initWithURLs:urls] urls:@[]];
    expect([SGLikedPlaylistURIs(list, flat, @[expected[3]]) isEqual:expected], @"flat model independent of section counts");
    PlaylistPageFixture *page = [[PlaylistPageFixture alloc] initWithModel:[NSObject new] urls:urls];
    expect([SGLikedPlaylistURIs(list, page, @[expected[2]]) isEqual:expected], @"FTP coordinator includes unloaded tracks, not section elements");
    UICollectionView *diffable = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[UICollectionViewFlowLayout new]];
    diffable.traitOverrides.displayScale = 2;
    NSObject *source = [page dataSourceFor:diffable];
    expect(source && [SGLikedPlaylistURIs(diffable, [NSObject new], @[expected[1]]) isEqual:expected],
           @"FTP diffable playlistTrack tuples in snapshot order");
    SGLikedMarks *selection = [[SGLikedMarks alloc] initWithList:list];
    __block NSUInteger count = 0;
    __weak SGLikedMarks *weak = selection;
    selection.changed = ^{ count = weak.selected.count; };
    [selection selectAll:all];
    expect(count == 4 && [selection.selected.array isEqual:expected], @"offscreen playlist selection count");
    expect(!SGLikedPlaylistURIs(list, [NSObject new], @[expected[3]]), @"unknown model cannot claim full list");
    [selection deselectAll];
    expect(count == 0 && ![selection.selected containsObject:expected[0]], @"clear offscreen after scrolling and losing model");
    [selection detach];
}

@interface ArtistRows : NSObject <UITableViewDataSource>
@property (nonatomic) BOOL empty;
@end
@implementation ArtistRows
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.empty ? 0 : (section ? 1 : 20); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
}
@end

@interface ArtistPage : UIView
@end
@implementation ArtistPage
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsMake(59, 0, 34, 0); }
@end

@interface ArtistTable : UITableView
@property (nonatomic) UIEdgeInsets hostInset;
@property (nonatomic, weak) SGArtistControls *controls;
@property (nonatomic) BOOL layingOut;
@end
@implementation ArtistTable
- (void)layoutSubviews {
    expect(!self.layingOut, @"artist table layout did not recurse");
    self.layingOut = YES;
    [super layoutSubviews];
    if (!UIEdgeInsetsEqualToEdgeInsets(self.contentInset, self.hostInset)) self.contentInset = self.hostInset;
    [self.controls position];
    [(SGLikedSelection *)objc_getAssociatedObject(self, &pageKey) layoutArtistControls];
    self.layingOut = NO;
}
@end

@interface ArtistNavigation : UINavigationController
@property (nonatomic) BOOL switchingTabs, dismissing;
@end
@implementation ArtistNavigation
- (BOOL)isMovingFromParentViewController { return self.switchingTabs; }
- (BOOL)isBeingDismissed { return self.dismissing; }
@end

@interface ArtistController : UIViewController
@end
@implementation ArtistController
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    prepareSelection(self, YES);
}
@end

static void waitFor(BOOL (^condition)(void), NSString *reason);
static void checkArtistResubscribe(UIViewController *page, ArtistTable *table, SGArtistControls *controls);

static void checkArtistTransition(UIWindowScene *scene, BOOL pinned) {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyArtistOrder];
    [NSUserDefaults.standardUserDefaults setBool:pinned forKey:SGKeyArtistSearchPinned];
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.traitOverrides.displayScale = 2;
    UIViewController *tabs = [UIViewController new], *entry = [UIViewController new], *page = [ArtistController new];
    ArtistNavigation *nav = [[ArtistNavigation alloc] initWithRootViewController:[UIViewController new]];
    [entry addChildViewController:page];
    [entry.view addSubview:page.view];
    [page didMoveToParentViewController:entry];
    window.rootViewController = tabs;
    [tabs addChildViewController:nav];
    [tabs.view addSubview:nav.view];
    [nav didMoveToParentViewController:tabs];
    [window makeKeyAndVisible];
    [window layoutIfNeeded];
    ArtistTable *table = [[ArtistTable alloc] initWithFrame:page.view.bounds];
    table.accessibilityIdentifier = @"CollectionArtistView.tableView";
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, 100)];
    table.tableHeaderView = header;
    [page.view addSubview:table];
    activePages = [NSHashTable weakObjectsHashTable];
    [nav pushViewController:entry animated:NO];
    [window layoutIfNeeded];
    SGLikedSelection *selection = objc_getAssociatedObject(page, &pageKey);
    SGArtistControls *controls = selection.controls;
    UIView *slot = table.tableHeaderView;
    expect(controls.field.window == window && controls.sort.window == window && !controls.hidden &&
           !CGRectIsEmpty(controls.field.frame) && !CGRectIsEmpty(controls.sort.frame) &&
           [header isDescendantOfView:slot] && (pinned ? controls.superview == page.view : controls.superview == slot),
           @"push mounts search and sort before viewDidAppear binding or artist data");
    expect(!nav.viewControllers.firstObject.navigationItem.leftBarButtonItems.count &&
           !entry.navigationItem.leftBarButtonItems.count, @"early mounting leaves both navigation items alone");
    SGArtistScope *scope __attribute__((objc_precise_lifetime)) = [SGArtistScope new];
    SGArtistToken *token = [SGArtistToken new];
    token.cleanup = ^{};
    scope.tracksToken = token;
    scope.context = [NSURL URLWithString:@"spotify:artist:fixture"];
    scope.list = [SGArtistList new];
    [controls.sort sendAction:(UIAction *)controls.sort.menu.children[SGArtistTitle]];
    expect([controls.field becomeFirstResponder], @"artist search takes focus before the first snapshot");
    controls.field.text = @"Girl";
    [controls.field sendActionsForControlEvents:UIControlEventEditingChanged];
    Track *girl = song(@"spotify:track:g", @"Lonely Girls", @"Artist", @"Album");
    Track *first = song(@"spotify:track:a", @"Another Girl", @"Artist", @"Album");
    scope.list.source = @[girl, song(@"spotify:track:d", @"Drift Down", @"Artist", @"Album"), first];
    __block NSArray *shown;
    scope.update = ^(id<SGArtistResponse> response) { shown = response.items; };
    [activePages addObject:scope];
    LikedFixture *binder __attribute__((objc_precise_lifetime)) =
        [[LikedFixture alloc] initWithURLs:[scope.list.source valueForKey:@"URL"]];
    table.dataSource = (id)binder;
    [table setNeedsLayout];
    [table layoutIfNeeded];
    waitFor(^BOOL { return [shown isEqual:@[first, girl]]; }, @"first artist rows apply the entry query and title order");
    expect(selection.controls == controls && controls.field.isFirstResponder,
           @"binding an older snapshot preserves the focused artist search");
    attach(page, YES);
    [selection begin];
    [page beginAppearanceTransition:NO animated:YES];
    [page beginAppearanceTransition:YES animated:YES];
    [page endAppearanceTransition];
    attach(page, YES);
    expect(selection.selected && table.tableHeaderView == slot && selection.controls == controls &&
           [entry.navigationItem.leftBarButtonItems isEqual:@[selection.cancelButton, selection.actions]],
           @"cancelled pop keeps selection and the original artist bar");
    artistDidDisappear(page);
    prepareSelection(page, YES);
    attach(page, YES);
    expect(!selection.selected && selection.controls == controls && [controls.field.text isEqual:@"Girl"] &&
           [entry.navigationItem.leftBarButtonItems isEqual:@[selection.selectButton]],
           @"return from a covering modal retains search and one Select button");
    [controls.field becomeFirstResponder];
    [selection begin];
    [nav willMoveToParentViewController:nil];
    [nav.view removeFromSuperview];
    [nav removeFromParentViewController];
    nav.switchingTabs = YES;
    artistDidDisappear(page);
    nav.switchingTabs = NO;
    [tabs addChildViewController:nav];
    [tabs.view addSubview:nav.view];
    [nav didMoveToParentViewController:tabs];
    [window layoutIfNeeded];
    expect(controls.field.window == window && controls.sort.window == window && !controls.hidden &&
           table.tableHeaderView == slot && [header isDescendantOfView:slot] &&
           (pinned ? controls.superview == page.view : [controls isDescendantOfView:slot]),
           @"artist search and sort stay mounted before the return transition finishes");
    expect(!selection.selected && [entry.navigationItem.leftBarButtonItems isEqual:@[selection.selectButton]],
           @"leaving clears artist selection and restores the page's Select button");
    [table removeFromSuperview];
    attach(page, YES);
    [page.view insertSubview:table atIndex:0];
    attach(page, YES);
    expect(controls.field.window == window && controls.list == scope.list && [controls.field.text isEqual:@"Girl"] &&
           table.tableHeaderView == slot && table.keyboardDismissMode == UIScrollViewKeyboardDismissModeOnDrag,
           @"return keeps the same artist field, header and drag dismissal");
    for (NSNumber *departing in @[@NO, @YES]) {
        SGArtistControls *stale = controls;
        header = [[UIView alloc] initWithFrame:header.frame];
        table.tableHeaderView = header;
        if (departing.boolValue) artistDidDisappear(page);
        else {
            [table layoutIfNeeded];
            waitFor(^BOOL { return !stale.superview; }, @"layout retires controls from a replaced header");
        }
        [window layoutIfNeeded];
        controls = selection.controls;
        slot = table.tableHeaderView;
        UIView *parent = pinned ? page.view : slot;
        NSUInteger mounted = 0;
        for (UIView *view in parent.subviews)
            if ([view isKindOfClass:SGArtistControls.class]) mounted++;
        expect(!stale.superview && header.superview == slot && mounted == 1 && controls.superview == parent &&
               controls.field.window == window && [controls.field.text isEqual:@"Girl"] && !controls.hidden,
               @"replacement header hosts one working artist bar before reappearance");
        if (departing.boolValue) attach(page, YES);
    }
    artistDidDisappear(page);
    [token cancel];
    checkArtistResubscribe(page, table, controls);
    if (pinned) nav.dismissing = YES;
    else {
        [nav popViewControllerAnimated:NO];
        [window layoutIfNeeded];
    }
    artistDidDisappear(page);
    expect(!controls.superview && table.tableHeaderView == header && !entry.navigationItem.leftBarButtonItems.count &&
           table.keyboardDismissMode == UIScrollViewKeyboardDismissModeNone, @"pop or dismissal restores native artist UI");
    nav.dismissing = NO;
    if (!pinned) [nav pushViewController:entry animated:NO];
    else prepareSelection(page, YES);
    [window layoutIfNeeded];
    SGLikedSelection *fresh = objc_getAssociatedObject(page, &pageKey);
    expect(fresh.controls.window == window, @"re-entry shows artist search on the incoming page");
    expect(!fresh.controls.field.text.length && [header isDescendantOfView:table.tableHeaderView],
           @"re-entry starts with a fresh artist search");
    nav.dismissing = YES;
    artistDidDisappear(page);
    expect(!fresh.controls.superview && table.tableHeaderView == header, @"exit during entry restores the native header");
    activePages = nil;
    window.hidden = YES;
}

static void checkArtistEmpty(UIWindowScene *scene, BOOL pinned) {
    [NSUserDefaults.standardUserDefaults setBool:pinned forKey:SGKeyArtistSearchPinned];
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.traitOverrides.displayScale = 2;
    window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    window.rootViewController = [UIViewController new];
    [window makeKeyAndVisible];
    UIView *page = [[ArtistPage alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    [window.rootViewController.view addSubview:page];
    ArtistTable *table = [[ArtistTable alloc] initWithFrame:page.bounds style:UITableViewStylePlain];
    [page addSubview:table];
    table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    table.hostInset = UIEdgeInsetsMake(207, 0, 110, 0);
    table.contentInset = table.hostInset;
    table.contentOffset = CGPointMake(0, -207);
    ArtistRows *rows = [ArtistRows new];
    table.dataSource = rows;
    SGArtistList *model = [SGArtistList new];
    model.source = @[song(@"spotify:track:a", @"Alpha", @"Artist", @"Album")];
    UILabel *empty = [UILabel new];
    empty.text = @"You haven’t saved anything by Artist.";
    UIView *state = empty;
    if (pinned) {
        NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
        paragraph.alignment = NSTextAlignmentCenter;
        empty.attributedText = [[NSAttributedString alloc] initWithString:empty.text attributes:@{
            NSFontAttributeName: [UIFont boldSystemFontOfSize:18],
            NSForegroundColorAttributeName: UIColor.orangeColor,
            NSParagraphStyleAttributeName: paragraph
        }];
        state = [[UIStackView alloc] initWithArrangedSubviews:@[empty]];
    }
    NSAttributedString *original = empty.attributedText;
    state.accessibilityIdentifier = @"EmptyState.CollectionArtist";
    state.translatesAutoresizingMaskIntoConstraints = NO;
    empty.translatesAutoresizingMaskIntoConstraints = NO;
    SGArtistControls *controls = [[SGArtistControls alloc] initWithList:model changed:^{
        rows.empty = !model.displayed.count;
        if (!rows.empty) table.tableFooterView = nil;
        else if (!table.tableFooterView) {
            UIView *footer = [UIView new];
            table.tableFooterView = footer;
            footer.translatesAutoresizingMaskIntoConstraints = NO;
            [footer addSubview:state];
            [NSLayoutConstraint activateConstraints:@[
                [footer.leadingAnchor constraintEqualToAnchor:page.readableContentGuide.leadingAnchor],
                [footer.trailingAnchor constraintEqualToAnchor:page.readableContentGuide.trailingAnchor],
                [state.leadingAnchor constraintEqualToAnchor:footer.leadingAnchor],
                [state.trailingAnchor constraintEqualToAnchor:footer.trailingAnchor],
                [state.topAnchor constraintEqualToAnchor:footer.topAnchor constant:24],
                [state.bottomAnchor constraintEqualToAnchor:footer.bottomAnchor],
            ]];
        }
        [table reloadData];
    }];
    table.controls = controls;
    [controls installOnTable:table page:page];
    [window layoutIfNeeded];
    expect([controls.field becomeFirstResponder], @"artist search starts editing");
    void (^checkEmpty)(void) = ^{
        [window layoutIfNeeded];
        CGRect bar = [controls convertRect:controls.bounds toView:page];
        CGRect message = [empty convertRect:empty.bounds toView:page];
        expect(!CGRectIsEmpty(message) && CGRectGetMinY(message) == CGRectGetMaxY(bar) + 24,
               [NSString stringWithFormat:@"first empty layout pinned=%d bar=%@ message=%@", pinned,
                NSStringFromCGRect(bar), NSStringFromCGRect(message)]);
        for (UIView *target in @[controls.field, controls.sort]) {
            CGPoint center = [target convertPoint:CGPointMake(CGRectGetMidX(target.bounds), CGRectGetMidY(target.bounds)) toView:page];
            expect([[page hitTest:center withEvent:nil] isDescendantOfView:target], @"empty footer leaves search and sort reachable");
        }
        CGRect clear = [controls.field clearButtonRectForBounds:controls.field.bounds];
        CGPoint point = [controls.field convertPoint:CGPointMake(CGRectGetMidX(clear), CGRectGetMidY(clear)) toView:page];
        UIView *hit = [page hitTest:point withEvent:nil];
        expect(!CGRectIsEmpty(clear) && [hit isKindOfClass:UIButton.class] && [hit isDescendantOfView:controls.field],
               [NSString stringWithFormat:@"Clear button reachable at %@, hit %@", NSStringFromCGRect(clear), hit.class]);
        expect(!table.layer.needsLayout, @"empty layout settled without another table pass pending");
    };
    void (^checkNative)(void) = ^{
        expect([empty.text isEqualToString:@"You haven’t saved anything by Artist."] && empty.numberOfLines == 1 &&
               (!pinned || [empty.attributedText isEqualToAttributedString:original]), @"native artist message restored");
    };
    for (NSString *query in @[@"Alpha", @"zzz", @"  zzzz  ", @"Alpha", @"", @"zzz"]) {
        controls.field.text = query;
        [controls.field sendActionsForControlEvents:UIControlEventEditingChanged];
        if ([query containsString:@"z"]) {
            checkEmpty();
            NSString *expected = [query isEqualToString:@"zzz"] ? @"No results found for “zzz”." : @"No results found for “zzzz”.";
            expect([empty.text isEqualToString:expected], @"artist message follows the trimmed query");
            if (pinned) expect([[empty.attributedText attributesAtIndex:0 effectiveRange:NULL]
                isEqual:[original attributesAtIndex:0 effectiveRange:NULL]], @"artist message preserves native styling");
        }
        else {
            [window layoutIfNeeded];
            expect(!table.tableFooterView && [table numberOfRowsInSection:0] > 0, @"matching or clearing restores tracks");
        }
    }
    model.source = @[];
    for (NSString *query in @[@"  \t", @"zzz", @""]) {
        controls.field.text = query;
        [controls.field sendActionsForControlEvents:UIControlEventEditingChanged];
        [window layoutIfNeeded];
        if (![query isEqualToString:@"zzz"]) checkNative();
    }
    controls.field.text = @"zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz";
    [controls.field sendActionsForControlEvents:UIControlEventEditingChanged];
    checkEmpty();
    expect(empty.bounds.size.height > empty.font.lineHeight * 1.5, @"long unmatched query wraps below the bar");
    table.contentOffset = CGPointMake(0, -180);
    checkEmpty();
    [NSNotificationCenter.defaultCenter postNotificationName:UIContentSizeCategoryDidChangeNotification object:nil
        userInfo:@{UIContentSizeCategoryNewValueKey:UIContentSizeCategoryAccessibilityExtraLarge}];
    checkEmpty();
    [controls detach];
    [window layoutIfNeeded];
    checkNative();
    expect(!table.tableHeaderView && state.superview == table.tableFooterView &&
           CGRectGetMinY([empty convertRect:empty.bounds toView:table]) == 24, @"detach restores native footer");
    window.hidden = YES;
}

static void checkArtistControls(void) {
    UIView *page = [[ArtistPage alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    page.traitOverrides.displayScale = 2;
    page.traitOverrides.userInterfaceStyle = UIUserInterfaceStyleDark;
    page.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    ArtistTable *table = [[ArtistTable alloc] initWithFrame:page.bounds style:UITableViewStylePlain];
    ArtistRows *rows = [ArtistRows new];
    table.dataSource = rows;
    table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    table.hostInset = UIEdgeInsetsMake(207, 0, 110, 0);
    table.contentInset = table.hostInset;
    table.contentOffset = CGPointMake(0, -207);
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 207)];
    UIButton *play = [UIButton buttonWithType:UIButtonTypeSystem];
    play.frame = CGRectMake(288, 150, 60, 44);
    [header addSubview:play];
    [page addSubview:table];
    [page addSubview:header];
    [page layoutIfNeeded];
    SGArtistList *model = [SGArtistList new];
    Track *a = song(@"spotify:track:a", @"Zulu", @"한글", @"One");
    Track *b = song(@"spotify:track:b", @"Alpha", @"한글", @"Two");
    model.source = @[a, b];
    __block NSArray *displayed;
    SGArtistControls *controls = [[SGArtistControls alloc] initWithList:model changed:^{ displayed = model.displayed; }];
    [controls installOnTable:table page:page];
    [page layoutIfNeeded];
    expect([controls isDescendantOfView:table.tableHeaderView] &&
           (!controls.backgroundColor || CGColorGetAlpha(controls.backgroundColor.CGColor) == 0),
           @"default bar scrolls in the transparent table header");
    expect(table.keyboardDismissMode == UIScrollViewKeyboardDismissModeOnDrag, @"drag dismisses keyboard");
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:0];
    CGRect firstRow = [table convertRect:[table rectForRowAtIndexPath:first] toView:page];
    CGRect rest = [controls convertRect:controls.bounds toView:page];
    expect(CGRectGetMinY(rest) == 207 && CGRectGetMaxY(rest) < 300 &&
           CGRectGetMinY(firstRow) == CGRectGetMaxY(rest), @"controls fill the space between hero and tracks");
    UIView *slot = table.tableHeaderView;
    for (NSInteger i = 0; i < 4; i++) {
        [table setNeedsLayout];
        [table layoutIfNeeded];
        expect(UIEdgeInsetsEqualToEdgeInsets(table.contentInset, table.hostInset) && table.contentOffset.y == -207 &&
               table.tableHeaderView == slot && CGRectEqualToRect([controls convertRect:controls.bounds toView:page], rest), @"repeated active-host layout leaves geometry unchanged");
    }
    table.contentOffset = CGPointMake(0, -250);
    [table layoutIfNeeded];
    expect(CGRectGetMinY([controls convertRect:controls.bounds toView:page]) == 250, @"controls follow the pull");
    header.frame = CGRectMake(0, -107, 390, 207);
    table.contentOffset = CGPointMake(0, 120);
    [table layoutIfNeeded];
    expect(CGRectGetMaxY([controls convertRect:controls.bounds toView:page]) < 0 && table.contentOffset.y == 120,
           @"controls scroll offscreen rather than pin over tracks");
    header.frame = CGRectMake(0, 0, 390, 207);
    table.contentOffset = CGPointMake(0, -207);
    [table layoutIfNeeded];
    for (UIView *target in @[controls.field, controls.sort]) {
        CGPoint center = [target convertPoint:CGPointMake(CGRectGetMidX(target.bounds), CGRectGetMidY(target.bounds)) toView:page];
        UIView *hit = [page hitTest:center withEvent:nil];
        expect(!CGRectIsEmpty(target.frame) && [hit isDescendantOfView:target],
               [NSString stringWithFormat:@"%@ reachable: frame %@ in %@, hit %@ at %@", target.class,
                NSStringFromCGRect(target.frame), NSStringFromCGRect(controls.frame), hit.class, NSStringFromCGPoint(center)]);
    }
    expect([page hitTest:CGPointMake(310, 170) withEvent:nil] == play && table.numberOfSections == 2 &&
           [table numberOfRowsInSection:0] == 20 && [table numberOfRowsInSection:1] == 1, @"host hero and sections intact");
    controls.field.text = @"한글";
    [controls.field sendActionsForControlEvents:UIControlEventEditingChanged];
    expect([displayed isEqual:@[a,b]], @"Hangul input reaches local filter");
    NSArray *options = controls.sort.menu.children;
    expect(options.count == 4, @"four sort modes reachable");
    [controls.sort sendAction:options[1]];
    expect([displayed isEqual:@[b,a]], @"title action sorts filtered list");
    controls.field.text = @"one";
    [controls.field sendActionsForControlEvents:UIControlEventEditingChanged];
    expect([displayed isEqual:@[a]], @"Latin search narrows sorted tracks");
    controls.field.text = @"";
    [controls.field sendActionsForControlEvents:UIControlEventEditingChanged];
    expect([displayed isEqual:@[b,a]], @"clearing query keeps order");
    SGArtistList *fresh = [SGArtistList new];
    fresh.source = @[a, b];
    SGArtistControls *reopened = [[SGArtistControls alloc] initWithList:fresh changed:^{}];
    UIAction *title = (id)reopened.sort.menu.children[1];
    expect([fresh.displayed isEqual:@[b,a]] && title.state == UIMenuElementStateOn &&
           [reopened.sort.accessibilityValue isEqual:@"Title"], @"fresh scope restores selected order and menu state");
    controls.field.text = @"한글";
    [controls.field sendActionsForControlEvents:UIControlEventEditingChanged];
    [controls detach];
    expect(!controls.superview && !table.tableHeaderView && UIEdgeInsetsEqualToEdgeInsets(table.contentInset, table.hostInset) &&
           table.keyboardDismissMode == UIScrollViewKeyboardDismissModeNone, @"detach removes spacer and restores keyboard behavior");
    [header removeFromSuperview];
    header.hidden = NO;
    header.frame = CGRectMake(0, 0, 390, 207);
    table.tableHeaderView = header;
    table.hostInset = page.safeAreaInsets;
    table.contentInset = table.hostInset;
    table.contentOffset = CGPointMake(0, -59);
    table.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    controls = [[SGArtistControls alloc] initWithList:model changed:^{ displayed = model.displayed; }];
    controls.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    [controls installOnTable:table page:page];
    [page layoutIfNeeded];
    [controls setNeedsLayout];
    [controls layoutIfNeeded];
    expect([controls.field.text isEqual:@"한글"] && [controls.sort.accessibilityValue isEqual:@"Title"],
           @"re-entry keeps the scope's search and sort");
    firstRow = [table convertRect:[table rectForRowAtIndexPath:first] toView:page];
    CGRect wrapped = [controls convertRect:controls.bounds toView:page];
    expect([header isDescendantOfView:table.tableHeaderView] &&
           CGRectGetMaxY([header convertRect:header.bounds toView:page]) == CGRectGetMinY(wrapped) &&
           CGRectGetMinY(firstRow) == CGRectGetMaxY(wrapped), @"native table header stays above controls and tracks");
    expect([page hitTest:CGPointMake(310, 229) withEvent:nil] == play, @"wrapped native header play button stays interactive");
    expect(CGRectGetMaxX(controls.sort.frame) <= CGRectGetMinX(controls.field.frame), @"RTL controls mirror without overlap");
    CGFloat initialHeight = controls.bounds.size.height;
    [NSNotificationCenter.defaultCenter postNotificationName:UIContentSizeCategoryDidChangeNotification object:nil
        userInfo:@{UIContentSizeCategoryNewValueKey:UIContentSizeCategoryAccessibilityExtraLarge}];
    [page layoutIfNeeded];
    firstRow = [table convertRect:[table rectForRowAtIndexPath:first] toView:page];
    expect(controls.bounds.size.height > initialHeight && header.bounds.size.height == 207 &&
           CGRectGetMinY(firstRow) == CGRectGetMaxY([controls convertRect:controls.bounds toView:page]),
           [NSString stringWithFormat:@"Dynamic Type: initial %.1f, controls %@, native %@, slot %@, first row %@",
            initialHeight, NSStringFromCGRect(controls.frame), NSStringFromCGRect(header.frame),
            NSStringFromCGRect(table.tableHeaderView.frame), NSStringFromCGRect(firstRow)]);
    [controls detach];
    expect(table.tableHeaderView == header && !controls.superview &&
           table.keyboardDismissMode == UIScrollViewKeyboardDismissModeInteractive, @"restore original native header and preserve interactive dismissal");
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyArtistSearchPinned];
    UIView *overlay = [[UIView alloc] initWithFrame:CGRectMake(0, -107, 390, 207)];
    overlay.accessibilityIdentifier = @"PL.Header";
    [page addSubview:overlay];
    [controls installOnTable:table page:page];
    [page layoutIfNeeded];
    firstRow = [table convertRect:[table rectForRowAtIndexPath:first] toView:page];
    expect(controls.superview == page && [header isDescendantOfView:table.tableHeaderView] &&
           CGRectGetMinY(controls.frame) == 266 && CGRectGetMaxY(controls.frame) == CGRectGetMinY(firstRow),
           @"pinned bar reserves space after the native header");
    table.contentOffset = CGPointMake(0, 310);
    [table layoutIfNeeded];
    [controls position];
    expect(controls.frame.origin.y == 100 && controls.backgroundColor && CGColorGetAlpha(controls.backgroundColor.CGColor) == 1 &&
           [[page hitTest:CGPointMake(100, 122) withEvent:nil] isDescendantOfView:controls],
           @"opaque pinned bar above tracks stays below the visible PL.Header");
    overlay.hidden = YES;
    [controls position];
    expect(controls.frame.origin.y == 59, @"collapsed header leaves the pinned bar below the safe area");
    initialHeight = controls.bounds.size.height;
    overlay.hidden = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UIContentSizeCategoryDidChangeNotification object:nil
        userInfo:@{UIContentSizeCategoryNewValueKey:UIContentSizeCategoryAccessibilityExtraLarge}];
    expect(controls.frame.origin.y == 100 && controls.bounds.size.height > initialHeight &&
           table.tableHeaderView.bounds.size.height == 207 + controls.bounds.size.height,
           @"Dynamic Type repositions the pinned bar and grows its spacer");
    [controls detach];
    expect(table.tableHeaderView == header && !controls.superview, @"unpin restores the native header");
    [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyArtistSearchPinned];
    [controls installOnTable:table page:page];
    UIView *replacement = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 40)];
    table.tableHeaderView = replacement;
    [controls detach];
    expect(table.tableHeaderView == replacement, @"detach respects a host replacement");
    for (id value in @[@(-1), @4, @1.5, @YES, @"1", @[]]) {
        [NSUserDefaults.standardUserDefaults setObject:value forKey:SGKeyArtistOrder];
        expect([SGArtistList new].order == SGArtistRecent, @"invalid order falls back to recent");
    }
}

@interface SGLikedMarks (Input)
- (void)drag:(UILongPressGestureRecognizer *)press;
@end
@interface Press : UILongPressGestureRecognizer
@property (nonatomic) UIGestureRecognizerState phase;
@property (nonatomic) NSInteger index;
@end
@implementation Press
- (UIGestureRecognizerState)state { return self.phase; }
- (CGPoint)locationInView:(UIView *)view { return CGPointMake(10, self.index); }
@end
static NSIndexPath *row(NSInteger i) { return [NSIndexPath indexPathForItem:i inSection:0]; }
@interface Table : UITableView
@end
@implementation Table
- (NSIndexPath *)indexPathForRowAtPoint:(CGPoint)point { return row((NSInteger)point.y); }
@end

static void checkSelection(void) {
    Table *table = [Table new];
    table.traitOverrides.displayScale = 2;
    UISwipeGestureRecognizer *swipe = [UISwipeGestureRecognizer new];
    UITapGestureRecognizer *tap = [UITapGestureRecognizer new];
    [table addGestureRecognizer:swipe];
    [table addGestureRecognizer:tap];
    NSArray *normal = table.gestureRecognizers.copy;
    SGLikedMarks *selection = [[SGLikedMarks alloc] initWithList:table];
    SGLikedRows *rows = @{row(0):@"a", row(1):@"b", row(2):@"c", row(3):@"d"};
    NSArray *filtered = @[@"d", @"a"];
    selection.rows = ^{ return rows; };
    __block NSUInteger count = 0;
    __weak SGLikedMarks *weak = selection;
    selection.changed = ^{ count = weak.selected.count; };
    [selection selectAll:filtered];
    expect(count == 2 && [selection.selected.array isEqual:@[@"d", @"a"]] && [selection allSelected:filtered],
           @"select all filtered tracks in order");
    [selection deselectAll];
    expect(count == 0 && ![selection allSelected:filtered], @"deselect filtered");
    [selection selectAll:@[@"a", @"b", @"c", @"d"]];
    expect(count == 4 && [selection allSelected:rows.allValues], @"full list count");
    [selection restrictTo:[NSSet setWithArray:@[@"d", @"a"]]];
    expect(count == 2 && [selection allSelected:filtered], @"filter change excludes hidden tracks from actions");
    [selection deselectAll];
    expect(count == 0, @"clear remaining tracks");
    Press *press = [Press new];
    [table addGestureRecognizer:press];
    void (^drag)(UIGestureRecognizerState, NSInteger) = ^(UIGestureRecognizerState state, NSInteger index) {
        press.phase = state;
        press.index = index;
        [selection drag:press];
    };
    [selection.selected addObject:@"c"];
    drag(UIGestureRecognizerStateBegan, 1);
    drag(UIGestureRecognizerStateChanged, 3);
    expect(count == 3 && [selection.selected containsObject:@"d"], @"forward drag");
    drag(UIGestureRecognizerStateChanged, 1);
    expect([selection.selected.array isEqual:@[@"c", @"b"]], @"shrink restores earlier selection");
    drag(UIGestureRecognizerStateEnded, 0);
    expect([selection.selected.array isEqual:@[@"c", @"a", @"b"]], @"reverse through anchor");
    drag(UIGestureRecognizerStateBegan, 2);
    drag(UIGestureRecognizerStateChanged, 0);
    expect(count == 0, @"deselect backwards");
    drag(UIGestureRecognizerStateEnded, 1);
    expect([selection.selected.array isEqual:@[@"a"]], @"deselect shrink");
    drag(UIGestureRecognizerStateBegan, 1);
    drag(UIGestureRecognizerStateCancelled, 2);
    expect([selection.selected.array isEqual:@[@"a"]], @"cancel restores original set");
    [table removeGestureRecognizer:press];
    for (UIGestureRecognizer *gesture in @[table.panGestureRecognizer, tap, swipe]) {
        expect(![selection gestureRecognizer:press shouldBeRequiredToFailByGestureRecognizer:gesture],
               @"hold does not delay scroll, tap or swipe");
    }
    expect(table.panGestureRecognizer.enabled && tap.enabled && swipe.enabled &&
           table.gestureRecognizers.count == normal.count + 1, @"one hold gesture alongside pan, tap and swipe");
    [selection detach];
    expect([normal isEqual:table.gestureRecognizers], @"exit removes only the hold gesture");
}

@interface CountingMark : SGLikedMark
@property (nonatomic) NSUInteger binds;
@end
@implementation CountingMark
- (void)bind:(NSString *)uri selected:(BOOL)selected {
    self.binds++;
    [super bind:uri selected:selected];
}
@end

@interface SelectionTable : Table
@property (nonatomic, strong) UITableViewCell *fixtureCell;
@property (nonatomic, strong) LikedFixture *binder;
@property (nonatomic) NSUInteger resolutions, section;
@end
@implementation SelectionTable
- (NSArray *)visibleCells { return self.fixtureCell ? @[self.fixtureCell] : @[]; }
- (id<UITableViewDataSource>)dataSource { return (id)self.binder; }
- (NSIndexPath *)indexPathForCell:(UITableViewCell *)cell {
    self.resolutions++;
    return [NSIndexPath indexPathForRow:0 inSection:self.section];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [(SGLikedSelection *)objc_getAssociatedObject(self, &selectionKey) refresh];
}
@end

static void checkLayoutBinding(void) {
    NSURL *a = [NSURL URLWithString:@"spotify:track:1111111111111111111111"];
    NSURL *b = [NSURL URLWithString:@"spotify:track:2222222222222222222222"];
    SelectionTable *table = [SelectionTable new];
    table.traitOverrides.displayScale = 2;
    table.fixtureCell = [UITableViewCell new];
    table.binder = [[LikedFixture alloc] initWithURLs:@[]];
    SGLikedSelection *selection = [SGLikedSelection new];
    selection.list = table;
    [selection begin];
    CountingMark *mark = [[CountingMark alloc] initWithFrame:table.fixtureCell.bounds];
    [table.fixtureCell addSubview:mark];
    [selection.marks addObject:mark];
    objc_setAssociatedObject(table.fixtureCell, &markKey, mark, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    table.binder = [[LikedFixture alloc] initWithURLs:@[a, b]];
    [table layoutSubviews];
    expect([mark.uri isEqual:a.absoluteString], @"late artist model populates existing cell");
    NSUInteger reads = table.resolutions, binds = mark.binds;
    for (int i = 0; i < 5; i++) [table layoutSubviews];
    expect(table.resolutions >= reads + 5 && mark.binds == binds, @"layouts resolve rows without rebinding unchanged marks");
    table.binder = [[LikedFixture alloc] initWithURLs:@[b, a]];
    [selection toggle:mark];
    expect(!selection.selected.count && [mark.uri isEqual:b.absoluteString], @"tap verifies reordered model at same index");
    Press *press = [Press new];
    [table addGestureRecognizer:press];
    press.phase = UIGestureRecognizerStateBegan;
    [selection.choices drag:press];
    expect(mark.selected && [mark.indicator.tintColor isEqual:SGColorRGB(0x00FFFF)], @"drag selects reordered row with page accent");
    press.phase = UIGestureRecognizerStateEnded;
    [selection.choices drag:press];
    SGRAccentPublishPageColor(front.view, UIColor.yellowColor);
    expect([mark.indicator.tintColor isEqual:SGColorRGB(0xFFFF00)], @"explicit accent update still rebinds");
    binds = mark.binds;
    [table layoutSubviews];
    expect(mark.binds == binds, @"layout does not repeat explicit accent binding");
    custom = 0x00FF00;
    [table layoutSubviews];
    expect([mark.indicator.tintColor isEqual:SGColorRGB(0x00FF00)], @"changed custom selection color applies on layout");
    custom = -1;
    [table layoutSubviews];
    expect([mark.indicator.tintColor isEqual:SGColorRGB(0xFFFF00)], @"clearing custom color restores live accent");
    table.section = 1;
    binds = mark.binds;
    [table layoutSubviews];
    [table layoutSubviews];
    expect(mark.hidden && !mark.uri && !mark.selected && mark.binds == binds + 1, @"non-track transition clears only once");
    table.section = 0;
    table.binder = [[LikedFixture alloc] initWithURLs:@[a]];
    [table layoutSubviews];
    expect(!mark.hidden && !mark.selected && [mark.uri isEqual:a.absoluteString], @"filtered model restores current row");
    [selection end];
}

static void checkMark(void) {
    SGArtistControls *native = [[SGArtistControls alloc] initWithList:[SGArtistList new] changed:^{}];
    expect([native.field.tintColor isEqual:native.tintColor], @"native field retains inherited tint");
    SGLikedMark *mark = [[SGLikedMark alloc] initWithFrame:CGRectMake(0, 0, 320, 48)];
    mark.traitOverrides.displayScale = 2;
    mark.contentScaleFactor = 2;
    [mark bind:@"a" selected:YES];
    expect(mark.indicator.highlighted && [mark.indicator.tintColor isEqual:SGColorRGB(0xFF8800)] &&
           [mark.backgroundColor isEqual:[SGColorRGB(0xFF8800) colorWithAlphaComponent:0.18]], @"native accent drives mark and highlight");
    front = [UIViewController new];
    front.view.traitOverrides.displayScale = 2;
    SGRAccentStart();
    SGArtistControls *search = [[SGArtistControls alloc] initWithList:[SGArtistList new] changed:^{}];
    search.traitOverrides.displayScale = 2;
    UIColor *sortTint = search.sort.tintColor;
    expect([search.field.tintColor isEqual:SGColorRGB(0xFF0000)], @"artist caret uses picked accent");
    SGRAccentPublishPageColor(front.view, UIColor.cyanColor);
    expect([search.field.tintColor isEqual:SGColorRGB(0x00FFFF)] && [search.sort.tintColor isEqual:sortTint],
           @"automatic page accent updates caret without tinting sort");
    mark = [[SGLikedMark alloc] initWithFrame:CGRectMake(0, 0, 320, 48)];
    mark.traitOverrides.displayScale = 2;
    mark.contentScaleFactor = 2;
    [mark bind:@"a" selected:YES];
    expect([SGGreen() isEqual:SGColorRGB(0xFF0000)] && [mark.indicator.tintColor isEqual:SGColorRGB(0x00FFFF)],
           @"automatic page color overrides non-green saved pick on initial bind");
    SGRAccentPublishPageColor(front.view, UIColor.yellowColor);
    expect([mark.indicator.tintColor isEqual:SGColorRGB(0xFFFF00)] &&
           [mark.backgroundColor isEqual:[SGColorRGB(0xFFFF00) colorWithAlphaComponent:0.18]], @"automatic transition updates active mark without rebind");
    custom = 0x00FF00;
    [mark bind:@"a" selected:YES];
    SGRAccentPublishPageColor(front.view, UIColor.cyanColor);
    expect([mark.indicator.tintColor isEqual:SGColorRGB(0x00FF00)] &&
           [mark.backgroundColor isEqual:[SGColorRGB(0x00FF00) colorWithAlphaComponent:0.18]], @"custom color");
    custom = 0;
    [mark bind:@"a" selected:YES];
    expect([mark.indicator.backgroundColor isEqual:UIColor.whiteColor], @"dark tint readable");
    [mark bind:@"b" selected:NO];
    expect(!mark.indicator.highlighted && !(mark.accessibilityTraits & UIAccessibilityTraitSelected) &&
           CGColorGetAlpha(mark.backgroundColor.CGColor) == 0, @"reuse resets selection and overlay");
    [mark bind:nil selected:NO];
    expect(mark.hidden && !mark.uri, @"non-track reuse hides mark");
    custom = -1;
    checkLayoutBinding();
}

@interface Pull : UIPanGestureRecognizer
@property (nonatomic, weak) id receiver;
@property (nonatomic) SEL action;
@end
@implementation Pull
- (UIGestureRecognizerState)state { return UIGestureRecognizerStateEnded; }
- (void)addTarget:(id)target action:(SEL)action { self.receiver = target; self.action = action; }
- (void)removeTarget:(id)target action:(SEL)action {
    if (target == self.receiver && action == self.action) self.receiver = nil;
}
@end

@interface PullList : UICollectionView
@property (nonatomic, strong) Pull *pull;
@property (nonatomic) BOOL layingOut;
@end
@implementation PullList
- (UIPanGestureRecognizer *)panGestureRecognizer { return self.pull ?: super.panGestureRecognizer; }
- (void)layoutSubviews {
    if (self.layingOut) HARNESS_FAIL(@"reentrant collection layout");
    self.layingOut = YES;
    [super layoutSubviews];
    [(SGLikedSelection *)objc_getAssociatedObject(self, &selectionKey) refresh];
    self.layingOut = NO;
}
- (void)setContentInset:(UIEdgeInsets)inset {
    if (self.layingOut && !UIEdgeInsetsEqualToEdgeInsets(inset, self.contentInset)) HARNESS_FAIL(@"changed inset in layout");
    [super setContentInset:inset];
}
- (void)setContentOffset:(CGPoint)point {
    if (self.layingOut && !CGPointEqualToPoint(point, self.contentOffset)) HARNESS_FAIL(@"changed offset in layout");
    [super setContentOffset:point];
}
- (void)setFrame:(CGRect)frame {
    if (self.layingOut && !CGRectEqualToRect(frame, self.frame)) HARNESS_FAIL(@"changed frame in layout");
    [super setFrame:frame];
}
@end

static void waitFor(BOOL (^condition)(void), NSString *reason) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (!condition() && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
    expect(condition(), reason);
}

__attribute__((objc_runtime_name("_TtC25Collection_DataLoaderImpl28CollectionDataLoaderResponse")))
@interface FeedResponse : NSObject <SGArtistResponse>
@property (nonatomic, copy) NSArray<id<SGArtistTrack>> *items;
@property (nonatomic) NSUInteger unfilteredLength, unrangedLength, length, availableOfflineStatus;
@end
@implementation FeedResponse
@end

@interface LibrarySnapshot : FeedResponse
@property (nonatomic, copy) dispatch_block_t onRelease;
@end
@implementation LibrarySnapshot
- (void)dealloc {
    if (NSThread.isMainThread) HARNESS_FAIL(@"full library released on main");
    if (_onRelease) dispatch_async(dispatch_get_main_queue(), _onRelease);
}
@end

@interface LibraryTrack : Track
@end
static NSUInteger libraryURLsOnMain, libraryCreditReads;
@implementation LibraryTrack
- (NSArray *)artists {
    if (NSThread.isMainThread) HARNESS_FAIL(@"library credits read on main");
    libraryCreditReads++;
    return super.artists;
}
- (NSURL *)URL {
    if (NSThread.isMainThread) libraryURLsOnMain++;
    return super.URL;
}
- (NSString *)name {
    if (NSThread.isMainThread) HARNESS_FAIL(@"library sort read title on main");
    return super.name;
}
@end

@implementation NSURL (ArtistFixture)
- (NSURL *)spt_freeTierCollectionArtistRedirectURI {
    return [self.absoluteString isEqual:@"spotify:artist:fixture"] ?
        [NSURL URLWithString:@"spotify:artist:1111111111111111111111"] : nil;
}
@end

@interface _TtC25Collection_DataLoaderImpl42CollectionDataLoaderArtistMetadataResponse : NSObject <SGArtistMetadata>
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSURL *URL, *collectionURL;
@property (nonatomic, copy) NSDate *addTime;
@property (nonatomic, copy) NSDictionary *artistPortraits;
@property (nonatomic) BOOL isFollowed, isBanned;
@property (nonatomic) NSUInteger artistTracksCount, availableOfflineStatus;
@end
@implementation _TtC25Collection_DataLoaderImpl42CollectionDataLoaderArtistMetadataResponse
@end

__attribute__((objc_runtime_name("_TtC25Collection_DataLoaderImpl29CollectionEsperantoDataLoader")))
@interface ArtistLoader : NSObject <SGArtistLoader, SGArtistCancellation, SGArtistFetchOptions>
@property (nonatomic) NSTimeInterval minimumUpdateInterval;
@property (nonatomic, copy) SGTracksUpdate update;
@end
@implementation ArtistLoader
+ (void)load {
    const char *names[] = {
        "_TtP24Collection_DataLoaderAPI40SPTCollectionPlatformAlbumMetadataFields_",
        "_TtP27CollectionArtist_ArtistImpl26CollectionArtistCosmosItem_",
        "_TtP24Collection_DataLoaderAPI29SPTCollectionPlatformFieldURL_",
        "_TtP24Collection_DataLoaderAPI33SPTCollectionPlatformTrackArtists_",
        "_TtP24Collection_DataLoaderAPI38SPTCollectionPlatformTrackOfflineState_",
        "_TtP24Collection_DataLoaderAPI30SPTCollectionPlatformFieldName_",
        "_TtP24Collection_DataLoaderAPI35SPTCollectionPlatformTrackAlbumName_",
    };
    for (size_t i = 0; i < sizeof(names) / sizeof(*names); i++)
        objc_registerProtocol(objc_allocateProtocol(names[i]));
    if (!getenv("ARTIST_MISSING_TOKEN"))
        objc_registerProtocol(objc_allocateProtocol("SPTCollectionPlatformDataLoaderRequestToken"));
}
- (id)subscribeArtistTracksForArtistURL:(NSURL *)artist withPolicyProtocols:(NSArray *)fields
    options:(id<SGArtistFetchOptions>)options completion:(SGTracksUpdate)update onError:(SGArtistError)error {
    self.update = update;
    return self;
}
- (id)subscribeArtistAlbumsMetadataForArtistURL:(NSURL *)artist withPolicyProtocols:(NSArray *)fields
    options:(id)options completion:(id)completion onError:(id)error { HARNESS_FAIL(@"unexpected album request"); }
- (id)subscribeArtistViewForArtistURL:(NSURL *)artist withMetadataProtocols:(NSArray *)fields
    andTracksProtocols:(NSArray *)tracks options:(id)options completion:(SGMetadataUpdate)completion
    onError:(SGArtistError)error {
    completion([_TtC25Collection_DataLoaderImpl42CollectionDataLoaderArtistMetadataResponse new], [FeedResponse new]);
    return [SGArtistToken new];
}
- (void)cancel { self.update = nil; }
@end

@interface FetchLoader : ArtistLoader
@property (nonatomic, copy) SGTracksUpdate fetched;
@property (nonatomic, copy) SGArtistError failed;
@end
@implementation FetchLoader
- (void)fetchAllTracksWithPolicyProtocols:(NSArray *)fields options:(id<SGArtistFetchOptions>)options
    replyOnMainThread:(BOOL)main completion:(SGTracksUpdate)update onError:(SGArtistError)error {
    expect(!main && options != self && options.minimumUpdateInterval == self.minimumUpdateInterval &&
           [fields containsObject:artistsField] && [fields containsObject:urlField] &&
           [fields containsObject:nameField] && [fields containsObject:albumNameField], @"unfiltered library requests credits and searchable fields");
    self.fetched = update;
    self.failed = error;
}
@end

@interface LibraryLoader : ArtistLoader
@end
@implementation LibraryLoader
- (id<SGArtistCancellation>)subscribeAllTracksWithPolicyProtocols:(NSArray *)fields
    options:(id<SGArtistFetchOptions>)options completion:(SGTracksUpdate)update onError:(SGArtistError)error {
    self.update = update;
    return self;
}
@end

static BOOL nativeRow, nativeHeader;
@interface LikedFixture (ArtistRows)
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path;
@end
@implementation LikedFixture (ArtistRows)
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return 0; }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path { nativeRow = YES; }
@end

@interface _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView : UIView
- (void)uiButtonTapped;
@end
@implementation _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView
- (void)uiButtonTapped { nativeHeader = YES; }
@end
@interface CollectionArtistViewController : UIViewController
@end
@implementation CollectionArtistViewController
@end

@implementation SPTPlayerTrack
- (instancetype)initWithURI:(NSURL *)uri albumURI:(NSURL *)album artistURI:(NSURL *)artist andUID:(NSString *)uid {
    if ((self = [super init])) _URI = uri;
    return self;
}
@end
@interface SPTPlayerContext ()
@property (nonatomic, copy) NSArray *tracks;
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
@end
@implementation SPTSkipToTrack
- (instancetype)initWithTrackURI:(NSURL *)uri {
    if ((self = [super init])) _target = uri;
    return self;
}
- (instancetype)initWithTrackIndex:(NSNumber *)index { HARNESS_FAIL(@"unexpected artist playback index"); }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
@implementation SPTPlayerOptionOverrides
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
@implementation SPTPlayOptions @end

@interface ArtistPlayer : NSObject <SGPlaybackCommand>
@property (nonatomic, strong) SPTPlayerContext *context;
@property (nonatomic, strong) NSURL *target;
@end
@implementation ArtistPlayer
- (id)playContext:(SPTPlayerContext *)context options:(SPTPlayOptions *)options {
    self.context = context;
    self.target = options.skipTo.target;
    return self;
}
- (id)addErrorCallback:(void (^)(NSError *))callback on:(dispatch_queue_t)queue { return self; }
@end
static ArtistPlayer *artistPlayer;
id SGPlayer(void) { return artistPlayer; }
SPTPlayerState *SGPlayerState(void) { return nil; }

static void checkArtistLoader(ArtistLoader *loader) {
    nativeRow = nativeHeader = NO;
    BOOL library = loader.class != ArtistLoader.class;
    FetchLoader *fetch = [loader isKindOfClass:FetchLoader.class] ? (id)loader : nil;
    if (library) expect(configureArtistLoader(loader.class, objc_getProtocol("SPTCollectionPlatformDataLoaderRequestToken")),
                        @"library loader available");
    UIViewController *page = [CollectionArtistViewController new];
    ArtistTable *table = [[ArtistTable alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    table.traitOverrides.displayScale = 2;
    table.accessibilityIdentifier = @"CollectionArtistView.tableView";
    [page.view addSubview:table];
    _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView *button = [_TtC28EncoreConsumerMobile_BaseKit14PlayButtonView new];
    button.accessibilityIdentifier = @"header-play-button";
    [page.view addSubview:button];
    artistPlayer = [ArtistPlayer new];
    SGLikedSelection *selection = prepareSelection(page, YES);
    [selection layoutArtistControls];
    loader.minimumUpdateInterval = 0.5;
    NSURL *context = [NSURL URLWithString:@"spotify:artist:fixture"];
    Track *z = song(@"spotify:track:1111111111111111111111", @"Zulu", @"Artist", @"Live");
    Track *a = song(@"spotify:track:2222222222222222222222", @"Alpha", @"Guest", @"Live");
    Track *b = song(@"spotify:track:3333333333333333333333", @"Beta", @"Artist", @"Studio");
    a.isPlayStatePlayable = z.isPlayStatePlayable = YES;
    FeedResponse *snapshot = [FeedResponse new];
    snapshot.items = @[z, b, a];
    if (library) {
        Track *credit = z.artists.firstObject;
        credit.URL = [context spt_freeTierCollectionArtistRedirectURI];
        b.artists = @[credit];
        Track *other = a.artists.firstObject;
        other.URL = [NSURL URLWithString:@"spotify:artist:2222222222222222222222"];
        a.artists = @[other, credit];
        Track *unrelated = song(@"spotify:track:4444444444444444444444", @"Other", @"Guest", @"Live");
        unrelated.artists = @[other];
        snapshot.items = @[z, unrelated, b, a];
    }
    snapshot.availableOfflineStatus = 2;
    __block id<SGArtistResponse> shown;
    __block LikedFixture *binder;
    Protocol *item = objc_getProtocol("_TtP27CollectionArtist_ArtistImpl26CollectionArtistCosmosItem_");
    id<SGArtistCancellation> token = [loader subscribeArtistTracksForArtistURL:context
        withPolicyProtocols:@[item] options:loader completion:^(id<SGArtistResponse> result) {
            shown = result;
            binder = [[LikedFixture alloc] initWithURLs:[result.items valueForKey:@"URL"]];
            table.dataSource = (id)binder;
            [selection layoutArtistControls];
        } onError:^(NSError *error) { HARNESS_FAIL(@"unexpected artist error: %@", error); }];
    __block NSUInteger count;
    id<SGArtistCancellation> metadataToken;
    if (library) {
        metadataToken = [loader subscribeArtistViewForArtistURL:context withMetadataProtocols:@[] andTracksProtocols:@[item]
            options:loader completion:^(id<SGArtistMetadata> metadata, id<SGArtistResponse> tracks) {
                count = metadata.artistTracksCount;
            } onError:nil];
        waitFor(^BOOL { return loader.update != nil; }, @"artist subscription started");
    } else expect(loader.update != nil, @"artist-only subscription uses native delivery");
    NSIndexPath *second = [NSIndexPath indexPathForRow:1 inSection:0];
    if (getenv("ARTIST_MISSING_TOKEN")) {
        loader.update(snapshot);
        expect(token == loader && shown == snapshot, @"missing request protocol leaves loader unhooked");
        expect(selection && !selection.controls && !table.tableHeaderView && !selection.artistBindingPending,
               @"unsupported artist page keeps native header without scheduling a bind");
        [binder tableView:table didSelectRowAtIndexPath:second];
        [button uiButtonTapped];
        expect(nativeRow && nativeHeader && !artistPlayer.context, @"unavailable loader preserves native playback");
        [token cancel];
        detach(page);
        return;
    }
    expect(selection.controls && !selection.artistBindingPending, @"mounted controls wait for artist rows without polling");
    if (fetch) {
        loader.update([FeedResponse new]);
        waitFor(^BOOL { return fetch.fetched != nil; }, @"empty native artist result requests full library");
        fetch.fetched(snapshot);
    } else loader.update(snapshot);
    waitFor(^BOOL { return shown && !selection.artistBindingPending; }, @"native snapshot binds after the first rows");
    if (library) expect([shown.items isEqual:@[z, b, a]] && count == 3, @"secondary credit included in rows and metadata count");
    [selection begin];
    [selection.choices selectAll:@[z.URL.absoluteString, b.URL.absoluteString]];
    SGArtistControls *controls = selection.controls;
    [controls.sort sendAction:(UIAction *)controls.sort.menu.children[SGArtistTitle]];
    controls.field.text = @"live";
    [controls.field sendActionsForControlEvents:UIControlEventEditingChanged];
    expect([shown.items isEqual:@[a, z]] && shown.length == 2 && shown.unfilteredLength == 3 &&
           shown.availableOfflineStatus == 2, @"artist rows search album and sort title including guest track");
    expect([selection.selected.array isEqual:@[z.URL.absoluteString]], @"native filtering removes hidden selections");
    expect(!selection.artistBindingPending, @"settled native controls do not schedule another bind");
    [selection end];
    [binder tableView:table didSelectRowAtIndexPath:second];
    expect(!nativeRow && [artistPlayer.context.URI isEqual:context] && [artistPlayer.target isEqual:z.URL] &&
           [[artistPlayer.context.tracks valueForKey:@"URI"] isEqual:@[a.URL, z.URL]],
           @"row hook submits sorted search results starting at the selected URI");
    artistPlayer.context = nil;
    [button uiButtonTapped];
    expect(!nativeHeader && [artistPlayer.context.URI isEqual:context] && [artistPlayer.target isEqual:a.URL] &&
           [[artistPlayer.context.tracks valueForKey:@"URI"] isEqual:@[a.URL, z.URL]],
           @"header hook submits the same queue from its first URI");
    artistPlayer.context = nil;
    [token cancel];
    [metadataToken cancel];
    [selection layoutArtistControls];
    expect(!loader.update && !selection.artistBindingPending, @"cancelled artist feed disconnects without layout polling");
    [binder tableView:table didSelectRowAtIndexPath:second];
    [button uiButtonTapped];
    expect(nativeRow && nativeHeader && !artistPlayer.context, @"cancelled subscription falls back to native playback");
    detach(page);
    artistPlayer = nil;
}

static void checkFetchFailure(void) {
    FetchLoader *loader = [FetchLoader new];
    NSError *failure = [NSError errorWithDomain:@"library" code:1 userInfo:nil];
    __block NSError *reported;
    id<SGArtistCancellation> token = [loader subscribeArtistTracksForArtistURL:[NSURL URLWithString:@"spotify:artist:fixture"]
        withPolicyProtocols:@[pageFields] options:loader completion:^(id<SGArtistResponse> result) {
            HARNESS_FAIL(@"obsolete fetch published");
        } onError:^(NSError *error) { reported = error; }];
    waitFor(^BOOL { return loader.update != nil; }, @"artist updates connected");
    loader.update([FeedResponse new]);
    waitFor(^BOOL { return loader.fetched != nil; }, @"first fetch pending");
    SGTracksUpdate obsolete = loader.fetched;
    loader.fetched = nil;
    loader.update([FeedResponse new]);
    waitFor(^BOOL { return loader.fetched != nil; }, @"artist change refreshes library");
    obsolete([FeedResponse new]);
    loader.failed(failure);
    waitFor(^BOOL { return reported != nil; }, @"current fetch failure delivered");
    expect(reported == failure && !loader.update, @"library error disconnects native subscription");
    [token cancel];
}

static void checkArtistResubscribe(UIViewController *page, ArtistTable *table, SGArtistControls *controls) {
    Track *girl = song(@"spotify:track:g", @"Lonely Girls", @"Artist", @"Album");
    Track *drift = song(@"spotify:track:d", @"Drift Down", @"Artist", @"Album");
    NSURL *context = [NSURL URLWithString:@"spotify:artist:fixture"];
    for (Track *track in @[girl, drift]) [(Track *)track.artists.firstObject setURL:context];
    LikedFixture *binder __attribute__((objc_precise_lifetime)) = [[LikedFixture alloc] initWithURLs:@[girl.URL, drift.URL]];
    table.dataSource = (id)binder;
    LibraryLoader *loader = [LibraryLoader new];
    FeedResponse *snapshot = [FeedResponse new];
    snapshot.items = @[girl, drift];
    for (NSNumber *late in @[@NO, @YES]) {
        if (late.boolValue) {
            attach(page, YES);
            expect(controls.window && [controls.field.text isEqual:@"Girl"], @"query stays mounted while awaiting subscription");
        }
        SGArtistScope *scope = [SGArtistScope new];
        scope.artist = context.absoluteString;
        scope.context = context;
        __block NSArray *displayed;
        scope.update = ^(id<SGArtistResponse> response) {
            displayed = response.items;
            [table reloadData];
        };
        SGArtistToken *token = [SGArtistFeed subscribe:scope loader:loader policy:@[] options:loader watch:nil];
        waitFor(^BOOL { return loader.update != nil; }, @"replacement artist feed subscribed");
        loader.update(snapshot);
        waitFor(^BOOL { return displayed != nil; }, @"replacement artist tracks delivered");
        if (!late.boolValue) attach(page, YES);
        waitFor(^BOOL { return [displayed isEqual:@[girl]]; }, @"replacement feed applies page query");
        expect(controls.window && [controls.field.text isEqual:@"Girl"], @"same field retains the query across resubscription");
        controls.field.text = @"Drift";
        [controls.field sendActionsForControlEvents:UIControlEventEditingChanged];
        expect([displayed isEqual:@[drift]], @"edits publish to the current artist feed");
        controls.field.text = @"Girl";
        [controls.field sendActionsForControlEvents:UIControlEventEditingChanged];
        ArtistNavigation *nav = (ArtistNavigation *)page.navigationController;
        nav.switchingTabs = YES;
        artistDidDisappear(page);
        nav.switchingTabs = NO;
        [token cancel];
    }
}

static void checkLibraryChanges(void) {
    LibraryLoader *loader = [LibraryLoader new];
    SGArtistScope *scope = [SGArtistScope new];
    scope.artist = @"spotify:artist:artist";
    scope.context = [NSURL URLWithString:@"spotify:collection:artist:artist"];
    scope.list = [SGArtistList new];
    scope.list.order = SGArtistTitle;
    UITableView *table = [UITableView new];
    scope.table = table;
    SGLikedSelection *selection = [SGLikedSelection new];
    selection.list = table;
    __block NSArray *published;
    uint64_t start;
    scope.update = ^(id<SGArtistResponse> result) {
        expect(NSThread.isMainThread, @"artist observer updates on main");
        published = result.items;
    };
    SGArtistToken *token = [SGArtistFeed subscribe:scope loader:loader policy:@[] options:loader watch:nil];
    waitFor(^BOOL { return loader.update != nil; }, @"artist subscribed");
    Track *artist = [Track new];
    artist.URL = [NSURL URLWithString:scope.artist];
    for (NSNumber *size in @[@10000, @10001, @10000]) {
        published = nil;
        libraryURLsOnMain = 0;
        @autoreleasepool {
            NSMutableArray *tracks = [NSMutableArray array];
            for (NSUInteger i = 0; i < size.unsignedIntegerValue; i++) {
                Track *track = [LibraryTrack new];
                track.URL = [NSURL URLWithString:[NSString stringWithFormat:@"spotify:track:%022lu", (unsigned long)i]];
                track.artists = @[artist];
                track.name = [NSString stringWithFormat:@"Song %lu", (unsigned long)(10000 - i)];
                [tracks addObject:track];
            }
            LibrarySnapshot *snapshot = [LibrarySnapshot new];
            snapshot.items = tracks;
            start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
            loader.update(snapshot);
        }
        waitFor(^BOOL { return published != nil; }, @"large library published");
        uint64_t elapsed = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start;
        printf("%ld tracks: artist page main CPU %.3f ms, %lu URL reads on main\n",
               (long)size.integerValue, elapsed / 1e6, (unsigned long)libraryURLsOnMain);
        expect(elapsed < NSEC_PER_SEC / 60 && !libraryURLsOnMain, @"artist publication fits one frame without scanning tracks on main");
        NSString *first = size.integerValue == 10001 ? @"spotify:track:0000000000000000010000" : @"spotify:track:0000000000000000009999";
        expect(published.count == size.integerValue && [[(Track *)published.firstObject URL].absoluteString isEqual:first],
               @"artist title order follows like and unlike");
        if (!selection.selecting) {
            [selection begin];
            [selection.selected addObject:first];
        } else if (size.integerValue == 10001) {
            expect(selection.selected.count == 1, @"like preserves existing selection");
            [selection.selected addObject:first];
        } else {
            expect([selection.selected.array isEqual:@[first]], @"unlike drops only the removed selection");
        }
    }
    [selection end];
    NSArray *profileTracks = published;
    __block BOOL released = NO;
    @autoreleasepool {
        LibrarySnapshot *snapshot = [LibrarySnapshot new];
        snapshot.items = published;
        snapshot.onRelease = ^{ released = YES; };
        published = nil;
        loader.update(snapshot);
        [token cancel];
    }
    waitFor(^BOOL { return released; }, @"cancelled library snapshot released");
    expect(!published && !loader.update, @"cancellation before delivery suppresses publication and disconnects the idle feed");
    SGArtistScope *profile = [SGArtistScope new];
    profile.artist = scope.artist;
    profile.update = scope.update;
    SGArtistToken *profileToken = [SGArtistFeed subscribe:profile loader:loader policy:@[] options:loader watch:nil];
    waitFor(^BOOL { return loader.update != nil; }, @"artist profile subscribed");
    @autoreleasepool {
        LibrarySnapshot *snapshot = [LibrarySnapshot new];
        snapshot.items = profileTracks;
        libraryURLsOnMain = 0;
        start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
        loader.update(snapshot);
    }
    waitFor(^BOOL { return published != nil; }, @"artist profile published");
    uint64_t elapsed = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start;
    printf("10000 tracks: artist profile main CPU %.3f ms\n", elapsed / 1e6);
    expect(elapsed < NSEC_PER_SEC / 60 && !libraryURLsOnMain && published.count == 10000,
           @"artist profile publishes matching tracks within a frame");
    Track *first = [Track new], *second = [Track new], *duplicate = [Track new];
    first.URL = artist.URL;
    second.URL = [NSURL URLWithString:@"spotify:artist:second"];
    duplicate.URL = [NSURL URLWithString:@"spotify:artist:second?context=profile"];
    for (NSUInteger i = 0; i < 322; i++) {
        Track *track = profileTracks[i];
        track.artists = i < 93 ? @[first, second, duplicate] : @[first];
    }
    for (NSUInteger i = 322; i < profileTracks.count; i++) [(Track *)profileTracks[i] setArtists:@[]];
    FeedResponse *changed = [FeedResponse new];
    changed.items = profileTracks;
    libraryCreditReads = 0;
    loader.update(changed);
    waitFor(^BOOL { return published.count == 322; }, @"artist profile reflects the replacement snapshot");
    SGArtistScope *related = [SGArtistScope new];
    related.artist = second.URL.absoluteString;
    __block NSArray *other;
    related.update = ^(id<SGArtistResponse> result) { other = result.items; };
    SGArtistToken *otherToken = [SGArtistFeed subscribe:related loader:loader policy:@[] options:loader watch:nil];
    waitFor(^BOOL { return other != nil; }, @"related artist uses the live feed");
    printf("10000 tracks: %lu/%lu liked, %lu credit reads\n", (unsigned long)published.count,
           (unsigned long)other.count, (unsigned long)libraryCreditReads);
    expect([other isEqual:[profileTracks subarrayWithRange:NSMakeRange(0, 93)]] && libraryCreditReads == 10000,
           @"related profiles share one credit pass and count each collaboration once");
    [otherToken cancel];
    [profileToken cancel];
}

static void waitDismissed(UIView *view) {
    waitFor(^BOOL { return view && !view.window; }, @"search left the window");
}

@interface PlaylistModel : NSObject <UICollectionViewDataSource>
@property (nonatomic, strong) NSURL *playlistURL;
@end
@implementation PlaylistModel
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section { return 2; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [list dequeueReusableCellWithReuseIdentifier:@"item" forIndexPath:path];
    cell.accessibilityIdentifier = path.item == 0 ? @"Playlist.ItemCell" : @"Playlist.Recommendation";
    cell.contentView.accessibilityIdentifier = path.item == 0 ? @"Components.UI.ContextMenuButton-1111111111111111111111"
        : @"Components.UI.ContextMenuButton-9999999999999999999999";
    return cell;
}
@end

static UIAction *menuAction(SGLikedSelection *selection, NSString *name) {
    for (UIAction *item in [selection menuActions]) if ([item.title isEqual:name]) return item;
    return nil;
}

@interface PlaylistNavigation : UINavigationController
@property (nonatomic) BOOL appeared;
@end
@implementation PlaylistNavigation
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.appeared = YES;
}
@end

static void checkOrdinaryPlaylist(UIWindowScene *scene) {
    PlaylistModel *model = [PlaylistModel new];
    NSArray *urls = @[[NSURL URLWithString:@"spotify:track:1111111111111111111111"],
                      [NSURL URLWithString:@"spotify:track:2222222222222222222222"]];
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.traitOverrides.displayScale = 2;
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.itemSize = CGSizeMake(300, 56);
    PullList *list = [[PullList alloc] initWithFrame:CGRectMake(0, 0, 320, 120) collectionViewLayout:layout];
    list.accessibilityIdentifier = @"SPTFreeTierPlaylistTableView";
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.pull = [Pull new];
    PlaylistPageFixture *page = [[PlaylistPageFixture alloc] initWithModel:model urls:urls];
    [page.view addSubview:list];
    UIBarButtonItem *original = [[UIBarButtonItem alloc] initWithTitle:@"Existing" style:UIBarButtonItemStylePlain target:nil action:nil];
    page.navigationItem.leftBarButtonItems = @[original];
    PlaylistNavigation *navigation = [[PlaylistNavigation alloc] initWithRootViewController:page];
    window.rootViewController = navigation;
    [window makeKeyAndVisible];
    waitFor(^BOOL{ return navigation.appeared; }, @"playlist navigation appeared");
    NSObject *source __attribute__((objc_precise_lifetime)) = [page dataSourceFor:list];
    HARNESS_CHECK(source);
    [window layoutIfNeeded];
    model.playlistURL = [NSURL URLWithString:@"spotify:artist:1111111111111111111111"];
    attach(page, NO);
    expect(!objc_getAssociatedObject(page, &pageKey), @"FTP non-playlist ignored");
    model.playlistURL = [NSURL URLWithString:@"spotify:playlist:1111111111111111111111"];
    attach(page, NO);
    SGLikedSelection *selection = objc_getAssociatedObject(page, &pageKey);
    expect(!list.pull.receiver && selection.selectButton && page.navigationItem.leftBarButtonItems.firstObject == original,
           @"playlist without ownership gate preserves native button and has no Liked Songs search");
    [selection begin];
    UIControl *sender = [UIControl new];
    list.frame = CGRectMake(0, 0, 320, 420);
    [list layoutIfNeeded];
    UICollectionViewCell *suggestion = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:1]];
    expect(suggestion && !objc_getAssociatedObject(suggestion, &markKey), @"extender reuses playlist cells but never receives a mark");
    [sender sendAction:menuAction(selection, @"Select All")];
    expect([selection.actions.accessibilityLabel isEqual:@"Selected: 2"] && !menuAction(selection, @"Remove from Liked Songs"),
           @"Select All excludes section elements; playlist cannot remove likes");
    UIViewController *sheet = [UIViewController new];
    sheet.modalPresentationStyle = UIModalPresentationFullScreen;
    __block BOOL presented = NO;
    [page presentViewController:sheet animated:NO completion:^{ presented = YES; }];
    waitFor(^BOOL{ return presented && sheet.view.window && !page.view.window; }, @"covered playlist");
    expect(coveredBySheet(page), @"a covering sheet is not a departure");
    [sheet dismissViewControllerAnimated:NO completion:^{ presented = NO; }];
    waitFor(^BOOL{ return !presented && page.view.window && !page.presentedViewController; }, @"playlist uncovered");
    attach(page, NO);
    CollectionFixture *collection = [CollectionFixture new];
    sg_platform = collection;
    [sender sendAction:menuAction(selection, @"Add to Liked Songs")];
    waitFor(^BOOL{ return notice != nil; }, @"one bulk failure");
    expect([collection.added isEqual:urls] && [notice isEqual:@"Couldn’t update the selected songs."] && selection.selecting,
           @"failed bulk like keeps selection");
    collection.added = nil;
    collection.succeed = YES;
    notice = nil;
    [sender sendAction:menuAction(selection, @"Add to Liked Songs")];
    waitFor(^BOOL{ return notice != nil; }, @"one bulk confirmation");
    expect([collection.added isEqual:urls] && [notice isEqual:@"Added to Liked Songs"] && !selection.selecting,
           @"successful bulk like exits selection");
    notice = nil;
    detach(page);
    expect([page.navigationItem.leftBarButtonItems isEqual:@[original]], @"restored leading items");
    PlaylistPageFixture *partial = [[PlaylistPageFixture alloc] initWithModel:model urls:@[]];
    [list removeFromSuperview];
    list.dataSource = nil;
    [list registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"item"];
    list.dataSource = model;
    [list reloadData];
    [partial.view addSubview:list];
    [page.navigationController setViewControllers:@[partial] animated:NO];
    [window layoutIfNeeded];
    [list layoutIfNeeded];
    attach(partial, NO);
    SGLikedSelection *visible = objc_getAssociatedObject(partial, &pageKey);
    [visible begin];
    UIAction *fallback = menuAction(visible, @"Select Visible Songs");
    expect(fallback && !menuAction(visible, @"Select All"), @"unreadable playlist only selects visible songs");
    [sender sendAction:fallback];
    expect([visible.selected.array isEqual:@[@"spotify:track:1111111111111111111111"]], @"recommendation excluded from visible songs");
    detach(partial);
    expect(!visible.selecting && !partial.navigationItem.leftBarButtonItems.count, @"departure clears playlist selection");
    window.hidden = YES;
}

static void checkSearchActions(SGLikedSelection *selection, UIButton *button, NSArray<NSURL *> *urls, BOOL liked) {
    NSArray *uris = [urls valueForKey:@"absoluteString"];
    UIControl *sender = [UIControl new];
    void (^selectAll)(void) = ^{
        if (!selection.selecting) [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        expect(button.menu && button.showsMenuAsPrimaryAction, @"search button offers actions");
        [sender sendAction:menuAction(selection, @"Select All")];
        expect([selection.selected.array isEqual:uris], @"all filtered songs, no unmatched tracks");
    };
    selectAll();
    [sender sendAction:menuAction(selection, @"Deselect All")];
    expect(!selection.selected.count && !menuAction(selection, @"Add to Queue"), @"deselect clears batch actions");
    selectAll();
    [sender sendAction:menuAction(selection, @"Add to Queue")];
    expect([queued isEqual:uris] && !selection.selecting, @"queue the selected matches");
    queued = nil;
    selectAll();
    [sender sendAction:menuAction(selection, @"Add to Playlist")];
    NSURLComponents *route = [NSURLComponents componentsWithURL:opened resolvingAgainstBaseURL:NO];
    expect([route.path isEqual:@"add-to-playlist"] && [route.queryItems.firstObject.name isEqual:@"entities"] &&
           [route.queryItems.firstObject.value isEqual:[uris componentsJoinedByString:@","]] && !selection.selecting,
           @"playlist picker receives just the matching entities");
    opened = nil;
    selectAll();
    if (liked) {
        expect(!menuAction(selection, @"Add to Liked Songs"), @"liked search does not offer adding likes");
        void (^removeMatches)(BOOL) = ^(BOOL confirmed) {
            [sender sendAction:menuAction(selection, @"Remove from Liked Songs")];
            UIViewController *page = selection.page;
            waitFor(^BOOL { return page.presentedViewController.view.window && !page.presentedViewController.isBeingPresented; },
                    @"liked removal requires confirmation");
            UIAlertController *alert = (id)page.presentedViewController;
            UIAlertAction *remove = alert.actions.lastObject;
            expect(!removedURLs && remove.style == UIAlertActionStyleDestructive, @"removal not committed before confirmation");
            if (confirmed) {
                void (^confirm)(UIAlertAction *) = [remove valueForKey:@"handler"];
                confirm(remove);
            }
            [alert dismissViewControllerAnimated:NO completion:nil];
            waitFor(^BOOL { return !page.presentedViewController; }, @"closed confirmation");
        };
        if (selection.panel) {
            removeMatches(NO);
            expect(!removedURLs && [selection.panel.matches isEqual:uris] && [selection.selected.array isEqual:uris],
                   @"cancel preserves liked results and selection");
            removeMatches(YES);
            finishRemoval(NO);
            waitFor(^BOOL { return notice != nil; }, @"failed removal reported");
            expect([selection.panel.matches isEqual:uris], @"failed removal leaves matching likes selectable");
            notice = nil;
            removedURLs = nil;
            selectAll();
        }
        removeMatches(YES);
        expect([removedURLs isEqual:urls] && !selection.selecting, @"remove only matching likes");
        if (selection.panel) selectAll();
        finishRemoval(YES);
        finishRemoval = nil;
        removedURLs = nil;
    } else {
        expect(!menuAction(selection, @"Remove from Liked Songs"), @"ordinary search cannot remove likes");
        CollectionFixture *collection = [CollectionFixture new];
        collection.succeed = YES;
        sg_platform = collection;
        [sender sendAction:menuAction(selection, @"Add to Liked Songs")];
        waitFor(^BOOL { return !selection.selecting; }, @"finished adding likes");
        expect([collection.added isEqual:urls] && [notice isEqual:@"Added to Liked Songs"], @"like just the matching tracks");
        notice = nil;
    }
}

static void toggleSearchMarks(SGLikedSelection *selection, UIView *first, UIView *second, NSArray *urls) {
    SGLikedMark *a = objc_getAssociatedObject(first, &markKey);
    SGLikedMark *b = objc_getAssociatedObject(second, &markKey);
    [a sendActionsForControlEvents:UIControlEventTouchUpInside];
    [b sendActionsForControlEvents:UIControlEventTouchUpInside];
    expect(a.selected && b.selected && [selection.selected.array isEqual:[urls valueForKey:@"absoluteString"]],
           @"both filtered tracks selected by tapping rows");
    [a sendActionsForControlEvents:UIControlEventTouchUpInside];
    expect(!a.selected && b.selected && [selection.selected.array isEqual:@[[urls[1] absoluteString]]], @"toggle one matching track");
    [b sendActionsForControlEvents:UIControlEventTouchUpInside];
}

@interface SearchDelegate : NSObject <UICollectionViewDelegate>
@property (nonatomic, strong) NSIndexPath *played;
@end
@implementation SearchDelegate
- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)path { self.played = path; }
@end

static void checkNativeSearch(UIWindowScene *scene, BOOL liked) {
    NSArray *urls = @[[NSURL URLWithString:@"spotify:track:1111111111111111111111"],
                      [NSURL URLWithString:@"spotify:track:2222222222222222222222"],
                      [NSURL URLWithString:@"spotify:track:3333333333333333333333"]];
    NSArray *matches = [urls subarrayWithRange:NSMakeRange(1, 2)];
    PlaylistModel *ordinary = [PlaylistModel new];
    ordinary.playlistURL = [NSURL URLWithString:@"spotify:playlist:1111111111111111111111"];
    NSObject *model = liked ? (id)[[LikedFixture alloc] initWithURLs:urls] : ordinary;
    PlaylistPageFixture *page = [[PlaylistPageFixture alloc] initWithModel:model urls:urls];
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.traitOverrides.displayScale = 2;
    window.rootViewController = page;
    UISearchBar *bar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 360, 56)];
    bar.accessibilityIdentifier = @"PL.SearchViewController.SearchBar";
    UITextField *field = page.searchTextField = bar.searchTextField;
    field.text = @"matching";
    [page.view addSubview:bar];
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.itemSize = CGSizeMake(300, 56);
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 60, 320, 330) collectionViewLayout:layout];
    list.accessibilityIdentifier = @"SPTFreeTierPlaylistSearchTableView";
    [page.view addSubview:list];
    SearchDelegate *delegate = [SearchDelegate new];
    list.delegate = delegate;
    UISwipeGestureRecognizer *swipe = [UISwipeGestureRecognizer new];
    [list addGestureRecognizer:swipe];
    PlaylistPageFixture *filtered = [[PlaylistPageFixture alloc] initWithModel:model urls:matches];
    NSObject *source __attribute__((objc_precise_lifetime)) = [filtered dataSourceFor:list];
    HARNESS_CHECK(source);
    [window makeKeyAndVisible];
    [window layoutIfNeeded];
    UIView *original = field.leftView;
    UITextFieldViewMode mode = field.leftViewMode;
    attach(page, NO);
    SGLikedSelection *selection = objc_getAssociatedObject(page, &pageKey);
    UIButton *button = (id)field.leftView;
    [window layoutIfNeeded];
    expect([button isKindOfClass:UIButton.class] && button.window && button.enabled, @"Find exposes selection without navigation bar");
    UICollectionViewCell *first = [list cellForItemAtIndexPath:row(1)];
    [list.delegate collectionView:list didSelectItemAtIndexPath:row(1)];
    expect([delegate.played isEqual:row(1)] && swipe.enabled && swipe.view == list && !objc_getAssociatedObject(first, &markKey),
           @"native tap and swipe untouched before selection");
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    toggleSearchMarks(selection, first, [list cellForItemAtIndexPath:row(2)], matches);
    list.frame = CGRectMake(0, 60, 320, 125);
    [list layoutIfNeeded];
    checkSearchActions(selection, button, matches, liked);
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    [button sendAction:menuAction(selection, @"Cancel")];
    expect(!selection.selecting && !button.menu && swipe.enabled && swipe.view == list && list.delegate == delegate,
           @"cancel restores native interaction");
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    [button sendAction:menuAction(selection, @"Select All")];
    field.text = @"other";
    [field sendActionsForControlEvents:UIControlEventEditingChanged];
    expect(!selection.selecting && !objc_getAssociatedObject(first, &markKey) && button.enabled, @"changed filter drops old matches");
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    field.text = @"";
    [field sendActionsForControlEvents:UIControlEventEditingChanged];
    expect(!selection.selecting && !button.enabled, @"clear cannot select original playlist");
    field.text = @"matching";
    [field sendActionsForControlEvents:UIControlEventEditingChanged];
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    detach(page);
    expect(!selection.selecting && field.leftView == original && field.leftViewMode == mode &&
           !objc_getAssociatedObject(first, &markKey) && !objc_getAssociatedObject(list, &selectionKey), @"exit restores Find controls");
    window.hidden = YES;
}

static void checkPull(UIWindowScene *scene) {
    NSArray *urls = @[[NSURL URLWithString:@"spotify:track:1111111111111111111111"],
                      [NSURL URLWithString:@"spotify:track:2222222222222222222222"],
                      [NSURL URLWithString:@"spotify:track:3333333333333333333333"]];
    LikedFixture *model = [[LikedFixture alloc] initWithURLs:[urls subarrayWithRange:NSMakeRange(0, 2)]];
    PlaylistPageFixture *page = [[PlaylistPageFixture alloc] initWithModel:model urls:urls];
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.traitOverrides.displayScale = 2;
    window.rootViewController = [[UINavigationController alloc] initWithRootViewController:page];
    [window makeKeyAndVisible];
    [window layoutIfNeeded];
    PullList *list = [[PullList alloc] initWithFrame:CGRectMake(0, 0, 390, 844) collectionViewLayout:[UICollectionViewFlowLayout new]];
    list.accessibilityIdentifier = @"SPTFreeTierPlaylistTableView";
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.contentInset = UIEdgeInsetsMake(207, 0, 100, 0);
    list.pull = [Pull new];
    [page.view addSubview:list];
    CGRect hero = CGRectMake(0, 0, 390, 207);
    UIView *header = [[UIView alloc] initWithFrame:hero];
    [page.view addSubview:header];
    NSObject *source __attribute__((objc_precise_lifetime)) = [page dataSourceFor:list];
    expect(source != nil, @"FTP source");
    attach(page, NO);
    expect(list.window == window && list.pull.receiver, @"validated playlist attached in window");
    UISearchTextField *(^pull)(CGFloat) = ^UISearchTextField *(CGFloat distance) {
        list.contentOffset = CGPointMake(0, -207 - distance);
        if (list.pull.receiver) [UIApplication.sharedApplication sendAction:list.pull.action to:list.pull.receiver from:list.pull forEvent:nil];
        list.contentOffset = CGPointMake(0, -207);
        return (id)SGFirstView(page.view, ^BOOL(UIView *v) { return [v isKindOfClass:UISearchTextField.class]; });
    };
    pullEnabled = NO;
    expect(!pull(90), @"disabled");
    pullEnabled = YES;
    expect(!pull(40), @"short pull");
    UISearchTextField *field = pull(75);
    expect(field != nil, @"inline field exists");
    expect(field.isFirstResponder, @"past threshold opens and focuses");
    UITableView *table = (id)SGFirstView(page.view, ^BOOL(UIView *v) { return [v isKindOfClass:UITableView.class]; });
    void (^type)(NSString *) = ^(NSString *text) {
        field.text = text;
        [field sendActionsForControlEvents:UIControlEventEditingChanged];
    };
    NSString *(^first)(void) = ^NSString *{
        expect([table numberOfRowsInSection:0] == 1, @"one match");
        return [table.dataSource tableView:table cellForRowAtIndexPath:row(0)].textLabel.text;
    };
    for (NSString *term in @[@"ZERO", @"cafe", @"REVE"]) {
        type(term);
        expect([first() isEqual:@"Zéro"], term);
    }
    [field setMarkedText:@"ㅎ" selectedRange:NSMakeRange(1, 0)];
    NSString *composing = field.text;
    [field sendActionsForControlEvents:UIControlEventEditingChanged];
    expect(field.markedTextRange && [field.text isEqual:composing] && [first() isEqual:@"Zéro"], @"marked text does not replace committed results");
    [field unmarkText];
    type(@"한글");
    expect([first() isEqual:@"새 노래"], @"Hangul credit");
    [page.view layoutIfNeeded];
    [list setNeedsLayout];
    [list layoutIfNeeded];
    expect(list.contentOffset.y == -207, [NSString stringWithFormat:@"layout offset %@", NSStringFromCGPoint(list.contentOffset)]);
    type(@"e");
    SGLikedSelection *selection = objc_getAssociatedObject(page, &pageKey);
    UIButton *select = (id)SGFirstView(page.view, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:@"Retrine.Liked.Search.Select"]; });
    [select sendActionsForControlEvents:UIControlEventTouchUpInside];
    [page.view layoutIfNeeded];
    [table layoutIfNeeded];
    NSArray *matches = [urls subarrayWithRange:NSMakeRange(0, 2)];
    toggleSearchMarks(selection, [table cellForRowAtIndexPath:row(0)], [table cellForRowAtIndexPath:row(1)], matches);
    [table.delegate tableView:table didSelectRowAtIndexPath:row(0)];
    expect(!opened && selection.selecting && table.window, @"tap does not play during selection");
    [select sendAction:menuAction(selection, @"Select All")];
    type(@"한글");
    expect([selection.selected.array isEqual:@[[urls[1] absoluteString]]], @"narrowing keeps only matching likes");
    type(@"e");
    [select sendAction:menuAction(selection, @"Deselect All")];
    checkSearchActions(selection, select, matches, YES);
    waitFor(^BOOL { return [table numberOfRowsInSection:0] == 0; }, @"confirmed removal refreshes filtered rows");
    expect(!select.enabled && !selection.selected.count && !menuAction(selection, @"Select All"),
           @"completion prunes a selection made while removal was pending");
    type(@"cafe");
    expect(!selection.panel.matches.count && ![table numberOfRowsInSection:0] && !menuAction(selection, @"Select All"),
           @"changing the query cannot bring back removed tracks");
    type(@"");
    waitDismissed(table);
    expect(!selection.selecting && !selection.panel && !objc_getAssociatedObject(table, &selectionKey), @"clear ends search selection");
    expect(list.contentOffset.y == -207 && CGRectEqualToRect(header.frame, hero), @"clear restores header and offset");
    expect([list numberOfItemsInSection:0] == 5 && !pending, @"clear restores all tracks and cancels missing metadata");
    field = pull(80);
    UIButton *cancel = (id)SGFirstView(field.superview, ^BOOL(UIView *v) { return [v.accessibilityLabel isEqual:@"Cancel"]; });
    [cancel sendActionsForControlEvents:UIControlEventTouchUpInside];
    waitDismissed(field);
    expect(list.contentOffset.y == -207 && CGRectEqualToRect(header.frame, hero), @"cancel restores geometry");
    UISearchBar *native = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 100, 300, 44)];
    native.accessibilityIdentifier = @"PL.SearchViewController.SearchBar";
    [header addSubview:native];
    pullEnabled = NO;
    pull(80);
    expect(!native.searchTextField.isFirstResponder, @"disabled pull cannot focus native Find");
    pullEnabled = YES;
    expect(pull(80) == native.searchTextField && native.searchTextField.isFirstResponder, @"prefer native search");
    [native removeFromSuperview];
    field = pull(80);
    [selection begin];
    waitDismissed(field);
    BOOL complete;
    [selection.choices selectAll:[selection bulkTracks:&complete]];
    expect(menuAction(selection, @"Remove from Liked Songs") && !menuAction(selection, @"Add to Liked Songs"),
           @"destructive removal only in Liked Songs");
    [list setNeedsLayout];
    [list layoutIfNeeded];
    SGLikedMark *mark = (id)SGFirstView(list, ^BOOL(UIView *v) { return [v isKindOfClass:SGLikedMark.class]; });
    expect(mark.selected, @"visible mark selected after filtering");
    UIView *cell = mark.superview;
    cell.accessibilityIdentifier = @"Playlist.Recommendation";
    [selection refresh];
    expect(mark.hidden && !mark.uri, @"recommendation reuse clears track");
    cell.accessibilityIdentifier = @"Playlist.ItemCell";
    [selection refresh];
    expect(mark.selected && !mark.hidden, @"return to playlist restores selected track");
    expect(!pull(80) && complete && [selection.selected.array isEqual:[urls valueForKey:@"absoluteString"]],
           @"selection replaces search, blocks pulls and retains full select-all");
    [selection cancel];
    field = pull(80);
    expect(field.isFirstResponder, @"exit selection re-enables search");
    field.text = @"LUNE";
    [field sendActionsForControlEvents:UIControlEventEditingChanged];
    expect(pending != nil, @"metadata for identifier outside local window");
    NSData *track = SGPBSerialize(@[SGPBString(2, @"Third"), SGPBBytes(3, SGPBSerialize(@[SGPBString(2, @"Luné")]))]);
    NSData *payload = SGPBSerialize(@[SGPBString(1, @"type.googleapis.com/spotify.metadata.Track"), SGPBBytes(2, track)]);
    NSData *entry = SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 200)])),
        SGPBString(2, @"spotify:track:3333333333333333333333"), SGPBBytes(3, payload)]);
    pending(SGPBSerialize(@[SGPBBytes(2, SGPBSerialize(@[SGPBVarint(2, 10), SGPBBytes(3, entry)]))]), 200, nil);
    pending = nil;
    UITableView *loaded = (id)SGFirstView(page.view, ^BOOL(UIView *v) { return [v isKindOfClass:UITableView.class]; });
    waitFor(^BOOL { return [loaded numberOfRowsInSection:0] == 1; }, @"late album match");
    [loaded.delegate tableView:loaded didSelectRowAtIndexPath:row(0)];
    expect([opened isEqual:urls[2]], @"open the matching track, not the same position in the original list");
    waitDismissed(field);
    field = pull(80);
    detach(page);
    waitDismissed(field);
    expect(!pull(80), @"disappear cleans up");
    window.hidden = YES;
}

#import "SongStats.inc"

@interface LikedScene : UIResponder <UIWindowSceneDelegate>
@end
@implementation LikedScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    if (getenv("ARTIST_MISSING_TOKEN")) {
        checkArtistLoader([ArtistLoader new]);
        puts("PASS Artist unavailable");
        exit(0);
    }
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id saved = [defaults objectForKey:SGKeyArtistOrder];
    id pinned = [defaults objectForKey:SGKeyArtistSearchPinned];
    [defaults removeObjectForKey:SGKeyArtistSearchPinned];
    [defaults removeObjectForKey:SGKeyArtistOrder];
    checkArtistLoader([ArtistLoader new]);
    [defaults removeObjectForKey:SGKeyArtistOrder];
    checkArtistLoader([LibraryLoader new]);
    [defaults removeObjectForKey:SGKeyArtistOrder];
    checkArtistLoader([FetchLoader new]);
    checkFetchFailure();
    checkLibraryChanges();
    [defaults removeObjectForKey:SGKeyArtistOrder];
    checkList();
    checkPlayback();
    checkArtistControls();
    checkArtistTransition((UIWindowScene *)scene, NO);
    checkArtistTransition((UIWindowScene *)scene, YES);
    checkArtistEmpty((UIWindowScene *)scene, NO);
    checkArtistEmpty((UIWindowScene *)scene, YES);
    [defaults setObject:saved forKey:SGKeyArtistOrder];
    [defaults setObject:pinned forKey:SGKeyArtistSearchPinned];
    checkPlaylist();
    checkSelection();
    checkPull((UIWindowScene *)scene);
    checkNativeSearch((UIWindowScene *)scene, NO);
    checkNativeSearch((UIWindowScene *)scene, YES);
    checkOrdinaryPlaylist((UIWindowScene *)scene);
    checkMark();
    checkSongStats((UIWindowScene *)scene);
    printf("Liked Songs: %d checks passed\n", checks);
    puts("PASS Liked Songs");
    exit(0);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
