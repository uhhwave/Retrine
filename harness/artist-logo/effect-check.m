// The effects on an artist's logo (Redesigned/Artist/ArtistLogoEffect.m and ArtistLogoEffectHost.m) over the real header
// (Kit/SGRHeaderInfo.m), drawn by Metal in a Mac Catalyst window and read back from the drawables themselves.
//
//     check   Off makes nothing; every effect draws the logo's shape and only that, unlike the plain logo and unlike the
//             others; the latest follow the tilt; an album's header hosts them too; the clock and the tilt run only while
//             they may, and nothing is drawn once they may not
//     plain   a device with no Metal: the plain logo stays and no error is thrown
//     sheet   writes every effect as it rests, lit from either side, on a logo of its own colors and on a light page to
//             $EFFECT_PNG/effects.png
//
// The device's motion, the app's state, Reduce Motion and Low Power Mode are the check's own (effect-check.sh renames
// or replaces what answers them). Exits nonzero on the first failure (../harness-fail.h).
#import <CoreMotion/CoreMotion.h>
#import <Metal/Metal.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import "../album/motion-player-double.h"
#import "../harness-fail.h"
#import "../harness-wait.h"
#import "../shared/plain-check-stubs.h"
#import "Core/SGCore.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/Artist/Artist.h"
#import "Redesigned/Artist/ArtistLogoEffect.h"
#import "Redesigned/Kit/SGRHeaderClip.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRTokens.h"

#pragma mark - what the check answers itself

UIColor *SGRAccentColor(void) { return nil; }
void SGAlbumQueueMarkSource(UIView *view) {}
void SGRPlayingBarsVisibilityChanged(void) {}
// Read as the app loads, before a setting could be stored: the hooks go in.
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRedesignAvailable(void) { return YES; }

static BOOL reduceMotion, lowPower, noMetal;
static NSProcessInfoThermalState heat;
static UIApplicationState appState = UIApplicationStateActive;
static NSUInteger devicesMade;
BOOL FixtureReduceMotion(void) { return reduceMotion; }
id<MTLDevice> FixtureSystemDevice(void) {
    devicesMade++;
    return noMetal ? nil : ((id<MTLDevice> (*)(void))dlsym(RTLD_DEFAULT, "MTLCreateSystemDefaultDevice"))();
}

static CMAcceleration gravity = {0, -0.7, -0.7};
@interface FixtureReading : NSObject
@property (nonatomic, readonly) CMAcceleration gravity;
@end
@implementation FixtureReading
- (CMAcceleration)gravity { return gravity; }
@end
static NSUInteger motionStarts, motionStops;
static BOOL motionRunning, motionAvailable = YES;
// CMMotionManager in the sources built here (effect-check.sh).
@implementation CMMotionManager
- (BOOL)isDeviceMotionAvailable { return motionAvailable; }
- (void)setDeviceMotionUpdateInterval:(NSTimeInterval)interval {}
- (void)startDeviceMotionUpdates { motionStarts++; motionRunning = YES; }
- (void)stopDeviceMotionUpdates { motionStops++; motionRunning = NO; }
- (CMDeviceMotion *)deviceMotion { return motionRunning ? (CMDeviceMotion *)[FixtureReading new] : nil; }
@end

static void replace(Class cls, SEL selector, id block) {
    method_setImplementation(class_getInstanceMethod(cls, selector), imp_implementationWithBlock(block));
}

#pragma mark - the frames drawn

static NSUInteger framesDrawn;
static NSData *lastFrame;
static size_t frameWidth, frameHeight;

void SGRProbeLogoFrame(SGRLogoEffectView *view, id<MTLTexture> texture, id<MTLCommandBuffer> buffer) {
    HARNESS_CHECK(NSThread.isMainThread && appState == UIApplicationStateActive);
    framesDrawn++;
    size_t width = texture.width, height = texture.height, row = width * 4;
    id<MTLBuffer> copy = [texture.device newBufferWithLength:row * height options:MTLResourceStorageModeShared];
    id<MTLBlitCommandEncoder> blit = [buffer blitCommandEncoder];
    [blit copyFromTexture:texture sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(width, height, 1)
                 toBuffer:copy destinationOffset:0 destinationBytesPerRow:row destinationBytesPerImage:row * height];
    [blit endEncoding];
    [buffer addCompletedHandler:^(id<MTLCommandBuffer> done) {
        NSData *pixels = [NSData dataWithBytes:copy.contents length:row * height];
        dispatch_async(dispatch_get_main_queue(), ^{
            lastFrame = pixels;
            frameWidth = width;
            frameHeight = height;
        });
    }];
}

#pragma mark - the header

static const CGFloat kScale = 2;
static UIWindow *window;
static UIViewController *artist;   // the page's own controller, inside the window's
static SGRHeaderInfo *info;

static UIImage *wordmark(NSString *word, BOOL colored) {
    CGSize size = CGSizeMake(900, 280);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat new];
    format.scale = 1;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        NSDictionary *look = @{NSFontAttributeName: [UIFont systemFontOfSize:180 weight:UIFontWeightBlack], NSForegroundColorAttributeName: UIColor.whiteColor};
        CGSize text = [word sizeWithAttributes:look];
        [word drawAtPoint:CGPointMake((size.width - text.width) / 2, (size.height - text.height) / 2) withAttributes:look];
        if (!colored) return;
        CGContextSetBlendMode(context.CGContext, kCGBlendModeSourceAtop);
        [[UIColor colorWithRed:0.93 green:0.22 blue:0.16 alpha:1] setFill];
        CGContextFillRect(context.CGContext, CGRectMake(0, 0, size.width / 2, size.height));
        [[UIColor colorWithRed:0.10 green:0.42 blue:0.86 alpha:1] setFill];
        CGContextFillRect(context.CGContext, CGRectMake(size.width / 2, 0, size.width / 2, size.height));
    }];
}

static SGRLogoEffectView *effectIn(UIView *view) {
    if ([view isKindOfClass:SGRLogoEffectView.class]) return (SGRLogoEffectView *)view;
    for (UIView *child in view.subviews) {
        SGRLogoEffectView *found = effectIn(child);
        if (found) return found;
    }
    return nil;
}

static UIView *room(void) { return [info valueForKey:@"logo"]; }
static UIImageView *picture(void) { return [info valueForKey:@"logoPixels"]; }
static CADisplayLink *clockOf(SGRLogoEffectView *view) { return [view valueForKey:@"link"]; }

static void choose(SGRLogoEffect effect) {
    SGSetInt(SGRKeyArtistLogoEffect, effect);
    SGRArtistLogoEffectApply(info);
    [info layoutIfNeeded];
}

// The main queue emptied of what was already on it, twice over for what that puts there.
static void settle(void) {
    for (int i = 0; i < 2; i++) {
        __block BOOL passed = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ passed = YES; });
        HARNESS_AWAIT(passed);
    }
}

static BOOL idle(SGRLogoEffectView *view) {
    return ![[view valueForKey:@"acquiring"] boolValue] && ![[view valueForKey:@"inFlight"] boolValue];
}

// Nothing runs and nothing is drawn, for as long as `kQuiet` of the frames a running clock would have drawn.
static const NSUInteger kQuiet = 12;
static void expectStill(SGRLogoEffectView *view, NSString *when) {
    if (clockOf(view) || motionRunning) HARNESS_FAIL(@"%@: the clock %@ or the tilt %d still runs", when, clockOf(view), motionRunning);
    HARNESS_AWAIT(idle(view));
    settle();
    NSUInteger before = framesDrawn;
    __block NSUInteger ticks = 0;
    NSTimer *beat = [NSTimer scheduledTimerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *timer) { ticks++; }];
    HARNESS_AWAIT(ticks >= kQuiet);
    [beat invalidate];
    if (framesDrawn != before) HARNESS_FAIL(@"%@: %lu frames drawn", when, (unsigned long)(framesDrawn - before));
}

static void expectMoving(SGRLogoEffectView *view, BOOL tilt, NSString *when) {
    HARNESS_AWAIT(clockOf(view) != nil);
    if (motionRunning != tilt) HARNESS_FAIL(@"%@: the tilt runs %d, not %d", when, motionRunning, tilt);
    NSUInteger before = framesDrawn;
    HARNESS_AWAIT(framesDrawn >= before + 3);
    if (motionStarts - motionStops != motionRunning) HARNESS_FAIL(@"%@: the tilt was started %lu times and stopped %lu", when, (unsigned long)motionStarts, (unsigned long)motionStops);
}

static void post(NSNotificationName name) {
    [NSNotificationCenter.defaultCenter postNotificationName:name object:nil];
}

#pragma mark - pixels

// The plain logo as the header draws it, in the effect's frame: BGRA, premultiplied.
static NSData *plainFrame(SGRLogoEffectView *view) {
    NSMutableData *data = [NSMutableData dataWithLength:frameWidth * frameHeight * 4];
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(data.mutableBytes, frameWidth, frameHeight, 8, frameWidth * 4, rgb,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(rgb);
    CGContextTranslateCTM(context, 0, frameHeight);
    CGContextScaleCTM(context, kScale, -kScale);
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGContextClipToRect(context, [view convertRect:room().bounds fromView:room()]);
    UIGraphicsPushContext(context);
    [[picture().image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] drawInRect:[view convertRect:picture().frame fromView:room()]];
    UIGraphicsPopContext();
    CGContextRelease(context);
    return data;
}

static double difference(NSData *a, NSData *b, NSData *shape) {
    const uint8_t *pa = a.bytes, *pb = b.bytes, *ps = shape.bytes;
    double sum = 0, count = 0;
    for (size_t i = 0; i < shape.length; i += 4) {
        if (ps[i + 3] < 250) continue;
        for (int k = 0; k < 4; k++) sum += abs(pa[i + k] - pb[i + k]);
        count += 4;
    }
    return count ? sum / count : 0;
}

static NSData *drawnBy(SGRLogoEffect effect) {
    choose(effect);
    SGRLogoEffectView *view = effectIn(info);
    HARNESS_CHECK(view.effect == effect);
    view.moves = NO;
    HARNESS_AWAIT(view.alpha == 1 && picture().alpha == 0);
    HARNESS_AWAIT(idle(view) && [[view valueForKey:@"plated"] isEqual:[view valueForKey:@"wanted"]]);
    lastFrame = nil;
    [view setNeedsDisplay];
    [view performSelector:@selector(redraw)];
    HARNESS_AWAIT(lastFrame != nil);
    return lastFrame;
}

#pragma mark - the checks

static void checkOff(void) {
    HARNESS_CHECK(SGRArtistLogoEffect() == SGRLogoEffectOff);
    SGRArtistLogoEffectApply(info);
    [info layoutIfNeeded];
    HARNESS_AWAIT(room().alpha == 1);
    settle();
    HARNESS_CHECK(!effectIn(window) && !info.titleImagePlaced && !devicesMade && !motionStarts);
    HARNESS_CHECK(picture().alpha == 1 && room().clipsToBounds && room().subviews.count == 1);
    for (NSNumber *unknown in @[@-1, @(SGRLogoEffectCount), @999]) {
        SGSetInt(SGRKeyArtistLogoEffect, unknown.integerValue);
        HARNESS_CHECK(SGRArtistLogoEffect() == SGRLogoEffectOff);
    }
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyArtistLogoEffect];
    SGPrefsChanged();
    HARNESS_CHECK(SGEnabled(SGRKeyArtistLogoTilt));
    NSLog(@"[harness] PASS off by default: no view, no device, no sensor, the plain logo as it was");
}

static void checkPresets(void) {
    // Picked, the plain logo stays drawn until the effect's first frame is there.
    SGSetInt(SGRKeyArtistLogoEffect, SGRLogoEffectSheen);
    SGRArtistLogoEffectApply(info);
    [info layoutIfNeeded];
    HARNESS_CHECK(effectIn(info) && effectIn(info).alpha == 0 && picture().alpha == 1);
    NSMutableDictionary<NSNumber *, NSData *> *frames = [NSMutableDictionary dictionary];
    for (SGRLogoEffect effect = SGRLogoEffectSheen; effect < SGRLogoEffectCount; effect++) {
        NSData *frame = drawnBy(effect), *plain = plainFrame(effectIn(info));
        HARNESS_CHECK(frame.length == plain.length);
        const uint8_t *drawn = frame.bytes, *shape = plain.bytes;
        size_t ink = 0, inked = 0, stray = 0, halo = 0, border = 0;
        for (size_t y = 0; y < frameHeight; y++) for (size_t x = 0; x < frameWidth; x++) {
            size_t i = (y * frameWidth + x) * 4;
            for (int k = 0; k < 3; k++) HARNESS_CHECK(drawn[i + k] <= drawn[i + 3] + 1);
            if (shape[i + 3] == 255) { ink++; inked += drawn[i + 3] >= 80; }
            else if (!shape[i + 3] && drawn[i + 3]) stray++;
            if (!shape[i + 3] && drawn[i + 3] > 40) halo++;
            if ((!x || !y || x == frameWidth - 1 || y == frameHeight - 1) && drawn[i + 3] > 2) border++;
        }
        HARNESS_CHECK(ink > 4000);
        if (inked < ink * 0.99) HARNESS_FAIL(@"effect %ld: %zu of %zu of the logo drawn", (long)effect, inked, ink);
        if (SGRLogoEffectMargin(effect) > 0 ? halo < 2000 || border : stray > ink / 200)
            HARNESS_FAIL(@"effect %ld: %zu pixels outside the logo, %zu of glow, %zu cut at the edge", (long)effect, stray, halo, border);
        if (difference(frame, plain, plain) < 8) HARNESS_FAIL(@"effect %ld is the plain logo", (long)effect);
        for (NSNumber *other in frames) {
            NSData *seen = frames[other];
            if (seen.length == frame.length && difference(frame, seen, plain) < 6)
                HARNESS_FAIL(@"effects %ld and %@ look the same", (long)effect, other);
        }
        frames[@(effect)] = frame;
        HARNESS_CHECK(room().clipsToBounds == (SGRLogoEffectMargin(effect) == 0));
    }
    HARNESS_CHECK(devicesMade == 1);
    NSLog(@"[harness] PASS %d effects drawn inside the logo, each its own", (int)SGRLogoEffectCount - 1);
}

static void checkLight(void) {
    // Drawn as a theme's ink, on a light page and off it: the picture's color goes and the effect stays readable.
    SGRLogoEffectView *view = [[SGRLogoEffectView alloc] initWithFrame:CGRectMake(0, 0, 300, 94)];
    [window addSubview:view];
    __block BOOL drew = NO;
    view.drawn = ^{ drew = YES; };
    view.shown = YES;
    UIColor *ink = [UIColor colorWithWhite:0.1 alpha:1];
    for (SGRLogoEffect effect = SGRLogoEffectSheen; effect < SGRLogoEffectCount; effect++) {
        view.effect = effect;
        [view showImage:wordmark(@"RETRINE", NO) frame:view.bounds room:view.bounds ink:ink paper:YES];
        HARNESS_AWAIT(drew && idle(view));
        lastFrame = nil;
        [view performSelector:@selector(redraw)];
        HARNESS_AWAIT(lastFrame != nil);
        const uint8_t *drawn = lastFrame.bytes;
        // The mean light of the logo laid over a white page, against the page's own.
        double light = 0, count = 0;
        for (size_t i = 0; i < lastFrame.length; i += 4) {
            if (drawn[i + 3] < 100) continue;
            double under = 255 - drawn[i + 3], c[3];
            for (int k = 0; k < 3; k++) c[k] = pow((drawn[i + k] + under) / 255, 2.2);
            light += 0.0722 * c[0] + 0.7152 * c[1] + 0.2126 * c[2];
            count++;
        }
        double contrast = 1.05 / (light / count + 0.05);
        NSLog(@"[harness] effect %ld on a white page: %.1f to 1", (long)effect, contrast);
        if (contrast < 2.6) HARNESS_FAIL(@"effect %ld on a light page: %.2f to 1", (long)effect, contrast);
    }
    [view removeFromSuperview];
    NSLog(@"[harness] PASS every effect reads on a light page");
}

static void presentOver(UIModalPresentationStyle style) {
    UINavigationController *sheet = [[UINavigationController alloc] initWithRootViewController:[UIViewController new]];
    sheet.modalPresentationStyle = style;
    [artist presentViewController:sheet animated:YES completion:nil];
}

static void checkDrawableRecovery(void) {
    choose(SGRLogoEffectOff);
    reduceMotion = YES;
    Method next = class_getInstanceMethod(CAMetalLayer.class, @selector(nextDrawable));
    IMP unavailable = imp_implementationWithBlock(^id(CAMetalLayer *layer) { return nil; });
    IMP original = method_setImplementation(next, unavailable);
    choose(SGRLogoEffectChrome);
    SGRLogoEffectView *view = effectIn(info);
    HARNESS_AWAIT([[view valueForKey:@"failures"] unsignedIntegerValue] && idle(view));
    method_setImplementation(next, original);
    imp_removeBlock(unavailable);
    HARNESS_CHECK(view.alpha == 0 && picture().alpha == 1);
    choose(SGRLogoEffectGlass);
    HARNESS_AWAIT(view.alpha == 1 && picture().alpha == 0);
    expectStill(view, @"a new pick after unavailable drawables");
    reduceMotion = NO;
}

static void checkFirstFrame(void) {
    choose(SGRLogoEffectOff);
    UIView *scroll = info.superview.superview;
    [scroll removeFromSuperview];
    lowPower = YES;
    choose(SGRLogoEffectNeon);
    SGRLogoEffectView *view = effectIn(info);
    NSUInteger before = framesDrawn;
    [artist.view addSubview:scroll];
    HARNESS_AWAIT(view.alpha == 1 && picture().alpha == 0);
    expectStill(view, @"opening in Low Power Mode");
    HARNESS_CHECK(framesDrawn == before + 1);
    lowPower = NO;
    choose(SGRLogoEffectOff);

    UIViewController *overlay = [UIViewController new];
    overlay.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [window.rootViewController presentViewController:overlay animated:NO completion:nil];
    HARNESS_AWAIT(artist.presentedViewController == overlay && overlay.view.window);
    overlay.view.hidden = YES;
    heat = NSProcessInfoThermalStateSerious;
    before = framesDrawn;
    choose(SGRLogoEffectHolographic);
    view = effectIn(info);
    HARNESS_AWAIT(view.alpha == 1 && picture().alpha == 0);
    expectStill(view, @"a live pick while hot under a hidden presentation");
    HARNESS_CHECK(framesDrawn == before + 1);
    heat = NSProcessInfoThermalStateNominal;
    post(NSProcessInfoThermalStateDidChangeNotification);
    expectMoving(view, YES, @"cooled down");
    overlay.view.hidden = NO;
    HARNESS_AWAIT(!clockOf(view));
    expectStill(view, @"the presentation visible again");
    [overlay dismissViewControllerAnimated:NO completion:nil];
    expectMoving(view, YES, @"presentation dismissed");
    choose(SGRLogoEffectOff);
}

static void checkNestedPresentation(void) {
    SGRLogoEffectView *view = effectIn(info);
    UINavigationController *sheet = [[UINavigationController alloc] initWithRootViewController:[UIViewController new]];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    [artist presentViewController:sheet animated:NO completion:nil];
    HARNESS_AWAIT(sheet.view.window && !clockOf(view));
    UIViewController *alert = [UIViewController new];
    alert.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [sheet.topViewController presentViewController:alert animated:NO completion:nil];
    HARNESS_AWAIT(sheet.presentedViewController == alert && alert.view.window);
    settle();
    alert.view.frame = CGRectMake(0, 0, 40, 40);
    CGRect box = [alert.view.window convertRect:SGRVisibleRectInWindow(alert.view) toWindow:window];
    HARNESS_CHECK(!CGRectIsEmpty(box) && !CGRectIntersectsRect(box, SGRVisibleRectInWindow(room())));
    alert.view.hidden = YES;
    expectStill(view, @"sheet with hidden alert");
    alert.view.hidden = NO;
    expectStill(view, @"sheet with non-overlapping alert");
    [alert dismissViewControllerAnimated:NO completion:nil];
    HARNESS_AWAIT(!sheet.presentedViewController);
    expectStill(view, @"sheet after alert dismissal");
    [sheet dismissViewControllerAnimated:NO completion:nil];
    expectMoving(view, YES, @"sheet dismissed");
}

static void checkClock(void) {
    choose(SGRLogoEffectChrome);
    SGRLogoEffectView *view = effectIn(info);
    view.moves = YES;
    expectMoving(view, YES, @"chrome under the tilt");

    // Held as it is, the light settles and nothing more is drawn; turned, it moves again.
    HARNESS_AWAIT(hypot([[view valueForKey:@"pose"] CGPointValue].x, [[view valueForKey:@"pose"] CGPointValue].y) < 0.02);
    CGPoint level = [[view valueForKey:@"pose"] CGPointValue];
    gravity = (CMAcceleration){0.3, -0.65, -0.69};
    HARNESS_AWAIT([[view valueForKey:@"pose"] CGPointValue].x > level.x + 0.3);
    gravity = (CMAcceleration){0, -0.7, -0.7};

    // The tilt off, or none on the device: chrome holds still, a drifting effect goes on by itself.
    SGSetEnabled(SGRKeyArtistLogoTilt, NO);
    choose(SGRLogoEffectChrome);
    expectStill(view, @"chrome with the tilt off");
    choose(SGRLogoEffectSheen);
    expectMoving(view, NO, @"sheen with the tilt off");
    SGSetEnabled(SGRKeyArtistLogoTilt, YES);
    choose(SGRLogoEffectSheen);
    expectMoving(view, YES, @"sheen with the tilt back on");
    motionAvailable = NO;
    choose(SGRLogoEffectChrome);
    expectStill(view, @"chrome with no sensor");
    motionAvailable = YES;
    choose(SGRLogoEffectSheen);
    expectMoving(view, YES, @"the sensor back");

    dispatch_block_t dismiss = ^{ [artist dismissViewControllerAnimated:YES completion:nil]; };
    NSArray<NSArray *> *holds = @[
        @[@"the app resigning", ^{ appState = UIApplicationStateInactive; post(UIApplicationWillResignActiveNotification); },
          ^{ appState = UIApplicationStateActive; post(UIApplicationDidBecomeActiveNotification); }],
        @[@"the background", ^{ appState = UIApplicationStateBackground; post(UIApplicationDidEnterBackgroundNotification); },
          ^{ appState = UIApplicationStateActive; post(UIApplicationDidBecomeActiveNotification); }],
        @[@"Reduce Motion", ^{ reduceMotion = YES; post(UIAccessibilityReduceMotionStatusDidChangeNotification); },
          ^{ reduceMotion = NO; post(UIAccessibilityReduceMotionStatusDidChangeNotification); }],
        @[@"Low Power Mode", ^{ lowPower = YES; post(NSProcessInfoPowerStateDidChangeNotification); },
          ^{ lowPower = NO; post(NSProcessInfoPowerStateDidChangeNotification); }],
        @[@"Retrine's own reduced motion", ^{ SGSetInt(SGRKeyMotionMode, SGRMotionReduced); }, ^{ SGSetInt(SGRKeyMotionMode, SGRMotionStandard); }],
        @[@"the title collapsed", ^{ room().alpha = 0; }, ^{ room().alpha = 1; }],
        @[@"the header hidden", ^{ info.superview.hidden = YES; }, ^{ info.superview.hidden = NO; }],
        @[@"scrolled away", ^{ ((UIScrollView *)info.superview.superview).contentOffset = CGPointMake(0, 900); },
          ^{ ((UIScrollView *)info.superview.superview).contentOffset = CGPointZero; }],
        @[@"another page over it", ^{ SGRHeaderPageDidAppear(artist, NO); }, ^{ SGRHeaderPageDidAppear(artist, YES); }],
        @[@"settled player", ^{
            UIView *player = [[UIView alloc] initWithFrame:window.bounds];
            [window addSubview:player];
            harnessSettledPlayerField = player;
            post(SGRPlayerVisibilityDidChangeNotification);
        }, ^{
            [harnessSettledPlayerField removeFromSuperview];
            post(SGRPlayerVisibilityDidChangeNotification);
        }],
        @[@"a page sheet over it", ^{ presentOver(UIModalPresentationPageSheet); }, dismiss],
        @[@"a screen over it", ^{ presentOver(UIModalPresentationOverFullScreen); }, dismiss],
        @[@"out of the window", ^{ [info.superview.superview removeFromSuperview]; }, ^{ }],
    ];
    UIView *scroll = info.superview.superview;
    for (NSArray *hold in holds) {
        void (^begin)(void) = hold[1], (^end)(void) = hold[2];
        NSLog(@"[harness] held by %@", hold[0]);
        begin();
        HARNESS_AWAIT(!clockOf(view));
        expectStill(view, hold[0]);
        HARNESS_CHECK(view.alpha == 1);   // the frame it had stays
        end();
        if (!scroll.superview) [artist.view addSubview:scroll];
        expectMoving(view, YES, [NSString stringWithFormat:@"back from %@", hold[0]]);
    }

    // Held from the start: one still frame.
    reduceMotion = YES;
    post(UIAccessibilityReduceMotionStatusDidChangeNotification);
    HARNESS_AWAIT(!clockOf(view));
    NSUInteger before = framesDrawn;
    choose(SGRLogoEffectRainbow);
    HARNESS_AWAIT(framesDrawn > before);
    expectStill(view, @"a new effect under Reduce Motion");
    reduceMotion = NO;
    post(UIAccessibilityReduceMotionStatusDidChangeNotification);
    expectMoving(view, YES, @"Reduce Motion off");
    NSLog(@"[harness] PASS the clock and the tilt stop for every hold and come back");
}

static void checkBar(void) {
    // Without the title in the bar the logo does not fade as the page scrolls: the bar's cut takes it from the top down.
    SGSetEnabled(SGRKeyPageTitleWhenScrolled, NO);
    SGRLogoEffectView *view = effectIn(info);
    UIScrollView *scroll = (UIScrollView *)info.superview.superview;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 60, 402, 20)];
    [artist.view addSubview:title];
    info.compactTitle = title;
    [info clipUnderTopBarFollowing:scroll onPage:artist.view hero:nil];
    CGFloat bar = CGRectGetMaxY([title convertRect:title.bounds toView:nil]), foot = CGRectGetMaxY([room() convertRect:room().bounds toView:nil]);
    expectMoving(view, YES, @"under the bar at rest");
    scroll.contentOffset = CGPointMake(0, foot - bar - 40);
    HARNESS_CHECK(info.layer.mask && room().alpha == 1);
    expectMoving(view, YES, @"cut in part");
    scroll.contentOffset = CGPointMake(0, foot - bar + 1);
    HARNESS_CHECK(room().alpha == 1 && SGRViewInViewport(room(), CGRectNull));
    expectStill(view, @"cut away whole");
    scroll.contentOffset = CGPointMake(0, foot - bar - 10);
    HARNESS_CHECK(view.alpha == 1);
    expectMoving(view, YES, @"its foot back under the bar");
    scroll.contentOffset = CGPointZero;
    [info clipUnderTopBarFollowing:nil onPage:artist.view hero:nil];
    info.compactTitle = nil;
    [title removeFromSuperview];
    SGSetEnabled(SGRKeyPageTitleWhenScrolled, YES);
    HARNESS_CHECK(!info.layer.mask);
    NSLog(@"[harness] PASS cut away whole by the bar it stops, in part it runs");
}

static void checkPicture(void) {
    SGRLogoEffectView *view = effectIn(info);
    HARNESS_CHECK(view.alpha == 1);
    // Another artist's logo: plain in the same pass, the effect once its own frame is there.
    [info showTitleImage:wordmark(@"ANOTHER", NO)];
    HARNESS_CHECK(picture().alpha == 1 && view.alpha == 0);
    HARNESS_AWAIT(picture().alpha == 0 && view.alpha == 1);
    // Back to the name: nothing of the effect stays running.
    [info showTitleImage:nil];
    HARNESS_AWAIT(room().hidden && !clockOf(view) && !motionRunning);
    [info showTitleImage:wordmark(@"RETRINE", NO)];
    HARNESS_AWAIT(!room().hidden && view.alpha == 1 && clockOf(view));
    NSLog(@"[harness] PASS a new logo and the name never leave the title blank or the clock running");
}

static void checkTakenAway(void) {
    // Off again, in place: the logo as it was, the view and its clock gone.
    __weak SGRLogoEffectView *weakView;
    @autoreleasepool {
        weakView = effectIn(info);
        HARNESS_CHECK(weakView && clockOf(weakView));
        choose(SGRLogoEffectOff);
    }
    HARNESS_CHECK(!effectIn(window) && picture().alpha == 1 && room().clipsToBounds && !info.titleImagePlaced && !motionRunning);
    HARNESS_AWAIT(!weakView);
    NSLog(@"[harness] PASS picked off, the plain logo is back at once and the effect is gone");
}

static NSData *drawnAt(SGRLogoEffectView *view, CGPoint pose) {
    [view setValue:[NSValue valueWithCGPoint:pose] forKey:@"pose"];
    lastFrame = nil;
    [view performSelector:@selector(redraw)];
    HARNESS_AWAIT(lastFrame != nil && idle(view));
    return lastFrame;
}

static void checkTilt(void) {
    // Each of the latest effects follows the light: lit from either side, the logo reads differently.
    HARNESS_CHECK(SGRLogoEffectNames().count == SGRLogoEffectCount);
    SGRLogoEffectView *view = [[SGRLogoEffectView alloc] initWithFrame:CGRectMake(0, 0, 300, 94)];
    [window addSubview:view];
    __block BOOL drew = NO;
    view.drawn = ^{ drew = YES; };
    view.shown = YES;
    for (SGRLogoEffect effect = SGRLogoEffectLiquidGlass; effect < SGRLogoEffectCount; effect++) {
        for (NSNumber *paper in @[@NO, @YES]) {
            drew = NO;
            view.effect = effect;
            [view showImage:wordmark(@"RETRINE", !paper.boolValue) frame:view.bounds room:view.bounds
                        ink:paper.boolValue ? [UIColor colorWithWhite:0.1 alpha:1] : nil paper:paper.boolValue];
            HARNESS_AWAIT(drew && idle(view));
            NSData *left = drawnAt(view, CGPointMake(-0.8, -0.3)), *right = drawnAt(view, CGPointMake(0.7, 0.5));
            const uint8_t *a = left.bytes, *b = right.bytes;
            double sum = 0, count = 0;
            for (size_t i = 0; i < left.length; i += 4) {
                if (a[i + 3] < 100) continue;
                for (int k = 0; k < 3; k++) sum += abs(a[i + k] - b[i + k]);
                count += 3;
            }
            double moved = count ? sum / count : 0;
            NSLog(@"[harness] effect %ld %@ turned with the tilt by %.1f", (long)effect, paper.boolValue ? @"on a light page" : @"on a dark page", moved);
            if (moved < 4) HARNESS_FAIL(@"effect %ld does not follow the tilt (%.2f)", (long)effect, moved);
        }
    }
    [view removeFromSuperview];
    NSLog(@"[harness] PASS the latest effects follow the tilt on a dark and a light page");
}

static void checkAlbumHost(void) {
    // An album's header hosts the same effect over its own logo, through SGRLogoEffectApply, and lets it go as cleanly.
    SGSetInt(SGRKeyArtistLogoEffect, SGRLogoEffectTitanium);
    HARNESS_CHECK(SGEnabled(SGRKeyAlbumLogoEffect) && SGRAlbumLogoEffect() == SGRLogoEffectTitanium);
    SGSetEnabled(SGRKeyAlbumLogoEffect, NO);
    HARNESS_CHECK(SGRAlbumLogoEffect() == SGRLogoEffectOff);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyAlbumLogoEffect];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyArtistLogoEffect];
    SGPrefsChanged();
    HARNESS_CHECK(SGRAlbumLogoEffect() == SGRLogoEffectOff);

    UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 402, 360)];
    [artist.view addSubview:page];
    SGRHeaderInfo *album = [[SGRHeaderInfo alloc] initWithFrame:page.bounds];
    [page addSubview:album];
    [album showTitle:@"Aurora" creator:@"Retrine" length:@"Album · 2026" about:nil];
    [album showTitleImage:wordmark(@"AURORA", YES)];
    [album layoutIfNeeded];
    UIView *logo = [album valueForKey:@"logo"];
    UIImageView *pixels = [album valueForKey:@"logoPixels"];
    HARNESS_CHECK(logo && pixels.image);
    __weak SGRLogoEffectView *weakView;
    @autoreleasepool {
        SGRLogoEffectView *view = nil;
        for (SGRLogoEffect effect = SGRLogoEffectLiquidGlass; effect < SGRLogoEffectCount; effect++) {
            SGRLogoEffectApply(album, effect);
            [album layoutIfNeeded];
            view = effectIn(album);
            HARNESS_CHECK(view.effect == effect && album.titleImagePlaced);
            HARNESS_AWAIT(view.alpha == 1 && pixels.alpha == 0);
        }
        // A logo motion stopped between two passes takes the hooks with it; the next pass puts them back.
        album.titleImagePlaced = nil;
        album.barCutMoved = nil;
        SGRLogoEffectApply(album, SGRLogoEffectPrism);
        HARNESS_CHECK(album.titleImagePlaced && album.barCutMoved && effectIn(album) == view);
        expectMoving(view, YES, @"the album logo under the tilt");
        page.hidden = YES;
        HARNESS_AWAIT(!clockOf(view));
        expectStill(view, @"the album header hidden");
        page.hidden = NO;
        expectMoving(view, YES, @"the album header back");
        // Another album's logo: plain in the same pass, the effect once its own frame is there.
        [album showTitleImage:wordmark(@"NEXT", NO)];
        HARNESS_CHECK(pixels.alpha == 1 && view.alpha == 0);
        HARNESS_AWAIT(pixels.alpha == 0 && view.alpha == 1);
        weakView = view;
        SGRLogoEffectApply(album, SGRLogoEffectOff);
    }
    HARNESS_CHECK(!effectIn(album) && pixels.alpha == 1 && logo.clipsToBounds && !album.titleImagePlaced && !motionRunning);
    HARNESS_AWAIT(!weakView);
    [page removeFromSuperview];
    NSLog(@"[harness] PASS an album header hosts each latest effect over its own logo and lets it go");
}

static void checkNoMetal(void) {
    choose(SGRLogoEffectChrome);
    HARNESS_AWAIT(devicesMade == 1);
    settle();
    SGRLogoEffectView *view = effectIn(info);
    HARNESS_CHECK(view.alpha == 0 && picture().alpha == 1 && room().clipsToBounds && !framesDrawn && !clockOf(view) && !motionRunning);
    NSLog(@"[harness] PASS without Metal the plain logo stays");
}

#pragma mark - the contact sheet

static UIImage *imageOf(NSData *pixels, size_t width, size_t height) {
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)pixels);
    CGImageRef image = CGImageCreate(width, height, 8, 32, width * 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little,
                                     provider, NULL, NO, kCGRenderingIntentDefault);
    UIImage *result = [UIImage imageWithCGImage:image scale:kScale orientation:UIImageOrientationUp];
    CGImageRelease(image);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(rgb);
    return result;
}

static void writeSheet(NSString *folder) {
    static const CGFloat kCell = 330, kRow = 116, kName = 120;
    NSArray<NSString *> *names = SGRLogoEffectNames();
    typedef struct { CGPoint pose; double time; BOOL colored, paper; } Look;
    const Look looks[] = {{{-0.22, -0.18}, 0, NO, NO}, {{-0.8, -0.3}, 1.3, NO, NO}, {{0.7, 0.5}, 2.9, NO, NO}, {{0.1, 0}, 0.6, YES, NO}, {{-0.1, 0}, 0.6, NO, YES}};
    const int columns = sizeof(looks) / sizeof(looks[0]);
    SGRLogoEffectView *view = [[SGRLogoEffectView alloc] initWithFrame:CGRectZero];
    [window addSubview:view];
    view.shown = YES;
    NSMutableArray<UIImage *> *cells = [NSMutableArray array];
    for (SGRLogoEffect effect = SGRLogoEffectSheen; effect < SGRLogoEffectCount; effect++) for (int c = 0; c < columns; c++) {
        CGFloat margin = SGRLogoEffectMargin(effect);
        view.effect = effect;
        view.frame = CGRectMake(0, 0, 290 + 2 * margin, 90 + 2 * margin);
        CGRect inner = CGRectInset(view.bounds, margin, margin);
        [view showImage:wordmark(c % 2 ? @"Aurora" : @"RETRINE", looks[c].colored) frame:inner room:inner
                    ink:looks[c].paper ? [UIColor colorWithWhite:0.1 alpha:1] : nil paper:looks[c].paper];
        HARNESS_AWAIT([[view valueForKey:@"plated"] isEqual:[view valueForKey:@"wanted"]] && idle(view));
        [view setValue:[NSValue valueWithCGPoint:looks[c].pose] forKey:@"pose"];
        [view setValue:@(looks[c].time) forKey:@"time"];
        lastFrame = nil;
        [view performSelector:@selector(redraw)];
        HARNESS_AWAIT(lastFrame != nil && idle(view));
        [cells addObject:imageOf(lastFrame, frameWidth, frameHeight)];
    }
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat new];
    format.scale = kScale;
    CGSize size = CGSizeMake(kName + kCell * columns, kRow * (SGRLogoEffectCount - 1));
    UIImage *sheet = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithRed:0.10 green:0.11 blue:0.15 alpha:1] setFill];
        [context fillRect:(CGRect){CGPointZero, size}];
        // Glass is seen through: a picture's worth of color behind the third column.
        CGContextSaveGState(context.CGContext);
        CGRect art = CGRectMake(kName + kCell * 2, 0, kCell, size.height);
        CGContextClipToRect(context.CGContext, art);
        for (int i = 0; i < 40; i++) {
            [[UIColor colorWithHue:fmod(i * 0.137, 1) saturation:0.55 brightness:0.45 alpha:1] setFill];
            [context fillRect:CGRectMake(art.origin.x, i * size.height / 40, kCell, size.height / 40)];
        }
        CGContextRestoreGState(context.CGContext);
        [[UIColor colorWithWhite:0.96 alpha:1] setFill];
        [context fillRect:CGRectMake(kName + kCell * 4, 0, kCell, size.height)];
        for (NSUInteger i = 0; i < cells.count; i++) {
            CGSize cell = cells[i].size;
            CGFloat x = kName + kCell * (i % columns), y = kRow * (i / columns);
            [cells[i] drawAtPoint:CGPointMake(x + (kCell - cell.width) / 2, y + (kRow - cell.height) / 2)];
        }
        for (NSUInteger i = 1; i < names.count; i++)
            [names[i] drawAtPoint:CGPointMake(10, kRow * (i - 1) + 48) withAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:13], NSForegroundColorAttributeName: UIColor.whiteColor}];
    }];
    HARNESS_CHECK([UIImagePNGRepresentation(sheet) writeToFile:[folder stringByAppendingPathComponent:@"effects.png"] atomically:YES]);
    NSLog(@"[harness] PASS the sheet written");
}

#pragma mark - the app

static NSString *mode;

@interface EffectScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation EffectScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    window.traitOverrides.displayScale = kScale;
    window.rootViewController = [UIViewController new];
    self.window = window;
    [window makeKeyAndVisible];
    // From a timer, not from the main queue, so waiting inside it lets that queue run.
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) { [self run]; }];
}
- (void)run {
    if ([mode isEqual:@"sheet"]) writeSheet(NSProcessInfo.processInfo.environment[@"EFFECT_PNG"]);
    else {
        UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, 402, 500)];
        scroll.contentSize = CGSizeMake(402, 2000);
        scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 402, 480)];
        [scroll addSubview:page];
        artist = [UIViewController new];
        [window.rootViewController addChildViewController:artist];
        artist.view.frame = window.rootViewController.view.bounds;
        [window.rootViewController.view addSubview:artist.view];
        [artist didMoveToParentViewController:window.rootViewController];
        [artist.view addSubview:scroll];
        info = [[SGRHeaderInfo alloc] initWithFrame:page.bounds];
        info.largeTitle = YES;
        info.artistControls = YES;
        [page addSubview:info];
        [info showTitle:@"Retrine" creator:nil length:@"58,4M monthly listeners" about:nil];
        [info showTitleImage:wordmark(@"RETRINE", NO)];
        [info layoutIfNeeded];
        noMetal = [mode isEqual:@"plain"];
        if (noMetal) checkNoMetal();
        else {
            // A pool each, so nothing one leaves behind keeps the view the last expects gone.
            void (*const checks[])(void) = {checkOff, checkPresets, checkLight, checkTilt, checkDrawableRecovery, checkFirstFrame, checkClock, checkNestedPresentation, checkBar, checkPicture, checkTakenAway, checkAlbumHost};
            for (size_t i = 0; i < sizeof(checks) / sizeof(checks[0]); i++) @autoreleasepool { checks[i](); }
        }
    }
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSBundle.mainBundle.bundleIdentifier];
    printf("PASS artist logo effects, %s\n", mode.UTF8String);
    fflush(NULL);
    exit(0);
}
@end

@interface EffectApp : UIResponder <UIApplicationDelegate>
@end
@implementation EffectApp
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        mode = argc > 1 ? @(argv[1]) : @"check";
        [NSUserDefaults.standardUserDefaults setVolatileDomain:@{} forName:NSArgumentDomain];
        for (NSString *key in NSUserDefaults.standardUserDefaults.dictionaryRepresentation.allKeys)
            if ([key hasPrefix:@"spotifyglass."]) [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
        replace(UIApplication.class, @selector(applicationState), ^NSInteger(id app) { return appState; });
        replace(object_getClass(NSProcessInfo.processInfo), @selector(isLowPowerModeEnabled), ^BOOL(id process) { return lowPower; });
        replace(object_getClass(NSProcessInfo.processInfo), @selector(thermalState), ^NSInteger(id process) { return heat; });
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(EffectApp.class));
    }
}
