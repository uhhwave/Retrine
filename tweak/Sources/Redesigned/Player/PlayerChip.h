// Shared touch-target constants and stack hit-test routing for the chips between the two times under the progress bar
// (the audio quality badge and the button to the next chorus).
#import <UIKit/UIKit.h>

static const CGFloat SGRChipApart = 8;

// How far past its drawn face the quality chip is touched, 44 points high in all: the bar above starts right over it,
// and the chip beside it takes the other half of the gap.
static const UIEdgeInsets SGRChipReach = {1, 4, 23, 4};
// As far under the quality chip a finger still means the chip, also where the play button's area has begun: its glyph starts lower.
static const CGFloat SGRChipOverControls = 10;

// PlayerChorus.m. Hands a chip its touches where the unit under `unit` lies over it.
void SGRChipTakesTouches(UIView *unit, UIControl *chip);
// The chip a point of the unit touches, nil for none.
UIControl *SGRChipAt(UIView *unit, CGPoint point);
