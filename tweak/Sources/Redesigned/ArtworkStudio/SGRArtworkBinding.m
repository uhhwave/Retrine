#import "SGRArtworkStudio.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRLogoMotion.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/AnimatedArtwork/SGArtistLogoMedia.h"
#import <objc/runtime.h>
#import <AVFoundation/AVFoundation.h>

@interface SGRAlbumLogoBinding : NSObject
@property (nonatomic, weak) SGRHeaderInfo *info;
@property (nonatomic, copy) NSString *uri, *title, *artist;
@property (nonatomic) NSUInteger generation;
@end
@implementation SGRAlbumLogoBinding
- (void)refresh:(NSNotification *)note {
    NSString *uri = self.uri;
    if (note.object && ![note.object isEqual:uri]) return;
    if (uri && self.title.length && SGAlbumCoverGeneration(uri) && !SGArtworkRecord(SGArtworkCover, uri)) {
        NSError *error = nil;
        if (!SGArtworkSave(SGArtworkCover, uri, self.title, self.artist, SGArtworkDefault, nil, &error))
            NSLog(@"[Retrine] artwork label: %@", error);
        else return;
    }
    if ([note.name isEqual:SGAlbumCoverChanged]) return;
    NSUInteger generation = ++self.generation;
    SGRStopLogo(self.info);
    [UIView performWithoutAnimation:^{ [self.info showTitleImage:nil]; }];
    [self.info.superview setNeedsLayout];
    NSString *master = uri ? SGAlbumLogoRevisions(nil)[uri] : nil;
    if (!master) return;
    NSString *lookID = SGRAlbumLogoLookID(uri, master);
    SGArtworkDesign design = SGArtworkReadDesign(SGArtworkRecord(SGArtworkAlbumLogo, uri));
    __weak typeof(self) weak = self;
    SGAlbumLogoRead(uri, ^(UIImage *image) {
        if (!image || weak.generation != generation) return;
        SGArtistLogoPerformMedia(^{
            SGRLogoLook *look = [SGRLogoLook readAt:SGRLogoFolder(lookID)];
            CGRect ink = CGRectMake(0,0,1,1);
            SGArtistLogoAdjustments adjustments = {NO, design.scale, 0, SGArtistLogoTintOriginal};
            UIImage *logo = SGRLogoRender(image, look, design, &ink, &adjustments, nil);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (weak.generation != generation) return;
                [weak.info showTitleImage:logo trimRect:ink adjustments:adjustments];
                if (logo) SGRPlayLogo(weak.info, look, design, adjustments, nil);
                [weak.info.superview setNeedsLayout];
            });
        });
    });
}
@end

void SGRBindAlbumLogo(SGRHeaderInfo *info, NSString *uri, NSString *title, NSString *artist) {
    static char key;
    SGRAlbumLogoBinding *binding = objc_getAssociatedObject(info, &key);
    if (!binding && !uri) return;
    if (!binding) {
        SGRWatchLogoRemovals();
        binding = [SGRAlbumLogoBinding new];
        binding.info = info;
        objc_setAssociatedObject(info, &key, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (NSString *name in @[SGArtworkStudioChanged, SGAlbumCoverChanged])
            [NSNotificationCenter.defaultCenter addObserver:binding selector:@selector(refresh:) name:name object:nil];
    }
    BOOL changed = uri != binding.uri && ![uri isEqual:binding.uri];
    BOOL gotTitle = title.length && !binding.title.length;
    binding.uri = uri;
    binding.artist = artist;
    binding.title = title;
    if (changed) {
        __weak SGRAlbumLogoBinding *weak = binding;
        info.chooseLogo = uri ? ^{
            SGRAlbumLogoBinding *current = weak;
            UIResponder *owner = current.info;
            while (owner && ![owner isKindOfClass:UIViewController.class]) owner = owner.nextResponder;
            UIViewController *controller = (UIViewController *)owner;
            if (current.info.window && current.uri && controller && !controller.presentedViewController)
                SGROpenAlbumStudio(controller, current.uri, current.title, current.artist, SGArtworkAll);
        } : (dispatch_block_t)nil;
    }
    if (changed || gotTitle) [binding refresh:nil];
}

UIImage *SGRDesignCover(UIImageView *view, NSString *uri, UIImage *source) {
    static char key;
    NSDictionary *row = SGArtworkRecord(SGArtworkCover, uri);
    for (UIImageView *overlay in view.subviews) {
        if (![overlay conformsToProtocol:@protocol(SGAlbumCoverPresentation)]) continue;
        NSDictionary *previous = objc_getAssociatedObject(overlay, &key);
        if (previous != row) {
            overlay.image = SGArtworkRender(source, SGArtworkReadDesign(row), CGFLOAT_MAX, YES);
            objc_setAssociatedObject(overlay, &key, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return overlay.image;
    }
    return source;
}

@interface SGRDesignedFrame : CALayer <CALayerDelegate>
@property (nonatomic) SGArtworkEffect effect;
@property (nonatomic, strong) CALayer *wash;
@end
@implementation SGRDesignedFrame {
    __weak AVPlayer *_player;
    AVVideoComposition *_composition;
    id _poster, _grayPoster;
}
- (void)detachPlayer {
    [_player removeObserver:self forKeyPath:@"currentItem" context:&_player];
    if (_composition && _player.currentItem.videoComposition == _composition) _player.currentItem.videoComposition = nil;
    _player = nil;
    _composition = nil;
}
- (void)stopMonochrome:(CALayer *)motion {
    [self detachPlayer];
    motion.delegate = nil;
    if (_grayPoster && motion.contents == _grayPoster) motion.contents = _poster;
    _poster = _grayPoster = nil;
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &_player) { [super observeValueForKeyPath:path ofObject:object change:change context:context]; return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (object == self->_player && self->_composition) self->_player.currentItem.videoComposition = self->_composition;
    });
}
- (void)layoutSublayersOfLayer:(CALayer *)motion {
    if (motion.contents && motion.contents != _grayPoster) {
        _poster = motion.contents;
        SGArtworkDesign design = SGArtworkDefault;
        design.effect = SGArtworkMonochrome;
        UIImage *frame = SGArtworkRender([UIImage imageWithCGImage:(__bridge CGImageRef)_poster], design, CGFLOAT_MAX, YES);
        _grayPoster = (__bridge id)frame.CGImage;
        if (_grayPoster) motion.contents = _grayPoster;
    }
    AVPlayer *player = nil;
    for (CALayer *layer in motion.sublayers)
        if ([layer isKindOfClass:AVPlayerLayer.class]) player = ((AVPlayerLayer *)layer).player;
    if (_player == player) return;
    [self detachPlayer];
    if (!player) return;
    _player = player;
    [player addObserver:self forKeyPath:@"currentItem" options:0 context:&_player];
    __weak typeof(self) weak = self;
    [AVVideoComposition videoCompositionWithAsset:player.currentItem.asset applyingCIFiltersWithHandler:^(AVAsynchronousCIImageFilteringRequest *request) {
        [request finishWithImage:SGArtworkMonochromeImage(request.sourceImage) context:nil];
    } completionHandler:^(AVVideoComposition *composition, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRDesignedFrame *frame = weak;
            if (!frame || frame->_player != player) return;
            if (!composition) { NSLog(@"[Retrine] monochrome cover: %@", error); return; }
            frame->_composition = composition;
            player.currentItem.videoComposition = composition;
        });
    }];
}
@end

void SGRDesignMotion(CALayer *motion, NSString *uri) {
    if (!motion) return;
    SGRDesignedFrame *frame = [motion.superlayer isKindOfClass:SGRDesignedFrame.class] ? (id)motion.superlayer : nil;
    SGArtworkDesign d = SGArtworkReadDesign(SGArtworkRecord(SGArtworkCover, uri));
    BOOL original = d.x == 0.5 && d.y == 0.5 && d.scale == 1 && d.effect == SGArtworkOriginal;
    if (original && !frame) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (frame.effect == SGArtworkMonochrome && d.effect != SGArtworkMonochrome) [frame stopMonochrome:motion];
    if (original) {
        [frame.wash removeFromSuperlayer];
        [frame.superlayer addSublayer:motion];
        [frame removeFromSuperlayer];
    } else {
        if (!frame) {
            frame = [SGRDesignedFrame layer];
            frame.masksToBounds = YES;
            frame.zPosition = motion.zPosition;
            [motion.superlayer addSublayer:frame];
            [frame addSublayer:motion];
        }
        frame.frame = motion.bounds;
        CGSize size = motion.bounds.size;
        CGFloat dx = (0.5 - d.x) * size.width * d.scale, dy = (0.5 - d.y) * size.height * d.scale;
        frame.sublayerTransform = CATransform3DScale(CATransform3DMakeTranslation(dx, dy, 0), d.scale, d.scale, 1);
        if (frame.effect != d.effect) {
            [frame.wash removeFromSuperlayer];
            frame.wash = nil;
            frame.effect = d.effect;
            if (d.effect == SGArtworkMonochrome) motion.delegate = frame;
            else if (d.effect != SGArtworkOriginal) {
                frame.wash = [CALayer layer];
                frame.wash.zPosition = 1;
                frame.wash.contents = (__bridge id)SGArtworkOverlay(d.effect, CGSizeMake(256,256)).CGImage;
                [motion addSublayer:frame.wash];
            }
        }
        if (d.effect == SGArtworkMonochrome) [motion setNeedsLayout];
        frame.wash.frame = motion.bounds;
    }
    [CATransaction commit];
}
