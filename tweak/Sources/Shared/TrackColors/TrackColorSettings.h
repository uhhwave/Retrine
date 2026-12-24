#import "Core/SGLocalize.h"
#import "Core/SGPrefs.h"
#import "Settings/SGModPage.h"
#import "Shared/ContextMenu/MenuLayout.h"
#import "TrackColors.h"

@interface SGTrackColorPage : SGModPage
@end

static inline BOOL SGTrackColorMenuEnabled(void) {
    if (!SGHidden(SGKeyStock) || SGTrackColors().count) return YES;
    for (NSString *key in @[SGKeyTrackMenuLayout, SGKeyNativeAlbumMenuLayout, SGRKeyAlbumMenuLayout, SGRKeyPlayerMenuLayout]) {
        NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:key];
        if (SGRMenuLayoutValid(key, saved) &&
            ([saved[@"main"] containsObject:SGMenuTrackColors] || [saved[@"more"] containsObject:SGMenuTrackColors])) return YES;
    }
    return NO;
}

static inline NSString *SGTrackColorsTitle(void) {
    return SGL(@"trackcolors.menu", @"Song text colors");
}

SGModSection *SGTrackColorSection(void);
void SGShowTrackColors(UIViewController *presenter, NSString *subject);
