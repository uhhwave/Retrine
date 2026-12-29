#import "SGPortGallery.h"
#import "SGPortRenderer.h"
#import "SGPortRenderPolicy.h"
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>

NSString *const SGPortGalleryFilterAll       = @"all";
NSString *const SGPortGalleryFilterFavorites = @"favorites";
NSString *const SGPortGalleryFilterRecent    = @"recent";
NSString *const SGPortGalleryFilterBuiltIn   = @"builtin";
NSString *const SGPortGalleryFilterImported  = @"imported";
NSString *const SGPortGalleryFilterAudio     = @"audio";
NSString *const SGPortGalleryFilterTouch     = @"touch";
NSString *const SGPortGalleryFilterTilt      = @"tilt";
NSString *const SGPortGalleryFilterHDR       = @"hdr";

static const NSUInteger kSGPortGalleryMaxRecents = 16;
static const NSUInteger kSGPortGalleryMaxLiveCards = 4;
static const NSUInteger kSGPortGalleryTextureBudgetBytes = 2 * 1024 * 1024;
static const int kSGPortGalleryThumbWidth = 160;
static const int kSGPortGalleryThumbHeight = 100;

#pragma mark - Local Persistence

NSArray<NSString *> *SGPortGalleryFavorites(void) {
    NSArray *raw = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyShaderPortFavorites];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (id item in raw) {
        if ([item isKindOfClass:NSString.class] && [item length]) [out addObject:item];
    }
    return out;
}

BOOL SGPortGalleryIsFavorite(NSString *identifier) {
    if (!identifier.length) return NO;
    return [SGPortGalleryFavorites() containsObject:identifier];
}

void SGPortGallerySetFavorite(NSString *identifier, BOOL favorite) {
    if (!identifier.length) return;
    NSMutableArray<NSString *> *favs = [SGPortGalleryFavorites() mutableCopy];
    BOOL exists = [favs containsObject:identifier];
    if (favorite && !exists) [favs addObject:identifier];
    else if (!favorite && exists) [favs removeObject:identifier];
    else return;
    [NSUserDefaults.standardUserDefaults setObject:favs forKey:SGKeyShaderPortFavorites];
    SGPrefsChanged();
}

BOOL SGPortGalleryToggleFavorite(NSString *identifier) {
    BOOL next = !SGPortGalleryIsFavorite(identifier);
    SGPortGallerySetFavorite(identifier, next);
    return next;
}

NSArray<NSDictionary *> *SGPortGalleryCollections(void) {
    NSArray *raw = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyShaderPortCollections];
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    for (id item in raw) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSString *cid = item[@"id"];
        NSString *name = item[@"name"];
        NSArray *shaders = item[@"shaders"];
        if (![cid isKindOfClass:NSString.class] || !cid.length) continue;
        if (![name isKindOfClass:NSString.class] || !name.length) continue;
        NSMutableArray<NSString *> *clean = [NSMutableArray array];
        if ([shaders isKindOfClass:NSArray.class]) {
            for (id s in shaders) if ([s isKindOfClass:NSString.class] && [s length]) [clean addObject:s];
        }
        [out addObject:@{@"id": cid, @"name": name, @"shaders": clean}];
    }
    return out;
}

static void saveCollections(NSArray<NSDictionary *> *collections) {
    [NSUserDefaults.standardUserDefaults setObject:collections forKey:SGKeyShaderPortCollections];
    SGPrefsChanged();
}

NSString *SGPortGalleryCreateCollection(NSString *name) {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) return nil;
    NSString *cid = NSUUID.UUID.UUIDString;
    NSMutableArray<NSDictionary *> *list = [SGPortGalleryCollections() mutableCopy];
    [list addObject:@{@"id": cid, @"name": trimmed, @"shaders": @[]}];
    saveCollections(list);
    return cid;
}

BOOL SGPortGalleryRenameCollection(NSString *collectionID, NSString *newName) {
    NSString *trimmed = [newName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!collectionID.length || !trimmed.length) return NO;
    NSMutableArray<NSDictionary *> *list = [SGPortGalleryCollections() mutableCopy];
    for (NSUInteger i = 0; i < list.count; i++) {
        if ([list[i][@"id"] isEqualToString:collectionID]) {
            NSMutableDictionary *entry = [list[i] mutableCopy];
            entry[@"name"] = trimmed;
            list[i] = entry;
            saveCollections(list);
            return YES;
        }
    }
    return NO;
}

BOOL SGPortGalleryDeleteCollection(NSString *collectionID) {
    if (!collectionID.length) return NO;
    NSMutableArray<NSDictionary *> *list = [SGPortGalleryCollections() mutableCopy];
    for (NSUInteger i = 0; i < list.count; i++) {
        if ([list[i][@"id"] isEqualToString:collectionID]) {
            [list removeObjectAtIndex:i];
            saveCollections(list);
            return YES;
        }
    }
    return NO;
}

BOOL SGPortGalleryCollectionContainsShader(NSString *collectionID, NSString *shaderID) {
    if (!collectionID.length || !shaderID.length) return NO;
    for (NSDictionary *entry in SGPortGalleryCollections()) {
        if ([entry[@"id"] isEqualToString:collectionID]) {
            return [entry[@"shaders"] containsObject:shaderID];
        }
    }
    return NO;
}

BOOL SGPortGalleryToggleShaderInCollection(NSString *shaderID, NSString *collectionID) {
    if (!shaderID.length || !collectionID.length) return NO;
    NSMutableArray<NSDictionary *> *list = [SGPortGalleryCollections() mutableCopy];
    for (NSUInteger i = 0; i < list.count; i++) {
        if ([list[i][@"id"] isEqualToString:collectionID]) {
            NSMutableDictionary *entry = [list[i] mutableCopy];
            NSMutableArray<NSString *> *shaders = [entry[@"shaders"] mutableCopy] ?: [NSMutableArray array];
            BOOL added = NO;
            if ([shaders containsObject:shaderID]) {
                [shaders removeObject:shaderID];
            } else {
                [shaders addObject:shaderID];
                added = YES;
            }
            entry[@"shaders"] = shaders;
            list[i] = entry;
            saveCollections(list);
            return added;
        }
    }
    return NO;
}

NSArray<NSString *> *SGPortGalleryRecents(void) {
    NSArray *raw = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyShaderPortRecents];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (id item in raw) {
        if ([item isKindOfClass:NSString.class] && [item length]) [out addObject:item];
    }
    return out;
}

void SGPortGalleryRecordRecent(NSString *identifier) {
    if (!identifier.length || [identifier isEqualToString:@"off"]) return;
    NSMutableArray<NSString *> *recents = [NSMutableArray arrayWithObject:identifier];
    for (NSString *existing in SGPortGalleryRecents()) {
        if (![existing isEqualToString:identifier]) {
            [recents addObject:existing];
            if (recents.count >= kSGPortGalleryMaxRecents) break;
        }
    }
    [NSUserDefaults.standardUserDefaults setObject:recents forKey:SGKeyShaderPortRecents];
    SGPrefsChanged();
}

#pragma mark - Capabilities & Filtering

static BOOL shaderIsBuiltIn(SGPortShader *shader) {
    return [shader.identifier hasPrefix:@"builtin:"] || shader.bundledTabEffect || shader.bundledLyricVisualiser;
}

NSArray<NSString *> *SGPortShaderCapabilities(SGPortShader *shader) {
    if (!shader) return @[];
    NSMutableArray<NSString *> *caps = [NSMutableArray array];
    NSArray *uses = [shader.manifest[@"uses"] isKindOfClass:NSArray.class] ? shader.manifest[@"uses"] : nil;
    NSString *src = shader.source ?: @"";

    BOOL audio = [uses containsObject:@"audio"] || [uses containsObject:@"sound"] ||
        [src containsString:@"cloverSoundTexture"] || [src containsString:@"bass"] || [src containsString:@"beat"];
    BOOL touch = [uses containsObject:@"touch"] || [src containsString:@"touches"] ||
        [src containsString:@"touchCount"] || [src containsString:@"pinch"];
    BOOL tilt = [uses containsObject:@"tilt"] || [src containsString:@"tiltX"] || [src containsString:@"gyro"];
    BOOL hdr = [uses containsObject:@"hdr"] || [shader.manifest[@"hdr"] isEqual:@YES] || [src containsString:@"headroom"];

    if (audio) [caps addObject:SGPortGalleryFilterAudio];
    if (touch) [caps addObject:SGPortGalleryFilterTouch];
    if (tilt)  [caps addObject:SGPortGalleryFilterTilt];
    if (hdr)   [caps addObject:SGPortGalleryFilterHDR];
    return caps;
}

static NSString *capabilityDisplayName(NSString *cap) {
    if ([cap isEqualToString:SGPortGalleryFilterAudio]) return SGL(@"clover.gallery.chip.audio", @"Audio");
    if ([cap isEqualToString:SGPortGalleryFilterTouch]) return SGL(@"clover.gallery.chip.touch", @"Touch");
    if ([cap isEqualToString:SGPortGalleryFilterTilt])  return SGL(@"clover.gallery.chip.tilt", @"Tilt");
    if ([cap isEqualToString:SGPortGalleryFilterHDR])   return SGL(@"clover.gallery.chip.hdr", @"HDR");
    return cap;
}

NSArray<SGPortShader *> *SGPortGalleryFilterShaders(NSArray<SGPortShader *> *shaders,
                                                    NSString *filterKey,
                                                    NSString *collectionID,
                                                    NSString *searchQuery) {
    if (!shaders.count) return @[];
    NSString *query = [searchQuery stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    NSArray<NSString *> *recents = [filterKey isEqualToString:SGPortGalleryFilterRecent] ? SGPortGalleryRecents() : nil;
    NSSet<NSString *> *favSet = [filterKey isEqualToString:SGPortGalleryFilterFavorites] ? [NSSet setWithArray:SGPortGalleryFavorites()] : nil;
    NSSet<NSString *> *collectionSet = nil;
    if (collectionID.length) {
        for (NSDictionary *col in SGPortGalleryCollections()) {
            if ([col[@"id"] isEqualToString:collectionID]) {
                collectionSet = [NSSet setWithArray:col[@"shaders"] ?: @[]];
                break;
            }
        }
        if (!collectionSet) return @[];
    }

    NSMutableArray<SGPortShader *> *filtered = [NSMutableArray array];
    for (SGPortShader *shader in shaders) {
        if (collectionSet) {
            if (![collectionSet containsObject:shader.identifier]) continue;
        } else if (filterKey.length && ![filterKey isEqualToString:SGPortGalleryFilterAll]) {
            if ([filterKey isEqualToString:SGPortGalleryFilterFavorites]) {
                if (![favSet containsObject:shader.identifier]) continue;
            } else if ([filterKey isEqualToString:SGPortGalleryFilterRecent]) {
                if (![recents containsObject:shader.identifier]) continue;
            } else if ([filterKey isEqualToString:SGPortGalleryFilterBuiltIn]) {
                if (!shaderIsBuiltIn(shader)) continue;
            } else if ([filterKey isEqualToString:SGPortGalleryFilterImported]) {
                if (shaderIsBuiltIn(shader)) continue;
            } else {
                if (![SGPortShaderCapabilities(shader) containsObject:filterKey]) continue;
            }
        }

        if (query.length) {
            BOOL hit = (shader.name && [shader.name.lowercaseString containsString:query]) ||
                       (shader.identifier && [shader.identifier.lowercaseString containsString:query]);
            if (!hit) {
                for (NSString *cap in SGPortShaderCapabilities(shader)) {
                    if ([cap containsString:query] || [capabilityDisplayName(cap).lowercaseString containsString:query]) {
                        hit = YES;
                        break;
                    }
                }
            }
            if (!hit) {
                NSArray *tags = [shader.manifest[@"tags"] isKindOfClass:NSArray.class] ? shader.manifest[@"tags"] : nil;
                for (id tag in tags) {
                    if ([tag isKindOfClass:NSString.class] && [[tag lowercaseString] containsString:query]) {
                        hit = YES;
                        break;
                    }
                }
            }
            if (!hit) continue;
        }
        [filtered addObject:shader];
    }

    if (recents && !collectionSet) {
        [filtered sortUsingComparator:^NSComparisonResult(SGPortShader *a, SGPortShader *b) {
            NSUInteger ia = [recents indexOfObject:a.identifier];
            NSUInteger ib = [recents indexOfObject:b.identifier];
            if (ia == ib) return NSOrderedSame;
            return ia < ib ? NSOrderedAscending : NSOrderedDescending;
        }];
    }
    return filtered;
}

#pragma mark - Offscreen Metal Preview Renderer

@interface SGPortGalleryPreviewEngine : NSObject
@property (nonatomic, readonly) NSUInteger revision;
- (instancetype)initWithEligibility:(BOOL (^)(void))eligible;
- (void)invalidate;
- (UIImage *)cachedThumbnailForShader:(SGPortShader *)shader;
- (void)renderThumbnailForShader:(SGPortShader *)shader time:(float)time completion:(void (^)(UIImage *image))completion;
@end

@implementation SGPortGalleryPreviewEngine {
    dispatch_queue_t _queue;
    NSProgress *_generation;
    BOOL (^_eligible)(void);
    NSCache<NSArray *, UIImage *> *_thumbnails;
    NSMutableSet<NSArray *> *_inFlight;
    NSMutableDictionary<NSArray *, SGPortRenderer *> *_renderers;
    NSMutableArray<NSArray *> *_recent;
    id<MTLTexture> _target;
    NSMutableData *_pixelBuffer;
}

- (instancetype)initWithEligibility:(BOOL (^)(void))eligible {
    if (!(self = [super init])) return nil;
    _queue = dispatch_queue_create("app.retrine.shader-gallery-preview", DISPATCH_QUEUE_SERIAL);
    _generation = [NSProgress discreteProgressWithTotalUnitCount:1];
    NSUInteger revision = _revision = SGShaderPortImports();
    _eligible = ^BOOL{ return revision == SGShaderPortImports() && !SGShaderPortLibraryLoading() && eligible(); };
    _thumbnails = [NSCache new];
    _thumbnails.countLimit = 64;
    _renderers = [NSMutableDictionary dictionary];
    _recent = [NSMutableArray array];
    _inFlight = [NSMutableSet set];
    _pixelBuffer = [NSMutableData dataWithLength:(NSUInteger)(kSGPortGalleryThumbWidth * kSGPortGalleryThumbHeight * 4)];
    return self;
}

- (void)invalidate {
    SGPortCancelPreparation(_generation);
}

- (NSArray *)keyForShader:(SGPortShader *)shader {
    return @[@(shader.spot), shader.identifier, @(_revision), shader];
}

- (UIImage *)cachedThumbnailForShader:(SGPortShader *)shader {
    if (!shader.identifier.length || _generation.cancelled || !_eligible()) return nil;
    return [_thumbnails objectForKey:[self keyForShader:shader]];
}

- (void)cacheRenderer:(SGPortRenderer *)renderer forKey:(NSArray *)key {
    NSUInteger bytes = _target.allocatedSize + renderer.previewTextureBytes;
    for (SGPortRenderer *cached in _renderers.objectEnumerator) bytes += cached.previewTextureBytes;
    while (_recent.count && (_recent.count >= 2 * kSGPortGalleryMaxLiveCards || bytes > kSGPortGalleryTextureBudgetBytes)) {
        NSArray *oldest = _recent.firstObject;
        bytes -= _renderers[oldest].previewTextureBytes;
        [_renderers removeObjectForKey:oldest];
        [_recent removeObjectAtIndex:0];
    }
    if (bytes <= kSGPortGalleryTextureBudgetBytes) {
        _renderers[key] = renderer;
        [_recent addObject:key];
    }
}

static UIImage *renderLockCardThumbnail(SGPortShader *shader) {
    CGSize size = CGSizeMake(kSGPortGalleryThumbWidth, kSGPortGalleryThumbHeight);
    UIGraphicsImageRendererFormat *fmt = UIGraphicsImageRendererFormat.defaultFormat;
    fmt.scale = 1.0;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        UIColor *bg = [UIColor colorWithRed:0.10 green:0.12 blue:0.16 alpha:1.0];
        if ([shader.identifier containsString:@"Duotone"]) bg = [UIColor colorWithRed:0.18 green:0.08 blue:0.24 alpha:1.0];
        else if ([shader.identifier containsString:@"Newspaper"]) bg = [UIColor colorWithRed:0.18 green:0.17 blue:0.15 alpha:1.0];
        else if ([shader.identifier containsString:@"Messages"]) bg = [UIColor colorWithRed:0.07 green:0.16 blue:0.12 alpha:1.0];
        [bg setFill];
        UIRectFill((CGRect){CGPointZero, size});

        [[UIColor colorWithWhite:1.0 alpha:0.14] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(14, 16, 44, 44) cornerRadius:8] fill];
        [[UIColor colorWithWhite:1.0 alpha:0.24] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(68, 22, 76, 8) cornerRadius:4] fill];
        [[UIColor colorWithWhite:1.0 alpha:0.14] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(68, 38, 56, 7) cornerRadius:3.5] fill];
        [[UIColor colorWithWhite:1.0 alpha:0.18] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(14, 72, 132, 10) cornerRadius:5] fill];
    }];
}

static UIImage *imageFromBGRA(const void *bytes, int width, int height) {
    size_t rowBytes = (size_t)width * 4;
    NSData *copy = [NSData dataWithBytes:bytes length:rowBytes * (size_t)height];
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)copy);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGBitmapInfo info = kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst;
    CGImageRef cg = CGImageCreate((size_t)width, (size_t)height, 8, 32, rowBytes, cs, info, provider, NULL, true, kCGRenderingIntentDefault);
    UIImage *image = cg ? [UIImage imageWithCGImage:cg] : nil;
    CGImageRelease(cg);
    CGColorSpaceRelease(cs);
    CGDataProviderRelease(provider);
    return image;
}

- (UIImage *)drawPreview:(SGPortRenderer *)renderer time:(float)time {
    if (!_target || _target.device != renderer.device) {
        MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
            width:kSGPortGalleryThumbWidth height:kSGPortGalleryThumbHeight mipmapped:NO];
        desc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
        desc.storageMode = MTLStorageModeShared;
        _target = [renderer.device newTextureWithDescriptor:desc];
    }
    if (!_target || _generation.cancelled) return nil;
    SGPortFrame frame = {0};
    frame.size = CGSizeMake(kSGPortGalleryThumbWidth, kSGPortGalleryThumbHeight);
    frame.scale = 1.0f;
    frame.time = time;
    frame.delta = 1.0f / 30.0f;
    frame.playing = YES;
    frame.bass = 0.45f + 0.25f * sinf(time * 2.1f);
    frame.mid = 0.35f + 0.20f * cosf(time * 1.5f);
    frame.treble = 0.25f;
    frame.beat = 0.5f + 0.5f * sinf(time * 3.0f);
    frame.focusX = 0.5f;
    frame.focusY = 0.5f;
    frame.focusRadius = 0.35f;
    frame.rail.rect = (simd_float4){0, 0, kSGPortGalleryThumbWidth, kSGPortGalleryThumbHeight};
    frame.rail.selection = (simd_float4){0, 1, 0.5f, 0.5f};
    id<MTLCommandBuffer> cmd = [renderer draw:frame into:_target opaque:YES];
    if (!cmd || !SGPortRenderCheck(_generation, _eligible, cmd)) return nil;
    [cmd waitUntilCompleted];
    if (_generation.cancelled || cmd.status != MTLCommandBufferStatusCompleted) return nil;
    [_target getBytes:_pixelBuffer.mutableBytes bytesPerRow:(NSUInteger)kSGPortGalleryThumbWidth * 4
           fromRegion:MTLRegionMake2D(0, 0, kSGPortGalleryThumbWidth, kSGPortGalleryThumbHeight) mipmapLevel:0];
    return imageFromBGRA(_pixelBuffer.bytes, kSGPortGalleryThumbWidth, kSGPortGalleryThumbHeight);
}

- (void)renderThumbnailForShader:(SGPortShader *)shader time:(float)time completion:(void (^)(UIImage *image))completion {
    if (!shader.identifier.length || shader.problem.length || _generation.cancelled || !_eligible()) return;
    NSArray *key = [self keyForShader:shader];
    if (shader.lockStyle && !shader.source.length) {
        UIImage *card = [_thumbnails objectForKey:key] ?: renderLockCardThumbnail(shader);
        if (card) [_thumbnails setObject:card forKey:key];
        if (completion) completion(card);
        return;
    }
    if ([_inFlight containsObject:key]) return;
    [_inFlight addObject:key];
    __weak typeof(self) weak = self;
    dispatch_async(_queue, ^{ @autoreleasepool {
        SGPortGalleryPreviewEngine *engine = weak;
        if (!engine || engine->_generation.cancelled) return;
        UIImage *result = nil;
        NSString *problem = nil;
        if (SGPortRenderCheck(engine->_generation, engine->_eligible, nil) && !shader.problem) {
            SGPortRenderer *renderer = engine->_renderers[key];
            if (renderer) {
                [engine->_renderers removeObjectForKey:key];
                [engine->_recent removeObject:key];
            } else {
                renderer = [[SGPortRenderer alloc] initWithShader:shader job:engine->_generation
                    previewMaxPixelSize:MAX(kSGPortGalleryThumbWidth, kSGPortGalleryThumbHeight)];
            }
            if (renderer.failure == SGPortFailurePermanent) problem = renderer.problem;
            if (renderer && !renderer.problem && !engine->_generation.cancelled)
                result = [engine drawPreview:renderer time:time];
            if (result) [engine cacheRenderer:renderer forKey:key];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [engine->_inFlight removeObject:key];
            if (engine->_generation.cancelled || !engine->_eligible() || shader.problem) return;
            if (problem) shader.problem = problem;
            if (result) [engine->_thumbnails setObject:result forKey:key];
            if (completion) completion(result);
        });
    }});
}

@end

#pragma mark - Gallery Cells

@interface SGPortGalleryChipCell : UICollectionViewCell
@property (nonatomic, readonly) UILabel *titleLabel;
- (void)configureTitle:(NSString *)title selected:(BOOL)selected accent:(BOOL)accent;
@end

@implementation SGPortGalleryChipCell

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.contentView.layer.cornerRadius = 15;
    self.contentView.layer.cornerCurve = kCACornerCurveContinuous;
    self.contentView.layer.borderWidth = 0.5;
    _titleLabel = [UILabel new];
    _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    [self.contentView addSubview:_titleLabel];
    [NSLayoutConstraint activateConstraints:@[
        [_titleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:6],
        [_titleLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-6],
        [_titleLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:12],
        [_titleLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12],
    ]];
    return self;
}

- (void)configureTitle:(NSString *)title selected:(BOOL)selected accent:(BOOL)accent {
    _titleLabel.text = title;
    if (selected) {
        self.contentView.backgroundColor = UIColor.systemGreenColor;
        self.contentView.layer.borderColor = UIColor.systemGreenColor.CGColor;
        _titleLabel.textColor = UIColor.blackColor;
    } else if (accent) {
        self.contentView.backgroundColor = [UIColor colorWithRed:0.15 green:0.85 blue:0.45 alpha:0.14];
        self.contentView.layer.borderColor = [UIColor colorWithRed:0.15 green:0.85 blue:0.45 alpha:0.40].CGColor;
        _titleLabel.textColor = UIColor.systemGreenColor;
    } else {
        self.contentView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
        self.contentView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
        _titleLabel.textColor = UIColor.labelColor;
    }
}

@end

@interface SGPortGalleryCardCell : UICollectionViewCell
@property (nonatomic, strong) SGPortShader *shader;
@property (nonatomic, copy) dispatch_block_t onToggleFavorite;
- (void)configureOffSelected:(BOOL)selected;
- (void)configureShader:(SGPortShader *)shader selected:(BOOL)selected favorite:(BOOL)favorite thumbnail:(UIImage *)thumbnail;
- (void)setPreviewImage:(UIImage *)image;
@end

@implementation SGPortGalleryCardCell {
    UIImageView *_preview;
    UIImageView *_offIcon;
    UILabel *_titleLabel;
    UILabel *_badgesLabel;
    UIButton *_favButton;
    UIImageView *_checkBadge;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.contentView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    self.contentView.layer.cornerRadius = 14;
    self.contentView.layer.cornerCurve = kCACornerCurveContinuous;
    self.contentView.layer.masksToBounds = YES;
    self.contentView.layer.borderWidth = 1.0;
    self.contentView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.10].CGColor;

    _preview = [UIImageView new];
    _preview.translatesAutoresizingMaskIntoConstraints = NO;
    _preview.contentMode = UIViewContentModeScaleAspectFill;
    _preview.clipsToBounds = YES;
    _preview.backgroundColor = [UIColor colorWithWhite:0.08 alpha:1.0];

    _offIcon = [UIImageView new];
    _offIcon.translatesAutoresizingMaskIntoConstraints = NO;
    _offIcon.contentMode = UIViewContentModeScaleAspectFit;
    _offIcon.tintColor = UIColor.secondaryLabelColor;
    _offIcon.image = [UIImage systemImageNamed:@"nosign"];
    _offIcon.hidden = YES;

    _favButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _favButton.translatesAutoresizingMaskIntoConstraints = NO;
    _favButton.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.48];
    _favButton.layer.cornerRadius = 14;
    [_favButton addTarget:self action:@selector(favTapped) forControlEvents:UIControlEventTouchUpInside];

    _checkBadge = [UIImageView new];
    _checkBadge.translatesAutoresizingMaskIntoConstraints = NO;
    _checkBadge.image = [UIImage systemImageNamed:@"checkmark.circle.fill"];
    _checkBadge.tintColor = UIColor.systemGreenColor;
    _checkBadge.hidden = YES;

    _titleLabel = [UILabel new];
    _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    _titleLabel.textColor = UIColor.labelColor;
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    _badgesLabel = [UILabel new];
    _badgesLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _badgesLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];
    _badgesLabel.textColor = UIColor.secondaryLabelColor;
    _badgesLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    [self.contentView addSubview:_preview];
    [self.contentView addSubview:_offIcon];
    [self.contentView addSubview:_favButton];
    [self.contentView addSubview:_checkBadge];
    [self.contentView addSubview:_titleLabel];
    [self.contentView addSubview:_badgesLabel];

    [NSLayoutConstraint activateConstraints:@[
        [_preview.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
        [_preview.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
        [_preview.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
        [_preview.heightAnchor constraintEqualToAnchor:self.contentView.heightAnchor multiplier:0.62],

        [_offIcon.centerXAnchor constraintEqualToAnchor:_preview.centerXAnchor],
        [_offIcon.centerYAnchor constraintEqualToAnchor:_preview.centerYAnchor],
        [_offIcon.widthAnchor constraintEqualToConstant:28],
        [_offIcon.heightAnchor constraintEqualToConstant:28],

        [_favButton.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:8],
        [_favButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],
        [_favButton.widthAnchor constraintEqualToConstant:28],
        [_favButton.heightAnchor constraintEqualToConstant:28],

        [_checkBadge.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:8],
        [_checkBadge.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:8],
        [_checkBadge.widthAnchor constraintEqualToConstant:22],
        [_checkBadge.heightAnchor constraintEqualToConstant:22],

        [_titleLabel.topAnchor constraintEqualToAnchor:_preview.bottomAnchor constant:8],
        [_titleLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:10],
        [_titleLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-10],

        [_badgesLabel.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:2],
        [_badgesLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:10],
        [_badgesLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-10],
    ]];
    return self;
}

- (void)favTapped {
    if (self.onToggleFavorite) self.onToggleFavorite();
}

- (void)applySelectionRing:(BOOL)selected {
    _checkBadge.hidden = !selected;
    self.contentView.layer.borderWidth = selected ? 2.0 : 0.75;
    self.contentView.layer.borderColor = selected
        ? UIColor.systemGreenColor.CGColor
        : [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
}

- (void)configureOffSelected:(BOOL)selected {
    self.shader = nil;
    _preview.image = nil;
    _offIcon.hidden = NO;
    _favButton.hidden = YES;
    _titleLabel.text = SGL(@"common.off", @"Off");
    _badgesLabel.text = SGL(@"clover.gallery.off_subtitle", @"No shader active");
    _titleLabel.textColor = UIColor.labelColor;
    [self applySelectionRing:selected];
}

- (void)configureShader:(SGPortShader *)shader selected:(BOOL)selected favorite:(BOOL)favorite thumbnail:(UIImage *)thumbnail {
    self.shader = shader;
    _preview.image = thumbnail;
    _offIcon.hidden = YES;
    _favButton.hidden = NO;
    [_favButton setImage:[UIImage systemImageNamed:favorite ? @"heart.fill" : @"heart"] forState:UIControlStateNormal];
    _favButton.tintColor = favorite ? UIColor.systemPinkColor : UIColor.whiteColor;
    _titleLabel.text = shader.name ?: shader.identifier;
    BOOL broken = shader.problem.length > 0;
    _titleLabel.textColor = broken ? UIColor.secondaryLabelColor : UIColor.labelColor;

    if (broken) {
        _badgesLabel.text = shader.problem;
    } else {
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        [parts addObject:shaderIsBuiltIn(shader)
            ? SGL(@"clover.gallery.chip.builtin", @"Built-in")
            : SGL(@"clover.gallery.chip.imported", @"Imported")];
        for (NSString *cap in SGPortShaderCapabilities(shader)) {
            [parts addObject:capabilityDisplayName(cap)];
        }
        _badgesLabel.text = [parts componentsJoinedByString:@" · "];
    }
    [self applySelectionRing:selected];
}

- (void)setPreviewImage:(UIImage *)image {
    if (image) _preview.image = image;
}

@end

#pragma mark - SGCloverPicker (Local Live-Rendered Shader Gallery)

@interface SGCloverPicker () <UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDelegateFlowLayout, UISearchResultsUpdating>
@end

@implementation SGCloverPicker {
    UIView *_galleryContainer;
    NSLayoutConstraint *_galleryTopConstraint;
    UICollectionView *_chipBar;
    UICollectionView *_gridView;
    UISearchController *_searchController;
    NSArray<SGPortShader *> *_displayedShaders;
    NSArray<NSDictionary *> *_chipItems;
    SGPortGalleryPreviewEngine *_previews;
    SGPortRenderState _renderState;
    BOOL _appeared;
    CADisplayLink *_liveLink;
    CFTimeInterval _liveStarted;
    NSUInteger _liveCursor;
    UISwitch *_dimSwitch;
    UISwitch *_traceSwitch;
}

- (void)dealloc {
    [_previews invalidate];
    [_liveLink invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (NSArray<SGPortShader *> *)displayedShaders {
    return _displayedShaders ?: @[];
}

- (void)libraryChanged:(NSNotification *)note {
    if (!note.object && !SGShaderPortLibraryLoading() && self.reloadShaders) self.reloadShaders();
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 0;
}

- (void)tick {
    [self reloadGallery];
}

- (void)refreshVisibility {
    [self reloadGallery];
}

- (void)revealRowTitled:(NSString *)title identifier:(NSString *)identifier {
    // SGCloverPicker renders a 0-section tableView behind _galleryContainer; never forward to SGModPage's
    // tableView scrollToRowAtIndexPath:. Instead, reveal matching shader cards inside _gridView when loaded.
    if (!self.isViewLoaded || !_gridView) return;
    if (title.length && ![title isEqualToString:SGL(@"common.off", @"Off")]) {
        NSUInteger matchIndex = NSNotFound;
        for (NSUInteger i = 0; i < _displayedShaders.count; i++) {
            SGPortShader *s = _displayedShaders[i];
            if ([s.name isEqualToString:title] || (identifier.length && [s.identifier isEqualToString:identifier])) {
                matchIndex = i;
                break;
            }
        }
        if (matchIndex == NSNotFound && (self.activeCollectionID.length || ![self.activeFilter isEqualToString:SGPortGalleryFilterAll] || self.searchText.length)) {
            self.activeCollectionID = nil;
            self.activeFilter = SGPortGalleryFilterAll;
            self.searchText = @"";
            [self reloadGallery];
            for (NSUInteger i = 0; i < _displayedShaders.count; i++) {
                SGPortShader *s = _displayedShaders[i];
                if ([s.name isEqualToString:title] || (identifier.length && [s.identifier isEqualToString:identifier])) {
                    matchIndex = i;
                    break;
                }
            }
        }
        if (matchIndex != NSNotFound) {
            NSInteger item = (NSInteger)matchIndex + ([self showsOffTile] ? 1 : 0);
            if (item < [_gridView numberOfItemsInSection:0]) {
                [_gridView scrollToItemAtIndexPath:[NSIndexPath indexPathForItem:item inSection:0]
                                  atScrollPosition:UICollectionViewScrollPositionCenteredVertically
                                          animated:NO];
            }
        }
    } else if ([_gridView numberOfItemsInSection:0] > 0) {
        [_gridView scrollToItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]
                          atScrollPosition:UICollectionViewScrollPositionTop
                                  animated:NO];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.activeFilter = self.activeFilter ?: SGPortGalleryFilterAll;

    _searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    _searchController.searchResultsUpdater = self;
    _searchController.obscuresBackgroundDuringPresentation = NO;
    _searchController.searchBar.placeholder = SGL(@"clover.gallery.search", @"Search shaders or tags");
    self.navigationItem.searchController = _searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    self.tableView.scrollEnabled = NO;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    if (self.headerPreview) [self leadWithPreview:self.headerPreview below:nil];
    else self.tableView.tableHeaderView = nil;
    self.tableView.tableFooterView = nil;
    self.tableView.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1.0];

    _galleryContainer = [UIView new];
    _galleryContainer.translatesAutoresizingMaskIntoConstraints = NO;
    _galleryContainer.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1.0];
    [self.view addSubview:_galleryContainer];

    UIView *header = [self buildHeaderBar];

    UICollectionViewFlowLayout *chipLayout = [UICollectionViewFlowLayout new];
    chipLayout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
    chipLayout.minimumInteritemSpacing = 8;
    chipLayout.sectionInset = UIEdgeInsetsMake(0, 14, 0, 14);
    _chipBar = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:chipLayout];
    _chipBar.translatesAutoresizingMaskIntoConstraints = NO;
    _chipBar.backgroundColor = UIColor.clearColor;
    _chipBar.showsHorizontalScrollIndicator = NO;
    _chipBar.dataSource = self;
    _chipBar.delegate = self;
    [_chipBar registerClass:SGPortGalleryChipCell.class forCellWithReuseIdentifier:@"chip"];

    UICollectionViewFlowLayout *gridLayout = [UICollectionViewFlowLayout new];
    gridLayout.minimumInteritemSpacing = 12;
    gridLayout.minimumLineSpacing = 12;
    gridLayout.sectionInset = UIEdgeInsetsMake(10, 14, 24, 14);
    _gridView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:gridLayout];
    _gridView.translatesAutoresizingMaskIntoConstraints = NO;
    _gridView.backgroundColor = UIColor.clearColor;
    _gridView.alwaysBounceVertical = YES;
    _gridView.dataSource = self;
    _gridView.delegate = self;
    [_gridView registerClass:SGPortGalleryCardCell.class forCellWithReuseIdentifier:@"card"];

    [_galleryContainer addSubview:header];
    [_galleryContainer addSubview:_chipBar];
    [_galleryContainer addSubview:_gridView];

    UILayoutGuide *frameGuide = self.tableView.frameLayoutGuide;
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    _galleryTopConstraint = self.headerPreview
        ? [_galleryContainer.topAnchor constraintEqualToAnchor:safe.topAnchor constant:0]
        : [_galleryContainer.topAnchor constraintEqualToAnchor:frameGuide.topAnchor];
    [NSLayoutConstraint activateConstraints:@[
        _galleryTopConstraint,
        [_galleryContainer.bottomAnchor constraintEqualToAnchor:frameGuide.bottomAnchor],
        [_galleryContainer.leadingAnchor constraintEqualToAnchor:frameGuide.leadingAnchor],
        [_galleryContainer.trailingAnchor constraintEqualToAnchor:frameGuide.trailingAnchor],

        [header.topAnchor constraintEqualToAnchor:self.headerPreview ? _galleryContainer.topAnchor : safe.topAnchor constant:8],
        [header.leadingAnchor constraintEqualToAnchor:_galleryContainer.leadingAnchor constant:14],
        [header.trailingAnchor constraintEqualToAnchor:_galleryContainer.trailingAnchor constant:-14],

        [_chipBar.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:10],
        [_chipBar.leadingAnchor constraintEqualToAnchor:_galleryContainer.leadingAnchor],
        [_chipBar.trailingAnchor constraintEqualToAnchor:_galleryContainer.trailingAnchor],
        [_chipBar.heightAnchor constraintEqualToConstant:36],

        [_gridView.topAnchor constraintEqualToAnchor:_chipBar.bottomAnchor constant:6],
        [_gridView.leadingAnchor constraintEqualToAnchor:_galleryContainer.leadingAnchor],
        [_gridView.trailingAnchor constraintEqualToAnchor:_galleryContainer.trailingAnchor],
        [_gridView.bottomAnchor constraintEqualToAnchor:_galleryContainer.bottomAnchor],
    ]];

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    SGPortObserveRenderState(self, @selector(renderStateChanged:));
    for (NSString *name in @[UIApplicationDidReceiveMemoryWarningNotification, UIAccessibilityReduceMotionStatusDidChangeNotification]) {
        [center addObserver:self selector:@selector(renderStateChanged:) name:name object:nil];
    }

    [self reloadGallery];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *tableHeader = self.headerPreview ? self.tableView.tableHeaderView : nil;
    if (tableHeader) {
        CGFloat headerHeight = CGRectGetHeight(tableHeader.bounds);
        if (_galleryTopConstraint.constant != headerHeight) _galleryTopConstraint.constant = headerHeight;
    }
    if (_galleryContainer.superview == self.view) {
        NSArray<UIView *> *subs = self.view.subviews;
        if (tableHeader && tableHeader.superview == self.view) {
            if (subs.lastObject != tableHeader) [self.view bringSubviewToFront:tableHeader];
            subs = self.view.subviews;
            NSUInteger headerIdx = [subs indexOfObjectIdenticalTo:tableHeader];
            NSUInteger galleryIdx = [subs indexOfObjectIdenticalTo:_galleryContainer];
            if (headerIdx != NSNotFound && galleryIdx + 1 != headerIdx) {
                [self.view insertSubview:_galleryContainer belowSubview:tableHeader];
            }
        } else if (subs.lastObject != _galleryContainer) {
            [self.view bringSubviewToFront:_galleryContainer];
        }
    }
}

- (UIView *)buildHeaderBar {
    UIStackView *outer = [UIStackView new];
    outer.translatesAutoresizingMaskIntoConstraints = NO;
    outer.axis = UILayoutConstraintAxisVertical;
    outer.spacing = 8;

    UIStackView *buttons = [UIStackView new];
    buttons.axis = UILayoutConstraintAxisHorizontal;
    buttons.spacing = 10;
    buttons.distribution = UIStackViewDistributionFillEqually;

    if (self.spot != SGShaderPortSpotLockScreen) {
        UIButton *adjust = [self pillButtonWithTitle:SGL(@"clover.settings.adjust", @"Adjust selected shader")
                                              symbol:@"slider.horizontal.3"
                                              action:@selector(adjustTapped)];
        [buttons addArrangedSubview:adjust];
    }
    UIButton *importBtn = [self pillButtonWithTitle:SGL(@"clover.settings.import", @"Import shader from Files")
                                             symbol:@"square.and.arrow.down"
                                             action:@selector(importTapped)];
    [buttons addArrangedSubview:importBtn];
    [outer addArrangedSubview:buttons];

    if (self.spot == SGShaderPortSpotLockScreen) {
        _dimSwitch = [UISwitch new];
        _dimSwitch.onTintColor = UIColor.systemGreenColor;
        _dimSwitch.on = SGFlag(SGKeyLockScreenDimArtwork, NO);
        [_dimSwitch addTarget:self action:@selector(lockToggleChanged:) forControlEvents:UIControlEventValueChanged];

        _traceSwitch = [UISwitch new];
        _traceSwitch.onTintColor = UIColor.systemGreenColor;
        _traceSwitch.on = SGFlag(SGKeyShaderPortCardTrace, NO);
        [_traceSwitch addTarget:self action:@selector(lockToggleChanged:) forControlEvents:UIControlEventValueChanged];

        [outer addArrangedSubview:[self switchRowTitle:SGL(@"settings.lockscreen.dim_artwork.title", @"Dim the whole artwork") toggle:_dimSwitch]];
        [outer addArrangedSubview:[self switchRowTitle:SGL(@"settings.clover.trace", @"Highlight sung words") toggle:_traceSwitch]];
    }
    return outer;
}

- (UIButton *)pillButtonWithTitle:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
    UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
    config.background.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    config.background.cornerRadius = 11;
    config.contentInsets = NSDirectionalEdgeInsetsMake(8, 10, 8, 10);
    config.image = [UIImage systemImageNamed:symbol];
    config.imagePadding = 6;
    config.baseForegroundColor = UIColor.labelColor;
    config.imageColorTransformer = ^UIColor *(UIColor *color) { return UIColor.systemGreenColor; };
    config.titleLineBreakMode = NSLineBreakByTruncatingTail;
    config.attributedTitle = [[NSAttributedString alloc] initWithString:title ?: @"" attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: UIColor.labelColor,
    }];
    UIButton *btn = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (UIView *)switchRowTitle:(NSString *)title toggle:(UISwitch *)toggle {
    UIStackView *row = [UIStackView new];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 8;
    UILabel *lbl = [UILabel new];
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    lbl.textColor = UIColor.labelColor;
    [row addArrangedSubview:lbl];
    [row addArrangedSubview:toggle];
    return row;
}

- (void)adjustTapped {
    if (!self.openParameters) return;
    UIViewController *vc = self.openParameters();
    if (vc && self.navigationController) [self.navigationController pushViewController:vc animated:YES];
}

- (void)importTapped {
    if (self.triggerImport) self.triggerImport();
}

- (void)lockToggleChanged:(UISwitch *)sender {
    NSString *key = sender == _dimSwitch ? SGKeyLockScreenDimArtwork : SGKeyShaderPortCardTrace;
    [NSUserDefaults.standardUserDefaults setBool:sender.isOn forKey:key];
    SGPrefsChanged();
    SGShaderPortChanged();
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _appeared = YES;
    _renderState.sceneInactive = NO;
    [self updateLiveAnimationReloadingGrid:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
    _appeared = NO;
    [self stopPreviews];
    [super viewWillDisappear:animated];
}

- (void)stopPreviews {
    [_previews invalidate];
    _previews = nil;
    [_liveLink invalidate];
    _liveLink = nil;
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
        [self->_gridView.collectionViewLayout invalidateLayout];
    } completion:nil];
}

- (BOOL)previewEligible {
    UIWindow *window = self.viewIfLoaded.window;
    return _appeared && window && SGPortRenderAllowed(_renderState, window) && SGPortVisible(self.view);
}

- (void)renderStateChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self renderStateChanged:note]; });
        return;
    }
    if (!SGPortUpdateRenderState(&_renderState, self.viewIfLoaded.window, note)) return;
    if ([note.name isEqual:UIApplicationDidReceiveMemoryWarningNotification]) {
        [self stopPreviews];
        return;
    }
    if ([note.name isEqual:UIAccessibilityReduceMotionStatusDidChangeNotification]) [self stopPreviews];
    [self updateLiveAnimationReloadingGrid:YES];
}

- (void)updateLiveAnimationReloadingGrid:(BOOL)reload {
    if (![self previewEligible]) { [self stopPreviews]; return; }
    if (!_previews) {
        __weak typeof(self) weak = self;
        _previews = [[SGPortGalleryPreviewEngine alloc] initWithEligibility:^BOOL{ return [weak previewEligible]; }];
        if (reload) [_gridView reloadData];
    }
    if (!_liveLink && !UIAccessibilityIsReduceMotionEnabled()) {
        _liveStarted = CACurrentMediaTime();
        _liveLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tickLivePreviews:)];
        _liveLink.preferredFrameRateRange = CAFrameRateRangeMake(8, 15, 15);
        [_liveLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}

- (void)requestPreview:(SGPortGalleryCardCell *)cell time:(float)time {
    if (!_previews) [self updateLiveAnimationReloadingGrid:NO];
    __weak SGPortGalleryCardCell *weakCell = cell;
    SGPortShader *shader = cell.shader;
    [_previews renderThumbnailForShader:shader time:time completion:^(UIImage *image) {
        SGPortGalleryCardCell *current = weakCell;
        if (current.shader == shader) [current setPreviewImage:image];
    }];
}

- (void)tickLivePreviews:(CADisplayLink *)link {
    if (link != _liveLink) return;
    NSArray<UICollectionViewCell *> *visible = _gridView.visibleCells;
    if (!visible.count) return;
    NSMutableArray<SGPortGalleryCardCell *> *cards = [NSMutableArray array];
    for (UICollectionViewCell *cell in visible) {
        if ([cell isKindOfClass:SGPortGalleryCardCell.class]) {
            SGPortGalleryCardCell *c = (SGPortGalleryCardCell *)cell;
            if (c.shader && !c.shader.problem && !(c.shader.lockStyle && !c.shader.source.length)) [cards addObject:c];
        }
    }
    if (!cards.count) return;
    NSUInteger count = MIN(cards.count, kSGPortGalleryMaxLiveCards);
    float t = (float)(CACurrentMediaTime() - _liveStarted);
    NSUInteger start = _liveCursor % cards.count;
    _liveCursor++;
    [self requestPreview:cards[start % count] time:t];
}

#pragma mark - Data & Filtering

- (void)rebuildChips {
    NSMutableArray<NSDictionary *> *items = [@[
        @{@"type": @"filter", @"key": SGPortGalleryFilterAll,       @"title": SGL(@"clover.gallery.chip.all", @"All")},
        @{@"type": @"filter", @"key": SGPortGalleryFilterFavorites, @"title": SGL(@"clover.gallery.chip.favorites", @"Favorites")},
        @{@"type": @"filter", @"key": SGPortGalleryFilterRecent,    @"title": SGL(@"clover.gallery.chip.recent", @"Recent")},
        @{@"type": @"filter", @"key": SGPortGalleryFilterBuiltIn,   @"title": SGL(@"clover.gallery.chip.builtin", @"Built-in")},
        @{@"type": @"filter", @"key": SGPortGalleryFilterImported,  @"title": SGL(@"clover.gallery.chip.imported", @"Imported")},
        @{@"type": @"filter", @"key": SGPortGalleryFilterAudio,     @"title": SGL(@"clover.gallery.chip.audio", @"Audio")},
        @{@"type": @"filter", @"key": SGPortGalleryFilterTouch,     @"title": SGL(@"clover.gallery.chip.touch", @"Touch")},
        @{@"type": @"filter", @"key": SGPortGalleryFilterTilt,      @"title": SGL(@"clover.gallery.chip.tilt", @"Tilt")},
        @{@"type": @"filter", @"key": SGPortGalleryFilterHDR,       @"title": SGL(@"clover.gallery.chip.hdr", @"HDR")},
    ] mutableCopy];
    for (NSDictionary *col in SGPortGalleryCollections()) {
        [items addObject:@{@"type": @"collection", @"id": col[@"id"], @"title": col[@"name"]}];
    }
    [items addObject:@{@"type": @"new", @"title": SGL(@"clover.gallery.new_collection", @"+ New collection")}];
    _chipItems = items;
}

- (BOOL)showsOffTile {
    return !self.activeCollectionID.length &&
           (!self.activeFilter.length || [self.activeFilter isEqualToString:SGPortGalleryFilterAll]) &&
           !self.searchText.length;
}

- (void)reloadGallery {
    [self rebuildChips];
    NSMutableArray<SGPortShader *> *spotShaders = [NSMutableArray array];
    for (SGPortShader *shader in SGShaderPortLibrary()) {
        if (shader.spot == self.spot) [spotShaders addObject:shader];
    }
    _displayedShaders = SGPortGalleryFilterShaders(spotShaders, self.activeFilter, self.activeCollectionID, self.searchText);
    if (self.isViewLoaded) {
        [_chipBar reloadData];
        if (_previews && _previews.revision != SGShaderPortImports()) {
            [self stopPreviews];
            [self updateLiveAnimationReloadingGrid:YES];
        } else [_gridView reloadData];
    }
}

#pragma mark - UISearchResultsUpdating

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.searchText = searchController.searchBar.text ?: @"";
    [self reloadGallery];
}

#pragma mark - Collection Prompts

- (void)promptNewCollectionAddingShader:(NSString *)shaderID {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"clover.gallery.new_collection_title", @"New collection")
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = SGL(@"clover.gallery.collection_name", @"Collection name");
    }];
    __weak typeof(self) weak = self;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"clover.gallery.create", @"Create") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        SGCloverPicker *strong = weak;
        if (!strong) return;
        NSString *name = alert.textFields.firstObject.text;
        NSString *cid = SGPortGalleryCreateCollection(name);
        if (cid && shaderID.length) SGPortGalleryToggleShaderInCollection(shaderID, cid);
        [strong reloadGallery];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)promptRenameCollection:(NSString *)collectionID currentName:(NSString *)currentName {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"clover.gallery.rename_collection", @"Rename collection")
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = currentName;
    }];
    __weak typeof(self) weak = self;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        SGCloverPicker *strong = weak;
        if (!strong) return;
        SGPortGalleryRenameCollection(collectionID, alert.textFields.firstObject.text);
        [strong reloadGallery];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - UICollectionViewDataSource & Delegate

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    if (collectionView == _chipBar) return (NSInteger)_chipItems.count;
    return (NSInteger)_displayedShaders.count + ([self showsOffTile] ? 1 : 0);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (collectionView == _chipBar) {
        SGPortGalleryChipCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"chip" forIndexPath:indexPath];
        NSDictionary *item = _chipItems[(NSUInteger)indexPath.item];
        NSString *type = item[@"type"];
        BOOL selected = NO;
        if ([type isEqualToString:@"filter"]) {
            selected = !self.activeCollectionID.length && [self.activeFilter isEqualToString:item[@"key"]];
        } else if ([type isEqualToString:@"collection"]) {
            selected = [self.activeCollectionID isEqualToString:item[@"id"]];
        }
        [cell configureTitle:item[@"title"] selected:selected accent:[type isEqualToString:@"new"]];
        return cell;
    }

    SGPortGalleryCardCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"card" forIndexPath:indexPath];
    BOOL hasOff = [self showsOffTile];
    NSString *pickedID = SGShaderPortPickIdentifier(self.spot);
    if (hasOff && indexPath.item == 0) {
        [cell configureOffSelected:[pickedID isEqualToString:@"off"]];
        cell.onToggleFavorite = nil;
        return cell;
    }
    NSUInteger idx = (NSUInteger)(indexPath.item - (hasOff ? 1 : 0));
    SGPortShader *shader = _displayedShaders[idx];
    BOOL selected = [pickedID isEqualToString:shader.identifier];
    BOOL favorite = SGPortGalleryIsFavorite(shader.identifier);
    UIImage *thumb = [_previews cachedThumbnailForShader:shader];
    [cell configureShader:shader selected:selected favorite:favorite thumbnail:thumb];

    __weak typeof(self) weakSelf = self;
    NSString *ident = shader.identifier;
    cell.onToggleFavorite = ^{
        SGCloverPicker *strong = weakSelf;
        if (!strong) return;
        SGPortGalleryToggleFavorite(ident);
        [strong reloadGallery];
    };

    if (!thumb && !shader.problem.length) [self requestPreview:cell time:0.8f];
    return cell;
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    if (collectionView == _chipBar) {
        NSDictionary *item = _chipItems[(NSUInteger)indexPath.item];
        NSString *type = item[@"type"];
        if ([type isEqualToString:@"new"]) {
            [self promptNewCollectionAddingShader:nil];
            return;
        }
        if ([type isEqualToString:@"filter"]) {
            self.activeCollectionID = nil;
            self.activeFilter = item[@"key"];
        } else if ([type isEqualToString:@"collection"]) {
            self.activeCollectionID = item[@"id"];
            self.activeFilter = SGPortGalleryFilterAll;
        }
        [self reloadGallery];
        return;
    }

    BOOL hasOff = [self showsOffTile];
    if (hasOff && indexPath.item == 0) {
        SGShaderPortSetPick(self.spot, nil);
        [_gridView reloadData];
        return;
    }
    NSUInteger idx = (NSUInteger)(indexPath.item - (hasOff ? 1 : 0));
    SGPortShader *shader = _displayedShaders[idx];
    if (shader.problem.length) return;
    SGShaderPortSetPick(self.spot, shader.identifier);
    [_gridView reloadData];
}

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (collectionView == _chipBar) {
        NSString *title = _chipItems[(NSUInteger)indexPath.item][@"title"] ?: @"";
        UIFont *font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        CGFloat textWidth = ceil([title sizeWithAttributes:@{NSFontAttributeName: font}].width);
        return CGSizeMake(MAX(48, textWidth + 26), 30);
    }
    CGFloat width = collectionView.bounds.size.width;
    if (width <= 0) width = 360;
    NSInteger cols = width >= 900 ? 4 : (width >= 600 ? 3 : 2);
    CGFloat totalPadding = 28 + (cols - 1) * 12;
    CGFloat itemWidth = floor((width - totalPadding) / cols);
    return CGSizeMake(MAX(120, itemWidth), round(MAX(120, itemWidth) * 0.82));
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)collectionView
    contextMenuConfigurationForItemAtIndexPath:(NSIndexPath *)indexPath
                                         point:(CGPoint)point {
    __weak typeof(self) weak = self;
    if (collectionView == _chipBar) {
        NSDictionary *item = _chipItems[(NSUInteger)indexPath.item];
        if (![item[@"type"] isEqualToString:@"collection"]) return nil;
        NSString *cid = item[@"id"];
        NSString *name = item[@"title"];
        return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
            UIAction *rename = [UIAction actionWithTitle:SGL(@"clover.gallery.rename", @"Rename")
                                                   image:[UIImage systemImageNamed:@"pencil"]
                                              identifier:nil
                                                 handler:^(UIAction *action) {
                [weak promptRenameCollection:cid currentName:name];
            }];
            UIAction *del = [UIAction actionWithTitle:SGL(@"common.delete", @"Delete")
                                                image:[UIImage systemImageNamed:@"trash"]
                                           identifier:nil
                                              handler:^(UIAction *action) {
                SGCloverPicker *strong = weak;
                if (!strong) return;
                SGPortGalleryDeleteCollection(cid);
                if ([strong.activeCollectionID isEqualToString:cid]) strong.activeCollectionID = nil;
                [strong reloadGallery];
            }];
            del.attributes = UIMenuElementAttributesDestructive;
            return [UIMenu menuWithTitle:name children:@[rename, del]];
        }];
    }

    BOOL hasOff = [self showsOffTile];
    if (hasOff && indexPath.item == 0) return nil;
    NSUInteger idx = (NSUInteger)(indexPath.item - (hasOff ? 1 : 0));
    if (idx >= _displayedShaders.count) return nil;
    SGPortShader *shader = _displayedShaders[idx];
    NSString *ident = shader.identifier;
    BOOL isSelected = [SGShaderPortPickIdentifier(self.spot) isEqualToString:ident];
    BOOL isFav = SGPortGalleryIsFavorite(ident);
    NSArray<NSDictionary *> *collections = SGPortGalleryCollections();

    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        NSMutableArray<UIMenuElement *> *actions = [NSMutableArray array];
        if (!shader.problem.length) {
            [actions addObject:[UIAction actionWithTitle:SGL(@"clover.gallery.select", @"Select")
                                                   image:[UIImage systemImageNamed:@"checkmark.circle"]
                                              identifier:nil
                                                 handler:^(UIAction *action) {
                SGCloverPicker *strong = weak;
                if (!strong) return;
                SGShaderPortSetPick(strong.spot, ident);
                [strong reloadGallery];
            }]];
        }
        [actions addObject:[UIAction actionWithTitle:isFav
                                ? SGL(@"clover.gallery.unfavorite", @"Remove from Favorites")
                                : SGL(@"clover.gallery.favorite", @"Add to Favorites")
                                               image:[UIImage systemImageNamed:isFav ? @"heart.slash" : @"heart"]
                                          identifier:nil
                                             handler:^(UIAction *action) {
            SGCloverPicker *strong = weak;
            if (!strong) return;
            SGPortGalleryToggleFavorite(ident);
            [strong reloadGallery];
        }]];

        NSMutableArray<UIMenuElement *> *colActions = [NSMutableArray array];
        for (NSDictionary *col in collections) {
            NSString *cid = col[@"id"];
            BOOL inCol = SGPortGalleryCollectionContainsShader(cid, ident);
            UIAction *toggleCol = [UIAction actionWithTitle:col[@"name"]
                                                      image:[UIImage systemImageNamed:inCol ? @"checkmark.folder.fill" : @"folder"]
                                                 identifier:nil
                                                    handler:^(UIAction *action) {
                SGCloverPicker *strong = weak;
                if (!strong) return;
                SGPortGalleryToggleShaderInCollection(ident, cid);
                [strong reloadGallery];
            }];
            [colActions addObject:toggleCol];
        }
        [colActions addObject:[UIAction actionWithTitle:SGL(@"clover.gallery.new_collection_menu", @"New collection…")
                                                  image:[UIImage systemImageNamed:@"folder.badge.plus"]
                                             identifier:nil
                                                handler:^(UIAction *action) {
            [weak promptNewCollectionAddingShader:ident];
        }]];
        [actions addObject:[UIMenu menuWithTitle:SGL(@"clover.gallery.collections_menu", @"Add to collection")
                                           image:[UIImage systemImageNamed:@"folder"]
                                      identifier:nil
                                         options:0
                                        children:colActions]];

        if (isSelected && self.spot != SGShaderPortSpotLockScreen) {
            [actions addObject:[UIAction actionWithTitle:SGL(@"clover.gallery.adjust_params", @"Adjust parameters")
                                                   image:[UIImage systemImageNamed:@"slider.horizontal.3"]
                                              identifier:nil
                                                 handler:^(UIAction *action) {
                [weak adjustTapped];
            }]];
        }
        return [UIMenu menuWithTitle:shader.name ?: ident children:actions];
    }];
}

@end
