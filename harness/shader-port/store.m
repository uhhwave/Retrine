#import "Shared/ShaderPort/SGPortRenderer.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "../harness-wait.h"

static NSURL *root;
static NSBundle *resources, *app;
NSBundle *SGResourceBundle(void) { return resources; }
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
void SGPresentDark(UIViewController *controller) { HARNESS_FAIL(@"unexpected presentation"); }
UIViewController *SGTopController(void) { HARNESS_FAIL(@"unexpected presentation"); }
void SGShaderPortPrepare(SGShaderPortSpot spot, SGPortShader *shader) { HARNESS_FAIL(@"unexpected warmup"); }
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return root; }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
void SGPrefsChanged(void) {}
NSString *SGL(NSString *key, NSString *english) { return english; }
SGPortFrame SGPortSnapshot(CGSize size, CGFloat scale) {
    return (SGPortFrame){.size = size, .scale = scale};
}

static NSURL *makeFolder(NSURL *base, NSString *name) {
    NSURL *url = [base URLByAppendingPathComponent:name isDirectory:YES];
    HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:url withIntermediateDirectories:YES attributes:nil error:nil]);
    return url;
}

static void checkPack(NSString *path) {
    resources = [NSBundle bundleWithURL:makeFolder(root, @"Retrine.bundle")];
    NSURL *pack = [resources.resourceURL URLByAppendingPathComponent:@"CloverShaders"];
    HARNESS_CHECK(pack && [NSFileManager.defaultManager createSymbolicLinkAtURL:pack
        withDestinationURL:[NSURL fileURLWithPath:path] error:nil]);
    SGShaderPortReloadLibrary();
    NSMutableSet *images = [NSMutableSet set];
    for (SGPortShader *shader in SGShaderPortLibrary()) {
        if (shader.problem) HARNESS_FAIL(@"%@: %@", shader.name, shader.problem);
        if (shader.builtInPrism) continue;
        if ([shader.identifier isEqual:@"builtin:lyrics"]) {
            HARNESS_CHECK(shader.lockStyle && !shader.webLayoutPreference && !SGPortUsesWebLayout(shader));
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
        NSArray<SGPortShader *> *players = SGShaderPortShadersForSpot(SGShaderPortSpotPlayer);
        HARNESS_CHECK(players.count == 2 && [players.lastObject.name isEqual:title]);
        NSArray *files = SGShaderPortFontFiles();
        HARNESS_CHECK(files.count == expected.count && [expected isEqual:[NSSet setWithArray:[files valueForKey:@"URLByResolvingSymlinksInPath"]]]);
        [expected removeObject:shared.URLByResolvingSymlinksInPath];
    }
    NSLog(@"Shader and font precedence passed across six roots");
}

static void checkCardPreference(void) {
    NSURL *file = [root URLByAppendingPathComponent:@"Card.json"];
    NSMutableDictionary *style = [@{@"id":@"sample", @"engine":@1, @"css":@"body{color:white;}"} mutableCopy];
    SGPortShader *(^readCard)(void) = ^{
        NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"style":style} options:NSJSONWritingSortedKeys error:nil];
        HARNESS_CHECK([data writeToURL:file atomically:YES]);
        SGPortShader *card = SGShaderPortRead(file, SGShaderPortSpotLockScreen);
        HARNESS_CHECK(card.lockStyle && !card.problem);
        return card;
    };
    SGPortShader *card = readCard();
    HARNESS_CHECK(!SGPortUsesWebLayout(card));
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:card.webLayoutPreference];
    HARNESS_CHECK(SGPortUsesWebLayout(readCard()));
    style[@"css"] = @"body{color:blue;}";
    HARNESS_CHECK(!SGPortUsesWebLayout(readCard()));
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
    checkPack(@(argv[3]));
    checkRoots();
    checkCardPreference();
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
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, installed.identifier);
    SGPortShader *shader = SGShaderPortPick(SGShaderPortSpotLockScreen);
    HARNESS_CHECK([shader.imageFiles[@0] isEqual:asset]);
    HARNESS_CHECK(![manager fileExistsAtPath:SGMotionMadeFile(@"fresh").URLByDeletingLastPathComponent.path]);
    NSURL *leased = clipFor(shader, feed, YES);
    SGPortShader *loop = prism(SGShaderPortSpotLockScreen);
    HARNESS_CHECK(!clipFor(loop, nil, NO));
    NSURL *prismFile = clipFor(loop, feed, YES);
    feed.trackURI = @"other";
    HARNESS_CHECK([clipFor(loop, feed, YES) isEqual:prismFile]);
    HARNESS_CHECK([clipFor(loop, nil, NO) isEqual:prismFile]);
    HARNESS_CHECK(![clipFor(shader, feed, YES) isEqual:leased]);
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
    __block BOOL cleared = NO, started = NO;
    SGMotionMakeFile(late, ^BOOL {
        dispatch_async(dispatch_get_main_queue(), ^{ started = YES; });
        HARNESS_CHECK(!dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC)));
        return [@"movie" writeToURL:late atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }, ^(BOOL ok) { HARNESS_CHECK(!ok); });
    HARNESS_AWAIT(started);
    SGMotionStoreClear(^(BOOL ok) { HARNESS_CHECK(ok); cleared = YES; });
    dispatch_semaphore_signal(resume);
    HARNESS_AWAIT(cleared);
    HARNESS_CHECK([manager fileExistsAtPath:leased.path] && ![manager fileExistsAtPath:late.path]);
    NSLog(@"Fresh motion store, active lease and clear during encode passed");
    return 0;
} }
