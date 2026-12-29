// Sing's mic on the redesign's lyrics (Shared/Sing/Sing.h), in the bottom trailing corner of SGRKaraokeView
// across from the pronunciation and translation button, as Apple Music has it, with Apple Music Sing's mark: a
// tilted stage mic and three sparkles. It shows what Sing is doing on itself: the mark with an open head while
// Sing is off, the mic struck through where Sing cannot run, a ring filling with the voice model's download (held
// where it is under a dimmed wifi struck through while the download waits for the network), a ring turning around
// the mark while Sing starts, while the model prepares and while Sing listens ahead or catches up, the mark lit in
// the accent color while the vocals are down (its sparkles grown for the vocals alone, faint for the vocals gone), a
// thermometer while the heat holds it, a warning when it failed.
//
// A tap turns Sing on and off, or says what is missing and offers the model's download. Pressed and moved up or
// down, the mic itself grows up into a tall pill, filled from the bottom to the vocals' level, which follows the
// finger from where it came down: up toward the vocals alone, down toward the vocals gone. Let go, the pill goes back
// into the mic, the level kept and Sing left on or off. The mic never sets the song as sung, where Sing rests while
// on: its level steps over it, and a tap turning Sing on from there turns the vocals down. To VoiceOver the mic is
// one adjustable button: a swipe up or down moves the same level.
//
// Threading: main thread only.
#import <UIKit/UIKit.h>

@interface SGRSingButton : UIView
// Goes with the host's controls when they are hidden, in the host's animation: its glass dematerializes
// rather than fading under an alpha, and it takes no touches while tucked.
@property (nonatomic) BOOL tucked;
// Its glass drawn again (SGRRefreshGlass), after a view above it faded in.
- (void)refreshGlass;
// Briefly expands the pill to show the current vocal level and schedules a shorter auto-collapse.
- (void)peekPill;
@end
