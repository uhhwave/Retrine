#import "Core/SGViewTree.h"
#import "Shared/Player/PlayerState.h"
#import "Redesigned/Theme/SGRTheme.h"

static NSString *const SGRPlayerShuffleID = @"Components.UI.ShuffleButton";
static NSString *const SGRPlayerRepeatID = @"Nowplaying-RepeatButton";
static NSString *const SGRPlayerTitleID = @"now-playing-title-label";
static NSString *const SGRPlayerPreviousID = @"SPTNowPlayingPreviousTrackButton";
static NSString *const SGRPlayerPlayID = @"SPTNowPlayingPlayButton";
static NSString *const SGRPlayerNextID = @"SPTNowPlayingNextTrackButton";

// Retained glyphs can rejoin the window outside the player unit that placed them.
static inline const void *SGRPlayerGlyphKey(void) { return sel_registerName("sgr_playerPrimaryGlyph"); }

static inline void SGRBindPlayerGlyph(UIView *view) {
    objc_setAssociatedObject(view, SGRPlayerGlyphKey(), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (SGRThemeStyle) SGRThemeStyle(view, SGRThemeForPage(@"player").primary, nil);
}

static inline BOOL SGRPlayerIsTransport(NSString *identifier) {
    return [identifier isEqual:SGRPlayerPreviousID] || [identifier isEqual:SGRPlayerPlayID] || [identifier isEqual:SGRPlayerNextID];
}

static inline BOOL SGRPlayerIsOption(UIView *view) {
    NSString *identifier = view.accessibilityIdentifier;
    return [identifier isEqual:SGRPlayerShuffleID] || [identifier isEqual:SGRPlayerRepeatID];
}

static inline void SGRThemePlayerButton(UIView *button, UIColor *ink) {
    if (!button.window) return;
    SGForEachView(button, ^(UIView *part) {
        if (part == button || [part isKindOfClass:UIImageView.class] || [part isKindOfClass:UIButton.class] ||
            [part isKindOfClass:objc_lookUpClass("SPTEncoreIconView")])
            SGRThemeStyle(part, ink, nil);
    });
}

static inline void SGRThemePlayerOption(UIView *button, SPTPlayerOptions *options) {
    BOOL on = options ? ([button.accessibilityIdentifier isEqual:SGRPlayerShuffleID]
                         ? options.shufflingContext : options.repeatingTrack || options.repeatingContext)
                      : ((button.accessibilityTraits & UIAccessibilityTraitSelected) ||
                         ([button isKindOfClass:UIControl.class] && ((UIControl *)button).selected));
    SGRThemePalette *palette = SGRThemeForPage(@"player");
    SGRThemePlayerButton(button, on ? palette.accent : palette.primary);
}
