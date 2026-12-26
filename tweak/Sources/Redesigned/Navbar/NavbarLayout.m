// The saved composition of the redesign's bar, as NSUserDefaults property lists, apart from the native look's.
#import "Navbar.h"
#import "Shared/Navigation/Links.h"

NSString *const SGRNavbarID = @"id";
NSString *const SGRNavbarTitle = @"title";
NSString *const SGRNavbarURI = @"uri";
NSString *const SGRNavbarIcon = @"icon";
NSString *const SGRNavbarIconSet = @"iconSet";
NSString *const SGRNavbarHidden = @"hidden";

static NSString *const kNavbarLayout = @"spotifyglass.redesign.navbar.layout";
static NSString *const kNavbarStock = @"spotifyglass.redesign.navbar.stock";
static NSString *const kNavbarSplit = @"spotifyglass.redesign.navbar.apart";
static NSString *const kNavbarSplitWas = @"spotifyglass.redesign.navbar.split";

static NSArray *listOfKind(NSUserDefaults *store, NSString *key, Class kind) {
    NSArray *list = [store arrayForKey:key];
    return [(list ?: @[]) filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id item, NSDictionary *bindings) {
        if (![item isKindOfClass:kind]) return NO;
        if (kind != NSDictionary.class) return YES;
        for (NSString *name in @[SGRNavbarTitle, SGRNavbarURI, SGRNavbarIcon, SGRNavbarIconSet])
            if (item[name] && ![item[name] isKindOfClass:NSString.class]) return NO;
        return [item[SGRNavbarID] isKindOfClass:NSString.class] &&
            (!item[SGRNavbarHidden] || [item[SGRNavbarHidden] isKindOfClass:NSNumber.class]);
    }]];
}

NSArray<NSDictionary *> *SGRNavbarLayout(void) {
    return listOfKind(NSUserDefaults.standardUserDefaults, kNavbarLayout, NSDictionary.class);
}

void SGRSetNavbarLayout(NSArray<NSDictionary *> *layout) {
    [NSUserDefaults.standardUserDefaults setObject:layout ?: @[] forKey:kNavbarLayout];
}

static NSDictionary *stockEntry(id ident) {
    return [ident isKindOfClass:NSString.class] ? @{SGRNavbarID:ident, SGRNavbarTitle:ident} : @{SGRNavbarID:ident};
}

SGRNavbarGroups *SGRReadNavbarGroups(NSUserDefaults *store, NSArray *stock) {
    NSMutableArray *main = [NSMutableArray array], *apart = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableOrderedSet *legacy = [NSMutableOrderedSet orderedSet];
    if (![store objectForKey:kNavbarSplit])
        [legacy addObjectsFromArray:listOfKind(store, kNavbarSplitWas, NSString.class)];
    for (NSDictionary *entry in listOfKind(store, kNavbarSplit, NSDictionary.class)) {
        NSString *ident = entry[SGRNavbarID];
        if (![ident isKindOfClass:NSString.class] || [seen containsObject:ident]) continue;
        [seen addObject:ident];
        [apart addObject:entry];
    }
    for (NSDictionary *entry in listOfKind(store, kNavbarLayout, NSDictionary.class)) {
        NSString *ident = entry[SGRNavbarID];
        if (![ident isKindOfClass:NSString.class] || [seen containsObject:ident]) continue;
        [seen addObject:ident];
        BOOL moved = [legacy containsObject:ident] && ![entry[SGRNavbarHidden] boolValue];
        [legacy removeObject:ident];
        [(moved ? apart : main) addObject:entry];
    }
    SGRNavbarGroups *groups = @[main, apart];
    NSMutableSet *available = [NSMutableSet set];
    for (id ident in stock)
        if ([ident isKindOfClass:NSString.class] && ![seen containsObject:ident] && ![legacy containsObject:ident])
            [available addObject:ident];
    if (available.count) {
        NSMutableSet *missing = [NSMutableSet setWithArray:legacy.array];
        for (NSArray *group in groups) for (NSDictionary *entry in group)
            if (!entry[SGRNavbarURI]) [missing addObject:entry[SGRNavbarID]];
        [missing minusSet:[NSSet setWithArray:stock]];

        NSDictionary *aliases = SGStockNavbarAliases(missing, available, SGRNavbarStockPage);
        for (NSMutableArray *group in groups) for (NSUInteger i = 0; i < group.count; i++) {
            NSDictionary *entry = group[i];
            NSString *ident = entry[SGRNavbarID], *current = aliases[ident];
            if (!current) continue;
            NSMutableDictionary *resolved = [entry mutableCopy];
            resolved[SGRNavbarID] = current;
            if ([entry[SGRNavbarTitle] isEqual:ident]) resolved[SGRNavbarTitle] = current;
            group[i] = resolved;
            [seen addObject:current];
        }
        for (NSUInteger i = 0; i < legacy.count; i++) {
            NSString *current = aliases[legacy[i]];
            if (current) legacy[i] = current;
        }
    }
    for (id ident in stock) {
        if ([seen containsObject:ident]) continue;
        [seen addObject:ident];
        [([legacy containsObject:ident] ? apart : main) addObject:stockEntry(ident)];
        [legacy removeObject:ident];
    }
    for (NSString *ident in legacy) [apart addObject:stockEntry(ident)];
    return groups;
}

NSArray<NSArray<NSDictionary *> *> *SGRVisibleNavbarGroups(SGRNavbarGroups *groups, NSArray *stock, BOOL custom, BOOL *fallback) {
    NSMutableArray *main = [NSMutableArray array], *apart = [NSMutableArray array];
    if (custom) for (NSUInteger i = 0; i < groups.count; i++) {
        for (NSDictionary *entry in groups[i]) {
            if ([entry[SGRNavbarHidden] boolValue] || (!entry[SGRNavbarURI] && ![stock containsObject:entry[SGRNavbarID]])) continue;
            [(i ? apart : main) addObject:entry];
        }
    }
    BOOL empty = !main.count && !apart.count;
    if (fallback) *fallback = custom && empty && stock.count;
    if (empty) for (id ident in stock) [main addObject:stockEntry(ident)];
    return @[main, apart];
}

void SGRSaveNavbarGroups(SGRNavbarGroups *groups) {
    CFPreferencesSetMultiple((__bridge CFDictionaryRef)@{kNavbarLayout:groups[0], kNavbarSplit:groups[1]},
                             (__bridge CFArrayRef)@[kNavbarSplitWas], kCFPreferencesCurrentApplication,
                             kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    SGRRefreshTabBar();
}

NSString *SGRStockTabTitle(NSString *title) {
    if (![title isEqual:@"검색하기"]) return title;
    NSString *uri = SGRNavbarStockPage(title);
    return [uri isEqual:@"spotify:search"] || [uri isEqual:@"spotify:find"] ? @"검색" : title;
}

NSString *SGRNavbarEntryTitle(NSDictionary *entry) {
    NSString *title = entry[SGRNavbarTitle], *ident = entry[SGRNavbarID];
    if (![ident isKindOfClass:NSString.class]) return nil;
    if (entry[SGRNavbarURI]) return title.length ? title : entry[SGRNavbarURI];
    if (title.length && ![title isEqual:ident]) return title;
    return SGRStockTabTitle(ident);
}

NSArray<NSDictionary *> *SGRNavbarSplit(void) {
    return listOfKind(NSUserDefaults.standardUserDefaults, kNavbarSplit, NSDictionary.class);
}

void SGRSetNavbarSplit(NSArray<NSDictionary *> *split) {
    [NSUserDefaults.standardUserDefaults setObject:split ?: @[] forKey:kNavbarSplit];
}

NSArray<NSString *> *SGRNavbarStock(void) {
    return listOfKind(NSUserDefaults.standardUserDefaults, kNavbarStock, NSString.class);
}

void SGRSetNavbarStock(NSArray<NSString *> *stock) {
    [NSUserDefaults.standardUserDefaults setObject:stock ?: @[] forKey:kNavbarStock];
}

NSNotificationName const SGRNavbarStockDidChange = @"SGRNavbarStockDidChange";
static NSArray *sg_stockSlots, *sg_stockIDs;
static BOOL sg_fullyLabelled;

void SGRObserveNavbarStock(NSArray *slots, BOOL fullyLabelled) {
    if ([slots isEqual:sg_stockSlots] && fullyLabelled == sg_fullyLabelled) return;
    sg_stockSlots = [slots copy];
    sg_fullyLabelled = fullyLabelled;
    NSMutableArray *ids = [NSMutableArray array];
    for (id key in slots) if ([key isKindOfClass:NSString.class]) [ids addObject:key];
    sg_stockIDs = ids;
    if (fullyLabelled && slots.count && ![slots isEqual:SGRNavbarStock()]) SGRSetNavbarStock(slots);
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGRNavbarStockDidChange object:nil];
    });
}

NSArray *SGRCurrentNavbarStock(BOOL includeAnonymousSlots) {
    return (includeAnonymousSlots ? sg_stockSlots : sg_stockIDs) ?: SGRNavbarStock();
}

// Read again from Spotify every launch, so it is not stored. Read and written on the main thread only.
static NSDictionary<NSString *, NSString *> *sg_stockURIs;

NSDictionary<NSString *, NSString *> *SGRNavbarStockURIs(void) {
    return sg_stockURIs ?: @{};
}

NSString *SGRNavbarStockPage(NSString *title) {
    return title ? SGRNavbarStockURIs()[title] ?: SGStockNavbarPage(title) : nil;
}

void SGRSetNavbarStockURIs(NSDictionary<NSString *, NSString *> *urisByTitle) {
    NSDictionary<NSString *, NSString *> *uris = [urisByTitle copy] ?: @{};
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGRSetNavbarStockURIs(uris); });
        return;
    }
    if ([uris isEqualToDictionary:SGRNavbarStockURIs()]) return;
    sg_stockURIs = uris;
    SGRRefreshTabBar();
}

NSURL *SGRNavbarTabURL(NSString *uri) {
    NSURL *url = SGSpotifyURIFromText(uri);
    if ([url.absoluteString isEqualToString:@"spotify:collection:playlists"]) return [NSURL URLWithString:@"spotify:playlists"];
    return url;
}
