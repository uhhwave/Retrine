#pragma once
#import <UIKit/UIKit.h>

// Keep the resting poster and its picker sample in the same viewport. Fit
// both sides of a Cinema card and let its bottom dissolve into the deck.
static inline CGRect SGRPosterFrame(CGRect bounds, CGSize image) {
    if (image.width > 0 && image.height > 0)
        bounds.size.height = MIN(bounds.size.height, bounds.size.width * image.height / image.width);
    return bounds;
}

static inline NSArray *SGRPosterColors(void) {
    return @[(id)UIColor.clearColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:.30].CGColor,
             (id)UIColor.blackColor.CGColor];
}

static inline NSArray<NSNumber *> *SGRPosterStops(CGSize size) {
    return size.width > size.height ? @[@0, @.34, @1] : @[@.60, @.78, @1];
}