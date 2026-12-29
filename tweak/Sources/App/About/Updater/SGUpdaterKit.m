#import "SGUpdaterKit.h"
#import "SGUpdaterArchive.h"
#import "../About.h"
#import "Core/SGFileHash.h"
#import "Core/SGLocalize.h"
#import <sys/stat.h>

static NSString *const releases = @"https://github.com/oneulddu/Retrine/releases/";

static NSURL *child(NSURL *base, NSString *name) {
    return [base URLByAppendingPathComponent:name];
}

static BOOL matches(id value, NSString *pattern) {
    return [value isKindOfClass:NSString.class] && [value length] && [value length] <= 255 &&
        [value rangeOfString:pattern options:NSRegularExpressionSearch].length == [value length];
}

static SGUpdateRelease *selectedRelease(NSString *version) {
    if (!matches(version, @"[0-9]+(?:\\.[0-9]+)+(?:-[A-Za-z0-9.-]+)?(?:\\+[A-Za-z0-9.-]+)?")) return nil;
    for (SGUpdateRelease *release in SGUpdateReleases()) {
        if (![release.version isEqual:version]) continue;
        for (NSString *tag in @[[@"v" stringByAppendingString:version], version]) {
            if ([release.url isEqual:[NSString stringWithFormat:@"%@tag/%@", releases, tag]]) return release;
        }
    }
    return nil;
}

@interface SGUpdaterAsset : NSObject <NSURLSessionDataDelegate>
@property(nonatomic) FILE *file;
@property(nonatomic) NSUInteger limit;
@property(nonatomic) NSUInteger received;
@property(nonatomic) BOOL success;
@property(nonatomic, strong) NSProgress *progress;
@property(nonatomic, strong) dispatch_semaphore_t done;
@end

@implementation SGUpdaterAsset
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completion {
    NSURL *url = request.URL;
    BOOL valid = [url.scheme isEqual:@"https"] && !url.user && !url.password && (!url.port || [url.port isEqual:@443]) &&
        ([url.host isEqual:@"release-assets.githubusercontent.com"] || [url.host isEqual:@"objects.githubusercontent.com"]);
    completion(valid ? request : nil);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
    didReceiveResponse:(NSURLResponse *)response
    completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    int64_t size = response.expectedContentLength;
    BOOL valid = [(NSHTTPURLResponse *)response statusCode] == 200 && size <= (int64_t)_limit;
    if (valid && size > 0) _progress.totalUnitCount = size;
    completion(valid ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (data.length > _limit - _received || fwrite(data.bytes, 1, data.length, _file) != data.length) {
        [task cancel];
        return;
    }
    _received += data.length;
    _progress.completedUnitCount = _received;
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    _success = !error && _received && [(NSHTTPURLResponse *)task.response statusCode] == 200;
    dispatch_semaphore_signal(_done);
}
@end

static NSURL *download(NSString *tag, NSString *name, NSURL *work, NSUInteger limit, NSProgress *progress) {
    if (progress.cancelled) return nil;
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@download/%@/%@", releases, tag, name]];
    NSURL *path = child(work, name);
    SGUpdaterAsset *asset = [SGUpdaterAsset new];
    asset.file = fopen(path.fileSystemRepresentation, "wbx");
    if (!asset.file) return nil;
    asset.limit = limit;
    asset.done = dispatch_semaphore_create(0);
    asset.progress = progress;
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.HTTPShouldSetCookies = NO;
    config.URLCredentialStorage = nil;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config delegate:asset delegateQueue:nil];
    NSURLSessionDataTask *task = [session dataTaskWithURL:url];
    progress.cancellationHandler = ^{ [task cancel]; };
    if (progress.cancelled) [task cancel];
    [task resume];
    dispatch_semaphore_wait(asset.done, DISPATCH_TIME_FOREVER);
    progress.cancellationHandler = nil;
    progress.totalUnitCount = 0;
    progress.completedUnitCount = 0;
    [session finishTasksAndInvalidate];
    return !fclose(asset.file) && asset.success && !progress.cancelled ? path : nil;
}

static NSDictionary *acquire(SGUpdateRelease *release, NSURL *work, NSURL *kit, NSProgress *progress) {
    NSString *tag = release.url.lastPathComponent;
    progress.localizedAdditionalDescription = SGL(@"updater.stage.checksum_download", @"Could not download the release checksum.");
    NSURL *sidecar = download(tag, SGUpdateKitChecksum, work, 256, progress);
    if (!sidecar) return nil;
    progress.localizedAdditionalDescription = SGL(@"updater.stage.checksum", @"Invalid release checksum.");
    NSString *hash = release.kitDigests[SGUpdateKitArchive];
    NSString *line = [NSString stringWithContentsOfURL:sidecar encoding:NSUTF8StringEncoding error:NULL];
    if (![SGFileSHA256(sidecar) isEqual:release.kitDigests[SGUpdateKitChecksum]] ||
        ![line isEqual:[NSString stringWithFormat:@"%@  %@\n", hash, SGUpdateKitArchive]]) {
        [progress setUserInfoObject:release.kitDigests forKey:SGUpdaterRejectedDigestsKey];
        return nil;
    }
    progress.localizedAdditionalDescription = SGL(@"updater.stage.download", @"Could not download the release kit.");
    NSURL *archive = download(tag, SGUpdateKitArchive, work, SGUpdaterKitBytes, progress);
    if (!archive) return nil;
    progress.localizedAdditionalDescription = SGL(@"updater.stage.integrity", @"The release kit failed integrity or version checks.");
    if (![hash isEqual:SGFileSHA256(archive)]) {
        [progress setUserInfoObject:release.kitDigests forKey:SGUpdaterRejectedDigestsKey];
        return nil;
    }
    return SGUpdaterExtractKit(archive, release.version, kit, progress);
}

static NSMutableDictionary *infoAt(NSURL *root) {
    NSURL *path = child(root, @"Info.plist");
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode) || st.st_size > SGUpdaterPlistBytes) return nil;
    NSData *data = [NSData dataWithContentsOfURL:path];
    id info = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers
                                                               format:NULL error:NULL] : nil;
    return [info isKindOfClass:NSMutableDictionary.class] ? info : nil;
}

static BOOL saveInfo(NSDictionary *info, NSURL *root) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:info format:NSPropertyListBinaryFormat_v1_0
                                                             options:0 error:NULL];
    return [data writeToURL:child(root, @"Info.plist") atomically:YES];
}

static NSMutableDictionary *spotify(NSURL *app, BOOL local, BOOL stage) {
    NSMutableDictionary *info = infoAt(app);
    if (![info[@"CFBundleExecutable"] isEqual:@"Spotify"] || ![info[@"CFBundlePackageType"] isEqual:@"APPL"] ||
        (local && ![info[@"CFBundleIdentifier"] isEqual:@"com.spotify.client"]) ||
        !matches(info[@"CFBundleShortVersionString"], @"[0-9]+(?:\\.[0-9]+)+") ||
        !matches(info[@"CFBundleVersion"], @"[0-9]+") || !SGUpdaterSpotifyImages(app, local, stage)) return nil;
    return info;
}

static BOOL makeDirectory(NSURL *url) {
    return [NSFileManager.defaultManager createDirectoryAtURL:url withIntermediateDirectories:NO
                                                  attributes:@{NSFilePosixPermissions:@0700} error:NULL];
}

NSString *SGUpdaterIPAVersion(NSURL *ipa, NSProgress *progress) {
    if (progress.cancelled) return nil;
    NSURL *root = SGUpdaterWorkRoot();
    if (![NSFileManager.defaultManager createDirectoryAtURL:root withIntermediateDirectories:YES
                                                attributes:@{NSFilePosixPermissions:@0700} error:NULL]) return nil;
    NSURL *temp = child(root, NSUUID.UUID.UUIDString);
    if (!makeDirectory(temp)) return nil;
    NSString *version = SGUpdaterExtractIPA(ipa, temp, YES, progress) ? spotify(temp, YES, NO)[@"CFBundleShortVersionString"] : nil;
    return [NSFileManager.defaultManager removeItemAtURL:temp error:NULL] && !progress.cancelled ? version : nil;
}

static BOOL exists(NSURL *url) {
    return [NSFileManager.defaultManager fileExistsAtPath:url.path];
}

static BOOL move(NSURL *src, NSURL *dst) {
    NSFileManager *fm = NSFileManager.defaultManager;
    return (!exists(dst) || [fm removeItemAtURL:dst error:NULL]) && [fm moveItemAtURL:src toURL:dst error:NULL];
}

static BOOL shadersMatch(NSURL *folder, NSString *expected) {
    NSDirectoryEnumerator *items = [NSFileManager.defaultManager enumeratorAtPath:folder.path];
    NSMutableData *inputs = [NSMutableData data];
    for (NSString *name in [items.allObjects sortedArrayUsingSelector:@selector(compare:)]) @autoreleasepool {
        NSURL *url = child(folder, name);
        struct stat st;
        if (lstat(url.fileSystemRepresentation, &st)) return NO;
        if (S_ISDIR(st.st_mode)) continue;
        if (!S_ISREG(st.st_mode)) return NO;
        NSString *hash = SGFileSHA256(url);
        if (!hash) return NO;
        const char *mode = st.st_mode & S_IXUSR ? "100755" : "100644";
        [inputs appendBytes:name.UTF8String length:strlen(name.UTF8String) + 1];
        [inputs appendBytes:mode length:strlen(mode) + 1];
        [inputs appendData:[[hash stringByAppendingString:@"\n"] dataUsingEncoding:NSASCIIStringEncoding]];
    }
    return inputs.length && [SGDataSHA256(inputs) isEqual:expected];
}

static BOOL installResources(NSURL *variant, NSURL *app, NSURL *installed, NSDictionary *info,
                             NSDictionary *manifest, BOOL local) {
    NSURL *new = child(variant, @"Retrine.bundle");
    NSURL *old = child(installed, @"Retrine.bundle");
    if (!exists(child(new, @"en.lproj/Localizable.strings"))) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *shaders = child(old, @"CloverShaders");
    if (!shadersMatch(shaders, manifest[@"clover_shaders_sha256"]) ||
        ![fm copyItemAtURL:shaders toURL:child(new, @"CloverShaders") error:NULL]) return NO;
    NSURL *flags = child(old, @"flags.plist");
    if ((!local || [info[@"CFBundleVersion"] isEqual:infoAt(installed)[@"CFBundleVersion"]]) &&
        exists(flags) && ![fm copyItemAtURL:flags toURL:child(new, @"flags.plist") error:NULL]) return NO;
    return move(new, child(app, @"Retrine.bundle"));
}

static NSDictionary *actions(NSURL *url) {
    struct stat st;
    if (lstat(url.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode) || st.st_size > 8 << 20) return nil;
    NSData *data = [NSData dataWithContentsOfURL:url];
    id value = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static BOOL mergeActions(NSURL *app, NSURL *extensions) {
    NSURL *ours = child(extensions, @"app/Metadata.appintents");
    NSURL *host = child(app, @"Metadata.appintents");
    NSURL *file = child(host, @"extract.actionsdata");
    NSDictionary *added = actions(child(ours, @"extract.actionsdata"));
    if (!added) return NO;
    if (!exists(host)) return move(ours, host);
    NSMutableDictionary *merged = [actions(file) mutableCopy];
    if (!merged) return NO;
    for (NSString *key in added) {
        id previous = merged[key], value = added[key];
        if (!previous) merged[key] = value;
        else if ([previous isKindOfClass:NSDictionary.class] && [value isKindOfClass:NSDictionary.class]) {
            NSMutableDictionary *dict = [previous mutableCopy];
            [dict addEntriesFromDictionary:value];
            merged[key] = dict;
        } else if ([previous isKindOfClass:NSArray.class] && [value isKindOfClass:NSArray.class]) {
            NSMutableArray *array = [previous mutableCopy];
            for (id entry in value) if (![array containsObject:entry]) [array addObject:entry];
            merged[key] = array;
        }
    }
    return [[NSJSONSerialization dataWithJSONObject:merged options:0 error:NULL] writeToURL:file atomically:YES];
}

static BOOL restoreWidget(NSURL *installed, NSURL *plugins, NSDictionary *info, NSProgress *progress) {
    NSURL *source = child(installed, @"PlugIns/WidgetExtension.appex");
    NSURL *widget = child(plugins, @"WidgetExtension.appex");
    if (!makeDirectory(widget) || !SGUpdaterClone(source, widget, progress)) return NO;
    NSMutableDictionary *ext = infoAt(widget);
    NSString *identifier = ext[@"CFBundleIdentifier"];
    NSDictionary *attributes = ext[@"NSExtension"];
    NSString *host = infoAt(installed)[@"CFBundleIdentifier"];
    if (![ext[@"CFBundleExecutable"] isEqual:@"WidgetExtension"] || ![ext[@"CFBundlePackageType"] isEqual:@"XPC!"] ||
        ![attributes isKindOfClass:NSDictionary.class] || ![attributes[@"NSExtensionPointIdentifier"] isEqual:@"com.apple.widgetkit-extension"] ||
        ![identifier isKindOfClass:NSString.class] || ![host isKindOfClass:NSString.class] ||
        ![identifier hasPrefix:[host stringByAppendingString:@"."]] ||
        !SGUpdaterExtension(child(widget, @"WidgetExtension"), YES)) return NO;
    ext[@"CFBundleIdentifier"] = [info[@"CFBundleIdentifier"] stringByAppendingString:[identifier substringFromIndex:host.length]];
    ext[@"CFBundleShortVersionString"] = info[@"CFBundleShortVersionString"];
    ext[@"CFBundleVersion"] = info[@"CFBundleVersion"];
    return saveInfo(ext, widget);
}

static BOOL installExtensions(NSURL *app, NSURL *extensions, NSDictionary *info, NSURL *widgetSource, NSProgress *progress) {
    NSURL *plugins = child(app, @"PlugIns");
    if (!makeDirectory(plugins)) return NO;
    BOOL spotify = widgetSource && exists(child(widgetSource, @"PlugIns/WidgetExtension.appex"));
    if (spotify && !restoreWidget(widgetSource, plugins, info, progress)) return NO;
    [progress setUserInfoObject:@(spotify) forKey:SGUpdaterSpotifyWidgetKey];
    for (NSString *name in @[@"SpotifyGlassLiveActivity", @"OpenInRetrine", @"OpenInRetrineSafari"]) {
        NSString *folder = [name stringByAppendingString:@".appex"];
        NSURL *src = child(extensions, folder);
        NSMutableDictionary *ext = infoAt(src);
        NSString *identifier = ext[@"CFBundleIdentifier"];
        if (![ext[@"CFBundleExecutable"] isEqual:name] || ![identifier isKindOfClass:NSString.class] ||
            ![identifier hasPrefix:@"HOST_BUNDLE_ID."] || !SGUpdaterExtension(child(src, name), NO)) return NO;
        ext[@"CFBundleIdentifier"] = [identifier stringByReplacingOccurrencesOfString:@"HOST_BUNDLE_ID"
                                                                         withString:info[@"CFBundleIdentifier"]];
        ext[@"CFBundleShortVersionString"] = info[@"CFBundleShortVersionString"];
        ext[@"CFBundleVersion"] = info[@"CFBundleVersion"];
        if (!saveInfo(ext, src) || !move(src, child(plugins, folder))) return NO;
    }
    return mergeActions(app, extensions);
}

static BOOL installLibraries(NSURL *app, NSURL *installed, NSURL *kit, NSURL *variant, BOOL wireguard,
                             BOOL local, NSProgress *progress) {
    NSMutableDictionary *libraries = [@{SGUpdaterTweakPath:child(variant, @"spotifyglass.dylib"),
        SGUpdaterGroupPath:child(kit, @"appgroups/SpotifyGlassAppGroups.dylib")} mutableCopy];
    if (wireguard) libraries[@"Frameworks/libsgwg.dylib"] = child(kit, @"wireguard/libsgwg.dylib");
    BOOL substrate = NO;
    for (NSString *name in libraries) {
        NSURL *dst = child(app, name);
        if ((local && exists(dst)) || !move(libraries[name], dst) || !SGUpdaterLibrary(dst, &substrate)) return NO;
    }
    if (substrate) {
        NSURL *framework = child(app, SGUpdaterSubstratePath);
        if (local && (!makeDirectory(framework) || !SGUpdaterClone(child(installed, SGUpdaterSubstratePath), framework, progress))) return NO;
        if (!exists(child(framework, @"CydiaSubstrate"))) return NO;
    }
    return YES;
}

static BOOL registerRetrine(NSMutableDictionary *info, BOOL keepExtensions) {
    if (keepExtensions) info[@"NSSupportsLiveActivities"] = @YES;
    NSArray *types = info[@"CFBundleURLTypes"] ?: @[];
    if (![types isKindOfClass:NSArray.class]) return NO;
    for (NSDictionary *type in types) {
        if (![type isKindOfClass:NSDictionary.class]) return NO;
        NSArray *schemes = type[@"CFBundleURLSchemes"];
        if (schemes && ![schemes isKindOfClass:NSArray.class]) return NO;
        if ([schemes containsObject:@"retrine"]) return YES;
    }
    info[@"CFBundleURLTypes"] = [types arrayByAddingObject:@{@"CFBundleURLName":@"retrine",
                                                            @"CFBundleURLSchemes":@[@"retrine"]}];
    return YES;
}

NSURL *SGUpdaterStage(NSString *version, NSURL *localIPA, NSString *expectedSpotifyVersion,
                      NSString *bundleID, BOOL keepExtensions, BOOL keepWidgets,
                      NSURL *work, NSProgress *progress) {
    [progress setUserInfoObject:nil forKey:SGUpdaterRejectedDigestsKey];
    progress.localizedAdditionalDescription = SGL(@"updater.stage.invalid", @"Invalid bundle ID or work directory.");
    if (progress.cancelled || !work.isFileURL || !matches(bundleID, @"[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)+")) return nil;
    progress.localizedAdditionalDescription = SGL(@"updater.stage.digests", @"Missing release digests. Check for releases again.");
    SGUpdateRelease *release = selectedRelease(version);
    if (!matches(release.kitDigests[SGUpdateKitArchive], @"[0-9a-f]{64}") ||
        !matches(release.kitDigests[SGUpdateKitChecksum], @"[0-9a-f]{64}")) return nil;
    progress.localizedAdditionalDescription = SGL(@"updater.stage.directories", @"Cannot create private staging directories.");
    NSURL *payload = child(work, @"Payload"), *kit = child(work, @"kit");
    NSURL *app = child(payload, @"Spotify.app");
    if (!makeDirectory(payload) || !makeDirectory(app) || !makeDirectory(kit)) return nil;
    BOOL local = localIPA != nil;
    NSURL *installed = NSBundle.mainBundle.bundleURL;
    progress.localizedAdditionalDescription = local ? SGL(@"updater.stage.ipa", @"Invalid or unsupported decrypted Spotify IPA.") :
                                                     SGL(@"updater.stage.clone", @"Cannot clone this Retrine installation.");
    if (!(local ? SGUpdaterExtractIPA(localIPA, app, NO, progress) : SGUpdaterClone(installed, app, progress))) return nil;
    NSMutableDictionary *info = spotify(app, local, YES);
    if (!info || progress.cancelled || (local && ![expectedSpotifyVersion isEqual:info[@"CFBundleShortVersionString"]])) return nil;
    NSDictionary *original = [info copy];
    if (!registerRetrine(info, keepExtensions)) return nil;
    info[@"CFBundleIdentifier"] = bundleID;
    if (![info isEqualToDictionary:original] && !saveInfo(info, app)) return nil;
    BOOL wireguard = exists(child(app, @"Frameworks/libsgwg.dylib"));
    if ((local && wireguard) || wireguard != (info[@"RetrineWireGuardTarget"] != nil)) return nil;
    NSDictionary *manifest = acquire(release, work, kit, progress);
    if (!manifest || progress.cancelled) return nil;
    NSURL *variant = child(kit, wireguard ? @"tweak/wireguard" : @"tweak/standard");
    progress.localizedAdditionalDescription = SGL(@"updater.stage.libraries", @"Incompatible release libraries.");
    if (!installLibraries(app, installed, kit, variant, wireguard, local, progress)) return nil;
    progress.localizedAdditionalDescription = SGL(@"updater.stage.shaders", @"The installed shader resources are incompatible with this release.");
    if (progress.cancelled || !installResources(variant, app, installed, info, manifest, local)) return nil;
    progress.localizedAdditionalDescription = SGL(@"updater.stage.overlays", @"Could not apply release overlays or extensions.");
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:child(kit, @"icons").path error:NULL]) {
        if (!matches(name, @"[A-Za-z0-9_-]+@(?:2x(?:~ipad)?|3x)\\.png")) return nil;
        if (exists(child(app, name)) && !move(child(child(kit, @"icons"), name), child(app, name))) return nil;
    }
    [progress setUserInfoObject:@NO forKey:SGUpdaterSpotifyWidgetKey];
    if (keepExtensions && !installExtensions(app, child(kit, @"extension"), info,
                                              keepWidgets && !local ? installed : nil, progress)) return nil;
    NSURL *plugins = child(installed, @"PlugIns");
    NSMutableArray *omitted = [NSMutableArray array];
    if (exists(plugins)) {
        NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:plugins.path error:NULL];
        if (!names) return nil;
        for (NSString *name in names) {
            if ([name.pathExtension isEqual:@"appex"] && !exists(child(child(app, @"PlugIns"), name))) [omitted addObject:name];
        }
    }
    [progress setUserInfoObject:omitted.copy forKey:SGUpdaterOmittedPluginsKey];
    if (progress.cancelled) return nil;
    progress.localizedAdditionalDescription = nil;
    return app;
}
