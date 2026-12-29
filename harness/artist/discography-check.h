#import "Core/SGLocalize.h"
#import "Core/SGPrefs.h"
#import "Redesigned/Artist/ReleaseCard.h"
#import "Redesigned/Album/Album.h"
#import "Core/SGUIMode.h"
#import "Core/SGViewTree.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/SpotifyMetadata/SGSpotifyDiscography.h"
#import "Shared/SpotifyMetadata/SGSpotifyReleases.h"
#import "Redesigned/Artist/ArtistReleasesPass.h"
#import "Redesigned/Artist/ArtistReleaseOverrides.h"
#import "Shared/LocalFiles/LocalMusicStore.h"

extern SGLocalMusicIndex *artistHarnessIndex;
extern NSArray *artistHarnessAlbum;
static NSString *const localArchive = @"local:archives\nsolo";

static void publishArchive(BOOL available) {
    SGLocalMusicSong *song = [[SGLocalMusicSong alloc] initWithName:@"rough.mp3" metadataURI:nil
        tags:@{@"title":@"Rough Cut", @"album":@"Archives", @"artist":@"Guest Vocalist", @"albumArtist":@"Solo"} edit:nil artwork:nil];
    artistHarnessIndex = [[SGLocalMusicIndex alloc] initWithSongs:available ? @[song] : @[]];
    [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicIndexDidChangeNotification object:SGLocalMusicStore.sharedStore];
}

static BOOL missingCover = YES, incompleteDetailsDelivered;
static BOOL lateAlbumOmitted, albumsOnlyFixture;
static BOOL prolific, batchActive, splitOversize, failedOptional;
static NSUInteger artistRequests;
static NSUInteger searchAlbums, trackRequests, searchCancellations;
static dispatch_block_t suspendedSearch;
static NSMutableArray<NSArray *> *albumRequests;
static dispatch_block_t suspendedDetails;
static NSMutableArray<dispatch_block_t> *heldAlbums;
static NSUInteger cancelledAlbums;
static BOOL suspendNext;
static BOOL guestCompilationsOnly;
static BOOL featuredFixture;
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

static void installDiscCovers(void) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    discCoverPNG = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32, 32) format:format]
        PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [UIColor.orangeColor setFill];
            UIRectFill(CGRectMake(0, 0, 32, 32));
        }];
    HARNESS_CHECK([NSURLProtocol registerClass:DiscCoverProtocol.class]);
}

static SGPBField *fixtureMessage(uint32_t number, NSArray *fields) {
    return SGPBBytes(number, SGPBSerialize(fields));
}

static SGPBField *fixtureEntity(NSString *uri, NSString *type, NSArray *fields) {
    return fixtureMessage(3, @[fixtureMessage(1, @[SGPBVarint(1, 200)]), SGPBString(2, uri),
                               fixtureMessage(3, @[SGPBString(1, type), fixtureMessage(2, fields)])]);
}

static SGPBField *discID(uint8_t last) {
    uint8_t bytes[16] = {0};
    bytes[15] = last;
    return SGPBBytes(1, [NSData dataWithBytes:bytes length:16]);
}

static SGPBField *fixtureDisc(uint8_t track) {
    return fixtureMessage(11, @[fixtureMessage(3, @[discID(track)])]);
}

dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    if (![NSProcessInfo.processInfo.arguments containsObject:@"verify-discography"] && !fullReleasesFixture()) {
        done(nil, 503, nil);
        return ^{};
    }
    HARNESS_CHECK([path isEqual:@"/extended-metadata/v0/extended-metadata"]);
    for (SGPBField *entry in SGPBParse(body)) {
        NSString *target = SGPBText(SGPBFirst(SGPBParse(entry.payload), 1));
        HARNESS_CHECK([target hasPrefix:@"spotify:"]);
    }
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
        if (featuredFixture) {
            SGPBField *guest = SGPBBytes(1, gid("\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\2"));
            [fields addObject:fixtureMessage(8, @[fixtureMessage(1, @[guest, SGPBString(2, @"Guest"), SGPBVarint(4, 2), cover,
                fixtureMessage(6, @[SGPBVarint(1, 4048), SGPBVarint(2, 12), SGPBVarint(3, 4)])])])];
            [fields addObject:fixtureMessage(8, @[fixtureMessage(1, @[handwritten, SGPBString(2, @"Alternate"), SGPBVarint(4, 1), cover,
                fixtureMessage(6, @[SGPBVarint(1, 4048), SGPBVarint(2, 12), SGPBVarint(3, 6)])]), fixtureMessage(1, @[shawn])])];
        } else if (prolific) {
            for (uint8_t i = 1; i <= 120; i++) {
                uint8_t bytes[16] = {0};
                bytes[15] = i;
                [fields addObject:fixtureMessage(5 + (i - 1) / 40, @[fixtureMessage(1, @[SGPBBytes(1, [NSData dataWithBytes:bytes length:16])])])];
            }
        } else {
            [fields addObject:fixtureMessage(7, @[fixtureMessage(1, @[handwritten])])];
            if (fullReleasesFixture()) {
                for (uint8_t i = 2; i <= 14; i++)
                    [fields addObject:fixtureMessage(7, @[fixtureMessage(1, @[discID(i), SGPBString(2, @"Anthology"), cover,
                        fixtureMessage(6, @[SGPBVarint(1, 4000)])])])];
            }
            if ([SGLanguage() isEqual:@"uk"]) {
                // Twelve complete albums plus the required Shawn; only the shelf limit can make this search partial.
                for (uint8_t i = 2; i <= 13; i++)
                    [fields addObject:fixtureMessage(5, @[fixtureMessage(1, @[discID(i), SGPBString(2, @"Archive"), cover, fixtureDisc(1)])])];
            }
            [fields addObject:fixtureMessage(6, @[fixtureMessage(1, @[discID(1), SGPBString(2, @"Single"), SGPBVarint(4, 2), cover,
                fixtureMessage(6, @[SGPBVarint(1, 4010)])])])];
        }
        SGPBField *primaryAlbum = fixtureMessage(5, @[fixtureMessage(1, @[shawn, SGPBString(2, @"Shawn")])]);
        [fields addObject:primaryAlbum];
        [fields addObject:fixtureMessage(6, @[fixtureMessage(1, @[wonder]), fixtureMessage(1, @[discID(200)])])];
        for (uint8_t i = 150; i < (prolific ? 180 : 151); i++)
            [fields addObject:fixtureMessage(8, @[fixtureMessage(1, @[discID(i)])])];
        [array addObject:fixtureEntity(uri, @"type.googleapis.com/spotify.metadata.Artist",
                                      guestCompilationsOnly ? @[artist, primaryAlbum,
                                          fixtureMessage(8, @[fixtureMessage(1, @[discID(150)])]),
                                          fixtureMessage(8, @[fixtureMessage(1, @[discID(151), SGPBString(2, @"Soundtrack"),
                                              SGPBVarint(4, 3), cover, fixtureMessage(6, @[SGPBVarint(1, 4040)])])])] :
                                      albumsOnlyFixture ? @[artist, primaryAlbum] : fields)];
    } else if (kind == 10) {
        HARNESS_CHECK(!batchActive && NSThread.isMainThread);
        trackRequests++;
        NSArray *entries = SGPBParse(body);
        HARNESS_CHECK(entries.count && entries.count <= 30);
        if (prolific) {
            suspendedSearch = ^{ done(nil, 503, nil); };
            return ^{ searchCancellations++; };
        }
        if (trackRequests == 1) {
            HARNESS_CHECK(entries.count == 6);
            failure = [NSError errorWithDomain:@"Retrine.SpotifyMetadata" code:4 userInfo:nil];
        } else {
            HARNESS_CHECK(entries.count == 3);
            for (SGPBField *entry in entries) {
                NSString *track = SGPBText(SGPBFirst(SGPBParse(entry.payload), 1));
                NSUInteger n = [track componentsSeparatedByString:@":"].lastObject.integerValue;
                HARNESS_CHECK(n >= 1 && n <= 6);
                NSString *title = (@[@"Firelight", @"Dawn", @"Afternoon", @"Midnight", @"Orbit", @"Unrelated"])[n - 1];
                BOOL korean = [SGLanguage() isEqual:@"ko"];
                if (korean && n == 1) title = @"불빛";
                NSMutableArray *details = [@[discID(n), SGPBString(2, title)] mutableCopy];
                if (n >= 5) [details addObject:fixtureMessage(4, @[discID(61), SGPBString(2, @"Other Host")])];
                if (n == 5) [details addObject:fixtureMessage(32, @[artist, SGPBString(2, @"Shawn Mendes"), SGPBVarint(3, 2)])];
                else if (n != 6) [details addObject:fixtureMessage(4, @[artist, SGPBString(2, @"Shawn Mendes")])];
                if (n == 1) [details addObject:fixtureMessage(4, @[discID(60), SGPBString(2, korean ? @"참여 가수" : @"Guest Singer")])];
                [array addObject:fixtureEntity(track, @"type.googleapis.com/spotify.metadata.Track", details)];
            }
        }
    } else {
        HARNESS_CHECK(kind == 9);
        HARNESS_CHECK(!batchActive);
        if (!heldAlbums) batchActive = YES;
        NSMutableArray *requests = [NSMutableArray array];
        for (SGPBField *entry in SGPBParse(body)) {
            if (entry.number == 2) [requests addObject:SGPBText(SGPBFirst(SGPBParse(entry.payload), 1))];
        }
        HARNESS_CHECK(requests.count > 0 && requests.count <= 10);
        if (heldAlbums && requests.count == 10) {
            failure = [NSError errorWithDomain:@"Retrine.SpotifyMetadata" code:4 userInfo:nil];
        } else if (prolific && !suspendNext) {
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
        NSMutableArray *album = [@[shawn, SGPBString(2, @"Shawn"), SGPBVarint(4, 1),
                                   fixtureMessage(6, featuredFixture ? @[SGPBVarint(1, 4048), SGPBVarint(2, 12), SGPBVarint(3, 2)] :
                                                  @[SGPBVarint(1, 4048)]), fixtureDisc(1)] mutableCopy];
        if (!missingCover) [album addObjectsFromArray:@[small, cover]];
        for (NSString *request in requests) {
            NSArray *fields;
            if ([request isEqual:lateAlbum] && fullReleasesFixture()) {
                lateAlbumOmitted = YES;
                continue;
            }
            if ([request isEqual:kAlbumShawn]) fields = album;
            else if ([request isEqual:kAlbumWonder]) fields = @[wonder, SGPBString(2, @"Wonder"), SGPBVarint(4, 4), cover,
                fixtureMessage(6, @[SGPBVarint(1, 4040)]), fixtureDisc(2)];
            else if ([request isEqual:kAlbumHandwritten]) fields = @[handwritten, SGPBString(2, @"Handwritten"), SGPBVarint(4, 3),
                small, fixtureMessage(17, @[fixtureMessage(1, @[file, SGPBVarint(2, 2)])]), fixtureDisc(3)];
            else {
                NSString *path = SGSpotifyAlbumMetadataPath(request);
                NSString *hex = [[path.lastPathComponent componentsSeparatedByString:@"?"] firstObject];
                unsigned int last = 0;
                HARNESS_CHECK(hex.length == 32 && [[NSScanner scannerWithString:[hex substringFromIndex:30]] scanHexInt:&last]);
                if (heldAlbums) {
                    fields = @[discID(last), SGPBString(2, request), SGPBVarint(4, 1), cover];
                } else if (last >= 150) {
                    searchAlbums++;
                    if (last == 179) fields = @[discID(last), SGPBString(2, @"Paradise"), SGPBVarint(4, 1), cover,
                        fixtureMessage(6, @[SGPBVarint(1, 4052)]), fixtureMessage(3, @[discID(61), SGPBString(2, @"Other Host")]), fixtureDisc(5)];
                    else fields = @[discID(last), SGPBString(2, @"Guest Compilation"), SGPBVarint(4, fullReleasesFixture() ? 0 : 3), cover,
                        fixtureMessage(3, @[discID(61), SGPBString(2, @"Other Host")]), fixtureDisc(5), fixtureDisc(6)];
                } else if (featuredFixture && last == 2) {
                    searchAlbums++;
                    fields = @[discID(2), SGPBString(2, @"Guest"), SGPBVarint(4, 2), cover, fixtureDisc(3), fixtureDisc(4)];
                } else {
                    if (!prolific) searchAlbums++;
                    fields = @[discID(last), SGPBString(2, request), cover, fixtureDisc(4)];
                }
            }
            [array addObject:fixtureEntity(request, type, fields)];
        }
    }
    NSData *reply = SGPBSerialize(@[fixtureMessage(2, array)]);
    if (kind == 9 && heldAlbums) {
        [heldAlbums addObject:^{ done(reply, status, failure); }];
        return ^{ cancelledAlbums++; };
    }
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

static id observeDiscChanges(dispatch_block_t changed) {
    return [NSNotificationCenter.defaultCenter addObserverForName:SGRArtistHiddenReleasesDidChange object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            HARNESS_CHECK(NSThread.isMainThread);
            changed();
        }];
}

static void verifyBatchChanges(void) {
    __block NSUInteger changes = 0;
    id observer = observeDiscChanges(^{ changes++; });
    NSDictionary *titles = @{kAlbumShawn:@"Shawn", kAlbumWonder:@"Wonder", @"invalid":@"Invalid"};
    SGRArtistSetReleasesHidden(kHiddenArtist, titles, @"Shawn Mendes", YES);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    HARNESS_CHECK(changes == 1 && ([[defaults dictionaryForKey:SGRKeyArtistHiddenReleases] isEqual:@{kHiddenArtist:
        @{kAlbumShawn:@[@"Shawn", @"Shawn Mendes"], kAlbumWonder:@[@"Wonder", @"Shawn Mendes"]}}]));
    SGRArtistSetReleasesHidden(kHiddenArtist, titles, @"Shawn Mendes", YES);
    SGRArtistSetReleasesHidden(kAlbumWonder, titles, nil, YES);
    SGRArtistSetReleasesHidden(kHiddenArtist, @{@"invalid":@"Invalid"}, nil, YES);
    SGRArtistSetReleasesHidden(kHiddenArtist, @{kAlbumHandwritten:@""}, nil, NO);
    HARNESS_CHECK(changes == 1);
    SGRArtistSetReleasesHidden(kHiddenArtist, titles, nil, NO);
    HARNESS_CHECK(changes == 2 && ![defaults objectForKey:SGRKeyArtistHiddenReleases]);
    [NSNotificationCenter.defaultCenter removeObserver:observer];
}

static UISearchTextField *discSearch(UIView *view) {
    return (id)SGFirstView(view, ^BOOL(UIView *part) { return [part isKindOfClass:UISearchTextField.class]; });
}

static void discQuery(UISearchTextField *search, NSString *text) {
    search.text = text;
    [search sendActionsForControlEvents:UIControlEventEditingChanged];
}

static void verifyKoreanEmpty(SGRArtistDiscography *view) {
    UISearchTextField *search = discSearch(view);
    discQuery(search, @"없음");
    HarnessWhen(@"short Korean empty state", ^BOOL {
        return labelTitled(view, @"‘없음’에 대한 검색 결과가 없어요.") && view.height == view.bounds.size.height;
    }, ^{
        CGFloat shortHeight = view.height;
        NSString *query = [@"이앨범에없는매우긴한글검색어" stringByPaddingToLength:120
            withString:@"공백없이계속되는한글검색어" startingAtIndex:0];
        NSString *message = [NSString stringWithFormat:@"‘%@’에 대한 검색 결과가 없어요.", query];
        discQuery(search, query);
        HarnessWhen(@"long Korean empty state grows host", ^BOOL {
            return view.height > shortHeight && view.bounds.size.height == view.height && view.superview.bounds.size.height == view.height;
        }, ^{
            [view layoutIfNeeded];
            UILabel *empty = labelTitled(view, message);
            HARNESS_CHECK(empty && !empty.hidden && empty.numberOfLines == 0);
            HARNESS_CHECK(CGRectContainsRect(view.bounds, empty.frame) && CGRectGetMinY(empty.frame) >= CGRectGetMaxY(search.superview.frame));
            CGSize fit = [empty sizeThatFits:CGSizeMake(empty.bounds.size.width, CGFLOAT_MAX)];
            HARNESS_CHECK(fit.height <= empty.bounds.size.height && fit.height > empty.font.lineHeight * 2);
            CGFloat before = view.height;
            CGRect frame = view.frame;
            frame.size.width /= 2;
            view.frame = frame;
            [view layoutIfNeeded];
            HARNESS_CHECK(view.height > before && [empty sizeThatFits:CGSizeMake(empty.bounds.size.width, CGFLOAT_MAX)].height <= empty.bounds.size.height);
            NSLog(@"[harness] PASS artist discography ko: multiline Korean query, host height and width changes");
            exit(0);
        });
    });
}

static void checkDiscFit(SGRArtistDiscography *view, BOOL belowLatest) {
    [view layoutIfNeeded];
    HARNESS_CHECK(view.height == view.bounds.size.height && view.height == view.superview.bounds.size.height);
    HARNESS_CHECK(CGRectGetMinY(discSearch(view).superview.frame) == (belowLatest ? 8 : 0));
    CGFloat bottom = 0;
    for (UIView *part in view.subviews) if (!part.hidden) bottom = MAX(bottom, CGRectGetMaxY(part.frame));
    HARNESS_CHECK(bottom == view.height);
}

static void checkSongGeometry(SGRArtistDiscography *view, UITableView *songs, NSString *title, NSString *credits) {
    UITableViewCell *cell = [songs cellForRowAtIndexPath:discPath(0)];
    [cell layoutIfNeeded];
    UILabel *primary = labelTitled(cell, title), *secondary = labelTitled(cell, credits);
    HARNESS_CHECK(primary.window && secondary.window && cell.window && !songs.hidden);
    NSLog(@"[harness] song %@ %@ row=%.2f title=%.2f/%.2f credits=%.2f/%.2f", SGLanguage(),
        view.traitCollection.preferredContentSizeCategory, cell.bounds.size.height, primary.bounds.size.height,
        primary.font.lineHeight, secondary.bounds.size.height, secondary.font.lineHeight);
    CGFloat bottom = 0;
    for (UILabel *label in @[primary, secondary]) {
        for (UIView *part = label; part && part != view; part = part.superview)
            HARNESS_CHECK(!part.hidden && part.alpha > 0);
        CGRect frame = [label convertRect:label.bounds toView:cell];
        HARNESS_CHECK(!CGRectIsEmpty(frame) && CGRectContainsRect(cell.bounds, frame));
        HARNESS_CHECK(frame.size.height >= label.font.lineHeight && CGRectGetMinY(frame) >= bottom);
        bottom = CGRectGetMaxY(frame);
    }
    HARNESS_CHECK(bottom < cell.bounds.size.height && cell.bounds.size.height == songs.bounds.size.height);
    UIButton *button = (id)cell.accessoryView;
    HARNESS_CHECK([button isKindOfClass:UIButton.class] && button.window && button.currentImage && button.showsMenuAsPrimaryAction);
    HARNESS_CHECK(button.accessibilityLabel.length && [button.accessibilityValue isEqual:title]);
    UISemanticContentAttribute original = cell.semanticContentAttribute;
    for (NSUInteger rtl = 0; rtl <= 1; rtl++) {
        cell.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        [cell setNeedsLayout];
        [cell layoutIfNeeded];
        CGRect more = [button convertRect:button.bounds toView:cell];
        HARNESS_CHECK(more.size.width >= 44 && more.size.height >= 44 && CGRectContainsRect(cell.bounds, more));
        for (UILabel *label in @[primary, secondary]) {
            CGRect text = [label convertRect:label.bounds toView:cell];
            HARNESS_CHECK(text.size.width > 0 && (rtl ? CGRectGetMaxX(more) <= CGRectGetMinX(text) : CGRectGetMaxX(text) <= CGRectGetMinX(more)));
        }
    }
    cell.semanticContentAttribute = original;
    UIView *heading = SGFirstView(view, ^BOOL(UIView *part) {
        return part.superview == view && !part.hidden && (part.accessibilityTraits & UIAccessibilityTraitHeader);
    });
    HARNESS_CHECK(heading && CGRectContainsRect(view.bounds, songs.frame) && CGRectGetMaxY(songs.frame) <= CGRectGetMinY(heading.frame));
}

static void verifyTrackSearch(SGRArtistDiscography *view, dispatch_block_t done) {
    extern NSURL *artistHarnessRoute;
    UISearchTextField *search = discSearch(view);
    UITableView *songs = (id)SGFirstView(view, ^BOOL(UIView *part) { return [part isKindOfClass:UITableView.class]; });
    BOOL korean = [SGLanguage() isEqual:@"ko"];
    NSUInteger start = featuredFixture ? 3 : 1;
    UIView *albums = view.subviews[start], *singles = view.subviews[start + 2], *compilations = view.subviews[start + 4];
    NSString *title = korean ? @"불빛" : @"Firelight";
    NSString *credits = korean ? @"Shawn Mendes, 참여 가수 · Shawn" : @"Shawn Mendes, Guest Singer · Shawn";
    view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    discQuery(search, title);
    HarnessWhen(@"song result fitted", ^BOOL {
        [view layoutIfNeeded];
        [songs layoutIfNeeded];
        return view.height == view.bounds.size.height && [songs cellForRowAtIndexPath:discPath(0)] != nil &&
            !labelTitled(view, @"곡과 협업 작품을 검색하고 있어요…");
    }, ^{
        HARNESS_CHECK(!songs.hidden && !albums.hidden && singles.hidden && compilations.hidden);
        if (featuredFixture) HARNESS_CHECK(!view.showsLatest && view.subviews[1].hidden);
        checkSongGeometry(view, songs, title, credits);
        if (korean) {
            CGFloat initial = songs.bounds.size.height;
            view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraLarge;
            HarnessWhen(@"scaled Korean song refits host", ^BOOL {
                [view layoutIfNeeded];
                [songs layoutIfNeeded];
                return songs.bounds.size.height > initial && view.height == view.bounds.size.height &&
                    view.superview.bounds.size.height == view.height && [songs cellForRowAtIndexPath:discPath(0)] != nil;
            }, ^{
                checkSongGeometry(view, songs, title, credits);
                view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
                done();
            });
            return;
        }
        [songs.delegate tableView:songs didSelectRowAtIndexPath:discPath(0)];
        HARNESS_CHECK([artistHarnessRoute.absoluteString isEqual:@"spotify:track:0000000000000000000001"]);
        UIButton *more = (id)[songs cellForRowAtIndexPath:discPath(0)].accessoryView;
        extern NSArray *artistHarnessQueue;
        artistHarnessQueue = nil;
        for (UIAction *action in more.menu.children) [more sendAction:action];
        HARNESS_CHECK([artistHarnessRoute.absoluteString isEqual:@"spotify:add-to-playlist?entities=spotify:track:0000000000000000000001"]);
        HARNESS_CHECK([artistHarnessQueue isEqual:@[@"spotify:track:0000000000000000000001"]]);
        songs.contentOffset = CGPointMake(0, 24);
        [search sendActionsForControlEvents:UIControlEventEditingDidEnd];
        HARNESS_CHECK(songs.contentOffset.y == 24);
        search.text = @"guest singer";
        [search sendActionsForControlEvents:UIControlEventEditingDidEnd];
        HARNESS_CHECK(songs.contentOffset.y == 0);
        HARNESS_CHECK(!albums.hidden && [songs numberOfRowsInSection:0] == 1);
        for (NSString *term in @[@"Other Host", @"Orbit"]) {
            discQuery(search, term);
            [songs layoutIfNeeded];
            HARNESS_CHECK(!compilations.hidden && [songs numberOfRowsInSection:0] == 1);
            UITableViewCell *guest = [songs cellForRowAtIndexPath:discPath(0)];
            HARNESS_CHECK(labelTitled(guest, @"Orbit") && labelTitled(guest, @"Other Host, Shawn Mendes · Guest Compilation"));
        }
        discQuery(search, @"Unrelated");
        HARNESS_CHECK(songs.hidden && compilations.hidden && labelTitled(view, @"No results found for “Unrelated”."));
        discQuery(search, @"");
        discQuery(search, @"Orbit");
        HARNESS_CHECK(!songs.hidden && searchAlbums == 2 && trackRequests == 3);
        done();
    });
}

static void discPress(UIView *view, NSString *text) {
    UIButton *button = (id)SGFirstView(view, ^BOOL(UIView *part) {
        return [part isKindOfClass:UIButton.class] && [((UIButton *)part).currentTitle isEqual:text];
    });
    HARNESS_CHECK(button.window && !button.superview.hidden && button.enabled);
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
}

static void discTapAction(UIAlertController *sheet, NSString *text) {
    UILabel *label = labelTitled(sheet.view, text);
    HARNESS_CHECK(label.window);
    SGHarnessTap(label.window, [label convertPoint:CGPointMake(CGRectGetMidX(label.bounds), CGRectGetMidY(label.bounds)) toView:nil]);
}

static void discMenu(UIView *view, NSString *title) {
    [view layoutIfNeeded];
    UITableView *songs = (id)SGFirstView(view, ^BOOL(UIView *part) { return [part isKindOfClass:UITableView.class]; });
    UIButton *button = (id)SGFirstView(view, ^BOOL(UIView *part) {
        if (![part isKindOfClass:UIButton.class] || part.hidden || part.superview.hidden || [part isDescendantOfView:songs]) return NO;
        UIButton *candidate = (id)part;
        return candidate.enabled && candidate.showsMenuAsPrimaryAction && [[candidate.menu.children valueForKey:@"title"] containsObject:title];
    });
    HARNESS_CHECK(button.window);
    for (UIAction *action in button.menu.children) {
        if ([action.title isEqual:title]) {
            [button sendAction:action];
            return;
        }
    }
    HARNESS_FAIL(@"missing action %@", title);
}

static BOOL songRowFitted(SGRArtistDiscography *view, UITableView *songs, NSIndexPath *path) {
    [view layoutIfNeeded];
    [songs layoutIfNeeded];
    UITableViewCell *cell = [songs cellForRowAtIndexPath:path];
    return !songs.hidden && cell.window && CGRectContainsRect(songs.bounds, cell.frame) &&
        view.bounds.size.height == view.height && view.superview.bounds.size.height == view.height;
}

static void verifySearchBatches(SGRArtistDiscography *view, UITableView *songs, dispatch_block_t done) {
    extern NSURL *artistHarnessRoute;
    extern NSArray *artistHarnessQueue, *artistHarnessLiked;
    UIViewController *root = view.window.rootViewController;
    UISearchTextField *search = discSearch(view);
    discQuery(search, @"s");
    HARNESS_CHECK([songs numberOfRowsInSection:0] == 6);
    discMenu(view, @"Select songs");
    discPress(view, @"Select All");
    HARNESS_CHECK(labelTitled(view, @"Selected: 5"));
    discPress(view, @"Deselect All");
    [songs.delegate tableView:songs didSelectRowAtIndexPath:discPath(0)];
    [songs.delegate tableView:songs didSelectRowAtIndexPath:discPath(1)];
    HarnessWhen(@"selected songs fit the search host", ^BOOL {
        return songRowFitted(view, songs, discPath(1));
    }, ^{
        HARNESS_CHECK(labelTitled(view, @"Selected: 2"));
        HARNESS_CHECK([songs cellForRowAtIndexPath:discPath(1)].accessibilityTraits & UIAccessibilityTraitSelected);
        HARNESS_CHECK(!artistHarnessRoute);
        NSArray *pair = @[@"spotify:track:0000000000000000000001", @"spotify:track:0000000000000000000002"];
        discMenu(view, @"Add to Queue");
        HARNESS_CHECK([artistHarnessQueue isEqual:pair]);
        discMenu(view, @"Select songs");
        [songs.delegate tableView:songs didSelectRowAtIndexPath:discPath(0)];
        [songs.delegate tableView:songs didSelectRowAtIndexPath:discPath(1)];
        discMenu(view, @"Add to Playlist");
        HARNESS_CHECK([artistHarnessRoute.absoluteString isEqual:
            @"spotify:add-to-playlist?entities=spotify:track:0000000000000000000001,spotify:track:0000000000000000000002"]);
        discMenu(view, @"Select songs");
        discPress(view, @"Select All");
        discMenu(view, @"Add to Liked Songs");
        NSArray *expected = @[pair[0], pair[1], @"spotify:track:0000000000000000000003",
            @"spotify:track:0000000000000000000004", @"spotify:track:0000000000000000000005"];
        HARNESS_CHECK([[artistHarnessLiked valueForKey:@"absoluteString"] isEqual:expected]);
        HarnessWhen(@"liked songs closes selection and restores play", ^BOOL {
            return songRowFitted(view, songs, discPath(0)) && [songs cellForRowAtIndexPath:discPath(0)].accessoryView;
        }, ^{
            [songs.delegate tableView:songs didSelectRowAtIndexPath:discPath(0)];
            HARNESS_CHECK([artistHarnessRoute.absoluteString isEqual:pair[0]]);
            discMenu(view, @"Select songs");
            discPress(view, @"Select All");
            discQuery(search, @"");
            HARNESS_CHECK(songs.hidden);
            SGRArtistSetLocalAlbums(kHiddenArtist, @[localArchive], NO);
            discQuery(search, @"Dawn");
            discMenu(view, @"Select releases");
            discPress(view, @"Select All");
            HARNESS_CHECK(labelTitled(view, @"1 release selected"));
            discPress(view, @"Deselect All");
            HARNESS_CHECK(labelTitled(view, @"0 releases selected"));
            discPress(view, @"Select All");
            discPress(view, @"Hide selected");
            HarnessWhen(@"filtered release hide confirmation", ^BOOL {
                UIViewController *alert = root.presentedViewController;
                return !alert.isBeingPresented && labelTitled(alert.view, @"Hide selected").window;
            }, ^{
                discTapAction((id)root.presentedViewController, @"Hide selected");
                HarnessWhen(@"only the matched release hidden", ^BOOL {
                    return !root.presentedViewController && songs.hidden && view.height == view.bounds.size.height;
                }, ^{
                    HARNESS_CHECK(SGRArtistHiddenReleases()[kHiddenArtist].count == 1 && SGRArtistReleaseHidden(kHiddenArtist, kAlbumWonder));
                    SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumWonder, nil, nil, NO);
                    discQuery(search, @"");
                    HarnessWhen(@"cleared query restores shelves", ^BOOL {
                        return !view.subviews[3].hidden && view.height == view.bounds.size.height &&
                            [(UICollectionView *)view.subviews[3] numberOfItemsInSection:0] == 2;
                    }, done);
                });
            });
        });
    });
}

static void verifySearchSelection(SGRArtistDiscography *view, dispatch_block_t done) {
    extern NSURL *artistHarnessRoute;
    UITableView *songs = (id)SGFirstView(view, ^BOOL(UIView *part) { return [part isKindOfClass:UITableView.class]; });
    UISearchTextField *search = discSearch(view);
    [search resignFirstResponder];
    publishArchive(YES);
    SGRArtistSetLocalAlbums(kHiddenArtist, @[localArchive], YES);
    discQuery(search, @"guest");
    HARNESS_CHECK([songs numberOfRowsInSection:0] == 2);
    artistHarnessAlbum = nil;
    artistHarnessRoute = nil;
    discMenu(view, @"Select songs");
    [songs.delegate tableView:songs didSelectRowAtIndexPath:discPath(1)];
    HARNESS_CHECK(!artistHarnessAlbum && labelTitled(view, @"Selected: 0"));
    discPress(view, @"Select All");
    HARNESS_CHECK(labelTitled(view, @"Selected: 1"));
    HarnessWhen(@"mixed results fit the search host", ^BOOL {
        return songRowFitted(view, songs, discPath(1));
    }, ^{
        UITableViewCell *local = [songs cellForRowAtIndexPath:discPath(1)];
        HARNESS_CHECK(labelTitled(local, @"Rough Cut"));
        HARNESS_CHECK(local.accessibilityTraits & UIAccessibilityTraitNotEnabled);
        verifySearchBatches(view, songs, done);
    });
}

static void releasePreference(NSString *key, NSInteger value, dispatch_block_t check) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    id previous = [store objectForKey:key];
    SGSetInt(key, value);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRReleasePresentationDidChange object:nil];
    check();
    [store setObject:previous forKey:key];
    SGPrefsChanged();
    [NSNotificationCenter.defaultCenter postNotificationName:SGRReleasePresentationDidChange object:nil];
}

static void verifyVisibleSelection(SGRArtistDiscography *view) {
    discPress(view, @"Select");
    discPress(view, @"Select All");
    if (featuredFixture) {
        HARNESS_CHECK(labelTitled(view, @"3 releases selected"));
        releasePreference(SGRKeyArtistHideAppears, YES, ^{
            releasePreference(SGRKeyArtistHideAlbums, YES, ^{
                releasePreference(SGRKeyArtistHideSingles, YES, ^{
                    HARNESS_CHECK(labelTitled(view, @"3 releases selected"));
                    releasePreference(SGRKeyArtistHideLatest, YES, ^{
                        HARNESS_CHECK(labelTitled(view, @"0 releases selected"));
                    });
                });
            });
        });
    } else {
        HARNESS_CHECK(labelTitled(view, @"4 releases selected"));
        releasePreference(SGRKeyArtistHideSingles, YES, ^{
            HARNESS_CHECK(labelTitled(view, @"2 releases selected"));
            discPress(view, @"Deselect All");
            discPress(view, @"Select All");
            HARNESS_CHECK(labelTitled(view, @"2 releases selected"));
            releasePreference(SGRKeyArtistHideCompilations, YES, ^{
                HARNESS_CHECK(labelTitled(view, @"1 release selected"));
                releasePreference(SGRKeyArtistHideAlbums, YES, ^{
                    HARNESS_CHECK(labelTitled(view, @"0 releases selected"));
                });
            });
        });
    }
    discPress(view, @"Cancel");
}

static void verifyOverrides(SGRArtistDiscography *view, dispatch_block_t done) {
    UIViewController *root = view.window.rootViewController;
    UICollectionView *albums = (id)view.subviews[1], *singles = (id)view.subviews[3], *mix = (id)view.subviews[7];
    UISearchTextField *search = discSearch(view);
    CGFloat full = view.height;
    __block NSUInteger changes = 0;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGRArtistReleaseOverridesDidChange object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            HARNESS_CHECK(NSThread.isMainThread && [note.object isEqual:kHiddenArtist]);
            changes++;
        }];
    SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, @" 2020-02-29 ", @"mixtape");
    SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, @"2020-02-29", @"mixtape");
    SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, @"2023-02-29", @"album");
    SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, nil, @"other");
    HARNESS_CHECK(changes == 1);
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    HarnessWhen(@"fourth shelf expands host", ^BOOL {
        return view.height > full && view.bounds.size.height == view.height && !mix.hidden;
    }, ^{
        [mix layoutIfNeeded];
        HARNESS_CHECK([view.subviews[6].accessibilityLabel isEqual:@"Mixtapes"]);
        HARNESS_CHECK([[mix cellForItemAtIndexPath:discPath(0)].accessibilityValue isEqual:@"2020-02-29 · Mixtape"]);
        releasePreference(SGRKeyReleaseDetails, SGRReleaseType, ^{
            [mix layoutIfNeeded];
            HARNESS_CHECK([[mix cellForItemAtIndexPath:discPath(0)].accessibilityValue isEqual:@"Mixtape"]);
            discQuery(search, @"wonder 2020-02-29 mixtape");
            HARNESS_CHECK(!mix.hidden && singles.hidden);
        });
        discQuery(search, @"wonder 2020-02-29 mixtape");
        HARNESS_CHECK(!mix.hidden && singles.hidden);
        SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, @"2019", @"ep");
        HARNESS_CHECK(mix.hidden && singles.hidden);
        discQuery(search, @"wonder ep 2019");
        HARNESS_CHECK(!singles.hidden);
        SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, @"2019", @"single");
        HARNESS_CHECK(singles.hidden);
        discQuery(search, @"wonder single");
        HARNESS_CHECK(!singles.hidden);
        SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, nil, @"compilation");
        discQuery(search, @"wonder compilation");
        HARNESS_CHECK(!view.subviews[5].hidden && singles.hidden);
        SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, nil, @"album");
        discQuery(search, @"");
        SGRArtistSetReleaseOrder(kHiddenArtist, @[kAlbumWonder, kAlbumWonder]);
        HARNESS_CHECK([SGRArtistReleaseOverrides(kHiddenArtist)[@"order"] isEqual:@[kAlbumWonder]]);
        HarnessWhen(@"pinned album first", ^BOOL {
            [albums layoutIfNeeded];
            return view.bounds.size.height == full && [[albums cellForItemAtIndexPath:discPath(0)].accessibilityLabel isEqual:@"Wonder"];
        }, ^{
            UICollectionViewCell *held = [albums cellForItemAtIndexPath:discPath(0)];
            holdRow(held, @"edit release offered", ^BOOL {
                UIViewController *sheet = root.presentedViewController;
                return !sheet.isBeingPresented && labelTitled(sheet.view, @"Edit release").window;
            }, ^{
                [held prepareForReuse];
                discTapAction((id)root.presentedViewController, @"Edit release");
                HarnessWhen(@"release editor", ^BOOL {
                    UIViewController *sheet = root.presentedViewController;
                    return !sheet.isBeingPresented && labelTitled(sheet.view, @"Move later").window;
                }, ^{
                    UIView *sheet = root.presentedViewController.view;
                    HARNESS_CHECK([root.presentedViewController.title isEqual:@"Wonder"]);
                    [albums reloadData];
                    HARNESS_CHECK(labelTitled(sheet, @"Release date") && labelTitled(sheet, @"Release type") &&
                                  labelTitled(sheet, @"Reset release details") && labelTitled(sheet, @"Reset artist’s release order"));
                    discTapAction((id)root.presentedViewController, @"Move later");
                    HarnessWhen(@"order reflected in cards", ^BOOL {
                        [albums layoutIfNeeded];
                        return !root.presentedViewController && [[albums cellForItemAtIndexPath:discPath(0)].accessibilityLabel isEqual:@"Shawn"];
                    }, ^{
                        SGRArtistSetReleaseOrder(kHiddenArtist, nil);
                        HARNESS_CHECK([albums numberOfItemsInSection:0] == 2 && !SGRArtistReleaseOverrides(kHiddenArtist)[@"order"]);
                        SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, nil, nil);
                        HARNESS_CHECK(![NSUserDefaults.standardUserDefaults objectForKey:SGRKeyArtistReleaseOverrides]);
                        SGRArtistSetRelease(kHiddenArtist, kAlbumShawn, @"1999", @"mixtape");
                        discQuery(search, @"shawn album 2024");
                        HARNESS_CHECK(albums.hidden);
                        SGRArtistResetReleases(kHiddenArtist);
                        HARNESS_CHECK(!albums.hidden && mix.hidden);
                        discQuery(search, @"");
                        HarnessWhen(@"original shelves restored", ^BOOL {
                            [albums layoutIfNeeded];
                            return view.bounds.size.height == full && [[albums cellForItemAtIndexPath:discPath(0)].accessibilityValue isEqual:@"2024"];
                        }, done);
                    });
                });
            });
        });
    });
}

static void verifyDiscSelection(SGRArtistDiscography *view, dispatch_block_t done) {
    UIViewController *root = view.window.rootViewController;
    UICollectionView *albums = (id)view.subviews[1], *singles = (id)view.subviews[3];
    [albums layoutIfNeeded];
    UICollectionViewCell *card = [albums cellForItemAtIndexPath:discPath(0)];
    CGFloat full = view.height;
    holdRow(card, @"discography release sheet", ^BOOL {
        UIViewController *sheet = root.presentedViewController;
        return sheet.view.window && !sheet.isBeingPresented && labelTitled(sheet.view, @"Select").window;
    }, ^{
        UIAlertController *sheet = (id)root.presentedViewController;
        HARNESS_CHECK([sheet.actions.firstObject.title isEqual:@"Hide release"] && sheet.actions.firstObject.style == UIAlertActionStyleDestructive);
        [card prepareForReuse];
        discTapAction(sheet, @"Select");
        HarnessWhen(@"held card selected and host expanded", ^BOOL {
            return !root.presentedViewController && view.height > full && view.bounds.size.height == view.height;
        }, ^{
            HARNESS_CHECK(labelTitled(view, @"1 release selected"));
            [albums reloadData];
            [albums layoutIfNeeded];
            UICollectionViewCell *selected = [albums cellForItemAtIndexPath:discPath(0)];
            HARNESS_CHECK(!holdEngages(selected) && (selected.accessibilityTraits & UIAccessibilityTraitSelected));
            [singles.delegate collectionView:singles didSelectItemAtIndexPath:discPath(0)];
            HARNESS_CHECK(labelTitled(view, @"2 releases selected"));
            [singles.delegate collectionView:singles didSelectItemAtIndexPath:discPath(0)];
            HARNESS_CHECK(labelTitled(view, @"1 release selected"));
            discQuery(discSearch(view), @"ep");
            HARNESS_CHECK(albums.hidden && !singles.hidden && [singles numberOfItemsInSection:0] == 2);
            discPress(view, @"Select All");
            HARNESS_CHECK(labelTitled(view, @"2 releases selected"));
            discPress(view, @"Deselect All");
            HARNESS_CHECK(labelTitled(view, @"0 releases selected"));
            discQuery(discSearch(view), @"wonder");
            discPress(view, @"Select All");
            discQuery(discSearch(view), @"");
            HARNESS_CHECK(labelTitled(view, @"1 release selected"));
            publishArchive(YES);
            SGRArtistSetLocalAlbums(kHiddenArtist, @[localArchive], YES);
            discQuery(discSearch(view), @"Archives");
            discPress(view, @"Select All");
            discQuery(discSearch(view), @"");
            HARNESS_CHECK(labelTitled(view, @"1 release selected"));
            [albums.delegate collectionView:albums didSelectItemAtIndexPath:discPath(0)];
            [singles.delegate collectionView:singles didSelectItemAtIndexPath:discPath(0)];
            discPress(view, @"Hide selected");
            HarnessWhen(@"confirm selected releases", ^BOOL {
                UIViewController *alert = root.presentedViewController;
                return alert.view.window && !alert.isBeingPresented;
            }, ^{
                UIAlertController *alert = (id)root.presentedViewController;
                HARNESS_CHECK(!SGRArtistHiddenReleases().count && [alert.title isEqual:@"3 releases selected"]);
                UIAlertAction *hide = alert.actions.lastObject;
                HARNESS_CHECK(hide.style == UIAlertActionStyleDestructive && [hide.title isEqual:@"Hide selected"]);
                __block NSUInteger changes = 0;
                id observer = observeDiscChanges(^{ changes++; });
                discTapAction(alert, @"Hide selected");
                HarnessWhen(@"batch hidden and selection ended", ^BOOL {
                    return !root.presentedViewController && changes && albums.hidden && view.bounds.size.height == view.height;
                }, ^{
                    [NSNotificationCenter.defaultCenter removeObserver:observer];
                    HARNESS_CHECK(!SGRArtistReleaseOverrides(kHiddenArtist)[@"local"]);
                    HARNESS_CHECK(changes == 1 && SGRArtistHiddenReleases()[kHiddenArtist].count == 2 &&
                        SGRArtistReleaseHidden(kHiddenArtist, kAlbumShawn) && SGRArtistReleaseHidden(kHiddenArtist, kAlbumWonder));
                    HARNESS_CHECK(holdEngages([singles cellForItemAtIndexPath:discPath(0)]));
                    done();
                });
            });
        });
    });
}

static void verifyScrolledSelection(SGRArtistDiscography *view, UICollectionView *albums) {
    NSIndexPath *first = discPath(0);
    NSIndexPath *last = discPath([albums numberOfItemsInSection:0] - 1);
    void (^scroll)(NSIndexPath *) = ^(NSIndexPath *path) {
        [albums scrollToItemAtIndexPath:path atScrollPosition:UICollectionViewScrollPositionCenteredHorizontally animated:NO];
        [albums layoutIfNeeded];
        HARNESS_CHECK([albums.indexPathsForVisibleItems containsObject:path]);
    };
    scroll(last);
    HARNESS_CHECK(![albums.indexPathsForVisibleItems containsObject:first]);
    discPress(view, @"Select");
    discPress(view, @"Select All");
    scroll(first);
    UICollectionViewCell *card = [albums cellForItemAtIndexPath:first];
    HARNESS_CHECK((card.accessibilityTraits & UIAccessibilityTraitSelected) && !holdEngages(card));
    discPress(view, @"Deselect All");
    scroll(last);
    HARNESS_CHECK(!([albums cellForItemAtIndexPath:last].accessibilityTraits & UIAccessibilityTraitSelected));
    discPress(view, @"Select All");
    scroll(first);
    discPress(view, @"Cancel");
    scroll(last);
    card = [albums cellForItemAtIndexPath:last];
    HARNESS_CHECK(!(card.accessibilityTraits & UIAccessibilityTraitSelected) && holdEngages(card));
    scroll(first);
}

static void detachDuringHydration(UICollectionView *list) {
    dispatch_block_t detachedReply = suspendedDetails;
    suspendedDetails = nil;
    UIView *page = SGRArtistPageOf(list);
    UIView *parent = page.superview;
    NSUInteger position = [parent.subviews indexOfObject:page];
    HARNESS_CHECK(batchActive && page.window);
    NSUInteger before = artistRequests;
    [page removeFromSuperview];
    HARNESS_CHECK(!list.window && !batchActive);
    detachedReply();
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(!batchActive && !albumRequests.count && artistRequests == before);
        [parent insertSubview:page atIndex:position];
    });
}

static void verifyNativeLatest(UICollectionView *music, SGRArtistDiscography *view, dispatch_block_t done);

static void verifyProlific(UICollectionView *list, SGRListSource *source, UIView *header, UIView *more,
                           SGRArtistDiscography *(^shelves)(void)) {
    prolific = YES;
    suspendNext = YES;
    albumRequests = [NSMutableArray array];
    NSArray *rows = hiddenReleasesMusicList();
    source.items = @[@[@"Fixture.Waiting", @36], @[@"Fixture.Latest", @112, @"Wonder", kWonderEdition],
                     rows[1], rows[2], rows[4], @[@"Fixture.Waiting", @40], @[@"Fixture.Unrelated", @48]];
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
        HARNESS_CHECK(fourth.contentView.hidden && fourth.accessibilityElementsHidden);
        UICollectionViewCell *footer = [list cellForItemAtIndexPath:discPath(5)];
        footer.contentView.subviews.firstObject.accessibilityIdentifier = @"Components.UI.NavigationButtonHome";
        fitFixture(list, 5);
        HARNESS_CHECK(footer.contentView.hidden && footer.accessibilityElementsHidden);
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
                suspendNext = YES;
                more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-7n2wHs1TKAczGzO7Dd2rGr";
                [header setNeedsLayout];
                HarnessWhen(@"artist returned with pending details", ^BOOL { return suspendedDetails != nil; }, ^{
                    detachDuringHydration(list);
                });
            });
        });
    });
    HarnessWhen(@"prolific artist mounted below latest", ^BOOL {
        SGRArtistDiscography *view = shelves();
        return view.height > 0 && view.bounds.size.height == view.height && failedOptional;
    }, ^{
        SGRArtistDiscography *view = shelves();
        HARNESS_CHECK(splitOversize && albumRequests.count == 6 && trackRequests == 3 && searchAlbums == 2);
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
        checkDiscFit(view, YES);
        HARNESS_CHECK(SGFirstView(latest, ^BOOL(UIView *part) { return [part isKindOfClass:UIVisualEffectView.class]; }));
        HARNESS_CHECK([list layoutAttributesForItemAtIndexPath:discPath(6)].size.height == 48);
        for (NSUInteger i = 0; i < 3; i++) {
            UICollectionView *rail = (id)view.subviews[i * 2 + 1];
            [rail layoutIfNeeded];
            HARNESS_CHECK([rail numberOfItemsInSection:0] <= 12 && holdEngages([rail cellForItemAtIndexPath:discPath(0)]));
        }
        UICollectionView *albums = (id)view.subviews[1];
        UICollectionViewCell *visible = [albums cellForItemAtIndexPath:discPath(0)];
        publishArchive(YES);
        HARNESS_CHECK(visible && [albums cellForItemAtIndexPath:discPath(0)] == visible);
        verifyNativeLatest(list, view, ^{
        verifyScrolledSelection(view, albums);
        albums.contentOffset = CGPointMake(100, 0);
        discQuery(discSearch(view), @"Shawn");
        [albums layoutIfNeeded];
        discQuery(discSearch(view), @"");
        [albums layoutIfNeeded];
        HARNESS_CHECK(albums.contentOffset.x == 100);
        [(UIButton *)view.subviews.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(nativeOpened);
        SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumShawn, @"Shawn", @"Shawn Mendes", YES);
        HarnessWhen(@"hidden host album keeps the other shelves", ^BOOL {
            UICollectionView *rail = (id)shelves().subviews[1];
            [rail layoutIfNeeded];
            UICollectionViewCell *card = [rail cellForItemAtIndexPath:discPath(0)];
            return card && ![card.accessibilityLabel isEqual:@"Shawn"] && shelves().superview == host;
        }, ^{
            discQuery(discSearch(shelves()), @"2026");
            HarnessWhen(@"appearance beyond the first shelf searchable before track credits", ^BOOL {
                SGRArtistDiscography *current = shelves();
                [current layoutIfNeeded];
                UICollectionView *results = (id)current.subviews[1];
                [results layoutIfNeeded];
                return suspendedSearch && !results.hidden && [[results cellForItemAtIndexPath:discPath(0)].accessibilityLabel isEqual:@"Paradise"];
            }, ^{
                HARNESS_CHECK(searchAlbums == 32 && trackRequests == 4);
                UIView *title = [list cellForItemAtIndexPath:discPath(0)].contentView.subviews.firstObject;
                title.accessibilityIdentifier = @"Fixture.Waiting";
                fitFixture(list, 0);
            });
            HarnessWhen(@"native heading and slots restored", ^BOOL {
                return !shelves() && [list layoutAttributesForItemAtIndexPath:discPath(0)].size.height == 36 &&
                    [list layoutAttributesForItemAtIndexPath:discPath(3)].size.height == 64;
            }, ^{
                HARNESS_CHECK(searchCancellations == 1 && suspendedSearch);
                suspendedSearch();
                suspendedSearch = nil;
                HARNESS_CHECK([list layoutAttributesForItemAtIndexPath:discPath(2)].size.height == 0);
                SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumShawn, nil, nil, NO);
                HarnessWhen(@"unhidden host restored to ordinary height", ^BOOL {
                    [list layoutIfNeeded];
                    UICollectionViewCell *row = [list cellForItemAtIndexPath:discPath(2)];
                    return row.bounds.size.height == 64 && !row.contentView.hidden && holdEngages(row);
                }, ^{
                    HARNESS_CHECK(trackRequests == 4 && !shelves());
                    [NSURLProtocol unregisterClass:DiscCoverProtocol.class];
                    NSLog(@"[harness] PASS artist discography: late identity/heading, latest coexistence, detached cancellation and recovery, bounded hydration, size split, native fallback, large covers, RTL, navigation, holds and reuse");
                    exit(0);
                });
            });
        });
        });
    });
}

static void openReleaseEditor(UICollectionViewCell *cell, void (^opened)(UIAlertController *)) {
    UIViewController *root = cell.window.rootViewController;
    holdRow(cell, @"release hold", ^BOOL {
        UIViewController *sheet = root.presentedViewController;
        return !sheet.isBeingPresented && labelTitled(sheet.view, @"Edit release").window;
    }, ^{
        discTapAction((id)root.presentedViewController, @"Edit release");
        HarnessWhen(@"release editor", ^BOOL {
            UIViewController *sheet = root.presentedViewController;
            return !sheet.isBeingPresented && labelTitled(sheet.view, @"Release date").window;
        }, ^{
            opened((id)root.presentedViewController);
        });
    });
}

static void releaseAction(UICollectionViewCell *cell, NSString *action, NSString *alsoOffered, dispatch_block_t done) {
    UIViewController *root = cell.window.rootViewController;
    openReleaseEditor(cell, ^(UIAlertController *sheet) {
        if (alsoOffered) HARNESS_CHECK(labelTitled(sheet.view, alsoOffered).window);
        discTapAction(sheet, action);
        HarnessWhen(@"release editor dismissed", ^BOOL { return !root.presentedViewController; }, done);
    });
}

static void editWonderDate(UICollectionViewCell *cell, BOOL moves, dispatch_block_t done) {
    UIViewController *root = cell.window.rootViewController;
    openReleaseEditor(cell, ^(UIAlertController *sheet) {
        NSArray *titles = [sheet.actions valueForKey:@"title"];
        HARNESS_CHECK([titles containsObject:@"Release type"]);
        if (!moves) HARNESS_CHECK(![titles containsObject:@"Move earlier"] && ![titles containsObject:@"Move later"]);
        discTapAction(sheet, @"Release date");
        HarnessWhen(@"date input", ^BOOL {
            UIAlertController *alert = (id)root.presentedViewController;
            return !alert.isBeingPresented && alert.textFields.firstObject.window;
        }, ^{
            UIAlertController *alert = (id)root.presentedViewController;
            UITextField *input = alert.textFields.firstObject;
            input.text = @"2004";
            [input sendActionsForControlEvents:UIControlEventEditingChanged];
            discTapAction(alert, @"Save");
            HarnessWhen(@"Wonder date saved", ^BOOL {
                return !root.presentedViewController && [SGRArtistReleaseOverrides(kHiddenArtist)[@"releases"][kAlbumWonder][@"date"] isEqual:@"2004"];
            }, done);
        });
    });
}

static void verifyNativeEditor(UICollectionViewCell *wonder, dispatch_block_t done) {
    SGRArtistSetReleaseOrder(kHiddenArtist, @[kAlbumShawn, kAlbumWonder]);
    editWonderDate(wonder, NO, ^{
        releaseAction(wonder, @"Reset release details", nil, ^{
            HARNESS_CHECK(!SGRArtistReleaseOverrides(kHiddenArtist)[@"releases"]);
            releaseAction(wonder, @"Reset artist’s release order", nil, ^{
                HARNESS_CHECK(!SGRArtistReleaseOverrides(kHiddenArtist));
                done();
            });
        });
    });
}

static void verifyNativeLatest(UICollectionView *music, SGRArtistDiscography *view, dispatch_block_t done) {
    HARNESS_CHECK(!view.includesFeatured);
    NSIndexPath *path = discPath(1);
    UICollectionViewCell *latest = [music cellForItemAtIndexPath:path];
    UIViewController *root = latest.window.rootViewController;
    SGRArtistSetRelease(kHiddenArtist, kWonderEdition, nil, @"mixtape");
    HarnessWhen(@"edition override moves Latest to Mixtapes", ^BOOL {
        UICollectionView *mix = (id)view.subviews[7];
        [mix layoutIfNeeded];
        return labelTitled(latest, @"Mixtape • 2020").window &&
            [[mix cellForItemAtIndexPath:discPath(0)].accessibilityLabel isEqual:@"Wonder"];
    }, ^{
        SGRArtistSetRelease(kHiddenArtist, kWonderEdition, nil, nil);
        editWonderDate(latest, YES, ^{
        HarnessWhen(@"Latest reflects the saved Wonder date", ^BOOL {
            return labelTitled(latest, @"Single • 2004").window != nil;
        }, ^{
        openReleaseEditor(latest, ^(UIAlertController *sheet) {
            discTapAction(sheet, @"Release type");
            HarnessWhen(@"choose album", ^BOOL {
                UIViewController *types = root.presentedViewController;
                return !types.isBeingPresented && labelTitled(types.view, @"Album").window;
            }, ^{
                discTapAction((id)root.presentedViewController, @"Album");
                HarnessWhen(@"Wonder type saved", ^BOOL {
                    return !root.presentedViewController && labelTitled(latest, @"Album • 2004").window;
                }, ^{
                    SGRArtistSetReleaseOrder(kHiddenArtist, @[kAlbumShawn, kAlbumWonder]);
                    releaseAction(latest, @"Move earlier", @"Move later", ^{
                        HARNESS_CHECK([[SGRArtistReleaseOverrides(kHiddenArtist)[@"order"] firstObject] isEqual:kAlbumWonder]);
                        UICollectionView *albums = (id)view.subviews[1];
                        [albums layoutIfNeeded];
                        UICollectionViewCell *first = [albums cellForItemAtIndexPath:discPath(0)];
                        HARNESS_CHECK([first.accessibilityLabel isEqual:@"Wonder"] && [first.accessibilityValue isEqual:@"2004 · Album"]);
                        SGRArtistResetReleases(kHiddenArtist);
                        HarnessWhen(@"album shelf restored after native edits", ^BOOL {
                            [albums layoutIfNeeded];
                            return labelTitled(latest, @"Single • 2020").window &&
                                [[albums cellForItemAtIndexPath:discPath(0)].accessibilityLabel isEqual:@"Shawn"];
                        }, ^{
                            SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumWonder, @"Wonder", @"Shawn Mendes", YES);
                            HarnessWhen(@"hiding the projected edition also hides Latest", ^BOOL {
                                return [music layoutAttributesForItemAtIndexPath:path].size.height == 0;
                            }, ^{
                                SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumWonder, nil, nil, NO);
                                HarnessWhen(@"Latest returns after showing its edition", ^BOOL {
                                    return [music layoutAttributesForItemAtIndexPath:path].size.height == 112;
                                }, done);
                            });
                        });
                    });
                });
            });
        });
        });
        });
    });
}

static void verifyFilteredMoves(SGRArtistDiscography *view, dispatch_block_t done) {
    HARNESS_CHECK(!view.includesFeatured);
    CGFloat originalHeight = view.height;
    UICollectionView *albums = (id)view.subviews[1];
    UISearchTextField *search = discSearch(view);
    SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, @"2007", @"album");
    SGRArtistSetRelease(kHiddenArtist, kAlbumHandwritten, nil, @"album");
    SGRArtistSetRelease(kHiddenArtist, @"spotify:album:0000000000000000000001", @"2007", @"album");
    UICollectionViewCell *(^scrollTo)(NSInteger) = ^UICollectionViewCell *(NSInteger index) {
        NSIndexPath *path = discPath(index);
        [albums layoutIfNeeded];
        [albums scrollToItemAtIndexPath:path atScrollPosition:UICollectionViewScrollPositionCenteredHorizontally animated:NO];
        [albums layoutIfNeeded];
        return [albums cellForItemAtIndexPath:path];
    };
    BOOL (^wonderFirst)(NSInteger) = ^BOOL(NSInteger count) {
        if (view.height != view.bounds.size.height || [albums numberOfItemsInSection:0] != count) return NO;
        UICollectionViewCell *first = scrollTo(0);
        return [first.accessibilityLabel isEqual:@"Wonder"] && CGRectContainsRect(albums.bounds, first.frame);
    };
    discQuery(search, @"2007");
    HarnessWhen(@"two nonadjacent albums match", ^BOOL { return wonderFirst(2); }, ^{
        releaseAction([albums cellForItemAtIndexPath:discPath(0)], @"Move later", nil, ^{
            discQuery(search, @"");
            NSArray *expected = @[@"Shawn", @"Handwritten", @"Wonder", @"Single"];
            [albums layoutIfNeeded];
            HARNESS_CHECK([albums numberOfItemsInSection:0] == expected.count);
            for (NSUInteger i = 0; i < expected.count; i++)
                HARNESS_CHECK([scrollTo(i).accessibilityLabel isEqual:expected[i]]);
            scrollTo(0);
            discQuery(search, @"Wonder");
            HarnessWhen(@"single album match retains both move actions", ^BOOL { return wonderFirst(1); }, ^{
                releaseAction([albums cellForItemAtIndexPath:discPath(0)], @"Move earlier", @"Move later", ^{
                    discQuery(search, @"");
                    SGRArtistResetReleases(kHiddenArtist);
                    HarnessWhen(@"restore categories after filtered moves", ^BOOL {
                        [albums layoutIfNeeded];
                        return view.bounds.size.height == originalHeight &&
                            [[albums cellForItemAtIndexPath:discPath(0)].accessibilityLabel isEqual:@"Shawn"];
                    }, ^{
                        NSLog(@"[harness] PASS filtered move: Shawn, Handwritten, Wonder, Single; single match offers both directions");
                        done();
                    });
                });
            });
        });
    });
}

static UIButton *localLinkButton(SGRArtistDiscography *view) {
    return (id)SGFirstView(view, ^BOOL(UIView *part) {
        return [part isKindOfClass:UIButton.class] && [part.accessibilityLabel isEqual:@"Link local albums"];
    });
}

static CGRect checkReleaseEdges(SGRArtistDiscography *view) {
    [view layoutIfNeeded];
    UIButton *link = localLinkButton(view);
    UIView *bar = link.superview;
    UIButton *mode = (id)SGFirstView(bar, ^BOOL(UIView *part) {
        if (![part isKindOfClass:UIButton.class]) return NO;
        NSString *title = ((UIButton *)part).currentTitle;
        return [title isEqual:@"Select"] || [title isEqual:@"Cancel"];
    });
    BOOL rtl = view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    HARNESS_CHECK(mode.window && mode.bounds.size.width > 0 && link.bounds.size.width > 0);
    HARNESS_CHECK(fabs(rtl ? bar.bounds.size.width - CGRectGetMaxX(link.frame) : CGRectGetMinX(link.frame)) < 1);
    HARNESS_CHECK(!CGRectIntersectsRect(link.frame, mode.frame));
    CGRect title = [mode.titleLabel convertRect:mode.titleLabel.bounds toView:bar];
    HARNESS_CHECK(title.size.width > 0 && fabs(rtl ? CGRectGetMinX(title) : bar.bounds.size.width - CGRectGetMaxX(title)) < 1);
    HARNESS_CHECK(fabs(rtl ? CGRectGetMinX(mode.frame) : bar.bounds.size.width - CGRectGetMaxX(mode.frame)) < 1);
    return mode.frame;
}

static void verifyReleaseControls(SGRArtistDiscography *view, UICollectionView *native, UIViewController *page) {
    UIButton *link = localLinkButton(view);
    UIView *bar = link.superview;
    UIButton *eye = (id)SGFirstView(bar, ^BOOL(UIView *part) {
        return [part.accessibilityLabel isEqual:@"Hidden releases"];
    });
    HARNESS_CHECK(eye && eye.hidden);
    UISemanticContentAttribute original = native.semanticContentAttribute;
    CGRect frame = native.frame;
    void (^fit)(CGRect) = ^(CGRect target) {
        native.frame = target;
        [SGRArtistDiscography insetsChanged:native controller:page];
        [view setNeedsLayout];
        [view layoutIfNeeded];
    };
    view.traitOverrides.displayScale = 3;
    UIButtonConfiguration *originalConfig = link.configuration;
    for (NSUInteger rtl = 0; rtl < 2; rtl++) {
        native.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        for (NSNumber *width in @[@428, @320, @240]) {
            fit(CGRectMake(frame.origin.x, frame.origin.y, 0, native.adjustedContentInset.top));
            HARNESS_CHECK(view.bounds.size.width == 0 && bar.bounds.size.width == 0);
            for (UIView *button in bar.subviews)
                HARNESS_CHECK(button.frame.origin.x == 0 && button.bounds.size.width == 0);
            UIButtonConfiguration *config = [originalConfig copy];
            if (width.integerValue == 240)
                config.attributedTitle = [[NSAttributedString alloc] initWithString:@"Lokal gespeicherte Alben verknüpfen"
                    attributes:[originalConfig.attributedTitle attributesAtIndex:0 effectiveRange:NULL]];
            link.configuration = config;
            view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
            fit(CGRectMake(frame.origin.x, frame.origin.y, width.doubleValue, frame.size.height));
            HARNESS_CHECK(view.bounds.size.width == width.doubleValue && view.semanticContentAttribute == native.semanticContentAttribute);
            CGRect select = checkReleaseEdges(view);
            CGFloat expanded = link.bounds.size.width;
            SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumHandwritten, @"Handwritten", nil, YES);
            view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraLarge;
            for (NSString *action in @[@"Select", @"Cancel"]) {
                HARNESS_CHECK(CGRectEqualToRect(checkReleaseEdges(view), select));
                HARNESS_CHECK(!eye.hidden && eye.bounds.size.width == 48);
                HARNESS_CHECK(!CGRectIntersectsRect(link.frame, eye.frame) && !CGRectIntersectsRect(eye.frame, select));
                HARNESS_CHECK(fabs((rtl ? CGRectGetMinX(eye.frame) - CGRectGetMaxX(select) :
                    CGRectGetMinX(select) - CGRectGetMaxX(eye.frame)) - 8) < 1);
                HARNESS_CHECK(CGRectContainsRect(link.bounds, link.titleLabel.frame) && link.titleLabel.bounds.size.width > 0);
                HARNESS_CHECK(rtl ? CGRectGetMinX(link.imageView.frame) > CGRectGetMaxX(link.titleLabel.frame) :
                    CGRectGetMaxX(link.imageView.frame) < CGRectGetMinX(link.titleLabel.frame));
                CGRect visibleEye = eye.frame;
                [view setNeedsLayout];
                HARNESS_CHECK(CGRectEqualToRect(checkReleaseEdges(view), select) && CGRectEqualToRect(eye.frame, visibleEye));
                discPress(view, action);
            }
            SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumHandwritten, nil, nil, NO);
            HARNESS_CHECK(CGRectEqualToRect(checkReleaseEdges(view), select));
            HARNESS_CHECK(eye.hidden && link.bounds.size.width == expanded);
            HARNESS_CHECK(expanded == bar.bounds.size.width - select.size.width - 8);
        }
    }
    link.configuration = originalConfig;
    [view.traitOverrides removeTrait:[UITraitDisplayScale class]];
    [view.traitOverrides removeTrait:[UITraitPreferredContentSizeCategory class]];
    native.semanticContentAttribute = original;
    fit(frame);
}

static void verifyReleaseRows(SGRArtistDiscography *view, UICollectionView *list) {
    void (^row)(CGFloat, CGFloat) = ^(CGFloat height, CGFloat side) {
        [view layoutIfNeeded];
        SGRReleaseCard *card = (id)fullRelease(list, 0, 0);
        [card layoutIfNeeded];
        HARNESS_CHECK(card.bounds.size.height == height && CGSizeEqualToSize(card.art.bounds.size, CGSizeMake(side, side)));
    };
    row(104, 88);
    discPress(view, @"Select");
    row(72, 56);
    [list.delegate collectionView:list didSelectItemAtIndexPath:discPath(0)];
    releasePreference(SGRKeyReleaseLayout, SGRReleaseStandard, ^{
        row(104, 88);
        HARNESS_CHECK(fullRelease(list, 0, 0).accessibilityTraits & UIAccessibilityTraitSelected);
        discPress(view, @"Cancel");
        row(104, 88);
    });
    releasePreference(SGRKeyReleaseLayout, SGRReleaseCompact, ^{
        row(72, 56);
        discPress(view, @"Select");
        row(72, 56);
        discPress(view, @"Cancel");
        row(72, 56);
    });
    discPress(view, @"Select");
    discPress(view, @"Cancel");
    row(104, 88);
}

static void verifyFullLocal(SGRArtistDiscography *view, UICollectionView *list, dispatch_block_t done) {
    UIViewController *root = view.window.rootViewController;
    publishArchive(YES);
    [localLinkButton(view) sendActionsForControlEvents:UIControlEventTouchUpInside];
    HarnessWhen(@"Show all local album picker", ^BOOL {
        UIViewController *nav = root.presentedViewController;
        return !nav.isBeingPresented && labelTitled(nav.view, @"Archives").window;
    }, ^{
        UITableViewController *picker = (id)((UINavigationController *)root.presentedViewController).topViewController;
        [picker.tableView.delegate tableView:picker.tableView didSelectRowAtIndexPath:discPath(0)];
        [root dismissViewControllerAnimated:NO completion:^{
            HARNESS_CHECK([fullRelease(list, 0, 1).accessibilityLabel isEqual:@"Archives"]);
            releasePreference(SGRKeyReleaseDetails, SGRReleaseType, ^{
                HARNESS_CHECK([fullRelease(list, 0, 1).accessibilityValue isEqual:@"Album · Local files"]);
            });
            SGRArtistSetRelease(kHiddenArtist, localArchive, @"2029", @"mixtape");
            UICollectionViewCell *album = fullRelease(list, 3, 0);
            HARNESS_CHECK([album.accessibilityLabel isEqual:@"Archives"] && [album.accessibilityValue isEqual:@"2029 · Mixtape · Local files"]);
            [list.delegate collectionView:list didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:3]];
            HARNESS_CHECK(([artistHarnessAlbum isEqual:@[@"archives", @"solo"]]));
            holdRow(album, @"Show all local editor", ^BOOL {
                UIViewController *editor = root.presentedViewController;
                return !editor.isBeingPresented && labelTitled(editor.view, @"Unlink album").window;
            }, ^{
                UIViewController *editor = root.presentedViewController;
                HARNESS_CHECK(labelTitled(editor.view, @"Release type") && labelTitled(editor.view, @"Move later"));
                discTapAction((id)editor, @"Unlink album");
                HarnessWhen(@"Show all local unlink", ^BOOL {
                    return !root.presentedViewController && [list numberOfItemsInSection:3] == 1 &&
                        [fullRelease(list, 3, 0).accessibilityLabel isEqual:@"Wonder"];
                }, done);
            });
        }];
    });
}

static void verifyFullEditor(SGRArtistDiscography *view, UICollectionView *list, dispatch_block_t done) {
    extern NSURL *artistHarnessRoute;
    HARNESS_CHECK([list numberOfItemsInSection:3] == 14);
    verifyReleaseRows(view, list);
    releasePreference(SGRKeyReleaseDetails, SGRReleaseType, ^{
        HARNESS_CHECK([fullRelease(list, 0, 0).accessibilityValue isEqual:@"Album"]);
        HARNESS_CHECK([fullRelease(list, 1, 0).accessibilityValue isEqual:@"Single"]);
        HARNESS_CHECK([fullRelease(list, 2, 0).accessibilityValue isEqual:@"EP"]);
        HARNESS_CHECK([fullRelease(list, 3, 0).accessibilityValue isEqual:@"Compilation"]);
    });
    releasePreference(SGRKeyReleaseDetails, SGRReleaseDateAndType, ^{
        HARNESS_CHECK([fullRelease(list, 2, 0).accessibilityValue isEqual:@"2020 · EP"]);
    });
    HARNESS_CHECK([fullRelease(list, 2, 0).accessibilityLabel isEqual:@"Wonder"] && labelTitled(list, @"EPs"));
    SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, nil, @"single");
    HARNESS_CHECK([list numberOfItemsInSection:1] == 2 && [fullRelease(list, 1, 0).accessibilityLabel isEqual:@"Wonder"]);
    NSDateFormatter *calendar = [NSDateFormatter new];
    calendar.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    calendar.dateFormat = @"yyyy-MM-dd";
    NSString *tomorrow = [calendar stringFromDate:[calendar.calendar dateByAddingUnit:NSCalendarUnitDay value:1 toDate:NSDate.date options:0]];
    SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, tomorrow, @"album");
    releasePreference(SGRKeyAlbumCountdown, NO, ^{
        HARNESS_CHECK([fullRelease(list, 0, 0).accessibilityValue isEqual:[tomorrow stringByAppendingString:@" · Album"]]);
    });
    UICollectionViewCell *first = fullRelease(list, 0, 0);
    NSString *upcoming = [NSString stringWithFormat:@"D-1 · %@ · Album", tomorrow];
    HARNESS_CHECK([first.accessibilityLabel isEqual:@"Wonder"] && [first.accessibilityValue isEqual:upcoming]);
    HARNESS_CHECK([list numberOfItemsInSection:1] == 1 && labelTitled(list, @"Albums"));
    [list.delegate collectionView:list didSelectItemAtIndexPath:discPath(0)];
    HARNESS_CHECK([artistHarnessRoute.absoluteString isEqual:kAlbumWonder]);
    editWonderDate(first, YES, ^{
        HARNESS_CHECK([fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Shawn"]);
        UICollectionViewCell *second = fullRelease(list, 0, 1);
        HARNESS_CHECK([second.accessibilityValue isEqual:@"2004 · Album"]);
        releaseAction(second, @"Move earlier", @"Release type", ^{
            HARNESS_CHECK([fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Wonder"]);
            HARNESS_CHECK([[SGRArtistReleaseOverrides(kHiddenArtist)[@"order"] firstObject] isEqual:kAlbumWonder]);
            SGRArtistSetReleaseOrder(kHiddenArtist, nil);
            SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, @"2004", @"mixtape");
            HARNESS_CHECK([list numberOfItemsInSection:0] == 1 && [fullRelease(list, 3, 0).accessibilityLabel isEqual:@"Wonder"]);
            HARNESS_CHECK(labelTitled(list, @"Mixtapes") && holdEngages(fullRelease(list, 3, 0)));
            verifyFullLocal(view, list, ^{
                verifyFullHide(view, list, ^(NSString *title) { discPress(view, title); }, done);
            });
        });
    });
}

static void releaseSnapshot(UIViewController *page, UICollectionView *native, NSArray *rows) {
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *row in rows) {
        if ([row hasPrefix:@"spotify:"]) [items addObject:@[@"Fixture.ShowAll", @72, @"Release", row]];
        else [items addObject:@[@"Fixture.Title", @48, row]];
    }
    ((SGRListSource *)native.dataSource).items = items;
    [SGRReleasesPageFixture setAlbums:rows on:page];
    [native reloadData];
    [page.view layoutIfNeeded];
}

static UICollectionView *projectedReleases(UIViewController *page) {
    UIView *view = SGFirstView(page.view, ^BOOL(UIView *part) { return [part isKindOfClass:SGRArtistDiscography.class]; });
    [view layoutIfNeeded];
    return (id)SGFirstView(view, ^BOOL(UIView *part) { return [part isKindOfClass:UICollectionView.class]; });
}

static void checkAlbumsSelection(UICollectionView *list) {
    HARNESS_CHECK(list.numberOfSections == 1 && [list numberOfItemsInSection:0] == 1 &&
        [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Shawn"] && labelTitled(list, @"Albums"));
    UIView *view = list.superview;
    discPress(view, @"Select");
    discPress(view, @"Select All");
    HARNESS_CHECK(labelTitled(view, @"1 release selected"));
    discPress(view, @"Cancel");
}

static void verifyOnlyAlbums(UINavigationController *navigation, dispatch_block_t done) {
    albumsOnlyFixture = YES;
    UICollectionView *native = pushReleases(navigation, NO);
    UIViewController *page = navigation.topViewController;
    releaseSnapshot(page, native, @[@"Albums", kAlbumShawn]);
    HarnessWhen(@"unfiltered single-category catalog", ^BOOL { return native.hidden; }, ^{
        albumsOnlyFixture = NO;
        UICollectionView *list = projectedReleases(page);
        SGRArtistSetRelease(kHiddenArtist, kAlbumShawn, nil, @"single");
        HARNESS_CHECK(list.numberOfSections == 1 && [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Shawn"] &&
            labelTitled(list, @"Singles"));
        SGRArtistResetReleases(kHiddenArtist);
        [navigation popViewControllerAnimated:NO];
        HarnessWhen(@"back after single-category catalog", ^BOOL { return !native.window && navigation.topViewController.view.window; }, done);
    });
}

static void verifyLateReleases(UINavigationController *navigation, dispatch_block_t done) {
    UICollectionView *list = pushReleases(navigation, NO);
    UIViewController *page = navigation.topViewController;
    HarnessWhen(@"Show all appears before the snapshot", ^BOOL { return list.window != nil; }, ^{
        [page.view layoutIfNeeded];
        HARNESS_CHECK(!list.hidden);
        populateReleases(page, list, YES);
        HarnessWhen(@"catalog without late album returned", ^BOOL { return lateAlbumOmitted && !batchActive; }, ^{
            [page.view layoutIfNeeded];
            HARNESS_CHECK(lateAlbumReachable(list));
            releaseSnapshot(page, list, @[@"Albums", kAlbumShawn]);
            HarnessWhen(@"Albums pill recovers after incomplete catalog", ^BOOL { return list.hidden; }, ^{
                checkAlbumsSelection(projectedReleases(page));
                [navigation popViewControllerAnimated:NO];
                HarnessWhen(@"back after incomplete catalog", ^BOOL { return !list.window && navigation.topViewController.view.window; }, ^{
                    verifyOnlyAlbums(navigation, done);
                });
            });
        });
    });
}

static void verifyInitialReleases(UINavigationController *navigation, dispatch_block_t done) {
    SGRArtistSetRelease(kHiddenArtist, kWonderEdition, @"2027", @"album");
    UICollectionView *native = pushReleases(navigation, NO);
    UIViewController *page = navigation.topViewController;
    NSArray *catalog = @[@"최신 발매 음악", kWonderEdition, @"앨범", kAlbumShawn, @"싱글 및 EP", kAlbumWonder,
                         @"컴필레이션", kAlbumHandwritten, @"피처링", @"spotify:album:000000000000000000002q",
                         @"spotify:track:0000000000000000000001"];
    releaseSnapshot(page, native, catalog);
    HarnessWhen(@"initial mixed Show all projects saved edits", ^BOOL { return native.hidden; }, ^{
        UICollectionView *list = projectedReleases(page);
        HARNESS_CHECK(list.numberOfSections == 5 && localLinkButton((id)list.superview).window);
        HARNESS_CHECK([fullRelease(list, 0, 0).accessibilityValue isEqual:@"2027 · Album"]);
        HARNESS_CHECK([list numberOfItemsInSection:1] == 2 && [fullRelease(list, 1, 0).accessibilityLabel isEqual:@"Wonder"]);
        releaseSnapshot(page, native, @[@"앨범", kAlbumShawn]);
        HARNESS_CHECK(native.hidden && list.numberOfSections == 1 && [list numberOfItemsInSection:0] == 2);
        // The renderer advances even when the hidden native collection keeps its old item count.
        [native performBatchUpdates:^{
            [SGRReleasesPageFixture setAlbums:catalog on:page];
        } completion:nil];
        HarnessWhen(@"clearing Albums restores all sections", ^BOOL { return list.numberOfSections == 5; }, ^{
            [native performBatchUpdates:^{
                [SGRReleasesPageFixture setAlbums:@[@"싱글 및 EP", kAlbumWonder, @"spotify:album:0000000000000000000001"] on:page];
            } completion:nil];
            HarnessWhen(@"Singles and EPs replaces Albums while hidden", ^BOOL { return list.numberOfSections == 1; }, ^{
                HARNESS_CHECK(native.hidden && [list numberOfItemsInSection:0] == 1 &&
                    [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Single"]);
                releaseSnapshot(page, native, @[@"컴필레이션", kAlbumHandwritten]);
                HARNESS_CHECK(list.numberOfSections == 1 && [list numberOfItemsInSection:0] == 14);
                SGRArtistResetReleases(kHiddenArtist);
                [navigation popViewControllerAnimated:NO];
                HarnessWhen(@"back after initial projection", ^BOOL { return !native.window && navigation.topViewController.view.window; }, done);
            });
        });
    });
}

__attribute__((objc_runtime_name("EncoreConsumerMobile_BaseKit.FilterChipView")))
@interface ArtistFilterChip : UIView @end
@implementation ArtistFilterChip @end

static void verifyGuestCompilations(UINavigationController *navigation, BOOL lateChip, dispatch_block_t done) {
    guestCompilationsOnly = YES;
    UICollectionView *native = pushReleases(navigation, NO);
    UIViewController *page = navigation.topViewController;
    UIView *strip = [[UIView alloc] initWithFrame:CGRectMake(0, native.adjustedContentInset.top, native.bounds.size.width, 44)];
    strip.accessibilityIdentifier = @"Components.UI.FilterChips";
    [page.view addSubview:strip];
    ArtistFilterChip *chip = [[ArtistFilterChip alloc] initWithFrame:CGRectMake(44, 0, 120, 44)];
    chip.accessibilityIdentifier = @"compilation";
    chip.hidden = lateChip;
    [strip addSubview:chip];
    NSString *guest = @"spotify:album:000000000000000000002q";
    NSString *soundtrack = @"spotify:album:000000000000000000002r";
    NSArray *catalog = @[@"Albums", kAlbumShawn, @"Compilations", guest, soundtrack];
    suspendNext = YES;
    releaseSnapshot(page, native, catalog);
    HarnessWhen(@"Compilations tapped before toolbar", ^BOOL { return suspendedDetails != nil; }, ^{
        chip.accessibilityTraits = UIAccessibilityTraitSelected;
        releaseSnapshot(page, native, lateChip ? @[@"Compilations", guest, soundtrack] : @[@"Compilations", guest]);
        HARNESS_CHECK(!native.hidden);
        dispatch_block_t resume = suspendedDetails;
        suspendedDetails = nil;
        resume();
    });
    HarnessWhen(@"guest compilations survive toolbar mount", ^BOOL { return native.hidden; }, ^{
        guestCompilationsOnly = NO;
        UICollectionView *list = projectedReleases(page);
        if (lateChip) {
            chip.hidden = NO;
            [chip setNeedsLayout];
            [chip layoutIfNeeded];
        }
        HARNESS_CHECK(list.numberOfSections == 1 && [list numberOfItemsInSection:0] == 2 &&
            [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Soundtrack"] &&
            [fullRelease(list, 0, 1).accessibilityLabel isEqual:@"Guest Compilation"] && labelTitled(list, @"Compilations"));
        chip.accessibilityTraits = UIAccessibilityTraitButton;
        [chip setNeedsLayout];
        [chip layoutIfNeeded];
        HARNESS_CHECK(list.numberOfSections == 2 && [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Shawn"]);
        releaseSnapshot(page, native, catalog);
        chip.accessibilityTraits = UIAccessibilityTraitSelected;
        [chip setNeedsLayout];
        [chip layoutIfNeeded];
        HARNESS_CHECK(list.numberOfSections == 1 && [list numberOfItemsInSection:0] == 2 &&
            [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Soundtrack"]);
        HARNESS_CHECK(native.hidden && CGRectGetMinY(list.superview.frame) >= CGRectGetMaxY(strip.frame));
        [navigation popViewControllerAnimated:NO];
        HarnessWhen(@"back after guest compilations", ^BOOL { return !native.window && navigation.topViewController.view.window; }, done);
    });
}

static void verifyMixedChips(UIViewController *page, UIView *pills, UICollectionView *list) {
    for (NSString *identifier in @[@"album", @"single", @"compilation", @"featured"]) {
        ArtistFilterChip *chip = [[ArtistFilterChip alloc] initWithFrame:CGRectMake(0, 0, 44, 44)];
        chip.accessibilityIdentifier = identifier;
        [pills addSubview:chip];
    }
    [page.view layoutIfNeeded];
    void (^select)(NSString *) = ^(NSString *identifier) {
        for (UIView *chip in pills.subviews) {
            chip.accessibilityTraits = UIAccessibilityTraitButton |
                ([chip.accessibilityIdentifier isEqual:identifier] ? UIAccessibilityTraitSelected : 0);
            [chip setNeedsLayout];
        }
        for (UIView *chip in pills.subviews) [chip layoutIfNeeded];
        checkReleaseEdges((id)list.superview);
    };
    select(@"album");
    HARNESS_CHECK(list.numberOfSections == 1 && [list numberOfItemsInSection:0] == 2 &&
        [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Wonder"]);
    select(nil);
    HARNESS_CHECK(list.numberOfSections == 5 && [fullRelease(list, 0, 0).accessibilityValue isEqual:@"2027 · Album"]);
    select(@"single");
    HARNESS_CHECK(list.numberOfSections == 1 && [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Single"]);
    select(@"compilation");
    HARNESS_CHECK(list.numberOfSections == 1 && [list numberOfItemsInSection:0] == 14);
    list.contentOffset = CGPointMake(0, 100);
    select(@"featured");
    HARNESS_CHECK(list.contentOffset.y == 0 && list.numberOfSections == 1 &&
        [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Guest Compilation"]);
    pills.subviews.lastObject.hidden = YES;
    pills.subviews.lastObject.accessibilityTraits = UIAccessibilityTraitSelected;
    [pills.subviews.firstObject setNeedsLayout];
    [pills.subviews.firstObject layoutIfNeeded];
    HARNESS_CHECK(list.numberOfSections == 5);
    pills.subviews.lastObject.hidden = NO;
    select(@"featured");
    [SGRReleasesPageFixture setAlbums:@[@"Albums", kAlbumShawn] on:page];
    select(nil);
    HARNESS_CHECK(list.numberOfSections == 4);
}

static void verifyReleaseFilters(UINavigationController *navigation, dispatch_block_t done) {
    UICollectionView *native = pushReleases(navigation, NO);
    UIViewController *page = navigation.topViewController;
    UIView *pills = [[UIView alloc] initWithFrame:CGRectMake(0, native.adjustedContentInset.top, native.bounds.size.width, 44)];
    pills.accessibilityIdentifier = @"Components.UI.FilterChips";
    [page.view addSubview:pills];
    NSString *guest = @"spotify:album:000000000000000000002q";
    NSArray *catalog = @[@"Latest release", kWonderEdition, @"Albums", kAlbumShawn, @"Singles and EPs", kAlbumWonder,
                         @"Featured on", guest];
    suspendNext = YES;
    releaseSnapshot(page, native, catalog);
    HarnessWhen(@"Show all hydration pending", ^BOOL { return suspendedDetails != nil; }, ^{
        releaseSnapshot(page, native, @[@"Singles and EPs", kAlbumWonder]);
        releaseSnapshot(page, native, @[@"Albums", kAlbumShawn]);
        [native layoutIfNeeded];
        UICollectionViewCell *album = [native cellForItemAtIndexPath:discPath(1)];
        HARNESS_CHECK(album.window);
        box(album.contentView, UIImageView.class, CGRectMake(16, 8, 96, 96), @"Encore.ImageView");
        dispatch_block_t resume = suspendedDetails;
        suspendedDetails = nil;
        resume();
    });
    HarnessWhen(@"Albums pill survives pending hydration", ^BOOL { return native.hidden; }, ^{
        UICollectionView *list = projectedReleases(page);
        UIView *view = list.superview;
        HARNESS_CHECK(CGRectGetMinY(view.frame) >= CGRectGetMaxY(pills.frame));
        UILabel *select = labelTitled(view, @"Select");
        HARNESS_CHECK(select.window && CGRectContainsRect(view.bounds, [select convertRect:select.bounds toView:view]));
        checkAlbumsSelection(list);
        if (SGRedesignedUI()) {
            releaseSnapshot(page, native, @[@"New releases", kAlbumShawn, @"Singles and EPs", kAlbumWonder]);
            SGRReleaseCard *latest = (id)fullRelease(list, 0, 0);
            [latest layoutIfNeeded];
            HARNESS_CHECK(labelTitled(list, @"Latest releases") && [latest.accessibilityValue isEqual:@"Album • 2024"]);
            HARNESS_CHECK(CGSizeEqualToSize(latest.art.bounds.size, CGSizeMake(96, 96)));
            CGRect strip = pills.frame;
            UIEdgeInsets insets = native.contentInset;
            UIEdgeInsets stale = insets;
            stale.top += strip.size.height * 2;
            native.contentInset = stale;
            HARNESS_CHECK(CGRectEqualToRect(pills.frame, strip) && CGRectGetMinY(view.frame) == CGRectGetMaxY(strip));
            native.contentInset = insets;
        }
        releaseSnapshot(page, native, catalog);
        SGRArtistSetRelease(kHiddenArtist, kWonderEdition, @"2027", @"album");
        HARNESS_CHECK([fullRelease(list, 0, 0).accessibilityValue isEqual:@"2027 · Album"]);
        HARNESS_CHECK([list numberOfItemsInSection:1] == 2 && [fullRelease(list, 1, 0).accessibilityLabel isEqual:@"Wonder"]);
        releaseSnapshot(page, native, @[@"Albums", kAlbumShawn]);
        HARNESS_CHECK(native.hidden && list.numberOfSections == 1 && [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Wonder"]);
        releaseSnapshot(page, native, @[@"Singles and EPs", kAlbumWonder]);
        HARNESS_CHECK(native.hidden && list.numberOfSections == 1 && [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Single"]);
        releaseSnapshot(page, native, @[@"Featured on", guest]);
        checkReleaseEdges((id)list.superview);
        HARNESS_CHECK(native.hidden && list.numberOfSections == 1 && [fullRelease(list, 0, 0).accessibilityLabel isEqual:@"Guest Compilation"]);
        HARNESS_CHECK([fullRelease(list, 0, 0).accessibilityValue containsString:@"Appears on"]);
        releaseSnapshot(page, native, catalog);
        verifyMixedChips(page, pills, list);
        SGRArtistResetReleases(kHiddenArtist);
        [navigation popViewControllerAnimated:NO];
        HarnessWhen(@"back after filters", ^BOOL { return !native.window && navigation.topViewController.view.window; }, ^{
            verifyGuestCompilations(navigation, NO, ^{
                verifyGuestCompilations(navigation, YES, ^{ verifyInitialReleases(navigation, done); });
            });
        });
    });
}

static void verifyConcurrentAlbums(dispatch_block_t done) {
    albumsOnlyFixture = YES;
    heldAlbums = [NSMutableArray array];
    NSMutableArray *rows = [NSMutableArray arrayWithObject:kAlbumShawn];
    for (uint8_t i = 20; i < 30; i++) [rows addObject:SGSpotifyEntityURI(@[discID(i)], @"album")];
    __block SGSpotifyReleaseLoad *load = [SGSpotifyReleaseLoad new];
    [load discography:kHiddenArtist rows:rows finished:^(NSArray *records) {
        HARNESS_CHECK(NO);
    }];
    HarnessWhen(@"overlapping Show all requests held for cancellation", ^BOOL { return heldAlbums.count == 2; }, ^{
        load = nil;
        HARNESS_CHECK(cancelledAlbums == 2);
        for (dispatch_block_t late in heldAlbums) late();
        [heldAlbums removeAllObjects];
        load = [SGSpotifyReleaseLoad new];
        __block NSArray *completed;
        [load discography:kHiddenArtist rows:rows finished:^(NSArray *records) {
            HARNESS_CHECK(records.count == 11 && !completed);
            completed = records;
        }];
        HarnessWhen(@"independent Show all batches overlap", ^BOOL { return heldAlbums.count == 2; }, ^{
            heldAlbums.lastObject();
            heldAlbums.firstObject();
            [heldAlbums removeAllObjects];
            HarnessWhen(@"oversized Show all batch split", ^BOOL { return heldAlbums.count == 2; }, ^{
                heldAlbums.lastObject();
                heldAlbums.firstObject();
                HarnessWhen(@"split and out-of-order batches merged", ^BOOL { return completed != nil; }, ^{
                    HARNESS_CHECK(load.albums.count == 11 && [[completed valueForKey:@"uri"] isEqual:rows]);
                    heldAlbums = nil;
                    albumsOnlyFixture = NO;
                    done();
                });
            });
        });
    });
}

static void verifyFullListBottomInsets(SGRArtistDiscography *view, UICollectionView *original, UICollectionView *list) {
    UIEdgeInsets expectedFrameInsets = original.adjustedContentInset;
    expectedFrameInsets.top = MAX(expectedFrameInsets.top, original.safeAreaInsets.top);
    CGFloat expectedBottom = MAX(0, MAX(expectedFrameInsets.bottom, original.safeAreaInsets.bottom));
    expectedFrameInsets.bottom = 0;
    HARNESS_CHECK(expectedBottom >= 90 && CGRectEqualToRect(view.frame, UIEdgeInsetsInsetRect(original.frame, expectedFrameInsets)));
    [view layoutIfNeeded];
    HARNESS_CHECK(CGRectGetMaxY(list.frame) == CGRectGetMaxY(view.bounds));
    HARNESS_CHECK(!list.automaticallyAdjustsScrollIndicatorInsets && list.contentInset.top == 0 &&
        list.verticalScrollIndicatorInsets.top == 0 &&
        list.contentInset.bottom == expectedBottom && list.verticalScrollIndicatorInsets.bottom == expectedBottom);
    [list layoutIfNeeded];
    CGFloat maxY = MAX(0, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.size.height);
    HARNESS_CHECK(maxY > 0);
    list.contentOffset = CGPointMake(0, maxY);
    [list layoutIfNeeded];
    NSInteger lastSection = list.numberOfSections - 1;
    NSIndexPath *lastPath = [NSIndexPath indexPathForItem:[list numberOfItemsInSection:lastSection] - 1 inSection:lastSection];
    UICollectionViewCell *lastCell = [list cellForItemAtIndexPath:lastPath];
    HARNESS_CHECK(lastCell != nil &&
        CGRectGetMaxY([lastCell convertRect:lastCell.bounds toView:original.superview]) <= CGRectGetMaxY(original.frame) - expectedBottom + 1);
    list.contentOffset = CGPointZero;
    UIEdgeInsets saved = original.contentInset;
    UIEdgeInsets shrunk = saved;
    shrunk.bottom = 20;
    original.contentInset = shrunk;
    CGFloat shrunkBottom = MAX(0, MAX(original.adjustedContentInset.bottom, original.safeAreaInsets.bottom));
    HARNESS_CHECK(shrunkBottom < expectedBottom && CGRectGetMaxY(view.frame) == CGRectGetMaxY(original.frame));
    HARNESS_CHECK(list.contentInset.bottom == shrunkBottom && list.verticalScrollIndicatorInsets.bottom == shrunkBottom);
    original.contentInset = saved;
    HARNESS_CHECK(CGRectGetMaxY(view.frame) == CGRectGetMaxY(original.frame) &&
        list.contentInset.bottom == expectedBottom && list.verticalScrollIndicatorInsets.bottom == expectedBottom);
}

static void verifyReleasesPage(UINavigationController *navigation, UICollectionView *music) {
    BOOL native = [NSProcessInfo.processInfo.arguments containsObject:@"verify-releases-native"];
    HARNESS_CHECK(native == SGNativeUI());
    SGRArtistDiscography *(^disc)(UIView *) = ^SGRArtistDiscography *(UIView *root) {
        return (id)SGFirstView(root, ^BOOL(UIView *part) { return [part isKindOfClass:SGRArtistDiscography.class]; });
    };
    HarnessWhen(@"artist origin ready", ^BOOL {
        return music.window && (native ? music.visibleCells.count > 0 : disc(music).height > 0);
    }, ^{
        HARNESS_CHECK(native == (disc(music) == nil));
        verifyReleaseFilters(navigation, ^{
        verifyLateReleases(navigation, ^{
        UICollectionView *original = pushReleases(navigation, YES);
        UIViewController *page = navigation.topViewController;
        [page.view layoutIfNeeded];
        HARNESS_CHECK(!original.hidden);
        populateReleases(page, original, NO);
        HarnessWhen(@"full catalog overlays the original collection", ^BOOL {
            return disc(page.view).window && original.hidden && disc(page.view).bounds.size.height > 0;
        }, ^{
            SGRArtistDiscography *view = disc(page.view);
            HARNESS_CHECK([view.artist isEqual:kHiddenArtist]);
            [view layoutIfNeeded];
            UICollectionView *list = (id)SGFirstView(view, ^BOOL(UIView *part) { return [part isKindOfClass:UICollectionView.class]; });
            verifyFullListBottomInsets(view, original, list);
            verifyReleaseControls(view, original, page);
            verifyFullEditor(view, list, ^{
                HARNESS_CHECK([original numberOfItemsInSection:0] == 4);
                populateReleases(page, original, YES);
                HarnessWhen(@"unmatched pagination returns control to Spotify", ^BOOL {
                    return !view.superview && lateAlbumReachable(original);
                }, ^{
                [navigation popViewControllerAnimated:NO];
                HarnessWhen(@"return to artist keeps edits", ^BOOL {
                    if (!music.window || view.window) return NO;
                    if (native) return !disc(music);
                    UICollectionView *mix = (id)disc(music).subviews[7];
                    [mix layoutIfNeeded];
                    return [[mix cellForItemAtIndexPath:discPath(0)].accessibilityLabel isEqual:@"Wonder"];
                }, ^{
                    SGRArtistResetReleases(kHiddenArtist);
                    [NSURLProtocol unregisterClass:DiscCoverProtocol.class];
                    verifyConcurrentAlbums(^{
                        NSLog(@"[harness] PASS artist releases%@: classification, date, order, local links, hide and return", native ? @" native" : @"");
                        exit(0);
                    });
                });
                });
            });
        });
        });
        });
    });
}

static void verifyUnavailableLink(SGRArtistDiscography *view, dispatch_block_t done) {
    UIViewController *root = view.window.rootViewController;
    SGRArtistSetLocalAlbums(kHiddenArtist, @[localArchive], YES);
    for (NSString *uri in view.albums) SGRArtistSetReleaseHidden(kHiddenArtist, uri, @"Release", nil, YES);
    HarnessWhen(@"only the linked album remains", ^BOOL {
        UICollectionView *albums = (id)view.subviews[1];
        [albums layoutIfNeeded];
        return view.height == view.bounds.size.height && [albums numberOfItemsInSection:0] == 1 &&
            [[albums cellForItemAtIndexPath:discPath(0)].accessibilityLabel isEqual:@"Archives"] && view.subviews[3].hidden;
    }, ^{
        discQuery(discSearch(view), @"rough cut");
        discPress(view, @"Select");
        discPress(view, @"Select All");
        publishArchive(NO);
        HarnessWhen(@"missing link keeps management visible", ^BOOL {
            UIButton *link = localLinkButton(view);
            return link.window && !link.superview.hidden && view.height > 0 && view.bounds.size.height == view.height &&
                labelTitled(view, @"Files unavailable").window;
        }, ^{
            HARNESS_CHECK(!discSearch(view).enabled && !discSearch(view).text.length && view.subviews[1].hidden);
            [localLinkButton(view) sendActionsForControlEvents:UIControlEventTouchUpInside];
            HarnessWhen(@"unavailable album still listed", ^BOOL {
                UIViewController *nav = root.presentedViewController;
                return !nav.isBeingPresented && labelTitled(nav.view, @"archives").window;
            }, ^{
                UITableViewController *picker = (id)((UINavigationController *)root.presentedViewController).topViewController;
                [picker.tableView.delegate tableView:picker.tableView didSelectRowAtIndexPath:discPath(0)];
                HARNESS_CHECK(!SGRArtistReleaseOverrides(kHiddenArtist)[@"local"]);
                [root dismissViewControllerAnimated:NO completion:done];
            });
        });
    });
}

static void verifyLocalArchive(SGRArtistDiscography *view, UICollectionViewCell *(^first)(void), dispatch_block_t done) {
    extern NSURL *artistHarnessRoute;
    UICollectionView *rail = (id)view.subviews[1], *mix = (id)view.subviews[9];
    UITableView *songs = (id)SGFirstView(view, ^BOOL(UIView *part) { return [part isKindOfClass:UITableView.class]; });
    UISearchTextField *search = discSearch(view);
    UIViewController *root = view.window.rootViewController;
    publishArchive(YES);
    UIButton *link = localLinkButton(view);
    HARNESS_CHECK(link.window);
    [link sendActionsForControlEvents:UIControlEventTouchUpInside];
    HarnessWhen(@"pick local album", ^BOOL {
        UIViewController *nav = root.presentedViewController;
        return !nav.isBeingPresented && labelTitled(nav.view, @"Archives").window;
    }, ^{
        UITableViewController *picker = (id)((UINavigationController *)root.presentedViewController).topViewController;
        [picker.tableView.delegate tableView:picker.tableView didSelectRowAtIndexPath:discPath(0)];
        [root dismissViewControllerAnimated:NO completion:nil];
        HarnessWhen(@"undated album leaves guest first", ^BOOL {
            return !root.presentedViewController && [rail numberOfItemsInSection:0] == 4 &&
                [first().accessibilityValue isEqual:@"2024-06-02 · Appears on"];
        }, ^{
            SGRArtistSetRelease(kHiddenArtist, localArchive, @"2026-01-02", @"mixtape");
            HarnessWhen(@"dated mixtape leads Latest", ^BOOL {
                return view.showsLatest && !mix.hidden && [first().accessibilityLabel isEqual:@"Archives"];
            }, ^{
                artistHarnessRoute = nil;
                [rail.delegate collectionView:rail didSelectItemAtIndexPath:discPath(0)];
                HARNESS_CHECK((!artistHarnessRoute && [artistHarnessAlbum isEqual:@[@"archives", @"solo"]]));
                artistHarnessAlbum = nil;
                discQuery(search, @"archives solo 2026-01-02 mixtape");
                HARNESS_CHECK(!mix.hidden && rail.hidden && songs.hidden);
                discQuery(search, @"rough cut");
                HARNESS_CHECK(!mix.hidden && [songs numberOfRowsInSection:0] == 1);
                discQuery(search, @"guest vocalist");
                HARNESS_CHECK(!mix.hidden && [songs numberOfRowsInSection:0] == 1);
                HarnessWhen(@"local track performer credit", ^BOOL {
                    [view layoutIfNeeded];
                    [songs layoutIfNeeded];
                    return labelTitled([songs cellForRowAtIndexPath:discPath(0)], @"Guest Vocalist · Archives").window != nil;
                }, ^{
                HARNESS_CHECK(![songs cellForRowAtIndexPath:discPath(0)].accessoryView);
                [songs.delegate tableView:songs didSelectRowAtIndexPath:discPath(0)];
                HARNESS_CHECK((!artistHarnessRoute && [artistHarnessAlbum isEqual:@[@"archives", @"solo"]]));
                discQuery(search, @"");
                SGRArtistSetReleaseOrder(kHiddenArtist, @[kAlbumShawn, localArchive]);
                HarnessWhen(@"manual order overrides local release date", ^BOOL {
                    return [first().accessibilityLabel isEqual:@"Shawn"];
                }, ^{
                publishArchive(NO);
                HARNESS_CHECK(mix.hidden && view.showsLatest && [rail numberOfItemsInSection:0] == 3);
                publishArchive(YES);
                SGRArtistSetReleaseOrder(kHiddenArtist, nil);
                HarnessWhen(@"restored local album keeps edits", ^BOOL {
                    return !mix.hidden && [first().accessibilityLabel isEqual:@"Archives"];
                }, ^{
                    holdRow(first(), @"unlink action", ^BOOL {
                        UIViewController *sheet = root.presentedViewController;
                        return !sheet.isBeingPresented && labelTitled(sheet.view, @"Unlink album").window;
                    }, ^{
                        discTapAction((id)root.presentedViewController, @"Unlink album");
                        HarnessWhen(@"unlink restores Featured", ^BOOL {
                            return !root.presentedViewController && !SGRArtistReleaseOverrides(kHiddenArtist) &&
                                [first().accessibilityLabel isEqual:@"Guest"] && mix.hidden;
                        }, done);
                    });
                });
                });
                });
            });
        });
    });
}

static void verifyLatestOrder(UICollectionView *list, SGRArtistDiscography *(^shelves)(void),
                              UICollectionViewCell *(^first)(void), dispatch_block_t done) {
    releaseAction(first(), @"Move later", nil, ^{
        HarnessWhen(@"guest moved behind the adjacent album, not the next single", ^BOOL {
            return [first().accessibilityLabel isEqual:@"Shawn"];
        }, ^{
            SGRArtistDiscography *before = shelves();
            [list reloadData];
            HarnessWhen(@"Latest order survives reload", ^BOOL {
                if (shelves() == before || ![first().accessibilityLabel isEqual:@"Shawn"]) return NO;
                UICollectionView *rail = (id)shelves().subviews[1];
                return [[rail cellForItemAtIndexPath:discPath(1)].accessibilityLabel isEqual:@"Guest"];
            }, ^{
                releaseAction(first(), @"Reset artist’s release order", nil, ^{
                    HarnessWhen(@"Latest date order restored", ^BOOL {
                        return [first().accessibilityLabel isEqual:@"Guest"] && !SGRArtistReleaseOverrides(kHiddenArtist)[@"order"];
                    }, done);
                });
            });
        });
    });
}

typedef NS_ENUM(NSInteger, PopularState) { PopularPreview, PopularExpanded, PopularBetweenBatches };

static void verifyPopularToggle(UICollectionView *music, BOOL nativeLatest, dispatch_block_t done) {
    UICollectionView *list = scrollList(music.superview, 64);
    list.frame = music.frame;
    list.traitOverrides.displayScale = 3;
    SGRListSource *source = [SGRListSource new];
    UICollectionViewDiffableDataSource *data = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:list
        cellProvider:^UICollectionViewCell *(UICollectionView *collection, NSIndexPath *path, id item) {
            return [source collectionView:collection cellForItemAtIndexPath:path];
        }];
    NSArray *rows = hiddenReleasesMusicList();
    NSArray *releases = nativeLatest ? @[rows[0], @[@"Fixture.Latest", @104, @"Shawn", kAlbumShawn], rows[1], rows[2], rows[3], rows[4]]
                                    : @[rows[0], rows[1], rows[2], rows[3], rows[4]];
    NSMutableArray *tracks = [NSMutableArray array];
    for (NSInteger i = 1; i <= 10; i++)
        [tracks addObject:@[@"Components.UI.RetrievalRowElementUI", @64, @(i).stringValue]];
    NSDiffableDataSourceSnapshot *(^snapshot)(PopularState) = ^NSDiffableDataSourceSnapshot *(PopularState state) {
        NSArray *songs = state == PopularExpanded ? tracks : [tracks subarrayWithRange:NSMakeRange(0, 5)];
        NSString *button = @"Components.UI.ListSectionFooter.Button";
        if (state == PopularExpanded) songs = [songs arrayByAddingObjectsFromArray:@[@[button, @48, @"Show less"], @[@"", @12]]];
        if (state == PopularPreview) songs = [songs arrayByAddingObject:@[button, @88, @"Show more", @"6"]];
        source.items = [songs arrayByAddingObjectsFromArray:releases];
        NSDiffableDataSourceSnapshot *next = [NSDiffableDataSourceSnapshot new];
        [next appendSectionsWithIdentifiers:@[@0]];
        [next appendItemsWithIdentifiers:source.items];
        return next;
    };
    [data applySnapshotUsingReloadData:snapshot(PopularPreview) completion:nil];
    __block SGRArtistDiscography *view;
    UIView *(^reservedPreview)(void) = ^UIView *{
        for (UIView *part in list.subviews) {
            if ([part isKindOfClass:UICollectionViewCell.class]) continue;
            if (CGRectEqualToRect(part.frame, CGRectMake(0, 320, list.bounds.size.width, 88))) return part;
        }
        return nil;
    };
    void (^toggle)(PopularState, dispatch_block_t) = ^(PopularState state, dispatch_block_t next) {
        BOOL expand = state == PopularExpanded, waiting = state == PopularBetweenBatches;
        NSInteger footer = expand ? 10 : waiting ? 4 : 5;
        NSInteger heading = expand ? 12 : footer + 1;
        CGFloat top = expand ? 700 : 408;
        CGFloat inset = waiting && !nativeLatest ? 88 : 0;
        UICollectionViewCell *host = (id)view.superview;
        CGFloat height = view.height;
        NSMutableArray<UICollectionViewCell *> *outgoing = [NSMutableArray array];
        for (NSInteger i = 5; i < (NSInteger)(source.items.count - releases.count); i++)
            [outgoing addObject:[list cellForItemAtIndexPath:discPath(i)]];
        __block BOOL finished = NO;
        [data applySnapshot:snapshot(state) animatingDifferences:YES completion:^{ finished = YES; }];
        HarnessWhen(expand ? @"Popular expanded" : waiting ? @"Popular awaiting preview" : @"Popular collapsed", ^BOOL {
            if ([data snapshot].numberOfItems != source.items.count || [list numberOfItemsInSection:0] != source.items.count) return NO;
            HARNESS_CHECK(view.superview == host && [list cellForItemAtIndexPath:discPath(heading + (nativeLatest ? 2 : 0))] == host);
            CALayer *presentation = host.layer.presentationLayer;
            CALayer *shelves = view.layer.presentationLayer;
            HARNESS_CHECK(presentation && presentation.bounds.size.height == height + inset);
            HARNESS_CHECK(shelves && shelves.bounds.size.height == height && CGRectGetMinY(shelves.frame) == inset);
            HARNESS_CHECK(CGRectGetMinY(presentation.frame) + inset == top + (nativeLatest ? 104 : 0));
            UIView *preview = reservedPreview();
            if (waiting) {
                CALayer *shown = preview.layer.presentationLayer;
                HARNESS_CHECK(shown && !shown.hidden && shown.opacity == 1 && !preview.userInteractionEnabled && preview.accessibilityElementsHidden);
            } else HARNESS_CHECK(!preview);
            if (nativeLatest) {
                CALayer *card = [list cellForItemAtIndexPath:discPath(heading + 1)].layer.presentationLayer;
                HARNESS_CHECK(card && CGRectGetMinY(card.frame) == top && CGRectGetMaxY(card.frame) == CGRectGetMinY(presentation.frame));
            }
            for (NSInteger i = 5; i <= footer; i++) {
                UICollectionViewCell *cell = [list cellForItemAtIndexPath:discPath(i)];
                CALayer *row = cell.layer.presentationLayer;
                HARNESS_CHECK(row && !row.hidden && !cell.contentView.hidden && row.opacity == 1);
                HARNESS_CHECK(CGRectGetMinY(row.frame) == i * 64 && CGRectGetMaxY(row.frame) <= top);
                if (state == PopularPreview)
                    HARNESS_CHECK(![cell.layer animationForKey:@"opacity"] && ![cell.layer animationForKey:@"position"]);
            }
            for (UICollectionViewCell *cell in outgoing) {
                if (!cell.window || [list indexPathForCell:cell]) continue;
                CALayer *old = cell.layer.presentationLayer;
                HARNESS_CHECK(!old || old.hidden || old.opacity == 0);
            }
            return finished;
        }, ^{
            [list.collectionViewLayout invalidateLayout];
            [list layoutIfNeeded];
            for (NSInteger i = 0; i <= footer; i++) {
                UICollectionViewCell *cell = [list cellForItemAtIndexPath:discPath(i)];
                HARNESS_CHECK(cell && !cell.contentView.hidden && CGRectGetMinY(cell.frame) == i * 64);
                HARNESS_CHECK(cell.bounds.size.height == (i == footer && !waiting ? (expand ? 48 : 88) : 64));
            }
            HARNESS_CHECK(CGRectGetMinY([view convertRect:view.bounds toView:list]) == top + (nativeLatest ? 104 : 0));
            HARNESS_CHECK(host.bounds.size.height == height + inset);
            if (nativeLatest) {
                HARNESS_CHECK([list layoutAttributesForItemAtIndexPath:discPath(heading)].size.height == (waiting ? 88 : 0));
                if (waiting) HARNESS_CHECK([list cellForItemAtIndexPath:discPath(heading)].contentView.hidden);
            }
            for (NSInteger i = nativeLatest ? 3 : 1; i < (nativeLatest ? 5 : 4); i++)
                HARNESS_CHECK([list layoutAttributesForItemAtIndexPath:discPath(heading + i)].size.height == 0);
            next();
        });
    };
    HarnessWhen(@"Popular preview with mounted shelves", ^BOOL {
        [list layoutIfNeeded];
        view = (id)SGFirstView(list, ^BOOL(UIView *v) { return [v isKindOfClass:SGRArtistDiscography.class]; });
        return view.height > 0 && view.bounds.size.height == view.height && CGRectGetMinY(view.superview.frame) == (nativeLatest ? 512 : 408);
    }, ^{
        dispatch_block_t finish = ^{
            [list removeFromSuperview];
            done();
        };
        dispatch_block_t missingPreview = ^{
            HarnessWhen(@"abandoned Popular collapse releases its reservation", ^BOOL {
                [list layoutIfNeeded];
                return data.snapshot.numberOfItems == source.items.count && CGRectGetMinY(view.superview.frame) == 320 &&
                    view.superview.bounds.size.height == view.height && CGRectGetMinY(view.frame) == 0;
            }, ^{
                HARNESS_CHECK(!reservedPreview());
                finish();
            });
        };
        dispatch_block_t afterSplit = ^{
            toggle(PopularExpanded, ^{
                if (nativeLatest) toggle(PopularPreview, finish);
                else toggle(PopularBetweenBatches, missingPreview);
            });
        };
        toggle(PopularExpanded, ^{
            toggle(PopularBetweenBatches, ^{ toggle(PopularPreview, afterSplit); });
        });
    });
}

static void verifyDiscography(UICollectionView *list, SGRListSource *source, UIView *header) {
    extern NSURL *artistHarnessRoute;
    installDiscCovers();
    UIView *more = SGRFindByIdentifier(header, @"Components.UI.ContextMenuButton", NULL);
    featuredFixture = [NSUserDefaults.standardUserDefaults boolForKey:SGRKeyFeaturedReleases];
    NSArray *rows = hiddenReleasesMusicList();
    NSArray *footer = @[@"Components.UI.NavigationButtonHome", @48, @"Show all"];
    suspendNext = YES;
    if (featuredFixture) {
        missingCover = NO;
        source.items = @[rows[0], @[@"Fixture.Latest", @112, @"Shawn", kAlbumShawn], rows[2], footer, rows[4]];
    } else source.items = @[rows[0], rows[1], rows[2], rows[3], footer, rows[4]];
    [list reloadData];
    HarnessWhen(@"release rows measured without artist identity", ^BOOL {
        [list layoutIfNeeded];
        return list.visibleCells.count == source.items.count;
    }, ^{
        HARNESS_CHECK(!SGRArtistHiddenReleases().count && !SGRArtistPageArtist(SGRArtistPageOf(list), NULL));
        verifyBatchChanges();
        more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-7n2wHs1TKAczGzO7Dd2rGr";
        [header setNeedsLayout];
        [header layoutIfNeeded];
        for (NSInteger i = 0; i < (NSInteger)source.items.count - 1; i++)
            HARNESS_CHECK([list cellForItemAtIndexPath:discPath(i)].contentView.hidden);
    });
    SGRArtistDiscography *(^shelves)(void) = ^SGRArtistDiscography *{
        [list layoutIfNeeded];
        return (id)SGFirstView(list, ^BOOL(UIView *view) { return [view isKindOfClass:SGRArtistDiscography.class]; });
    };
    HarnessWhen(@"Popular releases awaiting album details", ^BOOL { return suspendedDetails != nil; }, ^{
        HARNESS_CHECK(!shelves());
        NSArray *pending = featuredFixture ? @[@0,@0,@0,@0,@64] : @[@0,@0,@0,@0,@0,@64];
        HARNESS_CHECK(fittedRows(list, pending));
        dispatch_block_t deliver = suspendedDetails;
        suspendedDetails = nil;
        deliver();
    });
    if (featuredFixture) {
        NSString *guest = @"spotify:album:0000000000000000000002";
        UICollectionViewCell *(^first)(void) = ^UICollectionViewCell *{
            SGRArtistDiscography *view = shelves();
            if (!view.height || view.bounds.size.height != view.height) return nil;
            [view layoutIfNeeded];
            UICollectionView *rail = (id)view.subviews[1];
            [rail layoutIfNeeded];
            return [rail cellForItemAtIndexPath:discPath(0)];
        };
        HarnessWhen(@"guest appears first in Latest releases", ^BOOL {
            return [first().accessibilityLabel isEqual:@"Guest"] &&
                [list layoutAttributesForItemAtIndexPath:discPath(1)].size.height == 0;
        }, ^{
            SGRArtistDiscography *view = shelves();
            UICollectionView *rail = (id)view.subviews[1];
            HARNESS_CHECK([list layoutAttributesForItemAtIndexPath:discPath(3)].size.height == 0);
            HARNESS_CHECK([view.subviews.firstObject.accessibilityLabel isEqual:@"Latest releases"]);
            checkDiscFit(view, NO);
            HARNESS_CHECK([rail numberOfItemsInSection:0] == 3 && [first().accessibilityValue isEqual:@"2024-06-02 · Appears on"]);
            releasePreference(SGRKeyReleaseDetails, SGRReleaseType, ^{
                HARNESS_CHECK([first().accessibilityValue isEqual:@"Single · Appears on"]);
            });
            releasePreference(SGRKeyReleaseDetails, SGRReleaseDateAndType, ^{
                HARNESS_CHECK([first().accessibilityValue isEqual:@"2024-06-02 · Single · Appears on"]);
            });
            HARNESS_CHECK(holdEngages(first()) && (first().accessibilityTraits & UIAccessibilityTraitButton));
            [rail.delegate collectionView:rail didSelectItemAtIndexPath:discPath(0)];
            HARNESS_CHECK([artistHarnessRoute.absoluteString isEqual:guest]);
            HARNESS_CHECK(searchAlbums == 1 && trackRequests == 0);
            verifyVisibleSelection(view);
            dispatch_block_t afterOrder = ^{
                UICollectionView *currentRail = (id)shelves().subviews[1];
                SGRArtistSetRelease(kHiddenArtist, guest, @"2024", @"ep");
                HarnessWhen(@"imprecise guest date cannot displace June primary", ^BOOL {
                    return [first().accessibilityLabel isEqual:@"Shawn"];
                }, ^{
                    SGRArtistSetRelease(kHiddenArtist, guest, nil, nil);
                    SGRArtistSetReleaseHidden(kHiddenArtist, guest, @"Guest", nil, YES);
                    HarnessWhen(@"hidden guest restores original latest", ^BOOL {
                        return [list layoutAttributesForItemAtIndexPath:discPath(1)].size.height == 112 &&
                            ![list cellForItemAtIndexPath:discPath(1)].contentView.hidden && currentRail.hidden;
                    }, ^{
                        SGRArtistSetReleaseHidden(kHiddenArtist, guest, nil, nil, NO);
                        [NSURLProtocol unregisterClass:DiscCoverProtocol.class];
                        NSLog(@"[harness] PASS artist discography featured: dates, alternate editions, tap, Latest order reload/reset, overrides and native fallback");
                        exit(0);
                    });
                });
            };
            verifyLocalArchive(view, first, ^{
            verifyTrackSearch(view, ^{
                discQuery(discSearch(view), @"");
                HarnessWhen(@"clearing search restores featured Latest", ^BOOL {
                    return view.showsLatest && [first().accessibilityLabel isEqual:@"Guest"] &&
                        [list layoutAttributesForItemAtIndexPath:discPath(1)].size.height == 0;
                }, ^{
                    verifyLatestOrder(list, shelves, first, afterOrder);
                });
            });
            });
        });
        return;
    }
    HarnessWhen(@"incomplete album details delivered", ^BOOL { return incompleteDetailsDelivered; }, ^{
        SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumWonder, @"Wonder", @"Shawn Mendes", YES);
        HarnessWhen(@"native release list refitted after incomplete cover metadata", ^BOOL {
            return fittedRows(list, @[@36,@64,@0,@64,@48,@64]);
        }, ^{
            HARNESS_CHECK(!shelves());
            HARNESS_CHECK(artistRequests == 1);
            for (NSNumber *index in @[@1, @3]) {
                NSIndexPath *path = [NSIndexPath indexPathForItem:index.integerValue inSection:0];
                UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
                HARNESS_CHECK(cell && !cell.contentView.hidden && cell.bounds.size.height == 64);
            }
            SGRArtistSetReleaseHidden(kHiddenArtist, kAlbumWonder, nil, nil, NO);
            UICollectionViewCell *last = [list cellForItemAtIndexPath:discPath(3)];
            fitFixture(list, 3);
            HARNESS_CHECK(!last.contentView.hidden);
            HARNESS_CHECK(configureReleaseFixture(rows[1], last, list.bounds.size.width));
            fitFixture(list, 3);
            HARNESS_CHECK(last.contentView.hidden && last.accessibilityElementsHidden);
            missingCover = NO;
            source.items = rows;
            [list reloadData];
        });
    });
    HarnessWhen(@"discography fitted with loaded covers", ^BOOL {
        SGRArtistDiscography *view = shelves();
        if (missingCover || !view.height || view.bounds.size.height != view.height) return NO;
        [view layoutIfNeeded];
        for (UIView *part in view.subviews) {
            if (![part isKindOfClass:UICollectionView.class] || part.hidden) continue;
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
        HARNESS_CHECK(view.superview == [list cellForItemAtIndexPath:discPath(0)]);
        checkDiscFit(view, NO);
        HARNESS_CHECK(searchAlbums == 0 && trackRequests == 0);
        if ([SGLanguage() isEqual:@"ko"]) {
            verifyTrackSearch(view, ^{ verifyKoreanEmpty(view); });
            return;
        }
        if ([SGLanguage() isEqual:@"uk"]) {
            UICollectionView *rail = (id)view.subviews[5];
            for (NSString *query in @[@"Збірка", @"Збірки"]) {
                discQuery(discSearch(view), query);
                [view layoutIfNeeded];
                [rail layoutIfNeeded];
                HARNESS_CHECK(view.subviews[1].hidden && view.subviews[3].hidden && !rail.hidden);
                HARNESS_CHECK([[rail cellForItemAtIndexPath:discPath(0)].accessibilityLabel isEqual:@"Handwritten"]);
            }
            UICollectionView *singles = (id)view.subviews[3];
            NSArray *singleTerms = @[@"Сингл", @"Сингли", @"single", @"singles"];
            NSArray *epTerms = @[@"EP", @"EPs"];
            NSArray *queries = [singleTerms arrayByAddingObjectsFromArray:epTerms];
            for (NSString *type in @[@"single", @"ep", @""]) {
                SGRArtistSetRelease(kHiddenArtist, kAlbumWonder, nil, type.length ? type : nil);
                for (NSString *query in queries) {
                    discQuery(discSearch(view), [@"Wonder " stringByAppendingString:query]);
                    BOOL matches = !type.length || ([type isEqual:@"single"] ? [singleTerms containsObject:query] : [epTerms containsObject:query]);
                    HARNESS_CHECK(singles.hidden == !matches);
                }
            }
            discQuery(discSearch(view), @"Absent");
            NSString *notice = @"Пошук виконано лише серед частини треків і спільних робіт.";
            NSString *message = [@"Нічого не знайдено за «Absent».\n" stringByAppendingString:notice];
            HarnessWhen(@"truncated ordinary shelf reports partial search", ^BOOL {
                UILabel *empty = labelTitled(view, message);
                return empty.window && !empty.hidden;
            }, ^{
                discQuery(discSearch(view), @"Archive");
                UICollectionView *albums = (id)view.subviews[1];
                HARNESS_CHECK(!albums.hidden && [albums numberOfItemsInSection:0] == 11 && labelTitled(view, notice));
                HARNESS_CHECK(searchAlbums == 2 && trackRequests == 3);
                NSLog(@"[harness] PASS artist discography uk: localized types, overrides, partial search with and without results");
                exit(0);
            });
            return;
        }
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
        releasePreference(SGRKeyReleaseDetails, SGRReleaseDateAndType, ^{
            UICollectionView *eps = (id)view.subviews[3];
            [eps layoutIfNeeded];
            HARNESS_CHECK([[eps cellForItemAtIndexPath:discPath(0)].accessibilityValue isEqual:@"2020 · EP"]);
        });
        CGFloat full = view.bounds.size.height;
        verifyVisibleSelection(view);
        UISearchTextField *search = discSearch(view);
        HARNESS_CHECK([search becomeFirstResponder]);
        discQuery(search, @"SHÁWN album 2024");
        HARNESS_CHECK(!view.subviews[1].hidden && view.subviews[3].hidden && view.subviews[5].hidden);
        discQuery(search, @"2023");
        HARNESS_CHECK(view.height > 0 && view.height < full && !search.superview.hidden && !labelTitled(view, @"No results found for “2023”."));
        HARNESS_CHECK(labelTitled(view, @"Searching songs and collaborations…"));
        HarnessWhen(@"empty search host fitted", ^BOOL {
            return shelves() == view && view.bounds.size.height == view.height && labelTitled(view, @"No results found for “2023”.");
        }, ^{
            HARNESS_CHECK(search.isFirstResponder && discSearch(view) == search);
            verifyTrackSearch(view, ^{
            discQuery(search, @"compilation");
            HARNESS_CHECK(!view.subviews[5].hidden && view.subviews[1].hidden && view.subviews[3].hidden);
            discQuery(search, @"");
            [search resignFirstResponder];
            discPress(view, @"Select");
            HARNESS_CHECK(view.height > full && labelTitled(view, @"0 releases selected"));
            discPress(view, @"Cancel");
            HarnessWhen(@"search cleared and toolbar dismissed", ^BOOL {
                return shelves() == view && view.bounds.size.height == full;
            }, ^{
                dispatch_block_t afterSelection = ^{
                    verifyUnavailableLink(view, ^{
                    HarnessWhen(@"empty shelves leave no host height", ^BOOL {
                        [list layoutIfNeeded];
                        return view.height == 0 && [list layoutAttributesForItemAtIndexPath:discPath(0)].size.height == 0;
                    }, ^{
                        for (NSString *uri in view.albums) SGRArtistSetReleaseHidden(kHiddenArtist, uri, nil, nil, NO);
                    });
                    HarnessWhen(@"album shelf restored", ^BOOL { return shelves().bounds.size.height == full; }, ^{
                        verifyPopularToggle(list, YES, ^{
                        verifyPopularToggle(list, NO, ^{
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
                    });
                };
                verifySearchSelection(view, ^{
                    verifyOverrides(view, ^{
                        verifyFilteredMoves(view, ^{ verifyDiscSelection(view, afterSelection); });
                    });
                });
            });
            });
        });
    });
}
