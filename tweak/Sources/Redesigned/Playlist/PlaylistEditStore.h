#import "PlaylistMetadataFilter.h"

#define SGRKeyPlaylistEdits @"spotifyglass.redesign.playlist.edits"
#define SGRPlaylistEditsDidChange @"SGRPlaylistEditsDidChange"

static inline NSDictionary *SGRPlaylistStoredEdits(void) {
    static NSDictionary *snapshot;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSString *name in @[NSUserDefaultsDidChangeNotification, SGRPlaylistEditsDidChange]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                if (NSThread.isMainThread) snapshot = nil;
                else dispatch_async(dispatch_get_main_queue(), ^{ snapshot = nil; });
            }];
        }
    });
    if (!snapshot) snapshot = SGRPlaylistValidEdits([NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPlaylistEdits]);
    return snapshot;
}

static inline NSDictionary<NSString *, NSString *> *SGRPlaylistEditForURI(NSString *uri) {
    return uri ? SGRPlaylistStoredEdits()[uri] : nil;
}

static inline BOOL SGRPlaylistSaveEdit(NSString *uri, NSString *name, NSString *description) {
    if (!sgr_validPlaylistURI(uri)) return NO;
    if ((name && ![name isKindOfClass:NSString.class]) || (description && ![description isKindOfClass:NSString.class])) return NO;
    NSMutableDictionary *entry = [NSMutableDictionary dictionary];
    entry[@"name"] = sgr_plTrim(name);
    if (description) entry[@"description"] = sgr_plTrim(description) ?: @"";
    NSDictionary *current = SGRPlaylistStoredEdits();
    if (!entry.count && !current[uri]) return YES;
    if (entry.count && (!SGRPlaylistEntryValid(uri, entry) ||
        (!current[uri] && current.count >= SGRPlaylistEditLimit))) return NO;
    NSMutableDictionary *all = [current mutableCopy];
    all[uri] = entry.count ? entry : nil;
    if (all.count) [NSUserDefaults.standardUserDefaults setObject:all forKey:SGRKeyPlaylistEdits];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyPlaylistEdits];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlaylistEditsDidChange object:uri];
    return YES;
}

static inline void SGRPlaylistClearEdit(NSString *uri) {
    SGRPlaylistSaveEdit(uri, nil, nil);
}

static inline BOOL SGRPlaylistSaveChanges(NSString *uri, NSString *name, NSString *description,
                                          NSString *spotifyName, NSString *spotifyDescription) {
    name = sgr_plTrim(name);
    description = sgr_plTrim(description) ?: @"";
    if ([name isEqual:sgr_plTrim(spotifyName)]) name = nil;
    if ([description isEqual:sgr_plTrim(spotifyDescription) ?: @""]) description = nil;
    return SGRPlaylistSaveEdit(uri, name, description);
}
