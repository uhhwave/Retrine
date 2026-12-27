#import "Core/SGCore.h"
#import "Shared/Navigation/Links.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"
#import "Shared/SpotifyMetadata/SGSpotifyCollection.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"
#import "Redesigned/Artist/ArtistDiscography.h"
#import "Redesigned/Artist/ArtistHiddenReleases.h"
#import "Redesigned/Artist/ReleaseCard.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Home.h"
#import "HomeFollowing.h"

// Warm only the first page on Home. Further pages require explicit More.
static const NSUInteger artistsPerPage = 20, retainedReleases = 60;
static const NSTimeInterval freshnessSeconds = 10 * 60;
static char followingKey, cacheKey;

@interface SGRFollowingPage : NSObject
@property (nonatomic, copy) NSArray<SGSpotifyRelease *> *items;
@property (nonatomic, copy) NSString *next;
@property (nonatomic) CFTimeInterval received;
@end
@implementation SGRFollowingPage @end

@interface SGRFollowingShelf : UIView <UICollectionViewDelegate, UICollectionViewDataSource>
@property (nonatomic, weak) UICollectionView *list;
@property (nonatomic, weak) UIView *home;
@end

@implementation SGRFollowingShelf {
    SGAccountScope *_account;
    SGSpotifyReleaseLoad *_load;
    dispatch_block_t _cancel;
    SGRFollowingPage *_page;
    NSArray<SGSpotifyRelease *> *_visible;
    UICollectionView *_rail;
    UILabel *_heading;
    UIButton *_more;
    BOOL _started;
    NSUInteger _generation;
}
+ (void)resolved:(NSNotification *)note {
    UIView *root = note.object;
    UICollectionView *list = note.userInfo[SGRHomeFollowingListKey];
    SGRFollowingShelf *shelf = objc_getAssociatedObject(root, &followingKey);
    if (!SGFlag(SGRKeyFeaturedReleases, NO)) {
        if (shelf) {
            shelf.home = nil;
            [shelf stop];
            if (shelf.list) SGRHomeSetFollowingShelf(shelf.list, nil);
            objc_setAssociatedObject(root, &followingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!shelf) {
        shelf = [SGRFollowingShelf new];
        shelf.home = root;
        objc_setAssociatedObject(root, &followingKey, shelf, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (shelf.list == list) {
        if (!list && !shelf->_started) [shelf start];
        return;
    }
    if (shelf.list) SGRHomeSetFollowingShelf(shelf.list, nil);
    shelf.list = list;
    if (list) {
        if (!shelf->_cancel && !shelf->_load) [shelf stop];
        SGRHomeSetFollowingShelf(list, shelf);
    }
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    for (NSString *event in @[SGAccountDidChange, SGScopedHeadersDidChange])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged:) name:event object:nil];
    for (NSString *event in @[SGRFollowingFilterDidChange, SGRFollowingHiddenReleasesDidChange, SGRArtistHiddenReleasesDidChange])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(filterChanged:) name:event object:nil];
    self.clipsToBounds = YES;
    return self;
}
- (void)dealloc {
    if (_cancel) _cancel();
}
- (void)stop {
    _generation++;
    if (_cancel) _cancel();
    _cancel = nil;
    _load = nil;
    _more.enabled = YES;
    _started = NO;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self start];
    else [self stop];
}
- (void)accountChanged:(NSNotification *)note {
    if ([note.name isEqual:SGAccountDidChange] || _account != SGAccountScope.current) {
        [self stop];
        _account = nil;
        [self show:nil];
    }
    [self start];
}
- (void)start {
    SGAccountScope *account = SGAccountScope.current;
    if (_started || !(_list ? self.window : _home.window) || !account || account != SGSpclientHeaderAccount()) return;
    _account = account;
    _started = YES;
    SGRFollowingPage *cached = objc_getAssociatedObject(account, &cacheKey);
    if (cached && CACurrentMediaTime() - cached.received < freshnessSeconds) [self show:cached];
    else {
        [self show:nil];
        [self fetch];
    }
}
- (void)fetch {
    if (!_account || _account != SGSpclientHeaderAccount() || _cancel || _load) return;
    NSData *body = [_account artistPageRequestAfter:_page.next limit:artistsPerPage];
    if (!body) return;
    _more.enabled = NO;
    SGAccountScope *account = _account;
    NSUInteger generation = _generation;
    __weak SGRFollowingShelf *weakSelf = self;
    _cancel = SGSpotifyReadArtistPage(body, ^(NSData *data, NSInteger status, NSError *error) {
        NSArray *page = !error && status == 200 ? SGPBParse(data) : nil;
        NSMutableOrderedSet *artists = [NSMutableOrderedSet orderedSet];
        for (SGPBField *field in SGTrackFields(page, 1, 2)) {
            NSArray *item = SGPBParse(field.payload);
            NSString *uri = SGPBText(SGPBFirst(item, 1));
            if (!SGPBFirst(item, 3).varint && SGSpotifyValidURI(uri, @"artist")) [artists addObject:uri];
            if (artists.count == artistsPerPage) break;
        }
        NSString *next = SGPBText(SGPBFirst(page, 2));
        SGLog(@"following releases: page status=%ld artists=%lu more=%d", (long)status, (unsigned long)artists.count, next.length > 0);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRFollowingShelf *shelf = weakSelf;
            if (!shelf || shelf->_generation != generation || shelf->_account != account || account != SGAccountScope.current) return;
            shelf->_cancel = nil;
            if (!page || account != SGSpclientHeaderAccount()) {
                shelf->_more.enabled = YES;
                return;
            }
            shelf->_load = [SGSpotifyReleaseLoad new];
            [shelf->_load following:artists.array finished:^(NSArray *items) {
                SGRFollowingShelf *current = weakSelf;
                if (!current || current->_generation != generation || current->_account != account || account != SGAccountScope.current) return;
                current->_load = nil;
                if (items) [current merge:items next:next];
                else current->_more.enabled = YES;
            }];
        });
    });
}
- (void)merge:(NSArray *)items next:(NSString *)next {
    NSDateFormatter *calendar = [NSDateFormatter new];
    calendar.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    calendar.dateFormat = @"yyyy-MM-dd";
    NSArray *combined = [items arrayByAddingObjectsFromArray:_page.items ?: @[]];
    NSArray *ordered = SGSpotifyFollowingReleases(combined, [calendar stringFromDate:NSDate.date]);
    SGRFollowingPage *page = [SGRFollowingPage new];
    page.items = [ordered subarrayWithRange:NSMakeRange(0, MIN(ordered.count, retainedReleases))];
    page.next = [next isEqual:_page.next] ? nil : next;
    page.received = CACurrentMediaTime();
    if (page.items.count) objc_setAssociatedObject(_account, &cacheKey, page, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self show:page];
}
- (void)show:(SGRFollowingPage *)page {
    if (_page == page) return;
    _page = page;
    if (page && !_heading) {
        _heading = [UILabel new];
        _heading.font = [UIFont boldSystemFontOfSize:20];
        _heading.text = SGL(@"settings.artist.releases.latest", @"Latest releases");
        _heading.accessibilityTraits = UIAccessibilityTraitHeader;
        _more = [UIButton buttonWithType:UIButtonTypeSystem];
        [_more setTitle:SGL(@"menu.more", @"More") forState:UIControlStateNormal];
        [_more addTarget:self action:@selector(fetch) forControlEvents:UIControlEventTouchUpInside];
        _rail = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[SGRDiscFlow new]];
        _rail.backgroundColor = UIColor.clearColor;
        _rail.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        _rail.showsHorizontalScrollIndicator = NO;
        [_rail registerClass:SGRReleaseCard.class forCellWithReuseIdentifier:@"release"];
        _rail.dataSource = self;
        _rail.delegate = self;
        for (UIView *part in @[_heading, _more, _rail]) [self addSubview:part];
    }
    _more.hidden = !page.next.length;
    _more.enabled = YES;
    [self refreshItems];
}
- (void)filterChanged:(NSNotification *)note {
    if (_page) [self refreshItems];
}
- (void)refreshItems {
    BOOL only = SGFlag(SGRKeyFollowingHideNonReleases, NO);
    _visible = SGSpotifyVisibleFollowing(_page.items, only, SGRFollowingHiddenReleases(), only ? SGRArtistHiddenReleases() : nil);
    _heading.textColor = SGRPrimary();
    _more.tintColor = SGRPrimary();
    [_rail reloadData];
    CGFloat height = _visible.count ? SGRReleaseHeadingHeight + SGRReleaseCoverSide + SGRReleaseCaptionHeight :
        _page.next.length ? SGRReleaseHeadingHeight : 0;
    self.bounds = CGRectMake(0, 0, self.bounds.size.width, height);
    self.accessibilityElementsHidden = !height;
    [self setNeedsLayout];
    if (_list) SGRHomeSetFollowingShelf(_list, self);
    SGLog(@"following releases: merged=%lu height=%.0f", (unsigned long)_visible.count, height);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat more = _more.hidden ? 0 : MAX(44, _more.intrinsicContentSize.width + SGRGrid);
    _heading.frame = CGRectMake(SGRSideMargin + (rtl ? more : 0), 0, MAX(0, width - 2 * SGRSideMargin - more), SGRReleaseHeadingHeight);
    _more.frame = CGRectMake(rtl ? SGRSideMargin : width - SGRSideMargin - more, 0, more, SGRReleaseHeadingHeight);
    _rail.frame = CGRectMake(0, SGRReleaseHeadingHeight, width, MAX(0, self.bounds.size.height - SGRReleaseHeadingHeight));
}
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section {
    return _visible.count;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    SGRReleaseCard *cell = [list dequeueReusableCellWithReuseIdentifier:@"release" forIndexPath:path];
    SGSpotifyRelease *item = _visible[path.item];
    NSString *detail = item.artist.length ? [NSString stringWithFormat:@"%@ · %@", item.artist, item.date] : item.date;
    if (item.featured) detail = [NSString stringWithFormat:@"%@ · %@", SGL(@"settings.artist.hide.appears_on.title", @"Appears on"), detail];
    [cell display:item detail:detail];
    return cell;
}
- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)path {
    [list deselectItemAtIndexPath:path animated:NO];
    if (_account && _account == SGAccountScope.current && (NSUInteger)path.item < _visible.count)
        SGOpenSpotifyURI([NSURL URLWithString:_visible[path.item].uri]);
}
- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)list contextMenuConfigurationForItemAtIndexPath:(NSIndexPath *)path point:(CGPoint)point {
    if ((NSUInteger)path.item >= _visible.count) return nil;
    SGSpotifyRelease *item = _visible[path.item];
    if (!SGSpotifyValidURI(item.uri, @"album")) return nil;
    return [UIContextMenuConfiguration configurationWithIdentifier:item.uri previewProvider:nil actionProvider:^UIMenu *(NSArray *suggested) {
        UIAction *hide = [UIAction actionWithTitle:SGL(@"following.hide", @"Hide from Following")
            image:[UIImage systemImageNamed:@"eye.slash"] identifier:nil handler:^(UIAction *action) {
                SGRFollowingSetReleaseHidden(item.uri, item.title, item.artist, YES);
            }];
        return [UIMenu menuWithChildren:@[hide]];
    }];
}
@end

__attribute__((constructor)) static void observeFollowing(void) {
    if (!SGRedesignedUI()) return;
    [NSNotificationCenter.defaultCenter addObserver:SGRFollowingShelf.class selector:@selector(resolved:) name:SGRHomeFilterResolved object:nil];
}
