// Flags: Spotify's remote-config flags. Flags.x forces an override into the configuration
// provider; flags.plist is the table of every flag, generated from the IPA by
// scripts/extract-flags.py; FlagsPage.m is the searchable All flags page and FlagPages.m the Labs
// page. Flags that change a part of the app sit on that part's own page.
#import <UIKit/UIKit.h>

#define SGKeyAIBadges @"spotifyglass.aiBadges"
#define SGKeyLikelyAIBadges @"spotifyglass.likelyAIBadges"
#define SGKeyShowCacheLimit @"spotifyglass.showCacheLimit"
#define SGKeyHideJam @"spotifyglass.hide.jam"

BOOL SGJamDisabledAtLaunch(void);

typedef NS_ENUM(NSInteger, SGFlagType) { SGFlagUnknown, SGFlagBool, SGFlagInt, SGFlagEnum };
typedef struct { const char *key; SGFlagType type; long value, lower, upper; } SGFlagDef;
typedef struct {
    const SGFlagDef *entries;
    NSUInteger count;
} SGFlagCatalog;
SGFlagCatalog SGGetFlagCatalog(void);

static inline int SGCompareFlagKey(const void *key, const void *def) {
    return strcmp(key, ((const SGFlagDef *)def)->key);
}

static inline BOOL SGFlagCatalogContains(SGFlagCatalog catalog, NSString *key) {
    return catalog.count && bsearch(key.UTF8String, catalog.entries, catalog.count, sizeof *catalog.entries, SGCompareFlagKey);
}

UIViewController *SGAllFlagsPage(void);
UIViewController *SGLabsPage(void);
@class SGModSection;
SGModSection *SGDJLabsSection(void);
