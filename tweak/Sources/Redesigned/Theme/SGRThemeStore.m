#import "SGRThemeStore.h"

NSNotificationName const SGRThemeStored = @"spotifyglass.redesign.theme.stored";

BOOL SGRThemeValidName(NSString *name) {
    return [name isKindOfClass:NSString.class] && name.length <= SGRThemeNameLimit &&
        [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length &&
        [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound &&
        [name rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location == NSNotFound;
}

static BOOL validRoles(NSDictionary *roles) {
    if (![roles isKindOfClass:NSDictionary.class] || roles.count > SGRThemeRoles.count) return NO;
    for (NSString *key in roles) {
        NSNumber *rgb = roles[key];
        if (![SGRThemeRoles containsObject:key] || ![rgb isKindOfClass:NSNumber.class] ||
            CFGetTypeID((__bridge CFTypeRef)rgb) == CFBooleanGetTypeID()) return NO;
        double value = rgb.doubleValue;
        if (!(value >= 0 && value <= 0xFFFFFF && floor(value) == value)) return NO;
    }
    return YES;
}

// Keep the selection and the presets in one value: a partial restore can never orphan a selection.
BOOL SGRThemeValid(id document) {
    if (![document isKindOfClass:NSDictionary.class] || [document count] != 2) return NO;
    NSArray *custom = document[@"custom"];
    NSString *active = document[@"active"];
    if (![custom isKindOfClass:NSArray.class] || custom.count > SGRThemeLimit ||
        ![active isKindOfClass:NSString.class] || active.length > 36) return NO;
    NSMutableSet *ids = [NSMutableSet setWithArray:SGRThemeTemplates];
    for (NSDictionary *item in custom) {
        if (![item isKindOfClass:NSDictionary.class] || item.count != 5) return NO;
        NSString *identifier = item[@"id"];
        NSDictionary *pages = item[@"pages"];
        if (![identifier isKindOfClass:NSString.class] || identifier.length != 36 ||
            ![[[NSUUID alloc] initWithUUIDString:identifier].UUIDString isEqual:identifier] || [ids containsObject:identifier] ||
            !SGRThemeValidName(item[@"name"]) || ![SGRThemeTemplates containsObject:item[@"base"]] ||
            !validRoles(item[@"roles"]) || ![pages isKindOfClass:NSDictionary.class] || pages.count > SGRThemePages.count) return NO;
        for (NSString *page in pages)
            if (![SGRThemePages containsObject:page] || !validRoles(pages[page])) return NO;
        [ids addObject:identifier];
    }
    return [ids containsObject:active];
}

NSDictionary *SGRThemeDocument(void) {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyTheme];
    return SGRThemeValid(stored) ? stored : @{@"active":SGRThemeDark, @"custom":@[]};
}

static BOOL save(NSString *active, NSArray *presets) {
    if (!active) return NO;
    NSDictionary *document = @{@"active":active, @"custom":presets};
    if (!SGRThemeValid(document)) return NO;
    [NSUserDefaults.standardUserDefaults setObject:document forKey:SGRKeyTheme];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRThemeStored object:nil];
    return YES;
}

NSDictionary *SGRThemePreset(NSString *identifier) {
    if ([SGRThemeTemplates containsObject:identifier])
        return @{@"id":identifier, @"base":identifier, @"roles":@{}, @"pages":@{}};
    for (NSDictionary *item in SGRThemeDocument()[@"custom"])
        if ([item[@"id"] isEqual:identifier]) return item;
    return nil;
}

BOOL SGRThemeSelect(NSString *identifier) {
    return save(identifier, SGRThemeDocument()[@"custom"]);
}

NSString *SGRThemeDuplicate(NSString *identifier, NSString *name) {
    NSMutableDictionary *copy = [SGRThemePreset(identifier) mutableCopy];
    if (!copy || !SGRThemeValidName(name)) return nil;
    copy[@"name"] = name;
    copy[@"id"] = NSUUID.UUID.UUIDString;
    NSArray *presets = [SGRThemeDocument()[@"custom"] arrayByAddingObject:copy];
    return save(copy[@"id"], presets) ? copy[@"id"] : nil;
}

static BOOL update(NSString *identifier, void (^change)(NSMutableDictionary *)) {
    NSDictionary *document = SGRThemeDocument();
    NSString *active = document[@"active"];
    NSMutableArray *presets = [document[@"custom"] mutableCopy];
    for (NSUInteger i = 0; i < presets.count; i++) {
        if (![presets[i][@"id"] isEqual:identifier]) continue;
        if (change) {
            NSMutableDictionary *preset = [presets[i] mutableCopy];
            change(preset);
            presets[i] = preset;
        } else {
            [presets removeObjectAtIndex:i];
            if ([identifier isEqual:active]) active = SGRThemeDark;
        }
        return save(active, presets);
    }
    return NO;
}

BOOL SGRThemeRename(NSString *identifier, NSString *name) {
    return update(identifier, ^(NSMutableDictionary *item) { item[@"name"] = name; });
}

BOOL SGRThemeDelete(NSString *identifier) { return update(identifier, nil); }

BOOL SGRThemeSetColor(NSString *identifier, NSString *page, NSString *role, NSNumber *rgb) {
    if (![SGRThemeRoles containsObject:role] || (page && ![SGRThemePages containsObject:page])) return NO;
    return update(identifier, ^(NSMutableDictionary *item) {
        NSMutableDictionary *pages = [item[@"pages"] mutableCopy];
        NSMutableDictionary *roles = [(page ? pages[page] : item[@"roles"]) mutableCopy] ?: [NSMutableDictionary dictionary];
        roles[role] = rgb;
        if (page) pages[page] = roles.count ? roles : nil;
        else item[@"roles"] = roles;
        item[@"pages"] = pages;
    });
}

BOOL SGRThemeReset(NSString *identifier, NSString *page) {
    if (page && ![SGRThemePages containsObject:page]) return NO;
    return update(identifier, ^(NSMutableDictionary *item) {
        if (!page) {
            item[@"roles"] = @{};
            item[@"pages"] = @{};
        } else {
            NSMutableDictionary *pages = [item[@"pages"] mutableCopy];
            [pages removeObjectForKey:page];
            item[@"pages"] = pages;
        }
    });
}
