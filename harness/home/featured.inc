#import "Redesigned/Artist/ArtistDiscography.h"
#import "Redesigned/Artist/ArtistHiddenReleases.h"
#import "Redesigned/Artist/ReleaseCard.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/SpotifyMetadata/SGSpotifyCollection.h"

static SGAccountScope *account;
UIViewController *SGTopController(void) { return nil; }
void SGPresentDark(UIViewController *controller) {}
static NSURL *opened;
static BOOL headersReady, holdPage, cancelled;
static NSUInteger failedKind;
static NSString *requestedCursor;
static SGSpotifyMetadataReply pending;
static NSMutableArray<SGSpotifyMetadataReply> *heldArtists;
NSNotificationName const SGAccountDidChange = @"fixtureAccount";
NSNotificationName const SGScopedHeadersDidChange = @"fixtureHeaders";
@implementation SGAccountScope
+ (instancetype)current { return account; }
- (NSData *)artistPageRequestAfter:(NSString *)cursor limit:(NSUInteger)limit {
    return [(cursor ?: @"") dataUsingEncoding:NSUTF8StringEncoding];
}
@end
SGAccountScope *SGSpclientHeaderAccount(void) { return headersReady ? account : nil; }
BOOL SGOpenSpotifyURI(NSURL *url) { opened = url; return YES; }

@interface FollowingArt : NSURLProtocol @end
@implementation FollowingArt
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return [request.URL.host isEqual:@"i.scdn.co"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]];
}
- (void)stopLoading {}
@end

static SGPBField *message(uint32_t number, NSArray *fields) {
    return SGPBBytes(number, SGPBSerialize(fields));
}
static NSArray *albumFields(uint8_t number, NSString *title, uint32_t month, uint32_t day, NSString *upc) {
    uint8_t gid[16] = {0};
    gid[15] = number;
    return @[SGPBBytes(1, [NSData dataWithBytes:gid length:16]), SGPBString(2, title), SGPBVarint(4, 1),
        message(6, @[SGPBVarint(1, 4048), SGPBVarint(2, month * 2), SGPBVarint(3, day * 2)]),
        message(9, @[SGPBBytes(1, [NSMutableData dataWithLength:20])]),
        message(10, @[SGPBString(1, @"upc"), SGPBString(2, upc)])];
}
static SGPBField *release(uint32_t group, uint8_t number, NSString *title, uint32_t month, uint32_t day, NSString *upc) {
    return message(group, @[message(1, albumFields(number, title, month, day, upc))]);
}
static NSData *firstArtistPage(void) {
    NSString *artist = @"spotify:artist:0000000000000000000001";
    return SGPBSerialize(@[message(1, @[SGPBString(1, artist)]), message(1, @[SGPBString(1, artist)]),
        message(1, @[SGPBString(1, @"spotify:artist:0000000000000000000002"), SGPBVarint(3, 1)]), SGPBString(2, @"page-two")]);
}
dispatch_block_t SGSpotifyReadArtistPage(NSData *body, SGSpotifyMetadataReply done) {
    HARNESS_CHECK(headersReady && account);
    requestedCursor = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
    if (holdPage) {
        pending = done;
        return ^{ cancelled = YES; };
    }
    NSData *response = requestedCursor.length ?
        SGPBSerialize(@[message(1, @[SGPBString(1, @"spotify:artist:0000000000000000000003")])]) :
        firstArtistPage();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ done(response, 200, nil); });
    return ^{};
}
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    NSArray *fields = SGPBParse(body);
    if (heldArtists) {
        SGSpotifyMetadataReply reply = [done copy];
        [heldArtists addObject:reply];
        return ^{ [heldArtists removeObjectIdenticalTo:reply]; };
    }
    HARNESS_CHECK([path isEqual:@"/extended-metadata/v0/extended-metadata"] && fields.count == 1);
    NSArray *entity = SGPBParse(SGPBFirst(fields, 2).payload);
    NSString *uri = SGPBText(SGPBFirst(entity, 1));
    NSUInteger kind = SGPBFirst(SGPBParse(SGPBFirst(entity, 2).payload), 1).varint;
    NSArray *catalog;
    uint8_t gid[16] = {0};
    if ([uri isEqual:@"spotify:artist:0000000000000000000001"]) {
        gid[15] = 1;
        catalog = @[SGPBBytes(1, [NSData dataWithBytes:gid length:16]), SGPBString(2, @"Artist"),
            release(8, 3, @"Guest", 2, 29, @"101"), release(8, 2, @"Duplicate", 4, 1, @"102"),
            release(5, 4, @"Album", 3, 1, @"102"), release(6, 5, @"Single", 2, 28, @"103")];
    } else if (kind == 8) {
        HARNESS_CHECK([uri isEqual:@"spotify:artist:0000000000000000000003"]);
        gid[15] = 3;
        SGPBField *artist = SGPBBytes(1, [NSData dataWithBytes:gid length:16]);
        gid[15] = 7;
        catalog = @[artist, SGPBString(2, @"Next"), release(8, 6, @"Duet", 3, 2, @"104"),
            message(6, @[message(1, @[SGPBBytes(1, [NSData dataWithBytes:gid length:16])])])];
    } else {
        HARNESS_CHECK(kind == 9 && [uri isEqual:@"spotify:album:0000000000000000000007"]);
        catalog = albumFields(7, @"Bonus", 2, 27, @"105");
    }
    NSString *type = kind == 8 ? @"type.googleapis.com/spotify.metadata.Artist" : @"type.googleapis.com/spotify.metadata.Album";
    SGPBField *entry = message(3, @[message(1, @[SGPBVarint(1, 200)]), SGPBString(2, uri),
        message(3, @[SGPBString(1, type), message(2, catalog)])]);
    NSData *response = SGPBSerialize(@[message(2, @[SGPBVarint(2, kind), entry])]);
    NSInteger status = kind != failedKind ? 200 : kind == 8 ? 429 : 503;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ done(response, status, nil); });
    return ^{};
}

static UICollectionViewCell *followingCard(UICollectionView *rail, NSIndexPath *path, NSString *expected) {
    [rail.superview layoutIfNeeded];
    [rail layoutIfNeeded];
    [rail scrollToItemAtIndexPath:path atScrollPosition:UICollectionViewScrollPositionCenteredHorizontally animated:NO];
    waitFor([NSString stringWithFormat:@"visible Following card %@", expected], ^BOOL {
        [rail layoutIfNeeded];
        return [rail.indexPathsForVisibleItems containsObject:path];
    });
    UICollectionViewCell *card = [rail cellForItemAtIndexPath:path];
    if (![card.accessibilityLabel isEqual:expected])
        HARNESS_FAIL(@"Following card %ld: expected %@, got %@", (long)path.item, expected, card.accessibilityLabel);
    return card;
}

static void checkMore(UICollectionView *list, UICollectionView *rail, BOOL detach) {
    UIButton *more = (id)SGFirstView(rail.superview, ^BOOL(UIView *view) {
        return [view isKindOfClass:UIButton.class] && [((UIButton *)view).currentTitle isEqual:SGL(@"menu.more", @"More")];
    });
    void (^tap)(void) = ^{
        HARNESS_CHECK(more.window && !more.hidden && more.enabled);
        requestedCursor = nil;
        [more sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(!more.enabled && [requestedCursor isEqual:@"page-two"]);
    };
    if (detach) {
        holdPage = YES;
        tap();
        UIView *parent = list.superview;
        [list removeFromSuperview];
        HARNESS_CHECK(cancelled && pending && !more.window);
        [parent addSubview:list];
        pending(nil, 503, nil);
        pending = nil;
        holdPage = cancelled = NO;
    } else {
        for (NSNumber *kind in @[@8, @9]) {
            failedKind = kind.unsignedIntegerValue;
            tap();
            waitFor(@"failed page leaves previous releases retryable", ^BOOL {
                return !more.hidden && more.enabled && [rail numberOfItemsInSection:0] == 3;
            });
        }
        failedKind = 0;
    }
    tap();
    waitFor(@"page-two merges without losing page-one releases", ^BOOL {
        [list layoutIfNeeded];
        return more.hidden && [rail numberOfItemsInSection:0] == 5;
    });
    NSArray *expected = @[@"Duet", @"Album", @"Guest", @"Single", @"Bonus"];
    for (NSUInteger i = 0; i < expected.count; i++) {
        NSIndexPath *path = [NSIndexPath indexPathForItem:i inSection:0];
        followingCard(rail, path, expected[i]);
    }
}

static void checkFeatured(UIViewController *home, UICollectionView *list, UIControl *following) {
    __attribute__((objc_precise_lifetime)) SGSpotifyReleaseLoad *load = [SGSpotifyReleaseLoad new];
    heldArtists = [NSMutableArray array];
    NSMutableArray *artists = [NSMutableArray array];
    for (int i = 1; i <= 9; i++) [artists addObject:[NSString stringWithFormat:@"spotify:artist:%022d", i]];
    __block BOOL failed = NO;
    [load following:artists finished:^(NSArray *items) { failed = items == nil; }];
    HARNESS_CHECK(heldArtists.count == 2);
    SGSpotifyMetadataReply second = heldArtists.lastObject;
    [heldArtists removeLastObject];
    second(nil, 429, nil);
    waitFor(@"failed parallel load cancels sibling and stops pagination", ^BOOL { return failed && !heldArtists.count; });
    heldArtists = nil;
    HARNESS_CHECK([NSURLProtocol registerClass:FollowingArt.class]);
    CGFloat initial = list.contentInset.top;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    account = [SGAccountScope new];
    selectChip(following, NO);
    [defaults setBool:YES forKey:SGRKeyFeaturedReleases];
    [home viewDidLayoutSubviews];
    HARNESS_CHECK(list.contentInset.top == initial);
    holdPage = YES;
    headersReady = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:SGScopedHeadersDidChange object:account];
    SGSpotifyMetadataReply warm = pending;
    HARNESS_CHECK(warm && !requestedCursor.length && list.contentInset.top == initial);
    selectChip(following, YES);
    [home viewDidLayoutSubviews];
    HARNESS_CHECK(!cancelled && pending == warm);
    holdPage = NO;
    pending = nil;
    warm(firstArtistPage(), 200, nil);
    __block UICollectionView *rail;
    waitFor(@"latest releases mounted in Following", ^BOOL {
        [list layoutIfNeeded];
        rail = (id)SGFirstView(list, ^BOOL(UIView *view) {
            return [view isKindOfClass:UICollectionView.class] && [((UICollectionView *)view).collectionViewLayout isKindOfClass:SGRDiscFlow.class];
        });
        return list.contentInset.top > initial && rail.window && [rail numberOfItemsInSection:0] == 3;
    });
    NSArray *expected = @[@"Album", @"Guest", @"Single"];
    CGRect viewport = list.frame;
    list.frame = CGRectMake(0, 0, 320, 180);
    [list layoutIfNeeded];
    list.contentOffset = CGPointMake(0, 36 - list.adjustedContentInset.top);
    CGFloat feedY = list.contentOffset.y;
    for (NSUInteger i = 0; i < expected.count; i++) {
        NSIndexPath *path = [NSIndexPath indexPathForItem:i inSection:0];
        UICollectionViewCell *card = followingCard(rail, path, expected[i]);
        if (i == 1) {
            HARNESS_CHECK([card.accessibilityValue containsString:@"2024-02-29"]);
            CGFloat railX = rail.contentOffset.x;
            HARNESS_CHECK(railX > 0 && feedY > -list.adjustedContentInset.top);
            [rail.delegate collectionView:rail didSelectItemAtIndexPath:path];
            HARNESS_CHECK([opened.absoluteString isEqual:@"spotify:album:0000000000000000000003"]);
            UIView *parent = home.view.superview;
            home.view.hidden = YES;
            [home viewDidLayoutSubviews];
            HARNESS_CHECK(rail.window && rail.contentOffset.x == railX && list.contentOffset.y == feedY);
            [home.view removeFromSuperview];
            [home viewDidLayoutSubviews];
            [NSNotificationCenter.defaultCenter postNotificationName:SGScopedHeadersDidChange object:account];
            home.view.hidden = NO;
            [parent addSubview:home.view];
            [home viewDidLayoutSubviews];
            [list layoutIfNeeded];
            HARNESS_CHECK(rail.window && rail.contentOffset.x == railX && list.contentOffset.y == feedY);
        }
    }
    checkMore(list, rail, YES);
    HARNESS_CHECK(list.contentOffset.y == feedY);
    list.frame = viewport;
    account = [SGAccountScope new];
    [NSNotificationCenter.defaultCenter postNotificationName:SGAccountDidChange object:nil];
    waitFor(@"fresh first page after switching accounts", ^BOOL {
        [list layoutIfNeeded];
        return [rail numberOfItemsInSection:0] == 3;
    });
    checkMore(list, rail, NO);
    NSString *album = @"spotify:album:0000000000000000000004";
    NSString *artist = @"spotify:artist:0000000000000000000001";
    SGRFollowingSetReleaseHidden(album, @"Album", @"Artist", YES);
    HARNESS_CHECK([rail numberOfItemsInSection:0] == 4);
    SGRFollowingSetReleaseHidden(album, nil, nil, NO);
    HARNESS_CHECK([rail numberOfItemsInSection:0] == 5);
    SGRArtistSetReleaseHidden(artist, album, @"Album", @"Artist", YES);
    SGSetEnabled(SGRKeyFollowingHideNonReleases, YES);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRFollowingFilterDidChange object:nil];
    HARNESS_CHECK([rail numberOfItemsInSection:0] == 4);
    SGRArtistSetReleaseHidden(artist, album, nil, nil, NO);
    HARNESS_CHECK([rail numberOfItemsInSection:0] == 5);
    [defaults removeObjectForKey:SGRKeyFollowingHideNonReleases];
    SGPrefsChanged();
    [NSNotificationCenter.defaultCenter postNotificationName:SGRFollowingFilterDidChange object:nil];
    holdPage = YES;
    account = [SGAccountScope new];
    [NSNotificationCenter.defaultCenter postNotificationName:SGAccountDidChange object:nil];
    HARNESS_CHECK(list.contentInset.top == initial && pending);
    [defaults removeObjectForKey:SGRKeyFeaturedReleases];
    [home viewDidLayoutSubviews];
    HARNESS_CHECK(cancelled && !rail.window);
    pending(nil, 503, nil);
    pending = nil;
    headersReady = holdPage = NO;
    account = nil;
    [NSURLProtocol unregisterClass:FollowingArt.class];
}
