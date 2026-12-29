#import "../harness-wait.h"
#import "Shared/ArtistProfile/SGArtistProfileStore.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import <objc/runtime.h>

BOOL SGRedesignedUI(void) { return NO; }
NSString *SGAlbumCoverImageKey(id value) { return nil; }
NSString *SGAlbumCoverStillToken(NSString *uri) { return nil; }
NSURL *SGAlbumCoverStillURL(NSString *uri) { return nil; }
void SGAlbumCoverListRequested(void) { HARNESS_FAIL(@"Native album lookup"); }

NSNotificationName const SGScopedHeadersDidChange = @"fixture.headers";
static BOOL headersReady;
static BOOL refused, recoveredNetwork;
SGAccountScope *SGSpclientHeaderAccount(void) { return headersReady ? SGAccountScope.current : nil; }

static SGPBField *message(uint32_t number, NSArray *fields) {
    return SGPBBytes(number, SGPBSerialize(fields));
}
dispatch_block_t SGSpotifyMetadataRequestAllowConstrained(NSString *path, NSData *body, BOOL allow, SGSpotifyMetadataReply done) {
    HARNESS_CHECK(headersReady && SGAccountScope.current && [path isEqual:@"/extended-metadata/v0/extended-metadata"]);
    NSArray *entity = SGPBParse(SGPBFirst(SGPBParse(body), 2).payload);
    NSString *uri = SGPBText(SGPBFirst(entity, 1));
    if ([uri isEqual:@"spotify:artist:0000000000000000000002"]) {
        done(nil, 404, nil);
        return ^{};
    }
    HARNESS_CHECK([uri isEqual:@"spotify:artist:0123456789abcdefghijkl"] &&
        SGPBFirst(SGPBParse(SGPBFirst(entity, 2).payload), 1).varint == 8);
    if (!refused) {
        done(nil, 401, nil);
        dispatch_async(dispatch_get_main_queue(), ^{ refused = YES; });
        return ^{};
    }
    if (!recoveredNetwork) {
        recoveredNetwork = YES;
        done(nil, 0, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]);
        return ^{};
    }
    NSData *gid = [NSData dataWithBytes:(uint8_t[]){0,0x8c,0x26,0xcd,0xa8,0xeb,0x39,0x8b,0xc8,0x6b,0x9f,0x94,0xfa,9,0x3c,0x79} length:16];
    NSData *portrait = [NSData dataWithBytes:(uint8_t[20]){0xab,0x67,0x61,0x61,0,0,0,1,0x42} length:20];
    SGPBField *artist = message(2, @[SGPBBytes(1, gid), message(17, @[message(1, @[SGPBBytes(1, portrait)])])]);
    SGPBField *entry = message(3, @[message(1, @[SGPBVarint(1, 200)]), SGPBString(2, uri),
        message(3, @[SGPBString(1, @"type.googleapis.com/spotify.metadata.Artist"), artist])]);
    NSData *reply = SGPBSerialize(@[message(2, @[SGPBVarint(2, 8), entry])]);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ done(reply, 200, nil); });
    return ^{};
}

@interface SPTImageLoaderImplementation : NSObject
@property (nonatomic, strong) UIImage *delivered;
@end
@implementation SPTImageLoaderImplementation
- (void)dispatchSuccessCallbackWithImage:(UIImage *)image forURL:(NSURL *)url startTime:(id)start context:(id)context {
    self.delivered = image;
}
@end

static UIImage *stockImage(BOOL circular) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    format.opaque = !circular;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(48, 48) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        if (circular) [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, 48, 48)] addClip];
        [ctx fillRect:CGRectMake(0, 0, 48, 48)];
    }];
}

static UIImage *deliver(NSString *url) {
    SPTImageLoaderImplementation *loader = [SPTImageLoaderImplementation new];
    UIImage *stock = stockImage(NO);
    [loader dispatchSuccessCallbackWithImage:stock forURL:[NSURL URLWithString:url] startTime:nil context:nil];
    HARNESS_CHECK(loader.delivered == stock);
    return stock;
}

UIImageView *avatarRow(UIView *parent) {
    UIImageView *host = [[UIImageView alloc] initWithImage:deliver(@"spotify:image:ab6761610000e5eb420000000000000000000000")];
    [parent addSubview:host];
    return host;
}

@interface NativeImageHeaderView : UIView @end
@implementation NativeImageHeaderView @end
@interface RedesignedHeaderContainer : UIView @end
@implementation RedesignedHeaderContainer @end

static void checkClippedAvatar(UIView *page, UIImage *portrait) {
    UIView *clip = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 24, 24)];
    clip.clipsToBounds = YES;
    clip.layer.cornerRadius = 12;
    [page addSubview:clip];
    UIImageView *face = [[UIImageView alloc] initWithFrame:clip.bounds];
    face.contentMode = UIViewContentModeScaleAspectFill;
    face.image = portrait;
    [clip addSubview:face];
    HARNESS_AWAIT(face.subviews.count);
    face.frame = CGRectMake(-4, 0, 32, 24);
    [face layoutIfNeeded];
    HARNESS_CHECK(face.subviews.count && CGRectEqualToRect(face.subviews.firstObject.frame, CGRectMake(4, 0, 24, 24)));
    face.image = deliver(@"spotify:image:ab67616d0000b273420000000000000000000000");
    HARNESS_CHECK(!face.subviews.count);
    face.image = portrait;
    HARNESS_AWAIT(face.subviews.count);
    for (UIView *hero in @[[NativeImageHeaderView new], [RedesignedHeaderContainer new]]) {
        [page addSubview:hero];
        [clip removeFromSuperview];
        [hero addSubview:clip];
        [face layoutIfNeeded];
        HARNESS_CHECK(!face.subviews.count);
        [hero removeFromSuperview];
    }
    puts("PASS clipped portrait resize, reuse and Native/Redesign header exclusion");
}

@interface ProfileImageHolder : UIView
- (void)display:(NSURL *)url loaded:(NSURL *)loaded;
- (void)displayRow:(NSURL *)url;
@property(nonatomic, readonly) UIImageView *bitmap;
@end

static uint8_t channelAt(UIView *view, CGFloat x, CGFloat y, NSUInteger channel) {
    uint8_t pixel[4] = {};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(context, -x, -y);
    [view.layer renderInContext:context];
    CGContextRelease(context);
    CGColorSpaceRelease(rgb);
    return pixel[channel];
}

static uint8_t alphaAt(UIView *view, CGFloat x, CGFloat y) {
    return channelAt(view, x, y, 3);
}

@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end

@interface ProfileStats : NSObject
+ (NSArray<UICollectionViewCell *> *)topArtistCells:(UICollectionViewCell *(^)(void))makeCell uri:(NSURL *)uri;
+ (void)configurePlaceholder:(UICollectionViewCell *)cell uri:(NSURL *)uri;
+ (void)configure:(UICollectionViewCell *)cell uri:(NSURL *)uri blurred:(BOOL)blurred;
@end

static UIImageView *statsPortrait(UICollectionViewCell *cell) {
    for (UIView *view in cell.subviews)
        if ([view isKindOfClass:UIImageView.class]) return (UIImageView *)view;
    return nil;
}

@interface StatsRows : NSObject <UICollectionViewDataSource>
@property(nonatomic, strong) NSURL *selected;
@property(nonatomic, strong) NSHashTable *dequeued;
@property(nonatomic) BOOL reused;
@end

@implementation StatsRows
- (NSInteger)collectionView:(UICollectionView *)collection numberOfItemsInSection:(NSInteger)section {
    return 10;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)collection cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [collection dequeueReusableCellWithReuseIdentifier:@"artist" forIndexPath:path];
    if ([self.dequeued containsObject:cell]) self.reused = YES;
    [self.dequeued addObject:cell];
    NSURL *uri = path.item == 0 ? self.selected : [NSURL URLWithString:@"spotify:artist:1123456789abcdefghijkl"];
    [ProfileStats configure:cell uri:uri blurred:NO];
    return cell;
}
@end

static void checkStatsScroll(UIView *page, NSURL *selected) {
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.itemSize = CGSizeMake(320, 112);
    layout.minimumLineSpacing = 0;
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 112) collectionViewLayout:layout];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.prefetchingEnabled = NO;
    [list registerClass:_TtC12Element_List18CollectionViewCell.class forCellWithReuseIdentifier:@"artist"];
    StatsRows *rows = [StatsRows new];
    rows.selected = selected;
    rows.dequeued = [NSHashTable weakObjectsHashTable];
    list.dataSource = rows;
    [page addSubview:list];
    NSIndexPath *first = [NSIndexPath indexPathForItem:0 inSection:0];
    HARNESS_AWAIT(statsPortrait([list cellForItemAtIndexPath:first]));
    for (NSNumber *item in @[@4, @9]) {
        NSIndexPath *path = [NSIndexPath indexPathForItem:item.integerValue inSection:0];
        [list scrollToItemAtIndexPath:path atScrollPosition:UICollectionViewScrollPositionTop animated:NO];
        HARNESS_AWAIT([list.indexPathsForVisibleItems containsObject:path]);
        HARNESS_CHECK(!statsPortrait([list cellForItemAtIndexPath:path]));
    }
    [list scrollToItemAtIndexPath:first atScrollPosition:UICollectionViewScrollPositionTop animated:NO];
    HARNESS_AWAIT(statsPortrait([list cellForItemAtIndexPath:first]));
    HARNESS_CHECK(rows.reused);
    [list removeFromSuperview];
    puts("PASS Top artists collection scroll and same-size reuse");
}

static void checkTopArtists(UIView *page, NSString *artist) {
    UICollectionViewCell *cell = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:CGRectMake(16, 0, 358, 112)];
    [page addSubview:cell];
    NSURL *selected = [NSURL URLWithString:artist];
    checkStatsScroll(page, selected);
    [ProfileStats configure:cell uri:selected blurred:NO];
    HARNESS_AWAIT(statsPortrait(cell));
    UIImageView *overlay = statsPortrait(cell);
    HARNESS_CHECK(CGRectEqualToRect(overlay.frame, CGRectMake(28, 12, 88, 88)));
    HARNESS_CHECK(CGSizeEqualToSize(overlay.image.size, CGSizeMake(320, 640)));
    HARNESS_CHECK(alphaAt(overlay, 1, 1) == 0 && alphaAt(overlay, 44, 44) == 255);
    UIView *stock = [[UIView alloc] initWithFrame:cell.contentView.bounds];
    stock.backgroundColor = UIColor.redColor;
    [cell.contentView addSubview:stock];
    HARNESS_CHECK(channelAt(cell, 72, 56, 2) > 0);
    [overlay removeFromSuperview];
    [ProfileStats configure:cell uri:selected blurred:NO];
    HARNESS_CHECK(channelAt(cell, 72, 56, 2) > 0);
    [cell removeFromSuperview];
    HARNESS_CHECK(channelAt(cell, 72, 56, 2) == 0);
    [page addSubview:cell];
    HARNESS_AWAIT(channelAt(cell, 72, 56, 2) > 0);
    [stock removeFromSuperview];
    UIView *content = cell.contentView;
    NSURL *other = [NSURL URLWithString:@"spotify:artist:1123456789abcdefghijkl"];
    [ProfileStats configure:cell uri:other blurred:NO];
    HARNESS_CHECK(cell.contentView == content && !statsPortrait(cell));
    [cell prepareForReuse];
    [ProfileStats configure:cell uri:selected blurred:NO];
    HARNESS_CHECK(cell.window && cell.contentView == content);
    HARNESS_AWAIT(statsPortrait(cell));
    [ProfileStats configure:cell uri:selected blurred:YES];
    HARNESS_CHECK(!statsPortrait(cell));
    [ProfileStats configure:cell uri:selected blurred:NO];
    HARNESS_AWAIT(statsPortrait(cell));
    cell.contentConfiguration = UIListContentConfiguration.cellConfiguration;
    HARNESS_CHECK(!statsPortrait(cell));
    [ProfileStats configure:cell uri:selected blurred:NO];
    HARNESS_AWAIT(statsPortrait(cell));
    [cell prepareForReuse];
    HARNESS_CHECK(!statsPortrait(cell));
    [cell removeFromSuperview];
    NSArray<UICollectionViewCell *> *artists = [ProfileStats topArtistCells:^UICollectionViewCell *{
        return [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:cell.frame];
    } uri:selected];
    for (UICollectionViewCell *top in artists) {
        [page addSubview:top];
        HARNESS_AWAIT(statsPortrait(top));
        if (top == artists.lastObject) {
            id<UIContentConfiguration> original = top.contentConfiguration;
            [ProfileStats configurePlaceholder:top uri:selected];
            HARNESS_CHECK(!statsPortrait(top));
            top.contentConfiguration = original;
            HARNESS_AWAIT(statsPortrait(top));
        }
        [top prepareForReuse];
        HARNESS_CHECK(!statsPortrait(top));
        [top removeFromSuperview];
    }
    puts("PASS Top artists circular portrait, late content, re-entry, non-custom, blurred and reused rows");
}

static void checkArtistCells(UIView *page, NSURL *portrait) {
    NSURL *album = [NSURL URLWithString:@"spotify:image:ab67616d0000b273420000000000000000000000"];
    for (NSString *identifier in @[@"Encore.ImageView", @"Artwork.Row.Library", @"Components.UI.CardLibrary.Artwork"]) {
        BOOL stats = [identifier isEqual:@"Encore.ImageView"];
        BOOL list = [identifier isEqual:@"Artwork.Row.Library"];
        UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(0, 0, 128, 128)];
        [page addSubview:cell];
        ProfileImageHolder *holder = [[ProfileImageHolder alloc] initWithFrame:cell.bounds];
        holder.accessibilityIdentifier = identifier;
        [cell.contentView addSubview:holder];
        UIImageView *face = stats ? [UIImageView new] : holder.bitmap;
        face.frame = holder.bounds;
        [holder addSubview:face];
        if (stats) [holder display:portrait loaded:nil];
        else if (list) [holder displayRow:portrait];
        else [holder display:portrait loaded:nil];
        face.image = stockImage(YES);
        if (stats) {
            HARNESS_CHECK(!face.subviews.count);
            [holder display:portrait loaded:portrait];
            [face setNeedsLayout];
            [face layoutIfNeeded];
        }
        HARNESS_AWAIT(face.subviews.count);
        UIImageView *overlay = (id)face.subviews.firstObject;
        HARNESS_CHECK(CGSizeEqualToSize(overlay.image.size, CGSizeMake(320, 640)));
        HARNESS_CHECK(alphaAt(overlay, 1, 1) == 0 && alphaAt(overlay, 64, 64) == 255);
        if (list) [holder displayRow:album];
        else [holder display:album loaded:album];
        face.image = stockImage(NO);
        HARNESS_CHECK(!face.subviews.count);
        [cell removeFromSuperview];
    }
    puts("PASS late Encore portrait, Library list/grid portraits and album reuse");
}

static void checkHomeShortcut(UIView *page) {
    UIView *tile = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 175, 48)];
    tile.accessibilityIdentifier = @"Shortcut.Card.Home";
    [page addSubview:tile];
    UIView *clip = [[UIView alloc] initWithFrame:CGRectMake(5, 5, 38, 38)];
    clip.clipsToBounds = YES;
    clip.layer.cornerRadius = 7.6;
    [tile addSubview:clip];
    ProfileImageHolder *encore = [[ProfileImageHolder alloc] initWithFrame:CGRectMake(-3, -3, 44, 44)];
    encore.accessibilityIdentifier = @"Encore.ImageView";
    [clip addSubview:encore];
    UIImageView *face = [[UIImageView alloc] initWithFrame:encore.bounds];
    [encore addSubview:face];
    NSURL *url = [NSURL URLWithString:@"https://i.scdn.co/image/ab67616100005174420000000000000000000000?size=44"];
    [encore display:url loaded:url];
    face.image = stockImage(YES);
    HARNESS_AWAIT(face.subviews.count);
    UIImageView *overlay = (id)face.subviews.firstObject;
    HARNESS_CHECK(CGSizeEqualToSize(overlay.image.size, CGSizeMake(320, 640)) &&
                  CGRectEqualToRect(overlay.frame, CGRectMake(3, 3, 38, 38)));
    HARNESS_CHECK(alphaAt(overlay, 1, 1) == 0 && alphaAt(overlay, 19, 19) == 255);
    face.image = stockImage(NO);
    HARNESS_CHECK(alphaAt(face.subviews.firstObject, 1, 1) == 255);
    for (NSString *cover in @[@"https://i.scdn.co/image/ab67616d00005174420000000000000000000000?size=44",
                               @"spotify:mosaic:ab67616100005174420000000000000000000000",
                               @"spotify:image:ab67616100005174420000000000000000000000f"]) {
        NSURL *replacement = [NSURL URLWithString:cover];
        [encore display:replacement loaded:replacement];
        face.image = [UIImage imageWithCGImage:deliver(cover).CGImage];
        HARNESS_CHECK(!face.subviews.count);
    }
    [tile removeFromSuperview];
    puts("PASS circular Home shortcut portrait, square and non-portrait reuse");
}

void checkAvatars(UIImageView *liked, NSString *artist, NSURL *file) {
    Method prepare = class_getInstanceMethod(UIImage.class, @selector(imageByPreparingThumbnailOfSize:));
    IMP originalPrepare = method_getImplementation(prepare);
    IMP observed = imp_implementationWithBlock(^UIImage *(UIImage *image, CGSize size) {
        HARNESS_CHECK(!NSThread.isMainThread);
        return ((UIImage *(*)(UIImage *, SEL, CGSize))originalPrepare)(image, @selector(imageByPreparingThumbnailOfSize:), size);
    });
    method_setImplementation(prepare, observed);
    UIView *page = liked.superview;
    ProfileImageHolder *row = [[ProfileImageHolder alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    row.accessibilityIdentifier = @"Encore.ImageView";
    NSURL *portrait = [NSURL URLWithString:@"https://i.scdn.co/image/ab6761610000f178420000000000000000000000"];
    [row display:portrait loaded:portrait];
    UIImageView *sheet = [[UIImageView alloc] initWithImage:stockImage(YES)];
    [row addSubview:sheet];
    [page addSubview:row];
    UIImageView *search = avatarRow(page);
    UIImageView *card = avatarRow(page);
    card.accessibilityIdentifier = @"Components.UI.HomeCard";
    card.frame = CGRectMake(0, 0, 160, 160);
    search.image = deliver(@"https://i.scdn.co/image/ab67616100005174420000000000000000000000");
    headersReady = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:SGScopedHeadersDidChange object:SGAccountScope.current];
    HARNESS_AWAIT(refused);
    HARNESS_CHECK(!liked.subviews.count);
    [NSNotificationCenter.defaultCenter postNotificationName:SGScopedHeadersDidChange object:SGAccountScope.current];
    HARNESS_AWAIT(recoveredNetwork);
    HARNESS_AWAIT(liked.subviews.count && sheet.subviews.count && search.subviews.count && card.subviews.count);
    puts("PASS avatar recovery after 401, same-account renewal and transient outage");
    checkClippedAvatar(page, liked.image);
    method_setImplementation(prepare, originalPrepare);
    imp_removeBlock(observed);
    UIImageView *poster = (id)liked.subviews.firstObject;
    HARNESS_CHECK(poster.image && poster.image != liked.image && CGSizeEqualToSize(poster.image.size, CGSizeMake(320, 640)));
    HARNESS_CHECK(CGRectEqualToRect(card.subviews.firstObject.frame, card.bounds));
    HARNESS_CHECK(alphaAt(card.subviews.firstObject, 1, 1) == 255);
    HARNESS_CHECK(alphaAt(sheet.subviews.firstObject, 1, 1) == 0 && alphaAt(sheet.subviews.firstObject, 24, 24) == 255);
    checkHomeShortcut(page);
    checkArtistCells(page, portrait);
    checkTopArtists(page, artist);
    [row display:portrait loaded:[NSURL URLWithString:@"spotify:image:ab67616d0000b273420000000000000000000000"]];
    sheet.image = [UIImage imageWithCGImage:sheet.image.CGImage];
    HARNESS_CHECK(!sheet.subviews.count);
    sheet.image = liked.image;
    HARNESS_AWAIT(sheet.subviews.count);
    for (NSString *other in @[@"spotify:image:ab67616d0000b273420000000000000000000000",
                               @"spotify:image:ab6761610000e5eb430000000000000000000000",
                               @"spotify:mosaic:ab6761610000e5eb420000000000000000000000",
                               @"spotify:image:ab6765630000ba8a420000000000000000000000"]) {
        sheet.image = deliver(other);
        HARNESS_CHECK(!sheet.subviews.count);
        sheet.image = liked.image;
        HARNESS_AWAIT(sheet.subviews.count);
    }
    [search removeFromSuperview];
    HARNESS_CHECK(!search.subviews.count);
    [page addSubview:search];
    HARNESS_AWAIT(search.subviews.count);
    UIImage *original = deliver(@"spotify:image:ab67616100005174420000000000000000000000");
    liked.image = original;
    HARNESS_CHECK([[SGArtistProfileEdit begin:artist account:SGAccountScope.current] remove]);
    HARNESS_AWAIT(!liked.subviews.count && !sheet.subviews.count && !card.subviews.count && !search.subviews.count);
    HARNESS_CHECK(liked.image == original);
    HARNESS_CHECK([[SGArtistProfileEdit begin:artist account:SGAccountScope.current] importFile:file type:UTTypeJPEG]);
    HARNESS_AWAIT(liked.subviews.count);
    [row removeFromSuperview];
    [search removeFromSuperview];
    [card removeFromSuperview];
    puts("PASS avatar loader: list, sheet, search, card, reuse, removal and live rebind");
}
