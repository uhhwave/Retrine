#import "SGAppBackgroundView.h"
#import "SGAppBackground.h"
#import "SGAppBackgroundStore.h"
#import "SGAppBackgroundPhoto.h"
#import "SGBackgroundContrast.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Settings/SGModPage.h"

@interface SGAppBackgroundLayer : CALayer
@end
@implementation SGAppBackgroundLayer
@end

@implementation SGAppBackgroundView {
    CALayer *_picture;
    SGAppBackgroundLayer *_region;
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

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _picture.frame = self.bounds;
    if (_region.superlayer) [self coverBacking:_region.superlayer];
    [CATransaction commit];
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
    }
    if (_region.superlayer != backing) [backing addSublayer:_region];
    _region.frame = [self.layer convertRect:self.bounds toLayer:backing];
    _region.sublayers.firstObject.frame = _region.bounds;
}

- (void)willMoveToSuperview:(UIView *)newSuperview {
    if (!newSuperview) [_region removeFromSuperlayer];
    [super willMoveToSuperview:newSuperview];
}

- (void)refresh:(id<SGPageTheme>)theme {
    SGBackgroundMode mode = SGBackgroundEffectiveMode();
    BOOL light = theme.style == UIUserInterfaceStyleLight;
    NSNumber *bound = objc_getAssociatedObject((__bridge id)theme.canvas.CGColor, SGBackgroundCanvasKey());
    CGFloat target = bound ? bound.doubleValue : (UIAccessibilityDarkerSystemColorsEnabled() ? 0.025 : 0.055);
    UIColor *color = theme.canvas ?: UIColor.blackColor;
    UIImage *image = nil;
    if (mode == SGBackgroundSolid) color = SGColorRGB(SGConstrainRGB(SGBackgroundRGB(), light, target));
    else if (mode == SGBackgroundPhoto) image = SGBackgroundPhotoImage();
    else if (mode == SGBackgroundArtwork) image = SGCurrentArtwork();
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (image) {
        color = light ? UIColor.whiteColor : UIColor.blackColor;
        NSInteger extreme = SGConstrainRGB(light ? 0 : 0xFFFFFF, light, target) & 255;
        _picture.opacity = (light ? 255 - extreme : extreme) / 255.0;
    }
    self.layer.backgroundColor = color.CGColor;
    _region.backgroundColor = color.CGColor;
    CALayer *copy = _region.sublayers.firstObject;
    copy.opacity = _picture.opacity;
    id contents = (__bridge id)image.CGImage;
    if (_picture.contents != contents) {
        [_picture removeAnimationForKey:@"artwork"];
        [copy removeAnimationForKey:@"artwork"];
        if (contents && self.window && mode == SGBackgroundArtwork && !UIAccessibilityIsReduceMotionEnabled()) {
            CATransition *fade = [CATransition animation];
            fade.type = kCATransitionFade;
            fade.duration = 0.3;
            [_picture addAnimation:fade forKey:@"artwork"];
            [copy addAnimation:fade forKey:@"artwork"];
        }
        _picture.contents = contents;
        copy.contents = contents;
    }
    [CATransaction commit];
}
@end
