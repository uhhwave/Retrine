#import <UIKit/UIKit.h>

BOOL SGRBrightBehind(UIView *view, void (^changed)(UIView *view));
void SGRMeasureBehind(UIView *view, CGRect part);
void SGRStopBehind(UIView *view);
