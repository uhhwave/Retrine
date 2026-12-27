#import "SGAppBackground.h"
#import "SGAppBackgroundView.h"
#import "SGAppBackgroundSettings.h"
#import "SGAppBackgroundPhoto.h"
#import "SGAppBackgroundStore.h"
#import "SGParticles.h"
#import "Core/SGPowerMode.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "../harness-wait.h"

@implementation SGPage @end
@implementation SGModRow @end
@implementation SGModSection @end
@implementation SGModPage
- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro sections:(NSArray *)sections footer:(NSString *)footer {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}
- (void)updateIntro:(NSString *)intro sections:(NSArray *)sections { _sections = sections; }
- (void)refreshVisibility {}
@end
NSString *SGL(NSString *key, NSString *english) { return english; }
SGModRow *SGPageRow(NSString *name, UIViewController *(^makePage)(void)) {
    SGModRow *row = [SGModRow new]; row.page = makePage; return row;
}
SGModRow *SGActionRow(NSString *name, NSString *subtitle, dispatch_block_t action) {
    SGModRow *row = [SGModRow new]; row.action = action; return row;
}
SGModRow *SGStatActionRow(NSString *name, NSString *subtitle, NSString *(^value)(void), dispatch_block_t action) {
    return SGActionRow(name, subtitle, action);
}
SGModRow *SGOptionRow(NSString *name, NSString *subtitle, NSString *key) {
    SGModRow *row = [SGModRow new]; row.key = key; return row;
}
SGModRow *SGChoiceRow(NSString *title, NSString *subtitle, NSString *key, NSArray *choices, NSInteger fallback) {
    SGModRow *row = [SGModRow new]; row.value = ^{ return (NSString *)choices[SGInt(key, fallback)]; }; return row;
}
SGModRow *SGSliderRow(NSString *name, NSString *subtitle, double min, double max, double step,
                      double (^get)(void), void (^set)(double), NSString *(^format)(double)) {
    SGModRow *row = [SGModRow new]; row.number = get; row.setNumber = set; return row;
}
SGModSection *SGSection(NSString *name, NSArray *rows) {
    SGModSection *section = [SGModSection new]; section.rows = rows; return section;
}
SGModSection *SGNotedSection(NSString *name, NSArray *rows, NSString *footer) { return SGSection(name, rows); }
SGModRow *SGAppliesAtOnce(SGModRow *row) { row.appliesAtOnce = YES; return row; }
SGModRow *SGSearchIdentified(SGModRow *row, NSString *identifier) { row.searchIdentifier = identifier; return row; }
SGModRow *SGSearchKeywords(SGModRow *row, NSString *keywords) { row.searchKeywords = keywords; return row; }
SGModRow *SGWithSymbol(SGModRow *row, NSString *symbol) { return row; }
void SGPresentDark(UIViewController *controller) { HARNESS_FAIL(@"Unexpected presentation"); }
void SGPickColor(NSString *name, NSInteger initial, void (^picked)(NSInteger)) { picked(0x123456); }
id<SGPageTheme> SGPageColors;
static BOOL redesigned;
BOOL SGNativeUI(void) { return !redesigned; }
BOOL SGRedesignedUI(void) { return redesigned; }
NSBundle *SGResourceBundle(void) { return NSBundle.mainBundle; }
UIColor *SGColorRGB(NSInteger rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}
UIImage *SGBackgroundPhotoImage(void) { return nil; }
void SGBackgroundLoadPhoto(void) {}
NSUInteger SGBackgroundCancelImport(void) { return 0; }
void SGBackgroundImportPhoto(NSUInteger ticket, NSItemProvider *provider, void (^finished)(BOOL)) { HARNESS_FAIL(@"Unexpected photo"); }
BOOL SGBackgroundRemovePhoto(void) { return NO; }
NSNotificationName const SGCurrentArtworkDidChange = @"artwork";
UIImage *SGCurrentArtwork(void) { return nil; }
void SGEnablePlayingArtwork(BOOL enabled) {}
@interface SGHomeGradientView : UIView @end
@implementation SGHomeGradientView @end
@interface SideDrawerListCollectionView : UICollectionView @end
@implementation SideDrawerListCollectionView @end
@interface MusicAppPageHostingViewController : UIViewController @end
@implementation MusicAppPageHostingViewController @end
@interface SideDrawer_ECMKit_SideDrawerContainer : UIViewController @end
@implementation SideDrawer_ECMKit_SideDrawerContainer @end
@interface SideDrawer_ListPageImpl_ListViewController : UIViewController @end
@implementation SideDrawer_ListPageImpl_ListViewController @end
@interface SideDrawerListRootView : UIView @end
@implementation SideDrawerListRootView @end

static void policy(void) {
    HARNESS_CHECK(SGParticleMotionPolicy(NO, NO, NSProcessInfoThermalStateNominal, NO) == 1);
    HARNESS_CHECK(SGParticleMotionPolicy(YES, NO, NSProcessInfoThermalStateNominal, NO) == 0);
    HARNESS_CHECK(SGParticleMotionPolicy(NO, YES, NSProcessInfoThermalStateNominal, NO) == 0);
    HARNESS_CHECK(SGParticleMotionPolicy(NO, NO, NSProcessInfoThermalStateNominal, YES) == 0);
    HARNESS_CHECK(SGParticleMotionPolicy(NO, NO, NSProcessInfoThermalStateFair, NO) == .5);
    HARNESS_CHECK(SGParticleMotionPolicy(NO, NO, NSProcessInfoThermalStateSerious, NO) == 0);
    HARNESS_CHECK(SGParticleMotionPolicy(NO, NO, NSProcessInfoThermalStateCritical, NO) == 0);
}

static unsigned visibleBands(UIView *canvas) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:canvas.bounds format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        HARNESS_CHECK([canvas drawViewHierarchyInRect:canvas.bounds afterScreenUpdates:NO]);
    }];
    size_t w = CGImageGetWidth(image.CGImage), h = CGImageGetHeight(image.CGImage);
    CGContextRef mask = CGBitmapContextCreate(NULL, w, h, 8, w, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    CGContextSetBlendMode(mask, kCGBlendModeCopy);
    CGContextDrawImage(mask, canvas.bounds, image.CGImage);
    const uint8_t *alpha = CGBitmapContextGetData(mask);
    unsigned bands = 0, clear = 0;
    for (size_t y = 0; y < h; y++) {
        unsigned band = 1 << (3 * y / h);
        for (size_t x = 0; x < w; x++) {
            if (alpha[y * w + x]) bands |= band;
            else clear |= band;
            if (bands & clear & band) break;
        }
    }
    CGContextRelease(mask);
    HARNESS_CHECK(clear == 7);
    return bands;
}

static void checkBands(UIView *root, dispatch_block_t done) {
    NSMutableDictionary<NSNumber *, UIView *> *pending = [NSMutableDictionary dictionary];
    for (NSInteger preset = 0; preset < SGParticleCount; preset++) {
        SGSetInt(SGKeyParticlePreset, preset);
        UIView *canvas = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
        canvas.traitOverrides.displayScale = 1;
        canvas.opaque = NO;
        [root addSubview:canvas];
        [CATransaction flush];
        HARNESS_CHECK(!visibleBands(canvas));
        [canvas.layer addSublayer:SGParticleEmitter(canvas.bounds.size, 1)];
        pending[@(preset)] = canvas;
    }
    CFTimeInterval start = CACurrentMediaTime();
    HarnessWhen(@"all particle presets to cover three bands", ^BOOL {
        for (NSNumber *preset in pending.allKeys) {
            UIView *canvas = pending[preset];
            if (visibleBands(canvas) != 7) continue;
            printf("Preset %ld: all bands visible after %.2fs\n", (long)preset.integerValue, CACurrentMediaTime() - start);
            [canvas removeFromSuperview];
            [pending removeObjectForKey:preset];
        }
        return !pending.count;
    }, done);
}

static void presets(void) {
    CGSize size = CGSizeMake(390, 844);
    NSMutableSet *images = [NSMutableSet set], *colors = [NSMutableSet set], *velocities = [NSMutableSet set];
    for (NSInteger i = 0; i < 8; i++) {
        SGSetInt(SGKeyParticlePreset, i);
        CAEmitterLayer *layer = SGParticleEmitter(size, 1);
        CAEmitterCell *cell = layer.emitterCells.firstObject;
        HARNESS_CHECK(layer.speed == 1 && layer.opacity == .7f);
        HARNESS_CHECK(cell.birthRate > 0 && cell.lifetime > 0 && cell.scale > 0 && cell.velocity > 0);
        HARNESS_CHECK(cell.contents && cell.color);
        if (i == SGParticleFire) HARNESS_CHECK(sin(cell.emissionLongitude) < 0);
        if (i == SGParticleSnow || i == SGParticleSakura || i == SGParticleNature || i == SGParticleRain)
            HARNESS_CHECK(sin(cell.emissionLongitude) > 0);
        HARNESS_CHECK([layer.emitterShape isEqual:kCAEmitterLayerRectangle] && [layer.emitterMode isEqual:kCAEmitterLayerVolume]);
        HARNESS_CHECK(layer.emitterPosition.y - layer.emitterSize.height / 2 <= 0 &&
                      layer.emitterPosition.y + layer.emitterSize.height / 2 >= 844);
        CGImageRef image = (__bridge CGImageRef)cell.contents;
        NSData *data = CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(image)));
        HARNESS_CHECK(data.length && ![data isEqual:[NSMutableData dataWithLength:data.length]]);
        [images addObject:data];
        [colors addObject:[UIColor colorWithCGColor:cell.color]];
        [velocities addObject:@(cell.velocity)];
    }
    HARNESS_CHECK(images.count == 8 && colors.count == 8 && velocities.count == 8);
    SGSetInt(SGKeyParticlePreset, SGParticleRain);
    CGFloat base = SGParticleEmitter(size, 1).emitterCells.firstObject.scale;
    for (NSString *key in @[SGKeyParticleSpeed, SGKeyParticleDensity, SGKeyParticleSize, SGKeyParticleOpacity, SGKeyParticleRGB])
        SGSetInt(key, NSIntegerMax);
    SGSetEnabled(SGKeyParticleCustom, YES);
    CAEmitterLayer *high = SGParticleEmitter(size, 1);
    HARNESS_CHECK(high.speed == 2 && high.opacity == 1 && high.emitterCells.firstObject.birthRate == 60);
    HARNESS_CHECK(fabs(high.emitterCells.firstObject.scale / base - 1.8) < .001 && SGParticleColor() == 0xFFFFFF);
    HARNESS_CHECK(SGParticleEmitter(size, .5).emitterCells.firstObject.birthRate == 30);
    for (NSString *key in @[SGKeyParticleSpeed, SGKeyParticleDensity, SGKeyParticleSize, SGKeyParticleOpacity, SGKeyParticleRGB])
        SGSetInt(key, -1);
    CAEmitterLayer *low = SGParticleEmitter(size, 1);
    HARNESS_CHECK(low.speed == .25 && low.opacity == .15f && low.emitterCells.firstObject.birthRate == 7.2f);
    HARNESS_CHECK(low.emitterCells.firstObject.scale == base / 2 && SGParticleColor() == 0);
}

static void reset(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *key in defaults.dictionaryRepresentation)
        if ([key hasPrefix:@"spotifyglass."]) [defaults removeObjectForKey:key];
}

static SGParticleOverlayView *overlay(UIView *root) {
    for (UIView *child in root.subviews) if ([child isKindOfClass:SGParticleOverlayView.class]) return (id)child;
    return nil;
}

static CAEmitterLayer *emitter(UIView *view) {
    for (CALayer *layer in view.layer.sublayers) if ([layer isKindOfClass:CAEmitterLayer.class]) return (id)layer;
    return nil;
}

static void presentedDrawer(UIViewController *presenter) {
    UIViewController *host = [MusicAppPageHostingViewController new];
    host.modalPresentationStyle = UIModalPresentationOverFullScreen;
    host.traitOverrides.displayScale = 1;
    UIViewController *container = [SideDrawer_ECMKit_SideDrawerContainer new];
    [host addChildViewController:container];
    container.view.frame = CGRectMake(0, 0, 351, 844);
    container.view.accessibilityIdentifier = @"SideDrawerView";
    [host.view addSubview:container.view];
    [container didMoveToParentViewController:host];
    UIView *clip = [[UIView alloc] initWithFrame:container.view.bounds];
    clip.clipsToBounds = YES;
    [container.view addSubview:clip];
    UIViewController *list = [SideDrawer_ListPageImpl_ListViewController new];
    [container addChildViewController:list];
    list.view = [[SideDrawerListRootView alloc] initWithFrame:clip.bounds];
    list.view.accessibilityIdentifier = @"SideDrawerView";
    UICollectionView *rows = [[SideDrawerListCollectionView alloc] initWithFrame:list.view.bounds
        collectionViewLayout:[UICollectionViewFlowLayout new]];
    [list.view addSubview:rows];
    [clip addSubview:list.view];
    [list didMoveToParentViewController:container];
    UIView *other = [[UIView alloc] initWithFrame:host.view.bounds];
    other.accessibilityIdentifier = @"HomePageView";
    [host.view addSubview:other];
    __block BOOL shown = NO;
    [presenter presentViewController:host animated:NO completion:^{ shown = YES; }];
    HARNESS_AWAIT(shown);
    HARNESS_CHECK(host.presentingViewController == presenter && container.presentingViewController && list.presentingViewController);
    [host.view layoutIfNeeded];
    HARNESS_CHECK(emitter(overlay(list.view)));
    [overlay(list.view) removeFromSuperview];
    SGReconcileParticlePage(list.view);
    CAEmitterLayer *active = emitter(overlay(list.view));
    SGReconcileParticlePage(list.view);
    [list.view layoutIfNeeded];
    SGParticleOverlayView *live = overlay(list.view);
    HARNESS_CHECK(active == emitter(live));
    HARNESS_CHECK(emitter(live) && CGRectEqualToRect(live.frame, CGRectMake(0, 0, 351, 844)));
    __block NSInteger overlays = 0;
    SGForEachView(host.view, ^(UIView *v) {
        if ([v isKindOfClass:SGParticleOverlayView.class]) overlays++;
    });
    HARNESS_CHECK(overlays == 1);
    [list.view removeFromSuperview];
    clip.accessibilityIdentifier = @"sheet-view";
    [clip addSubview:list.view];
    SGReconcileParticlePage(list.view);
    HARNESS_CHECK(!overlay(list.view) && !overlay(rows));
    [host dismissViewControllerAnimated:NO completion:^{ shown = NO; }];
    HARNESS_AWAIT(!shown);
}

static void coverage(UIView *root, UIView *home) {
    UIView *header = [[UIView alloc] initWithFrame:home.bounds];
    header.backgroundColor = UIColor.redColor;
    header.layer.zPosition = 2;
    [home addSubview:header];
    HARNESS_CHECK(overlay(home).layer.zPosition > header.layer.zPosition);
    HARNESS_CHECK(CGRectEqualToRect(overlay(home).frame, home.bounds));
    [home removeFromSuperview];
    UIView *search = [UIView new];
    search.accessibilityIdentifier = @"SearchUIContainerViewController";
    search.autoresizesSubviews = NO;
    [root addSubview:search];
    HARNESS_CHECK(overlay(search) && !emitter(overlay(search)));
    UIScrollView *list = [UIScrollView new];
    list.accessibilityIdentifier = @"search.results";
    list.backgroundColor = UIColor.blueColor;
    [search addSubview:list];
    search.frame = CGRectMake(0, 0, 200, 140);
    [search layoutIfNeeded];
    HARNESS_CHECK(!overlay(list) && emitter(overlay(search)).bounds.size.height == 140);
    search.frame = CGRectMake(0, 0, 390, 844);
    list.frame = search.bounds;
    [search layoutIfNeeded];
    CAEmitterLayer *layer = emitter(overlay(search));
    HARNESS_CHECK(CGRectEqualToRect(overlay(search).frame, search.bounds) && CGRectEqualToRect(layer.frame, search.bounds));
    HARNESS_CHECK(layer.emitterPosition.x == 195 && layer.emitterSize.width >= 390);
    HARNESS_CHECK(layer.emitterCells.firstObject.lifetime * layer.emitterCells.firstObject.velocity >= 844);
    [search removeFromSuperview];
    [root addSubview:list];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    list.contentSize = CGSizeMake(390, 2000);
    list.contentOffset = CGPointMake(0, 320);
    [list layoutIfNeeded];
    HARNESS_CHECK(emitter(overlay(list)) && CGRectEqualToRect(overlay(list).frame, list.bounds));
    [list removeFromSuperview];
    UICollectionView *drawer = [[SideDrawerListCollectionView alloc] initWithFrame:root.bounds
        collectionViewLayout:[UICollectionViewFlowLayout new]];
    [root addSubview:drawer];
    HARNESS_CHECK(emitter(overlay(drawer)));
    [drawer removeFromSuperview];
    [root addSubview:home];
    HARNESS_CHECK(emitter(overlay(home)) && overlay(home).layer.zPosition > header.layer.zPosition);
    [header removeFromSuperview];
}

static void check(UIView *root, UIView *coldPage) {
    HARNESS_AWAIT(emitter(overlay(coldPage)));
    [coldPage removeFromSuperview];
    reset();
    policy();
    presets();
    reset();
    UIView *home = [[UIView alloc] initWithFrame:root.bounds];
    home.accessibilityIdentifier = @"HomePageView";
    UIView *gradient = [[SGHomeGradientView alloc] initWithFrame:home.bounds];
    [home addSubview:gradient];
    [root addSubview:home];
    SGModRow *link = SGParticleSettingsRow();
    HARNESS_CHECK([link.searchIdentifier isEqual:@"appearance.particles"] && [link.searchKeywords containsString:@"Aurora"]);
    SGModPage *page = (id)link.page();
    page.traitOverrides.displayScale = 1;
    page.view.frame = root.bounds;
    [root addSubview:page.view];
    [page.view layoutIfNeeded];
    SGParticleOverlayView *preview = overlay(page.tableView.tableHeaderView.subviews.firstObject);
    SGModRow *toggle = page.sections[0].rows[0], *preset = page.sections[0].rows[1];
    SGModRow *speed = page.sections[1].rows[0], *custom = page.sections[2].rows[0], *color = page.sections[2].rows[1];
    HARNESS_CHECK(!SGHidden(toggle.key) && !overlay(home) && !preset.visible() && !speed.visible() && !emitter(preview));
    SGSetEnabled(toggle.key, YES);
    HARNESS_AWAIT(overlay(home) && emitter(preview));
    SGParticleOverlayView *live = overlay(home);
    HARNESS_CHECK(!SGBackgroundForRoot(home) && !SGBackgroundPaint && !gradient.hidden);
    HARNESS_CHECK(!live.userInteractionEnabled && live.accessibilityElementsHidden && live.clipsToBounds);
    HARNESS_CHECK(speed.visible() && preset.visible() && !color.visible() && [preset.value() isEqual:@"Sakura"]);
    speed.setNumber(150);
    HARNESS_AWAIT(emitter(live).speed == 1.5 && emitter(preview).speed == 1.5);
    SGSetEnabled(custom.key, YES);
    HARNESS_CHECK(color.visible());
    color.action();
    HARNESS_AWAIT(CGColorEqualToColor(emitter(live).emitterCells.firstObject.color, SGColorRGB(0x123456).CGColor));
    HARNESS_CHECK([color.swatch() isEqual:SGColorRGB(0x123456)]);
    page.sections[2].rows[2].action();
    HARNESS_CHECK(!color.visible() && SGParticleColor() == 0xFFACC9);
    [home removeFromSuperview];
    HARNESS_CHECK(!emitter(live));
    [root addSubview:home];
    HARNESS_CHECK(emitter(overlay(home)));
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center postNotificationName:UISceneWillDeactivateNotification object:root.window.windowScene];
    HARNESS_CHECK(!emitter(overlay(home)));
    [center postNotificationName:UISceneDidActivateNotification object:root.window.windowScene];
    HARNESS_CHECK(emitter(overlay(home)));
    [center postNotificationName:UIApplicationWillResignActiveNotification object:UIApplication.sharedApplication];
    HARNESS_CHECK(!emitter(overlay(home)));
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:UIApplication.sharedApplication];
    HARNESS_CHECK(emitter(overlay(home)));
    UIView *sheet = [[UIView alloc] initWithFrame:root.bounds];
    sheet.accessibilityIdentifier = @"sheet-view";
    UIView *excluded = [[UIView alloc] initWithFrame:root.bounds];
    excluded.accessibilityIdentifier = @"HomePageView";
    [root addSubview:sheet];
    [sheet addSubview:excluded];
    HARNESS_CHECK(!overlay(excluded));
    [excluded removeFromSuperview];
    [root addSubview:excluded];
    HARNESS_CHECK(emitter(overlay(excluded)));
    [excluded removeFromSuperview];
    [sheet addSubview:excluded];
    HARNESS_CHECK(!overlay(excluded));
    SGBackgroundSelect(SGBackgroundSolid);
    HARNESS_CHECK(SGBackgroundForRoot(home) && !overlay(SGBackgroundForRoot(home)) && gradient.hidden);
    coverage(root, home);
    SGBackgroundSelect(SGBackgroundDefault);
    HARNESS_CHECK(!SGBackgroundForRoot(home) && emitter(overlay(home)) && !gradient.hidden);
    coverage(root, home);
    UIView *late = [[UIView alloc] initWithFrame:root.bounds];
    [root addSubview:late];
    late.accessibilityIdentifier = @"HomePageView";
    [center postNotificationName:UIWindowDidBecomeKeyNotification object:root.window];
    HARNESS_CHECK(emitter(overlay(late)));
    presentedDrawer(root.window.rootViewController);
    redesigned = YES;
    presentedDrawer(root.window.rootViewController);
    redesigned = NO;
    reset();
    SGSetEnabled(SGKeyStock, YES);
    HARNESS_AWAIT(!overlay(home) && !emitter(preview));
    SGReconcileParticlePage(home);
    HARNESS_CHECK(!overlay(home));
    HARNESS_CHECK(!SGHidden(toggle.key) && !speed.visible());
    reset();
    checkBands(root, ^{
        puts("particles: policy, presets, controls, live composition and lifecycle passed");
        exit(0);
    });
}

@interface ParticleScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation ParticleScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [UIViewController new];
    self.window.rootViewController.traitOverrides.displayScale = 1;
    UIView *coldPage = [[UIView alloc] initWithFrame:self.window.bounds];
    [self.window.rootViewController.view addSubview:coldPage];
    coldPage.accessibilityIdentifier = @"HomePageView";
    [self.window makeKeyAndVisible];
    HarnessWhen(@"active app", ^BOOL{
        return UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
            scene.activationState == UISceneActivationStateForegroundActive;
    }, ^{ check(self.window.rootViewController.view, coldPage); });
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        reset();
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyParticles];
        return UIApplicationMain(argc, argv, nil, nil);
    }
}
