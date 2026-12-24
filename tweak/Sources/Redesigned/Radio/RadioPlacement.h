#import "Core/SGPrefs.h"

#define SGRKeyRadioPlacement @"spotifyglass.redesign.radio.placement"
#define SGRRadioPlacementChanged @"SGRRadioPlacementChanged"

typedef NS_ENUM(NSInteger, SGRRadioPlacement) {
    SGRRadioDisabled,
    SGRRadioTab,
    SGRRadioHome,
};

static inline SGRRadioPlacement SGRRadioLocation(void) {
    NSInteger value = SGInt(SGRKeyRadioPlacement, SGRRadioDisabled);
    return value == SGRRadioTab || value == SGRRadioHome ? value : SGRRadioDisabled;
}
