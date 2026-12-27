#pragma once
#import "Core/SGVisualMode.h"

// Home owns the light behind its covers. Other screens keep the Kit finish.
static inline BOOL SGRHomeCinema(void) { return SGModeCinema(SGCurrentVisualMode()) != NULL; }
static inline BOOL SGRHomeSolidGlass(void) {
    return UIAccessibilityIsReduceTransparencyEnabled() || UIAccessibilityDarkerSystemColorsEnabled();
}

UIColor *SGRHomeCinemaFill(void);
void SGRHomeCinemaShelf(UIView *card, UIView *art);
void SGRHomeCinemaPanel(UIView *card, UIView *surface, CGFloat radius, UIColor *tint);
void SGRHomeCinemaClear(UIView *card);