// A long title rests at its start, then loops or bounces. Text that fits stands still.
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
@end
