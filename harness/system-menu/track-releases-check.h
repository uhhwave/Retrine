#import "Shared/Player/TrackReleasesSheet.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

// Catalyst fixes preferred fonts at Large. Supply phone AX Large metrics at the two UIKit factories.
@interface ReleasePhoneFont : UIFont
@end
@implementation ReleasePhoneFont
+ (UIFont *)preferredFontForTextStyle:(UIFontTextStyle)style compatibleWithTraitCollection:(UITraitCollection *)traits {
    if ([traits.preferredContentSizeCategory isEqual:UIContentSizeCategoryAccessibilityLarge]) {
        if ([style isEqual:UIFontTextStyleHeadline]) return [UIFont boldSystemFontOfSize:33];
        if ([style isEqual:UIFontTextStyleFootnote]) return [UIFont systemFontOfSize:27];
    }
    return [UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:traits];
}
@end

@implementation UIListContentConfiguration (ReleasePhoneMetrics)
+ (instancetype)releasePhoneSubtitleConfiguration {
    UIListContentConfiguration *content = [self subtitleCellConfiguration];
    if ([UITraitCollection.currentTraitCollection.preferredContentSizeCategory isEqual:UIContentSizeCategoryAccessibilityLarge]) {
        content.textProperties.font = [UIFont systemFontOfSize:33];
        content.secondaryTextProperties.font = [UIFont systemFontOfSize:30];
    }
    return content;
}
@end

#define UIFont ReleasePhoneFont
#define subtitleCellConfiguration releasePhoneSubtitleConfiguration
#import "Shared/Player/TrackReleasesSheet.m"
#undef subtitleCellConfiguration
#undef UIFont

static NSString *const releaseTrack = @"spotify:track:0000000000000000000001";
static NSString *const releaseArtist = @"spotify:artist:0000000000000000000002";
static NSDictionary *catalog;
static NSURL *openedAlbum;
static BOOL cancelledRelease;
static NSUInteger releaseRequests;
static NSString *heldAlbumURI;
static dispatch_block_t deliverAlbum;

BOOL SGOpenSpotifyURI(NSURL *uri) {
    openedAlbum = uri;
    return YES;
}

static SGPBField *msg(uint32_t number, NSArray *fields) {
    return SGPBBytes(number, SGPBSerialize(fields));
}

static SGPBField *gid(uint16_t last) {
    uint8_t bytes[16] = {};
    bytes[14] = last >> 8;
    bytes[15] = last;
    return SGPBBytes(1, [NSData dataWithBytes:bytes length:sizeof(bytes)]);
}

dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    releaseRequests++;
    NSMutableArray *response = [NSMutableArray array];
    NSDictionary *types = @{@8:@"Artist", @9:@"Album", @10:@"Track"};
    NSArray *request = SGPBParse(body);
    BOOL hold = NO;
    for (SGPBField *entity in request) {
        NSArray *ask = SGPBParse(entity.payload);
        NSString *uri = SGPBText(SGPBFirst(ask, 1));
        if ([uri isEqual:heldAlbumURI]) hold = YES;
        uint64_t kind = SGPBFirst(SGPBParse(SGPBFirst(ask, 2).payload), 1).varint;
        NSString *type = types[@(kind)];
        if (!type || !uri || !catalog[uri]) continue;
        if ([catalog[uri] isKindOfClass:NSData.class]) {
            NSData *reply = catalog[uri];
            dispatch_async(dispatch_get_main_queue(), ^{ done(reply, 200, nil); });
            return ^{ cancelledRelease = YES; };
        }
        if (!response.count) [response addObject:SGPBVarint(2, kind)];
        if (catalog[uri] == NSNull.null) {
            [response addObject:msg(3, @[msg(1, @[SGPBVarint(1, 404)]), SGPBString(2, uri)])];
            continue;
        }
        NSString *full = [@"type.googleapis.com/spotify.metadata." stringByAppendingString:type];
        [response addObject:msg(3, @[msg(1, @[SGPBVarint(1, 200)]), SGPBString(2, uri),
                                     msg(3, @[SGPBString(1, full), msg(2, catalog[uri])])])];
    }
    NSData *data = SGPBSerialize(@[msg(2, response)]);
    NSInteger status = request.count > 100 ? 413 : response.count ? 200 : 503;
    dispatch_block_t deliver = ^{ done(data, status, nil); };
    if (hold) deliverAlbum = deliver;
    else dispatch_async(dispatch_get_main_queue(), deliver);
    return ^{ cancelledRelease = YES; };
}

@interface ReleaseFixture : SGTrackReleasesSheet
@property (nonatomic, copy) dispatch_block_t dismissed;
@end
@implementation ReleaseFixture
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(dispatch_block_t)completion {
    self.dismissed = completion;
}
@end

static NSString *statusFor(ReleaseFixture *sheet) {
    UIView *header = [sheet tableView:sheet.tableView viewForHeaderInSection:0];
    UILabel *label = (id)SGFirstView(header, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && ((UILabel *)view).text.length;
    });
    return label.text;
}

static ReleaseFixture *releaseSheet(NSString *uri) {
    ReleaseFixture *sheet = [[ReleaseFixture alloc] initWithTrack:uri];
    [sheet loadViewIfNeeded];
    sheet.view.traitOverrides.displayScale = 2;
    return sheet;
}

static void checkFailedPages(dispatch_block_t done) {
    NSArray *single = @[gid(3), SGPBString(2, @"Single")];
    SGPBField *code = msg(10, @[SGPBString(1, @"isrc"), SGPBString(2, @"USRC17607839")]);
    NSArray *source = @[gid(1), msg(4, @[gid(2)]), code, msg(3, single)];
    NSArray *artist = @[gid(2), msg(5, @[msg(1, @[gid(4)]), msg(1, @[gid(5)])])];
    NSString *album = @"spotify:album:0000000000000000000004";
    NSString *candidate = @"spotify:track:0000000000000000000009";
    SGPBField *unavailable = msg(1, @[SGPBVarint(1, 500)]);
    catalog = @{releaseTrack:source, releaseArtist:artist,
                album:SGPBSerialize(@[msg(2, @[SGPBVarint(2, 9), unavailable])])};
    ReleaseFixture *albums = releaseSheet(releaseTrack);
    HarnessWhen(@"album provider failure", ^BOOL{ return ![statusFor(albums) isEqual:@"Searching…"]; }, ^{
        check([albums.tableView numberOfRowsInSection:0] == 1 && albums.navigationItem.rightBarButtonItem,
              @"AlbumV4 provider 500 retains current release and offers Retry");
        catalog = @{releaseTrack:source, releaseArtist:artist,
                    album:@[gid(4), SGPBString(2, @"Album"), msg(11, @[msg(3, @[code])])],
                    @"spotify:album:0000000000000000000005":@[gid(5), SGPBString(2, @"Hits"), msg(11, @[msg(3, @[gid(9)])])],
                    candidate:SGPBSerialize(@[msg(2, @[SGPBVarint(2, 10), unavailable])])};
        ReleaseFixture *tracks = releaseSheet(releaseTrack);
        HarnessWhen(@"track provider failure", ^BOOL{ return ![statusFor(tracks) isEqual:@"Searching…"]; }, ^{
            check([tracks.tableView numberOfRowsInSection:0] == 2 && tracks.navigationItem.rightBarButtonItem,
                  @"TrackV4 provider 500 retains current and confirmed releases and offers Retry");
            catalog = @{releaseTrack:source, releaseArtist:artist, album:[NSData dataWithBytes:"\x12\x01\x80" length:3]};
            ReleaseFixture *malformed = releaseSheet(releaseTrack);
            HarnessWhen(@"malformed provider array", ^BOOL{ return ![statusFor(malformed) isEqual:@"Searching…"]; }, ^{
                check([statusFor(malformed) isEqual:@"Couldn’t finish checking releases."] && malformed.navigationItem.rightBarButtonItem,
                      @"malformed AlbumV4 reply offers Retry instead of an empty result");
                catalog = nil;
                done();
            });
        });
    });
}

static void checkReleaseText(UITableView *table, UIView *container, NSString *text, CGFloat pointSize, BOOL multiline) {
    __block UILabel *label = nil;
    UIView *duplicate = SGFirstView(container, ^BOOL(UIView *view) {
        if (view.hidden || ![view isKindOfClass:UILabel.class] || ![((UILabel *)view).text isEqual:text]) return NO;
        if (label) return YES;
        label = (UILabel *)view;
        return NO;
    });
    check(!duplicate, [NSString stringWithFormat:@"release text appears once: %@", text]);
    CGRect frame = [label convertRect:label.bounds toView:table];
    CGRect area = [container convertRect:container.bounds toView:table];
    UILabel *measure = [UILabel new];
    measure.font = label.font;
    measure.text = text;
    measure.numberOfLines = 0;
    measure.lineBreakMode = NSLineBreakByWordWrapping;
    CGSize needed = [measure sizeThatFits:CGSizeMake(frame.size.width, CGFLOAT_MAX)];
    CGFloat pixel = 1 / table.traitCollection.displayScale;
    check(label && !label.hidden && label.font.pointSize == pointSize && label.adjustsFontForContentSizeCategory &&
          CGRectContainsRect(table.bounds, frame) && CGRectContainsRect(area, frame) &&
          needed.width <= frame.size.width + pixel && needed.height <= frame.size.height + pixel &&
          (!multiline || needed.height >= 2 * label.font.lineHeight - pixel),
          [NSString stringWithFormat:@"release text fits: %@ %.1fpt adjusts %d frame %@ in %@ needs %@", text,
           label.font.pointSize, label.adjustsFontForContentSizeCategory,
           NSStringFromCGRect(frame), NSStringFromCGRect(area), NSStringFromCGSize(needed)]);
}

static void checkReleaseNotes(UITableView *table, NSString *status, BOOL multiline) {
    [table layoutIfNeeded];
    id<UITableViewDataSource> source = table.dataSource;
    check((![source respondsToSelector:@selector(tableView:titleForHeaderInSection:)] || ![source tableView:table titleForHeaderInSection:0]) &&
          (![source respondsToSelector:@selector(tableView:titleForFooterInSection:)] || ![source tableView:table titleForFooterInSection:0]),
          @"custom release notes supply no extra titles for UIKit to draw");
    checkReleaseText(table, [table headerViewForSection:0], status, 33, multiline);
    checkReleaseText(table, [table footerViewForSection:0],
                     @"Checks part of Spotify’s catalog, including singles by the track’s artists. If a recording code is missing, matches are based on title and artist.", 27, YES);
}

static void checkReleaseGroups(dispatch_block_t done) {
    SGPBField *code = msg(10, @[SGPBString(1, @"isrc"), SGPBString(2, @"USRC17607839")]);
    NSString *title = @"The Greatest Hits and Other Recordings from the Anniversary Edition";
    NSArray *hits = @[gid(3), SGPBString(2, title), SGPBVarint(4, 3), msg(6, @[SGPBVarint(1, 4048)])];
    NSString *other = @"spotify:track:0000000000000000000002";
    NSMutableDictionary *entries = [@{
        releaseTrack:@[gid(1), msg(4, @[gid(2)]), code, msg(3, hits)],
        other:@[gid(2), msg(4, @[gid(8)]), code, msg(3, hits)],
        @"spotify:album:0000000000000000000003":hits
    } mutableCopy];
    NSMutableArray *editions = [NSMutableArray array], *groups = [NSMutableArray array];
    for (unsigned index = 10; index < 52; index++) {
        NSString *uri = SGSpotifyURIFromGID([NSString stringWithFormat:@"%032x", index], @"album");
        entries[uri] = @[gid(index), SGPBString(2, @"Other")];
        SGPBField *item = msg(1, @[gid(index)]);
        if (index < 40) [editions addObject:item];
        else [groups addObject:msg(5, @[item])];
    }
    [groups insertObject:msg(5, editions) atIndex:0];
    entries[@"spotify:artist:0000000000000000000008"] = [@[gid(8)] arrayByAddingObjectsFromArray:groups];
    [groups addObject:msg(5, @[msg(1, @[gid(52)])])];
    entries[releaseArtist] = [@[gid(2)] arrayByAddingObjectsFromArray:groups];
    entries[@"spotify:album:000000000000000000000Q"] =
        @[gid(52), SGPBString(2, @"Older album"), msg(11, @[msg(3, @[code])])];
    catalog = entries;
    ReleaseFixture *deep = releaseSheet(releaseTrack), *limited = releaseSheet(other);
    UIWindow *window = [UIWindow new];
    window.traitOverrides.displayScale = 2;
    window.traitOverrides.userInterfaceIdiom = UIUserInterfaceIdiomPhone;
    limited.view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityLarge;
    [window addSubview:limited.view];
    limited.view.frame = CGRectMake(0, 0, 300, 2000);
    [limited.view updateTraitsIfNeeded];
    checkReleaseNotes(limited.tableView, @"Searching…", NO);
    HarnessWhen(@"group-first and truncated release shelves", ^BOOL{
        return ![statusFor(deep) isEqual:@"Searching…"] && ![statusFor(limited) isEqual:@"Searching…"];
    }, ^{
        UITableView *table = deep.tableView;
        UIListContentConfiguration *row = [table numberOfRowsInSection:0] == 2 ?
            (id)[deep tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]].contentConfiguration : nil;
        check([row.text isEqual:@"Older album"] && !statusFor(deep) && !deep.navigationItem.rightBarButtonItem,
              @"an older primary album is found past 30 editions of a newer group");
        NSString *partial = @"No other matches found. Only part of the catalog was checked.";
        check([limited.tableView numberOfRowsInSection:0] == 1 && !limited.navigationItem.rightBarButtonItem &&
              [statusFor(limited) isEqual:partial],
              @"truncated current-only shelf reports partial coverage without Retry");
        checkReleaseNotes(limited.tableView, partial, YES);
        CGRect expanded = limited.tableView.frame;
        CGRect header = [limited.tableView rectForHeaderInSection:0];
        CGRect footer = [limited.tableView rectForFooterInSection:0];
        limited.tableView.frame = CGRectMake(0, 0, expanded.size.width, CGRectGetMinY(footer));
        [limited.tableView layoutIfNeeded];
        limited.tableView.frame = expanded;
        checkReleaseNotes(limited.tableView, partial, YES);
        check(CGRectEqualToRect(header, [limited.tableView rectForHeaderInSection:0]) &&
              CGRectEqualToRect(footer, [limited.tableView rectForFooterInSection:0]),
              @"release notes retain their positions after collapsing and expanding the sheet");
        UITableViewCell *cell = [limited.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        checkReleaseText(limited.tableView, cell, title, 33, YES);
        checkReleaseText(limited.tableView, cell, @"Current release · Compilation · 2024", 30, YES);
        [limited.view removeFromSuperview];
        window.hidden = YES;
        checkFailedPages(done);
    });
}

static void checkReleaseBudget(dispatch_block_t done) {
    SGPBField *code = msg(10, @[SGPBString(1, @"isrc"), SGPBString(2, @"USRC17607839")]);
    SGPBField *song = SGPBString(2, @"Rewind featuring bladee");
    NSMutableDictionary *entries = [NSMutableDictionary dictionary];
    NSMutableArray *source = [@[gid(1), song, code] mutableCopy];
    NSMutableArray *sparse = [NSMutableArray array];
    for (unsigned i = 1000; i < 4000; i++) {
        [sparse addObject:msg(3, @[gid(i)])];
        entries[SGSpotifyTrackURIFromGID([NSString stringWithFormat:@"%032x", i])] = NSNull.null;
    }
    for (unsigned credit = 2; credit < 5; credit++) {
        [source addObject:msg(4, @[gid(credit)])];
        NSMutableArray *artist = [NSMutableArray arrayWithObject:gid(credit)];
        for (unsigned i = 0; i < 100; i++) {
            unsigned index = credit * 100 + i;
            [artist addObject:msg(6, @[msg(1, @[gid(index)])])];
            entries[SGSpotifyURIFromGID([NSString stringWithFormat:@"%032x", index], @"album")] =
                i == 0 && credit == 2 ? @[gid(index), SGPBString(2, @"Anthology"), msg(11, sparse)] : NSNull.null;
        }
        if (credit != 3) {
            NSArray *single = @[gid(credit), song, SGPBVarint(4, 2), msg(6, @[SGPBVarint(1, credit == 2 ? 4048 : 4050)])];
            [artist addObject:msg(6, @[msg(1, @[gid(credit * 100)]), msg(1, single)])];
            entries[SGSpotifyURIFromGID([NSString stringWithFormat:@"%032x", credit], @"album")] =
                [single arrayByAddingObject:msg(11, @[msg(3, @[code])])];
        }
        entries[SGSpotifyURIFromGID([NSString stringWithFormat:@"%032x", credit], @"artist")] = artist;
    }
    entries[releaseTrack] = source;
    catalog = entries;
    releaseRequests = 0;
    __block BOOL finished = NO;
    SGTrackReleases *lookup = [[SGTrackReleases alloc] initWithTrack:releaseTrack completion:^(NSArray *rows, BOOL failed, BOOL truncated) {
        check(!failed && truncated && releaseRequests <= 26 &&
              [[rows valueForKey:@"uri"] isEqual:@[@"spotify:album:0000000000000000000002", @"spotify:album:0000000000000000000004"]],
              [NSString stringWithFormat:@"bounded multi-artist lookup retains deep lead and collaborator singles: %lu requests, truncated=%d",
                                         (unsigned long)releaseRequests, truncated]);
        finished = YES;
    }];
    HarnessWhen(@"bounded release lookup", ^BOOL{ return lookup && finished; }, ^{ checkReleaseGroups(done); });
}

static void checkReleaseEditions(dispatch_block_t done) {
    SGPBField *code = msg(10, @[SGPBString(1, @"isrc"), SGPBString(2, @"USRC17607839")]);
    SGPBField *song = SGPBString(2, @"Rewind featuring bladee");
    SGPBField *artist = msg(4, @[gid(2)]), *guest = msg(4, @[gid(8)]);
    SGPBField *disc = msg(11, @[msg(3, @[code])]);
    SGPBField *year = msg(6, @[SGPBVarint(1, 4048), SGPBVarint(2, 20), SGPBVarint(3, 22)]);
    NSString *title = @"Brat and it’s completely different but also still brat";
    SGPBField *linkedCover = msg(9, @[SGPBBytes(1, [NSData dataWithBytes:"01234567890123456789" length:20])]);
    SGPBField *groupCover = msg(9, @[SGPBBytes(1, [NSData dataWithBytes:"98765432109876543210" length:20])]);
    NSArray *current = @[gid(3), SGPBString(2, title), SGPBVarint(4, 1),
                         msg(6, @[SGPBVarint(1, 4048), SGPBVarint(2, 20), SGPBVarint(3, 28)])];
    NSMutableDictionary *entries = [@{
        releaseTrack:@[gid(1), song, artist, guest, code, msg(3, current), msg(13, @[gid(9)])],
        @"spotify:track:0000000000000000000009":@[gid(9), code, msg(3, @[gid(4)])],
        @"spotify:album:0000000000000000000003":current,
        @"spotify:album:0000000000000000000004":@[gid(4), SGPBString(2, title), SGPBVarint(4, 1), year, linkedCover],
        @"spotify:album:0000000000000000000005":@[gid(5), SGPBString(2, @" BRAT  and it's completely different but also still brat "),
                                                SGPBVarint(4, 1), year, groupCover, disc],
        @"spotify:album:0000000000000000000006":@[gid(6), SGPBString(2, [title stringByAppendingString:@" (Deluxe)"]), SGPBVarint(4, 1), year, disc],
        @"spotify:album:0000000000000000000007":@[gid(7), SGPBString(2, title), SGPBVarint(4, 2), year, disc],
        @"spotify:album:000000000000000000000q":@[gid(26), SGPBString(2, title), SGPBVarint(4, 1), msg(6, @[SGPBVarint(1, 4050)]), disc],
        @"spotify:artist:0000000000000000000008":@[gid(8), msg(6, @[msg(1, @[gid(10)])])],
        @"spotify:album:000000000000000000000a":@[gid(10), song, SGPBVarint(4, 2), year, msg(11, @[msg(3, @[gid(11)])])],
        @"spotify:track:000000000000000000000b":@[gid(11), song, guest, artist]
    } mutableCopy];
    NSMutableArray *lead = [@[gid(2), msg(5, @[msg(1, @[gid(5)]), msg(1, current), msg(1, @[gid(6)]), msg(1, @[gid(26)])])] mutableCopy];
    for (unsigned index = 12; index < 25; index++) {
        entries[SGSpotifyURIFromGID([NSString stringWithFormat:@"%032x", index], @"album")] = @[gid(index), SGPBString(2, @"Other")];
        [lead addObject:msg(6, @[msg(1, @[gid(index)])])];
    }
    [lead addObject:msg(6, @[msg(1, @[gid(25)]), msg(1, @[gid(7)])])];
    entries[@"spotify:album:000000000000000000000p"] = NSNull.null;
    entries[releaseArtist] = lead;
    catalog = entries;
    ReleaseFixture *sheet = releaseSheet(releaseTrack);
    HarnessWhen(@"regional editions and singles", ^BOOL{ return ![statusFor(sheet) isEqual:@"Searching…"]; }, ^{
        UITableView *table = sheet.tableView;
        NSMutableArray *rows = [NSMutableArray array];
        for (NSInteger i = 0; i < [table numberOfRowsInSection:0]; i++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:i inSection:0];
            UIListContentConfiguration *row = (id)[sheet tableView:table cellForRowAtIndexPath:path].contentConfiguration;
            [rows addObject:@[row.text ?: @"", row.secondaryText ?: @""]];
        }
        check([rows isEqual:@[@[title, @"Current release · Album · 2024"], @[[title stringByAppendingString:@" (Deluxe)"], @"Album · 2024"],
                              @[title, @"Album · 2025"], @[title, @"Single · 2024"], @[@"Rewind featuring bladee", @"Single · 2024"]]] && !statusFor(sheet),
              [NSString stringWithFormat:@"different covers and title variants collapse, keeping current, Deluxe, distinct year and singles: %@", rows]);
        checkReleaseBudget(done);
    });
}

static void checkRecordingLinks(dispatch_block_t done) {
    SGPBField *artist = msg(4, @[gid(2), SGPBString(2, @"Artist")]);
    SGPBField *code = msg(10, @[SGPBString(1, @"isrc"), SGPBString(2, @"USRC17607839")]);
    NSString *canonical = @"spotify:track:0000000000000000000009";
    NSArray *album = @[gid(3), SGPBString(2, @"Hits")];
    catalog = @{
        releaseTrack:@[gid(1), SGPBString(2, @"Song"), artist, code, msg(3, album),
                       msg(13, @[gid(10)]), msg(13, @[gid(10)]), msg(13, @[gid(11)]), msg(13, @[gid(1)]), SGPBString(36, canonical)],
        releaseArtist:@[gid(2)],
        canonical:@[gid(9), code, msg(3, @[gid(4)]), msg(13, @[gid(12)])],
        @"spotify:track:000000000000000000000a":@[gid(10), SGPBString(2, @" SONG "), artist, msg(3, @[gid(5), SGPBString(2, @"Single")])],
        @"spotify:track:000000000000000000000b":@[gid(11), SGPBString(2, @"Song"), artist, msg(3, @[gid(6)]),
            msg(10, @[SGPBString(1, @"isrc"), SGPBString(2, @"USRC17607838")])],
        @"spotify:track:000000000000000000000c":@[gid(12), code, msg(3, @[gid(7)])],
        @"spotify:album:0000000000000000000003":album,
        @"spotify:album:0000000000000000000004":@[gid(4), SGPBString(2, @"Off-shelf album"), SGPBVarint(4, 1), msg(6, @[SGPBVarint(1, 4024)])],
        @"spotify:album:0000000000000000000005":@[gid(5), SGPBString(2, @"Single"), SGPBVarint(4, 2), msg(6, @[SGPBVarint(1, 4026)])],
        @"spotify:album:0000000000000000000006":@[gid(6), SGPBString(2, @"Conflicting recording")],
        @"spotify:album:0000000000000000000007":@[gid(7), SGPBString(2, @"Second hop")]
    };
    ReleaseFixture *sheet = releaseSheet(releaseTrack);
    HarnessWhen(@"recording-linked releases", ^BOOL{ return ![statusFor(sheet) isEqual:@"Searching…"]; }, ^{
        NSMutableDictionary *visible = [NSMutableDictionary dictionary];
        UITableView *table = sheet.tableView;
        for (NSInteger i = 0; i < [table numberOfRowsInSection:0]; i++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:i inSection:0];
            UIListContentConfiguration *row = (id)[sheet tableView:table cellForRowAtIndexPath:path].contentConfiguration;
            visible[row.text ?: @""] = row.secondaryText ?: @"";
        }
        check([table numberOfRowsInSection:0] == 3 && !statusFor(sheet) && !sheet.navigationItem.rightBarButtonItem &&
              [visible isEqual:@{@"Hits":@"Current release", @"Off-shelf album":@"Album · 2012", @"Single":@"Single · 2013"}],
              [NSString stringWithFormat:@"verified canonical and alternate releases hydrate off-shelf without conflicts or recursion: %@", visible]);
        checkReleaseEditions(done);
    });
}

static void checkSparseReleases(dispatch_block_t done) {
    NSString *original = @"spotify:track:0000000000000000000040";
    NSString *compilation = @"spotify:track:0000000000000000000041";
    SGPBField *artist = msg(4, @[gid(2), SGPBString(2, @"Artist")]);
    SGPBField *code = msg(10, @[SGPBString(1, @"isrc"), SGPBString(2, @"USRC17607839")]);
    NSArray *album = @[gid(3), SGPBString(2, @"Original"), SGPBVarint(4, 1)];
    NSArray *hits = @[gid(4), SGPBString(2, @"Hits"), SGPBVarint(4, 3)];
    NSMutableDictionary *entries = [@{
        original:@[gid(248), SGPBString(2, @"Song (feat. Guest)"), artist, code, msg(3, album)],
        compilation:@[gid(249), SGPBString(2, @"Song"), artist, code, msg(3, hits)],
        releaseArtist:@[gid(2), msg(5, @[msg(1, album)]), msg(7, @[msg(1, hits)]),
            msg(8, @[msg(1, @[gid(5)]), msg(1, @[gid(6)]), msg(1, @[gid(7)]), msg(1, @[gid(8)])])],
        @"spotify:album:0000000000000000000003":[album arrayByAddingObject:msg(11, @[msg(3, @[gid(248)])])],
        @"spotify:album:0000000000000000000004":[hits arrayByAddingObject:msg(11, @[msg(3, @[gid(249)])])],
        @"spotify:album:0000000000000000000006":NSNull.null,
        @"spotify:album:0000000000000000000007":@[gid(7), SGPBString(2, @"Empty"), msg(11, @[])]
    } mutableCopy];
    NSMutableArray *tracks = [NSMutableArray array];
    for (unsigned index = 1; index <= 210; index++) {
        [tracks addObject:msg(3, @[gid(index)])];
        NSString *uri = SGSpotifyTrackURIFromGID([NSString stringWithFormat:@"%032x", index]);
        if (index != 10) entries[uri] = @[gid(index), SGPBString(2, @"Other")];
    }
    entries[@"spotify:album:0000000000000000000005"] = @[gid(5), SGPBString(2, @"Anthology"), msg(11, tracks)];
    catalog = entries;
    ReleaseFixture *fromAlbum = releaseSheet(original);
    ReleaseFixture *fromHits = releaseSheet(compilation);
    HarnessWhen(@"sparse discography in both directions", ^BOOL{
        return ![statusFor(fromAlbum) isEqual:@"Searching…"] && ![statusFor(fromHits) isEqual:@"Searching…"];
    }, ^{
        for (ReleaseFixture *sheet in @[fromAlbum, fromHits]) {
            NSMutableArray *titles = [NSMutableArray array];
            for (NSInteger row = 0; row < [sheet.tableView numberOfRowsInSection:0]; row++) {
                NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:0];
                UIListContentConfiguration *content = (id)[sheet tableView:sheet.tableView cellForRowAtIndexPath:path].contentConfiguration;
                [titles addObject:content.text ?: @""];
            }
            NSArray *expected = sheet == fromAlbum ? @[@"Original", @"Hits"] : @[@"Hits", @"Original"];
            check([titles isEqual:expected], [NSString stringWithFormat:@"GID-only matches past two full pages from %@: %@", expected.firstObject, titles]);
            check(!statusFor(sheet) && !sheet.navigationItem.rightBarButtonItem,
                  @"unavailable catalog entries and empty discs do not trigger Retry");
        }
        checkRecordingLinks(done);
    });
}

static void checkReleases(dispatch_block_t done) {
    SGPBField *artist = msg(4, @[gid(2), SGPBString(2, @"Artist")]);
    SGPBField *code = msg(10, @[SGPBString(1, @"ISRC"), SGPBString(2, @"USRC17607839")]);
    NSArray *single = @[gid(3), SGPBString(2, @"Single edition"), SGPBVarint(4, 2), msg(6, @[SGPBVarint(1, 4048)])];
    NSArray *source = @[gid(1), SGPBString(2, @"Café"), artist, code, msg(3, single)];
    NSArray *sparse = @[gid(9), SGPBString(2, @" CAFE ")];
    NSArray *album = @[gid(4), SGPBString(2, @"Deluxe"), SGPBVarint(4, 1),
                       msg(11, @[msg(3, @[gid(8), SGPBString(2, @"Other"), code])])];
    NSArray *compilation = @[gid(5), SGPBString(2, @"Hits"), SGPBVarint(4, 3), msg(11, @[msg(3, sparse)])];
    NSArray *wrong = @[gid(6), SGPBString(2, @"Different recording"), msg(11, @[msg(3, @[gid(7), SGPBString(2, @"Café"), artist,
        msg(10, @[SGPBString(1, @"isrc"), SGPBString(2, @"USRC17607838")])])])];
    NSArray *cover = @[gid(10), SGPBString(2, @"Cover"), msg(11, @[msg(3, @[SGPBString(2, @"Café"), gid(11)])])];
    NSArray *group = @[msg(1, @[gid(3)]), msg(1, @[gid(4)]), msg(1, @[gid(6)])];
    catalog = @{releaseTrack:source,
        releaseArtist:@[gid(2), msg(5, group), msg(6, group), msg(7, @[msg(1, @[gid(5)])]), msg(8, @[msg(1, @[gid(10)])])],
        @"spotify:album:0000000000000000000003":single, @"spotify:album:0000000000000000000004":album,
        @"spotify:album:0000000000000000000005":compilation, @"spotify:album:0000000000000000000006":wrong,
        @"spotify:album:000000000000000000000a":cover, @"spotify:track:0000000000000000000009":[sparse arrayByAddingObject:artist],
        @"spotify:track:000000000000000000000b":@[gid(11), SGPBString(2, @"Café"), msg(4, @[gid(12), SGPBString(2, @"Other artist")])]};
    ReleaseFixture *sheet = releaseSheet(releaseTrack);
    check([statusFor(sheet) isEqual:@"Searching…"], @"release list starts loading");
    HarnessWhen(@"release results", ^BOOL{ return ![statusFor(sheet) isEqual:@"Searching…"]; }, ^{
        UITableView *table = sheet.tableView;
        NSMutableArray *titles = [NSMutableArray array], *details = [NSMutableArray array];
        for (NSInteger i = 0; i < [table numberOfRowsInSection:0]; i++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:i inSection:0];
            UIListContentConfiguration *row = (id)[sheet tableView:table cellForRowAtIndexPath:path].contentConfiguration;
            [titles addObject:row.text ?: @""];
            [details addObject:row.secondaryText ?: @""];
        }
        check([titles isEqual:@[@"Single edition", @"Deluxe", @"Hits"]] && !statusFor(sheet),
              [NSString stringWithFormat:@"unique albums, ISRC first, normalized fallback without covers or conflicting ISRCs: %@", titles]);
        check([details isEqual:@[@"Current release · Single · 2024", @"Album", @"Compilation"]], @"current release, type and year");
        if (titles.count > 1) {
            [sheet tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
            check(!openedAlbum && sheet.dismissed, @"wait for release sheet dismissal");
            if (sheet.dismissed) sheet.dismissed();
            check([openedAlbum.absoluteString isEqual:@"spotify:album:0000000000000000000004"], @"dispatch selected album URI");
        }
        catalog = @{};
        ReleaseFixture *failedSheet = releaseSheet(releaseTrack);
        HarnessWhen(@"release request error", ^BOOL{ return failedSheet.navigationItem.rightBarButtonItem != nil; }, ^{
            check([statusFor(failedSheet) isEqual:@"Couldn’t finish checking releases."], @"failure offers retry, not empty state");
            catalog = @{releaseTrack:source, releaseArtist:@[gid(2)], @"spotify:album:0000000000000000000003":single};
            UIBarButtonItem *retry = failedSheet.navigationItem.rightBarButtonItem;
            [UIApplication.sharedApplication sendAction:retry.action to:retry.target from:retry forEvent:nil];
            HarnessWhen(@"single release after retry", ^BOOL{ return [statusFor(failedSheet) isEqual:@"No other releases found."]; }, ^{
                check([failedSheet.tableView numberOfRowsInSection:0] == 1 && !failedSheet.navigationItem.rightBarButtonItem,
                      @"untruncated current-only release has no Retry");
                catalog = @{releaseTrack:@[gid(1), artist, code], releaseArtist:@[gid(2)]};
                ReleaseFixture *empty = releaseSheet(releaseTrack);
                HarnessWhen(@"empty release list", ^BOOL{ return [statusFor(empty) isEqual:@"No matching releases found."]; }, ^{
                    check([empty.tableView numberOfRowsInSection:0] == 0, @"no fabricated result without an album");
                    ReleaseFixture *cancel = releaseSheet(releaseTrack);
                    cancelledRelease = NO;
                    [cancel viewDidDisappear:NO];
                    check(cancelledRelease, @"closing the sheet cancels the active request");
                    checkSparseReleases(done);
                });
            });
        });
    });
}
