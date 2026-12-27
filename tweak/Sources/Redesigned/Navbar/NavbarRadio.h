#import "Navbar.h"
#import "Core/SGLocalize.h"
#import "Redesigned/Radio/RadioPlacement.h"
#import "Shared/Navigation/TabIcons.h"

#define SGRRadioTabID @"retrine.radio"

static inline NSArray *SGRNavbarWithRadio(NSArray *visible, NSDictionary **radio) {
    if (SGRRadioLocation() != SGRRadioTab) return visible;
    NSDictionary *entry = @{SGRNavbarID: SGRRadioTabID, SGRNavbarTitle: SGL(@"radio.title", @"Radio"),
                            SGRNavbarIcon: @"dot.radiowaves.left.and.right", SGRNavbarIconSet: SGTabIconSetSymbols};
    if (radio) *radio = entry;
    return @[[visible[0] arrayByAddingObject:entry], visible[1]];
}
