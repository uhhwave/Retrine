// A long title rests at its start (the right for Hebrew or Arabic), then scrolls one way until a copy
// takes its place. Each edge it runs past fades. Text that fits stands still; Reduce Motion uses "…".
//
// Threading: main thread only.
#import <UIKit/UIKit.h>

@interface SGMarqueeLabel : UIView
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSAttributedString *attributedText;
@property (nonatomic, strong) UIFont *font;
@property (nonatomic, strong) UIColor *textColor;
// The owner can freeze the glide without restarting it at the leading edge on reveal.
@property (nonatomic) BOOL scrollingPaused;
@end
