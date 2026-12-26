// The saved composition of the bar, as NSUserDefaults property lists.
#import "Navbar.h"
#import "Shared/Navigation/StockNavbar.h"

NSString *const SGNavbarID = @"id";
NSString *const SGNavbarTitle = @"title";
NSString *const SGNavbarURI = @"uri";
NSString *const SGNavbarIcon = @"icon";
NSString *const SGNavbarIconSet = @"iconSet";
NSString *const SGNavbarHidden = @"hidden";

static NSString *const kNavbarLayout = @"spotifyglass.navbar.layout";
static NSString *const kNavbarStock = @"spotifyglass.navbar.stock";
static NSString *const kNavbarSplit = @"spotifyglass.navbar.split";

static NSArray *listOfKind(NSString *key, Class kind) {
    NSArray *list = [NSUserDefaults.standardUserDefaults arrayForKey:key];
    return [(list ?: @[]) filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id item, NSDictionary *bindings) {
        if (![item isKindOfClass:kind]) return NO;
        if (kind != NSDictionary.class) return YES;
        for (NSString *name in @[SGNavbarTitle, SGNavbarURI, SGNavbarIcon, SGNavbarIconSet])
            if (item[name] && ![item[name] isKindOfClass:NSString.class]) return NO;
        return [item[SGNavbarID] isKindOfClass:NSString.class] &&
            (!item[SGNavbarHidden] || [item[SGNavbarHidden] isKindOfClass:NSNumber.class]);
    }]];
}

NSArray<NSDictionary *> *SGNavbarLayout(void) {
    return listOfKind(kNavbarLayout, NSDictionary.class);
}

void SGSetNavbarLayout(NSArray<NSDictionary *> *layout) {
    [NSUserDefaults.standardUserDefaults setObject:layout ?: @[] forKey:kNavbarLayout];
}

NSArray<NSString *> *SGNavbarSplit(void) {
    return listOfKind(kNavbarSplit, NSString.class);
}

void SGSetNavbarSplit(NSArray<NSString *> *split) {
    [NSUserDefaults.standardUserDefaults setObject:split ?: @[] forKey:kNavbarSplit];
}

NSArray<NSString *> *SGNavbarStock(void) {
    return listOfKind(kNavbarStock, NSString.class);
}

void SGResolveNavbar(NSArray *stock, NSArray **layout, NSArray **split) {
    NSMutableArray *missing = [NSMutableArray array], *available = [stock mutableCopy];
    NSMutableArray *splitOnly = [*split mutableCopy];
    for (NSDictionary *entry in *layout) {
        NSString *ident = entry[SGNavbarID];
        if (![ident isKindOfClass:NSString.class]) continue;
        [splitOnly removeObject:ident];
        [available removeObject:ident];
        if (!entry[SGNavbarURI] && ![stock containsObject:ident]) [missing addObject:ident];
    }
    [available removeObjectsInArray:splitOnly];
    [splitOnly removeObjectsInArray:stock];
    [missing addObjectsFromArray:splitOnly];
    NSDictionary *aliases = SGStockNavbarAliases(missing, available, SGStockNavbarPage);
    if (!aliases.count) return;

    NSMutableArray *entries = [*layout mutableCopy], *apart = [*split mutableCopy];
    for (NSUInteger i = 0; i < entries.count; i++) {
        NSDictionary *entry = entries[i];
        NSString *ident = entry[SGNavbarID];
        if (entry[SGNavbarURI] || !ident || !aliases[ident]) continue;
        NSMutableDictionary *resolved = [entry mutableCopy];
        resolved[SGNavbarID] = aliases[ident];
        if ([entry[SGNavbarTitle] isEqual:ident]) resolved[SGNavbarTitle] = aliases[ident];
        entries[i] = resolved;
    }
    for (NSUInteger i = 0; i < apart.count; i++)
        if (aliases[apart[i]]) apart[i] = aliases[apart[i]];
    *layout = entries;
    *split = apart;
}

NSMutableArray<NSMutableDictionary *> *SGNavbarEditorEntries(NSMutableArray **split) {
    NSArray *stock = SGNavbarStock(), *layout = SGNavbarLayout(), *apart = SGNavbarSplit();
    SGResolveNavbar(stock, &layout, &apart);
    *split = [apart mutableCopy];
    NSMutableArray<NSMutableDictionary *> *entries = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSDictionary *entry in layout) {
        NSString *ident = entry[SGNavbarID];
        if (![ident isKindOfClass:NSString.class]) continue;
        [seen addObject:ident];
        [entries addObject:[entry mutableCopy]];
    }
    for (NSString *ident in stock) {
        if ([seen containsObject:ident]) continue;
        [entries addObject:[@{SGNavbarID: ident, SGNavbarTitle: ident} mutableCopy]];
    }
    return entries;
}

void SGSaveNavbarEditor(NSArray *entries, NSArray *split) {
    SGSetNavbarLayout(entries);
    SGSetNavbarSplit(split);
    SGRefreshTabBar();
}

void SGSetNavbarStock(NSArray<NSString *> *stock) {
    if (!stock.count || [stock containsObject:@""] || [NSSet setWithArray:stock].count != stock.count ||
        [stock isEqual:SGNavbarStock()]) return;
    [NSUserDefaults.standardUserDefaults setObject:stock forKey:kNavbarStock];
}
