#import "SGUpdaterSigner.h"
#import "SGZSign.h"
#import "../SGUpdaterArchive.h"
#import "../SGUpdaterIdentity.h"
#import "../SGUpdaterKit.h"
#import <CommonCrypto/CommonDigest.h>
#import <mach-o/fat.h>
#import <mach-o/loader.h>
#import <sys/stat.h>

static NSDictionary *Plist(NSData *data) {
    id object = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil] : nil;
    return [object isKindOfClass:NSDictionary.class] ? object : nil;
}

static BOOL ValidID(NSString *string) {
    return [string isKindOfClass:NSString.class] && [string rangeOfString:@"\\A[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)*\\z"
                                                               options:NSRegularExpressionSearch].location != NSNotFound;
}

static BOOL Permits(NSString *pattern, NSString *value) {
    if ([pattern isEqual:value]) return YES;
    return [pattern hasSuffix:@".*"] && [value hasPrefix:[pattern substringToIndex:pattern.length - 1]];
}

static NSMutableDictionary *Entitlements(NSDictionary *grants, NSString *identifier) {
    NSString *pattern = grants[@"application-identifier"];
    NSString *prefix = [pattern componentsSeparatedByString:@"."].firstObject;
    NSString *appID = [prefix stringByAppendingFormat:@".%@", identifier];
    if (!Permits(pattern, appID)) return nil;
    NSMutableDictionary *result = [@{@"application-identifier":appID,
        @"com.apple.developer.team-identifier":grants[@"com.apple.developer.team-identifier"]} mutableCopy];
    for (NSString *group in grants[@"keychain-access-groups"]) {
        if (Permits(group, appID)) {
            result[@"keychain-access-groups"] = @[appID];
            break;
        }
    }
    return result;
}

static BOOL Store(NSData *data, NSURL *file) {
    return data && [data writeToURL:file options:NSDataWritingWithoutOverwriting error:nil] &&
           [data isEqual:[NSData dataWithContentsOfURL:file]];
}

static BOOL ResourceHashes(NSData *data, NSProgress *progress, NSData *__strong *legacy, NSData *__strong *modern) {
    CC_SHA1_CTX sha1;
    CC_SHA256_CTX sha256;
    CC_SHA1_Init(&sha1);
    if (modern) CC_SHA256_Init(&sha256);
    const uint8_t *bytes = data.bytes;
    const NSUInteger chunkBytes = 64 << 10;
    for (NSUInteger offset = 0; offset < data.length; offset += chunkBytes) {
        if (progress.cancelled) return NO;
        CC_LONG length = (CC_LONG)MIN(chunkBytes, data.length - offset);
        CC_SHA1_Update(&sha1, bytes + offset, length);
        if (modern) CC_SHA256_Update(&sha256, bytes + offset, length);
    }
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA1_Final(digest, &sha1);
    *legacy = [NSData dataWithBytes:digest length:CC_SHA1_DIGEST_LENGTH];
    if (modern) {
        CC_SHA256_Final(digest, &sha256);
        *modern = [NSData dataWithBytes:digest length:CC_SHA256_DIGEST_LENGTH];
    }
    return !progress.cancelled;
}

// Zsign's GenerateCodeResources uses the iOS flat seal: parent bundles hash already signed nested files.
static NSData *Resources(NSURL *base, NSString *executable, NSProgress *progress) {
    NSMutableDictionary *files = [NSMutableDictionary dictionary], *files2 = [NSMutableDictionary dictionary];
    __block BOOL failed = NO;
    NSDirectoryEnumerator *entries = [NSFileManager.defaultManager enumeratorAtURL:base includingPropertiesForKeys:@[]
        options:0 errorHandler:^BOOL(__unused NSURL *url, __unused NSError *error) { failed = YES; return NO; }];
    if (!entries) return nil;
    for (NSURL *file in entries) @autoreleasepool {
        struct stat st;
        if (progress.cancelled || lstat(file.fileSystemRepresentation, &st)) return nil;
        if (S_ISDIR(st.st_mode)) continue;
        if (!S_ISREG(st.st_mode) || st.st_nlink != 1 || st.st_size > UINT32_MAX) return nil;
        NSString *path = [file.path substringFromIndex:base.path.length + 1];
        if ([path isEqual:executable] || [path isEqual:@"_CodeSignature/CodeResources"] ||
            [path hasSuffix:@".lproj/locversion.plist"]) continue;
        NSData *data = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedAlways error:nil];
        if (!data) return nil;
        BOOL legacyOnly = [path isEqual:@"Info.plist"] || [path isEqual:@"PkgInfo"] || [path.lastPathComponent isEqual:@".DS_Store"];
        NSData *legacy, *modern;
        if (!ResourceHashes(data, progress, &legacy, legacyOnly ? NULL : &modern)) return nil;
        BOOL optional = [path containsString:@".lproj/"] && ![path hasPrefix:@"Base.lproj/"];
        files[path] = optional ? @{@"hash":legacy, @"optional":@YES} : (id)legacy;
        if (legacyOnly) continue;
        NSMutableDictionary *record = [@{@"hash":legacy, @"hash2":modern} mutableCopy];
        if (optional) record[@"optional"] = @YES;
        files2[path] = record;
    }
    if (failed || progress.cancelled) return nil;
    NSDictionary *rules = @{@"^.*":@YES, @"^.*\\.lproj/":@{@"optional":@YES, @"weight":@1000.0},
        @"^.*\\.lproj/locversion.plist$":@{@"omit":@YES, @"weight":@1100.0},
        @"^Base\\.lproj/":@{@"weight":@1010.0}, @"^version\\.plist$":@YES};
    NSMutableDictionary *rules2 = [rules mutableCopy];
    rules2[@".*\\.dSYM($|/)"] = @{@"weight":@11.0};
    rules2[@"^(.*/)?\\.DS_Store$"] = @{@"omit":@YES, @"weight":@2000.0};
    rules2[@"^Info\\.plist$"] = rules2[@"^PkgInfo$"] = @{@"omit":@YES, @"weight":@20.0};
    rules2[@"^embedded\\.provisionprofile$"] = rules2[@"^version\\.plist$"] = @{@"weight":@20.0};
    return SGZXML(@{@"files":files, @"files2":files2, @"rules":rules, @"rules2":rules2});
}

static NSString *const WidgetPath = @"PlugIns/WidgetExtension.appex";

static BOOL SignBundle(NSURL *base, SGZSign *signer, NSData *profile, NSDictionary *grants, NSString *host,
                       BOOL keepExtensions, BOOL shareWidgetData, NSProgress *progress) {
    if (progress.cancelled) return NO;
    NSString *kind = base.pathExtension;
    BOOL isHost = [kind isEqual:@"app"], framework = [kind isEqual:@"framework"];
    NSURL *plist = [base URLByAppendingPathComponent:@"Info.plist"];
    struct stat st;
    if (lstat(plist.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode) || st.st_nlink != 1 ||
        st.st_size > SGUpdaterPlistBytes) return NO;
    NSData *info = [NSData dataWithContentsOfURL:plist];
    NSDictionary *metadata = Plist(info);
    NSString *identifier = metadata[@"CFBundleIdentifier"], *name = metadata[@"CFBundleExecutable"];
    if (!ValidID(identifier) || ![name isKindOfClass:NSString.class] || !name.length || ![name.lastPathComponent isEqual:name] ||
        [name isEqual:@"."] || [name isEqual:@".."] || strlen(name.UTF8String) != [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) return NO;
    if (isHost && (![identifier isEqual:host] || ![name isEqual:@"Spotify"])) return NO;
    if (!isHost && !framework && ![identifier hasPrefix:[host stringByAppendingString:@"."]]) return NO;
    NSMutableDictionary *entitlements = framework ? nil : Entitlements(grants, identifier);
    if (!framework && !entitlements) return NO;
    __block BOOL failed = NO;
    NSDirectoryEnumerator *entries = [NSFileManager.defaultManager enumeratorAtURL:base includingPropertiesForKeys:@[]
        options:0 errorHandler:^BOOL(__unused NSURL *url, __unused NSError *error) { failed = YES; return NO; }];
    if (!entries) return NO;
    BOOL found = NO, extensions = NO, hasSealFolder = NO;
    for (NSURL *file in entries) @autoreleasepool {
        if (progress.cancelled) return NO;
        NSString *path = [file.path substringFromIndex:base.path.length + 1];
        if (lstat(file.fileSystemRepresentation, &st)) return NO;
        if (S_ISDIR(st.st_mode)) {
            if ([path isEqual:@"_CodeSignature"]) hasSealFolder = YES;
            if ([file.pathExtension isEqual:@"app"] || [file.pathExtension isEqual:@"xpc"]) return NO;
            BOOL plugin = [file.pathExtension isEqual:@"appex"];
            if (plugin || [file.pathExtension isEqual:@"framework"]) {
                if (plugin && (!isHost || !keepExtensions || ![path.stringByDeletingLastPathComponent isEqual:@"PlugIns"])) return NO;
                if (!plugin && ![path.stringByDeletingLastPathComponent isEqual:@"Frameworks"]) return NO;
                extensions |= plugin;
                BOOL widget = [path isEqual:WidgetPath];
                if (widget && !shareWidgetData) return NO;
                [entries skipDescendants];
                if (!SignBundle(file, signer, profile, grants, host, NO, widget, progress)) return NO;
            }
            continue;
        }
        if (!S_ISREG(st.st_mode) || st.st_nlink != 1) return NO;
        if ([path isEqual:name]) {
            found = YES;
        } else if ([file.pathExtension isEqual:@"dylib"]) {
            if (![path.stringByDeletingLastPathComponent isEqual:@"Frameworks"] ||
                !SGZSignMachO(signer, file, file.lastPathComponent, nil, nil, nil, progress)) return NO;
        } else if (st.st_size >= (off_t)sizeof(uint32_t)) {
            uint32_t magic;
            FILE *input = fopen(file.fileSystemRepresentation, "rb");
            if (!input) return NO;
            BOOL read = fread(&magic, sizeof(magic), 1, input) == 1;
            fclose(input);
            if (!read || magic == MH_MAGIC_64 || magic == MH_MAGIC || magic == FAT_CIGAM || magic == FAT_CIGAM_64) return NO;
        }
    }
    if (failed || progress.cancelled || !found || keepExtensions != extensions) return NO;
    if (!framework) {
        if (shareWidgetData) entitlements[@"com.apple.security.application-groups"] = grants[@"com.apple.security.application-groups"];
        if (!Store(profile, [base URLByAppendingPathComponent:@"embedded.mobileprovision"])) return NO;
    }
    NSData *resources = Resources(base, name, progress);
    NSURL *folder = [base URLByAppendingPathComponent:@"_CodeSignature" isDirectory:YES];
    NSURL *seal = [folder URLByAppendingPathComponent:@"CodeResources"];
    if (!resources || progress.cancelled || (!hasSealFolder && mkdir(folder.fileSystemRepresentation, 0755)) ||
        ![resources writeToURL:seal options:NSDataWritingAtomic error:nil] ||
        ![resources isEqual:[NSData dataWithContentsOfURL:seal]]) return NO;
    return SGZSignMachO(signer, [base URLByAppendingPathComponent:name], identifier, info, resources, entitlements, progress);
}

BOOL SGUpdaterSign(NSURL *app, NSData *p12, NSString *password, NSData *profile, NSString *bundleID, BOOL keepExtensions,
                   NSProgress *progress) {
    @autoreleasepool {
        @try {
            if (progress.cancelled || !app.isFileURL || !p12.length || !password || !profile.length || !ValidID(bundleID)) return NO;
            NSURL *root = SGUpdaterWorkRoot();
            NSString *job = app.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent.lastPathComponent;
            if (![[NSUUID alloc] initWithUUIDString:job]) return NO;
            for (NSString *part in @[@"", job, @"Payload", @"Spotify.app"]) {
                if (part.length) root = [root URLByAppendingPathComponent:part];
                struct stat st;
                if (lstat(root.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode)) return NO;
            }
            if (![root.path isEqual:app.path]) return NO;
            __block NSDictionary *grants;
            __block SGZSign *signer;
            NSDictionary *metadata = SGUpdaterValidateIdentity(p12, password, profile, NULL,
                ^BOOL(NSDictionary *verifiedProfile, SecIdentityRef identity, NSArray *chain) {
                    grants = verifiedProfile[@"Entitlements"];
                    signer = [[SGZSign alloc] initWithIdentity:identity certificates:chain
                                                          team:grants[@"com.apple.developer.team-identifier"]];
                    return signer != nil;
                });
            if (!metadata || [metadata[@"kind"] isEqual:@"store"] || (keepExtensions && ![metadata[@"extensions"] boolValue])) return NO;
            BOOL widget = keepExtensions && [NSFileManager.defaultManager fileExistsAtPath:[root URLByAppendingPathComponent:WidgetPath].path];
            if (widget && ![metadata[@"widgets"] boolValue]) return NO;
            return SignBundle(root, signer, profile, grants, bundleID, keepExtensions, widget, progress);
        } @catch (NSException *exception) {
            return NO;
        }
    }
}
