#import <UIKit/UIKit.h>
#import "Shared/Lyrics/Lyrics.h"

typedef struct {
    NSInteger line, restFrom, restTo, change;
} SGRLyricMoment;

NSArray<SGKaraokeLine *> *SGRLyricRowLines(NSArray<SGKaraokeLine *> *lines);
SGRLyricMoment SGRLyricMomentAt(NSArray<SGKaraokeLine *> *lines, NSInteger ms);
NSArray<NSValue *> *SGRLyricSweep(SGKaraokeLine *line, NSArray<NSNumber *> *ends);
CGFloat SGRLyricSweepAt(NSArray<NSValue *> *sweep, double seconds);
NSArray<NSValue *> *SGRLyricGlide(NSArray<NSValue *> *sweep, CGFloat width, CGFloat room);
NSArray<NSValue *> *SGRLyricParts(SGKaraokeLine *line, NSArray<NSNumber *> *ends, CGFloat width, CGFloat room);

@interface SGRProgressLyricLine : UIView
@property (nonatomic) BOOL held;
+ (CGFloat)rowHeight;
- (void)follow;
@end
