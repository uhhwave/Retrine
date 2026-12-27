#pragma once
#import <CoreGraphics/CoreGraphics.h>
#import "Redesigned/Kit/SGRLayout.h"
#include <math.h>

typedef NS_ENUM(NSInteger, SGRHomeTopPicksStyle) {
    SGRHomeTopPicksStyleAuto = 0,
    SGRHomeTopPicksStyleClassic,
    SGRHomeTopPicksStyleSleeve,
    SGRHomeTopPicksStyleStacked,
    SGRHomeTopPicksStyleGallery,
    SGRHomeTopPicksStylePoster
};

static inline SGRHomeTopPicksStyle SGRHomeTopPicksStyleEffective(NSInteger storedStyle, NSInteger layout) {
    if (storedStyle >= SGRHomeTopPicksStyleClassic && storedStyle <= SGRHomeTopPicksStylePoster)
        return (SGRHomeTopPicksStyle)storedStyle;
    switch (layout) {
        case SGRLayoutShowcase: return SGRHomeTopPicksStyleSleeve;
        case SGRLayoutFocus: return SGRHomeTopPicksStyleStacked;
        case SGRLayoutGallery: return SGRHomeTopPicksStyleGallery;
        default: return SGRHomeTopPicksStyleClassic;
    }
}

static inline CGFloat SGRHomeShelfHeight(CGFloat estimate, CGFloat measured, CGFloat minimum, CGFloat rowEnd) {
    if (minimum > 0 && rowEnd >= minimum && isfinite(rowEnd)) return ceil(rowEnd);
    if (!isfinite(measured) || measured <= 0) return estimate;
    if (minimum > 0 && measured >= minimum) return ceil(measured);
    return fmax(estimate, ceil(measured));
}

static inline CGFloat SGRHomeCoverWidth(CGFloat width, int gallery) {
    return gallery ? fmin(340, fmax(160, round(width * 0.66)))
                   : fmin(192, fmax(128, round(width * 0.36)));
}

static inline CGFloat SGRHomeCoverHeight(CGFloat width, int gallery) {
    return SGRHomeCoverWidth(width, gallery) + (gallery ? 64 : 54);
}

static inline CGFloat SGRHomeSleeveWidth(CGFloat width) {
    return fmin(440, fmax(252, round(width * 0.86)));
}

static inline CGFloat SGRHomeSleeveHeight(CGFloat width) {
    return round(SGRHomeSleeveWidth(width) * 0.62);
}

static const CGFloat SGRHomeClassicFooter = 76;

static inline CGSize SGRHomeTopPicksSize(SGRHomeTopPicksStyle style, CGFloat width, BOOL sideways) {
    if (style == SGRHomeTopPicksStyleSleeve)
        return CGSizeMake(SGRHomeSleeveWidth(width), SGRHomeSleeveHeight(width));
    if (style == SGRHomeTopPicksStyleStacked || style == SGRHomeTopPicksStyleGallery) {
        BOOL gallery = style == SGRHomeTopPicksStyleGallery;
        return CGSizeMake(SGRHomeCoverWidth(width, gallery), SGRHomeCoverHeight(width, gallery));
    }
    CGFloat side = sideways ? 200 : fmin(round(width * 0.6), 320);
    return CGSizeMake(side, side + SGRHomeClassicFooter);
}
