#import "LocalMusicStore.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

NSArray<NSString *> *SGLocalMusicFileNames(NSURL *folder) {
    NSURL *root = folder.URLByResolvingSymlinksInPath;
    NSString *prefix = root.path;
    if (!prefix.length) return @[];
    if (![prefix hasSuffix:@"/"]) prefix = [prefix stringByAppendingString:@"/"];
    NSFileManager *files = NSFileManager.defaultManager;
    NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsSymbolicLinkKey, NSURLIsRegularFileKey, NSURLIsReadableKey];
    NSDirectoryEnumerator<NSURL *> *entries = [files enumeratorAtURL:root includingPropertiesForKeys:keys
        options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:nil];
    NSSet *reserved = [NSSet setWithArray:@[@"Retrine", @"Vitrine", @"spoti.pw", @"CloverShaders"]];
    NSMutableArray *names = [NSMutableArray array];
    for (NSURL *url in entries) {
        NSDictionary *info = [url resourceValuesForKeys:keys error:nil];
        if (!info || [info[NSURLIsSymbolicLinkKey] boolValue]) continue;
        NSString *path = url.URLByResolvingSymlinksInPath.path;
        if (![path hasPrefix:prefix]) continue;
        NSString *name = [path substringFromIndex:prefix.length];
        if ([info[NSURLIsDirectoryKey] boolValue]) {
            if ([reserved containsObject:name]) [entries skipDescendants];
        } else if ([info[NSURLIsRegularFileKey] boolValue] && [info[NSURLIsReadableKey] boolValue] &&
                   [[UTType typeWithFilenameExtension:name.pathExtension.lowercaseString] conformsToType:UTTypeAudio]) {
            [names addObject:name];
        }
    }
    return names;
}
