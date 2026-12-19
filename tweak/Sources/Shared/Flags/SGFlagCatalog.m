#import "Flags.h"
#import "Core/SGLocalize.h"

static BOOL integer(NSNumber *number) {
    return [number isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)number) == CFNumberGetTypeID() &&
        !CFNumberIsFloatType((__bridge CFNumberRef)number) &&
        [number isEqualToNumber:@(number.longValue)];
}

static BOOL readEntry(NSDictionary *row, SGFlagDef *entry, const char *previous) {
    if (![row isKindOfClass:NSDictionary.class]) return NO;
    NSString *key = row[@"key"], *type = row[@"type"];
    if (![key isKindOfClass:NSString.class] ||
        [key rangeOfString:@"^ios-[a-z0-9-]+\\.[A-Za-z0-9_.-]+\\z" options:NSRegularExpressionSearch].location == NSNotFound ||
        (previous && strcmp(previous, key.UTF8String) >= 0)) return NO;
    if ([type isEqual:@"Bool"]) entry->type = SGFlagBool;
    else if ([type isEqual:@"Int"]) entry->type = SGFlagInt;
    else if ([type isEqual:@"Enum"]) entry->type = SGFlagEnum;
    else if ([type isEqual:@"Unknown"]) entry->type = SGFlagUnknown;
    else return NO;
    NSNumber *value = row[@"value"], *lower = row[@"lower"], *upper = row[@"upper"];
    if (!integer(value) || !integer(lower) || !integer(upper)) return NO;
    entry->value = value.longValue;
    entry->lower = lower.longValue;
    entry->upper = upper.longValue;
    if (entry->type == SGFlagInt) {
        if (entry->lower > entry->value || entry->value > entry->upper) return NO;
    } else {
        if (entry->lower || entry->upper) return NO;
        if (entry->value && !(entry->type == SGFlagBool && entry->value == 1)) return NO;
    }
    entry->key = strdup(key.UTF8String);
    return entry->key != NULL;
}

SGFlagCatalog SGGetFlagCatalog(void) {
    static SGFlagCatalog catalog;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *url = [SGResourceBundle() URLForResource:@"flags" withExtension:@"plist"];
        NSData *data = url ? [NSData dataWithContentsOfURL:url] : nil;
        if (!data) return;
        NSPropertyListFormat format;
        NSDictionary *root = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable
                                                                       format:&format error:nil];
        if (![root isKindOfClass:NSDictionary.class] || format != NSPropertyListBinaryFormat_v1_0 ||
            !integer(root[@"schemaVersion"]) || ![root[@"schemaVersion"] isEqual:@1]) return;
        for (NSString *field in @[@"spotifyVersion", @"spotifyBuild", @"mainUUID"]) {
            if (![root[field] isKindOfClass:NSString.class] || ![root[field] length]) return;
        }
        if ([root[@"mainUUID"] rangeOfString:@"^[0-9a-fA-F]{32}\\z" options:NSRegularExpressionSearch].location == NSNotFound) return;
        NSArray *rows = root[@"flags"];
        if (![rows isKindOfClass:NSArray.class] || !rows.count) return;
        SGFlagDef *entries = calloc(rows.count, sizeof *entries);
        if (!entries) return;
        for (NSUInteger i = 0; i < rows.count; i++) {
            if (!readEntry(rows[i], &entries[i], i ? entries[i - 1].key : NULL)) {
                for (NSUInteger j = 0; j < i; j++) free((void *)entries[j].key);
                free(entries);
                return;
            }
        }
        catalog = (SGFlagCatalog){entries, rows.count};
    });
    return catalog;
}
