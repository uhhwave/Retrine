#import "ArtistReleaseOverrides.h"
#import "Core/SGLocalize.h"

NSNotificationName const SGRArtistReleaseOverridesDidChange = @"SGRArtistReleaseOverridesDidChange";

NSDictionary *SGRArtistReleaseOverrides(NSString *artist) {
    NSDictionary *page = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyArtistReleaseOverrides][artist];
    return page && SGRArtistReleaseOverridesValid(@{artist:page}) ? page : nil;
}

static NSHashTable<SGSpotifyRelease *> *alternateReleases;

NSString *SGRReleaseEditKey(SGSpotifyRelease *item, NSDictionary *edits) {
    if (item.editions.count < 2) return item.uri;
    if (!alternateReleases) alternateReleases = [NSHashTable weakObjectsHashTable];
    [alternateReleases addObject:item];
    if (!edits.count || edits[item.uri]) return item.uri;
    for (NSString *uri in [item.editions.allObjects sortedArrayUsingSelector:@selector(compare:)])
        if (edits[uri]) return uri;
    return item.uri;
}

NSDictionary *SGRAlbumReleaseOverride(NSString *album) {
    NSDictionary *all = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyArtistReleaseOverrides];
    if (!SGRArtistReleaseOverridesValid(all)) return nil;
    NSDictionary *result = nil;
    for (NSDictionary *page in all.allValues) {
        NSDictionary *edit = page[@"releases"][album];
        if (!edit) for (SGSpotifyRelease *item in alternateReleases) {
            if (![item.editions containsObject:album]) continue;
            for (NSString *uri in item.editions) {
                NSDictionary *other = page[@"releases"][uri];
                if (!other) continue;
                if (edit && ![edit isEqual:other]) return nil;
                edit = other;
            }
        }
        if (!edit) continue;
        if (result && ![result isEqual:edit]) return nil;
        result = edit;
    }
    return result;
}

NSDictionary *SGRReleaseTypeLabels(void) {
    return @{@"album":SGL(@"settings.pixie.category.album", @"Album"),
             @"single":SGL(@"settings.pixie.category.single", @"Single"),
             @"ep":SGL(@"settings.artist.disc.ep", @"EP"),
             @"compilation":SGL(@"settings.pixie.category.compilation", @"Compilation"),
             @"mixtape":SGL(@"settings.artist.disc.mixtape", @"Mixtape")};
}

NSArray<NSString *> *SGRReleaseMetadata(NSArray<NSString *> *parts, NSDictionary *edit) {
    if (!edit || !parts.count) return parts;
    NSMutableArray *result = [parts mutableCopy];
    static NSRegularExpression *segments;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        segments = [NSRegularExpression regularExpressionWithPattern:@"[^•·‧\\s](?:[^•·‧]*[^•·‧\\s])?" options:0 error:nil];
    });
    NSString *type = edit[@"type"] ? SGRReleaseTypeLabels()[edit[@"type"]] : nil;
    NSUInteger segment = 0;
    for (NSUInteger i = 0; i < parts.count && segment < 2; i++) {
        NSString *part = parts[i];
        NSArray *matches = [segments matchesInString:part options:0 range:NSMakeRange(0, part.length)];
        for (NSUInteger n = MIN(matches.count, 2 - segment); n > 0; n--) {
            NSTextCheckingResult *match = matches[n - 1];
            NSString *replacement = segment + n == 1 ? type : edit[@"date"];
            if (replacement) result[i] = [result[i] stringByReplacingCharactersInRange:match.range withString:replacement];
        }
        segment += matches.count;
    }
    if (segment == 1 && edit[@"date"]) [result addObjectsFromArray:@[@"•", edit[@"date"]]];
    return result;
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
