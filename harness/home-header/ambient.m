#import "../shared/bars-player.h"
#import "../harness-fail.h"
#import "Redesigned/Kit/SGRMotionBudget.h"

static BOOL reduce, low, visible;
static NSProcessInfoThermalState thermal;
static int readers, starts;
static NSTimer *ticker;
static CFTimeInterval fixtureTime;
static UIImage *picture;
static NSString *pictureTrack = @"a";
static const float bass[] = {0.2f, 0, 0.12f, 0, 0.16f, 0.2f, 0.08f, 0};
static uint64_t published = 1, expectedIndex = 1;
NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"FixtureArtwork";
UIImage *SGRNowPlayingArtwork(NSString **track, NSString **identity) {
    if (track) *track = pictureTrack;
    return picture;
}
BOOL SGRPlayerIsVisible(void) { return visible; }
BOOL SGRPlayerLandscapeCovers(UIWindow *window) { return NO; }
void SGMusicSpectrumAddReader(void) { starts++; HARNESS_CHECK(++readers == 1); }
void SGMusicSpectrumRemoveReader(void) { HARNESS_CHECK(--readers == 0); }
uint64_t SGMusicSpectrumReadings(void) { HARNESS_CHECK(readers); return published; }
BOOL SGMusicSpectrumReading(uint64_t index, float levels[3]) {
    HARNESS_CHECK(readers && index == expectedIndex && index < published);
    expectedIndex++;
    levels[0] = bass[index];
    return YES;
}

@interface FixtureRunLoop : NSObject
@end
@implementation FixtureRunLoop
+ (instancetype)mainRunLoop { return [self new]; }
- (void)addTimer:(NSTimer *)timer forMode:(NSString *)mode {
    HARNESS_CHECK(!ticker.valid);
    ticker = timer;
}
@end

#define NSRunLoop FixtureRunLoop
#define CACurrentMediaTime() fixtureTime
#define UIAccessibilityIsReduceMotionEnabled() reduce
#define SGRMotionHeldForPowerOrHeat() SGRMotionHeldFor(low, thermal)
#import "Redesigned/Home/SGRPageAmbient.m"
#undef NSRunLoop
#undef CACurrentMediaTime
#undef UIAccessibilityIsReduceMotionEnabled
#undef SGRMotionHeldForPowerOrHeat

static int blueAtEdge(UIView *page) {
    [page layoutIfNeeded];
    uint8_t rgba[4] = {};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(rgba, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    HARNESS_CHECK(ctx);
    CGContextScaleCTM(ctx, 2, 2);
    CGContextTranslateCTM(ctx, -4, -220);
    [page.layer renderInContext:ctx];
    CGContextRelease(ctx);
    return rgba[2] - rgba[0];
}

void CheckPageAmbient(UIView *root, void (*waitFor)(NSString *, BOOL (^)(void))) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSArray *keys = @[SGRKeyPageAmbient, SGRKeyPageAmbientSpeed, SGRKeyPageAmbientBeat];
    NSDictionary *saved = [prefs dictionaryWithValuesForKeys:keys];
    for (NSString *key in keys) [prefs removeObjectForKey:key];
    UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    page.traitOverrides.displayScale = 2;
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:page.bounds];
    list.backgroundColor = UIColor.blackColor;
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 180, 390, 80)];
    row.layer.backgroundColor = UIColor.blackColor.CGColor;
    [list addSubview:row];
    [root addSubview:page];
    [page addSubview:list];
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 2;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(16, 16) format:format];
    UIImage *(^cover)(UIColor *) = ^UIImage *(UIColor *color) {
        return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [color setFill];
            [ctx fillRect:CGRectMake(0, 0, 16, 16)];
        }];
    };
    picture = cover(UIColor.blueColor);
    SGRFixturePlayingTrack(@"a");
    SGRLayoutPageAmbient(page, page, list);
    HARNESS_CHECK(page.subviews.count == 1 && page.layer.sublayers.count == 1 && !starts && !ticker && blueAtEdge(page) == 0);
    [prefs setBool:YES forKey:SGRKeyPageAmbient];
    reduce = YES;
    SGRLayoutPageAmbient(page, page, list);
    waitFor(@"static field over opaque Home feed", ^BOOL { return blueAtEdge(page) > 10; });
    HARNESS_CHECK(!starts && !ticker);
    int home = blueAtEdge(page);
    reduce = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    waitFor(@"active cover field", ^BOOL { return ticker.valid; });
    UIView *content = [[UIView alloc] initWithFrame:page.bounds];
    content.layer.backgroundColor = UIColor.blackColor.CGColor;
    [content addSubview:list];
    [page addSubview:content];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 170)];
    header.backgroundColor = UIColor.blackColor;
    [page addSubview:header];
    SGRLayoutPageAmbient(page, page, list);
    row.layer.backgroundColor = UIColor.blackColor.CGColor;
    int library = blueAtEdge(page);
    HARNESS_CHECK(library > 10 && page.subviews.lastObject == header);
    SGRFixturePlayingTrack(@"b");
    HARNESS_CHECK(!ticker.valid && blueAtEdge(page) == 0);
    pictureTrack = @"b";
    picture = cover(UIColor.redColor);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRNowPlayingArtworkDidChangeNotification object:nil];
    waitFor(@"replacement artwork in Library", ^BOOL { return ticker.valid && blueAtEdge(page) < -10; });
    printf("PASS ambient rendered blue - red: Home %d, Library %d, new track %d over opaque rows at (4,220)\n",
           home, library, blueAtEdge(page));
    CALayer *field = page.subviews[1].layer.sublayers.firstObject;
    HARNESS_CHECK(!starts && [field isKindOfClass:SGRFlowLayer.class] && !field.hidden);
    void (^post)(NSString *) = ^(NSString *name) {
        [NSNotificationCenter.defaultCenter postNotificationName:name object:root.window.windowScene];
    };
    CGFloat (^advance)(void) = ^CGFloat {
        CGFloat before = field.affineTransform.b;
        fixtureTime += 1;
        [ticker fire];
        return field.affineTransform.b - before;
    };
    CGFloat normal = advance();
    [prefs setInteger:0 forKey:SGRKeyPageAmbientSpeed];
    post(SGRPageAmbientChanged);
    CGFloat slow = advance();
    [prefs setInteger:2 forKey:SGRKeyPageAmbientSpeed];
    post(SGRPageAmbientChanged);
    HARNESS_CHECK(slow > 0 && slow < normal && advance() > normal);
    [prefs setBool:YES forKey:SGRKeyPageAmbientBeat];
    post(SGRPageAmbientChanged);
    float rest = field.opacity;
    advance();
    HARNESS_CHECK(readers == 1 && field.opacity == rest);
    published = 4;
    advance();
    float transient = field.opacity;
    HARNESS_CHECK(expectedIndex == 4 && transient > rest + 0.04f && transient <= rest + 0.2f);
    published = 5;
    advance();
    float sustained = field.opacity;
    HARNESS_CHECK(sustained > transient);
    advance();
    HARNESS_CHECK(field.opacity < sustained && field.opacity > rest);
    for (int tick = 1; tick < 36; tick++) advance();
    HARNESS_CHECK(field.opacity == rest);
    printf("PASS ambient bass: rest %.3f, transient %.3f, sustained %.3f, silence %.3f\n",
           rest, transient, sustained, field.opacity);
    void (^held)(void) = ^{ HARNESS_CHECK(!readers && !ticker.valid); };
    void (^active)(void) = ^{ HARNESS_CHECK(readers == 1 && ticker.valid); };
    void (^awaitPalettes)(void) = ^{
        __block BOOL done = NO;
        [SGRPalette paletteForImage:picture request:(SGRPaletteRequest){.flow = YES} completion:^(SGRPalette *palette) {
            done = YES;
        }];
        waitFor(@"serial palette queue to deliver pending artwork", ^BOOL{ return done; });
    };
    post(UIApplicationWillResignActiveNotification); held();
    published = expectedIndex = 6;
    post(UIApplicationDidBecomeActiveNotification); active();
    advance();
    HARNESS_CHECK(field.opacity == rest);
    published = 8;
    advance();
    HARNESS_CHECK(expectedIndex == 8 && field.opacity > rest);
    post(UISceneWillDeactivateNotification); held();
    post(UISceneDidActivateNotification); active();
    HARNESS_CHECK(field.opacity == rest);
    visible = YES; post(SGRPlayerVisibilityDidChangeNotification); held();
    visible = NO; post(SGRPlayerVisibilityDidChangeNotification); active();
    reduce = YES; post(UIAccessibilityReduceMotionStatusDidChangeNotification); held();
    reduce = NO; post(UIAccessibilityReduceMotionStatusDidChangeNotification); active();
    low = YES; post(NSProcessInfoPowerStateDidChangeNotification); held();
    low = NO; post(NSProcessInfoPowerStateDidChangeNotification); active();
    thermal = NSProcessInfoThermalStateSerious; post(NSProcessInfoThermalStateDidChangeNotification); held();
    thermal = NSProcessInfoThermalStateNominal; post(NSProcessInfoThermalStateDidChangeNotification); active();
    [SGPlayerState() setValue:@YES forKey:@"isPaused"];
    post(SGRNowPlayingArtworkDidChangeNotification); held();
    HARNESS_CHECK(!field.hidden && blueAtEdge(page) < -10);
    [SGPlayerState().track setValue:@"c" forKey:@"URI"];
    post(SGRNowPlayingArtworkDidChangeNotification);
    HARNESS_CHECK(field.hidden && blueAtEdge(page) == 0);
    pictureTrack = @"c";
    SGRFixturePlayingTrack(@"c");
    waitFor(@"resumed track", ^BOOL{ return ticker.valid && !field.hidden; });
    [SGPlayerState() setValue:@YES forKey:@"isPaused"];
    picture = cover(UIColor.blueColor);
    post(SGRNowPlayingArtworkDidChangeNotification); held();
    HARNESS_CHECK(field.hidden && blueAtEdge(page) == 0);
    SGRFixturePlayingTrack(@"c");
    [SGPlayerState() setValue:@YES forKey:@"isPaused"];
    awaitPalettes(); held();
    HARNESS_CHECK(field.hidden);
    SGRFixturePlayingTrack(@"c");
    post(UIApplicationWillResignActiveNotification);
    awaitPalettes(); held();
    HARNESS_CHECK(field.hidden);
    post(UIApplicationDidBecomeActiveNotification);
    waitFor(@"current cover after activation", ^BOOL{ return ticker.valid && blueAtEdge(page) > 10; });
    SGRFixturePlayingTrack(nil); held();
    HARNESS_CHECK(field.hidden);
    SGRFixturePlayingTrack(@"c");
    waitFor(@"restarted playback", ^BOOL{ return ticker.valid; });
    active();
    [page removeFromSuperview]; held();
    [root addSubview:page]; active();
    [prefs setBool:NO forKey:SGRKeyPageAmbientBeat];
    post(SGRPageAmbientChanged);
    HARNESS_CHECK(!readers && ticker.valid);
    [prefs setBool:YES forKey:SGRKeyPageAmbientBeat];
    post(SGRPageAmbientChanged); active();
    [prefs setBool:NO forKey:SGRKeyPageAmbient];
    post(SGRPageAmbientChanged); held();
    HARNESS_CHECK(page.subviews.count == 2 && [list.backgroundColor isEqual:UIColor.blackColor] && blueAtEdge(page) == 0);
    [page removeFromSuperview];
    for (NSString *key in keys) [prefs setObject:saved[key] == NSNull.null ? nil : saved[key] forKey:key];
    printf("PASS ambient: default off, speed, pulse, %d balanced readers\n", starts);
    fflush(stdout);
}
