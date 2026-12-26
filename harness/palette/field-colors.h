#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Kit/SGRTokens.h"

UIColor *SGRFieldColorFor(UIColor *color) { return color; }
UIColor *SGRPageColorFor(UIColor *color) { return color ?: SGRNeutralField(); }
UIColor *SGRPagePlayingColor(UIColor *field, UIColor *accent) { return field; }
