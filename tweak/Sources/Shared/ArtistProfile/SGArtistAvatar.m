#import "SGArtistAvatar.h"
#import "SGArtistProfileStore.h"
#import "Core/SGViewTree.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

static const uint64_t artistV4 = 8;

static NSString *hexString(NSData *bytes) {
    NSMutableString *hex = [NSMutableString string];
    const uint8_t *p = bytes.bytes;
    for (NSUInteger i = 0; i < bytes.length; i++) [hex appendFormat:@"%02x", p[i]];
    return hex;
}

static NSSet *portraitKeys(NSData *data, NSString *uri) {
    __block NSMutableSet *keys;
    SGSpotifyVisitEntities(data, [NSSet setWithObject:uri], artistV4, @"Artist", ^BOOL(NSString *artist, NSArray *fields) {
        NSData *gid = SGPBFirst(fields, 1).payload;
        if (gid.length != 16 || ![SGSpotifyURIFromGID(hexString(gid), @"artist") isEqual:artist]) return YES;
        keys = [NSMutableSet set];
        if (SGPBFirst(fields, 16).varint) return YES;
        // Artist.portrait and Artist.portrait_group, never related artists or fallback album covers.
        NSArray *images = [SGTrackFields(fields, 11, 2) arrayByAddingObjectsFromArray:
            SGTrackFields(SGTrackMessage(fields, 17), 1, 2)];
        for (SGPBField *image in images) {
            NSData *file = SGPBFirst(SGPBParse(image.payload), 1).payload;
            NSString *key = file.length == 20 ? SGArtistPortraitKey(hexString(file)) : nil;
            if (key) [keys addObject:key];
        }
        return YES;
    });
    return keys;
}

@interface SGArtistAvatar : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *statsURI;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, strong) UIImageView *overlay;
@end

// Only immutable inputs and decoded pixels cross the serial worker boundary.
static dispatch_queue_t worker;
static NSMapTable<UIView *, SGArtistAvatar *> *hosts;
static SGAccountScope *account;
static NSUInteger generation;
static NSMutableDictionary<NSString *, NSSet *> *portraits;
static NSMutableDictionary<NSString *, NSString *> *artists;
static NSMutableSet<NSString *> *loading;
static NSCache<NSString *, UIImage *> *cache;
static dispatch_block_t cancel;
static NSArray<NSString *> *choices;
static NSTimeInterval retrySeconds;
static dispatch_block_t retry;
static BOOL renewed;

static void refresh(UIView *host, SGArtistAvatar *binding, UIImage *loaded);

static NSString *selectedArtist(SGArtistAvatar *binding) {
    if (binding.statsURI) return [choices containsObject:binding.statsURI] ? binding.statsURI : nil;
    return artists[binding.key];
}

static void refreshAll(void) {
    for (UIView *host in hosts.keyEnumerator.allObjects) refresh(host, [hosts objectForKey:host], nil);
}

static void load(NSString *uri) {
    if ([loading containsObject:uri]) return;
    [loading addObject:uri];
    NSUInteger version = generation;
    SGAccountScope *scope = account;
    dispatch_async(worker, ^{
        UIImage *image = [SGArtistProfile avatarForArtist:uri account:scope];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (version != generation || scope != SGAccountScope.current) return;
            [loading removeObject:uri];
            if (!image) return;
            [cache setObject:image forKey:uri cost:CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage)];
            for (UIView *host in hosts.keyEnumerator.allObjects) {
                SGArtistAvatar *binding = [hosts objectForKey:host];
                if ([selectedArtist(binding) isEqual:uri]) refresh(host, binding, image);
            }
        });
    });
}

static CGRect avatarFrame(UIView *host, BOOL stats) {
    CGRect frame = host.bounds;
    if (stats) {
        UIView *content = ((UICollectionViewCell *)host).contentView;
        frame = content.bounds;
        // StatsDetailsArtistSwiftUIView draws the 88pt avatar after the rank, centered in a 112pt row.
        const CGFloat side = 88, rankWidth = 28;
        CGFloat x = content.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft ?
            CGRectGetMaxX(frame) - rankWidth - side : CGRectGetMinX(frame) + rankWidth;
        CGRect portrait = CGRectMake(x, CGRectGetMidY(frame) - side / 2, side, side);
        return CGRectContainsRect(frame, portrait) ? [content convertRect:portrait toView:host] : CGRectZero;
    }
    UIView *holder = host.superview;
    UIView *outer = [holder.accessibilityIdentifier isEqual:@"Encore.ImageView"] ? holder.superview : nil;
    for (UIView *clip = holder; clip; clip = clip == holder ? outer : nil) {
        if (!clip.clipsToBounds || CGRectIsEmpty(clip.bounds) ||
            CGRectGetWidth(clip.bounds) != CGRectGetHeight(clip.bounds)) continue;
        CGRect visible = [host convertRect:clip.bounds fromView:clip];
        if (CGRectContainsRect(frame, visible)) frame = visible;
    }
    return frame;
}

static void refresh(UIView *host, SGArtistAvatar *binding, UIImage *loaded) {
    NSString *uri = selectedArtist(binding);
    CGRect frame = avatarFrame(host, binding.statsURI != nil);
    BOOL eligible = uri.length && account == SGAccountScope.current && host.window && !CGRectIsEmpty(frame) &&
        CGRectGetWidth(frame) == CGRectGetHeight(frame);
    UIImage *image = nil;
    if (eligible && [binding.artist isEqual:uri]) image = binding.overlay.image;
    if (eligible && !image) image = loaded ?: [cache objectForKey:uri];
    if (!image) {
        [binding.overlay removeFromSuperview];
        binding.overlay = nil;
        binding.artist = nil;
        if (eligible) load(uri);
        return;
    }
    if (!binding.overlay) {
        UIImageView *overlay = [[UIImageView alloc] initWithFrame:frame];
        overlay.contentMode = UIViewContentModeScaleAspectFill;
        overlay.clipsToBounds = YES;
        overlay.accessibilityElementsHidden = YES;
        binding.overlay = overlay;
    }
    if (binding.overlay.superview != host) [host addSubview:binding.overlay];
    binding.artist = uri;
    if (binding.overlay.image != image) binding.overlay.image = image;
    if (!CGRectEqualToRect(binding.overlay.frame, frame)) binding.overlay.frame = frame;
    if (binding.statsURI) {
        // Keep the portrait outside the subtree rebuilt by the SwiftUI content configuration.
        if (host.subviews.lastObject != binding.overlay) [host bringSubviewToFront:binding.overlay];
        binding.overlay.layer.cornerRadius = CGRectGetWidth(frame) / 2;
        return;
    }

    // Encore bakes the silhouette into the bitmap, independently of the tile's clipping.
    UIImage *source = ((UIImageView *)host).image;
    CGImageRef bitmap = source.CGImage;
    CGImageAlphaInfo alpha = bitmap ? CGImageGetAlphaInfo(bitmap) : kCGImageAlphaNone;
    CALayer *layer = binding.overlay.layer;
    if (alpha == kCGImageAlphaNone || alpha == kCGImageAlphaNoneSkipFirst || alpha == kCGImageAlphaNoneSkipLast) {
        layer.mask = nil;
        return;
    }
    CALayer *mask = layer.mask ?: [CALayer layer];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.frame = [binding.overlay convertRect:host.bounds fromView:host];
    mask.contentsGravity = host.layer.contentsGravity;
    mask.contentsScale = source.scale;
    mask.contents = (__bridge id)bitmap;
    if (!layer.mask) layer.mask = mask;
    [CATransaction commit];
}

static void bindHost(UIView *host, NSString *key, NSString *statsURI) {
    SGArtistAvatar *binding = [hosts objectForKey:host];
    if (key && host.window && (!binding || ![key isEqual:binding.key])) {
        for (UIView *v = host; v; v = v.superview)
            if (SGClassEndsWith(v.class, @"ImageHeaderView") || SGClassEndsWith(v.class, @"HeaderContainer")) {
                key = nil;
                break;
            }
    }
    if ((!key && !statsURI) || !host.window) {
        if (!binding) return;
        [binding.overlay removeFromSuperview];
        [hosts removeObjectForKey:host];
        return;
    }
    if (!binding) {
        binding = [SGArtistAvatar new];
        [hosts setObject:binding forKey:host];
    }
    binding.key = key;
    binding.statsURI = statsURI;
    refresh(host, binding, nil);
}

void SGBindStatsArtist(UICollectionViewCell *cell, NSString *uri) {
    bindHost(cell, nil, SGSpotifyValidURI(uri, @"artist") ? uri : nil);
}

static void publish(NSArray<NSString *> *uris) {
    [artists removeAllObjects];
    for (NSString *artist in uris) {
        for (NSString *key in portraits[artist])
            artists[key] = artists[key] ? @"" : artist;
    }
    refreshAll();
}

static void resolve(NSUInteger index, BOOL transient) {
    SGAccountScope *scope = account;
    if (!scope || scope != SGAccountScope.current) return;
    NSArray *uris = choices;
    while (index < uris.count && portraits[uris[index]]) index++;
    if (index == uris.count || scope != SGSpclientHeaderAccount()) {
        publish(uris);
        if (renewed) {
            renewed = NO;
            resolve(0, NO);
        } else if (transient) {
            const NSTimeInterval firstRetrySeconds = 5, maxRetrySeconds = 300;
            retrySeconds = retrySeconds ? MIN(2 * retrySeconds, maxRetrySeconds) : firstRetrySeconds;
            retry = dispatch_block_create(0, ^{
                retry = nil;
                resolve(0, NO);
            });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(retrySeconds * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), retry);
        }
        return;
    }
    NSString *uri = uris[index];
    NSUInteger version = generation;
    NSData *body = SGSpotifyExtensionRequest(@[uri], @[@(artistV4)]);
    cancel = SGSpotifyMetadataRequestAllowConstrained(SGSpotifyExtendedMetadataPath, body, NO,
        ^(NSData *data, NSInteger status, NSError *error) {
            NSSet *keys = !error && status == 200 ? portraitKeys(data, uri) : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (version != generation || scope != SGAccountScope.current) return;
                cancel = nil;
                if (keys) portraits[uri] = keys;
                if (status == 401) resolve(uris.count, NO);
                else resolve(index + 1, transient || error != nil || status >= 500 || status == 408);
            });
        });
}

static void resetRecovery(void) {
    if (retry) dispatch_block_cancel(retry);
    retry = nil;
    retrySeconds = 0;
    renewed = NO;
}

static void reload(void) {
    SGAccountScope *scope = SGAccountScope.current;
    NSUInteger version = ++generation;
    if (cancel) cancel();
    cancel = nil;
    resetRecovery();
    choices = nil;
    if (account != scope) [portraits removeAllObjects];
    account = scope;
    [artists removeAllObjects];
    [cache removeAllObjects];
    [loading removeAllObjects];
    refreshAll();
    if (!scope) return;
    dispatch_async(worker, ^{
        NSArray *uris = [SGArtistProfile artistsForAccount:scope];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (version != generation || scope != SGAccountScope.current) return;
            NSMutableSet *removed = [NSMutableSet setWithArray:portraits.allKeys];
            [removed minusSet:[NSSet setWithArray:uris]];
            [portraits removeObjectsForKeys:removed.allObjects];
            choices = uris;
            refreshAll();
            resolve(0, NO);
        });
    });
}

@implementation SGArtistAvatar
+ (void)load {
    worker = dispatch_queue_create("app.retrine.artist-avatars", DISPATCH_QUEUE_SERIAL);
    hosts = [NSMapTable weakToStrongObjectsMapTable];
    portraits = [NSMutableDictionary dictionary];
    artists = [NSMutableDictionary dictionary];
    loading = [NSMutableSet set];
    cache = [NSCache new];
    cache.totalCostLimit = 16 * 1024 * 1024;
    SGObserveArtistImages(^(UIImageView *host, NSString *key) { bindHost(host, key, nil); });
    [NSNotificationCenter.defaultCenter addObserverForName:SGScopedHeadersDidChange object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            if (note.object != account || !choices || portraits.count == choices.count) return;
            resetRecovery();
            if (cancel) renewed = YES;
            else resolve(0, NO);
        }];
    for (NSString *name in @[SGAccountDidChange, SGArtistProfileDidChange]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil
            usingBlock:^(NSNotification *note) { reload(); }];
    }
}
@end
