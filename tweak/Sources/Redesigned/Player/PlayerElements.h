#import "Core/SGPrefs.h"

#define SGRKeyQueueSearchStyle @"spotifyglass.redesign.player.queueSearchStyle"
#define SGRKeyLyricsOptionsStyle @"spotifyglass.redesign.player.lyricsOptionsStyle"
#define SGRKeyLyricsTimestampStyle @"spotifyglass.redesign.player.lyricsTimestampStyle"
#define SGRPlayerElementChanged @"SGRPlayerElementChanged"

typedef NS_ENUM(NSInteger, SGRPlayerElementStyle) {
    SGRPlayerElementGlass,
    SGRPlayerElementSolid,
    SGRPlayerElementHidden,
};

static inline SGRPlayerElementStyle SGRPlayerElement(NSString *key) {
    NSInteger style = SGInt(key, SGRPlayerElementGlass);
    return style >= SGRPlayerElementGlass && style <= SGRPlayerElementHidden ? style : SGRPlayerElementGlass;
}
