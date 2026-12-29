#import "Redesigned/Kit/SGRStretchHero.h"
#import "Redesigned/Kit/SGRWide.h"
#import "detail-transition.h"
#import "Redesigned/Album/SGRCoverBeside.h"
#import "Core/SGPrefs.h"
#import "Core/SGUIMode.h"
#import <objc/runtime.h>

@interface PageHeader : UIView
@property (nonatomic) BOOL regularPad;
@end
@implementation PageHeader
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {}
- (UITraitCollection *)traitCollection {
    if (!self.regularPad) return super.traitCollection;
    return [UITraitCollection traitCollectionWithTraitsFromCollections:@[super.traitCollection,
        [UITraitCollection traitCollectionWithUserInterfaceIdiom:UIUserInterfaceIdiomPad],
        [UITraitCollection traitCollectionWithHorizontalSizeClass:UIUserInterfaceSizeClassRegular]]];
}
@end

@interface FixtureShowController : UIViewController
@end
@implementation FixtureShowController
- (NSURL *)spt_pageURI { return [NSURL URLWithString:@"spotify:show:1234567890"]; }
@end

@interface FixtureLocalController : UIViewController @end
@implementation FixtureLocalController
- (NSURL *)spt_pageURI { return [NSURL URLWithString:@"spotify:local-files"]; }
@end

@interface FixtureTabButton : UIView @end
@implementation FixtureTabButton @end
@interface FixtureContentSizeCategoryDynamicLayout : UIView @end
@implementation FixtureContentSizeCategoryDynamicLayout @end
@interface FixturePageScroll : UIScrollView
@property (nonatomic) BOOL local;
@end
@implementation FixturePageScroll
- (UIEdgeInsets)safeAreaInsets { return self.local ? UIEdgeInsetsMake(116, 0, 0, 0) : super.safeAreaInsets; }
@end

@interface FixtureAlbumController : UIViewController
@end
@implementation FixtureAlbumController
- (NSURL *)spt_pageURI { return [NSURL URLWithString:fixtureURI]; }
@end

static UIImage *bottomBandedStaticCover(void) {
    return fixture(^(CGContextRef c, CGFloat side) {
        CGContextSetRGBFillColor(c, 20 / 255.0, 210 / 255.0, 20 / 255.0, 1);
        CGContextFillRect(c, CGRectMake(0, 0, side, side * 0.75));
        CGContextSetRGBFillColor(c, 20 / 255.0, 20 / 255.0, 230 / 255.0, 1);
        CGContextFillRect(c, CGRectMake(0, side * 0.75, side, side * 0.25));
    });
}

// Fine lettering under the title exposes a missing adaptive blur.
static UIImage *solidWithBottomLetteringCover(void) {
    return fixture(^(CGContextRef c, CGFloat side) {
        CGContextSetRGBFillColor(c, 20 / 255.0, 40 / 255.0, 180 / 255.0, 1);
        CGContextFillRect(c, CGRectMake(0, 0, side, side));
        CGContextSetRGBFillColor(c, 1, 1, 1, 1);
        CGFloat pitch = side * 8.0 / 390.0, stroke = side * 4.0 / 390.0;
        CGFloat top = side * 0.88, height = side * 0.07;
        for (CGFloat x = side * 120.0 / 390.0; x < side * 270.0 / 390.0; x += pitch)
            CGContextFillRect(c, CGRectMake(x, top, stroke, height));
    });
}

static void checkBottomStrokesSoftened(SGRStretchHero *hero, CGFloat heroHeight, NSInteger sampleY) {
    NSData *band = pixels(390, (size_t)lround(heroHeight), 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
    const uint8_t *row = (const uint8_t *)band.bytes + (390 * sampleY) * 4;
    int minR = 255, maxR = 0, minG = 255, maxG = 0;
    for (int x = 124; x < 264; x++) {
        minR = MIN(minR, row[x * 4 + 0]); maxR = MAX(maxR, row[x * 4 + 0]);
        minG = MIN(minG, row[x * 4 + 1]); maxG = MAX(maxG, row[x * 4 + 1]);
    }
    if (maxR - minR > 30 || maxG - minG > 30)
        HARNESS_FAIL(@"sharp lettering behind title at y=%ld (r=%d..%d, g=%d..%d)", (long)sampleY, minR, maxR, minG, maxG);
}

static NSLayoutConstraint *pinEdges(UIView *child, UIView *parent, CGFloat top, CGFloat foot, UILayoutPriority priority) {
    child.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *bottom = [parent.bottomAnchor constraintEqualToAnchor:child.bottomAnchor constant:foot];
    bottom.priority = priority;
    [NSLayoutConstraint activateConstraints:@[
        [child.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor],
        [child.trailingAnchor constraintEqualToAnchor:parent.trailingAnchor],
        [child.topAnchor constraintEqualToAnchor:parent.topAnchor constant:top],
        bottom]];
    return bottom;
}

typedef struct {
    UIView *page, *element, *firstRow, *art, *anchor, *group;
    UIScrollView *scroll;
    PageHeader *header;
    UIStackView *stack;
    UILabel *title;
    UIImageView *cover;
    NSLayoutConstraint *artHeight, *groupHeight;
} AlbumPageFixture;

// Models Spotify's PCFFTabLayoutViewController scroll -> vertical stack (30pt gap) -> arranged ElementView
// directly wrapping CreativeWorkHeader, with Graduation's W=390 baseline (header 474, title 325, firstRow 504).
static AlbumPageFixture makeAlbumPageFixture(UIImage *coverImage) {
    UIView *page = [[_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    page.accessibilityIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";
    UIScrollView *scroll = [[FixturePageScroll alloc] initWithFrame:page.bounds];
    scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    scroll.accessibilityIdentifier = @"PCFFTabLayoutViewController.overlayScrollView";
    [page addSubview:scroll];

    UIView *element = [UIView new], *firstRow = [UIView new];
    element.accessibilityIdentifier = @"CreativeWorkPlatform.Header";
    UIStackView *outer = [[UIStackView alloc] initWithArrangedSubviews:@[element, firstRow]];
    outer.axis = UILayoutConstraintAxisVertical;
    outer.spacing = 30;
    [scroll addSubview:outer];
    outer.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [outer.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [outer.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [outer.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [outer.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [outer.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [firstRow.heightAnchor constraintEqualToConstant:900]]];

    PageHeader *header = [PageHeader new];
    header.accessibilityIdentifier = @"CreativeWorkPlatform.Components.UI.CreativeWorkHeader";
    [element addSubview:header];
    pinEdges(header, element, 0, 0, UILayoutPriorityRequired);

    UIView *art = [UIView new], *anchor = [UIView new], *group = [UIView new];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 300, 32)];
    title.text = @"Graduation";
    title.accessibilityIdentifier = @"CreativeWorkPlatform.Components.UI.TitleRow";
    [group addSubview:title];
    UILabel *creator = [[UILabel alloc] initWithFrame:CGRectMake(0, 32, 300, 28)];
    creator.text = @"Kanye West";
    creator.accessibilityIdentifier = @"CreativeWorkPlatform.Components.UI.ParentRow";
    [group addSubview:creator];
    UIImageView *cover = [[UIImageView alloc] initWithFrame:CGRectMake(71, 0, 248, 248)];
    cover.accessibilityIdentifier = @"CreativeWorkPlatform.Components.UI.ArtWorkElement.WithCoverArt";
    cover.image = coverImage;
    [art addSubview:cover];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[art, anchor, group]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    UIView *topGroup = [UIView new], *metadata = [UIView new], *action = [UIView new];
    metadata.accessibilityIdentifier = @"Components.UI.MetadataRow";
    UILabel *metaLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 200, 16)];
    metaLabel.text = @"Album • 2007";
    [metadata addSubview:metaLabel];
    UIStackView *bottomGroup = [[UIStackView alloc] initWithArrangedSubviews:@[metadata, action]];
    bottomGroup.axis = UILayoutConstraintAxisVertical;
    bottomGroup.spacing = 2;
    [NSLayoutConstraint activateConstraints:@[
        [metadata.heightAnchor constraintEqualToConstant:16],
        [action.heightAnchor constraintEqualToConstant:48]]];
    UIStackView *contentStack = [[UIStackView alloc] initWithArrangedSubviews:@[topGroup, bottomGroup]];
    contentStack.axis = UILayoutConstraintAxisVertical;
    [contentStack setCustomSpacing:9 afterView:topGroup];
    [topGroup addSubview:stack];
    pinEdges(stack, topGroup, 0, 0, UILayoutPriorityRequired);

    UIView *container = [UIView new];
    [container addSubview:contentStack];
    pinEdges(contentStack, container, 0, 0, UILayoutPriorityRequired);
    [header addSubview:container];
    pinEdges(container, header, 61, 8, UILayoutPriorityDefaultHigh);
    NSLayoutConstraint *artHeight = [art.heightAnchor constraintEqualToConstant:248];
    NSLayoutConstraint *groupHeight = [group.heightAnchor constraintEqualToConstant:66];
    [NSLayoutConstraint activateConstraints:@[
        artHeight, [anchor.heightAnchor constraintEqualToConstant:0], groupHeight]];

    UIButton *nativePlay = [[UIButton alloc] initWithFrame:CGRectMake(326, 420, 48, 48)];
    nativePlay.accessibilityIdentifier = @"header-play-button";
    [page addSubview:nativePlay];

    return (AlbumPageFixture){page, element, firstRow, art, anchor, group, scroll, header, stack, title, cover, artHeight, groupHeight};
}

static NSURL *writeLandscapeEdgeMovie(NSURL *url, size_t width, size_t height) {
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    NSError *error = nil;
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeMPEG4 error:&error];
    HARNESS_CHECK(writer && !error);
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264,
        AVVideoWidthKey: @(width),
        AVVideoHeightKey: @(height),
    }];
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey: @(width),
            (id)kCVPixelBufferHeightKey: @(height),
        }];
    [writer addInput:input];
    HARNESS_CHECK([writer startWriting]);
    [writer startSessionAtSourceTime:kCMTimeZero];
    size_t edge = width / 10, bottomBand = height * 3 / 4;
    for (int f = 0; f < 6; f++) {
        CVPixelBufferRef buf = NULL;
        HARNESS_CHECK(CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, NULL, &buf) == kCVReturnSuccess);
        HARNESS_CHECK(CVPixelBufferLockBaseAddress(buf, 0) == kCVReturnSuccess);
        uint8_t *base = CVPixelBufferGetBaseAddress(buf);
        size_t stride = CVPixelBufferGetBytesPerRow(buf);
        for (size_t y = 0; y < height; y++) {
            uint8_t *row = base + y * stride;
            for (size_t x = 0; x < width; x++) {
                uint8_t r = 20, g = 210, b = 20;
                if (x < edge) { r = 230; g = 20; b = 20; }
                else if (x >= width - edge) { r = 230; g = 220; b = 20; }
                else if (y >= bottomBand) { r = 20; g = 20; b = 230; }
                row[x * 4 + 0] = b; row[x * 4 + 1] = g; row[x * 4 + 2] = r; row[x * 4 + 3] = 255;
            }
        }
        CVPixelBufferUnlockBaseAddress(buf, 0);
        HARNESS_CHECK(HarnessRunUntil(^BOOL { return input.readyForMoreMediaData; }));
        HARNESS_CHECK([adaptor appendPixelBuffer:buf withPresentationTime:CMTimeMake(f, 12)]);
        CVPixelBufferRelease(buf);
    }
    [input markAsFinished];
    __block BOOL done = NO;
    [writer finishWritingWithCompletionHandler:^{ done = YES; }];
    HARNESS_CHECK(HarnessRunUntil(^BOOL { return done; }));
    HARNESS_CHECK(writer.status == AVAssetWriterStatusCompleted);
    return url;
}

static void checkLandscapeEdgesVisible(SGRStretchHero *hero, CGFloat heroHeight, NSString *label) {
    NSData *band = pixels(390, (size_t)lround(heroHeight), 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
    const uint8_t *bytes = (const uint8_t *)band.bytes;
    NSInteger midY = (NSInteger)lround(heroHeight * 0.45);
    NSInteger bottomY = (NSInteger)lround(heroHeight * 0.84);
    const uint8_t *left = bytes + (390 * midY + 12) * 4;
    const uint8_t *right = bytes + (390 * midY + 378) * 4;
    const uint8_t *bottom = bytes + (390 * bottomY + 195) * 4;
    if (!(left[0] > left[1] + 40 && left[0] > left[2] + 40))
        HARNESS_FAIL(@"%@: left edge at x=12,y=%ld/%.0fpt cropped or lost (rgb=%u,%u,%u)",
                     label, (long)midY, heroHeight, left[0], left[1], left[2]);
    if (!(right[0] > right[2] + 40 && right[1] > right[2] + 40))
        HARNESS_FAIL(@"%@: right edge at x=378,y=%ld/%.0fpt cropped or lost (rgb=%u,%u,%u)",
                     label, (long)midY, heroHeight, right[0], right[1], right[2]);
    if (!(bottom[2] > bottom[0] + 40 && bottom[2] > bottom[1] + 40))
        HARNESS_FAIL(@"%@: bottom detail at x=195,y=%ld/%.0fpt lost or faded (rgb=%u,%u,%u)",
                     label, (long)bottomY, heroHeight, bottom[0], bottom[1], bottom[2]);
}

// The artwork's alpha down the middle at 1x, top to bottom, smooth as dissolve-profile.h has it: no step, and no crease
// where the dissolve begins nor at the hero's foot. Returns the band, 390pt wide.
static NSData *checkDissolveSmooth(SGRStretchHero *hero, NSString *label) {
    CGFloat h = hero.bounds.size.height;
    size_t high = (size_t)lround(h);
    NSData *band = pixels(390, high, 1, ^(CGContextRef c) { [hero.content.layer renderInContext:c]; });
    const uint8_t *px = band.bytes;
    NSMutableData *levels = [NSMutableData dataWithLength:high * sizeof(double)];
    double *alpha = levels.mutableBytes;
    for (size_t row = 0; row < high; row++) alpha[row] = px[4 * (390 * row + 195) + 3];
    DissolveProfile m;
    NSString *defect = dissolveDefect(alpha, high, 1, &m);
    if (defect) HARNESS_FAIL(@"%@: the dissolve of a %.0fpt hero %@", label, h, defect);
    if (fabs(m.total) < kDissolveCreaseLevels) HARNESS_FAIL(@"%@: the %.0fpt hero's alpha changes %.0f levels, no dissolve", label, h, m.total);
    NSLog(@"[harness] %@ dissolve, %.0fpt hero: steepest %.1f levels a row, turn %.0f%%", label, h, m.steepest, 100 * m.crease);
    return band;
}

static void checkDissolve(SGRStretchHero *hero, UIView *name, UIView *firstRow) {
    CGFloat h = hero.bounds.size.height;
    HARNESS_CHECK(CGRectGetMaxY(name.frame) < h && CGRectGetMinY(name.frame) > h / 2);
    HARNESS_CHECK(firstRow.frame.origin.y + 2 * 64 < 696);
    // The artwork dissolves, and the adaptive title scrim on it with it.
    NSData *band = checkDissolveSmooth(hero, @"page");
    const uint8_t *px = band.bytes;
    int upper = px[4 * (390 * (NSInteger)(h * 0.75) + 195) + 3];
    int lower = px[4 * (390 * (NSInteger)(h * 0.9) + 195) + 3];
    HARNESS_CHECK(upper > lower && upper < 255 && lower > 0 && px[band.length - 1] < 10);
}

static void layoutAlbumFixture(AlbumPageFixture fx) {
    [fx.page setNeedsLayout];
    [fx.page layoutIfNeeded];
    [fx.header layoutIfNeeded];
}

static void findHeaderOverlays(UIView *header, SGRHeaderInfo **outInfo, SGRStretchHero **outHero) {
    for (UIView *v in header.subviews) {
        if ([v isKindOfClass:SGRHeaderInfo.class]) *outInfo = (id)v;
        if ([v isKindOfClass:SGRStretchHero.class]) *outHero = (id)v;
        if ([v.subviews.firstObject isKindOfClass:SGRStretchHero.class]) *outHero = (id)v.subviews.firstObject;
    }
    HARNESS_CHECK(*outInfo && *outHero);
}

static void setAlbumLaunchFlag(NSString *key, NSInteger value, BOOL notify) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *arguments = [[defaults volatileDomainForName:NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
    arguments[key] = @(value);
    [defaults setVolatileDomain:arguments forName:NSArgumentDomain];
    SGPrefsChanged();
    if (notify) [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:defaults];
}

static BOOL fieldIsGreen(Page page) {
    CGFloat r, g, b, a;
    [fieldColorOf(page) getRed:&r green:&g blue:&b alpha:&a];
    return g > r + 0.15 && g > b + 0.15;
}

static void checkTallStill(UIWindow *window) {
    setAlbumLaunchFlag(SGRKeyAlbumMotion, YES, NO);
    setAlbumLaunchFlag(SGRKeyCoverBeside, YES, NO);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIImage *art = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(300, 400) format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) {
            fill(context.CGContext, CGRectMake(0, 0, 300, 400), 0, 0, 0);
            fill(context.CGContext, CGRectMake(0, 65, 300, 40), 1, 1, 0);
            fill(context.CGContext, CGRectMake(140, 220, 20, 60), 1, 0, 0);
        }];
    BOOL arriveBeside = NO;
    for (UIColor *background in @[[UIColor colorWithRed:7/255.0 green:8/255.0 blue:35/255.0 alpha:1],
                                  [UIColor colorWithRed:19/255.0 green:18/255.0 blue:21/255.0 alpha:1]]) {
        AlbumPageFixture f = makeAlbumPageFixture(bottomBandedStaticCover());
        f.title.text = @"Fixture Album";
        [f.header addObserver:f.header forKeyPath:@"bounds" options:0 context:NULL];
        ((UILabel *)f.group.subviews.lastObject).text = @"Artist";
        __attribute__((objc_precise_lifetime)) UIViewController *owner = [UIViewController new];
        owner.restorationIdentifier = fixtureURI;
        owner.view = f.page;
        [window addSubview:f.page];
        void (^place)(BOOL) = ^(BOOL beside) {
            f.header.regularPad = beside;
            f.page.frame = beside ? CGRectMake(0, 0, 820, 1000) : CGRectMake(0, 0, 390, 844);
            layoutAlbumFixture(f); layoutAlbumFixture(f);
        };
        place(arriveBeside);
        SGRHeaderInfo *info = nil;
        SGRStretchHero *hero = nil;
        findHeaderOverlays(f.header, &info, &hero);
        UIView *name = [info valueForKey:@"title"];
        Page page = {.page = f.page, .hero = hero};
        if (!window) HARNESS_AWAIT(fieldIsBlue(page));
        HARNESS_CHECK(identifierResult);
        identifierResult(nil, SGMotionIdentifierStill);
        identifierResult = nil;
        HARNESS_CHECK(pageStillResult);
        CGFloat row = f.firstRow.frame.origin.y;
        UIColor *squareColor = fieldColorOf(page);
        if (window) {
            f.scroll.contentOffset = CGPointMake(0, 200);
            layoutAlbumFixture(f);
        }
        pageStillResult(art, background);
        pageStillResult = nil;
        if (!window && !arriveBeside) {
            layoutAlbumFixture(f);
            UIView *play = [info valueForKey:@"play"];
            CGRect buttons = [play convertRect:play.bounds toView:f.firstRow.superview];
            HARNESS_CHECK(f.firstRow.frame.origin.y > row);
            HARNESS_CHECK(fabs(f.firstRow.frame.origin.y - CGRectGetMaxY(buttons) - 44) <= 0.5);
        }
        [f.header removeObserver:f.header forKeyPath:@"bounds"];
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        if (window) {
            HARNESS_CHECK([fieldColorOf(page) isEqual:squareColor]);
            HARNESS_CHECK(f.firstRow.frame.origin.y == row && f.scroll.contentOffset.y == 200);
            f.scroll.contentOffset = CGPointZero;
            layoutAlbumFixture(f); layoutAlbumFixture(f);
            HARNESS_CHECK(f.firstRow.frame.origin.y > row && f.scroll.contentOffset.y == 0);
            [f.page removeFromSuperview];
            break;
        }
        if (!arriveBeside) {
            HARNESS_CHECK(!fieldIsBlue(page));
            place(YES);
        }
        HARNESS_AWAIT(fieldIsBlue(page));
        HARNESS_CHECK(hero.bounds.size.width == hero.bounds.size.height);
        NSData *square = pixels(100, 100, 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
        const uint8_t *greenPixel = (const uint8_t *)square.bytes + (100 * 50 + 50) * 4;
        HARNESS_CHECK(greenPixel[1] > 150 && greenPixel[0] < 50);
        place(NO);
        HARNESS_CHECK(CGRectGetMinY(name.frame) > 375);
        NSData *band = pixels(390, hero.bounds.size.height, 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
        const uint8_t *px = band.bytes;
        for (NSInteger x = 10; x < 390; x += 370) {
            const uint8_t *letter = px + (390 * 110 + x) * 4;
            HARNESS_CHECK(letter[0] > 150 && letter[1] > 150 && letter[2] < 30);
        }
        const uint8_t *signature = px + (390 * 360 + 195) * 4;
        HARNESS_CHECK(signature[0] > 200 && signature[1] < 30 && signature[2] < 30);
        checkDissolveSmooth(hero, @"tall still");
        CGFloat r, g, b, a, red, green, blue;
        [background getRed:&red green:&green blue:&blue alpha:&a];
        HARNESS_CHECK([fieldColorOf(page) getRed:&r green:&g blue:&b alpha:&a]);
        HARNESS_CHECK(fabs(r - red) + fabs(g - green) + fabs(b - blue) < 0.04);
        arriveBeside = YES;
    }
    setAlbumLaunchFlag(SGRKeyAlbumMotion, NO, NO);
    setAlbumLaunchFlag(SGRKeyCoverBeside, NO, NO);
}

static void checkLiveCoverLayout(AlbumPageFixture f, SGRStretchHero *hero, BOOL full, BOOL adaptive, BOOL motion) {
    Page page = {.page = f.page, .hero = hero};
    for (NSNumber *mode in @[@(!full), @(full)]) {
        setAlbumLaunchFlag(SGRKeyAlbumFullCover, mode.boolValue, YES);
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        if (mode.boolValue) {
            HARNESS_AWAIT(motion ? fieldIsRed(page) : fieldIsBlue(page));
            if (adaptive) {
                HARNESS_AWAIT(fieldOf(page).overrideColor != nil);
                if (!motion) HARNESS_AWAIT(renderOf(hero).contents);
            } else {
                HARNESS_CHECK(!fieldOf(page).overrideColor);
            }
        } else {
            HARNESS_AWAIT(fieldIsGreen(page));
            HARNESS_CHECK(!fieldOf(page).overrideColor);
            if (!motion) {
                NSData *card = pixels(390, hero.bounds.size.height, 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
                HARNESS_CHECK(((const uint8_t *)card.bytes)[card.length - 1] == 0);
            }
        }
    }
}

static void checkTallPage(UIWindow *window, BOOL unused) {
    pinHeroDisplayScale(NSClassFromString(@"SGRAlbumHero"));
    (void)unused;
    BOOL fullCover = SGRPageFullCover(SGRKeyAlbumFullCover);
    BOOL adaptive = [NSUserDefaults.standardUserDefaults boolForKey:@"spotifyglass.redesign.album.adaptiveCover"];
    NSURL *dir = [SGDataRoot(NSCachesDirectory) URLByAppendingPathComponent:@"page-movies" isDirectory:YES];
    NSURL *tall = [dir URLByAppendingPathComponent:@"tall.mp4"];

    if (window) {
        AlbumPageFixture f = makeAlbumPageFixture(bottomBandedStaticCover());
        __attribute__((objc_precise_lifetime)) FixtureAlbumController *owner = [FixtureAlbumController new];
        owner.view = f.page;
        f.page.traitOverrides.displayScale = 3;
        [window addSubview:f.page];
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        SGRHeaderInfo *info = nil;
        SGRStretchHero *hero = nil;
        findHeaderOverlays(f.header, &info, &hero);
        UIView *play = [info valueForKey:@"play"], *name = [info valueForKey:@"title"];
        CGFloat expectedTallH = 390 + [info stackedContentHeightForWidth:390] + SGRHeaderInfoBottom;

        CGFloat cardHeight = 384 + [info stackedContentHeightForWidth:390] + SGRHeaderInfoBottom;
        // The 254pt card starts at 114 and leaves 16pt before the title.
        HARNESS_CHECK([f.stack customSpacingAfterView:f.anchor] == UIStackViewSpacingUseDefault);
        HARNESS_CHECK(fabs(f.firstRow.frame.origin.y - (f.header.bounds.size.height + 30)) <= 0.5);
        if (fullCover) {
            UIImageView *image = [hero valueForKey:@"picture"];
            CGRect picture = [hero convertRect:image.bounds fromView:image];
            HARNESS_CHECK(picture.origin.y >= 20 && picture.origin.y <= 30 && picture.size.height == 390);
            NSData *art = pixels(390, 60, 1, ^(CGContextRef c) { [hero.layer renderInContext:c]; });
            const uint8_t *above = (const uint8_t *)art.bytes + (390 * 12 + 195) * 4;
            const uint8_t *below = (const uint8_t *)art.bytes + (390 * 48 + 195) * 4;
            HARNESS_CHECK(above[1] > above[2] && below[1] > below[2]);
            checkDissolve(hero, name, f.firstRow);
        } else {
            HARNESS_CHECK(fabs(f.header.bounds.size.height - cardHeight) <= 0.5 && fabs(f.firstRow.frame.origin.y - cardHeight - 30) <= 0.5);
            UIView *holder = [hero valueForKey:@"extension"] ?: [hero valueForKey:@"picture"];
            HARNESS_CHECK(CGRectEqualToRect([holder convertRect:holder.bounds toView:f.header], CGRectMake(68, 114, 254, 254)));
            HARNESS_CHECK(fabs(name.frame.origin.y - 384) <= 0.5);
        }
        HARNESS_CHECK(!play.hidden && play.bounds.size.width >= 44 && play.bounds.size.height >= 44);
        HARNESS_CHECK(play.frame.origin.y > CGRectGetMaxY(name.frame));
        HARNESS_CHECK(CGRectGetMaxY(play.frame) <= f.header.bounds.size.height - SGRHeaderInfoBottom + 0.5);

        // 2. Relayout idempotence: repeated passes never accumulate offsets.
        CGFloat baseH = f.header.bounds.size.height, baseTitle = name.frame.origin.y;
        CGFloat basePlay = play.frame.origin.y, baseRow = f.firstRow.frame.origin.y;
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(f.header.bounds.size.height == baseH && name.frame.origin.y == baseTitle &&
                      play.frame.origin.y == basePlay && f.firstRow.frame.origin.y == baseRow);

        // 3. Controls hit-testing and scroll (+200 -> 0) stay responsive and restore cleanly.
        HARNESS_CHECK(info.compactTitle);
        checkDetailTransition(f.page, info, nil, ^(CGFloat d) { f.scroll.contentOffset = CGPointMake(0, d); });
        CGPoint playInPage = [f.page convertPoint:CGPointMake(CGRectGetMidX(play.bounds), CGRectGetMidY(play.bounds)) fromView:play];
        UIView *hitAtRest = [f.page hitTest:playInPage withEvent:nil];
        HARNESS_CHECK(hitAtRest && [hitAtRest isDescendantOfView:play]);
        f.scroll.contentOffset = CGPointMake(0, 200);
        layoutAlbumFixture(f);
        CGPoint playScrolled = [f.page convertPoint:CGPointMake(CGRectGetMidX(play.bounds), CGRectGetMidY(play.bounds)) fromView:play];
        HARNESS_CHECK(fabs((playInPage.y - playScrolled.y) - 200) <= 0.5);
        UIView *hitScrolled = [f.page hitTest:playScrolled withEvent:nil];
        HARNESS_CHECK(hitScrolled && [hitScrolled isDescendantOfView:play]);
        f.scroll.contentOffset = CGPointZero;
        layoutAlbumFixture(f);
        HARNESS_CHECK(f.header.bounds.size.height == baseH && name.frame.origin.y == baseTitle &&
                      f.firstRow.frame.origin.y == baseRow);

        // 4. Required collapse on the arranged ElementView overrides our request cleanly and restores on release.
        CGFloat collapsedH = [info stackedContentHeightForWidth:390] + SGRHeaderInfoBottom;
        NSLayoutConstraint *collapse = [f.element.heightAnchor constraintEqualToConstant:collapsedH];
        collapse.priority = UILayoutPriorityRequired;
        collapse.active = YES;
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(fabs(f.header.bounds.size.height - collapsedH) <= 0.5 && name.frame.origin.y == 0);
        if (fullCover) HARNESS_CHECK(CGRectGetMaxY([hero sgr_coverArea]) == 0);
        collapse.active = NO;
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(f.header.bounds.size.height == baseH && name.frame.origin.y == baseTitle &&
                      f.firstRow.frame.origin.y == baseRow);

        // 5. Tall motion yields to collapse, keeps controls hit-testable, and restores on drop/reuse.
        f.scroll.contentOffset = CGPointMake(0, 200);
        layoutAlbumFixture(f);
        [hero showMotion:tall];
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(f.firstRow.frame.origin.y == baseRow && f.scroll.contentOffset.y == 200);
        f.scroll.contentOffset = CGPointZero;
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(hero.restHeight > name.frame.origin.y && name.frame.origin.y == 390);
        CGFloat stackedTallHero = hero.restHeight;
        CALayer *motion = [hero valueForKey:@"motion"];
        CGRect video = [hero.layer convertRect:motion.bounds fromLayer:motion];
        if (fullCover) HARNESS_CHECK(video.origin.y >= 20 && video.origin.y <= 30);
        HARNESS_CHECK(fabs(f.header.bounds.size.height - expectedTallH) <= 0.5);
        HARNESS_CHECK(fabs(f.firstRow.frame.origin.y - (expectedTallH + 30)) <= 0.5);
        HARNESS_CHECK([f.stack customSpacingAfterView:f.anchor] == UIStackViewSpacingUseDefault);
        CGPoint tallPlayInPage = [f.page convertPoint:CGPointMake(CGRectGetMidX(play.bounds), CGRectGetMidY(play.bounds)) fromView:play];
        UIView *hitTall = [f.page hitTest:tallPlayInPage withEvent:nil];
        HARNESS_CHECK(hitTall && [hitTall isDescendantOfView:play]);
        collapse.active = YES;
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(fabs(f.header.bounds.size.height - collapsedH) <= 0.5 && CGRectGetMaxY([hero sgr_coverArea]) == 0);
        collapse.active = NO;
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(fabs(f.header.bounds.size.height - expectedTallH) <= 0.5 && name.frame.origin.y == 390);
        [hero sgr_dropMotion];
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(fabs(f.header.bounds.size.height - baseH) <= 0.5 && fabs(name.frame.origin.y - baseTitle) <= 0.5 &&
                      fabs(f.firstRow.frame.origin.y - baseRow) <= 0.5);

        // Reuse drops motion cleanly without accumulating offsets.
        [hero showMotion:tall];
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(fabs(f.header.bounds.size.height - expectedTallH) <= 0.5);
        [hero playMotionForArtist:@"Reused Artist" album:@"Reused Album"];
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(fabs(f.header.bounds.size.height - baseH) <= 0.5 && fabs(f.firstRow.frame.origin.y - baseRow) <= 0.5);

        // 6. Live full-cover pref toggle restores the enlarged card.
        setAlbumLaunchFlag(SGRKeyAlbumFullCover, !fullCover, YES);
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        if (!fullCover) {
            checkDissolve(hero, name, f.firstRow);
        } else {
            HARNESS_CHECK(fabs(f.header.bounds.size.height - cardHeight) <= 0.5 &&
                          fabs(f.firstRow.frame.origin.y - cardHeight - 30) <= 0.5 && fabs(name.frame.origin.y - 384) <= 0.5);
        }
        setAlbumLaunchFlag(SGRKeyAlbumFullCover, fullCover, YES);
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(fabs(f.header.bounds.size.height - baseH) <= 0.5 &&
                      fabs(name.frame.origin.y - baseTitle) <= 0.5 && fabs(f.firstRow.frame.origin.y - baseRow) <= 0.5);

        // 7. Width resize with transient cover removal settles without stale height caching.
        [f.cover removeFromSuperview];
        f.page.frame = CGRectMake(0, 0, 400, 844);
        layoutAlbumFixture(f);
        [f.art addSubview:f.cover];
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        if (fullCover) HARNESS_CHECK(hero.restHeight > 400 && name.frame.origin.y < 400);
        else HARNESS_CHECK(fabs(f.header.bounds.size.height - cardHeight - 10) <= 0.5 &&
                           fabs(f.firstRow.frame.origin.y - cardHeight - 40) <= 0.5 && name.frame.origin.y == 394);
        f.page.frame = CGRectMake(0, 0, 390, 844);
        layoutAlbumFixture(f); layoutAlbumFixture(f);
        HARNESS_CHECK(fabs(f.header.bounds.size.height - baseH) <= 0.5 && fabs(f.firstRow.frame.origin.y - baseRow) <= 0.5);

        // 8. Windowed short regular-width iPad header respects same-header native growth without engine feedback.
        AlbumPageFixture shortWin = makeAlbumPageFixture(bottomBandedStaticCover());
        shortWin.artHeight.constant = 152;
        shortWin.page.frame = CGRectMake(0, 0, 820, 1000);
        shortWin.header.regularPad = YES;
        [window addSubview:shortWin.page];
        setAlbumLaunchFlag(SGRKeyCoverBeside, YES, NO);
        layoutAlbumFixture(shortWin); layoutAlbumFixture(shortWin);
        SGRHeaderInfo *swInfo = nil;
        SGRStretchHero *swHero = nil;
        findHeaderOverlays(shortWin.header, &swInfo, &swHero);
        CGFloat swContentH = [swInfo stackedContentHeightForWidth:820];
        CGFloat swSquareH = 788 + swContentH + SGRHeaderInfoBottom;
        CGFloat swTallH = 820 + swContentH + SGRHeaderInfoBottom;
        if (!fullCover) {
            [swHero showMotion:tall];
            layoutAlbumFixture(shortWin); layoutAlbumFixture(shortWin);
        }
        CGFloat swExpandedH = fullCover ? swSquareH : swTallH;
        HARNESS_CHECK(CGRectIsEmpty([[swHero valueForKey:@"besideFrame"] CGRectValue]));
        HARNESS_CHECK(fabs(shortWin.header.bounds.size.height - swExpandedH) <= 0.5 &&
                      fabs(shortWin.firstRow.frame.origin.y - (swExpandedH + 30)) <= 0.5);
        shortWin.groupHeight.constant = 84;
        layoutAlbumFixture(shortWin); layoutAlbumFixture(shortWin);
        HARNESS_CHECK(!CGRectIsEmpty([[swHero valueForKey:@"besideFrame"] CGRectValue]));
        HARNESS_CHECK(fabs(shortWin.header.bounds.size.height - 396) <= 0.5 &&
                      fabs(shortWin.firstRow.frame.origin.y - 426) <= 0.5);
        shortWin.groupHeight.constant = 66;
        layoutAlbumFixture(shortWin); layoutAlbumFixture(shortWin);
        HARNESS_CHECK(CGRectIsEmpty([[swHero valueForKey:@"besideFrame"] CGRectValue]));
        HARNESS_CHECK(fabs(shortWin.header.bounds.size.height - swExpandedH) <= 0.5 &&
                      fabs(shortWin.firstRow.frame.origin.y - (swExpandedH + 30)) <= 0.5);
        [shortWin.page removeFromSuperview];

        AlbumPageFixture besideFirst = makeAlbumPageFixture(bottomBandedStaticCover());
        besideFirst.header.regularPad = YES;
        besideFirst.page.frame = CGRectMake(0, 0, 820, 1000);
        [window addSubview:besideFirst.page];
        layoutAlbumFixture(besideFirst); layoutAlbumFixture(besideFirst);
        SGRHeaderInfo *besideInfo = nil;
        SGRStretchHero *besideHero = nil;
        findHeaderOverlays(besideFirst.header, &besideInfo, &besideHero);
        HARNESS_CHECK(besideInfo.sgr_coverBeside);
        [besideHero showMotion:tall];
        HARNESS_CHECK([[besideHero valueForKeyPath:@"motion.opacity"] floatValue] == 1);
        [fieldOf((Page){.page = besideFirst.page, .hero = besideHero}) showPage];
        besideFirst.header.regularPad = NO;
        besideFirst.page.frame = CGRectMake(0, 0, 390, 844);
        layoutAlbumFixture(besideFirst); layoutAlbumFixture(besideFirst);
        UIView *besideTitle = [besideInfo valueForKey:@"title"];
        HARNESS_CHECK(!besideInfo.sgr_coverBeside && besideTitle.frame.origin.y == 390);
        HARNESS_CHECK(besideHero.restHeight == stackedTallHero &&
                      fabs(besideFirst.firstRow.frame.origin.y - (expectedTallH + 30)) <= 0.5);
        [besideFirst.page removeFromSuperview];
        setAlbumLaunchFlag(SGRKeyCoverBeside, NO, NO);

        [f.page removeFromSuperview];
        setAlbumLaunchFlag(SGRKeyAlbumMotion, YES, NO);
        typedef NS_ENUM(NSInteger, RevealOrder) {
            ColorFirst, FrameFirst, Cached, ColorDuringSizing, TimeoutDuringSizing, TimeoutAfterSettle, ShortHeader,
            SavedBeforeReveal, SavedAfterReveal
        };
        void (^checkReveal)(RevealOrder) = ^(RevealOrder order) {
            AlbumPageFixture late = makeAlbumPageFixture(bottomBandedStaticCover());
            late.title.text = @"Fixture Album";
            ((UILabel *)late.group.subviews.lastObject).text = @"Artist";
            __attribute__((objc_precise_lifetime)) UIViewController *owner = [UIViewController new];
            owner.restorationIdentifier = fixtureURI;
            owner.view = late.page;
            identifierResult = nil;
            extern NSString *fixtureEditionURI;
            extern void (^fixtureEditionResult)(NSURL *);
            BOOL saved = order == SavedBeforeReveal || order == SavedAfterReveal;
            fixtureEditionURI = saved ? fixtureURI : nil;
            [window addSubview:late.page];
            layoutAlbumFixture(late); layoutAlbumFixture(late);
            SGRHeaderInfo *lateInfo = nil;
            SGRStretchHero *lateHero = nil;
            findHeaderOverlays(late.header, &lateInfo, &lateHero);
            Page page = {.page = late.page, .hero = lateHero};
            SGRArtworkField *field = fieldOf(page);
            if (order == Cached || order == ShortHeader) field.awaitingArtwork = YES;
            UIView *title = [lateInfo valueForKey:@"title"], *play = [lateInfo valueForKey:@"play"];
            UIView *shuffle = [lateInfo valueForKey:@"shuffle"];
            NSArray *(^geometry)(void) = ^{
                NSMutableArray *frames = [NSMutableArray array];
                for (UIView *view in @[late.header, lateHero, title, play, shuffle, late.firstRow])
                    [frames addObject:[NSValue valueWithCGRect:[view convertRect:view.bounds toView:late.page]]];
                return frames;
            };
            NSArray *opening = geometry();
            // Color can reveal the page between decoder readiness and the next header pass.
            BOOL revealedFirst = order == ColorFirst || order == SavedAfterReveal;
            if (revealedFirst || order == Cached || order == ShortHeader) field.overrideColor = UIColor.blueColor;
            HARNESS_CHECK(field.sgr_readyForPageZoom == revealedFirst);
            if (saved) {
                HARNESS_CHECK(fixtureEditionResult);
                fixtureEditionResult(tall);
                fixtureEditionResult = nil;
                fixtureEditionURI = nil;
                if (order == SavedBeforeReveal) field.overrideColor = UIColor.blueColor;
            } else {
                HARNESS_CHECK(identifierResult);
                identifierResult(tall, SGMotionIdentifierClip);
                identifierResult = nil;
            }
            CALayer *clip = [lateHero valueForKey:@"motion"];
            HARNESS_CHECK(clip.opacity == 1 && !CGRectIsEmpty(clip.frame));
            if (order == ShortHeader) {
                CGRect measured = late.header.bounds;
                late.header.bounds = CGRectMake(0, 0, fullCover ? 100 : measured.size.width, 100);
                [late.page layoutSubviews];
                HARNESS_CHECK(!field.sgr_readyForPageZoom);
                late.header.bounds = measured;
            }
            if (order == FrameFirst) field.overrideColor = UIColor.blueColor;
            NSLayoutConstraint *openingHeight = nil;
            if (order == ColorDuringSizing || order == TimeoutDuringSizing || order == TimeoutAfterSettle || order == ShortHeader) {
                CGFloat before = late.header.bounds.size.height;
                openingHeight = [late.element.heightAnchor constraintEqualToConstant:before];
                openingHeight.active = YES;
                if (order != TimeoutAfterSettle) dispatch_async(dispatch_get_main_queue(), ^{
                    HARNESS_CHECK(late.header.bounds.size.height == before);
                    openingHeight.active = NO;
                });
                [late.page layoutSubviews];
                HARNESS_CHECK(late.header.bounds.size.height == before);
                if (order == TimeoutDuringSizing) [field sgr_revealImmediately];
                else {
                    if (order == ColorDuringSizing) field.overrideColor = UIColor.blueColor;
                    HARNESS_CHECK(!field.sgr_readyForPageZoom);
                }
            }
            CGRect clipFrame = clip.frame;
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(owner.view.window == window);
                if (order == Cached || order == SavedBeforeReveal) { layoutAlbumFixture(late); layoutAlbumFixture(late); }
                if (order == TimeoutAfterSettle) {
                    HARNESS_CHECK(!field.sgr_readyForPageZoom && late.header.bounds.size.height == openingHeight.constant);
                    [field showPage];
                }
                if (!field.sgr_readyForPageZoom)
                    HARNESS_FAIL(@"Pre-reveal order %ld, full=%d, awaiting=%d, header %@, title %@, element constraints %@",
                                 (long)order, fullCover, field.awaitingArtwork, NSStringFromCGRect(late.header.bounds),
                                 NSStringFromCGRect(title.frame), late.element.constraints);
                BOOL reserved = order == Cached || order == ColorDuringSizing || order == ShortHeader || order == SavedBeforeReveal;
                if (reserved) HARNESS_CHECK(title.frame.origin.y == 390);
                BOOL snapshotNow = reserved || order == TimeoutAfterSettle;
                NSArray *revealed = snapshotNow ? geometry() : opening;
                CGRect revealedClip = snapshotNow ? clip.frame : clipFrame;
                if (order == TimeoutAfterSettle) openingHeight.active = NO;
                layoutAlbumFixture(late); layoutAlbumFixture(late);
                NSArray *settled = geometry();
                if (![revealed isEqual:settled])
                    HARNESS_FAIL(@"Animated cover moved after reveal (order %ld): header, hero, title, play, shuffle, row %@ -> %@", (long)order, revealed, settled);
                HARNESS_CHECK(CGRectEqualToRect(revealedClip, clip.frame));
                [late.page removeFromSuperview];
            });
        };
        checkReveal(ColorFirst);
        checkReveal(FrameFirst);
        checkReveal(Cached);
        checkReveal(ColorDuringSizing);
        checkReveal(TimeoutDuringSizing);
        checkReveal(TimeoutAfterSettle);
        checkReveal(ShortHeader);
        checkReveal(SavedBeforeReveal);
        checkReveal(SavedAfterReveal);
        dispatch_block_t finish = ^{
            setAlbumLaunchFlag(SGRKeyAlbumMotion, NO, NO);
            if (fullCover) checkTallStill(window);
            printf("[harness] PASS windowed ElementView (%s): rest, scroll, hit-test, collapse, tall motion, reveal, reuse, live pref toggle and resize\n",
                   fullCover ? "full-screen" : "card-mode");
            exit(0);
        };
        dispatch_async(dispatch_get_main_queue(), ^{
            if (fullCover) checkOpeningPlayback(window, tall, finish);
            else finish();
        });
        return;
    }

    HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil]);
    writeBandedMovie(tall, 96, 128, CGAffineTransformIdentity, NO, NO);
    NSURL *square = writeBandedMovie([dir URLByAppendingPathComponent:@"square.mp4"], 96, 96, CGAffineTransformIdentity, NO, NO);
    NSURL *portrait = writeBandedMovie([dir URLByAppendingPathComponent:@"portrait.mp4"], 90, 160, CGAffineTransformIdentity, NO, NO);
    NSURL *landscape = writeLandscapeEdgeMovie([dir URLByAppendingPathComponent:@"landscape.mp4"], 160, 90);

    // Podcast show pages never reserve album full-bleed artwork space, even with album fullCover enabled.
    if (fullCover) {
        AlbumPageFixture show = makeAlbumPageFixture(bottomBandedStaticCover());
        __attribute__((objc_precise_lifetime)) FixtureShowController *showOwner = [FixtureShowController new];
        showOwner.view = show.page;
        show.page.traitOverrides.displayScale = kRenderScale;
        UIView *search = [[UIView alloc] initWithFrame:CGRectMake(0, -112, 390, 48)];
        search.accessibilityIdentifier = @"Components.Header.UI.Toolbar.SearchField";
        [show.scroll addSubview:search];
        show.scroll.contentInset = UIEdgeInsetsMake(112, 0, 0, 0);
        show.scroll.contentOffset = CGPointMake(0, -64);
        layoutAlbumFixture(show); layoutAlbumFixture(show);
        SGRHeaderInfo *showInfo = nil;
        SGRStretchHero *showHero = nil;
        findHeaderOverlays(show.header, &showInfo, &showHero);
        HARNESS_CHECK(showInfo.showActions);
        if (SGBelowiOS26()) HARNESS_CHECK(!showInfo.compactTitle);
        else HARNESS_CHECK(showInfo.compactTitle.superview == show.page && [showInfo.compactTitle.text isEqual:@"Graduation"]);
        HARNESS_CHECK(!showHero.dissolves && ((UIImageView *)showHero.content.subviews.firstObject).image == show.cover.image);
        HARNESS_CHECK(fabs(show.header.bounds.size.height - 474) <= 0.5 && fabs(show.firstRow.frame.origin.y - 504) <= 0.5);
    }

    // The adaptive rendering softens lettering behind the title.
    if (fullCover && adaptive) {
        UIImage *solidLettered = solidWithBottomLetteringCover();
        SGRCoverReading *solidReading = readingOf(solidLettered);
        HARNESS_CHECK(SGRCoverKindIsSolid(solidReading.kind));
        AlbumPageFixture solid = makeAlbumPageFixture(solidLettered);
        layoutAlbumFixture(solid); layoutAlbumFixture(solid);
        SGRHeaderInfo *sInfo = nil;
        SGRStretchHero *sHero = nil;
        findHeaderOverlays(solid.header, &sInfo, &sHero);
        Page pg = {.page = solid.page, .hero = sHero};
        HARNESS_AWAIT([(SGRCoverReading *)[sHero valueForKey:@"coverReading"] final] && fieldIsBlue(pg));
        layoutAlbumFixture(solid);
        UIView *sName = [sInfo valueForKey:@"title"];
        HARNESS_AWAIT(renderOf(sHero).contents);
        checkDissolve(sHero, sName, solid.firstRow);
        checkBottomStrokesSoftened(sHero, 390, 365);
    }

    AlbumPageFixture p = makeAlbumPageFixture(bottomBandedStaticCover());
    layoutAlbumFixture(p); layoutAlbumFixture(p);
    SGRHeaderInfo *pInfo = nil;
    SGRStretchHero *pHero = nil;
    findHeaderOverlays(p.header, &pInfo, &pHero);
    UIView *pPlay = [pInfo valueForKey:@"play"], *pName = [pInfo valueForKey:@"title"];
    CGFloat contentH = [pInfo stackedContentHeightForWidth:390];
    CGFloat squareFullH = MAX(474, 334 + contentH + SGRHeaderInfoBottom);
    CGFloat squareNameY = round(squareFullH - contentH - SGRHeaderInfoBottom);
    CGFloat tallFullH = 390 + contentH + SGRHeaderInfoBottom;
    CGFloat baseNameY = pName.frame.origin.y, basePlayY = pPlay.frame.origin.y;
    CGFloat baseHeight = p.header.bounds.size.height, baseRowY = p.firstRow.frame.origin.y, baseHero = pHero.restHeight;
    HARNESS_CHECK(fabs(baseRowY - (baseHeight + 30)) <= 0.5);
    HARNESS_CHECK([p.stack customSpacingAfterView:p.anchor] == UIStackViewSpacingUseDefault);
    // Repeated relayout never accumulates offsets.
    layoutAlbumFixture(p); layoutAlbumFixture(p);
    HARNESS_CHECK(p.header.bounds.size.height == baseHeight && pName.frame.origin.y == baseNameY &&
                  pPlay.frame.origin.y == basePlayY && p.firstRow.frame.origin.y == baseRowY && pHero.restHeight == baseHero);

    if (fullCover) {
        if (pHero.restHeight != 390 || pName.frame.origin.y != squareNameY)
            HARNESS_FAIL(@"square hero %.1f, title %.1f (expected 390, %.1f); header %.1f, content %.1f",
                         pHero.restHeight, pName.frame.origin.y, squareNameY, baseHeight, contentH);
        HARNESS_CHECK(fabs(baseHeight - squareFullH) <= 0.5 && fabs(baseRowY - (squareFullH + 30)) <= 0.5);
        HARNESS_CHECK(pPlay.frame.origin.y > CGRectGetMaxY(pName.frame) && CGRectGetMaxY(pPlay.frame) < p.header.bounds.size.height);
        HARNESS_CHECK(CGRectGetMaxY([pHero sgr_coverArea]) == pName.frame.origin.y);
        Page pg = {.page = p.page, .hero = pHero};
        HARNESS_AWAIT(fieldIsBlue(pg));
        if (adaptive) {
            HARNESS_AWAIT([(SGRCoverReading *)[pHero valueForKey:@"coverReading"] final]);
            layoutAlbumFixture(p);
            HARNESS_AWAIT(renderOf(pHero).contents);
        }
        checkDissolve(pHero, pName, p.firstRow);
    } else {
        HARNESS_CHECK(fabs(baseHeight - 474) <= 0.5 && fabs(baseRowY - 504) <= 0.5 && pName.frame.origin.y < 390);
    }

    void (^checkBase)(void) = ^{
        layoutAlbumFixture(p); layoutAlbumFixture(p);
        HARNESS_CHECK([p.stack customSpacingAfterView:p.anchor] == UIStackViewSpacingUseDefault);
        HARNESS_CHECK(fabs(pName.frame.origin.y - baseNameY) <= 0.5 && fabs(pPlay.frame.origin.y - basePlayY) <= 0.5);
        HARNESS_CHECK(fabs(p.header.bounds.size.height - baseHeight) <= 0.5 && fabs(p.firstRow.frame.origin.y - baseRowY) <= 0.5);
        HARNESS_CHECK(fabs(pHero.restHeight - baseHero) <= 0.5);
    };
    void (^checkSquareMotion)(void) = ^{
        layoutAlbumFixture(p); layoutAlbumFixture(p);
        HARNESS_CHECK(pName.frame.origin.y == squareNameY && pPlay.frame.origin.y > CGRectGetMaxY(pName.frame));
        HARNESS_CHECK(fabs(p.header.bounds.size.height - squareFullH) <= 0.5 && fabs(p.firstRow.frame.origin.y - (squareFullH + 30)) <= 0.5);
        HARNESS_CHECK(pHero.restHeight == 390 && CGRectGetMaxY([pHero sgr_coverArea]) == pName.frame.origin.y);
        HARNESS_CHECK(CGSizeEqualToSize(p.cover.bounds.size, CGSizeMake(248, 248)));
    };
    void (^checkTallMotion)(void) = ^{
        layoutAlbumFixture(p); layoutAlbumFixture(p);
        HARNESS_CHECK(pName.frame.origin.y == 390 && pPlay.frame.origin.y > CGRectGetMaxY(pName.frame));
        HARNESS_CHECK(fabs(p.header.bounds.size.height - tallFullH) <= 0.5 && fabs(p.firstRow.frame.origin.y - (tallFullH + 30)) <= 0.5);
        HARNESS_CHECK(CGRectGetMaxY([pHero sgr_coverArea]) == pName.frame.origin.y);
        HARNESS_CHECK(CGSizeEqualToSize(p.cover.bounds.size, CGSizeMake(248, 248)));
    };

    checkLiveCoverLayout(p, pHero, fullCover, adaptive, NO);
    checkBase();

    if (fullCover) {
        Page page = {.page = p.page, .hero = pHero};
        for (NSNumber *rgb in @[@0x702619, @0x6a244f, @0x261436, @0x19181a, @0]) {
            unsigned value = rgb.unsignedIntValue;
            UIColor *background = [UIColor colorWithRed:(value >> 16) / 255.0 green:((value >> 8) & 255) / 255.0
                                                   blue:(value & 255) / 255.0 alpha:1];
            [pHero sgr_installMotion:tall background:background];
            [(PageClip *)[pHero valueForKey:@"clip"] playInFixture];
            checkTallMotion();
            if (adaptive) HARNESS_AWAIT([(SGRCoverReading *)[pHero valueForKey:@"stillReading"] final]);
            CGFloat r, g, b, a;
            HARNESS_CHECK([fieldColorOf(page) getRed:&r green:&g blue:&b alpha:&a]);
            switch (value) {
                case 0x702619: HARNESS_CHECK(r > 3 * g && r > 3 * b); break;
                case 0x6a244f: HARNESS_CHECK(r > b && b > 2 * g && r > 3 * g); break;
                case 0x261436: HARNESS_CHECK(b > r && r > 2 * g); break;
                case 0x19181a: HARNESS_CHECK(r > 0.08 && r < 0.12 && fabs(r - g) + fabs(r - b) < 0.02); break;
                case 0: HARNESS_CHECK(r + g + b < 0.01); break;
            }
            [pHero sgr_dropMotion];
            checkBase();
        }
    }

    // 1. Square animation overlaps the title, including from Card mode.
    [pHero showMotion:square];
    checkBase();
    PageClip *sqClip = [pHero valueForKey:@"clip"];
    [sqClip playInFixture];
    checkSquareMotion();
    if (fullCover) {
        Page pg = {.page = p.page, .hero = pHero};
        HARNESS_AWAIT(fieldIsRed(pg));
    }
    AVPlayer *sqPlayer = [sqClip valueForKey:@"player"];
    AVPlayerItemVideoOutput *sqOutput = [sqClip valueForKey:@"output"];
    HARNESS_AWAIT([sqOutput hasNewPixelBufferForItemTime:sqPlayer.currentItem.currentTime]);
    [sqClip leaveFixture];
    HARNESS_CHECK(sqClip.layer.contents);
    checkSquareMotion();
    checkDissolve(pHero, pName, p.firstRow);
    [pHero sgr_dropMotion];
    checkBase();

    // 2. Tall 3:4 animation -> freeze failure recovery -> replace with square or drop -> restore cleanly.
    for (id replacement in @[NSNull.null, square]) {
        [pHero showMotion:tall];
        checkBase();
        PageClip *clip = [pHero valueForKey:@"clip"];
        [clip playInFixture];
        checkTallMotion();
        if (replacement == NSNull.null) checkLiveCoverLayout(p, pHero, fullCover, adaptive, YES);
        CGRect rest = pHero.frame;
        pHero.frame = CGRectMake(0, -40, 390, 560);
        HARNESS_CHECK(CGRectGetMaxY([pHero sgr_coverArea]) == pName.frame.origin.y + 40);
        pHero.frame = rest;
        if (fullCover) {
            Page pg = {.page = p.page, .hero = pHero};
            HARNESS_AWAIT(fieldIsRed(pg));
        }
        [clip pauseInFixture];
        checkTallMotion();
        AVPlayer *player = [clip valueForKey:@"player"];
        AVPlayerItemVideoOutput *output = [clip valueForKey:@"output"];
        HARNESS_AWAIT([output hasNewPixelBufferForItemTime:player.currentItem.currentTime]);
        [clip leaveFixture];
        HARNESS_CHECK(clip.layer.contents);
        checkTallMotion();
        checkDissolve(pHero, pName, p.firstRow);

        // Offscreen freeze failure keeps page layout stable while falling back hero surface, then recovers.
        [clip playInFixture];
        Method copy = class_getInstanceMethod(AVPlayerItemVideoOutput.class, @selector(copyPixelBufferForItemTime:itemTimeForDisplay:));
        IMP failed = imp_implementationWithBlock(^CVPixelBufferRef(id out, CMTime time, CMTime *pts) { return NULL; });
        IMP real = method_setImplementation(copy, failed);
        [clip leaveFixture];
        method_setImplementation(copy, real);
        imp_removeBlock(failed);
        HARNESS_CHECK(!clip.layer.contents && clip.layer.opacity == 0);
        layoutAlbumFixture(p); layoutAlbumFixture(p);
        HARNESS_CHECK(fabs(p.header.bounds.size.height - tallFullH) <= 0.5 && fabs(p.firstRow.frame.origin.y - (tallFullH + 30)) <= 0.5);
        HARNESS_CHECK(fabs(pHero.restHeight - baseHero) <= 0.5);
        [clip playInFixture];
        checkTallMotion();

        if (replacement == NSNull.null) {
            [pHero sgr_dropMotion];
            checkBase();
        } else {
            [pHero showMotion:replacement];
            [(PageClip *)[pHero valueForKey:@"clip"] playInFixture];
            checkSquareMotion();
            [pHero sgr_dropMotion];
            checkBase();
        }
    }

    // 3. Imported 9:16 motion must not push tracks below the fold.
    [pHero showMotion:portrait];
    checkBase();
    PageClip *portraitClip = [pHero valueForKey:@"clip"];
    [portraitClip playInFixture];
    layoutAlbumFixture(p); layoutAlbumFixture(p);
    HARNESS_CHECK(pName.frame.origin.y == 390 && pPlay.frame.origin.y > CGRectGetMaxY(pName.frame));
    HARNESS_CHECK(CGRectGetMaxY(pPlay.frame) < p.header.bounds.size.height);
    HARNESS_CHECK(fabs(p.header.bounds.size.height - tallFullH) <= 0.5 && fabs(p.firstRow.frame.origin.y - (tallFullH + 30)) <= 0.5);
    HARNESS_CHECK(CGRectGetMaxY([pHero sgr_coverArea]) == pName.frame.origin.y);
    AVPlayer *pPlayer = [portraitClip valueForKey:@"player"];
    AVPlayerItemVideoOutput *pOutput = [portraitClip valueForKey:@"output"];
    HARNESS_AWAIT([pOutput hasNewPixelBufferForItemTime:pPlayer.currentItem.currentTime]);
    [portraitClip leaveFixture];
    HARNESS_CHECK(portraitClip.layer.contents);
    layoutAlbumFixture(p); layoutAlbumFixture(p);
    checkDissolve(pHero, pName, p.firstRow);
    [pHero sgr_dropMotion];
    checkBase();

    // 4. Imported 16:9 landscape animation: keeps 219pt full-frame height without horizontal crop,
    // stays at native 474/504 when native header already clears it, and recovers on drop/reuse.
    void (^checkLandscapeMotion)(void) = ^{
        layoutAlbumFixture(p); layoutAlbumFixture(p);
        HARNESS_CHECK(fabs(p.header.bounds.size.height - 474) <= 0.5 && fabs(p.firstRow.frame.origin.y - 504) <= 0.5);
        HARNESS_CHECK(pHero.restHeight == 219);
        HARNESS_CHECK(pName.frame.origin.y >= 227 && pPlay.frame.origin.y > CGRectGetMaxY(pName.frame));
        HARNESS_CHECK(CGRectGetMaxY(pPlay.frame) < p.header.bounds.size.height);
        HARNESS_CHECK(CGRectGetMaxY([pHero sgr_coverArea]) == 219);
    };
    [pHero showMotion:landscape];
    checkBase();
    PageClip *landClip = [pHero valueForKey:@"clip"];
    [landClip playInFixture];
    checkLandscapeMotion();
    CGRect landRest = pHero.frame;
    pHero.frame = CGRectMake(0, -40, 390, 259);
    HARNESS_CHECK(CGRectGetMaxY([pHero sgr_coverArea]) == 259);
    pHero.frame = landRest;
    AVPlayer *lPlayer = [landClip valueForKey:@"player"];
    AVPlayerItemVideoOutput *lOutput = [landClip valueForKey:@"output"];
    HARNESS_AWAIT([lOutput hasNewPixelBufferForItemTime:lPlayer.currentItem.currentTime]);
    [landClip leaveFixture];
    HARNESS_CHECK(landClip.layer.contents);
    checkLandscapeMotion();
    checkLandscapeEdgesVisible(pHero, 219, fullCover ? @"16:9 landscape motion full" : @"16:9 landscape motion from card");
    [pHero sgr_dropMotion];
    checkBase();

    // 5. Tall 3:4 -> 16:9 landscape replacement and album reuse drop prior motion without accumulating offsets.
    [pHero showMotion:tall];
    [(PageClip *)[pHero valueForKey:@"clip"] playInFixture];
    checkTallMotion();
    [pHero showMotion:landscape];
    [(PageClip *)[pHero valueForKey:@"clip"] playInFixture];
    checkLandscapeMotion();
    [pHero playMotionForArtist:@"Reused Artist" album:@"Reused Album"];
    checkBase();

    // 6. Short regular-width iPad header (303pt available < 312pt beside cover) stays stacked without oscillating.
    AlbumPageFixture shortPad = makeAlbumPageFixture(bottomBandedStaticCover());
    shortPad.artHeight.constant = 152;
    shortPad.page.frame = CGRectMake(0, 0, 820, 1000);
    shortPad.header.regularPad = YES;
    setAlbumLaunchFlag(SGRKeyCoverBeside, YES, NO);
    layoutAlbumFixture(shortPad); layoutAlbumFixture(shortPad);
    SGRHeaderInfo *shortInfo = nil;
    SGRStretchHero *shortHero = nil;
    findHeaderOverlays(shortPad.header, &shortInfo, &shortHero);
    UIView *shortName = [shortInfo valueForKey:@"title"];
    CGFloat shortContentH = [shortInfo stackedContentHeightForWidth:820];
    CGFloat shortSquareH = 764 + shortContentH + SGRHeaderInfoBottom;
    CGFloat shortTallH = 820 + shortContentH + SGRHeaderInfoBottom;
    for (int i = 0; i < 6; i++) {
        layoutAlbumFixture(shortPad);
        HARNESS_CHECK(CGRectIsEmpty([[shortHero valueForKey:@"besideFrame"] CGRectValue]));
        if (fullCover) {
            HARNESS_CHECK(shortHero.restHeight == 820 && shortName.frame.origin.y == 764);
            HARNESS_CHECK(fabs(shortPad.header.bounds.size.height - shortSquareH) <= 0.5 &&
                          fabs(shortPad.firstRow.frame.origin.y - (shortSquareH + 30)) <= 0.5);
        } else {
            HARNESS_CHECK(fabs(shortPad.header.bounds.size.height - 378) <= 0.5 &&
                          fabs(shortPad.firstRow.frame.origin.y - 408) <= 0.5);
        }
    }
    [shortHero showMotion:tall];
    [(PageClip *)[shortHero valueForKey:@"clip"] playInFixture];
    layoutAlbumFixture(shortPad); layoutAlbumFixture(shortPad);
    for (int i = 0; i < 6; i++) {
        layoutAlbumFixture(shortPad);
        HARNESS_CHECK(CGRectIsEmpty([[shortHero valueForKey:@"besideFrame"] CGRectValue]));
        HARNESS_CHECK(shortHero.restHeight > 820 && shortName.frame.origin.y == 820);
        HARNESS_CHECK(fabs(shortPad.header.bounds.size.height - shortTallH) <= 0.5 &&
                      fabs(shortPad.firstRow.frame.origin.y - (shortTallH + 30)) <= 0.5);
    }
    // Resizing from expanded phone width to short regular width measures 378pt without feedback and stays stable.
    shortPad.header.regularPad = NO;
    shortPad.page.frame = CGRectMake(0, 0, 390, 844);
    layoutAlbumFixture(shortPad); layoutAlbumFixture(shortPad);
    shortPad.page.frame = CGRectMake(0, 0, 820, 1000);
    shortPad.header.regularPad = YES;
    layoutAlbumFixture(shortPad); layoutAlbumFixture(shortPad);
    for (int i = 0; i < 4; i++) {
        layoutAlbumFixture(shortPad);
        HARNESS_CHECK(CGRectIsEmpty([[shortHero valueForKey:@"besideFrame"] CGRectValue]));
        HARNESS_CHECK(fabs(shortPad.header.bounds.size.height - shortTallH) <= 0.5 &&
                      fabs(shortPad.firstRow.frame.origin.y - (shortTallH + 30)) <= 0.5);
    }
    // Same-header native content growth (+18pt -> 396pt, 321pt available >= 312pt beside cover) clears the active
    // request and enters Cover Beside; shrinking back (-18pt -> 378pt, 303pt < 312pt) re-expands without oscillating.
    shortPad.groupHeight.constant = 84;
    layoutAlbumFixture(shortPad); layoutAlbumFixture(shortPad);
    for (int i = 0; i < 4; i++) {
        layoutAlbumFixture(shortPad);
        HARNESS_CHECK(!CGRectIsEmpty([[shortHero valueForKey:@"besideFrame"] CGRectValue]));
        HARNESS_CHECK(fabs(shortPad.header.bounds.size.height - 396) <= 0.5 &&
                      fabs(shortPad.firstRow.frame.origin.y - 426) <= 0.5);
    }
    shortPad.groupHeight.constant = 66;
    layoutAlbumFixture(shortPad); layoutAlbumFixture(shortPad);
    for (int i = 0; i < 4; i++) {
        layoutAlbumFixture(shortPad);
        HARNESS_CHECK(CGRectIsEmpty([[shortHero valueForKey:@"besideFrame"] CGRectValue]));
        HARNESS_CHECK(fabs(shortPad.header.bounds.size.height - shortTallH) <= 0.5 &&
                      fabs(shortPad.firstRow.frame.origin.y - (shortTallH + 30)) <= 0.5);
    }
    [shortHero sgr_dropMotion];
    layoutAlbumFixture(shortPad); layoutAlbumFixture(shortPad);
    if (fullCover) {
        HARNESS_CHECK(CGRectIsEmpty([[shortHero valueForKey:@"besideFrame"] CGRectValue]));
        HARNESS_CHECK(shortHero.restHeight == 820 && fabs(shortPad.header.bounds.size.height - shortSquareH) <= 0.5 &&
                      fabs(shortPad.firstRow.frame.origin.y - (shortSquareH + 30)) <= 0.5);
        // Same-header growth while static full-bleed request is active also restores to Cover Beside and back cleanly.
        shortPad.groupHeight.constant = 84;
        layoutAlbumFixture(shortPad); layoutAlbumFixture(shortPad);
        HARNESS_CHECK(!CGRectIsEmpty([[shortHero valueForKey:@"besideFrame"] CGRectValue]));
        HARNESS_CHECK(fabs(shortPad.header.bounds.size.height - 396) <= 0.5 &&
                      fabs(shortPad.firstRow.frame.origin.y - 426) <= 0.5);
        shortPad.groupHeight.constant = 66;
        layoutAlbumFixture(shortPad); layoutAlbumFixture(shortPad);
        HARNESS_CHECK(CGRectIsEmpty([[shortHero valueForKey:@"besideFrame"] CGRectValue]));
        HARNESS_CHECK(shortHero.restHeight == 820 && fabs(shortPad.header.bounds.size.height - shortSquareH) <= 0.5 &&
                      fabs(shortPad.firstRow.frame.origin.y - (shortSquareH + 30)) <= 0.5);
    } else {
        HARNESS_CHECK(CGRectIsEmpty([[shortHero valueForKey:@"besideFrame"] CGRectValue]));
        HARNESS_CHECK(fabs(shortPad.header.bounds.size.height - 378) <= 0.5 &&
                      fabs(shortPad.firstRow.frame.origin.y - 408) <= 0.5);
    }

    // 7. Ordinary Cover Beside on regular iPad clears height request and does not drift across repeated toggles.
    AlbumPageFixture pad = makeAlbumPageFixture(bottomBandedStaticCover());
    layoutAlbumFixture(pad); layoutAlbumFixture(pad);
    SGRHeaderInfo *padInfo = nil;
    SGRStretchHero *padHero = nil;
    findHeaderOverlays(pad.header, &padInfo, &padHero);
    UIView *padName = [padInfo valueForKey:@"title"];
    CGFloat padBaseHero = padHero.restHeight;
    [padHero showMotion:tall];
    [(PageClip *)[padHero valueForKey:@"clip"] playInFixture];
    pad.page.frame = CGRectMake(0, 0, 820, 1000);
    pad.header.regularPad = YES;
    layoutAlbumFixture(pad); layoutAlbumFixture(pad);
    HARNESS_CHECK(!CGRectIsEmpty([[padHero valueForKey:@"besideFrame"] CGRectValue]));
    HARNESS_CHECK(fabs(pad.header.bounds.size.height - 474) <= 0.5 && fabs(pad.firstRow.frame.origin.y - 504) <= 0.5);
    pad.header.regularPad = NO;
    pad.page.frame = CGRectMake(0, 0, 390, 844);
    layoutAlbumFixture(pad); layoutAlbumFixture(pad);
    HARNESS_CHECK(padName.frame.origin.y == 390 && padHero.restHeight > 390);
    [padHero sgr_dropMotion];
    layoutAlbumFixture(pad); layoutAlbumFixture(pad);
    if (fullCover) HARNESS_CHECK(padHero.restHeight == 390 && padName.frame.origin.y == squareNameY);
    else HARNESS_CHECK(fabs(pad.header.bounds.size.height - 474) <= 0.5 && fabs(padHero.restHeight - padBaseHero) <= 0.5);
    HARNESS_CHECK(fabs(pad.firstRow.frame.origin.y - (pad.header.bounds.size.height + 30)) <= 0.5);

    // Same-width CoverBeside toggle on a two-line wrapped title never drifts static hero height.
    UILabel *drawnTitle = (UILabel *)padName;
    CGFloat glyphWidth = [@"W" sizeWithAttributes:@{NSFontAttributeName:drawnTitle.font}].width;
    pad.title.text = [@"" stringByPaddingToLength:(NSUInteger)floor(815 / glyphWidth) withString:@"W" startingAtIndex:0];
    pad.header.regularPad = YES;
    setAlbumLaunchFlag(SGRKeyCoverBeside, NO, NO);
    pad.page.frame = CGRectMake(0, 0, 820, 1000);
    layoutAlbumFixture(pad); layoutAlbumFixture(pad);
    CGFloat singleLine = [drawnTitle sizeThatFits:CGSizeMake(820, CGFLOAT_MAX)].height;
    CGFloat wrapped = [drawnTitle sizeThatFits:CGSizeMake(780, CGFLOAT_MAX)].height;
    HARNESS_CHECK(singleLine <= ceil(drawnTitle.font.lineHeight) && wrapped > singleLine && drawnTitle.bounds.size.height == ceil(wrapped));
    CGFloat stackedHero = padHero.restHeight;
    HARNESS_CHECK(CGRectIsEmpty([[padHero valueForKey:@"besideFrame"] CGRectValue]) && pad.header.bounds.size.width == 820);
    setAlbumLaunchFlag(SGRKeyCoverBeside, YES, NO);
    layoutAlbumFixture(pad); layoutAlbumFixture(pad);
    HARNESS_CHECK(!CGRectIsEmpty([[padHero valueForKey:@"besideFrame"] CGRectValue]));
    setAlbumLaunchFlag(SGRKeyCoverBeside, NO, NO);
    layoutAlbumFixture(pad); layoutAlbumFixture(pad);
    HARNESS_CHECK(CGRectIsEmpty([[padHero valueForKey:@"besideFrame"] CGRectValue]) && pad.header.bounds.size.width == 820);
    if (padHero.restHeight != stackedHero)
        HARNESS_FAIL(@"same-width CoverBeside toggle raised two-line static hero from %.0f to %.0f", stackedHero, padHero.restHeight);
    if (fullCover) checkTallStill(nil);
    printf("[harness] PASS %s full-bleed album layout, bottom detail, motion transitions, reuse and preservation\n",
           fullCover ? (adaptive ? "full-screen adaptive" : "full-screen") : "card-mode");
}

@interface NotchedWindow : UIWindow
@end
@implementation NotchedWindow
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsMake(48, 0, 34, 0); }
@end

#import "countdown-check.h"

@interface TallPageHost : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation TallPageHost
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    UIWindow *window = [[NotchedWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    window.frame = CGRectMake(0, 0, 390, 844);
    window.rootViewController = [UIViewController new];
    self.window = window;
    [window makeKeyAndVisible];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"template-pages"]) {
        checkTemplatePages(window);
        HarnessWhen(@"foreground disc", ^BOOL {
            return scene.activationState == UISceneActivationStateForegroundActive;
        }, ^{
            checkDisc(window, ^{ exit(0); });
        });
        return;
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"countdown"]) {
        HarnessWhen(@"foreground album", ^BOOL {
            return scene.activationState == UISceneActivationStateForegroundActive &&
                   UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
        }, ^{
            checkCountdown(window);
            exit(0);
        });
        return;
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"edges"]) {
        // Not on the main queue, which the palettes it waits for come back on.
        [NSRunLoop.mainRunLoop performBlock:^{
            checkEdges(window);
            exit(0);
        }];
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        checkTallPage(window, NO);
    });
}
@end
