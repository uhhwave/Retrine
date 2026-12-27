#import "LyricsPiPBackground.h"
#import "LyricsPiPFrame.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/LyricsBackground/LyricsBackground.h"
#import "Shared/Player/SGLastTrack.h"
#import "Shared/Player/PlayerState.h"

@implementation SGLyricsPiPBackground {
    NSOperationQueue *_queue;
    NSCache<NSArray *, UIImage *> *_images;
    NSArray *_source, *_look;
    CGSize _size;
    SGLyricsBackgroundStyle _style;
    NSArray *_identity;
    NSUInteger _sourceGeneration, _renderGeneration;
    BOOL _info;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _queue = [NSOperationQueue new];
    _queue.maxConcurrentOperationCount = 1;
    _queue.qualityOfService = NSQualityOfServiceUserInitiated;
    _images = [NSCache new];
    _images.countLimit = 8;
    _images.totalCostLimit = 12 * 1024 * 1024;
    return self;
}

static NSArray *sourceFor(NSString *track, SGShownTrack *shown) {
    // Never use SGLastTrack's persisted last-song fallback, even while the player is loading.
    NSString *url = shown.current && [shown.uri isEqual:track] ? (SGAlbumCoverStillURL(shown.albumURI) ?: shown.artworkURL).absoluteString : nil;
    return @[track ?: @"", url ?: @""];
}

static BOOL currentSource(NSString *track, NSArray *source, BOOL needsArtwork) {
    // Artwork eligibility is not playback identity: ads deliberately have no SGShownTrack.
    NSString *current = SGURIString(SGPlayerState().track.URI);
    return (track.length ? [current isEqual:track] : !current.length)
        && (!needsArtwork || [source isEqual:sourceFor(track, SGShownTrackNow())]);
}

- (void)refreshForTrack:(NSString *)track {
    SGLyricsPiPStyle *layout = SGLyricsPiPReadStyle();
    CGSize size = layout.raster;
    SGLyricsBackgroundStyle style = SGLyricsPiPReadBackground();
    [self refreshForTrack:track size:size background:style identity:@[SGLyricsBackgroundIdentity(style), [NSValue valueWithCGSize:size]] info:layout.info];
}

- (void)refreshForTrack:(NSString *)track size:(CGSize)size background:(SGLyricsBackgroundStyle)style identity:(NSArray *)identity info:(BOOL)info {
    _size = size;
    _style = style;
    _identity = identity;
    _info = info;
    BOOL usesCover = SGLyricsBackgroundUsesCover(style.mode);
    BOOL needsArtwork = usesCover || info;
    SGShownTrack *shown = needsArtwork ? SGShownTrackNow() : nil;
    NSArray *source = needsArtwork ? sourceFor(track, shown) : @[track ?: @""];
    if (![_source isEqual:source]) {
        _source = source;
        _cover = nil;
        _look = nil;
        _image = nil;
        NSUInteger generation = ++_sourceGeneration;
        if (needsArtwork && [source[1] length]) {
            _cover = [_images objectForKey:source];
        }
        if (needsArtwork && [source[1] length] && !_cover) {
            __weak SGLyricsPiPBackground *weakSelf = self;
            // This existing API reads local/Spotify metadata URLs and decodes off main. A failed load
            // gets one retry, for a source that is still current; no further attempt follows a second
            // failure (the solid shared fallback stays until the source changes).
            SGShownTrackArtworkBounded(shown, ^BOOL {
                SGLyricsPiPBackground *self = weakSelf;
                return self && generation == self->_sourceGeneration && currentSource(track, source, YES);
            }, ^(UIImage *cover) {
                SGLyricsPiPBackground *self = weakSelf;
                if (!self || generation != self->_sourceGeneration) return;
                if (!currentSource(track, source, YES)) {
                    self->_source = nil;
                    self->_look = nil;
                    return; // wait for an external state/metadata refresh, not a retry loop
                }
                if (!cover.CGImage) return; // keep the shared fallback; no per-tick failed-image retry
                self->_cover = cover;
                [self->_images setObject:cover forKey:source cost:CGImageGetBytesPerRow(cover.CGImage) * CGImageGetHeight(cover.CGImage)];
                self->_look = nil;
                [self refreshForTrack:track size:self->_size background:self->_style identity:self->_identity info:self->_info];
                if (self.image && self.changed) self.changed();
            });
        }
    }
    if ([_look isEqual:identity]) return; // a new source or late cover already cleared _look
    _look = identity;
    _image = nil;
    NSUInteger generation = ++_renderGeneration;
    [_queue cancelAllOperations];
    UIImage *cover = usesCover ? _cover : nil;
    NSArray *key = usesCover ? @[source, identity, @(cover != nil)] : identity;
    UIImage *cached = [_images objectForKey:key];
    if (cached) {
        if (!currentSource(track, source, needsArtwork)) { _look = nil; return; }
        _image = cached;
        _revision++;
        return;
    }
    __weak SGLyricsPiPBackground *weakSelf = self;
    NSBlockOperation *operation = [NSBlockOperation new];
    __weak NSBlockOperation *weakOperation = operation;
    [operation addExecutionBlock:^{
        @autoreleasepool {
            if (weakOperation.cancelled) return;
            CGImageRef rendered = SGLyricsBackgroundCreate(cover.CGImage, size, style);
            UIImage *image = rendered ? [UIImage imageWithCGImage:rendered] : nil;
            if (rendered) CGImageRelease(rendered);
            if (weakOperation.cancelled) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                SGLyricsPiPBackground *self = weakSelf;
                if (!self || generation != self->_renderGeneration) return;
                if (!currentSource(track, source, needsArtwork)) {
                    self->_look = nil; // a later correctly ordered refresh must be able to render
                    return;
                }
                self->_image = image;
                if (image) [self->_images setObject:image forKey:key cost:CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage)];
                self->_revision++;
                if (self.changed) self.changed();
            });
        }
    }];
    [_queue addOperation:operation];
}

- (void)invalidate {
    ++_sourceGeneration;
    ++_renderGeneration;
    [_queue cancelAllOperations];
    _source = nil;
    _look = nil;
    _cover = nil;
    _image = nil;
}

- (void)dealloc { [_queue cancelAllOperations]; }
@end
