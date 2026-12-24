#import "Core/SGCore.h"
#import "Shared/Navigation/Links.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"
#import "Shared/SpotifyMetadata/SGSpotifyCollection.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"
#import "Redesigned/Artist/ArtistDiscography.h"
#import "Redesigned/Artist/ReleaseCard.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Home.h"
#import "HomeFollowing.h"

// One page per visit or explicit More, not one network walk per followed library.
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
@end

@implementation SGRFollowingShelf {
    SGAccountScope *_account;
    SGSpotifyReleaseLoad *_load;
    dispatch_block_t _cancel;
    SGRFollowingPage *_page;
    UICollectionView *_rail;
    UILabel *_heading;
    UIButton *_more;
    BOOL _started;
    NSUInteger _generation;
}
+ (void)resolved:(NSNotification *)note {
    UIView *root = note.object;
    UICollectionView *list = note.userInfo[SGRHomeFollowingListKey];
    SGRFollowingShelf *old = objc_getAssociatedObject(root, &followingKey);
    if (list && !SGFlag(SGRKeyFeaturedReleases, NO)) list = nil;
    if (old && old.list == list && list) return;
    if (old) {
        [old stop];
        SGRHomeSetFollowingShelf(old.list, nil);
        objc_setAssociatedObject(root, &followingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!list) return;
    SGRFollowingShelf *shelf = [SGRFollowingShelf new];
    shelf.list = list;
    objc_setAssociatedObject(root, &followingKey, shelf, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRHomeSetFollowingShelf(list, shelf);
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    for (NSString *event in @[SGAccountDidChange, SGScopedHeadersDidChange])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged:) name:event object:nil];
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
    if (!self.window || _started || !account || account != SGSpclientHeaderAccount()) return;
    BOOL returning = _account == account && _page.items.count;
    _account = account;
    _started = YES;
    if (returning) return;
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
    _heading.textColor = SGRPrimary();
    _more.tintColor = SGRPrimary();
    _more.hidden = !page.next.length;
    _more.enabled = YES;
    [_rail reloadData];
    CGFloat height = page.items.count ? SGRReleaseHeadingHeight + SGRReleaseCoverSide + SGRReleaseCaptionHeight :
        page.next.length ? SGRReleaseHeadingHeight : 0;
    self.bounds = CGRectMake(0, 0, self.bounds.size.width, height);
    self.accessibilityElementsHidden = !height;
    [self setNeedsLayout];
    SGRHomeSetFollowingShelf(_list, self);
    SGLog(@"following releases: merged=%lu height=%.0f", (unsigned long)page.items.count, height);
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
    return _page.items.count;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    SGRReleaseCard *cell = [list dequeueReusableCellWithReuseIdentifier:@"release" forIndexPath:path];
    SGSpotifyRelease *item = _page.items[path.item];
    NSString *detail = item.artist.length ? [NSString stringWithFormat:@"%@ · %@", item.artist, item.date] : item.date;
    if (item.featured) detail = [NSString stringWithFormat:@"%@ · %@", SGL(@"settings.artist.hide.appears_on.title", @"Appears on"), detail];
    [cell display:item detail:detail];
    return cell;
}
- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)path {
    [list deselectItemAtIndexPath:path animated:NO];
    if (_account && _account == SGAccountScope.current && (NSUInteger)path.item < _page.items.count)
        SGOpenSpotifyURI([NSURL URLWithString:_page.items[path.item].uri]);
}
@end

__attribute__((constructor)) static void observeFollowing(void) {
    if (!SGRedesignedUI()) return;
    [NSNotificationCenter.defaultCenter addObserver:SGRFollowingShelf.class selector:@selector(resolved:) name:SGRHomeFilterResolved object:nil];
}
