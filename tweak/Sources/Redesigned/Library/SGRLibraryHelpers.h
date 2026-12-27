// Pure Foundation/CoreGraphics helpers, preference keys, and validators for Your Library upgrades.
// Kept free of UIKit/Spotify dependencies so Backup.m and host unit tests can import it directly.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>

#define SGRKeyLibraryLayout @"spotifyglass.redesign.library.layout"
#define SGRKeyLibraryUnderName @"spotifyglass.redesign.library.underName"
#define SGRKeyLibraryKeepFilter @"spotifyglass.redesign.library.keepFilter"
// Local-only remembered filter chip title; excluded from settings backups.
#define SGRKeyLibrarySavedFilter @"spotifyglass.redesign.library.savedFilter"
#define SGRKeyLibrarySearchStays @"spotifyglass.redesign.library.searchStays"
#define SGRKeyLibraryHideLikedSongs @"spotifyglass.redesign.library.hideLikedSongs"
#define SGRKeyLibraryHideYourEpisodes @"spotifyglass.redesign.library.hideYourEpisodes"
#define SGRKeyLibraryHideLocalFiles @"spotifyglass.redesign.library.hideLocalFiles"

typedef NS_ENUM(NSInteger, SGRLibraryLayout) {
    SGRLibraryLayoutList = 0,
    SGRLibraryLayoutCompact = 1,
    SGRLibraryLayoutGrid = 2,
    SGRLibraryLayoutSmallGrid = 3,
};

typedef NS_ENUM(NSInteger, SGRLibraryUnderName) {
    SGRLibraryUnderNameTypeAndCreator = 0,
    SGRLibraryUnderNameCreator = 1,
    SGRLibraryUnderNameNothing = 2,
};

static inline BOOL SGRLibraryExactIntegerInRange(id value, NSInteger minValue, NSInteger maxValue) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    double raw = [value doubleValue];
    if (!isfinite(raw)) return NO;
    NSInteger integer = [value integerValue];
    return raw == (double)integer && integer >= minValue && integer <= maxValue;
}

static inline BOOL SGRLibraryLayoutValid(id value) {
    return SGRLibraryExactIntegerInRange(value, SGRLibraryLayoutList, SGRLibraryLayoutSmallGrid);
}

static inline BOOL SGRLibraryUnderNameValid(id value) {
    return SGRLibraryExactIntegerInRange(value, SGRLibraryUnderNameTypeAndCreator, SGRLibraryUnderNameNothing);
}

static inline SGRLibraryLayout SGRLibraryLayoutFromObject(id value) {
    return SGRLibraryLayoutValid(value) ? (SGRLibraryLayout)[(NSNumber *)value integerValue] : SGRLibraryLayoutList;
}

static inline SGRLibraryLayout SGRLibraryLayoutStored(void) {
    return SGRLibraryLayoutFromObject([NSUserDefaults.standardUserDefaults objectForKey:SGRKeyLibraryLayout]);
}

static inline BOOL SGRLibraryLayoutIsGrid(SGRLibraryLayout layout) {
    return layout == SGRLibraryLayoutGrid || layout == SGRLibraryLayoutSmallGrid;
}

// Reconciles the stored 4-way layout with Spotify's currently rendered list/grid family.
static inline SGRLibraryLayout SGRLibraryEffectiveLayout(SGRLibraryLayout stored, BOOL spotifyIsGrid) {
    if (spotifyIsGrid) {
        return stored == SGRLibraryLayoutSmallGrid ? SGRLibraryLayoutSmallGrid : SGRLibraryLayoutGrid;
    }
    return stored == SGRLibraryLayoutCompact ? SGRLibraryLayoutCompact : SGRLibraryLayoutList;
}

static inline SGRLibraryUnderName SGRLibraryUnderNameFromObject(id value) {
    return SGRLibraryUnderNameValid(value) ? (SGRLibraryUnderName)[(NSNumber *)value integerValue] : SGRLibraryUnderNameTypeAndCreator;
}

static inline SGRLibraryUnderName SGRLibraryUnderNameStored(void) {
    return SGRLibraryUnderNameFromObject([NSUserDefaults.standardUserDefaults objectForKey:SGRKeyLibraryUnderName]);
}

// 4 columns on iPhone widths; scales cleanly on iPad/wide viewports (~112pt target cover width).
static inline NSInteger SGRLibrarySmallGridColumns(CGFloat containerWidth) {
    static const CGFloat kEdge = 16.0;
    static const CGFloat kGap = 10.0;
    static const CGFloat kWideThreshold = 600.0;
    static const CGFloat kWideTarget = 112.0;
    if (containerWidth < kWideThreshold) return 4;
    NSInteger cols = (NSInteger)floor((containerWidth - 2.0 * kEdge + kGap) / (kWideTarget + kGap));
    return cols > 4 ? cols : 4;
}

static inline CGSize SGRLibrarySmallGridItemSize(CGFloat containerWidth, CGFloat titleLineHeight, BOOL showsMetadata) {
    static const CGFloat kEdge = 16.0;
    static const CGFloat kGap = 10.0;
    static const CGFloat kTextGap = 6.0;
    static const CGFloat kBottomPad = 6.0;
    NSInteger cols = SGRLibrarySmallGridColumns(containerWidth);
    CGFloat usable = containerWidth - 2.0 * kEdge - (CGFloat)(cols - 1) * kGap;
    CGFloat side = usable > 0 ? floor(usable / (CGFloat)cols) : 76.0;
    CGFloat line = titleLineHeight > 0 ? titleLineHeight : 14.0;
    CGFloat textHeight = ceil(line * 2.0) + (showsMetadata ? ceil(line * 0.9) + 2.0 : 0.0);
    return CGSizeMake(side, side + kTextGap + textHeight + kBottomPad);
}

// Strips the leading type prefix before a bullet/middle-dot separator in Creator mode,
// hides metadata completely in Nothing mode, and preserves raw text in TypeAndCreator mode.
static inline NSString *SGRLibraryMetadataText(NSString *raw, SGRLibraryUnderName mode) {
    if (mode == SGRLibraryUnderNameNothing) return nil;
    if (!raw.length || mode == SGRLibraryUnderNameTypeAndCreator) return raw;
    if (mode != SGRLibraryUnderNameCreator) return raw;
    NSArray<NSString *> *separators = @[@"\u2022", @"\u00B7", @"\u2219", @"\u30FB"];
    NSRange earliest = NSMakeRange(NSNotFound, 0);
    for (NSString *sep in separators) {
        NSRange found = [raw rangeOfString:sep];
        if (found.location != NSNotFound && (earliest.location == NSNotFound || found.location < earliest.location)) {
            earliest = found;
        }
    }
    if (earliest.location == NSNotFound) return raw;
    NSString *tail = [[raw substringFromIndex:NSMaxRange(earliest)]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return tail.length ? tail : nil;
}

static inline NSString *SGRLibraryNormalizedFilterTitle(NSString *raw) {
    if (![raw isKindOfClass:NSString.class]) return nil;
    NSString *trimmed = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return trimmed.length ? trimmed : nil;
}

static inline BOOL SGRLibraryFilterMatches(NSString *saved, NSString *candidate) {
    NSString *a = SGRLibraryNormalizedFilterTitle(saved);
    NSString *b = SGRLibraryNormalizedFilterTitle(candidate);
    if (!a.length || !b.length) return NO;
    return [a localizedCaseInsensitiveCompare:b] == NSOrderedSame;
}

static inline BOOL SGRLibraryIsLikedSongsURI(NSString *normalized) {
    if ([normalized isEqualToString:@"spotify:collection:tracks"] ||
        [normalized isEqualToString:@"spotify:collection"]) {
        return YES;
    }
    if ([normalized hasPrefix:@"spotify:user:"] &&
        ([normalized hasSuffix:@":collection"] || [normalized hasSuffix:@":collection:tracks"])) {
        return YES;
    }
    return NO;
}

static inline BOOL SGRLibraryIsYourEpisodesURI(NSString *normalized) {
    if ([normalized isEqualToString:@"spotify:collection:your-episodes"] ||
        [normalized isEqualToString:@"spotify:collection:podcasts:episodes"]) {
        return YES;
    }
    if ([normalized hasPrefix:@"spotify:user:"] &&
        ([normalized hasSuffix:@":collection:your-episodes"] ||
         [normalized hasSuffix:@":collection:podcasts:episodes"])) {
        return YES;
    }
    return NO;
}

static inline BOOL SGRLibraryIsLocalFilesURI(NSString *normalized) {
    if ([normalized isEqualToString:@"spotify:local-files"] ||
        [normalized isEqualToString:@"spotify:collection:local-files"]) {
        return YES;
    }
    if ([normalized hasPrefix:@"spotify:user:"] &&
        ([normalized hasSuffix:@":local-files"] || [normalized hasSuffix:@":collection:local-files"])) {
        return YES;
    }
    return NO;
}

static inline BOOL SGRLibraryShouldHideURI(NSString *uri, BOOL hideLikedSongs, BOOL hideYourEpisodes, BOOL hideLocalFiles) {
    if (![uri isKindOfClass:NSString.class] || !uri.length) return NO;
    if (!hideLikedSongs && !hideYourEpisodes && !hideLocalFiles) return NO;
    NSString *clean = [uri stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    NSRange query = [clean rangeOfString:@"?"];
    if (query.location != NSNotFound) clean = [clean substringToIndex:query.location];
    if (hideLikedSongs && SGRLibraryIsLikedSongsURI(clean)) return YES;
    if (hideYourEpisodes && SGRLibraryIsYourEpisodesURI(clean)) return YES;
    if (hideLocalFiles && SGRLibraryIsLocalFilesURI(clean)) return YES;
    return NO;
}

static inline BOOL SGRLibraryShouldHideStoredURI(NSString *uri) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    return SGRLibraryShouldHideURI(uri,
                                   [defaults boolForKey:SGRKeyLibraryHideLikedSongs],
                                   [defaults boolForKey:SGRKeyLibraryHideYourEpisodes],
                                   [defaults boolForKey:SGRKeyLibraryHideLocalFiles]);
}
