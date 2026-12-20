#import "Core/SGViewTree.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Redesigned/Artist/ArtistDiscography.h"

static BOOL missingCover = YES, incompleteDetailsDelivered;
static BOOL prolific, batchActive, splitOversize, failedOptional;
static NSUInteger artistRequests;
static NSMutableArray<NSArray *> *albumRequests;
static dispatch_block_t suspendedDetails;
static BOOL suspendNext;
static NSData *discCoverPNG;

@interface DiscCoverProtocol : NSURLProtocol @end
@implementation DiscCoverProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return [request.URL.host isEqual:@"i.scdn.co"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    HARNESS_CHECK([self.request.URL.path isEqual:@"/image/6162636465666768696a6b6c6d6e6f7071727374"]);
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200
        HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":@"image/png"}];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:discCoverPNG];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end

static SGPBField *fixtureMessage(uint32_t number, NSArray *fields) {
    return SGPBBytes(number, SGPBSerialize(fields));
}

static SGPBField *fixtureEntity(NSString *uri, NSString *type, NSArray *fields) {
    return fixtureMessage(3, @[fixtureMessage(1, @[SGPBVarint(1, 200)]), SGPBString(2, uri),
                               fixtureMessage(3, @[SGPBString(1, type), fixtureMessage(2, fields)])]);
}

dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    if (![NSProcessInfo.processInfo.arguments containsObject:@"verify-discography"]) {
        done(nil, 503, nil);
        return ^{};
    }
    HARNESS_CHECK([path isEqual:@"/extended-metadata/v0/extended-metadata"]);
    NSArray *query = SGPBParse(SGPBFirst(SGPBParse(body), 2).payload);
    NSString *uri = SGPBText(SGPBFirst(query, 1));
    uint64_t kind = SGPBFirst(SGPBParse(SGPBFirst(query, 2).payload), 1).varint;
    NSData *(^gid)(const char *) = ^NSData *(const char *bytes) { return [NSData dataWithBytes:bytes length:16]; };
    SGPBField *artist = SGPBBytes(1, gid("\xf2\x35\x5b\x70\x89\xfd\x42\xac\x84\xf9\x8a\xc3\xc4\xdd\xb9\x53"));
    SGPBField *shawn = SGPBBytes(1, gid("\x93\xbc\x41\x4a\x60\x67\x47\xb2\xb6\x12\x49\x1e\xf8\x3d\x5a\x3e"));
    SGPBField *wonder = SGPBBytes(1, gid("\xec\xcf\xa6\x79\x55\x98\x48\x5d\xa7\x8a\x8c\x2d\xde\xd2\x1e\x79"));
    SGPBField *handwritten = SGPBBytes(1, gid("\x5d\xb9\xde\xbc\x0b\x10\x4e\xf1\x9b\x04\x84\xef\x79\xbb\x3f\x0d"));
    SGPBField *file = SGPBBytes(1, [@"abcdefghijklmnopqrst" dataUsingEncoding:NSUTF8StringEncoding]);
    SGPBField *cover = fixtureMessage(9, @[file, SGPBVarint(2, 2)]);
    SGPBField *small = fixtureMessage(9, @[SGPBBytes(1, [NSMutableData dataWithLength:20]), SGPBVarint(2, 0)]);
    NSMutableArray *array = [NSMutableArray arrayWithObject:SGPBVarint(2, kind)];
    NSError *failure = nil;
    NSInteger status = 200;
    if (kind == 8) {
        artistRequests++;
        HARNESS_CHECK([uri isEqual:kHiddenArtist]);
        NSMutableArray *fields = [NSMutableArray arrayWithObject:artist];
        if (prolific) {
            for (uint8_t i = 1; i <= 120; i++) {
                uint8_t bytes[16] = {0};
                bytes[15] = i;
                [fields addObject:fixtureMessage(5 + (i - 1) / 40, @[fixtureMessage(1, @[SGPBBytes(1, [NSData dataWithBytes:bytes length:16])])])];
            }
        } else {
            [fields addObject:fixtureMessage(7, @[fixtureMessage(1, @[handwritten])])];
            [fields addObject:fixtureMessage(6, @[fixtureMessage(1, @[SGPBBytes(1, gid("\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\1")), SGPBString(2, @"Single"), SGPBVarint(4, 2), cover])])];
        }
        [fields addObject:fixtureMessage(5, @[fixtureMessage(1, @[shawn, SGPBString(2, @"Shawn")])])];
        [fields addObject:fixtureMessage(6, @[fixtureMessage(1, @[wonder])])];
        [array addObject:fixtureEntity(uri, @"type.googleapis.com/spotify.metadata.Artist", fields)];
    } else {
        HARNESS_CHECK(kind == 9);
        HARNESS_CHECK(!batchActive);
        batchActive = YES;
        NSMutableArray *requests = [NSMutableArray array];
        for (SGPBField *entry in SGPBParse(body)) {
            if (entry.number == 2) [requests addObject:SGPBText(SGPBFirst(SGPBParse(entry.payload), 1))];
        }
        HARNESS_CHECK(requests.count > 0 && requests.count <= 10);
        if (prolific && !suspendNext) {
            [albumRequests addObject:requests];
            if (!splitOversize) {
                splitOversize = YES;
                failure = [NSError errorWithDomain:@"Retrine.SpotifyMetadata" code:4 userInfo:nil];
            } else if (!failedOptional && requests.count == 10) {
                status = 503;
                failedOptional = YES;
            }
        }
        NSString *type = @"type.googleapis.com/spotify.metadata.Album";
        NSMutableArray *album = [@[shawn, SGPBString(2, @"Shawn"), SGPBVarint(4, 1)] mutableCopy];
        if (!missingCover) [album addObjectsFromArray:@[small, cover]];
        for (NSString *request in requests) {
            NSArray *fields;
            if ([request isEqual:kAlbumShawn]) fields = album;
            else if ([request isEqual:kAlbumWonder]) fields = @[wonder, SGPBString(2, @"Wonder"), SGPBVarint(4, 4), cover];
            else if ([request isEqual:kAlbumHandwritten]) fields = @[handwritten, SGPBString(2, @"Handwritten"), SGPBVarint(4, 3),
                small, fixtureMessage(17, @[fixtureMessage(1, @[file, SGPBVarint(2, 2)])])];
            else {
                NSString *path = SGSpotifyAlbumMetadataPath(request);
                NSString *hex = [[path.lastPathComponent componentsSeparatedByString:@"?"] firstObject];
                unsigned int last = 0;
                HARNESS_CHECK(hex.length == 32 && [[NSScanner scannerWithString:[hex substringFromIndex:30]] scanHexInt:&last]);
                uint8_t bytes[16] = {0};
                bytes[15] = last;
                fields = @[SGPBBytes(1, [NSData dataWithBytes:bytes length:16]), SGPBString(2, request), cover];
            }
            [array addObject:fixtureEntity(request, type, fields)];
        }
    }
    NSData *reply = SGPBSerialize(@[fixtureMessage(2, array)]);
    dispatch_block_t deliver = ^{
        if (kind == 9) batchActive = NO;
        done(reply, status, failure);
        if (kind == 9 && missingCover) incompleteDetailsDelivered = YES;
    };
    if (kind == 9 && suspendNext) {
        suspendNext = NO;
        suspendedDetails = deliver;
        return ^{ batchActive = NO; };
    }
    dispatch_async(dispatch_get_main_queue(), deliver);
    return ^{};
}

static NSIndexPath *discPath(NSInteger item) {
    return [NSIndexPath indexPathForItem:item inSection:0];
}

static void fitFixture(UICollectionView *list, NSInteger index) {
    NSIndexPath *path = discPath(index);
    UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
    HARNESS_CHECK(cell);
    [cell preferredLayoutAttributesFittingAttributes:[list layoutAttributesForItemAtIndexPath:path]];
}

static void verifyProlific(UICollectionView *list, SGRListSource *source, UIView *header, UIView *more,
                           SGRArtistDiscography *(^shelves)(void)) {
    prolific = YES;
    suspendNext = YES;
    albumRequests = [NSMutableArray array];
    NSArray *rows = hiddenReleasesMusicList();
    source.items = @[@[@"Fixture.Waiting", @36], @[@"Components.UI.AlbumReleaseCard", @112],
                     rows[1], rows[2], rows[4], @[@"Fixture.Unrelated", @48]];
    [list reloadData];
    __block BOOL nativeOpened = NO;
    HarnessWhen(@"late heading after ordinary releases", ^BOOL {
        [list layoutIfNeeded];
        return list.visibleCells.count == source.items.count;
    }, ^{
        HARNESS_CHECK(!shelves() && !suspendedDetails);
        UIView *title = [list cellForItemAtIndexPath:discPath(0)].contentView.subviews.firstObject;
        title.accessibilityIdentifier = @"Components.UI.SectionHeadingHome";
        UIButton *button = [[UIButton alloc] initWithFrame:CGRectMake(200, 0, 80, 36)];
        button.accessibilityIdentifier = @"Components.UI.NavigationButtonHome";
        [button addAction:[UIAction actionWithHandler:^(UIAction *action) { nativeOpened = YES; }]
            forControlEvents:UIControlEventTouchUpInside];
        [title addSubview:button];
        fitFixture(list, 0);
    });
    HarnessWhen(@"hydrate after heading classification", ^BOOL { return suspendedDetails != nil; }, ^{
        dispatch_block_t stale = suspendedDetails;
        suspendedDetails = nil;
        suspendNext = YES;
        UICollectionViewCell *fourth = [list cellForItemAtIndexPath:discPath(4)];
        NSMutableArray *expanded = [source.items mutableCopy];
        expanded[4] = rows[3];
        source.items = expanded;
        HARNESS_CHECK(configureReleaseFixture(rows[3], fourth, list.bounds.size.width));
        fitFixture(list, 4);
        HarnessWhen(@"required rows grew during hydration", ^BOOL { return suspendedDetails != nil; }, ^{
            stale();
            dispatch_block_t previousArtist = suspendedDetails;
            suspendedDetails = nil;
            more.accessibilityIdentifier = @"Components.UI.ContextMenuButton";
            [header setNeedsLayout];
            HarnessWhen(@"artist left during hydration", ^BOOL {
                return !batchActive && !SGRArtistPageArtist(SGRArtistPageOf(list), NULL);
            }, ^{
                previousArtist();
                HARNESS_CHECK(!shelves());
                more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-7n2wHs1TKAczGzO7Dd2rGr";
                [header setNeedsLayout];
            });
        });
    });
    HarnessWhen(@"prolific artist mounted below latest", ^BOOL {
        SGRArtistDiscography *view = shelves();
        return view.height > 0 && view.bounds.size.height == view.height && failedOptional;
    }, ^{
        SGRArtistDiscography *view = shelves();
        HARNESS_CHECK(splitOversize && albumRequests.count == 6);
        NSArray *first = albumRequests.firstObject;
        HARNESS_CHECK(first.count == 10 && ([[first subarrayWithRange:NSMakeRange(0, 3)] isEqual:@[kAlbumShawn, kAlbumWonder, kAlbumHandwritten]]));
        HARNESS_CHECK([first[3] hasSuffix:@"01"] && [first[4] hasSuffix:@"0F"] && [first[5] hasSuffix:@"1j"]);
        HARNESS_CHECK([albumRequests[1] isEqual:[first subarrayWithRange:NSMakeRange(0, 5)]] &&
                      [albumRequests[2] isEqual:[first subarrayWithRange:NSMakeRange(5, 5)]]);
        NSMutableSet *asked = [NSMutableSet set];
        for (NSUInteger i = 1; i < albumRequests.count; i++) {
            for (NSString *uri in albumRequests[i]) {
                HARNESS_CHECK(![asked containsObject:uri]);
                [asked addObject:uri];
            }
        }
        HARNESS_CHECK(asked.count <= 37);
        UICollectionViewCell *host = [list cellForItemAtIndexPath:discPath(2)];
        HARNESS_CHECK(view.superview == host && host.contentView.hidden && !holdEngages(host));
        HARNESS_CHECK([list layoutAttributesForItemAtIndexPath:discPath(0)].size.height == 0);
        UICollectionViewCell *latest = [list cellForItemAtIndexPath:discPath(1)];
        HARNESS_CHECK(!latest.contentView.hidden && latest.bounds.size.height == 112);
        HARNESS_CHECK(SGFirstView(latest, ^BOOL(UIView *part) { return [part isKindOfClass:UIVisualEffectView.class]; }));
        HARNESS_CHECK([list layoutAttributesForItemAtIndexPath:discPath(5)].size.height == 48);
        HARNESS_CHECK(view.subviews.count == 6);
        for (NSUInteger i = 0; i < 3; i++) {
            UICollectionView *rail = (id)view.subviews[i * 2 + 1];
            [rail layoutIfNeeded];
            HARNESS_CHECK([rail numberOfItemsInSection:0] <= 12 && holdEngages([rail cellForItemAtIndexPath:discPath(0)]));
        }
        [(UIButton *)view.subviews.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(nativeOpened);
        SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumShawn, @"Shawn", @"Shawn Mendes", YES);
        HarnessWhen(@"hidden host album keeps the other shelves", ^BOOL {
            UICollectionView *rail = (id)shelves().subviews[1];
            [rail layoutIfNeeded];
            UICollectionViewCell *card = [rail cellForItemAtIndexPath:discPath(0)];
            return card && ![card.accessibilityLabel isEqual:@"Shawn"] && shelves().superview == host;
        }, ^{
            UIView *title = [list cellForItemAtIndexPath:discPath(0)].contentView.subviews.firstObject;
            title.accessibilityIdentifier = @"Fixture.Waiting";
            fitFixture(list, 0);
            HarnessWhen(@"native heading and slots restored", ^BOOL {
                return !shelves() && [list layoutAttributesForItemAtIndexPath:discPath(0)].size.height == 36 &&
                    [list layoutAttributesForItemAtIndexPath:discPath(3)].size.height == 64;
            }, ^{
                HARNESS_CHECK([list layoutAttributesForItemAtIndexPath:discPath(2)].size.height == 0);
                SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumShawn, nil, nil, NO);
                HarnessWhen(@"unhidden host restored to ordinary height", ^BOOL {
                    [list layoutIfNeeded];
                    UICollectionViewCell *row = [list cellForItemAtIndexPath:discPath(2)];
                    return row.bounds.size.height == 64 && !row.contentView.hidden && holdEngages(row);
                }, ^{
                    [NSURLProtocol unregisterClass:DiscCoverProtocol.class];
                    NSLog(@"[harness] PASS artist discography: late identity/heading, latest coexistence, bounded hydration, size split, native fallback, large covers, RTL, navigation, holds and reuse");
                    exit(0);
                });
            });
        });
    });
}

static void verifyDiscography(UICollectionView *list, SGRListSource *source, UIView *header) {
    extern NSURL *artistHarnessRoute;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    discCoverPNG = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32, 32) format:format]
        PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [UIColor.orangeColor setFill];
            UIRectFill(CGRectMake(0, 0, 32, 32));
        }];
    HARNESS_CHECK([NSURLProtocol registerClass:DiscCoverProtocol.class]);
    UIView *more = SGRFindByIdentifier(header, @"Components.UI.ContextMenuButton", NULL);
    HarnessWhen(@"release rows measured without artist identity", ^BOOL {
        [list layoutIfNeeded];
        return list.visibleCells.count == source.items.count;
    }, ^{
        HARNESS_CHECK(!SGRArtistHiddenReleases().count && !SGRArtistPageArtist(SGRArtistPageOf(list), NULL));
        more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-7n2wHs1TKAczGzO7Dd2rGr";
        [header setNeedsLayout];
    });
    SGRArtistDiscography *(^shelves)(void) = ^SGRArtistDiscography *{
        [list layoutIfNeeded];
        return (id)SGFirstView(list, ^BOOL(UIView *view) { return [view isKindOfClass:SGRArtistDiscography.class]; });
    };
    HarnessWhen(@"incomplete album details delivered", ^BOOL { return incompleteDetailsDelivered; }, ^{
        SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumWonder, @"Wonder", @"Shawn Mendes", YES);
        HarnessWhen(@"native release list refitted after incomplete cover metadata", ^BOOL {
            return wonderHeight(list, source.items, 0);
        }, ^{
            HARNESS_CHECK(!shelves());
            HARNESS_CHECK(artistRequests == 1);
            for (NSNumber *index in @[@1, @3]) {
                NSIndexPath *path = [NSIndexPath indexPathForItem:index.integerValue inSection:0];
                UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
                HARNESS_CHECK(cell && !cell.contentView.hidden && cell.bounds.size.height == 64);
            }
            SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumWonder, nil, nil, NO);
            missingCover = NO;
            [list reloadData];
        });
    });
    HarnessWhen(@"discography fitted with loaded covers", ^BOOL {
        SGRArtistDiscography *view = shelves();
        if (missingCover || !view.height || view.bounds.size.height != view.height) return NO;
        [view layoutIfNeeded];
        for (UIView *part in view.subviews) {
            if (![part isKindOfClass:UICollectionView.class]) continue;
            UICollectionView *rail = (id)part;
            [rail layoutIfNeeded];
            if (!rail.visibleCells.count) return NO;
            for (UICollectionViewCell *card in rail.visibleCells) {
                if (!SGFirstView(card.contentView, ^BOOL(UIView *child) {
                    return [child isKindOfClass:UIImageView.class] && ((UIImageView *)child).image.size.width == 32;
                })) return NO;
            }
        }
        return YES;
    }, ^{
        SGRArtistDiscography *view = shelves();
        [view layoutIfNeeded];
        HARNESS_CHECK(view.subviews.count == 6);
        HARNESS_CHECK(view.superview == [list cellForItemAtIndexPath:discPath(0)]);
        for (NSInteger index = 1; index <= 3; index++)
            HARNESS_CHECK([list layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:index inSection:0]].size.height == 0);
        NSArray *titles = @[@"Albums", @"Singles & EPs", @"Compilations"];
        NSArray *first = @[@"Shawn", @"Wonder", @"Handwritten"];
        for (NSUInteger i = 0; i < titles.count; i++) {
            UIButton *heading = (id)view.subviews[i * 2];
            HARNESS_CHECK([heading isKindOfClass:UIButton.class] && [heading.accessibilityLabel isEqual:titles[i]]);
            HARNESS_CHECK(heading.isAccessibilityElement && (heading.accessibilityTraits & UIAccessibilityTraitHeader));
            HARNESS_CHECK(heading.configuration.image);
            HARNESS_CHECK(heading.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
            artistHarnessRoute = nil;
            [heading sendActionsForControlEvents:UIControlEventTouchUpInside];
            HARNESS_CHECK([artistHarnessRoute.absoluteString isEqual:@"spotify:artist:7n2wHs1TKAczGzO7Dd2rGr:releases"]);
            UICollectionView *rail = (id)view.subviews[i * 2 + 1];
            [rail layoutIfNeeded];
            HARNESS_CHECK([rail numberOfItemsInSection:0] == (i == 1 ? 2 : 1));
            NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:0];
            UICollectionViewCell *card = [rail cellForItemAtIndexPath:path];
            HARNESS_CHECK([card.accessibilityLabel isEqual:first[i]] && holdEngages(card));
            if (i == 1) {
                [rail.delegate collectionView:rail didSelectItemAtIndexPath:path];
                HARNESS_CHECK([artistHarnessRoute.absoluteString isEqual:kAlbumWonder]);
            }
        }
        CGFloat full = view.bounds.size.height;
        SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumShawn, @"Shawn", @"Shawn Mendes", YES);
        HarnessWhen(@"last album removed", ^BOOL { return shelves().subviews.count == 4 && shelves().bounds.size.height < full; }, ^{
            HARNESS_CHECK([shelves().subviews.firstObject.accessibilityLabel isEqual:@"Singles & EPs"]);
            for (NSString *uri in view.albums) SGRArtistSetReleaseHidden(kHiddenArtist, uri, @"Release", nil, YES);
            HarnessWhen(@"empty shelves leave no host height", ^BOOL {
                [list layoutIfNeeded];
                return !view.subviews.count && [list layoutAttributesForItemAtIndexPath:discPath(0)].size.height == 0;
            }, ^{
                for (NSString *uri in view.albums) SGRArtistSetReleaseHidden(kHiddenArtist, uri, nil, nil, NO);
            });
            HarnessWhen(@"album shelf restored", ^BOOL { return shelves().bounds.size.height == full; }, ^{
                source.items = @[@[@"Components.UI.PinnedItemUI", @120]];
                [list reloadData];
                HarnessWhen(@"artist pick visible after reload", ^BOOL {
                    [list layoutIfNeeded];
                    return SGRFindByIdentifier(list, @"Components.UI.PinnedItemUI", NULL).window != nil;
                }, ^{
                    HARNESS_CHECK(!shelves() && list.visibleCells.count == 1);
                    HARNESS_CHECK(!list.visibleCells.firstObject.contentView.hidden);
                    verifyProlific(list, source, header, more, shelves);
                });
            });
        });
    });
}
