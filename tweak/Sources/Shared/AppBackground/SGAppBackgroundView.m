#import "SGAppBackgroundView.h"
#import "Core/SGVisualMode.h"
#import "Core/SGPowerMode.h"
#import "SGAppBackground.h"
#import "SGAppBackgroundStore.h"
#import "SGAppBackgroundPhoto.h"
#import "SGBackgroundContrast.h"
#import "Core/SGUIMode.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Settings/SGModPage.h"

@interface SGAppBackgroundLayer : CALayer
@end
@implementation SGAppBackgroundLayer
@end

static NSInteger pictureSample(CGImageRef image, CGFloat aspect, BOOL light, id *fade) {
    enum { side = 16, count = side * side };
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, side, side, 8, side * 4, space,
        kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return light ? 0 : 0xFFFFFF;
    uint8_t (*pixels)[4] = CGBitmapContextGetData(context);
    CGRect bounds = CGRectMake(0, 0, side, side);
    CGContextSetGrayFillColor(context, light ? 1 : 0, 1);
    CGContextFillRect(context, bounds);
    // Map the page's centered aspect-fill crop, not the entire source, onto the sample grid.
    CGFloat ratio = CGImageGetWidth(image) / (aspect * CGImageGetHeight(image));
    CGFloat width = side * MAX(1, ratio), height = side * MAX(1, 1 / ratio);
    CGContextDrawImage(context, CGRectMake((side - width) / 2, (side - height) / 2, width, height), image);
    typedef struct { NSInteger rgb; CGFloat luminance; } Sample;
    Sample samples[count];
    for (int i = 0; i < count; i++) {
        NSInteger rgb = (pixels[i][0] << 16) | (pixels[i][1] << 8) | pixels[i][2];
        samples[i] = (Sample){rgb, SGLuminanceRGB(rgb)};
    }
    if (fade) {
        // Reuse the unsorted crop for a tiny, bilinearly stretched light/dark wash.
        // Spread each sample across its immediate neighbors so a small highlight
        // doesn't fall between texels. In a tight film crop, retain midtones
        // on faces. Wider crops can squeeze a highlight into a single texel.
        BOOL film = aspect < 1 && SGModeFilmStyle(SGCurrentVisualMode());
        CGFloat start = film ? 0.09 : 0.02, span = film ? 0.16 : 0.10;
        for (int y = 0; y < side; y++) for (int x = 0; x < side; x++) {
            CGFloat risk = 0;
            for (int j = MAX(0, y - 1); j <= MIN(side - 1, y + 1); j++)
                for (int k = MAX(0, x - 1); k <= MIN(side - 1, x + 1); k++) {
                    CGFloat luminance = samples[j * side + k].luminance;
                    risk = MAX(risk, light ? (0.30 - luminance) / 0.25 : (luminance - start) / span);
                }
            // Feather into the sky and portrait gutters. Wide rows reach the edges.
            CGFloat weight = MIN(1, 0.5 + y * 0.25);
            if (aspect < 1 && (x == 0 || x == side - 1)) weight *= 0.5;
            uint8_t *pixel = pixels[y * side + x];
            pixel[3] = lround(255 * weight * MIN(1, risk));
            pixel[0] = pixel[1] = pixel[2] = light ? pixel[3] : 0;
        }
        *fade = CFBridgingRelease(CGBitmapContextCreateImage(context));
    }
    CGContextRelease(context);

    // Ignore isolated highlights (shadows in Light), but retain the sample's hue for sRGB blending.
    qsort_b(samples, count, sizeof(Sample), ^int(const void *a, const void *b) {
        CGFloat x = ((const Sample *)a)->luminance, y = ((const Sample *)b)->luminance;
        return x < y ? -1 : x > y;
    });
    const int quartile = count / 4;
    return samples[light ? quartile : count - 1 - quartile].rgb;
}

// Static mode art is fixed for the launch. A small, main-thread cache shares
// the quartile and 16x16 wash without retaining another full-size bitmap.
static NSInteger sceneSample(CGImageRef image, CGFloat aspect, BOOL light, id *fade) {
    static struct { CGFloat aspect; BOOL light; NSInteger rgb; id fade; } cache[8];
    static NSUInteger cursor;
    for (NSUInteger i = 0; i < 8; ++i) {
        if (cache[i].aspect != aspect || cache[i].light != light) continue;
        *fade = cache[i].fade;
        return cache[i].rgb;
    }
    NSInteger rgb = pictureSample(image, aspect, light, fade);
    cache[cursor] = (typeof(cache[0])){aspect, light, rgb, *fade};
    cursor = (cursor + 1) % 8;
    return rgb;
}

static CALayer *placeFade(CALayer *fade, CALayer *photo, id image, CGFloat opacity) {
    if (!image || opacity <= 0) {
        [fade removeFromSuperlayer];
        return nil;
    }
    if (!fade) {
        fade = [CALayer layer];
        [photo.superlayer insertSublayer:fade above:photo];
    }
    fade.frame = photo.frame;
    fade.contents = image;
    fade.opacity = opacity;
    return fade;
}

@implementation SGAppBackgroundView {
    CALayer *_picture, *_fade, *_regionFade;
    SGAppBackgroundLayer *_region;
    CGFloat _sampleAspect, _target, _sceneStrength;
    BOOL _light, _contrast;
}

+ (Class)layerClass { return SGAppBackgroundLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.clipsToBounds = YES;
        _picture = [CALayer layer];
        _picture.contentsGravity = kCAGravityResizeAspectFill;
        [self.layer addSublayer:_picture];
    }
    return self;
}

- (void)updatePictureOpacity {
    if (CGRectIsEmpty(self.bounds)) return;
    CGFloat aspect = self.bounds.size.width / self.bounds.size.height;
    if (_sampleAspect == aspect) return;
    _sampleAspect = aspect;
    BOOL scene = SGBackgroundEffectiveMode() == SGBackgroundScene;
    CGImageRef image = (__bridge CGImageRef)_picture.contents;
    id wash = nil;
    CGFloat opacity = 0;
    if (image) {
        NSInteger rgb = scene ? sceneSample(image, aspect, _light, &wash) : pictureSample(image, aspect, _light, NULL);
        _picture.opacity = 1 - SGBackgroundBlend(rgb, _light, _target);
        if (scene) {
            _picture.opacity = MIN(_picture.opacity, SGModeSceneOpacity(_contrast)) * _sceneStrength;
            // Only attenuate the excess over the safe exposure for a pure
            // highlight or shadow. Low strengths need no extra compositing.
            CGFloat safe = MAX(0, 1 - SGBackgroundBlend(_light ? 0 : 0xFFFFFF, _light, _target) - 1.0 / 255);
            if (_protectsRows && _picture.opacity > safe) opacity = 1 - safe / _picture.opacity;
        }
    }
    _fade = placeFade(_fade, _picture, wash, opacity);
    if (_region) _regionFade = placeFade(_regionFade, _region.sublayers.firstObject, wash, opacity);
    _region.sublayers.firstObject.opacity = _picture.opacity;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _picture.frame = self.bounds;
    _fade.frame = self.bounds;
    [self updatePictureOpacity];
    if (_region.superlayer) [self coverBacking:_region.superlayer];
    [CATransaction commit];
}

// Copy only the displayed wallpaper, never the scrolled rows or header.
// Keep its sampled contrast, strength and exact page-space crop during a handoff.
- (CALayer *)sceneIn:(UIView *)container {
    if (!_picture.contents || _picture.opacity <= 0 || SGBackgroundEffectiveMode() != SGBackgroundScene) return nil;
    CALayer *scene = [CALayer layer];
    scene.bounds = (CGRect){CGPointZero, container.bounds.size};
    scene.backgroundColor = self.layer.backgroundColor;
    CALayer *photo = [CALayer layer];
    photo.frame = CGRectOffset([self convertRect:_picture.frame toView:container],
                               -container.bounds.origin.x, -container.bounds.origin.y);
    photo.contentsGravity = _picture.contentsGravity;
    photo.contents = _picture.contents;
    photo.opacity = _picture.opacity;
    photo.masksToBounds = YES;
    [scene addSublayer:photo];
    placeFade(nil, photo, _fade.contents, _fade.opacity);
    return scene;
}

// The sticky header must obscure scrolled rows, but show the same page-space crop.
- (void)coverBacking:(CALayer *)backing {
    if (!_region) {
        _region = [SGAppBackgroundLayer layer];
        _region.zPosition = -1;
        _region.backgroundColor = self.layer.backgroundColor;
        CALayer *copy = [CALayer layer];
        copy.contentsGravity = _picture.contentsGravity;
        copy.contents = _picture.contents;
        copy.opacity = _picture.opacity;
        [_region addSublayer:copy];
        _regionFade = placeFade(nil, copy, _fade.contents, _fade.opacity);
    }
    if (_region.superlayer != backing) [backing addSublayer:_region];
    _region.frame = [self.layer convertRect:self.bounds toLayer:backing];
    CALayer *copy = _region.sublayers.firstObject;
    if (!CGRectEqualToRect(copy.frame, _region.bounds)) {
        copy.frame = _region.bounds;
        _regionFade.frame = _region.bounds;
    }
}

- (void)willMoveToSuperview:(UIView *)newSuperview {
    if (!newSuperview) [_region removeFromSuperlayer];
    [super willMoveToSuperview:newSuperview];
}

- (void)refresh:(id<SGPageTheme>)theme {
    SGBackgroundMode mode = SGBackgroundEffectiveMode();
    BOOL light = theme.style == UIUserInterfaceStyleLight;
    NSNumber *bound = objc_getAssociatedObject((__bridge id)theme.canvas.CGColor, SGBackgroundCanvasKey());
    BOOL increased = UIAccessibilityDarkerSystemColorsEnabled();
    CGFloat target = bound ? bound.doubleValue : 1.05 / (increased ? 7 : 4.5) - 0.05;
    if (!bound && !SGNativeUI()) {
        for (UIResponder *owner = self.superview; owner; owner = owner.nextResponder) {
            if (!SGAlbumPageHost(owner)) continue;
            // The custom background replaces the album field. Even over black the stock
            // secondary ink is only 65% white (80% with Increase Contrast).
            CGFloat ink = SGLinearComponent(increased ? 204 : 165);
            target = (ink + 0.05) / (increased ? 7 : 4.5) - 0.05;
            break;
        }
    }
    UIColor *color = theme.canvas ?: UIColor.blackColor;
    UIImage *image = nil;
    CGFloat strength = mode == SGBackgroundScene ? SGModePhotoStrength(SGCurrentVisualMode()) / 100.0 : 0;
    if (_sceneStrength != strength) _sampleAspect = 0;
    _sceneStrength = strength;
    if (mode == SGBackgroundSolid) color = SGColorRGB(SGConstrainRGB(SGBackgroundRGB(), light, target));
    else if (mode == SGBackgroundPhoto) image = SGBackgroundPhotoImage();
    else if (mode == SGBackgroundArtwork) image = SGCurrentArtwork();
    else if (strength > 0) image = SGModeWallpaper();
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (image.CGImage) {
        color = light ? UIColor.whiteColor : UIColor.blackColor;
        if (_light != light || _target != target || _contrast != increased) _sampleAspect = 0;
        _contrast = increased;
        _light = light;
        _target = target;
    }
    self.layer.backgroundColor = color.CGColor;
    _region.backgroundColor = color.CGColor;
    CALayer *copy = _region.sublayers.firstObject;
    id contents = (__bridge id)image.CGImage;
    if (_picture.contents != contents) {
        _sampleAspect = 0;
        [_picture removeAnimationForKey:@"artwork"];
        [copy removeAnimationForKey:@"artwork"];
        if (contents && self.window && mode == SGBackgroundArtwork && !UIAccessibilityIsReduceMotionEnabled() && !SGOptimizedModeActive()) {
            CATransition *fade = [CATransition animation];
            fade.type = kCATransitionFade;
            fade.duration = 0.3;
            [_picture addAnimation:fade forKey:@"artwork"];
            [copy addAnimation:fade forKey:@"artwork"];
        }
        _picture.contents = contents;
        copy.contents = contents;
    }
    [self updatePictureOpacity];
    [CATransaction commit];
}
@end
