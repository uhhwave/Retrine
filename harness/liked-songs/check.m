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

@interface LikedFixture : NSObject
- (instancetype)initWithURLs:(NSArray *)urls;
@end
@interface SectionFixture : NSObject
- (instancetype)initWithURLs:(NSArray *)urls;
@end
@interface PlaylistPageFixture : UIViewController
- (instancetype)initWithModel:(NSObject *)model urls:(NSArray *)urls;
- (NSObject *)dataSourceFor:(UICollectionView *)list;
@end
@interface SGLikedTracks (Playback)
+ (NSURL *)playbackContextIn:(id)binder shuffling:(BOOL *)shuffle;
@end

@implementation SPTLikedSongsPlaylistValidator
+ (BOOL)isLikedSongsPlaylistWithUrl:(NSURL *)url formatListType:(NSString *)type {
    return [url.absoluteString isEqual:@"spotify:collection:tracks"] && [type isEqual:@"liked"];
}
@end
@implementation SGGlassNotice
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {
    HARNESS_FAIL(@"unexpected notice");
}
@end
void SGShowQueueConfirmation(UIWindow *window, NSString *detail) { HARNESS_FAIL(@"unexpected queue"); }
void SGQueueTrackURIs(NSArray *uris, void (^done)(BOOL)) { HARNESS_FAIL(@"unexpected queue"); }
void SGPresentDark(UIViewController *page) { HARNESS_FAIL(@"unexpected sheet"); }
BOOL SGRemoveLikedTracks(NSArray *urls, void (^done)(BOOL)) { HARNESS_FAIL(@"unexpected removal"); }
SGArtistControls *SGArtistSearch(UITableView *table) { HARNESS_FAIL(@"unexpected Artist binding"); }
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
    expect([[SGLikedTracks artistTrackIn:binder row:0] isEqual:b.URL] &&
           [SGLikedTracks artistTrackIn:binder row:2] == nil, @"row playback follows filtered order");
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
    self.layingOut = NO;
}
@end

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

static void waitDismissed(UIView *view) {
    waitFor(^BOOL { return view && !view.window; }, @"search left the window");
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
    type(@"");
    waitDismissed(table);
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
    SGLikedSelection *selection = objc_getAssociatedObject(page, &pageKey);
    [selection begin];
    waitDismissed(field);
    BOOL complete;
    [selection.choices selectAll:[selection bulkTracks:&complete]];
    [list setNeedsLayout];
    [list layoutIfNeeded];
    SGLikedMark *mark = (id)SGFirstView(list, ^BOOL(UIView *v) { return [v isKindOfClass:SGLikedMark.class]; });
    expect(mark.selected, @"visible mark selected after filtering");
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
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id saved = [defaults objectForKey:SGKeyArtistOrder];
    id pinned = [defaults objectForKey:SGKeyArtistSearchPinned];
    [defaults removeObjectForKey:SGKeyArtistSearchPinned];
    [defaults removeObjectForKey:SGKeyArtistOrder];
    checkList();
    checkPlayback();
    checkArtistControls();
    checkArtistEmpty((UIWindowScene *)scene, NO);
    checkArtistEmpty((UIWindowScene *)scene, YES);
    [defaults setObject:saved forKey:SGKeyArtistOrder];
    [defaults setObject:pinned forKey:SGKeyArtistSearchPinned];
    checkPlaylist();
    checkSelection();
    checkPull((UIWindowScene *)scene);
    checkMark();
    checkSongStats((UIWindowScene *)scene);
    printf("Liked Songs: %d checks passed\n", checks);
    exit(0);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
