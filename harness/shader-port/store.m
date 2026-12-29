#import "Shared/ShaderPort/SGPortRenderer.h"
#import "Shared/ShaderPort/SGPortBenchmark.h"
#import "Shared/ShaderPort/SGPortGallery.h"
#import "Shared/ShaderPort/SGPortDebugHUD.h"
#import <AVFoundation/AVFoundation.h>
#import "metal-failure.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Settings/SGSettingsIndex.h"
#import "Redesigned/ShaderPort/SGRShaderElements.h"
#import "../harness-wait.h"
#include <stdatomic.h>
#import "Core/SGVisualMode.m"

static NSURL *root;
static NSBundle *resources, *app;
static atomic_uint rootReads;
static dispatch_semaphore_t holdScan;
NSBundle *SGResourceBundle(void) {
    atomic_fetch_add(&rootReads, 1);
    if (holdScan) {
        HARNESS_CHECK(!NSThread.isMainThread);
        HARNESS_CHECK(!dispatch_semaphore_wait(holdScan, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC)));
    }
    return resources;
}
@interface NSBundle (ShaderFixture)
+ (NSBundle *)fixtureBundle;
@end
@implementation NSBundle (ShaderFixture)
+ (NSBundle *)fixtureBundle { return app; }
@end
#define mainBundle fixtureBundle
#define NSSearchPathForDirectoriesInDomains(directory, domain, expand) @[root.path]
#import "Shared/ShaderPort/SGShaderPortStore.m"
#undef NSSearchPathForDirectoriesInDomains
#undef mainBundle
#import "Settings/SGPageStyle.h"
@interface FixtureFiles : UIViewController
@property(nonatomic, weak) id<UIDocumentPickerDelegate> delegate;
@property(nonatomic) BOOL allowsMultipleSelection;
@end
static FixtureFiles *filesPicker;
@implementation FixtureFiles
- (instancetype)initForOpeningContentTypes:(NSArray *)types asCopy:(BOOL)copy {
    filesPicker = self = [super initWithNibName:nil bundle:nil];
    return self;
}
@end
#define UIDocumentPickerViewController FixtureFiles
#define SGTopController() ((UIViewController *)nil)
#import "Shared/ShaderPort/SGPortImport.m"
#undef UIDocumentPickerViewController
#import "Shared/ShaderPort/SGSceneVideo.m"
#undef SGTopController
NSData *CloverDraftPackage(NSData *zip, NSString **problem) { HARNESS_FAIL(@"unexpected draft"); }
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return root; }
static NSBundle *locale;
NSString *SGL(NSString *key, NSString *english) {
    return locale ? [locale localizedStringForKey:key value:english table:nil] : english;
}
SGPortFrame SGPortSnapshot(CGSize size, CGFloat scale) {
    return (SGPortFrame){.size = size, .scale = scale};
}
static NSMutableArray<UIView *> *attachedRails, *wokenRails;
void SGShaderPortAttach(UIView *host, SGShaderPortSpot spot, BOOL onTop) {
    HARNESS_CHECK(spot == SGShaderPortSpotTabBar && !onTop);
    [attachedRails addObject:host];
}
void SGPortWakeRail(UIView *host) { [wokenRails addObject:host]; }

@interface RailTouch : UITouch
@property (nonatomic) CGPoint at;
@property (nonatomic, weak) UIView *space;
@end
@implementation RailTouch
- (CGPoint)locationInView:(UIView *)view { return [view convertPoint:self.at fromView:self.space]; }
@end

static void findViews(UIView *root, BOOL (^match)(UIView *), NSMutableArray *found) {
    if (match(root)) [found addObject:root];
    for (UIView *child in root.subviews) findViews(child, match, found);
}

static NSURL *makeFolder(NSURL *base, NSString *name) {
    NSURL *url = [base URLByAppendingPathComponent:name isDirectory:YES];
    HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:url withIntermediateDirectories:YES attributes:nil error:nil]);
    return url;
}

static void checkPendingSettings(void) {
    SGModPage *settings = [[SGModPage alloc] initWithTitle:@"Clover" intro:nil sections:SGShaderPortSections() footer:nil];
    SGSettingsIndex *index = [SGSettingsIndex new];
    __block BOOL found = NO;
    __weak SGSettingsIndex *search = index;
    index.grew = ^{
        found = [[[search hitsForQuery:@"Siri Cut"] firstObject].title isEqual:@"Siri Cut"];
    };
    [index startWithRoot:settings];
    while ([index step]) {}
    HARNESS_CHECK(!found && index.running && [index hitsForQuery:@"Performance"].count);
    SGModRow *player = settings.sections[1].rows.firstObject;
    SGModPage *picker = (SGModPage *)player.page();
    SGModRow *adjust = picker.sections.firstObject.rows.firstObject;
    HARNESS_CHECK([adjust.title isEqual:@"Adjust selected shader"]);
    SGModPage *parameters = (SGModPage *)adjust.page();
    HARNESS_CHECK(!parameters.sections.count);
    dispatch_semaphore_signal(holdScan);
    HARNESS_AWAIT(found && !index.running);
    HARNESS_CHECK([index hitsForQuery:@"Ignore heat"].count);
    HARNESS_CHECK([parameters.title isEqual:@"Siri Cut"]);
    SGModRow *sensitivity = parameters.sections.firstObject.rows.firstObject;
    HARNESS_CHECK([sensitivity.title isEqual:@"Lobe sensitivity"] && sensitivity.number && sensitivity.number() == 1.5);
    NSLog(@"Cold Settings: active search found Siri Cut; open adjustment page loaded Lobe sensitivity 1.5");
}

static void checkColdPicks(void) {
    SGShaderPortSpot player = SGShaderPortSpotPlayer, lock = SGShaderPortSpotLockScreen;
    SGShaderPortSetPick(player, @"builtin:prism");
    SGShaderPortSetPick(lock, @"builtin:lyrics");
    SGPortShader *loop = SGShaderPortPick(player);
    SGPortShader *card = SGShaderPortPick(lock);
    HARNESS_CHECK(loop.builtInPrism && loop == SGShaderPortPick(player));
    HARNESS_CHECK(card.lockStyle && card == SGShaderPortPick(lock));
    HARNESS_CHECK([SGShaderPortPickName(player) isEqual:@"Prism (built-in)"]);
    HARNESS_CHECK([SGShaderPortPickName(lock) isEqual:@"Synced lyrics (built-in)"]);
    HARNESS_CHECK(!SGShaderPortLibraryLoading() && !atomic_load(&rootReads));
    card.clipStatus = @"ready";

    NSString *identifier = @"workshop:f6c17912-e44c-4b7e-91ba-6520f9c5df41";
    SGShaderPortSetPick(player, identifier);
    NSString *key = @"spotifyglass.shaderport.param.0.workshop:f6c17912-e44c-4b7e-91ba-6520f9c5df41.sensitivity";
    [NSUserDefaults.standardUserDefaults setDouble:1.5 forKey:key];
    __block NSUInteger changes = 0;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id observer = [center addObserverForName:SGShaderPortDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        HARNESS_CHECK(NSThread.isMainThread && [SGShaderPortPickName(player) isEqual:@"Siri Cut"]);
        changes++;
    }];
    holdScan = dispatch_semaphore_create(0);
    NSTimeInterval start = NSProcessInfo.processInfo.systemUptime;
    HARNESS_CHECK(!SGShaderPortPick(player));
    HARNESS_CHECK([SGShaderPortPickName(player) isEqual:@"…"]);
    HARNESS_CHECK([SGShaderPortLibrary() containsObject:loop]);
    NSTimeInterval elapsed = NSProcessInfo.processInfo.systemUptime - start;
    HARNESS_AWAIT(atomic_load(&rootReads));
    HARNESS_CHECK(SGShaderPortLibraryLoading() && !changes);
    checkPendingSettings();
    HARNESS_AWAIT(changes);
    holdScan = nil;
    [center removeObserver:observer];
    HARNESS_CHECK(atomic_load(&rootReads) == 1 && changes == 1);
    SGModRow *lockRow = SGShaderPortSections()[1].rows.lastObject;
    SGModPage *lockPicker = (SGModPage *)lockRow.page();
    SGModRow *dim = lockPicker.sections.firstObject.rows.firstObject;
    HARNESS_CHECK([dim.key isEqual:SGKeyLockScreenDimArtwork] && dim.changed);
    __block BOOL notified = NO;
    id listener = [center addObserverForName:SGShaderPortDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        notified = YES;
    }];
    dim.changed(YES);
    [center removeObserver:listener];
    HARNESS_CHECK(notified);
    NSArray *library = SGShaderPortLibrary();
    HARNESS_CHECK([library containsObject:loop] && [library containsObject:card]);
    HARNESS_CHECK(card == SGShaderPortPick(lock) && [card.clipStatus isEqual:@"ready"]);
    SGPortShader *shader = SGShaderPortPick(player);
    HARNESS_CHECK([shader.identifier isEqual:identifier] && [library containsObject:shader]);
    HARNESS_CHECK(shader.params.firstObject.value == 1.5);
    dispatch_apply(8, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t index) {
        HARNESS_CHECK(SGShaderPortPick(player) == shader);
    });
    [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    card.clipStatus = nil;
    SGShaderPortSetPick(player, nil);
    SGShaderPortSetPick(lock, nil);
    NSLog(@"Cold picks: built-ins 0 scans, installed %.3f ms before releasing 1 background scan", elapsed * 1000);
}

static void checkBarPicker(NSURL *korean) {
    locale = [NSBundle bundleWithURL:korean];
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    SGShaderPortSpot spot = SGShaderPortSpotTabBar;
    NSArray *library = SGShaderPortShadersForSpot(spot);
    NSDictionary *names = @{@"retrine.tab.ripple":@"잔물결", @"retrine.tab.waveform":@"음파",
        @"retrine.tab.metaballs":@"물방울", @"retrine.tab.sheen":@"빛줄기", @"retrine.tab.orbit":@"궤도를 도는 고양이"};
    HARNESS_CHECK(library.count == 14 && [library containsObject:SGShaderPortTabAmbience()]);
    SGModPage *picker = (SGModPage *)SGShaderPortBarRow().page();
    NSArray<SGModRow *> *rows = picker.sections.lastObject.rows;
    HARNESS_CHECK(rows.count == 15);
    for (NSString *identifier in names) {
        SGShaderPortSetPick(spot, identifier);
        SGPortShader *shader = SGShaderPortPick(spot);
        HARNESS_CHECK(shader.bundledTabEffect && [library containsObject:shader]);
        HARNESS_CHECK([shader.name isEqual:names[identifier]] && [SGShaderPortLogName(shader) isEqual:identifier]);
        HARNESS_CHECK([[rows valueForKey:@"title"] containsObject:shader.name]);
    }
    NSDictionary *aliases = @{@"builtin:rail.tide":@"retrine.tab.ripple", @"builtin:rail.signal":@"retrine.tab.waveform",
        @"builtin:rail.beads":@"retrine.tab.metaballs", @"builtin:rail.glint":@"retrine.tab.sheen"};
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *legacy in aliases) {
        NSString *identifier = aliases[legacy];
        [defaults setObject:legacy forKey:SGKeyShaderPortTabBar];
        HARNESS_CHECK([SGShaderPortPickIdentifier(spot) isEqual:identifier]);
        HARNESS_CHECK([SGShaderPortPick(spot).identifier isEqual:identifier]);
        HARNESS_CHECK([SGShaderPortPickName(spot) isEqual:names[identifier]]);
        for (SGModRow *row in rows) HARNESS_CHECK(row.checked() == [row.title isEqual:names[identifier]]);
        SGShaderPortSetPick(spot, nil);
        SGShaderPortSetPick(spot, legacy);
        HARNESS_CHECK([[defaults stringForKey:SGKeyShaderPortTabBar] isEqual:identifier]);
    }
    SGShaderPortSetPick(spot, nil);
    locale = nil;
}

static void checkTabPreview(void) {
    SGShaderPortSpot spot = SGShaderPortSpotTabBar;
    SGPortPlates all = SGPlateBehind | SGPlateGlass | SGPlateFront;
    NSMutableDictionary<NSString *, SGPortShader *> *byName = [NSMutableDictionary dictionary];
    for (SGPortShader *shader in SGShaderPortShadersForSpot(spot)) {
        byName[shader.name] = shader;
        if (shader.bundledTabEffect) HARNESS_CHECK((shader.plates == all && shader.usesPress) || shader.plates == SGPlateGlass);
    }
    SGShaderPortSetPick(spot, @"retrine.tab.ripple");
    SGModPage *picker = (SGModPage *)SGShaderPortBarRow().page();
    HARNESS_CHECK([picker.title isEqual:@"Tab bar shader"]);
    NSArray<SGModRow *> *rows = picker.sections.lastObject.rows;
    HARNESS_CHECK(rows.count == 15 && [rows.firstObject.title isEqual:@"Off"] && !rows.firstObject.subtitle);
    for (SGModRow *row in [rows subarrayWithRange:NSMakeRange(1, rows.count-1)]) {
        SGPortShader *shader = byName[row.title];
        HARNESS_CHECK(shader);
        NSString *badges = shader.builtInPrism ? @"Behind" :
            shader.plates == SGPlateGlass ? @"Glass" : @"Behind · Glass · Front · Reacts to touch";
        if (![row.subtitle isEqual:badges]) HARNESS_FAIL(@"%@ row reads %@", row.title, row.subtitle);
    }

    attachedRails = [NSMutableArray array];
    wokenRails = [NSMutableArray array];
    [picker loadViewIfNeeded];
    NSMutableArray<UIView *> *previews = [NSMutableArray array];
    findViews(picker.tableView.tableHeaderView, ^BOOL(UIView *view) {
        return [view isKindOfClass:NSClassFromString(@"SGPortTabPreview")];
    }, previews);
    HARNESS_CHECK(previews.count == 1);
    UIView *preview = previews.firstObject;
    preview.frame = CGRectMake(0, 0, 390, [preview sizeThatFits:CGSizeMake(390, CGFLOAT_MAX)].height);
    [preview layoutIfNeeded];
    NSMutableArray<UIView<SGPortRailHost> *> *plates = [NSMutableArray array];
    findViews(preview, ^BOOL(UIView *view) { return [view conformsToProtocol:@protocol(SGPortRailHost)]; }, plates);
    [plates sortUsingComparator:^NSComparisonResult(id<SGPortRailHost> a, id<SGPortRailHost> b) {
        return a.plate < b.plate ? NSOrderedAscending : a.plate > b.plate ? NSOrderedDescending : NSOrderedSame;
    }];
    HARNESS_CHECK(plates.count == 3 && plates[0].plate == SGPlateBehind && plates[1].plate == SGPlateGlass && plates[2].plate == SGPlateFront);
    UIView<SGPortRailHost> *behind = plates[0], *glass = plates[1], *front = plates[2];
    UIView *pane = glass.superview;
    HARNESS_CHECK(front.superview == pane && pane.subviews.firstObject == glass && pane.subviews.lastObject == front);
    HARNESS_CHECK(behind.superview == pane.superview && [pane.superview.subviews indexOfObject:behind] < [pane.superview.subviews indexOfObject:pane]);
    CFTimeInterval now = CACurrentMediaTime();
    for (NSUInteger i = 0; i < 3; i++) {
        UIView<SGPortRailHost> *plate = plates[i];
        HARNESS_CHECK(!plate.userInteractionEnabled && plate.alpha == 1 && [attachedRails containsObject:plate]);
        SGPortRail rail = [plate railAt:now];
        CGRect box = [pane convertRect:pane.bounds toView:plate];
        HARNESS_CHECK(rail.plane == i && rail.fold == 0 && rail.corners.x == pane.bounds.size.height/2);
        HARNESS_CHECK(rail.rect.x == box.origin.x && rail.rect.y == plate.bounds.size.height-CGRectGetMaxY(box) &&
                      rail.rect.z == box.size.width && rail.rect.w == box.size.height && box.size.width > 0);
        HARNESS_CHECK(rail.press.z == 0 && rail.press.w == 10000);
        HARNESS_CHECK(rail.selection.x == 0 && rail.selection.y == 0 && rail.selection.z == 10000 && rail.selection.w == .125f);
    }
    HARNESS_CHECK([behind railAt:now].rect.x > 0 && [glass railAt:now].rect.x == 0);

    NSMutableArray<UIView *> *tabs = [NSMutableArray array];
    findViews(pane, ^BOOL(UIView *view) { return view.isAccessibilityElement; }, tabs);
    HARNESS_CHECK(([[tabs valueForKey:@"accessibilityLabel"] isEqual:@[@"Home", @"Search", @"Your Library", @"Radio"]]));
    HARNESS_CHECK((tabs[0].accessibilityTraits & UIAccessibilityTraitSelected) && !(tabs[1].accessibilityTraits & UIAccessibilityTraitSelected));
    HARNESS_CHECK([tabs[1] accessibilityActivate]);
    SGPortRail rail = [glass railAt:CACurrentMediaTime()];
    HARNESS_CHECK(rail.selection.x == 0 && rail.selection.y == 1 && rail.selection.z < 1 && rail.selection.w == .375f && rail.origin == .125f);
    HARNESS_CHECK((tabs[1].accessibilityTraits & UIAccessibilityTraitSelected) && !(tabs[0].accessibilityTraits & UIAccessibilityTraitSelected));
    HARNESS_CHECK(wokenRails.count == 3 && [[NSSet setWithArray:wokenRails] isEqual:[NSSet setWithArray:plates]]);

    SGPortObserver *observer = nil;
    for (UIGestureRecognizer *gesture in pane.gestureRecognizers) if ([gesture isKindOfClass:SGPortObserver.class]) observer = (id)gesture;
    HARNESS_CHECK(observer && observer.view == pane);
    RailTouch *touch = [RailTouch new];
    touch.space = pane;
    CGFloat slot = pane.bounds.size.width/4;
    void (^pressAt)(CGFloat, CGFloat, UITouchPhase, float) = ^(CGFloat x, CGFloat y, UITouchPhase phase, float down) {
        touch.at = CGPointMake(x, y);
        observer.sample(touch, phase);
        for (UIView<SGPortRailHost> *plate in plates) {
            SGPortRail sample = [plate railAt:CACurrentMediaTime()];
            CGPoint at = [plate convertPoint:touch.at fromView:pane];
            HARNESS_CHECK(fabs(sample.press.x-at.x) < .01 && fabs(sample.press.y-(plate.bounds.size.height-at.y)) < .01);
            HARNESS_CHECK(sample.press.z == down && sample.press.w < 1);
        }
    };
    [wokenRails removeAllObjects];
    pressAt(slot*2.5, 20, UITouchPhaseBegan, 1);
    pressAt(slot*3.5, 30, UITouchPhaseMoved, 1);
    HARNESS_CHECK([front railAt:CACurrentMediaTime()].selection.y == 1);
    pressAt(slot*3.5, 30, UITouchPhaseEnded, 0);
    rail = [front railAt:CACurrentMediaTime()];
    HARNESS_CHECK(rail.selection.x == 1 && rail.selection.y == 3 && rail.selection.w == .875f && rail.origin == .375f);
    HARNESS_CHECK(wokenRails.count == 9);
    pressAt(slot*.5, 20, UITouchPhaseBegan, 1);
    pressAt(slot*.5, -60, UITouchPhaseMoved, 1);
    pressAt(slot*.5, -60, UITouchPhaseEnded, 0);
    HARNESS_CHECK([behind railAt:CACurrentMediaTime()].selection.y == 3);
    pressAt(slot*1.5, 20, UITouchPhaseBegan, 1);
    pressAt(slot*1.5, 20, UITouchPhaseCancelled, 0);
    HARNESS_CHECK([glass railAt:CACurrentMediaTime()].selection.y == 3);
    attachedRails = wokenRails = nil;
    SGShaderPortSetPick(spot, nil);
    NSLog(@"Tab bar preview: three plates, tab switches and presses feed the rail");
}

static void checkFilmMotion(SGPortShader *shader) {
    SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader];
    if (!renderer || renderer.problem) HARNESS_FAIL(@"%@: %@", shader.name, renderer.problem);
    HARNESS_CHECK(renderer.wantsAudio && !renderer.wantsSound);
    SGPortFrame frame = {.size={320,54}, .scale=1, .time=1, .playing=YES,
        .rail = {.rect = {8,0,304,54}, .corners = {27,27,27,27}, .selection = {0,1,10000,0.375f}, .origin = 0.125f},
        .barHits = {0,0,0,0}, .miniRect = {8,-58,304,52}, .miniRadius = 18};
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
        width:320 height:54 mipmapped:NO];
    desc.usage = MTLTextureUsageRenderTarget;
    desc.storageMode = MTLStorageModeShared;
    id<MTLTexture> row = [renderer.device newTextureWithDescriptor:desc];
    desc.width = 304;
    desc.height = 52;
    id<MTLTexture> mini = [renderer.device newTextureWithDescriptor:desc];
    NSMutableArray<NSData *> *previous = [NSMutableArray array];
    for (int pass = 0; pass < 4; ++pass) {
        if (pass == 1) frame.time += .75;
        if (pass == 2) frame.beat = .93;
        if (pass == 3) frame.rail.selection.z = .2f;
        renderer.backdrop = mini;
        id<MTLCommandBuffer> pair = [renderer draw:frame into:row opaque:NO];
        renderer.backdrop = nil;
        [pair commit];
        [pair waitUntilCompleted];
        HARNESS_CHECK(pair.status == MTLCommandBufferStatusCompleted);
        for (int pane = 0; pane < 2; pane++) {
            id<MTLTexture> texture = pane ? mini : row;
            NSUInteger w = texture.width, h = texture.height;
            NSMutableData *pixels = [NSMutableData dataWithLength:w*h*4];
            [texture getBytes:pixels.mutableBytes bytesPerRow:w*4 fromRegion:MTLRegionMake2D(0,0,w,h) mipmapLevel:0];
            const uint8_t *data = pixels.bytes;
            HARNESS_CHECK(!data[3] && !data[pixels.length-1]);
            if (pass && [previous[pane] isEqual:pixels])
                HARNESS_FAIL(@"%@ pane %d did not respond to pass %d", shader.name, pane, pass);
            previous[pane] = pixels;
        }
    }
}

static void checkFilmBars(void) {
    SGShaderPortSpot tab = SGShaderPortSpotTabBar;
    NSArray *saved = sg_library;
    SGShaderPortSetPick(tab, @"retrine.tab.sheen");
    int linked = 0, custom = 0;
    for (SGVisualMode mode = SGModeNormal; mode < SGModeCount; ++mode) @autoreleasepool {
        sg_modeAtLaunch = mode;
        const SGCinemaStyle *style = SGModeCinema(mode);
        if (!style) {
            HARNESS_CHECK([SGShaderPortPickIdentifier(tab) isEqual:@"retrine.tab.sheen"]);
            continue;
        }
        sg_library = scan();
        NSUInteger bundled = 0;
        for (SGPortShader *s in SGShaderPortShadersForSpot(tab)) if (s.bundledTabEffect) bundled++;
        SGPortShader *pick = SGShaderPortPick(tab);
        HARNESS_CHECK(pick.bundledTabEffect && pick.pairedBar);
        if (SGModeFilmStyle(mode)) {
            ++custom;
            HARNESS_CHECK([pick.name isEqual:style->film] && bundled == 14);
            checkFilmMotion(pick);
        } else {
            ++linked;
            NSString *expected = mode == SGModeNightCity ? @"retrine.tab.city" :
                mode == SGModePeriapsis ? @"retrine.tab.periapsis" : @"retrine.tab.rain";
            HARNESS_CHECK([pick.identifier isEqual:expected] && bundled == 13);
        }
        SGShaderPortSetPick(tab, nil);
        HARNESS_CHECK(!SGShaderPortPick(tab));
        sg_modeAtLaunch = SGModeNormal;
        HARNESS_CHECK([SGShaderPortPickIdentifier(tab) isEqual:@"retrine.tab.sheen"]);
        sg_modeAtLaunch = mode;
        HARNESS_CHECK(!SGShaderPortPick(tab));
        SGShaderPortSetPick(tab, @"retrine.tab.echo");
        HARNESS_CHECK([SGShaderPortPick(tab).identifier isEqual:@"retrine.tab.echo"]);
        SGShaderPortSetPick(tab, pick.identifier);
        HARNESS_CHECK(SGShaderPortPick(tab) == pick);
    }
    sg_modeAtLaunch = SGModeNormal;
    sg_library = saved;
    HARNESS_CHECK(linked == 3 && custom == 17);
    SGShaderPortSetPick(tab, nil);
}

static void checkCinemaShadersAndLoops(void) {
    SGShaderPortSpot player = SGShaderPortSpotPlayer;
    SGSetEnabled(SGKeyShaderPort, YES);
    NSMutableDictionary *cinema = [NSMutableDictionary dictionary];
    collect([resources.resourceURL URLByAppendingPathComponent:@"CinemaShaders" isDirectory:YES].URLByResolvingSymlinksInPath, YES, YES, cinema);
    NSSet<NSString *> *cinemaIDs = [NSSet setWithArray:[cinema.allValues valueForKey:@"identifier"]];
    NSUInteger films = 0, loops = 0;
    for (SGPortShader *scene in SGShaderPortShadersForSpot(player)) {
        if (![cinemaIDs containsObject:scene.identifier]) continue;
        SGShaderPortSetPick(player, scene.identifier);
        if (scene.bundledSceneVideo) {
            NSURL *clip = SGPortScenePlaybackURL(scene, nil);
            HARNESS_CHECK(scene.usesSceneVideo && clip.isFileURL && [clip isEqual:scene.bundledSceneVideo]);
            AVURLAsset *asset = [AVURLAsset URLAssetWithURL:clip options:nil];
            AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
            HARNESS_CHECK(asset.playable && track && ![asset tracksWithMediaType:AVMediaTypeAudio].count);
            HARNESS_CHECK(CMTimeGetSeconds(asset.duration) > 0 && CMTimeGetSeconds(asset.duration) <= 30);
            HARNESS_CHECK(track.nominalFrameRate > 0 && track.nominalFrameRate <= 30.05);
            NSURL *custom = [root URLByAppendingPathComponent:@"manual.mov"];
            HARNESS_CHECK([SGPortScenePlaybackURL(scene, custom) isEqual:custom]);
            NSString *key = SGPortSceneVideoPreference(scene);
            SGSetEnabled(key, NO);
            HARNESS_CHECK(!SGPortScenePlaybackURL(scene, nil));
            HARNESS_CHECK([SGPortScenePlaybackURL(scene, custom) isEqual:custom]);
            [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
            SGPrefsChanged();
            HARNESS_CHECK([SGPortScenePlaybackURL(scene, nil) isEqual:clip]);
            loops++;
        } else HARNESS_CHECK(!SGPortScenePlaybackURL(scene, nil));
        films++;
    }
    HARNESS_CHECK(films == 20 && loops == 6);
    SGShaderPortSetPick(player, nil);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyShaderPort];
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:[resources.resourceURL URLByAppendingPathComponent:@"CinemaShaders"] error:nil]);
}

static void checkPack(NSString *path) {
    resources = [NSBundle bundleWithURL:makeFolder(root, @"Retrine.bundle")];
    NSURL *pack = [resources.resourceURL URLByAppendingPathComponent:@"CloverShaders"];
    HARNESS_CHECK(pack && [NSFileManager.defaultManager createSymbolicLinkAtURL:pack
        withDestinationURL:[NSURL fileURLWithPath:path] error:nil]);
    checkColdPicks();
    NSMutableSet *images = [NSMutableSet set];
    NSUInteger visualisers = 0;
    for (SGPortShader *shader in SGShaderPortLibrary()) {
        if (shader.problem) HARNESS_FAIL(@"%@: %@", shader.name, shader.problem);
        if (shader.builtInPrism) continue;
        if (shader.spot == SGShaderPortSpotTabBar) {
            HARNESS_CHECK(shader.plates && shader.params.count);
            continue;
        }
        if (shader.bundledLyricVisualiser) {
            SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader];
            if (renderer.problem) HARNESS_FAIL(@"%@ pipeline: %@",shader.name,renderer.problem);
            HARNESS_CHECK(shader.backgroundPass && shader.linePass && renderer.wantsSound);
            HARNESS_CHECK(renderer.wantsWave == [shader.name isEqual:@"Trace"]);
            HARNESS_CHECK(renderer.wantsSpectrum != renderer.wantsWave);
            visualisers++;
        }
        if ([shader.identifier hasPrefix:@"builtin:"] && shader.spot == SGShaderPortSpotLockScreen) {
            HARNESS_CHECK(shader.lockStyle);
            continue;
        }
        if (shader.spot == SGShaderPortSpotLockScreen) {
            HARNESS_CHECK([shader.lockStyle[@"css"] length]);
        } else {
            BOOL line = shader.spot == SGShaderPortSpotLyrics;
            HARNESS_CHECK(shader.linePass == line);
            HARNESS_CHECK([shader.source containsString:line ? @"cloverLineVertex(" : @"cloverVertex("]);
            HARNESS_CHECK([shader.source containsString:line ? @"cloverLineFragment(" : @"cloverFragment("]);
        }
        for (NSURL *url in shader.imageFiles.allValues) {
            HARNESS_CHECK([url checkResourceIsReachableAndReturnError:nil]);
            [images addObject:url];
        }
    }
    HARNESS_CHECK(SGShaderPortShadersForSpot(SGShaderPortSpotPlayer).count == 184);
    HARNESS_CHECK(visualisers == 3);
    HARNESS_CHECK(SGShaderPortShadersForSpot(SGShaderPortSpotLyrics).count == 40);
    HARNESS_CHECK(SGShaderPortShadersForSpot(SGShaderPortSpotLockScreen).count == 33);
    HARNESS_CHECK(images.count == 46 && SGShaderPortFontFiles().count == 46);
    NSLog(@"Bundled pack: 183 Player, 36 Lyrics, 27 Lock Screen, 46 images, 46 fonts");
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:pack error:nil]);
}

static void checkRoots(void) {
    SGShaderPortSpot player = SGShaderPortSpotPlayer;
    SGShaderPortSetPick(player, @"Same");
    HARNESS_CHECK(!SGShaderPortPick(player) && [SGShaderPortPickName(player) isEqual:@"Same (missing)"]);
    NSString *legacy = legacyFolder, *current = @"CloverShaders";
    HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:[root URLByAppendingPathComponent:legacy].path]);
    HARNESS_CHECK([SGShaderPortImportDir() isEqual:[root URLByAppendingPathComponent:current].path]);
    app = [NSBundle bundleWithURL:makeFolder(root, @"Host.bundle")];
    NSArray *bases = @[resources.resourceURL, app.resourceURL, resources.resourceURL, app.resourceURL, root, root];
    NSArray *names = @[legacy, legacy, current, current, legacy, current];
    NSMutableSet *expected = [NSMutableSet set];
    for (NSUInteger i = 0; i < bases.count; i++) {
        NSURL *dir = makeFolder(bases[i], names[i]);
        NSString *title = [NSString stringWithFormat:@"Source%lu", (unsigned long)i];
        NSURL *shader = [makeFolder(dir, @"Player") URLByAppendingPathComponent:@"Same.metal"];
        HARNESS_CHECK([@"vertex fragment" writeToURL:shader atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        NSData *sidecar = [NSJSONSerialization dataWithJSONObject:@{@"name":title} options:0 error:nil];
        HARNESS_CHECK([sidecar writeToURL:[shader.URLByDeletingPathExtension URLByAppendingPathExtension:@"json"] atomically:YES]);
        NSURL *fonts = makeFolder(dir, @"Fonts/Family");
        NSURL *unique = [fonts URLByAppendingPathComponent:[title stringByAppendingPathExtension:@"otf"]];
        NSURL *shared = [fonts URLByAppendingPathComponent:@"Family.ttf"];
        HARNESS_CHECK([sidecar writeToURL:unique atomically:YES] && [sidecar writeToURL:shared atomically:YES]);
        [expected addObject:unique.URLByResolvingSymlinksInPath];
        [expected addObject:shared.URLByResolvingSymlinksInPath];
        SGShaderPortReloadLibrary();
        HARNESS_AWAIT(!SGShaderPortLibraryLoading());
        NSArray<SGPortShader *> *players = SGShaderPortShadersForSpot(SGShaderPortSpotPlayer);
        HARNESS_CHECK(players.count == 2 && [players.lastObject.name isEqual:title]);
        HARNESS_CHECK(SGShaderPortPick(player) == players.lastObject);
        NSArray *files = SGShaderPortFontFiles();
        HARNESS_CHECK(files.count == expected.count && [expected isEqual:[NSSet setWithArray:[files valueForKey:@"URLByResolvingSymlinksInPath"]]]);
        [expected removeObject:shared.URLByResolvingSymlinksInPath];
    }
    NSURL *broken = [root URLByAppendingPathComponent:@"CloverShaders/Player/Same.metal"];
    HARNESS_CHECK([@"vertex" writeToURL:broken atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    unsigned before = atomic_load(&rootReads);
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, @"builtin:lyrics");
    holdScan = dispatch_semaphore_create(0);
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(atomic_load(&rootReads) > before);
    __block BOOL delivered = NO;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    __block NSUInteger changes = 0;
    id observer = [center addObserverForName:SGShaderPortDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        HARNESS_CHECK(NSThread.isMainThread);
        changes++;
    }];
    SGShaderPortWhenReady(^{
        HARNESS_CHECK(NSThread.isMainThread && !SGShaderPortPick(player));
        HARNESS_CHECK([SGShaderPortPickName(player) isEqual:@"Source5"]);
        delivered = YES;
    });
    dispatch_group_t group = dispatch_group_create();
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
    dispatch_group_async(group, queue, ^{ SGShaderPortReloadLibrary(); });
    dispatch_group_async(group, queue, ^{
        HARNESS_CHECK(!SGShaderPortPick(player) && SGShaderPortPick(SGShaderPortSpotLockScreen).lockStyle);
    });
    HARNESS_AWAIT(!dispatch_group_wait(group, DISPATCH_TIME_NOW));
    dispatch_semaphore_signal(holdScan);
    HARNESS_AWAIT(atomic_load(&rootReads) == before + 2);
    HARNESS_CHECK(!delivered && SGShaderPortLibraryLoading());
    dispatch_semaphore_signal(holdScan);
    HARNESS_AWAIT(delivered && !SGShaderPortLibraryLoading());
    [center removeObserver:observer];
    HARNESS_CHECK(changes == 1);
    holdScan = nil;
    HARNESS_CHECK(SGShaderPortShadersForSpot(player).count == 1);
    SGShaderPortSetPick(player, nil);
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, nil);
    HARNESS_CHECK([@"vertex fragment" writeToURL:broken atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    NSLog(@"Shader and font precedence passed across six roots; broken override and concurrent reload passed");
}

static void checkCardImport(void) {
    NSURL *file = [root URLByAppendingPathComponent:@"Card.json"];
    NSMutableDictionary *style = [@{@"id":@"sample", @"engine":@1, @"css":@"body{color:white;}"} mutableCopy];
    SGPortShader *(^readCard)(void) = ^{
        NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"style":style} options:NSJSONWritingSortedKeys error:nil];
        HARNESS_CHECK([data writeToURL:file atomically:YES]);
        SGPortShader *card = SGShaderPortRead(file, SGShaderPortSpotLockScreen);
        HARNESS_CHECK(card.lockStyle && !card.problem);
        return card;
    };
    HARNESS_CHECK([readCard().identifier isEqual:@"style:sample"]);
    style[@"css"] = @"body{color:blue;}";
    HARNESS_CHECK([readCard().lockStyle[@"css"] isEqual:@"body{color:blue;}"]);
}

static id failPipeline(id device, SEL sel, MTLRenderPipelineDescriptor *descriptor, MTLPipelineOption options,
                       MTLRenderPipelineReflection **reflection, NSError **error) {
    if (error) *error = [NSError errorWithDomain:MTLLibraryErrorDomain code:MTLLibraryErrorInternal userInfo:nil];
    return nil;
}

static NSURL *clipFor(SGPortShader *shader, SGShaderPortFeed *feed, BOOL allowRender) {
    __block BOOL finished = NO;
    __block NSURL *result;
    SGShaderPortLockClip(shader, feed, allowRender, ^(NSURL *file) { result = file; finished = YES; });
    HARNESS_AWAIT(finished);
    if (allowRender || result) HARNESS_CHECK(result && [NSFileManager.defaultManager fileExistsAtPath:result.path]);
    return result;
}

@interface MovieFixture : SGScenePicker
@property (atomic) NSNumber *saved;
@end
@implementation MovieFixture
- (void)finish:(BOOL)ok { self.saved = @(ok); }
@end

static BOOL pickSceneCopy(SGPortShader *scene, NSURL *file) {
    MovieFixture *picker = [MovieFixture new];
    picker.shader = scene;
    FixtureFiles *files = [FixtureFiles new];
    [picker documentPicker:(id)files didPickDocumentsAtURLs:@[file]];
    HARNESS_AWAIT(picker.saved);
    HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:file.path]);
    return picker.saved.boolValue;
}

static void checkSceneMovie(NSURL *source) {
    SGPortShader *scene = [SGPortShader new];
    scene.spot = SGShaderPortSpotPlayer;
    scene.manifest = @{@"sceneClip":@YES};
    scene.identifier = @"workshop:local";
    HARNESS_CHECK(!scene.usesSceneVideo);
    scene.workshop = YES;
    HARNESS_CHECK(scene.usesSceneVideo && !SGPortSceneVideoURL(scene));
    NSURL *file = [root URLByAppendingPathComponent:@"replacement.mp4"];
    HARNESS_CHECK([NSFileManager.defaultManager copyItemAtURL:source toURL:file error:nil]);
    HARNESS_CHECK(pickSceneCopy(scene,file));
    NSURL *movie = SGPortSceneVideoURL(scene);
    HARNESS_CHECK(movie && [movie.path hasPrefix:root.path]);
    AVURLAsset *exported = [AVURLAsset URLAssetWithURL:movie options:nil];
    HARNESS_CHECK(![exported tracksWithMediaType:AVMediaTypeAudio].count);
    HARNESS_CHECK([exported tracksWithMediaType:AVMediaTypeVideo].count == 1 && exported.playable);
    AVMutableComposition *rotated = [AVMutableComposition composition];
    AVMutableCompositionTrack *track = [rotated addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
    AVAssetTrack *video = [exported tracksWithMediaType:AVMediaTypeVideo].firstObject;
    CMTimeRange excerpt = CMTimeRangeMake(video.timeRange.start, CMTimeMake(2,1));
    HARNESS_CHECK([track insertTimeRange:excerpt ofTrack:video atTime:kCMTimeZero error:nil]);
    track.preferredTransform = CGAffineTransformMake(0,1,-1,0,video.naturalSize.height,0);
    AVAssetExportSession *session = [[AVAssetExportSession alloc] initWithAsset:rotated presetName:AVAssetExportPresetPassthrough];
    file = [root URLByAppendingPathComponent:@"rotated.mp4"];
    session.outputURL = file;
    session.outputFileType = AVFileTypeMPEG4;
    __block BOOL ready = NO;
    [session exportAsynchronouslyWithCompletionHandler:^{ dispatch_async(dispatch_get_main_queue(), ^{ ready = YES; }); }];
    HARNESS_AWAIT(ready);
    HARNESS_CHECK(session.status == AVAssetExportSessionStatusCompleted);
    AVAssetTrack *input = [[AVURLAsset URLAssetWithURL:file options:nil] tracksWithMediaType:AVMediaTypeVideo].firstObject;
    HARNESS_CHECK(!CGAffineTransformIsIdentity(input.preferredTransform));
    HARNESS_CHECK(pickSceneCopy(scene,file));
    AVURLAsset *replacement = [AVURLAsset URLAssetWithURL:movie options:nil];
    AVAssetTrack *result = [replacement tracksWithMediaType:AVMediaTypeVideo].firstObject;
    HARNESS_CHECK(replacement.playable && CMTimeGetSeconds(replacement.duration) == 2);
    HARNESS_CHECK(result && CGAffineTransformIsIdentity(result.preferredTransform));
    NSData *original = [NSData dataWithContentsOfURL:movie];
    HARNESS_CHECK([NSData.data writeToURL:file atomically:YES]);
    HARNESS_CHECK(!pickSceneCopy(scene,file));
    HARNESS_CHECK([@"broken" writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    HARNESS_CHECK(!pickSceneCopy(scene,file));
    HARNESS_CHECK([original isEqual:[NSData dataWithContentsOfURL:movie]]);
    SGPortRemoveSceneVideo(scene);
    HARNESS_CHECK(!SGPortSceneVideoURL(scene));
}

static NSData *drawRail(SGPortRenderer *r, id<MTLTexture> target, SGPortFrame frame) {
    id<MTLCommandBuffer> cmd = [r draw:frame into:target opaque:NO];
    [cmd commit]; [cmd waitUntilCompleted];
    HARNESS_CHECK(cmd.status == MTLCommandBufferStatusCompleted);
    NSMutableData *pixels = [NSMutableData dataWithLength:target.width*target.height*4];
    [target getBytes:pixels.mutableBytes bytesPerRow:target.width*4 fromRegion:MTLRegionMake2D(0,0,target.width,target.height) mipmapLevel:0];
    return pixels;
}

static void checkRailImport(void) {
    SGShaderPortSpot spot = SGShaderPortSpotTabBar;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    HARNESS_CHECK(!SGShaderPortPick(spot));
    [defaults setBool:YES forKey:SGKeyShaderPortAmbience];
    SGPortShader *prism = SGShaderPortPick(spot);
    HARNESS_CHECK(prism.builtInPrism && prism.plates == SGPlateBehind);
    NSURL *dir = makeFolder(root,@"CloverShaders/TabBar");
    NSURL *file = [dir URLByAppendingPathComponent:@"Side.metal"];
    NSURL *sidecar = [dir URLByAppendingPathComponent:@"Side.json"];
    HARNESS_CHECK([prism.source writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    HARNESS_CHECK(SGShaderPortRead(file,spot).plates == SGPlateBehind);
    HARNESS_CHECK([@"{\"layers\":[\"glass\",\"front\"]}" writeToURL:sidecar atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    HARNESS_CHECK(SGShaderPortRead(file,spot).plates == (SGPlateGlass|SGPlateFront));
    HARNESS_CHECK([@"{\"layers\":[\"bad\"]}" writeToURL:sidecar atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    HARNESS_CHECK(SGShaderPortRead(file,spot).problem.length);
    NSURL *package = [root URLByAppendingPathComponent:@"Workshop.json"];
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"shader":@{@"id":@"sample", @"msl":prism.source,
        @"manifest":@{@"kind":@"tabbar",@"layers":@[@"glass"]}}} options:0 error:nil];
    HARNESS_CHECK([data writeToURL:package atomically:YES]);
    NSString *problem = nil;
    SGPortShader *imported = installFile(package, NO, &problem);
    if (!imported) HARNESS_FAIL(@"Workshop bar import: %@",problem);
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    SGShaderPortSetPick(spot, imported.identifier);
    HARNESS_CHECK(SGShaderPortPick(spot).plates == SGPlateGlass);
    SGShaderPortSetPick(spot, nil);
    HARNESS_CHECK(!SGShaderPortPick(spot) && ![defaults boolForKey:SGKeyShaderPortAmbience]);
    NSURL *standalone = [root URLByAppendingPathComponent:@"Window.metal"];
    HARNESS_CHECK([prism.source writeToURL:standalone atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    SGModPage *picker = (SGModPage *)SGShaderPortBarRow().page();
    SGModRow *action = picker.sections.firstObject.rows.lastObject;
    HARNESS_CHECK([action.title isEqual:@"Import shader from Files"]);
    action.action();
    HARNESS_CHECK(filesPicker.delegate);
    [filesPicker.delegate documentPicker:(id)filesPicker didPickDocumentsAtURLs:@[standalone]];
    HARNESS_AWAIT([[picker.sections.lastObject.rows valueForKey:@"title"] containsObject:@"Window"]);
    filesPicker = nil;
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    SGShaderPortSetPick(spot, @"Window");
    HARNESS_CHECK(SGShaderPortPick(spot).plates == SGPlateBehind);
    HARNESS_CHECK(![[SGShaderPortShadersForSpot(SGShaderPortSpotPlayer) valueForKey:@"identifier"] containsObject:@"Window"]);
    SGShaderPortSetPick(spot,nil);
    for (SGPortShader *shader in SGShaderPortShadersForSpot(spot)) {
        if (!shader.bundledTabEffect) continue;
        SGPortRenderer *r = [[SGPortRenderer alloc] initWithShader:shader];
        if (r.problem) HARNESS_FAIL(@"%@ pipeline: %@",shader.name,r.problem);
        MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:128 height:32 mipmapped:NO];
        d.storageMode = MTLStorageModeShared;
        d.usage = MTLTextureUsageRenderTarget;
        id<MTLTexture> target = [r.device newTextureWithDescriptor:d];
        for (int i=0;i<3;i++) if (shader.plates & (1<<i)) {
            SGPortFrame frame = {.size={128,32},.scale=1,.bass=.8,
                .rail={.rect={0,0,128,32},.plane=i,.fold=.5,.selection={1,2,.4,.6},.press={64,16,1,.1}}};
            SGShaderPortFeed *palette = [SGShaderPortFeed new];
            palette.barPrimary = UIColor.redColor;
            palette.barSecondary = UIColor.blueColor;
            [r takeFeed:palette];
            r.backdrop = [r.device newTextureWithDescriptor:d];
            frame.miniRect = (simd_float4){0,40,128,32};
            frame.barHits = (simd_float4){.75,.6,.45,0};
            frame.rail.corners.x = frame.miniRadius = 16;
            frame.beat = .8;
            id<MTLCommandBuffer> cmd = [r draw:frame into:target opaque:NO];
            [cmd commit]; [cmd waitUntilCompleted];
            HARNESS_CHECK(cmd.status == MTLCommandBufferStatusCompleted);
            uint32_t pixels[128*32];
            [target getBytes:pixels bytesPerRow:128*4 fromRegion:MTLRegionMake2D(0,0,128,32) mipmapLevel:0];
            BOOL lit = NO;
            for (int p=0;p<128*32;p++) lit |= pixels[p] != 0;
            HARNESS_CHECK(lit);
            uint32_t mini[128*32];
            [r.backdrop getBytes:mini bytesPerRow:128*4 fromRegion:MTLRegionMake2D(0,0,128,32) mipmapLevel:0];
            if (!memcmp(mini,pixels,sizeof mini))
                HARNESS_FAIL(@"%@ drew identical glass viewports (center 0x%08x)", shader.name, mini[16*128+64]);
            BOOL visible = NO;
            for (int p=0;p<128*32;p++) visible |= mini[p] != 0;
            HARNESS_CHECK(visible);
            r.backdrop = nil;
            frame.miniRect = (simd_float4){0};
            cmd = [r draw:frame into:target opaque:NO];
            [cmd commit]; [cmd waitUntilCompleted];
            HARNESS_CHECK(cmd.status == MTLCommandBufferStatusCompleted);
            if ([shader.identifier isEqual:@"retrine.tab.metaballs"]) {
                // The native selection lens punches out the middle 52 pixels of this 32-pixel-high glass.
                frame.rail.selection = (simd_float4){0,1,2,.5};
                cmd = [r draw:frame into:target opaque:NO];
                [cmd commit]; [cmd waitUntilCompleted];
                HARNESS_CHECK(cmd.status == MTLCommandBufferStatusCompleted);
                uint32_t outside;
                [target getBytes:&outside bytesPerRow:4 fromRegion:MTLRegionMake2D(91,16,1,1) mipmapLevel:0];
                HARNESS_CHECK(outside >> 24);
            }
        }
        if (!shader.usesPress) continue;
        NSMutableSet<NSData *> *planes = [NSMutableSet set];
        for (int i=0;i<3;i++) {
            SGPortFrame rest = {.size={128,32},.scale=1,.time=1,
                .rail={.rect={0,0,128,32},.corners={16,16,16,16},.plane=i,.origin=.2,.selection={1,2,10000,.6},.press={64,16,0,10000}}};
            SGPortFrame pressed = rest, switching = rest;
            pressed.rail.press = (simd_float4){64,16,1,.1};
            switching.rail.selection.z = .2;
            NSData *idle = drawRail(r,target,rest);
            if ([drawRail(r,target,pressed) isEqual:idle]) HARNESS_FAIL(@"%@ plane %d ignores railPress", shader.name, i);
            if ([drawRail(r,target,switching) isEqual:idle]) HARNESS_FAIL(@"%@ plane %d ignores railSelection", shader.name, i);
            [planes addObject:idle];
        }
        if (planes.count != 3) HARNESS_FAIL(@"%@ draws the same on two of its planes", shader.name);
    }
}

static void checkInputs(void) {
    SGPortContacts *contacts = [SGPortContacts new];
    CGSize size = CGSizeMake(100,200);
    [contacts update:@1 phase:UITouchPhaseBegan point:CGPointMake(10,40) at:1];
    HARNESS_CHECK([contacts frameAt:1 size:size].newDowns == 1);
    [contacts submitted];
    HARNESS_CHECK(![contacts frameAt:1.5 size:size].newDowns);
    [contacts update:@2 phase:UITouchPhaseBegan point:CGPointMake(30,40) at:2];
    [contacts update:@2 phase:UITouchPhaseMoved point:CGPointMake(50,40) at:3];
    SGPortContactFrame down = [contacts frameAt:4 size:size];
    HARNESS_CHECK(down.downCount == 2 && down.newDowns == 1);
    HARNESS_CHECK(down.count == 2 && down.pinch == 2 && down.times[0].x == 3 && down.times[1].x == 2);
    HARNESS_CHECK(down.touches[1].x == .5 && down.touches[1].z == 2 && down.touches[1].w > 0);
    [contacts update:@1 phase:UITouchPhaseEnded point:CGPointMake(10,40) at:5];
    SGPortContactFrame endedFresh = [contacts frameAt:5.1 size:size];
    HARNESS_CHECK(endedFresh.touches[0].z == 3);
    SGPortContactFrame single = [contacts frameAt:6 size:size];
    HARNESS_CHECK(single.count == 1 && single.pinch == 1 && single.touches[1].x == .5 && single.touches[0].z == 0);
    [contacts update:@2 phase:UITouchPhaseCancelled point:CGPointMake(50,40) at:7];
    HARNESS_CHECK([contacts frameAt:8 size:size].count == 0);
    [contacts update:@3 phase:UITouchPhaseBegan point:CGPointMake(25,40) at:9];
    [contacts update:@3 phase:UITouchPhaseBegan point:CGPointMake(25,40) at:9.1];
    SGPortContactFrame zeroSized = [contacts frameAt:10 size:CGSizeZero];
    HARNESS_CHECK(zeroSized.count == 1 && zeroSized.downCount == 3 && isfinite(zeroSized.touches[0].x) && zeroSized.touches[0].x == 0);
    HARNESS_CHECK([contacts frameAt:10 size:size].touches[0].x == .25);
    UIView *host = [[UIView alloc] initWithFrame:(CGRect){CGPointZero,size}];
    UIButton *play = [[UIButton alloc] initWithFrame:CGRectMake(25,100,50,50)];
    play.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
    [host addSubview:play];
    UIButton *customize = [[UIButton alloc] initWithFrame:CGRectMake(10,10,20,20)];
    customize.accessibilityIdentifier = @"retrine.player.customize";
    [host addSubview:customize];
    UIView *chorus = [[UIView alloc] initWithFrame:CGRectMake(40,10,30,20)];
    chorus.accessibilityIdentifier = @"retrine.player.chorus";
    [host addSubview:chorus];
    SGRShaderLayout *layout = [SGRShaderLayout new];
    [layout collect:host];
    SGPortFrame zeroFrame = {.size=CGSizeZero,.scale=1};
    [layout sample:host frame:&zeroFrame];
    HARNESS_CHECK(!zeroFrame.states[10].x);
    SGPortFrame frame = {.size=size,.scale=1,.playing=YES};
    [layout sample:host frame:&frame];
    HARNESS_CHECK(frame.rects[10].x == .25 && frame.rects[10].y == .25 && frame.rects[10].z == .5 && frame.states[10].z == 1);
    HARNESS_CHECK(frame.states[23].x == 1 && frame.states[24].x == 1);
    HARNESS_CHECK(!frame.rects[1].z && !frame.states[6].x);
    play.hidden = YES;
    frame = (SGPortFrame){.size=size,.scale=1};
    [layout sample:host frame:&frame];
    HARNESS_CHECK(!frame.rects[10].z && !frame.states[10].x);
    UIView *cell = [[UIView alloc] initWithFrame:host.bounds];
    UIView *cover = [[UIView alloc] initWithFrame:CGRectMake(25,50,50,50)];
    UIView *disc = [[UIView alloc] initWithFrame:CGRectMake(40,50,50,50)];
    [host addSubview:cell];
    [cell addSubview:disc];
    [cell addSubview:cover];
    [layout bind:cover slot:0];
    for (UIView *replacement in @[cell, cover]) {
        replacement.layer.mask = [SGRShaderCoverMask layer];
        frame = (SGPortFrame){.size=size,.scale=1};
        [layout sample:host frame:&frame];
        HARNESS_CHECK(frame.states[0].x && frame.rects[0].z == .5 && frame.focusX == .5 &&
                      frame.focusY == .625 && frame.focusRadius == .5 && !CGRectIsNull(SGRShaderVisibleRect(disc,host)));
        replacement.layer.mask = nil;
    }
    cell.layer.mask = [CALayer layer];
    HARNESS_CHECK(CGRectIsNull(SGRShaderVisibleRect(cover,host)));
    cell.layer.mask = [SGRShaderCoverMask layer];
    cell.alpha = 0;
    HARNESS_CHECK(CGRectIsNull(SGRShaderVisibleRect(cover,host)));
    cell.alpha = 1;
    cell.clipsToBounds = YES;
    cell.frame = CGRectMake(0,0,100,25);
    HARNESS_CHECK(CGRectIsNull(SGRShaderVisibleRect(cover,host)));
}

static void checkUniforms(void) {
    SGPortShader *shader = [SGPortShader new];
    shader.source = @"#include <metal_stdlib>\nusing namespace metal;\n"
        "struct U { float4 railPress, railSelection; float railFold, railPlane, discReady, logoReady, downCount, newDowns;"
        "float4 elementRects[32], elementStates[32], touches[4], touchTimes[4]; int tapElement; float pinch; };"
        "vertex float4 port_vertex(uint i [[vertex_id]]) { return float4(float2((i<<1)&2u,i&2u)*2-1,0,1); }"
        "fragment float4 port_fragment(constant U& u [[buffer(0)]], float4 p [[position]],"
        "texture2d<float> cloverDiscTexture [[texture(8)]],texture2d<float> cloverLogoTexture [[texture(10)]]) {"
        "if(p.x<1) return float4(u.railPress.z*u.newDowns,u.railSelection.y/4,u.railFold,u.railPlane*u.downCount/4);"
        "if(p.x<2) return float4(u.discReady,u.logoReady,cloverDiscTexture.read(uint2(0)).r,cloverLogoTexture.read(uint2(0)).r);"
        "if(p.x<3) return float4(u.elementRects[10].x,u.elementStates[10].x,u.tapElement==10?1.f:0.f,u.elementStates[10].y);"
        "return float4(u.touches[1].x,u.touchTimes[1].x,u.pinch/2,u.railPress.x/100); }";
    SGPortRenderer *r = [[SGPortRenderer alloc] initWithShader:shader];
    if (r.problem) HARNESS_FAIL(@"Input probe: %@",r.problem);
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:4 height:1 mipmapped:NO];
    d.storageMode = MTLStorageModeShared;
    d.usage = MTLTextureUsageRenderTarget;
    id<MTLTexture> target = [r.device newTextureWithDescriptor:d];
    SGPortFrame frame = {.size={4,1},.scale=1,.tapCount=1,.tapX=.5,.tapY=.5,
        .rail={.plane=2,.fold=.5,.press={25,0,1,.1},.selection={1,3,.25,.8}}};
    frame.rects[10] = (simd_float4){.25,.25,.5,.5};
    frame.states[10].x = 1;
    frame.contacts.count = 2;
    frame.contacts.downCount = 2;
    frame.contacts.newDowns = 1;
    frame.contacts.pinch = 1.5;
    frame.contacts.touches[1] = (simd_float4){.5,.5,2,0};
    frame.contacts.times[1].x = .25;
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 1;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4,4) format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *ctx) { [UIColor.whiteColor setFill]; UIRectFill(CGRectMake(0,0,4,4)); }];
    for (int i=0; i<2; i++) {
        [r takeDisc:i ? nil : image logo:i ? nil : image];
        id<MTLCommandBuffer> cmd = [r draw:frame into:target opaque:NO];
        [cmd commit]; [cmd waitUntilCompleted];
        HARNESS_CHECK(cmd.status == MTLCommandBufferStatusCompleted);
        uint32_t pixels[4];
        [target getBytes:pixels bytesPerRow:16 fromRegion:MTLRegionMake2D(0,0,4,1) mipmapLevel:0];
        HARNESS_CHECK(pixels[0] == 0xffffbf80 && pixels[1] == (i ? 0 : 0xffffffff));
        HARNESS_CHECK(pixels[2] == 0xff40ffff && pixels[3] == 0x408040bf);
    }
}

static void checkZip(void) {
    NSData *(^archive)(NSString *) = ^NSData *(NSString *name) {
        return [NSData dataWithContentsOfURL:[root URLByAppendingPathComponent:name]];
    };
    NSString *problem = nil;
    HARNESS_CHECK(!CloverInstallPack(archive(@"draft.zip"), &problem) && !problem);
    NSData *whole = archive(@"whole.zip");
    HARNESS_CHECK(!CloverInstallPack([whole subdataWithRange:NSMakeRange(0, whole.length/2)], &problem) && problem.length);
    HARNESS_CHECK(!CloverInstallPack(archive(@"heavy.zip"), &problem) && [problem containsString:@"64 MB"]);
    SGShaderPortSpot spot = SGShaderPortSpotPlayer;
    SGModPage *picker = (SGModPage *)SGShaderPortSections()[1].rows.firstObject.page();
    NSUInteger generation = SGShaderPortImports();
    SGShaderPortSections()[2].rows.firstObject.action();
    HARNESS_CHECK(filesPicker.delegate);
    NSURL *url = [root URLByAppendingPathComponent:@"whole.zip"];
    [filesPicker.delegate documentPicker:(id)filesPicker didPickDocumentsAtURLs:@[url]];
    HARNESS_AWAIT([[picker.sections.lastObject.rows valueForKey:@"title"] containsObject:@"Pack one"]);
    HARNESS_CHECK(SGShaderPortImports() > generation && ![url checkResourceIsReachableAndReturnError:nil]);
    filesPicker = nil;
    SGShaderPortSetPick(spot, @"workshop:pack");
    SGPortShader *player = SGShaderPortPick(spot);
    SGModPage *params = (SGModPage *)picker.sections.firstObject.rows.firstObject.page();
    SGModRow *gain = params.sections.firstObject.rows.firstObject;
    HARNESS_CHECK(gain.number && gain.number() == .5);
    HARNESS_CHECK([[[NSString alloc] initWithContentsOfURL:player.imageFiles[@0] encoding:NSUTF8StringEncoding error:nil] isEqual:@"image"]);
    SGShaderPortSetPick(SGShaderPortSpotLyrics, @"workshop:pack");
    HARNESS_CHECK([[[NSString alloc] initWithContentsOfURL:SGShaderPortPick(SGShaderPortSpotLyrics).imageFiles[@0] encoding:NSUTF8StringEncoding error:nil] isEqual:@"lyrics"]);
    NSURL *newer = [root URLByAppendingPathComponent:@"newer.json"];
    HARNESS_CHECK([@"{\"shader\":{\"id\":\"pack\",\"msl\":\"vertex x fragment y\",\"manifest\":{\"images\":[{\"file\":\"cafe\\u0301.webp\",\"slot\":0}]}}}"
        writeToURL:newer atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    HARNESS_CHECK([SGShaderPortRead(newer,spot).imageFiles[@0] isEqual:player.imageFiles[@0]]);
    NSURL *link = [[player.imageFiles[@0] URLByDeletingLastPathComponent] URLByAppendingPathComponent:@"outside.webp"];
    HARNESS_CHECK([NSFileManager.defaultManager createSymbolicLinkAtURL:link withDestinationURL:newer error:nil]);
    HARNESS_CHECK([@"{\"shader\":{\"id\":\"pack\",\"msl\":\"vertex x fragment y\",\"manifest\":{\"images\":[{\"file\":\"outside.webp\",\"slot\":0}]}}}"
        writeToURL:newer atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    SGPortShader *unsafe = SGShaderPortRead(newer, spot);
    HARNESS_CHECK(unsafe.problem.length && !unsafe.imageFiles.count);
    NSURL *fonts = SGShaderPortFontFolders().firstObject;
    HARNESS_CHECK([[fonts URLByAppendingPathComponent:@"space-mono/OFL.txt"] checkResourceIsReachableAndReturnError:nil]);
    HARNESS_CHECK([[fonts URLByAppendingPathComponent:@"space-mono/SpaceMono-Regular.ttf"] checkResourceIsReachableAndReturnError:nil]);
    NSUInteger before = SGShaderPortLibrary().count;
    CloverPack *pack = CloverInstallPack(whole, &problem);
    HARNESS_CHECK(pack.player == 1 && pack.lyrics == 2 && pack.lockScreen == 1 && pack.tabBar == 1 && !pack.failed && !pack.problem);
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    HARNESS_CHECK(SGShaderPortLibrary().count == before);
    gain.setNumber(.75);
    HARNESS_CHECK(SGShaderPortPick(spot).params.firstObject.value == .75);
    params.sections.firstObject.rows.lastObject.action();
    HARNESS_CHECK(SGShaderPortPick(spot).params.firstObject.value == .5);
    problem = nil;
    HARNESS_CHECK(!CloverInstallPack(archive(@"incomplete.zip"), &problem) && [problem containsString:@"grain.webp"]);
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    SGPortShader *preserved = SGShaderPortPick(spot);
    HARNESS_CHECK([preserved.name isEqual:@"Pack one"] && preserved.imageFiles.count == 2);
    HARNESS_CHECK([[[NSString alloc] initWithContentsOfURL:preserved.imageFiles[@0] encoding:NSUTF8StringEncoding error:nil] isEqual:@"image"]);
    HARNESS_CHECK([[[NSString alloc] initWithContentsOfURL:preserved.imageFiles[@1] encoding:NSUTF8StringEncoding error:nil] isEqual:@"grain"]);
    NSFileManager *files = NSFileManager.defaultManager;
    HARNESS_CHECK([files createSymbolicLinkAtURL:[fonts URLByAppendingPathComponent:@"link"] withDestinationURL:root error:nil]);
    pack = CloverInstallPack(archive(@"stored.zip"), &problem);
    HARNESS_CHECK(pack.player == 5 && pack.failed == 5 && pack.problem.length);
    HARNESS_CHECK(![[fonts URLByAppendingPathComponent:@"invalid.ttf"] checkResourceIsReachableAndReturnError:nil]);
    HARNESS_CHECK(![[fonts.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"danger.txt"] checkResourceIsReachableAndReturnError:nil]);
    HARNESS_CHECK(![[root URLByAppendingPathComponent:@"outside.txt"] checkResourceIsReachableAndReturnError:nil]);
    HARNESS_CHECK([[fonts URLByAppendingPathComponent:@"ok/OFL.txt"] checkResourceIsReachableAndReturnError:nil]);
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    HARNESS_CHECK([SGShaderPortPick(spot).name isEqual:@"Updated"] && SGShaderPortLibrary().count == before + 4);
    SGShaderPortSetPick(spot, nil);
    SGShaderPortSetPick(SGShaderPortSpotLyrics, nil);
    pack = CloverInstallPack(archive(@"many.zip"), &problem);
    HARNESS_CHECK(pack.player == 300 && !pack.failed);
}

@interface SGPortGalleryPreviewEngine : NSObject
- (instancetype)initWithEligibility:(BOOL (^)(void))eligible;
- (UIImage *)cachedThumbnailForShader:(SGPortShader *)shader;
- (void)renderThumbnailForShader:(SGPortShader *)shader time:(float)time completion:(void (^)(UIImage *))completion;
@end

// The Catalyst command-line runner has no UIWindow.
@interface ForegroundGallery : SGCloverPicker
@end
@implementation ForegroundGallery
- (BOOL)previewEligible { return YES; }
@end

@interface SGCloverPicker (Harness)
- (void)requestPreview:(UICollectionViewCell *)cell time:(float)time;
@end

static SGPortShader *galleryDraft(NSString *identifier, NSString *color) {
    SGPortShader *shader = [SGPortShader new];
    shader.identifier = identifier;
    shader.source = [NSString stringWithFormat:@"#include <metal_stdlib>\nusing namespace metal;\n"
        "vertex float4 port_vertex(uint i [[vertex_id]]) { return float4(float2((i<<1)&2u,i&2u)*2-1,0,1); }\n"
        "fragment float4 port_fragment() { return float4(%@); }", color];
    return shader;
}

static void checkCancelledFrame(void) {
    __weak SGPortRenderer *released;
    @autoreleasepool {
        SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:galleryDraft(@"cancel", @"1,0,0,1")];
        released = renderer;
        MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
            width:1 height:1 mipmapped:NO];
        desc.usage = MTLTextureUsageRenderTarget;
        id<MTLTexture> target = [renderer.device newTextureWithDescriptor:desc];
        SGPortFrame frame = {.size={1,1}, .scale=1};
        NSProgress *job = [NSProgress discreteProgressWithTotalUnitCount:1];
        @autoreleasepool {
            id<MTLCommandBuffer> command = [renderer draw:frame into:target opaque:YES];
            HARNESS_CHECK(command);
            SGPortCancelPreparation(job);
            HARNESS_CHECK(!SGPortCommitPreparedCommand(command, job));
            HARNESS_CHECK(command.status == MTLCommandBufferStatusNotEnqueued);
        }
        NSMutableArray *pending = [NSMutableArray array];
        for (int i = 0; i < 3; i++) {
            id<MTLCommandBuffer> command = [renderer draw:frame into:target opaque:YES];
            HARNESS_CHECK(command);
            [pending addObject:command];
        }
        HARNESS_CHECK(![renderer beginFrame]);
        [pending removeAllObjects];
    }
    HARNESS_CHECK(!released);
}

static UIImage *galleryImage(SGPortGalleryPreviewEngine *engine, SGPortShader *shader) {
    __block BOOL finished = NO;
    __block UIImage *image;
    [engine renderThumbnailForShader:shader time:0 completion:^(UIImage *result) {
        image = result;
        finished = YES;
    }];
    HARNESS_AWAIT(finished);
    return image;
}

static void drainGallery(SGPortGalleryPreviewEngine *engine) {
    __block BOOL drained = NO;
    dispatch_async([engine valueForKey:@"queue"], ^{
        dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    });
    HARNESS_AWAIT(drained);
}

static void checkGalleryPreviews(SGCloverPicker *picker) {
    BOOL (^visible)(void) = ^BOOL{ return YES; };
    SGPortGalleryPreviewEngine *engine = [[SGPortGalleryPreviewEngine alloc] initWithEligibility:visible];
    [picker setValue:engine forKey:@"previews"];
    SGPortShader *original = galleryDraft(@"workshop:same-name", @"1,0,0,1");
    SGPortShader *replacement = galleryDraft(original.identifier, @"0,0,1,1");
    UIImage *red = galleryImage(engine, original);
    HARNESS_CHECK(red && ![engine cachedThumbnailForShader:replacement]);
    UIImage *blue = galleryImage(engine, replacement);
    HARNESS_CHECK(blue && ![UIImagePNGRepresentation(red) isEqual:UIImagePNGRepresentation(blue)]);
    SGPortShader *bar = galleryDraft(original.identifier, @"1,0,0,1");
    bar.spot = SGShaderPortSpotTabBar;
    HARNESS_CHECK(![engine cachedThumbnailForShader:bar]);

    SGPortShader *broken = galleryDraft(@"workshop:invalid", @"not_a_color");
    HARNESS_CHECK(!galleryImage(engine, broken) && broken.problem);
    NSUInteger attempts = SGPortCompilation().preparations;
    [engine renderThumbnailForShader:broken time:1 completion:nil];
    drainGallery(engine);
    HARNESS_CHECK(SGPortCompilation().preparations == attempts);
    SGPortShader *fixed = galleryDraft(broken.identifier, @"0,1,0,1");
    withoutCommandQueue(^{ HARNESS_CHECK(!galleryImage(engine, fixed) && !fixed.problem); });
    HARNESS_CHECK(galleryImage(engine, fixed));

    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    attempts = SGPortCompilation().preparations;
    [engine renderThumbnailForShader:bar time:0 completion:^(UIImage *image) { HARNESS_FAIL(@"resigned preview delivered"); }];
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    drainGallery(engine);
    HARNESS_CHECK(![picker valueForKey:@"previews"] && SGPortCompilation().preparations == attempts);
    [picker viewWillDisappear:NO];

    engine = [[SGPortGalleryPreviewEngine alloc] initWithEligibility:visible];
    [engine renderThumbnailForShader:original time:0 completion:^(UIImage *image) { HARNESS_FAIL(@"stale draft delivered"); }];
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    drainGallery(engine);
    HARNESS_CHECK(![engine cachedThumbnailForShader:original]);

    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 1;
    CGSize size = CGSizeMake(1024, 1024);
    UIImage *large = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill];
        UIRectFill((CGRect){CGPointZero, size});
    }];
    NSURL *asset = [root URLByAppendingPathComponent:@"gallery.png"];
    HARNESS_CHECK([UIImagePNGRepresentation(large) writeToURL:asset atomically:YES]);
    ForegroundGallery *foreground = [[ForegroundGallery alloc] initWithTitle:@"Gallery" intro:nil sections:@[] footer:nil];
    foreground.searchText = @"zz_nonexistent_zz";
    [foreground loadViewIfNeeded];
    __weak SGPortRenderer *retained;
    @autoreleasepool {
        [foreground viewDidAppear:NO];
        engine = [foreground valueForKey:@"previews"];
        for (int i = 0; i < 7; i++) {
            SGPortShader *shader = galleryDraft([NSString stringWithFormat:@"large-%d", i], @"1,1,1,1");
            shader.imageFiles = @{@0:asset, @1:asset, @2:asset, @3:asset};
            HARNESS_CHECK(galleryImage(engine, shader));
        }
        NSDictionary *cache = [engine valueForKey:@"renderers"];
        id<MTLTexture> target = [engine valueForKey:@"target"];
        NSUInteger bytes = target.allocatedSize;
        for (SGPortRenderer *renderer in cache.allValues) {
            HARNESS_CHECK(renderer.previewTextureBytes >= 4 * 160 * 160 * 4 && renderer.previewTextureBytes < 1024 * 1024);
            bytes += renderer.previewTextureBytes;
        }
        HARNESS_CHECK(cache.count && bytes <= 2 * 1024 * 1024);
        retained = cache.allValues.firstObject;
        engine = nil;
    }
    HARNESS_CHECK(retained);
    [center postNotificationName:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    HARNESS_AWAIT(!retained);
    @autoreleasepool {
        UICollectionViewCell *cell = [[NSClassFromString(@"SGPortGalleryCardCell") alloc] initWithFrame:CGRectMake(0, 0, 160, 160)];
        [cell setValue:replacement forKey:@"shader"];
        [foreground requestPreview:cell time:0];
        UIImageView *preview = [cell valueForKey:@"preview"];
        HARNESS_AWAIT(preview.image);
        HARNESS_CHECK([UIImagePNGRepresentation(preview.image) isEqual:UIImagePNGRepresentation(blue)]);
        engine = [foreground valueForKey:@"previews"];
        NSDictionary *cache = [engine valueForKey:@"renderers"];
        retained = cache.allValues.firstObject;
        engine = nil;
    }
    HARNESS_CHECK(retained);
    [foreground viewWillDisappear:NO];
    HARNESS_AWAIT(!retained);
}

@interface SGPortBenchmarkController (Harness)
- (void)runTapped;
@end

static void checkM7BenchmarkAndGallery(void) {
    checkCancelledFrame();
    // Benchmark recommendation thresholds and real local Metal execution.
    HARNESS_CHECK(SGPortBenchmarkRecommendation(5.0, 9.0) == SGQuality);
    HARNESS_CHECK(SGPortBenchmarkRecommendation(14.0, 20.0) == SGBalanced);
    HARNESS_CHECK(SGPortBenchmarkRecommendation(25.0, 35.0) == SGBatterySaver);

    SGPortBenchmarkController *controller = [SGPortBenchmarkController new];
    __weak UIView *released;
    NSProgress *detached;
    @autoreleasepool {
        released = controller.view;
        [controller runTapped];
        detached = [controller valueForKey:@"job"];
        HARNESS_CHECK(detached && !detached.cancelled);
        controller.view = nil;
    }
    HARNESS_CHECK(!released);
    HARNESS_AWAIT(detached.cancelled && ![controller valueForKey:@"job"]);

    NSProgress *interrupted = SGPortRunBenchmark(6, nil, ^(SGPortBenchmarkResult *result, NSString *error) {
        HARNESS_FAIL(@"interrupted benchmark delivered");
    });
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    HARNESS_CHECK(interrupted.cancelled);
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];

    __block SGPortBenchmarkResult *benchResult = nil;
    __block NSString *benchError = nil;
    __block BOOL benchDone = NO;
    SGPortRunBenchmark(6, nil, ^(SGPortBenchmarkResult *result, NSString *error) {
        benchResult = result;
        benchError = error;
        benchDone = YES;
    });
    HARNESS_AWAIT(benchDone);
    HARNESS_CHECK(!benchError && benchResult && benchResult.averageMs > 0 && benchResult.p95Ms > 0 &&
                  benchResult.sustainedFPS > 0 && benchResult.sampleCount == 6);
    SGPortBenchmarkResult *saved = [SGPortBenchmarkResult lastSavedResult];
    HARNESS_CHECK(saved && saved.sampleCount == 6 && saved.recommendedMode == benchResult.recommendedMode);

    // Gallery favorites, collections, recents, search, and filters.
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults removeObjectForKey:SGKeyShaderPortFavorites];
    [defaults removeObjectForKey:SGKeyShaderPortCollections];
    [defaults removeObjectForKey:SGKeyShaderPortRecents];

    HARNESS_CHECK(!SGPortGalleryIsFavorite(@"builtin:prism"));
    HARNESS_CHECK(SGPortGalleryToggleFavorite(@"builtin:prism") && SGPortGalleryIsFavorite(@"builtin:prism"));
    NSString *cid = SGPortGalleryCreateCollection(@"Chill");
    HARNESS_CHECK(cid.length && SGPortGalleryCollections().count == 1);
    HARNESS_CHECK(SGPortGalleryRenameCollection(cid, @"Night"));
    HARNESS_CHECK([SGPortGalleryCollections().firstObject[@"name"] isEqualToString:@"Night"]);
    HARNESS_CHECK(SGPortGalleryToggleShaderInCollection(@"builtin:prism", cid));
    HARNESS_CHECK(SGPortGalleryCollectionContainsShader(cid, @"builtin:prism"));

    SGShaderPortSetPick(SGShaderPortSpotPlayer, @"builtin:prism");
    HARNESS_CHECK([SGPortGalleryRecents().firstObject isEqualToString:@"builtin:prism"]);

    NSArray<SGPortShader *> *playerShaders = SGShaderPortShadersForSpot(SGShaderPortSpotPlayer);
    HARNESS_CHECK(SGPortGalleryFilterShaders(playerShaders, SGPortGalleryFilterFavorites, nil, nil).count >= 1);
    HARNESS_CHECK(SGPortGalleryFilterShaders(playerShaders, SGPortGalleryFilterRecent, nil, nil).count >= 1);
    HARNESS_CHECK(SGPortGalleryFilterShaders(playerShaders, SGPortGalleryFilterBuiltIn, nil, nil).count >= 1);
    HARNESS_CHECK(SGPortGalleryFilterShaders(playerShaders, SGPortGalleryFilterAudio, nil, nil).count >= 1);
    HARNESS_CHECK(SGPortGalleryFilterShaders(playerShaders, SGPortGalleryFilterAll, cid, nil).count == 1);
    HARNESS_CHECK(SGPortGalleryFilterShaders(playerShaders, SGPortGalleryFilterAll, nil, @"prism").count >= 1);
    HARNESS_CHECK(SGPortGalleryFilterShaders(playerShaders, SGPortGalleryFilterAll, nil, @"zz_nonexistent_zz").count == 0);

    // Live gallery picker view controller preserves SGModPage sections contract and stays visible/interactive.
    SGCloverPicker *picker = (SGCloverPicker *)SGShaderPortSections()[1].rows.firstObject.page();
    HARNESS_CHECK([picker isKindOfClass:SGCloverPicker.class]);
    UIView *viewport = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    picker.view.frame = viewport.bounds;
    [viewport addSubview:picker.view];
    [viewport layoutIfNeeded];
    [picker.view layoutIfNeeded];
    HARNESS_CHECK(!picker.view.hidden && !picker.view.isHidden && picker.view.superview == viewport);
    HARNESS_CHECK(picker.displayedShaders.count >= 1);

    // Find horizontal chip bar and vertical shader grid inside the gallery hierarchy.
    __block UICollectionView *chipBar = nil;
    __block UICollectionView *gridView = nil;
    SGForEachView(picker.view, ^(UIView *v) {
        if (![v isKindOfClass:UICollectionView.class]) return;
        UICollectionView *cv = (UICollectionView *)v;
        UICollectionViewFlowLayout *fl = [cv.collectionViewLayout isKindOfClass:UICollectionViewFlowLayout.class]
            ? (UICollectionViewFlowLayout *)cv.collectionViewLayout : nil;
        if (fl.scrollDirection == UICollectionViewScrollDirectionHorizontal) chipBar = cv;
        else gridView = cv;
    });
    HARNESS_CHECK(chipBar && gridView && [chipBar isDescendantOfView:viewport] && [gridView isDescendantOfView:viewport]);
    CGRect chipFrame = [viewport convertRect:chipBar.bounds fromView:chipBar];
    CGRect gridFrame = [viewport convertRect:gridView.bounds fromView:gridView];
    HARNESS_CHECK(!CGRectIsEmpty(chipFrame) && CGRectContainsRect(viewport.bounds, chipFrame));
    HARNESS_CHECK(!CGRectIsEmpty(gridFrame) && CGRectContainsRect(viewport.bounds, gridFrame));

    // Hit-testing inside chip bar and grid reaches visible gallery views.
    UIView *chipHit = [viewport hitTest:CGPointMake(CGRectGetMidX(chipFrame), CGRectGetMidY(chipFrame)) withEvent:nil];
    UIView *gridHit = [viewport hitTest:CGPointMake(CGRectGetMidX(gridFrame), CGRectGetMidY(gridFrame)) withEvent:nil];
    HARNESS_CHECK(chipHit && !chipHit.hidden && [chipHit isDescendantOfView:chipBar]);
    HARNESS_CHECK(gridHit && !gridHit.hidden && [gridHit isDescendantOfView:gridView]);

    // "+ New collection" chip is last item in chipBar and must size wider than 80pt to fit its label.
    NSInteger chipCount = [chipBar.dataSource collectionView:chipBar numberOfItemsInSection:0];
    HARNESS_CHECK(chipCount > 1);
    NSIndexPath *newColIndex = [NSIndexPath indexPathForItem:chipCount - 1 inSection:0];
    id<UICollectionViewDelegateFlowLayout> chipDelegate = (id<UICollectionViewDelegateFlowLayout>)chipBar.delegate;
    CGSize newColSize = [chipDelegate collectionView:chipBar layout:chipBar.collectionViewLayout sizeForItemAtIndexPath:newColIndex];
    CGFloat expectedTextWidth = [@"+ New collection" sizeWithAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightMedium]}].width;
    HARNESS_CHECK(newColSize.width > 80.0 && newColSize.width >= ceil(expectedTextWidth) + 24.0);

    picker.activeFilter = SGPortGalleryFilterFavorites;
    [picker reloadGallery];
    HARNESS_CHECK(picker.displayedShaders.count >= 1);

    // Search-reveal regression: revealing rows before and after appear must not throw on 0-section tableView.
    [picker revealRowTitled:@"Off" identifier:nil];
    [picker viewWillAppear:NO];
    [picker viewDidAppear:NO];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    [picker revealRowTitled:@"Prism (built-in)" identifier:@"builtin:prism"];
    checkGalleryPreviews(picker);
    [picker.view removeFromSuperview];

    SGCloverPicker *lockPicker = (SGCloverPicker *)SGShaderPortSections()[1].rows.lastObject.page();
    HARNESS_CHECK([lockPicker isKindOfClass:SGCloverPicker.class]);
    lockPicker.view.frame = viewport.bounds;
    [viewport addSubview:lockPicker.view];
    [viewport layoutIfNeeded];
    [lockPicker revealRowTitled:@"Dim the whole artwork" identifier:SGKeyLockScreenDimArtwork];
    [lockPicker viewWillAppear:NO];
    [lockPicker viewDidAppear:NO];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    [lockPicker viewWillDisappear:NO];
    [lockPicker.view removeFromSuperview];

    HARNESS_CHECK(SGPortGalleryDeleteCollection(cid) && SGPortGalleryCollections().count == 0);
    SGPortGallerySetFavorite(@"builtin:prism", NO);
    HARNESS_CHECK(!SGPortGalleryIsFavorite(@"builtin:prism"));
    SGShaderPortSetPick(SGShaderPortSpotPlayer, nil);
}

@interface PaletteFixture : NSObject
@property(nonatomic) UIApplicationState applicationState;
@property(nonatomic, copy) NSString *URI, *trackTitle, *artistName;
@property(nonatomic, copy) NSDictionary *metadata;
@end
static PaletteFixture *fixture;
@implementation PaletteFixture
- (SPTPlayerTrack *)track { return (id)self; }
@end

@interface UIApplication (PaletteHost)
+ (UIApplication *)paletteHost;
@end
@implementation UIApplication (PaletteHost)
+ (UIApplication *)paletteHost { return (id)fixture; }
@end

static atomic_uint paletteDraws;
static void drawPaletteImage(CGContextRef context, CGRect rect, CGImageRef image) {
    HARNESS_CHECK(!NSThread.isMainThread);
    atomic_fetch_add(&paletteDraws, 1);
    CGContextDrawImage(context, rect, image);
}

#define sharedApplication paletteHost
#define CGContextDrawImage drawPaletteImage
#define SGRedesignedUI() NO
#import "Redesigned/ShaderPort/SGRShaderPlayer.m"
#undef SGRedesignedUI
#undef CGContextDrawImage
#undef sharedApplication

static UIImage *paletteImage;
static NSString *paletteID;
static SGShaderPortFeed *paletteFeed;
NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"PaletteFixtureArtwork";
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
SPTPlayerState *SGPlayerState(void) { return (id)fixture; }
NSString *SGURIString(id uri) { return uri; }
NSInteger SGRAccentRGB(void) { return 0; }
SGShaderPortFeed *SGShaderPortCurrentFeed(void) {
    HARNESS_CHECK(NSThread.isMainThread);
    return paletteFeed;
}
UIImage *SGRNowPlayingArtwork(NSString **track, NSString **identity) {
    HARNESS_CHECK(NSThread.isMainThread);
    if (track) *track = fixture.URI;
    if (identity) *identity = paletteID;
    return paletteImage;
}

static void drainPalette(void) {
    __block BOOL drained = NO;
    dispatch_async(paletteQueue, ^{
        dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    });
    HARNESS_AWAIT(drained);
}

static void checkPalette(UIImage *red, UIImage *blue) {
    fixture = [PaletteFixture new];
    fixture.URI = @"palette-track";
    paletteFeed = [SGShaderPortFeed new];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    SGSetEnabled(SGKeyShaderPort, YES);
    __block NSUInteger ready = 0;
    id token = [center addObserverForName:SGShaderPortPaletteReadyNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        HARNESS_CHECK(NSThread.isMainThread && [note.object isEqual:fixture.URI]);
        HARNESS_CHECK([paletteFeed.artworkID isEqual:paletteID] && paletteFeed.artwork == paletteImage);
        ready++;
    }];
    paletteImage = red;
    paletteID = @"first";
    [center postNotificationName:SGRNowPlayingArtworkDidChangeNotification object:nil];
    HARNESS_CHECK(paletteQueue != nil);
    paletteImage = blue;
    paletteID = @"replacement";
    [center postNotificationName:SGRNowPlayingArtworkDidChangeNotification object:nil];
    HARNESS_AWAIT(ready);
    HARNESS_CHECK(ready == 1 && [paletteFeed.trackURI isEqual:fixture.URI]);
    for (UIColor *color in @[paletteFeed.color0 ?: UIColor.clearColor, paletteFeed.color1 ?: UIColor.clearColor,
                             paletteFeed.color2 ?: UIColor.clearColor, paletteFeed.barPrimary ?: UIColor.clearColor]) {
        CGFloat r, g, b, a;
        HARNESS_CHECK([color getRed:&r green:&g blue:&b alpha:&a] && r < .01 && g < .01 && b > .99 && a == 1);
    }
    CGFloat r, g, b, a;
    HARNESS_CHECK([paletteFeed.barSecondary getRed:&r green:&g blue:&b alpha:&a] &&
                  fabs(r-.24) < .01 && fabs(g-.24) < .01 && b > .99);
    unsigned draws = atomic_load(&paletteDraws);
    HARNESS_CHECK(draws > 0);
    paletteImage = red;
    for (NSNumber *state in @[@(UIApplicationStateInactive), @(UIApplicationStateBackground)]) {
        fixture.applicationState = state.integerValue;
        paletteID = state.stringValue;
        [center postNotificationName:SGRNowPlayingArtworkDidChangeNotification object:nil];
        drainPalette();
        HARNESS_CHECK(ready == 1 && atomic_load(&paletteDraws) == draws);
    }
    fixture.applicationState = UIApplicationStateActive;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT(ready == 2);
    HARNESS_CHECK([paletteFeed.color0 getRed:&r green:&g blue:&b alpha:&a] && r > .99 && b < .01);
    draws = atomic_load(&paletteDraws);
    paletteID = @"disabled";
    [center postNotificationName:SGRNowPlayingArtworkDidChangeNotification object:nil];
    SGSetEnabled(SGKeyShaderPort, NO);
    [center postNotificationName:SGShaderPortDidChangeNotification object:nil];
    drainPalette();
    HARNESS_CHECK(atomic_load(&paletteDraws) > draws);
    HARNESS_CHECK(ready == 2 && !paletteFeed.artwork && !paletteFeed.trackURI && !paletteFeed.color0 && !paletteFeed.barPrimary);
    [center removeObserver:token];
    paletteFeed = nil;
    fixture = nil;
    paletteImage = nil;
    paletteID = nil;
}

int main(int argc, char **argv) { @autoreleasepool {
    if (argc != 8) return 2;
    root = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
    @autoreleasepool {
        NSURL *bundle = makeFolder(root, @"Retrine.bundle");
        for (int i=4; i<argc; i++) {
            NSURL *source = [NSURL fileURLWithPath:@(argv[i]) isDirectory:YES];
            HARNESS_CHECK([NSFileManager.defaultManager createSymbolicLinkAtURL:[bundle URLByAppendingPathComponent:source.lastPathComponent]
                withDestinationURL:source error:nil]);
        }
        checkPack(@(argv[3]));
        checkBarPicker([[NSURL fileURLWithPath:@(argv[5])].URLByDeletingLastPathComponent URLByAppendingPathComponent:@"ko.lproj"]);
        checkTabPreview();
        checkFilmBars();
        checkCinemaShadersAndLoops();
        checkRoots();
        checkCardImport();
        checkRailImport();
        checkInputs();
        checkUniforms();
        checkZip();
    }
    NSFileManager *manager = NSFileManager.defaultManager;
    NSURL *folder = [[NSURL fileURLWithPath:SGShaderPortImportDir()] URLByAppendingPathComponent:@"Player/Companion" isDirectory:YES];
    HARNESS_CHECK([manager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]);
    SGShaderPortFeed *feed = [SGShaderPortFeed new];
    feed.trackURI = @"fresh";
    NSURL *asset = [folder URLByAppendingPathComponent:@"image.png"];
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *image = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 4) format:format];
    feed.artwork = [image imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; UIRectFill(CGRectMake(0, 0, 4, 4));
    }];
    HARNESS_CHECK([UIImagePNGRepresentation(feed.artwork) writeToURL:asset atomically:YES]);
    feed.artworkID = @"old";
    feed.color0 = UIColor.redColor;
    NSMutableDictionary *package = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@(argv[2])]
        options:NSJSONReadingMutableContainers error:nil];
    package[@"shader"][@"manifest"][@"kind"] = @"lock_screen";
    package[@"shader"][@"manifest"][@"images"] = @[@{@"slot":@0, @"file":@"image.png"}];
    NSURL *source = [root URLByAppendingPathComponent:@"Companion.json"];
    HARNESS_CHECK([[NSJSONSerialization dataWithJSONObject:package options:0 error:nil] writeToURL:source atomically:YES]);
    NSURL *oldAsset = [makeFolder(root, [legacyFolder stringByAppendingPathComponent:@"Player/Companion"]) URLByAppendingPathComponent:@"image.png"];
    HARNESS_CHECK([manager moveItemAtURL:asset toURL:oldAsset error:nil]);
    HARNESS_CHECK([SGShaderPortRead(source, SGShaderPortSpotPlayer).imageFiles[@0] isEqual:oldAsset]);
    HARNESS_CHECK([manager copyItemAtURL:oldAsset toURL:asset error:nil]);
    NSString *problem = nil;
    SGPortShader *installed = installFile(source, NO, &problem);
    if (!installed) HARNESS_FAIL(@"install: %@", problem);
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, installed.identifier);
    SGPortShader *shader = SGShaderPortPick(SGShaderPortSpotLockScreen);
    HARNESS_CHECK([shader.imageFiles[@0] isEqual:asset]);
    HARNESS_CHECK(![manager fileExistsAtPath:SGMotionMadeFile(@"fresh").URLByDeletingLastPathComponent.path]);
    NSURL *leased = clipFor(shader, feed, YES);
    checkSceneMovie(leased);
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, @"builtin:prism");
    SGPortShader *loop = SGShaderPortPick(SGShaderPortSpotLockScreen);
    dispatch_block_t checkTransient = ^{
        __block BOOL finished = NO;
        SGShaderPortLockClip(loop, feed, YES, ^(NSURL *file) {
            HARNESS_CHECK(!file);
            finished = YES;
        });
        HARNESS_AWAIT(finished);
        HARNESS_CHECK(!loop.problem && SGShaderPortPick(SGShaderPortSpotLockScreen) == loop);
    };
    withoutCommandQueue(checkTransient);
    withMetalMethod(@selector(newRenderPipelineStateWithDescriptor:options:reflection:error:), (IMP)failPipeline, checkTransient);
    SGPortCompileMetrics before = SGPortCompilation();
    HARNESS_CHECK(!clipFor(loop, nil, NO));
    HARNESS_CHECK(SGPortCompilation().preparations == before.preparations && SGPortCompilation().skipped == before.skipped + 1);
    NSURL *prismFile = clipFor(loop, feed, YES);
    SGPortCompileMetrics rendered = SGPortCompilation();
    HARNESS_CHECK(rendered.mainCompiles == before.mainCompiles && rendered.libraries == before.libraries + 1);
    feed.trackURI = @"other";
    HARNESS_CHECK([clipFor(loop, feed, YES) isEqual:prismFile]);
    HARNESS_CHECK([clipFor(loop, nil, NO) isEqual:prismFile]);
    HARNESS_CHECK(SGPortCompilation().preparations == rendered.preparations);
    HARNESS_CHECK(![clipFor(shader, feed, YES) isEqual:leased]);
    HARNESS_CHECK(SGPortCompilation().hits == rendered.hits + 1 && SGPortCompilation().pipelines == rendered.pipelines);
    feed.trackURI = @"fresh";
    SGShaderPortFeed *snapshot = [feed movieSnapshotForURI:@"fresh" labels:@[] replacing:nil];
    HARNESS_CHECK(![feed movieSnapshotForURI:@"fresh" labels:@[] replacing:snapshot]);
    UIImage *replacement = [image imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.blueColor setFill]; UIRectFill(CGRectMake(0, 0, 4, 4));
    }];
    HARNESS_CHECK([UIImagePNGRepresentation(replacement) writeToURL:asset atomically:YES]);
    HARNESS_CHECK(![clipFor(shader, feed, YES) isEqual:leased]);
    feed.artwork = replacement;
    feed.artworkID = @"new";
    HARNESS_CHECK([feed movieSnapshotForURI:@"fresh" labels:@[] replacing:snapshot].artwork == replacement);

    NSURL *late = SGMotionMadeFile(@"in-flight");
    dispatch_semaphore_t resume = dispatch_semaphore_create(0);
    __block BOOL cleared = NO, started = NO, finished = NO;
    SGMotionMakeFile(late, NO, ^BOOL(NSURL *stage) {
        dispatch_async(dispatch_get_main_queue(), ^{ started = YES; });
        HARNESS_CHECK(!dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC)));
        return [@"movie" writeToURL:stage atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }, ^(BOOL ok) { HARNESS_CHECK(!ok); dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; }); });
    HARNESS_AWAIT(started);
    SGMotionStoreClear(^(BOOL ok) { HARNESS_CHECK(ok); cleared = YES; });
    HARNESS_AWAIT(cleared);
    dispatch_semaphore_signal(resume);
    HARNESS_AWAIT(finished);
    HARNESS_CHECK([manager fileExistsAtPath:leased.path] && ![manager fileExistsAtPath:late.path]);
    NSLog(@"Fresh motion store, active lease and clear during encode passed");
    checkM7BenchmarkAndGallery();
    UIImage *red = [image imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; UIRectFill(CGRectMake(0, 0, 4, 4));
    }];
    checkPalette(red, replacement);
    return 0;
} }
