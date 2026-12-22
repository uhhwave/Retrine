#import "Shared/ShaderPort/SGPortRenderer.h"
#import "metal-failure.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Settings/SGSettingsIndex.h"
#import "../harness-wait.h"
#include <stdatomic.h>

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
#import "Shared/ShaderPort/SGPortImport.m"
NSData *CloverDraftPackage(NSData *zip, NSString **problem) { HARNESS_FAIL(@"unexpected draft"); }
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return root; }
NSString *SGL(NSString *key, NSString *english) { return english; }
SGPortFrame SGPortSnapshot(CGSize size, CGFloat scale) {
    return (SGPortFrame){.size = size, .scale = scale};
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

static void checkPack(NSString *path) {
    resources = [NSBundle bundleWithURL:makeFolder(root, @"Retrine.bundle")];
    NSURL *pack = [resources.resourceURL URLByAppendingPathComponent:@"CloverShaders"];
    HARNESS_CHECK(pack && [NSFileManager.defaultManager createSymbolicLinkAtURL:pack
        withDestinationURL:[NSURL fileURLWithPath:path] error:nil]);
    checkColdPicks();
    NSMutableSet *images = [NSMutableSet set];
    for (SGPortShader *shader in SGShaderPortLibrary()) {
        if (shader.problem) HARNESS_FAIL(@"%@: %@", shader.name, shader.problem);
        if (shader.builtInPrism) continue;
        if ([shader.identifier isEqual:@"builtin:lyrics"]) {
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
    HARNESS_CHECK(SGShaderPortShadersForSpot(SGShaderPortSpotPlayer).count == 164);
    HARNESS_CHECK(SGShaderPortShadersForSpot(SGShaderPortSpotLyrics).count == 37);
    HARNESS_CHECK(SGShaderPortShadersForSpot(SGShaderPortSpotLockScreen).count == 29);
    HARNESS_CHECK(images.count == 12 && SGShaderPortFontFiles().count == 46);
    NSLog(@"Bundled pack: 163 Player, 36 Lyrics, 27 Lock Screen, 12 images, 46 fonts");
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

int main(int argc, char **argv) { @autoreleasepool {
    if (argc != 4) return 2;
    root = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
    @autoreleasepool {
        checkPack(@(argv[3]));
        checkRoots();
        checkCardImport();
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
    SGPortShader *installed = installFile(source, &problem);
    if (!installed) HARNESS_FAIL(@"install: %@", problem);
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, installed.identifier);
    SGPortShader *shader = SGShaderPortPick(SGShaderPortSpotLockScreen);
    HARNESS_CHECK([shader.imageFiles[@0] isEqual:asset]);
    HARNESS_CHECK(![manager fileExistsAtPath:SGMotionMadeFile(@"fresh").URLByDeletingLastPathComponent.path]);
    NSURL *leased = clipFor(shader, feed, YES);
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
    return 0;
} }
