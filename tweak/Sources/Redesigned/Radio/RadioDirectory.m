#import "RadioDirectory.h"
#import "RadioHTTP.h"

NSURL *SGRRadioPublicURL(NSString *text) {
    if (![text isKindOfClass:NSString.class] || [text rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) return nil;
    NSURLComponents *parts = [NSURLComponents componentsWithString:text];
    NSString *host = parts.percentEncodedHost.lowercaseString;
    if (![parts.scheme.lowercaseString isEqual:@"https"] || !host.length || parts.user || parts.password ||
        (parts.port && (parts.port.integerValue < 1 || parts.port.integerValue > UINT16_MAX))) return nil;
    // Only qualified DNS names: no IP literals, shorthand numeric addresses or local search domains.
    static NSRegularExpression *dns;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dns = [NSRegularExpression regularExpressionWithPattern:@"^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$"
            options:0 error:nil];
    });
    if (host.length > 253 || ![dns firstMatchInString:host options:0 range:NSMakeRange(0, host.length)]) return nil;
    for (NSString *suffix in @[@".localhost", @".local", @".internal", @".lan", @".home", @".arpa", @".onion",
                               @".localdomain", @".invalid", @".nip.io", @".sslip.io", @".lvh.me"])
        if ([host hasSuffix:suffix] || [host isEqual:[suffix substringFromIndex:1]]) return nil;
    return parts.URL;
}

static NSString *field(id value) {
    return [value isKindOfClass:NSString.class] ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

static SGRRadioFilter tagMatch(NSArray *tags, NSDictionary *mapping, SGRRadioFilter fallback) {
    for (NSString *tag in tags) {
        NSNumber *match = mapping[field(tag)];
        if (match) return match.integerValue;
    }
    return fallback;
}

NSArray<SGRStation *> *SGRRadioCatalogWithDirectory(NSData *data) {
    NSArray *base = SGRStations(SGRRadioAll);
    id rows = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![rows isKindOfClass:NSArray.class]) return base;
    NSMutableArray *catalog = [base mutableCopy];
    NSMutableSet *ids = [NSMutableSet setWithArray:[base valueForKey:@"stationID"]];
    NSMutableSet *sources = [NSMutableSet set];
    for (SGRStation *station in base) [sources addObjectsFromArray:station.streams];
    NSDictionary *genres = @{@"classical":@(SGRRadioClassical), @"indie":@(SGRRadioIndie), @"pop":@(SGRRadioPop),
        @"jazz":@(SGRRadioJazz), @"electronic":@(SGRRadioElectronic), @"house":@(SGRRadioElectronic),
        @"rock":@(SGRRadioRock), @"hip hop":@(SGRRadioHipHop), @"hip-hop":@(SGRRadioHipHop),
        @"lo-fi":@(SGRRadioLoFi), @"lofi":@(SGRRadioLoFi), @"ambient":@(SGRRadioAmbient)};
    NSDictionary *moods = @{@"chill":@(SGRRadioChill), @"sleep":@(SGRRadioSleep), @"focus":@(SGRRadioFocus),
        @"dance":@(SGRRadioEnergy), @"energy":@(SGRRadioEnergy)};
    NSArray *countries = NSLocale.ISOCountryCodes, *languages = NSLocale.ISOLanguageCodes;
    for (NSDictionary *row in rows) {
        if (![row isKindOfClass:NSDictionary.class] || (row[@"lastcheckok"] && ![row[@"lastcheckok"] isEqual:@1])) continue;
        NSString *name = field(row[@"name"]), *key = field(row[@"stationuuid"]);
        NSString *country = field(row[@"countrycode"]).uppercaseString, *language = nil;
        for (NSString *code in [field(row[@"languagecodes"]).lowercaseString componentsSeparatedByString:@","]) {
            if (field(code).length == 2 && [languages containsObject:field(code)]) { language = field(code); break; }
        }
        if (!language || country.length != 2 || ![countries containsObject:country] || !name.length || !key.length || [ids containsObject:key]) continue;
        NSString *resolved = field(row[@"url_resolved"]);
        NSURL *url = SGRRadioPublicURL(resolved.length ? resolved : row[@"url"]);
        if (!url || [sources containsObject:url]) continue;
        NSArray *tags = [field(row[@"tags"]).lowercaseString componentsSeparatedByString:@","];
        SGRRadioFilter genre = tagMatch(tags, genres, SGRRadioWorld);
        SGRRadioFilter mood = tagMatch(tags, moods, SGRRadioAll);
        [catalog addObject:[[SGRStation alloc] initWithID:key name:name country:country region:field(row[@"state"])
            language:language genre:genre mood:mood streams:@[url] artwork:SGRRadioPublicURL(row[@"favicon"])]];
        [ids addObject:key];
        [sources addObject:url];
    }
    return catalog;
}

void SGRRadioDownload(NSURL *url, void (^receive)(NSData *)) {
    dispatch_async(SGRRadioNetworkQueue(), ^{
        SGRRadioHTTP *request = [SGRRadioHTTP new];
        __weak SGRRadioHTTP *weak = request;
        NSMutableData *bytes = [NSMutableData data];
        request.body = ^(NSData *data, dispatch_block_t next) {
            const NSUInteger maxPayloadBytes = 2 * 1024 * 1024;
            if (bytes.length + data.length > maxPayloadBytes) {
                [weak finish:NO];
                return;
            }
            [bytes appendData:data];
            next();
        };
        request.done = ^(BOOL success) {
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                receive(success ? bytes : nil);
            });
        };
        [request start:url media:NO range:nil];
    });
}

static void discover(NSString *country, NSURL *file, NSUInteger index, void (^receive)(NSArray *)) {
    NSArray *hosts = @[@"de1", @"fi1", @"at1"];
    NSString *query = country.length ? [@"&countrycode=" stringByAppendingString:country] : @"";
    NSString *url = [NSString stringWithFormat:@"https://%@.api.radio-browser.info/json/stations/search?hidebroken=true&limit=100&order=clickcount&reverse=true%@", hosts[index], query];
    SGRRadioDownload([NSURL URLWithString:url], ^(NSData *data) {
        NSArray *catalog = SGRRadioCatalogWithDirectory(data);
        if (catalog.count > SGRStations(SGRRadioAll).count) {
            [data writeToURL:file atomically:YES];
        } else if (index + 1 < hosts.count) {
            discover(country, file, index + 1, receive);
            return;
        }
        receive(catalog);
    });
}

void SGRRadioDiscover(NSString *country, void (^receive)(NSArray<SGRStation *> *)) {
    static NSCache<NSString *, NSArray *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSURL *root = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        NSString *key = country ?: @"world";
        NSURL *file = [root URLByAppendingPathComponent:[NSString stringWithFormat:@"retrine-radio-%@.json", key]];
        void (^deliver)(NSArray *) = ^(NSArray *catalog) {
            if (catalog.count > SGRStations(SGRRadioAll).count) [cache setObject:catalog forKey:key];
            dispatch_async(dispatch_get_main_queue(), ^{ receive(catalog); });
        };
        NSDate *date = nil;
        [file getResourceValue:&date forKey:NSURLContentModificationDateKey error:nil];
        const NSTimeInterval freshnessSeconds = 24 * 60 * 60;
        if (date && -date.timeIntervalSinceNow < freshnessSeconds) {
            NSArray *catalog = [cache objectForKey:key] ?: SGRRadioCatalogWithDirectory([NSData dataWithContentsOfURL:file]);
            if (catalog.count > SGRStations(SGRRadioAll).count) {
                deliver(catalog);
                return;
            }
        }
        discover(country, file, 0, deliver);
    });
}
