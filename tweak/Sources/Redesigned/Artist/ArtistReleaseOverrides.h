#import <Foundation/Foundation.h>
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/SpotifyMetadata/SGSpotifyReleases.h"

#define SGRKeyArtistReleaseOverrides @"spotifyglass.redesign.artist.releaseOverrides"

static inline NSArray<NSString *> *SGRReleaseTypes(void) {
    return @[@"album", @"single", @"ep", @"compilation", @"mixtape"];
}

static inline BOOL SGRReleaseDateValid(NSString *date) {
    if (![date isKindOfClass:NSString.class] || (date.length != 4 && date.length != 10)) return NO;
    for (NSUInteger i = 0; i < date.length; i++) {
        unichar c = [date characterAtIndex:i];
        if (i == 4 || i == 7 ? c != '-' : (c < '0' || c > '9')) return NO;
    }
    NSInteger year = [date substringToIndex:4].integerValue;
    if (!year || date.length == 4) return year != 0;
    NSInteger month = [date substringWithRange:NSMakeRange(5, 2)].integerValue;
    NSInteger day = [date substringFromIndex:8].integerValue;
    return SGSpotifyReleaseDayValid(year, month, day);
}

static const NSUInteger SGRLocalAlbumTagLimit = 512;
static NSString *const SGRLocalAlbumPrefix = @"local:";

static inline NSString *SGRLocalAlbumID(NSArray<NSString *> *key) {
    if (key.count != 2) return nil;
    for (NSString *tag in key)
        if (tag.length > SGRLocalAlbumTagLimit || ![tag isEqual:tag.lowercaseString] ||
            ![tag isEqual:[tag stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]] ||
            [tag rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
    return [SGRLocalAlbumPrefix stringByAppendingString:[key componentsJoinedByString:@"\n"]];
}

static inline NSArray<NSString *> *SGRLocalAlbumKey(NSString *uri) {
    if (![uri isKindOfClass:NSString.class] || uri.length > SGRLocalAlbumPrefix.length + 2 * SGRLocalAlbumTagLimit + 1 ||
        ![uri hasPrefix:SGRLocalAlbumPrefix]) return nil;
    NSArray *key = [[uri substringFromIndex:SGRLocalAlbumPrefix.length] componentsSeparatedByString:@"\n"];
    return SGRLocalAlbumID(key) ? key : nil;
}

static inline BOOL SGRArtistReleaseOverridesValid(NSDictionary *value) {
    const NSUInteger maxArtists = 2000, maxEntries = 20000;
    if (![value isKindOfClass:NSDictionary.class] || !value.count || value.count > maxArtists) return NO;
    NSUInteger entries = 0;
    for (NSString *artist in value) {
        NSDictionary *page = value[artist];
        if (!SGSpotifyValidURI(artist, @"artist") || ![page isKindOfClass:NSDictionary.class] || !page.count) return NO;
        NSArray *order = page[@"order"];
        NSDictionary *releases = page[@"releases"];
        NSArray *local = page[@"local"];
        if (page.count != !!order + !!releases + !!local ||
            (local && (![local isKindOfClass:NSArray.class] || !local.count)) ||
            (order && (![order isKindOfClass:NSArray.class] || !order.count)) ||
            (releases && (![releases isKindOfClass:NSDictionary.class] || !releases.count))) return NO;
        entries += order.count + releases.count + local.count;
        if (entries > maxEntries) return NO;
        for (NSString *uri in local) if (!SGRLocalAlbumKey(uri)) return NO;
        NSSet *links = local ? [NSSet setWithArray:local] : nil;
        if (links.count != local.count) return NO;
        for (NSString *uri in order) if (!SGSpotifyValidURI(uri, @"album") && ![links containsObject:uri]) return NO;
        if (order && [NSSet setWithArray:order].count != order.count) return NO;
        for (NSString *uri in releases) {
            NSDictionary *edit = releases[uri];
            if ((!SGSpotifyValidURI(uri, @"album") && ![links containsObject:uri]) ||
                ![edit isKindOfClass:NSDictionary.class] || !edit.count) return NO;
            NSString *type = edit[@"type"], *date = edit[@"date"];
            if (edit.count != !!type + !!date || (date && !SGRReleaseDateValid(date)) ||
                (type && (![type isKindOfClass:NSString.class] || ![SGRReleaseTypes() containsObject:type]))) return NO;
        }
    }
    return YES;
}

extern NSNotificationName const SGRArtistReleaseOverridesDidChange;
NSDictionary *SGRArtistReleaseOverrides(NSString *artist);
NSDictionary *SGRAlbumReleaseOverride(NSString *album);
NSString *SGRReleaseEditKey(SGSpotifyRelease *item, NSDictionary *edits);
NSDictionary *SGRReleaseTypeLabels(void);
NSArray<NSString *> *SGRReleaseMetadata(NSArray<NSString *> *parts, NSDictionary *edit);
void SGRArtistSetLocalAlbums(NSString *artist, NSArray<NSString *> *albums, BOOL linked);
// Pass nil for both fields to restore the original release, or nil order to restore Spotify order.
void SGRArtistSetRelease(NSString *artist, NSString *album, NSString *date, NSString *type);
void SGRArtistSetReleaseOrder(NSString *artist, NSArray<NSString *> *order);
void SGRArtistResetReleases(NSString *artist);
