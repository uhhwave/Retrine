#import <Foundation/Foundation.h>

#ifndef SGRHomeSectionIDCustomShortcuts
#define SGRHomeSectionIDCustomShortcuts @"__retrine.customShortcuts"
#endif
#ifndef SGRHomeSectionIDShortcuts
#define SGRHomeSectionIDShortcuts @"__retrine.shortcuts"
#endif
#ifndef SGRHomeSectionIDDJ
#define SGRHomeSectionIDDJ @"__retrine.dj"
#endif

#ifndef SGRHomeMaxCustomShortcuts
#define SGRHomeMaxCustomShortcuts ((NSUInteger)24)
#endif

static NSString *const SGRHomeShortcutKeyID = @"id";
static NSString *const SGRHomeShortcutKeyTitle = @"title";
static NSString *const SGRHomeShortcutKeyTarget = @"target";
static NSString *const SGRHomeShortcutKeySymbol = @"symbol";

static NSString *const SGRHomeShortcutTargetListeningStats = @"retrine-home:listening-stats";
static NSString *const SGRHomeShortcutTargetAudioEffects = @"retrine-home:audio-effects";
static NSString *const SGRHomeShortcutTargetRetrineSettings = @"retrine-home:retrine-settings";
static NSString *const SGRHomeShortcutTargetLikedSongs = @"spotify:collection:tracks";
static NSString *const SGRHomeShortcutTargetLocalFiles = @"retrine-home:local-files";
static NSString *const SGRHomeShortcutTargetRadio = @"retrine-home:radio";

static inline BOOL sgr_homeIsNonBoolNumber(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID();
}

static inline BOOL sgr_homeMatchesPattern(NSString *text, NSString *pattern) {
    return text.length > 0 && [text rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound;
}

static inline BOOL sgr_homeIsBuiltInTarget(NSString *target) {
    return [target isEqualToString:SGRHomeShortcutTargetListeningStats] ||
           [target isEqualToString:SGRHomeShortcutTargetAudioEffects] ||
           [target isEqualToString:SGRHomeShortcutTargetRetrineSettings] ||
           [target isEqualToString:SGRHomeShortcutTargetLocalFiles] ||
           [target isEqualToString:SGRHomeShortcutTargetRadio];
}

static inline BOOL SGRHomeSectionOrderValid(id value) {
    if (![value isKindOfClass:NSArray.class]) return NO;
    NSArray *list = (NSArray *)value;
    if (list.count > 256) return NO;
    NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:list.count];
    for (id item in list) {
        if (![item isKindOfClass:NSString.class]) return NO;
        NSString *name = (NSString *)item;
        NSString *trimmed = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!trimmed.length || name.length > 256 ||
            [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
            [seen containsObject:name]) return NO;
        [seen addObject:name];
    }
    return YES;
}

static inline NSArray<NSString *> *SGRHomeApplySectionOrder(NSArray<NSString *> *available, NSArray<NSString *> *savedOrder) {
    if (!available.count) return @[];
    NSMutableOrderedSet<NSString *> *availableSet = [NSMutableOrderedSet orderedSet];
    for (id entry in available) {
        if ([entry isKindOfClass:NSString.class] && ((NSString *)entry).length) [availableSet addObject:entry];
    }
    if (!savedOrder.count) return availableSet.array;

    NSMutableArray<NSString *> *ordered = [NSMutableArray arrayWithCapacity:availableSet.count];
    NSMutableSet<NSString *> *placed = [NSMutableSet setWithCapacity:availableSet.count];
    for (id entry in savedOrder) {
        if (![entry isKindOfClass:NSString.class]) continue;
        if ([availableSet containsObject:entry] && ![placed containsObject:entry]) {
            [ordered addObject:entry];
            [placed addObject:entry];
        }
    }
    for (NSString *entry in availableSet) {
        if (![placed containsObject:entry]) {
            [ordered addObject:entry];
            [placed addObject:entry];
        }
    }
    return ordered;
}

static inline NSArray<NSNumber *> *SGRHomeOrderedSectionIndices(NSArray *sectionIdentities, NSArray<NSString *> *savedOrder) {
    NSUInteger count = sectionIdentities.count;
    if (!count) return @[];
    NSMutableArray<NSNumber *> *result = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; i++) [result addObject:@(i)];
    if (!savedOrder.count) return result;

    NSMutableArray<NSNumber *> *reorderableSlots = [NSMutableArray array];
    NSMutableArray<NSString *> *availableIDs = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray<NSNumber *> *> *indicesByID = [NSMutableDictionary dictionary];

    for (NSUInteger i = 0; i < count; i++) {
        id entry = sectionIdentities[i];
        if (![entry isKindOfClass:NSString.class] || !((NSString *)entry).length) continue;
        NSString *ident = (NSString *)entry;
        [reorderableSlots addObject:@(i)];
        NSMutableArray<NSNumber *> *bucket = indicesByID[ident];
        if (!bucket) {
            bucket = [NSMutableArray array];
            indicesByID[ident] = bucket;
            [availableIDs addObject:ident];
        }
        [bucket addObject:@(i)];
    }
    if (reorderableSlots.count <= 1) return result;

    NSArray<NSString *> *orderedIDs = SGRHomeApplySectionOrder(availableIDs, savedOrder);
    NSMutableArray<NSNumber *> *orderedSectionIndices = [NSMutableArray arrayWithCapacity:reorderableSlots.count];
    for (NSString *ident in orderedIDs) {
        NSArray<NSNumber *> *bucket = indicesByID[ident];
        if (bucket.count) [orderedSectionIndices addObjectsFromArray:bucket];
    }
    if (orderedSectionIndices.count != reorderableSlots.count) return result;

    for (NSUInteger k = 0; k < reorderableSlots.count; k++) {
        NSUInteger slot = reorderableSlots[k].unsignedIntegerValue;
        result[slot] = orderedSectionIndices[k];
    }
    return result;
}

static inline NSUInteger SGRHomeCustomShortcutsSlotIndex(NSArray *sectionIdentities, NSArray<NSString *> *savedOrder) {
    if (!savedOrder.count || ![savedOrder containsObject:SGRHomeSectionIDCustomShortcuts]) return 0;
    NSMutableArray<NSString *> *combined = [NSMutableArray arrayWithObject:SGRHomeSectionIDCustomShortcuts];
    NSMutableDictionary<NSString *, NSNumber *> *counts = [NSMutableDictionary dictionary];
    for (id entry in sectionIdentities) {
        if (![entry isKindOfClass:NSString.class] || !((NSString *)entry).length) continue;
        NSString *ident = (NSString *)entry;
        if (!counts[ident]) [combined addObject:ident];
        counts[ident] = @(counts[ident].unsignedIntegerValue + 1);
    }
    NSArray<NSString *> *ordered = SGRHomeApplySectionOrder(combined, savedOrder);
    NSUInteger beforeCount = 0;
    for (NSString *ident in ordered) {
        if ([ident isEqualToString:SGRHomeSectionIDCustomShortcuts]) break;
        beforeCount += counts[ident].unsignedIntegerValue;
    }
    return beforeCount;
}

static inline NSString *sgr_homeNormalizeSpotifyPublicPieces(NSArray<NSString *> *pieces, NSArray<NSURLQueryItem *> *query) {
    if (pieces.count == 4 && [pieces[0] isEqualToString:@"user"] &&
        [pieces[2] isEqualToString:@"playlist"] && sgr_homeMatchesPattern(pieces[3], @"\\A[A-Za-z0-9]{22}\\z")) {
        return [@"spotify:playlist:" stringByAppendingString:pieces[3]];
    }
    if (pieces.count == 2 && [pieces[0] isEqualToString:@"collection"] && [pieces[1] isEqualToString:@"tracks"]) {
        return SGRHomeShortcutTargetLikedSongs;
    }
    if (pieces.count != 2) return nil;
    NSString *kind = pieces[0], *identifier = pieces[1];
    if ([kind isEqualToString:@"user"]) {
        if (!sgr_homeMatchesPattern(identifier, @"\\A[A-Za-z0-9._~-]{1,255}\\z") ||
            [identifier isEqualToString:@"."] || [identifier isEqualToString:@".."]) return nil;
        return [NSString stringWithFormat:@"spotify:user:%@", identifier];
    }
    if (![@[@"track", @"album", @"artist", @"playlist", @"show", @"episode"] containsObject:kind] ||
        !sgr_homeMatchesPattern(identifier, @"\\A[A-Za-z0-9]{22}\\z")) return nil;
    NSString *uri = [NSString stringWithFormat:@"spotify:%@:%@", kind, identifier];
    if ([kind isEqualToString:@"episode"]) {
        for (NSURLQueryItem *item in query) {
            if (![item.name isEqualToString:@"t"]) continue;
            if (sgr_homeMatchesPattern(item.value, @"\\A[0-9]+\\z")) uri = [uri stringByAppendingFormat:@"?t=%@", item.value];
            break;
        }
    }
    return uri;
}

static inline NSString *sgr_homeNormalizeOpenSpotifyURL(NSString *text) {
    NSURLComponents *parts = [NSURLComponents componentsWithString:text];
    if (!parts) return nil;
    if (![parts.scheme.lowercaseString isEqualToString:@"https"]) return nil;
    if (![parts.host.lowercaseString isEqualToString:@"open.spotify.com"]) return nil;
    if (parts.user || parts.password || (parts.port && parts.port.integerValue != 443)) return nil;
    NSString *rawPath = parts.percentEncodedPath;
    if (![rawPath hasPrefix:@"/"]) return nil;
    while (rawPath.length > 1 && [rawPath hasSuffix:@"/"]) rawPath = [rawPath substringToIndex:rawPath.length - 1];
    if (rawPath.length <= 1) return nil;

    NSArray<NSString *> *encoded = [[rawPath substringFromIndex:1] componentsSeparatedByString:@"/"];
    NSMutableArray<NSString *> *decoded = [NSMutableArray arrayWithCapacity:encoded.count];
    NSMutableArray<NSString *> *cleanEncoded = [NSMutableArray arrayWithCapacity:encoded.count];
    for (NSString *piece in encoded) {
        if (!piece.length) return nil;
        NSString *plain = piece.stringByRemovingPercentEncoding;
        if (!plain.length || [plain isEqualToString:@"."] || [plain isEqualToString:@".."] ||
            [plain rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
        [decoded addObject:plain];
        [cleanEncoded addObject:piece];
    }
    if (sgr_homeMatchesPattern(decoded.firstObject, @"\\Aintl-[A-Za-z]{2}(-[A-Za-z]{2})?\\z")) {
        [decoded removeObjectAtIndex:0];
        [cleanEncoded removeObjectAtIndex:0];
    }
    if ([decoded.firstObject isEqualToString:@"embed"]) {
        [decoded removeObjectAtIndex:0];
        [cleanEncoded removeObjectAtIndex:0];
    }
    if (!decoded.count) return nil;
    NSString *canonicalURI = sgr_homeNormalizeSpotifyPublicPieces(decoded, parts.queryItems);
    if (canonicalURI) return canonicalURI;
    return [@"https://open.spotify.com/" stringByAppendingString:[cleanEncoded componentsJoinedByString:@"/"]];
}

static inline NSString *sgr_homeNormalizeSpotifyURI(NSString *text) {
    NSString *rest = [text substringFromIndex:@"spotify:".length];
    if (!rest.length) return nil;
    if ([rest hasPrefix:@"//"]) {
        NSString *afterSlashes = [rest substringFromIndex:2];
        if (!afterSlashes.length) return nil;
        NSString *lower = afterSlashes.lowercaseString;
        if ([lower hasPrefix:@"open.spotify.com/"]) {
            return sgr_homeNormalizeOpenSpotifyURL([@"https://" stringByAppendingString:afterSlashes]);
        }
        NSURLComponents *parts = [NSURLComponents componentsWithString:[@"spotify://" stringByAppendingString:afterSlashes]];
        if (!parts || !parts.percentEncodedHost.length || parts.user || parts.password || parts.port) return nil;
        NSString *host = parts.percentEncodedHost;
        if (!sgr_homeMatchesPattern(host, @"\\A[A-Za-z0-9._-]+\\z")) return nil;
        NSMutableArray<NSString *> *segments = [NSMutableArray arrayWithObject:host];
        if (parts.percentEncodedPath.length > 1) {
            NSString *trimmedPath = parts.percentEncodedPath;
            while (trimmedPath.length > 1 && [trimmedPath hasSuffix:@"/"])
                trimmedPath = [trimmedPath substringToIndex:trimmedPath.length - 1];
            for (NSString *seg in [[trimmedPath substringFromIndex:1] componentsSeparatedByString:@"/"]) {
                if (!seg.length || [seg isEqualToString:@"."] || [seg isEqualToString:@".."]) return nil;
                [segments addObject:seg];
            }
        }
        NSString *joined = [segments componentsJoinedByString:@":"];
        if (parts.percentEncodedQuery.length) joined = [joined stringByAppendingFormat:@"?%@", parts.percentEncodedQuery];
        return [@"spotify:" stringByAppendingString:joined];
    }
    NSRange queryRange = [rest rangeOfString:@"?"];
    NSRange fragmentRange = [rest rangeOfString:@"#"];
    NSUInteger bodyEnd = rest.length;
    if (queryRange.location != NSNotFound) bodyEnd = MIN(bodyEnd, queryRange.location);
    if (fragmentRange.location != NSNotFound) bodyEnd = MIN(bodyEnd, fragmentRange.location);
    NSString *body = [rest substringToIndex:bodyEnd];
    if (!body.length) return nil;
    NSArray<NSString *> *parts = [body componentsSeparatedByString:@":"];
    if (!sgr_homeMatchesPattern(parts.firstObject, @"\\A[A-Za-z0-9._-]+\\z")) return nil;
    for (NSString *part in parts) {
        if (!part.length) return nil;
    }
    NSString *normalized = [@"spotify:" stringByAppendingString:rest];
    return [NSURL URLWithString:normalized] ? normalized : nil;
}

static inline NSString *SGRHomeNormalizeShortcutTarget(NSString *raw) {
    if (![raw isKindOfClass:NSString.class]) return nil;
    NSString *trimmed = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length || trimmed.length > 2048 ||
        [trimmed lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 2048) return nil;
    if ([trimmed rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound ||
        [trimmed rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
    static NSCharacterSet *forbidden;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ forbidden = [NSCharacterSet characterSetWithCharactersInString:@"\\<>\"'"]; });
    if ([trimmed rangeOfCharacterFromSet:forbidden].location != NSNotFound) return nil;
    if (sgr_homeIsBuiltInTarget(trimmed)) return trimmed;
    NSString *lower = trimmed.lowercaseString;
    if ([lower hasPrefix:@"spotify:"]) return sgr_homeNormalizeSpotifyURI(trimmed);
    if ([lower hasPrefix:@"https://"]) return sgr_homeNormalizeOpenSpotifyURL(trimmed);
    return nil;
}

static inline NSString *SGRHomeSymbolForTarget(NSString *target) {
    if (![target isKindOfClass:NSString.class] || !target.length) return @"link";
    if ([target isEqualToString:SGRHomeShortcutTargetListeningStats]) return @"chart.bar.xaxis";
    if ([target isEqualToString:SGRHomeShortcutTargetAudioEffects]) return @"slider.vertical.3";
    if ([target isEqualToString:SGRHomeShortcutTargetRetrineSettings]) return @"gearshape.fill";
    if ([target isEqualToString:SGRHomeShortcutTargetLikedSongs]) return @"heart.fill";
    if ([target isEqualToString:SGRHomeShortcutTargetLocalFiles]) return @"folder.fill";
    if ([target isEqualToString:SGRHomeShortcutTargetRadio]) return @"dot.radiowaves.left.and.right";
    if ([target hasPrefix:@"spotify:playlist:"]) return @"music.note.list";
    if ([target hasPrefix:@"spotify:album:"]) return @"square.stack.fill";
    if ([target hasPrefix:@"spotify:artist:"]) return @"music.mic";
    if ([target hasPrefix:@"spotify:track:"]) return @"music.note";
    if ([target hasPrefix:@"spotify:show:"] || [target hasPrefix:@"spotify:episode:"]) return @"mic.fill";
    if ([target hasPrefix:@"spotify:collection"]) return @"books.vertical.fill";
    if ([target isEqualToString:@"spotify:search"] || [target isEqualToString:@"spotify:find"]) return @"magnifyingglass";
    return @"link";
}

static inline NSInteger SGRHomeClampShortcutRows(NSInteger rows) {
    if (rows <= 0) return 0;
    if (rows < 2) return 2;
    return rows > 4 ? 4 : rows;
}

static inline BOOL SGRHomeShortcutRowsValid(id value) {
    if (!sgr_homeIsNonBoolNumber(value)) return NO;
    NSInteger rows = [value integerValue];
    return (rows == 0 || rows == 2 || rows == 3 || rows == 4) && [value isEqual:@(rows)];
}

static inline NSUInteger SGRHomeCustomShortcutsRowCount(NSUInteger itemCount, NSInteger rowsSetting) {
    if (itemCount == 0) return 0;
    NSInteger clamped = SGRHomeClampShortcutRows(rowsSetting);
    if (clamped == 0) return 1;
    NSUInteger needed = (itemCount + 1) / 2;
    return MIN((NSUInteger)clamped, MAX((NSUInteger)1, needed));
}

static inline BOOL SGRHomeCustomShortcutsValid(id value) {
    if (![value isKindOfClass:NSArray.class]) return NO;
    NSArray *list = (NSArray *)value;
    if (list.count > SGRHomeMaxCustomShortcuts) return NO;
    static NSSet<NSString *> *allowedKeys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        allowedKeys = [NSSet setWithObjects:SGRHomeShortcutKeyID, SGRHomeShortcutKeyTitle,
                                            SGRHomeShortcutKeyTarget, SGRHomeShortcutKeySymbol, nil];
    });
    NSMutableSet<NSString *> *seenIDs = [NSMutableSet setWithCapacity:list.count];
    for (id entry in list) {
        if (![entry isKindOfClass:NSDictionary.class]) return NO;
        NSDictionary *dict = (NSDictionary *)entry;
        if (dict.count != allowedKeys.count) return NO;
        for (id key in dict) {
            if (![key isKindOfClass:NSString.class] || ![allowedKeys containsObject:key]) return NO;
            if (![dict[key] isKindOfClass:NSString.class]) return NO;
        }
        NSString *identifier = dict[SGRHomeShortcutKeyID];
        NSString *title = dict[SGRHomeShortcutKeyTitle];
        NSString *target = dict[SGRHomeShortcutKeyTarget];
        NSString *symbol = dict[SGRHomeShortcutKeySymbol];
        if (!identifier.length || identifier.length > 128 ||
            [identifier rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
            [seenIDs containsObject:identifier]) return NO;
        NSString *trimmedTitle = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!trimmedTitle.length || title.length > 120 ||
            [title rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return NO;
        if (!SGRHomeNormalizeShortcutTarget(target)) return NO;
        if (!symbol.length || symbol.length > 80 ||
            !sgr_homeMatchesPattern(symbol, @"\\A[A-Za-z0-9._-]+\\z")) return NO;
        [seenIDs addObject:identifier];
    }
    return YES;
}
