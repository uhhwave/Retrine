#import "HomeCinema.h"
#import "HomeCinemaLight.h"
#import "HomeCaptions.inc"
#import "Home.h"
#import "Core/SGCinemaBar.h"
#import "Core/SGPrefs.h"
#import "Core/SGViewTree.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRTokens.h"
#import <objc/runtime.h>

UIColor *SGRHomeCinemaFill(void) {
    static UIColor *glass, *opaque;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSInteger shade = SGCinemaBarColors(SGCurrentVisualMode()).shade;
        opaque = [UIColor colorWithRed:((shade >> 16) & 255)/255.0 green:((shade >> 8) & 255)/255.0
                                 blue:(shade & 255)/255.0 alpha:1];
        glass = [opaque colorWithAlphaComponent:.76];
    });
    return SGRHomeSolidGlass() ? opaque : glass;
}

// A single small premultiplied highlight map for the launch scene. The
// existing glass, mat or backing supplies the colour underneath it.
static UIImage *reflection(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SGVisualMode mode = SGCurrentVisualMode();
        NSInteger ink = SGCinemaBarColors(mode).ink;
        const size_t w = 160, h = 80;
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(NULL, w, h, 8, 4*w, space,
            (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(space);
        if (!context) return;
        uint8_t *pixel = CGBitmapContextGetData(context);
        for (size_t y = 0; y < h; y++) {
            for (size_t x = 0; x < w; x++) {
                float a = homeGlassAlpha(mode, (float)x/(w-1), (float)y/(h-1));
                *pixel++ = lroundf(((ink >> 16) & 255)*a);
                *pixel++ = lroundf(((ink >> 8) & 255)*a);
                *pixel++ = lroundf((ink & 255)*a);
                *pixel++ = lroundf(255*a);
            }
        }
        CGImageRef bitmap = CGBitmapContextCreateImage(context);
        if (bitmap) {
            image = [UIImage imageWithCGImage:bitmap];
            CGImageRelease(bitmap);
        }
        CGContextRelease(context);
    });
    return image;
}

typedef NS_ENUM(NSUInteger, HomeFinish) {
    HomeCompact, HomeAlbum, HomePlaylist, HomeMix, HomePanel
};

// Compact artwork always wins over type. Spotify usually identifies an album
// or playlist in the detail. A mix often has only a list of artists, with the
// title and number already printed on the image. Never guess from its name.
static HomeFinish shelfKind(UIView *card, UIView *art) {
    if (art.bounds.size.width < 120) return HomeCompact;
    __block NSString *type = nil;
    __block NSUInteger lines = 0;
    SGForEachView(card, ^(UIView *view) {
        if (type || ![view isKindOfClass:UILabel.class] || [view isDescendantOfView:art]) return;
        NSString *text = ((UILabel *)view).text;
        if (!text.length || !SGShownUnder(view, card) ||
            [view.accessibilityIdentifier containsString:@"SponsoredLabel"]) return;
        lines++;
        NSRange dot = [text rangeOfString:@" • "];
        NSString *prefix = dot.location == NSNotFound ? text : [text substringToIndex:dot.location];
        if (SGRHomeIsMediaType(prefix)) type = prefix.lowercaseString;
    });
    if (type && ([type isEqual:@"playlist"] || [type isEqual:SGL(@"settings.pixie.category.playlist", @"Playlist").lowercaseString]))
        return HomePlaylist;
    return !type && lines == 1 ? HomeMix : HomeAlbum;
}

static char finishKey;
static const UIControlEvents press = UIControlEventTouchDown | UIControlEventTouchDragEnter;
static const UIControlEvents releasePress = UIControlEventTouchUpInside | UIControlEventTouchUpOutside |
                                             UIControlEventTouchCancel | UIControlEventTouchDragExit;

@interface SGRHomeCinemaFinish : NSObject
@property(nonatomic,weak) UIView *card, *host;
@property(nonatomic,weak) UIImageView *source;
@property(nonatomic,weak) UIImage *sample;
@property(nonatomic,strong) UIColor *tint;
@property(nonatomic,strong) CALayer *light;
@property(nonatomic,strong) CAGradientLayer *caption;
@property(nonatomic) HomeFinish kind;
@property(nonatomic) CGFloat originalRadius, radius;
@property(nonatomic) BOOL originalClip, waiting, solid;
@property(nonatomic,copy) CALayerCornerCurve originalCurve;
- (void)detach;
@end

@implementation SGRHomeCinemaFinish
- (void)refresh:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refresh:nil]; });
        return;
    }
    [self.card setNeedsLayout];
}

- (void)feedback:(BOOL)down {
    if (_solid || _light.hidden) return;
    BOOL still = SGRReduceMotion();
    [CATransaction begin];
    [CATransaction setDisableActions:still];
    [CATransaction setAnimationDuration:down ? .09 : .17];
    _light.opacity = down && !still ? 1 : .74;
    [CATransaction commit];
}
- (void)down { [self feedback:YES]; }
- (void)up { [self feedback:NO]; }

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(CALayer *)layer
                         change:(NSDictionary *)change context:(void *)context {
    if (!CGRectIsEmpty(layer.bounds)) {
        [layer removeObserver:self forKeyPath:@"bounds"];
        _waiting = NO;
        [_card setNeedsLayout];
    }
}

- (void)detach {
    UIView *host = _host;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_waiting) {
        [host.layer removeObserver:self forKeyPath:@"bounds"];
        _waiting = NO;
    }
    if (_source) {
        SGRObserveImageForKey(_source, (__bridge const void *)self, nil);
        _source = nil;
    }
    if (_kind != HomePanel && _radius && host.layer.cornerRadius == _radius) {
        host.layer.cornerRadius = _originalRadius;
        host.layer.cornerCurve = _originalCurve;
        host.layer.masksToBounds = _originalClip;
    }
    if ([_card isKindOfClass:UIControl.class]) {
        [(UIControl *)_card removeTarget:self action:@selector(down) forControlEvents:press];
        [(UIControl *)_card removeTarget:self action:@selector(up) forControlEvents:releasePress];
    }
    [_light removeFromSuperlayer];
    [_caption removeFromSuperlayer];
}
- (void)dealloc {
    // A bitmap can move to another card before its original button goes away.
    if (_source) SGRObserveImageForKey(_source, (__bridge const void *)self, nil);
    if (_waiting) [_host.layer removeObserver:self forKeyPath:@"bounds"];
}
@end

void SGRHomeCinemaClear(UIView *card) {
    SGRHomeCinemaFinish *finish = objc_getAssociatedObject(card, &finishKey);
    if (!finish) return;
    [finish detach];
    objc_setAssociatedObject(card, &finishKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static SGRHomeCinemaFinish *finishFor(UIView *card, UIView *host, HomeFinish kind) {
    SGRHomeCinemaFinish *finish = objc_getAssociatedObject(card, &finishKey);
    BOOL solid = SGRHomeSolidGlass();
    if (finish && finish.host == host && finish.kind == kind && finish.solid == solid) return finish;
    if (finish) SGRHomeCinemaClear(card);
    finish = [SGRHomeCinemaFinish new];
    finish.host = host;
    finish.card = card;
    finish.kind = kind;
    finish.solid = solid;
    finish.originalClip = host.layer.masksToBounds;
    finish.originalCurve = host.layer.cornerCurve;
    finish.originalRadius = host.layer.cornerRadius;
    finish.light = [CALayer layer];
    finish.light.cornerCurve = kCACornerCurveContinuous;
    finish.light.opacity = .74;
    if (!solid && (kind == HomePanel || kind == HomeMix)) {
        finish.light.contents = (__bridge id)reflection().CGImage;
        finish.light.masksToBounds = YES;
        finish.light.borderWidth = .5;
        finish.light.borderColor = [UIColor colorWithWhite:1 alpha:.32].CGColor;
        if ([card isKindOfClass:UIControl.class] && SGEnabled(SGRKeyGlassInteractive)) {
            [(UIControl *)card addTarget:finish action:@selector(down) forControlEvents:press];
            [(UIControl *)card addTarget:finish action:@selector(up) forControlEvents:releasePress];
        }
    }
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:finish selector:@selector(refresh:) name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    [center addObserver:finish selector:@selector(refresh:) name:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil];
    objc_setAssociatedObject(card, &finishKey, finish, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return finish;
}

// The layer belongs inside the existing surface, under its caption shading,
// artwork, playback indicator and labels. Top picks supplies its cached tint.
void SGRHomeCinemaPanel(UIView *card, UIView *surface, CGFloat radius, UIColor *tint) {
    SGRHomeCinemaFinish *finish = finishFor(card, surface, HomePanel);
    CALayer *light = finish.light;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (light.superlayer != surface.layer) [surface.layer insertSublayer:light atIndex:0];
    if (!CGRectEqualToRect(light.frame, surface.bounds)) light.frame = surface.bounds;
    if (light.cornerRadius != radius) light.cornerRadius = radius;
    if (!finish.solid && finish.tint != tint) {
        finish.tint = tint;
        light.backgroundColor = [tint colorWithAlphaComponent:.65].CGColor;
    }
    [CATransaction commit];
}

// Let playlist artwork colour the support below it. A late bitmap or an
// asynchronous swatch must still belong to this exact card and image.
static void updateTint(SGRHomeCinemaFinish *finish) {
    UIImageView *source = finish.source;
    UIImage *image = source.image;
    if (image == finish.sample && (image || !finish.caption.backgroundColor)) return;
    finish.sample = image;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    finish.caption.backgroundColor = NULL;
    [CATransaction commit];
    if (!image || image.isSymbolImage || image.images.count) return;
    __weak SGRHomeCinemaFinish *weakFinish = finish;
    SGRHomeTintForCover(image, YES, ^(UIColor *color) {
        SGRHomeCinemaFinish *current = weakFinish;
        if (!current || current.sample != image || current.source.image != image ||
            ![current.source isDescendantOfView:current.host] || ![current.host isDescendantOfView:current.card]) return;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        current.caption.backgroundColor = [color colorWithAlphaComponent:.65].CGColor;
        [CATransaction commit];
    });
}

static void captionUnder(SGRHomeCinemaFinish *finish) {
    UIView *card = finish.card, *art = finish.host;
    CGRect rect = [art convertRect:art.bounds toView:card];
    CGFloat height = CGRectGetMaxY(card.bounds) - CGRectGetMaxY(rect);
    if (height < 12 || !isfinite(height)) {
        finish.caption.hidden = YES;
        return;
    }
    CAGradientLayer *caption = finish.caption;
    if (!caption) {
        finish.caption = caption = [CAGradientLayer layer];
        if (finish.solid) {
            caption.backgroundColor = [UIColor colorWithWhite:.09 alpha:1].CGColor;
        } else {
            id clear = (id)UIColor.clearColor.CGColor;
            id shade = (id)[UIColor colorWithWhite:.025 alpha:finish.kind == HomeCompact ? .28 : .46].CGColor;
            caption.colors = @[clear, shade, shade, clear];
            caption.locations = @[@0, @.21, @.84, @1];
        }
        caption.cornerRadius = 5;
        caption.cornerCurve = kCACornerCurveContinuous;
        [card.layer insertSublayer:caption atIndex:0];
    }
    caption.hidden = NO;
    CGRect frame = CGRectMake(rect.origin.x, CGRectGetMaxY(rect), rect.size.width, height);
    if (!CGRectEqualToRect(caption.frame, frame)) caption.frame = frame;
    if (finish.kind != HomePlaylist || finish.solid) return;
    static char bitmapKey;
    UIImageView *source = (id)SGFindRemembered(art, &bitmapKey, ^BOOL(UIView *view) {
        return [view isKindOfClass:UIImageView.class] && !((UIImageView *)view).image.isSymbolImage;
    });
    if (source != finish.source) {
        const void *key = (__bridge const void *)finish;
        if (finish.source) SGRObserveImageForKey(finish.source, key, nil);
        finish.sample = nil;
        finish.source = source;
        __weak SGRHomeCinemaFinish *weakFinish = finish;
        if (source) SGRObserveImageForKey(source, key, ^(UIImageView *view) {
            SGRHomeCinemaFinish *current = weakFinish;
            if (current.source == view && [view isDescendantOfView:current.host]) updateTint(current);
        });
    }
    updateTint(finish);
}

void SGRHomeCinemaShelf(UIView *card, UIView *art) {
    CGSize size = art.bounds.size;
    CGFloat side = MIN(size.width, size.height);
    if (!art || art == card || ![art isDescendantOfView:card]) {
        SGRHomeCinemaClear(card);
        return;
    }
    if (CGRectIsEmpty(art.bounds)) {
        SGRHomeCinemaFinish *pending = finishFor(card, art, HomeCompact);
        pending.light.hidden = pending.caption.hidden = YES;
        if (!pending.waiting) {
            pending.waiting = YES;
            [art.layer addObserver:pending forKeyPath:@"bounds" options:0 context:NULL];
        }
        return;
    }
    if (side < 36 || fabs(size.width - size.height) > MAX(2, side * .04) ||
        art.layer.cornerRadius >= side / 2 - .5) {
        SGRHomeCinemaClear(card);
        return;
    }
    HomeFinish kind = shelfKind(card, art);
    SGRHomeCinemaFinish *finish = finishFor(card, art, kind);
    CALayer *light = finish.light;
    CGFloat radius = SGRCinemaCoverRadius(side);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    finish.radius = radius;
    if (art.layer.cornerRadius != radius) art.layer.cornerRadius = radius;
    if (art.layer.cornerCurve != kCACornerCurveContinuous) art.layer.cornerCurve = kCACornerCurveContinuous;
    if (!art.layer.masksToBounds) art.layer.masksToBounds = YES;

    // The two points already either side of an Encore square are enough
    // for the mix glint. Never place a texture in front of the bitmap.
    CGFloat lip = kind == HomeMix && !finish.solid ? 1.5 : 0;
    CGRect frame = CGRectInset(art.frame, -lip, -lip);
    if (light.superlayer != art.layer.superlayer)
        [art.layer.superlayer insertSublayer:light below:art.layer];
    light.hidden = finish.solid;
    if (!CGRectEqualToRect(light.frame, frame)) {
        light.frame = frame;
        light.cornerRadius = radius + lip;
        if (!lip && !finish.solid) {
            light.shadowPath = [UIBezierPath bezierPathWithRoundedRect:light.bounds cornerRadius:radius].CGPath;
            light.shadowOpacity = kind == HomeCompact ? .33 : .5;
            light.shadowRadius = kind == HomeCompact ? 1.6 : 3;
            light.shadowOffset = CGSizeMake(0, kind == HomeCompact ? 1 : 2);
        }
    }
    captionUnder(finish);
    [CATransaction commit];
}