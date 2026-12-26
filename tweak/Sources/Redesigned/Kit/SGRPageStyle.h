#import "Core/SGPrefs.h"

typedef NS_ENUM(NSInteger, SGRPageStyle) {
    SGRPageClassic, SGRPageRound, SGRPageBeside
};

static inline SGRPageStyle SGRPageStyleFor(NSString *key) {
    NSInteger value = SGInt(key, SGRPageClassic);
    return value == SGRPageRound || value == SGRPageBeside ? (SGRPageStyle)value : SGRPageClassic;
}
