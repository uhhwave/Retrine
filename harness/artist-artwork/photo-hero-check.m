// The artist's hero (Redesigned/Artist/ArtistHeader.x, compiled whole) on a page with its field (ArtistField.x), showing
// the photos of photo-fixtures.h. The first argument says what is checked:
//
//   on <photo> <dir>   (-spotifyglass.redesign.artist.adaptivePhoto YES) the photo read once, the page's field in the
//                      colour picked against the field's own palette colour for it, the photo filling the hero as it
//                      always does
//   off <photo> <dir>  the setting off: nothing read, no colour given to the field
//                      Both draw the page to <dir>/<photo>-<on|off>.png and the hero above its dissolve to
//                      <dir>/<photo>-<on|off>-photo.png, which photo-check.sh requires to be the same bytes on and off
//                      (and compares an off page with an earlier revision's)
//   swap               (on) a photo replaced by another while it is read: the first one's read and colour never reach
//                      the page
//   source             (on, with Apple Music's photo) Apple Music's photo arriving and the page's identity changing while
//                      it is read, so that the hero goes back to Spotify's: Apple's colour never reaches the page
//
//   styles             the Portrait and Circle header styles through the whole header pass: the shape's place, size and
//                      collapse on phones, an iPad and on its side, the photo and its motion in it, no photo, and Classic
//                      drawn as before once it is picked again
//
// <photo> is faceAtBottom, largeFace, noFace or dark. Logs PASS or FAIL lines and exits 1 on the first failure
// (../harness-fail.h).
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRField.h"
#import "Redesigned/Kit/SGRHeaderClip.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Kit/SGRStretchHero.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"

static SGBackgroundMode backgroundMode;
SGBackgroundMode SGBackgroundEffectiveMode(void) { return backgroundMode; }
NSNotificationName const SGAppBackgroundChanged = @"SGAppBackgroundChanged";
#if __has_include("Redesigned/Kit/SGRCoverRead.h")
#import "Redesigned/Kit/SGRCoverRead.h"
#define PHOTO_READ 1
#endif
#import "Redesigned/Artist/Artist.h"
#import "ArtistPhotoShape.h"
#import "../harness-fail.h"
#import "photo-fixtures.h"

// The classes the two files hook, which the harness never lays out but the page.
@interface _TtC32CreativeWorkPlatform_TemplateKit12TemplateView : UIView @end
@implementation _TtC32CreativeWorkPlatform_TemplateKit12TemplateView @end
@interface _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView : UIView @end
@implementation _TtC32CreativeWorkPlatform_TemplateKit28CreativeWorkTemplateListView @end
@interface _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton : UIView @end
@implementation _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton @end
@interface _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView : UIView @end
@implementation _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView @end
@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
@implementation _TtC12Element_List18CollectionViewCell @end
@interface MockTemplateKitHeaderContainer : UIView @end
@implementation MockTemplateKitHeaderContainer @end
@interface MockPodcastTouchForwardingView : UIView
@property (nonatomic, weak) UIView *container;
@end
@implementation MockPodcastTouchForwardingView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return [_container hitTest:[self convertPoint:point toView:_container] withEvent:event];
}
@end
@interface MockHeaderForegroundView : UIView @end
@implementation MockHeaderForegroundView @end

@interface UIView (SGRArtistHero)
- (void)followArtwork:(UIImageView *)source;
- (void)updateAppleArtwork:(UIView *)header name:(NSString *)name;
- (void)showFile:(NSURL *)file;
@end

static const CGFloat kWidth = 402, kHeroHeight = 470, kPageHeight = 874, kShotScale = 3;
// The share of the hero's height the hero's dissolve into the page's colour covers, at its foot (ArtistHeader.x).
static const CGFloat kDissolveShare = 0.46;

#pragma mark - the boundaries

// Vision, counted, on the read's queue; the real detector answers. The first two passes wait for the harness to let
// them go while it holds them.
static NSUInteger visionPasses;
static dispatch_semaphore_t visionHolds[2];
static BOOL secondPassEntered;
#ifdef PHOTO_READ
BOOL SGRCoverReadTestSubjects(CGImageRef bitmap, SGRCoverVision vision, NSArray<NSValue *> **faces, NSArray<NSValue *> **objects) {
    NSUInteger pass = visionPasses++;
    if (pass == 1 && visionHolds[1])
        dispatch_async(dispatch_get_main_queue(), ^{ secondPassEntered = YES; });
    if (pass < 2 && visionHolds[pass]) dispatch_semaphore_wait(visionHolds[pass], DISPATCH_TIME_FOREVER);
    return vision(bitmap, faces, objects);
}
#endif

// The photo's watch: the last block the hero gave it, fired by the harness when the photo changes.
static void (^observed)(UIImageView *);
BOOL SGRObserveImage(UIImageView *view, void (^changed)(UIImageView *view)) {
    observed = changed;
    return YES;
}

// Apple Music's artist artwork: the request's completion, answered by the harness.
static void (^appleDone)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome);
extern void (^ArtistPosterReply)(UIImage *);
extern UIImage *ArtistOpeningPoster;
static BOOL requestedPhoto, requestedMotion;
BOOL SGMotionArtistHasMatch(NSString *pageID, NSString *artist) { return ArtistOpeningPoster != nil; }
void SGMotionArtistArtwork(NSString *pageID, NSString *name, NSArray *titles, BOOL tracks, CGFloat pixels, BOOL photo, BOOL motion,
                          void (^done)(UIImage *, NSURL *, SGMotionArtistArtworkOutcome)) {
    if (tracks) HARNESS_FAIL(@"dated photo fixture rows were treated as popular tracks");
    appleDone = done;
    requestedPhoto = photo;
    requestedMotion = motion;
}

#import "../harness-wait.h"
#import "../album/detail-transition.h"

#pragma mark - the page

typedef struct {
    UIView *page, *hero;
    UIImageView *source;
} Page;

static Page makePage(UIImage *photo) {
    Page p;
    p.page = [[_TtC32CreativeWorkPlatform_TemplateKit12TemplateView alloc] initWithFrame:CGRectMake(0, 0, kWidth, kPageHeight)];
    p.page.traitOverrides.displayScale = kShotScale;
    p.page.accessibilityIdentifier = @"creator-page";
    [p.page layoutIfNeeded];
    HARNESS_CHECK([p.page.subviews.firstObject isKindOfClass:SGRArtworkField.class]);
    p.hero = [[NSClassFromString(@"SGRArtistHero") alloc] initWithFrame:CGRectMake(0, 0, kWidth, kHeroHeight)];
    HARNESS_CHECK(p.hero);
    [p.page addSubview:p.hero];
    p.source = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kWidth, 424)];
    p.source.image = photo;
    [p.hero followArtwork:p.source];
    [p.hero layoutIfNeeded];
    return p;
}

static SGRArtworkField *fieldOf(Page p) {
    return (SGRArtworkField *)p.page.subviews.firstObject;
}

// The hero's own photo view: it sits in the hero's stretching content, not directly under the hero.
static UIImageView *pictureOf(Page p) {
    return [p.hero valueForKey:@"picture"];
}

static CGColorSpaceRef sRGB(void) {
    static CGColorSpaceRef space;
    if (!space) space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    return space;
}

// RGBA8 rows from the top, drawn by `draw` in points from the top left at `scale`.
static NSMutableData *pixels(size_t wide, size_t high, CGFloat scale, void (^draw)(CGContextRef c)) {
    NSMutableData *data = [NSMutableData dataWithLength:wide * high * 4];
    CGContextRef c = CGBitmapContextCreate(data.mutableBytes, wide, high, 8, wide * 4, sRGB(), (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(c, 0, high);
    CGContextScaleCTM(c, scale, -scale);
    UIGraphicsPushContext(c);
    draw(c);
    UIGraphicsPopContext();
    CGContextRelease(c);
    return data;
}

// `layer` from its top left, `size` points of it, drawn to a PNG at kShotScale.
static void writeLayer(CALayer *layer, CGSize size, NSString *path) {
    size_t wide = (size_t)(size.width * kShotScale), high = (size_t)(size.height * kShotScale);
    NSData *page = pixels(wide, high, kShotScale, ^(CGContextRef c) { [layer renderInContext:c]; });
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)page);
    CGImageRef image = CGImageCreate(wide, high, 8, 32, wide * 4, sRGB(), (CGBitmapInfo)kCGImageAlphaPremultipliedLast, provider, NULL, NO,
                                     kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    HARNESS_CHECK([UIImagePNGRepresentation([UIImage imageWithCGImage:image]) writeToFile:path atomically:YES]);
    CGImageRelease(image);
}

// The page to <dir>/<photo>-<state>.png, and the hero above its dissolve -- the photo and the scrim over its top, none
// of it in the page's colour -- to <dir>/<photo>-<state>-photo.png.
static void writeShots(Page p, const char *dir, const char *photo, NSString *state) {
    NSString *base = [@(dir) stringByAppendingPathComponent:[NSString stringWithFormat:@"%s-%@", photo, state]];
    writeLayer(p.page.layer, p.page.bounds.size, [base stringByAppendingString:@".png"]);
    CGFloat height = p.hero.bounds.size.height;
    writeLayer(p.hero.layer, CGSizeMake(p.hero.bounds.size.width, height - round(height * kDissolveShare)),
               [base stringByAppendingString:@"-photo.png"]);
}

static UIImage *fixtureNamed(NSString *name) {
    NSDictionary<NSString *, UIImage *(^)(void)> *all = @{
        @"faceAtBottom": ^{ return faceAtBottomPhoto(); },
        @"largeFace": ^{ return largeFacePhoto(); },
        @"noFace": ^{ return noFacePhoto(); },
        @"dark": ^{ return darkPhoto(); },
    };
    if (!all[name]) HARNESS_FAIL(@"no photo named %@", name);
    return all[name]();
}

#ifdef PHOTO_READ
#pragma mark - what the page should show

// SGRPalette's colour for the photo, as the page's field would take it without the read.
static UIColor *paletteColour(UIImage *photo) {
    __block UIColor *colour = nil;
    [SGRPalette paletteForImage:photo request:(SGRPaletteRequest){.artistPhoto = YES} completion:^(SGRPalette *palette) { colour = palette.fieldColor; }];
    HARNESS_AWAIT(colour != nil);
    return colour;
}

static SGRPhotoReading *readingOf(UIImage *photo) {
    __block SGRPhotoReading *reading = nil;
    HARNESS_CHECK(SGRPhotoRead(photo, ^(SGRPhotoReading *read) { reading = read; }));
    HARNESS_AWAIT(reading != nil);
    return reading;
}

static BOOL sameColour(UIColor *one, UIColor *other) {
    CGFloat a[4], b[4];
    [one getRed:&a[0] green:&a[1] blue:&a[2] alpha:&a[3]];
    [other getRed:&b[0] green:&b[1] blue:&b[2] alpha:&b[3]];
    for (int i = 0; i < 4; i++) {
        if (fabs(a[i] - b[i]) > 1e-4) return NO;
    }
    return YES;
}

// The page in the read photo's colour: the hero's reading the photo's, the field's palette colour SGRPalette's for the
// photo, and the field's colour the one picked from the two.
static void checkColour(Page p, UIImage *photo, NSString *name) {
    SGRPhotoReading *expected = readingOf(photo);
    UIColor *palette = paletteColour(photo);
    SGRPhotoReading *reading = [p.hero valueForKey:@"_photoReading"];
    if (reading.identity != expected.identity) HARNESS_FAIL(@"%@: the hero's reading is another picture's", name);
    if (!sameColour(fieldOf(p).paletteColor, palette)) HARNESS_FAIL(@"%@: the field's palette colour is not SGRPalette's for the photo", name);
    UIColor *picked = SGRPhotoPageColor(expected, palette);
    if (!sameColour(fieldOf(p).fieldColor, picked) || !sameColour(fieldOf(p).overrideColor, picked))
        HARNESS_FAIL(@"%@: the page is %@, not the colour picked, %@", name, fieldOf(p).fieldColor, picked);
}

static BOOL settled(Page p) {
    return fieldOf(p).overrideColor != nil;
}
#endif

static UIView *findClassIn(UIView *root, NSString *name) {
    if ([NSStringFromClass(root.class) isEqualToString:name]) return root;
    for (UIView *child in root.subviews) {
        UIView *found = findClassIn(child, name);
        if (found) return found;
    }
    return nil;
}

// Square photo with green upper 75%, bright blue lower 25%, and crisp white vertical bars in the 88%..95% band.
static UIImage *lowerDetailSquareStill(void) {
    CGFloat side = 390;
    NSData *raw = pixels((size_t)side, (size_t)side, 1, ^(CGContextRef c) {
        CGContextSetRGBFillColor(c, 20 / 255.0, 210 / 255.0, 20 / 255.0, 1);
        CGContextFillRect(c, CGRectMake(0, 0, side, side * 0.75));
        CGContextSetRGBFillColor(c, 20 / 255.0, 20 / 255.0, 230 / 255.0, 1);
        CGContextFillRect(c, CGRectMake(0, side * 0.75, side, side * 0.25));
        CGContextSetRGBFillColor(c, 1, 1, 1, 1);
        for (CGFloat x = 120; x < 270; x += 8)
            CGContextFillRect(c, CGRectMake(x, side * 0.88, 4, side * 0.07));
    });
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)raw);
    CGImageRef cg = CGImageCreate((size_t)side, (size_t)side, 8, 32, (size_t)side * 4, sRGB(),
                                  (CGBitmapInfo)kCGImageAlphaPremultipliedLast, provider, NULL, NO, kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    UIImage *image = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return image;
}

// Real 96x96 square MP4 (1.5s, 15fps): green upper 75%, bright red lower 25% (distinct from the blue still
// underneath), moving white tick in the top band so playback advances while lower red detail stays intact.
static NSURL *writeSquareMotionMovie(NSURL *url) {
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    NSError *error = nil;
    AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:url fileType:AVFileTypeMPEG4 error:&error];
    HARNESS_CHECK(writer && !error);
    size_t width = 96, height = 96;
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @(width), AVVideoHeightKey: @(height),
    }];
    AVAssetWriterInputPixelBufferAdaptor *adaptor =
        [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey: @(width), (id)kCVPixelBufferHeightKey: @(height),
        }];
    [writer addInput:input];
    HARNESS_CHECK([writer startWriting]);
    [writer startSessionAtSourceTime:kCMTimeZero];
    for (int f = 0; f < 24; f++) {
        while (!input.readyForMoreMediaData) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.002]];
        CVPixelBufferRef buf = NULL;
        HARNESS_CHECK(CVPixelBufferPoolCreatePixelBuffer(NULL, adaptor.pixelBufferPool, &buf) == kCVReturnSuccess);
        CVPixelBufferLockBaseAddress(buf, 0);
        uint8_t *base = CVPixelBufferGetBaseAddress(buf);
        size_t stride = CVPixelBufferGetBytesPerRow(buf);
        for (size_t y = 0; y < height; y++) {
            uint8_t *row = base + y * stride;
            BOOL bottom = y >= height * 3 / 4;
            for (size_t x = 0; x < width; x++) {
                BOOL tick = !bottom && y >= 8 && y < 16 && x >= (size_t)(f * 3) && x < (size_t)(f * 3 + 8);
                uint8_t b = tick ? 240 : 20;
                uint8_t g = tick ? 240 : (bottom ? 20 : 210);
                uint8_t r = tick ? 240 : (bottom ? 235 : 20);
                row[x * 4 + 0] = b; row[x * 4 + 1] = g; row[x * 4 + 2] = r; row[x * 4 + 3] = 255;
            }
        }
        CVPixelBufferUnlockBaseAddress(buf, 0);
        HARNESS_CHECK([adaptor appendPixelBuffer:buf withPresentationTime:CMTimeMake(f, 15)]);
        CVPixelBufferRelease(buf);
    }
    [input markAsFinished];
    __block BOOL finished = NO;
    [writer finishWritingWithCompletionHandler:^{ finished = YES; }];
    HARNESS_AWAIT(finished && writer.status == AVAssetWriterStatusCompleted);
    return url;
}

static void checkLowerBandChannelAt(SGRStretchHero *hero, CGFloat width, CGFloat heroH, NSInteger sampleX, NSInteger sampleY, int channel, NSString *label) {
    NSData *band = pixels((size_t)lround(width), (size_t)lround(heroH), 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
    const uint8_t *px = (const uint8_t *)band.bytes + ((size_t)lround(width) * (size_t)sampleY + (size_t)sampleX) * 4;
    int primary = px[channel], o1 = px[(channel + 1) % 3], o2 = px[(channel + 2) % 3];
    if (!(primary > o1 + 50 && primary > o2 + 50))
        HARNESS_FAIL(@"%@: lower detail at (%ld,%ld)/%.0fpt lost or faded (rgb=%u,%u,%u)", label, (long)sampleX, (long)sampleY, heroH, px[0], px[1], px[2]);
}

static void checkLowerBandChannel(SGRStretchHero *hero, CGFloat width, CGFloat heroH, NSInteger sampleY, int channel, NSString *label) {
    checkLowerBandChannelAt(hero, width, heroH, 40, sampleY, channel, label);
}

static void checkFade(SGRStretchHero *hero, CGFloat width, CGFloat heroH) {
    NSData *band = pixels((size_t)lround(width), (size_t)lround(heroH), 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
    const uint8_t *px = band.bytes;
    size_t stride = (size_t)width * 4;
    size_t center = stride / 2 + 3;
    int upper = px[stride * (size_t)(heroH * 0.75) + center];
    int lower = px[stride * (size_t)(heroH * 0.9) + center];
    HARNESS_CHECK(upper < 255 && upper > lower && lower > 0 && px[band.length - stride + center] < 10);
}

static void checkArc(SGRStretchHero *hero) {
    UIView *photo = [hero valueForKey:@"picture"];
    id blur = photo.superview.superview.layer.filters.firstObject;
    CGFloat radius = [[blur valueForKey:@"inputRadius"] doubleValue];
    HARNESS_CHECK(radius > 0);
    UIImage *gradient = [UIImage imageWithCGImage:(__bridge CGImageRef)[blur valueForKey:@"inputMaskImage"]];
    NSData *mask = pixels(390, 480, 1, ^(CGContextRef c) { [gradient drawInRect:hero.bounds]; });
    const uint8_t *alpha = (const uint8_t *)mask.bytes + 3;
    // The portrait stays sharp up to the title (y=334), softening into the reflected edge.
    HARNESS_CHECK(alpha[(333*390+195)*4] == 0);
    int left = alpha[(350*390+10)*4], middle = alpha[(350*390+195)*4], right = alpha[(350*390+379)*4];
    HARNESS_CHECK(left > middle && right > middle && middle > 0);
    HARNESS_CHECK(radius * middle / 255 < 8);
    HARNESS_CHECK(alpha[(380*390+195)*4] > middle && alpha[(410*390+195)*4] == 255);
}

static NSData *renderRegionIn(UIView *view, CGRect rect) {
    size_t w = (size_t)ceil(rect.size.width), h = (size_t)ceil(rect.size.height);
    return pixels(w, h, 1, ^(CGContextRef c) {
        CGContextTranslateCTM(c, -rect.origin.x, -rect.origin.y);
        [view.layer renderInContext:c];
    });
}

static void checkTitleUnoccluded(UIView *stack, SGRStretchHero *hero, UIView *titleMark, CGFloat collapseY, NSString *label) {
    CGRect heroInStack = [stack convertRect:hero.bounds fromView:hero];
    CGRect titleInStack = [stack convertRect:titleMark.bounds fromView:titleMark];
    if (CGRectGetMaxY(heroInStack) <= CGRectGetMinY(titleInStack))
        HARNESS_FAIL(@"%@: hero bottom %.1f did not reach title top %.1f at +%.0f",
                     label, CGRectGetMaxY(heroInStack), CGRectGetMinY(titleInStack), collapseY);
    NSData *withHero = renderRegionIn(stack, titleInStack);
    CGFloat stickyZ = hero.superview.layer.zPosition;
    hero.superview.layer.zPosition = 0;
    NSData *behindTitle = renderRegionIn(stack, titleInStack);
    hero.superview.layer.zPosition = stickyZ;
    // Verify title pixels actually drew bright ink (not faded away) and hero did not overwrite any pixel of it.
    const uint8_t *px = (const uint8_t *)behindTitle.bytes;
    BOOL bright = NO;
    for (NSUInteger i = 0; i + 3 < behindTitle.length; i += 4) {
        if (px[i] > 100 && px[i + 1] > 100 && px[i + 2] > 100) { bright = YES; break; }
    }
    HARNESS_CHECK(bright);
    if (![withHero isEqual:behindTitle])
        HARNESS_FAIL(@"%@: visible title/logo pixels occluded by hero at +%.0f (hero %@, title %@)",
                     label, collapseY, NSStringFromCGRect(heroInStack), NSStringFromCGRect(titleInStack));
}

static UIView *makeArtistImageHeader(CGFloat width, CGFloat height, NSString *name, UIImage *still) {
    UIView *header = [_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView new];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *artwork = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
    artwork.accessibilityIdentifier = @"Components.Header.UI.ArtworkImage";
    UIImageView *source = [[UIImageView alloc] initWithFrame:artwork.bounds];
    source.image = still;
    [artwork addSubview:source];
    [header addSubview:artwork];
    UILabel *titleLabel = [UILabel new];
    titleLabel.text = name;
    titleLabel.accessibilityIdentifier = @"Encore.AdaptiveTitle";
    [header addSubview:titleLabel];
    UIView *foreground = [[MockHeaderForegroundView alloc] initWithFrame:CGRectMake(0, 0, width, 100)];
    [header addSubview:foreground];
    return header;
}

static void pinHeaderInElement(UIView *header, UIView *element) {
    [element addSubview:header];
    [NSLayoutConstraint activateConstraints:@[
        [header.leadingAnchor constraintEqualToAnchor:element.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:element.trailingAnchor],
        [header.topAnchor constraintEqualToAnchor:element.topAnchor],
        [header.bottomAnchor constraintEqualToAnchor:element.bottomAnchor],
    ]];
}

extern __weak UIView *HarnessArtistGestureHost;
static void checkLayout(void) {
    // Realistic 9.2.2 artist hierarchy: TemplateView -> overlayScrollView + containerScrollView -> vertical UIStackView
    // holding HeaderContainer (W390/H432, JAY-Z baseline) with bottom-pinned ElementView + ImageHeaderView,
    // zero-height spacer, then PCFFTabLayoutViewController.tabsViewAccessibilityID.
    CGFloat W = 390, H = 844, nativeH = 432;
    UIView *page = [[_TtC32CreativeWorkPlatform_TemplateKit12TemplateView alloc] initWithFrame:CGRectMake(0, 0, W, H)];
    page.traitOverrides.displayScale = kShotScale;
    page.accessibilityIdentifier = @"creator-page";
    UIScrollView *overlay = [[UIScrollView alloc] initWithFrame:page.bounds];
    overlay.accessibilityIdentifier = @"PCFFTabLayoutViewController.overlayScrollView";
    UIScrollView *containerScroll = [[UIScrollView alloc] initWithFrame:page.bounds];
    containerScroll.accessibilityIdentifier = @"PCFFTabLayoutViewController.containerScrollView";
    UIView *tab = [[UIView alloc] initWithFrame:page.bounds];
    [page addSubview:tab];
    [tab addSubview:overlay];
    [tab addSubview:containerScroll];

    UIView *container = [MockTemplateKitHeaderContainer new];
    MockPodcastTouchForwardingView *forward = [[MockPodcastTouchForwardingView alloc] initWithFrame:CGRectMake(0, 0, W, 0)];
    forward.container = container;
    [tab addSubview:forward];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *spacer = [UIView new];
    spacer.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *tabs = [UIView new];
    tabs.translatesAutoresizingMaskIntoConstraints = NO;
    tabs.accessibilityIdentifier = @"PCFFTabLayoutViewController.tabsViewAccessibilityID";

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[container, spacer, tabs]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.distribution = UIStackViewDistributionFill;
    stack.spacing = 0;
    stack.frame = CGRectMake(0, 0, W, nativeH + H);
    [containerScroll addSubview:stack];

    NSLayoutConstraint *containerH = [container.heightAnchor constraintEqualToConstant:nativeH];
    NSLayoutConstraint *spacerH = [spacer.heightAnchor constraintEqualToConstant:0];
    NSLayoutConstraint *tabsH = [tabs.heightAnchor constraintEqualToConstant:H];
    [NSLayoutConstraint activateConstraints:@[containerH, spacerH, tabsH]];

    // Inner ElementView is bottom-pinned to container and refreshed to nativeH - scrollY on every relayout.
    UIView *element = [UIView new];
    element.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:element];
    NSLayoutConstraint *elementH = [element.heightAnchor constraintEqualToConstant:nativeH];
    [NSLayoutConstraint activateConstraints:@[
        [element.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [element.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [element.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
        elementH,
    ]];

    UIView *header = [_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView new];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [element addSubview:header];
    [NSLayoutConstraint activateConstraints:@[
        [header.leadingAnchor constraintEqualToAnchor:element.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:element.trailingAnchor],
        [header.topAnchor constraintEqualToAnchor:element.topAnchor],
        [header.bottomAnchor constraintEqualToAnchor:element.bottomAnchor],
    ]];

    UIView *artwork = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, nativeH)];
    artwork.accessibilityIdentifier = @"Components.Header.UI.ArtworkImage";
    UIImageView *source = [[UIImageView alloc] initWithFrame:artwork.bounds];
    source.image = lowerDetailSquareStill();
    [artwork addSubview:source];
    [header addSubview:artwork];

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = @"JAY-Z";
    titleLabel.accessibilityIdentifier = @"Encore.AdaptiveTitle";
    [header addSubview:titleLabel];

    UIView *foreground = [[MockHeaderForegroundView alloc] initWithFrame:CGRectMake(0, 0, W, 100)];
    [header addSubview:foreground];

    __block CGFloat currentW = W, currentPageH = H, currentNativeH = nativeH;
    void (^relayout)(CGFloat) = ^(CGFloat scrollY) {
        page.frame = CGRectMake(0, 0, currentW, currentPageH);
        tab.frame = page.bounds;
        overlay.frame = page.bounds;
        containerScroll.frame = page.bounds;
        overlay.contentOffset = CGPointMake(0, scrollY);
        containerScroll.contentOffset = CGPointMake(0, MAX(0, MIN(scrollY, currentNativeH - 100)));
        stack.frame = CGRectMake(0, 0, currentW, currentNativeH + (tabs.superview ? currentPageH : 0));
        containerH.constant = currentNativeH;
        elementH.constant = MAX(100, currentNativeH - MAX(0, scrollY));
        [page setNeedsLayout]; [page layoutIfNeeded];
        [stack setNeedsLayout]; [stack layoutIfNeeded];
        [container setNeedsLayout]; [container layoutIfNeeded];
        [element setNeedsLayout]; [element layoutIfNeeded];
        [header setNeedsLayout]; [header layoutIfNeeded];
    };

    relayout(0);
    SGRStretchHero *hero = (SGRStretchHero *)findClassIn(container, @"SGRArtistHero");
    SGRHeaderInfo *info = (SGRHeaderInfo *)findClassIn(stack, @"SGRHeaderInfo");
    HARNESS_CHECK(hero && info);
    HARNESS_CHECK(info.superview == stack);
    [info layoutIfNeeded];

    // 1. JAY-Z W390/H432: title over the photo and space for initial tracks below the actions.
    CGFloat expectedTotal = 480;
    CGFloat expectedExtra = expectedTotal - nativeH;
    HARNESS_CHECK(hero.restHeight == expectedTotal && CGRectGetMaxY(hero.frame) == expectedTotal);
    backgroundMode = SGBackgroundSolid;
    [NSNotificationCenter.defaultCenter postNotificationName:SGAppBackgroundChanged object:nil];
    [hero layoutIfNeeded];
    NSData *fade = renderRegionIn(hero, CGRectMake(195, 200, 1, 190));
    const uint8_t *alpha = (const uint8_t *)fade.bytes + 3;
    HARNESS_CHECK(alpha[0] > 240 && alpha[70*4] > 0 && alpha[70*4] < 240);
    for (NSUInteger y = 134; y < 190; ++y) HARNESS_CHECK(alpha[y*4] < 2);
    backgroundMode = SGBackgroundDefault;
    [NSNotificationCenter.defaultCenter postNotificationName:SGAppBackgroundChanged object:nil];
    [hero layoutIfNeeded];
    checkPhotoDissolve(hero);
    HARNESS_CHECK(CGAffineTransformIsIdentity(info.transform));
    HARNESS_CHECK(CGRectEqualToRect(info.frame, CGRectMake(0, 0, W, expectedTotal)));
    HARNESS_CHECK(fabs(tabs.transform.ty - expectedExtra) < 0.5);
    HARNESS_CHECK(fabs(CGRectGetMinY(tabs.frame) - expectedTotal) < 0.5);
    HARNESS_CHECK(info.alpha == 1);
    // Actions pushed below HeaderContainer's native 432pt bounds stay hit-testable through the stack.
    UIView *playHit = [info.subviews firstObject];
    CGPoint playPoint = [stack convertPoint:CGPointMake(CGRectGetMidX(playHit.frame), CGRectGetMidY(playHit.frame)) fromView:info];
    HARNESS_CHECK(playPoint.y > nativeH && playPoint.y < CGRectGetMinY(tabs.frame));
    HARNESS_CHECK([stack hitTest:playPoint withEvent:nil] == playHit);
    NSData *underlay = renderRegionIn(hero, CGRectMake(195, 334, 1, 146));
    const uint8_t *coverage = (const uint8_t *)underlay.bytes + 3;
    HARNESS_CHECK(coverage[0] > 240 && coverage[56*4] > 128 && coverage[(NSUInteger)(playPoint.y - 334)*4] > 20);

    // 2. Repeated relayout passes at rest never accumulate offsets or mutate geometry.
    for (int i = 0; i < 5; i++) relayout(0);
    HARNESS_CHECK(hero.restHeight == expectedTotal && CGRectEqualToRect(info.frame, CGRectMake(0, 0, W, expectedTotal)));
    HARNESS_CHECK(fabs(tabs.transform.ty - expectedExtra) < 0.5);

    checkLowerBandChannel(hero, W, 390, 310, 2, @"artist square still");
    checkFade(hero, W, expectedTotal);
    checkArc(hero);

    // 4. Advancing square motion video: fills 390x390 without stretch, advances frames, and keeps lower red band visible
    // over the blue still underneath.
    UIView *motion = [hero valueForKey:@"motion"];
    HARNESS_CHECK(motion && CGRectEqualToRect(motion.frame, CGRectMake(0, 0, W, 390)));
    NSURL *movieURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"artist-square-%@.mp4", NSUUID.UUID.UUIDString]]];
    writeSquareMotionMovie(movieURL);
    [motion showFile:movieURL];
    SGRHeaderClip *clip = [motion valueForKey:@"clip"];
    HARNESS_CHECK(clip);
    [clip updateVisible:YES active:YES mayPlay:YES];
    HARNESS_AWAIT([clip valueForKey:@"player"] && [clip valueForKey:@"output"] && [clip valueForKey:@"video"]);
    AVQueuePlayer *player = [clip valueForKey:@"player"];
    AVPlayerItemVideoOutput *output = [clip valueForKey:@"output"];
    AVPlayerLayer *videoLayer = [clip valueForKey:@"video"];
    HARNESS_CHECK([videoLayer.videoGravity isEqualToString:AVLayerVideoGravityResizeAspectFill]);
    HARNESS_CHECK(CGRectEqualToRect(videoLayer.frame, CGRectMake(0, 0, W, 390)));
    // Headless Catalyst CLI has no render server to flip AVPlayerLayer.readyForDisplay; start the player directly
    // to decode real H.264 frames and advance time, then let SGRHeaderClip freeze the decoded frame into its layer.
    [player play];
    HARNESS_AWAIT(player.rate > 0 && CMTimeGetSeconds(player.currentTime) >= 0.25 &&
                  [output hasNewPixelBufferForItemTime:player.currentItem.currentTime]);
    videoLayer.opacity = 1;
    clip.layer.opacity = 1;
    [clip updateVisible:NO active:YES mayPlay:YES];
    HARNESS_CHECK(clip.layer.contents != nil && clip.layer.opacity == 1);
    checkLowerBandChannel(hero, W, 390, 310, 0, @"artist square motion");
    checkFade(hero, W, expectedTotal);
    checkArc(hero);
    [motion showFile:nil];
    [NSFileManager.defaultManager removeItemAtURL:movieURL error:nil];

    // 5. Native 9.2.2 collapse with HeaderContainer elevated above siblings
    // (zPosition = 1 as Spotify's sticky bar uses): hero transitions in lockstep with info so neither name nor
    // logo is occluded at +100/+200/+260, full collapse restores tabs to native y, and return to rest is exact.
    UIView *titleMark = nil;
    for (UIView *sub in info.subviews) {
        if ([sub.accessibilityIdentifier isEqualToString:@"stub-title-mark"]) titleMark = sub;
    }
    HARNESS_CHECK(titleMark);
    // ArtistHeadline leaves the top half of the 9.2.2 row inside the forwarded header at rest.
    currentNativeH = 496;
    info.tag = 122;
    UIControl *shuffle = [[UIControl alloc] initWithFrame:CGRectMake(56, 434, 48, 48)];
    UIControl *follow = [[UIControl alloc] initWithFrame:CGRectMake(286, 434, 48, 48)];
    [info addSubview:shuffle];
    [info addSubview:follow];
    for (NSNumber *offset in @[@0, @60]) {
        relayout(offset.doubleValue);
        [info layoutIfNeeded];
        for (UIView *action in @[shuffle, playHit, follow]) {
            for (NSNumber *y in @[@8, @24, @33]) {
                CGPoint point = [action convertPoint:CGPointMake(CGRectGetMidX(action.bounds), y.doubleValue) toView:tab];
                HARNESS_CHECK([tab hitTest:point withEvent:nil] == action);
            }
        }
        CGPoint titlePoint = [info convertPoint:titleMark.center toView:tab];
        HARNESS_CHECK([tab hitTest:titlePoint withEvent:nil] == titleMark);
        UIView *blank = [tab hitTest:CGPointMake(195, 220) withEvent:nil];
        HARNESS_CHECK(blank == stack || blank == containerScroll);
        HARNESS_CHECK(SGRStretchHeroScrollAbove(container) == overlay);
        for (NSValue *value in @[[NSValue valueWithCGPoint:CGPointMake(113, 174)], [NSValue valueWithCGPoint:CGPointMake(195, 135)]]) {
            UIView *photoHit = [tab hitTest:value.CGPointValue withEvent:nil];
            HARNESS_CHECK(photoHit == stack && [photoHit isDescendantOfView:HarnessArtistGestureHost]);
        }
    }
    [shuffle removeFromSuperview];
    [follow removeFromSuperview];
    currentNativeH = nativeH;
    relayout(0);
    NSLog(@"[harness] PASS artist forwarded touches at rest and 60pt scroll");
    container.layer.zPosition = 1;
    for (NSNumber *modeContentH in @[@118, @151]) {
        info.tag = modeContentH.integerValue;
        CGFloat modeTotal = 334 + modeContentH.doubleValue + SGRHeaderInfoBottom;
        CGFloat modeExtra = modeTotal - nativeH;
        NSString *modeName = modeContentH.integerValue >= 145 ? @"logo" : @"text";
        relayout(0);
        [info layoutIfNeeded];
        CGRect restHero = hero.frame, restInfo = info.frame, restTabs = tabs.frame;
        checkTitleUnoccluded(stack, hero, titleMark, 0, [modeName stringByAppendingString:@" rest"]);

        for (int cycle = 0; cycle < 2; cycle++) {
            for (NSNumber *step in @[@100, @200, @260]) {
                CGFloat scrollY = step.doubleValue;
                relayout(scrollY);
                [info layoutIfNeeded];
                HARNESS_CHECK(fabs(element.frame.origin.y - scrollY) < 0.5 &&
                              fabs(element.bounds.size.height - (nativeH - scrollY)) < 0.5);
                CGFloat expectedMidShift = round(modeExtra * (1.0 - scrollY / (nativeH - 100.0)));
                HARNESS_CHECK(fabs(tabs.transform.ty - expectedMidShift) < 0.5);
                HARNESS_CHECK(fabs(CGRectGetMaxY(info.frame) - CGRectGetMinY(tabs.frame)) < 0.5);
                HARNESS_CHECK(info.alpha > 0.3 && info.alpha <= 1.0);
                checkTitleUnoccluded(stack, hero, titleMark, scrollY, modeName);
            }

            relayout(nativeH - 100);
            [info layoutIfNeeded];
            HARNESS_CHECK(fabs(element.bounds.size.height - 100) < 0.5);
            HARNESS_CHECK(CGAffineTransformIsIdentity(tabs.transform));
            HARNESS_CHECK(fabs(CGRectGetMinY(tabs.frame) - nativeH) < 0.5);
            HARNESS_CHECK(info.alpha == 0);

            relayout(0);
            [info layoutIfNeeded];
            HARNESS_CHECK(CGRectEqualToRect(hero.frame, restHero));
            HARNESS_CHECK(CGRectEqualToRect(info.frame, restInfo));
            HARNESS_CHECK(CGRectEqualToRect(tabs.frame, restTabs));
            HARNESS_CHECK(fabs(tabs.transform.ty - modeExtra) < 0.5 && info.alpha == 1);
            CGPoint restoredPlay = [stack convertPoint:CGPointMake(CGRectGetMidX(playHit.frame), CGRectGetMidY(playHit.frame)) fromView:info];
            HARNESS_CHECK(restoredPlay.y < CGRectGetMinY(tabs.frame) && [stack hitTest:restoredPlay withEvent:nil] == playHit);
            checkLowerBandChannel(hero, W, 390, 310, 2, [modeName stringByAppendingString:@" returned still"]);
        }
    }
    info.tag = 132;
    relayout(0);
    [info layoutIfNeeded];

    // 6. Taller logo/content, Dynamic Type nativeH change, width resize, and landscape 844x390 lower detail + usability.
    info.tag = 164; // +32pt content height (e.g. tall logo)
    relayout(0);
    HARNESS_CHECK(hero.restHeight == expectedTotal + 32 && fabs(tabs.transform.ty - (expectedExtra + 32)) < 0.5);
    info.tag = 132;
    currentNativeH = 472; // Dynamic Type grows native full height
    relayout(0);
    HARNESS_CHECK(hero.restHeight == expectedTotal && fabs(tabs.transform.ty - (expectedTotal - 472)) < 0.5);
    currentNativeH = 432;
    currentW = 430; // wider phone
    relayout(0);
    HARNESS_CHECK(hero.restHeight == 520 && fabs(tabs.transform.ty - 88) < 0.5);

    // Landscape 844x390 (compact height): hero stays capped at 234pt so controls & list remain reachable,
    // while 1:1 square still and advancing motion fit to hero height (centered 234x234) so lower quarter is visible.
    currentW = 844; currentPageH = 390; currentNativeH = 260;
    relayout(0);
    [hero layoutIfNeeded];
    [info layoutIfNeeded];
    CGFloat landArt = 234;
    CGFloat landTotal = 324;
    CGFloat landExtra = landTotal - currentNativeH;
    CGRect expectedLandMedia = CGRectMake(round((844 - landArt) / 2), 0, landArt, landArt); // (305, 0, 234, 234)
    UIImageView *heroPicture = [hero valueForKey:@"picture"];
    HARNESS_CHECK(hero.restHeight == landTotal && CGRectGetMaxY(hero.frame) == landTotal);
    HARNESS_CHECK(CGRectEqualToRect(heroPicture.frame, expectedLandMedia) && CGRectEqualToRect(motion.frame, expectedLandMedia));
    HARNESS_CHECK(fabs(tabs.transform.ty - landExtra) < 0.5);
    CGPoint landPlayPoint = [stack convertPoint:CGPointMake(CGRectGetMidX(playHit.frame), CGRectGetMidY(playHit.frame)) fromView:info];
    HARNESS_CHECK(landPlayPoint.y > landArt && landPlayPoint.y < currentPageH && [stack hitTest:landPlayPoint withEvent:nil] == playHit);
    checkLowerBandChannelAt(hero, 844, landArt, 305 + 24, 185, 2, @"landscape square still");
    checkFade(hero, 844, landTotal);
    NSURL *landMovie = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"artist-land-%@.mp4", NSUUID.UUID.UUIDString]]];
    writeSquareMotionMovie(landMovie);
    [motion showFile:landMovie];
    SGRHeaderClip *landClip = [motion valueForKey:@"clip"];
    HARNESS_CHECK(landClip);
    [landClip updateVisible:YES active:YES mayPlay:YES];
    HARNESS_AWAIT([landClip valueForKey:@"player"] && [landClip valueForKey:@"output"] && [landClip valueForKey:@"video"]);
    AVQueuePlayer *landPlayer = [landClip valueForKey:@"player"];
    AVPlayerItemVideoOutput *landOutput = [landClip valueForKey:@"output"];
    AVPlayerLayer *landVideo = [landClip valueForKey:@"video"];
    HARNESS_CHECK(CGRectEqualToRect(landVideo.frame, CGRectMake(0, 0, landArt, landArt)));
    [landPlayer play];
    HARNESS_AWAIT(landPlayer.rate > 0 && CMTimeGetSeconds(landPlayer.currentTime) >= 0.25 &&
                  [landOutput hasNewPixelBufferForItemTime:landPlayer.currentItem.currentTime]);
    landVideo.opacity = 1;
    landClip.layer.opacity = 1;
    [landClip updateVisible:NO active:YES mayPlay:YES];
    HARNESS_CHECK(landClip.layer.contents != nil);
    checkLowerBandChannelAt(hero, 844, landArt, 305 + 24, 185, 0, @"landscape square motion");
    [motion showFile:nil];
    [NSFileManager.defaultManager removeItemAtURL:landMovie error:nil];
    // Landscape collapse restores tabs transform to identity and returns cleanly to portrait.
    relayout(currentNativeH - 100);
    HARNESS_CHECK(CGAffineTransformIsIdentity(tabs.transform) && info.alpha == 0);
    currentW = 390; currentPageH = 844; currentNativeH = 432;
    relayout(0);
    [hero layoutIfNeeded];
    HARNESS_CHECK(hero.restHeight == expectedTotal && fabs(tabs.transform.ty - expectedExtra) < 0.5);
    HARNESS_CHECK(CGRectEqualToRect(heroPicture.frame, CGRectMake(0, 0, 390, 390)) && CGRectEqualToRect(motion.frame, CGRectMake(0, 0, 390, 390)));

    // 7. Detach unmounts info & restores tabs immediately; a detached header reused elsewhere never tears down its replacement.
    [header removeFromSuperview];
    HARNESS_CHECK(container.userInteractionEnabled);
    HARNESS_CHECK(CGAffineTransformIsIdentity(tabs.transform) && info.superview == nil);

    UIView *replacement = makeArtistImageHeader(W, nativeH, @"JAY-Z", lowerDetailSquareStill());
    pinHeaderInElement(replacement, element);
    [element setNeedsLayout]; [element layoutIfNeeded];
    [replacement setNeedsLayout]; [replacement layoutIfNeeded];
    HARNESS_CHECK(info.superview == stack && fabs(tabs.transform.ty - expectedExtra) < 0.5);

    // Reuse the detached old header in a second artist page/container; replacement's live info & tabs shift must stay intact.
    UIView *otherPage = [[_TtC32CreativeWorkPlatform_TemplateKit12TemplateView alloc] initWithFrame:CGRectMake(0, 0, W, H)];
    otherPage.accessibilityIdentifier = @"creator-page";
    UIView *otherStack = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, nativeH + H)];
    [otherPage addSubview:otherStack];
    UIView *otherContainer = [[MockTemplateKitHeaderContainer alloc] initWithFrame:CGRectMake(0, 0, W, nativeH)];
    [otherStack addSubview:otherContainer];
    UIView *otherTabs = [[UIView alloc] initWithFrame:CGRectMake(0, nativeH, W, H)];
    otherTabs.accessibilityIdentifier = @"PCFFTabLayoutViewController.tabsViewAccessibilityID";
    [otherStack addSubview:otherTabs];
    UIView *otherElement = [[UIView alloc] initWithFrame:otherContainer.bounds];
    [otherContainer addSubview:otherElement];
    pinHeaderInElement(header, otherElement);
    [otherElement setNeedsLayout]; [otherElement layoutIfNeeded];
    [header setNeedsLayout]; [header layoutIfNeeded];
    HARNESS_CHECK(info.superview == stack && fabs(tabs.transform.ty - expectedExtra) < 0.5);
    HARNESS_CHECK(fabs(otherTabs.transform.ty - expectedExtra) < 0.5);

    // Also verify replace-before-detach: old header detaching after replacement already owns container never tears down replacement.
    [header removeFromSuperview];
    HARNESS_CHECK(CGAffineTransformIsIdentity(otherTabs.transform));
    pinHeaderInElement(header, element);
    [element setNeedsLayout]; [element layoutIfNeeded];
    [header setNeedsLayout]; [header layoutIfNeeded];
    [replacement setNeedsLayout]; [replacement layoutIfNeeded]; // replacement reclaims ownership of container
    [header removeFromSuperview]; // old header detaches while replacement owns container
    HARNESS_CHECK(info.superview == stack && fabs(tabs.transform.ty - expectedExtra) < 0.5);
    pinHeaderInElement(header, otherElement);
    [otherElement setNeedsLayout]; [otherElement layoutIfNeeded];
    [header setNeedsLayout]; [header layoutIfNeeded];
    HARNESS_CHECK(info.superview == stack && fabs(tabs.transform.ty - expectedExtra) < 0.5);
    [header removeFromSuperview];

    // Leaving artist page on the active replacement tears down stack-hosted info and tabs transform cleanly.
    page.accessibilityIdentifier = @"other-page";
    [replacement setNeedsLayout]; [replacement layoutIfNeeded];
    HARNESS_CHECK(CGAffineTransformIsIdentity(tabs.transform) && info.superview == nil);

    // 8. Fallback without tabs sibling keeps info inside HeaderContainer cleanly.
    page.accessibilityIdentifier = @"creator-page";
    [replacement removeFromSuperview];
    pinHeaderInElement(header, element);
    relayout(0);
    [tabs removeFromSuperview];
    relayout(0);
    HARNESS_CHECK(info.superview == container && hero.restHeight > 0);
    [info layoutIfNeeded];
    HARNESS_CHECK(container.userInteractionEnabled);
    CGPoint fallbackPoint = [info convertPoint:playHit.center toView:tab];
    UIView *fallbackHit = [tab hitTest:fallbackPoint withEvent:nil];
    if (fallbackHit != playHit)
        HARNESS_FAIL(@"fallback Play at %@ hit %@; container %@ info %@", NSStringFromCGPoint(fallbackPoint),
                     fallbackHit, NSStringFromCGRect(container.frame), NSStringFromCGRect(info.frame));

    NSLog(@"[harness] PASS artist layout: portrait & landscape square still/motion lower detail, 9.2.2 stack collapse/restore, hit-test, resize & replacement-safe teardown");
}

#pragma mark - the header styles

typedef struct {
    UIView *page, *stack, *container, *element, *header, *tabs;
    UIScrollView *scroll;
    CGFloat native;
} Styled;

static void scrollStyled(Styled s, CGFloat y) {
    s.scroll.contentOffset = CGPointMake(0, y);
    s.element.frame = CGRectMake(0, y, s.container.bounds.size.width, s.native - y);
    [s.element layoutIfNeeded];
    [s.header setNeedsLayout];
    [s.page layoutIfNeeded];
    [findClassIn(s.stack, @"SGRArtistHero") layoutIfNeeded];
    [findClassIn(s.stack, @"SGRHeaderInfo") layoutIfNeeded];
}

static Styled styledPage(CGSize size, CGFloat native, UIImage *photo) {
    Styled s = {.native = native};
    s.page = [[_TtC32CreativeWorkPlatform_TemplateKit12TemplateView alloc] initWithFrame:(CGRect){CGPointZero, size}];
    s.page.traitOverrides.displayScale = kShotScale;
    s.page.accessibilityIdentifier = @"creator-page";
    s.scroll = [[UIScrollView alloc] initWithFrame:s.page.bounds];
    s.scroll.contentSize = CGSizeMake(size.width, native + size.height * 2);
    [s.page addSubview:s.scroll];
    s.stack = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size.width, native + size.height)];
    [s.scroll addSubview:s.stack];
    s.container = [[MockTemplateKitHeaderContainer alloc] initWithFrame:CGRectMake(0, 0, size.width, native)];
    [s.stack addSubview:s.container];
    s.tabs = [[UIView alloc] initWithFrame:CGRectMake(0, native, size.width, size.height)];
    s.tabs.accessibilityIdentifier = @"PCFFTabLayoutViewController.tabsViewAccessibilityID";
    [s.stack addSubview:s.tabs];
    s.element = [[UIView alloc] initWithFrame:s.container.bounds];
    [s.container addSubview:s.element];
    s.header = makeArtistImageHeader(size.width, native, @"Wolfgang Amadeus Mozart", photo);
    pinHeaderInElement(s.header, s.element);
    scrollStyled(s, 0);
    return s;
}

// For this run alone: a failed one leaves no style behind for the other modes.
static void storeStyle(NSInteger index) {
    [NSUserDefaults.standardUserDefaults removeVolatileDomainForName:NSArgumentDomain];
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyArtistPhotoStyle: @(index)} forName:NSArgumentDomain];
    SGPrefsChanged();
}

static void pickStyle(Styled s, SGRArtistPhotoStyle style) {
    storeStyle(style);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
    // The hero asked the header for the pass, which the page then makes.
    HARNESS_CHECK(s.header.layer.needsLayout);
    scrollStyled(s, s.scroll.contentOffset.y);
}

static CGRect onPage(UIView *view, Styled s) {
    return [view convertRect:view.bounds toView:s.page];
}

static void checkShape(Styled s, SGRArtistPhotoStyle style, NSString *name) {
    static const CGFloat bar = 100;   // Spotify's, and the header's with no window to measure one in
    UIView *hero = findClassIn(s.stack, @"SGRArtistHero"), *shape = findClassIn(hero, @"SGRArtistPhotoShape"), *title = nil;
    for (UIView *view in findClassIn(s.stack, @"SGRHeaderInfo").subviews)
        if ([view.accessibilityIdentifier isEqual:@"stub-title-mark"]) title = view;
    scrollStyled(s, 0);
    CGRect rest = onPage(shape, s);
    CGFloat width = s.page.bounds.size.width, aspect = style == SGRArtistPhotoCircle ? 1 : 0.8;
    if (fabs(CGRectGetMidX(rest) - width / 2) > 0.51 || fabs(rest.size.width / rest.size.height - aspect) > 0.01 || rest.size.height < 96 ||
        rest.size.height > 320 || CGRectGetMinY(rest) < bar || CGRectGetMaxY(rest) > CGRectGetMinY(onPage(title, s)) - 8 || shape.alpha != 1)
        HARNESS_FAIL(@"%@: the shape rests at %@ over a title at %@", name, NSStringFromCGRect(rest), NSStringFromCGRect(onPage(title, s)));
    HARNESS_CHECK(CGRectGetMaxY(onPage(title, s)) < CGRectGetMinY(onPage(s.tabs, s)));
    UIView *picture = [hero valueForKey:@"picture"], *motion = [hero valueForKey:@"motion"];
    HARNESS_CHECK(picture.superview == motion.superview && [picture isDescendantOfView:shape]);
    HARNESS_CHECK(CGRectEqualToRect(picture.frame, shape.bounds) && CGRectEqualToRect(motion.frame, shape.bounds));
    CGFloat radius = picture.superview.layer.cornerRadius;
    HARNESS_CHECK(picture.superview.clipsToBounds && (style == SGRArtistPhotoCircle ? radius == rest.size.width / 2 : radius > 8 && radius < rest.size.width / 4));
    // Scrolled a little at a time: never under the bar while it shows, never over the title, smaller and fainter each
    // step, gone by the end.
    CGFloat height = rest.size.height, alpha = 1;
    for (CGFloat y = 0; y <= s.native - bar; y += 4) {
        scrollStyled(s, y);
        CGRect now = onPage(shape, s);
        if ((shape.alpha > 0 && now.size.height > height + 0.01) || shape.alpha > alpha + 0.001) HARNESS_FAIL(@"%@: grew back at %.0f", name, y);
        height = now.size.height;
        alpha = shape.alpha;
        if (alpha > 0 && (CGRectGetMinY(now) < bar - 0.51 || CGRectGetMaxY(now) > CGRectGetMinY(onPage(title, s)) - 7))
            HARNESS_FAIL(@"%@: at %.0f the shape is at %@, the title at %@", name, y, NSStringFromCGRect(now), NSStringFromCGRect(onPage(title, s)));
    }
    if (alpha > 0) HARNESS_FAIL(@"%@: the shape still shows collapsed", name);
    scrollStyled(s, 0);
    if (!CGRectEqualToRect(onPage(shape, s), rest) || shape.alpha != 1) HARNESS_FAIL(@"%@: back at rest it is at %@, not %@", name, NSStringFromCGRect(onPage(shape, s)), NSStringFromCGRect(rest));
}

static NSData *drawnHero(Styled s) {
    UIView *hero = findClassIn(s.stack, @"SGRArtistHero");
    [hero layoutIfNeeded];
    return pixels((size_t)hero.bounds.size.width, (size_t)hero.bounds.size.height, 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
}

static void checkStyles(const char *shots) {
    HARNESS_CHECK(SGRArtistPhotoStyleNow() == SGRArtistPhotoClassic);
    for (NSNumber *unknown in @[@-1, @(SGRArtistPhotoStyleCount)]) {
        storeStyle(unknown.integerValue);
        HARNESS_CHECK(SGRArtistPhotoStyleNow() == SGRArtistPhotoClassic);
    }
    storeStyle(SGRArtistPhotoClassic);
    static const struct { const char *name; CGFloat width, height, native; } pages[] = {
        {"phone", 402, 874, 432}, {"small phone", 320, 568, 432}, {"a tall header", 402, 874, 620},
        {"on its side", 844, 390, 260}, {"iPad", 1024, 1366, 620},
    };
    for (size_t p = 0; p < sizeof(pages) / sizeof(pages[0]); p++) {
        Styled s = styledPage(CGSizeMake(pages[p].width, pages[p].height), pages[p].native, faceAtBottomPhoto());
        UIView *hero = findClassIn(s.stack, @"SGRArtistHero"), *picture = [hero valueForKey:@"picture"], *motion = [hero valueForKey:@"motion"];
        UIView *info = findClassIn(s.stack, @"SGRHeaderInfo"), *stage = picture.superview;
        HARNESS_CHECK(!findClassIn(hero, @"SGRArtistPhotoShape") && stage.subviews.count == 2);
        NSData *classic = drawnHero(s);
        CGRect heroRest = hero.frame, infoRest = info.frame;
        CGAffineTransform tabs = s.tabs.transform;
        for (SGRArtistPhotoStyle style = SGRArtistPhotoPortrait; style < SGRArtistPhotoStyleCount; style++) for (NSNumber *content in @[@118, @196]) {
            info.tag = content.integerValue;   // a short name, then two lines of a large one
            for (NSNumber *rtl in @[@NO, @YES]) {
                s.page.semanticContentAttribute = rtl.boolValue ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeUnspecified;
                pickStyle(s, style);
                NSString *name = [NSString stringWithFormat:@"%s, style %ld, %@pt of text%@", pages[p].name, (long)style, content, rtl.boolValue ? @", right to left" : @""];
                checkShape(s, style, name);
            }
            HARNESS_CHECK([hero valueForKey:@"picture"] == picture && [hero valueForKey:@"motion"] == motion);
        }
        if (shots && p == 0) {
            info.tag = 0;
            // Spotify's own photo, which the app conceals, is not the redesign's.
            s.element.hidden = YES;
            for (SGRArtistPhotoStyle style = SGRArtistPhotoPortrait; style < SGRArtistPhotoStyleCount; style++) {
                pickStyle(s, style);
                HARNESS_AWAIT(((UIImageView *)[hero valueForKey:@"backdrop"]).image && fieldOf((Page){.page = s.page}).paletteColor);
                for (NSNumber *y in @[@0, @90]) {
                    scrollStyled(s, y.doubleValue);
                    writeLayer(s.page.layer, s.page.bounds.size, [@(shots) stringByAppendingPathComponent:[NSString stringWithFormat:@"style-%ld-%@.png", (long)style, y]]);
                }
                scrollStyled(s, 0);
            }
            s.element.hidden = NO;
        }
        // Classic again: the same views in the same places, drawn the same.
        info.tag = 0;
        s.page.semanticContentAttribute = UISemanticContentAttributeUnspecified;
        pickStyle(s, SGRArtistPhotoClassic);
        HARNESS_CHECK(picture.superview == stage && motion.superview == stage && [stage.subviews indexOfObject:picture] < [stage.subviews indexOfObject:motion]);
        HARNESS_CHECK(CGRectEqualToRect(hero.frame, heroRest) && CGRectEqualToRect(info.frame, infoRest) && CGAffineTransformEqualToTransform(s.tabs.transform, tabs));
        if (![drawnHero(s) isEqual:classic]) HARNESS_FAIL(@"%s: Classic is drawn differently after another style", pages[p].name);
    }

    // No photo: the placeholder in the shape, no backdrop; one that lands late fills both, and another replaces them.
    Styled s = styledPage(CGSizeMake(402, 874), 432, nil);
    pickStyle(s, SGRArtistPhotoCircle);
    checkShape(s, SGRArtistPhotoCircle, @"no photo");
    UIView *hero = findClassIn(s.stack, @"SGRArtistHero");
    UIImageView *backdrop = [hero valueForKey:@"backdrop"], *picture = [hero valueForKey:@"picture"];
    HARNESS_CHECK(!picture.image && !backdrop.image && CGColorGetAlpha(picture.superview.backgroundColor.CGColor) > 0);
    UIImage *first = largeFacePhoto(), *second = noFacePhoto();
    UIImageView *source = [findClassIn(s.header, @"UIImageView") isKindOfClass:UIImageView.class] ? (UIImageView *)findClassIn(s.header, @"UIImageView") : nil;
    source.image = first;
    observed(source);
    HARNESS_AWAIT(backdrop.image != nil);
    HARNESS_CHECK(picture.image == first);
    UIImage *soft = backdrop.image;
    source.image = second;
    observed(source);
    HARNESS_AWAIT(backdrop.image != soft);
    HARNESS_CHECK(picture.image == second);

    // With no tabs under it the header keeps its height, and the shape gives way to the text.
    [s.tabs removeFromSuperview];
    scrollStyled(s, 0);
    UIView *info = findClassIn(s.container, @"SGRHeaderInfo"), *shape = findClassIn(hero, @"SGRArtistPhotoShape");
    HARNESS_CHECK(info && CGRectGetMaxY(onPage(info, s)) <= s.native + 0.5);
    HARNESS_CHECK(CGRectGetMaxY(onPage(shape, s)) < s.native - 132 && shape.bounds.size.height >= 96);
    NSLog(@"[harness] PASS header styles: placed, collapsed and mirrored on every page, one photo and one player, Classic drawn as before");
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        NSString *mode = argc > 1 ? @(argv[1]) : @"";
        if ([mode isEqualToString:@"layout"]) {
            checkLayout();
            return 0;
        }
        if ([mode isEqualToString:@"styles"]) {
            checkStyles(argc > 2 ? argv[2] : NULL);
            return 0;
        }
        if ([mode isEqualToString:@"off"]) {
            HARNESS_CHECK(argc > 3);
            Page p = makePage(fixtureNamed(@(argv[2])));
            // The field's own colour from the photo, then time for anything else to land.
            HARNESS_AWAIT(fieldOf(p).paletteColor != nil);
            HARNESS_CHECK(visionPasses == 0);
#ifdef PHOTO_READ
            HARNESS_CHECK(fieldOf(p).overrideColor == nil);
#endif
            writeShots(p, argv[3], argv[2], @"off");
            NSLog(@"[harness] PASS setting off (%s): nothing read, no colour given", argv[2]);
            return 0;
        }
#ifdef PHOTO_READ
        if ([mode isEqualToString:@"on"]) {
            HARNESS_CHECK(argc > 3);
            NSString *name = @(argv[2]);
            UIImage *photo = fixtureNamed(name);
            Page p = makePage(photo);
            HARNESS_AWAIT(settled(p));
            if (visionPasses != 1) HARNESS_FAIL(@"%@: %lu Vision passes, not 1", name, (unsigned long)visionPasses);
            if (!CGRectEqualToRect(pictureOf(p).frame, p.hero.bounds)) HARNESS_FAIL(@"%@: the photo does not fill the hero", name);
            checkColour(p, photo, name);
            writeShots(p, argv[3], argv[2], @"on");
            NSLog(@"[harness] PASS %@: one read, the page in the colour picked, the photo as it is drawn off", name);
            return 0;
        }
        if ([mode isEqualToString:@"swap"]) {
            UIImage *first = largeFacePhoto(), *second = noFacePhoto();
            NSMutableArray<UIColor *> *shown = [NSMutableArray array];
            [NSNotificationCenter.defaultCenter addObserverForName:SGRFieldColorDidChangeNotification object:nil queue:nil
                                                        usingBlock:^(NSNotification *note) { [shown addObject:note.userInfo[@"color"]]; }];
            // The first photo's read held in Vision until the second photo is shown; the second's held until the
            // first's has had time to land.
            visionHolds[0] = dispatch_semaphore_create(0);
            visionHolds[1] = dispatch_semaphore_create(0);
            Page p = makePage(first);
            p.source.image = second;
            observed(p.source);
            HARNESS_CHECK(pictureOf(p).image == second);
            dispatch_semaphore_signal(visionHolds[0]);
            // Both reads use the same serial queue: its first completion was
            // enqueued on main before the second pass announced entry there.
            HARNESS_AWAIT(secondPassEntered);
            if ([p.hero valueForKey:@"_photoReading"] || fieldOf(p).overrideColor)
                HARNESS_FAIL(@"stale completion: the replaced photo's read landed on the hero");
            dispatch_semaphore_signal(visionHolds[1]);
            HARNESS_AWAIT(settled(p));
            HARNESS_CHECK(pictureOf(p).image == second && visionPasses == 2);
            UIColor *firstColour = SGRPhotoPageColor(readingOf(first), paletteColour(first));
            for (UIColor *colour in shown) {
                if (sameColour(colour, firstColour)) HARNESS_FAIL(@"stale completion: the replaced photo's colour reached the page");
            }
            checkColour(p, second, @"swap");
            NSLog(@"[harness] PASS stale completion: the replaced photo's read and colour never reached the page");
            return 0;
        }
        if ([mode isEqualToString:@"source"] || [mode isEqualToString:@"motion"]) {
            UIImage *spotify = noFacePhoto(), *apple = largeFacePhoto();
            BOOL motionOnly = [mode isEqualToString:@"motion"];
            UIColor *appleColour = motionOnly ? nil : SGRPhotoPageColor(readingOf(apple), paletteColour(apple));
            NSUInteger passes = visionPasses;
            NSMutableArray<UIColor *> *shown = [NSMutableArray array];
            [NSNotificationCenter.defaultCenter addObserverForName:SGRFieldColorDidChangeNotification object:nil queue:nil
                                                        usingBlock:^(NSNotification *note) { [shown addObject:note.userInfo[@"color"]]; }];
            Page p = makePage(spotify);
            UIView *header = [UIView new], *more = [UIView new];
            [p.page addSubview:header];
            [header addSubview:more];
            more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0123456789abcdefghijk1";
            for (NSString *title in @[@"After Hours", @"Starboy"]) {
                UIView *row = [UIView new];
                row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
                UILabel *label = [UILabel new], *subtitle = [UILabel new];
                label.accessibilityIdentifier = @"EncoreConsumerMobile.View.Granular.Title";
                label.text = title;
                subtitle.accessibilityIdentifier = @"RetrievalRowElementUI.Subtitle.Label";
                subtitle.text = @"Album • 2020";
                [row addSubview:label];
                [row addSubview:subtitle];
                [p.page addSubview:row];
            }
            [p.hero updateAppleArtwork:header name:@"Fixture Artist"];
            if (!appleDone) HARNESS_FAIL(@"source: Apple Music's photo was never asked for");
            if (motionOnly) {
                HARNESS_CHECK(requestedMotion && !requestedPhoto);
                CGFloat r, g, b, a;
                HARNESS_AWAIT(fieldOf(p).paletteColor != nil);
                [fieldOf(p).resolvedColor getRed:&r green:&g blue:&b alpha:&a];
                HARNESS_CHECK(g > 1.5 * r && g > 1.5 * b);
                UIImage *frame = darkPhoto();
                UIColor *movieColor = paletteColour(frame);
                appleDone(nil, [NSURL fileURLWithPath:@"/fixture/motion.mp4"], SGMotionArtistArtworkFinished);
                SGRHeaderClip *clip = [p.hero valueForKeyPath:@"motion.clip"];
                [clip showOpeningFrame:frame];
                HARNESS_CHECK(ArtistPosterReply);
                ArtistPosterReply(frame);
                HARNESS_AWAIT(fieldOf(p).paletteColor && sameColour(fieldOf(p).fieldColor, movieColor));
                HARNESS_CHECK(sameColour([p.hero valueForKey:@"fieldColor"], movieColor));
                HARNESS_CHECK(pictureOf(p).image == spotify && !visionPasses);
                more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0123456789abcdefghijk2";
                [p.hero updateAppleArtwork:header name:@"Next Artist"];
                UIColor *base = paletteColour(spotify);
                HARNESS_AWAIT(fieldOf(p).paletteColor && sameColour(fieldOf(p).fieldColor, base));
                UIImage *portrait = photo(^(CGContextRef c, CGFloat side) {
                    paint(c, CGRectMake(0, 0, side, side), 0.45, 0.20, 0.25);
                    paint(c, CGRectMake(side * 0.2, side * 0.65, side * 0.6, side * 0.35), 0.055, 0.04, 0.07);
                });
                Page shadow = makePage(portrait);
                HARNESS_AWAIT(fieldOf(shadow).paletteColor != nil);
                [fieldOf(shadow).resolvedColor getRed:&r green:&g blue:&b alpha:&a];
                HARNESS_CHECK(MAX(r, MAX(g, b)) < 0.12 && fabs(r - g) < 0.02 && fabs(g - b) < 0.02);
                NSLog(@"[harness] PASS dark subject on burgundy dissolves to graphite; grass stays green");
                ArtistOpeningPoster = frame;
                Page warm = makePage(spotify);
                [warm.page addSubview:header];
                more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0123456789abcdefghijk1";
                [warm.hero updateAppleArtwork:header name:@"Fixture Artist"];
                HARNESS_CHECK(fieldOf(warm).awaitingArtwork);
                appleDone(nil, [NSURL fileURLWithPath:@"/fixture/motion.mp4"], SGMotionArtistArtworkFinished);
                SGRHeaderClip *opening = [warm.hero valueForKeyPath:@"motion.clip"];
                HARNESS_CHECK(opening.layer.contents == (__bridge id)frame.CGImage && opening.layer.opacity == 1);
                HARNESS_AWAIT(fieldOf(warm).sgr_readyForPageZoom);
                HARNESS_CHECK(sameColour(fieldOf(warm).fieldColor, movieColor) && !fieldOf(warm).awaitingArtwork);
                NSLog(@"[harness] PASS cached opening frame and color without rows or decoder readiness");
                NSLog(@"[harness] PASS motion only: late frame colors the page without adaptive reads, then resets");
                return 0;
            }
            // Apple Music's photo lands, and before its read is in the page is another artist's: back to Spotify's photo.
            appleDone(apple, nil, SGMotionArtistArtworkFinished);
            HARNESS_CHECK(pictureOf(p).image == apple);
            more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0123456789abcdefghijk2";
            [p.hero updateAppleArtwork:header name:@"Another Artist"];
            HARNESS_CHECK(pictureOf(p).image == spotify);
            HARNESS_AWAIT(settled(p));
            for (UIColor *colour in shown) {
                if (sameColour(colour, appleColour)) HARNESS_FAIL(@"source change: Apple Music's photo's colour reached the page");
            }
            checkColour(p, spotify, @"source");
            // Spotify's photo read once though shown twice; Apple's read before the harness asked (its own read).
            if (visionPasses != passes + 1) HARNESS_FAIL(@"source: %lu Vision passes for Spotify's photo shown twice", (unsigned long)(visionPasses - passes));
            NSLog(@"[harness] PASS source change: Apple Music's photo replaced mid read by Spotify's; only Spotify's reached the page");
            HARNESS_CHECK(requestedPhoto && requestedMotion);
            appleDone(apple, nil, SGMotionArtistArtworkPartial);
            HARNESS_AWAIT(settled(p));
            checkColour(p, apple, @"static hero");
            HARNESS_CHECK(sameColour([p.hero valueForKey:@"fieldColor"], appleColour));
            UIImage *poster = darkPhoto();
            appleDone(apple, [NSURL fileURLWithPath:@"/fixture/hero.mp4"], SGMotionArtistArtworkFinished);
            HARNESS_CHECK(ArtistPosterReply);
            ArtistPosterReply(poster);
            SGRHeaderClip *clip = [p.hero valueForKeyPath:@"motion.clip"];
            HARNESS_CHECK(clip.layer.contents == (__bridge id)poster.CGImage);
            HARNESS_AWAIT(settled(p));
            checkColour(p, poster, @"video hero");
            HARNESS_CHECK(sameColour([p.hero valueForKey:@"fieldColor"], fieldOf(p).fieldColor));
            more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0123456789abcdefghijk3";
            [p.hero updateAppleArtwork:header name:@"Next Artist"];
            ArtistPosterReply(poster);
            HARNESS_AWAIT(settled(p));
            checkColour(p, spotify, @"video reset");
            NSLog(@"[harness] PASS static hero, visible motion poster, veil color and navigation reset");
            return 0;
        }
#endif
        HARNESS_FAIL(@"unknown mode %@", mode);
    }
}
