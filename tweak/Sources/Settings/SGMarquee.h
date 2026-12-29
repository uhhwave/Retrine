// A long title rests at its start, then loops or bounces. After two turns it stays at its start, until its text
// changes, it comes back into a window, the app comes to the front or `scrollAgain` is called. Text that fits
// stands still. Under Reduce Motion or in Low Power Mode it ends in "…" instead.
//
// Threading: main thread only.
#import <UIKit/UIKit.h>

#define SGKeyPlayerMarqueeLoop @"spotifyglass.redesign.player.marqueeLoop"
#define SGPlayerMarqueeDidChange @"spotifyglass.player.marqueeChanged"
BOOL SGPlayerMarqueeLoops(void);

@interface SGMarqueeLabel : UIView
// Plain labels loop. Player labels follow the live setting, initially Bounce.
+ (instancetype)playerLabel;
@property (nonatomic) BOOL bounces;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSAttributedString *attributedText;
@property (nonatomic, strong) UIFont *font;
@property (nonatomic, strong) UIColor *textColor;
// The owner can freeze the glide without restarting it at the leading edge on reveal.
@property (nonatomic) BOOL scrollingPaused;
// For a line that is not up for long, as a lyric's: the rest before each turn and the points a second. 0 is the usual.
@property (nonatomic) CFTimeInterval rest;
@property (nonatomic) CGFloat speed;
- (void)startOver;
// While YES no new turn begins; one under way runs to its end. NO by default.
@property (nonatomic) BOOL held;
// The same for a paused song. A line that goes round without end (SGKeyMotionTitles) goes on all the same.
@property (nonatomic) BOOL paused;
// A line shown with this one, set on both: they start over together, and neither leaves its start while the other moves.
@property (nonatomic, weak) SGMarqueeLabel *partner;
// From the start and for two turns, the partner too: for a line that came back into sight without leaving its window, or a
// new song whose line reads the same.
- (void)scrollAgain;
@end
