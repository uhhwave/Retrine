// The redesign's design tokens: every redesigned screen takes its colors, type, spacing, radii and
// motion from here, so the screens read as one app and nothing is tuned per screen by hand.
//
// Default Dark colors are white over the artwork field (SGRField.h), whose color is kept dark enough that
// SGRPrimary and SGRSecondary both pass WCAG AA on it. Type is the system font (SF Pro) sized by the
// text style and capped, since Spotify's pages lay out for a fixed header height. Motion is springs,
// critically damped for layout and a little bounce for press feedback; under Reduce Motion both
// become instant without a host; SGRAnimateLayout crossfades its host instead. Crossfades, responses
// and exits stay, a fade not being motion.
//
// Threading: the constants and the colors are safe anywhere; fonts, SGRAnimate and the
// accessibility reads are main thread only.
#import <UIKit/UIKit.h>
#import "Settings/SGPageStyle.h"
#import "SGRMotionPolicy.h"

extern const CGFloat SGRSideMargin;      // 16, the page's side margin
extern const CGFloat SGRGrid;            // 8, every gap is a multiple of it
extern const CGFloat SGRRadiusArtwork;   // 12, the player's cover
extern const CGFloat SGRRadiusCard;      // 16, a content card
extern const CGFloat SGRRadiusCover;     // 8, a release cover in a list
extern const CGFloat SGRRadiusHeaderCover;
extern const CGFloat SGRRadiusThumb;     // 6, a row's thumbnail up to 64pt
extern const CGFloat SGRGlassCircleSize; // 44, a round glass behind a top bar button
extern const CGFloat SGRActionHeight;    // 48, a button of the action row under a hero
extern const CGFloat SGRActionSpacing;
CGFloat SGRSquareCoverSide(CGFloat width);
CGFloat SGRSquareCoverTop(CGFloat width);
CGFloat SGRSpotifyCoverSide(CGFloat width);
void SGRSquareCoverShadow(CALayer *layer);
extern const NSTimeInterval SGRCrossfade;   // 0.35, a new image or field color fading in

UIColor *SGRPrimary(void);      // white
UIColor *SGRSecondary(void);    // white 65%, 80% with Increase Contrast
UIColor *SGRPageSecondary(void);
UIColor *SGRTertiary(void);     // white 40%, 60% with Increase Contrast
UIColor *SGRAccent(void);       // the accent color of Appearance, else Spotify's green
UIColor *SGRNeutralField(void); // #121212, the field before a color arrives; SGRAmoled.x turns it black
// Where glass cannot be (Reduce Transparency), the shape it would have had: white 16% over the field.
UIColor *SGRSolidGlassFill(void);
UIColor *SGRFlatControlFill(void);
// A content surface on the field (a card), a step lighter than the field it sits on.
UIColor *SGRElevated(UIColor *field);
// The line between two rows of a list, drawn a pixel thick from the text's leading edge: white 12%, 20% with
// Increase Contrast. Never a border around anything -- the redesign's surfaces are told apart by their fill.
UIColor *SGRHairline(void);
// Cached layers leaving a themed window must not take the global palette into the reuse pool.
UIColor *SGRStockHairline(void);
UIColor *SGRStockSecondary(void);
UIColor *SGRStockPageSecondary(void);
UIColor *SGRStockElevated(UIColor *field);

BOOL SGRReduceMotion(void);
BOOL SGRReduceTransparency(void);
BOOL SGRIncreaseContrast(void);

typedef NS_ENUM(NSInteger, SGRMotion) {
    SGRMotionLayout,   // a spring with no overshoot, for anything moving or resizing
    SGRMotionPress,    // a spring with a little bounce, for press feedback
    SGRMotionFade,     // an ease in and out over SGRCrossfade, kept under Reduce Motion
    // A strong ease out over 0.2 s, for what comes back or opens at a touch: the eye is on it from the
    // first frame. Kept under Reduce Motion like a fade, so only alpha, color and a glass effect go in it.
    SGRMotionRespond,
    // An ease out over 0.15 s, for what goes once the finger has let it go (the hold's 2x badge): nothing is
    // watched on its way out. Kept under Reduce Motion like a fade.
    SGRMotionExit,
    // A spring with no overshoot over 0.26 s, for the tab bar minimizing and expanding with the now playing card:
    // it happens many times a session, so it is quicker than a layout spring. At once under Reduce Motion.
    SGRMotionBar,
};
SGRMotionTiming SGRMotionToken(SGRMotion motion, SGRMotionMode mode);
// Runs `animations` with the motion's timing, or at once under Reduce Motion (except a fade, a response or an exit), and
// always calls `completion`. Only transform, alpha and color belong in it while a page scrolls.
void SGRAnimate(SGRMotion motion, void (^animations)(void), void (^completion)(BOOL finished));

// Layout with an explicit host: Reduce Motion crossfades the old and new layout in place.
void SGRAnimateLayout(UIView *host, void (^animations)(void), void (^completion)(BOOL finished));
