#import "Pack.h"
#import "Draft.h"
#import "SGShaderPort.h"
#import "Core/SGCore.h"
#import "Core/SGFileHash.h"
#import "Core/SGFileName.h"
#import <CoreText/CoreText.h>

static const NSUInteger resourceBytes = 16 << 20, packBytes = 512 << 20, sourceBytes = 64 << 20;

@interface CloverPack ()
@property (nonatomic) unsigned long long written, source;
@end
@implementation CloverPack
@end

static unsigned long long fileSize(NSURL *file) {
    return [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil].fileSize;
}

static BOOL directory(NSURL *url, NSError **error) {
    NSFileManager *files = NSFileManager.defaultManager;
    if (![files createDirectoryAtURL:url withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    if ([[files attributesOfItemAtPath:url.path error:error].fileType isEqual:NSFileTypeDirectory]) return YES;
    *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteInvalidFileNameError userInfo:nil];
    return NO;
}

static NSString *install(NSString *name, NSData *data, NSDictionary<NSString *, CloverZipRead> *resources,
                         NSURL *stage, NSURL *root, CloverPack *pack, NSMutableSet *installed, NSError **error) {
    NSString *stem = name.lastPathComponent.stringByDeletingPathExtension;
    NSString *folder = name.stringByDeletingLastPathComponent;
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    NSDictionary *body = [json isKindOfClass:NSDictionary.class] ? json : nil;
    if ([body[@"shader"] isKindOfClass:NSDictionary.class]) body = body[@"shader"];
    NSDictionary *manifest = [body[@"manifest"] isKindOfClass:NSDictionary.class] ? body[@"manifest"] : body;
    NSString *package = SGIsFileName(body[@"id"]) && ![body[@"id"] hasPrefix:@"."] ? body[@"id"] : stem;
    NSURL *images = [stage URLByAppendingPathComponent:stem isDirectory:YES];
    NSURL *file = [stage URLByAppendingPathComponent:name.lastPathComponent];
    if (!directory(stage, error) || ![data writeToURL:file options:0 error:error]) return nil;
    BOOL hasImages = NO;
    for (NSDictionary *image in [body[@"msl"] isKindOfClass:NSString.class] && [manifest[@"images"] isKindOfClass:NSArray.class] ? manifest[@"images"] : @[]) {
        NSString *picture = [image isKindOfClass:NSDictionary.class] ? image[@"file"] : nil;
        if (!SGIsFileName(picture) || [picture hasPrefix:@"."]) continue;
        picture = picture.precomposedStringWithCanonicalMapping;
        CloverZipRead read = nil;
        for (NSString *place in @[package, stem, @""]) {
            NSString *path = [[folder stringByAppendingPathComponent:place] stringByAppendingPathComponent:picture];
            read = resources[path.precomposedStringWithCanonicalMapping];
            if (read) break;
        }
        // Unlike a standalone JSON update, a pack replaces the whole image folder.
        if (!read) return [NSString stringWithFormat:SGL(@"clover.library.images", @"Missing images: %@"), picture];
        NSData *bytes = read();
        if (!bytes) return SGL(@"clover.pack.damaged_file", @"Damaged file in the ZIP.");
        if ((pack.written += bytes.length) > packBytes) return nil;
        if (!directory(images, error) || ![bytes writeToURL:[images URLByAppendingPathComponent:picture] options:0 error:error]) return nil;
        hasImages = YES;
    }
    SGShaderPortSpot spot = [folder.lastPathComponent isEqual:@"Lyrics"] ? SGShaderPortSpotLyrics :
        [folder.lastPathComponent isEqual:@"LockScreen"] ? SGShaderPortSpotLockScreen :
        [folder.lastPathComponent isEqual:@"TabBar"] ? SGShaderPortSpotTabBar : SGShaderPortSpotPlayer;
    SGPortShader *shader = SGShaderPortRead(file, spot);
    if (!shader || shader.problem) return shader.problem;
    NSString *destination = shader.spot == SGShaderPortSpotTabBar ? SGPortBarPackages : @"CloverPackages";
    if (!shader.lockStyle && !shader.linePass && !shader.manifest[@"kind"] &&
        (spot == SGShaderPortSpotLyrics || spot == SGShaderPortSpotLockScreen)) destination = folder.lastPathComponent;
    NSString *target = SGShaderPortFileName(shader, name.lastPathComponent);
    if (![shader.identifier hasPrefix:@"workshop:"] && !shader.lockStyle) {
        NSString *digest = SGDataSHA256([name dataUsingEncoding:NSUTF8StringEncoding]);
        target = SGFileNameFor(stem, [NSString stringWithFormat:@"-%@.json", [digest substringToIndex:8]], SGFileNameBytes);
    }
    NSURL *home = [root URLByAppendingPathComponent:destination isDirectory:YES];
    if (!directory(home, error)) return nil;
    NSURL *saved = [home URLByAppendingPathComponent:target];
    unsigned long long previous = fileSize(saved);
    if (pack.source + data.length > sourceBytes + previous) {
        pack.source += data.length;
        return nil;
    }
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *assets = saved.URLByDeletingPathExtension;
    NSURL *backup = [stage URLByAppendingPathComponent:@".previous"];
    BOOL replacing = hasImages && [files fileExistsAtPath:assets.path];
    if (replacing && ![files moveItemAtURL:assets toURL:backup error:error]) return nil;
    BOOL moved = hasImages && [files moveItemAtURL:images toURL:assets error:error];
    if ((hasImages && !moved) || ![data writeToURL:saved options:NSDataWritingAtomic error:error]) {
        if (moved) [files removeItemAtURL:assets error:nil];
        if (replacing) [files moveItemAtURL:backup toURL:assets error:nil];
        return nil;
    }
    pack.source = pack.source + data.length - previous;
    if ([installed containsObject:target]) return nil;
    [installed addObject:target];
    if (shader.spot == SGShaderPortSpotLyrics) pack.lyrics++;
    else if (shader.spot == SGShaderPortSpotLockScreen) pack.lockScreen++;
    else if (shader.spot == SGShaderPortSpotTabBar) pack.tabBar++;
    else pack.player++;
    return nil;
}

CloverPack *CloverInstallPack(NSData *zip, NSString **problem) {
    NSMutableDictionary<NSString *, CloverZipRead> *packages = [NSMutableDictionary dictionary], *resources = [NSMutableDictionary dictionary];
    __block unsigned long long total = 0, source = 0;
    __block BOOL draft = NO;
    CloverPack *pack = [CloverPack new];
    void (^report)(NSString *, NSString *) = ^(NSString *name, NSString *why) {
        if (!pack.problem) pack.problem = [NSString stringWithFormat:@"%@: %@", name.lastPathComponent, why];
    };
    BOOL whole = CloverZipEntries(zip, ^(NSString *name, NSUInteger size, CloverZipRead read) {
        for (NSString *part in name.pathComponents) if ([part hasPrefix:@"."]) return;
        if ([name.lastPathComponent isEqual:@"shader.wgsl"]) draft = YES;
        BOOL package = [name.pathExtension.lowercaseString isEqual:@"json"] &&
            ![name.lastPathComponent isEqual:@"manifest.json"] && ![name.pathComponents containsObject:@"Fonts"];
        if (!size || size > (package ? CloverShaderBytes : resourceBytes)) {
            if (package) {
                pack.failed++;
                report(name, SGL(@"clover.import.size", @"Choose a readable, non-empty file up to 8 MB."));
            }
            return;
        }
        total += size;
        if (package) source += size;
        (package ? packages : resources)[name] = [read copy];
    });
    if (!whole) { *problem = SGL(@"clover.pack.damaged", @"The ZIP is damaged. Download it again."); return nil; }
    if (draft) return nil;
    NSString *large = SGL(@"clover.pack.large", @"The unpacked shader pack exceeds 512 MB.");
    NSString *full = SGL(@"clover.pack.full", @"Imported shader sources cannot exceed 64 MB in total. Remove some in Files.");
    if (total > packBytes || source > sourceBytes) { *problem = total > packBytes ? large : full; return nil; }
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *root = [NSURL fileURLWithPath:SGShaderPortImportDir() isDirectory:YES];
    NSError *error = nil;
    if (!directory(root, &error)) { *problem = error.localizedDescription; return nil; }
    for (NSURL *file in [files enumeratorAtURL:root includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:nil])
        if ([file.pathExtension.lowercaseString isEqual:@"json"]) pack.source += fileSize(file);
    NSMutableSet *installed = [NSMutableSet set];
    NSString *stopped = nil;
    for (NSString *name in [packages.allKeys sortedArrayUsingSelector:@selector(compare:)]) @autoreleasepool {
        NSURL *stage = [files.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        NSData *data = packages[name]();
        NSError *writing = nil;
        NSString *why = data ? install(name, data, resources, stage, root, pack, installed, &writing) :
            SGL(@"clover.pack.damaged_file", @"Damaged file in the ZIP.");
        [files removeItemAtURL:stage error:nil];
        if (pack.written > packBytes) { stopped = large; break; }
        if (pack.source > sourceBytes) { stopped = full; break; }
        if (writing.code == NSFileWriteOutOfSpaceError) { stopped = writing.localizedDescription; break; }
        if (why || writing) { pack.failed++; report(name, why ?: writing.localizedDescription); }
    }
    if (!installed.count) {
        *problem = stopped ?: pack.problem ?: SGL(@"clover.pack.empty", @"The ZIP contains no shaders.");
        return nil;
    }
    if (!stopped) for (NSString *name in resources) @autoreleasepool {
        NSArray<NSString *> *parts = name.pathComponents;
        NSUInteger fonts = [parts indexOfObject:@"Fonts"];
        NSString *ext = name.pathExtension.lowercaseString;
        if (fonts == NSNotFound || ![@[@"ttf", @"otf", @"txt"] containsObject:ext]) continue;
        NSData *data = resources[name]();
        BOOL font = ![ext isEqual:@"txt"];
        NSArray *faces = font && data ? CFBridgingRelease(CTFontManagerCreateFontDescriptorsFromData((__bridge CFDataRef)data)) : nil;
        if (!data || (font && !faces.count)) {
            report(name, SGL(@"clover.pack.damaged_file", @"Damaged file in the ZIP."));
            continue;
        }
        if ((pack.written += data.length) > packBytes) { stopped = large; break; }
        NSError *writing = nil;
        NSURL *dir = root;
        for (NSUInteger i=fonts; i+1<parts.count; i++) {
            dir = [dir URLByAppendingPathComponent:parts[i] isDirectory:YES];
            if (!directory(dir, &writing)) break;
        }
        if (!writing) [data writeToURL:[dir URLByAppendingPathComponent:parts.lastObject] options:NSDataWritingAtomic error:&writing];
        if (writing.code == NSFileWriteOutOfSpaceError) { stopped = writing.localizedDescription; break; }
        if (writing) report(name, writing.localizedDescription);
    }
    if (stopped) pack.problem = stopped;
    return pack;
}
