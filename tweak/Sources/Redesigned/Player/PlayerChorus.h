#import <UIKit/UIKit.h>

#define SGRKeyPlayerChoruses @"spotifyglass.redesign.player.choruses"
#define SGRKeyPlayerChorusMarks @"spotifyglass.redesign.player.choruses.marks"
#define SGRKeyPlayerChorusButton @"spotifyglass.redesign.player.choruses.button"

BOOL SGRChorusMarksEnabled(void);
BOOL SGRChorusHasMarks(void);
BOOL SGRChorusButtonEnabled(void);

void SGRChorusStart(void);
void SGRChorusRead(void);
extern NSNotificationName const SGRChorusDidChangeNotification;
BOOL SGRChorusAhead(void);
void SGRChorusJump(void);
// Each pair is a start and end in points along the drawn path.
NSArray<NSValue *> *SGRChorusStretches(CGFloat length);
extern const CGFloat SGRChorusSoftEdge;

@interface SGRChorusMarks : CALayer
- (void)placeOn:(CGRect)bar;
@end

@interface SGRChorusButton : UIControl
- (void)placeAt:(CGPoint)middle like:(UILabel *)time;
@property (nonatomic) UIEdgeInsets reach;
@property (nonatomic) BOOL fits, plain;
@end

void SGRChorusPlaceBetween(UIView *unit, UILabel *taken, UILabel *remaining, UIView *badge, CGFloat drop);
BOOL SGRChorusFitsBeside(UIView *unit, CGFloat beside, CGFloat room);
BOOL SGRChorusTakes(UIView *unit, CGPoint point);
