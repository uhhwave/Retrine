#import "App/About/Updater/SGUpdaterKit.h"
#import "App/About/About.h"
#import "../harness-fail.h"
#import <objc/runtime.h>

static NSURL *root, *fixture;
static NSBundle *reinstalled;
static NSDictionary *pins;
static NSString *const version = @"1.2.3-beta.2";

@implementation SGUpdateRelease
@end

NSArray<SGUpdateRelease *> *SGUpdateReleases(void) {
    SGUpdateRelease *release = [SGUpdateRelease new];
    release.version = version;
    release.url = @"https://github.com/oneulddu/Retrine/releases/tag/v1.2.3-beta.2";
    release.kitDigests = pins;
    return @[release];
}

@interface Fixture : NSURLProtocol
@end

@implementation Fixture
- (NSURL *)fixtureDirectory { return root; }
+ (NSBundle *)installedBundle { return reinstalled; }
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    NSURL *url = self.request.URL;
    NSString *expected = @"https://github.com/oneulddu/Retrine/releases/download/v1.2.3-beta.2/retrine-prebuilt-kit.tar.gz";
    HARNESS_CHECK([url.absoluteString isEqual:expected] || [url.absoluteString isEqual:[expected stringByAppendingString:@".sha256"]]);
    NSData *bytes = [NSData dataWithContentsOfURL:[fixture URLByAppendingPathComponent:url.lastPathComponent]];
    HARNESS_CHECK(bytes);
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:bytes];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
+ (NSURLSessionConfiguration *)fixtureConfiguration {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.defaultSessionConfiguration;
    config.protocolClasses = @[Fixture.class];
    return config;
}
@end

static NSURL *path(NSString *name) { return [root URLByAppendingPathComponent:name]; }

@interface ArchiveProgress : NSProgress
@property(nonatomic, copy) BOOL (^shouldCancel)(void);
@end

@implementation ArchiveProgress
- (BOOL)isCancelled {
    if (![super isCancelled] && self.shouldCancel && self.shouldCancel()) [self cancel];
    return [super isCancelled];
}
@end

static NSArray *inspectionJobs(void) {
    NSArray *jobs = [NSFileManager.defaultManager contentsOfDirectoryAtURL:SGUpdaterWorkRoot()
        includingPropertiesForKeys:nil options:0 error:nil];
    HARNESS_CHECK(jobs);
    return jobs;
}

static NSDictionary *metadata(NSURL *folder) {
    NSDictionary *values = [NSDictionary dictionaryWithContentsOfURL:[folder URLByAppendingPathComponent:@"digests.plist"] error:NULL];
    HARNESS_CHECK(values.count == 2);
    return values;
}

static NSURL *work(NSString *name) {
    NSURL *dir = path(name);
    HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:NULL]);
    return dir;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        root = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        HARNESS_CHECK([NSBundle.mainBundle.bundleURL.path isEqual:path(@"installed").path]);
        Method config = class_getClassMethod(NSURLSessionConfiguration.class, @selector(ephemeralSessionConfiguration));
        Method mock = class_getClassMethod(Fixture.class, @selector(fixtureConfiguration));
        method_exchangeImplementations(config, mock);
        Method temporary = class_getInstanceMethod(NSFileManager.class, @selector(temporaryDirectory));
        Method isolated = class_getInstanceMethod(Fixture.class, @selector(fixtureDirectory));
        method_exchangeImplementations(temporary, isolated);
        NSProgress *progress = [NSProgress progressWithTotalUnitCount:0];
        HARNESS_CHECK([SGUpdaterIPAVersion(path(@"local.ipa"), progress) isEqual:@"9.1.90"]);
        HARNESS_CHECK(!inspectionJobs().count);
        ArchiveProgress *inspect = [[ArchiveProgress alloc] initWithParent:nil userInfo:nil];
        inspect.shouldCancel = ^BOOL {
            for (NSURL *job in inspectionJobs()) {
                if ([NSFileManager.defaultManager fileExistsAtPath:[job URLByAppendingPathComponent:@"Info.plist"].path]) return YES;
            }
            return NO;
        };
        HARNESS_CHECK(!SGUpdaterIPAVersion(path(@"local.ipa"), inspect) && inspect.cancelled);
        HARNESS_CHECK(!inspectionJobs().count);
        for (NSString *name in @[@"encrypted", @"shared-encrypted", @"other", @"link", @"escape", @"collision", @"crc"]) {
            if (SGUpdaterIPAVersion(path([name stringByAppendingString:@".ipa"]), progress)) HARNESS_FAIL(@"accepted %@", name);
        }
        NSString *bundle = @"com.spotify.client";
        fixture = path(@"valid");
        NSDictionary *valid = metadata(fixture);
        pins = valid;
        NSURL *clone = work(@"clone");
        NSURL *app = SGUpdaterStage(version, nil, nil, bundle, YES, YES, clone, progress);
        if (!app) HARNESS_FAIL(@"clone: %@", progress.localizedAdditionalDescription);
        HARNESS_CHECK([progress.userInfo[SGUpdaterSpotifyWidgetKey] boolValue]);
        HARNESS_CHECK([progress.userInfo[SGUpdaterOmittedPluginsKey] containsObject:@"Unsupported.appex"]);
        NSURL *signature = [app URLByAppendingPathComponent:@"_CodeSignature"];
        HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:signature withIntermediateDirectories:NO attributes:nil error:NULL]);
        HARNESS_CHECK([@"signed" writeToURL:[signature URLByAppendingPathComponent:@"CodeResources"]
                                 atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        HARNESS_CHECK(SGUpdaterPackage(app, clone, progress));
        HARNESS_CHECK(SGUpdaterStage(version, nil, nil, @"app.example.player", YES, YES, work(@"changed"), progress));
        HARNESS_CHECK(SGUpdaterStage(version, nil, nil, bundle, YES, NO, work(@"wildcard"), progress));
        HARNESS_CHECK([progress.userInfo[SGUpdaterSpotifyWidgetKey] isEqual:@NO]);
        HARNESS_CHECK([progress.userInfo[SGUpdaterOmittedPluginsKey] containsObject:@"WidgetExtension.appex"]);
        NSURL *without = SGUpdaterStage(version, nil, nil, bundle, NO, NO, work(@"free"), progress);
        HARNESS_CHECK(without && ![NSFileManager.defaultManager fileExistsAtPath:[without URLByAppendingPathComponent:@"PlugIns"].path]);
        HARNESS_CHECK([progress.userInfo[SGUpdaterSpotifyWidgetKey] isEqual:@NO]);
        NSURL *cancelWork = work(@"cancel-local");
        NSURL *data = [cancelWork URLByAppendingPathComponent:@"Payload/Spotify.app/data"];
        ArchiveProgress *extract = [[ArchiveProgress alloc] initWithParent:nil userInfo:nil];
        extract.shouldCancel = ^BOOL {
            return [NSFileManager.defaultManager attributesOfItemAtPath:data.path error:nil].fileSize > 0;
        };
        HARNESS_CHECK(!SGUpdaterStage(version, path(@"local.ipa"), @"9.1.90", bundle, NO, NO, cancelWork, extract));
        HARNESS_CHECK(extract.cancelled && [NSFileManager.defaultManager attributesOfItemAtPath:data.path error:nil].fileSize < 320000);
        HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:cancelWork error:nil]);
        HARNESS_CHECK(!SGUpdaterStage(version, path(@"crc.ipa"), @"9.1.90", bundle, NO, NO, work(@"bad-crc"), progress));
        HARNESS_CHECK(!SGUpdaterStage(version, path(@"local.ipa"), @"9.1.91", bundle, NO, NO, work(@"wrong-version"), progress));
        NSURL *base = work(@"base");
        ArchiveProgress *singlePass = [[ArchiveProgress alloc] initWithParent:nil userInfo:nil];
        NSURL *source = path(@"once.ipa");
        HARNESS_CHECK([NSFileManager.defaultManager copyItemAtURL:path(@"local.ipa") toURL:source error:nil]);
        singlePass.shouldCancel = ^BOOL {
            if (inspectionJobs().count) return YES;
            if ([NSFileManager.defaultManager fileExistsAtPath:source.path] &&
                [NSFileManager.defaultManager fileExistsAtPath:[base URLByAppendingPathComponent:@"Payload/Spotify.app/Info.plist"].path])
                HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:source error:nil]);
            return NO;
        };
        NSURL *local = SGUpdaterStage(version, source, @"9.1.90", @"app.example.player", NO, NO, base, singlePass);
        if (!local) HARNESS_FAIL(@"local: %@", singlePass.localizedAdditionalDescription);
        HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:source.path]);
        method_exchangeImplementations(temporary, isolated);
        reinstalled = [NSBundle bundleWithURL:local];
        HARNESS_CHECK([reinstalled.bundleURL.path isEqual:local.path]);
        Method host = class_getClassMethod(NSBundle.class, @selector(mainBundle));
        Method staged = class_getClassMethod(Fixture.class, @selector(installedBundle));
        method_exchangeImplementations(host, staged);
        NSURL *upgraded = SGUpdaterStage(version, nil, nil, @"app.example.player", YES, NO, work(@"upgrade"), progress);
        method_exchangeImplementations(host, staged);
        if (!upgraded) HARNESS_FAIL(@"upgrade: %@", progress.localizedAdditionalDescription);
        HARNESS_CHECK(SGUpdaterStage(version, path(@"local.ipa"), @"9.1.90", bundle, YES, NO, work(@"local-ext"), progress));
        HARNESS_CHECK(!SGUpdaterStage(@"2.0.0", nil, nil, bundle, NO, NO, work(@"unknown"), progress));
        fixture = path(@"replacement");
        HARNESS_CHECK(!SGUpdaterStage(version, nil, nil, bundle, NO, NO, work(@"reject-replaced"), progress));
        HARNESS_CHECK([progress.userInfo[SGUpdaterRejectedDigestsKey] isEqual:valid]);
        NSDictionary *alternate = metadata(fixture);
        pins = alternate;
        HARNESS_CHECK(SGUpdaterStage(version, nil, nil, bundle, NO, NO, work(@"accept-republished"), progress));
        HARNESS_CHECK(!progress.userInfo[SGUpdaterRejectedDigestsKey]);
        fixture = path(@"valid");
        for (NSString *key in valid) {
            NSMutableDictionary *mismatched = [valid mutableCopy];
            mismatched[key] = alternate[key];
            pins = mismatched;
            HARNESS_CHECK(!SGUpdaterStage(version, nil, nil, bundle, NO, NO, work([@"reject-" stringByAppendingString:key]), progress));
            HARNESS_CHECK([progress.userInfo[SGUpdaterRejectedDigestsKey] isEqual:mismatched]);
        }
        pins = nil;
        HARNESS_CHECK(!SGUpdaterStage(version, nil, nil, bundle, NO, NO, work(@"legacy"), progress));
        HARNESS_CHECK([progress.localizedAdditionalDescription isEqual:@"Missing release digests. Check for releases again."]);
        for (NSString *name in @[@"checksum", @"digest", @"version", @"traversal", @"symlink"]) {
            fixture = path(name);
            pins = metadata(fixture);
            if (SGUpdaterStage(version, nil, nil, bundle, NO, NO, work([@"reject-" stringByAppendingString:name]), progress))
                HARNESS_FAIL(@"accepted %@", name);
        }
        fixture = path(@"valid");
        pins = valid;
        [progress cancel];
        HARNESS_CHECK(!SGUpdaterStage(version, nil, nil, bundle, NO, NO, work(@"cancel"), progress));
        HARNESS_CHECK(!SGUpdaterPackage(local, base, progress));
        method_exchangeImplementations(config, mock);
        puts("Updater kit: official release URL, pinned asset pair, manifest, checksums, archive paths, encrypted and malformed IPAs, cancellation passed");
    }
}
