#import <CoreImage/CoreImage.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRHeroVeil.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Artist.h"
#import "ArtistPhotoShape.h"

// The shape's height: a share of the page's width, no more than a share of the page's height or kMost, never under kLeast.
static const CGFloat kPortraitShare = 0.66, kCircleShare = 0.56, kPageShare = 0.34, kMost = 320, kLeast = 96;
static const CGFloat kPortraitAspect = 0.8;   // the card's width over its height
static const CGFloat kPortraitRadius = 0.11;  // of its width
static const CGFloat kGlyphShare = 0.4;       // the placeholder's, of the shape's width
static const CGFloat kShadowRadius = 20, kShadowDrop = 10, kShadowAlpha = 0.34;
// The shape is whole down to kFadeFrom of its height and gone at kFadeTo.
static const CGFloat kFadeFrom = 0.8, kFadeTo = 0.35;
// The backdrop is a picture this many pixels across, blurred by a share of that: nothing in it is finer than its texels.
static const CGFloat kBackdropPixels = 160, kBackdropBlur = 0.07;

SGRArtistPhotoStyle SGRArtistPhotoStyleNow(void) {
    NSInteger index = SGInt(SGRKeyArtistPhotoStyle, SGRArtistPhotoClassic);
    return index > SGRArtistPhotoClassic && index < SGRArtistPhotoStyleCount ? (SGRArtistPhotoStyle)index : SGRArtistPhotoClassic;
}

CGSize SGRArtistPhotoShapeSize(SGRArtistPhotoStyle style, CGFloat width, CGFloat pageHeight, CGFloat room) {
    if (style == SGRArtistPhotoClassic) return CGSizeZero;
    CGFloat height = MIN(kMost, width * (style == SGRArtistPhotoCircle ? kCircleShare : kPortraitShare));
    if (pageHeight > 0) height = MIN(height, pageHeight * kPageShare);
    height = round(MAX(kLeast, MIN(height, room)));
    return CGSizeMake(round(height * SGRArtistPhotoAspect(style)), height);
}

CGFloat SGRArtistPhotoAspect(SGRArtistPhotoStyle style) {
    return style == SGRArtistPhotoPortrait ? kPortraitAspect : 1;
}

CGFloat SGRArtistPhotoRounding(SGRArtistPhotoStyle style) {
    return style == SGRArtistPhotoCircle ? 0.5 : style == SGRArtistPhotoPortrait ? kPortraitRadius : 0;
}

@implementation SGRArtistPhotoShape {
    UIImageView *_glyph;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = kShadowAlpha;
    self.layer.shadowRadius = kShadowRadius;
    self.layer.shadowOffset = CGSizeMake(0, kShadowDrop);
    _media = [UIView new];
    _media.clipsToBounds = YES;
    _media.layer.cornerCurve = kCACornerCurveContinuous;
    [self addSubview:_media];
    _glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.mic"]];
    _glyph.contentMode = UIViewContentModeScaleAspectFit;
    [_media addSubview:_glyph];
    return self;
}

- (void)setFieldColor:(UIColor *)color {
    if ([_fieldColor isEqual:color]) return;
    _fieldColor = [color copy];
    _media.backgroundColor = SGRElevated(color);
    _glyph.tintColor = SGRTertiary();
}

- (void)setStyle:(SGRArtistPhotoStyle)style {
    if (_style == style) return;
    _style = style;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    CGFloat radius = bounds.size.width * SGRArtistPhotoRounding(_style);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _media.frame = bounds;
    // A circle keeps its own curve: a continuous corner of half the side bulges past it.
    _media.layer.cornerCurve = _style == SGRArtistPhotoCircle ? kCACornerCurveCircular : kCACornerCurveContinuous;
    _media.layer.cornerRadius = radius;
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:radius].CGPath;
    [CATransaction commit];
    CGFloat side = round(bounds.size.width * kGlyphShare);
    _glyph.frame = CGRectMake(round((bounds.size.width - side) / 2), round((bounds.size.height - side) / 2), side, side);
}

- (void)standAt:(CGPoint)foot size:(CGSize)size whole:(CGFloat)whole {
    CGFloat share = MAX(0, MIN(1, whole)), alpha = SGRHeroVeilRamp((share - kFadeTo) / (kFadeFrom - kFadeTo));
    CGAffineTransform shrink = share < 1 && share > 0 ? CGAffineTransformMakeScale(share, share) : CGAffineTransformIdentity;
    CGRect bounds = (CGRect){CGPointZero, size};
    CGPoint center = CGPointMake(foot.x, foot.y - size.height * share / 2);
    if (!CGRectEqualToRect(self.bounds, bounds)) self.bounds = bounds;
    if (!CGAffineTransformEqualToTransform(self.transform, shrink)) self.transform = shrink;
    if (!CGPointEqualToPoint(self.center, center)) self.center = center;
    if (self.alpha != alpha) self.alpha = alpha;
}
@end

void SGRArtistPhotoBackdrop(UIImage *photo, void (^done)(UIImage *backdrop)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        static CIContext *context;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ context = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer: @YES}]; });
        UIImage *backdrop = nil;
        CGFloat longest = MAX(photo.size.width, photo.size.height);
        if (longest > 0) {
            CGFloat scale = kBackdropPixels / longest;
            CGSize size = CGSizeMake(MAX(1, round(photo.size.width * scale)), MAX(1, round(photo.size.height * scale)));
            UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat new];
            format.scale = 1;
            format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
            UIImage *small = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *drawn) {
                [photo drawInRect:(CGRect){CGPointZero, size}];
            }];
            CIImage *input = [CIImage imageWithCGImage:small.CGImage];
            CIImage *soft = [[input imageByClampingToExtent] imageByApplyingGaussianBlurWithSigma:kBackdropPixels * kBackdropBlur];
            CGImageRef pixels = [context createCGImage:soft fromRect:input.extent];
            if (pixels) backdrop = [UIImage imageWithCGImage:pixels];
            CGImageRelease(pixels);
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(backdrop); });
    });
}
