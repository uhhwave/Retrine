#import "ArtistReleaseOverrides.h"

NSNotificationName const SGRArtistReleaseOverridesDidChange = @"SGRArtistReleaseOverridesDidChange";

NSDictionary *SGRArtistReleaseOverrides(NSString *artist) {
    NSDictionary *page = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyArtistReleaseOverrides][artist];
    return page && SGRArtistReleaseOverridesValid(@{artist:page}) ? page : nil;
}

static void update(NSString *artist, void (^change)(NSMutableDictionary *)) {
    if (!SGSpotifyValidURI(artist, @"artist")) return;
    if (!NSThread.isMainThread) {
        NSString *uri = [artist copy];
        dispatch_async(dispatch_get_main_queue(), ^{ update(uri, change); });
        return;
    }
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *all = [[defaults dictionaryForKey:SGRKeyArtistReleaseOverrides] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (all.count && !SGRArtistReleaseOverridesValid(all)) return;
    NSMutableDictionary *page = [all[artist] mutableCopy] ?: [NSMutableDictionary dictionary];
    change(page);
    if ([page isEqual:all[artist] ?: @{}]) return;
    all[artist] = page.count ? page : nil;
    if (all.count) {
        if (!SGRArtistReleaseOverridesValid(all)) return;
        [defaults setObject:all forKey:SGRKeyArtistReleaseOverrides];
    } else [defaults removeObjectForKey:SGRKeyArtistReleaseOverrides];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistReleaseOverridesDidChange object:artist];
}

void SGRArtistSetLocalAlbums(NSString *artist, NSArray<NSString *> *albums, BOOL linked) {
    for (NSString *uri in albums) if (!SGRLocalAlbumKey(uri)) return;
    NSArray *ids = [albums copy];
    update(artist, ^(NSMutableDictionary *page) {
        NSMutableOrderedSet *local = [NSMutableOrderedSet orderedSetWithArray:page[@"local"] ?: @[]];
        if (linked) [local addObjectsFromArray:ids];
        else {
            NSMutableArray *order = [page[@"order"] mutableCopy];
            NSMutableDictionary *releases = [page[@"releases"] mutableCopy];
            [local removeObjectsInArray:ids];
            [order removeObjectsInArray:ids];
            [releases removeObjectsForKeys:ids];
            page[@"order"] = order.count ? order : nil;
            page[@"releases"] = releases.count ? releases : nil;
        }
        page[@"local"] = local.count ? local.array : nil;
    });
}

void SGRArtistSetRelease(NSString *artist, NSString *album, NSString *date, NSString *type) {
    if (![album isKindOfClass:NSString.class] || (date && ![date isKindOfClass:NSString.class])) return;
    NSString *uri = [album copy];
    NSMutableDictionary *edit = [NSMutableDictionary dictionary];
    edit[@"date"] = [date stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    edit[@"type"] = [type copy];
    update(artist, ^(NSMutableDictionary *page) {
        NSMutableDictionary *releases = [page[@"releases"] mutableCopy] ?: [NSMutableDictionary dictionary];
        releases[uri] = edit.count ? edit : nil;
        page[@"releases"] = releases.count ? releases : nil;
    });
}

void SGRArtistSetReleaseOrder(NSString *artist, NSArray<NSString *> *order) {
    NSMutableOrderedSet *unique = [NSMutableOrderedSet orderedSet];
    for (NSString *uri in order) {
        if (![uri isKindOfClass:NSString.class]) return;
        [unique addObject:[uri copy]];
    }
    update(artist, ^(NSMutableDictionary *page) {
        page[@"order"] = unique.count ? unique.array : nil;
    });
}

void SGRArtistResetReleases(NSString *artist) {
    update(artist, ^(NSMutableDictionary *page) { [page removeAllObjects]; });
}
